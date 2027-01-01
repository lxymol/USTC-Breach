class_name BotAgent
extends CharacterBody3D
## Tactical Multi-Story AI Combatant for USTC Campus Combat (Godot 4.8 / Jolt Physics).
## - 1:1 1.75m collision capsule on LAYER_BOT + live Skeleton3D-tracked head hitbox on LAYER_BOT_HEAD
## - 6-State Tactical FSM: PATROL, ENGAGE, ADVANCE, CLIMB_HIGH_GROUND, GRAPPLE_ROOF, RETREAT
## - Staggered LOS raycasts respecting fine-grained building breaches
## - Straight-line ZERO-drop Demolition Bomb skill + Rooftop Grappling Hook traversal
## - Full combatant contract handling bullets, headshots, bombs, and falling Jolt debris crush damage

const BotRigClass := preload("res://scripts/ai/bot_rig.gd")
const BotNavClass := preload("res://scripts/ai/bot_nav.gd")
const _GameConfig := preload("res://scripts/core/game_config.gd")
const _GameEvents := preload("res://scripts/core/game_events.gd")
const _NetworkManager := preload("res://scripts/net/network_manager.gd")

signal bot_died(bot: BotAgent, attacker_id: String, attacker_name: String, weapon_id: String, is_headshot: bool, is_debris_crush: bool)

enum AIState {
	PATROL,
	ENGAGE,
	ADVANCE,
	CLIMB_HIGH_GROUND,
	GRAPPLE_ROOF,
	RETREAT,
}

const CAPSULE_RADIUS: float = 0.34
const CAPSULE_HEIGHT: float = 1.75
const HEAD_SPHERE_RADIUS: float = 0.20
const RESPAWN_CORPSE_DURATION: float = 4.5
const STAIR_STEP_HEIGHT: float = 0.56
const GRAPPLE_MAX_RANGE: float = 42.0
const BOMB_MIN_RANGE: float = 10.0
const BOMB_MAX_RANGE: float = 35.0
const SCAN_RANGE: float = 88.0

# Public Combatant Contract
var actor_id: String = "bot_1"
var actor_name: String = "墨子号"
var team: String = "red"     # "blue" | "red" | "ffa"
var team_id: int = 1         # 0 = blue, 1 = red, -1 = ffa
var hp: float = 100.0
var max_hp: float = 100.0
var kills: int = 0
var deaths: int = 0
var assists: int = 0
var rig_variant: String = "soldier"
var combat_enabled: bool = true
var is_network_proxy: bool = false

# Injected Dependencies (Zero cross-module hard imports!)
var _nav: BotNavClass = null
var _destruction_damage_cb: Callable = Callable()
var _launch_bomb_cb: Callable = Callable()
var _respawn_provider_cb: Callable = Callable()
var _can_launch_bomb_cb: Callable = Callable()
var _host_damage_cb: Callable = Callable()

# Client-side network proxy interpolation targets (used ONLY when is_network_proxy == true)
var _net_target_pos: Vector3 = Vector3.ZERO
var _net_target_yaw: float = 0.0
var _net_target_pitch: float = 0.0
var _net_vel: Vector3 = Vector3.ZERO
var _net_speed: float = 0.0
var _net_grounded: bool = true
var _net_aiming: bool = false
var _net_grappling: bool = false
var _net_grapple_target: Vector3 = Vector3.ZERO
var _net_has_snapshot: bool = false

# Difficulty Profile Parameters
var _difficulty_key: String = "normal"
var _aim_spread: float = 0.048
var _reaction_time: float = 0.32
var _fire_burst_interval: float = 0.72
var _damage_mult: float = 0.90
var _move_speed: float = 5.4

# Rig & Physics Colliders
var _rig: BotRigClass = null
var _body_shape: CollisionShape3D = null
var _head_body: StaticBody3D = null
var _head_shape: CollisionShape3D = null

# FSM & Combat State
var _alive: bool = true
var _state: AIState = AIState.PATROL
var _state_timer: float = 0.0
var _respawn_timer: float = 0.0

var _target_actor: Variant = null
var _last_known_target_pos: Vector3 = Vector3.ZERO
var _has_last_known_target: bool = false
var _time_since_saw_target: float = 99.0
var _target_seen_duration: float = 0.0
var _scan_timer: float = 0.0

# Navigation Pathing & Stuck Recovery
var _path_nodes: Array[Dictionary] = []
var _path_index: int = 0
var _direct_goal: Vector3 = Vector3.ZERO
var _has_direct_goal: bool = false
var _repath_timer: float = 0.0
var _stuck_check_timer: float = 0.0
var _stuck_last_pos: Vector3 = Vector3.ZERO
var _stuck_strikes: int = 0
var _unstuck_strafe_timer: float = 0.0
var _unstuck_strafe_dir: float = 1.0

# Combat Strafing & Weapons
var _strafe_dir: float = 1.0
var _strafe_swap_timer: float = 1.4
var _burst_shots_left: int = 0
var _shot_cooldown: float = 0.0
var _burst_pause_timer: float = 0.0
var _bomb_cooldown: float = 9.0
var _grapple_cooldown: float = 12.0
var _retreat_hold_timer: float = 0.0
var _aim_pitch: float = 0.0
var _ground_probe_timer: float = 0.0
var _ground_ahead_ok: bool = true

# Grappling & Fall State
var _grapple_anchor: Vector3 = Vector3.ZERO
var _grapple_elapsed: float = 0.0
var _grapple_fall_protection: float = 0.0
var _was_on_floor: bool = true
var _air_peak_y: float = 0.0
var _last_vertical_vel: float = 0.0
var _footstep_timer: float = 0.0


func configure(params: Dictionary) -> void:
	actor_id = str(params.get("actor_id", actor_id))
	actor_name = str(params.get("actor_name", actor_name))
	team = str(params.get("team", team))
	team_id = team_to_int(team)
	rig_variant = str(params.get("rig_variant", "soldier"))
	max_hp = float(params.get("max_hp", _GameConfig.BOT_MAX_HP))
	hp = max_hp
	is_network_proxy = bool(params.get("is_network_proxy", is_network_proxy))
	_nav = params.get("nav", _nav) as BotNavClass
	_destruction_damage_cb = params.get("destruction_damage_cb", _destruction_damage_cb)
	_launch_bomb_cb = params.get("launch_bomb_cb", _launch_bomb_cb)
	_respawn_provider_cb = params.get("respawn_provider_cb", _respawn_provider_cb)
	_can_launch_bomb_cb = params.get("can_launch_bomb_cb", _can_launch_bomb_cb)
	_host_damage_cb = params.get("host_damage_cb", _host_damage_cb)
	apply_difficulty(str(params.get("difficulty", "normal")))


func apply_difficulty(diff_key: String) -> void:
	_difficulty_key = diff_key
	var prof: Dictionary = _resolve_difficulty_profile(diff_key)
	_aim_spread = float(prof.get("aim_spread", 0.048))
	_reaction_time = float(prof.get("reaction_time", 0.32))
	_fire_burst_interval = float(prof.get("fire_burst_interval", 0.72))
	_damage_mult = float(prof.get("damage_mult", 0.90))
	_move_speed = float(prof.get("move_speed", 5.4))


func _resolve_difficulty_profile(diff_key: String) -> Dictionary:
	var key := diff_key.to_lower()
	if _GameConfig.DIFFICULTY_PROFILES.has(key):
		return _GameConfig.DIFFICULTY_PROFILES[key]
	match key:
		"tactical":
			return {
				"label": "战术",
				"aim_spread": 0.036,
				"reaction_time": 0.24,
				"fire_burst_interval": 0.58,
				"damage_mult": 1.0,
				"move_speed": 5.8,
			}
		"elite":
			return {
				"label": "精英",
				"aim_spread": 0.022,
				"reaction_time": 0.15,
				"fire_burst_interval": 0.42,
				"damage_mult": 1.15,
				"move_speed": 6.3,
			}
		_:
			return _GameConfig.DIFFICULTY_PROFILES["normal"]


func _ready() -> void:
	name = actor_id
	add_to_group("combatants")
	add_to_group("bots")

	collision_layer = _GameConfig.LAYER_BOT
	collision_mask = _GameConfig.MASK_BOT_COLLISION
	floor_max_angle = deg_to_rad(62.0)
	floor_snap_length = 0.48
	wall_min_slide_angle = deg_to_rad(12.0)

	_build_colliders()
	_build_rig()

	# Stagger per-bot scan/skill timers so bots never spike raycasts or bombs simultaneously
	_scan_timer = randf_range(0.05, 0.28)
	_bomb_cooldown = randf_range(9.0, 15.0)
	_grapple_cooldown = randf_range(10.0, 18.0)
	_strafe_dir = 1.0 if randf() < 0.5 else -1.0
	_stuck_last_pos = global_position
	_air_peak_y = global_position.y
	_sync_head_hitbox()


func _exit_tree() -> void:
	_target_actor = null
	_nav = null
	_destruction_damage_cb = Callable()
	_launch_bomb_cb = Callable()
	_respawn_provider_cb = Callable()
	_can_launch_bomb_cb = Callable()
	_host_damage_cb = Callable()
	_path_nodes.clear()
	if is_instance_valid(_rig):
		_rig.clear_grapple_line()


func _build_colliders() -> void:
	var cap := CapsuleShape3D.new()
	cap.radius = CAPSULE_RADIUS
	cap.height = CAPSULE_HEIGHT
	_body_shape = CollisionShape3D.new()
	_body_shape.name = "BodyCapsule"
	_body_shape.shape = cap
	_body_shape.position = Vector3(0.0, CAPSULE_HEIGHT * 0.5, 0.0)
	add_child(_body_shape)

	# Dedicated headshot hitbox on LAYER_BOT_HEAD synced to real Skeleton3D head bone each frame
	_head_body = StaticBody3D.new()
	_head_body.name = "HeadHitbox"
	_head_body.collision_layer = _GameConfig.LAYER_BOT_HEAD
	_head_body.collision_mask = 0
	_head_body.set_meta("bot_owner", self)
	_head_body.set_meta("owner_actor", self)
	_head_body.set_meta("is_head", true)
	_head_body.set_meta("is_headshot", true)
	add_child(_head_body)

	var sphere := SphereShape3D.new()
	sphere.radius = HEAD_SPHERE_RADIUS
	_head_shape = CollisionShape3D.new()
	_head_shape.name = "HeadSphere"
	_head_shape.shape = sphere
	_head_body.add_child(_head_shape)


func _build_rig() -> void:
	_rig = BotRigClass.new()
	_rig.name = "BotRig"
	_rig.setup(rig_variant, team, actor_name)
	add_child(_rig)
	_rig.update_health_bar(hp / maxf(max_hp, 1.0), false)


func _physics_process(delta: float) -> void:
	# Client proxy bots skip ALL local AI FSM/pathfinding and interpolate Host snapshots smoothly
	if is_network_proxy:
		_tick_network_proxy(delta)
		return

	if not _alive:
		_respawn_timer -= delta
		if _rig != null:
			_rig.update_animation(delta, Vector3.ZERO, true, false, false, true, 0.0)
		if _respawn_timer <= 0.0:
			_perform_respawn()
		return

	_state_timer += delta
	_time_since_saw_target += delta
	_bomb_cooldown = maxf(0.0, _bomb_cooldown - delta)
	_grapple_cooldown = maxf(0.0, _grapple_cooldown - delta)
	_shot_cooldown = maxf(0.0, _shot_cooldown - delta)
	_burst_pause_timer = maxf(0.0, _burst_pause_timer - delta)
	_repath_timer = maxf(0.0, _repath_timer - delta)
	_grapple_fall_protection = maxf(0.0, _grapple_fall_protection - delta)
	_unstuck_strafe_timer = maxf(0.0, _unstuck_strafe_timer - delta)

	# Out-of-bounds void recovery without fall damage (if somehow knocked below terrain mesh)
	if global_position.y < -12.0:
		velocity = Vector3.ZERO
		var safe_pos := Vector3(0.0, 0.5, 16.0)
		if _respawn_provider_cb.is_valid():
			var info: Variant = _respawn_provider_cb.call(team, self)
			if info is Dictionary:
				safe_pos = info.get("pos", safe_pos)
			elif info is Vector3:
				safe_pos = info
		global_position = safe_pos
		_clear_path()
		return

	if not combat_enabled:
		velocity.x = lerpf(velocity.x, 0.0, clampf(delta * 10.0, 0.0, 1.0))
		velocity.z = lerpf(velocity.z, 0.0, clampf(delta * 10.0, 0.0, 1.0))
		if not is_on_floor():
			velocity.y -= _GameConfig.GRAVITY * delta
		move_and_slide()
		_sync_head_hitbox()
		if _rig != null:
			_rig.update_animation(delta, Vector3.ZERO, is_on_floor(), false, false, false, 0.0)
		return

	# Staggered LOS target acquisition (0.18-0.26s to keep 7-bot physics raycast cost tiny)
	_scan_timer -= delta
	if _scan_timer <= 0.0:
		_scan_for_targets()
		_scan_timer = randf_range(0.18, 0.22) if _state == AIState.ENGAGE else randf_range(0.22, 0.28)

	var desired_horiz_vel := Vector3.ZERO
	var is_aiming := false

	match _state:
		AIState.PATROL:
			desired_horiz_vel = _tick_patrol(delta)
		AIState.ENGAGE:
			desired_horiz_vel = _tick_engage(delta)
			is_aiming = true
		AIState.ADVANCE:
			desired_horiz_vel = _tick_advance(delta)
			is_aiming = (_time_since_saw_target < 1.2)
		AIState.CLIMB_HIGH_GROUND:
			desired_horiz_vel = _tick_climb_high_ground(delta)
		AIState.GRAPPLE_ROOF:
			_tick_grapple_roof(delta)
		AIState.RETREAT:
			desired_horiz_vel = _tick_retreat(delta)

	if _state != AIState.GRAPPLE_ROOF:
		_apply_locomotion_physics(delta, desired_horiz_vel)

	_handle_fall_and_landing(delta)
	_sync_head_hitbox()
	_update_rig_visuals(delta, is_aiming)


# ---------------------------------------------------------------------------
# FSM States
# ---------------------------------------------------------------------------
func _tick_patrol(delta: float) -> Vector3:
	if _has_valid_target() and _time_since_saw_target < 0.35:
		_enter_state(AIState.ENGAGE)
		return Vector3.ZERO

	# Periodically consider grappling onto a nearby roof or climbing high ground
	if _state_timer > 4.5 and _grapple_cooldown <= 0.0 and randf() < delta * 0.22:
		if _try_start_grapple_roof():
			return Vector3.ZERO

	if not _has_active_path() and not _has_direct_goal:
		if randf() < 0.26 and _nav != null and not _nav.get_high_ground_nodes().is_empty():
			_enter_state(AIState.CLIMB_HIGH_GROUND)
			return Vector3.ZERO
		_pick_patrol_destination()

	var vel := _follow_path(delta, _move_speed * 0.86)
	if not _has_active_path() and not _has_direct_goal:
		_pick_patrol_destination()
	return vel


func _tick_engage(delta: float) -> Vector3:
	if hp <= max_hp * 0.28 and _state_timer > 0.6:
		_enter_state(AIState.RETREAT)
		return Vector3.ZERO

	var tgt := _get_valid_target()
	if tgt == null or not _is_actor_alive(tgt) or not _is_enemy(tgt):
		_target_actor = null
		if _has_last_known_target and _time_since_saw_target < 5.0:
			_enter_state(AIState.ADVANCE)
		else:
			_enter_state(AIState.PATROL)
		return Vector3.ZERO

	var target_eye := _get_actor_eye(tgt)
	var to_target := target_eye - get_eye_position()
	var dist := to_target.length()
	var horiz_dir := Vector3(to_target.x, 0.0, to_target.z)
	if horiz_dir.length_squared() > 0.001:
		horiz_dir = horiz_dir.normalized()

	# Smoothly aim body toward target
	_turn_toward(target_eye, delta, 10.5)
	_aim_pitch = clampf(asin(clampf(to_target.normalized().y, -0.9, 0.9)), -0.65, 0.65)

	var has_los := (_time_since_saw_target < 0.45)
	if has_los:
		_target_seen_duration += delta
		_last_known_target_pos = tgt.global_position
		_has_last_known_target = true
	else:
		# Target slipped behind cover — consider demolition bomb on their cover or advance!
		if _bomb_cooldown <= 0.0 and dist >= BOMB_MIN_RANGE and dist <= BOMB_MAX_RANGE and _time_since_saw_target < 1.3:
			if _try_fire_demolition_bomb(_last_known_target_pos + Vector3(0.0, 0.85, 0.0)):
				return Vector3.ZERO
		if _time_since_saw_target > 1.75:
			_enter_state(AIState.ADVANCE)
			return Vector3.ZERO

	# Straight-line Demolition Bomb skill (every 12-17s at 10-35m range)
	if _bomb_cooldown <= 0.0 and dist >= BOMB_MIN_RANGE and dist <= BOMB_MAX_RANGE and _target_seen_duration >= _reaction_time:
		if _try_fire_demolition_bomb(tgt.global_position + Vector3(0.0, 0.75, 0.0)):
			return Vector3.ZERO

	# Burst rifle fire once reaction time is met
	if has_los and _target_seen_duration >= _reaction_time:
		_tick_rifle_burst(target_eye)
	elif _time_since_saw_target < 1.0 and _target_seen_duration >= _reaction_time and randf() < delta * 1.4:
		# Shoot through destructible cover right where enemy disappeared!
		_tick_rifle_burst(_last_known_target_pos + Vector3(0.0, 1.15, 0.0))

	# Tactical combat strafing + optimal engagement distance
	_strafe_swap_timer -= delta
	if _strafe_swap_timer <= 0.0:
		_strafe_dir = -_strafe_dir
		_strafe_swap_timer = randf_range(1.0, 2.2)

	var right_vec := Vector3(-horiz_dir.z, 0.0, horiz_dir.x)
	var move_dir := right_vec * _strafe_dir
	if dist < 8.5:
		move_dir -= horiz_dir * 0.75
	elif dist > 32.0:
		move_dir += horiz_dir * 0.72
	elif dist > 20.0:
		move_dir += horiz_dir * 0.25

	if move_dir.length_squared() > 0.001:
		move_dir = move_dir.normalized()

	# Avoid strafing right off a rooftop ledge! (Throttled 0.18s probe instead of 60Hz raycast)
	_ground_probe_timer -= delta
	if _ground_probe_timer <= 0.0:
		_ground_probe_timer = 0.18
		_ground_ahead_ok = _has_ground_ahead(move_dir, 1.35)
	if not _ground_ahead_ok:
		_strafe_dir = -_strafe_dir
		_ground_ahead_ok = true
		move_dir = -move_dir * 0.5

	return move_dir * (_move_speed * 0.76)


func _tick_advance(delta: float) -> Vector3:
	if hp <= max_hp * 0.26:
		_enter_state(AIState.RETREAT)
		return Vector3.ZERO

	if _has_valid_target() and _time_since_saw_target < 0.35:
		_enter_state(AIState.ENGAGE)
		return Vector3.ZERO

	if not _has_last_known_target or _state_timer > 7.5:
		_enter_state(AIState.PATROL)
		return Vector3.ZERO

	# Check opportunistic rooftop grapple to gain high ground over target
	if _grapple_cooldown <= 0.0 and _state_timer > 1.5 and randf() < delta * 0.28:
		if _try_start_grapple_roof():
			return Vector3.ZERO

	if (not _has_active_path() and not _has_direct_goal) or _repath_timer <= 0.0:
		_repath_timer = 2.0
		var dest := _last_known_target_pos
		if _nav != null and not _nav.is_empty():
			var flank := _nav.find_flank_node(global_position, _last_known_target_pos)
			if not flank.is_empty() and randf() < 0.55:
				dest = flank["pos"]
		_set_destination(dest)

	var vel := _follow_path(delta, _move_speed * 1.05)
	if global_position.distance_to(_last_known_target_pos) < 3.2:
		_has_last_known_target = false
		_enter_state(AIState.PATROL)
	return vel


func _tick_climb_high_ground(delta: float) -> Vector3:
	if _has_valid_target() and _time_since_saw_target < 0.35:
		_enter_state(AIState.ENGAGE)
		return Vector3.ZERO

	if _grapple_cooldown <= 0.0 and randf() < delta * 0.45:
		if _try_start_grapple_roof():
			return Vector3.ZERO

	if not _has_active_path() and not _has_direct_goal:
		if _nav != null:
			var highs := _nav.get_high_ground_nodes()
			if not highs.is_empty():
				var picked: Dictionary = highs[randi() % highs.size()]
				_set_destination(picked["pos"])
			else:
				_enter_state(AIState.PATROL)
				return Vector3.ZERO
		else:
			_enter_state(AIState.PATROL)
			return Vector3.ZERO

	var vel := _follow_path(delta, _move_speed * 0.98)
	if not _has_active_path() and not _has_direct_goal:
		_enter_state(AIState.PATROL)
	elif _state_timer > 14.0:
		_enter_state(AIState.PATROL)
	return vel


func _tick_grapple_roof(delta: float) -> void:
	_grapple_elapsed += delta
	var to_anchor := _grapple_anchor - (global_position + Vector3(0.0, 1.1, 0.0))
	var dist := to_anchor.length()

	if _rig != null:
		_rig.set_grapple_line(_rig.get_muzzle_world_pos(), _grapple_anchor)

	_turn_toward(_grapple_anchor, delta, 12.0)

	# Finish grapple cleanly on arrival or safety timeout
	if dist < 2.2 or _grapple_elapsed > 3.1:
		var horiz := Vector3(to_anchor.x, 0.0, to_anchor.z)
		if horiz.length_squared() > 0.01:
			horiz = horiz.normalized()
		# Upward rooftop ledge mantle vault so bot clears the parapet cleanly!
		velocity = horiz * 5.2 + Vector3(0.0, 5.4, 0.0)
		_grapple_fall_protection = 2.6
		if _rig != null:
			_rig.clear_grapple_line()
		if _has_valid_target() and _time_since_saw_target < 1.2:
			_enter_state(AIState.ENGAGE)
		else:
			_enter_state(AIState.PATROL)
		return

	var pull_dir := to_anchor / maxf(dist, 0.001)
	var desired_vel := pull_dir * 21.5
	# Gentle extra upward lift while ascending over building eaves
	if _grapple_anchor.y > global_position.y + 1.0:
		desired_vel.y += 2.6
	velocity = velocity.lerp(desired_vel, clampf(delta * 12.0, 0.0, 1.0))
	move_and_slide()

	# If bot hit a wall obstacle mid-zip near the top, boost upward over the parapet
	if is_on_wall() and _grapple_elapsed > 0.35:
		velocity.y = maxf(velocity.y, 7.2)


func _tick_retreat(delta: float) -> Vector3:
	if _retreat_hold_timer > 0.0:
		_retreat_hold_timer -= delta
		# Subtle tactical catch-breath recovery behind cover (up to 45% HP)
		if hp < max_hp * 0.45 and _time_since_saw_target > 1.2:
			hp = minf(max_hp * 0.45, hp + 8.0 * delta)
			if _rig != null:
				_rig.update_health_bar(hp / maxf(max_hp, 1.0), false)
		var hold_tgt := _get_valid_target()
		if hold_tgt != null and _is_actor_alive(hold_tgt) and _is_enemy(hold_tgt) and _time_since_saw_target < 0.35:
			_turn_toward(_get_actor_eye(hold_tgt), delta, 9.0)
			if _target_seen_duration >= _reaction_time:
				_tick_rifle_burst(_get_actor_eye(hold_tgt))
		if _retreat_hold_timer <= 0.0:
			_enter_state(AIState.PATROL)
		return Vector3.ZERO

	if not _has_active_path() and not _has_direct_goal:
		var threat := _last_known_target_pos if _has_last_known_target else (global_position - global_transform.basis.z * 12.0)
		var live_tgt := _get_valid_target()
		if live_tgt != null and _is_actor_alive(live_tgt):
			threat = live_tgt.global_position
		var picked := _nav.find_retreat_node(global_position, threat) if _nav != null else {}
		if not picked.is_empty():
			_set_destination(picked["pos"])
		else:
			var away := global_position - threat
			away.y = 0.0
			away = away.normalized() if away.length_squared() > 0.01 else Vector3.BACK
			_direct_goal = _clamp_to_playable(global_position + away * 16.0)
			_has_direct_goal = true

	var vel := _follow_path(delta, _move_speed * 1.12)
	if (not _has_active_path() and not _has_direct_goal) or _state_timer > 5.5:
		_retreat_hold_timer = randf_range(2.2, 3.6)
	return vel


func _enter_state(new_state: AIState) -> void:
	if _state == AIState.GRAPPLE_ROOF and new_state != AIState.GRAPPLE_ROOF:
		if _rig != null:
			_rig.clear_grapple_line()
	_state = new_state
	_state_timer = 0.0
	_retreat_hold_timer = 0.0
	if new_state == AIState.ENGAGE:
		_clear_path()
		_strafe_swap_timer = randf_range(0.8, 1.8)
	elif new_state in [AIState.PATROL, AIState.ADVANCE, AIState.CLIMB_HIGH_GROUND, AIState.RETREAT]:
		_clear_path()


# ---------------------------------------------------------------------------
# Combat Actions: Rifle Burst, Straight-Line Demolition Bomb & Rooftop Grapple
# ---------------------------------------------------------------------------
func _tick_rifle_burst(target_world_pos: Vector3) -> void:
	if _shot_cooldown > 0.0:
		return
	if _burst_shots_left <= 0:
		if _burst_pause_timer > 0.0:
			return
		_burst_shots_left = randi_range(3, 5)

	_fire_rifle_shot(target_world_pos)
	_burst_shots_left -= 1
	_shot_cooldown = 0.11
	if _burst_shots_left <= 0:
		_burst_pause_timer = _fire_burst_interval * randf_range(0.82, 1.24)


func _fire_rifle_shot(target_world_pos: Vector3) -> void:
	var space := get_world_3d().direct_space_state
	if space == null:
		return

	var muzzle := get_muzzle_world_pos()
	var eye := get_eye_position()
	var base_dir := (target_world_pos - eye).normalized()
	var shot_dir := _apply_angular_spread(base_dir, _aim_spread)
	var range_m: float = float(_GameConfig.WEAPONS["rifle"].get("range", 180.0))
	var ray_end := eye + shot_dir * range_m

	var query := PhysicsRayQueryParameters3D.create(eye, ray_end, _GameConfig.MASK_BOT_SHOT)
	query.exclude = _get_self_exclude_rids()
	query.collide_with_areas = false
	query.collide_with_bodies = true

	var hit := space.intersect_ray(query)
	var hit_pos := ray_end
	var hit_normal := -shot_dir
	var hit_surface := "air"

	if not hit.is_empty():
		hit_pos = hit["position"]
		hit_normal = hit["normal"]
		var raw_collider: Variant = hit.get("collider", null)
		var shape_idx: int = int(hit.get("shape", 0))
		if is_instance_valid(raw_collider):
			hit_surface = _resolve_hit_and_apply_damage(raw_collider, shape_idx, hit_pos, hit_normal, shot_dir)

	if _rig != null:
		_rig.trigger_muzzle_flash()
	var ev := _events()
	if ev != null:
		ev.weapon_fired.emit(self, "rifle", muzzle, hit_pos, hit_normal, hit_surface)
		ev.sfx_requested.emit("rifle_fire", muzzle, -4.5, randf_range(0.93, 1.07))
	var net := _net()
	if net != null and net.is_host():
		net.broadcast_bullet_vfx(actor_id, muzzle, hit_pos, hit_normal, hit_surface, "rifle")


func _resolve_hit_and_apply_damage(
	collider_raw: Variant,
	shape_idx: int,
	hit_pos: Vector3,
	hit_normal: Vector3,
	shot_dir: Vector3
) -> String:
	if not is_instance_valid(collider_raw):
		return "concrete"

	# Check dedicated head hitbox or combatant body (ALWAYS check is_instance_valid before is/as!)
	var hit_actor: Node3D = null
	var is_head := false
	if collider_raw is Node:
		var cnode := collider_raw as Node
		if cnode.has_meta("bot_owner"):
			var owner_ref: Variant = cnode.get_meta("bot_owner")
			if is_instance_valid(owner_ref) and owner_ref is Node3D:
				hit_actor = owner_ref as Node3D
				is_head = bool(cnode.get_meta("is_head", false))
		elif cnode.has_meta("owner_actor"):
			var owner_ref: Variant = cnode.get_meta("owner_actor")
			if is_instance_valid(owner_ref) and owner_ref is Node3D:
				hit_actor = owner_ref as Node3D
				is_head = bool(cnode.get_meta("is_head", false))
		elif cnode is Node3D and cnode.has_method("take_damage"):
			hit_actor = cnode as Node3D

	if is_instance_valid(hit_actor) and hit_actor != self:
		if _is_enemy(hit_actor):
			var base_dmg := 10.5 * _damage_mult
			var final_dmg := base_dmg * (1.55 if is_head else 1.0)
			var net := _net()
			var is_remote_human := (net != null and net.is_host() and not hit_actor.is_in_group("bots") and not hit_actor.is_in_group("player"))
			if is_remote_human:
				var vic_id := str(hit_actor.get("actor_id")) if hit_actor.get("actor_id") != null else ""
				if _host_damage_cb.is_valid() and vic_id != "":
					_host_damage_cb.call(vic_id, final_dmg, "rifle", actor_id, actor_name, team, hit_pos, shot_dir * 4.5, is_head)
				elif hit_actor.has_method("apply_authoritative_damage"):
					hit_actor.call("apply_authoritative_damage", final_dmg, "rifle", actor_id, actor_name, hit_pos, shot_dir * 4.5, is_head)
				elif vic_id != "":
					net.request_damage(vic_id, final_dmg, "rifle", hit_pos, shot_dir * 4.5, is_head)
			elif hit_actor.has_method("take_damage"):
				hit_actor.take_damage(final_dmg, "rifle", actor_id, actor_name, hit_pos, shot_dir * 4.5, is_head)
			var ev_hit := _events()
			if ev_hit != null:
				ev_hit.impact_vfx_requested.emit(hit_pos, hit_normal, "armor", 0.9)
		return "armor"

	# Check destructible architecture / trees / props (LAYER_DESTRUCTIBLE)
	if is_instance_valid(collider_raw) and collider_raw is CollisionObject3D:
		var col_obj := collider_raw as CollisionObject3D
		if (col_obj.collision_layer & _GameConfig.LAYER_DESTRUCTIBLE) != 0:
			var wall_dmg: float = float(_GameConfig.WEAPONS["rifle"].get("wall_damage", 22.0))
			if _destruction_damage_cb.is_valid():
				_destruction_damage_cb.call(col_obj, shape_idx, wall_dmg, hit_pos, shot_dir, actor_id, actor_name, "rifle")
			elif col_obj.has_method("apply_damage"):
				col_obj.call("apply_damage", wall_dmg, hit_pos, shot_dir, actor_id, actor_name)
			var surf := str(col_obj.get_meta("surface_type", "brick")) if (is_instance_valid(col_obj) and col_obj.has_meta("surface_type")) else "brick"
			var ev_dest := _events()
			if ev_dest != null:
				ev_dest.impact_vfx_requested.emit(hit_pos, hit_normal, surf, 0.95)
			return surf
		if (col_obj.collision_layer & _GameConfig.LAYER_DEBRIS) != 0 and is_instance_valid(collider_raw) and collider_raw is RigidBody3D:
			var rb := collider_raw as RigidBody3D
			rb.apply_impulse(shot_dir * 28.0, hit_pos - rb.global_position)
			var ev_deb := _events()
			if ev_deb != null:
				ev_deb.impact_vfx_requested.emit(hit_pos, hit_normal, "concrete", 0.8)
			return "concrete"

	var ev_def := _events()
	if ev_def != null:
		ev_def.impact_vfx_requested.emit(hit_pos, hit_normal, "concrete", 0.85)
	return "concrete"


func _try_fire_demolition_bomb(aim_target_pos: Vector3) -> bool:
	var origin := get_eye_position() + (-global_transform.basis.z.normalized()) * 0.72
	var to_target := aim_target_pos - origin
	var dist := to_target.length()
	if dist < BOMB_MIN_RANGE or dist > BOMB_MAX_RANGE:
		return false

	# Safety check: verify at least 4.0m clearance in front of muzzle so bot never blows itself up
	var straight_dir := to_target / dist
	var space := get_world_3d().direct_space_state
	if space != null:
		var safe_query := PhysicsRayQueryParameters3D.create(origin, origin + straight_dir * 4.2, _GameConfig.MASK_SOLID_WORLD)
		safe_query.exclude = _get_self_exclude_rids()
		if not space.intersect_ray(safe_query).is_empty():
			return false

	# Consume squad-wide bomb slot ONLY once distance + muzzle clearance pass!
	if _can_launch_bomb_cb.is_valid() and not bool(_can_launch_bomb_cb.call()):
		return false

	_bomb_cooldown = randf_range(12.0, 17.0)
	var excludes := _get_self_exclude_rids()
	var ev := _events()

	if _launch_bomb_cb.is_valid():
		_launch_bomb_cb.call(origin, straight_dir, actor_id, actor_name, team, excludes)
	elif ev != null:
		# Graceful fallback if spawned in standalone test without SkillManager
		ev.bomb_launched.emit(origin, straight_dir, self)

	if ev != null:
		ev.sfx_requested.emit("bomb_launch", origin, -2.5, randf_range(0.95, 1.05))
	return true


func _try_start_grapple_roof() -> bool:
	if _nav == null or _grapple_cooldown > 0.0:
		return false
	var grapple_nodes := _nav.get_grapple_nodes()
	if grapple_nodes.is_empty():
		return false

	var space := get_world_3d().direct_space_state
	if space == null:
		return false

	var eye := get_eye_position()
	var candidates: Array[Vector3] = []
	for node in grapple_nodes:
		var pos: Vector3 = node["pos"]
		if pos.y < global_position.y + 3.2:
			continue
		var dist := eye.distance_to(pos)
		if dist < 8.5 or dist > GRAPPLE_MAX_RANGE:
			continue
		# Verify unobstructed clear-LOS grapple shot to rooftop anchor
		var aim_pt := pos + Vector3(0.0, 0.35, 0.0)
		var q := PhysicsRayQueryParameters3D.create(eye, aim_pt, _GameConfig.MASK_GRAPPLE)
		q.exclude = _get_self_exclude_rids()
		var hit := space.intersect_ray(q)
		if hit.is_empty() or (hit["position"] as Vector3).distance_to(aim_pt) < 2.8:
			candidates.append(aim_pt)

	if candidates.is_empty():
		return false

	_grapple_anchor = candidates[randi() % candidates.size()]
	_grapple_elapsed = 0.0
	_grapple_cooldown = randf_range(14.5, 22.0)
	_enter_state(AIState.GRAPPLE_ROOF)
	var ev := _events()
	if ev != null:
		ev.sfx_requested.emit("grapple_fire", global_position, -3.0, randf_range(0.95, 1.06))
		ev.grapple_fired.emit(get_muzzle_world_pos(), _grapple_anchor, true)
	return true


# ---------------------------------------------------------------------------
# Perception, Navigation & Multi-Story Traversal Physics
# ---------------------------------------------------------------------------
func _scan_for_targets() -> void:
	var tree := get_tree()
	if tree == null:
		return
	var space := get_world_3d().direct_space_state
	if space == null:
		return

	var my_eye := get_eye_position()
	var current_target := _get_valid_target()
	var best_enemy: Node3D = null
	var best_score: float = INF
	var combatants := tree.get_nodes_in_group("combatants")
	var scan_range_sq := SCAN_RANGE * SCAN_RANGE
	var candidates: Array = []

	for node in combatants:
		if not is_instance_valid(node) or not (node is Node3D) or node == self:
			continue
		var candidate := node as Node3D
		if not _is_actor_alive(candidate) or not _is_enemy(candidate):
			continue
		var d_sq := my_eye.distance_squared_to(candidate.global_position)
		if d_sq > scan_range_sq:
			continue
		var priority_score := d_sq - (360.0 if candidate == current_target else 0.0)
		candidates.append([priority_score, candidate])

	if candidates.size() > 4:
		candidates.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))

	var checked := 0
	var self_rids := _get_self_exclude_rids()
	for entry in candidates:
		if checked >= 4:
			break
		checked += 1
		var raw_cand: Variant = entry[1]
		if not is_instance_valid(raw_cand) or not (raw_cand is Node3D):
			continue
		var candidate: Node3D = raw_cand as Node3D
		var enemy_eye := _get_actor_eye(candidate)
		var dist := my_eye.distance_to(enemy_eye)
		if dist > SCAN_RANGE:
			continue

		var query := PhysicsRayQueryParameters3D.create(
			my_eye,
			enemy_eye,
			_GameConfig.LAYER_WORLD | _GameConfig.LAYER_DESTRUCTIBLE | _GameConfig.LAYER_PLAYER | _GameConfig.LAYER_BOT | _GameConfig.LAYER_BOT_HEAD
		)
		query.exclude = self_rids
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			continue

		var raw_hit_col: Variant = hit.get("collider", null)
		if not is_instance_valid(raw_hit_col):
			continue
		var hit_matches: bool = (raw_hit_col == candidate)
		if not hit_matches and raw_hit_col is Node:
			var cn := raw_hit_col as Node
			if cn.has_meta("bot_owner"):
				var bo: Variant = cn.get_meta("bot_owner")
				if is_instance_valid(bo) and bo == candidate:
					hit_matches = true
			if not hit_matches and cn.has_meta("owner_actor"):
				var oa: Variant = cn.get_meta("owner_actor")
				if is_instance_valid(oa) and oa == candidate:
					hit_matches = true
		if not hit_matches:
			continue

		# Prefer closer targets and sticky focus on current target
		var score := dist
		if candidate == current_target:
			score -= 6.0
		if score < best_score:
			best_score = score
			best_enemy = candidate

	if is_instance_valid(best_enemy):
		if best_enemy != current_target:
			_target_seen_duration = 0.0
		_target_actor = best_enemy
		_last_known_target_pos = best_enemy.global_position
		_has_last_known_target = true
		_time_since_saw_target = 0.0


func _pick_patrol_destination() -> void:
	if _nav != null and not _nav.is_empty():
		var kind_choices: Array[String] = ["", "plaza", "corridor", "classroom", "hall", "bridge", ""]
		var pick := _nav.get_random_node(kind_choices[randi() % kind_choices.size()])
		if not pick.is_empty():
			_set_destination(pick["pos"])
			return

	# Clean fallback when no nav graph has been injected yet
	var b := _GameConfig.PLAYABLE_BOUNDS
	var rx := randf_range(b.position.x + 12.0, b.position.x + b.size.x - 12.0)
	var rz := randf_range(b.position.y + 12.0, b.position.y + b.size.y - 12.0)
	_direct_goal = Vector3(rx, global_position.y, rz)
	_has_direct_goal = true


func _set_destination(world_goal: Vector3) -> void:
	_clear_path()
	if _nav != null and not _nav.is_empty():
		var start_id: Variant = _nav.find_nearest_node(global_position, 3.2)
		var goal_id: Variant = _nav.find_nearest_node(world_goal, 4.0)
		if start_id != null and goal_id != null:
			var nodes := _nav.find_path(start_id, goal_id)
			if not nodes.is_empty():
				_path_nodes = nodes
				_path_index = 0
				# Skip first waypoint if we are already standing right on it
				if _path_nodes.size() > 1 and global_position.distance_to(_path_nodes[0]["pos"]) < 1.8:
					_path_index = 1
				return
	_direct_goal = _clamp_to_playable(world_goal)
	_has_direct_goal = true


func _clear_path() -> void:
	_path_nodes.clear()
	_path_index = 0
	_has_direct_goal = false


func _has_active_path() -> bool:
	return _path_index < _path_nodes.size()


func _follow_path(delta: float, speed: float) -> Vector3:
	var wp: Vector3
	if _has_active_path():
		wp = _path_nodes[_path_index]["pos"]
		var horiz_dist := Vector2(wp.x - global_position.x, wp.z - global_position.z).length()
		var vert_dist := absf(wp.y - global_position.y)
		# Allow up to 3.0m vertical delta so bots walking across a -1.35m deep crater still clear plaza waypoints
		if horiz_dist < 1.45 and vert_dist < 3.0:
			_path_index += 1
			if not _has_active_path():
				return Vector3.ZERO
			wp = _path_nodes[_path_index]["pos"]
	elif _has_direct_goal:
		wp = _direct_goal
		if Vector2(wp.x - global_position.x, wp.z - global_position.z).length() < 1.6:
			_has_direct_goal = false
			return Vector3.ZERO
	else:
		return Vector3.ZERO

	var to_wp := wp - global_position
	var horiz := Vector3(to_wp.x, 0.0, to_wp.z)
	if horiz.length_squared() < 0.001:
		return Vector3.ZERO
	var dir := horiz.normalized()

	if _unstuck_strafe_timer > 0.0:
		var side := Vector3(-dir.z, 0.0, dir.x) * _unstuck_strafe_dir
		dir = (dir * 0.45 + side * 0.85).normalized()

	_turn_toward(wp, delta, 8.5)
	_aim_pitch = lerpf(_aim_pitch, 0.0, clampf(delta * 6.0, 0.0, 1.0))

	# Hop cleanly onto crater rims, rubble mounds, curbs, or ledges when waypoint sits higher ahead
	if is_on_floor() and to_wp.y > 0.35 and to_wp.y < 1.85 and horiz.length() < 3.4 and is_on_wall():
		velocity.y = _GameConfig.JUMP_VELOCITY * 0.90

	return dir * speed


func _apply_locomotion_physics(delta: float, desired_horiz_vel: Vector3) -> void:
	var accel := 22.0 if is_on_floor() else 7.0
	velocity.x = lerpf(velocity.x, desired_horiz_vel.x, clampf(delta * accel, 0.0, 1.0))
	velocity.z = lerpf(velocity.z, desired_horiz_vel.z, clampf(delta * accel, 0.0, 1.0))

	if not is_on_floor():
		velocity.y -= _GameConfig.GRAVITY * delta
	elif velocity.y < 0.0:
		velocity.y = -0.25

	# Smooth multi-story stair / crater-rim / collapsed-rubble step-up helper
	var desired_speed_sq := desired_horiz_vel.length_squared()
	var actual_horiz_speed_sq := velocity.x * velocity.x + velocity.z * velocity.z
	if is_on_floor() and desired_speed_sq > 0.25 and (is_on_wall() or actual_horiz_speed_sq < desired_speed_sq * 0.20):
		_try_step_up_stair(desired_horiz_vel.normalized(), delta)

	_last_vertical_vel = velocity.y
	move_and_slide()

	# Keep within playable campus boundaries
	var clamped := _clamp_to_playable(global_position)
	if clamped.x != global_position.x or clamped.z != global_position.z:
		global_position.x = clamped.x
		global_position.z = clamped.z

	# Periodic stuck detection & crater/rubble recovery (stuck-jump + repath if horiz displacement < 0.15m over 0.9s)
	_stuck_check_timer += delta
	if _stuck_check_timer >= 0.9:
		_stuck_check_timer = 0.0
		if desired_speed_sq > 0.25:
			var moved := Vector2(global_position.x - _stuck_last_pos.x, global_position.z - _stuck_last_pos.z).length()
			var stuck_threshold := 0.28 if desired_speed_sq > 9.0 else 0.15
			if moved < stuck_threshold:
				_stuck_strikes += 1
				_unstuck_strafe_dir = -_unstuck_strafe_dir
				_unstuck_strafe_timer = 0.72
				if is_on_floor():
					velocity.y = _GameConfig.JUMP_VELOCITY * 0.92
				if _stuck_strikes >= 2:
					_stuck_strikes = 0
					_clear_path()
					if _state == AIState.ENGAGE:
						_strafe_dir = -_strafe_dir
					else:
						_pick_patrol_destination()
			else:
				_stuck_strikes = 0
		_stuck_last_pos = global_position

	# Subtle spatial footsteps when moving on floor
	if is_on_floor() and Vector2(velocity.x, velocity.z).length() > 1.6:
		_footstep_timer -= delta
		if _footstep_timer <= 0.0:
			_footstep_timer = clampf(1.95 / maxf(Vector2(velocity.x, velocity.z).length(), 1.5), 0.28, 0.55)
			var ev_step := _events()
			if ev_step != null:
				ev_step.sfx_requested.emit("footstep", global_position, -14.0, randf_range(0.88, 1.12))


func _try_step_up_stair(move_dir: Vector3, delta: float) -> void:
	var motion := move_dir * maxf(_move_speed * delta, 0.24)
	if not test_move(global_transform, motion):
		return
	var raised := global_transform
	raised.origin.y += STAIR_STEP_HEIGHT
	if not test_move(raised, motion):
		# Verify a real stair/floor surface exists beneath the stepped-up position
		var space := get_world_3d().direct_space_state
		if space != null:
			var down_from := raised.origin + motion + Vector3(0.0, 0.05, 0.0)
			var down_to := down_from - Vector3(0.0, STAIR_STEP_HEIGHT + 0.15, 0.0)
			var q := PhysicsRayQueryParameters3D.create(down_from, down_to, _GameConfig.MASK_SOLID_WORLD)
			q.exclude = _get_self_exclude_rids()
			var hit := space.intersect_ray(q)
			if not hit.is_empty():
				var step_y: float = (hit["position"] as Vector3).y
				if step_y > global_position.y + 0.04 and step_y <= global_position.y + STAIR_STEP_HEIGHT + 0.04:
					global_position.y = step_y + 0.02


func _handle_fall_and_landing(_delta: float) -> void:
	var on_floor_now := is_on_floor()
	if not on_floor_now:
		if _was_on_floor:
			_air_peak_y = global_position.y
		else:
			_air_peak_y = maxf(_air_peak_y, global_position.y)
	elif not _was_on_floor:
		var fall_dist := _air_peak_y - global_position.y
		var impact_speed := absf(_last_vertical_vel)
		if is_instance_valid(_rig):
			_rig.notify_landed(impact_speed)
		# If a floor/wing collapsed underneath the bot (>2.5m drop), discard stale upper-floor waypoints immediately
		if fall_dist > 2.5 and _state != AIState.GRAPPLE_ROOF:
			_clear_path()
			if _state == AIState.CLIMB_HIGH_GROUND:
				_enter_state(AIState.PATROL)
		# Fall damage is disabled globally (0 HP loss from rooftop jumps or collapsed-building drops)
	_was_on_floor = on_floor_now


func _has_ground_ahead(dir: Vector3, probe_dist: float) -> bool:
	var space := get_world_3d().direct_space_state
	if space == null:
		return true
	var from_pt := global_position + dir * probe_dist + Vector3(0.0, 0.75, 0.0)
	# Probe 4.2m down so bots walk smoothly down into 0.5-1.35m craters while still avoiding 4.5m+ rooftop ledges
	var to_pt := from_pt - Vector3(0.0, 4.2, 0.0)
	var q := PhysicsRayQueryParameters3D.create(from_pt, to_pt, _GameConfig.MASK_SOLID_WORLD)
	q.exclude = _get_self_exclude_rids()
	return not space.intersect_ray(q).is_empty()


func _turn_toward(world_pos: Vector3, delta: float, turn_speed: float) -> void:
	var flat := world_pos - global_position
	flat.y = 0.0
	if flat.length_squared() < 0.0004:
		return
	var target_yaw := atan2(-flat.x, -flat.z)
	rotation.y = lerp_angle(rotation.y, target_yaw, clampf(delta * turn_speed, 0.0, 1.0))


func _sync_head_hitbox() -> void:
	if not _alive or not is_inside_tree() or not is_instance_valid(_head_body) or not _head_body.is_inside_tree():
		return
	var head_world := get_head_world_pos()
	_head_body.global_position = head_world


func _update_rig_visuals(delta: float, is_aiming: bool) -> void:
	if _rig == null:
		return
	var local_vel := global_transform.basis.inverse() * velocity
	_rig.update_animation(
		delta,
		local_vel,
		is_on_floor(),
		is_aiming,
		_state == AIState.GRAPPLE_ROOF,
		not _alive,
		_aim_pitch
	)


# ---------------------------------------------------------------------------
# Public Combatant Contract & Damage/Respawn Handling
# ---------------------------------------------------------------------------
func is_alive() -> bool:
	return _alive


func get_eye_position() -> Vector3:
	return global_position + Vector3(0.0, 1.56, 0.0)


func get_head_world_pos() -> Vector3:
	if _rig != null:
		return _rig.get_head_world_pos()
	return global_position + Vector3(0.0, 1.56, 0.0)


func get_muzzle_world_pos() -> Vector3:
	if _rig != null:
		return _rig.get_muzzle_world_pos()
	var fwd := -global_transform.basis.z.normalized() if is_inside_tree() else Vector3.FORWARD
	return global_position + Vector3(0.0, 1.32, 0.0) + fwd * 0.65


func get_state_name() -> String:
	match _state:
		AIState.PATROL:
			return "PATROL"
		AIState.ENGAGE:
			return "ENGAGE"
		AIState.ADVANCE:
			return "ADVANCE"
		AIState.CLIMB_HIGH_GROUND:
			return "CLIMB_HIGH_GROUND"
		AIState.GRAPPLE_ROOF:
			return "GRAPPLE_ROOF"
		AIState.RETREAT:
			return "RETREAT"
	return "PATROL"


func take_damage(
	amount: float,
	source: Variant = "rifle",
	attacker_id: Variant = "",
	attacker_name: String = "",
	hit_pos: Vector3 = Vector3.ZERO,
	impulse: Vector3 = Vector3.ZERO,
	is_headshot: bool = false
) -> bool:
	if not _alive or amount <= 0.0:
		return false

	# Normalize flexible caller arguments (handles bullets, bombs, headshots, AND Jolt debris crush)
	var weapon_id := "rifle"
	var atk_id_str := ""
	var atk_name_str := attacker_name
	var source_node: Node3D = null

	# ALWAYS call is_instance_valid() BEFORE `is Node3D` (Release build Object::is_class safety!)
	if is_instance_valid(source) and source is Node3D:
		source_node = source as Node3D
		if source_node.get("actor_id") != null:
			atk_id_str = str(source_node.get("actor_id"))
		if atk_name_str == "" and source_node.get("actor_name") != null:
			atk_name_str = str(source_node.get("actor_name"))
	elif typeof(source) != TYPE_OBJECT:
		weapon_id = str(source)

	if is_instance_valid(attacker_id) and attacker_id is Node3D:
		source_node = attacker_id as Node3D
		if source_node.get("actor_id") != null:
			atk_id_str = str(source_node.get("actor_id"))
		if atk_name_str == "" and source_node.get("actor_name") != null:
			atk_name_str = str(source_node.get("actor_name"))
	elif typeof(attacker_id) != TYPE_OBJECT and str(attacker_id) != "":
		atk_id_str = str(attacker_id)

	if not is_instance_valid(source_node) and atk_id_str != "":
		source_node = _find_combatant_by_id(atk_id_str)
	if not is_instance_valid(source_node):
		source_node = null

	if atk_name_str == "":
		if is_instance_valid(source_node) and source_node.get("actor_name") != null:
			atk_name_str = str(source_node.get("actor_name"))
		elif weapon_id in ["debris", "crush", "falling_debris"]:
			atk_name_str = "建筑坍塌"
		else:
			atk_name_str = atk_id_str if atk_id_str != "" else "未知"

	# Fall damage is disabled globally; gunfire, headshots, bombs, and debris crush deal full damage
	if weapon_id == "fall":
		return false

	# Client proxy bots NEVER mutate HP unilaterally — forward combat requests to Host authority!
	if is_network_proxy:
		var net_proxy := _net()
		if net_proxy != null and net_proxy.is_client():
			var proxy_debris := weapon_id in ["debris", "crush", "falling_debris"]
			if is_instance_valid(source_node) and source_node != self and not proxy_debris:
				if not _is_enemy(source_node):
					return false
			var proxy_hit_pos := hit_pos if hit_pos != Vector3.ZERO else (get_head_world_pos() if is_headshot else global_position + Vector3(0.0, 1.1, 0.0))
			if proxy_debris:
				net_proxy.request_debris_crush(actor_id, amount, atk_id_str, atk_name_str, proxy_hit_pos, impulse)
			else:
				net_proxy.request_damage(actor_id, amount, weapon_id, proxy_hit_pos, impulse, is_headshot)
		return false

	# Resolve peer metadata on Host if source_node wasn't passed or disconnected mid-flight
	var net_host := _net()
	var atk_peer_info: Dictionary = {}
	if net_host != null and net_host.is_host() and atk_id_str != "":
		atk_peer_info = net_host.get_peer_by_actor_id(atk_id_str)
		if atk_name_str == "" or atk_name_str == atk_id_str:
			if atk_peer_info.has("name"):
				atk_name_str = str(atk_peer_info["name"])

	# Prevent friendly fire in team modes (except self-explosion/debris crush!)
	var is_debris_crush := weapon_id in ["debris", "crush", "falling_debris"]
	if not is_debris_crush:
		if is_instance_valid(source_node) and source_node != self:
			if not _is_enemy(source_node):
				return false
		elif not atk_peer_info.is_empty():
			var my_norm := normalize_team(team)
			var peer_norm := normalize_team(atk_peer_info.get("team", "ffa"))
			if my_norm != "ffa" and peer_norm != "ffa" and my_norm == peer_norm:
				return false

	var actual_hit_pos := hit_pos if hit_pos != Vector3.ZERO else (get_head_world_pos() if is_headshot else global_position + Vector3(0.0, 1.1, 0.0))
	hp = maxf(0.0, hp - amount)

	# Knockback impulse from explosions / shotgun / falling debris
	if impulse.length_squared() > 0.01:
		var push := impulse * 0.22
		push.y = clampf(push.y, -4.0, 7.5)
		velocity += push.limit_length(12.0)

	if is_instance_valid(_rig):
		_rig.update_health_bar(hp / maxf(max_hp, 1.0), true)
		_rig.play_flinch(is_headshot or is_debris_crush or amount >= 34.0)

	var ev := _events()
	if ev != null:
		ev.actor_damaged.emit(self, amount, actual_hit_pos, source_node, weapon_id, is_headshot)
	if net_host != null and net_host.is_host():
		net_host.broadcast_actor_damaged(actor_id, amount, hp, max_hp, actual_hit_pos, atk_id_str, atk_name_str, weapon_id, is_headshot)

	# Alert AI immediately toward attacker when damaged!
	if is_instance_valid(source_node) and source_node != self and _is_enemy(source_node) and _is_actor_alive(source_node):
		_target_actor = source_node
		_last_known_target_pos = source_node.global_position
		_has_last_known_target = true
		_time_since_saw_target = minf(_time_since_saw_target, 0.5)
		if _state == AIState.PATROL or _state == AIState.CLIMB_HIGH_GROUND:
			_enter_state(AIState.ENGAGE)

	if hp <= 0.0:
		_die(atk_id_str, atk_name_str, source_node, weapon_id, is_headshot, is_debris_crush)
		return true

	if hp <= max_hp * 0.28 and _state != AIState.RETREAT and _state != AIState.GRAPPLE_ROOF:
		_enter_state(AIState.RETREAT)
	return false


func _die(
	atk_id: String,
	atk_name: String,
	source_node: Variant,
	weapon_id: String,
	is_headshot: bool,
	is_debris_crush: bool
) -> void:
	_alive = false
	deaths += 1
	_respawn_timer = RESPAWN_CORPSE_DURATION
	_target_actor = null
	_has_last_known_target = false
	velocity = Vector3.ZERO
	_clear_path()

	if is_instance_valid(_body_shape):
		_body_shape.set_deferred("disabled", true)
	if is_instance_valid(_head_shape):
		_head_shape.set_deferred("disabled", true)
	if is_instance_valid(_rig):
		_rig.set_dead(true)

	var killer_team_int := -1
	if is_instance_valid(source_node) and source_node.get("team") != null:
		killer_team_int = team_to_int(source_node.get("team"))
	elif atk_id != "":
		var net_lookup := _net()
		if net_lookup != null:
			var pinfo := net_lookup.get_peer_by_actor_id(atk_id)
			if not pinfo.is_empty():
				killer_team_int = team_to_int(pinfo.get("team", "ffa"))

	var weapon_label := _weapon_id_to_label(weapon_id, is_debris_crush)
	var ev := _events()
	if ev != null:
		ev.actor_killed.emit(actor_name, team_id, atk_name, killer_team_int, weapon_id, is_headshot, is_debris_crush)
		ev.killfeed_entry.emit(atk_name, actor_name, weapon_label, is_headshot, is_debris_crush)
		ev.sfx_requested.emit("debris_crush" if is_debris_crush else "actor_death", global_position, -2.0, randf_range(0.92, 1.08))
	var net_host := _net()
	if net_host != null and net_host.is_host():
		net_host.broadcast_actor_killed(actor_id, actor_name, team_id, atk_id, atk_name, killer_team_int, weapon_id, is_headshot, is_debris_crush)
	bot_died.emit(self, atk_id, atk_name, weapon_id, is_headshot, is_debris_crush)


func _perform_respawn() -> void:
	var spawn_pos := global_position
	var spawn_yaw := randf_range(-PI, PI)
	if _respawn_provider_cb.is_valid():
		var info: Variant = _respawn_provider_cb.call(team, self)
		if info is Dictionary:
			spawn_pos = info.get("pos", spawn_pos)
			spawn_yaw = float(info.get("yaw", spawn_yaw))
		elif info is Vector3:
			spawn_pos = info
	respawn(spawn_pos, spawn_yaw)


func respawn(spawn_pos: Vector3, spawn_yaw: float = 0.0) -> void:
	_alive = true
	hp = max_hp
	global_position = spawn_pos
	rotation = Vector3(0.0, spawn_yaw, 0.0)
	velocity = Vector3.ZERO
	_target_actor = null
	_has_last_known_target = false
	_time_since_saw_target = 99.0
	_target_seen_duration = 0.0
	_stuck_strikes = 0
	_stuck_last_pos = spawn_pos
	_air_peak_y = spawn_pos.y
	_was_on_floor = true
	_grapple_fall_protection = 1.5
	_bomb_cooldown = randf_range(6.0, 11.0)
	_grapple_cooldown = randf_range(8.0, 15.0)
	_burst_shots_left = 0
	_shot_cooldown = 0.0
	_burst_pause_timer = 0.0

	if is_instance_valid(_body_shape):
		_body_shape.set_deferred("disabled", false)
	if is_instance_valid(_head_shape):
		_head_shape.set_deferred("disabled", false)
	if is_instance_valid(_rig):
		_rig.reset_pose()
	_sync_head_hitbox()
	_enter_state(AIState.PATROL)


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
func _get_valid_target() -> Node3D:
	if is_instance_valid(_target_actor) and _target_actor is Node3D:
		return _target_actor as Node3D
	return null


func _has_valid_target() -> bool:
	var tgt := _get_valid_target()
	return tgt != null and _is_actor_alive(tgt) and _is_enemy(tgt)


func _is_actor_alive(actor: Variant) -> bool:
	if not is_instance_valid(actor) or not (actor is Node3D):
		return false
	var a := actor as Node3D
	if a.has_method("is_alive"):
		return bool(a.call("is_alive"))
	var hp_val: Variant = a.get("hp")
	if hp_val != null:
		return float(hp_val) > 0.0
	return true


func _get_actor_eye(actor: Variant) -> Vector3:
	if not is_instance_valid(actor) or not (actor is Node3D):
		return global_position + Vector3(0.0, 1.52, 0.0)
	var a := actor as Node3D
	if a.has_method("get_eye_position"):
		return a.call("get_eye_position") as Vector3
	return a.global_position + Vector3(0.0, 1.52, 0.0)


func _is_enemy(other: Variant) -> bool:
	if not is_instance_valid(other) or not (other is Node) or other == self:
		return false
	var o := other as Node
	var my_norm := normalize_team(team)
	var other_raw: Variant = o.get("team")
	if other_raw == null:
		other_raw = o.get("team_id")
	var other_norm := normalize_team(other_raw)
	if my_norm == "ffa" or other_norm == "ffa":
		return true
	return my_norm != other_norm


func _find_combatant_by_id(id_str: String) -> Node3D:
	var tree := get_tree()
	if tree == null:
		return null
	for n in tree.get_nodes_in_group("combatants"):
		if is_instance_valid(n) and n is Node3D and str(n.get("actor_id")) == id_str:
			return n as Node3D
	return null


func _get_self_exclude_rids() -> Array[RID]:
	var rids: Array[RID] = []
	if is_inside_tree():
		var my_rid := get_rid()
		if my_rid.is_valid():
			rids.append(my_rid)
	if is_instance_valid(_head_body) and _head_body.is_inside_tree():
		var head_rid := _head_body.get_rid()
		if head_rid.is_valid():
			rids.append(head_rid)
	return rids


func _apply_angular_spread(dir: Vector3, spread_rad: float) -> Vector3:
	var up_ref := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.96 else Vector3.RIGHT
	var right := dir.cross(up_ref).normalized()
	var up := right.cross(dir).normalized()
	var rx := randf_range(-spread_rad, spread_rad)
	var ry := randf_range(-spread_rad, spread_rad)
	return (dir + right * rx + up * ry).normalized()


func _clamp_to_playable(pos: Vector3) -> Vector3:
	var b := _GameConfig.PLAYABLE_BOUNDS
	return Vector3(
		clampf(pos.x, b.position.x + 2.0, b.position.x + b.size.x - 2.0),
		pos.y,
		clampf(pos.z, b.position.y + 2.0, b.position.y + b.size.y - 2.0)
	)


func _events() -> _GameEvents:
	if is_inside_tree():
		return get_node_or_null("/root/GameEvents") as _GameEvents
	return null


func _net() -> _NetworkManager:
	if is_inside_tree():
		return get_node_or_null("/root/NetworkManager") as _NetworkManager
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		var r := (ml as SceneTree).root
		if is_instance_valid(r):
			return r.get_node_or_null("NetworkManager") as _NetworkManager
	return null


# ---------------------------------------------------------------------------
# Multiplayer Host Snapshot Export & Client Proxy Interpolation
# ---------------------------------------------------------------------------
func get_network_snapshot() -> Dictionary:
	var is_grap := (_state == AIState.GRAPPLE_ROOF)
	var cur_pos := global_position if is_inside_tree() else position
	return {
		"id": actor_id,
		"name": actor_name,
		"team": team,
		"pos": cur_pos,
		"yaw": rotation.y,
		"pitch": _aim_pitch,
		"speed": Vector2(velocity.x, velocity.z).length(),
		"vel": velocity,
		"grounded": is_on_floor(),
		"aiming": _state == AIState.ENGAGE or (_state == AIState.ADVANCE and _time_since_saw_target < 1.2),
		"alive": _alive,
		"hp": hp,
		"max_hp": max_hp,
		"kills": kills,
		"deaths": deaths,
		"grappling": is_grap,
		"grapple_target": _grapple_anchor if is_grap else Vector3.ZERO,
	}


func apply_network_snapshot(snap: Dictionary) -> void:
	var fallback_pos := global_position if is_inside_tree() else position
	var snap_pos: Vector3 = snap.get("pos", fallback_pos) as Vector3
	var snap_yaw: float = float(snap.get("yaw", rotation.y))
	var snap_pitch: float = float(snap.get("pitch", 0.0))
	var snap_alive: bool = bool(snap.get("alive", true))
	var snap_hp: float = float(snap.get("hp", hp))
	var snap_max_hp: float = maxf(1.0, float(snap.get("max_hp", max_hp)))

	_net_target_pos = snap_pos
	_net_target_yaw = snap_yaw
	_net_target_pitch = snap_pitch
	_net_speed = float(snap.get("speed", 0.0))
	_net_grounded = bool(snap.get("grounded", true))
	_net_aiming = bool(snap.get("aiming", false))
	_net_grappling = bool(snap.get("grappling", false))
	_net_grapple_target = snap.get("grapple_target", Vector3.ZERO) as Vector3
	if snap.has("vel") and snap["vel"] is Vector3:
		_net_vel = snap["vel"] as Vector3
	else:
		# Reconstruct horizontal forward velocity from yaw + speed for crisp animation selection
		var fwd := Vector3(-sin(snap_yaw), 0.0, -cos(snap_yaw))
		_net_vel = fwd * _net_speed

	max_hp = snap_max_hp
	if snap.has("kills"):
		kills = int(snap["kills"])
	if snap.has("deaths"):
		deaths = int(snap["deaths"])

	# First snapshot snaps cleanly into place without flying across the campus from (0,0,0)
	if not _net_has_snapshot:
		_net_has_snapshot = true
		if is_inside_tree():
			global_position = snap_pos
		else:
			position = snap_pos
		rotation.y = snap_yaw
		_aim_pitch = snap_pitch
		hp = clampf(snap_hp, 0.0, max_hp)
		_alive = snap_alive
		if not _alive:
			if is_instance_valid(_body_shape):
				_body_shape.set_deferred("disabled", true)
			if is_instance_valid(_head_shape):
				_head_shape.set_deferred("disabled", true)
			if is_instance_valid(_rig):
				_rig.set_dead(true)
		elif is_instance_valid(_rig):
			_rig.update_health_bar(hp / max_hp, false)
		return

	var prev_alive := _alive
	var prev_hp := hp
	hp = clampf(snap_hp, 0.0, max_hp)

	if prev_alive and not snap_alive:
		_alive = false
		if is_instance_valid(_body_shape):
			_body_shape.set_deferred("disabled", true)
		if is_instance_valid(_head_shape):
			_head_shape.set_deferred("disabled", true)
		if is_instance_valid(_rig):
			_rig.set_dead(true)
	elif not prev_alive and snap_alive:
		# Host respawned this bot: snap cleanly to new spawn & re-enable hitboxes!
		_alive = true
		if is_inside_tree():
			global_position = snap_pos
		else:
			position = snap_pos
		rotation.y = snap_yaw
		_aim_pitch = snap_pitch
		if is_instance_valid(_body_shape):
			_body_shape.set_deferred("disabled", false)
		if is_instance_valid(_head_shape):
			_head_shape.set_deferred("disabled", false)
		if is_instance_valid(_rig):
			_rig.reset_pose()
			_rig.update_health_bar(hp / max_hp, false)
		_sync_head_hitbox()
	elif _alive and is_instance_valid(_rig):
		if absf(hp - prev_hp) > 0.1:
			_rig.update_health_bar(hp / max_hp, hp < prev_hp)


func _tick_network_proxy(delta: float) -> void:
	if not _alive:
		if is_instance_valid(_rig):
			_rig.update_animation(delta, Vector3.ZERO, true, false, false, true, 0.0)
		return

	if _net_has_snapshot:
		var dist_sq := global_position.distance_squared_to(_net_target_pos)
		if dist_sq > 100.0:
			global_position = _net_target_pos
		else:
			global_position = global_position.lerp(_net_target_pos, clampf(delta * 16.0, 0.0, 1.0))
		rotation.y = lerp_angle(rotation.y, _net_target_yaw, clampf(delta * 16.0, 0.0, 1.0))
		_aim_pitch = lerpf(_aim_pitch, _net_target_pitch, clampf(delta * 14.0, 0.0, 1.0))
		velocity = _net_vel

	if is_instance_valid(_rig):
		if _net_grappling and _net_grapple_target != Vector3.ZERO:
			_rig.set_grapple_line(_rig.get_muzzle_world_pos(), _net_grapple_target)
		else:
			_rig.clear_grapple_line()
		var local_vel := global_transform.basis.inverse() * _net_vel
		_rig.update_animation(delta, local_vel, _net_grounded, _net_aiming, _net_grappling, false, _aim_pitch)

	_sync_head_hitbox()


func apply_network_damage(
	amount: float,
	new_hp: float,
	new_max_hp: float,
	hit_pos: Vector3,
	attacker_id: String,
	_attacker_name: String,
	weapon_id: String,
	is_headshot: bool
) -> void:
	max_hp = maxf(1.0, new_max_hp)
	hp = clampf(new_hp, 0.0, max_hp)
	var is_debris := weapon_id in ["debris", "crush", "falling_debris"]
	if is_instance_valid(_rig):
		_rig.update_health_bar(hp / max_hp, true)
		_rig.play_flinch(is_headshot or is_debris or amount >= 34.0)
	var src_node: Node3D = _find_combatant_by_id(attacker_id) if attacker_id != "" else null
	var actual_hit_pos := hit_pos if hit_pos != Vector3.ZERO else (get_head_world_pos() if is_headshot else global_position + Vector3(0.0, 1.1, 0.0))
	var ev := _events()
	if ev != null:
		ev.actor_damaged.emit(self, amount, actual_hit_pos, src_node, weapon_id, is_headshot)


func apply_network_kill(
	_killer_id: String,
	_killer_name: String,
	_killer_team: int,
	_weapon_id: String,
	_is_headshot: bool,
	is_debris_crush: bool
) -> void:
	hp = 0.0
	if _alive:
		_alive = false
		deaths += 1
	if is_instance_valid(_body_shape):
		_body_shape.set_deferred("disabled", true)
	if is_instance_valid(_head_shape):
		_head_shape.set_deferred("disabled", true)
	if is_instance_valid(_rig):
		_rig.update_health_bar(0.0, true)
		_rig.set_dead(true)
	var ev := _events()
	if ev != null:
		ev.sfx_requested.emit("debris_crush" if is_debris_crush else "actor_death", global_position, -2.0, randf_range(0.92, 1.08))


func trigger_network_muzzle_flash() -> void:
	if is_instance_valid(_rig):
		_rig.trigger_muzzle_flash()


static func normalize_team(val: Variant) -> String:
	if val is int:
		if val == _GameConfig.TEAM_DEFENDERS:
			return "blue"
		if val == _GameConfig.TEAM_RAIDERS:
			return "red"
		return "ffa"
	var s := str(val).to_lower()
	if s in ["blue", "0", "defenders", "ustc", "ally"]:
		return "blue"
	if s in ["red", "1", "raiders", "enemy"]:
		return "red"
	return "ffa"


static func team_to_int(val: Variant) -> int:
	var norm := normalize_team(val)
	if norm == "blue":
		return _GameConfig.TEAM_DEFENDERS
	if norm == "red":
		return _GameConfig.TEAM_RAIDERS
	return -1


static func _weapon_id_to_label(weapon_id: String, is_debris_crush: bool) -> String:
	if is_debris_crush:
		return "🧱 建筑碎块砸杀"
	match weapon_id:
		"rifle":
			return "步枪"
		"sniper":
			return "狙击"
		"shotgun":
			return "狙击"
		"bomb", "demolition_bomb", "rocket":
			return "💥 直线爆破"
		"fall":
			return "高空坠落"
		_:
			return weapon_id

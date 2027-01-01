class_name SkillManager
extends Node3D
## Arcane / Quantum Magic Demolition Skill Controller (Input: Q toggles Magic Channeling State ONLY).
## CRITICAL USER CONTRACT:
##   - Expressed purely through MAGIC (NO bazooka / metal weapon!).
##   - Pressing Q toggles is_skill_equipped ON/OFF — NEVER casts an orb immediately!
##   - When is_skill_equipped == true:
##       * Both 2-Bone IK FPS gloved hands enter arcane channeling stance with floating magic orb & rune rings!
##       * LMB (fire) thrusts palms forward casting a STRAIGHT-LINE ZERO-DROP Arcane Energy Orb (40 m/s, gravity = 0)
##         with surgical 3.8m blast power!
##       * RMB (aim) enters Magic Focus Zoom (FOV 75° -> 52°) + projects a delicate translucent Arcane Energy
##         Sightline & Rotating Floating Arcane Targeting Ring at the exact impact point (ZERO obstruction)!
##       * Pressing Q again, 1/2, or Mouse Wheel exits Magic State smoothly back to weapons.

const _GameConfig := preload("res://scripts/core/game_config.gd")
const StraightBombScript := preload("res://scripts/player/straight_bomb_projectile.gd")

const SIGHT_MAX_RANGE: float = 160.0
const AUTO_UNEQUIP_DELAY: float = 0.20
const AUTO_UNEQUIP_DELAY_WALL: float = 0.16
const SHOT_INTERVAL: float = 0.42

var is_skill_equipped: bool = false
var is_wall_equipped: bool = false
var wall_is_horizontal: bool = false
var last_deployed_pitch_rad: float = 0.0
var max_charges: int = int(_GameConfig.BOMB_SKILL.get("max_charges", 2))
var charges: int = int(_GameConfig.BOMB_SKILL.get("max_charges", 2))
var cooldown_duration: float = float(_GameConfig.BOMB_SKILL.get("cooldown", 7.0))
var recharge_timer: float = 0.0

var barrier_max_charges: int = int(_GameConfig.BARRIER_SKILL.get("max_charges", 2))
var barrier_charges: int = int(_GameConfig.BARRIER_SKILL.get("max_charges", 2))
var barrier_cooldown_duration: float = float(_GameConfig.BARRIER_SKILL.get("cooldown", 9.0))
var barrier_recharge_timer: float = 0.0

var _player: CharacterBody3D = null
var _weapon_manager: Node3D = null
var _base_bomb_cooldown: float = float(_GameConfig.BOMB_SKILL.get("cooldown", 7.0))
var _base_barrier_cooldown: float = float(_GameConfig.BARRIER_SKILL.get("cooldown", 9.0))
var _sandbox_mode: bool = false
var _bomb_recharge_rate_scale: float = 1.0
var _fire_cooldown: float = 0.0
var _auto_unequip_timer: float = -1.0
var _wall_auto_unequip_timer: float = -1.0
var _last_charge_emit_ratio: float = -1.0
var _last_channel_active: bool = false
var _last_channel_aiming: bool = false
var _wall_seq: int = 0
var _barrier_cast_cooldown: float = 0.0
var _last_barrier_emit_charges: int = -1
var _last_barrier_emit_cd: float = -1.0

# Holographic 3D Wall Placement Preview Rig (active when is_wall_equipped == true!)
var _wall_preview_root: Node3D = null
var _wall_preview_mesh: MeshInstance3D = null
var _wall_preview_mat: ShaderMaterial = null
var _last_wall_placement: Dictionary = {}

# Delicate Shimmering Arcane Sightline + Rotating Translucent Arcane Targeting Sigil Ring
var _sight_root: Node3D = null
var _sight_beam: MeshInstance3D = null
var _sight_beam_cyl: CylinderMesh = null
var _sight_beam_mat: ShaderMaterial = null
var _target_sigil: MeshInstance3D = null
var _target_sigil_mat: ShaderMaterial = null
var _target_light: OmniLight3D = null
var _last_aim_point: Vector3 = Vector3.ZERO
var _last_aim_distance: float = 0.0


func _events() -> Node:
	return get_node_or_null("/root/GameEvents")


func _net() -> Node:
	return get_node_or_null("/root/NetworkManager")


func setup(player: CharacterBody3D, weapon_manager: Node3D) -> void:
	_player = player
	_weapon_manager = weapon_manager
	max_charges = int(_GameConfig.BOMB_SKILL.get("max_charges", 2))
	charges = clampi(charges, 0, max_charges)
	_base_bomb_cooldown = float(_GameConfig.BOMB_SKILL.get("cooldown", 7.0))
	cooldown_duration = 2.5 if _sandbox_mode else _base_bomb_cooldown
	barrier_max_charges = int(_GameConfig.BARRIER_SKILL.get("max_charges", 2))
	barrier_charges = clampi(barrier_charges, 0, barrier_max_charges)
	_base_barrier_cooldown = float(_GameConfig.BARRIER_SKILL.get("cooldown", 9.0))
	barrier_cooldown_duration = 2.5 if _sandbox_mode else _base_barrier_cooldown
	_build_arcane_targeting_rig()
	_build_wall_preview_rig()
	_emit_charges_update(true)
	_emit_barrier_charges_update(true)


func _exit_tree() -> void:
	_emit_channel_state(false, false)
	if is_wall_equipped:
		is_wall_equipped = false
		var ev := _events()
		if ev != null and ev.has_signal("barrier_equip_toggled"):
			ev.emit_signal("barrier_equip_toggled", false)


func _build_wall_preview_rig() -> void:
	if _wall_preview_root != null and is_instance_valid(_wall_preview_root):
		return
	_wall_preview_root = Node3D.new()
	_wall_preview_root.name = "BarrierWallPreviewRig"
	_wall_preview_root.top_level = true
	_wall_preview_root.visible = false
	add_child(_wall_preview_root)

	var wall_w: float = float(_GameConfig.BARRIER_SKILL.get("width", 3.78))
	var wall_h: float = float(_GameConfig.BARRIER_SKILL.get("height", 2.72))
	var wall_t: float = float(_GameConfig.BARRIER_SKILL.get("thickness", 0.34))

	_wall_preview_mesh = MeshInstance3D.new()
	_wall_preview_mesh.name = "BarrierPreviewHolo"
	var bm := BoxMesh.new()
	bm.size = Vector3(wall_w, wall_h, wall_t)
	_wall_preview_mesh.mesh = bm
	_wall_preview_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var holo_shader := Shader.new()
	holo_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

uniform vec3 holo_color : source_color = vec3(0.32, 0.86, 1.0);
uniform float holo_alpha : hint_range(0.0, 1.0) = 0.042;

void fragment() {
	vec2 g = fract(UV * vec2(9.0, 8.0));
	float grid_x = step(g.x, 0.024) + step(0.976, g.x);
	float grid_y = step(g.y, 0.024) + step(0.976, g.y);
	float grid = clamp(grid_x + grid_y, 0.0, 1.0);
	float edge = clamp(step(UV.x, 0.022) + step(0.978, UV.x) + step(UV.y, 0.026) + step(0.974, UV.y), 0.0, 1.0);
	float scan = (1.0 - smoothstep(0.0, 0.08, abs(fract(UV.y - TIME * 0.65) - 0.5))) * 0.65;
	float pulse = 0.88 + 0.12 * sin(TIME * 5.2);
	vec3 col = holo_color * (1.20 + edge * 1.15 + grid * 0.35 + scan * 0.90) * pulse;
	ALBEDO = col;
	ALPHA = clamp(holo_alpha + grid * 0.045 + scan * 0.085 + edge * 0.34, 0.02, 0.42);
}
"""
	_wall_preview_mat = ShaderMaterial.new()
	_wall_preview_mat.shader = holo_shader
	_wall_preview_mesh.material_override = _wall_preview_mat
	_wall_preview_root.add_child(_wall_preview_mesh)


func _build_arcane_targeting_rig() -> void:
	if _sight_root != null and is_instance_valid(_sight_root):
		return

	_sight_root = Node3D.new()
	_sight_root.name = "ArcaneTargetingRig"
	_sight_root.top_level = true
	_sight_root.visible = false
	add_child(_sight_root)

	# Delicate shimmering translucent cyan-gold arcane energy sightline (non-obstructive!)
	_sight_beam = MeshInstance3D.new()
	_sight_beam.name = "ArcaneEnergyLine"
	_sight_beam_cyl = CylinderMesh.new()
	_sight_beam_cyl.top_radius = 0.005
	_sight_beam_cyl.bottom_radius = 0.005
	_sight_beam_cyl.height = 1.0
	_sight_beam_cyl.radial_segments = 8
	_sight_beam.mesh = _sight_beam_cyl
	_sight_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var beam_shader := Shader.new()
	beam_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

uniform vec3 color_a : source_color = vec3(0.28, 0.90, 1.0);
uniform vec3 color_b : source_color = vec3(1.0, 0.80, 0.34);
uniform float intensity = 0.65;

void fragment() {
	float pulse = sin(UV.y * 55.0 - TIME * 16.0) * 0.5 + 0.5;
	float edge_fade = smoothstep(0.0, 0.08, UV.y) * (1.0 - smoothstep(0.92, 1.0, UV.y));
	vec3 col = mix(color_a, color_b, pulse * 0.45);
	ALBEDO = col * (1.8 + pulse * 1.4);
	ALPHA = (0.35 + 0.65 * pulse) * intensity * edge_fade;
}
"""
	_sight_beam_mat = ShaderMaterial.new()
	_sight_beam_mat.shader = beam_shader
	_sight_beam.material_override = _sight_beam_mat
	_sight_root.add_child(_sight_beam)

	# Floating rotating translucent Arcane Targeting Sigil Ring at exact impact surface!
	_target_sigil = MeshInstance3D.new()
	_target_sigil.name = "ArcaneTargetSigil"
	var quad := QuadMesh.new()
	quad.size = Vector2(0.82, 0.82)
	_target_sigil.mesh = quad
	_target_sigil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var sigil_shader := Shader.new()
	sigil_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

uniform vec3 sigil_cyan : source_color = vec3(0.30, 0.92, 1.0);
uniform vec3 sigil_gold : source_color = vec3(1.0, 0.82, 0.36);
uniform float focus_alpha = 0.85;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float ang = atan(p.y, p.x);
	float outer = 1.0 - smoothstep(0.008, 0.032, abs(r - 0.86));
	float inner = 1.0 - smoothstep(0.007, 0.025, abs(r - 0.56));
	float runes = step(0.45, sin((ang + TIME * 2.4) * 16.0)) * (1.0 - smoothstep(0.012, 0.055, abs(r - 0.71)));
	float diamond = 1.0 - smoothstep(0.006, 0.022, abs((abs(p.x) + abs(p.y)) - 0.56));
	float center_dot = 1.0 - smoothstep(0.03, 0.09, r);
	float mask = clamp(outer + inner * 0.85 + runes * 0.75 + diamond * 0.65 + center_dot, 0.0, 1.0);
	mask *= (1.0 - smoothstep(0.92, 1.0, r));
	vec3 col = mix(sigil_cyan, sigil_gold, clamp(inner + center_dot + diamond * 0.6, 0.0, 1.0));
	ALBEDO = col * 2.6;
	ALPHA = mask * focus_alpha;
}
"""
	_target_sigil_mat = ShaderMaterial.new()
	_target_sigil_mat.shader = sigil_shader
	_target_sigil.material_override = _target_sigil_mat
	_sight_root.add_child(_target_sigil)

	_target_light = OmniLight3D.new()
	_target_light.light_color = Color(0.36, 0.88, 1.0)
	_target_light.light_energy = 1.4
	_target_light.omni_range = 3.0
	_target_light.shadow_enabled = false
	_target_sigil.add_child(_target_light)


func get_recharge_ratio() -> float:
	if charges >= max_charges:
		return 1.0
	if cooldown_duration <= 0.001:
		return 1.0
	return clampf(recharge_timer / cooldown_duration, 0.0, 1.0)


func get_last_aim_distance() -> float:
	return _last_aim_distance


func get_barrier_cooldown_remaining() -> float:
	if barrier_charges >= barrier_max_charges:
		return 0.0
	return maxf(0.0, barrier_cooldown_duration - barrier_recharge_timer)


func set_sandbox_mode(enabled: bool) -> void:
	_sandbox_mode = enabled
	cooldown_duration = 2.5 if enabled else _base_bomb_cooldown
	barrier_cooldown_duration = 2.5 if enabled else _base_barrier_cooldown
	if charges < max_charges and recharge_timer >= cooldown_duration:
		charges = mini(charges + 1, max_charges)
		recharge_timer = 0.0 if charges >= max_charges else clampf(recharge_timer - cooldown_duration, 0.0, maxf(0.0, cooldown_duration - 0.01))
	if barrier_charges < barrier_max_charges and barrier_recharge_timer >= barrier_cooldown_duration:
		barrier_charges = mini(barrier_charges + 1, barrier_max_charges)
		barrier_recharge_timer = 0.0 if barrier_charges >= barrier_max_charges else clampf(barrier_recharge_timer - barrier_cooldown_duration, 0.0, maxf(0.0, barrier_cooldown_duration - 0.01))
	_emit_charges_update(true)
	_emit_barrier_charges_update(true)


func apply_overclock_buff(active: bool) -> void:
	if active:
		charges = mini(max_charges, charges + 1)
		if charges >= max_charges:
			recharge_timer = 0.0
		_bomb_recharge_rate_scale = 2.5
	else:
		_bomb_recharge_rate_scale = 1.0
	_emit_charges_update(true)


func update_skill(delta: float, cam: Camera3D, is_ads: bool, is_alive: bool) -> void:
	if _fire_cooldown > 0.0:
		_fire_cooldown = maxf(0.0, _fire_cooldown - delta)
	if _barrier_cast_cooldown > 0.0:
		_barrier_cast_cooldown = maxf(0.0, _barrier_cast_cooldown - delta)

	# Recharge Arcane Blast charges continuously up to max_charges
	if charges < max_charges:
		recharge_timer += delta * _bomb_recharge_rate_scale
		if recharge_timer >= cooldown_duration:
			recharge_timer -= cooldown_duration
			charges = mini(charges + 1, max_charges)
			if charges >= max_charges:
				recharge_timer = 0.0
			var ev := _events()
			if ev != null:
				ev.emit_signal("sfx_requested", "magic_equip", _player.global_position if is_instance_valid(_player) else Vector3.ZERO, -5.0, 1.18)
			_emit_charges_update(true)
		else:
			_emit_charges_update(false)

	# Recharge Barrier Wall charges continuously up to barrier_max_charges
	if barrier_charges < barrier_max_charges:
		barrier_recharge_timer += delta
		if barrier_recharge_timer >= barrier_cooldown_duration:
			barrier_recharge_timer -= barrier_cooldown_duration
			barrier_charges = mini(barrier_charges + 1, barrier_max_charges)
			if barrier_charges >= barrier_max_charges:
				barrier_recharge_timer = 0.0
			var ev_b := _events()
			if ev_b != null:
				ev_b.emit_signal("sfx_requested", "magic_equip", _player.global_position if is_instance_valid(_player) else Vector3.ZERO, -6.0, 1.24)
			_emit_barrier_charges_update(true)
		else:
			_emit_barrier_charges_update(false)

	# Always auto-return smoothly to the active firearm after EVERY skill cast!
	if _auto_unequip_timer > 0.0:
		_auto_unequip_timer -= delta
		if _auto_unequip_timer <= 0.0:
			_auto_unequip_timer = -1.0
			if is_skill_equipped:
				set_skill_equipped(false)

	if _wall_auto_unequip_timer > 0.0:
		_wall_auto_unequip_timer -= delta
		if _wall_auto_unequip_timer <= 0.0:
			_wall_auto_unequip_timer = -1.0
			if is_wall_equipped:
				set_wall_equipped(false)

	_emit_channel_state(is_skill_equipped and is_alive, is_skill_equipped and is_alive and is_ads)
	_update_arcane_targeting(cam, is_ads, is_alive)
	_update_wall_preview(cam, is_ads, is_alive)


## Exact Q key action: toggles Arcane Bomb Ready State ON/OFF — NEVER casts immediately!
func toggle_skill_equip() -> bool:
	return set_skill_equipped(not is_skill_equipped)


func set_skill_equipped(equipped: bool) -> bool:
	if is_skill_equipped == equipped:
		return is_skill_equipped
	if equipped and is_wall_equipped:
		set_wall_equipped(false)
	is_skill_equipped = equipped
	_auto_unequip_timer = -1.0

	if not is_skill_equipped and _sight_root != null:
		_sight_root.visible = false

	if is_instance_valid(_weapon_manager):
		_weapon_manager.call("set_skill_equipped_visual", is_skill_equipped or is_wall_equipped)
		if _weapon_manager.has_method("set_wall_preview_visual"):
			_weapon_manager.call("set_wall_preview_visual", is_wall_equipped)

	var ev := _events()
	if ev != null:
		ev.emit_signal("skill_equip_toggled", is_skill_equipped)
	_emit_charges_update(true)
	_emit_channel_state(is_skill_equipped, false)
	if ev != null:
		ev.emit_signal(
			"sfx_requested",
			"magic_equip" if is_skill_equipped else "skill_toggle",
			_player.global_position if is_instance_valid(_player) else Vector3.ZERO,
			3.5 if is_skill_equipped else -3.5,
			1.02 if is_skill_equipped else 0.88
		)
		ev.emit_signal("qa_event_logged", "skill_equip_toggled", {
			"equipped": is_skill_equipped,
			"charges": charges,
			"max_charges": max_charges,
		})
	return is_skill_equipped


## Exact F key action: toggles Barrier Wall Ready / Placement Preview State ON/OFF — NEVER spawns immediately!
func toggle_wall_equip() -> bool:
	return set_wall_equipped(not is_wall_equipped)


func set_wall_equipped(equipped: bool) -> bool:
	if is_wall_equipped == equipped:
		return is_wall_equipped
	if equipped and is_skill_equipped:
		set_skill_equipped(false)
	is_wall_equipped = equipped
	_wall_auto_unequip_timer = -1.0

	# ALWAYS reset Barrier Wall orientation to Vertical ("竖直") on every fresh activation — NEVER remember prior Horizontal!
	if is_wall_equipped:
		wall_is_horizontal = false
		if is_instance_valid(_weapon_manager) and _weapon_manager.has_method("set_wall_horizontal_visual"):
			_weapon_manager.call("set_wall_horizontal_visual", false)

	if not is_wall_equipped and _wall_preview_root != null:
		_wall_preview_root.visible = false

	if is_instance_valid(_weapon_manager):
		_weapon_manager.call("set_skill_equipped_visual", is_skill_equipped or is_wall_equipped)
		if _weapon_manager.has_method("set_wall_preview_visual"):
			_weapon_manager.call("set_wall_preview_visual", is_wall_equipped)

	var ev := _events()
	if ev != null:
		if ev.has_signal("barrier_equip_toggled"):
			ev.emit_signal("barrier_equip_toggled", is_wall_equipped)
		if ev.has_signal("barrier_preview_updated") and not is_wall_equipped:
			ev.emit_signal("barrier_preview_updated", false, "", 0.0, 0.0)
		ev.emit_signal(
			"sfx_requested",
			"wall_equip" if is_wall_equipped else "skill_toggle",
			_player.global_position if is_instance_valid(_player) else Vector3.ZERO,
			0.5 if is_wall_equipped else -3.5,
			1.04 if is_wall_equipped else 0.86
		)
	_emit_barrier_charges_update(true)
	return is_wall_equipped


## Exact RMB action while Barrier Wall Preview is active: toggles strictly between Vertical (0°) and Horizontal (-90°)!
func toggle_wall_orientation() -> bool:
	return set_wall_horizontal(not wall_is_horizontal)


func set_wall_horizontal(horizontal: bool) -> bool:
	if wall_is_horizontal == horizontal:
		return wall_is_horizontal
	wall_is_horizontal = horizontal
	if _weapon_manager != null and _weapon_manager.has_method("set_wall_horizontal_visual"):
		_weapon_manager.call("set_wall_horizontal_visual", wall_is_horizontal)
	var ev := _events()
	if ev != null:
		ev.emit_signal(
			"sfx_requested",
			"skill_toggle",
			_player.global_position if is_instance_valid(_player) else Vector3.ZERO,
			-3.0,
			1.26 if wall_is_horizontal else 0.94
		)
		ev.emit_signal("qa_event_logged", "barrier_orientation_toggled", {
			"horizontal": wall_is_horizontal,
			"mode_label": "水平" if wall_is_horizontal else "竖直",
		})
	return wall_is_horizontal


func is_any_skill_equipped() -> bool:
	return is_skill_equipped or is_wall_equipped


func force_unequip() -> void:
	if is_skill_equipped:
		set_skill_equipped(false)
	if is_wall_equipped:
		set_wall_equipped(false)


## Exact LMB action while Magic State is active: palm-thrust casts Straight-Line Arcane Energy Orb!
func try_launch_bomb(cam: Camera3D, cast_origin_world_pos: Vector3) -> bool:
	if not is_skill_equipped or not is_instance_valid(_player) or not is_instance_valid(cam):
		return false
	if _fire_cooldown > 0.0:
		return false
	var ev := _events()
	if charges <= 0:
		if ev != null:
			ev.emit_signal("sfx_requested", "empty_click", _player.global_position, -4.0, 0.85)
		return false

	# Crosshair convergence raycast so straight-line arcane orb hits dead-on to reticle!
	var cam_origin: Vector3 = cam.global_position
	var cam_fwd: Vector3 = -cam.global_basis.z
	var hit_info := _raycast_aim_point(cam_origin, cam_fwd)
	var target_pos: Vector3 = hit_info["position"]

	# Point-blank safety so close wall breaches never clip past thin masonry
	var spawn_origin: Vector3 = cast_origin_world_pos
	if hit_info["hit"] and cam_origin.distance_to(target_pos) < 1.8:
		spawn_origin = cam_origin + cam_fwd * 0.42
	elif spawn_origin.distance_to(cam_origin) > 1.8:
		spawn_origin = cam_origin + cam_fwd * 0.65 - cam.global_basis.y * 0.08

	var straight_dir: Vector3 = (target_pos - spawn_origin).normalized()
	if straight_dir.dot(cam_fwd) < 0.25:
		straight_dir = cam_fwd

	var world_parent: Node = _player.get_parent()
	if world_parent == null:
		world_parent = get_tree().current_scene

	var actor_id: String = str(_player.get("actor_id"))
	var actor_name: String = str(_player.get("actor_name"))
	var team_str: String = str(_player.get("team"))
	var exclude_list: Array = [_player.get_rid()]
	var orb_seed: int = int((Time.get_ticks_usec() ^ randi()) & 0x7FFFFFFF)
	if orb_seed == 0:
		orb_seed = 1958

	var orb: Node3D = StraightBombScript.spawn_straight_bomb(
		world_parent,
		spawn_origin,
		straight_dir,
		actor_id,
		actor_name,
		team_str,
		exclude_list,
		_player,
		orb_seed,
		false
	)
	if orb == null:
		return false

	if _player.has_method("notify_local_fired"):
		_player.call("notify_local_fired")

	var net := _net()
	if is_instance_valid(net) and bool(net.call("is_multiplayer")):
		net.call("broadcast_magic_orb", spawn_origin, straight_dir, actor_id, actor_name, team_str, orb_seed)

	charges = maxi(0, charges - 1)
	_fire_cooldown = SHOT_INTERVAL

	if ev != null:
		ev.emit_signal("bomb_launched", spawn_origin, straight_dir, _player)
	_emit_charges_update(true)
	if ev != null:
		ev.emit_signal("camera_shake_requested", 0.28, 0.18, spawn_origin)
		ev.emit_signal("sfx_requested", "magic_cast", spawn_origin, 3.0, randf_range(0.95, 1.06))
		ev.emit_signal("qa_event_logged", "bomb_launched", {
			"origin": spawn_origin,
			"dir": straight_dir,
			"target": target_pos,
			"remaining_charges": charges,
		})

	if _weapon_manager != null and _weapon_manager.has_method("trigger_magic_cast_thrust"):
		_weapon_manager.call("trigger_magic_cast_thrust")
	elif _weapon_manager != null and _weapon_manager.has_method("trigger_launcher_recoil"):
		_weapon_manager.call("trigger_launcher_recoil")

	# Always auto-return smoothly back to firearm after EVERY cast!
	_auto_unequip_timer = AUTO_UNEQUIP_DELAY

	return true


## Public helper callable by AI BotManager/BotAgent & Multiplayer main.gd!
func spawn_straight_bomb(
	world_parent: Variant,
	origin: Vector3,
	dir: Vector3,
	owner_id: String,
	owner_name: String,
	team: String = "red",
	exclude_rids: Array = [],
	owner_node: Variant = null,
	orb_seed: int = 0,
	is_cosmetic_only: bool = false
) -> Node3D:
	var target_parent: Variant = world_parent if is_instance_valid(world_parent) else null
	if target_parent == null and is_instance_valid(_player):
		target_parent = _player.get_parent()
	if target_parent == null and get_tree() != null:
		target_parent = get_tree().current_scene
	var safe_owner: Variant = owner_node if is_instance_valid(owner_node) else null
	return StraightBombScript.spawn_straight_bomb(
		target_parent, origin, dir, owner_id, owner_name, team, exclude_rids, safe_owner, orb_seed, is_cosmetic_only
	)


func reset_charges() -> void:
	charges = max_charges
	recharge_timer = 0.0
	_bomb_recharge_rate_scale = 1.0
	_fire_cooldown = 0.0
	_auto_unequip_timer = -1.0
	_wall_auto_unequip_timer = -1.0
	barrier_charges = barrier_max_charges
	barrier_recharge_timer = 0.0
	_barrier_cast_cooldown = 0.0
	wall_is_horizontal = false
	if is_skill_equipped:
		set_skill_equipped(false)
	if is_wall_equipped:
		set_wall_equipped(false)
	_emit_charges_update(true)
	_emit_barrier_charges_update(true)


func reset() -> void:
	reset_charges()


# ---------------------------------------------------------------------------
# Deployable Destructible Physical Barrier Wall Skill (F Preview -> RMB Vertical/Horizontal -> LMB Deploy)
# Orientation is controlled strictly by wall_is_horizontal (RMB toggle), NEVER by camera pitch angle!
# ---------------------------------------------------------------------------
func compute_wall_spawn_transform(cam: Camera3D = null, _far_mode: bool = false) -> Dictionary:
	if not is_instance_valid(_player) or not _player.is_inside_tree():
		return {
			"center": Vector3.ZERO,
			"yaw": 0.0,
			"pitch": -PI * 0.5 if wall_is_horizontal else 0.0,
			"pitch_deg": -90.0 if wall_is_horizontal else 0.0,
			"mode_label": "水平" if wall_is_horizontal else "竖直",
			"grounded": false,
			"distance": 0.0,
			"bottom_y": 0.0,
		}

	var player_pos: Vector3 = _player.global_position
	var yaw: float = _player.rotation.y
	var fwd_xz := Vector3(-sin(yaw), 0.0, -cos(yaw))
	if fwd_xz.length_squared() < 0.0001:
		fwd_xz = Vector3.FORWARD
	else:
		fwd_xz = fwd_xz.normalized()
	var wall_yaw: float = yaw

	# Strictly obey RMB-toggled orientation (NO camera pitch auto-switching!)
	var wall_pitch: float = -PI * 0.5 if wall_is_horizontal else 0.0
	var mode_label: String = "水平" if wall_is_horizontal else "竖直"

	var base_dist: float = float(_GameConfig.BARRIER_SKILL.get("forward_dist", 2.55))
	var min_clearance: float = float(_GameConfig.BARRIER_SKILL.get("min_clearance", 1.20))
	var wall_height: float = float(_GameConfig.BARRIER_SKILL.get("height", 2.72))
	var wall_thick: float = float(_GameConfig.BARRIER_SKILL.get("thickness", 0.34))

	var world3d := _player.get_world_3d()
	var space: PhysicsDirectSpaceState3D = world3d.direct_space_state if world3d != null else null
	var exclude_rids: Array[RID] = [_player.get_rid()]

	var eye_origin: Vector3 = cam.global_position if is_instance_valid(cam) else (player_pos + Vector3(0.0, 1.58, 0.0))
	var cam_fwd: Vector3 = (-cam.global_basis.z).normalized() if is_instance_valid(cam) else fwd_xz

	var grounded: bool = false
	var bottom_y: float = player_pos.y - 0.15
	var center: Vector3 = player_pos + fwd_xz * base_dist + Vector3(0.0, wall_height * 0.5, 0.0)
	var spawn_dist: float = base_dist

	if not wall_is_horizontal:
		# Vertical wall: chest-height raycast clearance + crisp ground snap when standing near floor
		spawn_dist = base_dist
		if space != null:
			var chest_origin: Vector3 = player_pos + Vector3(0.0, 1.0, 0.0)
			var chest_end: Vector3 = chest_origin + fwd_xz * base_dist
			var fwd_query := PhysicsRayQueryParameters3D.create(chest_origin, chest_end, _GameConfig.MASK_SOLID_WORLD)
			fwd_query.collide_with_bodies = true
			fwd_query.collide_with_areas = false
			fwd_query.exclude = exclude_rids
			var fwd_hit: Dictionary = space.intersect_ray(fwd_query)
			if not fwd_hit.is_empty():
				var hit_dist: float = chest_origin.distance_to(fwd_hit["position"] as Vector3)
				spawn_dist = maxf(min_clearance, hit_dist - 0.35)

		var target_xz := Vector3(player_pos.x + fwd_xz.x * spawn_dist, player_pos.y, player_pos.z + fwd_xz.z * spawn_dist)
		if space != null:
			var down_from := Vector3(target_xz.x, player_pos.y + 0.6, target_xz.z)
			var down_to := Vector3(target_xz.x, player_pos.y - 1.1, target_xz.z)
			var down_query := PhysicsRayQueryParameters3D.create(down_from, down_to, _GameConfig.MASK_SOLID_WORLD)
			down_query.collide_with_bodies = true
			down_query.collide_with_areas = false
			down_query.exclude = exclude_rids
			var down_hit: Dictionary = space.intersect_ray(down_query)
			if not down_hit.is_empty():
				var ground_y: float = (down_hit["position"] as Vector3).y
				if player_pos.y - ground_y <= 0.85:
					grounded = true
					bottom_y = ground_y - 0.04
		center = Vector3(target_xz.x, bottom_y + wall_height * 0.5, target_xz.z)
	else:
		# Horizontal slab: always horizontal (-90°), placed along camera aim (or right under feet when falling & looking down)
		var player_on_ground: bool = _player.is_on_floor()
		if not player_on_ground and space != null:
			var ft_q := PhysicsRayQueryParameters3D.create(player_pos + Vector3(0.0, 0.2, 0.0), player_pos - Vector3(0.0, 0.85, 0.0), _GameConfig.MASK_SOLID_WORLD)
			ft_q.exclude = exclude_rids
			player_on_ground = not space.intersect_ray(ft_q).is_empty()

		if not player_on_ground and cam_fwd.y < -0.55:
			# Mid-air downward catch platform right underneath player's feet
			var catch_y: float = player_pos.y - wall_thick * 0.5 - 0.08
			center = Vector3(player_pos.x + fwd_xz.x * 0.45, catch_y, player_pos.z + fwd_xz.z * 0.45)
			bottom_y = catch_y - wall_thick * 0.5
			spawn_dist = eye_origin.distance_to(center)
		else:
			var ray_dist: float = 2.75
			if space != null:
				var aim_q := PhysicsRayQueryParameters3D.create(eye_origin, eye_origin + cam_fwd * ray_dist, _GameConfig.MASK_SOLID_WORLD)
				aim_q.collide_with_bodies = true
				aim_q.collide_with_areas = false
				aim_q.exclude = exclude_rids
				var aim_hit: Dictionary = space.intersect_ray(aim_q)
				if not aim_hit.is_empty():
					ray_dist = maxf(1.30, eye_origin.distance_to(aim_hit["position"] as Vector3) - 0.35)
			center = eye_origin + cam_fwd * ray_dist
			# Prevent horizontal slab from sinking below ground when standing on a floor
			if player_on_ground and center.y < player_pos.y + wall_thick * 0.5 + 0.02:
				center.y = player_pos.y + wall_thick * 0.5 + 0.02
				grounded = true
			bottom_y = center.y - wall_thick * 0.5
			spawn_dist = eye_origin.distance_to(center)

	return {
		"center": center,
		"yaw": wall_yaw,
		"pitch": wall_pitch,
		"pitch_deg": rad_to_deg(wall_pitch),
		"mode_label": mode_label,
		"grounded": grounded,
		"distance": spawn_dist,
		"bottom_y": bottom_y,
	}


func _update_wall_preview(cam: Camera3D, far_mode: bool, is_alive: bool) -> void:
	if _wall_preview_root == null:
		return
	if not is_wall_equipped or not is_alive or not is_instance_valid(cam):
		_wall_preview_root.visible = false
		return

	var placement: Dictionary = compute_wall_spawn_transform(cam, far_mode)
	_last_wall_placement = placement
	var center: Vector3 = placement.get("center", Vector3.ZERO)
	var wall_yaw: float = float(placement.get("yaw", 0.0))
	var wall_pitch: float = float(placement.get("pitch", 0.0))
	var mode_label: String = str(placement.get("mode_label", "竖直墙"))
	var dist_m: float = float(placement.get("distance", 3.0))

	_wall_preview_root.visible = true
	_wall_preview_root.global_position = center
	_wall_preview_root.global_basis = Basis(Vector3.UP, wall_yaw) * Basis(Vector3.RIGHT, wall_pitch)

	if _wall_preview_mat != null:
		var has_charge: bool = barrier_charges > 0
		_wall_preview_mat.set_shader_parameter("holo_color", Vector3(0.32, 0.88, 1.0) if has_charge else Vector3(0.96, 0.28, 0.28))
		_wall_preview_mat.set_shader_parameter("holo_alpha", 0.042 if has_charge else 0.060)

	var ev := _events()
	if ev != null and ev.has_signal("barrier_preview_updated"):
		ev.emit_signal("barrier_preview_updated", true, mode_label, float(placement.get("pitch_deg", 0.0)), dist_m)


func try_deploy_wall(cam: Camera3D = null, far_mode: bool = false) -> Dictionary:
	if not is_instance_valid(_player) or not _player.is_inside_tree():
		return {"deployed": false, "reason": "invalid_player"}
	if _player.has_method("is_alive") and not bool(_player.call("is_alive")):
		return {"deployed": false, "reason": "dead"}
	if _barrier_cast_cooldown > 0.0:
		return {"deployed": false, "reason": "cast_cooldown"}

	var ev := _events()
	if barrier_charges <= 0:
		if ev != null:
			ev.emit_signal("sfx_requested", "empty_click", _player.global_position, -4.0, 0.85)
		return {
			"deployed": false,
			"reason": "no_charges",
			"charges": barrier_charges,
			"max_charges": barrier_max_charges,
			"cooldown_remaining": get_barrier_cooldown_remaining(),
		}

	var ds: Node = _find_destruction_system()
	if not is_instance_valid(ds) or not ds.has_method("deploy_player_wall"):
		return {"deployed": false, "reason": "no_destruction_system"}

	var eff_cam: Camera3D = cam
	if not is_instance_valid(eff_cam) and _player.has_method("get_active_camera"):
		eff_cam = _player.call("get_active_camera") as Camera3D
	var placement: Dictionary = compute_wall_spawn_transform(eff_cam, far_mode)
	var center: Vector3 = placement.get("center", Vector3.ZERO)
	var wall_yaw: float = float(placement.get("yaw", 0.0))
	var wall_pitch: float = float(placement.get("pitch", 0.0))
	var grounded: bool = bool(placement.get("grounded", false))
	var mode_label: String = str(placement.get("mode_label", "竖直墙"))

	var owner_id: String = str(_player.get("actor_id"))
	if owner_id == "":
		owner_id = "player"
	var owner_name: String = str(_player.get("actor_name"))

	_wall_seq += 1
	var wall_id: String = "%s_%d" % [owner_id, _wall_seq]

	var deployed_ok: Variant = ds.call("deploy_player_wall", wall_id, center, wall_yaw, owner_id, owner_name, false, wall_pitch)
	if (deployed_ok is bool and not bool(deployed_ok)) or (deployed_ok is int and int(deployed_ok) < 0):
		return {"deployed": false, "reason": "deploy_failed"}

	last_deployed_pitch_rad = wall_pitch

	var net := _net()
	if is_instance_valid(net) and bool(net.call("is_multiplayer")) and net.has_method("broadcast_deploy_wall"):
		net.call("broadcast_deploy_wall", wall_id, center, wall_yaw, owner_id, owner_name, wall_pitch)

	barrier_charges = maxi(0, barrier_charges - 1)
	_barrier_cast_cooldown = 0.25
	_emit_barrier_charges_update(true)

	if _weapon_manager != null and _weapon_manager.has_method("trigger_magic_cast_thrust"):
		_weapon_manager.call("trigger_magic_cast_thrust")

	if is_wall_equipped:
		_wall_auto_unequip_timer = AUTO_UNEQUIP_DELAY_WALL

	var wall_height: float = float(_GameConfig.BARRIER_SKILL.get("height", 2.72))
	if ev != null:
		if ev.has_signal("barrier_wall_vfx_requested"):
			ev.emit_signal("barrier_wall_vfx_requested", center, wall_yaw, wall_pitch)
		if ev.has_signal("barrier_wall_deployed"):
			ev.emit_signal("barrier_wall_deployed", owner_id, wall_id, center, grounded)
		ev.emit_signal("impact_vfx_requested", center - Vector3(0.0, wall_height * 0.25 * absf(cos(wall_pitch)), 0.0), Vector3.UP, "concrete", 1.28)
		ev.emit_signal("sfx_requested", "wall_deploy", center, 2.5, randf_range(0.96, 1.06))
		ev.emit_signal("sfx_requested", "impact_concrete", center, -0.5, 0.85)
		ev.emit_signal("camera_shake_requested", 0.18, 0.16, center)
		ev.emit_signal("qa_event_logged", "barrier_wall_deployed", {
			"wall_id": wall_id,
			"center": center,
			"yaw": wall_yaw,
			"pitch": wall_pitch,
			"mode_label": mode_label,
			"grounded": grounded,
			"charges": barrier_charges,
		})

	return {
		"deployed": true,
		"wall_id": wall_id,
		"center": center,
		"yaw": wall_yaw,
		"pitch": wall_pitch,
		"mode_label": mode_label,
		"grounded": grounded,
		"charges": barrier_charges,
		"max_charges": barrier_max_charges,
		"cooldown_remaining": get_barrier_cooldown_remaining(),
	}


func _find_destruction_system() -> Node:
	if is_instance_valid(_player):
		var p_parent: Node = _player.get_parent()
		if is_instance_valid(p_parent):
			var cw_v: Variant = p_parent.get("campus_world")
			if is_instance_valid(cw_v):
				var ds_v: Variant = (cw_v as Object).get("destruction_system")
				if is_instance_valid(ds_v) and ds_v is Node and (ds_v as Node).has_method("deploy_player_wall"):
					return ds_v as Node
			var direct_ds_v: Variant = p_parent.get("destruction_system")
			if is_instance_valid(direct_ds_v) and direct_ds_v is Node and (direct_ds_v as Node).has_method("deploy_player_wall"):
				return direct_ds_v as Node
			var node_ds := p_parent.get_node_or_null("DestructionSystem")
			if is_instance_valid(node_ds) and node_ds.has_method("deploy_player_wall"):
				return node_ds
	var tree := get_tree()
	if tree != null and is_instance_valid(tree.current_scene):
		var cs: Node = tree.current_scene
		var cs_cw: Variant = cs.get("campus_world")
		if is_instance_valid(cs_cw):
			var cs_ds: Variant = (cs_cw as Object).get("destruction_system")
			if is_instance_valid(cs_ds) and cs_ds is Node and (cs_ds as Node).has_method("deploy_player_wall"):
				return cs_ds as Node
		for rel_path in ["CampusWorld/DestructionSystem", "DestructionSystem"]:
			var found := cs.get_node_or_null(rel_path)
			if is_instance_valid(found) and found.has_method("deploy_player_wall"):
				return found
	return null


func _emit_barrier_charges_update(force: bool) -> void:
	var cd_rem: float = get_barrier_cooldown_remaining()
	if force or barrier_charges != _last_barrier_emit_charges or absf(cd_rem - _last_barrier_emit_cd) >= 0.08:
		_last_barrier_emit_charges = barrier_charges
		_last_barrier_emit_cd = cd_rem
		var ev := _events()
		if ev != null and ev.has_signal("barrier_charges_changed"):
			ev.emit_signal("barrier_charges_changed", barrier_charges, barrier_max_charges, cd_rem)


func _raycast_aim_point(origin: Vector3, dir: Vector3) -> Dictionary:
	var end_pos: Vector3 = origin + dir * SIGHT_MAX_RANGE
	if not is_instance_valid(_player) or not _player.is_inside_tree():
		return {"hit": false, "position": end_pos, "normal": -dir, "distance": SIGHT_MAX_RANGE}
	var world3d := _player.get_world_3d()
	if world3d == null or world3d.direct_space_state == null:
		return {"hit": false, "position": end_pos, "normal": -dir, "distance": SIGHT_MAX_RANGE}
	var query := PhysicsRayQueryParameters3D.create(origin, end_pos, _GameConfig.MASK_BOMB_HIT)
	query.collide_with_bodies = true
	query.collide_with_areas = true
	query.exclude = [_player.get_rid()]
	var hit: Dictionary = world3d.direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		var pos: Vector3 = hit["position"]
		return {
			"hit": true,
			"position": pos,
			"normal": hit.get("normal", -dir),
			"distance": origin.distance_to(pos),
		}
	return {"hit": false, "position": end_pos, "normal": -dir, "distance": SIGHT_MAX_RANGE}


func _update_arcane_targeting(cam: Camera3D, is_ads: bool, is_alive: bool) -> void:
	if _sight_root == null:
		return
	if not is_skill_equipped or not is_alive or not is_instance_valid(cam):
		_sight_root.visible = false
		return

	var cam_origin: Vector3 = cam.global_position
	var cam_fwd: Vector3 = -cam.global_basis.z
	var hit_info := _raycast_aim_point(cam_origin, cam_fwd)
	_last_aim_point = hit_info["position"]
	_last_aim_distance = float(hit_info["distance"])

	# Start delicate energy sightline cleanly from the floating hand-orb position
	var beam_start: Vector3 = cam_origin + cam_fwd * 0.55 - cam.global_basis.y * 0.16
	if _weapon_manager != null and _weapon_manager.has_method("get_active_muzzle_world_pos"):
		var muz: Vector3 = _weapon_manager.call("get_active_muzzle_world_pos")
		if muz.distance_to(cam_origin) < 2.2:
			beam_start = muz

	_sight_root.visible = true
	var to_hit: Vector3 = _last_aim_point - beam_start
	var beam_len: float = to_hit.length()

	# Show delicate shimmering arcane energy sightline (vivid in RMB Magic Aim, very subtle in hip channel)
	_sight_beam.visible = beam_len > 0.12
	if _sight_beam.visible:
		var mid: Vector3 = beam_start + to_hit * 0.5
		_sight_beam.global_position = mid
		var dir: Vector3 = to_hit / beam_len
		var up_ref := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.98 else Vector3.RIGHT
		_sight_beam.look_at(_last_aim_point, up_ref)
		_sight_beam.rotate_object_local(Vector3.RIGHT, PI * 0.5)
		_sight_beam_cyl.height = beam_len
		var rad: float = 0.0065 if is_ads else 0.0032
		_sight_beam_cyl.top_radius = rad
		_sight_beam_cyl.bottom_radius = rad
	if _sight_beam_mat != null:
		_sight_beam_mat.set_shader_parameter("intensity", 0.78 if is_ads else 0.24)

	# Show crisp rotating translucent Arcane Targeting Sigil Ring on the exact impact point!
	var show_sigil: bool = bool(hit_info["hit"])
	_target_sigil.visible = show_sigil
	if show_sigil:
		var nrm: Vector3 = hit_info["normal"]
		var sigil_pos: Vector3 = _last_aim_point + nrm * 0.05
		_target_sigil.global_position = sigil_pos
		var up_r := Vector3.UP if absf(nrm.dot(Vector3.UP)) < 0.96 else Vector3.RIGHT
		_target_sigil.look_at(sigil_pos + nrm, up_r)
		var pulse: float = 1.0 + sin(Time.get_ticks_msec() * 0.010) * 0.10
		var dist_scale: float = clampf(0.65 + _last_aim_distance * 0.025, 0.7, 2.2)
		_target_sigil.scale = Vector3.ONE * dist_scale * (1.05 * pulse if is_ads else 0.65)
		if _target_sigil_mat != null:
			_target_sigil_mat.set_shader_parameter("focus_alpha", 0.92 if is_ads else 0.42)
		if _target_light != null:
			_target_light.visible = is_ads


func _emit_channel_state(active: bool, aiming: bool) -> void:
	if active == _last_channel_active and aiming == _last_channel_aiming:
		return
	_last_channel_active = active
	_last_channel_aiming = aiming
	var ev := _events()
	if ev != null and ev.has_signal("magic_channel_changed"):
		ev.emit_signal("magic_channel_changed", active, aiming)


func _emit_charges_update(force: bool) -> void:
	var ratio: float = get_recharge_ratio()
	if force or absf(ratio - _last_charge_emit_ratio) >= 0.025:
		_last_charge_emit_ratio = ratio
		var ev := _events()
		if ev != null:
			ev.emit_signal("skill_charges_changed", charges, max_charges, ratio)

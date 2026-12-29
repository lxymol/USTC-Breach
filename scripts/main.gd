extends Node3D
## Master Game Integration & Match Loop Orchestrator for USTC Campus Combat (Godot 4.8 Forward+ / Jolt)
## Mounts AtmosphereController, CampusWorld, VFXManager, AudioManager, PlayerController, BotManager, and GameHUD.
## Handles Title Screen panoramic orbit, FFA/TDM match lifecycle, Esc pause, Tab scoreboard,
## kinetic debris crush tracking, and automated --qa-capture verification driver hook.

const AtmosphereControllerScript := preload("res://scripts/effects/atmosphere_controller.gd")
const CampusWorldScript := preload("res://scripts/world/campus_world.gd")
const VFXManagerScript := preload("res://scripts/effects/vfx_manager.gd")
const AudioManagerScript := preload("res://scripts/effects/audio_manager.gd")
const BotManagerScript := preload("res://scripts/ai/bot_manager.gd")
const GameHUDScript := preload("res://scripts/ui/game_hud.gd")
const PlayerControllerScript := preload("res://scripts/player/player_controller.gd")
const PlayerScene := preload("res://scenes/player/player.tscn")
const StraightBombScript := preload("res://scripts/player/straight_bomb_projectile.gd")
const _GameConfig := preload("res://scripts/core/game_config.gd")

# Public Subsystem References (accessible by qa_runner.gd and debugging tools)
var atmosphere: AtmosphereControllerScript = null
var campus_world: CampusWorldScript = null
var vfx_manager: VFXManagerScript = null
var audio_manager: AudioManagerScript = null
var player: PlayerControllerScript = null
var bot_manager: BotManagerScript = null
var game_hud: GameHUDScript = null
var menu_camera: Camera3D = null

# Match State
var in_match: bool = false
var is_match_paused: bool = false
var match_ended_flag: bool = false
var current_settings: Dictionary = {}
var match_time_remaining: float = 480.0

var player_kills: int = 0
var player_deaths: int = 0
var player_crush_kills: int = 0
var team_scores: Dictionary = {0: 0, 1: 0, "blue": 0, "red": 0, "player": 0}

var _has_started_once: bool = false
var _player_dead: bool = false
var _death_elapsed: float = 0.0
var _player_respawn_timer: float = -1.0
var _last_killer_name: String = ""
var _last_kill_source: String = ""
var _menu_orbit_time: float = 0.0
var _scoreboard_refresh_accum: float = 0.0
var _qa_mode: bool = false

const INSTANT_RESPAWN_GRACE_SEC: float = 0.25


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	menu_camera = get_node_or_null("MenuCamera") as Camera3D
	if menu_camera == null:
		menu_camera = Camera3D.new()
		menu_camera.name = "MenuCamera"
		menu_camera.fov = 62.0
		menu_camera.far = 1100.0
		add_child(menu_camera)

	_mount_subsystems()
	_connect_signals()
	_enter_title_menu_state(false)

	print("[USTC Campus Combat] Integrated Native Desktop Ready | Godot %s | Fine Blocks: %d | Wings: %d | Trees: %d" % [
		Engine.get_version_info().get("string", "4.8"),
		campus_world.destruction_system.get_total_block_count() if is_instance_valid(campus_world) and is_instance_valid(campus_world.destruction_system) else 0,
		campus_world.destruction_system.get_wing_ids().size() if is_instance_valid(campus_world) and is_instance_valid(campus_world.destruction_system) and campus_world.destruction_system.has_method("get_wing_ids") else 0,
		campus_world.get_world_stats().get("total_trees", 0) if is_instance_valid(campus_world) else 0,
	])

	_check_and_launch_qa_driver()


func _exit_tree() -> void:
	_disconnect_signals()


# ---------------------------------------------------------------------------
# Subsystem Mounting & Dependency Wiring
# ---------------------------------------------------------------------------
func _mount_subsystems() -> void:
	# 1. AAA Forward+ Atmosphere, Sky HDRI, SDFGI, SSAO, SSIL & Sun Shadows
	atmosphere = AtmosphereControllerScript.new()
	atmosphere.name = "AtmosphereController"
	atmosphere.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(atmosphere)
	atmosphere.setup(
		get_node_or_null("WorldEnvironment") as WorldEnvironment,
		get_node_or_null("SunLight") as DirectionalLight3D,
		"high"
	)

	# 2. Authentic 1:1 USTC East Campus World & Fine-Grained 2-Tier Destruction
	campus_world = CampusWorldScript.new()
	campus_world.name = "CampusWorld"
	campus_world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(campus_world)

	# 3. Realistic High-Impact Explosion, Debris & Weapon VFX Manager
	vfx_manager = VFXManagerScript.new()
	vfx_manager.name = "VFXManager"
	vfx_manager.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(vfx_manager)

	# 4. 3D Spatial Synthesized PCM Audio Manager
	audio_manager = AudioManagerScript.new()
	audio_manager.name = "AudioManager"
	audio_manager.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(audio_manager)

	# 5. Player Controller (1P 2-Bone IK Weapons/Arcane Magic + 3P Rigged Hero + E Grapple + Q Skill)
	player = PlayerScene.instantiate() as PlayerControllerScript
	player.name = "Player"
	player.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(player)
	player.set_destruction_damage_callback(campus_world.destruction_system.damage_collider)
	player.set_input_enabled(false)
	player.visible = false

	# 6. Rigged Animated Tactical AI Squad Manager
	bot_manager = BotManagerScript.new()
	bot_manager.name = "BotManager"
	bot_manager.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(bot_manager)
	bot_manager.setup(
		campus_world.nav_graph,
		{
			"blue": campus_world.get_spawn_points("blue"),
			"red": campus_world.get_spawn_points("red"),
			"all": campus_world.get_spawn_points("all"),
		},
		campus_world.destruction_system.damage_collider,
		Callable(self, "_spawn_bot_straight_bomb")
	)
	bot_manager.set_combat_enabled(false)

	# 7. Modern Tactical CJK HUD, Title Menu, Circular USTC Radar, Pause & Scoreboard
	game_hud = GameHUDScript.new()
	game_hud.name = "GameHUD"
	game_hud.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(game_hud)
	if game_hud.get_minimap() != null:
		game_hud.get_minimap().set_landmarks(campus_world.get_minimap_landmarks())

	# Sync VFX camera shake to active player camera
	vfx_manager.attach_shake_camera(player.get_active_camera())


func _spawn_bot_straight_bomb(
	origin: Vector3,
	dir: Vector3,
	owner_id: String,
	owner_name: String,
	team: String,
	exclude_rids: Array
) -> Node3D:
	if not is_instance_valid(self) or not is_inside_tree():
		return null
	var valid_rids: Array = []
	for r in exclude_rids:
		if r is RID and (r as RID).is_valid():
			valid_rids.append(r)
	return StraightBombScript.spawn_straight_bomb(self, origin, dir, owner_id, owner_name, team, valid_rids)


func _connect_signals() -> void:
	if game_hud != null:
		game_hud.start_match_requested.connect(_on_hud_start_match_requested)
		game_hud.resume_requested.connect(_on_hud_resume_requested)
		game_hud.restart_match_requested.connect(_on_hud_restart_match_requested)
		game_hud.return_to_menu_requested.connect(_on_hud_return_to_menu_requested)
		game_hud.quit_requested.connect(_on_hud_quit_requested)
		game_hud.sensitivity_changed.connect(_on_hud_sensitivity_changed)
		game_hud.volume_changed.connect(_on_hud_volume_changed)
		game_hud.mute_toggled.connect(_on_hud_mute_toggled)
		game_hud.graphics_preset_changed.connect(_on_hud_graphics_preset_changed)

	var ev := get_node_or_null("/root/GameEvents")
	if ev != null:
		if not ev.camera_mode_changed.is_connected(_on_camera_mode_changed):
			ev.camera_mode_changed.connect(_on_camera_mode_changed)
		if not ev.actor_killed.is_connected(_on_actor_killed):
			ev.actor_killed.connect(_on_actor_killed)
		if not ev.player_died.is_connected(_on_player_died):
			ev.player_died.connect(_on_player_died)
		if ev.has_signal("player_instant_respawn_requested") and not ev.player_instant_respawn_requested.is_connected(_on_player_instant_respawn_requested):
			ev.player_instant_respawn_requested.connect(_on_player_instant_respawn_requested)


func _disconnect_signals() -> void:
	var ev := get_node_or_null("/root/GameEvents")
	if ev != null:
		if ev.camera_mode_changed.is_connected(_on_camera_mode_changed):
			ev.camera_mode_changed.disconnect(_on_camera_mode_changed)
		if ev.actor_killed.is_connected(_on_actor_killed):
			ev.actor_killed.disconnect(_on_actor_killed)
		if ev.player_died.is_connected(_on_player_died):
			ev.player_died.disconnect(_on_player_died)
		if ev.has_signal("player_instant_respawn_requested") and ev.player_instant_respawn_requested.is_connected(_on_player_instant_respawn_requested):
			ev.player_instant_respawn_requested.disconnect(_on_player_instant_respawn_requested)


# ---------------------------------------------------------------------------
# Input & Frame Loop
# ---------------------------------------------------------------------------
func _unhandled_input(event: InputEvent) -> void:
	if in_match and not match_ended_flag and event.is_action_pressed("pause"):
		if is_instance_valid(game_hud) and game_hud.has_method("is_keybinds_open") and bool(game_hud.call("is_keybinds_open")):
			return
		set_match_paused(not is_match_paused)
		get_viewport().set_input_as_handled()
		return

	# Instant respawn on Space (or Jump action) while dead after short 0.25s grace delay
	if in_match and not is_match_paused and not match_ended_flag and _player_dead and _death_elapsed >= INSTANT_RESPAWN_GRACE_SEC:
		var is_space_press := (event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo and ((event as InputEventKey).physical_keycode == KEY_SPACE or (event as InputEventKey).keycode == KEY_SPACE))
		if is_space_press or event.is_action_pressed("jump"):
			get_viewport().set_input_as_handled()
			_respawn_player_now()
			return


func _process(delta: float) -> void:
	if not in_match:
		_update_menu_panoramic_camera(delta)
		return

	if is_match_paused or match_ended_flag:
		return

	# Match countdown timer
	match_time_remaining = maxf(0.0, match_time_remaining - delta)
	if match_time_remaining <= 0.0:
		_finish_match_by_score()
		return

	# Player death grace / instant-Space / auto-respawn countdown
	if _player_dead:
		_death_elapsed += delta
		if _death_elapsed >= INSTANT_RESPAWN_GRACE_SEC and Input.is_action_just_pressed("jump"):
			_respawn_player_now()
		elif _player_respawn_timer > 0.0:
			_player_respawn_timer -= delta
			if _player_respawn_timer <= 0.0:
				_respawn_player_now()

	_push_live_hud_telemetry(delta)


func _update_menu_panoramic_camera(delta: float) -> void:
	if menu_camera == null:
		return
	_menu_orbit_time += delta
	# Frame 0 starts at SE Guo Moruo Plaza framing 第一教学楼 201# + 郭沫若像 + 水上报告厅
	# prominently in the open right 65% of the screen (unobstructed by the left Title Card),
	# then glides smoothly across 老图书馆 + 6F 新馆, 水上报告厅, and 樱花大道!
	var angle: float = 0.62 + _menu_orbit_time * 0.085
	var center := Vector3(4.0, 5.5, 16.0)
	var radius_x: float = 54.0
	var radius_z: float = 64.0
	var cam_pos := Vector3(
		center.x + sin(angle) * radius_x,
		23.5 + sin(_menu_orbit_time * 0.25) * 4.0,
		center.z + cos(angle) * radius_z
	)
	var look_target := Vector3(
		-10.0 + sin(angle + 1.4) * 14.0,
		5.5,
		-18.0 + cos(angle * 0.8) * 18.0
	)
	menu_camera.global_position = cam_pos
	menu_camera.look_at(look_target, Vector3.UP)


func _push_live_hud_telemetry(delta: float) -> void:
	if not is_instance_valid(player) or not is_instance_valid(game_hud):
		return
	var pstate: Dictionary = player.get_qa_state()
	var p_pos: Vector3 = pstate.get("pos", player.global_position)
	var p_yaw: float = float(pstate.get("yaw", player.rotation.y))
	var p_vel: Vector3 = pstate.get("vel", player.velocity)
	var move_spd: float = Vector2(p_vel.x, p_vel.z).length()

	var loc_name: String = campus_world.get_location_name(p_pos) if is_instance_valid(campus_world) else "郭沫若广场"
	var entities: Array = bot_manager.get_minimap_entities() if is_instance_valid(bot_manager) else []
	var destroyed_cnt: int = campus_world.destruction_system.get_destroyed_block_count() if is_instance_valid(campus_world) and is_instance_valid(campus_world.destruction_system) else 0
	var crater_cnt: int = campus_world.get_crater_count() if is_instance_valid(campus_world) and campus_world.has_method("get_crater_count") else 0
	var collapsed_cnt: int = campus_world.destruction_system.get_collapsed_wing_count() if is_instance_valid(campus_world) and is_instance_valid(campus_world.destruction_system) and campus_world.destruction_system.has_method("get_collapsed_wing_count") else 0

	var pull_spd: float = float(pstate.get("grapple_pull_speed", 0.0))
	if is_instance_valid(player.grapple_controller) and player.grapple_controller.has_method("get_pull_speed"):
		pull_spd = maxf(pull_spd, float(player.grapple_controller.call("get_pull_speed")))
	if is_instance_valid(audio_manager) and audio_manager.has_method("set_grapple_reel_speed"):
		audio_manager.set_grapple_reel_speed(pull_spd)

	var payload: Dictionary = {
		"player_pos": p_pos,
		"player_yaw": p_yaw,
		"minimap_entities": entities,
		"location_name": loc_name,
		"time_remaining": match_time_remaining,
		"move_speed": move_spd,
		"skill_range": float(pstate.get("skill_aim_distance", -1.0)),
		"grapple_locked": bool(pstate.get("grapple_can_attach", false)),
		"grapple_pulling": bool(pstate.get("is_grappling", false)),
		"grapple_distance": float(pstate.get("grapple_target_dist", 0.0)),
		"grapple_pull_speed": pull_spd,
		"grapple_cooldown_ratio": float(pstate.get("grapple_cooldown_ratio", 0.0)),
		"blocks_destroyed": destroyed_cnt,
		"crater_count": crater_cnt,
		"collapsed_wings": collapsed_cnt,
		"is_dead": _player_dead,
		"respawn_remaining": maxf(0.0, _player_respawn_timer) if _player_dead else 0.0,
		"respawn_can_instant": _player_dead and _death_elapsed >= INSTANT_RESPAWN_GRACE_SEC,
		"last_killer_name": _last_killer_name,
		"last_kill_source": _last_kill_source,
	}

	_scoreboard_refresh_accum += delta
	if _scoreboard_refresh_accum >= 0.35:
		_scoreboard_refresh_accum = 0.0
		payload["scoreboard_rows"] = _build_leaderboard_rows()

	game_hud.update_hud_telemetry(payload)


# ---------------------------------------------------------------------------
# Full Match Lifecycle API (Callable by Title Menu UI & qa_runner.gd)
# ---------------------------------------------------------------------------
func start_match(settings: Dictionary = {}) -> void:
	get_tree().paused = false
	is_match_paused = false
	match_ended_flag = false
	_player_dead = false
	_death_elapsed = 0.0
	_player_respawn_timer = -1.0
	_last_killer_name = ""
	_last_kill_source = ""

	var merged: Dictionary = _GameConfig.DEFAULT_MATCH_SETTINGS.duplicate(true)
	if game_hud != null:
		for k in game_hud.get_selected_settings().keys():
			merged[k] = game_hud.get_selected_settings()[k]
	for k in settings.keys():
		merged[k] = settings[k]
	if merged.has("target_kills") and not settings.has("target_score"):
		merged["target_score"] = int(merged["target_kills"])
	if merged.has("target_score") and not merged.has("target_kills"):
		merged["target_kills"] = int(merged["target_score"])
	current_settings = merged

	var cfg_node := get_node_or_null("/root/GameConfig")
	if cfg_node != null:
		var ms: Dictionary = cfg_node.get("match_settings")
		for k in current_settings.keys():
			ms[k] = current_settings[k]

	if current_settings.has("graphics_preset"):
		var preset := str(current_settings["graphics_preset"])
		if is_instance_valid(atmosphere):
			atmosphere.set_graphics_preset(preset)
		if is_instance_valid(vfx_manager):
			vfx_manager.set_graphics_preset(preset)
		var ge_preset := get_node_or_null("/root/GameEvents")
		if ge_preset != null and ge_preset.has_signal("graphics_preset_changed"):
			ge_preset.emit_signal("graphics_preset_changed", preset)

	# Reset destructible campus & VFX cleanly on restarts / subsequent matches
	if _has_started_once:
		if campus_world != null:
			campus_world.reset_world()
		if vfx_manager != null:
			vfx_manager.clear_decals()
		if game_hud != null and game_hud.get_minimap() != null:
			game_hud.get_minimap().clear_pings()
	_has_started_once = true

	# Reset match stats & scores
	player_kills = 0
	player_deaths = 0
	player_crush_kills = 0
	team_scores = {
		_GameConfig.TEAM_DEFENDERS: 0,
		_GameConfig.TEAM_RAIDERS: 0,
		"blue": 0,
		"red": 0,
		"player": 0,
	}
	match_time_remaining = float(current_settings.get("match_duration", 480.0))

	# Spawn player on 一教 Forecourt facing South toward 郭沫若像 & 东区老图书馆
	var mode_str := str(current_settings.get("mode", "tdm")).to_lower()
	var spawn_pos: Vector3 = Vector3(0.0, 0.2, -32.0)
	var blue_spawns: Array[Vector3] = campus_world.get_spawn_points("blue") if campus_world != null else _GameConfig.SPAWN_POINTS_DEFENDERS
	if not blue_spawns.is_empty():
		spawn_pos = blue_spawns[0]
	var spawn_yaw: float = PI # Faces +Z (South down grand axis toward Guo Moruo Statue & Old Library)

	player.set_team("ffa" if mode_str == "ffa" else "blue")
	player.visible = true
	player.set_input_enabled(true)
	player.respawn(spawn_pos, spawn_yaw)

	# Activate player camera & attach VFX noise shake
	if menu_camera != null:
		menu_camera.current = false
	var active_cam: Camera3D = player.get_active_camera()
	if active_cam != null:
		active_cam.current = true
	if vfx_manager != null:
		vfx_manager.attach_shake_camera(active_cam)

	# Spawn rigged animated AI bots
	if bot_manager != null:
		bot_manager.set_combat_enabled(true)
		bot_manager.reset_bots(current_settings)

	in_match = true
	var ev := get_node_or_null("/root/GameEvents")
	if ev != null:
		ev.emit_signal("match_started", current_settings)
		ev.emit_signal("score_updated", team_scores, _build_leaderboard_rows())
	elif game_hud != null:
		game_hud.show_combat_hud()

	if not _qa_mode:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_push_live_hud_telemetry(0.0)


func set_match_paused(paused: bool) -> void:
	if not in_match or match_ended_flag:
		return
	is_match_paused = paused
	get_tree().paused = paused
	if player != null:
		player.set_input_enabled(not paused)
	if game_hud != null:
		game_hud.set_paused(paused)
	var ev := get_node_or_null("/root/GameEvents")
	if ev != null:
		ev.emit_signal("match_paused", paused)


func restart_match() -> void:
	start_match(current_settings)


func return_to_menu() -> void:
	_enter_title_menu_state(true)


func _enter_title_menu_state(reset_world_if_dirty: bool) -> void:
	get_tree().paused = false
	in_match = false
	is_match_paused = false
	match_ended_flag = false
	_player_dead = false
	_death_elapsed = 0.0
	_player_respawn_timer = -1.0

	if player != null:
		player.set_input_enabled(false)
		player.visible = false
		if player.get_active_camera() != null:
			player.get_active_camera().current = false

	if bot_manager != null:
		bot_manager.set_combat_enabled(false)
		bot_manager.clear_bots()

	if reset_world_if_dirty and _has_started_once:
		if campus_world != null:
			campus_world.reset_world()
		if vfx_manager != null:
			vfx_manager.clear_decals()
		_has_started_once = false

	_menu_orbit_time = 0.0
	if menu_camera != null:
		menu_camera.current = true
		_update_menu_panoramic_camera(0.0)

	if game_hud != null:
		game_hud.show_main_menu()
	var ev_menu := get_node_or_null("/root/GameEvents")
	if ev_menu != null:
		if ev_menu.has_signal("magic_channel_changed"):
			ev_menu.emit_signal("magic_channel_changed", false, false)
		if ev_menu.has_signal("skill_equip_toggled"):
			ev_menu.emit_signal("skill_equip_toggled", false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _respawn_player_now() -> void:
	if not _player_dead and is_instance_valid(player) and player.is_alive():
		return
	_player_dead = false
	_death_elapsed = 0.0
	_player_respawn_timer = -1.0
	_respawn_player_safely()
	_push_live_hud_telemetry(0.0)


func _on_player_instant_respawn_requested() -> void:
	if in_match and not is_match_paused and not match_ended_flag and _player_dead:
		_respawn_player_now()


func _respawn_player_safely() -> void:
	if not is_instance_valid(player) or not in_match or match_ended_flag:
		return
	_player_dead = false
	_death_elapsed = 0.0
	_player_respawn_timer = -1.0
	var mode_str := str(current_settings.get("mode", "tdm")).to_lower()
	var pool: Array[Vector3] = campus_world.get_spawn_points("all" if mode_str == "ffa" else "blue") if campus_world != null else _GameConfig.SPAWN_POINTS_DEFENDERS
	var best_pos: Vector3 = pool[0] if not pool.is_empty() else Vector3(0.0, 0.2, -32.0)
	var best_dist: float = -1.0
	var bots: Array = bot_manager.get_all_bots() if bot_manager != null else []

	for candidate in pool:
		var nearest_enemy: float = 999.0
		for b in bots:
			if is_instance_valid(b) and b.is_alive():
				var same_team := (mode_str != "ffa" and str(b.team) == "blue")
				if not same_team:
					nearest_enemy = minf(nearest_enemy, candidate.distance_to(b.global_position))
		if nearest_enemy > best_dist:
			best_dist = nearest_enemy
			best_pos = candidate

	var to_center := Vector3(0.0, best_pos.y, 12.0) - best_pos
	var yaw := atan2(-to_center.x, -to_center.z) if to_center.length_squared() > 1.0 else PI
	player.respawn(best_pos, yaw)


func _build_leaderboard_rows() -> Array:
	var mode_str := str(current_settings.get("mode", "tdm")).to_lower()
	var rows: Array = []
	rows.append({
		"id": "player",
		"name": player.actor_name if player != null else "科大战士",
		"team": "ffa" if mode_str == "ffa" else "blue",
		"team_id": _GameConfig.TEAM_DEFENDERS,
		"kills": player_kills,
		"deaths": player_deaths,
		"crush_kills": player_crush_kills,
		"score": player_kills * 100 + player_crush_kills * 50,
		"is_player": true,
	})
	if bot_manager != null:
		for b_row in bot_manager.get_score_rows():
			var row_copy: Dictionary = (b_row as Dictionary).duplicate()
			row_copy["crush_kills"] = int(row_copy.get("crush_kills", 0))
			row_copy["score"] = int(row_copy.get("kills", 0)) * 100
			row_copy["is_player"] = false
			rows.append(row_copy)

	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a.get("kills", 0)) != int(b.get("kills", 0)):
			return int(a.get("kills", 0)) > int(b.get("kills", 0))
		return int(a.get("deaths", 0)) < int(b.get("deaths", 0))
	)
	return rows


func _check_victory_condition() -> void:
	if not in_match or match_ended_flag:
		return
	var target: int = maxi(1, int(current_settings.get("target_score", current_settings.get("target_kills", 25))))
	var mode_str := str(current_settings.get("mode", "tdm")).to_lower()
	if mode_str == "tdm":
		var blue_score := int(team_scores.get(_GameConfig.TEAM_DEFENDERS, 0))
		var red_score := int(team_scores.get(_GameConfig.TEAM_RAIDERS, 0))
		if blue_score >= target:
			_end_match(_GameConfig.TEAM_DEFENDERS, true, "科大蓝队 %d : %d 突袭红队" % [blue_score, red_score])
		elif red_score >= target:
			_end_match(_GameConfig.TEAM_RAIDERS, false, "科大蓝队 %d : %d 突袭红队" % [blue_score, red_score])
	else:
		var rows := _build_leaderboard_rows()
		if not rows.is_empty() and int(rows[0].get("kills", 0)) >= target:
			var leader: Dictionary = rows[0]
			var p_won := bool(leader.get("is_player", false))
			_end_match(
				_GameConfig.TEAM_DEFENDERS if p_won else _GameConfig.TEAM_RAIDERS,
				p_won,
				"冠军: %s (%d 击杀)" % [str(leader.get("name", "")), int(leader.get("kills", 0))]
			)


func _finish_match_by_score() -> void:
	var mode_str := str(current_settings.get("mode", "tdm")).to_lower()
	if mode_str == "tdm":
		var b := int(team_scores.get(_GameConfig.TEAM_DEFENDERS, 0))
		var r := int(team_scores.get(_GameConfig.TEAM_RAIDERS, 0))
		_end_match(
			_GameConfig.TEAM_DEFENDERS if b >= r else _GameConfig.TEAM_RAIDERS,
			b >= r,
			"时间到 · 蓝 %d : %d 红" % [b, r]
		)
	else:
		var rows := _build_leaderboard_rows()
		var p_won := (not rows.is_empty() and bool(rows[0].get("is_player", false)))
		_end_match(
			_GameConfig.TEAM_DEFENDERS if p_won else _GameConfig.TEAM_RAIDERS,
			p_won,
			"时间到 · 个人击杀 %d" % player_kills
		)


func _end_match(winner_team: int, player_won: bool, score_text: String) -> void:
	if match_ended_flag:
		return
	match_ended_flag = true
	in_match = false
	is_match_paused = false
	get_tree().paused = false
	if player != null:
		player.set_input_enabled(false)
	if bot_manager != null:
		bot_manager.set_combat_enabled(false)

	var destroyed_cnt: int = campus_world.destruction_system.get_destroyed_block_count() if campus_world != null and campus_world.destruction_system != null else 0
	var summary: Dictionary = {
		"mode": str(current_settings.get("mode", "tdm")),
		"player_won": player_won,
		"score_text": score_text,
		"player_kills": player_kills,
		"player_deaths": player_deaths,
		"player_crush_kills": player_crush_kills,
		"blocks_destroyed": destroyed_cnt,
		"leaderboard": _build_leaderboard_rows(),
	}
	var ev := get_node_or_null("/root/GameEvents")
	if ev != null:
		ev.emit_signal("match_ended", winner_team, summary)
	elif game_hud != null:
		game_hud.show_match_result(winner_team, summary)


# ---------------------------------------------------------------------------
# Signal Handlers
# ---------------------------------------------------------------------------
func _on_hud_start_match_requested(settings: Dictionary) -> void:
	start_match(settings)


func _on_hud_resume_requested() -> void:
	set_match_paused(false)


func _on_hud_restart_match_requested() -> void:
	restart_match()


func _on_hud_return_to_menu_requested() -> void:
	return_to_menu()


func _on_hud_quit_requested() -> void:
	get_tree().quit(0)


func _on_hud_sensitivity_changed(val: float) -> void:
	var cfg_node := get_node_or_null("/root/GameConfig")
	if cfg_node != null:
		var ms: Dictionary = cfg_node.get("match_settings")
		ms["mouse_sensitivity"] = val


func _on_hud_volume_changed(linear: float) -> void:
	if audio_manager != null:
		audio_manager.set_master_volume(linear)


func _on_hud_mute_toggled(muted: bool) -> void:
	if audio_manager != null:
		audio_manager.set_muted(muted)


func _on_hud_graphics_preset_changed(preset: String) -> void:
	if is_instance_valid(atmosphere):
		atmosphere.set_graphics_preset(preset)
	if is_instance_valid(vfx_manager):
		vfx_manager.set_graphics_preset(preset)
	var ev := get_node_or_null("/root/GameEvents")
	if ev != null and ev.has_signal("graphics_preset_changed"):
		ev.emit_signal("graphics_preset_changed", preset)


func _on_camera_mode_changed(_is_third_person: bool) -> void:
	if is_instance_valid(vfx_manager) and is_instance_valid(player):
		vfx_manager.attach_shake_camera(player.get_active_camera())


func _on_player_died(killer_name: String, weapon_id: String) -> void:
	if not in_match or match_ended_flag:
		return
	_player_dead = true
	_death_elapsed = 0.0
	_player_respawn_timer = _GameConfig.RESPAWN_DELAY
	_last_killer_name = killer_name
	_last_kill_source = weapon_id
	var ev := get_node_or_null("/root/GameEvents")
	if ev != null:
		ev.emit_signal("killfeed_entry", killer_name, player.actor_name if is_instance_valid(player) else "科大战士", weapon_id, false, weapon_id == "debris")
	_push_live_hud_telemetry(0.0)


func _on_actor_killed(
	victim_name: String,
	_victim_team: int,
	killer_name: String,
	killer_team: int,
	_weapon_id: String,
	_is_headshot: bool,
	is_debris_crush: bool
) -> void:
	if not in_match or match_ended_flag:
		return

	var p_name: String = player.actor_name if player != null else "科大战士"
	var mode_str := str(current_settings.get("mode", "tdm")).to_lower()

	if victim_name == p_name:
		player_deaths += 1
	if killer_name == p_name and victim_name != p_name:
		player_kills += 1
		if is_debris_crush:
			player_crush_kills += 1

	if mode_str == "tdm":
		if killer_team == _GameConfig.TEAM_DEFENDERS:
			team_scores[_GameConfig.TEAM_DEFENDERS] = int(team_scores[_GameConfig.TEAM_DEFENDERS]) + 1
			team_scores["blue"] = team_scores[_GameConfig.TEAM_DEFENDERS]
		elif killer_team == _GameConfig.TEAM_RAIDERS:
			team_scores[_GameConfig.TEAM_RAIDERS] = int(team_scores[_GameConfig.TEAM_RAIDERS]) + 1
			team_scores["red"] = team_scores[_GameConfig.TEAM_RAIDERS]
	team_scores["player"] = player_kills

	var ev := get_node_or_null("/root/GameEvents")
	if ev != null:
		ev.emit_signal("score_updated", team_scores, _build_leaderboard_rows())

	_check_victory_condition()


# ---------------------------------------------------------------------------
# Automated Native RTX 5060 Forward+ QA Driver Hook
# Supports: --qa-capture (qa_runner.gd), --qa-stress (stress_and_ads_qa.gd),
#           --qa-v2 (upgrade_v2_qa.gd), --qa-script <res:// or absolute .gd path>
# ---------------------------------------------------------------------------
func _check_and_launch_qa_driver() -> void:
	var combined_args: PackedStringArray = PackedStringArray()
	combined_args.append_array(OS.get_cmdline_user_args())
	combined_args.append_array(OS.get_cmdline_args())

	var qa_path := ""
	for i in range(combined_args.size()):
		var a := combined_args[i]
		if a == "--qa-script" and i + 1 < combined_args.size():
			qa_path = combined_args[i + 1]
			break
		elif a == "--qa-v3":
			qa_path = "res://scripts/qa/upgrade_v3_qa.gd"
			break
		elif a == "--qa-v2":
			qa_path = "res://scripts/qa/upgrade_v2_qa.gd" if ResourceLoader.exists("res://scripts/qa/upgrade_v2_qa.gd") else "res://scripts/qa/upgrade_qa.gd"
			break
		elif a == "--qa-stress":
			qa_path = "res://scripts/qa/stress_and_ads_qa.gd"
			break
		elif a == "--qa-capture":
			qa_path = "res://scripts/qa/qa_runner.gd"

	if qa_path == "":
		return

	_qa_mode = true
	if is_instance_valid(game_hud):
		game_hud.auto_quit_on_button = false

	var qa_script: GDScript = null
	if ResourceLoader.exists(qa_path):
		qa_script = load(qa_path) as GDScript
	elif FileAccess.file_exists(qa_path):
		var dyn := GDScript.new()
		dyn.source_code = FileAccess.get_file_as_string(qa_path)
		if dyn.reload() == OK:
			qa_script = dyn
	if qa_script == null:
		push_warning("[Main] QA flag requested, but %s could not be loaded." % qa_path)
		return
	var qa_node: Node = qa_script.new()
	qa_node.name = "QARunner"
	qa_node.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(qa_node)
	if qa_node.has_method("run_qa"):
		qa_node.call_deferred("run_qa", self)
	elif qa_node.has_method("run_stress_qa"):
		qa_node.call_deferred("run_stress_qa", self)

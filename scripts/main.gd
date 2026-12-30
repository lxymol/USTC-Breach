extends Node3D
## Master Game Integration & Match Loop Orchestrator for USTC Campus Combat (Godot 4.8 Forward+ / Jolt)
## Supports BOTH 100%-identical OFFLINE singleplayer AND Listen-Server Multiplayer (Host / Client via ENet).
## Mounts AtmosphereController, CampusWorld, VFXManager, AudioManager, PlayerController, BotManager,
## RemotePlayers, and GameHUD. Handles CLI dual-window self-test flags and automated QA driver hooks.

const AtmosphereControllerScript := preload("res://scripts/effects/atmosphere_controller.gd")
const CampusWorldScript := preload("res://scripts/world/campus_world.gd")
const VFXManagerScript := preload("res://scripts/effects/vfx_manager.gd")
const AudioManagerScript := preload("res://scripts/effects/audio_manager.gd")
const BotManagerScript := preload("res://scripts/ai/bot_manager.gd")
const GameHUDScript := preload("res://scripts/ui/game_hud.gd")
const PlayerControllerScript := preload("res://scripts/player/player_controller.gd")
const RemotePlayerScript := preload("res://scripts/player/remote_player.gd")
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
var menu_hero_stage: MenuHeroStage = null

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

# Multiplayer Orchestration State (untyped Dict values for Release-safe is_instance_valid checks!)
var _remote_players_root: Node3D = null
var _remote_players: Dictionary = {} # peer_id: int -> RemotePlayer
var _bot_sync_accum: float = 0.0
var _score_sync_accum: float = 0.0
var _cli_opts: Dictionary = {}
var _auto_started_mp: bool = false
var _mp_orb_seq: int = 1

var _has_started_once: bool = false
var _player_dead: bool = false
var _death_elapsed: float = 0.0
var _player_respawn_timer: float = -1.0
var _last_killer_name: String = ""
var _last_kill_source: String = ""
var _menu_orbit_time: float = 0.0
var _menu_view_name: String = "home"
var _menu_preview_mode: String = "rifle"
var _menu_cam_cur_pos: Vector3 = Vector3.ZERO
var _menu_cam_cur_look: Vector3 = Vector3.ZERO
var _menu_cam_cur_fov: float = 42.0
var _menu_cam_initialized: bool = false
var _menu_mouse_norm: Vector2 = Vector2.ZERO
var _menu_mouse_smoothed: Vector2 = Vector2.ZERO
var _menu_mouse_moved: bool = false
var _scoreboard_refresh_accum: float = 0.0
var _qa_mode: bool = false

const INSTANT_RESPAWN_GRACE_SEC: float = 0.25
const BOT_SYNC_INTERVAL: float = 0.05   # 20Hz Host -> Client bot snapshot sync
const SCORE_SYNC_INTERVAL: float = 1.0  # 1Hz Host -> Client clock & scoreboard sync


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_parse_cli_flags()
	_apply_window_cli_flags()

	menu_camera = get_node_or_null("MenuCamera") as Camera3D
	if menu_camera == null:
		menu_camera = Camera3D.new()
		menu_camera.name = "MenuCamera"
		menu_camera.fov = 42.0
		menu_camera.far = 1100.0
		add_child(menu_camera)
	else:
		menu_camera.fov = 42.0

	_mount_subsystems()
	_connect_signals()
	_enter_title_menu_state(false)
	_apply_post_mount_cli_flags()

	print("[USTC Campus Combat] Integrated Native Desktop Ready | Godot %s | Fine Blocks: %d | Wings: %d | Trees: %d" % [
		Engine.get_version_info().get("string", "4.8"),
		campus_world.destruction_system.get_total_block_count() if is_instance_valid(campus_world) and is_instance_valid(campus_world.destruction_system) else 0,
		campus_world.destruction_system.get_wing_ids().size() if is_instance_valid(campus_world) and is_instance_valid(campus_world.destruction_system) and campus_world.destruction_system.has_method("get_wing_ids") else 0,
		campus_world.get_world_stats().get("total_trees", 0) if is_instance_valid(campus_world) else 0,
	])

	_check_and_launch_qa_driver()


func _exit_tree() -> void:
	_disconnect_signals()
	_clear_remote_players()


func _net() -> Node:
	return get_node_or_null("/root/NetworkManager")


func _is_mp() -> bool:
	var nm := _net()
	return nm != null and bool(nm.call("is_multiplayer"))


func _is_host() -> bool:
	var nm := _net()
	return nm != null and bool(nm.call("is_host"))


func _is_client() -> bool:
	var nm := _net()
	return nm != null and bool(nm.call("is_client"))


func get_remote_players() -> Dictionary:
	return _remote_players


# ---------------------------------------------------------------------------
# Dual-Window Same-PC Testing CLI Flags
# Supports: --windowed, --win-rect x,y,w,h, --mute, --nick <name>, --port <p>,
#           --auto-host, --auto-join <addr[:port]>, --auto-start
# ---------------------------------------------------------------------------
func _parse_cli_flags() -> void:
	_cli_opts = {
		"windowed": false,
		"win_rect": [],
		"mute": false,
		"nick": "",
		"port": 7777,
		"auto_host": false,
		"auto_join": "",
		"auto_start": false,
	}
	var combined: PackedStringArray = PackedStringArray()
	combined.append_array(OS.get_cmdline_args())
	combined.append_array(OS.get_cmdline_user_args())

	var i := 0
	while i < combined.size():
		var a := str(combined[i])
		match a:
			"--windowed":
				_cli_opts["windowed"] = true
			"--mute":
				_cli_opts["mute"] = true
			"--auto-host":
				_cli_opts["auto_host"] = true
			"--auto-start":
				_cli_opts["auto_start"] = true
			"--win-rect":
				if i + 1 < combined.size():
					var parts := str(combined[i + 1]).split(",")
					if parts.size() == 4:
						_cli_opts["win_rect"] = [parts[0].to_int(), parts[1].to_int(), parts[2].to_int(), parts[3].to_int()]
						_cli_opts["windowed"] = true
					i += 1
			"--nick":
				if i + 1 < combined.size():
					_cli_opts["nick"] = str(combined[i + 1]).strip_edges()
					i += 1
			"--port":
				if i + 1 < combined.size():
					var p := str(combined[i + 1]).to_int()
					if p >= 1024 and p <= 65535:
						_cli_opts["port"] = p
					i += 1
			"--auto-join":
				if i + 1 < combined.size():
					_cli_opts["auto_join"] = str(combined[i + 1]).strip_edges()
					i += 1
		i += 1


func _apply_window_cli_flags() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var nick := str(_cli_opts.get("nick", ""))
	if nick != "":
		DisplayServer.window_set_title("USTC 校园战境 — %s" % nick)
	if bool(_cli_opts.get("windowed", false)):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	var rect: Array = _cli_opts.get("win_rect", [])
	if rect.size() == 4:
		var rx := int(rect[0])
		var ry := int(rect[1])
		var rw := maxi(640, int(rect[2]))
		var rh := maxi(360, int(rect[3]))
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_size(Vector2i(rw, rh))
		DisplayServer.window_set_position(Vector2i(rx, ry))


func _apply_post_mount_cli_flags() -> void:
	var nick := str(_cli_opts.get("nick", ""))
	var nm := _net()
	if nm != null and nick != "":
		nm.set("local_nickname", nick)

	if bool(_cli_opts.get("mute", false)):
		if is_instance_valid(audio_manager):
			audio_manager.set_muted(true)
		if is_instance_valid(game_hud):
			game_hud.set("_is_muted_state", true)
			if game_hud.has_method("_refresh_quick_toggles"):
				game_hud.call("_refresh_quick_toggles")

	var port := int(_cli_opts.get("port", 7777))
	if bool(_cli_opts.get("auto_host", false)) and nm != null:
		var host_nick := nick if nick != "" else "房主_科大1号"
		if is_instance_valid(game_hud):
			game_hud.select_menu_tab("host")
		var err: Error = nm.call("host_room", {
			"host_name": host_nick,
			"room_name": "%s的房间" % host_nick,
			"port": port,
			"mode": "tdm",
			"max_players": 8,
			"bot_count": 4,
			"target_score": 25,
		})
		if err == OK and is_instance_valid(game_hud):
			game_hud.show_multiplayer_lobby()
		_set_menu_stage_view("lobby" if err == OK else "host", true)
		_refresh_menu_squad()
	elif str(_cli_opts.get("auto_join", "")) != "" and nm != null:
		var target := str(_cli_opts.get("auto_join", ""))
		var join_nick := nick if nick != "" else "校友_科大2号"
		if is_instance_valid(game_hud):
			game_hud.select_menu_tab("join")
		_set_menu_stage_view("join", true)
		nm.call("join_room", target, port, join_nick)
		_refresh_menu_squad()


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

	# 5b. Remote Multiplayer Players Container
	_remote_players_root = Node3D.new()
	_remote_players_root.name = "RemotePlayers"
	_remote_players_root.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_remote_players_root)

	# 5c. Live Ground-Level 3D Hero & Multiplayer Squad Menu Stage on Sunlit Guo Moruo Square
	menu_hero_stage = MenuHeroStage.new()
	menu_hero_stage.name = "MenuHeroStage"
	menu_hero_stage.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(menu_hero_stage)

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
	bot_manager.set_host_damage_cb(Callable(self, "_on_host_bot_damaged_actor"))
	bot_manager.set_combat_enabled(false)

	# 7. PvZ:GW Tactical CJK HUD, Multiplayer Lobby, Circular USTC Radar, Pause & Scoreboard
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

	var orb_seed := 0
	var nm := _net()
	if nm != null and bool(nm.call("is_host")):
		_mp_orb_seq += 1
		orb_seed = ((Time.get_ticks_msec() * 31) ^ (_mp_orb_seq * 7919)) & 0x7FFFFFFF
		if orb_seed == 0:
			orb_seed = 1958
		nm.call("broadcast_magic_orb", origin, dir, owner_id, owner_name, team, orb_seed)
	return StraightBombScript.spawn_straight_bomb(self, origin, dir, owner_id, owner_name, team, valid_rids, null, orb_seed, false)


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
		if game_hud.has_signal("multiplayer_match_start_requested"):
			game_hud.connect("multiplayer_match_start_requested", _on_hud_multiplayer_match_start_requested)
		if game_hud.has_signal("multiplayer_leave_requested"):
			game_hud.connect("multiplayer_leave_requested", _on_hud_multiplayer_leave_requested)
		_safe_connect(game_hud, "menu_view_changed", _on_hud_menu_view_changed)
		_safe_connect(game_hud, "menu_hero_preview_changed", _on_hud_menu_hero_preview_changed)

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

	# Connect NetworkManager orchestration signals (CampusWorld owns the 5 destruction signals directly!)
	var nm := _net()
	if nm != null:
		nm.call("set_late_join_spawn_provider", Callable(self, "_provide_late_join_spawn"))
		_safe_connect(nm, "net_match_started", _on_net_match_started)
		_safe_connect(nm, "net_returned_to_lobby", _on_net_returned_to_lobby)
		_safe_connect(nm, "lobby_updated", _on_net_lobby_updated)
		_safe_connect(nm, "network_status_changed", _on_net_status_changed)
		_safe_connect(nm, "peer_joined", _on_net_peer_joined)
		_safe_connect(nm, "peer_left", _on_net_peer_left)
		_safe_connect(nm, "disconnected_from_network", _on_net_disconnected_from_network)
		_safe_connect(nm, "remote_player_state_received", _on_net_remote_player_state_received)
		_safe_connect(nm, "remote_bot_snapshots_received", _on_net_remote_bot_snapshots_received)
		_safe_connect(nm, "net_damage_requested", _on_net_damage_requested)
		_safe_connect(nm, "net_debris_crush_requested", _on_net_debris_crush_requested)
		_safe_connect(nm, "net_respawn_requested", _on_net_respawn_requested)
		_safe_connect(nm, "net_actor_damaged_received", _on_net_actor_damaged_received)
		_safe_connect(nm, "net_actor_killed_received", _on_net_actor_killed_received)
		_safe_connect(nm, "net_score_updated", _on_net_score_updated)
		_safe_connect(nm, "net_player_respawned", _on_net_player_respawned)
		_safe_connect(nm, "net_bullet_vfx_received", _on_net_bullet_vfx_received)
		_safe_connect(nm, "net_magic_orb_received", _on_net_magic_orb_received)
		_safe_connect(nm, "net_match_ended", _on_net_match_ended)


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

	if game_hud != null:
		_safe_disconnect(game_hud, "menu_view_changed", _on_hud_menu_view_changed)
		_safe_disconnect(game_hud, "menu_hero_preview_changed", _on_hud_menu_hero_preview_changed)

	var nm := _net()
	if nm != null:
		_safe_disconnect(nm, "net_match_started", _on_net_match_started)
		_safe_disconnect(nm, "net_returned_to_lobby", _on_net_returned_to_lobby)
		_safe_disconnect(nm, "lobby_updated", _on_net_lobby_updated)
		_safe_disconnect(nm, "network_status_changed", _on_net_status_changed)
		_safe_disconnect(nm, "peer_joined", _on_net_peer_joined)
		_safe_disconnect(nm, "peer_left", _on_net_peer_left)
		_safe_disconnect(nm, "disconnected_from_network", _on_net_disconnected_from_network)
		_safe_disconnect(nm, "remote_player_state_received", _on_net_remote_player_state_received)
		_safe_disconnect(nm, "remote_bot_snapshots_received", _on_net_remote_bot_snapshots_received)
		_safe_disconnect(nm, "net_damage_requested", _on_net_damage_requested)
		_safe_disconnect(nm, "net_debris_crush_requested", _on_net_debris_crush_requested)
		_safe_disconnect(nm, "net_respawn_requested", _on_net_respawn_requested)
		_safe_disconnect(nm, "net_actor_damaged_received", _on_net_actor_damaged_received)
		_safe_disconnect(nm, "net_actor_killed_received", _on_net_actor_killed_received)
		_safe_disconnect(nm, "net_score_updated", _on_net_score_updated)
		_safe_disconnect(nm, "net_player_respawned", _on_net_player_respawned)
		_safe_disconnect(nm, "net_bullet_vfx_received", _on_net_bullet_vfx_received)
		_safe_disconnect(nm, "net_magic_orb_received", _on_net_magic_orb_received)
		_safe_disconnect(nm, "net_match_ended", _on_net_match_ended)


func _safe_connect(obj: Object, sig: String, cb: Callable) -> void:
	if obj != null and obj.has_signal(sig) and not obj.is_connected(sig, cb):
		obj.connect(sig, cb)


func _safe_disconnect(obj: Object, sig: String, cb: Callable) -> void:
	if obj != null and obj.has_signal(sig) and obj.is_connected(sig, cb):
		obj.disconnect(sig, cb)


# ---------------------------------------------------------------------------
# Input & Frame Loop
# ---------------------------------------------------------------------------
func _input(event: InputEvent) -> void:
	if not in_match and not _qa_mode and DisplayServer.get_name() != "headless":
		if event is InputEventMouseMotion:
			var vp := get_viewport()
			if vp != null:
				var sz: Vector2 = vp.get_visible_rect().size
				if sz.x > 10.0 and sz.y > 10.0:
					var pos: Vector2 = (event as InputEventMouseMotion).position
					_menu_mouse_norm = Vector2(
						clampf((pos.x / sz.x) * 2.0 - 1.0, -1.0, 1.0),
						clampf((pos.y / sz.y) * 2.0 - 1.0, -1.0, 1.0)
					)
					_menu_mouse_moved = true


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
			_request_or_perform_local_respawn()
			return


func _process(delta: float) -> void:
	if not in_match:
		_update_menu_panoramic_camera(delta)
		if is_instance_valid(menu_hero_stage):
			menu_hero_stage.tick_stage(delta)
		return

	var mp := _is_mp()
	# In OFFLINE mode pause freezes match logic; in MULTIPLAYER simulation & network sync continue!
	if (is_match_paused and not mp) or match_ended_flag:
		return

	# Match countdown timer (authoritative on Host/Offline; smooth client estimate synced every 1s)
	match_time_remaining = maxf(0.0, match_time_remaining - delta)
	if match_time_remaining <= 0.0 and not _is_client():
		_finish_match_by_score()
		return

	# Player death grace / instant-Space / auto-respawn countdown
	if _player_dead:
		_death_elapsed += delta
		if not is_match_paused and _death_elapsed >= INSTANT_RESPAWN_GRACE_SEC and Input.is_action_just_pressed("jump"):
			_request_or_perform_local_respawn()
		elif _player_respawn_timer > 0.0:
			_player_respawn_timer -= delta
			if _player_respawn_timer <= 0.0:
				_request_or_perform_local_respawn()

	# Host 20Hz Bot Snapshots + 1Hz Score/Clock Sync
	if _is_host():
		var nm := _net()
		if nm != null:
			_bot_sync_accum += delta
			if _bot_sync_accum >= BOT_SYNC_INTERVAL:
				_bot_sync_accum = 0.0
				if is_instance_valid(bot_manager):
					nm.call("broadcast_bot_snapshots", bot_manager.get_network_snapshots())
			_score_sync_accum += delta
			if _score_sync_accum >= SCORE_SYNC_INTERVAL:
				_score_sync_accum = 0.0
				nm.call("broadcast_score_update", team_scores, _build_leaderboard_rows(), match_time_remaining)

	_push_live_hud_telemetry(delta)


func _get_menu_camera_preset(view_name: String) -> Dictionary:
	var anchor: Vector3 = MenuHeroStage.STAGE_ANCHOR
	match view_name.strip_edges().to_lower():
		"single":
			return {
				"pos": anchor + Vector3(-0.18, 1.24, 3.28),
				"look": anchor + Vector3(-0.92, 1.06, 0.0),
				"fov": 40.0,
			}
		"host":
			return {
				"pos": anchor + Vector3(0.08, 1.34, 4.48),
				"look": anchor + Vector3(-1.66, 1.06, -0.35),
				"fov": 44.0,
			}
		"join":
			return {
				"pos": anchor + Vector3(0.32, 1.30, 4.18),
				"look": anchor + Vector3(-1.32, 1.06, -0.25),
				"fov": 43.0,
			}
		"lobby":
			return {
				"pos": anchor + Vector3(0.15, 1.44, 5.75),
				"look": anchor + Vector3(-1.73, 1.04, -0.52),
				"fov": 46.0,
			}
		"loadout":
			return {
				"pos": anchor + Vector3(0.22, 1.32, 2.38),
				"look": anchor + Vector3(-0.48, 1.18, -0.06),
				"fov": 36.0,
			}
		_:
			# "home": 35mm cinematic Hero framing at right-center third (~65% X),
			# Guo Moruo Statue centered cleanly left of Hero, First Teaching Building filling sunlit midground!
			return {
				"pos": anchor + Vector3(0.18, 1.24, 3.55),
				"look": anchor + Vector3(-0.78, 1.05, 0.0),
				"fov": 42.0,
			}


func _set_menu_stage_view(view_name: String, instant: bool = false) -> void:
	var norm := view_name.strip_edges().to_lower()
	if norm == "":
		norm = "home"
	_menu_view_name = norm
	if is_instance_valid(menu_hero_stage):
		menu_hero_stage.set_show_hero_nameplate(norm == "lobby" and _is_mp())
	if instant or not _menu_cam_initialized:
		var preset := _get_menu_camera_preset(_menu_view_name)
		_menu_cam_cur_pos = preset["pos"]
		_menu_cam_cur_look = preset["look"]
		_menu_cam_cur_fov = float(preset["fov"])
		_menu_cam_initialized = true
		if menu_camera != null:
			menu_camera.fov = _menu_cam_cur_fov
			menu_camera.global_position = _menu_cam_cur_pos
			menu_camera.look_at(_menu_cam_cur_look, Vector3.UP)


func set_menu_view_for_qa(view_name: String, instant: bool = true) -> void:
	_set_menu_stage_view(view_name, instant)


func set_menu_hero_preview_for_qa(preview_mode: String) -> void:
	_on_hud_menu_hero_preview_changed(preview_mode)


func _refresh_menu_squad() -> void:
	if not is_instance_valid(menu_hero_stage):
		return
	var nm := _net()
	if nm == null or not bool(nm.call("is_multiplayer")):
		menu_hero_stage.sync_squad_lineup(false, 0, "blue", "", {})
		return
	var local_id: int = int(nm.call("get_local_peer_id"))
	var peers_dict: Dictionary = nm.get("peers")
	var local_info: Dictionary = nm.call("get_peer_info", local_id)
	var local_team: String = str(local_info.get("team", "blue"))
	var local_nick: String = str(local_info.get("name", nm.get("local_nickname")))
	menu_hero_stage.sync_squad_lineup(true, local_id, local_team, local_nick, peers_dict)
	menu_hero_stage.set_show_hero_nameplate(_menu_view_name == "lobby")


func _update_menu_panoramic_camera(delta: float) -> void:
	if menu_camera == null:
		return
	_menu_orbit_time += delta
	var preset := _get_menu_camera_preset(_menu_view_name)
	var target_pos: Vector3 = preset["pos"]
	var target_look: Vector3 = preset["look"]
	var target_fov: float = float(preset["fov"])

	if not _menu_cam_initialized or delta <= 0.0:
		_menu_cam_cur_pos = target_pos
		_menu_cam_cur_look = target_look
		_menu_cam_cur_fov = target_fov
		_menu_cam_initialized = true
	else:
		var smooth: float = 1.0 - exp(-delta * 5.4)
		_menu_cam_cur_pos = _menu_cam_cur_pos.lerp(target_pos, smooth)
		_menu_cam_cur_look = _menu_cam_cur_look.lerp(target_look, smooth)
		_menu_cam_cur_fov = lerpf(_menu_cam_cur_fov, target_fov, smooth)

	# Cinema-subtle mouse-cursor parallax (±0.22m X / ±0.08m Y), strictly guarded for headless & QA!
	var allow_parallax: bool = (not _qa_mode) and (DisplayServer.get_name() != "headless") and _menu_mouse_moved
	var desired_mouse: Vector2 = _menu_mouse_norm if allow_parallax else Vector2.ZERO
	_menu_mouse_smoothed = _menu_mouse_smoothed.lerp(desired_mouse, 1.0 - exp(-maxf(delta, 0.0) * 6.0))

	var fwd: Vector3 = (_menu_cam_cur_look - _menu_cam_cur_pos).normalized()
	if fwd.length_squared() < 0.001:
		fwd = Vector3.FORWARD
	var right: Vector3 = fwd.cross(Vector3.UP).normalized()
	var up: Vector3 = right.cross(fwd).normalized()

	# Gentle slow handheld cinema breath (0.018m) disabled in QA mode for deterministic screenshots
	var breath_x: float = 0.0 if _qa_mode else sin(_menu_orbit_time * 0.52) * 0.020
	var breath_y: float = 0.0 if _qa_mode else cos(_menu_orbit_time * 0.37) * 0.012
	var parallax_offset: Vector3 = right * (_menu_mouse_smoothed.x * 0.22 + breath_x) + up * (-_menu_mouse_smoothed.y * 0.08 + breath_y)

	menu_camera.fov = _menu_cam_cur_fov
	menu_camera.global_position = _menu_cam_cur_pos + parallax_offset
	menu_camera.look_at(_menu_cam_cur_look + parallax_offset * 0.18, Vector3.UP)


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

	# Append remote human players onto the circular USTC radar!
	for pid in _remote_players.keys():
		var raw_rp: Variant = _remote_players[pid]
		if not is_instance_valid(raw_rp) or not (raw_rp is RemotePlayerScript):
			continue
		var rp := raw_rp as RemotePlayerScript
		entities.append({
			"id": rp.actor_id,
			"name": rp.actor_name,
			"team": rp.team,
			"team_id": rp.team_id,
			"pos": rp.global_position,
			"yaw": rp.rotation.y,
			"alive": rp.alive,
			"hp_ratio": rp.hp / maxf(rp.max_hp, 1.0),
			"state": "remote",
			"is_bot": false,
		})

	var destroyed_cnt: int = campus_world.destruction_system.get_destroyed_block_count() if is_instance_valid(campus_world) and is_instance_valid(campus_world.destruction_system) else 0
	var crater_cnt: int = campus_world.get_crater_count() if is_instance_valid(campus_world) and campus_world.has_method("get_crater_count") else 0
	var collapsed_cnt: int = campus_world.destruction_system.get_collapsed_wing_count() if is_instance_valid(campus_world) and is_instance_valid(campus_world.destruction_system) and campus_world.destruction_system.has_method("get_collapsed_wing_count") else 0

	var pull_spd: float = float(pstate.get("grapple_pull_speed", 0.0))
	if is_instance_valid(player.grapple_controller) and player.grapple_controller.has_method("get_pull_speed"):
		pull_spd = maxf(pull_spd, float(player.grapple_controller.call("get_pull_speed")))
	if is_instance_valid(audio_manager) and audio_manager.has_method("set_grapple_reel_speed"):
		audio_manager.set_grapple_reel_speed(pull_spd)

	var nm := _net()
	var ping_ms: int = int(nm.call("get_ping_ms")) if nm != null else 0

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
		"ping_ms": ping_ms,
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
# Full Match Lifecycle API (OFFLINE Singleplayer 100% Preserved + Multiplayer!)
# ---------------------------------------------------------------------------
func start_match(settings: Dictionary = {}) -> void:
	# Starting a singleplayer match guarantees clean OFFLINE state
	var nm := _net()
	if nm != null and bool(nm.call("is_multiplayer")):
		nm.call("leave_room", false)

	_begin_match_internal(settings, {}, 0, false)


func _begin_match_internal(settings: Dictionary, spawn_map: Dictionary, _match_seed: int, is_net_match: bool) -> void:
	get_tree().paused = false
	is_match_paused = false
	match_ended_flag = false
	_player_dead = false
	_death_elapsed = 0.0
	_player_respawn_timer = -1.0
	_last_killer_name = ""
	_last_kill_source = ""
	_bot_sync_accum = 0.0
	_score_sync_accum = 0.0

	_clear_remote_players()

	var merged: Dictionary = _GameConfig.DEFAULT_MATCH_SETTINGS.duplicate(true)
	if not is_net_match and game_hud != null:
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

	var mode_str := str(current_settings.get("mode", "tdm")).to_lower()
	var nm := _net()
	var spawn_pos: Vector3 = Vector3(0.0, 0.2, -32.0)
	var spawn_yaw: float = PI

	if is_net_match and nm != null:
		var my_id: int = int(nm.call("get_local_peer_id"))
		var my_info: Dictionary = nm.call("get_peer_info", my_id)
		var my_nick: String = str(my_info.get("name", nm.get("local_nickname")))
		var my_team: String = str(my_info.get("team", "ffa" if mode_str == "ffa" else "blue"))
		if spawn_map.has(my_id) and spawn_map[my_id] is Dictionary:
			var sp: Dictionary = spawn_map[my_id]
			spawn_pos = sp.get("pos", spawn_pos)
			spawn_yaw = float(sp.get("yaw", spawn_yaw))
		else:
			var fb := _pick_peer_spawn(my_team, [])
			spawn_pos = fb["pos"]
			spawn_yaw = float(fb["yaw"])

		player.configure_network_identity(my_id, my_nick, my_team)
		player.visible = true
		player.set_input_enabled(true)
		player.respawn(spawn_pos, spawn_yaw)

		# Spawn RemotePlayers for all other peers already in the room
		var peers_dict: Dictionary = nm.get("peers")
		for raw_pid in peers_dict.keys():
			var pid: int = int(raw_pid)
			if pid == my_id or pid <= 0:
				continue
			var pinfo: Dictionary = peers_dict[raw_pid]
			var r_pos := Vector3(0.0, 0.2, 104.0)
			var r_yaw := 0.0
			if spawn_map.has(pid) and spawn_map[pid] is Dictionary:
				r_pos = (spawn_map[pid] as Dictionary).get("pos", r_pos)
				r_yaw = float((spawn_map[pid] as Dictionary).get("yaw", r_yaw))
			_ensure_remote_player(pid, pinfo, r_pos, r_yaw)
	else:
		var blue_spawns: Array[Vector3] = campus_world.get_spawn_points("blue") if campus_world != null else _GameConfig.SPAWN_POINTS_DEFENDERS
		if not blue_spawns.is_empty():
			spawn_pos = blue_spawns[0]
		player.actor_id = "player"
		player.actor_name = "科大战士"
		player.set_team("ffa" if mode_str == "ffa" else "blue")
		player.visible = true
		player.set_input_enabled(true)
		player.respawn(spawn_pos, spawn_yaw)

	# Activate player camera & attach VFX noise shake; hide MenuHeroStage for zero combat FPS cost!
	if is_instance_valid(menu_hero_stage):
		menu_hero_stage.set_stage_active(false)
	if menu_camera != null:
		menu_camera.current = false
	var active_cam: Camera3D = player.get_active_camera()
	if active_cam != null:
		active_cam.current = true
	if vfx_manager != null:
		vfx_manager.attach_shake_camera(active_cam)

	# Spawn AI bots (Offline or Host runs real AI; Client runs proxy mode driven by 20Hz snapshots!)
	if bot_manager != null:
		if is_net_match and _is_client():
			bot_manager.clear_bots()
			bot_manager.set_combat_enabled(false)
		else:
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
	# Never freeze SceneTree in multiplayer so ENet keeps ticking & peers stay synced!
	get_tree().paused = paused and not _is_mp()
	if player != null:
		player.set_input_enabled(not paused)
	if game_hud != null:
		game_hud.set_paused(paused)
	var ev := get_node_or_null("/root/GameEvents")
	if ev != null:
		ev.emit_signal("match_paused", paused)


func restart_match() -> void:
	if _is_host():
		_on_hud_multiplayer_match_start_requested(current_settings)
	elif not _is_client():
		start_match(current_settings)


func return_to_menu() -> void:
	var nm := _net()
	if nm != null and bool(nm.call("is_host")):
		nm.call("host_return_to_lobby")
		return
	if nm != null and bool(nm.call("is_client")):
		nm.call("leave_room", false)
	_enter_title_menu_state(true)


func _enter_title_menu_state(reset_world_if_dirty: bool, show_lobby: bool = false) -> void:
	get_tree().paused = false
	in_match = false
	is_match_paused = false
	match_ended_flag = false
	_player_dead = false
	_death_elapsed = 0.0
	_player_respawn_timer = -1.0

	_clear_remote_players()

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
	_menu_mouse_moved = false
	_menu_mouse_norm = Vector2.ZERO
	_menu_mouse_smoothed = Vector2.ZERO
	if is_instance_valid(menu_hero_stage):
		menu_hero_stage.set_stage_active(true)
	_set_menu_stage_view("lobby" if show_lobby else "home", true)
	_refresh_menu_squad()
	if menu_camera != null:
		menu_camera.current = true
		_update_menu_panoramic_camera(0.0)

	if game_hud != null:
		if show_lobby and game_hud.has_method("show_multiplayer_lobby"):
			game_hud.show_multiplayer_lobby()
		else:
			game_hud.show_main_menu()
	var ev_menu := get_node_or_null("/root/GameEvents")
	if ev_menu != null:
		if ev_menu.has_signal("magic_channel_changed"):
			ev_menu.emit_signal("magic_channel_changed", false, false)
		if ev_menu.has_signal("skill_equip_toggled"):
			ev_menu.emit_signal("skill_equip_toggled", false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


# ---------------------------------------------------------------------------
# RemotePlayer Lifecycle & Spawn Helpers
# ---------------------------------------------------------------------------
func _clear_remote_players() -> void:
	for pid in _remote_players.keys():
		var raw_rp: Variant = _remote_players[pid]
		if is_instance_valid(raw_rp) and raw_rp is Node:
			(raw_rp as Node).queue_free()
	_remote_players.clear()


func _ensure_remote_player(peer_id: int, peer_info: Dictionary, spawn_pos: Vector3 = Vector3(0.0, 0.2, 40.0), spawn_yaw: float = 0.0) -> RemotePlayerScript:
	if peer_id <= 0:
		return null
	if _remote_players.has(peer_id):
		var existing: Variant = _remote_players[peer_id]
		if is_instance_valid(existing) and existing is RemotePlayerScript:
			return existing as RemotePlayerScript
		_remote_players.erase(peer_id)

	var rp := RemotePlayerScript.new()
	var nick := str(peer_info.get("name", "玩家_%d" % peer_id))
	var team := str(peer_info.get("team", "red"))
	rp.setup(peer_id, nick, team, spawn_pos, spawn_yaw)
	if is_instance_valid(_remote_players_root):
		_remote_players_root.add_child(rp)
	else:
		add_child(rp)
	_remote_players[peer_id] = rp
	return rp


func _pick_peer_spawn(team_str: String, used_positions: Array[Vector3]) -> Dictionary:
	var mode_str := str(current_settings.get("mode", "tdm")).to_lower()
	var team_key := "all" if mode_str == "ffa" else ("red" if team_str == "red" else "blue")
	var pool: Array[Vector3] = campus_world.get_spawn_points(team_key) if campus_world != null else (
		_GameConfig.SPAWN_POINTS_RAIDERS if team_key == "red" else _GameConfig.SPAWN_POINTS_DEFENDERS
	)
	if pool.is_empty():
		return {"pos": Vector3(0.0, 0.2, -32.0), "yaw": PI}

	var best_pos: Vector3 = pool[0]
	var best_dist: float = -1.0
	for candidate in pool:
		var nearest := 999.0
		for u in used_positions:
			nearest = minf(nearest, candidate.distance_to(u))
		if nearest > best_dist:
			best_dist = nearest
			best_pos = candidate

	var to_center := Vector3(0.0, best_pos.y, 12.0) - best_pos
	var yaw := atan2(-to_center.x, -to_center.z) if to_center.length_squared() > 1.0 else PI
	return {"pos": best_pos, "yaw": yaw}


func _pick_safe_respawn_for_team(team_str: String) -> Dictionary:
	var mode_str := str(current_settings.get("mode", "tdm")).to_lower()
	var pool_key := "all" if mode_str == "ffa" else ("red" if team_str == "red" else "blue")
	var pool: Array[Vector3] = campus_world.get_spawn_points(pool_key) if campus_world != null else _GameConfig.SPAWN_POINTS_DEFENDERS
	var best_pos: Vector3 = pool[0] if not pool.is_empty() else Vector3(0.0, 0.2, -32.0)
	var best_dist: float = -1.0

	var enemies: Array[Vector3] = []
	if bot_manager != null:
		for b in bot_manager.get_all_bots():
			if is_instance_valid(b) and b.is_alive():
				if mode_str == "ffa" or str(b.team) != team_str:
					enemies.append(b.global_position)
	for pid in _remote_players.keys():
		var raw_rp: Variant = _remote_players[pid]
		if is_instance_valid(raw_rp) and raw_rp is RemotePlayerScript:
			var rp := raw_rp as RemotePlayerScript
			if rp.alive and (mode_str == "ffa" or rp.team != team_str):
				enemies.append(rp.global_position)
	if is_instance_valid(player) and player.is_alive() and (mode_str == "ffa" or player.team != team_str):
		enemies.append(player.global_position)

	for candidate in pool:
		var nearest := 999.0
		for ep in enemies:
			nearest = minf(nearest, candidate.distance_to(ep))
		if nearest > best_dist:
			best_dist = nearest
			best_pos = candidate

	var to_center := Vector3(0.0, best_pos.y, 12.0) - best_pos
	var yaw := atan2(-to_center.x, -to_center.z) if to_center.length_squared() > 1.0 else PI
	return {"pos": best_pos, "yaw": yaw}


func _provide_late_join_spawn(_peer_id: int, team_str: String) -> Dictionary:
	return _pick_safe_respawn_for_team(team_str)


# ---------------------------------------------------------------------------
# Respawn Handling (Offline Direct vs Multiplayer Host-Authoritative)
# ---------------------------------------------------------------------------
func _request_or_perform_local_respawn() -> void:
	if not _player_dead and is_instance_valid(player) and player.is_alive():
		return
	var nm := _net()
	if nm != null and bool(nm.call("is_multiplayer")):
		_player_respawn_timer = -1.0 # Prevent repeated requests while waiting for Host RPC
		nm.call("request_respawn")
		return
	_respawn_player_now()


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
		_request_or_perform_local_respawn()


func _respawn_player_safely() -> void:
	if not is_instance_valid(player) or not in_match or match_ended_flag:
		return
	_player_dead = false
	_death_elapsed = 0.0
	_player_respawn_timer = -1.0
	var sp := _pick_safe_respawn_for_team(player.team)
	player.respawn(sp["pos"], float(sp["yaw"]))


# ---------------------------------------------------------------------------
# Multiplayer NetworkManager Signal Handlers
# ---------------------------------------------------------------------------
func _on_hud_multiplayer_match_start_requested(settings: Dictionary) -> void:
	var nm := _net()
	if nm == null or not bool(nm.call("is_host")):
		return
	nm.call("update_room_settings", settings)
	var active_settings: Dictionary = (nm.get("room_settings") as Dictionary).duplicate(true)
	current_settings = active_settings

	# Build distinct spawn map for all connected human peers
	var spawn_map: Dictionary = {}
	var used_positions: Array[Vector3] = []
	var peers_dict: Dictionary = nm.get("peers")
	var sorted_ids: Array = peers_dict.keys()
	sorted_ids.sort()
	for raw_pid in sorted_ids:
		var pid: int = int(raw_pid)
		var pinfo: Dictionary = peers_dict[raw_pid]
		var sp := _pick_peer_spawn(str(pinfo.get("team", "blue")), used_positions)
		used_positions.append(sp["pos"])
		spawn_map[pid] = sp

	var seed_val: int = (int(Time.get_unix_time_from_system()) ^ int(Time.get_ticks_msec())) & 0x7FFFFFFF
	if seed_val == 0:
		seed_val = 19580922
	nm.call("host_start_match", spawn_map, seed_val)


func _on_hud_multiplayer_leave_requested() -> void:
	var nm := _net()
	if nm != null:
		nm.call("leave_room", false)
	_enter_title_menu_state(true, false)


func _on_net_match_started(settings: Dictionary, spawn_map: Dictionary, match_seed: int) -> void:
	_begin_match_internal(settings, spawn_map, match_seed, true)
	var nm := _net()
	print("[Main] Multiplayer match started | role=%s | peer_id=%d | remote_players=%d | bots=%d | seed=%d" % [
		str(nm.call("get_role_name")) if nm != null else "?",
		int(nm.call("get_local_peer_id")) if nm != null else 0,
		_remote_players.size(),
		bot_manager.get_all_bots().size() if is_instance_valid(bot_manager) else 0,
		match_seed,
	])


func _on_net_returned_to_lobby() -> void:
	_enter_title_menu_state(true, true)


func _on_net_lobby_updated(_peers_dict: Dictionary, _room_settings: Dictionary) -> void:
	if not in_match:
		_refresh_menu_squad()


func _on_net_status_changed(_role: String, _detail: String) -> void:
	if not in_match:
		_refresh_menu_squad()


func _on_net_peer_joined(peer_id: int, peer_info: Dictionary) -> void:
	var nm := _net()
	if nm == null:
		return
	if not in_match:
		_refresh_menu_squad()
	if peer_id == int(nm.call("get_local_peer_id")):
		return

	# Dual-window QA helper: --auto-start starts match automatically once first client joins!
	if _is_host() and not in_match and bool(_cli_opts.get("auto_start", false)) and not _auto_started_mp:
		_auto_started_mp = true
		call_deferred("_on_hud_multiplayer_match_start_requested", (nm.get("room_settings") as Dictionary).duplicate(true))
		return

	if in_match:
		var sp := _pick_safe_respawn_for_team(str(peer_info.get("team", "red")))
		_ensure_remote_player(peer_id, peer_info, sp["pos"], float(sp["yaw"]))


func _on_net_peer_left(peer_id: int) -> void:
	if not in_match:
		_refresh_menu_squad()
	if _remote_players.has(peer_id):
		var raw_rp: Variant = _remote_players[peer_id]
		if is_instance_valid(raw_rp) and raw_rp is Node:
			(raw_rp as Node).queue_free()
		_remote_players.erase(peer_id)


func _on_net_disconnected_from_network(_reason: String) -> void:
	_auto_started_mp = false
	if in_match:
		_enter_title_menu_state(true, false)
	else:
		_refresh_menu_squad()


func _on_net_remote_player_state_received(peer_id: int, state: Dictionary) -> void:
	if not in_match:
		return
	var nm := _net()
	if nm != null and peer_id == int(nm.call("get_local_peer_id")):
		return
	var rp: RemotePlayerScript = null
	if _remote_players.has(peer_id) and is_instance_valid(_remote_players[peer_id]):
		rp = _remote_players[peer_id] as RemotePlayerScript
	else:
		var pinfo: Dictionary = nm.call("get_peer_info", peer_id) if nm != null else {}
		var pos: Vector3 = state.get("pos", Vector3(0.0, 0.2, 40.0))
		var yaw: float = float(state.get("yaw", 0.0))
		rp = _ensure_remote_player(peer_id, pinfo, pos, yaw)
	if is_instance_valid(rp):
		rp.apply_network_state(state)


func _on_net_remote_bot_snapshots_received(snapshots: Array) -> void:
	if not in_match or not _is_client():
		return
	if is_instance_valid(bot_manager):
		bot_manager.apply_network_snapshots(snapshots)


# ---------------------------------------------------------------------------
# Host-Authoritative Combat Arbitration
# ---------------------------------------------------------------------------
func _on_net_damage_requested(
	attacker_peer_id: int,
	victim_actor_id: String,
	amount: float,
	weapon_id: String,
	hit_pos: Vector3,
	impulse: Vector3,
	is_headshot: bool
) -> void:
	if not _is_host() or not in_match or match_ended_flag:
		return
	var nm := _net()
	if nm == null:
		return
	var a_info: Dictionary = nm.call("get_peer_info", attacker_peer_id)
	var attacker_id: String = "peer_%d" % attacker_peer_id
	var attacker_name: String = str(a_info.get("name", "玩家_%d" % attacker_peer_id))
	var attacker_team: String = str(a_info.get("team", "blue"))
	_host_apply_authoritative_damage(
		victim_actor_id, amount, weapon_id,
		attacker_id, attacker_name, attacker_team,
		hit_pos, impulse, is_headshot, false
	)


func _on_net_debris_crush_requested(
	_victim_peer_id: int,
	victim_actor_id: String,
	amount: float,
	attacker_id: String,
	attacker_name: String,
	hit_pos: Vector3,
	impulse: Vector3
) -> void:
	if not _is_host() or not in_match or match_ended_flag:
		return
	var attacker_team := _resolve_actor_team(attacker_id)
	_host_apply_authoritative_damage(
		victim_actor_id, amount, "debris",
		attacker_id, attacker_name if attacker_name != "" else "倒塌碎块", attacker_team,
		hit_pos, impulse, false, true
	)


func _on_host_bot_damaged_actor(
	victim_actor_id: String,
	amount: float,
	weapon_id: String,
	attacker_id: String,
	attacker_name: String,
	attacker_team: String,
	hit_pos: Vector3,
	impulse: Vector3,
	is_headshot: bool
) -> void:
	if not _is_host() or not in_match or match_ended_flag:
		return
	_host_apply_authoritative_damage(
		victim_actor_id, amount, weapon_id,
		attacker_id, attacker_name, attacker_team,
		hit_pos, impulse, is_headshot, weapon_id == "debris"
	)


func _resolve_actor_team(actor_id: String) -> String:
	if actor_id == "":
		return "ffa"
	var nm := _net()
	if nm != null:
		var pinfo: Dictionary = nm.call("get_peer_by_actor_id", actor_id)
		if not pinfo.is_empty():
			return str(pinfo.get("team", "blue"))
	if is_instance_valid(bot_manager):
		var b := bot_manager.find_bot_by_actor_id(actor_id)
		if is_instance_valid(b):
			return str(b.team)
	return "ffa"


func _is_friendly_fire_blocked(attacker_id: String, attacker_team: String, victim_id: String, victim_team: String, weapon_id: String) -> bool:
	if weapon_id == "debris" or weapon_id == "explosion" or weapon_id == "demolition_bomb":
		if attacker_id == victim_id:
			return false # Allow self blast damage
	if attacker_id == victim_id:
		return true
	var mode_str := str(current_settings.get("mode", "tdm")).to_lower()
	if mode_str == "ffa":
		return false
	if attacker_team == "" or victim_team == "" or attacker_team == "ffa" or victim_team == "ffa":
		return false
	return attacker_team == victim_team


func _host_apply_authoritative_damage(
	victim_actor_id: String,
	amount: float,
	weapon_id: String,
	attacker_id: String,
	attacker_name: String,
	attacker_team: String,
	hit_pos: Vector3,
	impulse: Vector3,
	is_headshot: bool,
	is_crush: bool
) -> void:
	if amount <= 0.0 or victim_actor_id == "":
		return
	var nm := _net()
	if nm == null:
		return

	# Case 1: Victim is Host local player ("peer_1" or "player")
	if is_instance_valid(player) and (victim_actor_id == player.actor_id or victim_actor_id == "peer_1"):
		if not player.is_alive():
			return
		if _is_friendly_fire_blocked(attacker_id, attacker_team, player.actor_id, player.team, weapon_id):
			return
		var new_hp := maxf(0.0, player.hp - amount)
		player.apply_authoritative_damage(amount, new_hp, player.max_hp, weapon_id, attacker_id, attacker_name, hit_pos, impulse, is_headshot)
		nm.call("broadcast_actor_damaged", player.actor_id, amount, new_hp, player.max_hp, hit_pos, attacker_id, attacker_name, weapon_id, is_headshot)
		if new_hp <= 0.0:
			_host_finalize_actor_kill(player.actor_id, player.actor_name, player.team, attacker_id, attacker_name, attacker_team, weapon_id, is_headshot, is_crush)
		return

	# Case 2: Victim is a Remote Human Client ("peer_<id>")
	var vpid := _peer_id_from_actor(victim_actor_id)
	if vpid > 1:
		var peers_dict: Dictionary = nm.get("peers")
		if not peers_dict.has(vpid):
			return
		var vp: Dictionary = peers_dict[vpid]
		if not bool(vp.get("alive", true)):
			return
		var v_team: String = str(vp.get("team", "red"))
		var v_name: String = str(vp.get("name", "玩家_%d" % vpid))
		if _is_friendly_fire_blocked(attacker_id, attacker_team, victim_actor_id, v_team, weapon_id):
			return

		var cur_hp := float(vp.get("hp", 100.0))
		var max_hp_v := float(vp.get("max_hp", 100.0))
		var new_hp := maxf(0.0, cur_hp - amount)
		vp["hp"] = new_hp
		vp["alive"] = new_hp > 0.0

		var rp_node: Node = null
		if _remote_players.has(vpid) and is_instance_valid(_remote_players[vpid]):
			var rp := _remote_players[vpid] as RemotePlayerScript
			rp.apply_network_damage(amount, new_hp, max_hp_v, hit_pos, is_headshot)
			rp_node = rp

		nm.call("broadcast_actor_damaged", victim_actor_id, amount, new_hp, max_hp_v, hit_pos, attacker_id, attacker_name, weapon_id, is_headshot)

		# Give Host floating damage number & hitmarker feedback when Host scored the hit
		if attacker_id == "peer_1":
			var ev := get_node_or_null("/root/GameEvents")
			if ev != null:
				ev.emit_signal("actor_damaged", rp_node, amount, hit_pos, player, weapon_id, is_headshot)
				if is_crush or weapon_id == "explosion" or weapon_id == "demolition_bomb":
					ev.emit_signal("hit_marker_triggered", is_headshot, new_hp <= 0.0, amount)

		if new_hp <= 0.0:
			_host_finalize_actor_kill(victim_actor_id, v_name, v_team, attacker_id, attacker_name, attacker_team, weapon_id, is_headshot, is_crush)
		return

	# Case 3: Victim is a Host-Authoritative AI Bot
	if is_instance_valid(bot_manager):
		var bot := bot_manager.find_bot_by_actor_id(victim_actor_id)
		if is_instance_valid(bot) and bot.is_alive():
			if _is_friendly_fire_blocked(attacker_id, attacker_team, bot.actor_id, bot.team, weapon_id):
				return
			bot.take_damage(amount, weapon_id, attacker_id, attacker_name, hit_pos, impulse, is_headshot)


func _host_finalize_actor_kill(
	victim_actor_id: String,
	victim_name: String,
	victim_team_str: String,
	killer_id: String,
	killer_name: String,
	killer_team_str: String,
	weapon_id: String,
	is_headshot: bool,
	is_crush: bool
) -> void:
	var nm := _net()
	if nm == null:
		return
	var v_tid: int = _GameConfig.TEAM_DEFENDERS if victim_team_str == "blue" else _GameConfig.TEAM_RAIDERS
	var k_tid: int = _GameConfig.TEAM_DEFENDERS if killer_team_str == "blue" else _GameConfig.TEAM_RAIDERS

	# Broadcast kill (also increments peer kills/deaths inside NetworkManager.peers!)
	nm.call("broadcast_actor_killed", victim_actor_id, victim_name, v_tid, killer_id, killer_name, k_tid, weapon_id, is_headshot, is_crush)

	var ev := get_node_or_null("/root/GameEvents")
	if ev != null:
		# When local Host player died, PlayerController._on_death() already emitted actor_killed & player_died!
		var is_local_host_victim := is_instance_valid(player) and victim_actor_id == player.actor_id
		if not is_local_host_victim:
			ev.emit_signal("actor_killed", victim_name, v_tid, killer_name, k_tid, weapon_id, is_headshot, is_crush)
			ev.emit_signal("killfeed_entry", killer_name, victim_name, weapon_id, is_headshot, is_crush)

	nm.call("broadcast_score_update", team_scores, _build_leaderboard_rows(), match_time_remaining)


func _on_net_actor_damaged_received(
	victim_actor_id: String,
	amount: float,
	new_hp: float,
	max_hp: float,
	hit_pos: Vector3,
	attacker_id: String,
	attacker_name: String,
	weapon_id: String,
	is_headshot: bool
) -> void:
	if not in_match or not _is_client():
		return
	var nm := _net()
	if nm == null:
		return
	var local_aid: String = str(nm.call("get_local_actor_id"))
	var victim_node: Variant = null

	if victim_actor_id == local_aid and is_instance_valid(player):
		player.apply_authoritative_damage(amount, new_hp, max_hp, weapon_id, attacker_id, attacker_name, hit_pos, Vector3.ZERO, is_headshot)
		victim_node = player
	else:
		var vpid := _peer_id_from_actor(victim_actor_id)
		if vpid > 0 and _remote_players.has(vpid) and is_instance_valid(_remote_players[vpid]):
			var rp := _remote_players[vpid] as RemotePlayerScript
			rp.apply_network_damage(amount, new_hp, max_hp, hit_pos, is_headshot)
			victim_node = rp
		elif is_instance_valid(bot_manager):
			bot_manager.apply_network_bot_damage(victim_actor_id, amount, new_hp, max_hp, hit_pos, attacker_id, attacker_name, weapon_id, is_headshot)
			victim_node = bot_manager.find_bot_by_actor_id(victim_actor_id)

	# Show floating damage numbers & hitmarker on Client when local Client dealt the damage!
	if attacker_id == local_aid and victim_actor_id != local_aid:
		var ev := get_node_or_null("/root/GameEvents")
		if ev != null:
			ev.emit_signal("actor_damaged", victim_node, amount, hit_pos, player, weapon_id, is_headshot)
			if new_hp <= 0.0 or weapon_id == "debris" or weapon_id == "explosion" or weapon_id == "demolition_bomb":
				ev.emit_signal("hit_marker_triggered", is_headshot, new_hp <= 0.0, amount)


func _on_net_actor_killed_received(
	victim_actor_id: String,
	victim_name: String,
	victim_team: int,
	killer_id: String,
	killer_name: String,
	killer_team: int,
	weapon_id: String,
	is_headshot: bool,
	is_debris_crush: bool
) -> void:
	if not in_match or not _is_client():
		return
	var nm := _net()
	if nm == null:
		return
	var local_aid: String = str(nm.call("get_local_actor_id"))

	if victim_actor_id == local_aid:
		if is_instance_valid(player) and player.is_alive():
			player.apply_authoritative_damage(player.hp, 0.0, player.max_hp, weapon_id, killer_id, killer_name, player.global_position, Vector3.ZERO, is_headshot)
		if not _player_dead:
			_on_player_died(killer_name, weapon_id)
	else:
		var vpid := _peer_id_from_actor(victim_actor_id)
		if vpid > 0 and _remote_players.has(vpid) and is_instance_valid(_remote_players[vpid]):
			(_remote_players[vpid] as RemotePlayerScript).set_network_health(0.0, false)
		elif is_instance_valid(bot_manager):
			bot_manager.apply_network_bot_kill(victim_actor_id, killer_id, killer_name, killer_team, weapon_id, is_headshot, is_debris_crush)

	var ev := get_node_or_null("/root/GameEvents")
	if ev != null:
		# When local Client player died, PlayerController._on_death() already emitted actor_killed & player_died!
		if victim_actor_id != local_aid:
			ev.emit_signal("actor_killed", victim_name, victim_team, killer_name, killer_team, weapon_id, is_headshot, is_debris_crush)
			ev.emit_signal("killfeed_entry", killer_name, victim_name, weapon_id, is_headshot, is_debris_crush)


func _on_net_score_updated(synced_scores: Dictionary, leaderboard: Array, time_rem: float) -> void:
	if not in_match or not _is_client():
		return
	team_scores = synced_scores.duplicate(true)
	match_time_remaining = time_rem
	var ev := get_node_or_null("/root/GameEvents")
	if ev != null:
		ev.emit_signal("score_updated", team_scores, leaderboard)


func _on_net_respawn_requested(peer_id: int) -> void:
	if not _is_host() or not in_match or match_ended_flag:
		return
	var nm := _net()
	if nm == null:
		return
	var pinfo: Dictionary = nm.call("get_peer_info", peer_id)
	var team_str := str(pinfo.get("team", "blue"))
	var sp := _pick_safe_respawn_for_team(team_str)
	nm.call("broadcast_player_respawn", peer_id, sp["pos"], float(sp["yaw"]))


func _on_net_player_respawned(peer_id: int, pos: Vector3, yaw: float) -> void:
	if not in_match:
		return
	var nm := _net()
	if nm == null:
		return
	if peer_id == int(nm.call("get_local_peer_id")):
		_player_dead = false
		_death_elapsed = 0.0
		_player_respawn_timer = -1.0
		if is_instance_valid(player):
			player.respawn(pos, yaw)
		_push_live_hud_telemetry(0.0)
	elif _remote_players.has(peer_id) and is_instance_valid(_remote_players[peer_id]):
		(_remote_players[peer_id] as RemotePlayerScript).respawn_at(pos, yaw)


func _on_net_bullet_vfx_received(
	shooter_id: String,
	muzzle: Vector3,
	hit_pos: Vector3,
	normal: Vector3,
	surface: String,
	weapon_id: String
) -> void:
	if not in_match:
		return
	if is_instance_valid(vfx_manager):
		vfx_manager.spawn_bullet_tracer(muzzle, hit_pos, weapon_id == "shotgun")
		if surface != "sky":
			vfx_manager.spawn_impact(hit_pos, normal, surface, 0.9, false)
	var ev := get_node_or_null("/root/GameEvents")
	if ev != null:
		var sfx_id := "shotgun_fire" if weapon_id == "shotgun" else "rifle_fire"
		ev.emit_signal("sfx_requested", sfx_id, muzzle, -5.0, randf_range(0.95, 1.06))

	var spid := _peer_id_from_actor(shooter_id)
	if spid > 0 and _remote_players.has(spid) and is_instance_valid(_remote_players[spid]):
		(_remote_players[spid] as RemotePlayerScript).trigger_muzzle_flash()
	elif is_instance_valid(bot_manager):
		var b := bot_manager.find_bot_by_actor_id(shooter_id)
		if is_instance_valid(b) and b.has_method("trigger_network_muzzle_flash"):
			b.call("trigger_network_muzzle_flash")


func _on_net_magic_orb_received(
	origin: Vector3,
	dir: Vector3,
	owner_id: String,
	owner_name: String,
	team: String,
	orb_seed: int
) -> void:
	if not in_match:
		return
	# Spawn purely cosmetic straight-line orb so remote peers see it without double-exploding!
	StraightBombScript.spawn_straight_bomb(self, origin, dir, owner_id, owner_name, team, [], null, orb_seed, true)
	var ev := get_node_or_null("/root/GameEvents")
	if ev != null:
		ev.emit_signal("sfx_requested", "magic_cast", origin, -4.0, 1.0)


func _on_net_match_ended(winner_team_str: String, summary: Dictionary) -> void:
	if not _is_client() or match_ended_flag:
		return
	var w_tid: int = _GameConfig.TEAM_DEFENDERS if winner_team_str == "blue" else _GameConfig.TEAM_RAIDERS
	var client_summary: Dictionary = summary.duplicate(true)
	var mode_str := str(client_summary.get("mode", current_settings.get("mode", "tdm"))).to_lower()
	if is_instance_valid(player):
		if mode_str == "tdm":
			var my_tid: int = _GameConfig.TEAM_DEFENDERS if player.team == "blue" else _GameConfig.TEAM_RAIDERS
			client_summary["player_won"] = (my_tid == w_tid)
		else:
			var lb: Array = client_summary.get("leaderboard", [])
			client_summary["player_won"] = (not lb.is_empty() and str((lb[0] as Dictionary).get("id", "")) == player.actor_id)
		var nm := _net()
		if nm != null:
			var my_info: Dictionary = nm.call("get_peer_info", int(nm.call("get_local_peer_id")))
			client_summary["player_kills"] = int(my_info.get("kills", player_kills))
			client_summary["player_deaths"] = int(my_info.get("deaths", player_deaths))
	_finalize_local_match_end(w_tid, client_summary)


static func _peer_id_from_actor(actor_id: String) -> int:
	if actor_id.begins_with("peer_"):
		var s := actor_id.substr(5)
		if s.is_valid_int():
			return s.to_int()
	return 0


# ---------------------------------------------------------------------------
# Leaderboard & Victory Conditions
# ---------------------------------------------------------------------------
func _build_leaderboard_rows() -> Array:
	var mode_str := str(current_settings.get("mode", "tdm")).to_lower()
	var rows: Array = []
	var nm := _net()

	if nm != null and bool(nm.call("is_multiplayer")):
		var my_id: int = int(nm.call("get_local_peer_id"))
		var peers_dict: Dictionary = nm.get("peers")
		for raw_pid in peers_dict.keys():
			var pid: int = int(raw_pid)
			var p: Dictionary = peers_dict[raw_pid]
			var p_team: String = str(p.get("team", "ffa" if mode_str == "ffa" else "blue"))
			var k_cnt: int = int(p.get("kills", 0))
			var d_cnt: int = int(p.get("deaths", 0))
			rows.append({
				"id": str(p.get("actor_id", "peer_%d" % pid)),
				"name": str(p.get("name", "玩家_%d" % pid)),
				"team": p_team,
				"team_id": _GameConfig.TEAM_DEFENDERS if p_team == "blue" else _GameConfig.TEAM_RAIDERS,
				"kills": k_cnt,
				"deaths": d_cnt,
				"crush_kills": player_crush_kills if pid == my_id else 0,
				"ping_ms": int(p.get("ping_ms", 0)),
				"score": k_cnt * 100,
				"is_player": (pid == my_id),
			})
	else:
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
	if not in_match or match_ended_flag or _is_client():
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
	if _is_client():
		return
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
	var nm := _net()
	if nm != null and bool(nm.call("is_host")):
		var w_str := "blue" if winner_team == _GameConfig.TEAM_DEFENDERS else "red"
		nm.call("broadcast_match_ended", w_str, summary)
	_finalize_local_match_end(winner_team, summary)


func _finalize_local_match_end(winner_team: int, summary: Dictionary) -> void:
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
	var nm := _net()
	if nm != null:
		nm.call("leave_room", false)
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


func _on_hud_menu_view_changed(view_name: String) -> void:
	if in_match:
		return
	_set_menu_stage_view(view_name, false)
	_refresh_menu_squad()


func _on_hud_menu_hero_preview_changed(preview_mode: String) -> void:
	var mode := preview_mode.strip_edges().to_lower()
	if mode == "":
		mode = "rifle"
	_menu_preview_mode = mode
	if is_instance_valid(menu_hero_stage):
		menu_hero_stage.set_hero_preview_mode(mode)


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

	# Clients receive authoritative team_scores via _on_net_score_updated
	if not _is_client():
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
		if _is_host():
			var nm := _net()
			if nm != null:
				nm.call("broadcast_score_update", team_scores, _build_leaderboard_rows(), match_time_remaining)

		_check_victory_condition()


# ---------------------------------------------------------------------------
# Automated Native RTX 5060 Forward+ QA Driver Hook
# Supports: --qa-capture, --qa-stress, --qa-v2, --qa-v3, --qa-script <res:// or abs path>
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


# ===========================================================================
# Live 3D Ground-Level Hero & Multiplayer Squad Menu Stage (Guo Moruo Square)
# Visible ONLY when not in_match (zero combat FPS overhead, zero orphans!).
# ===========================================================================
class MenuHeroStage extends Node3D:
	const STAGE_ANCHOR: Vector3 = Vector3(6.8, 0.0, 15.2)
	const SOLDIER_SCALE: float = 0.96

	# Heroic AAA V-formation on unobstructed Guo Moruo Plaza east granite promenade
	const SQUAD_SLOTS: Array[Dictionary] = [
		{"offset": Vector3(0.0, 0.0, 0.0),     "yaw": PI - 0.26, "phase": 0.00}, # Slot 0: Local Hero centerpiece
		{"offset": Vector3(1.24, 0.0, -0.82),  "yaw": PI - 0.34, "phase": 0.85}, # Slot 1: Right-back flank
		{"offset": Vector3(-1.26, 0.0, -0.98), "yaw": PI - 0.12, "phase": 1.65}, # Slot 2: Left-back flank
		{"offset": Vector3(2.26, 0.0, -1.62),  "yaw": PI - 0.42, "phase": 2.35}, # Slot 3: Outer right wing
	]

	var _stage_active: bool = true
	var _preview_mode: String = "rifle"
	var _show_hero_nameplate: bool = false
	var _anim_time: float = 0.0

	var _slots: Array[Dictionary] = []
	var _team_mats: Dictionary = {}
	var _loop_lib: AnimationLibrary = null
	var _magic_ring_shader: Shader = null
	var _key_fill_light: OmniLight3D = null
	var _rim_light: OmniLight3D = null
	var _banner_root: Node3D = null


	func _ready() -> void:
		position = Vector3.ZERO
		_build_stage_lighting()
		_build_ceremonial_ustc_flags()
		for i in range(SQUAD_SLOTS.size()):
			var slot := _build_soldier_slot(i)
			_slots.append(slot)
		# Default: solo USTC Navy Blue Hero holding assault rifle; extra squad slots hidden
		_apply_slot_visibility_default()
		set_hero_preview_mode("rifle")


	func _exit_tree() -> void:
		for slot in _slots:
			var sk: Variant = slot.get("skeleton", null)
			if is_instance_valid(sk) and sk is Skeleton3D:
				(sk as Skeleton3D).clear_bones_global_pose_override()
		_slots.clear()
		_team_mats.clear()
		_loop_lib = null
		_magic_ring_shader = null


	func _assets() -> Node:
		return get_node_or_null("/root/AssetLibrary")


	func _get_cjk_font() -> Font:
		var al := _assets()
		if is_instance_valid(al) and al.has_method("get_cjk_font"):
			var f: Variant = al.call("get_cjk_font")
			if is_instance_valid(f) and f is Font:
				return f as Font
		var fb := SystemFont.new()
		fb.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "SimHei", "Arial"])
		return fb


	func _build_stage_lighting() -> void:
		# Subtle sunlit warm key fill lifting armor PBR normal detail & visor depth (menu-only!)
		_key_fill_light = OmniLight3D.new()
		_key_fill_light.name = "HeroKeyFillLight"
		_key_fill_light.position = STAGE_ANCHOR + Vector3(-1.35, 2.05, 1.85)
		_key_fill_light.light_color = Color(1.0, 0.94, 0.84, 1.0)
		_key_fill_light.light_energy = 0.72
		_key_fill_light.omni_range = 6.5
		_key_fill_light.omni_attenuation = 1.4
		_key_fill_light.shadow_enabled = false
		add_child(_key_fill_light)

		# Crisp cool-sky rim accent separating hero & squad silhouette from warm red-brick facade
		_rim_light = OmniLight3D.new()
		_rim_light.name = "HeroSkyRimLight"
		_rim_light.position = STAGE_ANCHOR + Vector3(1.65, 2.28, -1.35)
		_rim_light.light_color = Color(0.54, 0.84, 1.0, 1.0)
		_rim_light.light_energy = 1.08
		_rim_light.omni_range = 6.2
		_rim_light.omni_attenuation = 1.35
		_rim_light.shadow_enabled = false
		add_child(_rim_light)


	func _build_ceremonial_ustc_flags() -> void:
		# Tasteful sunlit ceremonial USTC campus flagpoles flanking the distant north plaza vista
		# Visible ONLY on the Menu Stage so the live 3D backdrop has gentle wind motion behind the Hero!
		_banner_root = Node3D.new()
		_banner_root.name = "MenuUSTCFlags"
		add_child(_banner_root)

		var flag_shader := Shader.new()
		flag_shader.code = """
shader_type spatial;
render_mode cull_disabled;

uniform vec4 base_color : source_color = vec4(0.04, 0.30, 0.64, 1.0);
uniform vec4 accent_color : source_color = vec4(0.95, 0.80, 0.32, 1.0);

void vertex() {
	float pin = clamp(UV.x, 0.0, 1.0);
	float wave = sin(UV.x * 7.2 - TIME * 3.8 + UV.y * 1.4) * 0.14 * pin;
	float ripple = sin(UV.x * 13.5 - TIME * 6.4) * 0.035 * pin;
	VERTEX.z += wave + ripple;
	VERTEX.y += cos(UV.x * 4.8 - TIME * 3.2) * 0.03 * pin;
}

void fragment() {
	float emblem = step(0.10, UV.x) * step(UV.x, 0.34) * step(0.18, UV.y) * step(UV.y, 0.48);
	float stripe = step(0.46, UV.y) * step(UV.y, 0.54) * step(0.35, UV.x) * step(UV.x, 0.88);
	vec3 col = mix(base_color.rgb, accent_color.rgb, clamp(emblem * 0.85 + stripe * 0.25, 0.0, 1.0));
	ALBEDO = col;
	ROUGHNESS = 0.72;
}
"""
		var pole_mat := StandardMaterial3D.new()
		pole_mat.albedo_color = Color(0.76, 0.79, 0.84, 1.0)
		pole_mat.metallic = 0.86
		pole_mat.roughness = 0.24

		var base_mat := StandardMaterial3D.new()
		base_mat.albedo_color = Color(0.34, 0.36, 0.39, 1.0)
		base_mat.roughness = 0.78

		var gold_mat := StandardMaterial3D.new()
		gold_mat.albedo_color = Color(0.92, 0.74, 0.28, 1.0)
		gold_mat.metallic = 0.88
		gold_mat.roughness = 0.22

		var specs: Array[Dictionary] = [
			{"pos": Vector3(-7.4, 0.0, -6.2), "h": 8.4, "yaw": deg_to_rad(14.0),  "base": Color(0.84, 0.14, 0.14, 1.0), "accent": Color(0.98, 0.84, 0.24, 1.0)},
			{"pos": Vector3(12.2, 0.0, -5.6), "h": 8.0, "yaw": deg_to_rad(-16.0), "base": Color(0.03, 0.32, 0.66, 1.0), "accent": Color(0.96, 0.84, 0.36, 1.0)},
		]
		for sp in specs:
			var fp := Node3D.new()
			fp.position = sp["pos"] as Vector3
			fp.rotation.y = float(sp["yaw"])
			_banner_root.add_child(fp)

			var h: float = float(sp["h"])
			var plinth := MeshInstance3D.new()
			var plinth_m := CylinderMesh.new()
			plinth_m.top_radius = 0.34
			plinth_m.bottom_radius = 0.42
			plinth_m.height = 0.36
			plinth.mesh = plinth_m
			plinth.material_override = base_mat
			plinth.position = Vector3(0.0, 0.18, 0.0)
			fp.add_child(plinth)

			var pole := MeshInstance3D.new()
			var pole_m := CylinderMesh.new()
			pole_m.top_radius = 0.055
			pole_m.bottom_radius = 0.075
			pole_m.height = h
			pole.mesh = pole_m
			pole.material_override = pole_mat
			pole.position = Vector3(0.0, 0.36 + h * 0.5, 0.0)
			fp.add_child(pole)

			var finial := MeshInstance3D.new()
			var finial_m := SphereMesh.new()
			finial_m.radius = 0.13
			finial.mesh = finial_m
			finial.material_override = gold_mat
			finial.position = Vector3(0.0, 0.36 + h + 0.10, 0.0)
			fp.add_child(finial)

			var flag_mi := MeshInstance3D.new()
			var fmesh := PlaneMesh.new()
			fmesh.size = Vector2(2.35, 1.48)
			fmesh.subdivide_width = 16
			fmesh.subdivide_depth = 8
			fmesh.orientation = PlaneMesh.FACE_Z
			flag_mi.mesh = fmesh
			var fmat := ShaderMaterial.new()
			fmat.shader = flag_shader
			fmat.set_shader_parameter("base_color", sp["base"] as Color)
			fmat.set_shader_parameter("accent_color", sp["accent"] as Color)
			flag_mi.material_override = fmat
			flag_mi.position = Vector3(1.22, 0.36 + h - 0.84, 0.0)
			fp.add_child(flag_mi)


	func _build_soldier_slot(idx: int) -> Dictionary:
		var cfg: Dictionary = SQUAD_SLOTS[idx]
		var slot_root := Node3D.new()
		slot_root.name = "MenuHero" if idx == 0 else ("MenuSquadSlot_%d" % idx)
		slot_root.position = STAGE_ANCHOR + (cfg["offset"] as Vector3)
		slot_root.rotation.y = float(cfg["yaw"])
		add_child(slot_root)

		var model: Node3D = _instantiate_scene("soldier")
		var skel: Skeleton3D = null
		var anim_player: AnimationPlayer = null
		var bones: Dictionary = {
			"r_arm": -1, "r_forearm": -1, "r_hand": -1,
			"l_arm": -1, "l_forearm": -1, "l_hand": -1,
		}
		if model != null:
			model.name = "SoldierModel"
			model.scale = Vector3.ONE * SOLDIER_SCALE
			model.rotation.y = 0.0
			slot_root.add_child(model)
			skel = _find_node_by_type(model, "Skeleton3D") as Skeleton3D
			anim_player = _find_node_by_type(model, "AnimationPlayer") as AnimationPlayer
			_setup_looping_idle(anim_player, float(cfg["phase"]))
			if is_instance_valid(skel):
				bones["r_arm"] = skel.find_bone("mixamorig_RightArm")
				bones["r_forearm"] = skel.find_bone("mixamorig_RightForeArm")
				bones["r_hand"] = skel.find_bone("mixamorig_RightHand")
				bones["l_arm"] = skel.find_bone("mixamorig_LeftArm")
				bones["l_forearm"] = skel.find_bone("mixamorig_LeftForeArm")
				bones["l_hand"] = skel.find_bone("mixamorig_LeftHand")

		# Heroic tactical low-ready WeaponMount showcasing full side profile of PBR rifle/shotgun!
		var weapon_mount := Node3D.new()
		weapon_mount.name = "WeaponMount"
		weapon_mount.position = Vector3(0.08, 1.18, -0.34)
		weapon_mount.rotation = Vector3(deg_to_rad(-10.0), deg_to_rad(36.0), deg_to_rad(-8.0))
		slot_root.add_child(weapon_mount)

		var rifle_prop: Node3D = null
		var rifle_inst := _instantiate_scene("weapon_rifle")
		if rifle_inst != null:
			rifle_prop = Node3D.new()
			rifle_prop.name = "RifleProp"
			rifle_inst.rotation.y = PI
			rifle_inst.scale = Vector3.ONE * 0.86
			rifle_inst.position = Vector3(0.0, -0.14, -0.10)
			rifle_prop.add_child(rifle_inst)
			weapon_mount.add_child(rifle_prop)

		var shotgun_prop: Node3D = null
		var magic_root: Node3D = null
		var magic_ring_a: MeshInstance3D = null
		var magic_ring_b: MeshInstance3D = null
		var magic_light: OmniLight3D = null
		var grapple_root: Node3D = null

		# Centerpiece Hero (Slot 0) gets swappable PBR Semi-Auto Shotgun, Arcane Magic Orb & Grapple Gauntlet!
		if idx == 0:
			var sg_inst := _instantiate_scene("weapon_semi_shotgun")
			if sg_inst == null:
				sg_inst = _instantiate_scene("weapon_shotgun")
			if sg_inst != null:
				shotgun_prop = Node3D.new()
				shotgun_prop.name = "ShotgunProp"
				shotgun_prop.visible = false
				sg_inst.rotation.y = PI
				sg_inst.scale = Vector3.ONE * 0.88
				sg_inst.position = Vector3(0.0, -0.09, -0.10)
				shotgun_prop.add_child(sg_inst)
				weapon_mount.add_child(shotgun_prop)

			var magic_pack := _build_hero_magic_orb(slot_root)
			magic_root = magic_pack["root"] as Node3D
			magic_ring_a = magic_pack["ring_a"] as MeshInstance3D
			magic_ring_b = magic_pack["ring_b"] as MeshInstance3D
			magic_light = magic_pack["light"] as OmniLight3D

			grapple_root = _build_hero_grapple_gauntlet(slot_root)

		# Subtle floating CJK nickname (shown only in active Multiplayer Lobby!)
		var name_label := Label3D.new()
		name_label.name = "SquadNameLabel"
		name_label.font = _get_cjk_font()
		name_label.text = ""
		name_label.font_size = 34
		name_label.pixel_size = 0.0028
		name_label.outline_modulate = Color(0.03, 0.04, 0.06, 0.96)
		name_label.outline_size = 10
		name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		name_label.position = Vector3(0.0, 1.94, 0.0)
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		name_label.visible = false
		slot_root.add_child(name_label)

		var slot := {
			"index": idx,
			"root": slot_root,
			"model": model,
			"skeleton": skel,
			"anim_player": anim_player,
			"bones": bones,
			"weapon_mount": weapon_mount,
			"rifle_prop": rifle_prop,
			"shotgun_prop": shotgun_prop,
			"magic_root": magic_root,
			"magic_ring_a": magic_ring_a,
			"magic_ring_b": magic_ring_b,
			"magic_light": magic_light,
			"grapple_root": grapple_root,
			"name_label": name_label,
			"team": "blue",
			"phase": float(cfg["phase"]),
		}
		_apply_team_materials_to_slot(slot, "blue")
		return slot


	func _build_hero_magic_orb(parent_node: Node3D) -> Dictionary:
		if _magic_ring_shader == null:
			_magic_ring_shader = Shader.new()
			_magic_ring_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;
uniform vec3 col : source_color = vec3(0.30, 0.90, 1.0);
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float ang = atan(p.y, p.x) + TIME * 2.6;
	float ring = smoothstep(0.045, 0.012, abs(r - 0.84)) + step(0.48, sin(ang * 12.0)) * smoothstep(0.06, 0.012, abs(r - 0.68));
	ALBEDO = col * 2.6;
	ALPHA = clamp(ring, 0.0, 1.0) * 0.90 * smoothstep(1.0, 0.92, r);
}
"""
		var root := Node3D.new()
		root.name = "HeroArcaneOrbShowcase"
		root.position = Vector3(0.0, 1.22, -0.45)
		root.visible = false
		parent_node.add_child(root)

		var core_m := SphereMesh.new()
		core_m.radius = 0.072
		core_m.height = 0.144
		core_m.radial_segments = 16
		core_m.rings = 10
		var core_mat := StandardMaterial3D.new()
		core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		core_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		core_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		core_mat.albedo_color = Color(0.98, 0.84, 0.38, 0.84)
		core_mat.emission_enabled = true
		core_mat.emission = Color(0.36, 0.88, 1.0, 1.0)
		core_mat.emission_energy_multiplier = 2.6
		var core_mi := MeshInstance3D.new()
		core_mi.mesh = core_m
		core_mi.material_override = core_mat
		core_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(core_mi)

		var halo_m := SphereMesh.new()
		halo_m.radius = 0.108
		halo_m.height = 0.216
		var halo_mat := StandardMaterial3D.new()
		halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		halo_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		halo_mat.albedo_color = Color(0.28, 0.86, 1.0, 0.26)
		var halo_mi := MeshInstance3D.new()
		halo_mi.mesh = halo_m
		halo_mi.material_override = halo_mat
		halo_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(halo_mi)

		var quad := QuadMesh.new()
		quad.size = Vector2(0.42, 0.42)

		var mat_a := ShaderMaterial.new()
		mat_a.shader = _magic_ring_shader
		mat_a.set_shader_parameter("col", Vector3(0.28, 0.92, 1.0))
		var ring_a := MeshInstance3D.new()
		ring_a.mesh = quad
		ring_a.material_override = mat_a
		ring_a.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(ring_a)

		var mat_b := ShaderMaterial.new()
		mat_b.shader = _magic_ring_shader
		mat_b.set_shader_parameter("col", Vector3(1.0, 0.78, 0.30))
		var ring_b := MeshInstance3D.new()
		ring_b.mesh = quad
		ring_b.scale = Vector3.ONE * 0.74
		ring_b.rotation = Vector3(deg_to_rad(56.0), deg_to_rad(28.0), 0.0)
		ring_b.material_override = mat_b
		ring_b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(ring_b)

		var light := OmniLight3D.new()
		light.light_color = Color(0.45, 0.88, 1.0, 1.0)
		light.light_energy = 1.15
		light.omni_range = 2.8
		light.shadow_enabled = false
		root.add_child(light)

		return {"root": root, "ring_a": ring_a, "ring_b": ring_b, "light": light}


	func _build_hero_grapple_gauntlet(parent_node: Node3D) -> Node3D:
		var root := Node3D.new()
		root.name = "HeroGrappleShowcase"
		root.position = Vector3(-0.28, 1.27, -0.46)
		root.rotation = Vector3(deg_to_rad(-12.0), deg_to_rad(28.0), deg_to_rad(8.0))
		root.visible = false
		parent_node.add_child(root)

		var dark_ti := StandardMaterial3D.new()
		dark_ti.albedo_color = Color(0.16, 0.19, 0.24, 1.0)
		dark_ti.metallic = 0.85
		dark_ti.roughness = 0.30

		var steel_mat := StandardMaterial3D.new()
		steel_mat.albedo_color = Color(0.68, 0.74, 0.82, 1.0)
		steel_mat.metallic = 0.92
		steel_mat.roughness = 0.20

		var glow_mat := StandardMaterial3D.new()
		glow_mat.albedo_color = Color(0.24, 0.88, 1.0, 1.0)
		glow_mat.emission_enabled = true
		glow_mat.emission = Color(0.20, 0.88, 1.0, 1.0)
		glow_mat.emission_energy_multiplier = 2.6

		# Compact tactical forearm housing + dual guide rails + sleek 3-prong grapple claw + cyan lock collar
		var housing_mi := MeshInstance3D.new()
		var housing_m := BoxMesh.new()
		housing_m.size = Vector3(0.068, 0.056, 0.20)
		housing_mi.mesh = housing_m
		housing_mi.material_override = dark_ti
		root.add_child(housing_mi)

		var spool_mi := MeshInstance3D.new()
		var spool_m := CylinderMesh.new()
		spool_m.top_radius = 0.026
		spool_m.bottom_radius = 0.026
		spool_m.height = 0.072
		spool_mi.mesh = spool_m
		spool_mi.material_override = steel_mat
		spool_mi.rotation.z = PI * 0.5
		spool_mi.position = Vector3(0.0, 0.022, 0.02)
		root.add_child(spool_mi)

		var tip_mi := MeshInstance3D.new()
		var tip_m := CylinderMesh.new()
		tip_m.top_radius = 0.005
		tip_m.bottom_radius = 0.020
		tip_m.height = 0.11
		tip_mi.mesh = tip_m
		tip_mi.material_override = steel_mat
		tip_mi.rotation.x = -PI * 0.5
		tip_mi.position = Vector3(0.0, 0.006, -0.14)
		root.add_child(tip_mi)

		for a_deg in [0.0, 120.0, 240.0]:
			var prong_mi := MeshInstance3D.new()
			var prong_m := BoxMesh.new()
			prong_m.size = Vector3(0.010, 0.014, 0.068)
			prong_mi.mesh = prong_m
			prong_mi.material_override = steel_mat
			var ang := deg_to_rad(a_deg)
			prong_mi.position = Vector3(cos(ang) * 0.026, sin(ang) * 0.026 + 0.006, -0.115)
			prong_mi.rotation = Vector3(deg_to_rad(18.0), 0.0, ang)
			root.add_child(prong_mi)

		var ring_mi := MeshInstance3D.new()
		var ring_m := TorusMesh.new()
		ring_m.inner_radius = 0.022
		ring_m.outer_radius = 0.032
		ring_mi.mesh = ring_m
		ring_mi.material_override = glow_mat
		ring_mi.rotation.x = PI * 0.5
		ring_mi.position = Vector3(0.0, 0.006, -0.092)
		root.add_child(ring_mi)

		var g_light := OmniLight3D.new()
		g_light.light_color = Color(0.24, 0.86, 1.0, 1.0)
		g_light.light_energy = 0.85
		g_light.omni_range = 1.9
		g_light.shadow_enabled = false
		root.add_child(g_light)
		return root


	func _setup_looping_idle(anim_player: AnimationPlayer, phase_offset: float) -> void:
		if not is_instance_valid(anim_player) or not anim_player.has_animation_library(""):
			return
		var orig_lib := anim_player.get_animation_library("")
		if orig_lib == null:
			return
		if _loop_lib == null:
			_loop_lib = orig_lib.duplicate(true) as AnimationLibrary
			if _loop_lib != null and _loop_lib.has_animation("Idle"):
				var idle_anim := _loop_lib.get_animation("Idle")
				if idle_anim != null:
					idle_anim.loop_mode = Animation.LOOP_LINEAR
		if _loop_lib != null:
			anim_player.remove_animation_library("")
			anim_player.add_animation_library("", _loop_lib)
		if anim_player.has_animation("Idle"):
			anim_player.play("Idle", 0.0, 0.86)
			var idle_len: float = anim_player.get_animation("Idle").length
			if idle_len > 0.1 and phase_offset > 0.0:
				anim_player.seek(fmod(phase_offset, idle_len), true)


	func _apply_team_materials_to_slot(slot: Dictionary, team_str: String) -> void:
		var model: Variant = slot.get("model", null)
		if not is_instance_valid(model) or not (model is Node3D):
			return
		var is_blue: bool = (team_str.to_lower() != "red")
		var team_key: String = "blue" if is_blue else "red"
		slot["team"] = team_key

		var trim_color: Color = Color(0.02, 0.30, 0.62, 1.0) if is_blue else Color(0.48, 0.13, 0.12, 1.0)
		var textured_tint: Color = Color(0.38, 0.58, 0.94, 1.0) if is_blue else Color(0.56, 0.25, 0.23, 1.0)
		var visor_albedo: Color = Color(0.08, 0.68, 0.94, 1.0) if is_blue else Color(0.88, 0.36, 0.12, 1.0)
		var visor_emissive: Color = Color(0.10, 0.84, 1.0, 1.0) if is_blue else Color(0.98, 0.48, 0.12, 1.0)

		var meshes: Array = []
		_collect_meshes(model as Node3D, meshes)
		for raw_mi in meshes:
			if not is_instance_valid(raw_mi) or not (raw_mi is MeshInstance3D):
				continue
			var mi := raw_mi as MeshInstance3D
			if mi.mesh == null:
				continue
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			for s in range(mi.mesh.get_surface_count()):
				var orig_mat := mi.get_active_material(s)
				var surf_name: String = (mi.mesh as ArrayMesh).surface_get_name(s).to_lower() if mi.mesh is ArrayMesh else ""
				var orig_mat_name: String = orig_mat.resource_name.to_lower() if orig_mat != null else ""
				var mesh_name: String = mi.name.to_lower()
				var is_visor: bool = (
					surf_name.contains("emitter") or surf_name.contains("visor")
					or orig_mat_name.contains("emitter") or orig_mat_name.contains("visor")
					or mesh_name.contains("visor")
				)
				var cache_key := "menu::%s::%s::%s" % [team_key, "visor" if is_visor else "body", orig_mat_name]
				var mat: StandardMaterial3D = _team_mats.get(cache_key, null) as StandardMaterial3D
				if mat == null:
					if orig_mat is StandardMaterial3D:
						mat = (orig_mat as StandardMaterial3D).duplicate() as StandardMaterial3D
					else:
						mat = StandardMaterial3D.new()
					if is_visor:
						mat.albedo_texture = null
						mat.albedo_color = visor_albedo
						mat.emission_enabled = true
						mat.emission = visor_emissive
						mat.emission_energy_multiplier = 1.90
						mat.roughness = 0.12
						mat.metallic = 0.40
					else:
						mat.emission_enabled = false
						if mat.albedo_texture != null:
							mat.albedo_color = textured_tint
							mat.roughness = 0.50
							mat.metallic = 0.34
						else:
							mat.albedo_color = trim_color.lerp(Color(0.18, 0.20, 0.25, 1.0), 0.24)
							mat.metallic = maxf(mat.metallic, 0.38)
							mat.roughness = clampf(mat.roughness, 0.36, 0.54)
					_team_mats[cache_key] = mat
				mi.set_surface_override_material(s, mat)


	func _apply_slot_visibility_default() -> void:
		for i in range(_slots.size()):
			var root: Node3D = _slots[i]["root"] as Node3D
			var lbl: Label3D = _slots[i]["name_label"] as Label3D
			if is_instance_valid(root):
				root.visible = (i == 0)
			if is_instance_valid(lbl):
				lbl.visible = false


	func set_stage_active(active: bool) -> void:
		_stage_active = active
		visible = active
		if is_instance_valid(_key_fill_light):
			_key_fill_light.visible = active
		if is_instance_valid(_rim_light):
			_rim_light.visible = active
		if is_instance_valid(_banner_root):
			_banner_root.visible = active
		for slot in _slots:
			var ap: Variant = slot.get("anim_player", null)
			if is_instance_valid(ap) and ap is AnimationPlayer:
				var player_anim := ap as AnimationPlayer
				if active:
					if not player_anim.is_playing() and player_anim.has_animation("Idle"):
						player_anim.play("Idle", 0.0, 0.86)
				else:
					player_anim.pause()


	func set_show_hero_nameplate(show_it: bool) -> void:
		_show_hero_nameplate = show_it
		if not _slots.is_empty():
			var lbl: Variant = _slots[0].get("name_label", null)
			if is_instance_valid(lbl) and lbl is Label3D:
				(lbl as Label3D).visible = show_it and (lbl as Label3D).text != ""


	func set_hero_preview_mode(mode_str: String) -> void:
		var norm := mode_str.strip_edges().to_lower()
		if norm != "rifle" and norm != "shotgun" and norm != "magic" and norm != "grapple":
			norm = "rifle"
		_preview_mode = norm
		if _slots.is_empty():
			return
		var hero: Dictionary = _slots[0]
		var wm: Variant = hero.get("weapon_mount", null)
		var rifle: Variant = hero.get("rifle_prop", null)
		var shotgun: Variant = hero.get("shotgun_prop", null)
		var magic: Variant = hero.get("magic_root", null)
		var grapple: Variant = hero.get("grapple_root", null)

		var is_magic: bool = (norm == "magic")
		var is_grapple: bool = (norm == "grapple")
		if is_instance_valid(wm) and wm is Node3D:
			var wmn := wm as Node3D
			wmn.visible = not is_magic
			if is_grapple:
				wmn.position = Vector3(0.24, 1.12, -0.26)
				wmn.rotation = Vector3(deg_to_rad(-24.0), deg_to_rad(10.0), deg_to_rad(-16.0))
			else:
				wmn.position = Vector3(0.08, 1.18, -0.34)
				wmn.rotation = Vector3(deg_to_rad(-10.0), deg_to_rad(36.0), deg_to_rad(-8.0))
		if is_instance_valid(rifle) and rifle is Node3D:
			(rifle as Node3D).visible = (norm == "rifle" or norm == "grapple")
		if is_instance_valid(shotgun) and shotgun is Node3D:
			(shotgun as Node3D).visible = (norm == "shotgun")
		if is_instance_valid(magic) and magic is Node3D:
			(magic as Node3D).visible = is_magic
		if is_instance_valid(grapple) and grapple is Node3D:
			(grapple as Node3D).visible = is_grapple


	func sync_squad_lineup(
		is_mp_active: bool,
		local_peer_id: int,
		local_team: String,
		local_nick: String,
		peers_dict: Dictionary
	) -> void:
		if _slots.is_empty():
			return

		# Slot 0: Local Hero (always USTC Navy Blue offline, or live Blue/Red matching local team in MP lobby!)
		var hero_slot: Dictionary = _slots[0]
		var target_hero_team: String = local_team if is_mp_active else "blue"
		if str(hero_slot.get("team", "blue")) != ("red" if target_hero_team.to_lower() == "red" else "blue"):
			_apply_team_materials_to_slot(hero_slot, target_hero_team)
		var hero_root: Node3D = hero_slot["root"] as Node3D
		if is_instance_valid(hero_root):
			hero_root.visible = true
		var hero_lbl: Label3D = hero_slot["name_label"] as Label3D
		if is_instance_valid(hero_lbl):
			var is_host_local: bool = is_mp_active and local_peer_id == 1
			hero_lbl.text = (("★ " if is_host_local else "") + local_nick) if is_mp_active and local_nick != "" else ""
			hero_lbl.modulate = Color(0.98, 0.84, 0.40, 1.0) if is_host_local else (Color(0.56, 0.88, 1.0, 1.0) if target_hero_team.to_lower() != "red" else Color(1.0, 0.50, 0.46, 1.0))
			hero_lbl.visible = is_mp_active and _show_hero_nameplate and hero_lbl.text != ""

		# Slots 1..3: Up to 3 additional connected peers in V-formation; hidden cleanly when solo/offline!
		var other_ids: Array = []
		if is_mp_active:
			for raw_pid in peers_dict.keys():
				var pid: int = int(raw_pid)
				if pid > 0 and pid != local_peer_id:
					other_ids.append(pid)
			other_ids.sort()

		for s_idx in range(1, _slots.size()):
			var slot: Dictionary = _slots[s_idx]
			var s_root: Node3D = slot["root"] as Node3D
			var s_lbl: Label3D = slot["name_label"] as Label3D
			var peer_idx: int = s_idx - 1
			if is_mp_active and peer_idx < other_ids.size():
				var pid: int = int(other_ids[peer_idx])
				var pinfo: Dictionary = peers_dict.get(pid, peers_dict.get(str(pid), {})) as Dictionary
				var p_team: String = str(pinfo.get("team", "red"))
				var p_name: String = str(pinfo.get("name", "校友_%d" % pid))
				var is_peer_host: bool = (pid == 1) or bool(pinfo.get("is_host", false))
				if str(slot.get("team", "blue")) != ("red" if p_team.to_lower() == "red" else "blue"):
					_apply_team_materials_to_slot(slot, p_team)
				if is_instance_valid(s_root):
					s_root.visible = true
				if is_instance_valid(s_lbl):
					s_lbl.text = ("★ " if is_peer_host else "") + p_name
					s_lbl.modulate = Color(0.98, 0.84, 0.40, 1.0) if is_peer_host else (Color(0.56, 0.88, 1.0, 1.0) if p_team.to_lower() != "red" else Color(1.0, 0.50, 0.46, 1.0))
					s_lbl.visible = true
			else:
				if is_instance_valid(s_root):
					s_root.visible = false
				if is_instance_valid(s_lbl):
					s_lbl.visible = false


	func get_visible_squad_count() -> int:
		var count: int = 0
		for slot in _slots:
			var r: Variant = slot.get("root", null)
			if is_instance_valid(r) and r is Node3D and (r as Node3D).visible:
				count += 1
		return count


	func tick_stage(delta: float) -> void:
		if not _stage_active or not is_inside_tree():
			return
		_anim_time += delta

		for i in range(_slots.size()):
			var slot: Dictionary = _slots[i]
			var root: Variant = slot.get("root", null)
			if not is_instance_valid(root) or not (root is Node3D) or not (root as Node3D).visible:
				continue
			if i == 0:
				_tick_hero_fx(slot, delta)
				_pose_slot_arms_ik(slot, _preview_mode)
			else:
				_pose_slot_arms_ik(slot, "rifle")


	func _tick_hero_fx(hero: Dictionary, delta: float) -> void:
		var magic_root: Variant = hero.get("magic_root", null)
		if is_instance_valid(magic_root) and magic_root is Node3D and (magic_root as Node3D).visible:
			(magic_root as Node3D).position.y = 1.22 + sin(_anim_time * 3.4) * 0.028
			var ra: Variant = hero.get("magic_ring_a", null)
			var rb: Variant = hero.get("magic_ring_b", null)
			if is_instance_valid(ra) and ra is MeshInstance3D:
				(ra as MeshInstance3D).rotation.z += delta * 2.2
			if is_instance_valid(rb) and rb is MeshInstance3D:
				(rb as MeshInstance3D).rotation.z -= delta * 3.0
				(rb as MeshInstance3D).rotation.y += delta * 1.4
		var grapple_root: Variant = hero.get("grapple_root", null)
		if is_instance_valid(grapple_root) and grapple_root is Node3D and (grapple_root as Node3D).visible:
			(grapple_root as Node3D).position.y = 1.27 + sin(_anim_time * 2.8) * 0.012


	func _pose_slot_arms_ik(slot: Dictionary, mode: String) -> void:
		var skel_v: Variant = slot.get("skeleton", null)
		if not is_instance_valid(skel_v) or not (skel_v is Skeleton3D):
			return
		var skel := skel_v as Skeleton3D
		if not skel.is_inside_tree():
			return
		var b: Dictionary = slot["bones"] as Dictionary
		var r_arm: int = int(b["r_arm"])
		var r_fore: int = int(b["r_forearm"])
		var r_hand: int = int(b["r_hand"])
		var l_arm: int = int(b["l_arm"])
		var l_fore: int = int(b["l_forearm"])
		var l_hand: int = int(b["l_hand"])
		if r_arm < 0 or r_fore < 0 or r_hand < 0 or l_arm < 0 or l_fore < 0 or l_hand < 0:
			return

		var slot_root := slot["root"] as Node3D
		skel.clear_bones_global_pose_override()
		var sk_inv: Transform3D = skel.global_transform.affine_inverse()

		var right_grip_world: Vector3
		var left_grip_world: Vector3
		if mode == "magic":
			var m_root: Variant = slot.get("magic_root", null)
			if not is_instance_valid(m_root) or not (m_root is Node3D):
				return
			var mr := m_root as Node3D
			right_grip_world = mr.to_global(Vector3(0.21, -0.05, 0.12))
			left_grip_world = mr.to_global(Vector3(-0.21, -0.03, 0.10))
		elif mode == "grapple":
			var wm: Variant = slot.get("weapon_mount", null)
			var gr: Variant = slot.get("grapple_root", null)
			if not is_instance_valid(wm) or not (wm is Node3D) or not is_instance_valid(gr) or not (gr is Node3D):
				return
			right_grip_world = (wm as Node3D).to_global(Vector3(0.02, -0.075, 0.05))
			left_grip_world = (gr as Node3D).to_global(Vector3(0.0, -0.055, 0.08))
		else:
			var wm: Variant = slot.get("weapon_mount", null)
			if not is_instance_valid(wm) or not (wm is Node3D):
				return
			var wmn := wm as Node3D
			right_grip_world = wmn.to_global(Vector3(0.02, -0.075, 0.05))
			left_grip_world = wmn.to_global(Vector3(-0.02, -0.02, -0.29))

		var right_pole_world: Vector3 = slot_root.to_global(Vector3(0.44, 0.84, 0.14))
		var left_pole_world: Vector3 = slot_root.to_global(Vector3(-0.38, 0.82, -0.08))

		_solve_arm_ik(skel, r_arm, r_fore, r_hand, sk_inv * right_grip_world, sk_inv * right_pole_world)
		_solve_arm_ik(skel, l_arm, l_fore, l_hand, sk_inv * left_grip_world, sk_inv * left_pole_world)


	func _solve_arm_ik(
		skel: Skeleton3D,
		upper_idx: int,
		lower_idx: int,
		hand_idx: int,
		target_sk: Vector3,
		pole_sk: Vector3
	) -> void:
		var upper_pose: Transform3D = skel.get_bone_global_pose(upper_idx)
		var lower_pose: Transform3D = skel.get_bone_global_pose(lower_idx)
		var hand_pose: Transform3D = skel.get_bone_global_pose(hand_idx)

		var p_sh: Vector3 = upper_pose.origin
		var p_el: Vector3 = lower_pose.origin
		var p_ha: Vector3 = hand_pose.origin

		var len1: float = p_sh.distance_to(p_el)
		var len2: float = p_el.distance_to(p_ha)
		if len1 < 0.001 or len2 < 0.001:
			return

		var to_target: Vector3 = target_sk - p_sh
		var dist: float = clampf(to_target.length(), absf(len1 - len2) + 0.002, (len1 + len2) * 0.995)
		if dist < 0.001:
			return
		var dir_t: Vector3 = to_target.normalized()

		var pole_vec: Vector3 = pole_sk - p_sh
		var bend_dir: Vector3 = pole_vec - dir_t * pole_vec.dot(dir_t)
		if bend_dir.length_squared() < 0.0001:
			bend_dir = Vector3(0.0, 0.0, -1.0)
		else:
			bend_dir = bend_dir.normalized()

		var cos_a: float = clampf((len1 * len1 + dist * dist - len2 * len2) / (2.0 * len1 * dist), -1.0, 1.0)
		var sin_a: float = sqrt(maxf(0.0, 1.0 - cos_a * cos_a))
		var new_el: Vector3 = p_sh + dir_t * (len1 * cos_a) + bend_dir * (len1 * sin_a)
		var new_ha: Vector3 = p_sh + dir_t * dist

		var orig_u_dir: Vector3 = (p_el - p_sh).normalized()
		var new_u_dir: Vector3 = (new_el - p_sh).normalized()
		var q_upper: Quaternion = Quaternion(orig_u_dir, new_u_dir)
		var new_upper_basis: Basis = Basis(q_upper) * upper_pose.basis

		var orig_l_dir: Vector3 = (p_ha - p_el).normalized()
		var rot_l_dir: Vector3 = (q_upper * orig_l_dir).normalized()
		var new_l_dir: Vector3 = (new_ha - new_el).normalized()
		var q_lower: Quaternion = Quaternion(rot_l_dir, new_l_dir)
		var new_lower_basis: Basis = Basis(q_lower) * Basis(q_upper) * lower_pose.basis
		var new_hand_basis: Basis = Basis(q_lower) * Basis(q_upper) * hand_pose.basis

		skel.set_bone_global_pose_override(upper_idx, Transform3D(new_upper_basis, p_sh), 0.92, true)
		skel.set_bone_global_pose_override(lower_idx, Transform3D(new_lower_basis, new_el), 0.92, true)
		skel.set_bone_global_pose_override(hand_idx, Transform3D(new_hand_basis, new_ha), 0.92, true)


	func _instantiate_scene(key: String) -> Node3D:
		var al := _assets()
		if is_instance_valid(al) and al.has_method("instantiate_scene"):
			var inst: Variant = al.call("instantiate_scene", key)
			if is_instance_valid(inst) and inst is Node3D:
				return inst as Node3D
		return null


	func _find_node_by_type(node: Node, class_str: String) -> Node:
		if node.get_class() == class_str:
			return node
		for child in node.get_children():
			var found := _find_node_by_type(child, class_str)
			if found != null:
				return found
		return null


	func _collect_meshes(node: Node, out: Array) -> void:
		if node is MeshInstance3D:
			out.append(node)
		for child in node.get_children():
			_collect_meshes(child, out)


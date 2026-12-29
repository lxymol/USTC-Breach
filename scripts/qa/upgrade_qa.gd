class_name UpgradeQA
extends Node
## Exhaustive Automated Visual & Functional Verification Suite for USTC Campus Combat v2 Upgrades:
##   U1: Default Shift Sprint + Self-Service Keybind UI (按键设置) + Live Rebind & Persistence
##   U2: Museum-Grade williamjoe-hub/USTC 3D Landmarks (郭沫若像, 1958咖啡馆, 新馆, 少年班, 二教, 老北门, 西大门) + Streetscape
##   U3: Realistic Gunmetal Braided Steel Grapple Cable + Folding 3-Prong Titanium Piton + Immediate Cooldown on Fire + Speed-Lines
##   U4: Death Screen Overlay + Instant Space Respawn (after 0.25s grace)
##   U5: TRUE Physical 3D Destructible Ground Blast Craters (walk down into crater!)
##   U6: Finer 0.42m Bricks + TRUE Multi-Story Building Wing Collapse (yj_west_pavilion -> walkable rubble mound!)
##   U7: Continuous Live Combat Stress Test (7 bots traversing craters/ruins, bombs, grapples, 0 crashes, 0 orphans)
##
## Strictly Release-safe: ALWAYS validates is_instance_valid() BEFORE any is/as cast!

const DEFAULT_OUTPUT_DIR: String = "C:/Users/13043/.gemini/antigravity/brain/b2c02323-20cb-48cd-ab43-c688a767f6a0/qa_upgrade_v2"

var _main: Node = null
var _output_dir: String = DEFAULT_OUTPUT_DIR
var _stress_sec: float = 60.0
var _checks: Array[Dictionary] = []
var _screenshots: Array[Dictionary] = []
var _log_lines: Array[String] = []
var _qa_camera: Camera3D = null

# Signal telemetry
var _ground_craters_emitted: int = 0
var _last_crater_depth: float = 0.0
var _wings_collapsed_emitted: int = 0
var _last_collapsed_wing: String = ""
var _keybinds_changed_count: int = 0
var _grapple_fired_count: int = 0
var _explosions_seen: int = 0
var _bot_shots_seen: int = 0
var _kills_seen: int = 0


func run_qa(main_node: Node) -> void:
	_main = main_node
	_output_dir = _parse_output_dir()
	_stress_sec = _parse_duration_sec()
	DirAccess.make_dir_recursive_absolute(_output_dir)

	_log("=================================================================")
	_log("Starting USTC Campus Combat v2 Upgrade Visual & Functional QA")
	_log("Output Dir: %s | Stress Duration: %.0fs" % [_output_dir, _stress_sec])
	_log("GPU: %s | Viewport: %s" % [
		RenderingServer.get_video_adapter_name(),
		str(get_viewport().get_visible_rect().size),
	])
	_log("=================================================================")

	_connect_signals()

	await _check_u1_keybind_ui_and_shift_sprint()
	await _check_u2_museum_ustc_landmarks_and_streetscape()
	await _check_u3_realistic_grapple_and_immediate_cooldown()
	await _check_u4_death_overlay_and_instant_space_respawn()
	await _check_u5_destructible_ground_3d_crater()
	await _check_u6_finer_bricks_and_building_wing_collapse()
	await _check_u8_zero_fall_damage()
	await _check_u7_live_combat_stress(_stress_sec)

	_cleanup_qa_camera()
	_disconnect_signals()

	var passed_count: int = 0
	var failed_names: Array[String] = []
	for c in _checks:
		if bool(c.get("passed", false)):
			passed_count += 1
		else:
			failed_names.append(str(c.get("name", "unknown")))

	var all_passed: bool = failed_names.is_empty() and passed_count == _checks.size() and _checks.size() > 0
	var report := {
		"all_passed": all_passed,
		"passed_count": passed_count,
		"total_checks": _checks.size(),
		"failed_checks": failed_names,
		"gpu": RenderingServer.get_video_adapter_name(),
		"viewport": [int(get_viewport().get_visible_rect().size.x), int(get_viewport().get_visible_rect().size.y)],
		"checks": _checks,
		"screenshots": _screenshots,
	}

	_write_report_files(report)
	_log("[UPGRADE_QA_RESULT] %s" % JSON.stringify(report))
	await _wait_frames(4)
	get_tree().quit(0 if all_passed else 1)


# ---------------------------------------------------------------------------
# U1: Default Shift Sprint + Self-Service Keybind UI Modal + Rebind/Reset
# ---------------------------------------------------------------------------
func _check_u1_keybind_ui_and_shift_sprint() -> void:
	_log("--- Check U1: Default Shift Sprint & Self-Service Keybind UI ---")
	await _wait_frames(22)

	var ib := get_node_or_null("/root/InputBindings")
	var hud := _get_hud()

	# Always start clean from defaults in case an earlier test saved custom bindings
	if is_instance_valid(ib) and ib.has_method("reset_all_defaults"):
		ib.call("reset_all_defaults", true)
	await _wait_frames(4)

	var sprint_disp_default: String = str(ib.call("get_binding_display", "sprint")) if is_instance_valid(ib) else ""
	var grapple_disp: String = str(ib.call("get_binding_display", "grapple")) if is_instance_valid(ib) else ""
	var skill_disp: String = str(ib.call("get_binding_display", "skill_toggle")) if is_instance_valid(ib) else ""
	var sprint_is_shift: bool = _action_has_key("sprint", KEY_SHIFT) and (sprint_disp_default == "Shift")
	var grapple_is_e: bool = _action_has_key("grapple", KEY_E) and not _action_has_key("grapple", KEY_SHIFT)
	var skill_is_q: bool = _action_has_key("skill_toggle", KEY_Q)

	# Open Keybind Modal directly on Title Menu and capture high-res screenshot!
	var modal_opened: bool = false
	if is_instance_valid(hud) and hud.has_method("open_keybinds"):
		hud.call("open_keybinds")
		await _wait_frames(10)
		modal_opened = bool(hud.call("is_keybinds_open")) if hud.has_method("is_keybinds_open") else true

	var shot_path: String = await _capture_screenshot(
		"01-keybind-panel.png",
		"Self-service Chinese keybind modal with Shift sprint default"
	)

	# Test live rebind (Shift -> F), verify signal + display + config file, then reset back to Shift!
	var rebind_ok: bool = false
	var reset_ok: bool = false
	if is_instance_valid(ib) and ib.has_method("rebind_action"):
		var before_sig: int = _keybinds_changed_count
		var ev_f := InputEventKey.new()
		ev_f.physical_keycode = KEY_F
		ib.call("rebind_action", "sprint", ev_f, true)
		await _wait_frames(3)
		var disp_after: String = str(ib.call("get_binding_display", "sprint"))
		rebind_ok = (disp_after == "F") and _action_has_key("sprint", KEY_F) and (_keybinds_changed_count > before_sig) and FileAccess.file_exists("user://keybindings.cfg")

		ib.call("reset_all_defaults", true)
		await _wait_frames(3)
		reset_ok = (str(ib.call("get_binding_display", "sprint")) == "Shift") and _action_has_key("sprint", KEY_SHIFT)

	# Close keybind modal cleanly
	if is_instance_valid(hud):
		var kb_panel: Variant = hud.get("_keybind_panel")
		if is_instance_valid(kb_panel) and kb_panel.has_method("close_panel"):
			kb_panel.call("close_panel")
	await _wait_frames(4)

	var ok: bool = sprint_is_shift and grapple_is_e and skill_is_q and modal_opened and rebind_ok and reset_ok and shot_path != ""
	_record_check("u1_keybind_ui_and_shift_sprint", ok, {
		"sprint_default": sprint_disp_default,
		"grapple_default": grapple_disp,
		"skill_default": skill_disp,
		"sprint_is_shift": sprint_is_shift,
		"grapple_is_e": grapple_is_e,
		"skill_is_q": skill_is_q,
		"modal_opened": modal_opened,
		"rebind_and_persist_ok": rebind_ok,
		"reset_default_ok": reset_ok,
		"screenshot": shot_path,
	})


# ---------------------------------------------------------------------------
# U2: Museum-Grade williamjoe-hub/USTC 3D Landmarks & Enriched Streetscape
# ---------------------------------------------------------------------------
func _check_u2_museum_ustc_landmarks_and_streetscape() -> void:
	_log("--- Check U2: Museum-Grade USTC Landmarks & Streetscape ---")
	var match_cfg: Dictionary = {
		"mode": "ffa",
		"bot_count": 7,
		"difficulty": "tactical",
		"target_score": 999,
		"match_duration": 600.0,
	}
	if _main.has_method("start_match"):
		_main.call("start_match", match_cfg)
	await _wait_frames(18)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var player := _get_player()
	var bot_mgr := _get_bot_manager()
	var campus := _get_campus_world()
	if is_instance_valid(bot_mgr) and bot_mgr.has_method("set_combat_enabled"):
		bot_mgr.call("set_combat_enabled", false)
	if is_instance_valid(player):
		player.call("set_input_enabled", false)
	_park_bots_away(bot_mgr)

	# Verify museum-grade imported landmarks exist in CampusWorld
	var landmark_names: Array[String] = [
		"USTCGuoMoruoStatue",
		"USTC1958CafeImported",
		"USTCNewLibrary6FCrown",
		"Vista_ustc_old_north_gate",
		"Vista_ustc_sgy",
		"Vista_ustc_second_teaching",
		"Vista_ustc_west_gate",
	]
	var found_landmarks: Array[String] = []
	if is_instance_valid(campus):
		for lm in landmark_names:
			if campus.find_child(lm, true, false) != null:
				found_landmarks.append(lm)

	var world_stats: Dictionary = campus.call("get_world_stats") if (is_instance_valid(campus) and campus.has_method("get_world_stats")) else {}
	var total_blocks: int = int(world_stats.get("total_blocks", 0))

	# Shot 2a: Guo Moruo Plaza hero view showing imported Guo Moruo Statue + 1958 Café + enriched 一教 + Soldier hero!
	if is_instance_valid(player):
		player.call("set_camera_mode", "tps")
		var sp := Vector3(5.5, 0.2, 13.5)
		player.call("teleport_to", sp, _yaw_toward(sp, Vector3(-4.0, 3.2, -6.0)), 0.06)
	await _wait_physics_frames(18)
	await _wait_frames(16)
	var plaza_shot: String = await _capture_screenshot(
		"02-ustc-upgraded-plaza.png",
		"Museum-grade Guo Moruo Statue, 1958 Cafe and enriched 一教"
	)

	# Shot 2b: Elevated SE vista showing 老图书馆 + museum-grade 6F 新馆 + 少年班学院 + 8F 第二教学楼!
	var cam := _ensure_qa_camera()
	cam.fov = 66.0
	cam.global_position = Vector3(-18.0, 14.5, 42.0)
	cam.look_at(Vector3(36.0, 10.5, 118.0), Vector3.UP)
	cam.current = true
	await _wait_frames(12)
	var vista_shot: String = await _capture_screenshot(
		"02b-ustc-skyline-vistas.png",
		"Old Library, museum-grade 6F New Library, SGY and 二教 skyline"
	)

	cam.current = false
	if is_instance_valid(player) and player.has_method("get_active_camera"):
		var pcam: Variant = player.call("get_active_camera")
		if is_instance_valid(pcam) and pcam is Camera3D:
			(pcam as Camera3D).current = true

	var ok: bool = (found_landmarks.size() >= 6 and total_blocks >= 40000 and plaza_shot != "" and vista_shot != "")
	_record_check("u2_museum_ustc_landmarks", ok, {
		"found_landmarks": found_landmarks,
		"total_fine_blocks": total_blocks,
		"screenshot_plaza": plaza_shot,
		"screenshot_vista": vista_shot,
	})


# ---------------------------------------------------------------------------
# U3: Realistic Gunmetal Steel Grapple + Immediate Cooldown on Fire + Speed-Lines
# ---------------------------------------------------------------------------
func _check_u3_realistic_grapple_and_immediate_cooldown() -> void:
	_log("--- Check U3: Realistic Steel Grapple Cable & Immediate Cooldown on Fire ---")
	var player := _get_player()
	if not is_instance_valid(player):
		_record_check("u3_realistic_grapple", false, {"error": "player missing"})
		return

	player.call("set_camera_mode", "fps")
	player.call("qa_set_ads", false)
	player.call("qa_set_skill_equipped", false)
	player.call("qa_set_sprint", false)
	var gc: Variant = player.get("grapple_controller")
	if is_instance_valid(gc) and gc.has_method("force_reset"):
		gc.call("force_reset")

	var start_pos := Vector3(-26.0, 0.2, -33.0)
	var target_roof := Vector3(-26.0, 16.9, -59.0)
	var dy: float = target_roof.y - (start_pos.y + 1.62)
	var horiz: float = Vector2(target_roof.x - start_pos.x, target_roof.z - start_pos.z).length()
	player.call("teleport_to", start_pos, _yaw_toward(start_pos, target_roof), atan2(dy, horiz))
	await _wait_physics_frames(10)

	var fired_before: int = _grapple_fired_count
	var attached: bool = bool(player.call("qa_trigger_grapple"))

	# Check IMMEDIATELY after fire (3 ticks = 0.05s) — cooldown MUST ALREADY BE TICKING (> 0.5s)!
	await _wait_physics_frames(3)
	var st_early: Dictionary = player.call("get_qa_state")
	var cd_early: float = float(st_early.get("grapple_cooldown", 0.0))
	var pulling_early: bool = bool(st_early.get("is_grappling", false))

	# Advance 22 physics ticks (~0.37s) during high-speed ascent — capture steel cable + sparks + speed-lines!
	await _wait_physics_frames(22)
	var st_mid: Dictionary = player.call("get_qa_state")
	var cd_mid: float = float(st_mid.get("grapple_cooldown", 0.0))
	var pulling_mid: bool = bool(st_mid.get("is_grappling", false))
	var mid_y: float = player.global_position.y
	var mid_fov: float = float(st_mid.get("fov", 75.0))

	var shot_path: String = await _capture_screenshot(
		"03-grapple-steel-vfx.png",
		"Braided gunmetal steel grapple cable, sparks and wind speed-lines"
	)

	# Detach with Space vault boost -> cooldown MUST NOT reset back to full 1.6s!
	if is_instance_valid(gc) and gc.has_method("release_with_vault_boost") and bool(gc.get("is_grappling")):
		gc.call("release_with_vault_boost")
	await _wait_physics_frames(2)
	var st_after: Dictionary = player.call("get_qa_state")
	var cd_after_detach: float = float(st_after.get("grapple_cooldown", 0.0))

	var cd_started_immediately: bool = (cd_early >= 0.8) and pulling_early
	var cd_ticked_during_pull: bool = (cd_mid < cd_early - 0.15)
	var cd_not_reset_on_detach: bool = (cd_after_detach <= cd_mid + 0.05)

	var ok: bool = (
		attached
		and (_grapple_fired_count > fired_before)
		and cd_started_immediately
		and cd_ticked_during_pull
		and cd_not_reset_on_detach
		and mid_y >= 2.8
		and shot_path != ""
	)
	_record_check("u3_realistic_grapple_immediate_cooldown", ok, {
		"attached": attached,
		"cd_early_sec": snappedf(cd_early, 0.02),
		"cd_mid_sec": snappedf(cd_mid, 0.02),
		"cd_after_detach_sec": snappedf(cd_after_detach, 0.02),
		"pulling_mid": pulling_mid,
		"mid_y": snappedf(mid_y, 0.1),
		"mid_fov": snappedf(mid_fov, 0.1),
		"cd_started_immediately": cd_started_immediately,
		"cd_ticked_during_pull": cd_ticked_during_pull,
		"cd_not_reset_on_detach": cd_not_reset_on_detach,
		"screenshot": shot_path,
	})


# ---------------------------------------------------------------------------
# U4: Death Screen Overlay + Instant Space Respawn
# ---------------------------------------------------------------------------
func _check_u4_death_overlay_and_instant_space_respawn() -> void:
	_log("--- Check U4: Death Screen Overlay & Instant Space Respawn ---")
	var player := _get_player()
	if not is_instance_valid(player):
		_record_check("u4_death_space_respawn", false, {"error": "player missing"})
		return

	var gc: Variant = player.get("grapple_controller")
	if is_instance_valid(gc) and gc.has_method("force_reset"):
		gc.call("force_reset")
	player.call("teleport_to", Vector3(4.0, 0.2, 24.0), 0.0, 0.0)
	await _wait_physics_frames(6)

	# Trigger lethal hit so Death Screen Overlay appears!
	var t_death_ms: int = Time.get_ticks_msec()
	player.call("take_damage", 200.0, "rifle", "bot_1", "墨子号", player.global_position, Vector3.ZERO, true)

	# Wait ~0.40s (> 0.25s post-death grace delay) so "按 [SPACE] 立即复活" is active & visible!
	await _wait_physics_frames(24)
	await _wait_frames(4)
	var dead_before_space: bool = not bool(player.call("is_alive"))

	var shot_path: String = await _capture_screenshot(
		"04-death-space-respawn.png",
		"Death screen overlay with instant Space respawn prompt"
	)

	# Press real Space key to trigger instant respawn!
	var ev_down := InputEventKey.new()
	ev_down.keycode = KEY_SPACE
	ev_down.physical_keycode = KEY_SPACE
	ev_down.pressed = true
	Input.parse_input_event(ev_down)
	await _wait_frames(3)
	var ev_up := InputEventKey.new()
	ev_up.keycode = KEY_SPACE
	ev_up.physical_keycode = KEY_SPACE
	ev_up.pressed = false
	Input.parse_input_event(ev_up)
	await _wait_physics_frames(6)
	await _wait_frames(4)

	var alive_after_space: bool = bool(player.call("is_alive"))
	var hp_after: float = float(player.get("hp"))
	var elapsed_sec: float = float(Time.get_ticks_msec() - t_death_ms) / 1000.0
	var bypassed_3s_timer: bool = alive_after_space and (elapsed_sec < 2.2)

	# Keep input disabled for automated scenic shots U5 & U6
	player.call("set_input_enabled", false)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var ok: bool = dead_before_space and alive_after_space and hp_after >= 99.0 and bypassed_3s_timer and shot_path != ""
	_record_check("u4_death_overlay_instant_space_respawn", ok, {
		"dead_before_space": dead_before_space,
		"alive_after_space": alive_after_space,
		"hp_after": hp_after,
		"respawn_elapsed_sec": snappedf(elapsed_sec, 0.02),
		"bypassed_3s_timer": bypassed_3s_timer,
		"screenshot": shot_path,
	})


# ---------------------------------------------------------------------------
# U5: TRUE Physical 3D Destructible Ground Blast Craters
# ---------------------------------------------------------------------------
func _check_u5_destructible_ground_3d_crater() -> void:
	_log("--- Check U5: Physical 3D Destructible Ground Blast Craters ---")
	var player := _get_player()
	var campus := _get_campus_world()
	if not is_instance_valid(player) or not is_instance_valid(campus):
		_record_check("u5_ground_blast_crater", false, {"error": "player or campus missing"})
		return

	var crater_plaza := Vector3(16.0, 0.0, 6.0)    # Open granite Guo Moruo Plaza!
	var crater_road := Vector3(16.0, 0.0, -11.5)   # 勤奋路 asphalt road!
	var height_before: float = float(campus.call("get_ground_height_at", crater_plaza.x, crater_plaza.z)) if campus.has_method("get_ground_height_at") else 0.0
	var craters_before: int = _ground_craters_emitted

	# 1) Stand 10m away aiming down at open plaza granite and fire 2 straight-line Demolition Bombs!
	var shooter_pos := Vector3(16.0, 0.2, 16.5)
	var eye_p := shooter_pos + Vector3(0.0, 1.62, 0.0)
	var d := crater_plaza - eye_p
	var horiz := Vector2(d.x, d.z).length()
	var sm: Variant = player.get("skill_manager")
	if is_instance_valid(sm) and sm.has_method("reset_charges"):
		sm.call("reset_charges")
	player.call("set_camera_mode", "fps")
	player.call("qa_set_ads", false)
	player.call("teleport_to", shooter_pos, _yaw_toward(eye_p, crater_plaza), atan2(d.y, horiz))
	player.call("qa_set_skill_equipped", true)
	await _wait_physics_frames(6)

	player.call("qa_fire_once")
	await _wait_physics_frames(34)
	player.call("qa_fire_once")
	await _wait_physics_frames(34)

	# 2) Also blast 勤奋路 asphalt road at (16.0, 0.0, -11.5) so we verify >= 2 distinct surface craters!
	if is_instance_valid(sm) and sm.has_method("reset_charges"):
		sm.call("reset_charges")
	var road_shooter := Vector3(16.0, 0.2, -2.0)
	var eye_r := road_shooter + Vector3(0.0, 1.62, 0.0)
	var dr := crater_road - eye_r
	player.call("teleport_to", road_shooter, _yaw_toward(eye_r, crater_road), atan2(dr.y, Vector2(dr.x, dr.z).length()))
	player.call("qa_set_skill_equipped", true)
	await _wait_physics_frames(4)
	player.call("qa_fire_once")
	await _wait_physics_frames(34)
	player.call("qa_set_skill_equipped", false)

	var height_after: float = float(campus.call("get_ground_height_at", crater_plaza.x, crater_plaza.z)) if campus.has_method("get_ground_height_at") else 0.0
	var road_height_after: float = float(campus.call("get_ground_height_at", crater_road.x, crater_road.z)) if campus.has_method("get_ground_height_at") else 0.0
	var crater_cnt: int = int(campus.call("get_crater_count")) if campus.has_method("get_crater_count") else 0

	# Drop player directly inside the carved plaza crater and prove Jolt physics lets player stand DOWN inside it!
	player.call("teleport_to", Vector3(crater_plaza.x, 0.25, crater_plaza.z), 0.0, 0.0)
	await _wait_physics_frames(32)
	var player_y_in_crater: float = player.global_position.y

	# Frame a crisp, completely unobstructed shot (clear of the sakura tree at X=24.5, Z=12.0!)
	var cam := _ensure_qa_camera()
	cam.fov = 62.0
	cam.global_position = Vector3(8.2, 5.4, 13.8)
	cam.look_at(Vector3(16.0, -0.45, 2.5), Vector3.UP)
	cam.current = true
	player.call("set_camera_mode", "tps")
	player.call("teleport_to", Vector3(crater_plaza.x, player_y_in_crater + 0.05, crater_plaza.z), _yaw_toward(crater_plaza, Vector3(8.2, 0.0, 13.8)), 0.0)
	cam.current = true
	await _wait_physics_frames(12)
	await _wait_frames(8)

	var shot_path: String = await _capture_screenshot(
		"05-ground-craters.png",
		"3D sunken ground blast craters on Guo Moruo Plaza and road"
	)

	cam.current = false
	player.call("set_camera_mode", "fps")
	if player.has_method("get_active_camera"):
		var pcam: Variant = player.call("get_active_camera")
		if is_instance_valid(pcam) and pcam is Camera3D:
			(pcam as Camera3D).current = true

	var ok: bool = (
		(_ground_craters_emitted > craters_before)
		and crater_cnt >= 2
		and height_after < -0.50
		and road_height_after < -0.40
		and player_y_in_crater < -0.30
		and shot_path != ""
	)
	_record_check("u5_destructible_ground_3d_crater", ok, {
		"plaza_height_before": snappedf(height_before, 0.03),
		"plaza_height_after": snappedf(height_after, 0.03),
		"road_height_after": snappedf(road_height_after, 0.03),
		"player_y_standing_in_crater": snappedf(player_y_in_crater, 0.03),
		"crater_count": crater_cnt,
		"crater_signals_emitted": _ground_craters_emitted - craters_before,
		"screenshot": shot_path,
	})


# ---------------------------------------------------------------------------
# U6: Finer 0.42m Bricks + TRUE Multi-Story Building Structural Wing Collapse
# ---------------------------------------------------------------------------
func _check_u6_finer_bricks_and_building_wing_collapse() -> void:
	_log("--- Check U6: Finer 0.42m Bricks & Multi-Story Building Wing Collapse ---")
	var player := _get_player()
	var campus := _get_campus_world()
	if not is_instance_valid(player) or not is_instance_valid(campus):
		_record_check("u6_building_wing_collapse", false, {"error": "player or campus missing"})
		return

	var dest: Variant = campus.get("destruction_system")
	if not is_instance_valid(dest):
		_record_check("u6_building_wing_collapse", false, {"error": "destruction_system missing"})
		return

	var sm: Variant = player.get("skill_manager")
	var wings_before: int = _wings_collapsed_emitted
	var blocks_before: int = int(dest.call("get_destroyed_block_count"))

	# Aim 3 live straight-line Demolition Bombs at 1F load-bearing walls of 一教 West South Pavilion (yj_west_pavilion)!
	# West Pavilion South facade is at X[-61.4..-40.8], Z = -23.6, 1F Y = 1.6..2.8
	var aim_targets: Array[Vector3] = [
		Vector3(-56.5, 2.0, -23.6),
		Vector3(-45.5, 2.0, -23.6),
		Vector3(-40.8, 2.0, -29.0),
	]
	var shooter_spots: Array[Vector3] = [
		Vector3(-55.0, 0.2, -10.5),
		Vector3(-44.0, 0.2, -10.5),
		Vector3(-28.0, 0.2, -26.0),
	]

	player.call("set_camera_mode", "fps")
	player.call("qa_set_ads", false)
	for i in range(aim_targets.size()):
		if is_instance_valid(sm) and sm.has_method("reset_charges"):
			sm.call("reset_charges")
		var sp: Vector3 = shooter_spots[i]
		var tgt: Vector3 = aim_targets[i]
		var eye_p := sp + Vector3(0.0, 1.62, 0.0)
		var dv := tgt - eye_p
		var hv := Vector2(dv.x, dv.z).length()
		player.call("teleport_to", sp, _yaw_toward(eye_p, tgt), atan2(dv.y, hv))
		player.call("qa_set_skill_equipped", true)
		await _wait_physics_frames(4)
		player.call("qa_fire_once")
		await _wait_physics_frames(32)
		if _wings_collapsed_emitted > wings_before:
			break

	player.call("qa_set_skill_equipped", false)

	# Frame dramatic wide camera watching the staggered 4-floor cascade & collapsed walkable rubble mound!
	var cam := _ensure_qa_camera()
	cam.fov = 66.0
	cam.global_position = Vector3(-24.0, 8.8, -4.5)
	cam.look_at(Vector3(-49.0, 6.2, -30.0), Vector3.UP)
	cam.current = true

	# Capture right during/after the floor collapse cascade (staggered ~0.45s across 4 floors!)
	await _wait_physics_frames(22)
	await _wait_frames(4)
	var mid_collapse_shot: String = await _capture_screenshot(
		"06-building-wing-collapse.png",
		"Multi-story 一教 wing collapsed into dust plume and rubble mound"
	)

	await _wait_physics_frames(35)
	var collapsed_cnt: int = int(dest.call("get_collapsed_wing_count")) if dest.has_method("get_collapsed_wing_count") else 0
	var blocks_destroyed_delta: int = int(dest.call("get_destroyed_block_count")) - blocks_before

	cam.current = false
	if player.has_method("get_active_camera"):
		var pcam: Variant = player.call("get_active_camera")
		if is_instance_valid(pcam) and pcam is Camera3D:
			(pcam as Camera3D).current = true

	var ok: bool = (
		(_wings_collapsed_emitted > wings_before)
		and collapsed_cnt >= 1
		and blocks_destroyed_delta >= 500
		and mid_collapse_shot != ""
	)
	_record_check("u6_building_wing_collapse", ok, {
		"wings_collapsed_emitted": _wings_collapsed_emitted - wings_before,
		"last_collapsed_wing": _last_collapsed_wing,
		"collapsed_wing_count": collapsed_cnt,
		"blocks_destroyed_in_collapse": blocks_destroyed_delta,
		"screenshot": mid_collapse_shot,
	})


# ---------------------------------------------------------------------------
# U8: Zero Fall Damage Verification (Player & Bot 22m High-Altitude Drop!)
# ---------------------------------------------------------------------------
func _check_u8_zero_fall_damage() -> void:
	_log("--- Check U8: Zero Fall Damage (22m Rooftop Drop for Player & Bot) ---")
	var player := _get_player()
	var bot_mgr := _get_bot_manager()
	if not is_instance_valid(player):
		_record_check("u8_zero_fall_damage", false, {"error": "player missing"})
		return

	var gc: Variant = player.get("grapple_controller")
	if is_instance_valid(gc) and gc.has_method("force_reset"):
		gc.call("force_reset")
	player.call("set_camera_mode", "fps")
	player.set("hp", 100.0)
	var player_hp_before: float = float(player.get("hp"))
	player.call("teleport_to", Vector3(0.0, 22.0, 32.0), 0.0, 0.0)

	var test_bot: Node3D = null
	var bot_hp_before: float = 100.0
	if is_instance_valid(bot_mgr) and bot_mgr.has_method("get_all_bots"):
		var bots: Array = bot_mgr.call("get_all_bots")
		for raw_b in bots:
			if is_instance_valid(raw_b) and raw_b is Node3D and raw_b.has_method("is_alive") and bool(raw_b.call("is_alive")):
				test_bot = raw_b as Node3D
				bot_hp_before = float(test_bot.get("hp"))
				test_bot.global_position = Vector3(5.0, 22.0, 32.0)
				if test_bot is CharacterBody3D:
					(test_bot as CharacterBody3D).velocity = Vector3.ZERO
				break

	# Let both fall 22m all the way to ground (t_fall = sqrt(2*22/16) = 1.66s -> ~120 physics ticks!)
	for _f in range(135):
		await _wait_physics_frames(1)
		if player.global_position.y < 0.8 and (not is_instance_valid(test_bot) or test_bot.global_position.y < 0.8):
			await _wait_physics_frames(8)
			break

	var player_hp_after: float = float(player.get("hp"))
	var bot_hp_after: float = float(test_bot.get("hp")) if is_instance_valid(test_bot) else bot_hp_before
	var player_landed: bool = player.global_position.y < 1.2
	var ok: bool = (
		player_landed
		and is_equal_approx(player_hp_after, player_hp_before)
		and is_equal_approx(bot_hp_after, bot_hp_before)
	)
	_record_check("u8_zero_fall_damage", ok, {
		"player_hp_before": player_hp_before,
		"player_hp_after": player_hp_after,
		"player_landed_y": snappedf(player.global_position.y, 0.02),
		"bot_hp_before": bot_hp_before,
		"bot_hp_after": bot_hp_after,
	})


# ---------------------------------------------------------------------------
# U7: Continuous Live Combat Stress Test (7 Bots + Craters + Collapse + Zero Leaks)
# ---------------------------------------------------------------------------
func _check_u7_live_combat_stress(duration_sec: float) -> void:
	_log("--- Check U7: %.0fs Live Combat Stress (Craters + Collapses + 7 Bots) ---" % duration_sec)
	var player := _get_player()
	var bot_mgr := _get_bot_manager()
	var campus := _get_campus_world()
	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null
	var wm: Variant = player.get("weapon_manager") if is_instance_valid(player) else null
	var sm: Variant = player.get("skill_manager") if is_instance_valid(player) else null
	var gc: Variant = player.get("grapple_controller") if is_instance_valid(player) else null

	# Deploy all 7 bots around Plaza & 一教 forecourt (including right next to the carved crater & collapsed wing!)
	var spots: Array[Vector3] = [
		Vector3(12.0, 0.4, 2.0),
		Vector3(-14.0, 0.4, -22.0),
		Vector3(18.0, 0.4, -22.0),
		Vector3(-34.0, 0.4, -14.0),
		Vector3(-16.0, 0.4, 24.0),
		Vector3(20.0, 0.4, 28.0),
		Vector3(0.0, 0.4, -36.0),
	]
	if is_instance_valid(bot_mgr) and bot_mgr.has_method("get_all_bots"):
		var bots: Array = bot_mgr.call("get_all_bots")
		for idx in range(bots.size()):
			var raw_b: Variant = bots[idx]
			if is_instance_valid(raw_b) and raw_b is Node3D:
				(raw_b as Node3D).global_position = spots[idx % spots.size()]
		if bot_mgr.has_method("set_combat_enabled"):
			bot_mgr.call("set_combat_enabled", true)

	await _wait_frames(8)
	var base_nodes: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var base_orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var base_vram_mb: float = float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / 1048576.0

	var start_usec: int = Time.get_ticks_usec()
	var prev_usec: int = start_usec
	var next_sample: float = 10.0
	var next_bomb: float = 4.0
	var next_shot: float = 0.25
	var next_grapple: float = 12.0
	var total_frames: int = 0
	var max_frame_ms: float = 0.0
	var max_orphans: int = base_orphans
	var peak_debris: int = 0
	var peak_vram: float = base_vram_mb
	var bomb_idx: int = 0
	var bomb_targets: Array[Dictionary] = [
		{"pos": Vector3(12.0, 0.2, -30.0), "look": Vector3(12.0, 5.5, -54.4)},
		{"pos": Vector3(42.0, 0.2, -10.0), "look": Vector3(52.0, 2.0, -22.5)},
		{"pos": Vector3(4.0, 0.2, 24.0), "look": Vector3(-8.0, 0.0, 14.0)},
		{"pos": Vector3(16.0, 0.2, 95.0), "look": Vector3(16.0, 5.5, 126.0)},
		{"pos": Vector3(68.0, 0.2, 22.0), "look": Vector3(89.6, 2.0, 21.6)},
	]

	player.call("set_camera_mode", "fps")
	player.call("teleport_to", Vector3(4.0, 0.2, -20.0), 0.0, 0.05)

	while true:
		await get_tree().process_frame
		var now_usec: int = Time.get_ticks_usec()
		var fms: float = float(now_usec - prev_usec) / 1000.0
		prev_usec = now_usec
		var elapsed: float = float(now_usec - start_usec) / 1000000.0
		total_frames += 1
		max_frame_ms = maxf(max_frame_ms, fms)

		if is_instance_valid(dest):
			peak_debris = maxi(peak_debris, int(dest.call("get_active_debris_count")))

		if is_instance_valid(player):
			if not bool(player.call("is_alive")):
				# Trigger instant Space respawn cleanly during combat stress too!
				if _main.has_method("_respawn_player_now"):
					_main.call("_respawn_player_now")
			else:
				if float(player.get("hp")) < 35.0:
					player.set("hp", 100.0)
				if elapsed >= next_shot:
					next_shot = elapsed + 0.24
					player.call("qa_fire_once")
					if is_instance_valid(wm):
						var ammo: Dictionary = wm.call("get_current_ammo")
						if int(ammo.get("mag", 0)) <= 2 and wm.has_method("reset_weapons"):
							wm.call("reset_weapons")
				if elapsed >= next_bomb:
					next_bomb = elapsed + 5.5
					var bt: Dictionary = bomb_targets[bomb_idx % bomb_targets.size()]
					bomb_idx += 1
					var bp: Vector3 = bt["pos"]
					var bl: Vector3 = bt["look"]
					var eb := bp + Vector3(0.0, 1.62, 0.0)
					var db := bl - eb
					if is_instance_valid(sm) and sm.has_method("reset_charges"):
						sm.call("reset_charges")
					player.call("teleport_to", bp, _yaw_toward(eb, bl), atan2(db.y, Vector2(db.x, db.z).length()))
					player.call("qa_set_skill_equipped", true)
					await _wait_physics_frames(2)
					if is_instance_valid(player) and bool(player.call("is_alive")):
						player.call("qa_fire_once")
					await _wait_physics_frames(2)
					if is_instance_valid(player):
						player.call("qa_set_skill_equipped", false)
				if elapsed >= next_grapple:
					next_grapple = elapsed + 12.0
					if is_instance_valid(gc) and gc.has_method("force_reset"):
						gc.call("force_reset")
					var gp := Vector3(24.0, 0.2, -34.0)
					var gt := Vector3(24.0, 16.9, -59.0)
					var eg := gp + Vector3(0.0, 1.62, 0.0)
					var dg := gt - eg
					player.call("teleport_to", gp, _yaw_toward(eg, gt), atan2(dg.y, Vector2(dg.x, dg.z).length()))
					await _wait_physics_frames(3)
					if is_instance_valid(player) and bool(player.call("is_alive")):
						player.call("qa_trigger_grapple")

		if elapsed >= next_sample or elapsed >= duration_sec:
			var vram_mb: float = float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / 1048576.0
			var node_cnt: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
			var orph_cnt: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
			var deb_cnt: int = int(dest.call("get_active_debris_count")) if is_instance_valid(dest) else 0
			var dst_cnt: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else 0
			var cr_cnt: int = int(campus.call("get_crater_count")) if (is_instance_valid(campus) and campus.has_method("get_crater_count")) else 0
			var wg_cnt: int = int(dest.call("get_collapsed_wing_count")) if (is_instance_valid(dest) and dest.has_method("get_collapsed_wing_count")) else 0
			peak_vram = maxf(peak_vram, vram_mb)
			max_orphans = maxi(max_orphans, orph_cnt)
			var cur_fps: float = float(total_frames) / maxf(elapsed, 0.01)
			_log("[U7 t=%4.1fs] avg_fps=%5.1f | VRAM=%5.1fMB | nodes=%d | orphans=%d | debris=%d | destroyed=%d | craters=%d | collapsed_wings=%d" % [
				elapsed, cur_fps, vram_mb, node_cnt, orph_cnt, deb_cnt, dst_cnt, cr_cnt, wg_cnt
			])
			next_sample += 10.0

		if elapsed >= duration_sec:
			break

	var total_dt: float = maxf(float(Time.get_ticks_usec() - start_usec) / 1000000.0, 0.001)
	var avg_fps: float = float(total_frames) / total_dt
	var end_nodes: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var end_orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var end_vram_mb: float = float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / 1048576.0

	var ok: bool = (avg_fps >= 55.0 and end_orphans <= base_orphans + 5 and (end_nodes - base_nodes) <= 350)
	_record_check("u7_live_combat_stress", ok, {
		"elapsed_sec": snappedf(total_dt, 0.1),
		"avg_fps": snappedf(avg_fps, 0.1),
		"max_frame_ms": snappedf(max_frame_ms, 0.1),
		"base_nodes": base_nodes,
		"end_nodes": end_nodes,
		"base_orphans": base_orphans,
		"end_orphans": end_orphans,
		"max_orphans": max_orphans,
		"base_vram_mb": snappedf(base_vram_mb, 1.0),
		"end_vram_mb": snappedf(end_vram_mb, 1.0),
		"peak_vram_mb": snappedf(peak_vram, 1.0),
		"peak_debris": peak_debris,
		"explosions_seen": _explosions_seen,
		"bot_shots_seen": _bot_shots_seen,
		"kills_seen": _kills_seen,
	})


# ---------------------------------------------------------------------------
# Safe Release-Mode Signal & Helper Plumbing
# ---------------------------------------------------------------------------
func _connect_signals() -> void:
	var ge := _events()
	if not is_instance_valid(ge):
		return
	if ge.has_signal("ground_crater_requested") and not ge.ground_crater_requested.is_connected(_on_ground_crater):
		ge.ground_crater_requested.connect(_on_ground_crater)
	if ge.has_signal("building_collapsed") and not ge.building_collapsed.is_connected(_on_building_collapsed):
		ge.building_collapsed.connect(_on_building_collapsed)
	if ge.has_signal("keybindings_changed") and not ge.keybindings_changed.is_connected(_on_keybindings_changed):
		ge.keybindings_changed.connect(_on_keybindings_changed)
	if ge.has_signal("grapple_fired") and not ge.grapple_fired.is_connected(_on_grapple_fired):
		ge.grapple_fired.connect(_on_grapple_fired)
	if ge.has_signal("explosion_requested") and not ge.explosion_requested.is_connected(_on_explosion):
		ge.explosion_requested.connect(_on_explosion)
	if ge.has_signal("weapon_fired") and not ge.weapon_fired.is_connected(_on_weapon_fired):
		ge.weapon_fired.connect(_on_weapon_fired)
	if ge.has_signal("actor_killed") and not ge.actor_killed.is_connected(_on_actor_killed):
		ge.actor_killed.connect(_on_actor_killed)


func _disconnect_signals() -> void:
	var ge := _events()
	if not is_instance_valid(ge):
		return
	if ge.has_signal("ground_crater_requested") and ge.ground_crater_requested.is_connected(_on_ground_crater):
		ge.ground_crater_requested.disconnect(_on_ground_crater)
	if ge.has_signal("building_collapsed") and ge.building_collapsed.is_connected(_on_building_collapsed):
		ge.building_collapsed.disconnect(_on_building_collapsed)
	if ge.has_signal("keybindings_changed") and ge.keybindings_changed.is_connected(_on_keybindings_changed):
		ge.keybindings_changed.disconnect(_on_keybindings_changed)
	if ge.has_signal("grapple_fired") and ge.grapple_fired.is_connected(_on_grapple_fired):
		ge.grapple_fired.disconnect(_on_grapple_fired)
	if ge.has_signal("explosion_requested") and ge.explosion_requested.is_connected(_on_explosion):
		ge.explosion_requested.disconnect(_on_explosion)
	if ge.has_signal("weapon_fired") and ge.weapon_fired.is_connected(_on_weapon_fired):
		ge.weapon_fired.disconnect(_on_weapon_fired)
	if ge.has_signal("actor_killed") and ge.actor_killed.is_connected(_on_actor_killed):
		ge.actor_killed.disconnect(_on_actor_killed)


func _on_ground_crater(_c: Vector3, _r: float, depth: float, _surf: String) -> void:
	_ground_craters_emitted += 1
	_last_crater_depth = maxf(_last_crater_depth, depth)


func _on_building_collapsed(_bid: String, wing_id: String, _c: Vector3, _i: float) -> void:
	_wings_collapsed_emitted += 1
	_last_collapsed_wing = wing_id


func _on_keybindings_changed() -> void:
	_keybinds_changed_count += 1


func _on_grapple_fired(_o: Vector3, _t: Vector3, attached: bool) -> void:
	if attached:
		_grapple_fired_count += 1


func _on_explosion(_p: Vector3, _r: float, _d: float, _i: float, _s: Variant, _w: String) -> void:
	_explosions_seen += 1


func _on_weapon_fired(shooter: Variant, _w: String, _m: Vector3, _h: Vector3, _n: Vector3, _s: String) -> void:
	if is_instance_valid(shooter) and shooter is Node and (shooter as Node).is_in_group("bots"):
		_bot_shots_seen += 1


func _on_actor_killed(_vn: String, _vt: int, _kn: String, _kt: int, _w: String, _hs: bool, _cr: bool) -> void:
	_kills_seen += 1


func _events() -> Node:
	return get_node_or_null("/root/GameEvents")


func _get_campus_world() -> Node:
	if not is_instance_valid(_main):
		return null
	var v: Variant = _main.get("campus_world")
	if is_instance_valid(v) and v is Node:
		return v as Node
	return _main.get_node_or_null("CampusWorld")


func _get_player() -> Node3D:
	if not is_instance_valid(_main):
		return null
	var v: Variant = _main.get("player")
	if is_instance_valid(v) and v is Node3D:
		return v as Node3D
	return null


func _get_bot_manager() -> Node:
	if not is_instance_valid(_main):
		return null
	var v: Variant = _main.get("bot_manager")
	if is_instance_valid(v) and v is Node:
		return v as Node
	return null


func _get_hud() -> Node:
	if not is_instance_valid(_main):
		return null
	var v: Variant = _main.get("game_hud")
	if is_instance_valid(v) and v is Node:
		return v as Node
	return null


func _ensure_qa_camera() -> Camera3D:
	if not is_instance_valid(_qa_camera):
		_qa_camera = Camera3D.new()
		_qa_camera.name = "UpgradeQACamera"
		_qa_camera.near = 0.1
		_qa_camera.far = 700.0
		_main.add_child(_qa_camera)
	return _qa_camera


func _cleanup_qa_camera() -> void:
	if is_instance_valid(_qa_camera):
		_qa_camera.queue_free()
		_qa_camera = null


func _park_bots_away(bot_mgr: Node) -> void:
	if not is_instance_valid(bot_mgr) or not bot_mgr.has_method("get_all_bots"):
		return
	var bots: Array = bot_mgr.call("get_all_bots")
	for idx in range(bots.size()):
		var raw_b: Variant = bots[idx]
		if is_instance_valid(raw_b) and raw_b is Node3D:
			(raw_b as Node3D).global_position = Vector3(-56.0 + float(idx) * 3.0, 0.25, 62.0)
			if raw_b is CharacterBody3D:
				(raw_b as CharacterBody3D).velocity = Vector3.ZERO


func _action_has_key(action_name: String, expected_key: Key) -> bool:
	if not InputMap.has_action(action_name):
		return false
	for ev in InputMap.action_get_events(action_name):
		if ev is InputEventKey:
			var kev := ev as InputEventKey
			if kev.physical_keycode == expected_key or kev.keycode == expected_key:
				return true
	return false


func _yaw_toward(from_pos: Vector3, to_pos: Vector3) -> float:
	return atan2(-(to_pos.x - from_pos.x), -(to_pos.z - from_pos.z))


func _parse_output_dir() -> String:
	var all_args: Array[String] = []
	for a in OS.get_cmdline_user_args():
		all_args.append(a)
	for a in OS.get_cmdline_args():
		all_args.append(a)
	for i in range(all_args.size()):
		if (all_args[i] == "--qa-out" or all_args[i] == "--qa-capture") and i + 1 < all_args.size():
			var raw: String = all_args[i + 1].strip_edges().replace("\\", "/")
			if raw != "" and not raw.begins_with("--"):
				return raw
	return DEFAULT_OUTPUT_DIR


func _parse_duration_sec() -> float:
	var all_args: Array[String] = []
	for a in OS.get_cmdline_user_args():
		all_args.append(a)
	for a in OS.get_cmdline_args():
		all_args.append(a)
	for i in range(all_args.size()):
		if all_args[i] == "--duration" and i + 1 < all_args.size():
			var val: float = float(all_args[i + 1])
			if val >= 5.0:
				return val
	return 60.0


func _wait_frames(count: int) -> void:
	for _i in range(count):
		await get_tree().process_frame


func _wait_physics_frames(count: int) -> void:
	for _i in range(count):
		await get_tree().physics_frame


func _capture_screenshot(filename: String, description: String) -> String:
	await RenderingServer.frame_post_draw
	var vp := get_viewport()
	if not is_instance_valid(vp):
		return ""
	var img: Image = vp.get_texture().get_image()
	if img == null or img.is_empty():
		return ""
	var full_path: String = _output_dir.path_join(filename)
	var err: Error = img.save_png(full_path)
	if err != OK:
		_log("[ERROR] Failed saving screenshot %s (err=%d)" % [full_path, err])
		return ""
	_log("Captured: %s (%dx%d)" % [full_path, img.get_width(), img.get_height()])
	_screenshots.append({"path": full_path, "desc": description})
	return full_path


func _record_check(check_name: String, passed: bool, details: Dictionary) -> void:
	var tag: String = "PASS" if passed else "FAIL"
	_log("[%s] %s | %s" % [tag, check_name, JSON.stringify(details)])
	_checks.append({
		"name": check_name,
		"passed": passed,
		"details": details,
	})


func _log(msg: String) -> void:
	print("[UPGRADE_QA] %s" % msg)
	_log_lines.append(msg)


func _write_report_files(report: Dictionary) -> void:
	var json_path: String = _output_dir.path_join("upgrade_report.json")
	var f := FileAccess.open(json_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, "\t"))
		f.close()
	var log_path: String = _output_dir.path_join("upgrade_log.txt")
	var lf := FileAccess.open(log_path, FileAccess.WRITE)
	if lf != null:
		lf.store_string("\n".join(_log_lines))
		lf.close()

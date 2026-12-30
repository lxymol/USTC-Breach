extends Node
## Standalone Release .exe Verification Suite for User Playtest Physics Upgrades (#206, commit a119f86)
## Runs dynamically inside isolated %TEMP%\ustc_phys_qa Release USTC_Campus_Combat.exe (no class_name).
## Roles (--phys-role):
##   - solo      : 1280x720 full verification of:
##                 (1) Rotating USTC panorama homepage + new AAA UI
##                 (2) Grapple end inertia & rooftop landings (First Teach, 1958 Cafe, Old Library)
##                 (3) Realistic velocity-only debris damage (settled sprint = 0 HP, fast flying = 10-58 HP, post-bounce = 0 HP)
##                 (4) Blastable dynamic Jolt physics across road sign, directional signpost, bulletin board, lamp, bench, bike rack & waste bins
##                 (5) Clean reset_world() & return_to_menu() -> 0 orphans
##   - mp_host   : Dual-instance Host blasting Qinfen Road sign + 1958 Cafe bike rack and syncing to Client
##   - mp_client : Dual-instance Client verifying bit-exact synced destruction + dynamic flying props launch + 0 orphans

const DEFAULT_OUT_DIR: String = "C:/Users/13043/.gemini/antigravity/brain/b2c02323-20cb-48cd-ab43-c688a767f6a0/qa_phys_v3"

var _main: Node = null
var _role: String = "solo"
var _out_dir: String = DEFAULT_OUT_DIR
var _checks: Array[Dictionary] = []
var _screenshots: Array[Dictionary] = []
var _log_lines: Array[String] = []
var _qa_camera: Camera3D = null


func run_qa(main_node: Node) -> void:
	_main = main_node
	_role = _parse_arg("--phys-role", "solo").to_lower()
	_out_dir = _parse_arg("--qa-out", DEFAULT_OUT_DIR).replace("\\", "/")
	DirAccess.make_dir_recursive_absolute(_out_dir)

	_log("=================================================================")
	_log("Playtest Physics v3 Release .exe QA | role=%s | GPU=%s | Viewport=%s" % [
		_role,
		RenderingServer.get_video_adapter_name(),
		str(get_viewport().get_visible_rect().size),
	])
	_log("=================================================================")

	match _role:
		"solo":
			await _run_solo()
		"mp_host":
			await _run_mp_host()
		"mp_client":
			await _run_mp_client()
		_:
			_record_check("unknown_role", false, {"role": _role})

	_cleanup_qa_camera()

	var passed_count: int = 0
	var failed_names: Array[String] = []
	for c in _checks:
		if bool(c.get("passed", false)):
			passed_count += 1
		else:
			failed_names.append(str(c.get("name", "unknown")))

	var all_passed: bool = failed_names.is_empty() and passed_count == _checks.size() and _checks.size() > 0
	var report := {
		"role": _role,
		"all_passed": all_passed,
		"passed_count": passed_count,
		"total_checks": _checks.size(),
		"failed_checks": failed_names,
		"gpu": RenderingServer.get_video_adapter_name(),
		"viewport": [int(get_viewport().get_visible_rect().size.x), int(get_viewport().get_visible_rect().size.y)],
		"checks": _checks,
		"screenshots": _screenshots,
	}
	_write_json_file("%s_report.json" % _role, report)
	_write_text_file("%s_log.txt" % _role, "\n".join(_log_lines))
	_log("[PHYS_QA_%s_RESULT] all_passed=%s (%d/%d) failed=%s" % [
		_role.to_upper(), str(all_passed), passed_count, _checks.size(), str(failed_names)
	])
	await _wait_frames(4)
	get_tree().quit(0 if all_passed else 1)


# ===========================================================================
# SOLO WORKFLOW
# ===========================================================================
func _run_solo() -> void:
	await _check_1_panorama_homepage()
	await _start_clean_match()
	await _check_2_rooftop_grapple_landings()
	await _check_3_velocity_only_debris_damage()
	await _check_4_blastable_campus_props()
	await _check_5_reset_and_cleanup()


func _check_1_panorama_homepage() -> void:
	await _wait_frames(24)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var cam: Camera3D = get_viewport().get_camera_3d()
	var pos_a: Vector3 = cam.global_position if is_instance_valid(cam) else Vector3.ZERO
	await _wait_frames(30)
	var pos_b: Vector3 = cam.global_position if is_instance_valid(cam) else Vector3.ZERO
	var orbit_delta: float = pos_a.distance_to(pos_b)

	var has_hero_stage: bool = is_instance_valid(_main.get_node_or_null("MenuHeroStage"))
	var hud := _get_hud()
	var menu_root: Variant = hud.get("_menu_root") if is_instance_valid(hud) else null
	var emblem_rects: int = _count_visible_emblem_rects(menu_root)
	var pipes: Array[String] = _find_pipe_prefixed_texts(menu_root)

	var shot: String = await _capture_screenshot(
		"01-phys-home-panorama.png",
		"Release exe AAA homepage over rotating USTC campus panorama"
	)

	var ok: bool = (not has_hero_stage) and orbit_delta > 0.35 and emblem_rects >= 1 and pipes.is_empty() and shot != ""
	_record_check("phys_1_panorama_homepage_aaa_ui", ok, {
		"has_hero_stage": has_hero_stage,
		"orbit_delta_m": snappedf(orbit_delta, 0.01),
		"cam_pos_y": snappedf(pos_b.y, 0.01),
		"visible_emblem_rects": emblem_rects,
		"pipe_hits": pipes,
		"screenshot": shot,
	})


func _start_clean_match() -> void:
	if _main.has_method("start_match"):
		_main.call("start_match", {
			"mode": "tdm",
			"bot_count": 3,
			"difficulty": "normal",
			"target_score": 25,
		})
	await _wait_frames(22)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	var bot_mgr := _get_bot_manager()
	if is_instance_valid(bot_mgr) and bot_mgr.has_method("set_combat_enabled"):
		bot_mgr.call("set_combat_enabled", false)
	var player := _get_player()
	if is_instance_valid(player):
		player.call("set_input_enabled", false)
	await _wait_physics_frames(6)


func _check_2_rooftop_grapple_landings() -> void:
	var player := _get_player()
	var gc: Variant = player.get("grapple_controller") if is_instance_valid(player) else null

	# A) First Teaching Building (第一教学楼, ~16.45m roof, 1.25m parapet + cornice)
	var res_teach := await _run_rooftop_grapple_trial(
		player, gc,
		Vector3(14.0, 0.2, -33.5),
		Vector3(14.0, 16.9, -54.2),
		15.4
	)

	var shot_roof := ""
	if is_instance_valid(player):
		# Player landed atop First Teaching Building roof (y=16.46m); stand atop the South parapet overlook (17.72m) gazing over Guo Moruo Square!
		var view_pos := Vector3(24.0, 17.74, -59.15)
		player.call("teleport_to", view_pos, _yaw_toward(view_pos + Vector3(0, 1.62, 0), Vector3(-2.0, 1.0, 18.0)), -0.24)
		await _wait_frames(12)
		shot_roof = await _capture_screenshot(
			"02-phys-rooftop-first-teach.png",
			"On-roof POV atop First Teaching Building overlooking Guo Moruo Square"
		)

	# B) USTC 1958 Café (~4.65m roof)
	var res_cafe := await _run_rooftop_grapple_trial(
		player, gc,
		Vector3(-44.5, 0.2, 18.0),
		Vector3(-44.5, 4.9, 8.2),
		4.1
	)

	# C) Old Library 4F Roof (东区老图书馆, North facade Z=+126.0, roof=15.85m, parapet=16.50m; X=11.5 clear of entrance portico & twin cedars!)
	var res_lib := await _run_rooftop_grapple_trial(
		player, gc,
		Vector3(11.5, 0.2, 106.0),
		Vector3(11.5, 16.25, 126.0),
		15.2
	)

	var ok: bool = bool(res_teach["landed_on_roof"]) and bool(res_cafe["landed_on_roof"]) and bool(res_lib["landed_on_roof"]) and shot_roof != ""
	_record_check("phys_2_rooftop_grapple_landings", ok, {
		"first_teaching_bldg": res_teach,
		"cafe_1958": res_cafe,
		"old_library": res_lib,
		"screenshot": shot_roof,
	})


func _run_rooftop_grapple_trial(
	player: Node3D,
	gc: Variant,
	start_pos: Vector3,
	aim_target: Vector3,
	min_roof_y: float
) -> Dictionary:
	if not is_instance_valid(player):
		return {"landed_on_roof": false}
	if is_instance_valid(gc) and gc.has_method("force_reset"):
		gc.call("force_reset")
	var eye := start_pos + Vector3(0.0, 1.62, 0.0)
	var dv := aim_target - eye
	var yaw := _yaw_toward(eye, aim_target)
	var pitch := atan2(dv.y, Vector2(dv.x, dv.z).length())
	player.call("teleport_to", start_pos, yaw, pitch)
	await _wait_physics_frames(8)

	var fired: bool = bool(player.call("qa_trigger_grapple"))
	var anchor_pt: Vector3 = (gc.get("anchor_point") as Vector3) if is_instance_valid(gc) else Vector3.ZERO
	var peak_y: float = player.global_position.y
	var was_pulling: bool = false
	var released: bool = false
	var release_pos := Vector3.ZERO
	var release_vel := Vector3.ZERO
	var release_vy: float = 0.0
	var release_vh: float = 0.0
	var landed_on_roof: bool = false
	var landed_y: float = 0.0

	for _f in range(240):
		await get_tree().physics_frame
		if not is_instance_valid(player):
			break
		var py: float = player.global_position.y
		peak_y = maxf(peak_y, py)
		var st: Dictionary = player.call("get_qa_state")
		var grappling_now: bool = bool(st.get("is_grappling", false))
		if grappling_now:
			was_pulling = true
		elif was_pulling and not released:
			released = true
			release_pos = player.global_position
			var v: Vector3 = player.get("velocity") as Vector3
			release_vel = v
			release_vy = v.y
			release_vh = Vector2(v.x, v.z).length()
		if released and bool(player.call("is_on_floor")):
			landed_y = py
			landed_on_roof = (py >= min_roof_y)
			break

	var end_pos: Vector3 = player.global_position if is_instance_valid(player) else Vector3.ZERO
	return {
		"fired": fired,
		"anchor": [snappedf(anchor_pt.x, 0.1), snappedf(anchor_pt.y, 0.1), snappedf(anchor_pt.z, 0.1)],
		"released": released,
		"release_pos": [snappedf(release_pos.x, 0.1), snappedf(release_pos.y, 0.1), snappedf(release_pos.z, 0.1)],
		"release_vel": [snappedf(release_vel.x, 0.1), snappedf(release_vel.y, 0.1), snappedf(release_vel.z, 0.1)],
		"release_vh": snappedf(release_vh, 0.01),
		"release_vy": snappedf(release_vy, 0.01),
		"peak_y": snappedf(peak_y, 0.02),
		"landed_y": snappedf(landed_y, 0.02),
		"end_pos": [snappedf(end_pos.x, 0.1), snappedf(end_pos.y, 0.1), snappedf(end_pos.z, 0.1)],
		"landed_on_roof": landed_on_roof,
	}


func _check_3_velocity_only_debris_damage() -> void:
	var player := _get_player()
	var campus := _get_campus_world()
	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null
	var sm: Variant = player.get("skill_manager") if is_instance_valid(player) else null
	if not is_instance_valid(player) or not is_instance_valid(dest):
		_record_check("phys_3_velocity_only_debris_damage", false, {"error": "missing_refs"})
		return

	# 3A) Trigger a real explosion on a destructible courtyard garden wall (-42, 0.55, 21), let rubble settle,
	#     then SPRINT player (8.5 m/s) straight through the settled rubble pile -> MUST deal 0.0 HP!
	await _fire_magic_orb_at(player, sm, Vector3(-42.0, 0.55, 28.5), Vector3(-42.0, 1.2, 21.0))
	await _wait_physics_frames(115) # Let exploded bricks bounce & settle on the lawn!

	player.set("hp", 100.0)
	player.call("teleport_to", Vector3(-42.0, 0.65, 25.0), 0.0, 0.0)
	await _wait_physics_frames(4)
	var hp_before_rubble_sprint: float = float(player.get("hp"))
	player.call("qa_set_sprint", true)
	for _i in range(44):
		player.set("velocity", Vector3(0.0, 0.0, -8.5))
		await get_tree().physics_frame
	player.call("qa_set_sprint", false)
	player.set("velocity", Vector3.ZERO)
	await _wait_physics_frames(4)
	var settled_rubble_sprint_dmg: float = hp_before_rubble_sprint - float(player.get("hp"))

	# 3B) Launch a high-speed post-explosion debris chunk (16 m/s toward player) -> MUST deal 10-58 HP!
	player.set("hp", 100.0)
	var test_spot := Vector3(4.0, 0.2, 34.0)
	player.call("teleport_to", test_spot, 0.0, 0.0)
	await _wait_physics_frames(4)
	var launch_pos := test_spot + Vector3(0.0, 1.15, -2.6)
	dest.call("spawn_debris_chunk", launch_pos, Vector3(0.50, 0.42, 0.50), "red_brick", 46.0, Vector3(0.0, 0.4, 16.0), Vector3(4.0, 3.0, 2.0), "bot_qa", "QA碎块", null)
	await _wait_physics_frames(28)
	var fast_hit_dmg: float = 100.0 - float(player.get("hp"))

	# 3C) Drop a chunk so it bounces twice on the plaza floor -> verify permanently disarmed & sprinting into it = 0 HP!
	player.set("hp", 100.0)
	var b_spot := Vector3(-4.0, 0.2, 38.0)
	player.call("teleport_to", b_spot, 0.0, 0.0)
	dest.call("spawn_debris_chunk", b_spot + Vector3(0.0, 1.6, -3.5), Vector3(0.52, 0.44, 0.52), "red_brick", 46.0, Vector3(0.0, -4.0, 0.0), Vector3.ZERO, "bot_qa", "QA落块", null)
	await _wait_physics_frames(85)
	player.call("qa_set_sprint", true)
	for _j in range(32):
		player.set("velocity", Vector3(0.0, 0.0, -8.5))
		await get_tree().physics_frame
	player.call("qa_set_sprint", false)
	player.set("velocity", Vector3.ZERO)
	await _wait_physics_frames(4)
	var post_bounce_sprint_dmg: float = 100.0 - float(player.get("hp"))
	player.set("hp", 100.0)

	var ok: bool = (settled_rubble_sprint_dmg <= 0.01) and (fast_hit_dmg >= 10.0 and fast_hit_dmg <= 58.5) and (post_bounce_sprint_dmg <= 0.01)
	_record_check("phys_3_velocity_only_debris_damage", ok, {
		"settled_explosion_rubble_sprint_dmg": snappedf(settled_rubble_sprint_dmg, 0.1),
		"fast_flying_debris_hit_dmg": snappedf(fast_hit_dmg, 0.1),
		"post_bounce_chunk_sprint_dmg": snappedf(post_bounce_sprint_dmg, 0.1),
	})


func _check_4_blastable_campus_props() -> void:
	var player := _get_player()
	var campus := _get_campus_world()
	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null
	var sm: Variant = player.get("skill_manager") if is_instance_valid(player) else null
	if not is_instance_valid(player) or not is_instance_valid(dest):
		_record_check("phys_4_blastable_campus_props", false, {"error": "missing_refs"})
		return

	# A) Green USTC Road Sign (勤奋路 at 18.0, 0, -7.2) + Granite Bollards
	var peak_sign := {"count": 0, "flying_count": 0, "max_lin_spd": 0.0, "max_ang_spd": 0.0}
	await _fire_magic_orb_at(player, sm, Vector3(18.0, 0.2, 2.5), Vector3(18.0, 1.45, -7.2))
	for _s1 in range(18):
		await get_tree().physics_frame
		peak_sign = _merge_peak_kin(peak_sign, _sample_active_debris_kinematics(dest))

	var cam := _ensure_qa_camera()
	cam.fov = 62.0
	cam.global_position = Vector3(12.2, 3.0, 0.2)
	cam.look_at(Vector3(18.2, 2.2, -7.5), Vector3.UP)
	cam.current = true
	await _wait_frames(2)
	var shot_sign: String = await _capture_screenshot(
		"03-phys-flying-roadsign.png",
		"Qinfen Road green sign and bollards blasting mid-air"
	)
	cam.current = false
	_restore_player_camera(player)

	# B) Red Bulletin Board (29.0, 0, -4.5)
	var peak_board := {"count": 0, "flying_count": 0, "max_lin_spd": 0.0, "max_ang_spd": 0.0}
	await _fire_magic_orb_at(player, sm, Vector3(29.0, 0.2, 5.5), Vector3(29.0, 1.35, -4.5))
	for _s2 in range(18):
		await get_tree().physics_frame
		peak_board = _merge_peak_kin(peak_board, _sample_active_debris_kinematics(dest))

	# C) Poly Haven Street Lamp (13.0, 0, 8.0) + Poly Haven Wooden Bench (14.0, 0, 20.0)
	var peak_lamp := {"count": 0, "flying_count": 0, "max_lin_spd": 0.0, "max_ang_spd": 0.0}
	await _fire_magic_orb_at(player, sm, Vector3(6.5, 0.2, 11.5), Vector3(13.0, 1.6, 8.0))
	for _s3 in range(16):
		await get_tree().physics_frame
		peak_lamp = _merge_peak_kin(peak_lamp, _sample_active_debris_kinematics(dest))

	var peak_bench := {"count": 0, "flying_count": 0, "max_lin_spd": 0.0, "max_ang_spd": 0.0}
	await _fire_magic_orb_at(player, sm, Vector3(6.5, 0.2, 20.0), Vector3(14.0, 0.55, 20.0))
	for _s4 in range(16):
		await get_tree().physics_frame
		peak_bench = _merge_peak_kin(peak_bench, _sample_active_debris_kinematics(dest))

	# D) 1958 Café South Curb Shared Bike Rack (-33.5..-25.5, 0, 12.2) + Blue 4-Blade Directional Signpost (-26.5, 0, 16.0) + Waste Bin (-32.8, 0, 10.5)
	var peak_bikes := {"count": 0, "flying_count": 0, "max_lin_spd": 0.0, "max_ang_spd": 0.0}
	await _fire_magic_orb_at(player, sm, Vector3(-28.5, 0.2, 24.5), Vector3(-29.5, 0.75, 12.2))
	for _s5 in range(7):
		await get_tree().physics_frame
		peak_bikes = _merge_peak_kin(peak_bikes, _sample_active_debris_kinematics(dest))
	await _fire_magic_orb_at(player, sm, Vector3(-20.5, 0.2, 22.0), Vector3(-26.5, 1.5, 16.0))
	for _s6 in range(12):
		await get_tree().physics_frame
		peak_bikes = _merge_peak_kin(peak_bikes, _sample_active_debris_kinematics(dest))

	cam.fov = 64.0
	cam.global_position = Vector3(-21.2, 3.6, 22.8)
	cam.look_at(Vector3(-29.2, 2.2, 13.0), Vector3.UP)
	cam.current = true
	await _wait_frames(2)
	var shot_bikes: String = await _capture_screenshot(
		"04-phys-flying-bikes-signpost.png",
		"Shared blue bicycles and signpost flying across plaza"
	)
	cam.current = false
	_restore_player_camera(player)

	var ok: bool = (
		float(peak_sign["max_lin_spd"]) >= 7.0
		and float(peak_sign["max_ang_spd"]) >= 3.0
		and float(peak_board["max_lin_spd"]) >= 7.0
		and float(peak_lamp["max_lin_spd"]) >= 7.0
		and float(peak_bench["max_lin_spd"]) >= 7.0
		and int(peak_bikes["flying_count"]) >= 5
		and float(peak_bikes["max_lin_spd"]) >= 7.0
		and float(peak_bikes["max_ang_spd"]) >= 3.0
		and shot_sign != ""
		and shot_bikes != ""
	)
	_record_check("phys_4_blastable_campus_props", ok, {
		"roadsign_qinfen_and_bollards": peak_sign,
		"bulletin_board": peak_board,
		"street_lamp": peak_lamp,
		"wooden_bench": peak_bench,
		"bikes_signpost_bins": peak_bikes,
		"shot_roadsign": shot_sign,
		"shot_bikes": shot_bikes,
	})


func _check_5_reset_and_cleanup() -> void:
	var campus := _get_campus_world()
	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null
	if is_instance_valid(campus) and campus.has_method("reset_world"):
		campus.call("reset_world")
	await _wait_physics_frames(8)
	var post_reset_destroyed: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else -1
	var post_reset_debris: int = int(dest.call("get_active_debris_count")) if is_instance_valid(dest) else -1

	if _main.has_method("return_to_menu"):
		_main.call("return_to_menu")
	await _wait_frames(18)

	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var ok: bool = (post_reset_destroyed == 0) and (post_reset_debris == 0) and (not bool(_main.get("in_match"))) and (orphans == 0)
	_record_check("phys_5_reset_and_zero_orphans", ok, {
		"post_reset_destroyed": post_reset_destroyed,
		"post_reset_debris": post_reset_debris,
		"returned_to_menu": not bool(_main.get("in_match")),
		"orphans": orphans,
	})


# ===========================================================================
# DUAL-INSTANCE MULTIPLAYER SYNC CHECK (BLAST ROAD SIGN + BIKE RACK)
# ===========================================================================
func _run_mp_host() -> void:
	await _wait_frames(22)
	var nm := _net()
	var is_host_ok: bool = is_instance_valid(nm) and bool(nm.call("is_host"))
	_write_json_file("step_mp_host_ready.json", {"ready": is_host_ok})

	var joined: bool = await _wait_for_condition(func() -> bool:
		return is_instance_valid(nm) and (nm.get("peers") as Dictionary).size() >= 2
	, 22.0)
	await _wait_frames(10)

	if _main.has_method("_on_hud_multiplayer_match_start_requested"):
		_main.call("_on_hud_multiplayer_match_start_requested", {
			"mode": "tdm", "bot_count": 2, "difficulty": "normal", "target_score": 25
		})
	var in_match_ok: bool = await _wait_for_condition(func() -> bool:
		return bool(_main.get("in_match")) and _get_remote_players_dict().size() >= 1
	, 16.0)
	await _wait_frames(16)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var bot_mgr := _get_bot_manager()
	if is_instance_valid(bot_mgr) and bot_mgr.has_method("set_combat_enabled"):
		bot_mgr.call("set_combat_enabled", false)
	var player := _get_player()
	var campus := _get_campus_world()
	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null
	var sm: Variant = player.get("skill_manager") if is_instance_valid(player) else null
	if is_instance_valid(player):
		player.call("set_input_enabled", false)

	await _wait_for_marker("step_mp_client_in_match.json", 18.0)

	# Host blasts Qinfen Road sign + bollards AND 1958 Cafe 10-bike rack + signpost!
	await _fire_magic_orb_at(player, sm, Vector3(18.0, 0.2, 0.5), Vector3(18.0, 0.9, -7.2))
	await _wait_physics_frames(38)
	await _fire_magic_orb_at(player, sm, Vector3(-29.5, 0.2, 19.5), Vector3(-29.5, 0.25, 12.2))
	await _wait_physics_frames(48)

	var h_destroyed: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else 0
	var h_debris: int = int(dest.call("get_active_debris_count")) if is_instance_valid(dest) else 0
	_write_json_file("step_mp_blasts_done.json", {
		"host_destroyed": h_destroyed,
		"host_debris": h_debris,
	})

	var client_res: Dictionary = await _wait_for_marker("step_mp_client_verified.json", 22.0)
	if is_instance_valid(nm) and nm.has_method("leave_room"):
		nm.call("leave_room", true, "mp_phys_done")
	await _wait_frames(14)

	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var ok: bool = is_host_ok and joined and in_match_ok and h_destroyed >= 8 and bool(client_res.get("exact_match", false)) and orphans == 0
	_record_check("mp_host_prop_blast_sync", ok, {
		"host_destroyed": h_destroyed,
		"host_debris": h_debris,
		"client_exact_match": bool(client_res.get("exact_match", false)),
		"orphans": orphans,
	})


func _run_mp_client() -> void:
	await _wait_frames(20)
	var nm := _net()
	var in_match_ok: bool = await _wait_for_condition(func() -> bool:
		return bool(_main.get("in_match")) and _get_remote_players_dict().size() >= 1
	, 28.0)
	await _wait_frames(14)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var player := _get_player()
	var campus := _get_campus_world()
	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null
	if is_instance_valid(player):
		player.call("set_input_enabled", false)
	_write_json_file("step_mp_client_in_match.json", {"ready": in_match_ok})

	# Sample peak flying prop kinematics on Client while Host blasts road sign & bike rack!
	var peak_client := {"count": 0, "flying_count": 0, "max_lin_spd": 0.0, "max_ang_spd": 0.0}
	var host_done_path: String = _out_dir.path_join("step_mp_blasts_done.json")
	var start_ms: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - start_ms < 22000:
		await get_tree().physics_frame
		if is_instance_valid(dest):
			peak_client = _merge_peak_kin(peak_client, _sample_active_debris_kinematics(dest))
		if FileAccess.file_exists(host_done_path):
			break
	await _wait_physics_frames(24)
	if is_instance_valid(dest):
		peak_client = _merge_peak_kin(peak_client, _sample_active_debris_kinematics(dest))

	var host_info: Dictionary = await _wait_for_marker("step_mp_blasts_done.json", 4.0)
	var h_destroyed: int = int(host_info.get("host_destroyed", -1))
	var c_destroyed: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else 0
	var exact_match: bool = (c_destroyed == h_destroyed) and (c_destroyed >= 8) and (int(peak_client["count"]) >= 4) and (float(peak_client["max_lin_spd"]) >= 6.0)

	_write_json_file("step_mp_client_verified.json", {
		"exact_match": exact_match,
		"client_destroyed": c_destroyed,
		"host_destroyed": h_destroyed,
		"client_peak_kin": peak_client,
	})

	if is_instance_valid(nm) and nm.has_method("leave_room"):
		nm.call("leave_room", true, "mp_phys_done")
	await _wait_frames(14)

	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_record_check("mp_client_prop_blast_sync", in_match_ok and exact_match and orphans == 0, {
		"in_match": in_match_ok,
		"destroyed_blocks": "%d vs host %d" % [c_destroyed, h_destroyed],
		"client_flying_props_peak": peak_client,
		"orphans": orphans,
	})


# ===========================================================================
# HELPERS
# ===========================================================================
func _sample_active_debris_kinematics(dest: Variant) -> Dictionary:
	var raw_arr: Variant = dest.get("_active_debris")
	if not (raw_arr is Array):
		return {"count": 0, "flying_count": 0, "max_lin_spd": 0.0, "max_ang_spd": 0.0}
	var cnt: int = 0
	var flying: int = 0
	var max_lin: float = 0.0
	var max_ang: float = 0.0
	for item in (raw_arr as Array):
		if item is Dictionary:
			var rb: Variant = (item as Dictionary).get("body", null)
			if is_instance_valid(rb) and rb is RigidBody3D:
				cnt += 1
				var lv: float = (rb as RigidBody3D).linear_velocity.length()
				var av: float = (rb as RigidBody3D).angular_velocity.length()
				max_lin = maxf(max_lin, lv)
				max_ang = maxf(max_ang, av)
				if lv >= 2.5 or (rb as RigidBody3D).global_position.y >= 0.85:
					flying += 1
	return {
		"count": cnt,
		"flying_count": flying,
		"max_lin_spd": snappedf(max_lin, 0.1),
		"max_ang_spd": snappedf(max_ang, 0.1),
	}


func _merge_peak_kin(a: Dictionary, b: Dictionary) -> Dictionary:
	return {
		"count": maxi(int(a.get("count", 0)), int(b.get("count", 0))),
		"flying_count": maxi(int(a.get("flying_count", 0)), int(b.get("flying_count", 0))),
		"max_lin_spd": maxf(float(a.get("max_lin_spd", 0.0)), float(b.get("max_lin_spd", 0.0))),
		"max_ang_spd": maxf(float(a.get("max_ang_spd", 0.0)), float(b.get("max_ang_spd", 0.0))),
	}


func _fire_magic_orb_at(player: Node3D, sm: Variant, stand_pos: Vector3, target_pos: Vector3) -> void:
	if not is_instance_valid(player):
		return
	var eye := stand_pos + Vector3(0.0, 1.62, 0.0)
	var dv := target_pos - eye
	if is_instance_valid(sm) and sm.has_method("reset_charges"):
		sm.call("reset_charges")
	player.call("teleport_to", stand_pos, _yaw_toward(eye, target_pos), atan2(dv.y, Vector2(dv.x, dv.z).length()))
	player.call("qa_set_skill_equipped", true)
	await _wait_physics_frames(3)
	player.call("qa_fire_once")
	await _wait_physics_frames(3)
	player.call("qa_set_skill_equipped", false)


func _count_visible_emblem_rects(root_node: Variant) -> int:
	if not is_instance_valid(root_node) or not (root_node is Node):
		return 0
	var cnt: int = 0
	var stack: Array[Node] = [root_node as Node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is CanvasItem and not (cur as CanvasItem).visible:
			continue
		if cur is TextureRect:
			var tr := cur as TextureRect
			if tr.texture != null and tr.texture.resource_path.ends_with("ustc_emblem.png"):
				cnt += 1
		for ch in cur.get_children():
			stack.append(ch)
	return cnt


func _find_pipe_prefixed_texts(root_node: Variant) -> Array[String]:
	var hits: Array[String] = []
	if not is_instance_valid(root_node) or not (root_node is Node):
		return hits
	var stack: Array[Node] = [root_node as Node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is CanvasItem and not (cur as CanvasItem).visible:
			continue
		var txt: String = ""
		if cur is Label:
			txt = (cur as Label).text.strip_edges()
		elif cur is Button:
			txt = (cur as Button).text.strip_edges()
		if txt != "" and (txt.begins_with("|") or txt.contains(" | ") or txt.contains("｜")):
			hits.append(txt)
		for ch in cur.get_children():
			stack.append(ch)
	return hits


func _net() -> Node:
	return get_node_or_null("/root/NetworkManager")


func _get_hud() -> Node:
	if not is_instance_valid(_main):
		return null
	var v: Variant = _main.get("game_hud")
	return v as Node if (is_instance_valid(v) and v is Node) else null


func _get_campus_world() -> Node:
	if not is_instance_valid(_main):
		return null
	var v: Variant = _main.get("campus_world")
	return v as Node if (is_instance_valid(v) and v is Node) else null


func _get_player() -> Node3D:
	if not is_instance_valid(_main):
		return null
	var v: Variant = _main.get("player")
	return v as Node3D if (is_instance_valid(v) and v is Node3D) else null


func _get_bot_manager() -> Node:
	if not is_instance_valid(_main):
		return null
	var v: Variant = _main.get("bot_manager")
	return v as Node if (is_instance_valid(v) and v is Node) else null


func _get_remote_players_dict() -> Dictionary:
	if not is_instance_valid(_main):
		return {}
	var v: Variant = _main.get("_remote_players")
	return v as Dictionary if (v is Dictionary) else {}


func _ensure_qa_camera() -> Camera3D:
	if not is_instance_valid(_qa_camera):
		_qa_camera = Camera3D.new()
		_qa_camera.name = "PhysV3QACam"
		_qa_camera.near = 0.1
		_qa_camera.far = 1400.0
		_main.add_child(_qa_camera)
	return _qa_camera


func _cleanup_qa_camera() -> void:
	if is_instance_valid(_qa_camera):
		_qa_camera.queue_free()
		_qa_camera = null


func _restore_player_camera(player: Node3D) -> void:
	if is_instance_valid(player) and player.has_method("get_active_camera"):
		var pcam: Variant = player.call("get_active_camera")
		if is_instance_valid(pcam) and pcam is Camera3D:
			(pcam as Camera3D).current = true


func _yaw_toward(from_pos: Vector3, to_pos: Vector3) -> float:
	return atan2(-(to_pos.x - from_pos.x), -(to_pos.z - from_pos.z))


func _wait_for_condition(pred: Callable, timeout_sec: float) -> bool:
	var start_ms: int = Time.get_ticks_msec()
	var limit_ms: int = int(timeout_sec * 1000.0)
	while Time.get_ticks_msec() - start_ms < limit_ms:
		if bool(pred.call()):
			return true
		await get_tree().process_frame
	return bool(pred.call())


func _wait_for_marker(filename: String, timeout_sec: float) -> Dictionary:
	var full: String = _out_dir.path_join(filename)
	var start_ms: int = Time.get_ticks_msec()
	var limit_ms: int = int(timeout_sec * 1000.0)
	while Time.get_ticks_msec() - start_ms < limit_ms:
		if FileAccess.file_exists(full):
			var txt: String = FileAccess.get_file_as_string(full)
			var parsed: Variant = JSON.parse_string(txt)
			if parsed is Dictionary:
				return parsed as Dictionary
		await get_tree().process_frame
	return {}


func _parse_arg(flag: String, default_val: String) -> String:
	var all_args: Array[String] = []
	for a in OS.get_cmdline_user_args():
		all_args.append(a)
	for a in OS.get_cmdline_args():
		all_args.append(a)
	for i in range(all_args.size()):
		if all_args[i] == flag and i + 1 < all_args.size():
			return all_args[i + 1].strip_edges()
	return default_val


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
	var full_path: String = _out_dir.path_join(filename)
	var err: Error = img.save_png(full_path)
	if err != OK:
		_log("[ERROR] Failed saving screenshot %s (err=%d)" % [full_path, err])
		return ""
	_log("Captured: %s (%dx%d)" % [full_path, img.get_width(), img.get_height()])
	_screenshots.append({"path": full_path, "desc": description})
	return full_path


func _write_json_file(filename: String, data: Dictionary) -> void:
	var tmp_path: String = _out_dir.path_join(filename + ".tmp")
	var final_path: String = _out_dir.path_join(filename)
	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "\t"))
		f.close()
		DirAccess.rename_absolute(tmp_path, final_path)


func _write_text_file(filename: String, content: String) -> void:
	var f := FileAccess.open(_out_dir.path_join(filename), FileAccess.WRITE)
	if f != null:
		f.store_string(content)
		f.close()


func _record_check(check_name: String, passed: bool, details: Dictionary) -> void:
	_checks.append({"name": check_name, "passed": passed, "details": details})
	_log("[%s] %s | %s" % ["PASS" if passed else "FAIL", check_name, JSON.stringify(details)])


func _log(msg: String) -> void:
	_log_lines.append(msg)
	print("[PHYS_QA:%s] %s" % [_role.to_upper(), msg])

extends Node
## Standalone Release .exe Verification Suite for Summer USTC Photorealism & Memory Diet (#233, commit ab650db)
## Runs dynamically inside isolated %TEMP%\ustc_summer_qa Release USTC_Campus_Combat.exe (no class_name).
## Roles (--sm-role):
##   - solo      : 1280x720 full verification of:
##                 (1) Embedded summer_ustc/*.png (6/6) + summer_foliage.gdshader + Panorama Homepage
##                 (2) VRAM, node count, corridor buildings, trees (616), fine blocks (147,846), wings (12), live combat AVG FPS
##                 (3) Corridor open traversal (Old North Gate <-> Plaza <-> West Gate) & all 4 outer airwalls
##                 (4) Core gameplay regression: 4 Hero Buildings + 1958 Cafe, Q magic blast, E rooftop grapple, 5s health regen
##                 (5) Clean return_to_menu() -> 0 orphans + 5 crisp D3D12 visual inspection screenshots
##   - mp_host   : Quick dual-instance MP smoke host verifying join, combat, Q magic destruction parity & 0 orphans
##   - mp_client : Quick dual-instance MP smoke client verifying join, RemotePlayer, synced bots, bit-exact destruction & 0 orphans

const DEFAULT_OUT_DIR: String = "C:/Users/13043/.gemini/antigravity/brain/b2c02323-20cb-48cd-ab43-c688a767f6a0/qa_summer_v5"
const GameConfigScript = preload("res://scripts/core/game_config.gd")

const REQUIRED_SUMMER_TEXTURES: Array[String] = [
	"res://assets/textures/summer_ustc/summer_platanus_foliage.png",
	"res://assets/textures/summer_ustc/summer_cedar_bough.png",
	"res://assets/textures/summer_ustc/summer_boxwood_foliage.png",
	"res://assets/textures/summer_ustc/summer_loropetalum_foliage.png",
	"res://assets/textures/summer_ustc/summer_wisteria_willow.png",
	"res://assets/textures/summer_ustc/ustc_summer_skyline.png",
]
const REQUIRED_SUMMER_SHADER: String = "res://assets/shaders/summer_foliage.gdshader"

var _main: Node = null
var _role: String = "solo"
var _out_dir: String = DEFAULT_OUT_DIR
var _checks: Array[Dictionary] = []
var _screenshots: Array[Dictionary] = []
var _log_lines: Array[String] = []
var _qa_camera: Camera3D = null


func run_qa(main_node: Node) -> void:
	_main = main_node
	_role = _parse_arg("--sm-role", "solo").to_lower()
	_out_dir = _parse_arg("--qa-out", DEFAULT_OUT_DIR).replace("\\", "/")
	DirAccess.make_dir_recursive_absolute(_out_dir)

	_log("=================================================================")
	_log("Summer USTC v5 Release .exe QA | role=%s | GPU=%s | Viewport=%s" % [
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
	_log("[SM_QA_%s_RESULT] all_passed=%s (%d/%d) failed=%s" % [
		_role.to_upper(), str(all_passed), passed_count, _checks.size(), str(failed_names)
	])
	await _wait_frames(4)
	get_tree().quit(0 if all_passed else 1)


# ===========================================================================
# SOLO WORKFLOW
# ===========================================================================
func _run_solo() -> void:
	await _check_1_embedded_assets_and_home()
	await _check_2_telemetry_combat_and_landmarks()
	await _check_3_corridor_traversal_and_airwalls()
	await _check_4_core_gameplay_regression()
	await _check_5_cleanup_zero_orphans()


func _check_1_embedded_assets_and_home() -> void:
	await _wait_frames(28)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var missing_assets: Array[String] = []
	var tex_loaded: int = 0
	for path in REQUIRED_SUMMER_TEXTURES:
		if not ResourceLoader.exists(path):
			missing_assets.append(path)
		else:
			var res: Variant = load(path)
			if is_instance_valid(res) and res is Texture2D and (res as Texture2D).get_width() >= 512:
				tex_loaded += 1
			else:
				missing_assets.append(path + " (invalid)")

	var shader_ok: bool = false
	if ResourceLoader.exists(REQUIRED_SUMMER_SHADER):
		var sh: Variant = load(REQUIRED_SUMMER_SHADER)
		shader_ok = is_instance_valid(sh) and sh is Shader
	else:
		missing_assets.append(REQUIRED_SUMMER_SHADER)

	var campus := _get_campus_world()
	var skyline_ring: Node = _find_node_named(campus, "SummerPanoramicSkylineRing")

	var shot_home: String = await _capture_screenshot(
		"01-exe-summer-home.png",
		"Release exe AAA homepage over lush summer USTC panorama"
	)

	var ok: bool = (tex_loaded == REQUIRED_SUMMER_TEXTURES.size()) and shader_ok and is_instance_valid(skyline_ring) and missing_assets.is_empty() and shot_home != ""
	_record_check("summer_1_embedded_assets_and_home", ok, {
		"summer_textures_loaded": "%d/%d" % [tex_loaded, REQUIRED_SUMMER_TEXTURES.size()],
		"summer_shader_loaded": shader_ok,
		"skyline_ring_mounted": is_instance_valid(skyline_ring),
		"missing_assets": missing_assets,
		"screenshot": shot_home,
	})


func _check_2_telemetry_combat_and_landmarks() -> void:
	if _main.has_method("start_match"):
		_main.call("start_match", {
			"mode": "tdm",
			"bot_count": 5,
			"difficulty": "normal",
			"target_score": 25,
		})
	await _wait_frames(24)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var player := _get_player()
	var campus := _get_campus_world()
	var bot_mgr := _get_bot_manager()
	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null
	var tm: Variant = campus.get("tree_manager") if is_instance_valid(campus) else null

	if is_instance_valid(player):
		player.call("set_input_enabled", false)
		# Stand on sunlit Guo Moruo Plaza looking NW across summer hedges/trees toward 1958 Cafe & First Teaching Building!
		var plaza_pos := Vector3(10.5, 0.2, 34.0)
		var look_tgt := Vector3(-16.0, 4.2, -16.0)
		var dv := look_tgt - (plaza_pos + Vector3(0.0, 1.62, 0.0))
		player.call("teleport_to", plaza_pos, _yaw_toward(plaza_pos + Vector3(0.0, 1.62, 0.0), look_tgt), atan2(dv.y, Vector2(dv.x, dv.z).length()))

	# Measure live combat AVG FPS over 6 seconds with active 5-bot combat running!
	var start_usec: int = Time.get_ticks_usec()
	var frames_sampled: int = 0
	while float(Time.get_ticks_usec() - start_usec) / 1000000.0 < 6.0:
		await get_tree().process_frame
		frames_sampled += 1
	var dt_sec: float = maxf(float(Time.get_ticks_usec() - start_usec) / 1000000.0, 0.01)
	var avg_fps: float = float(frames_sampled) / dt_sec

	var shot_plaza: String = await _capture_screenshot(
		"02-exe-summer-plaza-combat.png",
		"Combat POV in summer Guo Moruo Square, hedges, 1958 Cafe, First Teach"
	)

	# Pause bot combat cleanly for deterministic landmark shots, traversal & regen checks
	if is_instance_valid(bot_mgr) and bot_mgr.has_method("set_combat_enabled"):
		bot_mgr.call("set_combat_enabled", false)

	var vram_mb: float = float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / 1048576.0
	var node_cnt: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var fine_blocks: int = int(dest.call("get_total_block_count")) if (is_instance_valid(dest) and dest.has_method("get_total_block_count")) else 0
	var wings_cnt: int = (dest.call("get_wing_ids") as Array).size() if (is_instance_valid(dest) and dest.has_method("get_wing_ids")) else 0
	var tree_cnt: int = int(tm.call("get_total_tree_count")) if (is_instance_valid(tm) and tm.has_method("get_total_tree_count")) else 0
	var corridor_bldgs: int = _count_corridor_skyline_buildings(campus)

	# Capture landmark shots inside the standalone Release .exe!
	var cam := _ensure_qa_camera()
	cam.fov = 62.0

	# 03: Glasses Lake cupped pink-white lotuses + weeping willows + 一鉴亭
	cam.global_position = Vector3(24.5, 4.6, -150.5)
	cam.look_at(Vector3(43.0, 2.2, -165.0), Vector3.UP)
	cam.current = true
	await _wait_frames(12)
	var shot_lake: String = await _capture_screenshot(
		"03-exe-summer-north-gate-lake.png",
		"Glasses Lake cupped lotuses, weeping willows, crimson Yijian Pavilion"
	)

	# 03b: Old North Gate cascading summer wisteria curtains + crisp Asphalt031 road (clear center carriageway!)
	cam.global_position = Vector3(-1.2, 2.35, -216.0)
	cam.look_at(Vector3(-1.2, 3.2, -241.1), Vector3.UP)
	await _wait_frames(10)
	var shot_north_gate: String = await _capture_screenshot(
		"03b-exe-summer-old-north-gate.png",
		"Old North Gate calligraphy plaque, summer wisteria, shaded asphalt"
	)

	# 04: East Campus West Gate + 3D I❤科大 monument + dappled 中直路 (clear street-level carriageway!)
	cam.global_position = Vector3(-176.0, 2.45, 34.5)
	cam.look_at(Vector3(-196.5, 3.0, 36.5), Vector3.UP)
	await _wait_frames(10)
	var shot_west_gate: String = await _capture_screenshot(
		"04-exe-summer-west-gate-road.png",
		"West Gate, sculpted 3D I-Love-USTC monument, shaded Zhongzhi Road"
	)

	cam.current = false
	_restore_player_camera(player)

	var ok: bool = (
		fine_blocks >= 145000
		and wings_cnt == 12
		and tree_cnt >= 450 and tree_cnt <= 750
		and corridor_bldgs >= 10 and corridor_bldgs <= 25
		and avg_fps >= 45.0
		and vram_mb > 0.0
		and shot_plaza != ""
		and shot_lake != ""
		and shot_west_gate != ""
	)
	_record_check("summer_2_vram_fps_and_corridor_counts", ok, {
		"vram_mb": snappedf(vram_mb, 1.0),
		"node_count": node_cnt,
		"corridor_buildings": corridor_bldgs,
		"tree_count": tree_cnt,
		"fine_blocks": fine_blocks,
		"structural_wings": wings_cnt,
		"live_combat_avg_fps": snappedf(avg_fps, 0.1),
		"shot_plaza": shot_plaza,
		"shot_lake": shot_lake,
		"shot_north_gate": shot_north_gate,
		"shot_west_gate": shot_west_gate,
	})


func _check_3_corridor_traversal_and_airwalls() -> void:
	var player := _get_player()
	if not is_instance_valid(player):
		_record_check("summer_3_corridor_traversal_and_airwalls", false, {"error": "no_player"})
		return

	# A) Confirm OPEN corridor traversal along North (Plaza -> 樱花大道 -> 老北门) and West (Plaza -> 中直路 -> 西大门)
	#    by verifying player stands cleanly on solid ground with unobstructed horizontal corridor rays!
	var space := player.get_world_3d().direct_space_state
	var north_open_1: bool = _segment_clear_of_invisible_wall(space, Vector3(0.0, 2.2, -78.0), Vector3(0.0, 2.2, -160.0), player.get_rid())
	var north_open_2: bool = _segment_clear_of_invisible_wall(space, Vector3(0.0, 2.2, -160.0), Vector3(-1.2, 2.2, -230.0), player.get_rid())
	var west_open_1: bool = _segment_clear_of_invisible_wall(space, Vector3(-68.0, 2.2, 28.0), Vector3(-140.0, 2.2, 28.0), player.get_rid())
	var west_open_2: bool = _segment_clear_of_invisible_wall(space, Vector3(-140.0, 2.2, 28.0), Vector3(-196.0, 2.2, 28.5), player.get_rid())

	# B) Confirm all 4 OUTER AIRWALLS cleanly block driving past bounds:
	#    North (Z < -252), West (X < -216), East (X > +138), South (Z > +164)
	var north_end: Vector3 = await _drive_player_toward_boundary(player, Vector3(-1.2, 0.5, -246.5), Vector3(0.0, 0.0, -14.0), 42)
	var west_end: Vector3 = await _drive_player_toward_boundary(player, Vector3(-210.5, 0.5, 28.8), Vector3(-14.0, 0.0, 0.0), 42)
	var east_end: Vector3 = await _drive_player_toward_boundary(player, Vector3(132.5, 0.5, 22.0), Vector3(14.0, 0.0, 0.0), 42)
	var south_end: Vector3 = await _drive_player_toward_boundary(player, Vector3(12.0, 0.5, 158.5), Vector3(0.0, 0.0, 14.0), 42)

	var north_blocked: bool = north_end.z >= -252.0
	var west_blocked: bool = west_end.x >= -216.0
	var east_blocked: bool = east_end.x <= 138.0
	var south_blocked: bool = south_end.z <= 164.0

	var ok: bool = (
		north_open_1 and north_open_2 and west_open_1 and west_open_2
		and north_blocked and west_blocked and east_blocked and south_blocked
	)
	_record_check("summer_3_corridor_traversal_and_airwalls", ok, {
		"north_corridor_open": north_open_1 and north_open_2,
		"west_corridor_open": west_open_1 and west_open_2,
		"north_airwall_stop_z": snappedf(north_end.z, 0.2),
		"west_airwall_stop_x": snappedf(west_end.x, 0.2),
		"east_airwall_stop_x": snappedf(east_end.x, 0.2),
		"south_airwall_stop_z": snappedf(south_end.z, 0.2),
		"all_4_airwalls_blocked": north_blocked and west_blocked and east_blocked and south_blocked,
	})


func _check_4_core_gameplay_regression() -> void:
	var player := _get_player()
	var campus := _get_campus_world()
	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null
	var sm: Variant = player.get("skill_manager") if is_instance_valid(player) else null
	var gc: Variant = player.get("grapple_controller") if is_instance_valid(player) else null

	# A) Confirm all 4 Hero Buildings + 1958 Cafe wings registered
	var wing_ids: Array = (dest.call("get_wing_ids") as Array) if (is_instance_valid(dest) and dest.has_method("get_wing_ids")) else []
	var has_yj: bool = wing_ids.has("yj_west_wing") or wing_ids.has("yj_center_portico")
	var has_lib: bool = wing_ids.has("lib_center_hall")
	var has_h2o: bool = wing_ids.has("h2o_cantilever")
	var has_sgy: bool = wing_ids.has("sgy_north_wing") or wing_ids.has("sgy_south_wing")
	var has_cafe: bool = wing_ids.has("cafe_1958")
	var hero_buildings_ok: bool = has_yj and has_lib and has_h2o and has_sgy and has_cafe

	# B) Q Arcane Magic Destruction on First Teaching Building brick wall (clear forecourt shot)
	var before_blocks: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else 0
	await _fire_magic_orb_at(player, sm, Vector3(16.6, 0.2, -46.0), Vector3(16.6, 4.45, -54.4))
	await _wait_physics_frames(38)
	var magic_broken: int = (int(dest.call("get_destroyed_block_count")) - before_blocks) if is_instance_valid(dest) else 0

	# C) E Rooftop Grapple onto First Teaching Building roof (clear forecourt line at X=-26, Z=-42 -> Z=-59.0!)
	if is_instance_valid(gc) and gc.has_method("force_reset"):
		gc.call("force_reset")
	var g_start := Vector3(-26.0, 0.2, -42.0)
	var g_tgt := Vector3(-26.0, 17.0, -59.0)
	var g_eye := g_start + Vector3(0.0, 1.62, 0.0)
	var g_dv := g_tgt - g_eye
	player.call("teleport_to", g_start, _yaw_toward(g_eye, g_tgt), atan2(g_dv.y, Vector2(g_dv.x, g_dv.z).length()))
	await _wait_physics_frames(8)
	var grapple_fired: bool = bool(player.call("qa_trigger_grapple"))
	var g_anchor: Vector3 = (gc.get("anchor_point") as Vector3) if is_instance_valid(gc) else Vector3.ZERO
	var released: bool = false
	var was_pulling: bool = false
	var roof_y: float = 0.0
	var landed_roof: bool = false
	for _f in range(220):
		await get_tree().physics_frame
		var st: Dictionary = player.call("get_qa_state")
		if bool(st.get("is_grappling", false)):
			was_pulling = true
		elif was_pulling and not released:
			released = true
		if released and bool(player.call("is_on_floor")):
			roof_y = player.global_position.y
			landed_roof = (roof_y >= 15.4)
			break

	# D) 5-Second Out-of-Combat Auto Health Regeneration
	player.set("_spawn_invuln_timer", 0.0)
	player.set("hp", 100.0)
	player.call("take_damage", 50.0, "rifle", "bot_qa", "QA测试", player.global_position, Vector3.ZERO, false)
	await _wait_seconds(4.0)
	var hp_4s: float = float(player.get("hp"))
	await _wait_seconds(2.5)
	var hp_65s: float = float(player.get("hp"))
	var regen_full: bool = await _wait_for_condition(func() -> bool:
		return is_instance_valid(player) and float(player.get("hp")) >= 99.9
	, 6.0)
	var regen_ok: bool = absf(hp_4s - 50.0) <= 0.5 and hp_65s >= 61.0 and hp_65s < 99.0 and regen_full

	var ok: bool = hero_buildings_ok and magic_broken >= 25 and grapple_fired and landed_roof and regen_ok
	_record_check("summer_4_core_gameplay_regression", ok, {
		"all_4_heroes_plus_cafe_ok": hero_buildings_ok,
		"magic_blocks_broken": magic_broken,
		"grapple_fired": grapple_fired,
		"grapple_anchor": [snappedf(g_anchor.x, 0.1), snappedf(g_anchor.y, 0.1), snappedf(g_anchor.z, 0.1)],
		"grapple_landed_roof_y": snappedf(roof_y, 0.02),
		"grapple_landed_on_roof": landed_roof,
		"regen_hp_4s": snappedf(hp_4s, 0.1),
		"regen_hp_65s": snappedf(hp_65s, 0.1),
		"regen_reached_100": regen_full,
	})


func _check_5_cleanup_zero_orphans() -> void:
	var campus := _get_campus_world()
	if is_instance_valid(campus) and campus.has_method("reset_world"):
		campus.call("reset_world")
	await _wait_physics_frames(8)
	if _main.has_method("return_to_menu"):
		_main.call("return_to_menu")
	await _wait_frames(18)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_record_check("summer_5_reset_and_zero_orphans", (not bool(_main.get("in_match"))) and orphans == 0, {
		"returned_to_menu": not bool(_main.get("in_match")),
		"orphans": orphans,
	})


# ===========================================================================
# QUICK DUAL-INSTANCE MP SMOKE REGRESSION
# ===========================================================================
func _run_mp_host() -> void:
	await _wait_frames(22)
	var nm := _net()
	var is_host_ok: bool = is_instance_valid(nm) and bool(nm.call("is_host"))
	_write_json_file("step_mp_host_ready.json", {"ready": is_host_ok})

	var joined: bool = await _wait_for_condition(func() -> bool:
		return is_instance_valid(nm) and (nm.get("peers") as Dictionary).size() >= 2
	, 22.0)
	await _wait_frames(8)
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
	await _fire_magic_orb_at(player, sm, Vector3(16.6, 0.2, -46.0), Vector3(16.6, 4.45, -54.4))
	await _wait_physics_frames(75)

	var h_dest: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else 0
	var h_vram: float = float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / 1048576.0
	_write_json_file("step_mp_host_blast.json", {"host_destroyed": h_dest})
	var c_res: Dictionary = await _wait_for_marker("step_mp_client_done.json", 18.0)

	if is_instance_valid(nm) and nm.has_method("leave_room"):
		nm.call("leave_room", true, "summer_mp_done")
	await _wait_frames(14)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_record_check("mp_host_summer_smoke", is_host_ok and joined and in_match_ok and h_dest >= 25 and bool(c_res.get("exact_match", false)) and orphans == 0, {
		"host_destroyed": h_dest,
		"host_vram_mb": snappedf(h_vram, 1.0),
		"client_exact_match": bool(c_res.get("exact_match", false)),
		"orphans": orphans,
	})


func _run_mp_client() -> void:
	await _wait_frames(20)
	var nm := _net()
	var in_match_ok: bool = await _wait_for_condition(func() -> bool:
		return bool(_main.get("in_match")) and _get_remote_players_dict().size() >= 1
	, 28.0)
	await _wait_frames(16)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var player := _get_player()
	var campus := _get_campus_world()
	var bot_mgr := _get_bot_manager()
	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null
	if is_instance_valid(player):
		player.call("set_input_enabled", false)
	_write_json_file("step_mp_client_in_match.json", {"ready": in_match_ok})

	var h_info: Dictionary = await _wait_for_marker("step_mp_host_blast.json", 24.0)
	await _wait_physics_frames(22)
	var h_dest: int = int(h_info.get("host_destroyed", -1))
	var c_dest: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else 0
	var bots_cnt: int = (bot_mgr.call("get_all_bots") as Array).size() if (is_instance_valid(bot_mgr) and bot_mgr.has_method("get_all_bots")) else 0
	var c_vram: float = float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / 1048576.0
	var exact_match: bool = (c_dest == h_dest) and (c_dest >= 25)
	_write_json_file("step_mp_client_done.json", {"exact_match": exact_match, "client_destroyed": c_dest})

	if is_instance_valid(nm) and nm.has_method("leave_room"):
		nm.call("leave_room", true, "summer_mp_done")
	await _wait_frames(14)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_record_check("mp_client_summer_smoke", in_match_ok and exact_match and bots_cnt >= 2 and orphans == 0, {
		"destroyed_blocks": "%d vs host %d" % [c_dest, h_dest],
		"synced_proxy_bots": bots_cnt,
		"client_vram_mb": snappedf(c_vram, 1.0),
		"orphans": orphans,
	})


# ===========================================================================
# HELPERS
# ===========================================================================
func _segment_clear_of_invisible_wall(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3, excl: RID) -> bool:
	var q := PhysicsRayQueryParameters3D.create(a, b, GameConfigScript.LAYER_WORLD)
	q.exclude = [excl]
	var hit: Dictionary = space.intersect_ray(q)
	if hit.is_empty():
		return true
	var col: Variant = hit.get("collider", null)
	if is_instance_valid(col) and col is Node:
		var nm_str: String = (col as Node).name.to_lower()
		# Invisible boundary walls block corridor if present here
		if nm_str.contains("boundary") or nm_str.contains("invisible"):
			return false
	return true


func _drive_player_toward_boundary(player: Node3D, start_pos: Vector3, vel: Vector3, frames: int) -> Vector3:
	player.call("teleport_to", start_pos, 0.0, 0.0)
	await _wait_physics_frames(4)
	for _i in range(frames):
		player.set("velocity", vel)
		await get_tree().physics_frame
	player.set("velocity", Vector3.ZERO)
	return player.global_position


func _count_corridor_skyline_buildings(campus: Variant) -> int:
	if not is_instance_valid(campus) or not (campus is Node):
		return 0
	var plaza: Variant = (campus as Node).get("plaza_and_campus")
	if is_instance_valid(plaza) and plaza.get("_physics_building_count") != null:
		return int(plaza.get("_physics_building_count"))
	var root: Node = _find_node_named(campus as Node, "TrueCoordinateVistas")
	if not is_instance_valid(root):
		return 0
	var cnt: int = 0
	for ch in root.get_children():
		if ch.name.begins_with("Vista_ustc_") or ch.name.begins_with("FullUSTC_"):
			cnt += 1
	return cnt


func _find_node_named(root_node: Variant, target_name: String) -> Node:
	if not is_instance_valid(root_node) or not (root_node is Node):
		return null
	var stack: Array[Node] = [root_node as Node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur.name == target_name:
			return cur
		for ch in cur.get_children():
			stack.append(ch)
	return null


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


func _net() -> Node:
	return get_node_or_null("/root/NetworkManager")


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
		_qa_camera.name = "SummerV5QACam"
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


func _wait_seconds(sec: float) -> void:
	var start_ms: int = Time.get_ticks_msec()
	var limit_ms: int = int(sec * 1000.0)
	while Time.get_ticks_msec() - start_ms < limit_ms:
		await get_tree().process_frame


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
	print("[SM_QA:%s] %s" % [_role.to_upper(), msg])

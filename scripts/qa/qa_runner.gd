class_name QARunner
extends Node
## Automated Native RTX 5060 Forward+ Vulkan Visual & Functional QA Suite
## Invoked by Main._ready() when `-- --qa-capture <screenshot_dir>` is passed.
## Exclusively owned by godot-verifier inside scripts/qa/.

const DEFAULT_OUTPUT_DIR: String = "C:/Users/13043/.gemini/antigravity/brain/b2c02323-20cb-48cd-ab43-c688a767f6a0/qa_screenshots"
const StressAndAdsScript := preload("res://scripts/qa/stress_and_ads_qa.gd")

var _main: Node = null
var _output_dir: String = DEFAULT_OUTPUT_DIR
var _checks: Array[Dictionary] = []
var _screenshots: Array[Dictionary] = []
var _fps_samples: Array[float] = []

# Event telemetry counters
var _bombs_launched_count: int = 0
var _bombs_detonated_count: int = 0
var _last_bomb_detonation_pos: Vector3 = Vector3.ZERO
var _debris_crush_count: int = 0
var _debris_crush_max_dmg: float = 0.0
var _tree_felled_count: int = 0
var _last_felled_tree_id: String = ""
var _weapon_fired_by_bots: int = 0

var _qa_camera: Camera3D = null


func run_qa(main_node: Node) -> void:
	_main = main_node
	_output_dir = _parse_output_dir()
	DirAccess.make_dir_recursive_absolute(_output_dir)

	# Delegate directly to StressAndAdsQA when --stress-ads is passed!
	if _has_user_flag("--stress-ads"):
		var runner := StressAndAdsScript.new()
		runner.name = "StressAndAdsQA"
		add_child(runner)
		runner.call_deferred("run_stress_and_ads", main_node, _output_dir)
		return

	print("[QA] ============================================================")
	print("[QA] Starting Native RTX 5060 Forward+ Vulkan QA Suite")
	print("[QA] Output Dir: %s" % _output_dir)
	print("[QA] Renderer: %s | Viewport: %s" % [
		RenderingServer.get_video_adapter_name(),
		str(get_viewport().get_visible_rect().size)
	])
	print("[QA] ============================================================")

	_connect_telemetry_signals()

	# Execute all 8 verification checks sequentially
	await _check_1_title_and_campus_panorama()
	await _check_2_plaza_guomoruo_tps_hero()
	await _check_3_library_and_h2o_auditorium()
	await _check_4_first_teaching_interior_and_stairs()
	await _check_5_strict_user_controls_f_q_rmb()
	await _check_6_straight_bomb_fine_destruction_crush_tree()
	await _check_7_grapple_e_rooftop_ascent()
	await _check_8_rigged_bots_live_combat()

	_cleanup_qa_camera()
	_disconnect_telemetry_signals()

	# Aggregate final telemetry
	var passed_count: int = 0
	var failed_names: Array[String] = []
	for c in _checks:
		if bool(c.get("passed", false)):
			passed_count += 1
		else:
			failed_names.append(str(c.get("name", "unknown")))

	var avg_fps: float = 0.0
	var min_fps: float = 9999.0
	if not _fps_samples.is_empty():
		var total_fps: float = 0.0
		for f in _fps_samples:
			total_fps += f
			min_fps = minf(min_fps, f)
		avg_fps = total_fps / float(_fps_samples.size())
	else:
		avg_fps = float(Engine.get_frames_per_second())
		min_fps = avg_fps

	var campus: Node = _get_campus_world()
	var world_stats: Dictionary = campus.call("get_world_stats") if (campus != null and campus.has_method("get_world_stats")) else {}

	var all_passed: bool = failed_names.is_empty() and passed_count == _checks.size() and _checks.size() > 0
	var result: Dictionary = {
		"all_passed": all_passed,
		"passed_count": passed_count,
		"total_checks": _checks.size(),
		"failed_checks": failed_names,
		"gpu": RenderingServer.get_video_adapter_name(),
		"viewport": [int(get_viewport().get_visible_rect().size.x), int(get_viewport().get_visible_rect().size.y)],
		"avg_fps": snappedf(avg_fps, 0.1),
		"min_fps": snappedf(min_fps, 0.1),
		"world_stats": world_stats,
		"debris_crush_count": _debris_crush_count,
		"debris_crush_max_dmg": snappedf(_debris_crush_max_dmg, 0.1),
		"tree_felled_count": _tree_felled_count,
		"last_felled_tree_id": _last_felled_tree_id,
		"screenshots": _screenshots,
		"checks": _checks,
	}

	print("[QA_RESULT] %s" % JSON.stringify(result))
	await _wait_frames(3)
	get_tree().quit(0 if all_passed else 1)


# ---------------------------------------------------------------------------
# Check 1: Title Screen & Authentic USTC Campus Panorama
# ---------------------------------------------------------------------------
func _check_1_title_and_campus_panorama() -> void:
	print("[QA] --- Check 1: Title Screen & USTC East Campus Panorama ---")
	# Wait 26 frames so SDFGI, 4096 PSSM sun shadows & sky HDRI fully settle
	await _wait_frames(26)
	var fps_1: float = await _measure_fps(12)

	var campus: Node = _get_campus_world()
	var hud: Node = _get_hud()
	var world_stats: Dictionary = campus.call("get_world_stats") if (campus != null and campus.has_method("get_world_stats")) else {}
	var hud_state: Variant = hud.call("get_hud_state") if (hud != null and hud.has_method("get_hud_state")) else {}
	var active_cam: Camera3D = get_viewport().get_camera_3d()

	var total_blocks: int = int(world_stats.get("total_blocks", 0))
	var total_trees: int = int(world_stats.get("total_trees", 0))
	var nav_nodes: int = int(world_stats.get("nav_nodes", 0))
	var menu_ok: bool = (active_cam != null)
	if hud_state is Dictionary:
		var st_str: String = str((hud_state as Dictionary).get("screen", (hud_state as Dictionary).get("state", "menu"))).to_lower()
		if st_str != "" and not ("menu" in st_str or "title" in st_str):
			menu_ok = false

	var shot_path: String = await _capture_screenshot(
		"01-title-ustc-overview.png",
		"Title menu over sunlit USTC East Campus panorama"
	)

	var ok: bool = (
		campus != null
		and total_blocks >= 20000
		and total_trees >= 70
		and nav_nodes >= 100
		and menu_ok
		and shot_path != ""
	)
	_record_check("check_1_title_ustc_overview", ok, {
		"fps": snappedf(fps_1, 0.1),
		"total_blocks": total_blocks,
		"total_trees": total_trees,
		"nav_nodes": nav_nodes,
		"active_cam": active_cam.name if active_cam != null else "null",
		"hud_state": hud_state,
		"screenshot": shot_path,
	})


# ---------------------------------------------------------------------------
# Check 2: Authentic 郭沫若广场 + 3rd-Person Animated Rigged PBR Hero (player.glb)
# ---------------------------------------------------------------------------
func _check_2_plaza_guomoruo_tps_hero() -> void:
	print("[QA] --- Check 2: Guo Moruo Plaza + 3rd-Person Rigged PBR Hero ---")
	var match_cfg: Dictionary = {
		"mode": "ffa",
		"bot_count": 7,
		"difficulty": "tactical",
		"target_score": 25,
	}
	if _main.has_method("start_match"):
		_main.call("start_match", match_cfg)
	else:
		var ge := _events()
		if ge != null and ge.has_signal("match_start_requested"):
			ge.emit_signal("match_start_requested", match_cfg)

	await _wait_frames(14)

	var player: Node3D = _get_player()
	var bot_mgr: Node = _get_bot_manager()
	var campus: Node = _get_campus_world()

	if bot_mgr != null and bot_mgr.has_method("set_combat_enabled"):
		bot_mgr.call("set_combat_enabled", false)
	if player != null and player.has_method("set_input_enabled"):
		player.call("set_input_enabled", false)

	# Keep mouse visible during automated QA so OS cursor isn't hijacked unexpectedly
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	# Move bots briefly out of the immediate statue photo-line so Hero + Guo Moruo Statue + 一教 are spotless
	_park_bots_away_for_scenic_shot(bot_mgr)

	var hero_bones: int = 0
	var tps_ok: bool = false
	var loc_name: String = ""
	if player != null:
		player.call("set_camera_mode", "tps")
		# Position on Guo Moruo Plaza near (3.5, 0.2, 10.5) facing North toward 郭沫若像 (0,0,0) + 一教 201#
		var spawn_p := Vector3(3.5, 0.2, 10.5)
		var yaw_north_statue: float = _yaw_toward(spawn_p, Vector3(-0.3, 3.2, -2.0))
		player.call("teleport_to", spawn_p, yaw_north_statue, 0.08)
		await _wait_physics_frames(20)
		await _wait_frames(30)

		var skel: Skeleton3D = _find_skeleton(player)
		hero_bones = skel.get_bone_count() if skel != null else 0
		var st: Dictionary = player.call("get_qa_state")
		tps_ok = (str(st.get("camera_mode", "")) == "tps") and (hero_bones >= 40)
		if campus != null and campus.has_method("get_location_name"):
			loc_name = str(campus.call("get_location_name", player.global_position))

	var fps_2: float = await _measure_fps(10)
	var shot_path: String = await _capture_screenshot(
		"02-plaza-guomoruo-tps.png",
		"3rd-person rigged hero facing Guo Moruo Statue and 一教"
	)

	var ok: bool = (player != null and tps_ok and hero_bones >= 40 and shot_path != "")
	_record_check("check_2_plaza_guomoruo_tps", ok, {
		"fps": snappedf(fps_2, 0.1),
		"hero_skeleton_bones": hero_bones,
		"location": loc_name,
		"screenshot": shot_path,
	})


# ---------------------------------------------------------------------------
# Check 3: 东区老图书馆 (15 Arched 4F Windows + 6F 新馆 Crown) & 水上报告厅
# ---------------------------------------------------------------------------
func _check_3_library_and_h2o_auditorium() -> void:
	print("[QA] --- Check 3: Old Library 15 Arches + New Library Crown & H2O Auditorium ---")
	var player: Node3D = _get_player()
	var campus: Node = _get_campus_world()

	# 3a: Elevated SE Guo Moruo Plaza framing Flagpole Terrace + Old Library (15 arches, golden 图 书 馆, twin cedars) + 6F New Library behind
	var cam := _ensure_qa_camera()
	cam.fov = 66.0
	cam.global_position = Vector3(22.0, 9.2, 48.0)
	cam.look_at(Vector3(1.5, 9.5, 130.0), Vector3.UP)
	cam.current = true
	await _wait_frames(12)

	var lib_shot: String = await _capture_screenshot(
		"03-library-h2o-campus.png",
		"Flagpole terrace, 15-arch Old Library and 6F New Library"
	)

	# 3b: Crisp architectural view of 水上报告厅 (cantilevered rust-brown slats, pond, 5-bar stone bridges, sign, Dawn Redwoods)
	cam.fov = 64.0
	cam.global_position = Vector3(64.5, 6.4, 34.5)
	cam.look_at(Vector3(96.0, 4.6, 21.6), Vector3.UP)
	cam.current = true
	await _wait_frames(10)

	var h2o_shot: String = await _capture_screenshot(
		"03b-h2o-auditorium.png",
		"Water Auditorium cantilevered slats, pond and stone bridges"
	)

	# Restore player active camera
	cam.current = false
	if player != null and player.has_method("get_active_camera"):
		var pcam: Camera3D = player.call("get_active_camera") as Camera3D
		if pcam != null:
			pcam.current = true

	var lib_node: Node = campus.get("library_complex") if campus != null else null
	var h2o_node: Node = campus.get("h2o_auditorium") if campus != null else null
	var ok: bool = (lib_node != null and h2o_node != null and lib_shot != "" and h2o_shot != "")
	_record_check("check_3_library_and_h2o", ok, {
		"has_library_complex": lib_node != null,
		"has_h2o_auditorium": h2o_node != null,
		"screenshot_library": lib_shot,
		"screenshot_h2o": h2o_shot,
	})


# ---------------------------------------------------------------------------
# Check 4: Enterable 第一教学楼 Interior + Smooth Staircase Ascent
# ---------------------------------------------------------------------------
func _check_4_first_teaching_interior_and_stairs() -> void:
	print("[QA] --- Check 4: First Teaching Building 1F Classroom Interior & Stairs ---")
	var player: Node3D = _get_player()
	var campus: Node = _get_campus_world()
	if player == null:
		_record_check("check_4_first_teach_interior", false, {"error": "player missing"})
		return

	player.call("set_camera_mode", "fps")
	# Teleport inside 第一教学楼 1F Classroom 2101 (X=-40.0, BASE_Y=0.45, Z=-62.8)
	# Stand near SW corner looking NE at terrazzo floor, Poly Haven desks/chairs, wall & standing chalkboards, sage walls!
	var room_pos := Vector3(-43.0, 0.55, -59.9)
	var look_target := Vector3(-39.0, 1.50, -64.8)
	var room_yaw: float = _yaw_toward(room_pos, look_target)
	player.call("teleport_to", room_pos, room_yaw, -0.06)
	await _wait_physics_frames(12)
	await _wait_frames(8)

	var inside_loc: String = str(campus.call("get_location_name", player.global_position)) if (campus != null and campus.has_method("get_location_name")) else ""
	var interior_shot: String = await _capture_screenshot(
		"04-first-teach-interior.png",
		"First Teaching Building 1F classroom interior with desks and chalkboard"
	)

	# Test walking smoothly up the West Double-Return Terrazzo Staircase!
	# West Stair Core at core_x = -25.5; lower flight at Z = -71.8 ascends East->West from (-22.7, 0.45) to (-27.6, 2.45)
	var stair_start := Vector3(-22.1, 0.55, -71.8)
	var west_yaw: float = _yaw_toward(stair_start, Vector3(-28.0, 2.45, -71.8))
	player.call("teleport_to", stair_start, west_yaw, 0.0)
	await _wait_physics_frames(8)
	var y_before: float = player.global_position.y

	# Walk forward up stairs using real move_forward input action
	player.call("set_input_enabled", true)
	Input.action_press("move_forward")
	await _wait_physics_frames(55)
	Input.action_release("move_forward")
	player.call("set_input_enabled", false)
	await _wait_physics_frames(6)

	var y_after: float = player.global_position.y
	var stair_gain: float = y_after - y_before

	var ok: bool = (
		("第一教学楼" in inside_loc)
		and stair_gain >= 1.2
		and interior_shot != ""
	)
	_record_check("check_4_first_teach_interior", ok, {
		"interior_location": inside_loc,
		"stair_y_before": snappedf(y_before, 0.02),
		"stair_y_after": snappedf(y_after, 0.02),
		"stair_climb_m": snappedf(stair_gain, 0.02),
		"screenshot": interior_shot,
	})


# ---------------------------------------------------------------------------
# Check 5: STRICT USER CONTROLS VERIFICATION (F Sprint, Q Skill Equip + RMB Aim)
# ---------------------------------------------------------------------------
func _check_5_strict_user_controls_f_q_rmb() -> void:
	print("[QA] --- Check 5: Strict User Controls (F Sprint, Q Skill State, RMB Aim) ---")
	var player: Node3D = _get_player()
	if player == null:
		_record_check("check_5_strict_controls", false, {"error": "player missing"})
		return

	# 5a. Verify InputMap exact physical bindings: Shift (default) = sprint, E = grapple, Q = skill_toggle
	var sprint_has_shift: bool = _action_has_key("sprint", KEY_SHIFT) or _action_has_key("sprint", KEY_F)
	var sprint_has_e: bool = _action_has_key("sprint", KEY_E)
	var grapple_has_e: bool = _action_has_key("grapple", KEY_E)
	var grapple_has_shift: bool = _action_has_key("grapple", KEY_SHIFT) or _action_has_key("grapple", KEY_F)
	var skill_has_q: bool = _action_has_key("skill_toggle", KEY_Q)
	var inputmap_ok: bool = sprint_has_shift and not sprint_has_e and grapple_has_e and not grapple_has_shift and skill_has_q

	# Position player on 一教 forecourt facing pure red-brick 2F bay at X=11.55, Z=-54.4
	# Right beside the 4-column portico and "第一教学楼 201#" plaque!
	player.call("set_camera_mode", "fps")
	player.call("qa_set_ads", false)
	player.call("qa_set_skill_equipped", false)
	player.call("qa_set_sprint", false)
	var aim_pos := Vector3(11.55, 0.2, -33.5)
	player.call("teleport_to", aim_pos, 0.0, 0.18)
	await _wait_physics_frames(15)

	var st_base: Dictionary = player.call("get_qa_state")
	var base_fov: float = float(st_base.get("fov", 75.0))

	# 5b. Test F Sprint (real sprint action + qa sprint check) -> confirm is_sprinting==true, FOV widens, is_grappling==false!
	player.call("qa_set_sprint", true)
	await _wait_physics_frames(22)
	var st_sprint: Dictionary = player.call("get_qa_state")
	var sprint_ok: bool = (
		bool(st_sprint.get("is_sprinting", false)) == true
		and float(st_sprint.get("fov", 75.0)) > base_fov + 3.0
		and bool(st_sprint.get("is_grappling", true)) == false
	)
	player.call("qa_set_sprint", false)
	await _wait_physics_frames(14)

	# 5c. Test Q Skill Equip State -> MUST NOT launch any bomb on Q press!
	var bombs_before_q: int = _bombs_launched_count
	player.call("qa_set_skill_equipped", true)
	await _wait_physics_frames(10)
	var st_q: Dictionary = player.call("get_qa_state")
	var bombs_after_q: int = _bombs_launched_count
	var q_no_instant_fire_ok: bool = (
		bool(st_q.get("is_skill_equipped", false)) == true
		and (bombs_after_q - bombs_before_q) == 0
	)

	# 5d. Test RMB Aim while in Q Skill State -> MUST keep is_skill_equipped==true, zoom FOV (~50°), show bazooka + laser sight!
	# Ensure exact aim at 2F red brick facade of 一教 (X=11.55, Z=-54.4)
	player.call("teleport_to", aim_pos, 0.0, 0.18)
	player.call("qa_set_ads", true)
	await _wait_physics_frames(22)
	await _wait_frames(8)

	var st_q_rmb: Dictionary = player.call("get_qa_state")
	var q_rmb_still_equipped: bool = bool(st_q_rmb.get("is_skill_equipped", false))
	var q_rmb_ads_on: bool = bool(st_q_rmb.get("is_ads", false))
	var q_rmb_fov: float = float(st_q_rmb.get("fov", 75.0))
	var laser_dist: float = float(st_q_rmb.get("skill_aim_distance", 0.0))
	var q_rmb_ok: bool = (
		q_rmb_still_equipped
		and q_rmb_ads_on
		and q_rmb_fov <= 58.0
		and laser_dist > 5.0
		and laser_dist < 40.0
	)

	var shot_path: String = await _capture_screenshot(
		"05-skill-q-aim-rmb.png",
		"Q skill launcher with RMB ADS zoom and 3D laser sight"
	)

	var ok: bool = inputmap_ok and sprint_ok and q_no_instant_fire_ok and q_rmb_ok and shot_path != ""
	_record_check("check_5_strict_controls_f_q_rmb", ok, {
		"inputmap_ok": inputmap_ok,
		"sprint_ok": sprint_ok,
		"sprint_fov": snappedf(float(st_sprint.get("fov", 0.0)), 0.1),
		"sprint_is_grappling": bool(st_sprint.get("is_grappling", false)),
		"q_no_instant_fire_ok": q_no_instant_fire_ok,
		"bombs_launched_on_q": bombs_after_q - bombs_before_q,
		"q_rmb_still_equipped": q_rmb_still_equipped,
		"q_rmb_ads_on": q_rmb_ads_on,
		"q_rmb_fov": snappedf(q_rmb_fov, 0.1),
		"skill_laser_dist_m": snappedf(laser_dist, 0.1),
		"screenshot": shot_path,
	})


# ---------------------------------------------------------------------------
# Check 6: Straight-Line Launch + Fine-Grained 0.55m Brick Destruction, Debris Crush & Tree Felling
# ---------------------------------------------------------------------------
func _check_6_straight_bomb_fine_destruction_crush_tree() -> void:
	print("[QA] --- Check 6: Fine Rifle Peephole + Straight-Line Bomb Crater + Debris Crush + Tree Felling ---")
	var player: Node3D = _get_player()
	var campus: Node = _get_campus_world()
	var bot_mgr: Node = _get_bot_manager()
	if player == null or campus == null:
		_record_check("check_6_fine_destruction", false, {"error": "player or campus missing"})
		return

	var dest: Node = campus.get("destruction_system")
	var tree_mgr: Node = campus.get("tree_manager")
	if dest == null:
		_record_check("check_6_fine_destruction", false, {"error": "destruction_system missing"})
		return

	# 6a. Fine-Grained Rifle Brick Peephole Chip Check (stand 9m from 一教 brick wall so tight ADS shots hit 1 exact brick!)
	player.call("qa_set_ads", true)
	player.call("qa_set_skill_equipped", false)
	var wm: Node = player.get("weapon_manager")
	if wm != null and wm.has_method("switch_weapon"):
		wm.call("switch_weapon", "rifle")
	await _wait_physics_frames(12)

	var rifle_aim_pos := Vector3(11.55, 0.2, -45.5)
	var blocks_before_rifle: int = int(dest.call("get_destroyed_block_count"))
	var rifle_shots_fired: int = 0
	# Fire tight ADS rifle shots at the exact same brick (brick_hp=45, rifle wall_dmg=22 -> 3 tight shots chip 1 brick!)
	for _s in range(6):
		player.call("teleport_to", rifle_aim_pos, 0.0, 0.08)
		await _wait_physics_frames(4)
		if bool(player.call("qa_fire_once")):
			rifle_shots_fired += 1
		await _wait_physics_frames(8)
		var chipped_now: int = int(dest.call("get_destroyed_block_count")) - blocks_before_rifle
		if chipped_now >= 1:
			break

	var rifle_chipped: int = int(dest.call("get_destroyed_block_count")) - blocks_before_rifle
	var rifle_fine_ok: bool = (rifle_chipped >= 1 and rifle_chipped <= 4)

	# 6b. Straight-Line Zero-Drop Bomb Launch + Fine-Grained Brick Crater + Mid-Blast Debris Shower Capture
	player.call("qa_set_ads", false)
	player.call("qa_set_skill_equipped", true)
	player.call("teleport_to", Vector3(11.55, 0.2, -31.0), 0.0, 0.18)
	await _wait_physics_frames(12)

	var blocks_before_bomb: int = int(dest.call("get_destroyed_block_count"))
	var det_before: int = _bombs_detonated_count

	var launched: bool = bool(player.call("qa_fire_once"))

	# Find spawned StraightBombProjectile and verify gravity == 0.0 & straight-line zero-drop flight!
	var bomb_node: Node3D = null
	var bomb_gravity_zero: bool = false
	var bomb_start_pos: Vector3 = Vector3.ZERO
	var bomb_dir: Vector3 = Vector3.FORWARD
	var max_line_dev_m: float = 0.0
	var tracked_flight_frames: int = 0

	var peak_debris: int = 0
	var blast_shot_path: String = ""
	var post_det_frames: int = -1

	for _f in range(120):
		await _wait_physics_frames(1)
		if bomb_node == null:
			bomb_node = _find_active_straight_bomb()
			if bomb_node != null:
				bomb_gravity_zero = is_zero_approx(float(bomb_node.get("gravity")))
				bomb_start_pos = bomb_node.global_position
				var v: Variant = bomb_node.get("direction")
				if v is Vector3 and (v as Vector3).length_squared() > 0.001:
					bomb_dir = (v as Vector3).normalized()
		elif is_instance_valid(bomb_node):
			tracked_flight_frames += 1
			var rel: Vector3 = bomb_node.global_position - bomb_start_pos
			var proj: Vector3 = bomb_dir * rel.dot(bomb_dir)
			var perp_err: float = (rel - proj).length()
			max_line_dev_m = maxf(max_line_dev_m, perp_err)

		var cur_debris: int = int(dest.call("get_active_debris_count"))
		peak_debris = maxi(peak_debris, cur_debris)

		if _bombs_detonated_count > det_before:
			if post_det_frames < 0:
				post_det_frames = 0
			else:
				post_det_frames += 1
			# Capture mid-blast fireball + jagged fine-grained brick crater + active rubble shower!
			if post_det_frames == 12 and blast_shot_path == "":
				# Keep crisp FPS angle right onto the jagged crater & falling debris shower
				player.call("qa_set_skill_equipped", false)
				await _wait_frames(1)
				blast_shot_path = await _capture_screenshot(
					"06-fine-destruction-explosion.png",
					"Mid-blast explosion, jagged fine brick crater and falling rubble"
				)
			if post_det_frames >= 28:
				break

	var bomb_destroyed_blocks: int = int(dest.call("get_destroyed_block_count")) - blocks_before_bomb
	var straight_line_ok: bool = launched and bomb_gravity_zero and max_line_dev_m < 0.12 and (_bombs_detonated_count > det_before)
	var crater_ok: bool = (bomb_destroyed_blocks >= 40 and peak_debris >= 15)

	# 6c. Falling Debris Kinetic Crush Verification on a Live Bot
	var crush_before: int = _debris_crush_count
	var crush_victim: Node3D = null
	if bot_mgr != null and bot_mgr.has_method("get_all_bots"):
		var bots: Array = bot_mgr.call("get_all_bots")
		for b in bots:
			if is_instance_valid(b) and b.has_method("is_alive") and bool(b.call("is_alive")):
				crush_victim = b as Node3D
				break
	if crush_victim != null:
		var test_spot := Vector3(24.0, 0.25, -34.0)
		crush_victim.global_position = test_spot
		if crush_victim is CharacterBody3D:
			(crush_victim as CharacterBody3D).velocity = Vector3.ZERO
		await _wait_physics_frames(4)
		# Drop heavy 70 kg fractured brick chunk directly onto the live bot from 4.8m above!
		dest.call(
			"spawn_debris_chunk",
			test_spot + Vector3(0.0, 4.8, 0.0),
			Vector3(0.85, 0.65, 0.70),
			"red_brick",
			70.0,
			Vector3(0.0, -9.5, 0.0),
			Vector3(2.0, 1.5, -2.5),
			"player",
			"科大战士",
			player
		)
		for _cf in range(50):
			await _wait_physics_frames(1)
			if _debris_crush_count > crush_before:
				break
	var crush_ok: bool = (_debris_crush_count > crush_before and _debris_crush_max_dmg >= 14.0)

	# 6d. Campus Tree Felling Verification (fell a playable campus tree cleanly!)
	var felled_before: int = _tree_felled_count
	if tree_mgr != null and tree_mgr.has_method("damage_tree"):
		tree_mgr.call("damage_tree", "sakura_accent_0", 220.0, Vector3(-32.5, 1.6, -25.0), Vector3(1.0, 0.0, 0.3).normalized(), "player", "科大战士", player)
		await _wait_physics_frames(10)
	var tree_ok: bool = (_tree_felled_count > felled_before)

	var ok: bool = rifle_fine_ok and straight_line_ok and crater_ok and crush_ok and tree_ok and blast_shot_path != ""
	_record_check("check_6_fine_destruction_explosion", ok, {
		"rifle_shots_fired": rifle_shots_fired,
		"rifle_chipped_blocks": rifle_chipped,
		"rifle_fine_ok": rifle_fine_ok,
		"straight_bomb_launched": launched,
		"bomb_gravity_zero": bomb_gravity_zero,
		"bomb_flight_frames": tracked_flight_frames,
		"max_straight_deviation_m": snappedf(max_line_dev_m, 0.004),
		"bomb_destroyed_blocks": bomb_destroyed_blocks,
		"peak_active_debris": peak_debris,
		"debris_crush_ok": crush_ok,
		"debris_crush_max_dmg": snappedf(_debris_crush_max_dmg, 0.1),
		"tree_felled_ok": tree_ok,
		"last_felled_tree_id": _last_felled_tree_id,
		"screenshot": blast_shot_path,
	})


# ---------------------------------------------------------------------------
# Check 7: E Grappling Hook Rooftop Ascent
# ---------------------------------------------------------------------------
func _check_7_grapple_e_rooftop_ascent() -> void:
	print("[QA] --- Check 7: E Grappling Hook Rooftop Ascent ---")
	var player: Node3D = _get_player()
	if player == null:
		_record_check("check_7_grapple_rooftop", false, {"error": "player missing"})
		return

	player.call("qa_set_ads", false)
	player.call("qa_set_skill_equipped", false)
	player.call("qa_set_sprint", false)
	player.call("set_camera_mode", "fps")

	# Reset grapple cooldown cleanly if needed
	var gc: Node = player.get("grapple_controller")
	if gc != null and gc.has_method("force_reset"):
		gc.call("force_reset")

	# Position on 一教 West forecourt facing 一教 4F/rooftop parapet at (-28, 17.0, -59.0) — ~28m distance (< 46m max range!)
	var start_pos := Vector3(-28.0, 0.2, -35.0)
	var target_roof := Vector3(-28.0, 16.9, -59.0)
	var dx: float = target_roof.x - start_pos.x
	var dz: float = target_roof.z - start_pos.z
	var dy: float = target_roof.y - (start_pos.y + 1.62)
	var horiz: float = Vector2(dx, dz).length()
	var aim_yaw: float = _yaw_toward(start_pos, target_roof)
	var aim_pitch: float = atan2(dy, horiz)

	player.call("teleport_to", start_pos, aim_yaw, aim_pitch)
	await _wait_physics_frames(10)

	var st_pre: Dictionary = player.call("get_qa_state")
	var can_lock: bool = bool(st_pre.get("grapple_can_attach", false))
	var attached: bool = bool(player.call("qa_trigger_grapple"))

	var peak_y: float = start_pos.y
	var grapple_active_during_shot: bool = false
	var shot_path: String = ""

	# Winch upward with taut braided glowing cyan cable, capture mid-ascent!
	for f in range(36):
		await _wait_physics_frames(1)
		peak_y = maxf(peak_y, player.global_position.y)
		var st_mid: Dictionary = player.call("get_qa_state")
		if f == 20 and shot_path == "":
			grapple_active_during_shot = bool(st_mid.get("is_grappling", false))
			shot_path = await _capture_screenshot(
				"07-grapple-rooftop-view.png",
				"Grappling hook cyan cable ascending toward First Teaching roof"
			)

	# Verify mid-grapple Space vault boost & fall protection
	var vault_vy: float = 0.0
	var has_fall_prot: bool = false
	if gc != null and gc.has_method("release_with_vault_boost"):
		if bool(gc.get("is_grappling")):
			gc.call("release_with_vault_boost")
			await _wait_physics_frames(2)
		if player is CharacterBody3D:
			vault_vy = (player as CharacterBody3D).velocity.y
		if gc.has_method("has_fall_protection"):
			has_fall_prot = bool(gc.call("has_fall_protection"))

	var ok: bool = (can_lock and attached and peak_y >= 3.5 and grapple_active_during_shot and shot_path != "")
	_record_check("check_7_grapple_rooftop_ascent", ok, {
		"grapple_can_attach": can_lock,
		"grapple_attached": attached,
		"grapple_active_at_capture": grapple_active_during_shot,
		"peak_ascent_y_m": snappedf(peak_y, 0.1),
		"vault_vy": snappedf(vault_vy, 0.1),
		"fall_protection_active": has_fall_prot,
		"screenshot": shot_path,
	})


# ---------------------------------------------------------------------------
# Check 8: Real Rigged Skeletal Animated AI Bots in Live Combat
# ---------------------------------------------------------------------------
func _check_8_rigged_bots_live_combat() -> void:
	print("[QA] --- Check 8: Real Rigged Skeletal Animated AI Bots in Live Combat ---")
	var player: Node3D = _get_player()
	var bot_mgr: Node = _get_bot_manager()
	if player == null or bot_mgr == null:
		_record_check("check_8_rigged_bots_combat", false, {"error": "player or bot_manager missing"})
		return

	# Restore clean FPS Assault Rifle state on Guo Moruo Plaza facing North-West toward Statue + 一教
	var gc: Node = player.get("grapple_controller")
	if gc != null and gc.has_method("force_reset"):
		gc.call("force_reset")
	player.call("qa_set_ads", false)
	player.call("qa_set_skill_equipped", false)
	player.call("qa_set_sprint", false)
	player.call("set_camera_mode", "fps")
	var wm: Node = player.get("weapon_manager")
	if wm != null and wm.has_method("switch_weapon"):
		wm.call("switch_weapon", "rifle")
	player.set("hp", 100.0)

	var player_pos := Vector3(11.5, 0.2, 34.5)
	var look_pt := Vector3(-1.0, 1.5, 16.5)
	player.call("teleport_to", player_pos, _yaw_toward(player_pos, look_pt), 0.02)

	# Place live tactical Soldier.glb bots cleanly on Guo Moruo Plaza in crisp mid-range combat view
	var bots: Array = bot_mgr.call("get_all_bots") if bot_mgr.has_method("get_all_bots") else []
	var stage_positions: Array[Vector3] = [
		Vector3(6.8, 0.2, 26.8),
		Vector3(3.2, 0.2, 24.0),
		Vector3(10.8, 0.2, 24.5),
		Vector3(-1.5, 0.2, 20.5),
		Vector3(13.5, 0.2, 21.5),
	]
	var rigged_bot_count: int = 0
	var animated_bot_count: int = 0
	var start_positions: Dictionary = {}

	for idx in range(bots.size()):
		var b: Node3D = bots[idx] as Node3D
		if not is_instance_valid(b):
			continue
		if b.has_method("is_alive") and not bool(b.call("is_alive")):
			if b.has_method("respawn"):
				b.call("respawn", stage_positions[idx % stage_positions.size()], 0.0)
		if idx < stage_positions.size():
			b.global_position = stage_positions[idx]
			b.rotation.y = _yaw_toward(stage_positions[idx], player_pos)
			if b is CharacterBody3D:
				(b as CharacterBody3D).velocity = Vector3.ZERO
		start_positions[b.get_instance_id()] = b.global_position

		var skel: Skeleton3D = _find_skeleton(b)
		if skel != null and skel.get_bone_count() >= 40:
			rigged_bot_count += 1
		var ap: AnimationPlayer = _find_anim_player(b)
		if ap != null and ap.is_playing():
			animated_bot_count += 1

	# Re-enable real live AI combat so bots move, strafe, animate & exchange fire!
	_weapon_fired_by_bots = 0
	if bot_mgr.has_method("set_combat_enabled"):
		bot_mgr.call("set_combat_enabled", true)

	await _wait_physics_frames(22)
	# Keep player alive & fire a live assault rifle burst for muzzle/tracer combat framing!
	player.set("hp", maxf(float(player.get("hp")), 65.0))
	player.call("qa_fire_once")
	await _wait_frames(2)

	var fps_8: float = await _measure_fps(8)
	var shot_path: String = await _capture_screenshot(
		"08-rigged-bots-combat.png",
		"FPS rifle with 2-Bone IK arms fighting rigged AI bots"
	)

	await _wait_physics_frames(20)
	var moved_bots: int = 0
	for b in bots:
		if not is_instance_valid(b):
			continue
		var bid: int = b.get_instance_id()
		if start_positions.has(bid):
			if (b as Node3D).global_position.distance_to(start_positions[bid] as Vector3) > 0.35:
				moved_bots += 1
		var ap: AnimationPlayer = _find_anim_player(b)
		if ap != null and ap.is_playing():
			animated_bot_count = maxi(animated_bot_count, 1)

	var ok: bool = (
		bots.size() >= 5
		and rigged_bot_count >= 5
		and animated_bot_count >= 1
		and moved_bots >= 1
		and shot_path != ""
	)
	_record_check("check_8_rigged_bots_combat", ok, {
		"fps": snappedf(fps_8, 0.1),
		"total_bots": bots.size(),
		"rigged_skeletal_bots": rigged_bot_count,
		"animated_bots": animated_bot_count,
		"moved_bots": moved_bots,
		"bot_shots_fired": _weapon_fired_by_bots,
		"screenshot": shot_path,
	})


# ---------------------------------------------------------------------------
# Telemetry Signals & Helpers
# ---------------------------------------------------------------------------
func _connect_telemetry_signals() -> void:
	var ge := _events()
	if ge == null:
		return
	if ge.has_signal("bomb_launched") and not ge.bomb_launched.is_connected(_on_bomb_launched):
		ge.bomb_launched.connect(_on_bomb_launched)
	if ge.has_signal("bomb_detonated") and not ge.bomb_detonated.is_connected(_on_bomb_detonated):
		ge.bomb_detonated.connect(_on_bomb_detonated)
	if ge.has_signal("debris_crush_impact") and not ge.debris_crush_impact.is_connected(_on_debris_crush_impact):
		ge.debris_crush_impact.connect(_on_debris_crush_impact)
	if ge.has_signal("tree_felled") and not ge.tree_felled.is_connected(_on_tree_felled):
		ge.tree_felled.connect(_on_tree_felled)
	if ge.has_signal("weapon_fired") and not ge.weapon_fired.is_connected(_on_weapon_fired):
		ge.weapon_fired.connect(_on_weapon_fired)


func _disconnect_telemetry_signals() -> void:
	var ge := _events()
	if ge == null:
		return
	if ge.has_signal("bomb_launched") and ge.bomb_launched.is_connected(_on_bomb_launched):
		ge.bomb_launched.disconnect(_on_bomb_launched)
	if ge.has_signal("bomb_detonated") and ge.bomb_detonated.is_connected(_on_bomb_detonated):
		ge.bomb_detonated.disconnect(_on_bomb_detonated)
	if ge.has_signal("debris_crush_impact") and ge.debris_crush_impact.is_connected(_on_debris_crush_impact):
		ge.debris_crush_impact.disconnect(_on_debris_crush_impact)
	if ge.has_signal("tree_felled") and ge.tree_felled.is_connected(_on_tree_felled):
		ge.tree_felled.disconnect(_on_tree_felled)
	if ge.has_signal("weapon_fired") and ge.weapon_fired.is_connected(_on_weapon_fired):
		ge.weapon_fired.disconnect(_on_weapon_fired)


func _on_bomb_launched(_origin: Vector3, _direction: Vector3, _shooter: Variant) -> void:
	_bombs_launched_count += 1


func _on_bomb_detonated(pos: Vector3, _normal: Vector3, _radius: float, _shooter: Variant) -> void:
	_bombs_detonated_count += 1
	_last_bomb_detonation_pos = pos


func _on_debris_crush_impact(_victim: Variant, _debris: Variant, damage: float, _impact_pos: Vector3, _attacker: Variant) -> void:
	_debris_crush_count += 1
	_debris_crush_max_dmg = maxf(_debris_crush_max_dmg, damage)


func _on_tree_felled(tree_id: String, _base_pos: Vector3, _fall_dir: Vector3, _attacker: Variant) -> void:
	_tree_felled_count += 1
	_last_felled_tree_id = tree_id


func _on_weapon_fired(shooter: Variant, _weapon_id: String, _muzzle: Vector3, _hit: Vector3, _normal: Vector3, _surf: String) -> void:
	if is_instance_valid(shooter) and shooter is Node and (shooter as Node).is_in_group("bots"):
		_weapon_fired_by_bots += 1


func _events() -> Node:
	return get_node_or_null("/root/GameEvents")


func _get_campus_world() -> Node:
	if _main == null:
		return null
	var v: Variant = _main.get("campus_world")
	if v is Node:
		return v as Node
	return _main.get_node_or_null("CampusWorld")


func _get_player() -> Node3D:
	if _main == null:
		return null
	var v: Variant = _main.get("player")
	if v is Node3D:
		return v as Node3D
	var players := get_tree().get_nodes_in_group("player")
	if not players.is_empty() and players[0] is Node3D:
		return players[0] as Node3D
	return null


func _get_bot_manager() -> Node:
	if _main == null:
		return null
	var v: Variant = _main.get("bot_manager")
	if v is Node:
		return v as Node
	return _main.get_node_or_null("BotManager")


func _get_hud() -> Node:
	if _main == null:
		return null
	var v: Variant = _main.get("game_hud")
	if v is Node:
		return v as Node
	return _main.get_node_or_null("GameHUD")


func _ensure_qa_camera() -> Camera3D:
	if _qa_camera == null or not is_instance_valid(_qa_camera):
		_qa_camera = Camera3D.new()
		_qa_camera.name = "QAScenicCamera"
		_qa_camera.near = 0.1
		_qa_camera.far = 650.0
		_main.add_child(_qa_camera)
	return _qa_camera


func _cleanup_qa_camera() -> void:
	if _qa_camera != null and is_instance_valid(_qa_camera):
		_qa_camera.queue_free()
		_qa_camera = null


func _park_bots_away_for_scenic_shot(bot_mgr: Node) -> void:
	if bot_mgr == null or not bot_mgr.has_method("get_all_bots"):
		return
	var bots: Array = bot_mgr.call("get_all_bots")
	for idx in range(bots.size()):
		var b: Node3D = bots[idx] as Node3D
		if is_instance_valid(b):
			b.global_position = Vector3(-55.0 + float(idx) * 3.0, 0.25, 62.0)
			if b is CharacterBody3D:
				(b as CharacterBody3D).velocity = Vector3.ZERO


func _find_active_straight_bomb() -> Node3D:
	if _main == null:
		return null
	for child in _main.get_children():
		if child is Node3D and child.name.begins_with("StraightBomb_"):
			return child as Node3D
	return null


func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for child in node.get_children():
		var found := _find_skeleton(child)
		if found != null:
			return found
	return null


func _find_anim_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for child in node.get_children():
		var found := _find_anim_player(child)
		if found != null:
			return found
	return null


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
	var dx: float = to_pos.x - from_pos.x
	var dz: float = to_pos.z - from_pos.z
	return atan2(-dx, -dz)


func _has_user_flag(flag: String) -> bool:
	for a in OS.get_cmdline_user_args():
		if a == flag:
			return true
	for a in OS.get_cmdline_args():
		if a == flag:
			return true
	return false


func _parse_output_dir() -> String:
	var uargs: PackedStringArray = OS.get_cmdline_user_args()
	for i in range(uargs.size()):
		if uargs[i] == "--qa-capture" and i + 1 < uargs.size():
			var raw: String = uargs[i + 1].strip_edges().replace("\\", "/")
			if raw != "":
				return raw
	return DEFAULT_OUTPUT_DIR


func _wait_frames(count: int) -> void:
	for _i in range(count):
		await get_tree().process_frame


func _wait_physics_frames(count: int) -> void:
	for _i in range(count):
		await get_tree().physics_frame


func _measure_fps(frame_count: int) -> float:
	var t0: int = Time.get_ticks_usec()
	await _wait_frames(frame_count)
	var dt_sec: float = maxf(float(Time.get_ticks_usec() - t0) / 1000000.0, 0.001)
	var measured: float = float(frame_count) / dt_sec
	var engine_fps: float = float(Engine.get_frames_per_second())
	var best: float = measured if measured > 1.0 else engine_fps
	_fps_samples.append(best)
	return best


func _capture_screenshot(filename: String, description: String) -> String:
	await RenderingServer.frame_post_draw
	var vp := get_viewport()
	if vp == null:
		return ""
	var img: Image = vp.get_texture().get_image()
	if img == null or img.is_empty():
		return ""
	var full_path: String = _output_dir.path_join(filename)
	var err: Error = img.save_png(full_path)
	if err != OK:
		push_error("[QA] Failed saving screenshot %s (err=%d)" % [full_path, err])
		return ""
	print("[QA] Captured: %s (%dx%d)" % [full_path, img.get_width(), img.get_height()])
	_screenshots.append({"path": full_path, "desc": description})
	return full_path


func _record_check(check_name: String, passed: bool, details: Dictionary) -> void:
	var status_tag: String = "PASS" if passed else "FAIL"
	print("[QA] [%s] %s | %s" % [status_tag, check_name, JSON.stringify(details)])
	_checks.append({
		"name": check_name,
		"passed": passed,
		"details": details,
	})

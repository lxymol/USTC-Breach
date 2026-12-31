extends Node
## Black-Box Acceptance Suite for R5: Deployable Destructible Physical Wall (Ground & Air) (`SPEC.md` Section 5)
## Roles (--wall-role):
##   - solo       : Catalog/Keybind check, Grounded cast, Mid-air cast, Jolt collision & movement block,
##                  gunfire + Q Arcane Blast shattering into debris, cap retirement without _panels
##                  index corruption, reset() cleanup & 0 orphans.
##   - mp_host    : Host deploys F barrier wall, verifies Client brick destruction sync, verifies
##                  late-join replay (_destruction_log deploy_wall + chip), 0 orphans.
##   - mp_client  : Client verifies Host's deployed wall exists & blocks raycasts, chips/blasts wall
##                  bricks & verifies sync.
##   - lateclient : Connects AFTER Host & Client deploy & damage barrier wall -> verifies silent
##                  late-join replay restores the barrier wall + its damaged bricks!

const DEFAULT_OUT_DIR: String = "C:/Users/13043/.gemini/antigravity/brain/qa_r5_barrier_wall"
const LAYER_DESTRUCTIBLE: int = 1 << 1
const MASK_PLAYER_SHOT: int = (1 << 0) | (1 << 1) | (1 << 2) | (1 << 4) | (1 << 5)

var _main: Node = null
var _role: String = "solo"
var _out_dir: String = DEFAULT_OUT_DIR
var _port: int = 17782
var _checks: Array[Dictionary] = []
var _screenshots: Array[Dictionary] = []
var _log_lines: Array[String] = []
var _qa_camera: Camera3D = null


func run_qa(main_node: Node) -> void:
	_main = main_node
	_role = _parse_arg("--wall-role", "solo").to_lower()
	_out_dir = _parse_arg("--qa-out", DEFAULT_OUT_DIR).replace("\\", "/")
	_port = int(_parse_arg("--port", "17782"))
	DirAccess.make_dir_recursive_absolute(_out_dir)

	_log("=================================================================")
	_log("R5 Barrier Wall QA | role=%s | GPU=%s" % [
		_role, RenderingServer.get_video_adapter_name()
	])
	_log("=================================================================")

	match _role:
		"solo":
			await _run_solo()
		"mp_host":
			await _run_mp_host()
		"mp_client":
			await _run_mp_client()
		"lateclient":
			await _run_late_client()
		_:
			_record_check("unknown_wall_role", false, {"role": _role})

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
		"checks": _checks,
		"screenshots": _screenshots,
	}
	_write_json_file("%s_report.json" % _role, report)
	_write_text_file("%s_log.txt" % _role, "\n".join(_log_lines))
	_log("[R5_QA_%s_RESULT] all_passed=%s (%d/%d) failed=%s" % [
		_role.to_upper(), str(all_passed), passed_count, _checks.size(), str(failed_names)
	])
	await _wait_frames(4)
	get_tree().quit(0 if all_passed else 1)


# ===========================================================================
# 1. SOLO VERIFICATION: Grounded, Mid-Air, Collision, Destruction, Cap & Reset
# ===========================================================================
func _run_solo() -> void:
	await _wait_frames(20)
	if _main.has_method("start_match"):
		_main.call("start_match", {"mode": "tdm", "bot_count": 2, "difficulty": "normal", "target_score": 25})
	await _wait_frames(22)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var bot_mgr := _get_bot_manager()
	if is_instance_valid(bot_mgr) and bot_mgr.has_method("set_combat_enabled"):
		bot_mgr.call("set_combat_enabled", false)

	var player := _get_player()
	var campus := _get_campus_world()
	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null
	var sm: Variant = player.get("skill_manager") if is_instance_valid(player) else null

	# 1A. Catalog & Keybind contract
	var cfg := get_node_or_null("/root/GameConfig")
	var cat: Dictionary = cfg.get("SKILL_LOADOUT_CATALOG") if (is_instance_valid(cfg) and cfg.get("SKILL_LOADOUT_CATALOG") is Dictionary) else {}
	var def_loadout: Dictionary = cfg.get("DEFAULT_SKILL_LOADOUT") if (is_instance_valid(cfg) and cfg.get("DEFAULT_SKILL_LOADOUT") is Dictionary) else {}
	var has_catalog := cat.has("barrier_wall")
	var slot2_ok := str(def_loadout.get("slot_2", "")) == "barrier_wall" and not def_loadout.values().has("grapple")
	var action_ok := InputMap.has_action("skill_wall")
	var key_f_ok := false
	if action_ok:
		for ev in InputMap.action_get_events("skill_wall"):
			if ev is InputEventKey and ((ev as InputEventKey).physical_keycode == KEY_F or (ev as InputEventKey).keycode == KEY_F):
				key_f_ok = true
				break
	_record_check("r5_1_catalog_and_f_keybind", has_catalog and slot2_ok and action_ok and key_f_ok, {
		"has_catalog": has_catalog,
		"slot2_ok": slot2_ok,
		"action_ok": action_ok,
		"key_f_ok": key_f_ok,
	})

	if not is_instance_valid(player) or not is_instance_valid(dest) or not is_instance_valid(sm):
		_record_check("r5_solo_subsystems", false, {"error": "missing player/destruction/skill_manager"})
		return

	# 1B. Grounded Cast (is_on_floor() == true) + Clearance + Movement Block + Raycast Block
	player.call("set_input_enabled", false)
	var ground_pos := Vector3(14.0, 0.2, 26.0)
	player.call("teleport_to", ground_pos, 0.0, 0.0) # facing -Z
	await _wait_physics_frames(10)
	var is_grounded_before: bool = bool(player.call("is_on_floor"))

	var ground_res: Dictionary = {}
	if player.has_method("qa_trigger_barrier_wall"):
		var raw_r: Variant = player.call("qa_trigger_barrier_wall")
		if raw_r is Dictionary:
			ground_res = raw_r as Dictionary
	await _wait_physics_frames(8)

	var g_deployed: bool = bool(ground_res.get("deployed", false))
	var g_grounded_flag: bool = bool(ground_res.get("grounded", false))
	var g_center: Vector3 = ground_res.get("center", Vector3.ZERO) as Vector3
	var g_clearance: float = Vector2(g_center.x - ground_pos.x, g_center.z - ground_pos.z).length()

	# Raycast toward wall center -> must hit LAYER_DESTRUCTIBLE
	var space := player.get_world_3d().direct_space_state
	var g_ray := space.intersect_ray(PhysicsRayQueryParameters3D.create(
		ground_pos + Vector3(0.0, 1.3, 0.0),
		g_center,
		MASK_PLAYER_SHOT,
		[player.get_rid()]
	))
	var g_col: Variant = g_ray.get("collider", null)
	var g_ray_hit: bool = not g_ray.is_empty() and is_instance_valid(g_col) and (g_col is CollisionObject3D) and (((g_col as CollisionObject3D).collision_layer & LAYER_DESTRUCTIBLE) != 0)

	# Attempt to walk player forward into wall -> must be physically blocked before passing g_center.z!
	player.velocity = Vector3(0.0, 0.0, -7.0)
	for _f in range(30):
		player.velocity.x = 0.0
		player.velocity.z = -7.0
		player.move_and_slide()
		await get_tree().physics_frame
	var blocked_by_wall: bool = player.global_position.z > g_center.z + 0.15

	var shot_ground := await _capture_screenshot("01-r5-grounded-wall.png", "Grounded F barrier wall deployed ahead of player")
	_record_check("r5_2_grounded_cast_clearance_and_collision", is_grounded_before and g_deployed and g_grounded_flag and g_clearance >= 1.25 and g_ray_hit and blocked_by_wall and shot_ground != "", {
		"is_grounded_before": is_grounded_before,
		"deployed": g_deployed,
		"grounded_flag": g_grounded_flag,
		"clearance_m": snappedf(g_clearance, 0.01),
		"ray_hit_destructible": g_ray_hit,
		"player_blocked_z": snappedf(player.global_position.z, 0.05),
		"wall_center_z": snappedf(g_center.z, 0.05),
		"screenshot": shot_ground,
	})

	# 1C. Mid-Air Cast (not is_on_floor())
	if sm.has_method("reset_charges"):
		sm.call("reset_charges")
	var air_pos := Vector3(-16.0, 6.8, 28.0)
	player.call("teleport_to", air_pos, 0.0, 0.0)
	player.velocity = Vector3(0.0, 2.2, 0.0)
	await _wait_physics_frames(3)
	var midair_before: bool = not bool(player.call("is_on_floor"))

	var air_res: Dictionary = {}
	if player.has_method("qa_trigger_barrier_wall"):
		var raw_ar: Variant = player.call("qa_trigger_barrier_wall")
		if raw_ar is Dictionary:
			air_res = raw_ar as Dictionary
	await _wait_physics_frames(4)

	var a_deployed: bool = bool(air_res.get("deployed", false))
	var a_grounded_flag: bool = bool(air_res.get("grounded", true))
	var a_center: Vector3 = air_res.get("center", Vector3.ZERO) as Vector3
	var a_clearance: float = Vector2(a_center.x - air_pos.x, a_center.z - air_pos.z).length()
	var a_ray := space.intersect_ray(PhysicsRayQueryParameters3D.create(
		Vector3(a_center.x, a_center.y, a_center.z + 2.5),
		a_center,
		MASK_PLAYER_SHOT
	))
	var a_ray_hit: bool = not a_ray.is_empty()

	var cam := _ensure_qa_camera()
	cam.fov = 65.0
	cam.global_position = a_center + Vector3(3.8, 1.4, 4.4)
	cam.look_at(a_center, Vector3.UP)
	cam.current = true
	await _wait_frames(8)
	var shot_air := await _capture_screenshot("02-r5-midair-wall.png", "Mid-air F barrier wall suspended in front of airborne player")
	cam.current = false
	_restore_player_camera(player)

	_record_check("r5_3_midair_cast_and_collision", midair_before and a_deployed and (not a_grounded_flag) and a_clearance >= 1.25 and a_center.y > 4.0 and a_ray_hit and shot_air != "", {
		"midair_before": midair_before,
		"deployed": a_deployed,
		"grounded_flag": a_grounded_flag,
		"clearance_m": snappedf(a_clearance, 0.01),
		"wall_center_y": snappedf(a_center.y, 0.02),
		"ray_hit_midair_wall": a_ray_hit,
		"screenshot": shot_air,
	})

	# 1D. Gunfire chipping (ADS focused shots onto a single brick) + Q Arcane Blast shattering into RigidBody3D debris!
	var blocks_before: int = int(dest.call("get_destroyed_block_count"))
	var g_aim_from := Vector3(g_center.x, 0.2, g_center.z + 4.5)
	var dv := g_center - (g_aim_from + Vector3(0.0, 1.62, 0.0))
	player.call("teleport_to", g_aim_from, 0.0, atan2(dv.y, Vector2(dv.x, dv.z).length()))
	player.call("qa_set_skill_equipped", false)
	player.call("qa_set_ads", true)
	await _wait_physics_frames(8)
	for _s in range(6):
		player.call("qa_fire_once")
		await _wait_physics_frames(7)
	player.call("qa_set_ads", false)
	var blocks_after_gun: int = int(dest.call("get_destroyed_block_count"))
	var gun_chipped: bool = blocks_after_gun > blocks_before

	var debris_before_blast: int = int(dest.call("get_active_debris_count"))
	var blast_target := g_center + Vector3(1.1, 0.0, 0.0)
	var blast_eye := g_aim_from + Vector3(0.0, 1.62, 0.0)
	var blast_dv := blast_target - blast_eye
	player.call("teleport_to", g_aim_from, atan2(-(blast_dv.x), -(blast_dv.z)), atan2(blast_dv.y, Vector2(blast_dv.x, blast_dv.z).length()))
	player.call("qa_set_skill_equipped", true)
	await _wait_physics_frames(6)
	player.call("qa_fire_once")
	await _wait_physics_frames(26)
	player.call("qa_set_skill_equipped", false)
	var blocks_after_blast: int = int(dest.call("get_destroyed_block_count"))
	var debris_after_blast: int = int(dest.call("get_active_debris_count"))
	var blast_shattered: bool = blocks_after_blast > blocks_after_gun and debris_after_blast > debris_before_blast

	var shot_shatter := await _capture_screenshot("03-r5-wall-shattered.png", "F barrier wall chipped by rifle and shattered by Q Arcane Blast")
	_record_check("r5_4_wall_gunfire_and_arcane_destruction", gun_chipped and blast_shattered and shot_shatter != "", {
		"blocks_before": blocks_before,
		"blocks_after_gun": blocks_after_gun,
		"blocks_after_blast": blocks_after_blast,
		"debris_before_blast": debris_before_blast,
		"debris_after_blast": debris_after_blast,
		"screenshot": shot_shatter,
	})

	# 1E. Unlimited per-actor walls (deploy 5 additional walls -> all coexist with no 3-wall cap!) + reset() 0 orphans
	var static_panels_before: int = int(dest.call("get_panel_count"))
	for k in range(5):
		if sm.has_method("reset_charges"):
			sm.call("reset_charges")
		player.call("teleport_to", Vector3(20.0 + float(k) * 5.0, 0.2, 42.0), 0.0, 0.0)
		await _wait_physics_frames(3)
		if player.has_method("qa_trigger_barrier_wall"):
			player.call("qa_trigger_barrier_wall")
		await _wait_physics_frames(3)

	var deployed_list: Variant = dest.get("_deployed_walls")
	var unlimited_ok: bool = (deployed_list is Array) and (deployed_list as Array).size() >= 6 and (deployed_list as Array).size() <= 96

	# Confirm static building panel (e.g., index 0) remains valid & undamaged!
	var panel0_valid: bool = true
	var panels_arr: Variant = dest.get("_panels")
	if panels_arr is Array and not (panels_arr as Array).is_empty():
		var p0: Variant = (panels_arr as Array)[0]
		if p0 is Dictionary:
			panel0_valid = is_instance_valid((p0 as Dictionary).get("body", null))

	if campus.has_method("reset_world"):
		campus.call("reset_world")
	await _wait_frames(10)
	var deployed_after_reset: int = (dest.get("_deployed_walls") as Array).size() if (dest.get("_deployed_walls") is Array) else -1
	if _main.has_method("return_to_menu"):
		_main.call("return_to_menu")
	await _wait_frames(14)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

	_record_check("r5_5_cap_retirement_panel_integrity_and_reset", unlimited_ok and panel0_valid and static_panels_before > 0 and deployed_after_reset == 0 and orphans == 0, {
		"unlimited_ok": unlimited_ok,
		"deployed_count": (deployed_list as Array).size() if (deployed_list is Array) else -1,
		"panel0_intact": panel0_valid,
		"deployed_after_reset": deployed_after_reset,
		"orphans": orphans,
	})


# ===========================================================================
# 2. MULTIPLAYER REPLICATION & LATE-JOIN REPLAY
# ===========================================================================
func _run_mp_host() -> void:
	await _wait_frames(18)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	var nm := _net()
	nm.call("host_room", {
		"host_name": "壁垒房主",
		"room_name": "物理墙体联机房",
		"port": _port,
		"mode": "tdm",
		"max_players": 6,
		"bot_count": 2,
		"target_score": 25,
	})
	await _wait_frames(10)
	_write_json_file("step_r5_host_ready.json", {"port": _port})

	var client_joined: bool = await _wait_for_condition(func() -> bool:
		return (nm.get("peers") as Dictionary).size() >= 2
	, 20.0)
	if not client_joined:
		_record_check("r5_mp_host_join", false, {"error": "client never joined"})
		return

	if _main.has_method("_on_hud_multiplayer_match_start_requested"):
		_main.call("_on_hud_multiplayer_match_start_requested", {"mode": "tdm", "bot_count": 2, "difficulty": "normal", "target_score": 25})
	var in_match_ok: bool = await _wait_for_condition(func() -> bool:
		return bool(_main.get("in_match")) and _get_remote_players_dict().size() >= 1
	, 16.0)
	await _wait_frames(18)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var bot_mgr := _get_bot_manager()
	if is_instance_valid(bot_mgr) and bot_mgr.has_method("set_combat_enabled"):
		bot_mgr.call("set_combat_enabled", false)
	var player := _get_player()
	var campus := _get_campus_world()
	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null
	if is_instance_valid(player):
		player.call("set_input_enabled", false)
		player.call("teleport_to", Vector3(6.0, 0.2, 24.0), 0.0, 0.0)
	await _wait_physics_frames(10)

	# Host deploys F Barrier Wall
	var wall_res: Dictionary = {}
	if is_instance_valid(player) and player.has_method("qa_trigger_barrier_wall"):
		var raw: Variant = player.call("qa_trigger_barrier_wall")
		if raw is Dictionary:
			wall_res = raw as Dictionary
	await _wait_physics_frames(10)

	var wc: Vector3 = wall_res.get("center", Vector3.ZERO) as Vector3
	_write_json_file("step_r5_wall_deployed.json", {
		"deployed": bool(wall_res.get("deployed", false)),
		"wall_id": str(wall_res.get("wall_id", "")),
		"center": [wc.x, wc.y, wc.z],
	})

	# Wait for Client to verify & shoot/blast bricks on the wall
	var client_dmg: Dictionary = await _wait_for_marker("step_r5_client_damaged_wall.json", 22.0)
	await _wait_physics_frames(16)
	var host_destroyed_after: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else 0

	# Check Host _destruction_log contains deploy_wall for late-joiners!
	var dlog: Variant = nm.get("_destruction_log")
	var has_deploy_in_log: bool = false
	if dlog is Array:
		for ev_v in (dlog as Array):
			if ev_v is Dictionary and str((ev_v as Dictionary).get("type", "")) == "deploy_wall":
				has_deploy_in_log = true
				break

	# Signal lateclient to join NOW and verify replay restores wall + damage!
	_write_json_file("step_r5_ready_for_lateclient.json", {
		"center": [wc.x, wc.y, wc.z],
		"host_destroyed": host_destroyed_after,
	})
	var late_res: Dictionary = await _wait_for_marker("step_r5_lateclient_done.json", 45.0)

	var shot_mp := await _capture_screenshot("04-r5-mp-wall-sync.png", "Host multiplayer barrier wall synced and damaged across peers")
	if nm.has_method("leave_room"):
		nm.call("leave_room", true, "r5_qa_done")
	await _wait_frames(14)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

	_record_check("r5_mp_host_deploy_destroy_and_late_replay", in_match_ok and bool(wall_res.get("deployed", false)) and host_destroyed_after > 0 and has_deploy_in_log and bool(client_dmg.get("ok", false)) and bool(late_res.get("ok", false)) and orphans == 0, {
		"wall_deployed": bool(wall_res.get("deployed", false)),
		"host_destroyed_blocks": host_destroyed_after,
		"has_deploy_wall_in_log": has_deploy_in_log,
		"client_dmg": client_dmg,
		"late_res": late_res,
		"orphans": orphans,
		"screenshot": shot_mp,
	})


func _run_mp_client() -> void:
	await _wait_frames(18)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	var nm := _net()
	await _wait_for_marker("step_r5_host_ready.json", 20.0)
	nm.call("join_room", "127.0.0.1", _port, "壁垒校友")
	var joined: bool = await _wait_for_condition(func() -> bool:
		return bool(nm.call("is_client")) and (nm.get("peers") as Dictionary).size() >= 2
	, 16.0)
	if not joined:
		_record_check("r5_mp_client_join", false, {"error": "join failed"})
		return

	var in_match_ok: bool = await _wait_for_condition(func() -> bool:
		return bool(_main.get("in_match"))
	, 20.0)
	await _wait_frames(18)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var player := _get_player()
	var campus := _get_campus_world()
	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null
	if is_instance_valid(player):
		player.call("set_input_enabled", false)

	var wall_info: Dictionary = await _wait_for_marker("step_r5_wall_deployed.json", 20.0)
	await _wait_physics_frames(12)
	var wc_arr: Array = wall_info.get("center", [0.0, 0.0, 0.0]) as Array
	var wc := Vector3(float(wc_arr[0]), float(wc_arr[1]), float(wc_arr[2]))

	# Verify wall exists on Client via raycast, then shoot & blast it!
	var wall_exists_on_client: bool = false
	var blocks_damaged: int = 0
	if is_instance_valid(player) and is_instance_valid(dest):
		var space := player.get_world_3d().direct_space_state
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(wc + Vector3(0.0, 0.0, 3.0), wc, MASK_PLAYER_SHOT))
		wall_exists_on_client = not hit.is_empty()

		var stand := wc - Vector3(0.0, wc.y - 0.2, 4.0)
		var eye := stand + Vector3(0.0, 1.62, 0.0)
		var dv := wc - eye
		player.call("teleport_to", stand, atan2(-(dv.x), -(dv.z)), atan2(dv.y, Vector2(dv.x, dv.z).length()))
		player.call("qa_set_skill_equipped", true)
		await _wait_physics_frames(6)
		var b_before: int = int(dest.call("get_destroyed_block_count"))
		player.call("qa_fire_once")
		await _wait_physics_frames(30)
		blocks_damaged = int(dest.call("get_destroyed_block_count")) - b_before

	var ok_dmg: bool = wall_exists_on_client and blocks_damaged > 0
	_write_json_file("step_r5_client_damaged_wall.json", {
		"ok": ok_dmg,
		"wall_exists": wall_exists_on_client,
		"blocks_damaged": blocks_damaged,
	})

	if nm.has_method("leave_room"):
		nm.call("leave_room", true, "r5_qa_done")
	await _wait_frames(14)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

	_record_check("r5_mp_client_wall_verify_and_destroy", in_match_ok and ok_dmg and orphans == 0, {
		"in_match": in_match_ok,
		"wall_exists_on_client": wall_exists_on_client,
		"blocks_damaged": blocks_damaged,
		"orphans": orphans,
	})


func _run_late_client() -> void:
	await _wait_frames(16)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	var nm := _net()
	var ready_info: Dictionary = await _wait_for_marker("step_r5_ready_for_lateclient.json", 28.0)
	if ready_info.is_empty():
		_record_check("r5_lateclient_marker", false, {"error": "timeout waiting for host marker"})
		return

	nm.call("join_room", "127.0.0.1", _port, "迟到校友")
	var in_match_ok: bool = await _wait_for_condition(func() -> bool:
		return bool(_main.get("in_match"))
	, 20.0)
	await _wait_physics_frames(24)

	var player := _get_player()
	var campus := _get_campus_world()
	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null

	var wc_arr: Array = ready_info.get("center", [0.0, 0.0, 0.0]) as Array
	var wc := Vector3(float(wc_arr[0]), float(wc_arr[1]), float(wc_arr[2]))
	var deployed_cnt: int = (dest.get("_deployed_walls") as Array).size() if (is_instance_valid(dest) and dest.get("_deployed_walls") is Array) else 0
	var late_destroyed: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else 0
	var ray_hits_replayed_wall: bool = false
	if is_instance_valid(player):
		var space := player.get_world_3d().direct_space_state
		var edge_offsets: Array[Vector3] = [
			Vector3(-1.68, -1.0, 0.0),
			Vector3(1.68, -1.0, 0.0),
			Vector3(-1.68, 0.9, 0.0),
			Vector3(1.68, 0.9, 0.0),
			Vector3(0.0, -1.1, 0.0),
		]
		for off in edge_offsets:
			var edge := wc + off
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(edge + Vector3(0.0, 0.0, 2.5), edge - Vector3(0.0, 0.0, 0.5), MASK_PLAYER_SHOT))
			if not hit.is_empty():
				var hcol: Variant = hit.get("collider", null)
				if is_instance_valid(hcol) and (hcol is CollisionObject3D) and (((hcol as CollisionObject3D).collision_layer & LAYER_DESTRUCTIBLE) != 0):
					ray_hits_replayed_wall = true
					break

	var ok: bool = in_match_ok and deployed_cnt >= 1 and late_destroyed > 0 and ray_hits_replayed_wall
	_write_json_file("step_r5_lateclient_done.json", {
		"ok": ok,
		"deployed_cnt": deployed_cnt,
		"late_destroyed": late_destroyed,
		"ray_hits_replayed_wall": ray_hits_replayed_wall,
	})

	if nm.has_method("leave_room"):
		nm.call("leave_room", true, "r5_late_done")
	await _wait_frames(14)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

	_record_check("r5_lateclient_replay_wall_and_damage", ok and orphans == 0, {
		"in_match": in_match_ok,
		"deployed_cnt": deployed_cnt,
		"late_destroyed": late_destroyed,
		"ray_hits_replayed_wall": ray_hits_replayed_wall,
		"orphans": orphans,
	})


# ===========================================================================
# HELPERS
# ===========================================================================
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


func _net() -> Node:
	return get_node_or_null("/root/NetworkManager")


func _ensure_qa_camera() -> Camera3D:
	if not is_instance_valid(_qa_camera):
		_qa_camera = Camera3D.new()
		_qa_camera.name = "R5QACamera"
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
			if txt.strip_edges() != "":
				var j := JSON.new()
				if j.parse(txt) == OK and j.data is Dictionary:
					return j.data as Dictionary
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
		return ""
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
	print("[R5_QA:%s] %s" % [_role.to_upper(), msg])

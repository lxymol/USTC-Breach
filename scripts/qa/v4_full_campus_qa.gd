extends Node
## 100% Full USTC East Campus (147 Physical Buildings, 8/8 Env Layers, 1,974 Trees, 17,995 3D Grass Tufts)
## Zero-Flag Standalone Release .exe Visual + Jolt Physics + 60s Live Combat Stress Suite (#149).
## Note: Intentionally omits `class_name` so it can also run dynamically against an already-exported PCK!

const DEFAULT_OUTPUT_DIR: String = "C:/Users/13043/.gemini/antigravity/brain/b2c02323-20cb-48cd-ab43-c688a767f6a0/qa_v4_full_campus"
const GameConfigScript = preload("res://scripts/core/game_config.gd")

var _main: Node = null
var _output_dir: String = DEFAULT_OUTPUT_DIR
var _stress_sec: float = 60.0
var _checks: Array[Dictionary] = []
var _screenshots: Array[Dictionary] = []
var _log_lines: Array[String] = []
var _qa_camera: Camera3D = null

var _directional_collapses: Array[Dictionary] = []
var _explosions_seen: int = 0
var _ground_craters_emitted: int = 0
var _bot_shots_seen: int = 0
var _kills_seen: int = 0


func run_qa(main_node: Node) -> void:
	_main = main_node
	_output_dir = _parse_output_dir()
	_stress_sec = _parse_duration_sec()
	DirAccess.make_dir_recursive_absolute(_output_dir)

	_log("=================================================================")
	_log("Starting 100% Full USTC East Campus Release .exe QA (#149)")
	_log("Output Dir: %s | Stress Duration: %.0fs" % [_output_dir, _stress_sec])
	_log("GPU: %s | Viewport: %s" % [
		RenderingServer.get_video_adapter_name(),
		str(get_viewport().get_visible_rect().size),
	])
	_log("=================================================================")

	_connect_signals()

	await _check_f1_title_and_pck_inventory()
	await _check_f2_full_campus_all_directions_and_physics()
	await _check_f3_directional_collapse_crater_and_60s_stress(_stress_sec)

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
	_log("[V4_FULL_QA_RESULT] %s" % JSON.stringify(report))
	await _wait_frames(4)
	get_tree().quit(0 if all_passed else 1)


# ---------------------------------------------------------------------------
# F1: Title Screen over Full Lush USTC Campus + Embedded PCK Inventory Check
# ---------------------------------------------------------------------------
func _check_f1_title_and_pck_inventory() -> void:
	_log("--- Check F1: Title Screen & 100% Full Campus Embedded-PCK Inventory ---")
	await _wait_frames(24)

	var campus := _get_campus_world()
	var stats: Dictionary = campus.call("get_world_stats") if (is_instance_valid(campus) and campus.has_method("get_world_stats")) else {}
	var phys_buildings: int = int(stats.get("physics_buildings", 0))
	var total_trees: int = int(stats.get("total_trees", 0))
	var grass_tufts: int = int(stats.get("grass_tufts", 0))
	var total_blocks: int = int(stats.get("total_blocks", 0))

	# Verify ALL 8 razor-clipped environment layers are mounted in CampusWorld!
	var expected_env: Array[String] = [
		"ustc_env_ground_roads",
		"ustc_env_glasses_lake",
		"ustc_env_streetscape_near",
		"ustc_env_streetscape_far",
		"ustc_env_hedges_all",
		"ustc_env_understory_inner",
		"ustc_env_understory_outer",
		"ustc_env_understory_far",
	]
	var env_found: Array[String] = []
	if is_instance_valid(campus):
		for ek in expected_env:
			if _has_node_substr(campus, ek):
				env_found.append(ek)

	var title_shot: String = await _capture_screenshot(
		"01-full-title-screen.png",
		"AAA title screen over 147-building 1974-tree USTC campus"
	)

	var ok: bool = (
		phys_buildings >= 145
		and total_trees >= 1950
		and grass_tufts >= 17000
		and total_blocks >= 60000
		and env_found.size() == 8
		and title_shot != ""
	)
	_record_check("f1_title_and_full_pck_inventory", ok, {
		"physics_buildings": phys_buildings,
		"total_trees": total_trees,
		"grass_tufts": grass_tufts,
		"total_fine_blocks": total_blocks,
		"env_layers_found": env_found.size(),
		"env_layers": env_found,
		"title_screenshot": title_shot,
	})


# ---------------------------------------------------------------------------
# F2: All-Direction Full-Campus Visual Proof + Spread-Out Jolt Physics Audit
# ---------------------------------------------------------------------------
func _check_f2_full_campus_all_directions_and_physics() -> void:
	_log("--- Check F2: Full-Campus Multi-Direction Views & Spread Jolt Colliders ---")
	if _main.has_method("start_match"):
		_main.call("start_match", {
			"mode": "ffa",
			"bot_count": 7,
			"difficulty": "tactical",
			"target_score": 999,
			"match_duration": 600.0,
		})
	await _wait_frames(20)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var player := _get_player()
	var bot_mgr := _get_bot_manager()
	if is_instance_valid(bot_mgr) and bot_mgr.has_method("set_combat_enabled"):
		bot_mgr.call("set_combat_enabled", false)
	if is_instance_valid(player):
		player.call("set_input_enabled", false)
	_park_bots_away(bot_mgr)

	# Probe Jolt LAYER_WORLD physics colliders across 10 spread-out North/South/East/West buildings & Glasses Lake!
	var probes: Array[Dictionary] = [
		{"name": "ustc_sgy", "from": Vector3(72.0, 5.0, 73.4), "to": Vector3(110.0, 5.0, 73.4)},
		{"name": "ustc_second_teaching", "from": Vector3(115.0, 6.0, 80.1), "to": Vector3(160.0, 6.0, 80.1)},
		{"name": "ustc_west_annex_s", "from": Vector3(-76.0, 2.0, -38.7), "to": Vector3(-102.0, 2.0, -38.7)},
		{"name": "ustc_hitech_n1", "from": Vector3(-115.0, 5.0, -40.0), "to": Vector3(-175.0, 5.0, -72.0)},
		{"name": "ustc_east_canteen", "from": Vector3(95.0, 5.0, 170.3), "to": Vector3(155.0, 5.0, 170.3)},
		{"name": "ustc_dorm_320", "from": Vector3(-82.0, 8.0, 170.0), "to": Vector3(-155.0, 8.0, 170.0)},
		{"name": "ustc_expert_bldg", "from": Vector3(12.0, 8.0, -211.0), "to": Vector3(88.0, 8.0, -211.0)},
		{"name": "ustc_admin_bldg", "from": Vector3(8.0, 6.0, 212.7), "to": Vector3(88.0, 6.0, 212.7)},
		{"name": "ustc_expert_apt1", "from": Vector3(95.0, 8.0, -118.7), "to": Vector3(160.0, 8.0, -118.7)},
		{"name": "ustc_faculty_13", "from": Vector3(172.0, 6.0, -69.3), "to": Vector3(225.0, 6.0, -69.3)},
	]
	var hit_buildings: Array[String] = []
	var space := get_viewport().world_3d.direct_space_state
	for pr in probes:
		var q := PhysicsRayQueryParameters3D.create(pr["from"] as Vector3, pr["to"] as Vector3, GameConfigScript.LAYER_WORLD)
		if not space.intersect_ray(q).is_empty():
			hit_buildings.append(str(pr["name"]))

	# 1) Ground-level Guo Moruo Plaza: seamless emerald 3D grass, lush trees, 1958 Café, Guo Moruo Statue, 一教!
	if is_instance_valid(player):
		player.call("set_camera_mode", "tps")
		var sp := Vector3(18.5, 0.2, 26.0)
		player.call("teleport_to", sp, _yaw_toward(sp, Vector3(-2.0, 4.0, -18.0)), 0.04)
	await _wait_physics_frames(16)
	await _wait_frames(14)
	var plaza_shot: String = await _capture_screenshot(
		"02-full-plaza-ground-lush.png",
		"Guo Moruo Plaza continuous emerald 3D grass and dense campus"
	)

	var cam := _ensure_qa_camera()
	cam.far = 1400.0
	cam.current = true

	# 2) Aerial looking South/Southeast: Plaza + Old/New Library + SGY + 二教 + Activity Center + Canteen + Dorms + 1,974 trees!
	cam.fov = 68.0
	cam.global_position = Vector3(-42.0, 34.0, 10.0)
	cam.look_at(Vector3(42.0, 6.0, 110.0), Vector3.UP)
	await _wait_frames(12)
	var se_shot: String = await _capture_screenshot(
		"03-aerial-southeast-full-campus.png",
		"South-East aerial over Old Library, SGY, Second Teaching, dorms"
	)

	# 3) Aerial looking North/Northwest: First Teaching + 樱花大道 + 眼镜湖 & stone bridge + 老北门 + Hi-Tech Plaza + West Gate!
	cam.fov = 68.0
	cam.global_position = Vector3(62.0, 48.0, 42.0)
	cam.look_at(Vector3(-34.0, 4.0, -118.0), Vector3.UP)
	await _wait_frames(12)
	var nw_shot: String = await _capture_screenshot(
		"04-aerial-northwest-glasses-lake.png",
		"North-West aerial over 一教, Glasses Lake, Sakura Avenue, West Gate"
	)

	# 4) Close-up of 眼镜湖 (Glasses Lake water + arched stone bridges + lotus) & 樱花大道 cherry promenade!
	cam.fov = 66.0
	cam.global_position = Vector3(44.0, 19.0, -88.0)
	cam.look_at(Vector3(-8.0, 2.0, -148.0), Vector3.UP)
	await _wait_frames(12)
	var lake_shot: String = await _capture_screenshot(
		"05-glasses-lake-sakura-closeup.png",
		"Glasses Lake stone bridge, lotus water, and Sakura Avenue"
	)

	cam.current = false
	_restore_player_camera(player)

	var ok: bool = (
		hit_buildings.size() >= 8
		and plaza_shot != ""
		and se_shot != ""
		and nw_shot != ""
		and lake_shot != ""
	)
	_record_check("f2_full_campus_views_and_physics", ok, {
		"jolt_hits_count": hit_buildings.size(),
		"jolt_hits": hit_buildings,
		"plaza_screenshot": plaza_shot,
		"se_aerial_screenshot": se_shot,
		"nw_aerial_screenshot": nw_shot,
		"lake_screenshot": lake_shot,
	})


# ---------------------------------------------------------------------------
# F3: Directional Collapse + Crater + 60s Zero-Flag Release .exe Combat Stress
# ---------------------------------------------------------------------------
func _check_f3_directional_collapse_crater_and_60s_stress(duration_sec: float) -> void:
	_log("--- Check F3: Directional Collapse + Crater + %.0fs Full-Campus Combat Stress ---" % duration_sec)
	var player := _get_player()
	var bot_mgr := _get_bot_manager()
	var campus := _get_campus_world()
	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null
	var wm: Variant = player.get("weapon_manager") if is_instance_valid(player) else null
	var sm: Variant = player.get("skill_manager") if is_instance_valid(player) else null
	var gc: Variant = player.get("grapple_controller") if is_instance_valid(player) else null

	# 1) Trigger West directional collapse of yj_west_pavilion cleanly before stress loop!
	_directional_collapses.clear()
	var west_cols: Array[Vector3] = [
		Vector3(-61.4, 2.0, -35.4),
		Vector3(-61.4, 2.0, -29.8),
		Vector3(-61.4, 2.0, -23.6),
	]
	player.call("set_camera_mode", "fps")
	player.call("qa_set_ads", false)
	for col_tgt in west_cols:
		var sp := Vector3(-72.0, 0.2, col_tgt.z)
		var eye_p := sp + Vector3(0.0, 1.62, 0.0)
		var dv := col_tgt - eye_p
		for _shot in range(2):
			if not _directional_collapses.is_empty():
				break
			if is_instance_valid(sm) and sm.has_method("reset_charges"):
				sm.call("reset_charges")
			player.call("teleport_to", sp, _yaw_toward(eye_p, col_tgt), atan2(dv.y, Vector2(dv.x, dv.z).length()))
			player.call("qa_set_skill_equipped", true)
			await _wait_physics_frames(3)
			player.call("qa_fire_once")
			await _wait_physics_frames(22)
		if not _directional_collapses.is_empty():
			break
	player.call("qa_set_skill_equipped", false)
	var collapse_dir: Vector3 = (_directional_collapses[0]["collapse_dir"] as Vector3) if not _directional_collapses.is_empty() else Vector3.ZERO

	# 2) Deploy all 7 active bots across plaza & 一教 and run 60s full combat stress!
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
	var next_magic: float = 4.0
	var next_shot: float = 0.25
	var next_grapple: float = 12.0
	var total_frames: int = 0
	var max_frame_ms: float = 0.0
	var max_orphans: int = base_orphans
	var peak_debris: int = 0
	var peak_vram: float = base_vram_mb
	var magic_idx: int = 0
	var magic_targets: Array[Dictionary] = [
		{"pos": Vector3(12.0, 0.2, -30.0), "look": Vector3(12.0, 5.5, -54.4)},
		{"pos": Vector3(42.0, 0.2, -10.0), "look": Vector3(52.0, 2.0, -22.5)},
		{"pos": Vector3(4.0, 0.2, 24.0), "look": Vector3(-8.0, 0.0, 14.0)},
		{"pos": Vector3(16.0, 0.2, 95.0), "look": Vector3(16.0, 5.5, 126.0)},
		{"pos": Vector3(68.0, 0.2, 22.0), "look": Vector3(89.6, 2.0, 21.6)},
	]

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
				if elapsed >= next_magic:
					next_magic = elapsed + 5.0
					var mt: Dictionary = magic_targets[magic_idx % magic_targets.size()]
					magic_idx += 1
					var bp: Vector3 = mt["pos"]
					var bl: Vector3 = mt["look"]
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
			_log("[F3 t=%4.1fs] avg_fps=%5.1f | VRAM=%5.1fMB | nodes=%d | orphans=%d | debris=%d | destroyed=%d | craters=%d | collapsed_wings=%d" % [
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

	var ok: bool = (
		collapse_dir.x < -0.5
		and avg_fps >= 55.0
		and end_orphans == 0
		and max_orphans == 0
		and (end_nodes - base_nodes) <= 350
		and _ground_craters_emitted >= 5
	)
	_record_check("f3_collapse_craters_and_60s_stress", ok, {
		"collapse_dir": [snappedf(collapse_dir.x, 0.02), snappedf(collapse_dir.y, 0.02), snappedf(collapse_dir.z, 0.02)],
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
		"ground_craters_emitted": _ground_craters_emitted,
	})


# ---------------------------------------------------------------------------
# Release-Safe Helpers
# ---------------------------------------------------------------------------
func _connect_signals() -> void:
	var ge := _events()
	if not is_instance_valid(ge):
		return
	if ge.has_signal("building_collapsed_directional") and not ge.building_collapsed_directional.is_connected(_on_building_collapsed_directional):
		ge.building_collapsed_directional.connect(_on_building_collapsed_directional)
	if ge.has_signal("ground_crater_requested") and not ge.ground_crater_requested.is_connected(_on_ground_crater):
		ge.ground_crater_requested.connect(_on_ground_crater)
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
	if ge.has_signal("building_collapsed_directional") and ge.building_collapsed_directional.is_connected(_on_building_collapsed_directional):
		ge.building_collapsed_directional.disconnect(_on_building_collapsed_directional)
	if ge.has_signal("ground_crater_requested") and ge.ground_crater_requested.is_connected(_on_ground_crater):
		ge.ground_crater_requested.disconnect(_on_ground_crater)
	if ge.has_signal("explosion_requested") and ge.explosion_requested.is_connected(_on_explosion):
		ge.explosion_requested.disconnect(_on_explosion)
	if ge.has_signal("weapon_fired") and ge.weapon_fired.is_connected(_on_weapon_fired):
		ge.weapon_fired.disconnect(_on_weapon_fired)
	if ge.has_signal("actor_killed") and ge.actor_killed.is_connected(_on_actor_killed):
		ge.actor_killed.disconnect(_on_actor_killed)


func _on_building_collapsed_directional(bid: String, wing_id: String, center: Vector3, collapse_dir: Vector3, intensity: float) -> void:
	_directional_collapses.append({"building_id": bid, "wing_id": wing_id, "center": center, "collapse_dir": collapse_dir, "intensity": intensity})


func _on_ground_crater(_c: Vector3, _r: float, _d: float, _s: String) -> void:
	_ground_craters_emitted += 1


func _on_explosion(_p: Vector3, _r: float, _d: float, _i: float, _s: Variant, _w: String) -> void:
	_explosions_seen += 1


func _on_weapon_fired(shooter: Variant, _w: String, _m: Vector3, _h: Vector3, _n: Vector3, _s: String) -> void:
	if is_instance_valid(shooter) and shooter is Node and (shooter as Node).is_in_group("bots"):
		_bot_shots_seen += 1


func _on_actor_killed(_vn: String, _vt: int, _kn: String, _kt: int, _w: String, _hs: bool, _cr: bool) -> void:
	_kills_seen += 1


func _has_node_substr(root: Node, needle: String) -> bool:
	if not is_instance_valid(root):
		return false
	if root.name.find(needle) >= 0:
		return true
	for ch in root.get_children():
		if is_instance_valid(ch) and _has_node_substr(ch, needle):
			return true
	return false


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


func _ensure_qa_camera() -> Camera3D:
	if not is_instance_valid(_qa_camera):
		_qa_camera = Camera3D.new()
		_qa_camera.name = "V4FullCampusQACamera"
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
	print("[V4_FULL_QA] %s" % msg)
	_log_lines.append(msg)


func _write_report_files(report: Dictionary) -> void:
	var json_path: String = _output_dir.path_join("v4_report.json")
	var f := FileAccess.open(json_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, "\t"))
		f.close()
	var log_path: String = _output_dir.path_join("v4_log.txt")
	var lf := FileAccess.open(log_path, FileAccess.WRITE)
	if lf != null:
		lf.store_string("\n".join(_log_lines))
		lf.close()

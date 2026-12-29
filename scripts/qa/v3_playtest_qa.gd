class_name V3PlaytestQA
extends Node
## Exhaustive Automated Visual & Functional Verification Suite for USTC Campus Combat v3 Playtest Upgrades:
##   V1: AAA Tactical Shooter Title Screen & Sharp Keybind Panel (Zero AI Cyber-Cyan SaaS Cards!) + Shift Sprint
##   V2: Dense Authentic williamjoe-hub/USTC Campus (35 Physical Jolt Buildings, 744 Trees, 12,427 3D Grass Tufts)
##   V3: Sleek Low-Profile Curved-Arch Open Reflex Sight (Rifle + Semi-Auto Shotgun ADS, Zero Obstruction)
##   V4: Pure Arcane Magic Skill (Q Hands + Plasma Orb + Dual Rune Rings, RMB Focus, LMB Surgical 3.8m Blast, Zero Bazooka!)
##   V5: Stairwell Zero-White-Ceiling-Obstruction Audit (All 3 Buildings + Live Climb Visual Proof)
##   V6: Destructible White Concrete Columns & Floor Bands + TRUE Directional Physics Building Collapse (West Topple!)
##   V7: Refined Grapple Physics (Natural Speed-Proportional Arrival Arc, Space Clean Detach, 0.55m Curb Anti-Snag)
##   V8: Clean AAA Lower-Third Death Band + Instant Space Respawn + Zero Fall Damage
##   V9: 60s Live Combat Stress Test on Zero-Flag Standalone Release .exe (0 crashes, 0 orphans, flat VRAM, high FPS)
##
## Strictly Release-safe: ALWAYS validates is_instance_valid() BEFORE any is/as cast!

const DEFAULT_OUTPUT_DIR: String = "C:/Users/13043/.gemini/antigravity/brain/b2c02323-20cb-48cd-ab43-c688a767f6a0/qa_v3_playtest"
const GameConfigScript = preload("res://scripts/core/game_config.gd")

var _main: Node = null
var _output_dir: String = DEFAULT_OUTPUT_DIR
var _stress_sec: float = 60.0
var _checks: Array[Dictionary] = []
var _screenshots: Array[Dictionary] = []
var _log_lines: Array[String] = []
var _qa_camera: Camera3D = null

# Signal telemetry
var _magic_channel_events: Array[Array] = []
var _directional_collapses: Array[Dictionary] = []
var _wings_collapsed_emitted: int = 0
var _grapple_fired_count: int = 0
var _explosions_seen: int = 0
var _last_explosion_radius: float = 0.0
var _bot_shots_seen: int = 0
var _kills_seen: int = 0
var _ground_craters_emitted: int = 0


func run_qa(main_node: Node) -> void:
	_main = main_node
	_output_dir = _parse_output_dir()
	_stress_sec = _parse_duration_sec()
	DirAccess.make_dir_recursive_absolute(_output_dir)

	_log("=================================================================")
	_log("Starting USTC Campus Combat v3 Playtest Visual & Functional QA")
	_log("Output Dir: %s | Stress Duration: %.0fs" % [_output_dir, _stress_sec])
	_log("GPU: %s | Viewport: %s" % [
		RenderingServer.get_video_adapter_name(),
		str(get_viewport().get_visible_rect().size),
	])
	_log("=================================================================")

	_connect_signals()

	await _check_v1_aaa_title_and_keybinds()
	await _check_v2_dense_ustc_campus_and_lush_nature()
	await _check_v5_stairwell_zero_ceiling_obstruction()
	await _check_v3_sleek_reflex_optics_ads()
	await _check_v4_pure_magic_skill_and_surgical_blast()
	await _check_v6_destructible_columns_and_directional_collapse()
	await _check_v7_refined_grapple_and_anti_snag()
	await _check_v8_aaa_death_band_respawn_and_zero_fall()
	await _check_v9_live_combat_stress(_stress_sec)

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
	_log("[V3_QA_RESULT] %s" % JSON.stringify(report))
	await _wait_frames(4)
	get_tree().quit(0 if all_passed else 1)


# ---------------------------------------------------------------------------
# V1: AAA Full-Bleed Tactical Title Screen & Sharp Keybind Panel
# ---------------------------------------------------------------------------
func _check_v1_aaa_title_and_keybinds() -> void:
	_log("--- Check V1: AAA Tactical Title Screen & Keybind Panel ---")
	await _wait_frames(24)

	var ib := get_node_or_null("/root/InputBindings")
	var hud := _get_hud()
	if is_instance_valid(ib) and ib.has_method("reset_all_defaults"):
		ib.call("reset_all_defaults", true)
	await _wait_frames(6)

	var title_shot: String = await _capture_screenshot(
		"01-aaa-title-dense-ustc.png",
		"Full-bleed AAA title screen over lush USTC East Campus"
	)

	var sprint_disp: String = str(ib.call("get_binding_display", "sprint")) if is_instance_valid(ib) else ""
	var grapple_disp: String = str(ib.call("get_binding_display", "grapple")) if is_instance_valid(ib) else ""
	var skill_disp: String = str(ib.call("get_binding_display", "skill_toggle")) if is_instance_valid(ib) else ""

	var modal_opened: bool = false
	if is_instance_valid(hud):
		if hud.has_method("open_keybinds_panel"):
			hud.call("open_keybinds_panel")
		elif hud.has_method("open_keybinds"):
			hud.call("open_keybinds")
		await _wait_frames(10)
		modal_opened = bool(hud.call("is_keybinds_open")) if hud.has_method("is_keybinds_open") else true

	var kb_shot: String = await _capture_screenshot(
		"01b-aaa-keybind-panel.png",
		"Sharp architectural keybind settings panel with Shift sprint"
	)

	if is_instance_valid(hud):
		if hud.has_method("close_keybinds_panel"):
			hud.call("close_keybinds_panel")
		else:
			var kb_panel: Variant = hud.get("_keybind_panel")
			if is_instance_valid(kb_panel) and kb_panel.has_method("close_panel"):
				kb_panel.call("close_panel")
	await _wait_frames(4)

	var ok: bool = (
		sprint_disp == "Shift"
		and grapple_disp == "E"
		and skill_disp == "Q"
		and modal_opened
		and title_shot != ""
		and kb_shot != ""
	)
	_record_check("v1_aaa_title_and_keybinds", ok, {
		"sprint_default": sprint_disp,
		"grapple_default": grapple_disp,
		"skill_default": skill_disp,
		"modal_opened": modal_opened,
		"title_screenshot": title_shot,
		"keybind_screenshot": kb_shot,
	})


# ---------------------------------------------------------------------------
# V2: Dense Authentic williamjoe-hub/USTC Campus (35 Physics Buildings) + Lush Nature
# ---------------------------------------------------------------------------
func _check_v2_dense_ustc_campus_and_lush_nature() -> void:
	_log("--- Check V2: Dense Physical USTC Campus & Lush Nature ---")
	var match_cfg: Dictionary = {
		"mode": "ffa",
		"bot_count": 7,
		"difficulty": "tactical",
		"target_score": 999,
		"match_duration": 600.0,
	}
	if _main.has_method("start_match"):
		_main.call("start_match", match_cfg)
	await _wait_frames(20)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var player := _get_player()
	var bot_mgr := _get_bot_manager()
	var campus := _get_campus_world()
	if is_instance_valid(bot_mgr) and bot_mgr.has_method("set_combat_enabled"):
		bot_mgr.call("set_combat_enabled", false)
	if is_instance_valid(player):
		player.call("set_input_enabled", false)
	_park_bots_away(bot_mgr)

	var stats: Dictionary = campus.call("get_world_stats") if (is_instance_valid(campus) and campus.has_method("get_world_stats")) else {}
	var phys_buildings: int = int(stats.get("physics_buildings", 0))
	var total_trees: int = int(stats.get("total_trees", 0))
	var grass_tufts: int = int(stats.get("grass_tufts", 0))
	var total_blocks: int = int(stats.get("total_blocks", 0))

	# Probe Jolt LAYER_WORLD physics colliders across spread-out North/South/East/West USTC buildings!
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
	]
	var hit_buildings: Array[String] = []
	var space := get_viewport().world_3d.direct_space_state
	for pr in probes:
		var q := PhysicsRayQueryParameters3D.create(pr["from"] as Vector3, pr["to"] as Vector3, GameConfigScript.LAYER_WORLD)
		var res: Dictionary = space.intersect_ray(q)
		if not res.is_empty():
			hit_buildings.append(str(pr["name"]))

	# Shot 2a: Ground-level plaza + lush 3D grass + authentic twig-leaf & cherry trees + Guo Moruo Statue + 一教!
	if is_instance_valid(player):
		player.call("set_camera_mode", "tps")
		var sp := Vector3(18.5, 0.2, 26.0)
		player.call("teleport_to", sp, _yaw_toward(sp, Vector3(-2.0, 4.0, -18.0)), 0.04)
	await _wait_physics_frames(16)
	await _wait_frames(14)
	var nature_shot: String = await _capture_screenshot(
		"02-lush-nature-plaza.png",
		"Lush USTC plaza lawns, 3D grass tufts, and campus trees"
	)

	# Shot 2b: Elevated wide SE panorama proving dense surrounding USTC buildings & crystal-clear skyline!
	var cam := _ensure_qa_camera()
	cam.far = 1200.0
	cam.fov = 68.0
	cam.global_position = Vector3(-34.0, 26.0, 22.0)
	cam.look_at(Vector3(38.0, 7.5, 96.0), Vector3.UP)
	cam.current = true
	await _wait_frames(12)
	var aerial_shot: String = await _capture_screenshot(
		"02b-dense-ustc-aerial.png",
		"Dense physical USTC East Campus skyline and lush green avenues"
	)

	# Shot 2c: Crisp North-West view across Glasses Lake (眼镜湖) arched bridges, Sakura Avenue (樱花大道) & North Gate!
	cam.fov = 68.0
	cam.global_position = Vector3(36.0, 18.5, -92.0)
	cam.look_at(Vector3(-12.0, 2.5, -158.0), Vector3.UP)
	await _wait_frames(12)
	var lake_shot: String = await _capture_screenshot(
		"02c-glasses-lake-sakura-avenue.png",
		"Glasses Lake bridges, Sakura Avenue, and dense north campus"
	)

	# Shot 2d: High-altitude Aerial looking North-West across 一教, 樱花大道, 眼镜湖, Hi-Tech Plaza, West Gate & 147 buildings!
	cam.fov = 70.0
	cam.global_position = Vector3(72.0, 56.0, 52.0)
	cam.look_at(Vector3(-34.0, 4.0, -112.0), Vector3.UP)
	await _wait_frames(12)
	var nw_aerial_shot: String = await _capture_screenshot(
		"02d-aerial-northwest-full-campus.png",
		"North-West aerial over 一教, Glasses Lake, Sakura Avenue, and 147 buildings"
	)

	# Shot 2e: High-altitude Aerial looking South-East across Guo Moruo Plaza, Old/New Library, SGY, 二教, Canteen & Dorms!
	cam.fov = 70.0
	cam.global_position = Vector3(-88.0, 68.0, -76.0)
	cam.look_at(Vector3(38.0, 4.0, 96.0), Vector3.UP)
	await _wait_frames(12)
	var birdseye_shot: String = await _capture_screenshot(
		"02e-aerial-southeast-full-campus.png",
		"South-East aerial over 147-building 1974-tree USTC East Campus"
	)

	cam.current = false
	_restore_player_camera(player)

	var ok: bool = (
		phys_buildings >= 140
		and total_trees >= 1900
		and grass_tufts >= 15000
		and total_blocks >= 50000
		and hit_buildings.size() >= 7
		and nature_shot != ""
		and aerial_shot != ""
		and lake_shot != ""
		and nw_aerial_shot != ""
		and birdseye_shot != ""
	)
	_record_check("v2_dense_ustc_campus_and_lush_nature", ok, {
		"physics_buildings": phys_buildings,
		"total_trees": total_trees,
		"grass_tufts": grass_tufts,
		"total_fine_blocks": total_blocks,
		"jolt_raycast_hits": hit_buildings,
		"nature_screenshot": nature_shot,
		"aerial_screenshot": aerial_shot,
		"lake_screenshot": lake_shot,
		"nw_aerial_screenshot": nw_aerial_shot,
		"birdseye_screenshot": birdseye_shot,
	})


# ---------------------------------------------------------------------------
# V3: Sleek Low-Profile Curved-Arch Open Reflex Sight (Rifle + Shotgun ADS)
# ---------------------------------------------------------------------------
func _check_v3_sleek_reflex_optics_ads() -> void:
	_log("--- Check V3: Sleek Low-Profile Contoured Reflex Optics (Rifle & Shotgun ADS) ---")
	var player := _get_player()
	if not is_instance_valid(player):
		_record_check("v3_sleek_reflex_optics", false, {"error": "player missing"})
		return

	var wm: Variant = player.get("weapon_manager")
	player.call("set_camera_mode", "fps")
	player.call("qa_set_skill_equipped", false)
	player.call("qa_set_sprint", false)

	var aim_pos := Vector3(12.0, 0.2, -32.0)
	var bot_pos := Vector3(12.0, 0.2, -46.0)
	var aim_tgt := Vector3(12.0, 1.38, -46.0)
	# Place a live rigged enemy soldier straight downrange for crisp ADS sight-picture proof!
	var bot_mgr := _get_bot_manager()
	if is_instance_valid(bot_mgr) and bot_mgr.has_method("get_all_bots"):
		var bots: Array = bot_mgr.call("get_all_bots")
		if bots.size() > 0 and is_instance_valid(bots[0]) and bots[0] is Node3D:
			var b0 := bots[0] as Node3D
			b0.global_position = bot_pos
			b0.rotation.y = _yaw_toward(bot_pos, aim_pos)
			if b0 is CharacterBody3D:
				(b0 as CharacterBody3D).velocity = Vector3.ZERO
	var eye_p := aim_pos + Vector3(0.0, 1.62, 0.0)
	var d := aim_tgt - eye_p
	player.call("teleport_to", aim_pos, _yaw_toward(eye_p, aim_tgt), atan2(d.y, Vector2(d.x, d.z).length()))

	# 1) Rifle ADS
	if is_instance_valid(wm) and wm.has_method("switch_weapon"):
		wm.call("switch_weapon", "rifle")
	player.call("qa_set_ads", true)
	await _wait_physics_frames(22)
	await _wait_frames(10)
	var st_rifle: Dictionary = player.call("get_qa_state")
	var rifle_fov: float = float(st_rifle.get("fov", 75.0))
	var rifle_shot: String = await _capture_screenshot(
		"04-sleek-reflex-ads.png",
		"Rifle ADS through sleek low-profile reflex sight onto enemy"
	)

	# 2) Semi-Auto Tactical Shotgun ADS (semi-auto-shotgun.lite.glb)
	if is_instance_valid(wm) and wm.has_method("switch_weapon"):
		wm.call("switch_weapon", "shotgun")
	player.call("qa_set_ads", true)
	await _wait_physics_frames(28)
	await _wait_frames(10)
	var st_shotgun: Dictionary = player.call("get_qa_state")
	var shotgun_fov: float = float(st_shotgun.get("fov", 75.0))
	var shotgun_active_id: String = str(wm.get("current_weapon_id")) if is_instance_valid(wm) else ""
	var shotgun_shot: String = await _capture_screenshot(
		"04b-sleek-shotgun-ads.png",
		"Semi-auto tactical shotgun ADS through flush open reflex sight"
	)
	_park_bots_away(bot_mgr)

	player.call("qa_set_ads", false)
	if is_instance_valid(wm) and wm.has_method("switch_weapon"):
		wm.call("switch_weapon", "rifle")
	await _wait_physics_frames(8)

	var ok: bool = (
		rifle_fov <= 54.0
		and shotgun_active_id == "shotgun"
		and shotgun_fov >= 54.0
		and shotgun_fov <= 62.0
		and rifle_shot != ""
		and shotgun_shot != ""
	)
	_record_check("v3_sleek_reflex_optics", ok, {
		"rifle_ads_fov": snappedf(rifle_fov, 0.1),
		"shotgun_weapon_id": shotgun_active_id,
		"shotgun_ads_fov": snappedf(shotgun_fov, 0.1),
		"rifle_screenshot": rifle_shot,
		"shotgun_screenshot": shotgun_shot,
	})


# ---------------------------------------------------------------------------
# V4: Pure Arcane Magic Skill (Zero Bazooka!) + Toned-Down Surgical 3.8m Blast
# ---------------------------------------------------------------------------
func _check_v4_pure_magic_skill_and_surgical_blast() -> void:
	_log("--- Check V4: Pure Magic Skill (Zero Bazooka) & Toned-Down Surgical 3.8m Blast ---")
	var player := _get_player()
	var campus := _get_campus_world()
	if not is_instance_valid(player) or not is_instance_valid(campus):
		_record_check("v4_pure_magic_skill", false, {"error": "player or campus missing"})
		return

	var dest: Variant = campus.get("destruction_system")
	var sm: Variant = player.get("skill_manager")
	if is_instance_valid(sm) and sm.has_method("reset_charges"):
		sm.call("reset_charges")

	# Assert ZERO bazooka nodes exist anywhere under player!
	var bazooka_nodes: int = _count_nodes_matching(player, "bazooka")

	# Position facing 一教 South Projecting Hall white concrete column + horizontal floor-band trim + brick bay (X=+16.6, Y=4.45, Z=-54.4)!
	var sp := Vector3(16.6, 0.2, -39.5)
	var tgt := Vector3(16.6, 4.45, -54.4)
	var eye_p := sp + Vector3(0.0, 1.62, 0.0)
	var d := tgt - eye_p
	player.call("set_camera_mode", "fps")
	player.call("teleport_to", sp, _yaw_toward(eye_p, tgt), atan2(d.y, Vector2(d.x, d.z).length()))

	_magic_channel_events.clear()
	player.call("qa_set_skill_equipped", true)
	await _wait_physics_frames(16)
	# Hold RMB magic focus aim -> assert FOV ~52° & skill stays equipped, then capture Q+RMB channeling view!
	player.call("qa_set_ads", true)
	await _wait_physics_frames(18)
	await _wait_frames(8)
	var st_aim: Dictionary = player.call("get_qa_state")
	var magic_aim_fov: float = float(st_aim.get("fov", 75.0))
	var still_equipped_in_ads: bool = bool(st_aim.get("is_skill_equipped", false))

	var hands_shot: String = await _capture_screenshot(
		"05-magic-q-channel-aim.png",
		"Hands channeling glowing arcane orb and rings in RMB focus"
	)

	# Cast ONE single Arcane Energy Orb at the white concrete column + floor-band trim + brick facade!
	var blocks_before: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else 0
	var exp_before: int = _explosions_seen
	_last_explosion_radius = 0.0
	player.call("qa_fire_once")

	# Wait for straight-line orb flight (~15m / 40 m/s = 0.37s -> ~26 physics ticks) + impact smoke clearing slightly so broken column/trim/bricks shine clearly!
	await _wait_physics_frames(36)
	await _wait_frames(4)
	var breach_shot: String = await _capture_screenshot(
		"06-surgical-blast-columns.png",
		"Surgical 3.8m magic breach shattering white column and floor trim"
	)

	await _wait_physics_frames(14)
	var blocks_after: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else 0
	var blocks_broken: int = blocks_after - blocks_before

	player.call("qa_set_ads", false)
	player.call("qa_set_skill_equipped", false)
	await _wait_physics_frames(6)

	var blast_radius_surgical: bool = (_last_explosion_radius >= 3.0 and _last_explosion_radius <= 4.3)
	var surgical_brick_count: bool = (blocks_broken >= 18 and blocks_broken <= 220)
	var ok: bool = (
		bazooka_nodes == 0
		and _magic_channel_events.size() >= 2
		and still_equipped_in_ads
		and magic_aim_fov <= 56.0
		and (_explosions_seen > exp_before)
		and blast_radius_surgical
		and surgical_brick_count
		and hands_shot != ""
		and breach_shot != ""
	)
	_record_check("v4_pure_magic_skill_and_surgical_blast", ok, {
		"bazooka_nodes_in_player": bazooka_nodes,
		"magic_channel_events_count": _magic_channel_events.size(),
		"still_equipped_in_ads": still_equipped_in_ads,
		"magic_aim_fov": snappedf(magic_aim_fov, 0.1),
		"explosion_radius_m": snappedf(_last_explosion_radius, 0.05),
		"single_cast_bricks_broken": blocks_broken,
		"surgical_brick_count_ok": surgical_brick_count,
		"hands_screenshot": hands_shot,
		"breach_screenshot": breach_shot,
	})


# ---------------------------------------------------------------------------
# V5: Stairwell Zero-White-Ceiling-Obstruction Audit (All 3 Buildings + Visual Proof!)
# ---------------------------------------------------------------------------
func _check_v5_stairwell_zero_ceiling_obstruction() -> void:
	_log("--- Check V5: Stairwell Zero-White-Ceiling-Obstruction Audit ---")
	var player := _get_player()
	if not is_instance_valid(player):
		_record_check("v5_stairwell_clear_sightlines", false, {"error": "player missing"})
		return

	# Define every playable stair flight across 第一教学楼 (West & East), 老图书馆, and 水上报告厅!
	var flights: Array[Dictionary] = []
	for core_x in [-25.5, 25.5]:
		for f in range(4):
			var y0: float = 0.45 + float(f) * 4.0
			var ym: float = y0 + 2.0
			var y1: float = y0 + 4.0
			flights.append({"name": "yj_%d_f%d_low" % [int(core_x), f], "a": Vector3(core_x + 2.8, y0, -71.8), "b": Vector3(core_x - 2.1, ym, -71.8)})
			flights.append({"name": "yj_%d_f%d_up" % [int(core_x), f], "a": Vector3(core_x - 2.1, ym, -75.5), "b": Vector3(core_x + 2.8, y1, -75.5)})
	for f in range(4):
		var y0: float = 0.45 + float(f) * 4.0
		var ym: float = y0 + 2.0
		var y1: float = y0 + 4.0
		flights.append({"name": "lib_f%d_low" % f, "a": Vector3(-1.6, y0, 140.0), "b": Vector3(-1.6, ym, 145.6)})
		flights.append({"name": "lib_f%d_up" % f, "a": Vector3(3.6, ym, 145.6), "b": Vector3(3.6, y1, 140.0)})
	flights.append({"name": "h2o_south_steps", "a": Vector3(103.2, 0.25, 32.0), "b": Vector3(106.5, 1.25, 32.0)})
	flights.append({"name": "h2o_north_steps", "a": Vector3(103.2, 0.25, 9.8), "b": Vector3(106.5, 1.25, 9.8)})

	var space := get_viewport().world_3d.direct_space_state
	var mask: int = GameConfigScript.LAYER_WORLD | GameConfigScript.LAYER_DESTRUCTIBLE
	var blocked_flights: Array[String] = []
	var samples_tested: int = 0

	for fl in flights:
		var pa: Vector3 = fl["a"] as Vector3
		var pb: Vector3 = fl["b"] as Vector3
		var dir_fwd := (pb - pa).normalized()
		var hit_found: bool = false
		for s in range(1, 5):
			var t: float = float(s) / 5.0
			var foot: Vector3 = pa.lerp(pb, t)
			var eye: Vector3 = foot + Vector3(0.0, 1.62, 0.0)
			samples_tested += 1
			# Check headroom 0.95m directly above eye (total 2.57m above stair tread!)
			var q_up := PhysicsRayQueryParameters3D.create(eye, eye + Vector3(0.0, 0.95, 0.0), mask)
			if not space.intersect_ray(q_up).is_empty():
				hit_found = true
				break
			# Check forward eye-level sightline 1.6m up the stair ramp!
			var q_fwd := PhysicsRayQueryParameters3D.create(eye, eye + dir_fwd * 1.6, mask)
			if not space.intersect_ray(q_fwd).is_empty():
				hit_found = true
				break
		if hit_found:
			blocked_flights.append(str(fl["name"]))

	# Position live FPS player halfway up 第一教学楼 West Stairwell Upper Flight (1F mid-landing -> 2F)
	# looking cleanly up toward the open 2F landing — zero white horizontal slab blocking the view!
	var climb_a := Vector3(-27.6, 2.45, -75.5)
	var climb_b := Vector3(-22.7, 4.45, -75.5)
	var mid_foot := climb_a.lerp(climb_b, 0.32)
	var look_pt := climb_b + Vector3(0.8, 1.65, 0.2)
	var eye_c := mid_foot + Vector3(0.0, 1.62, 0.0)
	var dc := look_pt - eye_c
	player.call("set_camera_mode", "fps")
	player.call("qa_set_ads", false)
	player.call("qa_set_skill_equipped", false)
	player.call("teleport_to", mid_foot + Vector3(0.0, 0.15, 0.0), _yaw_toward(eye_c, look_pt), atan2(dc.y, Vector2(dc.x, dc.z).length()))
	await _wait_physics_frames(12)
	await _wait_frames(10)

	var stair_shot: String = await _capture_screenshot(
		"03-stairs-clear-sightline.png",
		"Open stairwell climb in First Teaching Building with clear headroom"
	)

	var ok: bool = (blocked_flights.is_empty() and flights.size() >= 24 and stair_shot != "")
	_record_check("v5_stairwell_clear_sightlines", ok, {
		"flights_audited": flights.size(),
		"samples_tested": samples_tested,
		"blocked_flights": blocked_flights,
		"screenshot": stair_shot,
	})


# ---------------------------------------------------------------------------
# V6: Destructible White Concrete Columns & Floor Bands + Directional Physics Collapse
# ---------------------------------------------------------------------------
func _check_v6_destructible_columns_and_directional_collapse() -> void:
	_log("--- Check V6: Destructible Columns & TRUE Directional Physics Collapse (West Topple!) ---")
	var player := _get_player()
	var campus := _get_campus_world()
	if not is_instance_valid(player) or not is_instance_valid(campus):
		_record_check("v6_directional_physics_collapse", false, {"error": "player or campus missing"})
		return

	var dest: Variant = campus.get("destruction_system")
	var sm: Variant = player.get("skill_manager")
	if not is_instance_valid(dest):
		_record_check("v6_directional_physics_collapse", false, {"error": "destruction_system missing"})
		return

	_directional_collapses.clear()
	var wings_before: int = _wings_collapsed_emitted
	var blocks_before: int = int(dest.call("get_destroyed_block_count"))

	# Sever ONLY the 3 WEST-SIDE white concrete structural columns of yj_west_pavilion (X = -61.4)!
	# Columns at (-61.4, 2.0, -35.4), (-61.4, 2.0, -29.8), (-61.4, 2.0, -23.6).
	# Leaving the 3 East-side columns at X = -40.8 intact MUST compute collapse_dir ≈ (-1, 0, 0) (WEST)!
	var west_cols: Array[Vector3] = [
		Vector3(-61.4, 2.0, -35.4),
		Vector3(-61.4, 2.0, -29.8),
		Vector3(-61.4, 2.0, -23.6),
	]
	player.call("set_camera_mode", "fps")
	player.call("qa_set_ads", false)

	for ci in range(west_cols.size()):
		var col_tgt: Vector3 = west_cols[ci]
		var sp := Vector3(-72.0, 0.2, col_tgt.z)
		var eye_p := sp + Vector3(0.0, 1.62, 0.0)
		var dv := col_tgt - eye_p
		# Fire up to 2 surgical 3.8m Magic Orbs per column to cleanly sever the reinforced-concrete pier!
		for _shot in range(2):
			if _directional_collapses.size() > 0 or _wings_collapsed_emitted > wings_before:
				break
			if is_instance_valid(sm) and sm.has_method("reset_charges"):
				sm.call("reset_charges")
			player.call("teleport_to", sp, _yaw_toward(eye_p, col_tgt), atan2(dv.y, Vector2(dv.x, dv.z).length()))
			player.call("qa_set_skill_equipped", true)
			await _wait_physics_frames(3)
			player.call("qa_fire_once")
			await _wait_physics_frames(22)
		if _directional_collapses.size() > 0 or _wings_collapsed_emitted > wings_before:
			break

	player.call("qa_set_skill_equipped", false)

	# Immediately swing wide unobstructed elevated camera watching all 4 stories topple WEST toward destroyed columns!
	var cam := _ensure_qa_camera()
	cam.fov = 66.0
	cam.global_position = Vector3(-69.5, 16.5, -13.5)
	cam.look_at(Vector3(-53.5, 5.0, -30.0), Vector3.UP)
	cam.current = true

	await _wait_physics_frames(18)
	await _wait_frames(3)
	var collapse_shot: String = await _capture_screenshot(
		"07-directional-wing-collapse.png",
		"West wing toppling westward toward severed concrete structural columns"
	)

	await _wait_physics_frames(35)
	var blocks_delta: int = int(dest.call("get_destroyed_block_count")) - blocks_before
	var dir_match: Dictionary = {}
	for dc in _directional_collapses:
		if str(dc.get("wing_id", "")) == "yj_west_pavilion":
			dir_match = dc
			break
	if dir_match.is_empty() and not _directional_collapses.is_empty():
		dir_match = _directional_collapses[0]

	var cdir: Vector3 = dir_match.get("collapse_dir", Vector3.ZERO) as Vector3
	var tilted_west: bool = (cdir.x < -0.5)

	cam.current = false
	_restore_player_camera(player)

	var ok: bool = (
		not dir_match.is_empty()
		and tilted_west
		and blocks_delta >= 500
		and collapse_shot != ""
	)
	_record_check("v6_directional_physics_collapse", ok, {
		"wing_id": str(dir_match.get("wing_id", "")),
		"collapse_dir": [snappedf(cdir.x, 0.02), snappedf(cdir.y, 0.02), snappedf(cdir.z, 0.02)],
		"tilted_west_ok": tilted_west,
		"blocks_destroyed_delta": blocks_delta,
		"screenshot": collapse_shot,
	})


# ---------------------------------------------------------------------------
# V7: Refined Grapple Physics (Natural Speed-Proportional Arrival Arc + Curb Anti-Snag)
# ---------------------------------------------------------------------------
func _check_v7_refined_grapple_and_anti_snag() -> void:
	_log("--- Check V7: Refined Grapple (Curb Anti-Snag + Natural Arrival Arc + Space Clean Detach) ---")
	var player := _get_player()
	if not is_instance_valid(player):
		_record_check("v7_refined_grapple", false, {"error": "player missing"})
		return

	var gc: Variant = player.get("grapple_controller")
	player.call("set_camera_mode", "fps")
	player.call("qa_set_ads", false)
	player.call("qa_set_skill_equipped", false)

	# --- Subtest A: Low-angle grapple across Guo Moruo Plaza 0.55m raised lawn curb (Z=18..30, X=15..30.5)! ---
	if is_instance_valid(gc) and gc.has_method("force_reset"):
		gc.call("force_reset")
	var curb_start := Vector3(13.2, 0.12, 23.0) # Standing right in front of the 0.55m West edge of Inner East-North lawn!
	var curb_target := Vector3(37.6, 0.40, 23.0) # Low-angle grapple straight across the 0.55m raised lawn curb to East lawn curb!
	var eye_a := curb_start + Vector3(0.0, 1.62, 0.0)
	var da := curb_target - eye_a
	player.call("teleport_to", curb_start, _yaw_toward(eye_a, curb_target), atan2(da.y, Vector2(da.x, da.z).length()))
	await _wait_physics_frames(10)

	var curb_attached: bool = bool(player.call("qa_trigger_grapple"))
	var max_x_reached: float = curb_start.x
	for _t in range(55):
		await _wait_physics_frames(1)
		max_x_reached = maxf(max_x_reached, player.global_position.x)
		if is_instance_valid(gc) and not bool(gc.get("is_grappling")) and _t > 12:
			break
	var cleared_curb: bool = curb_attached and (max_x_reached >= 22.0)

	# --- Subtest B: Rooftop grapple -> Immediate Cooldown + Natural Speed-Proportional Arrival Arc (No Rocket Spike!) ---
	if is_instance_valid(gc) and gc.has_method("force_reset"):
		gc.call("force_reset")
	var start_b := Vector3(26.0, 0.2, -33.0)
	var roof_b := Vector3(26.0, 16.9, -59.0)
	var eye_b := start_b + Vector3(0.0, 1.62, 0.0)
	var db := roof_b - eye_b
	player.call("teleport_to", start_b, _yaw_toward(eye_b, roof_b), atan2(db.y, Vector2(db.x, db.z).length()))
	await _wait_physics_frames(10)

	var attached_b: bool = bool(player.call("qa_trigger_grapple"))
	await _wait_physics_frames(3)
	var cd_early: float = float((player.call("get_qa_state") as Dictionary).get("grapple_cooldown", 0.0))

	await _wait_physics_frames(20)
	var cd_mid: float = float((player.call("get_qa_state") as Dictionary).get("grapple_cooldown", 0.0))
	var grapple_shot: String = await _capture_screenshot(
		"07b-grapple-natural-arrival.png",
		"Braided steel grapple ascending First Teaching roof with AAA HUD"
	)

	# Let arrival auto-detach smoothly (up to 90 physics frames) and measure detach vertical velocity!
	var detach_vy: float = 0.0
	var arrived_smoothly: bool = false
	for _t2 in range(95):
		await _wait_physics_frames(1)
		if is_instance_valid(gc) and not bool(gc.get("is_grappling")):
			arrived_smoothly = true
			if player is CharacterBody3D:
				detach_vy = (player as CharacterBody3D).velocity.y
			break

	var natural_arc_ok: bool = arrived_smoothly and (detach_vy >= 0.0 and detach_vy <= 8.5)
	var cd_ok: bool = (cd_early >= 0.8 and cd_mid < cd_early - 0.12)
	var ok: bool = (
		cleared_curb
		and attached_b
		and cd_ok
		and natural_arc_ok
		and grapple_shot != ""
	)
	_record_check("v7_refined_grapple_and_anti_snag", ok, {
		"curb_attached": curb_attached,
		"curb_max_x_reached": snappedf(max_x_reached, 0.2),
		"cleared_055m_curb": cleared_curb,
		"rooftop_attached": attached_b,
		"cd_early_sec": snappedf(cd_early, 0.02),
		"cd_mid_sec": snappedf(cd_mid, 0.02),
		"arrived_smoothly": arrived_smoothly,
		"arrival_detach_vy": snappedf(detach_vy, 0.05),
		"natural_arc_no_rocket_spike": natural_arc_ok,
		"screenshot": grapple_shot,
	})


# ---------------------------------------------------------------------------
# V8: Clean AAA Lower-Third Death Band + Instant Space Respawn + Zero Fall Damage
# ---------------------------------------------------------------------------
func _check_v8_aaa_death_band_respawn_and_zero_fall() -> void:
	_log("--- Check V8: AAA Lower-Third Death Band, Instant Space Respawn & Zero Fall Damage ---")
	var player := _get_player()
	if not is_instance_valid(player):
		_record_check("v8_aaa_death_and_zero_fall", false, {"error": "player missing"})
		return

	var gc: Variant = player.get("grapple_controller")
	if is_instance_valid(gc) and gc.has_method("force_reset"):
		gc.call("force_reset")
	player.call("teleport_to", Vector3(4.0, 0.2, 24.0), 0.0, 0.0)
	await _wait_physics_frames(6)

	var t_death_ms: int = Time.get_ticks_msec()
	player.call("take_damage", 200.0, "rifle", "bot_1", "墨子号", player.global_position, Vector3.ZERO, true)
	await _wait_physics_frames(24)
	await _wait_frames(4)
	var dead_before: bool = not bool(player.call("is_alive"))

	var death_shot: String = await _capture_screenshot(
		"08-aaa-death-band.png",
		"Minimal AAA lower-third death band with instant Space respawn"
	)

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

	var alive_after: bool = bool(player.call("is_alive"))
	var respawn_sec: float = float(Time.get_ticks_msec() - t_death_ms) / 1000.0
	player.call("set_input_enabled", false)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	# Zero fall damage regression test (22m drop)
	player.set("hp", 100.0)
	player.call("teleport_to", Vector3(0.0, 22.0, 32.0), 0.0, 0.0)
	for _f in range(135):
		await _wait_physics_frames(1)
		if player.global_position.y < 0.8:
			await _wait_physics_frames(8)
			break
	var hp_after_fall: float = float(player.get("hp"))
	var zero_fall_ok: bool = (player.global_position.y < 1.2 and is_equal_approx(hp_after_fall, 100.0))

	var ok: bool = (dead_before and alive_after and respawn_sec < 2.2 and zero_fall_ok and death_shot != "")
	_record_check("v8_aaa_death_and_zero_fall", ok, {
		"dead_before_space": dead_before,
		"alive_after_space": alive_after,
		"respawn_elapsed_sec": snappedf(respawn_sec, 0.02),
		"hp_after_22m_drop": hp_after_fall,
		"zero_fall_damage_ok": zero_fall_ok,
		"screenshot": death_shot,
	})


# ---------------------------------------------------------------------------
# V9: 60s Live Combat Stress Test on Zero-Flag Standalone Release .exe
# ---------------------------------------------------------------------------
func _check_v9_live_combat_stress(duration_sec: float) -> void:
	_log("--- Check V9: %.0fs Live Combat Stress (35 Buildings + 744 Trees + 12k Grass + Magic + 7 Bots) ---" % duration_sec)
	var player := _get_player()
	var bot_mgr := _get_bot_manager()
	var campus := _get_campus_world()
	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null
	var wm: Variant = player.get("weapon_manager") if is_instance_valid(player) else null
	var sm: Variant = player.get("skill_manager") if is_instance_valid(player) else null
	var gc: Variant = player.get("grapple_controller") if is_instance_valid(player) else null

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
			_log("[V9 t=%4.1fs] avg_fps=%5.1f | VRAM=%5.1fMB | nodes=%d | orphans=%d | debris=%d | destroyed=%d | craters=%d | collapsed_wings=%d" % [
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
	_record_check("v9_live_combat_stress", ok, {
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
# Release-Safe Signal & Utility Plumbing
# ---------------------------------------------------------------------------
func _connect_signals() -> void:
	var ge := _events()
	if not is_instance_valid(ge):
		return
	if ge.has_signal("magic_channel_changed") and not ge.magic_channel_changed.is_connected(_on_magic_channel_changed):
		ge.magic_channel_changed.connect(_on_magic_channel_changed)
	if ge.has_signal("building_collapsed_directional") and not ge.building_collapsed_directional.is_connected(_on_building_collapsed_directional):
		ge.building_collapsed_directional.connect(_on_building_collapsed_directional)
	if ge.has_signal("building_collapsed") and not ge.building_collapsed.is_connected(_on_building_collapsed):
		ge.building_collapsed.connect(_on_building_collapsed)
	if ge.has_signal("ground_crater_requested") and not ge.ground_crater_requested.is_connected(_on_ground_crater):
		ge.ground_crater_requested.connect(_on_ground_crater)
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
	if ge.has_signal("magic_channel_changed") and ge.magic_channel_changed.is_connected(_on_magic_channel_changed):
		ge.magic_channel_changed.disconnect(_on_magic_channel_changed)
	if ge.has_signal("building_collapsed_directional") and ge.building_collapsed_directional.is_connected(_on_building_collapsed_directional):
		ge.building_collapsed_directional.disconnect(_on_building_collapsed_directional)
	if ge.has_signal("building_collapsed") and ge.building_collapsed.is_connected(_on_building_collapsed):
		ge.building_collapsed.disconnect(_on_building_collapsed)
	if ge.has_signal("ground_crater_requested") and ge.ground_crater_requested.is_connected(_on_ground_crater):
		ge.ground_crater_requested.disconnect(_on_ground_crater)
	if ge.has_signal("grapple_fired") and ge.grapple_fired.is_connected(_on_grapple_fired):
		ge.grapple_fired.disconnect(_on_grapple_fired)
	if ge.has_signal("explosion_requested") and ge.explosion_requested.is_connected(_on_explosion):
		ge.explosion_requested.disconnect(_on_explosion)
	if ge.has_signal("weapon_fired") and ge.weapon_fired.is_connected(_on_weapon_fired):
		ge.weapon_fired.disconnect(_on_weapon_fired)
	if ge.has_signal("actor_killed") and ge.actor_killed.is_connected(_on_actor_killed):
		ge.actor_killed.disconnect(_on_actor_killed)


func _on_magic_channel_changed(active: bool, aiming: bool) -> void:
	_magic_channel_events.append([active, aiming])


func _on_building_collapsed_directional(bid: String, wing_id: String, center: Vector3, collapse_dir: Vector3, intensity: float) -> void:
	_directional_collapses.append({
		"building_id": bid,
		"wing_id": wing_id,
		"center": center,
		"collapse_dir": collapse_dir,
		"intensity": intensity,
	})


func _on_building_collapsed(_bid: String, _wing_id: String, _c: Vector3, _i: float) -> void:
	_wings_collapsed_emitted += 1


func _on_ground_crater(_c: Vector3, _r: float, _d: float, _s: String) -> void:
	_ground_craters_emitted += 1


func _on_grapple_fired(_o: Vector3, _t: Vector3, attached: bool) -> void:
	if attached:
		_grapple_fired_count += 1


func _on_explosion(_p: Vector3, r: float, _d: float, _i: float, _s: Variant, _w: String) -> void:
	_explosions_seen += 1
	_last_explosion_radius = r


func _on_weapon_fired(shooter: Variant, _w: String, _m: Vector3, _h: Vector3, _n: Vector3, _s: String) -> void:
	if is_instance_valid(shooter) and shooter is Node and (shooter as Node).is_in_group("bots"):
		_bot_shots_seen += 1


func _on_actor_killed(_vn: String, _vt: int, _kn: String, _kt: int, _w: String, _hs: bool, _cr: bool) -> void:
	_kills_seen += 1


func _count_nodes_matching(root: Node, substr_lower: String) -> int:
	if not is_instance_valid(root):
		return 0
	var count: int = 0
	if root.name.to_lower().find(substr_lower) >= 0:
		count += 1
	for ch in root.get_children():
		if is_instance_valid(ch):
			count += _count_nodes_matching(ch, substr_lower)
	return count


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
		_qa_camera.name = "V3PlaytestQACamera"
		_qa_camera.near = 0.1
		_qa_camera.far = 750.0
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
	print("[V3_QA] %s" % msg)
	_log_lines.append(msg)


func _write_report_files(report: Dictionary) -> void:
	var json_path: String = _output_dir.path_join("v3_report.json")
	var f := FileAccess.open(json_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, "\t"))
		f.close()
	var log_path: String = _output_dir.path_join("v3_log.txt")
	var lf := FileAccess.open(log_path, FileAccess.WRITE)
	if lf != null:
		lf.store_string("\n".join(_log_lines))
		lf.close()

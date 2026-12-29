extends Node
## Exhaustive v5 Visual, Ground Material, Destructibility, Hero #4 (少年班学院), 1958 Café,
## PvZ:GW Multi-Skill UI & 60s Zero-Flag Isolated Release .exe Stress Suite (#159).
## Intentionally omits `class_name` so it executes dynamically inside an already-exported PCK!

const DEFAULT_OUTPUT_DIR: String = "C:/Users/13043/.gemini/antigravity/brain/b2c02323-20cb-48cd-ab43-c688a767f6a0/qa_v5_audit"
const GameConfigScript = preload("res://scripts/core/game_config.gd")

var _main: Node = null
var _output_dir: String = DEFAULT_OUTPUT_DIR
var _stress_sec: float = 60.0
var _checks: Array[Dictionary] = []
var _screenshots: Array[Dictionary] = []
var _log_lines: Array[String] = []
var _qa_camera: Camera3D = null

var _directional_collapses: Array[Dictionary] = []
var _wings_collapsed_emitted: int = 0
var _explosions_seen: int = 0
var _ground_craters_emitted: int = 0
var _bot_shots_seen: int = 0
var _kills_seen: int = 0
var _damage_events_seen: int = 0
var _reactive_spall_ok: bool = false


func run_qa(main_node: Node) -> void:
	_main = main_node
	_output_dir = _parse_output_dir()
	_stress_sec = _parse_duration_sec()
	DirAccess.make_dir_recursive_absolute(_output_dir)

	_log("=================================================================")
	_log("Starting USTC Campus Combat v5 Visual & Destructibility Audit (#159)")
	_log("Output Dir: %s | Stress Duration: %.0fs" % [_output_dir, _stress_sec])
	_log("GPU: %s | Viewport: %s" % [
		RenderingServer.get_video_adapter_name(),
		str(get_viewport().get_visible_rect().size),
	])
	_log("=================================================================")

	_connect_signals()

	await _check_1_title_pvzgw_loadout_and_inventory()
	await _check_2_five_surface_campus_ground()
	await _check_3_floor_divider_vertical_hole()
	await _check_4_cafe_1958_enterable_destruct_and_collapse()
	await _check_5_sgy_hero4_3d_building_and_collapse()
	await _check_7_pvzgw_magic_state()
	await _check_6_pvzgw_hud_combat_vanquish_and_damage_numbers()
	await _check_8_60s_isolated_exe_stress(_stress_sec)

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
	_log("[V5_AUDIT_RESULT] %s" % JSON.stringify(report))
	await _wait_frames(4)
	get_tree().quit(0 if all_passed else 1)


# ---------------------------------------------------------------------------
# Check 1: Title Screen with PvZ:GW 3-Slot Loadout Preview & Full Inventory
# ---------------------------------------------------------------------------
func _check_1_title_pvzgw_loadout_and_inventory() -> void:
	_log("--- Check 1: PvZ:GW Title Loadout & v5 Embedded-PCK Inventory ---")
	await _wait_frames(24)

	var campus := _get_campus_world()
	var stats: Dictionary = campus.call("get_world_stats") if (is_instance_valid(campus) and campus.has_method("get_world_stats")) else {}
	var total_blocks: int = int(stats.get("total_blocks", 0))
	var structural_wings: int = int(stats.get("structural_wings", 0))
	var phys_buildings: int = int(stats.get("physics_buildings", 0))
	var total_trees: int = int(stats.get("total_trees", 0))
	var grass_tufts: int = int(stats.get("grass_tufts", 0))
	var nav_nodes: int = int(stats.get("nav_nodes", 0))
	var gc_node := get_node_or_null("/root/GameConfig")
	var slots: Array = gc_node.call("get_active_skill_slots") if (is_instance_valid(gc_node) and gc_node.has_method("get_active_skill_slots")) else []

	var title_shot: String = await _capture_screenshot(
		"01-v5-title-pvzgw-loadout.png",
		"Title screen with PvZ:GW 3-slot loadout over upgraded USTC campus"
	)

	var ok: bool = (
		slots.size() >= 3
		and total_blocks >= 140000
		and structural_wings >= 12
		and phys_buildings >= 145
		and total_trees >= 1950
		and grass_tufts >= 17000
		and title_shot != ""
	)
	_record_check("v5_1_title_pvzgw_loadout_and_inventory", ok, {
		"skill_loadout_slots": slots.size(),
		"total_fine_blocks": total_blocks,
		"structural_wings": structural_wings,
		"physics_buildings": phys_buildings,
		"total_trees": total_trees,
		"grass_tufts": grass_tufts,
		"nav_nodes": nav_nodes,
		"screenshot": title_shot,
	})


# ---------------------------------------------------------------------------
# Check 2: 5-Surface Realistic Campus Ground (Asphalt, Crosswalk, Brick+盲道, Granite, Grass)
# ---------------------------------------------------------------------------
func _check_2_five_surface_campus_ground() -> void:
	_log("--- Check 2: 5-Surface Realistic Ground (Dark Asphalt, Crosswalk, Sidewalk+盲道, Cool Granite) ---")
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

	# Frame ALL 5 surfaces cleanly in one low-angle close-up at Guo Moruo Plaza × 勤奋路 central crosswalk!
	var cam := _ensure_qa_camera()
	cam.far = 1400.0
	cam.fov = 62.0
	cam.global_position = Vector3(13.5, 5.4, 5.8)
	cam.look_at(Vector3(-1.5, 0.0, -11.5), Vector3.UP)
	cam.current = true
	await _wait_frames(12)

	var ground_shot: String = await _capture_screenshot(
		"02-v5-ground-asphalt-granite.png",
		"Dark asphalt crosswalk, brick sidewalk, yellow 盲道, cool granite plaza"
	)

	cam.current = false
	_restore_player_camera(player)

	# Verify reactive masonry spall on surrounding USTC-East.glb building (Vista_ustc_second_teaching) while debris pool is fresh (0)!
	var campus := _get_campus_world()
	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null
	var ge := _events()
	var deb_before: int = int(dest.call("get_active_debris_count")) if is_instance_valid(dest) else 0
	if is_instance_valid(ge):
		ge.emit_signal("explosion_requested", Vector3(124.2, 5.0, 80.1), 4.0, 135.0, 16.0, player, "arcane_blast")
	await _wait_physics_frames(4)
	var deb_after: int = int(dest.call("get_active_debris_count")) if is_instance_valid(dest) else 0
	_reactive_spall_ok = (deb_after > deb_before)

	_record_check("v5_2_five_surface_campus_ground", ground_shot != "" and _reactive_spall_ok, {
		"reactive_spall_debris_before": deb_before,
		"reactive_spall_debris_after": deb_after,
		"reactive_spall_ok": _reactive_spall_ok,
		"screenshot": ground_shot,
	})


# ---------------------------------------------------------------------------
# Check 3: Destructible 2F Floor-Divider Vertical Hole Inside 第一教学楼
# ---------------------------------------------------------------------------
func _check_3_floor_divider_vertical_hole() -> void:
	_log("--- Check 3: Blasting Vertical Jolt Pass-Through Hole Through 一教 2F Floor Divider ---")
	var player := _get_player()
	var campus := _get_campus_world()
	if not is_instance_valid(player) or not is_instance_valid(campus):
		_record_check("v5_3_floor_divider_hole", false, {"error": "player or campus missing"})
		return

	var dest: Variant = campus.get("destruction_system")
	var sm: Variant = player.get("skill_manager")
	var space := get_viewport().world_3d.direct_space_state
	var mask: int = GameConfigScript.LAYER_WORLD | GameConfigScript.LAYER_DESTRUCTIBLE

	# Target 2F floor divider slab directly above classroom 2102 at (-12.0, 4.35, -62.4)!
	var probe_pt := Vector3(-12.0, 4.35, -62.4)
	var q_before := PhysicsRayQueryParameters3D.create(Vector3(-12.0, 1.5, -62.4), Vector3(-12.0, 6.8, -62.4), mask)
	var hit_before: bool = not space.intersect_ray(q_before).is_empty()

	var blocks_before: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else 0
	var sp := Vector3(-12.0, 0.50, -60.6)
	var eye_p := sp + Vector3(0.0, 1.62, 0.0)
	var dv := probe_pt - eye_p
	player.call("set_camera_mode", "fps")
	player.call("qa_set_ads", false)

	# Fire 1-2 surgical Arcane Orbs straight up into the 2F floor divider slab!
	# (Always reset_charges BEFORE qa_set_skill_equipped(true) since reset_charges unequips skill state!)
	for _i in range(2):
		if is_instance_valid(sm) and sm.has_method("reset_charges"):
			sm.call("reset_charges")
		player.call("teleport_to", sp, _yaw_toward(eye_p, probe_pt), atan2(dv.y, Vector2(dv.x, dv.z).length()))
		player.call("qa_set_skill_equipped", true)
		await _wait_physics_frames(4)
		player.call("qa_fire_once")
		await _wait_physics_frames(22)
		var q_check := PhysicsRayQueryParameters3D.create(Vector3(-12.0, 1.5, -62.4), Vector3(-12.0, 6.8, -62.4), mask)
		if space.intersect_ray(q_check).is_empty():
			break

	player.call("qa_set_skill_equipped", false)
	await _wait_physics_frames(12)

	var q_after := PhysicsRayQueryParameters3D.create(Vector3(-12.0, 1.5, -62.4), Vector3(-12.0, 6.8, -62.4), mask)
	var hit_after: bool = not space.intersect_ray(q_after).is_empty()
	var blocks_delta: int = (int(dest.call("get_destroyed_block_count")) - blocks_before) if is_instance_valid(dest) else 0

	# Position QA camera inside 1F classroom 2102 angled up through the gaping vertical floor hole into 2F above!
	var cam := _ensure_qa_camera()
	cam.fov = 72.0
	cam.global_position = Vector3(-9.2, 2.25, -59.8)
	cam.look_at(Vector3(-12.4, 5.4, -62.8), Vector3.UP)
	cam.current = true
	await _wait_frames(10)

	var hole_shot: String = await _capture_screenshot(
		"03-v5-floor-divider-hole.png",
		"Vertical hole blasted cleanly through First Teaching 2F floor divider"
	)

	cam.current = false
	_restore_player_camera(player)

	var ok: bool = hit_before and (not hit_after) and blocks_delta >= 8 and hole_shot != ""
	_record_check("v5_3_floor_divider_hole", ok, {
		"slab_solid_before": hit_before,
		"vertical_hole_open_after": not hit_after,
		"blocks_broken": blocks_delta,
		"screenshot": hole_shot,
	})


# ---------------------------------------------------------------------------
# Check 4: Enterable, Fine-Destructible & Collapsible USTC 1958 东区咖啡馆
# ---------------------------------------------------------------------------
func _check_4_cafe_1958_enterable_destruct_and_collapse() -> void:
	_log("--- Check 4: Enterable, Fine-Destructible & Collapsible USTC 1958 Café ---")
	var player := _get_player()
	var campus := _get_campus_world()
	if not is_instance_valid(player) or not is_instance_valid(campus):
		_record_check("v5_4_cafe_1958_destruct", false, {"error": "player or campus missing"})
		return

	var dest: Variant = campus.get("destruction_system")
	var sm: Variant = player.get("skill_manager")
	var blocks_before: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else 0
	_directional_collapses.clear()

	# Sever the 3 South ground columns of cafe_1958 at Z = 8.32 so the entire café collapses SOUTH!
	var cafe_cols: Array[Vector3] = [
		Vector3(-53.92, 1.8, 8.32),
		Vector3(-44.45, 1.8, 8.32),
		Vector3(-34.98, 1.8, 8.32),
	]
	player.call("set_camera_mode", "fps")
	player.call("qa_set_ads", false)

	for col_tgt in cafe_cols:
		var sp := Vector3(col_tgt.x, 0.25, 16.5)
		var eye_p := sp + Vector3(0.0, 1.62, 0.0)
		var dv := col_tgt - eye_p
		for _shot in range(2):
			if _has_wing_collapse("cafe_1958"):
				break
			if is_instance_valid(sm) and sm.has_method("reset_charges"):
				sm.call("reset_charges")
			player.call("teleport_to", sp, _yaw_toward(eye_p, col_tgt), atan2(dv.y, Vector2(dv.x, dv.z).length()))
			player.call("qa_set_skill_equipped", true)
			await _wait_physics_frames(3)
			player.call("qa_fire_once")
			await _wait_physics_frames(22)
		if _has_wing_collapse("cafe_1958"):
			break
	player.call("qa_set_skill_equipped", false)

	# Capture dramatic unobstructed view of collapsed 1958 Café (zero floating ruins!)
	var cam := _ensure_qa_camera()
	cam.fov = 66.0
	cam.global_position = Vector3(-24.5, 8.2, 17.5)
	cam.look_at(Vector3(-44.5, 2.0, 4.2), Vector3.UP)
	cam.current = true
	await _wait_physics_frames(20)
	await _wait_frames(4)

	var cafe_shot: String = await _capture_screenshot(
		"04-v5-cafe-1958-destruct.png",
		"Shattered and collapsed USTC 1958 Cafe with zero floating ruins"
	)

	cam.current = false
	_restore_player_camera(player)

	var blocks_delta: int = (int(dest.call("get_destroyed_block_count")) - blocks_before) if is_instance_valid(dest) else 0
	var cdir: Vector3 = _get_wing_collapse_dir("cafe_1958")
	var ok: bool = _has_wing_collapse("cafe_1958") and (cdir.z > 0.30) and blocks_delta >= 200 and cafe_shot != ""
	_record_check("v5_4_cafe_1958_destruct", ok, {
		"cafe_collapsed": _has_wing_collapse("cafe_1958"),
		"collapse_dir": [snappedf(cdir.x, 0.02), snappedf(cdir.y, 0.02), snappedf(cdir.z, 0.02)],
		"blocks_destroyed_delta": blocks_delta,
		"screenshot": cafe_shot,
	})


# ---------------------------------------------------------------------------
# Check 5: Hero Building #4 — 少年班学院 (204#) 3D Recessed Architecture & Directional Collapse
# ---------------------------------------------------------------------------
func _check_5_sgy_hero4_3d_building_and_collapse() -> void:
	_log("--- Check 5: Hero #4 少年班学院 (204#) Real 3D Building, Clear Stairs & sgy_north_wing Collapse ---")
	var player := _get_player()
	var campus := _get_campus_world()
	if not is_instance_valid(player) or not is_instance_valid(campus):
		_record_check("v5_5_sgy_3d_building", false, {"error": "player or campus missing"})
		return

	var dest: Variant = campus.get("destruction_system")
	var sm: Variant = player.get("skill_manager")
	var sgy_node: Node = campus.find_child("USTCSGYBuilding", true, false)

	# Sever ONLY the 3 WEST ground columns of sgy_north_wing (X = 88.5, Z = 50.1, 59.2, 68.3)
	# leaving the Central Glass Atrium ("少年班学院 204#") & 4F South Wing pristine right beside it!
	_directional_collapses.clear()
	var blocks_before: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else 0
	var sgy_west_cols: Array[Vector3] = [
		Vector3(88.5, 2.0, 50.1),
		Vector3(88.5, 2.0, 59.2),
		Vector3(88.5, 2.0, 68.3),
	]
	player.call("set_camera_mode", "fps")
	player.call("qa_set_ads", false)

	for col_tgt in sgy_west_cols:
		var sp := Vector3(77.5, 0.25, col_tgt.z)
		var eye_p := sp + Vector3(0.0, 1.62, 0.0)
		var dv := col_tgt - eye_p
		for _shot in range(2):
			if _has_wing_collapse("sgy_north_wing"):
				break
			if is_instance_valid(sm) and sm.has_method("reset_charges"):
				sm.call("reset_charges")
			player.call("teleport_to", sp, _yaw_toward(eye_p, col_tgt), atan2(dv.y, Vector2(dv.x, dv.z).length()))
			player.call("qa_set_skill_equipped", true)
			await _wait_physics_frames(3)
			player.call("qa_fire_once")
			await _wait_physics_frames(22)
		if _has_wing_collapse("sgy_north_wing"):
			break
	player.call("qa_set_skill_equipped", false)

	# Frame iconic shot across 天使路 showing BOTH the pristine 3D Glass Atrium + 少年班学院 204# plaque + 4F South Wing
	# AND the actively West-toppling sgy_north_wing rubble & flying chunks!
	var cam := _ensure_qa_camera()
	cam.fov = 68.0
	cam.global_position = Vector3(56.0, 11.5, 76.5)
	cam.look_at(Vector3(94.5, 6.8, 69.5), Vector3.UP)
	cam.current = true
	await _wait_physics_frames(18)
	await _wait_frames(3)

	var sgy_shot: String = await _capture_screenshot(
		"05-v5-sgy-3d-building.png",
		"True 3D School of the Gifted Young atrium and collapsed north wing"
	)

	cam.current = false
	_restore_player_camera(player)

	var blocks_delta: int = (int(dest.call("get_destroyed_block_count")) - blocks_before) if is_instance_valid(dest) else 0
	var cdir: Vector3 = _get_wing_collapse_dir("sgy_north_wing")
	var ok: bool = is_instance_valid(sgy_node) and _has_wing_collapse("sgy_north_wing") and (cdir.x < -0.30) and blocks_delta >= 400 and sgy_shot != ""
	_record_check("v5_5_sgy_3d_building", ok, {
		"sgy_node_mounted": is_instance_valid(sgy_node),
		"sgy_north_wing_collapsed": _has_wing_collapse("sgy_north_wing"),
		"collapse_dir": [snappedf(cdir.x, 0.02), snappedf(cdir.y, 0.02), snappedf(cdir.z, 0.02)],
		"blocks_destroyed_delta": blocks_delta,
		"screenshot": sgy_shot,
	})


# ---------------------------------------------------------------------------
# Check 6: PvZ:GW Combat HUD — 3-Slot Dock, Shield Crest, Weapon Silhouette, Vanquish Toast & Floating Damage Numbers!
# ---------------------------------------------------------------------------
func _check_6_pvzgw_hud_combat_vanquish_and_damage_numbers() -> void:
	_log("--- Check 6: PvZ:GW Combat HUD (3-Slot Dock, Shield Crest, Vanquish Banner & Floating Damage Numbers) ---")
	var player := _get_player()
	var bot_mgr := _get_bot_manager()
	if not is_instance_valid(player) or not is_instance_valid(bot_mgr):
		_record_check("v5_6_pvzgw_hud_combat", false, {"error": "player or bot_mgr missing"})
		return

	var wm: Variant = player.get("weapon_manager")
	if is_instance_valid(wm) and wm.has_method("reset_weapons"):
		wm.call("reset_weapons")
	player.call("set_camera_mode", "fps")
	player.call("qa_set_ads", false)
	player.call("qa_set_skill_equipped", false)

	var ppos := Vector3(10.0, 0.2, 26.0)
	var b1_pos := Vector3(7.4, 0.2, 12.5)   # Bot 1 -> vanquish for lower-center Vanquish Banner!
	var b2_pos := Vector3(12.2, 0.2, 12.5)  # Bot 2 -> crisp live Floating Damage Numbers!
	var b1: Node3D = null
	var b2: Node3D = null
	if bot_mgr.has_method("get_all_bots"):
		var bots: Array = bot_mgr.call("get_all_bots")
		for idx in range(bots.size()):
			var raw_b: Variant = bots[idx]
			if is_instance_valid(raw_b) and raw_b is Node3D:
				var bn := raw_b as Node3D
				if b1 == null and bn.has_method("is_alive") and bool(bn.call("is_alive")):
					b1 = bn
					bn.global_position = b1_pos
					bn.set("hp", 20.0)
				elif b2 == null and bn.has_method("is_alive") and bool(bn.call("is_alive")):
					b2 = bn
					bn.global_position = b2_pos
					bn.set("hp", 100.0)
				else:
					bn.global_position = Vector3(-56.0 + float(idx) * 3.0, 0.25, 62.0)

	var kills_before: int = _kills_seen
	var dmg_before: int = _damage_events_seen

	# 1) Shoot Bot 1 cleanly to trigger live Vanquish Callout Banner!
	if is_instance_valid(b1):
		var eye := ppos + Vector3(0.0, 1.62, 0.0)
		var tgt1 := b1_pos + Vector3(0.0, 1.32, 0.0)
		var d1 := tgt1 - eye
		player.call("teleport_to", ppos, _yaw_toward(eye, tgt1), atan2(d1.y, Vector2(d1.x, d1.z).length()))
		await _wait_physics_frames(4)
		player.call("qa_fire_once")
		await _wait_physics_frames(5)

	# 2) Aim directly at Bot 2's head/chest and fire 2 bullets so bright Floating Damage Numbers pop mid-air while Vanquish Banner is visible!
	if is_instance_valid(b2):
		var eye2 := ppos + Vector3(0.0, 1.62, 0.0)
		var tgt2 := b2_pos + Vector3(0.0, 1.38, 0.0)
		var d2 := tgt2 - eye2
		player.call("teleport_to", ppos, _yaw_toward(eye2, tgt2), atan2(d2.y, Vector2(d2.x, d2.z).length()))
		await _wait_physics_frames(3)
		player.call("qa_fire_once")
		await _wait_physics_frames(8)
		player.call("qa_fire_once")
		await _wait_frames(3)

	var combat_shot: String = await _capture_screenshot(
		"06-v5-pvzgw-hud-combat.png",
		"PvZ:GW combat HUD with 3-slot dock, vanquish toast, damage numbers"
	)

	var ok: bool = (_kills_seen > kills_before) and (_damage_events_seen > dmg_before) and combat_shot != ""
	_record_check("v5_6_pvzgw_hud_combat", ok, {
		"vanquishes_triggered": _kills_seen - kills_before,
		"damage_events_triggered": _damage_events_seen - dmg_before,
		"screenshot": combat_shot,
	})


# ---------------------------------------------------------------------------
# Check 7: Pure Hands Arcane Magic State + PvZ:GW Golden Center-Hero Active Slot
# ---------------------------------------------------------------------------
func _check_7_pvzgw_magic_state() -> void:
	_log("--- Check 7: Pure Hands Magic Q State + PvZ:GW Golden Center-Hero Active Slot ---")
	var player := _get_player()
	if not is_instance_valid(player):
		_record_check("v5_7_pvzgw_magic_state", false, {"error": "player missing"})
		return

	var sm: Variant = player.get("skill_manager")
	if is_instance_valid(sm) and sm.has_method("reset_charges"):
		sm.call("reset_charges")

	# Wait briefly so any previous collapse banner fades cleanly before capturing pristine Magic Q state!
	await _wait_physics_frames(115)
	var sp := Vector3(16.6, 0.2, -39.5)
	var tgt := Vector3(16.6, 4.8, -54.4)
	var eye_p := sp + Vector3(0.0, 1.62, 0.0)
	var d := tgt - eye_p
	player.call("set_camera_mode", "fps")
	player.call("teleport_to", sp, _yaw_toward(eye_p, tgt), atan2(d.y, Vector2(d.x, d.z).length()))
	player.call("qa_set_skill_equipped", true)
	player.call("qa_set_ads", true)
	await _wait_physics_frames(20)
	await _wait_frames(8)

	var st: Dictionary = player.call("get_qa_state")
	var magic_shot: String = await _capture_screenshot(
		"07-v5-pvzgw-magic-state.png",
		"Pure hands arcane magic state with PvZ:GW golden active slot"
	)

	player.call("qa_set_ads", false)
	player.call("qa_set_skill_equipped", false)
	await _wait_physics_frames(6)

	var ok: bool = bool(st.get("is_skill_equipped", false)) and float(st.get("fov", 75.0)) <= 56.0 and magic_shot != ""
	_record_check("v5_7_pvzgw_magic_state", ok, {
		"is_skill_equipped": bool(st.get("is_skill_equipped", false)),
		"fov": snappedf(float(st.get("fov", 75.0)), 0.1),
		"screenshot": magic_shot,
	})


# ---------------------------------------------------------------------------
# Check 8: Full 60s Live Combat + Craters + Directional Collapses + Reactive Spall Stress
# ---------------------------------------------------------------------------
func _check_8_60s_isolated_exe_stress(duration_sec: float) -> void:
	_log("--- Check 8: %.0fs Live Combat Stress (147,637 Blocks + 147 Buildings + 1,974 Trees + 7 Bots) ---" % duration_sec)
	var player := _get_player()
	var bot_mgr := _get_bot_manager()
	var campus := _get_campus_world()
	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null
	var wm: Variant = player.get("weapon_manager") if is_instance_valid(player) else null
	var sm: Variant = player.get("skill_manager") if is_instance_valid(player) else null
	var gc: Variant = player.get("grapple_controller") if is_instance_valid(player) else null

	# Deploy all 7 active bots across plaza & 一教 & 少年班学院
	var spots: Array[Vector3] = [
		Vector3(12.0, 0.4, 2.0),
		Vector3(-14.0, 0.4, -22.0),
		Vector3(18.0, 0.4, -22.0),
		Vector3(-34.0, 0.4, -14.0),
		Vector3(-16.0, 0.4, 24.0),
		Vector3(20.0, 0.4, 28.0),
		Vector3(64.0, 0.4, 70.0),
	]
	if is_instance_valid(bot_mgr) and bot_mgr.has_method("get_all_bots"):
		var bots: Array = bot_mgr.call("get_all_bots")
		for idx in range(bots.size()):
			var raw_b: Variant = bots[idx]
			if is_instance_valid(raw_b) and raw_b is Node3D:
				(raw_b as Node3D).global_position = spots[idx % spots.size()]
				raw_b.set("hp", 100.0)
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
			_log("[S8 t=%4.1fs] avg_fps=%5.1f | VRAM=%5.1fMB | nodes=%d | orphans=%d | debris=%d | destroyed=%d | craters=%d | collapsed_wings=%d" % [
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
		_reactive_spall_ok
		and avg_fps >= 55.0
		and end_orphans == 0
		and max_orphans == 0
		and (end_nodes - base_nodes) <= 350
	)
	_record_check("v5_8_60s_isolated_exe_stress", ok, {
		"reactive_spall_ok": _reactive_spall_ok,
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
# Release-Safe Signal & Helper Plumbing
# ---------------------------------------------------------------------------
func _connect_signals() -> void:
	var ge := _events()
	if not is_instance_valid(ge):
		return
	if ge.has_signal("building_collapsed_directional") and not ge.building_collapsed_directional.is_connected(_on_building_collapsed_directional):
		ge.building_collapsed_directional.connect(_on_building_collapsed_directional)
	if ge.has_signal("building_collapsed") and not ge.building_collapsed.is_connected(_on_building_collapsed):
		ge.building_collapsed.connect(_on_building_collapsed)
	if ge.has_signal("ground_crater_requested") and not ge.ground_crater_requested.is_connected(_on_ground_crater):
		ge.ground_crater_requested.connect(_on_ground_crater)
	if ge.has_signal("explosion_requested") and not ge.explosion_requested.is_connected(_on_explosion):
		ge.explosion_requested.connect(_on_explosion)
	if ge.has_signal("weapon_fired") and not ge.weapon_fired.is_connected(_on_weapon_fired):
		ge.weapon_fired.connect(_on_weapon_fired)
	if ge.has_signal("actor_damaged") and not ge.actor_damaged.is_connected(_on_actor_damaged):
		ge.actor_damaged.connect(_on_actor_damaged)
	if ge.has_signal("actor_killed") and not ge.actor_killed.is_connected(_on_actor_killed):
		ge.actor_killed.connect(_on_actor_killed)


func _disconnect_signals() -> void:
	var ge := _events()
	if not is_instance_valid(ge):
		return
	if ge.has_signal("building_collapsed_directional") and ge.building_collapsed_directional.is_connected(_on_building_collapsed_directional):
		ge.building_collapsed_directional.disconnect(_on_building_collapsed_directional)
	if ge.has_signal("building_collapsed") and ge.building_collapsed.is_connected(_on_building_collapsed):
		ge.building_collapsed.disconnect(_on_building_collapsed)
	if ge.has_signal("ground_crater_requested") and ge.ground_crater_requested.is_connected(_on_ground_crater):
		ge.ground_crater_requested.disconnect(_on_ground_crater)
	if ge.has_signal("explosion_requested") and ge.explosion_requested.is_connected(_on_explosion):
		ge.explosion_requested.disconnect(_on_explosion)
	if ge.has_signal("weapon_fired") and ge.weapon_fired.is_connected(_on_weapon_fired):
		ge.weapon_fired.disconnect(_on_weapon_fired)
	if ge.has_signal("actor_damaged") and ge.actor_damaged.is_connected(_on_actor_damaged):
		ge.actor_damaged.disconnect(_on_actor_damaged)
	if ge.has_signal("actor_killed") and ge.actor_killed.is_connected(_on_actor_killed):
		ge.actor_killed.disconnect(_on_actor_killed)


func _on_building_collapsed_directional(bid: String, wing_id: String, center: Vector3, collapse_dir: Vector3, intensity: float) -> void:
	_directional_collapses.append({"building_id": bid, "wing_id": wing_id, "center": center, "collapse_dir": collapse_dir, "intensity": intensity})


func _on_building_collapsed(_bid: String, _wing_id: String, _c: Vector3, _i: float) -> void:
	_wings_collapsed_emitted += 1


func _on_ground_crater(_c: Vector3, _r: float, _d: float, _s: String) -> void:
	_ground_craters_emitted += 1


func _on_explosion(_p: Vector3, _r: float, _d: float, _i: float, _s: Variant, _w: String) -> void:
	_explosions_seen += 1


func _on_weapon_fired(shooter: Variant, _w: String, _m: Vector3, _h: Vector3, _n: Vector3, _s: String) -> void:
	if is_instance_valid(shooter) and shooter is Node and (shooter as Node).is_in_group("bots"):
		_bot_shots_seen += 1


func _on_actor_damaged(_v: Variant, _amt: float, _pos: Vector3, _src: Variant, _w: String, _hs: bool) -> void:
	_damage_events_seen += 1


func _on_actor_killed(_vn: String, _vt: int, _kn: String, _kt: int, _w: String, _hs: bool, _cr: bool) -> void:
	_kills_seen += 1


func _has_wing_collapse(wing_id: String) -> bool:
	for dc in _directional_collapses:
		if str(dc.get("wing_id", "")) == wing_id:
			return true
	return false


func _get_wing_collapse_dir(wing_id: String) -> Vector3:
	for dc in _directional_collapses:
		if str(dc.get("wing_id", "")) == wing_id:
			return dc.get("collapse_dir", Vector3.ZERO) as Vector3
	return Vector3.ZERO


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
		_qa_camera.name = "V5AuditQACamera"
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
	print("[V5_AUDIT] %s" % msg)
	_log_lines.append(msg)


func _write_report_files(report: Dictionary) -> void:
	var json_path: String = _output_dir.path_join("v5_report.json")
	var f := FileAccess.open(json_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, "\t"))
		f.close()
	var log_path: String = _output_dir.path_join("v5_log.txt")
	var lf := FileAccess.open(log_path, FileAccess.WRITE)
	if lf != null:
		lf.store_string("\n".join(_log_lines))
		lf.close()

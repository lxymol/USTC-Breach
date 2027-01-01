extends Node
## Wave 1 Black-Box Acceptance & Regression QA Suite (Headless-Safe)
## Verifies SPEC.md Section 2.2 & 2.3 invariants:
##   1. Corridor-Accurate Bot Spawns (B1): North (Z=-192) & West (X=-176) bots stay in corridors
##      over 60 physics ticks; nearest-rect clamping from concave exterior corners never jumps across X=-88.5.
##   2. Dynamic Collapse Nav Reset (B5/F9): building_collapsed disables elevated BotNav nodes (y > 2.0)
##      inside the collapsed wing's AABB, and match reset re-enables them cleanly.
##   3. Locked Skill & Tuning Invariants (1A/1B): TuningLoader + data/gameplay_tuning.json schema/values,
##      F Barrier Wall resets wall_is_horizontal == false on equip, RMB toggles orientation, >= 4 uncapped
##      placements, Q/F auto-return to weapon on cast, E grapple right after jump, _parapet_mantle_dir reset.
##   4. Glass Penetration & 3-Way Hitmarker / FFA -1 Sentinel: _detect_surface_type recognizes material_key
##      "glass", shattered glass allows follow-up sniper damage onto bot behind it, and GameEvents.actor_killed
##      emits int -1 for victim_team/killer_team in FFA mode without double-emitting on local/Host death.
##   5. Clean Exit: return_to_menu() -> OBJECT_ORPHAN_NODE_COUNT == 0 and 0 stderr errors.

const _GameConfig := preload("res://scripts/core/game_config.gd")

var _main: Node = null
var _checks: Array[Dictionary] = []
var _actor_killed_events: Array[Dictionary] = []
var _hitmarker_events: Array[Dictionary] = []


func run_qa(main_node: Node) -> void:
	_main = main_node
	print("[WAVE1_QA] Starting Wave 1 Headless Acceptance & Regression Suite")

	await _wait_frames(12)

	var ev := get_node_or_null("/root/GameEvents")
	if is_instance_valid(ev):
		if ev.has_signal("actor_killed") and not ev.is_connected("actor_killed", _on_actor_killed):
			ev.connect("actor_killed", _on_actor_killed)
		if ev.has_signal("hit_marker_triggered") and not ev.is_connected("hit_marker_triggered", _on_hit_marker):
			ev.connect("hit_marker_triggered", _on_hit_marker)

	await _start_clean_ffa_match(4)

	await _test_1_corridor_bot_spawns_and_clamping()
	await _test_2_dynamic_collapse_nav_reset()
	await _test_3_tuning_and_locked_skill_grapple_invariants()
	await _test_4_glass_penetration_and_ffa_sentinel()
	await _test_5_clean_exit_orphans()

	if is_instance_valid(ev):
		if ev.has_signal("actor_killed") and ev.is_connected("actor_killed", _on_actor_killed):
			ev.disconnect("actor_killed", _on_actor_killed)
		if ev.has_signal("hit_marker_triggered") and ev.is_connected("hit_marker_triggered", _on_hit_marker):
			ev.disconnect("hit_marker_triggered", _on_hit_marker)

	var passed_count: int = 0
	var failed_names: Array[String] = []
	for c in _checks:
		if bool(c.get("passed", false)):
			passed_count += 1
		else:
			failed_names.append(str(c.get("name", "unknown")))

	var all_passed: bool = failed_names.is_empty() and passed_count == _checks.size() and _checks.size() > 0
	print("[WAVE1_QA_SUMMARY] passed=%d/%d all_passed=%s failed=%s" % [
		passed_count, _checks.size(), str(all_passed), str(failed_names)
	])
	await _wait_frames(3)
	get_tree().quit(0 if all_passed else 1)


# ---------------------------------------------------------------------------
# Test 1: Corridor-Accurate Bot Spawns & Nearest-Rect L-Corridor Clamping (B1)
# ---------------------------------------------------------------------------
func _test_1_corridor_bot_spawns_and_clamping() -> void:
	var bot_mgr: Variant = _main.get("bot_manager")
	if not is_instance_valid(bot_mgr) or not bot_mgr.has_method("get_all_bots"):
		_record_check("wave1_1_corridor_bot_spawns", false, {"error": "bot_manager missing"})
		return

	var bots: Array = bot_mgr.call("get_all_bots")
	if bots.size() < 2 or not is_instance_valid(bots[0]) or not is_instance_valid(bots[1]):
		_record_check("wave1_1_corridor_bot_spawns", false, {"error": "need >= 2 bots"})
		return

	var bot_north := bots[0] as CharacterBody3D
	var bot_west := bots[1] as CharacterBody3D

	# Place bots cleanly in North (Z=-192) & West (X=-176) corridors with combat disabled so they roam/step physics naturally
	bot_mgr.call("set_combat_enabled", false)
	var north_start := Vector3(-8.0, 0.25, -192.0)
	var west_start := Vector3(-176.0, 0.25, 38.0)
	bot_north.global_position = north_start
	bot_north.velocity = Vector3.ZERO
	bot_west.global_position = west_start
	bot_west.velocity = Vector3.ZERO

	await _wait_physics_frames(60)

	var north_after: Vector3 = bot_north.global_position
	var west_after: Vector3 = bot_west.global_position

	# Must remain inside North (Z < -120) and West (X < -120) corridors rather than snapping into PLAYABLE_BOUNDS
	var north_stayed_ok: bool = north_after.z < -120.0 and north_after.x >= -90.0 and north_after.x <= 88.5
	var west_stayed_ok: bool = west_after.x < -120.0 and west_after.z >= -52.5 and west_after.z <= 88.0

	# Nearest-rect clamping from concave exterior corners MUST project onto West Corridor without jumping across X=-88.5
	var clamp_nw_in := Vector3(-130.0, 0.25, -70.0)
	var clamp_sw_in := Vector3(-150.0, 0.25, 110.0)
	var clamp_nw_out: Vector3 = bot_north.call("_clamp_to_playable", clamp_nw_in) as Vector3
	var clamp_sw_out: Vector3 = bot_north.call("_clamp_to_playable", clamp_sw_in) as Vector3
	var no_jump_nw: bool = clamp_nw_out.x < -88.5 and absf(clamp_nw_out.x - (-130.0)) < 2.0 and clamp_nw_out.z >= -52.5
	var no_jump_sw: bool = clamp_sw_out.x < -88.5 and absf(clamp_sw_out.x - (-150.0)) < 2.0 and clamp_sw_out.z <= 88.0

	var ok: bool = north_stayed_ok and west_stayed_ok and no_jump_nw and no_jump_sw
	_record_check("wave1_1_corridor_bot_spawns", ok, {
		"north_after": [snappedf(north_after.x, 0.1), snappedf(north_after.y, 0.1), snappedf(north_after.z, 0.1)],
		"west_after": [snappedf(west_after.x, 0.1), snappedf(west_after.y, 0.1), snappedf(west_after.z, 0.1)],
		"north_stayed_ok": north_stayed_ok,
		"west_stayed_ok": west_stayed_ok,
		"clamp_nw_out": [snappedf(clamp_nw_out.x, 0.1), snappedf(clamp_nw_out.z, 0.1)],
		"clamp_sw_out": [snappedf(clamp_sw_out.x, 0.1), snappedf(clamp_sw_out.z, 0.1)],
		"no_jump_nw": no_jump_nw,
		"no_jump_sw": no_jump_sw,
	})


# ---------------------------------------------------------------------------
# Test 2: Dynamic Collapse Nav Reset (B5/F9)
# ---------------------------------------------------------------------------
func _test_2_dynamic_collapse_nav_reset() -> void:
	var bot_mgr: Variant = _main.get("bot_manager")
	var ev := get_node_or_null("/root/GameEvents")
	if not is_instance_valid(bot_mgr) or not is_instance_valid(ev):
		_record_check("wave1_2_dynamic_collapse_nav_reset", false, {"error": "bot_manager or GameEvents missing"})
		return

	var nav: Variant = bot_mgr.get("_nav")
	if not is_instance_valid(nav) or not nav.has_method("get_all_nodes"):
		_record_check("wave1_2_dynamic_collapse_nav_reset", false, {"error": "BotNav missing"})
		return

	var all_nodes: Array = nav.call("get_all_nodes")
	# Find elevated BotNav nodes (y > 2.0) inside yj_west_wing AABB: center (-54.55, 8.5, -47.5), size (13.7, 17.7, 23.0)
	# -> X[-61.4..-47.7], Z[-59.0..-36.0], Y > 2.0 (yj_f2_wing_w1, yj_f3_wing_w1, yj_f4_wing_w1)
	var wing_aabb := AABB(Vector3(-62.0, 2.01, -60.0), Vector3(15.0, 18.0, 25.0))
	var elevated_ids: Array = []
	var ground_id: Variant = null
	var ground_dist_best: float = INF
	for raw_n in all_nodes:
		if not (raw_n is Dictionary):
			continue
		var nd := raw_n as Dictionary
		var npos: Vector3 = nd.get("pos", Vector3.ZERO) as Vector3
		var nid: Variant = nd.get("id", null)
		if nid == null:
			continue
		if wing_aabb.has_point(npos) and npos.y > 2.0:
			elevated_ids.append(nid)
		if npos.y <= 1.0:
			var d := npos.distance_squared_to(Vector3(-37.7, 0.1, -11.5))
			if d < ground_dist_best:
				ground_dist_best = d
				ground_id = nid

	if elevated_ids.is_empty() or ground_id == null:
		_record_check("wave1_2_dynamic_collapse_nav_reset", false, {
			"error": "could not locate elevated yj_west_wing nav nodes",
			"elevated_count": elevated_ids.size(),
		})
		return

	var target_nid: Variant = elevated_ids[0]
	var path_before: Array = nav.call("find_path", ground_id, target_nid)
	var reachable_before: bool = (not path_before.is_empty()) and (path_before[path_before.size() - 1] as Dictionary).get("id") == target_nid

	# Trigger building collapse for yj_west_wing
	ev.emit_signal("building_collapsed", "first_teaching", "yj_west_wing", Vector3(-54.55, 8.5, -47.5), 1.0)
	await _wait_frames(3)

	var disabled_count: int = 0
	for eid in elevated_ids:
		var is_dis: bool = false
		if nav.has_method("is_node_disabled"):
			is_dis = bool(nav.call("is_node_disabled", eid))
		var nd_after: Dictionary = nav.call("get_node", eid) as Dictionary
		if bool(nd_after.get("disabled", false)):
			is_dis = true
		if is_dis:
			disabled_count += 1

	var path_during: Array = nav.call("find_path", ground_id, target_nid)
	var blocked_during: bool = true
	for pn in path_during:
		if pn is Dictionary and elevated_ids.has((pn as Dictionary).get("id")):
			blocked_during = false
			break

	# Trigger match reset -> nav nodes must re-enable cleanly
	await _start_clean_ffa_match(4)
	var bot_mgr_after: Variant = _main.get("bot_manager")
	var nav_after: Variant = bot_mgr_after.get("_nav") if is_instance_valid(bot_mgr_after) else null
	var reenabled_count: int = 0
	var reachable_after: bool = false
	if is_instance_valid(nav_after):
		for eid in elevated_ids:
			var is_dis2: bool = false
			if nav_after.has_method("is_node_disabled"):
				is_dis2 = bool(nav_after.call("is_node_disabled", eid))
			var nd_reset: Dictionary = nav_after.call("get_node", eid) as Dictionary
			if bool(nd_reset.get("disabled", false)):
				is_dis2 = true
			if not is_dis2:
				reenabled_count += 1
		var path_after: Array = nav_after.call("find_path", ground_id, target_nid)
		reachable_after = (not path_after.is_empty()) and (path_after[path_after.size() - 1] as Dictionary).get("id") == target_nid

	var ok: bool = (
		reachable_before
		and disabled_count == elevated_ids.size()
		and blocked_during
		and reenabled_count == elevated_ids.size()
		and reachable_after
	)
	_record_check("wave1_2_dynamic_collapse_nav_reset", ok, {
		"elevated_nodes_tested": elevated_ids.size(),
		"reachable_before": reachable_before,
		"disabled_during_collapse": disabled_count,
		"path_blocked_during_collapse": blocked_during,
		"reenabled_after_reset": reenabled_count,
		"reachable_after_reset": reachable_after,
	})


# ---------------------------------------------------------------------------
# Test 3: TuningLoader Schema & Locked Skill / Grapple / Mantle Invariants (1A/1B)
# ---------------------------------------------------------------------------
func _test_3_tuning_and_locked_skill_grapple_invariants() -> void:
	# 3A. TuningLoader + data/gameplay_tuning.json contract
	var tuning_exists: bool = ResourceLoader.exists("res://scripts/player/tuning_loader.gd")
	var tuning_ok: bool = false
	var tuning_details: Dictionary = {"tuning_loader_exists": tuning_exists}
	if tuning_exists:
		var tl_script: Variant = load("res://scripts/player/tuning_loader.gd")
		var tl_data: Dictionary = {}
		if is_instance_valid(tl_script):
			if tl_script.has_method("load_tuning"):
				var res: Variant = tl_script.call("load_tuning")
				if res is Dictionary:
					tl_data = res as Dictionary
			else:
				var inst: Variant = tl_script.new()
				if inst != null and inst.has_method("load_tuning"):
					var res2: Variant = inst.call("load_tuning")
					if res2 is Dictionary:
						tl_data = res2 as Dictionary
		var weapons_d: Dictionary = tl_data.get("weapons", {}) as Dictionary
		var rifle_d: Dictionary = weapons_d.get("rifle", {}) as Dictionary
		var sniper_d: Dictionary = weapons_d.get("sniper", {}) as Dictionary
		var move_d: Dictionary = tl_data.get("movement", {}) as Dictionary
		var combat_d: Dictionary = tl_data.get("combat", {}) as Dictionary
		var ai_d: Dictionary = tl_data.get("ai_tactics", {}) as Dictionary
		tuning_ok = (
			int(rifle_d.get("reserve_max", 0)) == -1
			and int(sniper_d.get("reserve_max", 0)) == -1
			and move_d.has("walk_speed") and move_d.has("sprint_speed") and move_d.has("grapple_max_range")
			and combat_d.has("regen_delay_sec") and combat_d.has("glass_penetration_mult")
			and ai_d.has("sniper_switch_dist_m") and ai_d.has("barrier_cover_hp_threshold")
		)
		tuning_details["rifle_reserve_max"] = int(rifle_d.get("reserve_max", 0))
		tuning_details["sniper_reserve_max"] = int(sniper_d.get("reserve_max", 0))
		tuning_details["has_movement"] = not move_d.is_empty()
		tuning_details["has_combat"] = not combat_d.is_empty()
		tuning_details["has_ai_tactics"] = not ai_d.is_empty()

	var cfg_node := get_node_or_null("/root/GameConfig")
	var cfg_weapons: Dictionary = cfg_node.get("WEAPONS") as Dictionary if is_instance_valid(cfg_node) else {}
	var cfg_rifle_inf: bool = int((cfg_weapons.get("rifle", {}) as Dictionary).get("reserve_max", 0)) == -1
	var cfg_sniper_inf: bool = int((cfg_weapons.get("sniper", {}) as Dictionary).get("reserve_max", 0)) == -1

	# 3B. F Barrier Wall orientation reset, RMB toggle, >= 4 uncapped casts & auto-return to weapon
	var player := _get_player()
	var sm: Variant = player.get("skill_manager") if is_instance_valid(player) else null
	var campus: Variant = _main.get("campus_world")
	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null
	if not is_instance_valid(player) or not is_instance_valid(sm) or not is_instance_valid(dest):
		_record_check("wave1_3_tuning_and_locked_skills", false, {"error": "player, skill_manager, or destruction_system missing"})
		return

	player.call("set_input_enabled", false)
	player.call("set_camera_mode", "fps")
	player.call("qa_set_ads", false)
	player.call("teleport_to", Vector3(6.0, 0.2, 32.0), 0.0, 0.0)
	await _wait_physics_frames(6)

	sm.call("reset_charges")
	player.call("qa_set_wall_equipped", true)
	var init_vert_ok: bool = not bool(sm.get("wall_is_horizontal"))
	var rmb_horiz_ok: bool = bool(player.call("qa_toggle_wall_orientation")) and bool(sm.get("wall_is_horizontal"))
	player.call("qa_set_wall_equipped", false)
	player.call("qa_set_wall_equipped", true)
	var reequip_resets_vert_ok: bool = not bool(sm.get("wall_is_horizontal"))
	player.call("qa_set_wall_equipped", false)

	# Deploy >= 4 uncapped Barrier Walls and verify auto-return to weapon after cast
	var panels_before: int = (dest.get("_panels") as Array).size()
	var deployed_count: int = 0
	var wall_auto_returned: bool = true
	for wi in range(4):
		player.call("teleport_to", Vector3(6.0 + float(wi) * 5.0, 0.2, 32.0), 0.0, 0.0)
		await _wait_physics_frames(3)
		sm.set("barrier_charges", 2)
		sm.set("_barrier_cast_cooldown", 0.0)
		player.call("qa_set_wall_equipped", true)
		if bool(player.call("qa_fire_once")):
			deployed_count += 1
		await _wait_physics_frames(20)
		if bool(sm.get("is_wall_equipped")):
			wall_auto_returned = false

	var active_walls_matching: int = 0
	var panels_arr: Array = dest.get("_panels") as Array
	for pi in range(panels_before, panels_arr.size()):
		var pd: Dictionary = panels_arr[pi] as Dictionary
		if not bool(pd.get("retired", false)) and int(pd.get("alive_count", 0)) > 0:
			active_walls_matching += 1

	# Verify Q Arcane Bomb auto-returns to weapon on cast
	sm.set("charges", 2)
	sm.set("_fire_cooldown", 0.0)
	player.call("teleport_to", Vector3(6.0, 0.2, 20.0), 0.0, 0.25)
	await _wait_physics_frames(3)
	player.call("qa_set_skill_equipped", true)
	var q_launched: bool = bool(player.call("qa_fire_once"))
	await _wait_physics_frames(20)
	var q_auto_returned: bool = not bool(sm.get("is_skill_equipped"))

	# 3C. E Grapple works immediately after jump + _parapet_mantle_dir resets on teleport & landing
	var gc: Variant = player.get("grapple_controller")
	if is_instance_valid(gc) and gc.has_method("force_reset"):
		gc.call("force_reset")
	var start_pos := Vector3(-28.0, 0.2, -35.0)
	var target_roof := Vector3(-28.0, 16.9, -59.0)
	var d_vec := target_roof - (start_pos + Vector3(0.0, 1.62, 0.0))
	var aim_yaw := atan2(-(target_roof.x - start_pos.x), -(target_roof.z - start_pos.z))
	var aim_pitch := atan2(d_vec.y, Vector2(d_vec.x, d_vec.z).length())
	player.call("teleport_to", start_pos, aim_yaw, aim_pitch)
	await _wait_physics_frames(10)

	# Simulate jump impulse and immediately trigger grapple on the very next physics frame
	(player as CharacterBody3D).velocity.y = 7.2
	await _wait_physics_frames(1)
	var jump_grapple_attached: bool = bool(player.call("qa_trigger_grapple"))
	await _wait_physics_frames(6)
	var jump_grapple_still_active: bool = is_instance_valid(gc) and bool(gc.get("is_grappling"))
	if is_instance_valid(gc) and gc.has_method("release_grapple"):
		gc.call("release_grapple", false)

	# Verify _parapet_mantle_dir resets on teleport_to and on landing
	player.set("_parapet_mantle_dir", Vector3(0.0, 0.0, -1.0))
	player.call("teleport_to", Vector3(0.0, 2.2, 20.0), 0.0, 0.0)
	var mantle_reset_on_teleport: bool = (player.get("_parapet_mantle_dir") as Vector3).length_squared() < 0.0001

	player.set("_parapet_mantle_dir", Vector3(1.0, 0.0, 0.0))
	for _lf in range(90):
		await _wait_physics_frames(1)
		if (player as CharacterBody3D).is_on_floor():
			break
	var mantle_reset_on_landing: bool = (player as CharacterBody3D).is_on_floor() and (player.get("_parapet_mantle_dir") as Vector3).length_squared() < 0.0001

	var ok: bool = (
		tuning_ok
		and cfg_rifle_inf and cfg_sniper_inf
		and init_vert_ok and rmb_horiz_ok and reequip_resets_vert_ok
		and deployed_count == 4 and active_walls_matching >= 4 and wall_auto_returned
		and q_launched and q_auto_returned
		and jump_grapple_attached and jump_grapple_still_active
		and mantle_reset_on_teleport and mantle_reset_on_landing
	)
	var details := tuning_details.duplicate()
	details["cfg_infinite_reserve"] = cfg_rifle_inf and cfg_sniper_inf
	details["wall_orient_reset_ok"] = init_vert_ok and rmb_horiz_ok and reequip_resets_vert_ok
	details["deployed_walls"] = deployed_count
	details["active_walls_uncapped"] = active_walls_matching
	details["wall_auto_returned"] = wall_auto_returned
	details["q_auto_returned"] = q_launched and q_auto_returned
	details["jump_grapple_ok"] = jump_grapple_attached and jump_grapple_still_active
	details["mantle_reset_teleport"] = mantle_reset_on_teleport
	details["mantle_reset_landing"] = mantle_reset_on_landing
	_record_check("wave1_3_tuning_and_locked_skills", ok, details)


# ---------------------------------------------------------------------------
# Test 4: Glass Penetration & 3-Way Hitmarker / FFA -1 Sentinel
# ---------------------------------------------------------------------------
func _test_4_glass_penetration_and_ffa_sentinel() -> void:
	await _start_clean_ffa_match(2)
	var player := _get_player()
	var bot_mgr: Variant = _main.get("bot_manager")
	var campus: Variant = _main.get("campus_world")
	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null
	var wm: Variant = player.get("weapon_manager") if is_instance_valid(player) else null
	if not is_instance_valid(player) or not is_instance_valid(bot_mgr) or not is_instance_valid(dest) or not is_instance_valid(wm):
		_record_check("wave1_4_glass_pen_and_ffa_sentinel", false, {"error": "missing core subsystem"})
		return

	bot_mgr.call("set_combat_enabled", false)
	player.call("set_input_enabled", false)

	# 4A. _detect_surface_type recognizes material_key == "glass" even without "glass" in node name
	var dummy_glass := StaticBody3D.new()
	dummy_glass.name = "FacadeBatchCollider"
	dummy_glass.set_meta("material_key", "glass")
	var detected_glass: String = str(wm.call("_detect_surface_type", dummy_glass, Vector3.ZERO))
	dummy_glass.free()

	# 4B. Live CS/LR4 sniper shot through a GlassBatchCollider hitting an intact bot 6m behind it on clear plaza lane
	var glass_origin := Vector3(7.0, 0.0, 19.0)
	var glass_panel_idx: int = int(dest.call(
		"register_window_glass_batch",
		"qa_glass_test",
		glass_origin,
		Basis.IDENTITY,
		6.0,
		3.0,
		[Rect2(0.0, 0.0, 6.0, 3.0)],
		"glass_window",
		0.5,
		0.5
	))
	var bots: Array = bot_mgr.call("get_all_bots")
	var victim_bot := bots[0] as CharacterBody3D
	var bot_pos := Vector3(10.0, 0.2, 13.0)
	victim_bot.global_position = bot_pos
	victim_bot.velocity = Vector3.ZERO
	victim_bot.set("hp", 100.0)
	# Park second bot away
	if bots.size() > 1 and is_instance_valid(bots[1]):
		(bots[1] as Node3D).global_position = Vector3(-40.0, 0.2, 60.0)

	wm.call("switch_weapon", "sniper")
	wm.call("reset_weapons")
	wm.call("switch_weapon", "sniper")
	player.call("qa_set_ads", true)
	var shoot_pos := Vector3(10.0, 0.2, 25.0)
	var aim_tgt := bot_pos + Vector3(0.0, 1.15, 0.0)
	var eye_p := shoot_pos + Vector3(0.0, 1.62, 0.0)
	var dv := aim_tgt - eye_p
	player.call("teleport_to", shoot_pos, atan2(-dv.x, -dv.z), atan2(dv.y, Vector2(dv.x, dv.z).length()))
	await _wait_physics_frames(6)

	var panels_arr: Array = dest.get("_panels") as Array
	var glass_alive_before: int = int((panels_arr[glass_panel_idx] as Dictionary).get("alive_count", 0)) if glass_panel_idx >= 0 else 0
	var bot_hp_before: float = float(victim_bot.get("hp"))
	_hitmarker_events.clear()
	var sniper_fired: bool = bool(player.call("qa_fire_once"))
	await _wait_physics_frames(4)
	var glass_alive_after: int = int((panels_arr[glass_panel_idx] as Dictionary).get("alive_count", 0)) if glass_panel_idx >= 0 else 0
	var bot_hp_after: float = float(victim_bot.get("hp"))

	var glass_shattered: bool = glass_alive_after < glass_alive_before
	var bot_hit_through_glass: bool = bot_hp_after < bot_hp_before
	var hitmarker_ok: bool = not _hitmarker_events.is_empty()
	var glass_pen_ok: bool = (detected_glass == "glass") and sniper_fired and glass_shattered and bot_hit_through_glass and hitmarker_ok

	# 4C. FFA -1 team sentinel on GameEvents.actor_killed & no double-emit on local death
	_actor_killed_events.clear()
	victim_bot.call("take_damage", 200.0, "rifle", str(player.get("actor_id")), str(player.get("actor_name")), victim_bot.global_position, Vector3.ZERO, false)
	await _wait_frames(2)
	var bot_kill_count: int = _actor_killed_events.size()
	var bot_kill_vteam: int = int(_actor_killed_events[0].get("victim_team", 99)) if bot_kill_count >= 1 else 99
	var bot_kill_kteam: int = int(_actor_killed_events[0].get("killer_team", 99)) if bot_kill_count >= 1 else 99

	_actor_killed_events.clear()
	player.set("_spawn_invuln_timer", 0.0)
	player.call("take_damage", 250.0, "rifle", str(victim_bot.get("actor_id")), str(victim_bot.get("actor_name")), player.global_position, Vector3.ZERO, false)
	await _wait_frames(2)
	var player_kill_count: int = _actor_killed_events.size()
	var player_kill_vteam: int = int(_actor_killed_events[0].get("victim_team", 99)) if player_kill_count >= 1 else 99
	var player_kill_kteam: int = int(_actor_killed_events[0].get("killer_team", 99)) if player_kill_count >= 1 else 99

	var ffa_sentinel_ok: bool = (
		bot_kill_count == 1 and bot_kill_vteam == -1 and bot_kill_kteam == -1
		and player_kill_count == 1 and player_kill_vteam == -1 and player_kill_kteam == -1
	)

	var ok: bool = glass_pen_ok and ffa_sentinel_ok
	_record_check("wave1_4_glass_pen_and_ffa_sentinel", ok, {
		"detected_glass_meta": detected_glass,
		"sniper_fired": sniper_fired,
		"glass_alive_before": glass_alive_before,
		"glass_alive_after": glass_alive_after,
		"bot_hp_before": snappedf(bot_hp_before, 0.1),
		"bot_hp_after": snappedf(bot_hp_after, 0.1),
		"glass_pen_ok": glass_pen_ok,
		"bot_kill_emit_count": bot_kill_count,
		"bot_kill_teams": [bot_kill_vteam, bot_kill_kteam],
		"player_kill_emit_count": player_kill_count,
		"player_kill_teams": [player_kill_vteam, player_kill_kteam],
		"ffa_sentinel_ok": ffa_sentinel_ok,
	})


# ---------------------------------------------------------------------------
# Test 5: Clean Return to Menu & Zero Orphan Nodes
# ---------------------------------------------------------------------------
func _test_5_clean_exit_orphans() -> void:
	if _main.has_method("return_to_menu"):
		_main.call("return_to_menu")
	await _wait_frames(14)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var ok: bool = (orphans == 0)
	_record_check("wave1_5_clean_exit_zero_orphans", ok, {"orphans": orphans})


# ---------------------------------------------------------------------------
# Signal & Helper Utilities
# ---------------------------------------------------------------------------
func _on_actor_killed(
	victim_name: String,
	victim_team: int,
	killer_name: String,
	killer_team: int,
	weapon_id: String,
	is_headshot: bool,
	is_debris_crush: bool
) -> void:
	_actor_killed_events.append({
		"victim_name": victim_name,
		"victim_team": victim_team,
		"killer_name": killer_name,
		"killer_team": killer_team,
		"weapon_id": weapon_id,
		"is_headshot": is_headshot,
		"is_debris_crush": is_debris_crush,
	})


func _on_hit_marker(is_headshot: bool, is_kill: bool, damage: float) -> void:
	_hitmarker_events.append({
		"is_headshot": is_headshot,
		"is_kill": is_kill,
		"damage": damage,
	})


func _start_clean_ffa_match(bot_count: int) -> void:
	if _main.has_method("start_match"):
		_main.call("start_match", {
			"mode": "ffa",
			"bot_count": bot_count,
			"difficulty": "normal",
			"target_score": 99,
			"match_duration": 600.0,
		})
	await _wait_frames(18)


func _get_player() -> Node3D:
	if not is_instance_valid(_main):
		return null
	var v: Variant = _main.get("player")
	if is_instance_valid(v) and v is Node3D:
		return v as Node3D
	return null


func _record_check(check_name: String, passed: bool, details: Dictionary) -> void:
	_checks.append({"name": check_name, "passed": passed, "details": details})
	print("[WAVE1_QA] %s | %s | %s" % ["PASS" if passed else "FAIL", check_name, JSON.stringify(details)])


func _wait_frames(count: int) -> void:
	for _i in range(count):
		await get_tree().process_frame


func _wait_physics_frames(count: int) -> void:
	for _i in range(count):
		await get_tree().physics_frame


func _wait_seconds(sec: float) -> void:
	var start_ms: int = Time.get_ticks_msec()
	var limit_ms: int = int(sec * 1000.0)
	while Time.get_ticks_msec() - start_ms < limit_ms:
		await get_tree().process_frame

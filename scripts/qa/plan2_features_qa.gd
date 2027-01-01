extends Node
## Plan 2 Black-Box Acceptance QA Suite (Headless-Safe, v4.6.0 -> v4.7.0)
## Verifies all 4 Pillars via --headless --path e:\ustcgame -- --qa-script res://scripts/qa/plan2_features_qa.gd:
##   Pillar 1: Domination (3 zones, -1..+1 capture, contested freeze, +150 personal, +5/2s tick,
##             _dom network roundtrip & client interp, HUD/minimap, Bot AI) & Sandbox (0 bots,
##             1800s timer, 2.5s Q/F cooldowns, zero auto-victory, restore campus, wing collapse)
##             & Quick Deploy / Lobby defaults & 4-mode exposure.
##   Pillar 2: Crouch-Slide (floor & >=7.2m/s gate, 12.2->3.1m/s, 1.02m/0.80m/7deg, jump-cancel
##             slide-hop, grapple-cancel, 1.1s CD, teleport/respawn reset), Quantum Supply Drops
##             (deterministic seed, inbound->landed->hit-to-open/touch-to-open, all 3 20s buffs,
##             _drop/_buffs network replication, expiry/death reset), Multi-Kill / Streak /
##             Style Kills & Post-Match MVP / Personal Stats / Gold Title Badges.
##   Pillar 3: 14 Energy Canisters (LAYER_DESTRUCTIBLE, clear of spawns, 35 HP -> 0.35s fuse ->
##             3.2m blast & staggered chain), 4 Updraft Vents (Player & Bot >=13.5 launch + 0.45s
##             debounce + cancel slide/grapple), CampusAmbience & AudioManager (quality scaling,
##             swallow flock Y=24..36m, indoor attenuation 1.0->0.28, mute/pause -80 dB, 0 orphans).

const _GameConfig := preload("res://scripts/core/game_config.gd")
const _DominationManagerScript := preload("res://scripts/world/domination_manager.gd")
const _SupplyDropManagerScript := preload("res://scripts/world/supply_drop_manager.gd")

var _main: Node = null
var _checks: Array[Dictionary] = []
var _dom_events: Array[Dictionary] = []
var _match_ended_events: Array[Dictionary] = []


func run_qa(main_node: Node) -> void:
	_main = main_node
	print("[PLAN2_QA] Starting Plan 2 Headless Acceptance Suite")
	await _wait_frames(12)

	var ev := get_node_or_null("/root/GameEvents")
	if is_instance_valid(ev):
		if ev.has_signal("domination_point_updated") and not ev.is_connected("domination_point_updated", _on_dom_updated):
			ev.connect("domination_point_updated", _on_dom_updated)
		if ev.has_signal("match_ended") and not ev.is_connected("match_ended", _on_match_ended):
			ev.connect("match_ended", _on_match_ended)

	await _test_p1_defaults_and_4modes()
	await _test_p1_domination_mode()
	await _test_p1_sandbox_mode()
	await _test_p2_crouch_slide()
	await _test_p2_quantum_supply_drops()
	await _test_p2_medals_and_mvp()
	await _test_p3_energy_canisters_and_updrafts()
	await _test_p3_ambience_and_audio()
	await _test_clean_exit_zero_orphans()

	if is_instance_valid(ev):
		if ev.has_signal("domination_point_updated") and ev.is_connected("domination_point_updated", _on_dom_updated):
			ev.disconnect("domination_point_updated", _on_dom_updated)
		if ev.has_signal("match_ended") and ev.is_connected("match_ended", _on_match_ended):
			ev.disconnect("match_ended", _on_match_ended)

	var passed_count: int = 0
	var failed_names: Array[String] = []
	for c in _checks:
		if bool(c.get("passed", false)):
			passed_count += 1
		else:
			failed_names.append(str(c.get("name", "unknown")))

	var all_passed: bool = failed_names.is_empty() and passed_count == _checks.size() and _checks.size() > 0
	print("[PLAN2_QA_SUMMARY] passed=%d/%d all_passed=%s failed=%s" % [
		passed_count, _checks.size(), str(all_passed), str(failed_names)
	])
	await _wait_frames(3)
	get_tree().quit(0 if all_passed else 1)


# ---------------------------------------------------------------------------
# Pillar 1A: Quick Deploy & Lobby Defaults + 4-Mode Exposure
# ---------------------------------------------------------------------------
func _test_p1_defaults_and_4modes() -> void:
	var hud: Variant = _main.get("game_hud")
	if not is_instance_valid(hud):
		_record_check("p1_defaults_and_4modes", false, {"error": "game_hud missing"})
		return

	var selected: Dictionary = hud.call("get_selected_settings") as Dictionary
	var quick_ffa_ok: bool = str(selected.get("mode", "")) == "ffa" and int(selected.get("bot_count", -1)) == 5

	var mode_btns: Variant = hud.get("_mode_buttons")
	var expected_modes: Array[String] = ["ffa", "tdm", "domination", "sandbox"]
	var expected_labels: Dictionary = {
		"ffa": "混战模式",
		"tdm": "红蓝对抗",
		"domination": "据点争夺",
		"sandbox": "自由沙盒",
	}
	var sp_modes_ok: bool = mode_btns is Dictionary
	if sp_modes_ok:
		var mb := mode_btns as Dictionary
		for mk in expected_modes:
			if not mb.has(mk) or not is_instance_valid(mb[mk]):
				sp_modes_ok = false
				break
			var lbl: String = str((mb[mk] as Object).get("label_text"))
			if lbl != str(expected_labels[mk]):
				sp_modes_ok = false
				break

	var lobby: Variant = hud.call("get_lobby_panel") if hud.has_method("get_lobby_panel") else null
	var lobby_defaults_ok: bool = false
	var lobby_modes_ok: bool = false
	if is_instance_valid(lobby):
		var l_bots: int = int(lobby.get("_host_bot_count"))
		var l_tmode: String = str(lobby.get("_host_transport_mode"))
		var l_tbtns: Variant = lobby.get("_host_transport_btns")
		var has_global_lbl: bool = (
			l_tbtns is Dictionary
			and (l_tbtns as Dictionary).has("eos")
			and is_instance_valid((l_tbtns as Dictionary)["eos"])
			and str(((l_tbtns as Dictionary)["eos"] as Object).get("label_text")) == "全球联机"
		)
		lobby_defaults_ok = (l_bots == 4) and (l_tmode == "eos") and has_global_lbl
		var l_mbtns: Variant = lobby.get("_host_mode_btns")
		lobby_modes_ok = l_mbtns is Dictionary
		if lobby_modes_ok:
			var lm := l_mbtns as Dictionary
			for mk in expected_modes:
				if not lm.has(mk) or not is_instance_valid(lm[mk]):
					lobby_modes_ok = false
					break
				if str((lm[mk] as Object).get("label_text")) != str(expected_labels[mk]):
					lobby_modes_ok = false
					break

	var ok: bool = quick_ffa_ok and sp_modes_ok and lobby_defaults_ok and lobby_modes_ok
	_record_check("p1_defaults_and_4modes", ok, {
		"quick_ffa_5_ok": quick_ffa_ok,
		"sp_4modes_ok": sp_modes_ok,
		"lobby_4bots_global_ok": lobby_defaults_ok,
		"lobby_4modes_ok": lobby_modes_ok,
	})


# ---------------------------------------------------------------------------
# Pillar 1B: Domination Mode (3 Points, Capture/Contest, Score, MP Sync, HUD/Radar, AI)
# ---------------------------------------------------------------------------
func _test_p1_domination_mode() -> void:
	_dom_events.clear()
	_main.call("start_match", {
		"mode": "domination",
		"bot_count": 4,
		"difficulty": "normal",
		"target_score": 500,
	})
	await _wait_frames(18)

	var dom: Variant = _main.get("domination_manager")
	var player := _get_player()
	var bot_mgr: Variant = _main.get("bot_manager")
	var hud: Variant = _main.get("game_hud")
	if not is_instance_valid(dom) or not is_instance_valid(player) or not is_instance_valid(bot_mgr) or not is_instance_valid(hud):
		_record_check("p1_domination_mode", false, {"error": "missing domination/player/bot/hud"})
		return

	bot_mgr.call("set_combat_enabled", false)
	player.call("set_input_enabled", false)

	# 1. Verify 3 iconic points A, B, C
	var pts: Array = dom.call("get_points_state") as Array
	var pt_map: Dictionary = {}
	for raw_p in pts:
		if raw_p is Dictionary:
			var pd := raw_p as Dictionary
			pt_map[str(pd.get("id", ""))] = pd
	var pts_ok: bool = (
		pts.size() == 3
		and pt_map.has("A") and str((pt_map["A"] as Dictionary).get("name", "")) == "一教前庭"
		and ((pt_map["A"] as Dictionary).get("pos") as Vector3).distance_to(Vector3(0.0, 0.0, -40.0)) < 0.1
		and pt_map.has("B") and str((pt_map["B"] as Dictionary).get("name", "")) == "郭沫若广场"
		and ((pt_map["B"] as Dictionary).get("pos") as Vector3).distance_to(Vector3(0.0, 0.0, 34.0)) < 0.1
		and pt_map.has("C") and str((pt_map["C"] as Dictionary).get("name", "")) == "天使路/水上报告厅"
		and ((pt_map["C"] as Dictionary).get("pos") as Vector3).distance_to(Vector3(75.3, 0.0, 22.0)) < 0.1
	)

	# 2. Park all bots away from Point A, place blue player at Point A -> capture progression 0 -> +1.0
	var bots: Array = bot_mgr.call("get_all_bots")
	var red_bot: CharacterBody3D = null
	for raw_b in bots:
		if is_instance_valid(raw_b) and raw_b is CharacterBody3D:
			var b := raw_b as CharacterBody3D
			b.global_position = Vector3(-45.0, 0.2, 80.0)
			b.velocity = Vector3.ZERO
			if str(b.get("team")) == "red" and red_bot == null:
				red_bot = b
	player.call("teleport_to", Vector3(0.0, 0.2, -40.0), 0.0, 0.0)
	await _wait_physics_frames(4)

	# Step ticks deterministically to verify capture progression, +150 personal bonus, and +5/2s passive score tick
	dom.call("reset")
	_dom_events.clear()
	var tick_mid: Dictionary = dom.call("tick", 2.0, [player]) as Dictionary
	var prog_mid: float = _find_point_float(tick_mid.get("points", []), "A", "progress", 0.0)
	var mid_ok: bool = prog_mid > 0.25 and prog_mid < 1.0

	# Complete capture (total > 6.25s)
	for _s in range(6):
		dom.call("tick", 1.0, [player])
	var tick_cap: Dictionary = dom.call("tick", 1.0, [player]) as Dictionary
	var owner_after_blue: int = _find_point_int(tick_cap.get("points", []), "A", "owner", -1)
	var prog_after_blue: float = _find_point_float(tick_cap.get("points", []), "A", "progress", 0.0)
	var dom_signal_ok: bool = not _dom_events.is_empty()

	# Also verify main._process awards +150 personal objective_score on live capture & +5 team score every 2.0s
	dom.call("reset")
	var st_before: Dictionary = _main.call("_ensure_actor_stats", str(player.get("actor_id"))) as Dictionary
	var obj_before: int = int(st_before.get("objective_score", 0))
	var blue_before: int = int((_main.get("team_scores") as Dictionary).get(_GameConfig.TEAM_DEFENDERS, 0))
	for _f in range(9):
		_main.call("_process", 1.0)
	var st_after: Dictionary = _main.call("_ensure_actor_stats", str(player.get("actor_id"))) as Dictionary
	var obj_after: int = int(st_after.get("objective_score", 0))
	var blue_after: int = int((_main.get("team_scores") as Dictionary).get(_GameConfig.TEAM_DEFENDERS, 0))
	var personal_bonus_ok: bool = (obj_after - obj_before) >= 150
	var passive_tick_ok: bool = (blue_after - blue_before) >= 5

	# Verify exact +5 per held zone per 2.0s tick in DominationManager
	dom.call("reset")
	for _s2 in range(7):
		dom.call("tick", 1.0, [player])
	# Now Point A is owned by blue and _score_tick_accum was consumed at even 2s boundaries; reset accum via fresh 2.0s tick
	dom.set("_score_tick_accum", 0.0)
	var exact_tick: Dictionary = dom.call("tick", 2.0, [player]) as Dictionary
	var exact_plus5_ok: bool = int(exact_tick.get("blue_delta", -1)) == 5 and int(exact_tick.get("red_delta", -1)) == 0

	# 3. Contested freeze when both teams inside Point A
	var contested_freeze_ok: bool = false
	if is_instance_valid(red_bot):
		red_bot.global_position = Vector3(1.5, 0.2, -40.0)
		var prog_pre_contest: float = _find_point_float(dom.call("get_points_state"), "A", "progress", 0.0)
		var c_res: Dictionary = dom.call("tick", 2.0, [player, red_bot]) as Dictionary
		var is_cont: bool = _find_point_bool(c_res.get("points", []), "A", "contested", false)
		var prog_post_contest: float = _find_point_float(c_res.get("points", []), "A", "progress", 0.0)
		contested_freeze_ok = is_cont and absf(prog_post_contest - prog_pre_contest) < 0.001

		# 4. Enemy capture to -1.0 when only red inside
		player.call("teleport_to", Vector3(45.0, 0.2, 80.0), 0.0, 0.0)
		for _sr in range(14):
			dom.call("tick", 1.0, [red_bot])
		var red_owner: int = _find_point_int(dom.call("get_points_state"), "A", "owner", -1)
		var red_prog: float = _find_point_float(dom.call("get_points_state"), "A", "progress", 0.0)
		var red_capture_ok: bool = (red_owner == 1) and (red_prog <= -0.99)
		contested_freeze_ok = contested_freeze_ok and red_capture_ok

	# 5. _dom network snapshot round-trip + client smooth interpolation
	var net_dom: Array = dom.call("get_network_state") as Array
	var client_dom: Node3D = _DominationManagerScript.new() as Node3D
	_main.add_child(client_dom)
	client_dom.call("apply_network_state", net_dom)
	var interp_prog0: float = _find_point_float(client_dom.call("get_points_state"), "A", "visual_progress", 99.0)
	client_dom.call("apply_network_state", [{"id": "A", "owner": 0, "capturing": 0, "progress": 0.85, "contested": false}])
	client_dom.call("_process", 0.08)
	var interp_prog1: float = _find_point_float(client_dom.call("get_points_state"), "A", "visual_progress", 0.0)
	client_dom.call("_process", 0.40)
	var interp_prog2: float = _find_point_float(client_dom.call("get_points_state"), "A", "visual_progress", 0.0)
	var net_interp_ok: bool = (
		net_dom.size() == 3
		and absf(interp_prog0) <= 1.01
		and interp_prog1 > interp_prog0
		and interp_prog2 >= interp_prog1
		and interp_prog2 <= 0.86
	)
	_main.remove_child(client_dom)
	client_dom.call("cleanup")
	client_dom.free()

	# 6. HUD A/B/C strip & zone progress bar + Minimap A/B/C circles
	player.call("teleport_to", Vector3(0.0, 0.2, 34.0), 0.0, 0.0) # Inside Point B
	await _wait_frames(3)
	var strip: Variant = hud.get("_dom_strip_widget")
	var mm: Variant = hud.call("get_minimap")
	var hud_strip_ok: bool = (
		is_instance_valid(strip)
		and bool((strip as CanvasItem).visible)
		and ((strip as Control).get("points_state") as Array).size() == 3
		and bool(((strip as Control).get("player_zone_status") as Dictionary).get("in_zone", false))
		and (strip as Control).custom_minimum_size.y >= 54.0
	)
	var minimap_dom_ok: bool = (
		is_instance_valid(mm)
		and str(mm.get("_game_mode")) == "domination"
		and (mm.get("_domination_points_state") as Array).size() == 3
	)

	# 7. Bot AI objective targeting in domination mode
	var bot_ai_ok: bool = false
	if is_instance_valid(red_bot):
		dom.call("reset")
		bot_mgr.call("set_match_context", "domination", dom.call("get_points_state"), {})
		bot_mgr.call("set_combat_enabled", true)
		red_bot.global_position = Vector3(4.0, 0.2, -10.0)
		red_bot.set("_dom_eval_timer", 0.0)
		red_bot.set("_has_dom_goal", false)
		await _wait_physics_frames(15)
		var b_has_goal: bool = bool(red_bot.get("_has_dom_goal"))
		var b_goal_id: String = str(red_bot.get("_dom_goal_id"))
		bot_ai_ok = b_has_goal and (b_goal_id in ["A", "B", "C"])
		bot_mgr.call("set_combat_enabled", false)

	var ok: bool = (
		pts_ok and mid_ok and owner_after_blue == 0 and prog_after_blue >= 0.99
		and dom_signal_ok and personal_bonus_ok and passive_tick_ok and exact_plus5_ok
		and contested_freeze_ok and net_interp_ok and hud_strip_ok and minimap_dom_ok and bot_ai_ok
	)
	_record_check("p1_domination_mode", ok, {
		"pts_ok": pts_ok,
		"capture_progression_ok": mid_ok and owner_after_blue == 0,
		"dom_signal_ok": dom_signal_ok,
		"personal_bonus_150_ok": personal_bonus_ok,
		"passive_5pt_2s_ok": passive_tick_ok and exact_plus5_ok,
		"contested_and_enemy_capture_ok": contested_freeze_ok,
		"net_interp_ok": net_interp_ok,
		"hud_strip_ok": hud_strip_ok,
		"minimap_dom_ok": minimap_dom_ok,
		"bot_ai_ok": bot_ai_ok,
	})


# ---------------------------------------------------------------------------
# Pillar 1C: Sandbox Mode (0 Bots, 1800s, 2.5s Q/F CDs, Restore & Wing Collapse)
# ---------------------------------------------------------------------------
func _test_p1_sandbox_mode() -> void:
	_main.call("start_match", {
		"mode": "sandbox",
		"bot_count": 0,
	})
	await _wait_frames(18)

	var player := _get_player()
	var bot_mgr: Variant = _main.get("bot_manager")
	var hud: Variant = _main.get("game_hud")
	var cw: Variant = _main.get("campus_world")
	var ds: Variant = cw.get("destruction_system") if is_instance_valid(cw) else null
	var dg: Variant = cw.get("destructible_ground") if is_instance_valid(cw) else null
	var ipm: Variant = cw.call("get_interactive_props_manager") if is_instance_valid(cw) else null
	var sm: Variant = player.get("skill_manager") if is_instance_valid(player) else null
	if not is_instance_valid(player) or not is_instance_valid(bot_mgr) or not is_instance_valid(hud) or not is_instance_valid(ds) or not is_instance_valid(sm):
		_record_check("p1_sandbox_mode", false, {"error": "missing sandbox subsystems"})
		return

	var zero_bots_ok: bool = (bot_mgr.call("get_all_bots") as Array).is_empty()
	var timer_init: float = float(_main.get("match_time_remaining"))
	var timer_1800_ok: bool = absf(timer_init - 1800.0) <= 2.0
	var cd_25_ok: bool = absf(float(sm.get("cooldown_duration")) - 2.5) < 0.01 and absf(float(sm.get("barrier_cooldown_duration")) - 2.5) < 0.01

	# Advance 30 frames with 0 bots: must NOT auto-end or crash
	await _wait_physics_frames(30)
	var no_auto_victory_ok: bool = bool(_main.get("in_match")) and not bool(_main.get("match_ended_flag"))

	var sb_row: Variant = hud.get("_sandbox_pause_row")
	var sb_ui_ok: bool = is_instance_valid(sb_row) and bool((sb_row as CanvasItem).visible)
	var ws: Variant = hud.get("_winged_scoreboard")
	var scoreboard_sandbox_ok: bool = is_instance_valid(ws) and str(ws.get("mode_str")) == "sandbox"

	# Destroy blocks, carve ground crater, and detonate canister
	ds.call("apply_explosion", Vector3(-48.0, 2.0, -59.0), 4.0, 140.0, "player", "Tester")
	if is_instance_valid(dg):
		dg.call("carve_crater_for_explosion", Vector3(0.0, 0.0, 50.0), 3.2, "player", "Tester", null, false, 1958)
	if is_instance_valid(ipm):
		ipm.call("damage_canister", "can_plaza_nw_walk", 50.0, "player", "Tester")
		ipm.call("tick", 0.45, [])
	await _wait_frames(3)

	var destroyed_before: int = int(ds.call("get_destroyed_block_count"))
	var craters_before: int = int(dg.call("get_crater_count")) if is_instance_valid(dg) else 0
	var can_state_before: String = str(ipm.call("get_canister_state", "can_plaza_nw_walk")) if is_instance_valid(ipm) else ""
	var timer_before_restore: float = float(_main.get("match_time_remaining"))

	_main.call("sandbox_restore_campus")
	await _wait_frames(3)

	var destroyed_after: int = int(ds.call("get_destroyed_block_count"))
	var craters_after: int = int(dg.call("get_crater_count")) if is_instance_valid(dg) else 0
	var can_state_after: String = str(ipm.call("get_canister_state", "can_plaza_nw_walk")) if is_instance_valid(ipm) else ""
	var timer_after_restore: float = float(_main.get("match_time_remaining"))
	var restore_ok: bool = (
		destroyed_before > 0 and destroyed_after == 0
		and craters_before > 0 and craters_after == 0
		and can_state_before == "exploded" and can_state_after == "intact"
		and timer_after_restore <= timer_before_restore + 0.05
		and timer_after_restore < 1799.9
	)

	var wings_before: int = int(ds.call("get_collapsed_wing_count"))
	_main.call("sandbox_trigger_wing_collapse")
	await _wait_frames(4)
	var wings_after: int = int(ds.call("get_collapsed_wing_count"))
	var collapse_ok: bool = wings_after == wings_before + 1

	var ok: bool = zero_bots_ok and timer_1800_ok and cd_25_ok and no_auto_victory_ok and sb_ui_ok and scoreboard_sandbox_ok and restore_ok and collapse_ok
	_record_check("p1_sandbox_mode", ok, {
		"zero_bots_ok": zero_bots_ok,
		"timer_1800_ok": timer_1800_ok,
		"cd_2_5s_ok": cd_25_ok,
		"no_auto_victory_ok": no_auto_victory_ok,
		"sandbox_ui_ok": sb_ui_ok and scoreboard_sandbox_ok,
		"restore_ok": restore_ok,
		"collapse_ok": collapse_ok,
	})


# ---------------------------------------------------------------------------
# Pillar 2A: Tactical Crouch-Slide
# ---------------------------------------------------------------------------
func _test_p2_crouch_slide() -> void:
	_main.call("start_match", {"mode": "ffa", "bot_count": 2, "target_score": 50})
	await _wait_frames(16)

	var player := _get_player()
	var bot_mgr: Variant = _main.get("bot_manager")
	if not is_instance_valid(player) or not is_instance_valid(bot_mgr):
		_record_check("p2_crouch_slide", false, {"error": "player or bot_manager missing"})
		return

	bot_mgr.call("set_combat_enabled", false)
	player.call("set_input_enabled", false)

	# 1. Floor + speed < 7.2 m/s MUST NOT slide
	var slide_spot := Vector3(9.0, 0.15, 62.0)
	player.call("teleport_to", slide_spot, 0.0, 0.0)
	for _wf in range(25):
		await _wait_physics_frames(1)
		if (player as CharacterBody3D).is_on_floor():
			break
	(player as CharacterBody3D).velocity = Vector3(0.0, 0.0, -5.0)
	var slow_rejected: bool = not bool(player.call("qa_trigger_slide"))

	# 2. Mid-air even with speed >= 7.2 m/s MUST NOT slide
	player.call("teleport_to", Vector3(9.0, 4.0, 62.0), 0.0, 0.0)
	await _wait_physics_frames(2)
	(player as CharacterBody3D).velocity = Vector3(0.0, -1.0, -10.0)
	var air_rejected: bool = not bool(player.call("qa_trigger_slide"))

	# 3. Floor + speed >= 7.2 m/s -> 12.2 -> 3.1 m/s burst, 1.02m capsule, 0.80m eye, 7.0 deg roll
	player.call("teleport_to", slide_spot, 0.0, 0.0)
	for _wf2 in range(25):
		await _wait_physics_frames(1)
		if (player as CharacterBody3D).is_on_floor():
			break
	(player as CharacterBody3D).velocity = Vector3(0.0, 0.0, -9.4)
	var started_ok: bool = bool(player.call("qa_trigger_slide"))
	await _wait_physics_frames(2)
	var spd_start: float = Vector2((player as CharacterBody3D).velocity.x, (player as CharacterBody3D).velocity.z).length()

	for _sf in range(32):
		await _wait_physics_frames(1)
	var spd_late: float = Vector2((player as CharacterBody3D).velocity.x, (player as CharacterBody3D).velocity.z).length()
	var cap_h: float = float(player.get("_current_height"))
	var eye_h: float = float(player.get("_current_eye_y"))
	var roll_deg: float = absf(float(player.get("_strafe_roll_deg")))
	var burst_and_geom_ok: bool = (
		started_ok
		and spd_start >= 10.5 and spd_start <= 13.0
		and spd_late < spd_start and spd_late >= 2.8
		and absf(cap_h - 1.02) < 0.09
		and absf(eye_h - 0.80) < 0.09
		and roll_deg >= 5.5
	)

	# Wait for slide to expire naturally + verify 1.1s cooldown blocks immediate re-slide
	await _wait_physics_frames(18)
	(player as CharacterBody3D).velocity = Vector3(0.0, 0.0, -9.4)
	var cd_val: float = float(player.get("_slide_cooldown_timer"))
	var cd_blocked: bool = cd_val > 0.2 and not bool(player.call("qa_trigger_slide"))
	await _wait_physics_frames(75) # > 1.2s at 60Hz

	# 4. Jump-cancel slide-hop preserves ~0.92x momentum
	player.call("teleport_to", slide_spot, 0.0, 0.0)
	for _wf3 in range(25):
		await _wait_physics_frames(1)
		if (player as CharacterBody3D).is_on_floor():
			break
	(player as CharacterBody3D).velocity = Vector3(0.0, 0.0, -9.4)
	var hop_slide: bool = bool(player.call("qa_trigger_slide"))
	await _wait_physics_frames(2)
	var pre_hop_spd: float = Vector2((player as CharacterBody3D).velocity.x, (player as CharacterBody3D).velocity.z).length()
	player.set("_jump_buffer_timer", 0.12)
	await _wait_physics_frames(2)
	var post_hop_spd: float = Vector2((player as CharacterBody3D).velocity.x, (player as CharacterBody3D).velocity.z).length()
	var slide_hop_ok: bool = (
		hop_slide
		and not bool(player.get("_is_sliding"))
		and (player as CharacterBody3D).velocity.y > 4.0
		and post_hop_spd >= pre_hop_spd * 0.82
	)

	# 5. Grapple-cancel + teleport/respawn reset
	player.call("teleport_to", Vector3(-28.0, 0.2, -35.0), 0.0, 0.0)
	await _wait_physics_frames(8)
	(player as CharacterBody3D).velocity = Vector3(0.0, 0.0, -9.4)
	var g_slide: bool = bool(player.call("qa_trigger_slide"))
	# Aim directly at First Teaching Spine wall (Z=-59)
	player.call("teleport_to", Vector3(-28.0, 0.2, -35.0), 0.0, 0.32)
	await _wait_physics_frames(6)
	(player as CharacterBody3D).velocity = Vector3(0.0, 0.0, -9.4)
	g_slide = bool(player.call("qa_trigger_slide"))
	var grappled: bool = bool(player.call("qa_trigger_grapple"))
	await _wait_physics_frames(3)
	var grapple_cancel_ok: bool = g_slide and grappled and not bool(player.get("_is_sliding"))

	# Reset on teleport_to() and respawn()
	player.call("teleport_to", Vector3(0.0, 0.2, 58.0), 0.0, 0.0)
	await _wait_physics_frames(6)
	(player as CharacterBody3D).velocity = Vector3(0.0, 0.0, -9.4)
	var _s2: bool = bool(player.call("qa_trigger_slide"))
	player.call("teleport_to", Vector3(0.0, 0.2, 50.0), 0.0, 0.0)
	var reset_tp_ok: bool = (
		not bool(player.get("_is_sliding"))
		and float(player.get("_slide_cooldown_timer")) == 0.0
		and absf(float(player.get("_current_height")) - 1.75) < 0.01
		and absf(float(player.get("_strafe_roll_deg"))) < 0.01
	)
	player.call("respawn", Vector3(0.0, 0.2, 50.0), 0.0)
	var reset_respawn_ok: bool = (
		not bool(player.get("_is_sliding"))
		and float(player.get("_slide_cooldown_timer")) == 0.0
		and absf(float(player.get("_current_height")) - 1.75) < 0.01
	)

	var ok: bool = slow_rejected and air_rejected and burst_and_geom_ok and cd_blocked and slide_hop_ok and grapple_cancel_ok and reset_tp_ok and reset_respawn_ok
	_record_check("p2_crouch_slide", ok, {
		"slow_rejected": slow_rejected,
		"air_rejected": air_rejected,
		"started_ok": started_ok,
		"spd_start": snappedf(spd_start, 0.05),
		"spd_late": snappedf(spd_late, 0.05),
		"cap_h": snappedf(cap_h, 0.02),
		"eye_h": snappedf(eye_h, 0.02),
		"roll_deg": snappedf(roll_deg, 0.1),
		"burst_and_geom_ok": burst_and_geom_ok,
		"cooldown_blocked": cd_blocked,
		"hop_slide": hop_slide,
		"pre_hop_spd": snappedf(pre_hop_spd, 0.05),
		"post_hop_spd": snappedf(post_hop_spd, 0.05),
		"slide_hop_ok": slide_hop_ok,
		"grapple_cancel_ok": grapple_cancel_ok,
		"reset_tp_and_respawn_ok": reset_tp_ok and reset_respawn_ok,
	})


# ---------------------------------------------------------------------------
# Pillar 2B: Quantum Supply Drops & Overdrive Buffs
# ---------------------------------------------------------------------------
func _test_p2_quantum_supply_drops() -> void:
	_main.call("start_match", {"mode": "ffa", "bot_count": 2, "target_score": 50})
	await _wait_frames(16)

	var sdm: Variant = _main.get("supply_drop_manager")
	var player := _get_player()
	var hud: Variant = _main.get("game_hud")
	var bot_mgr: Variant = _main.get("bot_manager")
	if not is_instance_valid(sdm) or not is_instance_valid(player) or not is_instance_valid(hud) or not is_instance_valid(bot_mgr):
		_record_check("p2_quantum_supply_drops", false, {"error": "missing supply_drop_manager/player/hud"})
		return

	bot_mgr.call("set_combat_enabled", false)
	player.call("set_input_enabled", false)
	player.call("teleport_to", Vector3(25.0, 0.2, 50.0), 0.0, 0.0)

	# 1. Deterministic match_seed scheduling
	sdm.call("reset", 424242, "ffa")
	var d1: Dictionary = sdm.call("tick", 25.1, [], true) as Dictionary
	sdm.call("reset", 424242, "ffa")
	var d2: Dictionary = sdm.call("tick", 25.1, [], true) as Dictionary
	var det_ok: bool = (
		str(d1.get("event", "")) == "inbound"
		and str(d1.get("loc_name", "")) != ""
		and str(d1.get("loc_name", "")) == str(d2.get("loc_name", ""))
		and (d1.get("pos") as Vector3).distance_to(d2.get("pos") as Vector3) < 0.01
		and str(d1.get("buff_id", "")) == str(d2.get("buff_id", ""))
	)

	# 2. inbound -> landed -> hit-to-open (100 HP)
	var land_res: Dictionary = sdm.call("tick", 6.1, [], true) as Dictionary
	var landed_ok: bool = str(land_res.get("event", "")) == "landed"
	var hit1: Dictionary = sdm.call("damage_pod", 40.0, "player", -1) as Dictionary
	var hit2: Dictionary = sdm.call("damage_pod", 60.0, "player", -1) as Dictionary
	var hit_open_ok: bool = (
		bool(hit1.get("hit", false)) and not bool(hit1.get("opened", false)) and absf(float(hit1.get("hp", -1.0)) - 60.0) < 0.1
		and bool(hit2.get("hit", false)) and bool(hit2.get("opened", false)) and absf(float(hit2.get("hp", -1.0))) < 0.1
	)

	# 3. Touch-to-open (2.4m proximity)
	sdm.call("reset", 7777, "ffa")
	var trig: Dictionary = sdm.call("trigger_manual_drop", 0, "overclock") as Dictionary
	var drop_pos: Vector3 = trig.get("pos", Vector3.ZERO) as Vector3
	sdm.call("tick", 6.1, [], true)
	player.call("teleport_to", drop_pos + Vector3(1.5, 0.0, 0.0), 0.0, 0.0)
	var touch_res: Dictionary = sdm.call("tick", 0.05, [player], true) as Dictionary
	var touch_open_ok: bool = str(touch_res.get("event", "")) == "opened" and str(touch_res.get("claimer_id", "")) == str(player.get("actor_id"))

	# 4. All 3 Overdrive Buffs + expiry + death reset
	var sm: Variant = player.get("skill_manager")
	var gc: Variant = player.get("grapple_controller")
	var wm: Variant = player.get("weapon_manager")

	# 4A. "overclock": 2.5x Q recharge + instant +1 charge
	sm.set("charges", 0)
	sm.set("recharge_timer", 0.0)
	_main.call("_grant_supply_buff_to_actor", str(player.get("actor_id")), "overclock")
	var oc_ok: bool = (
		int(sm.get("charges")) == 1
		and absf(float(sm.get("_bomb_recharge_rate_scale")) - 2.5) < 0.01
		and absf(float(sm.get("barrier_cooldown_duration")) - 9.0) < 0.01
	)

	# 4B. "shield": +50 overshield absorbed BEFORE hp + 15% sprint
	_main.call("_grant_supply_buff_to_actor", str(player.get("actor_id")), "shield")
	var gauge: Variant = hud.get("_hp_gauge")
	var sh_before: float = float(_main.call("_get_actor_shield", str(player.get("actor_id"))))
	var gauge_sh_before: float = float(gauge.get("overshield_hp")) if is_instance_valid(gauge) else -1.0
	var sprint_scale_ok: bool = absf(float(player.get("_buff_sprint_scale")) - 1.15) < 0.01
	# Apply 30 dmg via main's shield absorption helper (or _host_apply_authoritative_damage)
	var rem_dmg: float = float(_main.call("_absorb_shield_for_actor", str(player.get("actor_id")), 30.0))
	var sh_after: float = float(_main.call("_get_actor_shield", str(player.get("actor_id"))))
	var shield_ok: bool = absf(sh_before - 50.0) < 0.1 and absf(gauge_sh_before - 50.0) < 0.1 and absf(rem_dmg) < 0.01 and absf(sh_after - 20.0) < 0.1 and sprint_scale_ok

	# 4C. "grapple": 0.75s E CD + 1.35x reload
	_main.call("_grant_supply_buff_to_actor", str(player.get("actor_id")), "grapple")
	var grapple_ok: bool = (
		absf(float(gc.get("_cooldown_time")) - 0.75) < 0.01
		and absf(float(wm.get("_reload_speed_scale")) - 1.35) < 0.01
	)

	# 4D. Buff expiration & death reset
	_main.call("_tick_actor_buffs", 20.5)
	var expired_ok: bool = (
		not (_main.get("_actor_buffs") as Dictionary).has(str(player.get("actor_id")))
		and absf(float(gc.get("_cooldown_time")) - 1.6) < 0.05
		and absf(float(wm.get("_reload_speed_scale")) - 1.0) < 0.01
		and absf(float(sm.get("_bomb_recharge_rate_scale")) - 1.0) < 0.01
	)

	_main.call("_grant_supply_buff_to_actor", str(player.get("actor_id")), "shield")
	player.set("_spawn_invuln_timer", 0.0)
	player.call("take_damage", 200.0, "rifle", "bot_1", "墨子号", player.global_position, Vector3.ZERO, false)
	await _wait_frames(2)
	var death_reset_ok: bool = (
		not (_main.get("_actor_buffs") as Dictionary).has(str(player.get("actor_id")))
		and absf(float(player.get("_buff_sprint_scale")) - 1.0) < 0.01
	)
	player.call("respawn", Vector3(0.0, 0.2, 34.0), 0.0)

	# 5. _drop / _buffs network replication roundtrip
	sdm.call("reset", 8888, "ffa")
	sdm.call("trigger_manual_drop", 1, "grapple")
	_main.call("_grant_supply_buff_to_actor", str(player.get("actor_id")), "overclock")
	_main.call("_sync_team_scores_metadata")
	var ts: Dictionary = _main.get("team_scores") as Dictionary
	var drop_net: Dictionary = ts.get("_drop", {}) as Dictionary
	var buffs_net: Dictionary = ts.get("_buffs", {}) as Dictionary

	var client_sdm: Node3D = _SupplyDropManagerScript.new() as Node3D
	_main.add_child(client_sdm)
	client_sdm.call("apply_network_state", drop_net)
	var c_info: Dictionary = client_sdm.call("get_active_drop_info") as Dictionary
	# Stale seq=0 must be ignored
	client_sdm.call("apply_network_state", {"seq": 0, "state": "idle"})
	var c_info_after: Dictionary = client_sdm.call("get_active_drop_info") as Dictionary
	var net_roundtrip_ok: bool = (
		int(c_info.get("seq", 0)) == int(drop_net.get("seq", -1))
		and str(c_info.get("state", "")) == "inbound"
		and int(c_info_after.get("seq", 0)) == int(c_info.get("seq", 0))
		and buffs_net.has(str(player.get("actor_id")))
	)
	_main.remove_child(client_sdm)
	client_sdm.call("cleanup")
	client_sdm.free()

	var ok: bool = det_ok and landed_ok and hit_open_ok and touch_open_ok and oc_ok and shield_ok and grapple_ok and expired_ok and death_reset_ok and net_roundtrip_ok
	_record_check("p2_quantum_supply_drops", ok, {
		"deterministic_seed_ok": det_ok,
		"landed_and_hit_open_ok": landed_ok and hit_open_ok,
		"touch_open_ok": touch_open_ok,
		"overclock_ok": oc_ok,
		"shield_ok": shield_ok,
		"grapple_ok": grapple_ok,
		"expired_ok": expired_ok,
		"death_reset_ok": death_reset_ok,
		"net_roundtrip_ok": net_roundtrip_ok,
	})


# ---------------------------------------------------------------------------
# Pillar 2C: Multi-Kill, Killstreak, Style Medals & Post-Match MVP Awards
# ---------------------------------------------------------------------------
func _test_p2_medals_and_mvp() -> void:
	_match_ended_events.clear()
	_main.call("start_match", {"mode": "domination", "bot_count": 4, "target_score": 500})
	await _wait_frames(16)

	var player := _get_player()
	var hud: Variant = _main.get("game_hud")
	var bot_mgr: Variant = _main.get("bot_manager")
	if not is_instance_valid(player) or not is_instance_valid(hud) or not is_instance_valid(bot_mgr):
		_record_check("p2_medals_and_mvp", false, {"error": "missing player/hud/bot_manager"})
		return

	bot_mgr.call("set_combat_enabled", false)
	var bots: Array = bot_mgr.call("get_all_bots")
	if bots.size() < 2:
		_record_check("p2_medals_and_mvp", false, {"error": "need >= 2 bots"})
		return
	var b0 := bots[0] as Node3D
	var b1 := bots[1] as Node3D
	var p_name: String = str(player.get("actor_name"))

	# Place player and b0 at >= 70m distance for 百米狙神
	player.call("teleport_to", Vector3(0.0, 0.2, -30.0), 0.0, 0.0)
	b0.global_position = Vector3(0.0, 0.2, 50.0)
	b1.global_position = Vector3(5.0, 0.2, -20.0)

	# 1. Streaks (3, 5, 7) tested outside 5s multi-kill window so streak banners are clearly observed
	var streak_titles: Array[String] = []
	var acc_lbl_node: Label = hud.get("_accolade_title_label") as Label
	var gr_kill_eligible: bool = false
	for s_idx in range(1, 8):
		_main.set("_match_elapsed_sec", float(s_idx) * 6.5)
		if s_idx == 2:
			# Style: 飞索空杀 (airborne + post_grapple_air_timer > 0)
			player.call("teleport_to", Vector3(0.0, 5.0, -30.0), 0.0, 0.0)
			await _wait_physics_frames(3)
			player.set("_post_grapple_air_timer", 1.5)
			gr_kill_eligible = bool(player.call("is_grapple_airborne_kill_eligible"))
		_main.call("_on_actor_killed", str(b1.get("actor_name")), 1, p_name, 0, "rifle", true, false)
		if s_idx in [3, 5, 7]:
			streak_titles.append(str(acc_lbl_node.text))

	# 2. Multi-kill progression (双杀, 三杀, 四杀, 超神) within 5s window
	var base_t: float = 60.0
	var mk_titles: Array[String] = []
	for mk_idx in range(1, 6):
		_main.set("_match_elapsed_sec", base_t + float(mk_idx) * 0.5)
		_main.call("_on_actor_killed", str(b1.get("actor_name")), 1, p_name, 0, "rifle", false, false)
		if mk_idx >= 2:
			mk_titles.append(str(acc_lbl_node.text))

	# 3. Style kills tested outside 5s multi-kill window and with streak < 3 so banner is not overwritten
	var p_st_reset: Dictionary = _main.call("_ensure_actor_stats", str(player.get("actor_id"))) as Dictionary
	var saved_max_streak: int = int(p_st_reset.get("max_streak", 0))
	p_st_reset["streak"] = 0
	_main.set("_match_elapsed_sec", 80.0)
	player.call("teleport_to", Vector3(0.0, 0.2, -30.0), 0.0, 0.0)
	b0.global_position = Vector3(0.0, 0.2, 50.0)
	_main.call("_on_actor_killed", str(b0.get("actor_name")), 1, p_name, 0, "sniper", false, false)
	var long_sniper_ok: bool = acc_lbl_node.text == "百米狙神"

	p_st_reset["streak"] = 0
	_main.set("_match_elapsed_sec", 90.0)
	b1.global_position = Vector3(0.0, 0.2, -25.0)
	_main.call("_on_actor_killed", str(b1.get("actor_name")), 1, p_name, 0, "sniper+glass", true, false)
	var window_hs_ok: bool = acc_lbl_node.text == "穿窗爆头"

	p_st_reset["streak"] = 0
	_main.set("_match_elapsed_sec", 100.0)
	_main.call("_on_actor_killed", str(b1.get("actor_name")), 1, p_name, 0, "debris", false, true)
	var crush_style_ok: bool = acc_lbl_node.text == "碎块砸杀"
	p_st_reset["max_streak"] = maxi(saved_max_streak, int(p_st_reset.get("max_streak", 0)))

	# 4. 拆迁大师 (>= 250 blocks destroyed) & capture credit (据点守护者)
	_main.set("_match_elapsed_sec", 110.0)
	_main.call("_note_destruction_actor", str(player.get("actor_id")), p_name)
	_main.call("_on_game_blocks_destroyed", "first_teaching", 260, Vector3.ZERO, "red_brick")
	var demo_title: String = str(acc_lbl_node.text)
	var p_st: Dictionary = _main.call("_ensure_actor_stats", str(player.get("actor_id"))) as Dictionary
	p_st["captures"] = 2

	# 5. End match and inspect MVP, Personal Stats & all 5 Gold Title Badges
	_main.call("_end_match", _GameConfig.TEAM_DEFENDERS, true, "科大蓝队 500 : 210 突袭红队")
	await _wait_frames(4)

	var end_summary: Dictionary = _match_ended_events[0].get("summary", {}) as Dictionary if not _match_ended_events.is_empty() else {}
	var mvp: Dictionary = end_summary.get("mvp", {}) as Dictionary
	var a_stats: Dictionary = end_summary.get("actor_stats", {}) as Dictionary
	var p_final: Dictionary = a_stats.get(str(player.get("actor_id")), {}) as Dictionary
	var p_badges: Array = p_final.get("badges", []) as Array

	var expected_badges: Array[String] = ["爆破建筑师", "精准狙神", "飞索幽灵", "据点守护者", "连杀战神"]
	var all_badges_ok: bool = true
	for eb in expected_badges:
		if not p_badges.has(eb):
			all_badges_ok = false
			break

	var mvp_panel: Variant = hud.get("_result_mvp_panel")
	var stats_lbl: Variant = hud.get("_result_stats_label")
	var badges_row: Variant = hud.get("_result_badges_row")
	var ui_mvp_ok: bool = (
		bool((hud.get("_result_root") as Control).visible)
		and is_instance_valid(mvp_panel) and bool((mvp_panel as Control).visible)
		and is_instance_valid(stats_lbl) and (stats_lbl as Label).text.contains("击杀/阵亡")
		and is_instance_valid(badges_row) and (badges_row as HBoxContainer).get_child_count() == 5
	)

	var mk_ok: bool = mk_titles == ["双杀", "三杀", "四杀", "超神"]
	var streak_ok: bool = streak_titles == ["势不可挡 3连", "主宰全场 5连", "科大传奇 7连"]
	var ok: bool = (
		mk_ok and streak_ok
		and demo_title == "拆迁大师"
		and long_sniper_ok and window_hs_ok and crush_style_ok
		and not mvp.is_empty() and str(mvp.get("actor_id", "")) == str(player.get("actor_id"))
		and all_badges_ok and ui_mvp_ok
	)
	_record_check("p2_medals_and_mvp", ok, {
		"mk_titles": mk_titles,
		"streak_titles": streak_titles,
		"demo_title": demo_title,
		"gr_kill_eligible": gr_kill_eligible,
		"style_kills_ok": long_sniper_ok and window_hs_ok and crush_style_ok,
		"mvp_actor": str(mvp.get("actor_id", "")),
		"badges": p_badges,
		"ui_mvp_ok": ui_mvp_ok,
	})


# ---------------------------------------------------------------------------
# Pillar 3A: 14 Energy Canisters & 4 Tactical Updraft Vents
# ---------------------------------------------------------------------------
func _test_p3_energy_canisters_and_updrafts() -> void:
	_main.call("start_match", {"mode": "ffa", "bot_count": 2, "target_score": 50})
	await _wait_frames(16)

	var cw: Variant = _main.get("campus_world")
	var ipm: Variant = cw.call("get_interactive_props_manager") if is_instance_valid(cw) else null
	var player := _get_player()
	var bot_mgr: Variant = _main.get("bot_manager")
	if not is_instance_valid(cw) or not is_instance_valid(ipm) or not is_instance_valid(player) or not is_instance_valid(bot_mgr):
		_record_check("p3_energy_canisters_and_updrafts", false, {"error": "missing campus/ipm/player/bot_mgr"})
		return

	bot_mgr.call("set_combat_enabled", false)
	player.call("set_input_enabled", false)

	# 1. Verify all 14 canisters exist on LAYER_DESTRUCTIBLE & >= 4.5m clear of all spawns
	var states: Array = ipm.call("get_canister_states") as Array
	var spawns: Array = cw.call("get_spawn_points", "all") as Array
	var raw_canisters: Array = ipm.get("_canisters") as Array
	var count_14_ok: bool = (states.size() == 14 and raw_canisters.size() == 14)
	var layer_ok: bool = true
	var clear_spawns_ok: bool = true
	for c_dict in raw_canisters:
		var body: Variant = (c_dict as Dictionary).get("body")
		if not is_instance_valid(body) or (((body as CollisionObject3D).collision_layer & _GameConfig.LAYER_DESTRUCTIBLE) == 0):
			layer_ok = false
		var cpos: Vector3 = (c_dict as Dictionary).get("pos", Vector3.ZERO) as Vector3
		for sp in spawns:
			if cpos.distance_to(sp as Vector3) < 4.5:
				clear_spawns_ok = false

	# 2. 35 HP -> 0.35s fuse -> 3.2m explosion
	var test_cid: String = "can_plaza_ne_walk"
	var d1_ok: bool = bool(ipm.call("damage_canister", test_cid, 20.0, "player", "Tester"))
	var st_mid: String = str(ipm.call("get_canister_state", test_cid))
	var d2_ok: bool = bool(ipm.call("damage_canister", test_cid, 15.0, "player", "Tester"))
	var st_fusing: String = str(ipm.call("get_canister_state", test_cid))
	ipm.call("tick", 0.36, [])
	var st_exploded: String = str(ipm.call("get_canister_state", test_cid))
	var fuse_flow_ok: bool = d1_ok and st_mid == "intact" and d2_ok and st_fusing == "fusing" and st_exploded == "exploded"

	# 3. Staggered chain ignition (0.15s) via on_explosion_at within 3.2m
	var chain_target_id: String = "can_yj_w_court"
	var chain_pos: Vector3 = (raw_canisters[0] as Dictionary).get("pos", Vector3.ZERO) as Vector3
	ipm.call("on_explosion_at", chain_pos + Vector3(2.4, 0.0, 0.0), 3.2, "player", "Tester")
	var st_chain_fusing: String = str(ipm.call("get_canister_state", chain_target_id))
	ipm.call("tick", 0.16, [])
	var st_chain_exploded: String = str(ipm.call("get_canister_state", chain_target_id))
	var chain_ok: bool = (st_chain_fusing == "fusing") and (st_chain_exploded == "exploded")

	# 4. 4 Updraft Vents: Player (canceling active slide) + 0.45s debounce + Bot launch
	var vents: Array = ipm.call("get_updraft_positions") as Array
	var vents_4_ok: bool = (vents.size() == 4)
	var vent0: Vector3 = vents[0] as Vector3
	var vent1: Vector3 = vents[1] as Vector3

	# Stand clear of vent radius (> 1.45m) while settling onto floor so main._process does not pre-trigger debounce
	player.call("teleport_to", vent0 + Vector3(0.0, 0.05, 3.2), 0.0, 0.0)
	for _wfv in range(25):
		await _wait_physics_frames(1)
		if (player as CharacterBody3D).is_on_floor():
			break
	(player as CharacterBody3D).velocity = Vector3(0.0, 0.0, -9.4)
	var was_sliding: bool = bool(player.call("qa_trigger_slide"))
	(player as CharacterBody3D).global_position = vent0
	ipm.call("tick", 0.016, [player])
	var player_launch_ok: bool = (
		was_sliding
		and not bool(player.get("_is_sliding"))
		and (player as CharacterBody3D).velocity.y >= 13.5
	)

	# Force back onto vent inside 0.45s debounce window -> must NOT re-launch
	player.call("teleport_to", vent0, 0.0, 0.0)
	(player as CharacterBody3D).velocity = Vector3.ZERO
	ipm.call("tick", 0.10, [player])
	var debounced_ok: bool = (player as CharacterBody3D).velocity.y < 1.0

	# Expire remaining debounce (>= 0.45s total) -> launches again!
	ipm.call("tick", 0.40, [])
	ipm.call("tick", 0.016, [player])
	var relaunch_ok: bool = (player as CharacterBody3D).velocity.y >= 13.5

	# Bot updraft launch
	var bots: Array = bot_mgr.call("get_all_bots")
	var bot_launch_ok: bool = false
	if not bots.is_empty() and is_instance_valid(bots[0]):
		var b := bots[0] as CharacterBody3D
		b.global_position = vent1
		b.velocity = Vector3.ZERO
		ipm.call("tick", 0.016, [b])
		bot_launch_ok = b.velocity.y >= 13.5

	var ok: bool = count_14_ok and layer_ok and clear_spawns_ok and fuse_flow_ok and chain_ok and vents_4_ok and player_launch_ok and debounced_ok and relaunch_ok and bot_launch_ok
	_record_check("p3_energy_canisters_and_updrafts", ok, {
		"canisters_14_ok": count_14_ok,
		"layer_destructible_ok": layer_ok,
		"clear_of_spawns_ok": clear_spawns_ok,
		"fuse_35hp_035s_ok": fuse_flow_ok,
		"chain_ignition_015s_ok": chain_ok,
		"vents_4_ok": vents_4_ok,
		"was_sliding": was_sliding,
		"player_vy_after": snappedf((player as CharacterBody3D).velocity.y, 0.1),
		"player_on_floor": (player as CharacterBody3D).is_on_floor(),
		"player_launch_and_cancel_ok": player_launch_ok,
		"debounce_045s_ok": debounced_ok and relaunch_ok,
		"bot_launch_ok": bot_launch_ok,
	})


# ---------------------------------------------------------------------------
# Pillar 3B: CampusAmbience & AudioManager
# ---------------------------------------------------------------------------
func _test_p3_ambience_and_audio() -> void:
	var cw: Variant = _main.get("campus_world")
	var amb: Variant = cw.call("get_campus_ambience") if is_instance_valid(cw) else null
	var am: Variant = _main.get("audio_manager")
	if not is_instance_valid(cw) or not is_instance_valid(amb) or not is_instance_valid(am):
		_record_check("p3_ambience_and_audio", false, {"error": "missing campus/ambience/audio_manager"})
		return

	# 1. Quality scaling (ultra=1.0, high=0.65, performance=0.25) & swallow flock count/altitude
	var mm_inst: MultiMeshInstance3D = amb.get("_swallow_multimesh_inst") as MultiMeshInstance3D
	var mm: MultiMesh = mm_inst.multimesh if is_instance_valid(mm_inst) else null
	var pollen: GPUParticles3D = amb.get("_pollen_particles") as GPUParticles3D

	amb.call("set_quality", "ultra")
	amb.call("update_ambience", Vector3(0.0, 2.0, 34.0), Vector3(0.0, 1.0, 34.0), 0.1)
	var ultra_ratio: float = pollen.amount_ratio if is_instance_valid(pollen) else -1.0
	var ultra_swallows: int = mm.visible_instance_count if is_instance_valid(mm) else -1

	amb.call("set_quality", "performance")
	amb.call("update_ambience", Vector3(0.0, 2.0, 34.0), Vector3(0.0, 1.0, 34.0), 0.1)
	var perf_ratio: float = pollen.amount_ratio if is_instance_valid(pollen) else -1.0
	var perf_swallows: int = mm.visible_instance_count if is_instance_valid(mm) else -1

	amb.call("set_quality", "high")
	amb.call("update_ambience", Vector3(0.0, 2.0, 34.0), Vector3(0.0, 1.0, 34.0), 0.1)
	var high_swallows: int = mm.visible_instance_count if is_instance_valid(mm) else -1

	var swallow_specs: Variant = amb.get("_swallow_specs")
	var swallow_y_ok: bool = (
		is_instance_valid(mm)
		and ultra_swallows == 14
		and high_swallows == 14
		and perf_swallows == 6
		and swallow_specs is Array
		and (swallow_specs as Array).size() == 14
	)
	var bad_swallow_ys: Array = []
	if swallow_specs is Array:
		for si in range((swallow_specs as Array).size()):
			var sp_d: Dictionary = (swallow_specs as Array)[si] as Dictionary
			var cy: float = (sp_d.get("center", Vector3.ZERO) as Vector3).y
			if cy < 24.0 or cy > 36.0:
				swallow_y_ok = false
				bad_swallow_ys.append([si, snappedf(cy, 0.01)])
	if is_instance_valid(mm) and DisplayServer.get_name() != "headless":
		for si in range(mm.visible_instance_count):
			var sy: float = mm.get_instance_transform(si).origin.y
			if sy < 23.9 or sy > 36.1:
				swallow_y_ok = false
				bad_swallow_ys.append([si, snappedf(sy, 0.01)])

	var quality_scale_ok: bool = absf(ultra_ratio - 1.0) < 0.05 and absf(perf_ratio - 0.25) < 0.05 and swallow_y_ok

	# 2. is_point_indoors() & AudioManager outdoor->indoor attenuation (1.0 -> 0.28)
	var out_flag: bool = bool(cw.call("is_point_indoors", Vector3(0.0, 1.0, 34.0)))
	var in_flag: bool = bool(cw.call("is_point_indoors", Vector3(0.0, 1.5, -65.0)))
	var indoors_check_ok: bool = (not out_flag) and in_flag

	var orig_muted: bool = bool(am.call("is_muted"))
	var orig_vol: float = float(am.call("get_master_volume"))
	am.call("set_muted", false)
	am.call("set_master_volume", 0.85)
	am.set("_match_paused", false)

	am.call("update_ambience", Vector3(0.0, 1.0, 34.0), 0.0, 0.0)
	var st_out: Dictionary = am.call("get_ambience_state") as Dictionary
	var breeze_out_db: float = float(st_out.get("breeze_db", -80.0))

	am.call("update_ambience", Vector3(0.0, 1.5, -65.0), 1.0, 0.0)
	var st_in: Dictionary = am.call("get_ambience_state") as Dictionary
	var breeze_in_db: float = float(st_in.get("breeze_db", -80.0))
	# 0.28 amplitude ratio is ~ -11.05 dB drop
	var atten_db: float = breeze_out_db - breeze_in_db
	var atten_ok: bool = atten_db > 9.5 and atten_db < 12.5

	# 3. Mute & pause -80 dB enforcement
	am.call("set_muted", true)
	var st_mute: Dictionary = am.call("get_ambience_state") as Dictionary
	var mute_silent_ok: bool = (
		float(st_mute.get("breeze_db", 0.0)) <= -79.9
		and float(st_mute.get("cicada_db", 0.0)) <= -79.9
		and float(st_mute.get("water_db", 0.0)) <= -79.9
	)
	am.call("set_muted", false)
	am.set("_match_paused", true)
	am.call("_sync_ambience_player_levels")
	var st_pause: Dictionary = am.call("get_ambience_state") as Dictionary
	var pause_silent_ok: bool = float(st_pause.get("breeze_db", 0.0)) <= -79.9

	am.set("_match_paused", false)
	am.call("set_master_volume", orig_vol)
	am.call("set_muted", orig_muted)

	var ok: bool = quality_scale_ok and indoors_check_ok and atten_ok and mute_silent_ok and pause_silent_ok
	_record_check("p3_ambience_and_audio", ok, {
		"ultra_ratio": snappedf(ultra_ratio, 0.02),
		"perf_ratio": snappedf(perf_ratio, 0.02),
		"swallows": [ultra_swallows, high_swallows, perf_swallows],
		"bad_swallow_ys": bad_swallow_ys,
		"swallow_y_ok": swallow_y_ok,
		"quality_scale_and_swallows_ok": quality_scale_ok,
		"indoors_check_ok": indoors_check_ok,
		"indoor_atten_db": snappedf(atten_db, 0.1),
		"atten_ok": atten_ok,
		"mute_silent_ok": mute_silent_ok,
		"pause_silent_ok": pause_silent_ok,
	})


# ---------------------------------------------------------------------------
# Clean Return to Menu & Zero Orphan Nodes
# ---------------------------------------------------------------------------
func _test_clean_exit_zero_orphans() -> void:
	if _main.has_method("return_to_menu"):
		_main.call("return_to_menu")
	await _wait_frames(16)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var ok: bool = (orphans == 0)
	_record_check("p3_clean_exit_zero_orphans", ok, {"orphans": orphans})


# ---------------------------------------------------------------------------
# Signals & Helpers
# ---------------------------------------------------------------------------
func _on_dom_updated(point_id: String, owner_team: int, progress: float) -> void:
	_dom_events.append({"id": point_id, "owner": owner_team, "progress": progress})


func _on_match_ended(winner_team: int, summary: Dictionary) -> void:
	_match_ended_events.append({"winner_team": winner_team, "summary": summary})


func _get_player() -> Node3D:
	if not is_instance_valid(_main):
		return null
	var v: Variant = _main.get("player")
	if is_instance_valid(v) and v is Node3D:
		return v as Node3D
	return null


func _find_point_float(pts: Variant, pid: String, key: String, fallback: float) -> float:
	if pts is Array:
		for raw_p in (pts as Array):
			if raw_p is Dictionary and str((raw_p as Dictionary).get("id", "")) == pid:
				return float((raw_p as Dictionary).get(key, fallback))
	return fallback


func _find_point_int(pts: Variant, pid: String, key: String, fallback: int) -> int:
	if pts is Array:
		for raw_p in (pts as Array):
			if raw_p is Dictionary and str((raw_p as Dictionary).get("id", "")) == pid:
				return int((raw_p as Dictionary).get(key, fallback))
	return fallback


func _find_point_bool(pts: Variant, pid: String, key: String, fallback: bool) -> bool:
	if pts is Array:
		for raw_p in (pts as Array):
			if raw_p is Dictionary and str((raw_p as Dictionary).get("id", "")) == pid:
				return bool((raw_p as Dictionary).get(key, fallback))
	return fallback


func _record_check(check_name: String, passed: bool, details: Dictionary) -> void:
	_checks.append({"name": check_name, "passed": passed, "details": details})
	print("[PLAN2_QA] %s | %s | %s" % ["PASS" if passed else "FAIL", check_name, JSON.stringify(details)])


func _wait_frames(count: int) -> void:
	for _i in range(count):
		await get_tree().process_frame


func _wait_physics_frames(count: int) -> void:
	for _i in range(count):
		await get_tree().physics_frame

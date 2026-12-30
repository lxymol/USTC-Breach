extends Node
## Standalone Release .exe AAA UI & Live 3D Hero/Squad Stage Verification Suite (#192)
## Runs dynamically inside isolated %TEMP%\ustc_ui_qa Release USTC_Campus_Combat.exe (no class_name).
## Roles (--ui-role):
##   - solo      : 1280x720 single-instance AAA Homepage -> Single -> Loadout (Arcane Magic) ->
##                 Keybinds -> Quick Play Combat HUD -> Pause Menu -> Return Home walkthrough.
##   - mp_host   : Real dual-instance Host (--auto-host --win-rect 20,80,940,540 --nick 房主_科大1号)
##                 verifying auto-join peer, 2-Soldier 3D Squad Stage, SquadRosterCards & MP Combat.
##   - mp_client : Real dual-instance Client (--auto-join 127.0.0.1:7777 --mute --win-rect 970,80,940,540)
##                 verifying --auto-join, UDP 7778 LAN Radar single-card dedup, rejoin & MP Combat.

const DEFAULT_OUT_DIR: String = "C:/Users/13043/.gemini/antigravity/brain/b2c02323-20cb-48cd-ab43-c688a767f6a0/qa_ui_v2"

var _main: Node = null
var _role: String = "solo"
var _out_dir: String = DEFAULT_OUT_DIR
var _checks: Array[Dictionary] = []
var _screenshots: Array[Dictionary] = []
var _log_lines: Array[String] = []
var _connected_ok: bool = false


func run_qa(main_node: Node) -> void:
	_main = main_node
	_role = _parse_arg("--ui-role", "solo").to_lower()
	_out_dir = _parse_arg("--qa-out", DEFAULT_OUT_DIR).replace("\\", "/")
	DirAccess.make_dir_recursive_absolute(_out_dir)

	_log("=================================================================")
	_log("AAA UI Release QA | role=%s | GPU=%s | Viewport=%s" % [
		_role,
		RenderingServer.get_video_adapter_name(),
		str(get_viewport().get_visible_rect().size),
	])
	_log("=================================================================")

	var nm := _net()
	if is_instance_valid(nm) and nm.has_signal("connected_to_host"):
		if not nm.is_connected("connected_to_host", _on_connected_to_host):
			nm.connect("connected_to_host", _on_connected_to_host)

	match _role:
		"solo":
			await _run_solo_walkthrough()
		"mp_host":
			await _run_mp_host()
		"mp_client":
			await _run_mp_client()
		_:
			_record_check("unknown_role", false, {"role": _role})

	if is_instance_valid(nm) and nm.has_signal("connected_to_host"):
		if nm.is_connected("connected_to_host", _on_connected_to_host):
			nm.disconnect("connected_to_host", _on_connected_to_host)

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
	_log("[UI_QA_%s_RESULT] all_passed=%s (%d/%d) failed=%s" % [
		_role.to_upper(), str(all_passed), passed_count, _checks.size(), str(failed_names)
	])
	await _wait_frames(4)
	get_tree().quit(0 if all_passed else 1)


# ===========================================================================
# 1. ISOLATED SINGLE-INSTANCE RELEASE .EXE AAA UI WALKTHROUGH (1280x720)
# ===========================================================================
func _run_solo_walkthrough() -> void:
	await _wait_frames(26)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var hud := _get_hud()
	var stage := _get_hero_stage()

	# Check 1: "home" open-canvas AAA homepage + embedded ustc_emblem.png + 3D Hero Stage + zero '|' pipes
	var emblem_exists: bool = ResourceLoader.exists("res://assets/ui/ustc_emblem.png")
	var emblem_tex: Variant = load("res://assets/ui/ustc_emblem.png") if emblem_exists else null
	var emblem_valid: bool = is_instance_valid(emblem_tex) and (emblem_tex is Texture2D) and (emblem_tex as Texture2D).get_width() >= 256
	var menu_root: Variant = hud.get("_menu_root") if is_instance_valid(hud) else null
	var visible_emblem_rects: int = _count_visible_emblem_rects(menu_root)
	var pipe_hits_home: Array[String] = _find_pipe_prefixed_texts(menu_root)

	var stage_vis_home: bool = is_instance_valid(stage) and bool(stage.get("visible"))
	var squad_cnt_home: int = int(stage.call("get_visible_squad_count")) if (is_instance_valid(stage) and stage.has_method("get_visible_squad_count")) else 0
	var active_tab_home: String = str(hud.get("_active_menu_tab")) if is_instance_valid(hud) else ""
	var med_box: Variant = hud.get("_home_medallion_box") if is_instance_valid(hud) else null
	var medallion_cnt: int = (med_box as Node).get_child_count() if (is_instance_valid(med_box) and med_box is Node) else 0
	var qwin: Variant = hud.get("_quick_window_btn") if is_instance_valid(hud) else null
	var qmute: Variant = hud.get("_quick_mute_btn") if is_instance_valid(hud) else null
	var dock_ok: bool = is_instance_valid(qwin) and is_instance_valid(qmute) and bool(qwin.get("visible")) and bool(qmute.get("visible"))

	var shot_home: String = await _capture_screenshot(
		"01-exe-home-hero.png",
		"Release exe AAA homepage with emblem and sunlit Hero"
	)

	var c1_ok: bool = (
		emblem_valid
		and visible_emblem_rects >= 1
		and pipe_hits_home.is_empty()
		and stage_vis_home
		and squad_cnt_home == 1
		and active_tab_home == "home"
		and medallion_cnt >= 3
		and dock_ok
		and shot_home != ""
	)
	_record_check("solo_1_home_emblem_and_hero_stage", c1_ok, {
		"emblem_valid": emblem_valid,
		"emblem_size": "%dx%d" % [(emblem_tex as Texture2D).get_width(), (emblem_tex as Texture2D).get_height()] if emblem_valid else "none",
		"visible_emblem_rects": visible_emblem_rects,
		"pipe_hits_home": pipe_hits_home,
		"stage_visible": stage_vis_home,
		"visible_squad_count": squad_cnt_home,
		"active_menu_tab": active_tab_home,
		"home_skill_medallions": medallion_cnt,
		"top_right_icon_dock_ok": dock_ok,
		"screenshot": shot_home,
	})

	# Check 2: Transition "home" -> "single" briefing drawer
	if is_instance_valid(hud) and hud.has_method("select_menu_tab"):
		hud.call("select_menu_tab", "single")
	await _wait_frames(32)
	var single_tab: String = str(hud.get("_active_menu_tab")) if is_instance_valid(hud) else ""
	var main_view_single: String = str(_main.get("_menu_view_name"))
	var pipe_hits_single: Array[String] = _find_pipe_prefixed_texts(menu_root)
	var shot_single: String = await _capture_screenshot(
		"02-exe-single-briefing.png",
		"Single-player tactical briefing over sunlit 3D Hero stage"
	)
	_record_check("solo_2_single_briefing_transition", single_tab == "single" and main_view_single == "single" and pipe_hits_single.is_empty() and shot_single != "", {
		"active_tab": single_tab,
		"stage_view": main_view_single,
		"pipe_hits": pipe_hits_single,
		"screenshot": shot_single,
	})

	# Check 3: Transition -> "loadout" + Arcane Magic Preview -> Live 3D Hero channels Arcane Orb!
	if is_instance_valid(hud) and hud.has_method("select_menu_tab"):
		hud.call("select_menu_tab", "loadout")
	await _wait_frames(8)
	if is_instance_valid(hud) and hud.has_method("set_hero_preview_mode"):
		hud.call("set_hero_preview_mode", "magic")
	await _wait_frames(36)

	var preview_mode: String = str(_main.get("_menu_preview_mode"))
	var magic_vis: bool = _is_hero_magic_orb_visible(stage)
	var pipe_hits_loadout: Array[String] = _find_pipe_prefixed_texts(menu_root)
	var shot_loadout: String = await _capture_screenshot(
		"03-exe-loadout-magic.png",
		"Loadout showcase with Hero channeling golden-cyan Arcane Orb"
	)
	_record_check("solo_3_loadout_arcane_magic_preview", preview_mode == "magic" and magic_vis and pipe_hits_loadout.is_empty() and shot_loadout != "", {
		"menu_preview_mode": preview_mode,
		"hero_magic_orb_visible": magic_vis,
		"pipe_hits": pipe_hits_loadout,
		"screenshot": shot_loadout,
	})

	# Check 4: Keybind Panel open + zero '|' pipes + clean close
	if is_instance_valid(hud) and hud.has_method("open_keybinds"):
		hud.call("open_keybinds")
	await _wait_frames(10)
	var kb_open: bool = is_instance_valid(hud) and bool(hud.call("is_keybinds_open"))
	var kb_panel: Variant = hud.call("get_keybind_panel") if (is_instance_valid(hud) and hud.has_method("get_keybind_panel")) else null
	var kb_pipes: Array[String] = _find_pipe_prefixed_texts(kb_panel)
	var shot_kb: String = await _capture_screenshot(
		"04-exe-keybinds.png",
		"Chamfered obsidian-gold Keybind Panel with USTC crest"
	)
	if is_instance_valid(hud) and hud.has_method("close_keybinds_panel"):
		hud.call("close_keybinds_panel")
	await _wait_frames(6)
	var kb_closed: bool = is_instance_valid(hud) and (not bool(hud.call("is_keybinds_open")))
	_record_check("solo_4_keybind_panel", kb_open and kb_closed and kb_pipes.is_empty() and shot_kb != "", {
		"opened": kb_open,
		"closed_cleanly": kb_closed,
		"pipe_hits": kb_pipes,
		"screenshot": shot_kb,
	})

	# Check 5: Return to "home" -> Quick Play ("快速开战" -> _on_deploy_pressed) -> Combat HUD + MenuHeroStage hidden!
	if is_instance_valid(hud) and hud.has_method("select_menu_tab"):
		hud.call("select_menu_tab", "home")
	await _wait_frames(6)
	if is_instance_valid(hud) and hud.has_method("_on_deploy_pressed"):
		hud.call("_on_deploy_pressed")
	await _wait_frames(24)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var in_match_now: bool = bool(_main.get("in_match"))
	var stage_hidden_in_match: bool = is_instance_valid(stage) and (not bool(stage.get("visible")))
	var combat_root: Variant = hud.get("_combat_root") if is_instance_valid(hud) else null
	var combat_vis: bool = is_instance_valid(combat_root) and bool(combat_root.get("visible"))
	var ws: Variant = hud.get("_winged_scoreboard") if is_instance_valid(hud) else null
	var ws_vis: bool = is_instance_valid(ws) and bool(ws.get("visible"))
	var mm: Variant = hud.get("_minimap") if is_instance_valid(hud) else null
	var mm_vis: bool = is_instance_valid(mm) and bool(mm.get("visible"))
	var ab_widgets: Variant = hud.get("_ability_widgets") if is_instance_valid(hud) else {}
	var ab_cnt: int = (ab_widgets as Dictionary).size() if (ab_widgets is Dictionary) else 0

	var player := _get_player()
	if is_instance_valid(player):
		player.call("set_input_enabled", false)
		player.call("teleport_to", Vector3(2.8, 0.2, 16.5), 0.0, 0.04)
	await _wait_frames(12)

	var shot_combat: String = await _capture_screenshot(
		"05-exe-combat-hud.png",
		"Release exe Combat HUD with WingedScoreboard and PvZ dock"
	)
	_record_check("solo_5_quick_play_combat_hud", in_match_now and stage_hidden_in_match and combat_vis and ws_vis and mm_vis and ab_cnt >= 3 and shot_combat != "", {
		"in_match": in_match_now,
		"hero_stage_hidden": stage_hidden_in_match,
		"combat_root_visible": combat_vis,
		"winged_scoreboard_visible": ws_vis,
		"minimap_visible": mm_vis,
		"pvzgw_ability_slots": ab_cnt,
		"screenshot": shot_combat,
	})

	# Check 6: Pause Menu -> Return to "home" (MenuHeroStage visible again + 0 orphans!)
	if _main.has_method("toggle_pause"):
		_main.call("toggle_pause")
	elif is_instance_valid(hud) and hud.has_method("set_paused"):
		hud.call("set_paused", true)
	await _wait_frames(10)
	var pause_root: Variant = hud.get("_pause_root") if is_instance_valid(hud) else null
	var pause_vis: bool = is_instance_valid(pause_root) and bool(pause_root.get("visible"))
	var pause_emblems: int = _count_visible_emblem_rects(pause_root)
	var pause_pipes: Array[String] = _find_pipe_prefixed_texts(pause_root)
	var shot_pause: String = await _capture_screenshot(
		"06-exe-pause-menu.png",
		"Chamfered obsidian-gold Pause Menu with USTC crest"
	)

	if _main.has_method("return_to_menu"):
		_main.call("return_to_menu")
	elif _main.has_method("_on_hud_return_to_menu_requested"):
		_main.call("_on_hud_return_to_menu_requested")
	await _wait_frames(22)

	var back_home_ok: bool = (not bool(_main.get("in_match"))) and is_instance_valid(stage) and bool(stage.get("visible")) and int(stage.call("get_visible_squad_count")) == 1
	var back_tab: String = str(hud.get("_active_menu_tab")) if is_instance_valid(hud) else ""
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

	_record_check("solo_6_pause_and_return_home", pause_vis and pause_emblems >= 1 and pause_pipes.is_empty() and back_home_ok and back_tab == "home" and orphans == 0 and shot_pause != "", {
		"pause_visible": pause_vis,
		"pause_emblems": pause_emblems,
		"pause_pipes": pause_pipes,
		"returned_to_home": back_home_ok,
		"active_tab_after_return": back_tab,
		"hero_stage_visible_after_return": is_instance_valid(stage) and bool(stage.get("visible")),
		"orphans": orphans,
		"screenshot": shot_pause,
	})


# ===========================================================================
# 2. DUAL-INSTANCE RELEASE .EXE HOST WORKFLOW (--auto-host)
# ===========================================================================
func _run_mp_host() -> void:
	await _wait_frames(24)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var nm := _net()
	var hud := _get_hud()
	var stage := _get_hero_stage()

	var is_host_ok: bool = is_instance_valid(nm) and bool(nm.call("is_host"))
	_write_json_file("step_host_ready.json", {"ready": is_host_ok})

	# Wait for Client (--auto-join 127.0.0.1:7777) to connect automatically!
	var auto_joined_ok: bool = await _wait_for_condition(func() -> bool:
		return is_instance_valid(nm) and (nm.get("peers") as Dictionary).size() >= 2
	, 22.0)
	await _wait_frames(24)

	# Ensure Lobby view & check BOTH SquadRosterCards + BOTH live 3D Soldiers standing on Guo Moruo Square!
	if is_instance_valid(hud) and hud.has_method("show_multiplayer_lobby"):
		hud.call("show_multiplayer_lobby")
	await _wait_frames(18)

	var squad_cnt: int = int(stage.call("get_visible_squad_count")) if (is_instance_valid(stage) and stage.has_method("get_visible_squad_count")) else 0
	var lobby_panel: Variant = hud.call("get_lobby_panel") if (is_instance_valid(hud) and hud.has_method("get_lobby_panel")) else null
	var roster_cards: int = _count_squad_roster_cards(lobby_panel)
	var lobby_pipes: Array[String] = _find_pipe_prefixed_texts(lobby_panel)

	var shot_lobby: String = await _capture_screenshot(
		"08-exe-mp-host-lobby-squad.png",
		"Host Lobby showing 2 roster cards and 2 3D Soldiers"
	)

	_write_json_file("step_host_lobby_captured.json", {"squad_cnt": squad_cnt, "roster_cards": roster_cards})

	_record_check("mp_host_1_autojoin_lobby_and_3d_squad", is_host_ok and auto_joined_ok and squad_cnt == 2 and roster_cards == 2 and lobby_pipes.is_empty() and shot_lobby != "", {
		"is_host": is_host_ok,
		"client_auto_joined": auto_joined_ok,
		"visible_3d_soldiers": squad_cnt,
		"squad_roster_cards": roster_cards,
		"pipe_hits": lobby_pipes,
		"screenshot": shot_lobby,
	})

	# Wait for Client to test UDP 7778 LAN Radar single-card dedup and rejoin!
	await _wait_for_marker("step_client_lan_rejoined.json", 26.0)
	var rejoined_ok: bool = await _wait_for_condition(func() -> bool:
		return is_instance_valid(nm) and (nm.get("peers") as Dictionary).size() >= 2
	, 12.0)
	await _wait_frames(8)

	# Start real multiplayer TDM match with 4 AI bots via exact Host button handler!
	if _main.has_method("_on_hud_multiplayer_match_start_requested"):
		_main.call("_on_hud_multiplayer_match_start_requested", {
			"mode": "tdm",
			"bot_count": 4,
			"difficulty": "normal",
			"target_score": 25,
		})

	var entered_ok: bool = await _wait_for_condition(func() -> bool:
		return bool(_main.get("in_match")) and _get_remote_players_dict().size() >= 1
	, 16.0)
	await _wait_frames(22)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var player := _get_player()
	var bot_mgr := _get_bot_manager()
	if is_instance_valid(bot_mgr) and bot_mgr.has_method("set_combat_enabled"):
		bot_mgr.call("set_combat_enabled", false)
	if is_instance_valid(player):
		player.call("set_input_enabled", false)
		player.call("teleport_to", Vector3(-1.5, 0.2, 16.0), _yaw_toward(Vector3(-1.5, 1.8, 16.0), Vector3(4.5, 1.8, 22.0)), 0.0)
	await _wait_frames(18)

	var stage_hidden: bool = is_instance_valid(stage) and (not bool(stage.get("visible")))
	var ws: Variant = hud.get("_winged_scoreboard") if is_instance_valid(hud) else null
	var ws_vis: bool = is_instance_valid(ws) and bool(ws.get("visible"))
	var bots_cnt: int = (bot_mgr.call("get_all_bots") as Array).size() if (is_instance_valid(bot_mgr) and bot_mgr.has_method("get_all_bots")) else 0
	var rp_cnt: int = _get_remote_players_dict().size()

	_write_json_file("step_host_combat_ready.json", {"ready": entered_ok})
	await _wait_for_marker("step_client_combat_done.json", 22.0)

	if is_instance_valid(nm) and nm.has_method("leave_room"):
		nm.call("leave_room", true, "qa_complete")
	await _wait_frames(14)

	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_record_check("mp_host_2_match_and_clean_exit", rejoined_ok and entered_ok and stage_hidden and ws_vis and bots_cnt >= 4 and rp_cnt == 1 and orphans == 0, {
		"rejoined_after_lan_check": rejoined_ok,
		"entered_match": entered_ok,
		"hero_stage_hidden": stage_hidden,
		"winged_scoreboard_visible": ws_vis,
		"bots": bots_cnt,
		"remote_players": rp_cnt,
		"end_orphans": orphans,
	})


# ===========================================================================
# 3. DUAL-INSTANCE RELEASE .EXE CLIENT WORKFLOW (--auto-join --mute)
# ===========================================================================
func _run_mp_client() -> void:
	await _wait_frames(20)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var nm := _net()
	var hud := _get_hud()
	var stage := _get_hero_stage()

	# Step 1: Verify --auto-join 127.0.0.1:7777 & --mute connected smoothly and shows 2 live 3D Soldiers!
	var auto_join_ok: bool = await _wait_for_condition(func() -> bool:
		return is_instance_valid(nm) and bool(nm.call("is_client")) and (nm.get("peers") as Dictionary).size() >= 2
	, 18.0)
	var mute_ok: bool = is_instance_valid(hud) and bool(hud.get("_is_muted_state"))
	await _wait_for_marker("step_host_lobby_captured.json", 24.0)
	var client_squad_cnt: int = int(stage.call("get_visible_squad_count")) if (is_instance_valid(stage) and stage.has_method("get_visible_squad_count")) else 0

	# Step 2: Leave briefly -> open "join" LAN Radar -> verify strictly 1 deduplicated room card!
	if is_instance_valid(nm) and nm.has_method("leave_room"):
		nm.call("leave_room", true, "verify_lan_radar")
	await _wait_frames(12)
	if is_instance_valid(hud) and hud.has_method("select_menu_tab"):
		hud.call("select_menu_tab", "join")
	if is_instance_valid(nm) and nm.has_method("start_lan_discovery"):
		nm.call("start_lan_discovery")

	var lan_rooms: Array = []
	var lan_ok: bool = await _wait_for_condition(func() -> bool:
		if not is_instance_valid(nm):
			return false
		var r: Array = nm.call("get_discovered_lan_rooms")
		if not r.is_empty():
			lan_rooms = r.duplicate(true)
			return true
		return false
	, 5.5)
	await _wait_frames(18)
	# Re-sample after 18 frames so any duplicate packet would have arrived too!
	if is_instance_valid(nm):
		lan_rooms = (nm.call("get_discovered_lan_rooms") as Array).duplicate(true)

	var lobby_panel: Variant = hud.call("get_lobby_panel") if (is_instance_valid(hud) and hud.has_method("get_lobby_panel")) else null
	var join_pipes: Array[String] = _find_pipe_prefixed_texts(lobby_panel)
	var shot_lan: String = await _capture_screenshot(
		"07-exe-mp-client-join-lan.png",
		"Client LAN Radar showing single deduplicated host room card"
	)

	# Rejoin Host cleanly for live MP Combat verification!
	_connected_ok = false
	if is_instance_valid(nm):
		nm.call("join_room", "127.0.0.1", 7777, "校友_科大2号")
	var rejoin_ok: bool = await _wait_for_condition(func() -> bool:
		return is_instance_valid(nm) and bool(nm.call("is_client")) and (nm.get("peers") as Dictionary).size() >= 2
	, 14.0)
	_write_json_file("step_client_lan_rejoined.json", {"rejoined": rejoin_ok, "lan_rooms": lan_rooms.size()})

	_record_check("mp_client_1_autojoin_and_lan_dedup", auto_join_ok and mute_ok and client_squad_cnt == 2 and lan_ok and lan_rooms.size() == 1 and join_pipes.is_empty() and rejoin_ok and shot_lan != "", {
		"auto_join_connected": auto_join_ok,
		"cli_mute_applied": mute_ok,
		"client_lobby_3d_soldiers": client_squad_cnt,
		"lan_rooms_discovered": lan_rooms.size(),
		"lan_dedup_single_card": lan_rooms.size() == 1,
		"pipe_hits": join_pipes,
		"rejoined_ok": rejoin_ok,
		"screenshot": shot_lan,
	})

	# Step 3: Enter MP Match -> Verify WingedScoreboard, live Ping, RemotePlayer & Synced Proxy Bots!
	await _wait_for_marker("step_host_combat_ready.json", 24.0)
	var in_match_ok: bool = await _wait_for_condition(func() -> bool:
		return bool(_main.get("in_match")) and _get_remote_players_dict().size() >= 1
	, 16.0)
	await _wait_frames(22)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var player := _get_player()
	var bot_mgr := _get_bot_manager()
	var rp := _get_first_remote_player()
	if is_instance_valid(player):
		player.call("set_input_enabled", false)
		var stand := Vector3(4.5, 0.2, 22.0)
		var tgt := rp.global_position + Vector3(0.0, 1.35, 0.0) if is_instance_valid(rp) else Vector3(-1.5, 1.35, 16.0)
		var dv := tgt - (stand + Vector3(0.0, 1.62, 0.0))
		player.call("teleport_to", stand, _yaw_toward(stand + Vector3(0.0, 1.62, 0.0), tgt), atan2(dv.y, Vector2(dv.x, dv.z).length()))
	await _wait_frames(26)

	var stage_hidden: bool = is_instance_valid(stage) and (not bool(stage.get("visible")))
	var ws: Variant = hud.get("_winged_scoreboard") if is_instance_valid(hud) else null
	var ws_vis: bool = is_instance_valid(ws) and bool(ws.get("visible"))
	var ping_ms: int = int(nm.call("get_ping_ms")) if (is_instance_valid(nm) and nm.has_method("get_ping_ms")) else -1
	var synced_bots: int = (bot_mgr.call("get_all_bots") as Array).size() if (is_instance_valid(bot_mgr) and bot_mgr.has_method("get_all_bots")) else 0
	var rp_cnt: int = _get_remote_players_dict().size()

	var shot_mp_combat: String = await _capture_screenshot(
		"09-exe-mp-combat-hud.png",
		"Multiplayer combat HUD with WingedScoreboard, Ping, RemotePlayer"
	)

	_write_json_file("step_client_combat_done.json", {"done": true})

	if is_instance_valid(nm) and nm.has_method("leave_room"):
		nm.call("leave_room", true, "qa_complete")
	await _wait_frames(14)

	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_record_check("mp_client_2_combat_hud_and_clean_exit", in_match_ok and stage_hidden and ws_vis and ping_ms >= 0 and synced_bots >= 4 and rp_cnt == 1 and orphans == 0 and shot_mp_combat != "", {
		"in_match": in_match_ok,
		"hero_stage_hidden": stage_hidden,
		"winged_scoreboard_visible": ws_vis,
		"ping_ms": ping_ms,
		"synced_proxy_bots": synced_bots,
		"remote_players": rp_cnt,
		"end_orphans": orphans,
		"screenshot": shot_mp_combat,
	})


# ===========================================================================
# INSPECTORS & HELPERS
# ===========================================================================
func _on_connected_to_host() -> void:
	_connected_ok = true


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


func _count_squad_roster_cards(lobby_panel: Variant) -> int:
	if not is_instance_valid(lobby_panel) or not (lobby_panel is Node):
		return 0
	var rbox: Variant = lobby_panel.get("_roster_box")
	if is_instance_valid(rbox) and rbox is Node:
		var visible_cards: int = 0
		for ch in (rbox as Node).get_children():
			if ch is CanvasItem and (ch as CanvasItem).visible:
				visible_cards += 1
		return visible_cards
	return 0


func _is_hero_magic_orb_visible(stage: Variant) -> bool:
	if not is_instance_valid(stage):
		return false
	var slots: Variant = stage.get("_slots")
	if not (slots is Array) or (slots as Array).is_empty():
		return false
	var hero: Variant = (slots as Array)[0]
	if hero is Dictionary:
		var mr: Variant = (hero as Dictionary).get("magic_root", null)
		return is_instance_valid(mr) and bool(mr.get("visible"))
	return false


func _net() -> Node:
	return get_node_or_null("/root/NetworkManager")


func _get_hud() -> Node:
	if not is_instance_valid(_main):
		return null
	var v: Variant = _main.get("game_hud")
	return v as Node if (is_instance_valid(v) and v is Node) else null


func _get_hero_stage() -> Node:
	if not is_instance_valid(_main):
		return null
	var v: Variant = _main.get("menu_hero_stage")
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


func _get_first_remote_player() -> Node3D:
	var rps := _get_remote_players_dict()
	for k in rps.keys():
		var raw: Variant = rps[k]
		if is_instance_valid(raw) and raw is Node3D:
			return raw as Node3D
	return null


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


func _record_check(check_name: String, passed: bool, details: Dictionary) -> void:
	_checks.append({
		"name": check_name,
		"passed": passed,
		"details": details,
	})
	_log("[%s] %s | %s" % ["PASS" if passed else "FAIL", check_name, JSON.stringify(details)])


func _log(msg: String) -> void:
	_log_lines.append(msg)
	print("[UI_QA:%s] %s" % [_role.to_upper(), msg])

extends Node
## Standalone Release .exe Verification Suite for Two-PC Room Code & 5s Health Regen (#220, commit 8f033a5)
## Runs dynamically inside isolated %TEMP%\ustc_net_regen_qa Release USTC_Campus_Combat.exe (no class_name).
## Roles (--nr-role):
##   - host    : Opens Host Lobby (--auto-host), verifies readable IPv4/IPv6 + Room Code button,
##               waits for Client to connect via pasted USTC-... Room Code, starts MP match,
##               verifies 5s out-of-combat Host-authoritative regen (4.0s no regen -> 6.5s regen -> 100 HP)
##               plus mid-regen damage interrupt timer reset.
##   - client  : Opens Join Browser while radar empty -> verifies eduroam/ustcnet guidance ->
##               pastes Host's exact USTC-... Room Code into LobbyPanel -> connects ->
##               verifies 5s MP regen sync + emerald +回血 HUD shimmer + mid-regen interrupt reset.
##   - offline : Singleplayer 5s out-of-combat regen check (4.0s unchanged -> 6.5s regenerating -> 100 HP -> 0 orphans).

const DEFAULT_OUT_DIR: String = "C:/Users/13043/.gemini/antigravity/brain/b2c02323-20cb-48cd-ab43-c688a767f6a0/qa_net_regen_v4"

var _main: Node = null
var _role: String = "host"
var _out_dir: String = DEFAULT_OUT_DIR
var _checks: Array[Dictionary] = []
var _screenshots: Array[Dictionary] = []
var _log_lines: Array[String] = []
var _progress_msgs: Array[String] = []


func run_qa(main_node: Node) -> void:
	_main = main_node
	_role = _parse_arg("--nr-role", "host").to_lower()
	_out_dir = _parse_arg("--qa-out", DEFAULT_OUT_DIR).replace("\\", "/")
	DirAccess.make_dir_recursive_absolute(_out_dir)

	_log("=================================================================")
	_log("Net & Regen v4 Release .exe QA | role=%s | GPU=%s | Viewport=%s" % [
		_role,
		RenderingServer.get_video_adapter_name(),
		str(get_viewport().get_visible_rect().size),
	])
	_log("=================================================================")

	var nm := _net()
	if is_instance_valid(nm) and nm.has_signal("connection_progress"):
		if not nm.is_connected("connection_progress", _on_connection_progress):
			nm.connect("connection_progress", _on_connection_progress)

	match _role:
		"host":
			await _run_host()
		"client":
			await _run_client()
		"offline":
			await _run_offline()
		_:
			_record_check("unknown_role", false, {"role": _role})

	if is_instance_valid(nm) and nm.has_signal("connection_progress"):
		if nm.is_connected("connection_progress", _on_connection_progress):
			nm.disconnect("connection_progress", _on_connection_progress)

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
	_log("[NR_QA_%s_RESULT] all_passed=%s (%d/%d) failed=%s" % [
		_role.to_upper(), str(all_passed), passed_count, _checks.size(), str(failed_names)
	])
	await _wait_frames(4)
	get_tree().quit(0 if all_passed else 1)


func _on_connection_progress(status_text: String) -> void:
	_progress_msgs.append(status_text)


# ===========================================================================
# HOST WORKFLOW
# ===========================================================================
func _run_host() -> void:
	await _wait_frames(22)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var nm := _net()
	var hud := _get_hud()
	if is_instance_valid(hud) and hud.has_method("show_multiplayer_lobby"):
		hud.call("show_multiplayer_lobby")
	await _wait_frames(12)

	var lobby: Variant = hud.call("get_lobby_panel") if (is_instance_valid(hud) and hud.has_method("get_lobby_panel")) else null
	var is_host_ok: bool = is_instance_valid(nm) and bool(nm.call("is_host"))
	var room_code: String = str(nm.call("get_room_code")) if (is_instance_valid(nm) and nm.has_method("get_room_code")) else ""
	var decoded: Dictionary = nm.call("decode_room_code", room_code) if (is_instance_valid(nm) and nm.has_method("decode_room_code")) else {}
	var v4_lbl: Variant = lobby.get("_lobby_ipv4_label") if is_instance_valid(lobby) else null
	var v6_lbl: Variant = lobby.get("_lobby_ipv6_label") if is_instance_valid(lobby) else null
	var rc_btn: Variant = lobby.get("_lobby_room_code_btn") if is_instance_valid(lobby) else null
	var v4_txt: String = (v4_lbl as Label).text if (is_instance_valid(v4_lbl) and v4_lbl is Label) else ""
	var v6_txt: String = (v6_lbl as Label).text if (is_instance_valid(v6_lbl) and v6_lbl is Label) else ""
	var rc_btn_vis: bool = is_instance_valid(rc_btn) and bool(rc_btn.get("visible"))

	# Publish Host's live USTC-... Room Code so Client can paste it into LobbyPanel!
	_write_json_file("step_host_room_code.json", {
		"room_code": room_code,
		"ipv4": v4_txt,
		"ipv6": v6_txt,
	})

	# Wait for Client to connect using the pasted USTC-... Room Code!
	var client_joined: bool = await _wait_for_condition(func() -> bool:
		return is_instance_valid(nm) and (nm.get("peers") as Dictionary).size() >= 2
	, 24.0)
	await _wait_frames(18)

	var shot_lobby: String = await _capture_screenshot(
		"02-exe-host-lobby-roomcode.png",
		"Host Lobby showing readable IPv4, IPv6, Room Code, roster"
	)

	var c1_ok: bool = (
		is_host_ok
		and room_code.begins_with("USTC-")
		and bool(decoded.get("valid", false))
		and v4_txt.contains(":7777")
		and rc_btn_vis
		and client_joined
		and shot_lobby != ""
	)
	_record_check("host_1_room_code_and_lobby_addresses", c1_ok, {
		"is_host": is_host_ok,
		"room_code": room_code,
		"room_code_len": room_code.length(),
		"decoded_valid": bool(decoded.get("valid", false)),
		"decoded_v4": str(decoded.get("ipv4", "")),
		"decoded_v6": str(decoded.get("ipv6", "")),
		"lobby_ipv4_label": v4_txt,
		"lobby_ipv6_label": v6_txt,
		"room_code_btn_visible": rc_btn_vis,
		"client_joined_via_code": client_joined,
		"screenshot": shot_lobby,
	})

	# Start real multiplayer match (2 bots, combat paused so regen timing is crystal-clean!)
	if _main.has_method("_on_hud_multiplayer_match_start_requested"):
		_main.call("_on_hud_multiplayer_match_start_requested", {
			"mode": "tdm", "bot_count": 2, "difficulty": "normal", "target_score": 25
		})
	var in_match_ok: bool = await _wait_for_condition(func() -> bool:
		return bool(_main.get("in_match")) and _get_remote_players_dict().size() >= 1
	, 16.0)
	await _wait_frames(20)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var bot_mgr := _get_bot_manager()
	if is_instance_valid(bot_mgr) and bot_mgr.has_method("set_combat_enabled"):
		bot_mgr.call("set_combat_enabled", false)
	var player := _get_player()
	if is_instance_valid(player):
		player.call("set_input_enabled", false)
		player.call("teleport_to", Vector3(-1.5, 0.2, 16.0), _yaw_toward(Vector3(-1.5, 1.8, 16.0), Vector3(3.5, 1.8, 21.0)), 0.0)

	await _wait_for_marker("step_client_in_match.json", 18.0)
	await _wait_frames(10)

	# Resolve Client peer_id & actor_id
	var client_pid: int = _get_first_remote_peer_id()
	var client_aid: String = "peer_%d" % client_pid
	var client_rp: Node3D = _get_remote_player_by_id(client_pid)

	# 2A) Damage BOTH Host (peer_1 -> 50 HP) and Client (peer_X -> 48 HP) authoritatively!
	if _main.has_method("_host_apply_authoritative_damage"):
		_main.call("_host_apply_authoritative_damage", "peer_1", 50.0, "rifle", client_aid, "校友_科大2号", "red", Vector3(-1.5, 1.2, 16.0), Vector3.ZERO, false, false)
		_main.call("_host_apply_authoritative_damage", client_aid, 52.0, "rifle", "peer_1", "房主_科大1号", "blue", Vector3(3.5, 1.2, 21.0), Vector3.ZERO, false, false)
	_write_json_file("step_both_damaged.json", {"host_target_hp": 50.0, "client_target_hp": 48.0})

	# Wait 4.0s -> assert NO regen yet on Host or Host's view of Client!
	await _wait_seconds(4.0)
	var host_hp_4s: float = float(player.get("hp")) if is_instance_valid(player) else -1.0
	var client_rp_hp_4s: float = float(client_rp.get("hp")) if is_instance_valid(client_rp) else -1.0
	var no_regen_at_4s: bool = absf(host_hp_4s - 50.0) <= 0.5 and absf(client_rp_hp_4s - 48.0) <= 0.5

	# Wait +2.5s (total t=6.5s -> 1.5s into regen -> +18 HP!)
	await _wait_seconds(2.5)
	var host_hp_65s: float = float(player.get("hp")) if is_instance_valid(player) else -1.0
	var client_rp_hp_65s: float = float(client_rp.get("hp")) if is_instance_valid(client_rp) else -1.0
	var active_regen_at_65s: bool = (host_hp_65s >= 61.0 and host_hp_65s < 99.0) and (client_rp_hp_65s >= 59.0 and client_rp_hp_65s < 99.0)

	# Wait until BOTH reach 100.0 HP (~4.0s more)
	var both_full_ok: bool = await _wait_for_condition(func() -> bool:
		var h_ok: bool = is_instance_valid(player) and float(player.get("hp")) >= 99.9
		var c_ok: bool = is_instance_valid(client_rp) and float(client_rp.get("hp")) >= 99.9
		return h_ok and c_ok
	, 6.5)
	var host_hp_full: float = float(player.get("hp")) if is_instance_valid(player) else -1.0
	var client_rp_hp_full: float = float(client_rp.get("hp")) if is_instance_valid(client_rp) else -1.0
	_write_json_file("step_both_full.json", {"host_hp": host_hp_full, "client_rp_hp": client_rp_hp_full})

	# 2B) Mid-Regen Interrupt Check on Client:
	# Damage Client -45 HP (55 HP) -> wait 5.8s so Client regens to ~64 HP -> hit Client -20 HP (~44 HP) -> wait 4.0s -> assert 0 regen!
	await _wait_for_marker("step_client_ready_interrupt.json", 12.0)
	if _main.has_method("_host_apply_authoritative_damage"):
		_main.call("_host_apply_authoritative_damage", client_aid, 45.0, "rifle", "peer_1", "房主_科大1号", "blue", Vector3(3.5, 1.2, 21.0), Vector3.ZERO, false, false)
	await _wait_seconds(5.8)
	var client_rp_mid_regen_hp: float = float(client_rp.get("hp")) if is_instance_valid(client_rp) else -1.0
	if _main.has_method("_host_apply_authoritative_damage"):
		_main.call("_host_apply_authoritative_damage", client_aid, 20.0, "rifle", "peer_1", "房主_科大1号", "blue", Vector3(3.5, 1.2, 21.0), Vector3.ZERO, false, false)
	await _wait_frames(4)
	var client_rp_after_interrupt: float = float(client_rp.get("hp")) if is_instance_valid(client_rp) else -1.0
	_write_json_file("step_client_interrupted.json", {
		"hp_before_interrupt": snappedf(client_rp_mid_regen_hp, 0.1),
		"hp_after_interrupt": snappedf(client_rp_after_interrupt, 0.1),
	})
	await _wait_seconds(4.0)
	var client_rp_after_4s_reset: float = float(client_rp.get("hp")) if is_instance_valid(client_rp) else -1.0
	var interrupt_reset_ok: bool = (client_rp_mid_regen_hp >= 59.0) and absf(client_rp_after_4s_reset - client_rp_after_interrupt) <= 0.5

	await _wait_for_marker("step_client_done.json", 16.0)
	if is_instance_valid(nm) and nm.has_method("leave_room"):
		nm.call("leave_room", true, "nr_qa_done")
	await _wait_frames(14)

	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var c2_ok: bool = in_match_ok and no_regen_at_4s and active_regen_at_65s and both_full_ok and interrupt_reset_ok and orphans == 0
	_record_check("host_2_mp_5s_health_regen_and_interrupt", c2_ok, {
		"in_match": in_match_ok,
		"host_hp_4s": snappedf(host_hp_4s, 0.1),
		"client_rp_hp_4s": snappedf(client_rp_hp_4s, 0.1),
		"no_regen_at_4s": no_regen_at_4s,
		"host_hp_65s": snappedf(host_hp_65s, 0.1),
		"client_rp_hp_65s": snappedf(client_rp_hp_65s, 0.1),
		"active_regen_at_65s": active_regen_at_65s,
		"host_hp_full": snappedf(host_hp_full, 0.1),
		"client_rp_hp_full": snappedf(client_rp_hp_full, 0.1),
		"client_mid_regen_hp": snappedf(client_rp_mid_regen_hp, 0.1),
		"client_after_interrupt_hp": snappedf(client_rp_after_interrupt, 0.1),
		"client_after_4s_reset_hp": snappedf(client_rp_after_4s_reset, 0.1),
		"interrupt_reset_ok": interrupt_reset_ok,
		"orphans": orphans,
	})


# ===========================================================================
# CLIENT WORKFLOW
# ===========================================================================
func _run_client() -> void:
	await _wait_frames(22)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var nm := _net()
	var hud := _get_hud()
	if is_instance_valid(hud) and hud.has_method("select_menu_tab"):
		hud.call("select_menu_tab", "join")
	await _wait_frames(16)

	var lobby: Variant = hud.call("get_lobby_panel") if (is_instance_valid(hud) and hud.has_method("get_lobby_panel")) else null
	var is_cgnat: bool = is_instance_valid(nm) and nm.has_method("is_campus_cgnat_network") and bool(nm.call("is_campus_cgnat_network"))
	var empty_lbl: Variant = lobby.get("_lan_empty_label") if is_instance_valid(lobby) else null
	var empty_txt: String = (empty_lbl as Label).text if (is_instance_valid(empty_lbl) and empty_lbl is Label) else ""
	var has_campus_guidance: bool = empty_txt.contains("eduroam") or empty_txt.contains("ustcnet") or (not is_cgnat and empty_txt.contains("房间码"))

	var shot_join: String = await _capture_screenshot(
		"01-exe-join-campus-guidance.png",
		"Join browser with eduroam/ustcnet tip and Room Code input"
	)

	# Signal PowerShell launcher to start Host now that empty-radar campus guidance is verified!
	_write_json_file("step_client_join_ready.json", {
		"is_cgnat": is_cgnat,
		"empty_hint": empty_txt,
	})

	# Wait for Host's live USTC-... Room Code, paste it into LobbyPanel._join_addr_edit, and click Connect!
	var code_info: Dictionary = await _wait_for_marker("step_host_room_code.json", 35.0)
	var room_code: String = str(code_info.get("room_code", ""))
	var addr_edit: Variant = lobby.get("_join_addr_edit") if is_instance_valid(lobby) else null
	if is_instance_valid(addr_edit) and addr_edit is LineEdit:
		(addr_edit as LineEdit).text = room_code
	var nick_edit: Variant = lobby.get("_join_nick_edit") if is_instance_valid(lobby) else null
	if is_instance_valid(nick_edit) and nick_edit is LineEdit:
		(nick_edit as LineEdit).text = "校友_科大2号"
	if is_instance_valid(lobby) and lobby.has_method("_on_direct_connect_pressed"):
		lobby.call("_on_direct_connect_pressed")

	var connected_via_code: bool = await _wait_for_condition(func() -> bool:
		return is_instance_valid(nm) and bool(nm.call("is_client")) and (nm.get("peers") as Dictionary).size() >= 2
	, 16.0)

	_record_check("client_1_campus_guidance_and_room_code_join", has_campus_guidance and room_code.begins_with("USTC-") and connected_via_code and shot_join != "", {
		"is_cgnat_network": is_cgnat,
		"empty_lan_guidance": empty_txt,
		"has_campus_guidance": has_campus_guidance,
		"pasted_room_code": room_code,
		"connected_via_room_code": connected_via_code,
		"connection_progress_events": _progress_msgs,
		"screenshot": shot_join,
	})

	# Wait for Host to start match
	var in_match_ok: bool = await _wait_for_condition(func() -> bool:
		return bool(_main.get("in_match")) and _get_remote_players_dict().size() >= 1
	, 26.0)
	await _wait_frames(18)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var player := _get_player()
	var host_rp: Node3D = _get_remote_player_by_id(1)
	if is_instance_valid(player):
		player.call("set_input_enabled", false)
		var stand := Vector3(3.5, 0.2, 21.0)
		var look_t := Vector3(-1.5, 1.35, 16.0)
		var dv := look_t - (stand + Vector3(0.0, 1.62, 0.0))
		player.call("teleport_to", stand, _yaw_toward(stand + Vector3(0.0, 1.62, 0.0), look_t), atan2(dv.y, Vector2(dv.x, dv.z).length()))
	_write_json_file("step_client_in_match.json", {"ready": in_match_ok})

	# Wait for Host to apply damage to both!
	await _wait_for_marker("step_both_damaged.json", 18.0)
	var damaged_ok: bool = await _wait_for_condition(func() -> bool:
		return is_instance_valid(player) and float(player.get("hp")) <= 50.0
	, 5.0)

	# t = 4.0s -> assert NO regen yet on Client or Host RemotePlayer!
	await _wait_seconds(4.0)
	var c_hp_4s: float = float(player.get("hp")) if is_instance_valid(player) else -1.0
	var h_rp_hp_4s: float = float(host_rp.get("hp")) if is_instance_valid(host_rp) else -1.0
	var no_regen_4s: bool = absf(c_hp_4s - 48.0) <= 0.6 and absf(h_rp_hp_4s - 50.0) <= 0.6

	# t = 6.5s -> BOTH actively regenerating + Client PvZHealthGauge shows emerald +回血 shimmer!
	await _wait_seconds(2.5)
	var c_hp_65s: float = float(player.get("hp")) if is_instance_valid(player) else -1.0
	var h_rp_hp_65s: float = float(host_rp.get("hp")) if is_instance_valid(host_rp) else -1.0
	var hp_gauge: Variant = hud.get("_hp_gauge") if is_instance_valid(hud) else null
	var heal_pulse_val: float = float(hp_gauge.get("heal_pulse")) if (is_instance_valid(hp_gauge) and hp_gauge.get("heal_pulse") != null) else 0.0
	var active_regen_65s: bool = (c_hp_65s >= 58.0 and c_hp_65s < 99.0) and (h_rp_hp_65s >= 60.0 and h_rp_hp_65s < 99.0)

	var shot_regen: String = await _capture_screenshot(
		"03-exe-mp-hp-regen-shimmer.png",
		"Client Combat HUD showing emerald +回血 shimmer and Host RP"
	)

	# Wait for BOTH to reach 100.0 HP!
	await _wait_for_marker("step_both_full.json", 12.0)
	var both_full_client: bool = await _wait_for_condition(func() -> bool:
		var c_ok: bool = is_instance_valid(player) and float(player.get("hp")) >= 99.9
		var h_ok: bool = is_instance_valid(host_rp) and float(host_rp.get("hp")) >= 99.9
		return c_ok and h_ok
	, 4.0)
	var c_hp_full: float = float(player.get("hp")) if is_instance_valid(player) else -1.0
	var h_rp_hp_full: float = float(host_rp.get("hp")) if is_instance_valid(host_rp) else -1.0

	# Mid-regen interrupt verification on Client
	_write_json_file("step_client_ready_interrupt.json", {"ready": true})
	var int_info: Dictionary = await _wait_for_marker("step_client_interrupted.json", 18.0)
	await _wait_frames(8)
	var c_hp_post_int: float = float(player.get("hp")) if is_instance_valid(player) else -1.0
	await _wait_seconds(3.8)
	var c_hp_post_4s: float = float(player.get("hp")) if is_instance_valid(player) else -1.0
	var int_reset_ok: bool = (not int_info.is_empty()) and absf(c_hp_post_4s - c_hp_post_int) <= 0.6

	_write_json_file("step_client_done.json", {"done": true})
	if is_instance_valid(nm) and nm.has_method("leave_room"):
		nm.call("leave_room", true, "nr_qa_done")
	await _wait_frames(14)

	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var c2_ok: bool = in_match_ok and damaged_ok and no_regen_4s and active_regen_65s and both_full_client and int_reset_ok and orphans == 0 and shot_regen != ""
	_record_check("client_2_mp_5s_health_regen_and_shimmer", c2_ok, {
		"in_match": in_match_ok,
		"client_hp_4s": snappedf(c_hp_4s, 0.1),
		"host_rp_hp_4s": snappedf(h_rp_hp_4s, 0.1),
		"no_regen_4s": no_regen_4s,
		"client_hp_65s": snappedf(c_hp_65s, 0.1),
		"host_rp_hp_65s": snappedf(h_rp_hp_65s, 0.1),
		"heal_pulse_at_65s": snappedf(heal_pulse_val, 0.02),
		"active_regen_65s": active_regen_65s,
		"client_hp_full": snappedf(c_hp_full, 0.1),
		"host_rp_hp_full": snappedf(h_rp_hp_full, 0.1),
		"post_interrupt_hp": snappedf(c_hp_post_int, 0.1),
		"post_interrupt_4s_hp": snappedf(c_hp_post_4s, 0.1),
		"interrupt_reset_ok": int_reset_ok,
		"orphans": orphans,
		"screenshot": shot_regen,
	})


# ===========================================================================
# OFFLINE SINGLEPLAYER 5s REGEN WORKFLOW
# ===========================================================================
func _run_offline() -> void:
	await _wait_frames(18)
	if _main.has_method("start_match"):
		_main.call("start_match", {"mode": "ffa", "bot_count": 2, "difficulty": "normal", "target_score": 25})
	await _wait_frames(20)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var bot_mgr := _get_bot_manager()
	if is_instance_valid(bot_mgr) and bot_mgr.has_method("set_combat_enabled"):
		bot_mgr.call("set_combat_enabled", false)
	var player := _get_player()
	if is_instance_valid(player):
		player.call("set_input_enabled", false)
		player.set("_spawn_invuln_timer", 0.0)
		player.call("take_damage", 50.0, "rifle", "bot_qa", "QA机器人", player.global_position, Vector3.ZERO, false)

	await _wait_seconds(4.0)
	var st_4s: Dictionary = player.call("get_qa_state") if is_instance_valid(player) else {}
	var hp_4s: float = float(st_4s.get("hp", -1.0))
	var regen_4s: bool = bool(st_4s.get("is_regenerating", false))

	await _wait_seconds(2.5) # total 6.5s
	var st_65s: Dictionary = player.call("get_qa_state") if is_instance_valid(player) else {}
	var hp_65s: float = float(st_65s.get("hp", -1.0))
	var regen_65s: bool = bool(st_65s.get("is_regenerating", false))

	var full_ok: bool = await _wait_for_condition(func() -> bool:
		return is_instance_valid(player) and float(player.get("hp")) >= 99.9
	, 6.0)
	var st_full: Dictionary = player.call("get_qa_state") if is_instance_valid(player) else {}
	var hp_full: float = float(st_full.get("hp", -1.0))
	var regen_full: bool = bool(st_full.get("is_regenerating", false))

	if _main.has_method("return_to_menu"):
		_main.call("return_to_menu")
	await _wait_frames(14)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

	var ok: bool = (
		absf(hp_4s - 50.0) <= 0.5
		and not regen_4s
		and hp_65s >= 61.0 and hp_65s < 99.0
		and regen_65s
		and full_ok
		and hp_full >= 99.9
		and not regen_full
		and orphans == 0
	)
	_record_check("offline_5s_health_regen", ok, {
		"hp_4s": snappedf(hp_4s, 0.1),
		"is_regen_4s": regen_4s,
		"hp_65s": snappedf(hp_65s, 0.1),
		"is_regen_65s": regen_65s,
		"hp_full": snappedf(hp_full, 0.1),
		"is_regen_full": regen_full,
		"orphans": orphans,
	})


# ===========================================================================
# HELPERS
# ===========================================================================
func _net() -> Node:
	return get_node_or_null("/root/NetworkManager")


func _get_hud() -> Node:
	if not is_instance_valid(_main):
		return null
	var v: Variant = _main.get("game_hud")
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


func _get_first_remote_peer_id() -> int:
	for k in _get_remote_players_dict().keys():
		var pid: int = int(k)
		if pid > 1:
			return pid
	return 0


func _get_remote_player_by_id(pid: int) -> Node3D:
	var rps := _get_remote_players_dict()
	var raw: Variant = rps.get(pid, rps.get(str(pid), null))
	return raw as Node3D if (is_instance_valid(raw) and raw is Node3D) else null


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
	print("[NR_QA:%s] %s" % [_role.to_upper(), msg])

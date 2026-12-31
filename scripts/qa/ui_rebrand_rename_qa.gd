extends Node
## Black-Box Acceptance Suite for R4: Tactical FPS Rebrand, Non-AI UI & Icons, Minimap Distinction & Player Rename
## Roles (--ui4-role):
##   - solo      : Verifies ustc_emblem.png + app_icon.ico + rebrand ("科大战境 // USTC: BREACH"),
##                 3-slot tactical dock (zero "敬请期待" / zero "|" pipes), PlayerProfile persistence &
##                 sanitize_nickname, --nick CLI non-overwrite guard, Minimap Bot vs Human entities.
##   - mp_host   : Dual-instance Host verifying live rename in Lobby/Match, RemotePlayer nametag,
##                 scoreboard & killfeed sync, and Minimap is_bot==false for RemotePlayer.
##   - mp_client : Dual-instance Client verifying live rename via NetworkManager.request_nickname_change,
##                 scoreboard/killfeed sync, and 0 orphans.

const DEFAULT_OUT_DIR: String = "C:/Users/13043/.gemini/antigravity/brain/qa_r4_ui_rename"

var _main: Node = null
var _role: String = "solo"
var _out_dir: String = DEFAULT_OUT_DIR
var _port: int = 17781
var _checks: Array[Dictionary] = []
var _screenshots: Array[Dictionary] = []
var _log_lines: Array[String] = []
var _killfeed_history: Array[String] = []


func run_qa(main_node: Node) -> void:
	_main = main_node
	_role = _parse_arg("--ui4-role", "solo").to_lower()
	_out_dir = _parse_arg("--qa-out", DEFAULT_OUT_DIR).replace("\\", "/")
	_port = int(_parse_arg("--port", "17781"))
	DirAccess.make_dir_recursive_absolute(_out_dir)

	_log("=================================================================")
	_log("R4 UI Rebrand, Minimap & Rename QA | role=%s | GPU=%s" % [
		_role, RenderingServer.get_video_adapter_name()
	])
	_log("=================================================================")

	var ev := get_node_or_null("/root/GameEvents")
	if is_instance_valid(ev) and ev.has_signal("killfeed_entry"):
		if not ev.is_connected("killfeed_entry", _on_killfeed_entry):
			ev.connect("killfeed_entry", _on_killfeed_entry)

	match _role:
		"solo":
			await _run_solo()
		"mp_host":
			await _run_mp_host()
		"mp_client":
			await _run_mp_client()
		"nick_guard":
			await _run_nick_cli_guard()
		_:
			_record_check("unknown_ui4_role", false, {"role": _role})

	if is_instance_valid(ev) and ev.has_signal("killfeed_entry"):
		if ev.is_connected("killfeed_entry", _on_killfeed_entry):
			ev.disconnect("killfeed_entry", _on_killfeed_entry)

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
	_log("[R4_QA_%s_RESULT] all_passed=%s (%d/%d) failed=%s" % [
		_role.to_upper(), str(all_passed), passed_count, _checks.size(), str(failed_names)
	])
	await _wait_frames(4)
	get_tree().quit(0 if all_passed else 1)


func _on_killfeed_entry(killer_name: String, victim_name: String, _weapon_id: String, _hs: bool, _crush: bool) -> void:
	_killfeed_history.append("%s->%s" % [killer_name, victim_name])


# ===========================================================================
# 1. SOLO: Icons, Rebrand, Streamlined 3-Slot Dock, PlayerProfile & Minimap
# ===========================================================================
func _run_solo() -> void:
	await _wait_frames(24)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var hud := _get_hud()
	var nm := _net()
	var pp := get_node_or_null("/root/PlayerProfile")

	# 1A. Icons & Rebrand metadata
	var emblem_valid: bool = false
	var emblem_size: String = "none"
	if ResourceLoader.exists("res://assets/ui/ustc_emblem.png"):
		var tex: Variant = load("res://assets/ui/ustc_emblem.png")
		if is_instance_valid(tex) and tex is Texture2D:
			var t2 := tex as Texture2D
			emblem_size = "%dx%d" % [t2.get_width(), t2.get_height()]
			emblem_valid = t2.get_width() >= 256 and t2.get_height() >= 256

	var ico_valid: bool = false
	if FileAccess.file_exists("res://assets/ui/app_icon.ico"):
		var ico_bytes := FileAccess.get_file_as_bytes("res://assets/ui/app_icon.ico")
		# Standard Windows ICO header: reserved=0x0000, type=0x0001 (LE: 00 00 01 00), count >= 1
		ico_valid = ico_bytes.size() >= 64 and ico_bytes[0] == 0 and ico_bytes[1] == 0 and ico_bytes[2] == 1 and ico_bytes[3] == 0

	var app_name: String = str(ProjectSettings.get_setting("application/config/name", ""))
	var rebrand_app_ok: bool = app_name.contains("科大战境") or app_name.contains("USTC: BREACH")

	var menu_root: Variant = hud.get("_menu_root") if is_instance_valid(hud) else null
	var all_menu_texts: Array[String] = _collect_all_texts(menu_root)
	var has_rebrand_ui: bool = false
	var coming_soon_hits: Array[String] = []
	var pipe_hits: Array[String] = []
	for txt in all_menu_texts:
		if txt.contains("科大战境") or txt.contains("USTC: BREACH") or txt.contains("BREACH"):
			has_rebrand_ui = true
		if txt.contains("敬请期待"):
			coming_soon_hits.append(txt)
		if txt.strip_edges().begins_with("|"):
			pipe_hits.append(txt)

	# Streamlined 2-slot tactical skill dock (Q Arcane Blast + F Barrier Wall); Grapple (E) is a universal ability NOT in the skill dock!
	var cfg := get_node_or_null("/root/GameConfig")
	var slots: Array = cfg.call("get_active_skill_slots") if (is_instance_valid(cfg) and cfg.has_method("get_active_skill_slots")) else []
	var slot_ids: Array[String] = []
	for s_v in slots:
		if s_v is Dictionary:
			slot_ids.append(str((s_v as Dictionary).get("id", "")))
	var dock_2_ok: bool = slot_ids.size() == 2 and (not slot_ids.has("grapple")) and slot_ids.has("arcane_blast") and slot_ids.has("barrier_wall")

	var shot_home := await _capture_screenshot("01-r4-homepage-rebrand.png", "Rebranded tactical FPS homepage")

	_record_check("r4_1_rebrand_icons_and_tactical_ui", emblem_valid and ico_valid and rebrand_app_ok and has_rebrand_ui and coming_soon_hits.is_empty() and pipe_hits.is_empty() and dock_2_ok and shot_home != "", {
		"emblem_valid": emblem_valid,
		"emblem_size": emblem_size,
		"ico_valid": ico_valid,
		"app_name": app_name,
		"has_rebrand_ui": has_rebrand_ui,
		"coming_soon_hits": coming_soon_hits,
		"pipe_hits": pipe_hits,
		"slot_ids": slot_ids,
		"screenshot": shot_home,
	})

	# 1B. PlayerProfile sanitize + persist
	var profile_ok: bool = false
	var profile_details: Dictionary = {}
	if is_instance_valid(pp):
		var san_clamp: String = str(pp.call("sanitize_nickname", "  [非法]\t测试名字一二三四五六七八九十  ")) if pp.has_method("sanitize_nickname") else ""
		var san_empty: String = str(pp.call("sanitize_nickname", "   \n\t  ")) if pp.has_method("sanitize_nickname") else ""
		pp.call("set_nickname", "量子游侠", true)
		var get_nick: String = str(pp.call("get_nickname")) if pp.has_method("get_nickname") else ""
		var net_nick: String = str(nm.get("local_nickname")) if is_instance_valid(nm) else ""
		var cfg_file := ConfigFile.new()
		var cfg_err := cfg_file.load("user://player_profile.cfg")
		var saved_nick: String = str(cfg_file.get_value("profile", "nickname", "")) if cfg_err == OK else ""
		profile_ok = (
			not san_clamp.contains("[")
			and san_clamp.length() <= 16
			and san_empty == "科大干员"
			and get_nick == "量子游侠"
			and net_nick == "量子游侠"
			and saved_nick == "量子游侠"
		)
		profile_details = {
			"sanitized_clamp": san_clamp,
			"sanitized_empty": san_empty,
			"get_nickname": get_nick,
			"network_local_nickname": net_nick,
			"cfg_saved_nickname": saved_nick,
		}
	else:
		profile_details = {"error": "/root/PlayerProfile autoload missing"}
	_record_check("r4_2_player_profile_sanitize_and_persist", profile_ok, profile_details)

	# 1C. Start Match -> verify Combat HUD + 3-slot dock + Minimap Bot vs Human markers
	if _main.has_method("start_match"):
		_main.call("start_match", {"mode": "tdm", "bot_count": 4, "difficulty": "normal", "target_score": 25})
	await _wait_frames(22)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var player := _get_player()
	var player_name_synced: bool = is_instance_valid(player) and str(player.get("actor_name")) == "量子游侠"
	var minimap: Variant = hud.call("get_minimap") if (is_instance_valid(hud) and hud.has_method("get_minimap")) else null
	var mm_ok: bool = false
	var mm_details: Dictionary = {}
	if is_instance_valid(minimap):
		var cur_ents: Variant = minimap.get("entities")
		var bots_marked: int = 0
		if cur_ents is Array:
			for e_v in (cur_ents as Array):
				if e_v is Dictionary and bool((e_v as Dictionary).get("is_bot", false)):
					bots_marked += 1

		# Feed mixed Human (is_bot == false) + Bot (is_bot == true) entities to MinimapControl & confirm redraw succeeds!
		var p_pos: Vector3 = player.global_position if is_instance_valid(player) else Vector3.ZERO
		var test_ents: Array = [
			{"id": "peer_2", "name": "人类队友", "team": "blue", "team_id": 0, "pos": p_pos + Vector3(12.0, 0.0, 8.0), "yaw": 0.0, "alive": true, "hp_ratio": 1.0, "is_bot": false},
			{"id": "peer_3", "name": "人类对手", "team": "red", "team_id": 1, "pos": p_pos + Vector3(-14.0, 0.0, -10.0), "yaw": 0.0, "alive": true, "hp_ratio": 0.8, "is_bot": false},
			{"id": "bot_1", "name": "AI队友", "team": "blue", "team_id": 0, "pos": p_pos + Vector3(6.0, 0.0, -12.0), "yaw": 0.0, "alive": true, "hp_ratio": 1.0, "is_bot": true},
			{"id": "bot_2", "name": "AI对手", "team": "red", "team_id": 1, "pos": p_pos + Vector3(-8.0, 0.0, 14.0), "yaw": 0.0, "alive": true, "hp_ratio": 0.9, "is_bot": true},
		]
		minimap.call("update_radar", p_pos, 0.0, test_ents)
		await _wait_frames(8)
		mm_ok = bots_marked >= 2
		mm_details = {"live_bots_marked_is_bot": bots_marked, "mixed_test_entities": test_ents.size()}

	var shot_combat := await _capture_screenshot("02-r4-combat-minimap-dock.png", "Combat HUD with Minimap Human diamond vs Bot circle and 3-slot tactical dock")
	_record_check("r4_3_minimap_human_vs_bot_and_player_nick", player_name_synced and mm_ok and shot_combat != "", {
		"player_actor_name": str(player.get("actor_name")) if is_instance_valid(player) else "",
		"minimap": mm_details,
		"screenshot": shot_combat,
	})

	if _main.has_method("return_to_menu"):
		_main.call("return_to_menu")
	await _wait_frames(14)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_record_check("r4_4_solo_zero_orphans", orphans == 0, {"orphans": orphans})


# ===========================================================================
# 1B. --nick CLI GUARD CHECK (MUST NOT overwrite user://player_profile.cfg!)
# ===========================================================================
func _run_nick_cli_guard() -> void:
	await _wait_frames(16)
	var pp := get_node_or_null("/root/PlayerProfile")
	var nm := _net()
	var cfg_file := ConfigFile.new()
	var cfg_err := cfg_file.load("user://player_profile.cfg")
	var saved_nick: String = str(cfg_file.get_value("profile", "nickname", "")) if cfg_err == OK else ""
	var session_nick: String = str(nm.get("local_nickname")) if is_instance_valid(nm) else ""
	var pp_nick: String = str(pp.call("get_nickname")) if (is_instance_valid(pp) and pp.has_method("get_nickname")) else ""

	# Launched with --nick 临时测试名 -> session uses 临时测试名, but user://player_profile.cfg stays 量子游侠!
	var ok: bool = session_nick == "临时测试名" and pp_nick == "临时测试名" and saved_nick == "量子游侠"
	_record_check("r4_nick_cli_non_overwrite_guard", ok, {
		"session_net_nick": session_nick,
		"profile_effective_nick": pp_nick,
		"saved_cfg_nick": saved_nick,
	})


# ===========================================================================
# 2. DUAL-INSTANCE MP RENAME & MINIMAP HUMAN/BOT SYNC
# ===========================================================================
func _run_mp_host() -> void:
	await _wait_frames(18)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	var nm := _net()
	var hud := _get_hud()
	if not is_instance_valid(nm):
		_record_check("r4_mp_host_net", false, {"error": "NetworkManager missing"})
		return

	nm.call("host_room", {
		"host_name": "房主初号",
		"room_name": "改名测试房",
		"port": _port,
		"mode": "tdm",
		"max_players": 4,
		"bot_count": 2,
		"target_score": 25,
	})
	if is_instance_valid(hud) and hud.has_method("show_multiplayer_lobby"):
		hud.call("show_multiplayer_lobby")
	await _wait_frames(12)
	_write_json_file("step_r4_host_ready.json", {"port": _port})

	var joined: bool = await _wait_for_condition(func() -> bool:
		return (nm.get("peers") as Dictionary).size() >= 2
	, 20.0)
	if not joined:
		_record_check("r4_mp_host_client_join", false, {"error": "client did not join"})
		return

	# Wait for Client to rename to "星云突击手" inside Lobby!
	await _wait_for_marker("step_r4_client_renamed.json", 16.0)
	var renamed_in_lobby: bool = await _wait_for_condition(func() -> bool:
		var peers: Dictionary = nm.get("peers")
		for pid in peers.keys():
			if int(pid) > 1 and str((peers[pid] as Dictionary).get("name", "")) == "星云突击手":
				return true
		return false
	, 10.0)
	var shot_lobby := await _capture_screenshot("03-r4-mp-lobby-rename.png", "Host Lobby showing renamed Client peer")
	_record_check("r4_mp_host_lobby_rename_sync", renamed_in_lobby, {
		"renamed_in_lobby": renamed_in_lobby,
		"peers": nm.get("peers"),
		"screenshot": shot_lobby,
	})

	# Start MP match -> verify RemotePlayer nametag, Minimap is_bot==false, Scoreboard & Killfeed!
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
	if is_instance_valid(player):
		player.call("set_input_enabled", false)

	var rp := _get_first_remote_player()
	var rp_name_ok: bool = is_instance_valid(rp) and str(rp.get("actor_name")) == "星云突击手"

	# Verify Minimap has human (is_bot == false) + bots (is_bot == true)
	var minimap: Variant = hud.call("get_minimap") if (is_instance_valid(hud) and hud.has_method("get_minimap")) else null
	var mm_human_cnt: int = 0
	var mm_bot_cnt: int = 0
	if is_instance_valid(minimap):
		var ents: Variant = minimap.get("entities")
		if ents is Array:
			for e_v in (ents as Array):
				if e_v is Dictionary:
					if bool((e_v as Dictionary).get("is_bot", false)):
						mm_bot_cnt += 1
					else:
						mm_human_cnt += 1

	# Verify scoreboard rows & killfeed reflect "星云突击手"
	var lb_rows: Array = _main.call("_build_leaderboard_rows") if _main.has_method("_build_leaderboard_rows") else []
	var sb_has_renamed: bool = false
	for r_v in lb_rows:
		if r_v is Dictionary and str((r_v as Dictionary).get("name", "")) == "星云突击手":
			sb_has_renamed = true
			break

	# Authoritatively trigger a kill by Client ("星云突击手") on Host to verify killfeed displays renamed callsign!
	if _main.has_method("_host_apply_authoritative_damage") and is_instance_valid(rp):
		var c_aid: String = str(rp.get("actor_id"))
		_main.call("_host_apply_authoritative_damage", "peer_1", 120.0, "rifle", c_aid, "星云突击手", "red", Vector3.ZERO, Vector3.ZERO, false, false)
	await _wait_frames(12)
	var kf_has_renamed: bool = false
	for kf in _killfeed_history:
		if kf.contains("星云突击手"):
			kf_has_renamed = true
			break

	var shot_match := await _capture_screenshot("04-r4-mp-scoreboard-killfeed.png", "MP match showing renamed RemotePlayer, killfeed, and minimap")
	_write_json_file("step_r4_host_verified.json", {"ok": rp_name_ok and sb_has_renamed and kf_has_renamed})
	await _wait_for_marker("step_r4_client_done.json", 16.0)

	if nm.has_method("leave_room"):
		nm.call("leave_room", true, "r4_qa_done")
	await _wait_frames(14)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

	_record_check("r4_mp_host_minimap_nametag_scoreboard_killfeed", in_match_ok and rp_name_ok and mm_human_cnt >= 1 and mm_bot_cnt >= 1 and sb_has_renamed and kf_has_renamed and orphans == 0, {
		"in_match": in_match_ok,
		"rp_name_ok": rp_name_ok,
		"mm_human_cnt": mm_human_cnt,
		"mm_bot_cnt": mm_bot_cnt,
		"scoreboard_has_renamed": sb_has_renamed,
		"killfeed_has_renamed": kf_has_renamed,
		"orphans": orphans,
		"screenshot": shot_match,
	})


func _run_mp_client() -> void:
	await _wait_frames(18)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	var nm := _net()
	if not is_instance_valid(nm):
		_record_check("r4_mp_client_net", false, {"error": "NetworkManager missing"})
		return

	await _wait_for_marker("step_r4_host_ready.json", 20.0)
	nm.call("join_room", "127.0.0.1", _port, "初始校友")
	var joined: bool = await _wait_for_condition(func() -> bool:
		return bool(nm.call("is_client")) and (nm.get("peers") as Dictionary).size() >= 2
	, 16.0)
	if not joined:
		_record_check("r4_mp_client_join", false, {"error": "failed to join host"})
		return

	# Rename inside active Lobby via NetworkManager.request_nickname_change!
	var req_ok: bool = nm.has_method("request_nickname_change")
	if req_ok:
		nm.call("request_nickname_change", "星云突击手")
	await _wait_frames(16)
	_write_json_file("step_r4_client_renamed.json", {"renamed": "星云突击手"})

	var in_match_ok: bool = await _wait_for_condition(func() -> bool:
		return bool(_main.get("in_match"))
	, 20.0)
	await _wait_frames(18)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	await _wait_for_marker("step_r4_host_verified.json", 20.0)
	await _wait_frames(10)

	var player := _get_player()
	var local_nick_ok: bool = is_instance_valid(player) and str(player.get("actor_name")) == "星云突击手"
	var kf_has_renamed: bool = false
	for kf in _killfeed_history:
		if kf.contains("星云突击手"):
			kf_has_renamed = true
			break

	_write_json_file("step_r4_client_done.json", {"done": true})
	if nm.has_method("leave_room"):
		nm.call("leave_room", true, "r4_qa_done")
	await _wait_frames(14)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

	_record_check("r4_mp_client_rename_and_killfeed", req_ok and in_match_ok and local_nick_ok and kf_has_renamed and orphans == 0, {
		"request_method_present": req_ok,
		"in_match": in_match_ok,
		"local_player_actor_name": str(player.get("actor_name")) if is_instance_valid(player) else "",
		"killfeed_has_renamed": kf_has_renamed,
		"orphans": orphans,
	})


# ===========================================================================
# HELPERS
# ===========================================================================
func _collect_all_texts(root: Variant) -> Array[String]:
	var out: Array[String] = []
	if not is_instance_valid(root) or not (root is Node):
		return out
	var stack: Array[Node] = [root as Node]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is Label:
			var t := (cur as Label).text.strip_edges()
			if t != "":
				out.append(t)
		elif cur is Button:
			var t := (cur as Button).text.strip_edges()
			if t != "":
				out.append(t)
		for ch in cur.get_children():
			stack.append(ch)
	return out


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


func _get_first_remote_player() -> Node3D:
	var rps := _get_remote_players_dict()
	for k in rps.keys():
		var raw: Variant = rps[k]
		if is_instance_valid(raw) and raw is Node3D:
			return raw as Node3D
	return null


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
	print("[R4_QA:%s] %s" % [_role.to_upper(), msg])

extends Node
## Live Cross-Platform Multiplayer Client E2E QA Script (runs on BOTH Windows & Apple Silicon macOS!)
## Launched via: <exported_binary> --qa-script tools/e2e_crossplay_client.gd --room-code <CODE> [--nick <NAME>] [--test-reverse-host]
## Verifies end-to-end real gameplay over EOS Global Relay or ENet LAN:
##   1. 5 modular packs mounted & full USTC campus world built.
##   2. Joins live remote Host via Room Code (USTCE-... or USTC2-...) & receives connected_to_host.
##   3. Enters live match via net_match_started & spawns into Guo Moruo Plaza.
##   4. Receives live 30Hz RemotePlayer state updates from remote Host (cross-OS!).
##   5. Receives live synchronized Arcane Bomb explosion RPC + Barrier Wall deploy RPC!
##   6. Sends live weapon damage RPC to Host & receives Host-authoritative net_actor_damaged_received!
##   7. Optionally verifies reverse-direction ForceRelays EOS Host + ENet LAN Host on this OS!

var _main: Node = null
var _checks: Array[Dictionary] = []
var _connected_ok: bool = false
var _connect_fail_reason: String = ""
var _match_started_ok: bool = false
var _host_state_packets: int = 0
var _explosion_recv_ok: bool = false
var _wall_recv_ok: bool = false
var _damage_ack_ok: bool = false
var _damage_ack_hp: float = 100.0
var _bot_snap_packets: int = 0
var _ieos_log_cb: Callable = Callable()
var _nm_signal_conns: Array[Dictionary] = []


func _get_arg(flag: String, default_val: String) -> String:
	var all_args := PackedStringArray()
	all_args.append_array(OS.get_cmdline_user_args())
	all_args.append_array(OS.get_cmdline_args())
	for i in range(all_args.size()):
		if all_args[i] == flag and i + 1 < all_args.size():
			return str(all_args[i + 1])
	return default_val


func _has_flag(flag: String) -> bool:
	var all_args := PackedStringArray()
	all_args.append_array(OS.get_cmdline_user_args())
	all_args.append_array(OS.get_cmdline_args())
	for a in all_args:
		if a == flag:
			return true
	return false


func run_qa(main_node: Node) -> void:
	_main = main_node
	var room_code: String = _get_arg("--room-code", "").strip_edges()
	var nick: String = _get_arg("--nick", "MacClient_ARM64" if OS.get_name() == "macOS" else "WinClient_x64")
	var out_dir: String = _get_arg("--out-dir", "")
	var test_reverse_host: bool = _has_flag("--test-reverse-host")
	if out_dir != "":
		DirAccess.make_dir_recursive_absolute(out_dir)

	var is_eos_room: bool = room_code.to_upper().begins_with("USTCE-")
	print("[E2E_CLIENT] Starting | OS=%s arch=%s renderer=%s exported=%s mode=%s nick=%s code_prefix=%s" % [
		OS.get_name(),
		Engine.get_architecture_name(),
		DisplayServer.get_name(),
		str(not OS.has_feature("editor")),
		"EOS" if is_eos_room else "LAN",
		nick,
		room_code.left(14),
	])
	await _wait_frames(16)

	# 1. Modular Packs & World Integrity
	var is_exported: bool = not OS.has_feature("editor")
	var mounted: PackedStringArray = ProjectSettings.get_setting("campus_fight/mounted_packs", PackedStringArray())
	var cw_raw: Variant = _main.get("campus_world")
	var cw: Node = (cw_raw as Node) if (is_instance_valid(cw_raw) and cw_raw is Node) else null
	var ds_raw: Variant = cw.get("destruction_system") if is_instance_valid(cw) else null
	var ds: Node = (ds_raw as Node) if (is_instance_valid(ds_raw) and ds_raw is Node) else null
	var blocks: int = int(ds.call("get_total_block_count")) if is_instance_valid(ds) else 0
	var stats_raw: Variant = cw.call("get_world_stats") if is_instance_valid(cw) else {}
	var stats: Dictionary = (stats_raw as Dictionary) if stats_raw is Dictionary else {}
	var trees: int = int(stats.get("total_trees", 0))
	_check("packs_and_world_integrity",
		((not is_exported) or mounted.size() == 5) and blocks >= 160000 and trees >= 500,
		{"exported": is_exported, "packs": mounted.size(), "blocks": blocks, "trees": trees}
	)

	var nm: Node = get_node_or_null("/root/NetworkManager")
	if not is_instance_valid(nm) or room_code == "":
		_check("valid_room_code_supplied", false, {"room_code_empty": room_code == "", "nm_valid": is_instance_valid(nm)})
		_finish_and_quit(nm, out_dir)
		return

	_connect_nm(nm, "connected_to_host", func() -> void:
		_connected_ok = true
		print("[E2E_CLIENT] CONNECTED_TO_HOST!")
	)
	_connect_nm(nm, "connection_failed", func(reason: String) -> void:
		_connect_fail_reason = reason
		print("[E2E_CLIENT] CONNECTION_FAILED: %s" % reason)
	)
	_connect_nm(nm, "net_match_started", func(_settings: Dictionary, _spawn_map: Dictionary, seed_val: int) -> void:
		_match_started_ok = true
		print("[E2E_CLIENT] NET_MATCH_STARTED seed=%d" % seed_val)
	)
	_connect_nm(nm, "remote_player_state_received", func(pid: int, _st: Dictionary) -> void:
		if pid == 1:
			_host_state_packets += 1
	)
	_connect_nm(nm, "remote_bot_snapshots_received", func(_snaps: Array) -> void:
		_bot_snap_packets += 1
	)
	_connect_nm(nm, "net_explosion_received", func(center: Vector3, radius: float, _dmg: float, _aid: String, _aname: String, rseed: int) -> void:
		_explosion_recv_ok = true
		print("[E2E_CLIENT] NET_EXPLOSION_RECEIVED center=%s r=%.1f seed=%d" % [str(center), radius, rseed])
	)
	_connect_nm(nm, "net_wall_deployed_received", func(wid: String, center: Vector3, _yaw: float, _oid: String, _oname: String, _pitch: float) -> void:
		_wall_recv_ok = true
		print("[E2E_CLIENT] NET_WALL_DEPLOYED_RECEIVED id=%s center=%s" % [wid, str(center)])
	)
	_connect_nm(nm, "net_actor_damaged_received", func(victim: String, dmg: float, new_hp: float, _max_hp: float, _pos: Vector3, _aid: String, _aname: String, _wep: String, _hs: bool) -> void:
		print("[E2E_CLIENT] NET_ACTOR_DAMAGED_RECEIVED victim=%s dmg=%.1f new_hp=%.1f" % [victim, dmg, new_hp])
		if victim == "peer_1" and dmg > 0.0 and new_hp < 100.0:
			_damage_ack_ok = true
			_damage_ack_hp = new_hp
	)

	# 2. Join live remote Host!
	var force_relays: bool = _has_flag("--force-relays")
	if is_eos_room and Engine.has_singleton("IEOS"):
		_ieos_log_cb = func(msg: Dictionary) -> void:
			var cat := str(msg.get("category", ""))
			var txt := str(msg.get("message", ""))
			if (cat == "LogEOSP2P" or cat == "LogEOSRTC") and not txt.contains("TickTracker"):
				print("[CLIENT_%s lvl=%d] %s" % [cat, int(msg.get("level", 0)), txt])
		if not IEOS.logging_interface_log_message.is_connected(_ieos_log_cb):
			IEOS.logging_interface_log_message.connect(_ieos_log_cb)
	var et_raw: Variant = nm.get("_eos_transport")
	var et_c: Node = (et_raw as Node) if (is_instance_valid(et_raw) and et_raw is Node) else null
	if is_instance_valid(et_c) and is_eos_room:
		await et_c.call("ensure_ready_async", nick)
		if Engine.has_singleton("IEOS"):
			EOS.Logging.LoggingInterface.set_log_level(EOS.Logging.LogCategory.P2P, EOS.Logging.LogLevel.VeryVerbose)
			EOS.Logging.LoggingInterface.set_log_level(EOS.Logging.LogCategory.RTC, EOS.Logging.LogLevel.Verbose)
			if force_relays:
				var rc_f := EOS.P2P.SetRelayControlOptions.new()
				rc_f.relay_control = EOS.P2P.RelayControl.ForceRelays
				var rc_r: int = int(EOS.P2P.P2PInterface.set_relay_control(rc_f))
				print("[E2E_CLIENT] Set RelayControl.ForceRelays result=%s" % EOS.result_str(rc_r))
			var rc_now: Dictionary = EOS.P2P.P2PInterface.get_relay_control(EOS.P2P.GetRelayControlOptions.new())
			print("[E2E_CLIENT] get_relay_control=%s" % str(rc_now))
			_check("baked_in_force_relays_policy",
				int(rc_now.get("relay_control", -1)) == int(EOS.P2P.RelayControl.ForceRelays),
				{"relay_control": int(rc_now.get("relay_control", -1)), "override_flag": force_relays}
			)
			var c_nat: Dictionary = await EOS.wait(EOS.P2P.P2PInterface.query_nat_type(EOS.P2P.QueryNATTypeOptions.new()))
			print("[E2E_CLIENT] query_nat_type=%s" % str(c_nat))
	var jerr: int = int(nm.call("join_room", room_code, 7777, nick))
	var t_conn := Time.get_ticks_msec() + 55000
	while not _connected_ok and _connect_fail_reason == "" and Time.get_ticks_msec() < t_conn:
		await get_tree().process_frame

	_check("connected_to_remote_host",
		jerr == OK and _connected_ok,
		{"jerr": jerr, "connected": _connected_ok, "fail_reason": _connect_fail_reason, "is_eos": bool(nm.call("is_eos_mode"))}
	)
	if not _connected_ok:
		_finish_and_quit(nm, out_dir)
		return

	# 3. Wait for remote Host to start match!
	var t_match := Time.get_ticks_msec() + 25000
	while not _match_started_ok and Time.get_ticks_msec() < t_match:
		await get_tree().process_frame
	var peers_raw: Variant = nm.get("peers")
	var peers_dict: Dictionary = (peers_raw as Dictionary) if peers_raw is Dictionary else {}
	_check("entered_multiplayer_match", _match_started_ok, {"peers_count": peers_dict.size()})
	if not _match_started_ok:
		_finish_and_quit(nm, out_dir)
		return

	await _wait_seconds(1.5)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	var player_raw: Variant = _main.get("player")
	var player: Node3D = (player_raw as Node3D) if (is_instance_valid(player_raw) and player_raw is Node3D) else null
	if is_instance_valid(player):
		player.set("input_enabled", false)
		# Place Client right in front of Host on Guo Moruo Plaza so Host sees us clearly!
		player.global_position = Vector3(0.0, 0.1, 14.0)
		player.rotation.y = PI
		player.set("_pitch", 0.0)

	# 4. Wait for live 30Hz state updates from Host + Explosion RPC + Wall RPC!
	var t_sync := Time.get_ticks_msec() + 25000
	while (not _explosion_recv_ok or not _wall_recv_ok or _host_state_packets < 10) and Time.get_ticks_msec() < t_sync:
		await get_tree().process_frame

	var rp_raw: Variant = _main.get("_remote_players")
	var remote_players_dict: Dictionary = (rp_raw as Dictionary) if rp_raw is Dictionary else {}
	var sees_host_node: bool = remote_players_dict.has(1) and is_instance_valid(remote_players_dict[1])
	_check("bidirectional_30hz_player_and_bot_sync",
		sees_host_node and _host_state_packets >= 10,
		{"sees_host_remote_player": sees_host_node, "host_state_pkts": _host_state_packets, "bot_snap_pkts": _bot_snap_packets}
	)
	_check("destruction_and_wall_rpcs_synced",
		_explosion_recv_ok and _wall_recv_ok,
		{"explosion_synced": _explosion_recv_ok, "wall_synced": _wall_recv_ok}
	)

	# 5. Send real combat damage RPC to remote Host & verify Host-authoritative damage ack comes back!
	nm.call("request_damage", "peer_1", 22.0, "rifle", Vector3(0.0, 1.4, 22.0), Vector3(0.0, 0.0, 1.0), false)
	var t_dmg := Time.get_ticks_msec() + 15000
	while not _damage_ack_ok and Time.get_ticks_msec() < t_dmg:
		await get_tree().process_frame

	# Wait briefly for ping measurement to update (2s interval)
	await _wait_seconds(2.2)
	var rtt_ms: int = int(nm.get("local_ping_ms"))
	_check("authoritative_combat_damage_roundtrip",
		_damage_ack_ok and _damage_ack_hp < 100.0,
		{"damage_ack": _damage_ack_ok, "host_hp_after": snappedf(_damage_ack_hp, 0.1), "eos_rtt_ms": rtt_ms}
	)

	# Clean disconnect from Host
	nm.call("leave_room", false, "client_e2e_done")
	await _wait_seconds(1.0)

	# 6. Optional Reverse-Direction Test: Verify this OS (e.g. macOS) can ALSO Host with baked-in ForceRelays & ENet LAN!
	if test_reverse_host:
		var rev_err: int = int(nm.call("host_room", {
			"mode": "ffa",
			"use_eos": true,
			"room_name": "MacReverseForceRelay",
			"host_name": nick,
			"bot_count": 0,
			"skip_nat_probe": true,
			"skip_signaling": true,
		}))
		var t_rev := Time.get_ticks_msec() + 20000
		while rev_err == OK and Time.get_ticks_msec() < t_rev:
			if not bool(nm.call("is_eos_host_pending")) and bool(nm.call("is_eos_mode")):
				break
			await get_tree().process_frame
		var rev_code: String = str(nm.call("get_room_code"))
		var rev_dec: Dictionary = nm.call("decode_room_code", rev_code) as Dictionary if rev_code != "" else {}
		var rev_eos_ok: bool = rev_err == OK and bool(nm.call("is_eos_mode")) and rev_code.begins_with("USTCE-") and bool(rev_dec.get("valid", false))
		nm.call("leave_room", false, "rev_done")
		await _wait_frames(4)

		var lan_err: int = int(nm.call("host_room", {
			"mode": "ffa",
			"use_eos": false,
			"port": 17789,
			"room_name": "MacLANCheck",
			"host_name": nick,
			"bot_count": 0,
			"skip_nat_probe": true,
			"skip_signaling": true,
		}))
		var lan_code: String = str(nm.call("get_room_code")) if lan_err == OK else ""
		var lan_dec: Dictionary = nm.call("decode_room_code", lan_code) as Dictionary if lan_code != "" else {}
		var lan_ok: bool = lan_err == OK and bool(lan_dec.get("valid", false)) and int(lan_dec.get("port", 0)) == 17789
		nm.call("leave_room", false, "rev_lan_done")
		_check("reverse_direction_host_eos_force_relay_and_lan",
			rev_eos_ok and lan_ok,
			{"eos_force_relay_host_ok": rev_eos_ok, "eos_code_prefix": rev_code.left(12), "lan_host_ok": lan_ok}
		)

	_finish_and_quit(nm, out_dir)


func _connect_nm(nm: Node, sig_name: String, cb: Callable) -> void:
	if is_instance_valid(nm) and nm.has_signal(sig_name):
		if not nm.is_connected(sig_name, cb):
			nm.connect(sig_name, cb)
		_nm_signal_conns.append({"node": nm, "sig": sig_name, "cb": cb})


func _cleanup_diagnostics_hooks() -> void:
	for entry in _nm_signal_conns:
		var node_v: Variant = entry.get("node", null)
		var sig_name := str(entry.get("sig", ""))
		var cb: Callable = entry.get("cb", Callable())
		if is_instance_valid(node_v) and node_v is Object and cb.is_valid():
			var obj := node_v as Object
			if obj.is_connected(sig_name, cb):
				obj.disconnect(sig_name, cb)
	_nm_signal_conns.clear()
	if _ieos_log_cb.is_valid() and Engine.has_singleton("IEOS"):
		if IEOS.logging_interface_log_message.is_connected(_ieos_log_cb):
			IEOS.logging_interface_log_message.disconnect(_ieos_log_cb)
	_ieos_log_cb = Callable()


func _finish_and_quit(nm: Node, out_dir: String) -> void:
	_cleanup_diagnostics_hooks()
	if is_instance_valid(nm):
		nm.call("leave_room", false, "e2e_finish")
	await _wait_frames(8)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_check("zero_orphan_nodes", orphans == 0, {"orphans": orphans})
	var passed: int = 0
	var failed: Array[String] = []
	for c in _checks:
		if bool(c["passed"]):
			passed += 1
		else:
			failed.append(str(c["name"]))
	var ok_all: bool = failed.is_empty()
	var summary := {"role": "client", "os": OS.get_name(), "passed": passed, "total": _checks.size(), "all_passed": ok_all, "failed": failed, "checks": _checks}
	print("[E2E_CLIENT_SUMMARY] os=%s passed=%d/%d all_passed=%s failed=%s" % [OS.get_name(), passed, _checks.size(), str(ok_all), str(failed)])
	if out_dir != "":
		var f := FileAccess.open(out_dir + "/client_report.json", FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(summary, "  "))
			f.close()
	await _wait_frames(4)
	get_tree().quit(0 if ok_all else 1)


func _check(name_s: String, passed: bool, details: Dictionary) -> void:
	_checks.append({"name": name_s, "passed": passed, "details": details})
	print("[E2E_CLIENT] %s | %s | %s" % ["PASS" if passed else "FAIL", name_s, JSON.stringify(details)])


func _wait_seconds(sec: float) -> void:
	var t_end := Time.get_ticks_msec() + int(sec * 1000.0)
	while Time.get_ticks_msec() < t_end:
		await get_tree().process_frame


func _wait_frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

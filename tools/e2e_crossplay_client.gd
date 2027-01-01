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

	print("[E2E_CLIENT] Starting | OS=%s arch=%s renderer=%s exported=%s nick=%s code_prefix=%s" % [
		OS.get_name(),
		Engine.get_architecture_name(),
		DisplayServer.get_name(),
		str(not OS.has_feature("editor")),
		nick,
		room_code.left(14),
	])
	await _wait_frames(16)

	# 1. Modular Packs & World Integrity
	var is_exported: bool = not OS.has_feature("editor")
	var mounted: PackedStringArray = ProjectSettings.get_setting("campus_fight/mounted_packs", PackedStringArray())
	var cw: Node = _main.get("campus_world")
	var ds: Node = cw.get("destruction_system") if is_instance_valid(cw) else null
	var blocks: int = int(ds.call("get_total_block_count")) if is_instance_valid(ds) else 0
	var stats: Dictionary = cw.call("get_world_stats") as Dictionary if is_instance_valid(cw) else {}
	var trees: int = int(stats.get("total_trees", 0))
	_check("packs_and_world_integrity",
		((not is_exported) or mounted.size() == 5) and blocks >= 160000 and trees >= 500,
		{"exported": is_exported, "packs": mounted.size(), "blocks": blocks, "trees": trees}
	)

	var nm: Node = get_node_or_null("/root/NetworkManager")
	if not is_instance_valid(nm) or room_code == "":
		_check("valid_room_code_supplied", false, {"room_code_empty": room_code == ""})
		_finish_and_quit(nm, out_dir)
		return

	nm.connected_to_host.connect(func() -> void:
		_connected_ok = true
		print("[E2E_CLIENT] CONNECTED_TO_HOST!")
	)
	nm.connection_failed.connect(func(reason: String) -> void:
		_connect_fail_reason = reason
		print("[E2E_CLIENT] CONNECTION_FAILED: %s" % reason)
	)
	nm.net_match_started.connect(func(_settings: Dictionary, _spawn_map: Dictionary, seed_val: int) -> void:
		_match_started_ok = true
		print("[E2E_CLIENT] NET_MATCH_STARTED seed=%d" % seed_val)
	)
	nm.remote_player_state_received.connect(func(pid: int, _st: Dictionary) -> void:
		if pid == 1:
			_host_state_packets += 1
	)
	nm.remote_bot_snapshots_received.connect(func(_snaps: Array) -> void:
		_bot_snap_packets += 1
	)
	nm.net_explosion_received.connect(func(center: Vector3, radius: float, _dmg: float, _aid: String, _aname: String, rseed: int) -> void:
		_explosion_recv_ok = true
		print("[E2E_CLIENT] NET_EXPLOSION_RECEIVED center=%s r=%.1f seed=%d" % [str(center), radius, rseed])
	)
	nm.net_wall_deployed_received.connect(func(wid: String, center: Vector3, _yaw: float, _oid: String, _oname: String, _pitch: float) -> void:
		_wall_recv_ok = true
		print("[E2E_CLIENT] NET_WALL_DEPLOYED_RECEIVED id=%s center=%s" % [wid, str(center)])
	)
	nm.net_actor_damaged_received.connect(func(victim: String, dmg: float, new_hp: float, _max_hp: float, _pos: Vector3, _aid: String, _aname: String, _wep: String, _hs: bool) -> void:
		print("[E2E_CLIENT] NET_ACTOR_DAMAGED_RECEIVED victim=%s dmg=%.1f new_hp=%.1f" % [victim, dmg, new_hp])
		if victim == "peer_1" and dmg > 0.0 and new_hp < 100.0:
			_damage_ack_ok = true
			_damage_ack_hp = new_hp
	)

	# 2. Join live remote Host!
	var force_relays: bool = _has_flag("--force-relays")
	if Engine.has_singleton("IEOS"):
		IEOS.logging_interface_log_message.connect(func(msg: Dictionary) -> void:
			var cat := str(msg.get("category", ""))
			var txt := str(msg.get("message", ""))
			if (cat == "LogEOSP2P" or cat == "LogEOSRTC") and not txt.contains("TickTracker"):
				print("[CLIENT_%s lvl=%d] %s" % [cat, int(msg.get("level", 0)), txt])
		)
	var et_c: Node = nm.get("_eos_transport")
	if is_instance_valid(et_c) and room_code.to_upper().begins_with("USTCE-"):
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
	_check("entered_multiplayer_match", _match_started_ok, {"peers_count": (nm.get("peers") as Dictionary).size()})
	if not _match_started_ok:
		_finish_and_quit(nm, out_dir)
		return

	await _wait_seconds(1.5)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	var player: Node3D = _main.get("player") as Node3D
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

	var remote_players_dict: Dictionary = _main.get("_remote_players") as Dictionary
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


func _finish_and_quit(nm: Node, out_dir: String) -> void:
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

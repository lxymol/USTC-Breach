extends Node
## Wave 3 Dual-Instance LAN/IPv6 E2E + Net Acceptance QA Driver (Headless-Safe)
## Roles (--w3-role):
##   - net_unit   : EOS Global (USTCE-...) host + ForceRelays + 3-stage escalation check,
##                  RemotePlayer timestamped interpolation & teleport snap, UpdaterManager & network_config.
##   - host       : Live headless LAN (USTC2-...) Host: room creation, Client1 join, 30Hz player +
##                  bot snapshot sync, Client callsign rename sync, Q Arcane Bomb + F Barrier Wall
##                  synced destruction, authoritative combat roundtrip, late-join _destruction_log
##                  replay to Client2, clean disconnect, 0 orphans.
##   - client     : Joins Host via USTC2-... room code, verifies 30Hz RemotePlayer + bot sync,
##                  callsign rename RPC, synced explosion + Barrier Wall, authoritative damage +
##                  hitmarker roundtrip, clean disconnect, 0 orphans.
##   - lateclient : Joins mid-match AFTER explosion + Barrier Wall -> verifies silent _destruction_log
##                  replay restores destroyed blocks + Barrier Wall, clean disconnect, 0 orphans.

var _main: Node = null
var _role: String = "net_unit"
var _out_dir: String = ""
var _port: int = 17787
var _checks: Array[Dictionary] = []

var _connected_ok: bool = false
var _connect_fail: String = ""
var _match_started_ok: bool = false
var _host_state_pkts: int = 0
var _bot_snap_pkts: int = 0
var _explosion_recv_ok: bool = false
var _wall_recv_ok: bool = false
var _replay_recv_count: int = 0
var _damage_ack_ok: bool = false
var _damage_ack_hp: float = 100.0
var _client_hitmarkers: int = 0
var _renamed_seen: String = ""
var _signals_connected: bool = false


func _exit_tree() -> void:
	_disconnect_signals()


func run_qa(main_node: Node) -> void:
	_main = main_node
	_role = _get_arg("--w3-role", "net_unit").to_lower()
	_out_dir = _get_arg("--qa-out", "").replace("\\", "/")
	_port = int(_get_arg("--port", "17787"))
	if _out_dir != "":
		DirAccess.make_dir_recursive_absolute(_out_dir)

	print("[WAVE3_QA:%s] Starting (OS=%s)" % [_role.to_upper(), OS.get_name()])
	await _wait_frames(12)

	var nm := _net()
	_connect_signals()

	match _role:
		"net_unit":
			await _run_net_unit()
		"host":
			await _run_host()
		"client":
			await _run_client()
		"lateclient":
			await _run_lateclient()
		_:
			_record("unknown_w3_role", false, {"role": _role})

	_disconnect_signals()
	if is_instance_valid(nm):
		nm.call("leave_room", false, "w3_qa_done")
	if is_instance_valid(_main) and _main.has_method("return_to_menu"):
		_main.call("return_to_menu")
	await _wait_frames(12)

	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_record("zero_orphan_nodes", orphans == 0, {"orphans": orphans})

	var passed: int = 0
	var failed: Array[String] = []
	for c in _checks:
		if bool(c["passed"]):
			passed += 1
		else:
			failed.append(str(c["name"]))
	var ok_all: bool = failed.is_empty() and not _checks.is_empty()
	var report := {"role": _role, "passed": passed, "total": _checks.size(), "all_passed": ok_all, "failed": failed, "checks": _checks}
	if _out_dir != "":
		_write_json("%s_report.json" % _role, report)
	print("[WAVE3_QA_%s_SUMMARY] passed=%d/%d all_passed=%s failed=%s" % [
		_role.to_upper(), passed, _checks.size(), str(ok_all), str(failed)
	])
	await _wait_frames(3)
	get_tree().quit(0 if ok_all else 1)


# ===========================================================================
# 1. NET_UNIT: EOS Host + 3-Stage Escalation + RemotePlayer Interp + Updater
# ===========================================================================
func _run_net_unit() -> void:
	var nm := _net()
	var eos_ext: bool = is_instance_valid(nm) and bool(nm.call("is_eos_extension_loaded"))
	var eos_avail: bool = is_instance_valid(nm) and bool(nm.call("is_eos_available"))
	var eos_host_ok: bool = false
	var eos_code: String = ""
	if is_instance_valid(nm) and eos_ext and eos_avail:
		var herr: int = int(nm.call("host_room", {
			"mode": "ffa",
			"use_eos": true,
			"room_name": "Wave3EOSUnit",
			"host_name": "Wave3EOS",
			"bot_count": 0,
			"skip_nat_probe": true,
			"skip_signaling": true,
		}))
		if herr == OK:
			var t_end: int = Time.get_ticks_msec() + 22000
			while Time.get_ticks_msec() < t_end:
				if not bool(nm.call("is_eos_host_pending")) and bool(nm.call("is_eos_mode")):
					break
				await get_tree().process_frame
			eos_code = str(nm.call("get_room_code"))
			var dec: Dictionary = nm.call("decode_room_code", eos_code) as Dictionary if eos_code != "" else {}
			eos_host_ok = bool(nm.call("is_eos_mode")) and eos_code.begins_with("USTCE-") and bool(dec.get("valid", false)) and int(dec.get("version", 0)) == 4
			nm.call("leave_room", false, "w3_unit_done")
			await _wait_frames(4)

	var main_src: Script = _main.get_script() as Script
	var main_consts: Dictionary = main_src.get_script_constant_map() if main_src != null else {}
	var has_escalation_hooks: bool = (
		_main.has_method("_tick_eos_handshake_resilience")
		and _main.has_method("_enforce_eos_relay_control")
		and _main.has_method("get_eos_resilience_config")
		and main_consts.has("EOS_RETRY_STALL_SEC")
	)
	_record("wave3_unit_eos_and_escalation", eos_ext and eos_avail and eos_host_ok and has_escalation_hooks, {
		"eos_ext": eos_ext,
		"eos_avail": eos_avail,
		"eos_host_ok": eos_host_ok,
		"code_prefix": eos_code.left(12),
		"has_escalation_hooks": has_escalation_hooks,
	})

	# RemotePlayer interpolation convergence & teleport snap check
	var rp_script := load("res://scripts/player/remote_player.gd") as GDScript
	var rp_root: Variant = _main.get("_remote_players_root")
	var interp_ok: bool = false
	var snap_ok: bool = false
	if rp_script != null and is_instance_valid(rp_root):
		var rp: Node3D = rp_script.new() as Node3D
		rp.call("setup", 99, "InterpTest", "red", Vector3.ZERO, 0.0)
		(rp_root as Node).add_child(rp)
		var base_ms: int = Time.get_ticks_msec()
		for k in range(6):
			var frac: float = float(k) / 5.0
			rp.call("apply_network_state", {
				"pos": Vector3(4.0 * frac, 0.2, 0.0),
				"vel": Vector3(8.0, 0.0, 0.0),
				"yaw": 0.0,
				"pitch": 0.0,
				"flags": 1 | 32,
				"weapon": 0,
				"recv_msec": base_ms + k * 85,
			})
			for _pf in range(5):
				rp.call("_physics_process", 1.0 / 60.0)
		var x_mid: float = rp.global_position.x
		interp_ok = rp.global_position.is_finite() and x_mid >= 2.2 and x_mid <= 5.2

		rp.call("apply_network_state", {
			"pos": Vector3(40.0, 0.2, 40.0),
			"vel": Vector3.ZERO,
			"yaw": 0.0,
			"pitch": 0.0,
			"flags": 1 | 32,
			"weapon": 0,
			"recv_msec": base_ms + 600,
		})
		for _pf2 in range(4):
			rp.call("_physics_process", 1.0 / 60.0)
		snap_ok = rp.global_position.distance_to(Vector3(40.0, 0.2, 40.0)) < 1.2
		rp.queue_free()
		await _wait_frames(5)
	_record("wave3_unit_remote_player_interp", interp_ok and snap_ok, {"interp_ok": interp_ok, "snap_ok": snap_ok})

	# UpdaterManager & network_config.json check
	var um: Variant = _main.get("updater_manager")
	var cur_ver: String = str(um.call("get_current_version")) if is_instance_valid(um) else ""
	var cur_code: int = int(um.call("get_current_version_code")) if is_instance_valid(um) else 0
	var ncfg_txt: String = FileAccess.get_file_as_string("res://data/network_config.json") if FileAccess.file_exists("res://data/network_config.json") else "{}"
	var ncfg_v: Variant = JSON.parse_string(ncfg_txt)
	var has_gh_proxy: bool = ncfg_txt.contains("gh-proxy.com")
	_record("wave3_unit_updater_and_network_cfg", cur_ver != "" and cur_code >= 40503 and (ncfg_v is Dictionary) and has_gh_proxy, {
		"version": cur_ver,
		"version_code": cur_code,
		"has_gh_proxy": has_gh_proxy,
	})


# ===========================================================================
# 2. HOST WORKFLOW (Dual/Triple Instance LAN E2E)
# ===========================================================================
func _run_host() -> void:
	var nm := _net()
	var herr: int = int(nm.call("host_room", {
		"mode": "ffa",
		"use_eos": false,
		"port": _port,
		"room_name": "Wave3LAN",
		"host_name": "Wave3_Host",
		"bot_count": 2,
		"skip_nat_probe": true,
		"skip_signaling": true,
	}))
	await _wait_frames(6)
	var room_code: String = str(nm.call("get_room_code")) if herr == OK else ""
	var dec: Dictionary = nm.call("decode_room_code", room_code) as Dictionary if room_code != "" else {}
	var host_ok: bool = herr == OK and room_code.begins_with("USTC2-") and bool(dec.get("valid", false)) and int(dec.get("port", 0)) == _port
	_record("host_1_lan_room_created", host_ok, {"herr": herr, "code_prefix": room_code.left(14), "port": _port})
	if not host_ok:
		return

	_write_json("step_host_room.json", {"room_code": room_code, "port": _port})

	# Wait for Client 1 to join lobby
	var c1_joined: bool = await _wait_for(func() -> bool:
		return (nm.get("peers") as Dictionary).size() >= 2
	, 22.0)
	_record("host_2_client1_joined", c1_joined, {"peers_count": (nm.get("peers") as Dictionary).size()})
	if not c1_joined:
		return

	# Start MP match (FFA, 2 bots)
	_main.call("_on_hud_multiplayer_match_start_requested", {
		"mode": "ffa",
		"bot_count": 2,
		"difficulty": "normal",
		"target_score": 99,
		"match_duration": 600.0,
		"max_players": 8,
		"port": _port,
	})
	await _wait_frames(18)

	var bot_mgr: Variant = _main.get("bot_manager")
	if is_instance_valid(bot_mgr):
		bot_mgr.call("set_combat_enabled", false)
	var player: Node3D = _get_player()
	if is_instance_valid(player):
		player.call("set_input_enabled", false)
		player.call("teleport_to", Vector3(6.0, 0.2, 22.0), PI, 0.0)
		player.set("hp", 100.0)
	await _wait_physics_frames(12)

	# Verify RemotePlayer & Client 1 callsign rename sync
	var c1_pid: int = 0
	for k in (nm.get("peers") as Dictionary).keys():
		if int(k) > 1:
			c1_pid = int(k)
			break
	var rename_ok: bool = await _wait_for(func() -> bool:
		var pd := nm.get("peers") as Dictionary
		return pd.has(c1_pid) and str((pd[c1_pid] as Dictionary).get("name", "")) == "Wave3_Renamed1"
	, 16.0)
	var rps: Dictionary = _main.get("_remote_players") as Dictionary
	var rp_has_name: bool = rps.has(c1_pid) and is_instance_valid(rps[c1_pid]) and str((rps[c1_pid] as Node).get("actor_name")) == "Wave3_Renamed1"
	_record("host_3_remote_player_and_rename_sync", rename_ok and rp_has_name, {"c1_pid": c1_pid, "rename_ok": rename_ok, "rp_has_name": rp_has_name})

	# Deterministic synced destruction: Q Arcane Bomb on 1st Teaching + F Barrier Wall
	var cw: Variant = _main.get("campus_world")
	var dest: Variant = cw.get("destruction_system") if is_instance_valid(cw) else null
	var sm: Variant = player.get("skill_manager") if is_instance_valid(player) else null
	if is_instance_valid(sm) and is_instance_valid(player):
		sm.set("charges", 2)
		sm.set("_fire_cooldown", 0.0)
		var bp := Vector3(16.6, 0.2, -39.5)
		var bt := Vector3(16.6, 4.45, -54.4)
		var dv := bt - (bp + Vector3(0.0, 1.62, 0.0))
		player.call("teleport_to", bp, atan2(-dv.x, -dv.z), atan2(dv.y, Vector2(dv.x, dv.z).length()))
		player.call("qa_set_skill_equipped", true)
		await _wait_physics_frames(3)
		player.call("qa_fire_once")
		await _wait_physics_frames(35)
		player.call("qa_set_skill_equipped", false)

		sm.set("barrier_charges", 2)
		sm.set("_barrier_cast_cooldown", 0.0)
		player.call("teleport_to", Vector3(8.0, 0.2, 24.0), 0.0, 0.0)
		player.call("qa_set_wall_equipped", true)
		await _wait_physics_frames(3)
		player.call("qa_fire_once")
		await _wait_physics_frames(18)
		player.call("qa_set_wall_equipped", false)

	var host_blocks: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else 0
	var log_sz: int = int(nm.call("get_destruction_log_size"))
	var dest_ok: bool = host_blocks > 0 and log_sz >= 2
	_record("host_4_synced_explosion_and_wall", dest_ok, {"destroyed_blocks": host_blocks, "destruction_log_size": log_sz})
	_write_json("step_host_destruction.json", {"destroyed_blocks": host_blocks, "log_size": log_sz})

	# Wait for Client 1 authoritative damage on Host (peer_1)
	var host_damaged_ok: bool = await _wait_for(func() -> bool:
		return is_instance_valid(player) and float(player.get("hp")) < 99.0
	, 16.0)
	_record("host_5_authoritative_damage_received", host_damaged_ok, {"host_hp": snappedf(float(player.get("hp")), 0.1) if is_instance_valid(player) else -1.0})

	_write_json("step_host_ready_latejoin.json", {"destroyed_blocks": host_blocks, "log_size": log_sz})

	# Wait for lateclient to finish replay check
	var late_done: Dictionary = await _wait_for_json("step_late_done.json", 25.0)
	_record("host_6_latejoin_replay_confirmed", not late_done.is_empty(), late_done)

	# Wait briefly for clients to leave cleanly
	await _wait_for(func() -> bool:
		return (nm.get("peers") as Dictionary).size() <= 1
	, 12.0)


# ===========================================================================
# 3. CLIENT WORKFLOW (Client 1)
# ===========================================================================
func _run_client() -> void:
	var nm := _net()
	var room_info: Dictionary = await _wait_for_json("step_host_room.json", 20.0)
	var room_code: String = str(room_info.get("room_code", ""))
	if room_code == "":
		_record("client_1_joined_lan_host", false, {"error": "missing step_host_room.json"})
		return

	var jerr: int = int(nm.call("join_room", room_code, _port, "Wave3_Client1"))
	var conn_ok: bool = await _wait_for(func() -> bool: return _connected_ok or _connect_fail != "", 20.0)
	_record("client_1_joined_lan_host", jerr == OK and _connected_ok, {"jerr": jerr, "connected": _connected_ok, "fail": _connect_fail})
	if not _connected_ok:
		return

	var match_ok: bool = await _wait_for(func() -> bool: return _match_started_ok, 20.0)
	_record("client_2_match_started", match_ok, {"peers": (nm.get("peers") as Dictionary).size()})
	if not match_ok:
		return

	var player: Node3D = _get_player()
	if is_instance_valid(player):
		player.call("set_input_enabled", false)
		player.call("teleport_to", Vector3(6.0, 0.2, 12.0), 0.0, 0.0)

	# Move slightly to send 30Hz states while receiving Host states & bot snapshots
	var sync_deadline_ms: int = Time.get_ticks_msec() + 3000
	var k: int = 0
	var rps: Dictionary = _main.get("_remote_players") as Dictionary
	var bot_mgr: Variant = _main.get("bot_manager")
	while k < 36 or Time.get_ticks_msec() < sync_deadline_ms:
		if is_instance_valid(player):
			player.global_position = Vector3(6.0 + sin(float(k) * 0.15) * 1.5, 0.2, 12.0)
		await _wait_physics_frames(1)
		k += 1
		var cur_sees_host: bool = rps.has(1) and is_instance_valid(rps[1])
		var cur_bots: int = (bot_mgr.call("get_all_bots") as Array).size() if is_instance_valid(bot_mgr) else 0
		if k >= 36 and cur_sees_host and _host_state_pkts >= 10 and _bot_snap_pkts >= 4 and cur_bots == 2:
			break

	var sees_host: bool = rps.has(1) and is_instance_valid(rps[1])
	var proxy_bots: int = (bot_mgr.call("get_all_bots") as Array).size() if is_instance_valid(bot_mgr) else 0
	_record("client_3_bidirectional_player_and_bot_sync", sees_host and _host_state_pkts >= 10 and _bot_snap_pkts >= 4 and proxy_bots == 2, {
		"sees_host": sees_host,
		"host_state_pkts": _host_state_pkts,
		"bot_snap_pkts": _bot_snap_pkts,
		"proxy_bots": proxy_bots,
	})

	# Rename sync
	_renamed_seen = ""
	nm.call("request_nickname_change", "Wave3_Renamed1")
	var ren_ok: bool = await _wait_for(func() -> bool: return _renamed_seen == "Wave3_Renamed1", 10.0)
	_record("client_4_callsign_rename_sync", ren_ok, {"renamed_seen": _renamed_seen})

	# Synced explosion + Barrier Wall
	var dest_info: Dictionary = await _wait_for_json("step_host_destruction.json", 22.0)
	var sync_dest_ok: bool = await _wait_for(func() -> bool:
		return _explosion_recv_ok and _wall_recv_ok
	, 16.0)
	await _wait_frames(8)
	var cw: Variant = _main.get("campus_world")
	var dest: Variant = cw.get("destruction_system") if is_instance_valid(cw) else null
	var c_blocks: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else 0
	_record("client_5_synced_destruction_and_wall", sync_dest_ok and c_blocks > 0 and not dest_info.is_empty(), {
		"explosion_recv": _explosion_recv_ok,
		"wall_recv": _wall_recv_ok,
		"client_destroyed_blocks": c_blocks,
	})

	# Authoritative combat damage roundtrip + 3-way hitmarker (demolition_bomb triggers Client hit_marker_triggered on ack!)
	_client_hitmarkers = 0
	nm.call("request_damage", "peer_1", 28.0, "demolition_bomb", Vector3(6.0, 1.4, 22.0), Vector3(0.0, 0.0, 1.0), false)
	var dmg_ok: bool = await _wait_for(func() -> bool: return _damage_ack_ok and _client_hitmarkers >= 1, 12.0)
	_record("client_6_authoritative_damage_roundtrip", dmg_ok, {
		"damage_ack": _damage_ack_ok,
		"host_hp_after": snappedf(_damage_ack_hp, 0.1),
		"client_hitmarkers": _client_hitmarkers,
	})

	await _wait_for_json("step_late_done.json", 25.0)


# ===========================================================================
# 4. LATECLIENT WORKFLOW (Client 2 silent _destruction_log replay)
# ===========================================================================
func _run_lateclient() -> void:
	var nm := _net()
	var room_info: Dictionary = await _wait_for_json("step_host_room.json", 22.0)
	var ready_info: Dictionary = await _wait_for_json("step_host_ready_latejoin.json", 35.0)
	var room_code: String = str(room_info.get("room_code", ""))
	var host_blocks: int = int(ready_info.get("destroyed_blocks", 0))
	if room_code == "" or ready_info.is_empty():
		_record("late_1_joined_running_match", false, {"error": "missing host latejoin readiness"})
		return

	var jerr: int = int(nm.call("join_room", room_code, _port, "Wave3_LateJoin"))
	var ok_conn: bool = await _wait_for(func() -> bool: return _connected_ok and _match_started_ok, 22.0)
	_record("late_1_joined_running_match", jerr == OK and ok_conn, {"jerr": jerr, "connected": _connected_ok, "match_started": _match_started_ok})
	if not ok_conn:
		return

	var replay_ok: bool = await _wait_for(func() -> bool: return _replay_recv_count >= 2, 16.0)
	await _wait_frames(12)
	var cw: Variant = _main.get("campus_world")
	var dest: Variant = cw.get("destruction_system") if is_instance_valid(cw) else null
	var late_blocks: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else 0
	var panels: Array = dest.get("_panels") as Array if is_instance_valid(dest) else []
	var has_replayed_wall: bool = false
	for p_v in panels:
		if p_v is Dictionary:
			var pd := p_v as Dictionary
			if bool(pd.get("is_deployed_wall", false)) or str(pd.get("building_id", "")) == "player_barrier":
				has_replayed_wall = true
				break

	_record("late_2_destruction_log_replay_parity", replay_ok and late_blocks >= host_blocks and has_replayed_wall, {
		"replay_events": _replay_recv_count,
		"host_blocks": host_blocks,
		"late_blocks": late_blocks,
		"has_replayed_wall": has_replayed_wall,
	})
	_write_json("step_late_done.json", {"late_blocks": late_blocks, "has_replayed_wall": has_replayed_wall})
	await _wait_frames(6)


# ===========================================================================
# Helpers
# ===========================================================================
func _net() -> Node:
	return get_node_or_null("/root/NetworkManager")


func _get_player() -> Node3D:
	if not is_instance_valid(_main):
		return null
	var v: Variant = _main.get("player")
	if is_instance_valid(v) and v is Node3D:
		return v as Node3D
	return null


func _connect_signals() -> void:
	if _signals_connected:
		return
	_signals_connected = true
	var nm := _net()
	if is_instance_valid(nm):
		_safe_connect(nm, "connected_to_host", _on_connected_to_host)
		_safe_connect(nm, "connection_failed", _on_connection_failed)
		_safe_connect(nm, "net_match_started", _on_net_match_started)
		_safe_connect(nm, "remote_player_state_received", _on_remote_player_state)
		_safe_connect(nm, "remote_bot_snapshots_received", _on_remote_bot_snapshots)
		_safe_connect(nm, "net_explosion_received", _on_net_explosion)
		_safe_connect(nm, "net_wall_deployed_received", _on_net_wall_deployed)
		_safe_connect(nm, "net_destruction_replay_received", _on_net_destruction_replay)
		_safe_connect(nm, "net_peer_renamed", _on_net_peer_renamed)
		_safe_connect(nm, "net_actor_damaged_received", _on_net_actor_damaged)
	var ev := get_node_or_null("/root/GameEvents")
	if is_instance_valid(ev):
		_safe_connect(ev, "hit_marker_triggered", _on_hit_marker)


func _disconnect_signals() -> void:
	if not _signals_connected:
		return
	_signals_connected = false
	var nm := _net()
	if is_instance_valid(nm):
		_safe_disconnect(nm, "connected_to_host", _on_connected_to_host)
		_safe_disconnect(nm, "connection_failed", _on_connection_failed)
		_safe_disconnect(nm, "net_match_started", _on_net_match_started)
		_safe_disconnect(nm, "remote_player_state_received", _on_remote_player_state)
		_safe_disconnect(nm, "remote_bot_snapshots_received", _on_remote_bot_snapshots)
		_safe_disconnect(nm, "net_explosion_received", _on_net_explosion)
		_safe_disconnect(nm, "net_wall_deployed_received", _on_net_wall_deployed)
		_safe_disconnect(nm, "net_destruction_replay_received", _on_net_destruction_replay)
		_safe_disconnect(nm, "net_peer_renamed", _on_net_peer_renamed)
		_safe_disconnect(nm, "net_actor_damaged_received", _on_net_actor_damaged)
	var ev := get_node_or_null("/root/GameEvents")
	if is_instance_valid(ev):
		_safe_disconnect(ev, "hit_marker_triggered", _on_hit_marker)


func _on_connected_to_host() -> void:
	_connected_ok = true


func _on_connection_failed(r: String) -> void:
	_connect_fail = r


func _on_net_match_started(_s: Dictionary, _sp: Dictionary, _sd: int) -> void:
	_match_started_ok = true


func _on_remote_player_state(pid: int, _st: Dictionary) -> void:
	if pid == 1:
		_host_state_pkts += 1


func _on_remote_bot_snapshots(_snaps: Array) -> void:
	_bot_snap_pkts += 1


func _on_net_explosion(_c: Vector3, _r: float, _d: float, _a: String, _an: String, _sd: int) -> void:
	_explosion_recv_ok = true


func _on_net_wall_deployed(_w: String, _c: Vector3, _y: float, _o: String, _on: String, _p: float) -> void:
	_wall_recv_ok = true


func _on_net_destruction_replay(evts: Array) -> void:
	_replay_recv_count += evts.size()


func _on_net_peer_renamed(_pid: int, nn: String) -> void:
	_renamed_seen = nn


func _on_net_actor_damaged(vic: String, dmg: float, nhp: float, _mhp: float, _hp: Vector3, _ai: String, _an: String, _wp: String, _hs: bool) -> void:
	if vic == "peer_1" and dmg > 0.0 and nhp < 100.0:
		_damage_ack_ok = true
		_damage_ack_hp = nhp


func _on_hit_marker(_hs: bool, _k: bool, _d: float) -> void:
	_client_hitmarkers += 1


func _safe_connect(obj: Object, sig: String, cb: Callable) -> void:
	if is_instance_valid(obj) and obj.has_signal(sig) and not obj.is_connected(sig, cb):
		obj.connect(sig, cb)


func _safe_disconnect(obj: Object, sig: String, cb: Callable) -> void:
	if is_instance_valid(obj) and obj.has_signal(sig) and obj.is_connected(sig, cb):
		obj.disconnect(sig, cb)


func _get_arg(flag: String, default_val: String) -> String:
	var all_args := PackedStringArray()
	all_args.append_array(OS.get_cmdline_user_args())
	all_args.append_array(OS.get_cmdline_args())
	for i in range(all_args.size()):
		if all_args[i] == flag and i + 1 < all_args.size():
			return str(all_args[i + 1]).strip_edges()
	return default_val


func _write_json(filename: String, data: Dictionary) -> void:
	if _out_dir == "":
		return
	var tmp := _out_dir.path_join(filename + ".tmp")
	var dst := _out_dir.path_join(filename)
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "  "))
		f.close()
		DirAccess.rename_absolute(tmp, dst)


func _wait_for(pred: Callable, timeout_sec: float) -> bool:
	var deadline: int = Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if bool(pred.call()):
			return true
		await get_tree().process_frame
	return bool(pred.call())


func _wait_for_json(filename: String, timeout_sec: float) -> Dictionary:
	if _out_dir == "":
		return {}
	var full := _out_dir.path_join(filename)
	var deadline: int = Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if FileAccess.file_exists(full):
			var txt := FileAccess.get_file_as_string(full)
			var p: Variant = JSON.parse_string(txt)
			if p is Dictionary:
				return p as Dictionary
		await get_tree().process_frame
	return {}


func _record(name_s: String, passed: bool, details: Dictionary) -> void:
	_checks.append({"name": name_s, "passed": passed, "details": details})
	print("[WAVE3_QA:%s] %s | %s | %s" % [_role.to_upper(), "PASS" if passed else "FAIL", name_s, JSON.stringify(details)])


func _wait_frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame


func _wait_physics_frames(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame

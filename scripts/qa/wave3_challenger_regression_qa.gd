extends Node
## Wave 3 Gate 2 Challenger Regression Suite
## Captures:
##  1. Delta preload runtime injection (`main.gd._apply_wave3_runtime_net_patches()`) & signal
##     preservation across `EosTransport`, `ZeroCostSignaling`, `NatTraversal`, plus repeated
##     `LobbyPanel` -> `is_eos_available()` cycles.
##  2. EOS 3-stage resilience (`ForceRelays` 8.0s+0.7s -> `ForceRelays` 8.0s+0.7s -> `AllowRelays`
##     28.0s), staggered multi-client `12.0s` hysteresis window, and `user://network_diag.log` transitions.
##  3. `RemotePlayer.apply_network_state()` edge cases:
##     - Out-of-order `recv_msec` (both small delta and `dist_sq > 64.0` jump) MUST be dropped
##       before mutating `_target_pos`, `_snapshot_buffer`, or triggering `is_snap` (Bug W3-1).
##     - Non-finite (`NAN` / `INF`) `pos`/`vel`/`yaw`/`pitch` MUST be rejected before mutating
##       transform or poisoning subsequent snaps/respawns (Bug W3-2).
##     - Duplicated timestamps, `200ms+` gap extrapolation capped at `140ms`, valid `dist_sq > 64.0`
##       teleport snap, and death/respawn zero-ghost-hitbox checks.
##  4. `UpdaterManager.evaluate_manifest()` edge cases & `ZeroCostSignaling` 3-cycle cleanup.

const RemotePlayerScript := preload("res://scripts/player/remote_player.gd")
const UpdaterManagerScript := preload("res://scripts/core/updater_manager.gd")
const ZeroCostSignalingScript := preload("res://scripts/net/zero_cost_signaling.gd")
const LobbyPanelScript := preload("res://scripts/ui/lobby_panel.gd")
const GameConfigScript := preload("res://scripts/core/game_config.gd")

var _main: Node = null
var _failures: Array[String] = []


func _fail(tag: String, msg: String) -> void:
	var line := "[FAIL][%s] %s" % [tag, msg]
	_failures.append(line)
	print(line)


func _pass(tag: String, msg: String) -> void:
	print("[PASS][%s] %s" % [tag, msg])


func run_qa(main_node: Node) -> void:
	_main = main_node
	print("=== WAVE 3 CHALLENGER REGRESSION QA START ===")
	await _wait_frames(8)

	await _test_delta_preload_and_signals()
	await _test_eos_3stage_and_hysteresis()
	await _test_remote_player_edge_cases()
	await _test_updater_and_signaling_cleanup()

	await _wait_frames(6)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	print("[WAVE3_CHALLENGER_QA] failures=%d orphans=%d" % [_failures.size(), orphans])
	for f in _failures:
		print("  ", f)
	await _wait_frames(2)
	get_tree().quit(0 if (_failures.is_empty() and orphans == 0) else 1)


func _test_delta_preload_and_signals() -> void:
	var nm: Node = get_node_or_null("/root/NetworkManager")
	if not is_instance_valid(nm):
		_fail("W3_P1", "Missing NetworkManager")
		return

	var et: Node = nm.get("_eos_transport") as Node
	var sig: Node = nm.get("_signaling") as Node
	var nat: Node = nm.get("_nat_traversal") as Node
	if not is_instance_valid(et) or not is_instance_valid(sig) or not is_instance_valid(nat):
		_fail("W3_P1", "Missing NetworkManager child subsystems")
		return

	var orig_et_script: Script = et.get_script() as Script
	var orig_sig_script: Script = sig.get_script() as Script
	var orig_nat_script: Script = nat.get_script() as Script

	var ver_dict: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://version.json")) if FileAccess.file_exists("res://version.json") else {}
	var expected_ver: String = str((ver_dict as Dictionary).get("version", "")).strip_edges() if ver_dict is Dictionary else ""
	var ncfg_dict: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/network_config.json")) if FileAccess.file_exists("res://data/network_config.json") else {}
	var ncfg: Dictionary = (ncfg_dict as Dictionary) if ncfg_dict is Dictionary else {}

	# Simulate legacy pre-Wave3 runtime state on EosTransport without swapping scripts (set_script crashes Release typed refs!)
	_main.call("_unbind_eos_force_relay_guard")
	if et.get("_product_version_override") != null:
		et.set("_product_version_override", "")
	var pre_creds: Variant = et.get("_cached_creds")
	if pre_creds is Dictionary:
		(pre_creds as Dictionary)["product_version"] = "4.4.2"

	# Apply Wave 3 runtime net config injection twice -> must preserve signals, zero double-fire, zero set_script()
	_main.call("_apply_wave3_runtime_net_patches")
	_main.call("_bind_eos_force_relay_guard")
	_main.call("_apply_wave3_runtime_net_patches")
	_main.call("_bind_eos_force_relay_guard")

	var main_sc: Script = _main.get_script() as Script
	var main_src: String = main_sc.source_code if main_sc != null else ""
	if main_src.is_empty() and FileAccess.file_exists("res://scripts/main.gd"):
		main_src = FileAccess.get_file_as_string("res://scripts/main.gd")
	var src_ok: bool = true
	if not main_src.is_empty():
		src_ok = (not main_src.contains("set_script(")) and (not main_src.contains("CACHE_MODE_IGNORE"))
	var no_unsafe_set_script: bool = (
		src_ok
		and (et.get_script() as Script) == orig_et_script
		and (sig.get_script() as Script) == orig_sig_script
		and (nat.get_script() as Script) == orig_nat_script
	)

	var ok_conns: bool = (
		nat.is_connected("upnp_mapping_completed", Callable(nm, "_on_upnp_mapping_completed"))
		and nat.is_connected("stun_probe_completed", Callable(nm, "_on_client_stun_probe_completed"))
		and sig.is_connected("punch_signal_received", Callable(nm, "_on_signaling_punch_received"))
		and et.is_connected("eos_logged_in", Callable(_main, "_on_eos_logged_in_enforce_relay"))
		and et.is_connected("eos_status_changed", Callable(_main, "_on_eos_status_enforce_relay"))
	)

	var fire_count := [0]
	var spy_cb := func(_puid: String) -> void: fire_count[0] = int(fire_count[0]) + 1
	et.connect("eos_logged_in", spy_cb)
	et.emit_signal("eos_logged_in", "0002test")
	et.disconnect("eos_logged_in", spy_cb)

	var login_conns: int = et.get_signal_connection_list("eos_logged_in").size()
	var status_conns: int = et.get_signal_connection_list("eos_status_changed").size()
	var sig_conns: int = sig.get_signal_connection_list("punch_signal_received").size()
	var upnp_conns: int = nat.get_signal_connection_list("upnp_mapping_completed").size()
	var stun_conns: int = nat.get_signal_connection_list("stun_probe_completed").size()
	var counts_ok: bool = (login_conns == 1 and status_conns == 1 and sig_conns == 1 and upnp_conns == 1 and stun_conns == 1 and int(fire_count[0]) == 1)

	var post_creds: Variant = et.get("_cached_creds")
	var injected_ver: String = str((post_creds as Dictionary).get("product_version", "")) if post_creds is Dictionary else ""
	var res_cfg: Dictionary = _main.call("get_eos_resilience_config") as Dictionary
	var cfg_ok: bool = (
		expected_ver != ""
		and injected_ver == expected_ver
		and str(res_cfg.get("product_version", "")) == expected_ver
		and absf(float(res_cfg.get("stage1_sec", 0.0)) - float(ncfg.get("eos_stage1_sec", 8.0))) < 0.01
		and absf(float(res_cfg.get("stage2_sec", 0.0)) - float(ncfg.get("eos_stage2_sec", 8.0))) < 0.01
		and absf(float(res_cfg.get("stage3_sec", 0.0)) - float(ncfg.get("eos_stage3_sec", 28.0))) < 0.01
		and absf(float(res_cfg.get("host_allow_hold_sec", 0.0)) - float(ncfg.get("eos_host_allow_hold_sec", 12.0))) < 0.01
	)

	if not (no_unsafe_set_script and ok_conns and counts_ok and cfg_ok):
		_fail("W3_P1_SIGNALS", "Delta runtime net patch check failed (no_set_script=%s conns=%s counts_ok=%s cfg_ok=%s injected_ver=%s expected_ver=%s)" % [
			str(no_unsafe_set_script), str(ok_conns), str(counts_ok), str(cfg_ok), injected_ver, expected_ver
		])
	else:
		_pass("W3_P1_SIGNALS", "Delta config/version injection preserved all NetworkManager signals (conn_counts=1, zero double-fire, zero set_script)")

	var orphans_before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for _c in range(3):
		var lp: Control = LobbyPanelScript.new() as Control
		_main.add_child(lp)
		lp.call("set_active_tab", "host")
		var _avail: bool = bool(nm.call("is_eos_available"))
		await _wait_frames(2)
		_main.remove_child(lp)
		lp.free()
		await _wait_frames(2)
	var orphans_after: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	if orphans_after > orphans_before:
		_fail("W3_P1_LOBBY", "LobbyPanel EOS cycles leaked %d orphans" % (orphans_after - orphans_before))
	else:
		_pass("W3_P1_LOBBY", "3 LobbyPanel -> is_eos_available() cycles leaked 0 orphans")


func _test_eos_3stage_and_hysteresis() -> void:
	var nm: Node = get_node_or_null("/root/NetworkManager")
	var et: Node = nm.get("_eos_transport") as Node
	var eos_ready_res: Dictionary = await et.call("ensure_ready_async", "W3Challenger")
	if not bool(eos_ready_res.get("ok", false)):
		_fail("W3_P2_EOS_INIT", "EOS init failed: %s" % str(eos_ready_res))
		return

	var f_clr := FileAccess.open("user://network_diag.log", FileAccess.WRITE)
	if f_clr != null:
		f_clr.store_string("")
		f_clr.close()
	if et.get("_diag_lines") is Array:
		(et.get("_diag_lines") as Array).clear()

	var fake_puid := "0002deadbeef1234567890abcdef1234"
	var fake_sock := "USTCprobe9999"
	var room_code: String = str(nm.call("encode_room_code_eos", fake_puid, fake_sock))
	var j_err: int = int(nm.call("join_room", room_code, 7777, "ProbeClient"))

	for _i in range(16): # 8.0s -> Stage 1 -> Stage 2 settle
		_main.call("_tick_eos_handshake_resilience", 0.5)
	var s1_retry: int = int(_main.get("_eos_join_retry_count"))
	var s1_allow: bool = bool(_main.get("_eos_retry_use_allow_relays"))

	_main.call("_tick_eos_handshake_resilience", 0.35)
	_main.call("_tick_eos_handshake_resilience", 0.36)
	var force_rc: int = int(EOS.P2P.RelayControl.ForceRelays)
	var allow_rc: int = int(EOS.P2P.RelayControl.AllowRelays)
	var s2_policy: int = int(et.get("_relay_control_override"))

	for _i in range(16): # 8.0s -> Stage 2 -> Stage 3 settle
		_main.call("_tick_eos_handshake_resilience", 0.5)
	var s2_retry: int = int(_main.get("_eos_join_retry_count"))
	var s2_allow: bool = bool(_main.get("_eos_retry_use_allow_relays"))

	_main.call("_tick_eos_handshake_resilience", 0.35)
	_main.call("_tick_eos_handshake_resilience", 0.36)
	var s3_policy: int = int(et.get("_relay_control_override"))
	var s3_timeout: float = float(nm.get("_connect_timeout_sec"))

	for _i in range(55): # 27.5s inside Stage 3
		_main.call("_tick_eos_handshake_resilience", 0.5)
		nm.call("_process", 0.5)
	var s3_role_27_5: int = int(nm.get("role"))

	nm.call("leave_room", false, "w3_p2_done")
	_main.call("_on_eos_resilience_failed", "w3_p2_cleanup")

	var client_ok: bool = (
		j_err == OK
		and s1_retry == 1 and not s1_allow and s2_policy == force_rc
		and s2_retry == 2 and s2_allow and s3_policy == allow_rc
		and absf(s3_timeout - 28.0) < 0.01 and s3_role_27_5 == 2
	)
	if not client_ok:
		_fail("W3_P2_CLIENT", "Client 3-stage resilience mismatch")
	else:
		_pass("W3_P2_CLIENT", "EOS Client Stage 1 (8.0s ForceRelays) -> Stage 2 (8.0s ForceRelays) -> Stage 3 (28.0s AllowRelays) verified")

	var h_err: int = int(nm.call("host_room", {
		"mode": "ffa", "use_eos": true, "room_name": "ProbeHyst", "host_name": "ProbeHyst",
		"bot_count": 0, "skip_nat_probe": true, "skip_signaling": true,
	}))
	await _wait_frames(3)
	_main.call("_tick_eos_handshake_resilience", 0.05)

	var c1 := "0002c111111111111111111111111111"
	var c2 := "0002c222222222222222222222222222"
	_main.call("_on_eos_host_peer_closed", {"remote_user_id": c1})
	_main.call("_on_eos_host_peer_closed", {"remote_user_id": c1})
	var hold_esc: float = float(_main.get("_eos_host_allow_relays_hold_remaining"))
	var rc_esc: int = int(et.get("_relay_control_override"))
	_main.call("_tick_eos_handshake_resilience", 3.0)
	_main.call("_on_eos_host_peer_established", {"remote_user_id": c2})
	var hold_c2: float = float(_main.get("_eos_host_allow_relays_hold_remaining"))
	var rc_c2: int = int(et.get("_relay_control_override"))
	_main.call("_tick_eos_handshake_resilience", 9.5)
	var hold_exp: float = float(_main.get("_eos_host_allow_relays_hold_remaining"))
	var rc_exp: int = int(et.get("_relay_control_override"))

	nm.call("leave_room", false, "w3_p2_host_done")
	_main.call("_tick_eos_handshake_resilience", 0.05)

	var diag_txt: String = FileAccess.get_file_as_string("user://network_diag.log") if FileAccess.file_exists("user://network_diag.log") else ""
	var diag_ok: bool = (
		diag_txt.contains("Client Attempt 1/3")
		and diag_txt.contains("Client Attempt 2/3")
		and diag_txt.contains("Client Attempt 3/3")
		and diag_txt.contains("escalating Host to AllowRelays")
		and diag_txt.contains("during AllowRelays hysteresis")
		and diag_txt.contains("hysteresis window expired -> restored ForceRelays")
	)

	if not (h_err == OK and absf(hold_esc - 12.0) < 0.01 and rc_esc == allow_rc and absf(hold_c2 - 9.0) < 0.1 and rc_c2 == allow_rc and hold_exp == 0.0 and rc_exp == force_rc and diag_ok):
		_fail("W3_P2_HOST", "Host hysteresis or diag log check failed")
	else:
		_pass("W3_P2_HOST", "Host 12.0s AllowRelays hysteresis and user://network_diag.log verified")


func _test_remote_player_edge_cases() -> void:
	var orphans_before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var rp: CharacterBody3D = RemotePlayerScript.new() as CharacterBody3D
	rp.call("setup", 77, "ProbeRP", "red", Vector3.ZERO, 0.0)
	_main.add_child(rp)
	await _wait_frames(2)

	var base_ms: int = 10000
	rp.call("apply_network_state", {
		"pos": Vector3(0.0, 0.0, 0.0), "vel": Vector3(5.0, 0.0, 0.0),
		"yaw": 0.0, "pitch": 0.0, "flags": 1 | 32, "weapon_idx": 0, "recv_msec": base_ms,
	})
	rp.call("apply_network_state", {
		"pos": Vector3(0.25, 0.0, 0.0), "vel": Vector3(5.0, 0.0, 0.0),
		"yaw": 0.0, "pitch": 0.0, "flags": 1 | 32, "weapon_idx": 0, "recv_msec": base_ms + 50,
	})

	# Bug W3-1: Stale out-of-order snapshot with dist_sq > 64.0 AND small delta must be dropped!
	rp.call("apply_network_state", {
		"pos": Vector3(99.0, 0.0, 0.0), "vel": Vector3.ZERO,
		"yaw": 0.0, "pitch": 0.0, "flags": 1 | 32, "weapon_idx": 0, "recv_msec": base_ms + 20,
	})
	var buf_ooo_big: int = int(rp.call("get_snapshot_buffer_size"))
	var target_ooo_big: Vector3 = rp.get("_target_pos")
	if buf_ooo_big != 2 or target_ooo_big.distance_to(Vector3(0.25, 0.0, 0.0)) > 0.01:
		_fail("W3_RP_OOO_SNAP", "Stale out-of-order snapshot (recv_msec=%d < %d) bypassed drop check via is_snap (buf=%d target=%s)" % [
			base_ms + 20, base_ms + 50, buf_ooo_big, str(target_ooo_big)
		])
	else:
		_pass("W3_RP_OOO_SNAP", "Out-of-order snapshot with >8m delta cleanly dropped")

	# Reset to clean 2-entry state before testing duplicate & 200ms gap
	rp.call("respawn_at", Vector3.ZERO, 0.0)
	rp.call("apply_network_state", {
		"pos": Vector3(0.0, 0.0, 0.0), "vel": Vector3(5.0, 0.0, 0.0),
		"yaw": 0.0, "pitch": 0.0, "flags": 1 | 32, "weapon_idx": 0, "recv_msec": base_ms,
	})
	rp.call("apply_network_state", {
		"pos": Vector3(0.25, 0.0, 0.0), "vel": Vector3(5.0, 0.0, 0.0),
		"yaw": 0.0, "pitch": 0.0, "flags": 1 | 32, "weapon_idx": 0, "recv_msec": base_ms + 50,
	})
	rp.call("apply_network_state", {
		"pos": Vector3(0.30, 0.0, 0.0), "vel": Vector3(5.0, 0.0, 0.0),
		"yaw": 0.0, "pitch": 0.0, "flags": 1 | 32, "weapon_idx": 0, "recv_msec": base_ms + 50,
	})
	if int(rp.call("get_snapshot_buffer_size")) != 2 or (rp.get("_target_pos") as Vector3).distance_to(Vector3(0.30, 0.0, 0.0)) > 0.01:
		_fail("W3_RP_DUP", "Duplicate timestamp snapshot was not replaced in-place")
	else:
		_pass("W3_RP_DUP", "Duplicate timestamp replaced in-place")

	# 200ms+ packet gap -> extrapolation capped at 140ms
	for _i in range(12):
		rp.call("step_network_interpolation", 0.025)
	var pos_gap: Vector3 = rp.global_position
	if not pos_gap.is_finite() or pos_gap.x > 1.05 or pos_gap.x < 0.25:
		_fail("W3_RP_EXTRAP", "200ms packet gap extrapolation unbounded: %s" % str(pos_gap))
	else:
		_pass("W3_RP_EXTRAP", "200ms packet gap extrapolation bounded at %s" % str(pos_gap))

	# Bug W3-2: NaN / INF snapshot must be rejected and not poison subsequent snaps
	rp.call("apply_network_state", {
		"pos": Vector3(NAN, 0.0, NAN), "vel": Vector3(INF, 0.0, -INF),
		"yaw": NAN, "pitch": NAN, "flags": 1 | 32, "weapon_idx": 0, "recv_msec": base_ms + 120,
	})
	rp.call("_physics_process", 0.016)
	var finite_after_nan: bool = rp.global_position.is_finite() and rp.global_transform.is_finite() and (rp.get("_target_pos") as Vector3).is_finite()

	# Teleport snap after NaN probe
	rp.call("apply_network_state", {
		"pos": Vector3(50.0, 0.0, 50.0), "vel": Vector3.ZERO,
		"yaw": 0.5, "pitch": 0.0, "flags": 1 | 32, "weapon_idx": 0, "recv_msec": base_ms + 200,
	})
	var snap_after_nan: bool = rp.global_position.is_finite() and rp.global_position.distance_to(Vector3(50.0, 0.0, 50.0)) < 0.01

	if not finite_after_nan or not snap_after_nan:
		_fail("W3_RP_NAN_POISON", "Non-finite state poisoned RemotePlayer (finite_after_nan=%s snap_after_nan=%s pos=%s)" % [
			str(finite_after_nan), str(snap_after_nan), str(rp.global_position)
		])
	else:
		_pass("W3_RP_NAN_POISON", "Non-finite network state cleanly rejected without poisoning")

	# Death -> zero ghost hitboxes -> Respawn -> hitboxes active
	rp.call("respawn_at", Vector3(50.0, 0.0, 50.0), 0.5)
	rp.call("apply_network_state", {
		"pos": Vector3(50.0, 0.0, 50.0), "vel": Vector3.ZERO,
		"yaw": 0.5, "pitch": 0.0, "flags": 1, "alive": false, "weapon_idx": 0, "recv_msec": base_ms + 250,
	})
	await _wait_frames(3)
	await get_tree().physics_frame
	var space := rp.get_world_3d().direct_space_state
	var hit_dead := space.intersect_ray(PhysicsRayQueryParameters3D.create(
		Vector3(48.0, 1.0, 50.0), Vector3(52.0, 1.0, 50.0),
		GameConfigScript.LAYER_BOT | GameConfigScript.LAYER_BOT_HEAD
	))
	var dead_ok: bool = (not rp.get("alive")) and rp.collision_layer == 0 and hit_dead.is_empty()

	rp.call("apply_network_state", {
		"pos": Vector3(12.0, 0.0, 12.0), "vel": Vector3.ZERO,
		"yaw": 0.0, "pitch": 0.0, "flags": 1 | 32, "alive": true, "weapon_idx": 0, "recv_msec": base_ms + 300,
	})
	await _wait_frames(3)
	await get_tree().physics_frame
	var hit_alive := space.intersect_ray(PhysicsRayQueryParameters3D.create(
		Vector3(10.0, 1.0, 12.0), Vector3(14.0, 1.0, 12.0),
		GameConfigScript.LAYER_BOT | GameConfigScript.LAYER_BOT_HEAD
	))
	var respawn_ok: bool = bool(rp.get("alive")) and rp.collision_layer == GameConfigScript.LAYER_BOT and not hit_alive.is_empty()

	if not (dead_ok and respawn_ok):
		_fail("W3_RP_DEATH_RESPAWN", "Death/respawn hitbox lifecycle failed (dead_ok=%s respawn_ok=%s)" % [str(dead_ok), str(respawn_ok)])
	else:
		_pass("W3_RP_DEATH_RESPAWN", "Death disables all hitboxes; respawn restores hitboxes cleanly")

	_main.remove_child(rp)
	rp.free()
	await _wait_frames(2)
	var orphans_after: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	if orphans_after > orphans_before:
		_fail("W3_RP_ORPHANS", "RemotePlayer test leaked %d orphans" % (orphans_after - orphans_before))


func _test_updater_and_signaling_cleanup() -> void:
	var orphans_before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var um: Node = UpdaterManagerScript.new() as Node
	var m_url := "https://github.com/lxymol/USTC-Breach/releases/latest/download/update_manifest.json"
	var base_manifest := {
		"version": "4.6.0", "version_code": 40600, "min_base_version": "4.5.4",
		"requires_full_exe": false, "autoload_changed": false,
		"patch_pck": {"filename": "patch_4.6.0.pck", "url": "patch_4.6.0.pck", "sha256": "a".repeat(64)},
		"full_exe": {"filename": "CampusFight_Win64.zip", "url": "CampusFight_Win64.zip"},
		"full_macos": {"filename": "CampusFight_macOS.zip", "url": "CampusFight_macOS.zip"},
	}

	var m_auto := base_manifest.duplicate(true)
	m_auto["min_base_version"] = "4.4.2"
	m_auto["autoload_changed"] = true
	var e_auto: Dictionary = um.call("evaluate_manifest", m_auto, m_url, "Windows", "4.5.3", 40503)
	var e_minbase_fail: Dictionary = um.call("evaluate_manifest", base_manifest, m_url, "Windows", "4.5.3", 40503)
	var e_mac_full: Dictionary = um.call("evaluate_manifest", base_manifest, m_url, "macOS", "4.5.4", 40504)
	var m_nomac := base_manifest.duplicate(true)
	m_nomac.erase("full_macos")
	var e_mac_fallback: Dictionary = um.call("evaluate_manifest", m_nomac, m_url, "macOS", "4.5.4", 40504)
	var m_nopatch := base_manifest.duplicate(true)
	m_nopatch["min_base_version"] = "4.4.2"
	m_nopatch.erase("patch_pck")
	var e_nopatch: Dictionary = um.call("evaluate_manifest", m_nopatch, m_url, "Windows", "4.5.3", 40503)

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://updates"))
	var tmp_pck := "user://updates/patch_9.9.9.pck.tmp"
	var tmp_meta := "user://updates/active_patch.json.tmp"
	var fp := FileAccess.open(tmp_pck, FileAccess.WRITE)
	if fp != null:
		fp.store_string("corrupt")
		fp.close()
	var fm := FileAccess.open(tmp_meta, FileAccess.WRITE)
	if fm != null:
		fm.store_string("{bad json")
		fm.close()
	um.set("_staged_tmp_path", tmp_pck)
	um.call("cancel_download")
	var tmp_cleaned: bool = (not FileAccess.file_exists(tmp_pck)) and (not FileAccess.file_exists(tmp_meta))
	um.free()

	var updater_ok: bool = (
		bool(e_auto.get("requires_full_exe", false))
		and bool(e_minbase_fail.get("requires_full_exe", false))
		and str(e_mac_full.get("selected_full_key", "")) == "full_macos"
		and str(e_mac_fallback.get("selected_full_key", "")) == "full_exe"
		and bool(e_nopatch.get("requires_full_exe", false))
		and tmp_cleaned
	)
	if not updater_ok:
		_fail("W3_P4_UPDATER", "UpdaterManager boundary manifest/cleanup check failed")
	else:
		_pass("W3_P4_UPDATER", "UpdaterManager manifest boundary routing and .tmp cleanup verified")

	var sig: Node = ZeroCostSignalingScript.new() as Node
	_main.add_child(sig)
	var child_counts_after_stop: Array[int] = []
	for c in range(3):
		sig.call("start_room", "tok_probe_%d" % c)
		sig.call("publish_punch_signal", "punch_req", "nonce_%d" % c, "1.2.3.4", 12345)
		await _wait_frames(1)
		sig.call("stop")
		await _wait_frames(2)
		child_counts_after_stop.append(sig.get_child_count())
	_main.remove_child(sig)
	sig.free()
	await _wait_frames(3)
	var orphans_after: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

	if child_counts_after_stop != [0, 0, 0] or orphans_after > orphans_before:
		_fail("W3_P4_SIGNALING", "ZeroCostSignaling cleanup failed (children=%s orphans_delta=%d)" % [str(child_counts_after_stop), orphans_after - orphans_before])
	else:
		_pass("W3_P4_SIGNALING", "ZeroCostSignaling 3 start/stop cycles left 0 children and 0 orphans")


func _wait_frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

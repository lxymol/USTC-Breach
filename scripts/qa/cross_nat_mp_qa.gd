extends Node
## Black-Box Acceptance Suite for R1: Zero-Cost Cross-City Multiplayer (`SPEC.md` Section 5)
## Roles (--nat-role):
##   - unit   : Offline unit checks for RFC 5389 STUN packet build/parse, USTC2- Room Code v2
##              encode/decode + USTC- v1 compatibility, Virtual-LAN vs CGNAT disambiguation,
##              and ZeroCostSignaling payload validation.
##   - host   : Dual-instance exported .exe Host behind simulated Port-Restricted Cone NAT.
##   - client : Dual-instance exported .exe Client behind simulated Port-Restricted Cone NAT,
##              connecting via USTC2- Room Code + STUN + Signaling + simultaneous ENet UDP
##              hole punching, verifying position, shot, destruction, and F barrier wall sync.

const DEFAULT_OUT_DIR: String = "C:/Users/13043/.gemini/antigravity/brain/qa_r1_cross_nat"

var _main: Node = null
var _role: String = "unit"
var _out_dir: String = DEFAULT_OUT_DIR
var _host_local_port: int = 17777
var _host_nat_port: int = 19001
var _stun_port: int = 13478
var _sig_relay_port: int = 18783
var _host_sig_port: int = 18781
var _client_sig_port: int = 18782
var _checks: Array[Dictionary] = []
var _screenshots: Array[Dictionary] = []
var _log_lines: Array[String] = []


func run_qa(main_node: Node) -> void:
	_main = main_node
	_role = _parse_arg("--nat-role", "unit").to_lower()
	_out_dir = _parse_arg("--qa-out", DEFAULT_OUT_DIR).replace("\\", "/")
	_host_local_port = int(_parse_arg("--host-local-port", "17777"))
	_host_nat_port = int(_parse_arg("--host-nat-port", "19001"))
	_stun_port = int(_parse_arg("--stun-port", "13478"))
	_sig_relay_port = int(_parse_arg("--sig-relay-port", "18783"))
	_host_sig_port = int(_parse_arg("--host-sig-port", "18781"))
	_client_sig_port = int(_parse_arg("--client-sig-port", "18782"))
	DirAccess.make_dir_recursive_absolute(_out_dir)

	_log("=================================================================")
	_log("R1 Cross-City NAT QA | role=%s | GPU=%s" % [
		_role, RenderingServer.get_video_adapter_name()
	])
	_log("=================================================================")

	match _role:
		"unit":
			await _run_unit_checks()
		"host":
			await _run_nat_host()
		"client":
			await _run_nat_client()
		_:
			_record_check("unknown_nat_role", false, {"role": _role})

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
	_log("[R1_QA_%s_RESULT] all_passed=%s (%d/%d) failed=%s" % [
		_role.to_upper(), str(all_passed), passed_count, _checks.size(), str(failed_names)
	])
	await _wait_frames(4)
	get_tree().quit(0 if all_passed else 1)


# ===========================================================================
# 1. UNIT CHECKS: STUN RFC 5389, USTC2- Room Code, Virtual-LAN/CGNAT, Signaling
# ===========================================================================
func _run_unit_checks() -> void:
	await _wait_frames(6)

	# 1A. RFC 5389 STUN packet build/parse
	var stun_ok: bool = false
	var stun_details: Dictionary = {}
	if ResourceLoader.exists("res://scripts/net/stun_client.gd"):
		var stun_script: Variant = load("res://scripts/net/stun_client.gd")
		if is_instance_valid(stun_script) and stun_script is Script:
			var tx_id := PackedByteArray([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12])
			var req: PackedByteArray = (stun_script as Script).call("build_binding_request", tx_id)
			var req_valid: bool = req.size() == 20 and req[0] == 0x00 and req[1] == 0x01 and req[4] == 0x21 and req[5] == 0x12 and req[6] == 0xA4 and req[7] == 0x42
			var synth_resp := _build_synth_stun_xor_response(tx_id, 203, 0, 113, 42, 54321)
			var parsed: Dictionary = (stun_script as Script).call("parse_binding_response", synth_resp, tx_id)
			var parsed_ip: String = str(parsed.get("ipv4", parsed.get("ip", "")))
			var parsed_port: int = int(parsed.get("port", 0))
			var parsed_ok: bool = bool(parsed.get("ok", false))
			stun_ok = req_valid and parsed_ok and parsed_ip == "203.0.113.42" and parsed_port == 54321
			stun_details = {
				"req_bytes": req.size(),
				"req_valid": req_valid,
				"parsed_ip": parsed_ip,
				"parsed_port": parsed_port,
				"parsed": parsed,
			}
	else:
		stun_details = {"error": "missing res://scripts/net/stun_client.gd"}
	_record_check("r1_unit_stun_rfc5389_build_parse", stun_ok, stun_details)

	# 1B. USTC2- Room Code v2 encode/decode + USTC- v1 backward compatibility
	var nm := _net()
	var rc_ok: bool = false
	var rc_details: Dictionary = {}
	if is_instance_valid(nm) and nm.has_method("decode_room_code") and nm.has_method("encode_room_code_v2"):
		var v2_code: String = str(nm.call(
			"encode_room_code_v2",
			"192.168.10.25",
			"2001:da8:d800:1::42",
			7777,
			"203.0.113.88",
			19001,
			true,
			false,
			"aabbcc112233"
		))
		var dec_v2: Dictionary = nm.call("decode_room_code", v2_code) if v2_code != "" else {}
		var v2_valid: bool = (
			v2_code.begins_with("USTC2-")
			and bool(dec_v2.get("valid", false))
			and int(dec_v2.get("version", 0)) == 2
			and str(dec_v2.get("ipv4", "")) == "192.168.10.25"
			and str(dec_v2.get("ipv6", "")) == "2001:da8:d800:1::42"
			and str(dec_v2.get("pub_ipv4", "")) == "203.0.113.88"
			and int(dec_v2.get("pub_port", 0)) == 19001
			and bool(dec_v2.get("is_cone", false))
			and str(dec_v2.get("room_token", "")) == "aabbcc112233"
		)

		var v1_code: String = str(nm.call("encode_room_code", "192.168.1.99", "", 7777))
		var dec_v1: Dictionary = nm.call("decode_room_code", v1_code)
		var v1_valid: bool = (
			v1_code.begins_with("USTC-")
			and bool(dec_v1.get("valid", false))
			and int(dec_v1.get("version", 0)) == 1
			and str(dec_v1.get("ipv4", "")) == "192.168.1.99"
			and int(dec_v1.get("port", 0)) == 7777
		)
		rc_ok = v2_valid and v1_valid
		rc_details = {
			"v2_code": v2_code,
			"dec_v2": dec_v2,
			"v1_code": v1_code,
			"dec_v1": dec_v1,
		}
	else:
		rc_details = {"error": "NetworkManager missing encode_room_code_v2 or decode_room_code"}
	_record_check("r1_unit_room_code_v2_and_v1_compat", rc_ok, rc_details)

	# 1C. Virtual-LAN vs Campus CGNAT Disambiguation
	var vlan_ok: bool = false
	var vlan_details: Dictionary = {}
	if is_instance_valid(nm) and nm.has_method("is_ipv4_cgnat") and ResourceLoader.exists("res://scripts/net/nat_traversal.gd"):
		var cgnat_true: bool = bool(nm.call("is_ipv4_cgnat", "100.64.55.12"))
		var cgnat_false: bool = not bool(nm.call("is_ipv4_cgnat", "192.168.1.50"))
		var nat_script: Variant = load("res://scripts/net/nat_traversal.gd")
		var detects_easytier: bool = bool((nat_script as Script).call("is_virtual_lan_adapter", "utun_et", "EasyTier Tunnel"))
		var detects_tailscale: bool = bool((nat_script as Script).call("is_virtual_lan_adapter", "Tailscale", "Tailscale Tunnel"))
		var rejects_eduroam_wifi: bool = not bool((nat_script as Script).call("is_virtual_lan_adapter", "wlan0", "Intel(R) Wi-Fi 6E AX211"))
		var addrs: Dictionary = nm.call("get_local_addresses") if nm.has_method("get_local_addresses") else {}
		var has_vlan_field: bool = addrs.has("virtual_lan_ipv4")
		vlan_ok = cgnat_true and cgnat_false and detects_easytier and detects_tailscale and rejects_eduroam_wifi and has_vlan_field
		vlan_details = {
			"cgnat_true": cgnat_true,
			"cgnat_false": cgnat_false,
			"detects_easytier": detects_easytier,
			"detects_tailscale": detects_tailscale,
			"rejects_eduroam_wifi": rejects_eduroam_wifi,
			"has_virtual_lan_ipv4_field": has_vlan_field,
			"local_addrs": addrs,
		}
	else:
		vlan_details = {"error": "missing nat_traversal.gd or is_ipv4_cgnat"}
	_record_check("r1_unit_virtual_lan_vs_cgnat_disambiguation", vlan_ok, vlan_details)

	# 1D. ZeroCostSignaling strict message validation
	var sig_ok: bool = false
	var sig_details: Dictionary = {}
	if ResourceLoader.exists("res://scripts/net/zero_cost_signaling.gd"):
		var sig_script: Variant = load("res://scripts/net/zero_cost_signaling.gd")
		var good_bytes: PackedByteArray = (sig_script as Script).call("build_punch_payload", "punch_req", "tok_99", "nonce_1", "203.0.113.9", 19002)
		var bad_port_bytes: PackedByteArray = (sig_script as Script).call("build_punch_payload", "punch_req", "tok_99", "nonce_1", "203.0.113.9", 22)
		var bad_token_bytes: PackedByteArray = (sig_script as Script).call("build_punch_payload", "punch_req", "wrong_tok", "nonce_1", "203.0.113.9", 19002)
		var good_res: Dictionary = (sig_script as Script).call("validate_signal_payload", good_bytes, "tok_99")
		var port_res: Dictionary = (sig_script as Script).call("validate_signal_payload", bad_port_bytes, "tok_99")
		var tok_res: Dictionary = (sig_script as Script).call("validate_signal_payload", bad_token_bytes, "tok_99")
		var size_res: Dictionary = (sig_script as Script).call("validate_signal_payload", "x".repeat(600).to_utf8_buffer(), "tok_99")

		var good_ok: bool = bool(good_res.get("ok", false))
		var port_rejected: bool = not bool(port_res.get("ok", true))
		var token_rejected: bool = not bool(tok_res.get("ok", true))
		var oversize_rejected: bool = not bool(size_res.get("ok", true))
		sig_ok = good_ok and port_rejected and token_rejected and oversize_rejected
		sig_details = {
			"good_ok": good_ok,
			"port_rejected": port_rejected,
			"token_rejected": token_rejected,
			"oversize_rejected": oversize_rejected,
		}
	else:
		sig_details = {"error": "missing res://scripts/net/zero_cost_signaling.gd"}
	_record_check("r1_unit_zero_cost_signaling_validation", sig_ok, sig_details)


# ===========================================================================
# 2. DUAL-INSTANCE CONE-NAT HOST WORKFLOW
# ===========================================================================
func _run_nat_host() -> void:
	await _wait_frames(18)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var nm := _net()
	if not is_instance_valid(nm):
		_record_check("nat_host_net_autoload", false, {"error": "NetworkManager missing"})
		return

	nm.call("set_stun_endpoints_override", [{"host": "127.0.0.1", "port": _stun_port}])
	nm.call("set_signaling_udp_relay", _host_sig_port, "127.0.0.1", _sig_relay_port)

	var err: Error = nm.call("host_room", {
		"host_name": "跨城房主",
		"room_name": "跨城NAT测试房",
		"port": _host_local_port,
		"mode": "tdm",
		"max_players": 4,
		"bot_count": 2,
		"target_score": 25,
		"room_token": "aabbcc112233",
	})
	await _wait_frames(14)

	var nat_stat: Dictionary = nm.call("get_nat_status")
	# Encode a USTC2- Room Code with NO local LAN IPv4/IPv6 so Client MUST go through
	# STUN + Signaling + Simultaneous UDP Hole Punch across the simulated Port-Restricted Cone NAT!
	var room_code: String = str(nm.call(
		"encode_room_code_v2",
		"",
		"",
		_host_local_port,
		str(nat_stat.get("pub_ipv4", "127.0.0.2")),
		int(nat_stat.get("pub_port", _host_nat_port)),
		true,
		false,
		str(nat_stat.get("room_token", "aabbcc112233"))
	))

	_write_json_file("step_nat_host_code.json", {
		"host_err": int(err),
		"room_code": room_code,
		"nat_status": nat_stat,
	})

	var client_joined: bool = await _wait_for_condition(func() -> bool:
		return (nm.get("peers") as Dictionary).size() >= 2
	, 24.0)

	_record_check("r1_nat_host_cone_punch_connect", err == OK and room_code.begins_with("USTC2-") and int(nat_stat.get("pub_port", 0)) == _host_nat_port and client_joined, {
		"host_err": int(err),
		"room_code": room_code,
		"nat_status": nat_stat,
		"client_joined_across_cone_nat": client_joined,
		"peers_count": (nm.get("peers") as Dictionary).size(),
	})

	if not client_joined:
		return

	if _main.has_method("_on_hud_multiplayer_match_start_requested"):
		_main.call("_on_hud_multiplayer_match_start_requested", {
			"mode": "tdm", "bot_count": 2, "difficulty": "normal", "target_score": 25
		})
	var in_match_ok: bool = await _wait_for_condition(func() -> bool:
		return bool(_main.get("in_match")) and _get_remote_players_dict().size() >= 1
	, 16.0)
	await _wait_frames(18)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var bot_mgr := _get_bot_manager()
	if is_instance_valid(bot_mgr) and bot_mgr.has_method("set_combat_enabled"):
		bot_mgr.call("set_combat_enabled", false)

	var player := _get_player()
	var rp := _get_first_remote_player()
	var host_pos := Vector3(4.0, 0.2, 20.0)
	var client_pos := Vector3(4.0, 0.2, 12.0)
	if is_instance_valid(player):
		player.call("set_input_enabled", false)
		player.call("teleport_to", host_pos, _yaw_toward(host_pos, client_pos), 0.0)
	await _wait_physics_frames(16)
	_write_json_file("step_nat_host_in_match.json", {"in_match": in_match_ok})

	await _wait_for_marker("step_nat_client_posed.json", 18.0)
	await _wait_physics_frames(14)

	var pos_synced: bool = is_instance_valid(rp) and rp.global_position.distance_to(client_pos) < 1.5

	var hp_before: float = float(rp.get("hp")) if is_instance_valid(rp) else 100.0
	if is_instance_valid(player) and is_instance_valid(rp):
		var eye := host_pos + Vector3(0.0, 1.62, 0.0)
		var tgt := rp.global_position + Vector3(0.0, 1.15, 0.0)
		var d := tgt - eye
		player.call("teleport_to", host_pos, _yaw_toward(eye, tgt), atan2(d.y, Vector2(d.x, d.z).length()))
		await _wait_physics_frames(6)
		player.call("qa_fire_once")
		await _wait_physics_frames(12)
	var hp_after: float = float(rp.get("hp")) if is_instance_valid(rp) else 100.0
	var dmg_synced: bool = hp_after < hp_before

	var wall_res: Dictionary = {}
	if is_instance_valid(player) and player.has_method("qa_trigger_barrier_wall"):
		player.call("teleport_to", Vector3(12.0, 0.2, 22.0), 0.0, 0.0)
		await _wait_physics_frames(4)
		var raw_wr: Variant = player.call("qa_trigger_barrier_wall")
		if raw_wr is Dictionary:
			wall_res = raw_wr as Dictionary
	await _wait_physics_frames(10)

	var campus := _get_campus_world()
	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null
	var before_blocks: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else 0
	var sm: Variant = player.get("skill_manager") if is_instance_valid(player) else null
	if is_instance_valid(player) and is_instance_valid(sm):
		var p_eye := Vector3(16.6, 0.2, -46.0) + Vector3(0.0, 1.62, 0.0)
		var w_tgt := Vector3(16.6, 4.45, -54.4)
		var dv := w_tgt - p_eye
		player.call("teleport_to", Vector3(16.6, 0.2, -46.0), _yaw_toward(p_eye, w_tgt), atan2(dv.y, Vector2(dv.x, dv.z).length()))
		player.call("qa_set_skill_equipped", true)
		await _wait_physics_frames(6)
		player.call("qa_fire_once")
		await _wait_physics_frames(32)
		player.call("qa_set_skill_equipped", false)
	for _wait_col in range(40):
		var pend_h: Variant = dest.get("_pending_collapses") if is_instance_valid(dest) else []
		if not (pend_h is Array) or (pend_h as Array).is_empty():
			break
		await get_tree().physics_frame
	var after_blocks: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else 0
	var dest_ok: bool = after_blocks > before_blocks

	var wc: Vector3 = wall_res.get("center", Vector3.ZERO) as Vector3
	_write_json_file("step_nat_host_actions_done.json", {
		"wall_deployed": bool(wall_res.get("deployed", false)),
		"wall_center": [wc.x, wc.y, wc.z],
		"destroyed_blocks": after_blocks,
	})

	await _wait_for_marker("step_nat_client_verified.json", 20.0)
	var shot_host: String = await _capture_screenshot("01-r1-nat-host-synced.png", "Host synced across simulated Cone NAT")
	if nm.has_method("leave_room"):
		nm.call("leave_room", true, "r1_qa_done")
	await _wait_frames(14)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

	_record_check("r1_nat_host_gameplay_and_wall_sync", in_match_ok and pos_synced and dmg_synced and bool(wall_res.get("deployed", false)) and dest_ok and orphans == 0, {
		"in_match": in_match_ok,
		"client_pos_synced": pos_synced,
		"weapon_damage_synced": dmg_synced,
		"wall_deployed": bool(wall_res.get("deployed", false)),
		"destruction_ok": dest_ok,
		"orphans": orphans,
		"screenshot": shot_host,
	})


# ===========================================================================
# 3. DUAL-INSTANCE CONE-NAT CLIENT WORKFLOW
# ===========================================================================
func _run_nat_client() -> void:
	await _wait_frames(18)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var nm := _net()
	if not is_instance_valid(nm):
		_record_check("nat_client_net_autoload", false, {"error": "NetworkManager missing"})
		return

	nm.call("set_stun_endpoints_override", [{"host": "127.0.0.1", "port": _stun_port}])
	nm.call("set_signaling_udp_relay", _client_sig_port, "127.0.0.1", _sig_relay_port)

	var host_info: Dictionary = await _wait_for_marker("step_nat_host_code.json", 25.0)
	var room_code: String = str(host_info.get("room_code", ""))
	if room_code == "":
		_record_check("r1_nat_client_received_code", false, {"error": "timeout waiting for step_nat_host_code.json"})
		return

	nm.call("join_room", room_code, _host_nat_port, "跨城校友")

	var connected: bool = await _wait_for_condition(func() -> bool:
		return bool(nm.call("is_client")) and (nm.get("peers") as Dictionary).size() >= 2
	, 22.0)

	_record_check("r1_nat_client_cone_punch_connect", connected, {
		"room_code": room_code,
		"connected": connected,
		"peers_count": (nm.get("peers") as Dictionary).size(),
	})
	if not connected:
		return

	await _wait_for_marker("step_nat_host_in_match.json", 20.0)
	var in_match_ok: bool = await _wait_for_condition(func() -> bool:
		return bool(_main.get("in_match")) and _get_remote_players_dict().size() >= 1
	, 16.0)
	await _wait_frames(18)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var player := _get_player()
	var client_pos := Vector3(4.0, 0.2, 12.0)
	var host_pos := Vector3(4.0, 0.2, 20.0)
	if is_instance_valid(player):
		player.call("set_input_enabled", false)
		player.call("teleport_to", client_pos, _yaw_toward(client_pos, host_pos), 0.0)
	await _wait_physics_frames(18)
	_write_json_file("step_nat_client_posed.json", {"posed": true})

	var actions: Dictionary = await _wait_for_marker("step_nat_host_actions_done.json", 24.0)
	await _wait_physics_frames(16)

	var campus := _get_campus_world()
	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null
	for _wait_col_c in range(40):
		var pend_c: Variant = dest.get("_pending_collapses") if is_instance_valid(dest) else []
		if not (pend_c is Array) or (pend_c as Array).is_empty():
			break
		await get_tree().physics_frame
	var client_destroyed: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else 0
	var client_hp: float = float(player.get("hp")) if is_instance_valid(player) else 100.0
	var damaged_ok: bool = client_hp < 100.0

	var wc_arr: Array = actions.get("wall_center", [0.0, 0.0, 0.0]) as Array
	var wall_center := Vector3(float(wc_arr[0]), float(wc_arr[1]), float(wc_arr[2])) if wc_arr.size() >= 3 else Vector3.ZERO
	var wall_synced: bool = false
	if is_instance_valid(player) and bool(actions.get("wall_deployed", false)) and wall_center != Vector3.ZERO:
		var space := player.get_world_3d().direct_space_state
		var q := PhysicsRayQueryParameters3D.create(wall_center + Vector3(0.0, 0.0, 3.0), wall_center, 2)
		var hit := space.intersect_ray(q)
		wall_synced = not hit.is_empty()

	var host_destroyed: int = int(actions.get("destroyed_blocks", -1))
	var dest_synced: bool = client_destroyed > 0 and host_destroyed > 0 and absi(client_destroyed - host_destroyed) <= 8
	var shot_client: String = await _capture_screenshot("02-r1-nat-client-synced.png", "Client synced across simulated Cone NAT")
	_write_json_file("step_nat_client_verified.json", {
		"damaged_ok": damaged_ok,
		"wall_synced": wall_synced,
		"dest_synced": dest_synced,
	})

	if nm.has_method("leave_room"):
		nm.call("leave_room", true, "r1_qa_done")
	await _wait_frames(14)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

	_record_check("r1_nat_client_gameplay_and_wall_sync", in_match_ok and damaged_ok and wall_synced and dest_synced and orphans == 0, {
		"in_match": in_match_ok,
		"client_hp_after_host_shot": client_hp,
		"wall_synced_on_client": wall_synced,
		"client_destroyed_blocks": client_destroyed,
		"host_destroyed_blocks": int(actions.get("destroyed_blocks", -1)),
		"orphans": orphans,
		"screenshot": shot_client,
	})


# ===========================================================================
# HELPERS
# ===========================================================================
func _build_synth_stun_xor_response(tx_id: PackedByteArray, a: int, b: int, c: int, d: int, port: int) -> PackedByteArray:
	var x_port: int = port ^ 0x2112
	var ip_u32: int = (a << 24) | (b << 16) | (c << 8) | d
	var x_ip: int = ip_u32 ^ 0x2112A442
	var resp := PackedByteArray()
	resp.resize(32)
	resp[0] = 0x01; resp[1] = 0x01
	resp[2] = 0x00; resp[3] = 0x0C
	resp[4] = 0x21; resp[5] = 0x12; resp[6] = 0xA4; resp[7] = 0x42
	for i in range(12):
		resp[8 + i] = tx_id[i]
	resp[20] = 0x00; resp[21] = 0x20
	resp[22] = 0x00; resp[23] = 0x08
	resp[24] = 0x00; resp[25] = 0x01
	resp[26] = (x_port >> 8) & 0xFF; resp[27] = x_port & 0xFF
	resp[28] = (x_ip >> 24) & 0xFF
	resp[29] = (x_ip >> 16) & 0xFF
	resp[30] = (x_ip >> 8) & 0xFF
	resp[31] = x_ip & 0xFF
	return resp


func _net() -> Node:
	return get_node_or_null("/root/NetworkManager")


func _get_campus_world() -> Node:
	if not is_instance_valid(_main):
		return null
	var v: Variant = _main.get("campus_world")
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
	print("[R1_QA:%s] %s" % [_role.to_upper(), msg])

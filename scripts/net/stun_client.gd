class_name StunClient
extends RefCounted
## Pure-GDScript RFC 5389 STUN Binding Client over PacketPeerUDP.
## Discovers public IPv4 + mapped UDP port from the exact target local_port,
## classifies NAT behavior ("cone" | "symmetric" | "unknown"), and cleanly
## closes PacketPeerUDP before ENetMultiplayerPeer binds the same port.

const STUN_SERVERS: Array[Dictionary] = [
	{"host": "stun.miwifi.com", "port": 3478},
	{"host": "stun.qq.com", "port": 3478},
	{"host": "stun.cloudflare.com", "port": 3478},
	{"host": "stun.l.google.com", "port": 19302},
]

const STUN_MSG_BINDING_REQUEST: int = 0x0001
const STUN_MSG_BINDING_RESPONSE: int = 0x0101
const STUN_MAGIC_COOKIE: int = 0x2112A442
const ATTR_MAPPED_ADDRESS: int = 0x0001
const ATTR_XOR_MAPPED_ADDRESS: int = 0x0020

static var _runtime_stun_servers: Array = []


static func set_runtime_stun_servers(servers: Array) -> void:
	_runtime_stun_servers = servers.duplicate(true)


static func get_effective_stun_servers(custom_endpoints: Array = []) -> Array:
	if not custom_endpoints.is_empty():
		return custom_endpoints
	if not _runtime_stun_servers.is_empty():
		return _runtime_stun_servers
	return STUN_SERVERS


static func is_cernet2_ipv6(ip: String) -> bool:
	return ip.strip_edges().to_lower().begins_with("2001:da8:")


static func generate_transaction_id() -> PackedByteArray:
	var crypto := Crypto.new()
	var tx: PackedByteArray = crypto.generate_random_bytes(12)
	if tx.size() == 12:
		return tx
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var fallback := PackedByteArray()
	fallback.resize(12)
	for i in range(12):
		fallback[i] = rng.randi_range(0, 255)
	return fallback


static func build_binding_request(tx_id: PackedByteArray = PackedByteArray()) -> PackedByteArray:
	var tid: PackedByteArray = tx_id if tx_id.size() == 12 else generate_transaction_id()
	var pkt := PackedByteArray()
	pkt.resize(20)
	# Message Type: 0x0001 (Binding Request)
	pkt[0] = 0x00
	pkt[1] = 0x01
	# Message Length: 0
	pkt[2] = 0x00
	pkt[3] = 0x00
	# Magic Cookie: 0x2112A442 (Big-Endian)
	pkt[4] = 0x21
	pkt[5] = 0x12
	pkt[6] = 0xA4
	pkt[7] = 0x42
	for i in range(12):
		pkt[8 + i] = tid[i]
	return pkt


static func parse_binding_response(pkt: PackedByteArray, expected_tx_id: PackedByteArray = PackedByteArray()) -> Dictionary:
	var fail := {
		"ok": false,
		"ipv4": "",
		"ipv6": "",
		"port": 0,
		"tx_id": PackedByteArray(),
		"attr_type": 0,
		"error": "",
	}
	if pkt.size() < 20:
		fail["error"] = "packet_too_short"
		return fail

	var msg_type: int = (int(pkt[0]) << 8) | int(pkt[1])
	if msg_type != STUN_MSG_BINDING_RESPONSE:
		fail["error"] = "unexpected_msg_type_%04x" % msg_type
		return fail

	var cookie: int = (int(pkt[4]) << 24) | (int(pkt[5]) << 16) | (int(pkt[6]) << 8) | int(pkt[7])
	if cookie != STUN_MAGIC_COOKIE:
		fail["error"] = "bad_magic_cookie"
		return fail

	var tx := pkt.slice(8, 20)
	if expected_tx_id.size() == 12 and tx != expected_tx_id:
		fail["error"] = "tx_id_mismatch"
		return fail

	var msg_len: int = (int(pkt[2]) << 8) | int(pkt[3])
	var end_off: int = mini(20 + msg_len, pkt.size())

	var xor_res: Dictionary = {}
	var mapped_res: Dictionary = {}
	var off: int = 20
	while off + 4 <= end_off:
		var attr_type: int = (int(pkt[off]) << 8) | int(pkt[off + 1])
		var attr_len: int = (int(pkt[off + 2]) << 8) | int(pkt[off + 3])
		var val_off: int = off + 4
		if val_off + attr_len > pkt.size():
			break

		if attr_type == ATTR_XOR_MAPPED_ADDRESS and xor_res.is_empty():
			xor_res = _parse_addr_attr(pkt, val_off, attr_len, true, tx)
		elif attr_type == ATTR_MAPPED_ADDRESS and mapped_res.is_empty():
			mapped_res = _parse_addr_attr(pkt, val_off, attr_len, false, tx)

		var padded_len: int = (attr_len + 3) & ~3
		off = val_off + padded_len

	var chosen: Dictionary = xor_res if not xor_res.is_empty() else mapped_res
	if chosen.is_empty():
		fail["error"] = "no_mapped_address_attr"
		return fail

	return {
		"ok": true,
		"ipv4": str(chosen.get("ipv4", "")),
		"ipv6": str(chosen.get("ipv6", "")),
		"port": int(chosen.get("port", 0)),
		"tx_id": tx,
		"attr_type": ATTR_XOR_MAPPED_ADDRESS if not xor_res.is_empty() else ATTR_MAPPED_ADDRESS,
		"error": "",
	}


static func _parse_addr_attr(pkt: PackedByteArray, val_off: int, attr_len: int, is_xor: bool, tx_id: PackedByteArray) -> Dictionary:
	if attr_len < 8 or val_off + attr_len > pkt.size():
		return {}
	var family: int = int(pkt[val_off + 1])
	var raw_port: int = (int(pkt[val_off + 2]) << 8) | int(pkt[val_off + 3])
	var port: int = (raw_port ^ 0x2112) if is_xor else raw_port
	if port <= 0 or port > 65535:
		return {}

	if family == 0x01 and attr_len >= 8:
		var b0: int = int(pkt[val_off + 4]) ^ (0x21 if is_xor else 0)
		var b1: int = int(pkt[val_off + 5]) ^ (0x12 if is_xor else 0)
		var b2: int = int(pkt[val_off + 6]) ^ (0xA4 if is_xor else 0)
		var b3: int = int(pkt[val_off + 7]) ^ (0x42 if is_xor else 0)
		var ip_str := "%d.%d.%d.%d" % [b0, b1, b2, b3]
		return {"ipv4": ip_str, "ipv6": "", "port": port}

	if family == 0x02 and attr_len >= 20:
		var mask := PackedByteArray([0x21, 0x12, 0xA4, 0x42])
		mask.append_array(tx_id)
		var groups: Array[String] = []
		for i in range(8):
			var hi: int = int(pkt[val_off + 4 + i * 2])
			var lo: int = int(pkt[val_off + 5 + i * 2])
			if is_xor and i * 2 + 1 < mask.size():
				hi ^= int(mask[i * 2])
				lo ^= int(mask[i * 2 + 1])
			groups.append("%x" % ((hi << 8) | lo))
		return {"ipv4": "", "ipv6": ":".join(groups), "port": port}

	return {}


static func _resolve_ipv4_with_timeout(host: String, budget_ms: int = 350) -> String:
	var trimmed := host.strip_edges()
	if trimmed == "":
		return ""
	if trimmed.is_valid_ip_address() and not trimmed.contains(":"):
		return trimmed
	var qid: int = IP.resolve_hostname_queue_item(trimmed, IP.TYPE_IPV4)
	if qid == IP.RESOLVER_INVALID_ID:
		return ""
	var start_ms := Time.get_ticks_msec()
	var resolved := ""
	while Time.get_ticks_msec() - start_ms <= budget_ms:
		var st := IP.get_resolve_item_status(qid)
		if st == IP.RESOLVER_STATUS_DONE:
			resolved = IP.get_resolve_item_address(qid)
			break
		if st == IP.RESOLVER_STATUS_ERROR:
			break
		OS.delay_msec(10)
	IP.erase_resolve_item(qid)
	return resolved if (resolved != "" and not resolved.contains(":")) else ""


static func discover_nat(local_port: int = 0, timeout_ms: int = 900, max_endpoints: int = 2, custom_endpoints: Array = []) -> Dictionary:
	var out := {
		"ok": false,
		"pub_ipv4": "",
		"pub_port": 0,
		"local_port": local_port,
		"nat_type": "unknown",
		"endpoint_results": [],
		"error": "",
	}

	var endpoints: Array = get_effective_stun_servers(custom_endpoints)
	var target_limit: int = clampi(max_endpoints, 1, 2)

	var sock := PacketPeerUDP.new()
	var bind_port: int = clampi(local_port, 0, 65535)
	var bind_err: Error = sock.bind(bind_port, "0.0.0.0")
	if bind_err != OK:
		sock.close()
		out["error"] = "udp_bind_failed_%d" % bind_err
		return out

	var actual_local_port: int = sock.get_local_port()
	out["local_port"] = actual_local_port

	# Resolve up to target_limit STUN endpoints quickly (non-hanging DNS queue)
	var pending: Array[Dictionary] = []
	for ep in endpoints:
		if pending.size() >= target_limit:
			break
		if not (ep is Dictionary):
			continue
		var d: Dictionary = ep as Dictionary
		var host := str(d.get("host", "")).strip_edges()
		var port := int(d.get("port", 3478))
		if host == "" or port <= 0 or port > 65535:
			continue
		var resolved_ip := _resolve_ipv4_with_timeout(host, 320)
		if resolved_ip == "":
			continue
		var tx := generate_transaction_id()
		pending.append({
			"host": host,
			"ip": resolved_ip,
			"port": port,
			"tx": tx,
			"req": build_binding_request(tx),
			"replied": false,
		})

	if pending.is_empty():
		sock.close()
		out["error"] = "stun_dns_unavailable"
		return out

	# Send initial Binding Requests to all selected STUN servers from exact local_port
	for item in pending:
		sock.set_dest_address(str(item["ip"]), int(item["port"]))
		sock.put_packet(item["req"] as PackedByteArray)

	var start_ms := Time.get_ticks_msec()
	var resent := false
	var results: Array[Dictionary] = []
	var half_ms: int = maxi(180, int(timeout_ms / 2))

	while Time.get_ticks_msec() - start_ms <= timeout_ms:
		var safety := 0
		while sock.get_available_packet_count() > 0 and safety < 16:
			safety += 1
			var pkt: PackedByteArray = sock.get_packet()
			if pkt.size() < 20:
				continue
			for item in pending:
				if bool(item["replied"]):
					continue
				var parsed := parse_binding_response(pkt, item["tx"] as PackedByteArray)
				if bool(parsed.get("ok", false)) and str(parsed.get("ipv4", "")) != "":
					item["replied"] = true
					results.append({
						"server": "%s:%d" % [str(item["host"]), int(item["port"])],
						"server_ip": str(item["ip"]),
						"pub_ipv4": str(parsed["ipv4"]),
						"pub_port": int(parsed["port"]),
					})
					break

		if results.size() >= pending.size():
			break

		var elapsed := Time.get_ticks_msec() - start_ms
		if not resent and elapsed >= half_ms:
			resent = true
			for item in pending:
				if not bool(item["replied"]):
					sock.set_dest_address(str(item["ip"]), int(item["port"]))
					sock.put_packet(item["req"] as PackedByteArray)

		OS.delay_msec(12)

	# Always close PacketPeerUDP cleanly before ENet binds the exact same local_port!
	sock.close()

	out["endpoint_results"] = results
	if results.is_empty():
		out["error"] = "stun_timeout"
		return out

	var first := results[0]
	var pub_ip := str(first["pub_ipv4"])
	var pub_port := int(first["pub_port"])
	var nat_type := "unknown"
	if results.size() >= 2:
		var all_same := true
		for i in range(1, results.size()):
			var r := results[i]
			if str(r["pub_ipv4"]) != pub_ip or int(r["pub_port"]) != pub_port:
				all_same = false
				break
		nat_type = "cone" if all_same else "symmetric"

	out["ok"] = true
	out["pub_ipv4"] = pub_ip
	out["pub_port"] = pub_port
	out["nat_type"] = nat_type
	out["error"] = ""
	return out


static func send_enet_stun_keepalive(enet_conn: ENetConnection, stun_ip: String, stun_port: int = 3478, dual_stack_mapped: bool = true) -> bool:
	if enet_conn == null or stun_ip == "":
		return false
	var req := build_binding_request()
	var dest_ip := stun_ip
	if dual_stack_mapped and not stun_ip.contains(":"):
		dest_ip = "::ffff:" + stun_ip
	enet_conn.socket_send(dest_ip, clampi(stun_port, 1, 65535), req)
	return true

class_name NatTraversal
extends Node
## Zero-Cost NAT Traversal Orchestrator for USTC: BREACH (Godot 4.8 Core Only)
## Provides:
##   1. Async UPNP discovery / port mapping in a background Thread + clean delete_port_mapping on leave.
##   2. Async STUN probe wrapper + clean Thread wait_to_finish() lifecycle (zero leaked threads/nodes).
##   3. Virtual-LAN adapter detection (EasyTier/Tailscale/ZeroTier/Wintun/Radmin/WireGuard) vs Campus CGNAT.
##   4. Simultaneous ENet UDP hole punching (6 bursts @ 80ms via ENetConnection.socket_send).
##   5. Periodic 20s STUN binding keepalive via ENetConnection.socket_send while Host waits in lobby.

const StunClientScript = preload("res://scripts/net/stun_client.gd")

const VIRTUAL_LAN_KEYWORDS: Array[String] = [
	"easytier",
	"tailscale",
	"zerotier",
	"wintun",
	"radmin",
	"wireguard",
]

const PUNCH_DEFAULT_BURSTS: int = 6
const PUNCH_DEFAULT_INTERVAL_MS: int = 80
const STUN_KEEPALIVE_INTERVAL_SEC: float = 20.0

signal upnp_mapping_completed(result: Dictionary)
signal stun_probe_completed(result: Dictionary)

# Background Threads (always joined cleanly via wait_to_finish())
var _upnp_thread: Thread = null
var _upnp_generation: int = 0
var _upnp_active_port: int = 0
var _upnp_mapped_ok: bool = false
var _upnp_external_ip: String = ""
var _upnp_cancel_requested: bool = false

var _stun_thread: Thread = null
var _stun_generation: int = 0
var _stun_cancel_requested: bool = false

# Simultaneous ENet UDP hole-punch scheduler (no child Timer nodes -> zero orphan risk)
var _punch_jobs: Array[Dictionary] = []
var _enet_peer_ref: ENetMultiplayerPeer = null
var _keepalive_accum: float = 0.0
var _keepalive_stun_ip: String = ""
var _keepalive_stun_port: int = 3478


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _exit_tree() -> void:
	cleanup_all()


func _process(delta: float) -> void:
	if _punch_jobs.is_empty():
		return
	if _enet_peer_ref == null or not is_instance_valid(_enet_peer_ref):
		_punch_jobs.clear()
		return
	if _enet_peer_ref.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
		_punch_jobs.clear()
		return

	var ec: ENetConnection = _enet_peer_ref.get_host()
	if ec == null:
		_punch_jobs.clear()
		return

	var now_ms: int = Time.get_ticks_msec()
	var i: int = _punch_jobs.size() - 1
	while i >= 0:
		var job: Dictionary = _punch_jobs[i]
		if now_ms >= int(job["next_send_ms"]):
			var target_ip: String = str(job["ip"])
			var target_port: int = int(job["port"])
			var payload: PackedByteArray = job["payload"] as PackedByteArray
			ec.socket_send(target_ip, target_port, payload)
			var rem: int = int(job["remaining"]) - 1
			if rem <= 0:
				_punch_jobs.remove_at(i)
			else:
				job["remaining"] = rem
				job["next_send_ms"] = now_ms + int(job["interval_ms"])
		i -= 1
	var _unused := delta


# ---------------------------------------------------------------------------
# Virtual-LAN Adapter Detection vs Campus CGNAT (100.64.0.0/10)
# ---------------------------------------------------------------------------
static func is_ipv4_cgnat(ip: String) -> bool:
	var parts := ip.strip_edges().split(".")
	if parts.size() != 4:
		return false
	if not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return false
	var a := parts[0].to_int()
	var b := parts[1].to_int()
	return a == 100 and b >= 64 and b <= 127


static func detect_virtual_lan_tag(iface_name: String, friendly: String) -> String:
	var combined := (iface_name + " " + friendly).to_lower()
	for kw in VIRTUAL_LAN_KEYWORDS:
		if combined.contains(kw):
			return kw
	return ""


static func is_virtual_lan_adapter(iface_name: String, friendly: String) -> bool:
	return detect_virtual_lan_tag(iface_name, friendly) != ""


static func classify_local_interfaces() -> Dictionary:
	var virtual_adapters: Array[Dictionary] = []
	var campus_cgnat_ips: Array[String] = []
	var private_lan_ips: Array[String] = []
	var other_v4_ips: Array[String] = []
	var seen: Dictionary = {}

	for raw_iface in IP.get_local_interfaces():
		if not (raw_iface is Dictionary):
			continue
		var iface: Dictionary = raw_iface as Dictionary
		var iname := str(iface.get("name", ""))
		var friendly := str(iface.get("friendly", iname))
		var vtag := detect_virtual_lan_tag(iname, friendly)
		var addrs: Array = iface.get("addresses", [])
		for raw_ip in addrs:
			var ip := str(raw_ip).strip_edges()
			if ip == "" or ip.contains(":"):
				continue
			if ip.begins_with("127.") or ip.begins_with("169.254.") or ip == "0.0.0.0":
				continue
			if seen.has(ip):
				continue
			seen[ip] = true
			if vtag != "":
				virtual_adapters.append({
					"ip": ip,
					"name": iname,
					"friendly": friendly,
					"adapter_tag": vtag,
				})
			elif is_ipv4_cgnat(ip):
				campus_cgnat_ips.append(ip)
			elif ip.begins_with("192.168.") or ip.begins_with("10.") or _is_172_private(ip):
				private_lan_ips.append(ip)
			else:
				other_v4_ips.append(ip)

	var primary_virtual: Dictionary = virtual_adapters[0] if not virtual_adapters.is_empty() else {}
	return {
		"virtual_adapters": virtual_adapters,
		"primary_virtual": primary_virtual,
		"campus_cgnat_ips": campus_cgnat_ips,
		"private_lan_ips": private_lan_ips,
		"other_v4_ips": other_v4_ips,
	}


static func _is_172_private(ip: String) -> bool:
	var parts := ip.split(".")
	if parts.size() != 4 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return false
	return parts[0].to_int() == 172 and parts[1].to_int() >= 16 and parts[1].to_int() <= 31


# ---------------------------------------------------------------------------
# Async UPNP Port Mapping (Background Thread + call_deferred)
# ---------------------------------------------------------------------------
func start_upnp_mapping(port: int, description: String = "USTC: BREACH") -> void:
	_join_upnp_thread()
	_upnp_generation += 1
	_upnp_cancel_requested = false
	_upnp_active_port = clampi(port, 1024, 65535)
	_upnp_mapped_ok = false
	_upnp_external_ip = ""

	var gen := _upnp_generation
	var target_port := _upnp_active_port
	var upnp := UPNP.new()
	_upnp_thread = Thread.new()
	_upnp_thread.start(_thread_upnp_map.bind(gen, target_port, description, upnp))


func _thread_upnp_map(gen: int, port: int, description: String, upnp: UPNP) -> void:
	var res := {
		"gen": gen,
		"ok": false,
		"external_ip": "",
		"mapped_port": port,
		"error": "",
	}
	var disc_err: int = upnp.discover(1600, 2, "InternetGatewayDevice")
	if _upnp_cancel_requested:
		res["error"] = "cancelled"
		call_deferred("_on_upnp_thread_done", res)
		return
	if disc_err != UPNP.UPNP_RESULT_SUCCESS:
		res["error"] = "discover_failed_%d" % disc_err
		call_deferred("_on_upnp_thread_done", res)
		return

	var ext_ip: String = upnp.query_external_address().strip_edges()
	var map_err: int = upnp.add_port_mapping(port, port, description, "UDP", 3600)
	if map_err != UPNP.UPNP_RESULT_SUCCESS:
		# Some routers reject non-zero lease duration -> retry with 0 (indefinite/router default)
		map_err = upnp.add_port_mapping(port, port, description, "UDP", 0)

	if map_err != UPNP.UPNP_RESULT_SUCCESS:
		res["error"] = "port_mapping_failed_%d" % map_err
		res["external_ip"] = ext_ip
		call_deferred("_on_upnp_thread_done", res)
		return

	res["ok"] = true
	res["external_ip"] = ext_ip
	call_deferred("_on_upnp_thread_done", res)


func _on_upnp_thread_done(res: Dictionary) -> void:
	_join_upnp_thread()
	if int(res.get("gen", -1)) != _upnp_generation or _upnp_cancel_requested:
		return
	_upnp_mapped_ok = bool(res.get("ok", false))
	_upnp_external_ip = str(res.get("external_ip", ""))
	upnp_mapping_completed.emit(res)


func cleanup_upnp_mapping(wait_for_active: bool = true) -> void:
	_upnp_cancel_requested = true
	_upnp_generation += 1
	if wait_for_active:
		_join_upnp_thread()
	if _upnp_mapped_ok and _upnp_active_port > 0:
		var port_to_del := _upnp_active_port
		_upnp_mapped_ok = false
		_upnp_active_port = 0
		_upnp_external_ip = ""
		var upnp := UPNP.new()
		if upnp.discover(800, 2, "InternetGatewayDevice") == UPNP.UPNP_RESULT_SUCCESS:
			upnp.delete_port_mapping(port_to_del, "UDP")
	else:
		_upnp_mapped_ok = false
		_upnp_active_port = 0
		_upnp_external_ip = ""


func _join_upnp_thread() -> void:
	if _upnp_thread != null:
		if _upnp_thread.is_started():
			_upnp_thread.wait_to_finish()
		_upnp_thread = null


func is_upnp_mapped() -> bool:
	return _upnp_mapped_ok


func get_upnp_external_ip() -> String:
	return _upnp_external_ip


# ---------------------------------------------------------------------------
# Async STUN Probe Wrapper (Background Thread + call_deferred)
# ---------------------------------------------------------------------------
func start_stun_probe(local_port: int, timeout_ms: int = 900, max_endpoints: int = 2) -> void:
	_join_stun_thread()
	_stun_generation += 1
	_stun_cancel_requested = false
	var gen := _stun_generation
	_stun_thread = Thread.new()
	_stun_thread.start(_thread_stun_probe.bind(gen, local_port, timeout_ms, max_endpoints))


func _thread_stun_probe(gen: int, local_port: int, timeout_ms: int, max_endpoints: int) -> void:
	var res: Dictionary = StunClientScript.discover_nat(local_port, timeout_ms, max_endpoints)
	res["gen"] = gen
	call_deferred("_on_stun_thread_done", res)


func _on_stun_thread_done(res: Dictionary) -> void:
	_join_stun_thread()
	if int(res.get("gen", -1)) != _stun_generation or _stun_cancel_requested:
		return
	stun_probe_completed.emit(res)


func cancel_stun_probe() -> void:
	_stun_cancel_requested = true
	_stun_generation += 1
	_join_stun_thread()


func _join_stun_thread() -> void:
	if _stun_thread != null:
		if _stun_thread.is_started():
			_stun_thread.wait_to_finish()
		_stun_thread = null


# ---------------------------------------------------------------------------
# Simultaneous ENet UDP Hole Punching (6 bursts @ 80ms) & Host 20s STUN Keepalive
# ---------------------------------------------------------------------------
func set_enet_peer(peer: ENetMultiplayerPeer) -> void:
	_enet_peer_ref = peer


func schedule_enet_hole_punch(
	enet_peer: ENetMultiplayerPeer,
	target_ip: String,
	target_port: int,
	bursts: int = PUNCH_DEFAULT_BURSTS,
	interval_ms: int = PUNCH_DEFAULT_INTERVAL_MS
) -> void:
	if enet_peer == null or not is_instance_valid(enet_peer):
		return
	if target_ip.strip_edges() == "" or target_port <= 0 or target_port > 65535:
		return
	if enet_peer.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
		return
	_enet_peer_ref = enet_peer
	var clean_ip := target_ip.strip_edges()
	var payload := "USTC_PUNCH".to_utf8_buffer()
	var ec: ENetConnection = enet_peer.get_host()
	if ec != null:
		# Fire first burst immediately, schedule remaining (bursts - 1) @ interval_ms
		ec.socket_send(clean_ip, target_port, payload)
	var remaining: int = maxi(bursts - 1, 0)
	if remaining > 0:
		_punch_jobs.append({
			"ip": clean_ip,
			"port": target_port,
			"payload": payload,
			"remaining": remaining,
			"interval_ms": maxi(interval_ms, 20),
			"next_send_ms": Time.get_ticks_msec() + maxi(interval_ms, 20),
		})


func clear_punch_jobs() -> void:
	_punch_jobs.clear()


func configure_host_keepalive(stun_ip: String = "", stun_port: int = 3478) -> void:
	_keepalive_accum = 0.0
	_keepalive_stun_port = clampi(stun_port, 1, 65535)
	if stun_ip.strip_edges() != "":
		_keepalive_stun_ip = stun_ip.strip_edges()
	else:
		_keepalive_stun_ip = ""


func tick_host_keepalive(delta: float, enet_peer: ENetMultiplayerPeer) -> void:
	if enet_peer == null or not is_instance_valid(enet_peer):
		return
	if enet_peer.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
		return
	_keepalive_accum += delta
	if _keepalive_accum < STUN_KEEPALIVE_INTERVAL_SEC:
		return
	_keepalive_accum = 0.0
	if _keepalive_stun_ip == "":
		_keepalive_stun_ip = StunClientScript._resolve_ipv4_with_timeout("stun.miwifi.com", 180)
		if _keepalive_stun_ip == "":
			return
	var ec: ENetConnection = enet_peer.get_host()
	if ec != null:
		StunClientScript.send_enet_stun_keepalive(ec, _keepalive_stun_ip, _keepalive_stun_port, true)


func cleanup_all() -> void:
	_punch_jobs.clear()
	_enet_peer_ref = null
	_keepalive_accum = 0.0
	cancel_stun_probe()
	cleanup_upnp_mapping(true)

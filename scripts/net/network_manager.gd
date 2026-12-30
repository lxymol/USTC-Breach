extends Node
## Frozen Listen-Server Multiplayer Manager for USTC Campus Combat (Godot 4.8 ENet + UDP LAN Discovery)
## Architecture:
##   - OFFLINE (default): Zero networking overhead, singleplayer runs identically to v5.
##   - HOST (peer 1): Runs authoritative ENet server (dual-stack IPv4+IPv6), broadcasts UDP LAN beacon,
##     arbitrates combat damage/kills/scores/bots, and logs deterministic destruction events for late-join replay.
##   - CLIENT (peer >1): Connects via LAN discovery or direct IPv4/IPv6, runs local client-side Jolt destruction
##     & rendering, sends 30Hz state + reliable combat requests to Host, receives authoritative updates & replays.
##
## Release-Build Safety Contract:
##   - Strictly primitives / Strings / Vector3 / Arrays / Dictionaries across ALL RPCs (ZERO Node/Object refs!).
##   - Safe against freed objects, port collisions on dual-window local self-tests, and sudden disconnects.

enum NetRole {
	OFFLINE = 0,
	HOST = 1,
	CLIENT = 2,
}

const DEFAULT_PORT: int = 7777
const LAN_DISCOVERY_PORT: int = 7778
const LAN_BEACON_MAGIC: String = "USTC_COMBAT_V1"
const LAN_BEACON_INTERVAL_SEC: float = 0.90
const LAN_ROOM_STALE_MSEC: int = 3500
const PING_INTERVAL_SEC: float = 2.0
const MAX_DESTRUCTION_LOG: int = 4096
const DESTRUCTION_REPLAY_BATCH_SIZE: int = 64
const MAX_PLAYERS_CAP: int = 12
const ENET_CHANNELS: int = 4 # 0=reliable events, 1=player state, 2=bot snapshots, 3=ping/misc

# ---------------------------------------------------------------------------
# Frozen Signals
# ---------------------------------------------------------------------------
signal lobby_updated(peers: Dictionary, settings: Dictionary)
signal lan_rooms_updated(rooms: Array)
signal connected_to_host()
signal connection_failed(reason: String)
signal disconnected_from_network(reason: String)
signal peer_joined(peer_id: int, peer_info: Dictionary)
signal peer_left(peer_id: int)
signal net_match_started(settings: Dictionary, spawn_map: Dictionary, match_seed: int)
signal net_returned_to_lobby()

signal remote_player_state_received(peer_id: int, state: Dictionary)
signal remote_bot_snapshots_received(snapshots: Array)

signal net_damage_requested(attacker_peer_id: int, victim_actor_id: String, amount: float, weapon_id: String, hit_pos: Vector3, impulse: Vector3, is_headshot: bool)
signal net_debris_crush_requested(victim_peer_id: int, victim_actor_id: String, amount: float, attacker_id: String, attacker_name: String, hit_pos: Vector3, impulse: Vector3)
signal net_respawn_requested(peer_id: int)
signal net_actor_damaged_received(victim_actor_id: String, amount: float, new_hp: float, max_hp: float, hit_pos: Vector3, attacker_id: String, attacker_name: String, weapon_id: String, is_headshot: bool)
signal net_actor_killed_received(victim_actor_id: String, victim_name: String, victim_team: int, killer_id: String, killer_name: String, killer_team: int, weapon_id: String, is_headshot: bool, is_debris_crush: bool)
signal net_score_updated(team_scores: Dictionary, leaderboard: Array, time_remaining: float)
signal net_player_respawned(peer_id: int, pos: Vector3, yaw: float)

signal net_bullet_vfx_received(shooter_id: String, muzzle: Vector3, hit_pos: Vector3, normal: Vector3, surface: String, weapon_id: String)
signal net_magic_orb_received(origin: Vector3, dir: Vector3, owner_id: String, owner_name: String, team: String, orb_seed: int)

signal net_block_chip_received(panel_id: String, col: int, row: int, hit_pos: Vector3, hit_dir: Vector3, attacker_id: String, attacker_name: String, source: String)
signal net_explosion_received(center: Vector3, radius: float, structural_dmg: float, attacker_id: String, attacker_name: String, rng_seed: int)
signal net_wing_collapse_received(wing_id: String, collapse_dir: Vector3, attacker_id: String, attacker_name: String, rng_seed: int)
signal net_tree_fell_received(tree_id: String, hit_dir: Vector3, attacker_id: String, attacker_name: String)
signal net_destruction_replay_received(events: Array)
signal net_match_ended(winner_team: String, summary: Dictionary)

# ---------------------------------------------------------------------------
# Public State
# ---------------------------------------------------------------------------
var role: NetRole = NetRole.OFFLINE
var local_nickname: String = "科大战士"
var peers: Dictionary = {}          # peer_id (int) -> {id, actor_id, name, team, kills, deaths, hp, max_hp, alive, ping_ms}
var room_settings: Dictionary = {}  # room_name, host_name, mode, max_players, bot_count, difficulty, target_score, port, in_match, match_seed
var lan_discovery_active: bool = false
var lan_discovery_port_busy: bool = false
var local_ping_ms: int = 0

# Internal Networking Handles
var _enet_peer: ENetMultiplayerPeer = null
var _udp_beacon: PacketPeerUDP = null
var _udp_listener: PacketPeerUDP = null
var _lan_rooms: Dictionary = {}     # key ("ip:port") -> room_dict
var _destruction_log: Array[Dictionary] = []
var _room_id: String = ""
var _beacon_accum: float = 0.0
var _ping_accum: float = 0.0
var _lan_prune_accum: float = 0.0
var _mp_signals_connected: bool = false
var _last_spawn_map: Dictionary = {}
var _late_join_spawn_cb: Callable = Callable()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_reset_room_settings_defaults()


func _exit_tree() -> void:
	leave_room(false)
	stop_lan_discovery()


func _mp() -> MultiplayerAPI:
	if not is_inside_tree():
		return null
	var m: MultiplayerAPI = multiplayer
	if m == null and get_tree() != null:
		m = get_tree().get_multiplayer()
		if m == null:
			m = MultiplayerAPI.create_default_interface()
			get_tree().set_multiplayer(m)
	return m


func _process(delta: float) -> void:
	if role == NetRole.HOST and _udp_beacon != null:
		_beacon_accum += delta
		if _beacon_accum >= LAN_BEACON_INTERVAL_SEC:
			_beacon_accum = 0.0
			_send_lan_beacon()

	if role == NetRole.CLIENT and _enet_peer != null:
		_ping_accum += delta
		if _ping_accum >= PING_INTERVAL_SEC:
			_ping_accum = 0.0
			var mp := _mp()
			if mp != null and mp.has_multiplayer_peer() and mp.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
				rpc_ping.rpc_id(1, Time.get_ticks_msec())

	if lan_discovery_active and _udp_listener != null:
		_poll_lan_discovery(delta)


# ---------------------------------------------------------------------------
# Role & Identity Helpers
# ---------------------------------------------------------------------------
func is_offline() -> bool:
	return role == NetRole.OFFLINE


func is_multiplayer() -> bool:
	return role != NetRole.OFFLINE


func is_host() -> bool:
	return role == NetRole.HOST


func is_client() -> bool:
	return role == NetRole.CLIENT


func is_host_or_offline() -> bool:
	return role == NetRole.OFFLINE or role == NetRole.HOST


func get_local_peer_id() -> int:
	if role == NetRole.OFFLINE:
		return 1
	var mp := _mp()
	if mp != null and mp.has_multiplayer_peer():
		return mp.get_unique_id()
	return 1 if role == NetRole.HOST else 0


func get_local_actor_id() -> String:
	if role == NetRole.OFFLINE:
		return "player"
	return "peer_%d" % get_local_peer_id()


static func actor_id_for_peer(peer_id: int) -> String:
	return "peer_%d" % peer_id


static func peer_id_from_actor_id(actor_id: String) -> int:
	if actor_id.begins_with("peer_"):
		var s := actor_id.substr(5)
		if s.is_valid_int():
			return s.to_int()
	return 0


func get_peer_info(peer_id: int) -> Dictionary:
	return peers.get(peer_id, {})


func get_peer_by_actor_id(actor_id: String) -> Dictionary:
	var pid := peer_id_from_actor_id(actor_id)
	if pid > 0 and peers.has(pid):
		return peers[pid]
	return {}


func set_late_join_spawn_provider(cb: Callable) -> void:
	_late_join_spawn_cb = cb


func get_role_name() -> String:
	match role:
		NetRole.HOST: return "host"
		NetRole.CLIENT: return "client"
		_: return "offline"


func get_ping_ms() -> int:
	return local_ping_ms if role == NetRole.CLIENT else 0


# ---------------------------------------------------------------------------
# IPv4 + IPv6 Local Address Discovery (Filters loopback & link-local)
# ---------------------------------------------------------------------------
func get_local_addresses() -> Dictionary:
	var ipv4_list: Array[String] = []
	var ipv6_list: Array[String] = []
	var primary_v4 := ""
	var primary_v6 := ""

	for raw_ip in IP.get_local_addresses():
		var ip: String = str(raw_ip).strip_edges()
		if ip == "":
			continue
		if ip.contains(":"):
			# IPv6
			var low := ip.to_lower()
			if low == "::1" or low.begins_with("fe80:") or low.begins_with("ff") or low.begins_with("::ffff:"):
				continue
			if not ipv6_list.has(ip):
				ipv6_list.append(ip)
			# Prefer global campus IPv6 (2001:* / 240* / 2000-3fff unicast) over ULA fc/fd
			if primary_v6 == "" or ((low.begins_with("2001:") or low.begins_with("240")) and not (primary_v6.to_lower().begins_with("2001:") or primary_v6.to_lower().begins_with("240"))):
				primary_v6 = ip
		else:
			# IPv4
			if ip.begins_with("127.") or ip.begins_with("169.254.") or ip == "0.0.0.0":
				continue
			if not ipv4_list.has(ip):
				ipv4_list.append(ip)
			# Prefer typical LAN subnets (192.168.*, 10.*, 172.16-31.*)
			if primary_v4 == "" or (ip.begins_with("192.168.") and not primary_v4.begins_with("192.168.")):
				primary_v4 = ip

	if primary_v4 == "" and not ipv4_list.is_empty():
		primary_v4 = ipv4_list[0]
	if primary_v6 == "" and not ipv6_list.is_empty():
		primary_v6 = ipv6_list[0]

	return {
		"ipv4": ipv4_list,
		"ipv6": ipv6_list,
		"primary_ipv4": primary_v4 if primary_v4 != "" else "127.0.0.1",
		"primary_ipv6": primary_v6,
	}


# ---------------------------------------------------------------------------
# Address Parsing (IPv4, IPv4:port, [IPv6]:port, [IPv6], raw IPv6, localhost)
# ---------------------------------------------------------------------------
static func parse_address_and_port(raw_address: String, default_port: int = DEFAULT_PORT) -> Dictionary:
	var s := raw_address.strip_edges()
	var port := clampi(default_port, 1024, 65535)
	if s == "" or s.to_lower() == "localhost":
		return {"ip": "127.0.0.1", "port": port, "is_ipv6": false}

	# Bracketed IPv6: [2001:da8::1] or [2001:da8::1]:7777
	if s.begins_with("["):
		var close_idx := s.find("]")
		if close_idx > 1:
			var v6 := s.substr(1, close_idx - 1).strip_edges()
			var rest := s.substr(close_idx + 1).strip_edges()
			if rest.begins_with(":"):
				var p_str := rest.substr(1).strip_edges()
				if p_str.is_valid_int():
					port = clampi(p_str.to_int(), 1024, 65535)
			return {"ip": v6, "port": port, "is_ipv6": true}

	# Count colons: >1 means unbracketed raw IPv6 (e.g. 2001:da8::1 or ::1)
	var colon_count := s.count(":")
	if colon_count > 1:
		return {"ip": s, "port": port, "is_ipv6": true}

	# Single colon: IPv4:port or hostname:port
	if colon_count == 1:
		var parts := s.split(":")
		var host_part := parts[0].strip_edges()
		var p_part := parts[1].strip_edges()
		if p_part.is_valid_int():
			port = clampi(p_part.to_int(), 1024, 65535)
		if host_part == "" or host_part.to_lower() == "localhost":
			host_part = "127.0.0.1"
		return {"ip": host_part, "port": port, "is_ipv6": false}

	return {"ip": s, "port": port, "is_ipv6": false}


# ---------------------------------------------------------------------------
# Host / Join / Leave Lifecycle (ENetMultiplayerPeer)
# ---------------------------------------------------------------------------
func _reset_room_settings_defaults() -> void:
	room_settings = {
		"room_name": "中科大东区战局",
		"host_name": local_nickname,
		"mode": "tdm",
		"max_players": 8,
		"bot_count": 6,
		"difficulty": "normal",
		"target_score": 25,
		"match_duration": 480.0,
		"port": DEFAULT_PORT,
		"in_match": false,
		"match_seed": 19580922,
	}


func host_room(settings: Dictionary = {}) -> Error:
	leave_room(false)
	_reset_room_settings_defaults()
	for k in settings.keys():
		room_settings[k] = settings[k]

	var host_name := str(room_settings.get("host_name", local_nickname)).strip_edges()
	if host_name == "":
		host_name = "科大房主"
	local_nickname = host_name
	room_settings["host_name"] = host_name
	if str(room_settings.get("room_name", "")).strip_edges() == "":
		room_settings["room_name"] = "%s的房间" % host_name
	var max_players := clampi(int(room_settings.get("max_players", 8)), 2, MAX_PLAYERS_CAP)
	room_settings["max_players"] = max_players
	var port := clampi(int(room_settings.get("port", DEFAULT_PORT)), 1024, 65535)
	room_settings["port"] = port
	room_settings["in_match"] = false
	room_settings["match_seed"] = int(Time.get_unix_time_from_system()) & 0x7FFFFFFF

	# Bind dual-stack IPv4+IPv6 wildcard "*" first, fallback cleanly to "::" then "0.0.0.0"
	var peer := ENetMultiplayerPeer.new()
	var err: Error = ERR_CANT_CREATE
	var bound_ip := ""
	for candidate_bind in ["*", "::", "0.0.0.0"]:
		peer = ENetMultiplayerPeer.new()
		peer.set_bind_ip(candidate_bind)
		err = peer.create_server(port, max_players - 1, ENET_CHANNELS)
		if err == OK:
			bound_ip = candidate_bind
			break

	if err != OK:
		push_warning("[NetworkManager] Failed to host ENet server on port %d (err=%d)" % [port, err])
		return err

	var mp := _mp()
	if mp == null:
		peer.close()
		push_warning("[NetworkManager] MultiplayerAPI unavailable!")
		return ERR_UNAVAILABLE

	_enet_peer = peer
	_connect_mp_signals()
	mp.multiplayer_peer = _enet_peer
	role = NetRole.HOST
	_room_id = "%d_%d" % [OS.get_process_id(), Time.get_ticks_msec()]
	_destruction_log.clear()
	_last_spawn_map.clear()
	local_ping_ms = 0

	var mode_str := str(room_settings.get("mode", "tdm")).to_lower()
	peers.clear()
	peers[1] = _make_peer_record(1, host_name, "ffa" if mode_str == "ffa" else "blue")

	_start_lan_beacon()
	_emit_network_status()
	lobby_updated.emit(peers.duplicate(true), room_settings.duplicate(true))
	print("[NetworkManager] Hosting '%s' on %s:%d (max=%d, mode=%s)" % [
		str(room_settings["room_name"]), bound_ip, port, max_players, mode_str
	])
	return OK


func join_room(address: String, port: int = DEFAULT_PORT, nickname: String = "") -> Error:
	leave_room(false)
	var clean_nick := nickname.strip_edges()
	if clean_nick != "":
		local_nickname = clean_nick
	elif local_nickname.strip_edges() == "":
		local_nickname = "科大战士"

	var parsed := parse_address_and_port(address, port)
	var target_ip: String = str(parsed["ip"])
	var target_port: int = int(parsed["port"])

	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(target_ip, target_port, ENET_CHANNELS)
	if err != OK:
		var msg := "无法连接到 %s:%d (错误码 %d)" % [target_ip, target_port, err]
		push_warning("[NetworkManager] " + msg)
		connection_failed.emit(msg)
		return err

	var mp := _mp()
	if mp == null:
		peer.close()
		connection_failed.emit("MultiplayerAPI不可用")
		return ERR_UNAVAILABLE

	_enet_peer = peer
	_connect_mp_signals()
	mp.multiplayer_peer = _enet_peer
	role = NetRole.CLIENT
	peers.clear()
	_destruction_log.clear()
	_last_spawn_map.clear()
	_ping_accum = 0.0
	local_ping_ms = 0
	_emit_network_status()
	print("[NetworkManager] Connecting to %s:%d as '%s'..." % [target_ip, target_port, local_nickname])
	return OK


func leave_room(emit_disconnect_signal: bool = true, reason: String = "left") -> void:
	var was_mp := (role != NetRole.OFFLINE)
	_stop_lan_beacon()
	_disconnect_mp_signals()
	if _enet_peer != null:
		_enet_peer.close()
		_enet_peer = null
	var mp := _mp()
	if mp != null and mp.has_multiplayer_peer():
		mp.multiplayer_peer = null

	role = NetRole.OFFLINE
	peers.clear()
	_destruction_log.clear()
	_last_spawn_map.clear()
	_room_id = ""
	local_ping_ms = 0
	_reset_room_settings_defaults()
	_emit_network_status()

	if was_mp and emit_disconnect_signal:
		disconnected_from_network.emit(reason)


func _connect_mp_signals() -> void:
	if _mp_signals_connected:
		return
	var mp := _mp()
	if mp == null:
		return
	_mp_signals_connected = true
	if not mp.peer_connected.is_connected(_on_mp_peer_connected):
		mp.peer_connected.connect(_on_mp_peer_connected)
	if not mp.peer_disconnected.is_connected(_on_mp_peer_disconnected):
		mp.peer_disconnected.connect(_on_mp_peer_disconnected)
	if not mp.connected_to_server.is_connected(_on_mp_connected_to_server):
		mp.connected_to_server.connect(_on_mp_connected_to_server)
	if not mp.connection_failed.is_connected(_on_mp_connection_failed):
		mp.connection_failed.connect(_on_mp_connection_failed)
	if not mp.server_disconnected.is_connected(_on_mp_server_disconnected):
		mp.server_disconnected.connect(_on_mp_server_disconnected)


func _disconnect_mp_signals() -> void:
	if not _mp_signals_connected:
		return
	_mp_signals_connected = false
	var mp := _mp()
	if mp == null:
		return
	if mp.peer_connected.is_connected(_on_mp_peer_connected):
		mp.peer_connected.disconnect(_on_mp_peer_connected)
	if mp.peer_disconnected.is_connected(_on_mp_peer_disconnected):
		mp.peer_disconnected.disconnect(_on_mp_peer_disconnected)
	if mp.connected_to_server.is_connected(_on_mp_connected_to_server):
		mp.connected_to_server.disconnect(_on_mp_connected_to_server)
	if mp.connection_failed.is_connected(_on_mp_connection_failed):
		mp.connection_failed.disconnect(_on_mp_connection_failed)
	if mp.server_disconnected.is_connected(_on_mp_server_disconnected):
		mp.server_disconnected.disconnect(_on_mp_server_disconnected)


func _make_peer_record(pid: int, nick: String, team: String) -> Dictionary:
	return {
		"id": pid,
		"actor_id": actor_id_for_peer(pid),
		"name": nick,
		"team": team,
		"kills": 0,
		"deaths": 0,
		"hp": 100.0,
		"max_hp": 100.0,
		"alive": true,
		"ping_ms": 0,
	}


func _pick_balanced_team(exclude_peer_id: int = 0) -> String:
	var mode_str := str(room_settings.get("mode", "tdm")).to_lower()
	if mode_str == "ffa":
		return "ffa"
	var blue_cnt := 0
	var red_cnt := 0
	for pid in peers.keys():
		if int(pid) == exclude_peer_id:
			continue
		var t := str((peers[pid] as Dictionary).get("team", "blue"))
		if t == "red":
			red_cnt += 1
		else:
			blue_cnt += 1
	return "blue" if blue_cnt <= red_cnt else "red"


func _emit_network_status() -> void:
	if not is_inside_tree():
		return
	var ge := get_node_or_null("/root/GameEvents")
	if ge != null and ge.has_signal("network_status_changed"):
		ge.emit_signal("network_status_changed", get_role_name(), peers.size())


# ---------------------------------------------------------------------------
# MultiplayerAPI Connection Callbacks
# ---------------------------------------------------------------------------
func _on_mp_peer_connected(peer_id: int) -> void:
	if role != NetRole.HOST:
		return
	# Peer record is finalized upon rpc_register_client, create placeholder if needed
	if not peers.has(peer_id):
		peers[peer_id] = _make_peer_record(peer_id, "玩家_%d" % peer_id, _pick_balanced_team())
	_emit_network_status()


func _on_mp_peer_disconnected(peer_id: int) -> void:
	if role != NetRole.HOST:
		return
	if peers.has(peer_id):
		peers.erase(peer_id)
	_emit_network_status()
	peer_left.emit(peer_id)
	_broadcast_lobby_sync()


func _on_mp_connected_to_server() -> void:
	if role != NetRole.CLIENT:
		return
	connected_to_host.emit()
	rpc_register_client.rpc_id(1, local_nickname)
	rpc_ping.rpc_id(1, Time.get_ticks_msec())


func _on_mp_connection_failed() -> void:
	if role != NetRole.CLIENT:
		return
	leave_room(false)
	connection_failed.emit("连接房主超时或被拒绝，请检查IP与端口")


func _on_mp_server_disconnected() -> void:
	if role != NetRole.CLIENT:
		return
	leave_room(true, "房主已断开连接")


# ---------------------------------------------------------------------------
# UDP LAN Auto-Discovery (Port 7778, Dual-Window Safe)
# ---------------------------------------------------------------------------
func _start_lan_beacon() -> void:
	_stop_lan_beacon()
	_udp_beacon = PacketPeerUDP.new()
	_udp_beacon.set_broadcast_enabled(true)
	_beacon_accum = LAN_BEACON_INTERVAL_SEC # Send immediately on next frame


func _stop_lan_beacon() -> void:
	if _udp_beacon != null:
		_udp_beacon.close()
		_udp_beacon = null


func _send_lan_beacon() -> void:
	if _udp_beacon == null or role != NetRole.HOST:
		return
	var addrs := get_local_addresses()
	var payload := {
		"magic": LAN_BEACON_MAGIC,
		"room_id": _room_id,
		"room_name": str(room_settings.get("room_name", "中科大东区战局")),
		"host_name": str(room_settings.get("host_name", local_nickname)),
		"port": int(room_settings.get("port", DEFAULT_PORT)),
		"mode": str(room_settings.get("mode", "tdm")),
		"player_count": peers.size(),
		"max_players": int(room_settings.get("max_players", 8)),
		"bot_count": int(room_settings.get("bot_count", 6)),
		"in_match": bool(room_settings.get("in_match", false)),
		"ipv6": str(addrs.get("primary_ipv6", "")),
	}
	var raw: PackedByteArray = JSON.stringify(payload).to_utf8_buffer()

	# 1. Broadcast to LAN subnet
	_udp_beacon.set_dest_address("255.255.255.255", LAN_DISCOVERY_PORT)
	_udp_beacon.put_packet(raw)

	# 2. Loopback to 127.0.0.1 for zero-config dual-window local self-testing
	_udp_beacon.set_dest_address("127.0.0.1", LAN_DISCOVERY_PORT)
	_udp_beacon.put_packet(raw)


func start_lan_discovery() -> Error:
	stop_lan_discovery()
	_lan_rooms.clear()
	lan_discovery_port_busy = false
	var sock := PacketPeerUDP.new()
	var err := sock.bind(LAN_DISCOVERY_PORT, "0.0.0.0")
	if err != OK:
		sock.close()
		lan_discovery_active = false
		lan_discovery_port_busy = true
		lan_rooms_updated.emit([])
		return err
	_udp_listener = sock
	lan_discovery_active = true
	_lan_prune_accum = 0.0
	lan_rooms_updated.emit([])
	return OK


func stop_lan_discovery() -> void:
	lan_discovery_active = false
	lan_discovery_port_busy = false
	if _udp_listener != null:
		_udp_listener.close()
		_udp_listener = null
	_lan_rooms.clear()


func get_discovered_lan_rooms() -> Array:
	var out: Array = []
	for k in _lan_rooms.keys():
		out.append((_lan_rooms[k] as Dictionary).duplicate())
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a.get("room_name", "")) < str(b.get("room_name", ""))
	)
	return out


func _poll_lan_discovery(delta: float) -> void:
	if _udp_listener == null:
		return
	var changed := false
	var now_ms := Time.get_ticks_msec()
	var safety := 0
	while _udp_listener.get_available_packet_count() > 0 and safety < 32:
		safety += 1
		var pkt: PackedByteArray = _udp_listener.get_packet()
		var sender_ip: String = _udp_listener.get_packet_ip()
		if pkt.is_empty():
			continue
		var txt := pkt.get_string_from_utf8()
		var parsed: Variant = JSON.parse_string(txt)
		if not (parsed is Dictionary):
			continue
		var d: Dictionary = parsed as Dictionary
		if str(d.get("magic", "")) != LAN_BEACON_MAGIC:
			continue
		# Ignore our own beacon if we are hosting in the same process
		if role == NetRole.HOST and str(d.get("room_id", "")) == _room_id:
			continue
		var rport := int(d.get("port", DEFAULT_PORT))
		var rid_str := str(d.get("room_id", "")).strip_edges()
		var rkey := rid_str if rid_str != "" else ("%s:%d" % [sender_ip, rport])
		var chosen_ip := sender_ip
		if _lan_rooms.has(rkey):
			var prev_ip := str((_lan_rooms[rkey] as Dictionary).get("address", ""))
			# Prefer non-loopback LAN IP over 127.0.0.1 when merging dual-beacon packets for the same room_id!
			if sender_ip == "127.0.0.1" and prev_ip != "" and prev_ip != "127.0.0.1":
				chosen_ip = prev_ip
		var entry := {
			"address": chosen_ip,
			"port": rport,
			"ipv6": str(d.get("ipv6", "")),
			"room_id": rkey,
			"room_name": str(d.get("room_name", "校园房间")),
			"host_name": str(d.get("host_name", "房主")),
			"mode": str(d.get("mode", "tdm")),
			"player_count": int(d.get("player_count", 1)),
			"max_players": int(d.get("max_players", 8)),
			"bot_count": int(d.get("bot_count", 0)),
			"in_match": bool(d.get("in_match", false)),
			"last_seen_msec": now_ms,
		}
		if not _lan_rooms.has(rkey):
			changed = true
		else:
			var prev: Dictionary = _lan_rooms[rkey]
			if str(prev.get("address", "")) != chosen_ip or int(prev.get("player_count", -1)) != int(entry["player_count"]) or bool(prev.get("in_match", false)) != bool(entry["in_match"]) or str(prev.get("mode", "")) != str(entry["mode"]) or str(prev.get("room_name", "")) != str(entry["room_name"]):
				changed = true
		_lan_rooms[rkey] = entry

	_lan_prune_accum += delta
	if _lan_prune_accum >= 0.5:
		_lan_prune_accum = 0.0
		var to_erase: Array[String] = []
		for k in _lan_rooms.keys():
			if now_ms - int((_lan_rooms[k] as Dictionary).get("last_seen_msec", 0)) > LAN_ROOM_STALE_MSEC:
				to_erase.append(str(k))
		for ek in to_erase:
			_lan_rooms.erase(ek)
			changed = true

	if changed:
		lan_rooms_updated.emit(get_discovered_lan_rooms())


# ---------------------------------------------------------------------------
# Lobby Management & Host Match Control APIs + RPCs
# ---------------------------------------------------------------------------
func update_room_settings(partial: Dictionary) -> void:
	if role != NetRole.HOST:
		return
	var old_mode := str(room_settings.get("mode", "tdm")).to_lower()
	for k in partial.keys():
		room_settings[k] = partial[k]
	var new_mode := str(room_settings.get("mode", "tdm")).to_lower()
	if old_mode != new_mode:
		var idx := 0
		for pid in peers.keys():
			var p: Dictionary = peers[pid]
			p["team"] = "ffa" if new_mode == "ffa" else ("blue" if idx % 2 == 0 else "red")
			idx += 1
	_broadcast_lobby_sync()


func request_team_switch(target_team: String = "") -> void:
	if role == NetRole.HOST:
		_apply_team_switch(1, target_team)
	elif role == NetRole.CLIENT:
		rpc_request_team_switch.rpc_id(1, target_team)


func _apply_team_switch(peer_id: int, target_team: String) -> void:
	if role != NetRole.HOST or not peers.has(peer_id):
		return
	var mode_str := str(room_settings.get("mode", "tdm")).to_lower()
	if mode_str == "ffa":
		return
	var p: Dictionary = peers[peer_id]
	var cur := str(p.get("team", "blue"))
	var next_t := target_team.to_lower()
	if next_t != "blue" and next_t != "red":
		next_t = "red" if cur == "blue" else "blue"
	p["team"] = next_t
	_broadcast_lobby_sync()


func host_start_match(spawn_map: Dictionary = {}, match_seed: int = 0) -> void:
	if role != NetRole.HOST:
		return
	room_settings["in_match"] = true
	if match_seed == 0:
		match_seed = int(Time.get_unix_time_from_system()) & 0x7FFFFFFF
	room_settings["match_seed"] = match_seed
	_destruction_log.clear()
	_last_spawn_map = spawn_map.duplicate(true)
	for pid in peers.keys():
		var p: Dictionary = peers[pid]
		p["kills"] = 0
		p["deaths"] = 0
		p["hp"] = 100.0
		p["alive"] = true
	_broadcast_lobby_sync()
	if _has_connected_clients():
		rpc_host_start_match.rpc(room_settings.duplicate(true), _last_spawn_map, match_seed)
	net_match_started.emit(room_settings.duplicate(true), _last_spawn_map, match_seed)


func host_return_to_lobby() -> void:
	if role != NetRole.HOST:
		return
	room_settings["in_match"] = false
	_destruction_log.clear()
	_last_spawn_map.clear()
	_broadcast_lobby_sync()
	if _has_connected_clients():
		rpc_host_return_to_lobby.rpc()
	net_returned_to_lobby.emit()


func _broadcast_lobby_sync() -> void:
	if role != NetRole.HOST:
		return
	var p_copy := peers.duplicate(true)
	var s_copy := room_settings.duplicate(true)
	if _has_connected_clients():
		rpc_sync_lobby.rpc(p_copy, s_copy)
	lobby_updated.emit(p_copy, s_copy)


func _has_mp_peer() -> bool:
	var mp := _mp()
	return mp != null and mp.has_multiplayer_peer()


func _has_connected_clients() -> bool:
	var mp := _mp()
	return role == NetRole.HOST and mp != null and mp.has_multiplayer_peer() and mp.get_peers().size() > 0


@rpc("any_peer", "call_remote", "reliable", 0)
func rpc_register_client(nickname: String) -> void:
	if role != NetRole.HOST:
		return
	var sender_id := multiplayer.get_remote_sender_id()
	if sender_id <= 1:
		return
	var clean_name := nickname.strip_edges().left(20)
	if clean_name == "":
		clean_name = "科大战士_%d" % sender_id
	var was_in_match := bool(room_settings.get("in_match", false))
	var assigned_team := _pick_balanced_team(sender_id)
	var rec := _make_peer_record(sender_id, clean_name, assigned_team)
	peers[sender_id] = rec
	_emit_network_status()
	peer_joined.emit(sender_id, rec.duplicate(true))
	_broadcast_lobby_sync()

	# Mid-match late-join support: send current match start + batched destruction replay log!
	if was_in_match:
		var late_spawn_map := _last_spawn_map.duplicate(true)
		if _late_join_spawn_cb.is_valid():
			var sp: Variant = _late_join_spawn_cb.call(sender_id, assigned_team)
			if sp is Dictionary:
				late_spawn_map[sender_id] = sp
		elif not late_spawn_map.has(sender_id):
			late_spawn_map[sender_id] = {"pos": Vector3(0.0, 0.2, -32.0), "yaw": PI}
		_last_spawn_map[sender_id] = late_spawn_map[sender_id]
		rpc_host_start_match.rpc_id(sender_id, room_settings.duplicate(true), late_spawn_map, int(room_settings.get("match_seed", 19580922)))
		_send_destruction_replay_to_peer(sender_id)


@rpc("authority", "call_remote", "reliable", 0)
func rpc_sync_lobby(synced_peers: Dictionary, synced_settings: Dictionary) -> void:
	if role != NetRole.CLIENT:
		return
	var old_ids := peers.keys()
	peers = synced_peers.duplicate(true)
	room_settings = synced_settings.duplicate(true)
	_emit_network_status()
	for pid in peers.keys():
		if not old_ids.has(pid) and int(pid) != get_local_peer_id():
			peer_joined.emit(int(pid), (peers[pid] as Dictionary).duplicate(true))
	for oid in old_ids:
		if not peers.has(oid) and int(oid) != get_local_peer_id():
			peer_left.emit(int(oid))
	lobby_updated.emit(peers.duplicate(true), room_settings.duplicate(true))


@rpc("any_peer", "call_remote", "reliable", 0)
func rpc_request_team_switch(target_team: String) -> void:
	if role != NetRole.HOST:
		return
	var sender_id := multiplayer.get_remote_sender_id()
	if sender_id > 0:
		_apply_team_switch(sender_id, target_team)


@rpc("authority", "call_remote", "reliable", 0)
func rpc_host_start_match(settings: Dictionary, spawn_map: Dictionary, match_seed: int) -> void:
	if role != NetRole.CLIENT:
		return
	room_settings = settings.duplicate(true)
	room_settings["in_match"] = true
	room_settings["match_seed"] = match_seed
	net_match_started.emit(room_settings.duplicate(true), spawn_map.duplicate(true), match_seed)


@rpc("authority", "call_remote", "reliable", 0)
func rpc_host_return_to_lobby() -> void:
	if role != NetRole.CLIENT:
		return
	room_settings["in_match"] = false
	net_returned_to_lobby.emit()


# ---------------------------------------------------------------------------
# Real RTT Ping / Pong
# ---------------------------------------------------------------------------
@rpc("any_peer", "call_remote", "unreliable", 3)
func rpc_ping(client_sent_msec: int) -> void:
	if role != NetRole.HOST:
		return
	var sender_id := multiplayer.get_remote_sender_id()
	if sender_id > 1:
		rpc_pong.rpc_id(sender_id, client_sent_msec)


@rpc("authority", "call_remote", "unreliable", 3)
func rpc_pong(client_sent_msec: int) -> void:
	if role != NetRole.CLIENT:
		return
	local_ping_ms = clampi(Time.get_ticks_msec() - client_sent_msec, 0, 9999)
	_rpc_report_ping.rpc_id(1, local_ping_ms)


@rpc("any_peer", "call_remote", "unreliable", 3)
func _rpc_report_ping(rtt_ms: int) -> void:
	if role != NetRole.HOST:
		return
	var sender_id := multiplayer.get_remote_sender_id()
	if peers.has(sender_id):
		(peers[sender_id] as Dictionary)["ping_ms"] = clampi(rtt_ms, 0, 9999)


# ---------------------------------------------------------------------------
# Real-Time Player State Sync (30Hz, unreliable_ordered on channel 1)
# flags bitmask: bit0=crouch, bit1=sprint, bit2=ads, bit3=skill_equipped, bit4=alive, bit5=on_floor
# ---------------------------------------------------------------------------
func send_local_player_state(
	pos: Vector3,
	yaw: float,
	pitch: float,
	vel: Vector3,
	flags: int,
	weapon_idx: int,
	grapple_active: bool,
	grapple_target: Vector3
) -> void:
	var mp := _mp()
	if role == NetRole.OFFLINE or mp == null or not mp.has_multiplayer_peer():
		return
	var local_id := get_local_peer_id()
	if role == NetRole.HOST:
		if _has_connected_clients():
			_rpc_player_state.rpc(1, pos, yaw, pitch, vel, flags, weapon_idx, grapple_active, grapple_target)
	elif role == NetRole.CLIENT:
		if mp.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			_rpc_player_state.rpc_id(1, local_id, pos, yaw, pitch, vel, flags, weapon_idx, grapple_active, grapple_target)


@rpc("any_peer", "call_remote", "unreliable_ordered", 1)
func _rpc_player_state(
	peer_id: int,
	pos: Vector3,
	yaw: float,
	pitch: float,
	vel: Vector3,
	flags: int,
	weapon_idx: int,
	grapple_active: bool,
	grapple_target: Vector3
) -> void:
	if role == NetRole.OFFLINE:
		return
	var sender_id := multiplayer.get_remote_sender_id()
	var effective_id := sender_id if role == NetRole.HOST else peer_id
	if effective_id <= 0 or effective_id == get_local_peer_id():
		return

	var state := {
		"peer_id": effective_id,
		"pos": pos,
		"yaw": yaw,
		"pitch": pitch,
		"vel": vel,
		"flags": flags,
		"weapon_idx": weapon_idx,
		"grapple_active": grapple_active,
		"grapple_target": grapple_target,
		"recv_msec": Time.get_ticks_msec(),
	}
	remote_player_state_received.emit(effective_id, state)

	# Host relays client state to all OTHER connected clients
	if role == NetRole.HOST:
		for other_pid in multiplayer.get_peers():
			if other_pid != sender_id:
				_rpc_player_state.rpc_id(other_pid, effective_id, pos, yaw, pitch, vel, flags, weapon_idx, grapple_active, grapple_target)


# ---------------------------------------------------------------------------
# Bot Snapshots Sync (20Hz, Host -> Clients, unreliable_ordered on channel 2)
# Packs Dictionary snapshots into compact positional Arrays (~85B/bot vs ~450B/bot)
# so 1-12 bots always stay well below ENet's 1392-byte MTU (zero UDP fragmentation!).
# ---------------------------------------------------------------------------
func broadcast_bot_snapshots(snapshots: Array) -> void:
	if role != NetRole.HOST or not _has_connected_clients():
		return
	var packed: Array = []
	for raw_s in snapshots:
		if not (raw_s is Dictionary):
			continue
		var s: Dictionary = raw_s as Dictionary
		var bf: int = 0
		if bool(s.get("grounded", true)): bf |= 1
		if bool(s.get("aiming", false)): bf |= 2
		if bool(s.get("alive", true)): bf |= 4
		if bool(s.get("grappling", false)): bf |= 8
		var team_s := str(s.get("team", "red"))
		var team_i := 0 if team_s == "blue" else (2 if team_s == "ffa" else 1)
		var g_tgt: Vector3 = s.get("grapple_target", Vector3.ZERO)
		var row: Array = [
			str(s.get("id", "")),
			str(s.get("name", "")),
			team_i,
			s.get("pos", Vector3.ZERO),
			snappedf(float(s.get("yaw", 0.0)), 0.005),
			snappedf(float(s.get("pitch", 0.0)), 0.005),
			snappedf(float(s.get("speed", 0.0)), 0.05),
			s.get("vel", Vector3.ZERO),
			bf,
			snappedf(float(s.get("hp", 100.0)), 0.5),
			snappedf(float(s.get("max_hp", 100.0)), 0.5),
			int(s.get("kills", 0)),
			int(s.get("deaths", 0)),
		]
		if (bf & 8) != 0:
			row.append(g_tgt)
		packed.append(row)
	_rpc_bot_snapshots.rpc(packed)


@rpc("authority", "call_remote", "unreliable_ordered", 2)
func _rpc_bot_snapshots(packed_snapshots: Array) -> void:
	if role != NetRole.CLIENT:
		return
	var unpacked: Array = []
	for raw_row in packed_snapshots:
		if raw_row is Dictionary:
			unpacked.append(raw_row)
			continue
		if not (raw_row is Array):
			continue
		var r: Array = raw_row as Array
		if r.size() < 13:
			continue
		var bf: int = int(r[8])
		var team_i: int = int(r[2])
		var team_s := "blue" if team_i == 0 else ("ffa" if team_i == 2 else "red")
		unpacked.append({
			"id": str(r[0]),
			"name": str(r[1]),
			"team": team_s,
			"pos": r[3],
			"yaw": float(r[4]),
			"pitch": float(r[5]),
			"speed": float(r[6]),
			"vel": r[7],
			"grounded": (bf & 1) != 0,
			"aiming": (bf & 2) != 0,
			"alive": (bf & 4) != 0,
			"grappling": (bf & 8) != 0,
			"hp": float(r[9]),
			"max_hp": float(r[10]),
			"kills": int(r[11]),
			"deaths": int(r[12]),
			"grapple_target": r[13] if r.size() > 13 else Vector3.ZERO,
		})
	remote_bot_snapshots_received.emit(unpacked)


# ---------------------------------------------------------------------------
# Authoritative Combat Arbitration (Reliable on channel 0)
# ---------------------------------------------------------------------------
func request_damage(
	victim_actor_id: String,
	amount: float,
	weapon_id: String,
	hit_pos: Vector3,
	impulse: Vector3,
	is_headshot: bool
) -> void:
	if role == NetRole.OFFLINE:
		return
	if role == NetRole.HOST:
		net_damage_requested.emit(1, victim_actor_id, amount, weapon_id, hit_pos, impulse, is_headshot)
	elif role == NetRole.CLIENT and _has_mp_peer():
		_rpc_request_damage.rpc_id(1, victim_actor_id, amount, weapon_id, hit_pos, impulse, is_headshot)


@rpc("any_peer", "call_remote", "reliable", 0)
func _rpc_request_damage(
	victim_actor_id: String,
	amount: float,
	weapon_id: String,
	hit_pos: Vector3,
	impulse: Vector3,
	is_headshot: bool
) -> void:
	if role != NetRole.HOST:
		return
	var sender_id := multiplayer.get_remote_sender_id()
	if sender_id <= 0:
		return
	# Sanity clamp damage against bogus values while preserving headshots/explosions
	var safe_amt := clampf(amount, 0.0, 260.0)
	net_damage_requested.emit(sender_id, victim_actor_id, safe_amt, weapon_id, hit_pos, impulse, is_headshot)


func request_debris_crush(
	victim_actor_id: String,
	amount: float,
	attacker_id: String,
	attacker_name: String,
	hit_pos: Vector3,
	impulse: Vector3
) -> void:
	if role == NetRole.OFFLINE:
		return
	if role == NetRole.HOST:
		net_debris_crush_requested.emit(1, victim_actor_id, amount, attacker_id, attacker_name, hit_pos, impulse)
	elif role == NetRole.CLIENT and _has_mp_peer():
		_rpc_request_debris_crush.rpc_id(1, victim_actor_id, amount, attacker_id, attacker_name, hit_pos, impulse)


@rpc("any_peer", "call_remote", "reliable", 0)
func _rpc_request_debris_crush(
	victim_actor_id: String,
	amount: float,
	attacker_id: String,
	attacker_name: String,
	hit_pos: Vector3,
	impulse: Vector3
) -> void:
	if role != NetRole.HOST:
		return
	var sender_id := multiplayer.get_remote_sender_id()
	if sender_id <= 0:
		return
	var safe_amt := clampf(amount, 0.0, 180.0)
	net_debris_crush_requested.emit(sender_id, victim_actor_id, safe_amt, attacker_id, attacker_name, hit_pos, impulse)


func request_respawn() -> void:
	if role == NetRole.OFFLINE:
		return
	if role == NetRole.HOST:
		net_respawn_requested.emit(1)
	elif role == NetRole.CLIENT and _has_mp_peer():
		_rpc_request_respawn.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable", 0)
func _rpc_request_respawn() -> void:
	if role != NetRole.HOST:
		return
	var sender_id := multiplayer.get_remote_sender_id()
	if sender_id > 0:
		net_respawn_requested.emit(sender_id)


func broadcast_actor_damaged(
	victim_actor_id: String,
	amount: float,
	new_hp: float,
	max_hp: float,
	hit_pos: Vector3,
	attacker_id: String,
	attacker_name: String,
	weapon_id: String,
	is_headshot: bool
) -> void:
	if role != NetRole.HOST:
		return
	var vpid := peer_id_from_actor_id(victim_actor_id)
	if vpid > 0 and peers.has(vpid):
		var p: Dictionary = peers[vpid]
		p["hp"] = new_hp
		p["max_hp"] = max_hp
		p["alive"] = new_hp > 0.0
	if _has_connected_clients():
		_rpc_actor_damaged.rpc(victim_actor_id, amount, new_hp, max_hp, hit_pos, attacker_id, attacker_name, weapon_id, is_headshot)


@rpc("authority", "call_remote", "reliable", 0)
func _rpc_actor_damaged(
	victim_actor_id: String,
	amount: float,
	new_hp: float,
	max_hp: float,
	hit_pos: Vector3,
	attacker_id: String,
	attacker_name: String,
	weapon_id: String,
	is_headshot: bool
) -> void:
	if role != NetRole.CLIENT:
		return
	var vpid := peer_id_from_actor_id(victim_actor_id)
	if vpid > 0 and peers.has(vpid):
		var p: Dictionary = peers[vpid]
		p["hp"] = new_hp
		p["max_hp"] = max_hp
		p["alive"] = new_hp > 0.0
	net_actor_damaged_received.emit(victim_actor_id, amount, new_hp, max_hp, hit_pos, attacker_id, attacker_name, weapon_id, is_headshot)


func broadcast_actor_killed(
	victim_actor_id: String,
	victim_name: String,
	victim_team: int,
	killer_id: String,
	killer_name: String,
	killer_team: int,
	weapon_id: String,
	is_headshot: bool,
	is_debris_crush: bool
) -> void:
	if role != NetRole.HOST:
		return
	var vpid := peer_id_from_actor_id(victim_actor_id)
	if vpid > 0 and peers.has(vpid):
		var vp: Dictionary = peers[vpid]
		vp["deaths"] = int(vp.get("deaths", 0)) + 1
		vp["hp"] = 0.0
		vp["alive"] = false
	var kpid := peer_id_from_actor_id(killer_id)
	if kpid > 0 and kpid != vpid and peers.has(kpid):
		var kp: Dictionary = peers[kpid]
		kp["kills"] = int(kp.get("kills", 0)) + 1
	if _has_connected_clients():
		_rpc_actor_killed.rpc(victim_actor_id, victim_name, victim_team, killer_id, killer_name, killer_team, weapon_id, is_headshot, is_debris_crush)


@rpc("authority", "call_remote", "reliable", 0)
func _rpc_actor_killed(
	victim_actor_id: String,
	victim_name: String,
	victim_team: int,
	killer_id: String,
	killer_name: String,
	killer_team: int,
	weapon_id: String,
	is_headshot: bool,
	is_debris_crush: bool
) -> void:
	if role != NetRole.CLIENT:
		return
	var vpid := peer_id_from_actor_id(victim_actor_id)
	if vpid > 0 and peers.has(vpid):
		var vp: Dictionary = peers[vpid]
		vp["deaths"] = int(vp.get("deaths", 0)) + 1
		vp["hp"] = 0.0
		vp["alive"] = false
	var kpid := peer_id_from_actor_id(killer_id)
	if kpid > 0 and kpid != vpid and peers.has(kpid):
		var kp: Dictionary = peers[kpid]
		kp["kills"] = int(kp.get("kills", 0)) + 1
	net_actor_killed_received.emit(victim_actor_id, victim_name, victim_team, killer_id, killer_name, killer_team, weapon_id, is_headshot, is_debris_crush)


func broadcast_score_update(team_scores: Dictionary, leaderboard: Array, time_remaining: float) -> void:
	if role != NetRole.HOST or not _has_connected_clients():
		return
	_rpc_score_update.rpc(team_scores, leaderboard, time_remaining)


@rpc("authority", "call_remote", "reliable", 0)
func _rpc_score_update(team_scores: Dictionary, leaderboard: Array, time_remaining: float) -> void:
	if role != NetRole.CLIENT:
		return
	net_score_updated.emit(team_scores, leaderboard, time_remaining)


func broadcast_player_respawn(peer_id: int, pos: Vector3, yaw: float) -> void:
	if role != NetRole.HOST:
		return
	if peers.has(peer_id):
		var p: Dictionary = peers[peer_id]
		p["hp"] = float(p.get("max_hp", 100.0))
		p["alive"] = true
	_last_spawn_map[peer_id] = {"pos": pos, "yaw": yaw}
	if _has_connected_clients():
		_rpc_player_respawn.rpc(peer_id, pos, yaw)
	net_player_respawned.emit(peer_id, pos, yaw)


@rpc("authority", "call_remote", "reliable", 0)
func _rpc_player_respawn(peer_id: int, pos: Vector3, yaw: float) -> void:
	if role != NetRole.CLIENT:
		return
	if peers.has(peer_id):
		var p: Dictionary = peers[peer_id]
		p["hp"] = float(p.get("max_hp", 100.0))
		p["alive"] = true
	net_player_respawned.emit(peer_id, pos, yaw)


func broadcast_match_ended(winner_team: String, summary: Dictionary) -> void:
	if role != NetRole.HOST:
		return
	room_settings["in_match"] = false
	if _has_connected_clients():
		_rpc_match_ended.rpc(winner_team, summary)
	net_match_ended.emit(winner_team, summary)


@rpc("authority", "call_remote", "reliable", 0)
func _rpc_match_ended(winner_team: String, summary: Dictionary) -> void:
	if role != NetRole.CLIENT:
		return
	room_settings["in_match"] = false
	net_match_ended.emit(winner_team, summary)


# ---------------------------------------------------------------------------
# Visual & Projectile Action Broadcasts (Bullet Tracers & Magic Orbs)
# ---------------------------------------------------------------------------
func broadcast_bullet_vfx(
	shooter_id: String,
	muzzle: Vector3,
	hit_pos: Vector3,
	normal: Vector3,
	surface: String,
	weapon_id: String
) -> void:
	if role == NetRole.OFFLINE or not _has_mp_peer():
		return
	if role == NetRole.HOST:
		if _has_connected_clients():
			_rpc_bullet_vfx.rpc(shooter_id, muzzle, hit_pos, normal, surface, weapon_id)
	elif role == NetRole.CLIENT:
		_rpc_bullet_vfx.rpc_id(1, shooter_id, muzzle, hit_pos, normal, surface, weapon_id)


@rpc("any_peer", "call_remote", "unreliable", 0)
func _rpc_bullet_vfx(
	shooter_id: String,
	muzzle: Vector3,
	hit_pos: Vector3,
	normal: Vector3,
	surface: String,
	weapon_id: String
) -> void:
	if role == NetRole.OFFLINE:
		return
	var sender_id := multiplayer.get_remote_sender_id()
	net_bullet_vfx_received.emit(shooter_id, muzzle, hit_pos, normal, surface, weapon_id)
	if role == NetRole.HOST:
		for other_pid in multiplayer.get_peers():
			if other_pid != sender_id:
				_rpc_bullet_vfx.rpc_id(other_pid, shooter_id, muzzle, hit_pos, normal, surface, weapon_id)


func broadcast_magic_orb(
	origin: Vector3,
	dir: Vector3,
	owner_id: String,
	owner_name: String,
	team: String,
	orb_seed: int
) -> void:
	if role == NetRole.OFFLINE or not _has_mp_peer():
		return
	if role == NetRole.HOST:
		if _has_connected_clients():
			_rpc_magic_orb.rpc(origin, dir, owner_id, owner_name, team, orb_seed)
	elif role == NetRole.CLIENT:
		_rpc_magic_orb.rpc_id(1, origin, dir, owner_id, owner_name, team, orb_seed)


@rpc("any_peer", "call_remote", "reliable", 0)
func _rpc_magic_orb(
	origin: Vector3,
	dir: Vector3,
	owner_id: String,
	owner_name: String,
	team: String,
	orb_seed: int
) -> void:
	if role == NetRole.OFFLINE:
		return
	var sender_id := multiplayer.get_remote_sender_id()
	net_magic_orb_received.emit(origin, dir, owner_id, owner_name, team, orb_seed)
	if role == NetRole.HOST:
		for other_pid in multiplayer.get_peers():
			if other_pid != sender_id:
				_rpc_magic_orb.rpc_id(other_pid, origin, dir, owner_id, owner_name, team, orb_seed)


# ---------------------------------------------------------------------------
# Event-Driven Deterministic Destruction Sync + Late-Join _destruction_log
# ---------------------------------------------------------------------------
func clear_destruction_log() -> void:
	_destruction_log.clear()


func get_destruction_log_size() -> int:
	return _destruction_log.size()


func _record_destruction_event(evt: Dictionary) -> void:
	if role != NetRole.HOST:
		return
	if _destruction_log.size() >= MAX_DESTRUCTION_LOG:
		_destruction_log.remove_at(0)
	_destruction_log.append(evt)


func _send_destruction_replay_to_peer(peer_id: int) -> void:
	if role != NetRole.HOST or _destruction_log.is_empty():
		return
	var total := _destruction_log.size()
	var idx := 0
	while idx < total:
		var end_idx := mini(idx + DESTRUCTION_REPLAY_BATCH_SIZE, total)
		var batch: Array = _destruction_log.slice(idx, end_idx)
		rpc_replay_destruction_batch.rpc_id(peer_id, batch)
		idx = end_idx


@rpc("authority", "call_remote", "reliable", 0)
func rpc_replay_destruction_batch(events: Array) -> void:
	if role != NetRole.CLIENT:
		return
	net_destruction_replay_received.emit(events)


func broadcast_block_chip(
	panel_id: String,
	col: int,
	row: int,
	hit_pos: Vector3,
	hit_dir: Vector3,
	attacker_id: String,
	attacker_name: String,
	source: String
) -> void:
	if role == NetRole.OFFLINE or not _has_mp_peer():
		return
	if role == NetRole.HOST:
		_record_destruction_event({
			"type": "chip",
			"panel_id": panel_id,
			"col": col,
			"row": row,
			"hit_pos": hit_pos,
			"hit_dir": hit_dir,
			"attacker_id": attacker_id,
			"attacker_name": attacker_name,
			"source": source,
		})
		if _has_connected_clients():
			_rpc_block_chip.rpc(panel_id, col, row, hit_pos, hit_dir, attacker_id, attacker_name, source)
	elif role == NetRole.CLIENT:
		_rpc_block_chip.rpc_id(1, panel_id, col, row, hit_pos, hit_dir, attacker_id, attacker_name, source)


@rpc("any_peer", "call_remote", "reliable", 0)
func _rpc_block_chip(
	panel_id: String,
	col: int,
	row: int,
	hit_pos: Vector3,
	hit_dir: Vector3,
	attacker_id: String,
	attacker_name: String,
	source: String
) -> void:
	if role == NetRole.OFFLINE:
		return
	var sender_id := multiplayer.get_remote_sender_id()
	if role == NetRole.HOST:
		_record_destruction_event({
			"type": "chip",
			"panel_id": panel_id,
			"col": col,
			"row": row,
			"hit_pos": hit_pos,
			"hit_dir": hit_dir,
			"attacker_id": attacker_id,
			"attacker_name": attacker_name,
			"source": source,
		})
		net_block_chip_received.emit(panel_id, col, row, hit_pos, hit_dir, attacker_id, attacker_name, source)
		for other_pid in multiplayer.get_peers():
			if other_pid != sender_id:
				_rpc_block_chip.rpc_id(other_pid, panel_id, col, row, hit_pos, hit_dir, attacker_id, attacker_name, source)
	else:
		net_block_chip_received.emit(panel_id, col, row, hit_pos, hit_dir, attacker_id, attacker_name, source)


func broadcast_explosion(
	center: Vector3,
	radius: float,
	structural_dmg: float,
	attacker_id: String,
	attacker_name: String,
	rng_seed: int
) -> void:
	if role == NetRole.OFFLINE or not _has_mp_peer():
		return
	if role == NetRole.HOST:
		_record_destruction_event({
			"type": "explosion",
			"center": center,
			"radius": radius,
			"structural_dmg": structural_dmg,
			"attacker_id": attacker_id,
			"attacker_name": attacker_name,
			"rng_seed": rng_seed,
		})
		if _has_connected_clients():
			_rpc_explosion.rpc(center, radius, structural_dmg, attacker_id, attacker_name, rng_seed)
	elif role == NetRole.CLIENT:
		_rpc_explosion.rpc_id(1, center, radius, structural_dmg, attacker_id, attacker_name, rng_seed)


@rpc("any_peer", "call_remote", "reliable", 0)
func _rpc_explosion(
	center: Vector3,
	radius: float,
	structural_dmg: float,
	attacker_id: String,
	attacker_name: String,
	rng_seed: int
) -> void:
	if role == NetRole.OFFLINE:
		return
	var sender_id := multiplayer.get_remote_sender_id()
	if role == NetRole.HOST:
		_record_destruction_event({
			"type": "explosion",
			"center": center,
			"radius": radius,
			"structural_dmg": structural_dmg,
			"attacker_id": attacker_id,
			"attacker_name": attacker_name,
			"rng_seed": rng_seed,
		})
		net_explosion_received.emit(center, radius, structural_dmg, attacker_id, attacker_name, rng_seed)
		for other_pid in multiplayer.get_peers():
			if other_pid != sender_id:
				_rpc_explosion.rpc_id(other_pid, center, radius, structural_dmg, attacker_id, attacker_name, rng_seed)
	else:
		net_explosion_received.emit(center, radius, structural_dmg, attacker_id, attacker_name, rng_seed)


func broadcast_wing_collapse(
	wing_id: String,
	collapse_dir: Vector3,
	attacker_id: String,
	attacker_name: String,
	rng_seed: int
) -> void:
	if role == NetRole.OFFLINE or not _has_mp_peer():
		return
	if role == NetRole.HOST:
		_record_destruction_event({
			"type": "collapse",
			"wing_id": wing_id,
			"collapse_dir": collapse_dir,
			"attacker_id": attacker_id,
			"attacker_name": attacker_name,
			"rng_seed": rng_seed,
		})
		if _has_connected_clients():
			_rpc_wing_collapse.rpc(wing_id, collapse_dir, attacker_id, attacker_name, rng_seed)
	elif role == NetRole.CLIENT:
		_rpc_wing_collapse.rpc_id(1, wing_id, collapse_dir, attacker_id, attacker_name, rng_seed)


@rpc("any_peer", "call_remote", "reliable", 0)
func _rpc_wing_collapse(
	wing_id: String,
	collapse_dir: Vector3,
	attacker_id: String,
	attacker_name: String,
	rng_seed: int
) -> void:
	if role == NetRole.OFFLINE:
		return
	var sender_id := multiplayer.get_remote_sender_id()
	if role == NetRole.HOST:
		_record_destruction_event({
			"type": "collapse",
			"wing_id": wing_id,
			"collapse_dir": collapse_dir,
			"attacker_id": attacker_id,
			"attacker_name": attacker_name,
			"rng_seed": rng_seed,
		})
		net_wing_collapse_received.emit(wing_id, collapse_dir, attacker_id, attacker_name, rng_seed)
		for other_pid in multiplayer.get_peers():
			if other_pid != sender_id:
				_rpc_wing_collapse.rpc_id(other_pid, wing_id, collapse_dir, attacker_id, attacker_name, rng_seed)
	else:
		net_wing_collapse_received.emit(wing_id, collapse_dir, attacker_id, attacker_name, rng_seed)


func broadcast_tree_fell(
	tree_id: String,
	hit_dir: Vector3,
	attacker_id: String,
	attacker_name: String
) -> void:
	if role == NetRole.OFFLINE or not _has_mp_peer():
		return
	if role == NetRole.HOST:
		_record_destruction_event({
			"type": "tree",
			"tree_id": tree_id,
			"hit_dir": hit_dir,
			"attacker_id": attacker_id,
			"attacker_name": attacker_name,
		})
		if _has_connected_clients():
			_rpc_tree_fell.rpc(tree_id, hit_dir, attacker_id, attacker_name)
	elif role == NetRole.CLIENT:
		_rpc_tree_fell.rpc_id(1, tree_id, hit_dir, attacker_id, attacker_name)


@rpc("any_peer", "call_remote", "reliable", 0)
func _rpc_tree_fell(
	tree_id: String,
	hit_dir: Vector3,
	attacker_id: String,
	attacker_name: String
) -> void:
	if role == NetRole.OFFLINE:
		return
	var sender_id := multiplayer.get_remote_sender_id()
	if role == NetRole.HOST:
		_record_destruction_event({
			"type": "tree",
			"tree_id": tree_id,
			"hit_dir": hit_dir,
			"attacker_id": attacker_id,
			"attacker_name": attacker_name,
		})
		net_tree_fell_received.emit(tree_id, hit_dir, attacker_id, attacker_name)
		for other_pid in multiplayer.get_peers():
			if other_pid != sender_id:
				_rpc_tree_fell.rpc_id(other_pid, tree_id, hit_dir, attacker_id, attacker_name)
	else:
		net_tree_fell_received.emit(tree_id, hit_dir, attacker_id, attacker_name)

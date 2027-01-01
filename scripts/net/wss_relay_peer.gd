class_name WssRelayMultiplayerPeer
extends MultiplayerPeerExtension
## Pure-GDScript Port-443 WSS Cloud Relay MultiplayerPeer for USTC: BREACH (Godot 4.8)
## Tunnels ALL Godot SceneMultiplayer RPCs transparently over standard TLS Port 443 WebSockets,
## completely bypassing Chinese university campus AP Isolation, Symmetric NAT, CGNAT,
## UDP blocking, and Windows Public Firewall restrictions!
##
## Binary Wire Protocol (over WebSocket binary frames):
##   0x01 HELLO       : [0x01, peer_id(u32 BE), is_host(u8)]
##   0x02 PEER_JOINED : [0x02, peer_id(u32 BE)]
##   0x03 PEER_LEFT   : [0x03, peer_id(u32 BE)]
##   0x04 PING        : [0x04]
##   0x05 PONG        : [0x05]
##   0x10 DATA        : [0x10, src_peer(u32 BE), dst_peer(i32 BE), channel(u8), mode(u8), payload...]

const MSG_HELLO: int = 0x01
const MSG_PEER_JOINED: int = 0x02
const MSG_PEER_LEFT: int = 0x03
const MSG_PING: int = 0x04
const MSG_PONG: int = 0x05
const MSG_DATA: int = 0x10

const MAX_PACKET_BYTES: int = 65536
const MAX_RX_QUEUE: int = 512
const KEEPALIVE_INTERVAL_MS: int = 15000
const CONNECT_TIMEOUT_MS: int = 8000

var _ws: WebSocketPeer = null
var _is_server_role: bool = false
var _unique_id: int = 0
var _connection_status: MultiplayerPeer.ConnectionStatus = MultiplayerPeer.CONNECTION_DISCONNECTED
var _target_peer: int = 0
var _transfer_channel: int = 0
var _transfer_mode: MultiplayerPeer.TransferMode = MultiplayerPeer.TRANSFER_MODE_RELIABLE
var _refuse_new: bool = false
var _hello_sent: bool = false
var _last_ping_ms: int = 0
var _connect_start_ms: int = 0
var _keepalive_interval_ms: int = KEEPALIVE_INTERVAL_MS
var _connected_peers: Dictionary = {} # peer_id (int) -> true
var _rx_queue: Array[Dictionary] = [] # {peer: int, channel: int, mode: TransferMode, data: PackedByteArray}
var _relay_url: String = ""
var _room_token: String = ""


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _ws != null:
		_close()


func apply_wave3_config(cfg: Dictionary) -> void:
	var ka_sec := clampf(float(cfg.get("campus_keepalive_sec", 15.0)), 5.0, 60.0)
	_keepalive_interval_ms = int(ka_sec * 1000.0)


func create_host(relay_base_url: String, room_token: String) -> Error:
	_close()
	var full_url := _build_room_ws_url(relay_base_url, room_token)
	if full_url == "":
		return ERR_INVALID_PARAMETER
	_relay_url = relay_base_url.strip_edges()
	_room_token = room_token.strip_edges()
	_is_server_role = true
	_unique_id = 1
	_connection_status = MultiplayerPeer.CONNECTION_CONNECTING
	_hello_sent = false
	_connected_peers.clear()
	_rx_queue.clear()

	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 1048576
	_ws.outbound_buffer_size = 1048576
	var err := _ws.connect_to_url(full_url)
	if err != OK:
		_close()
		return err
	_last_ping_ms = Time.get_ticks_msec()
	_connect_start_ms = _last_ping_ms
	return OK


func create_client(relay_base_url: String, room_token: String) -> Error:
	_close()
	var full_url := _build_room_ws_url(relay_base_url, room_token)
	if full_url == "":
		return ERR_INVALID_PARAMETER
	_relay_url = relay_base_url.strip_edges()
	_room_token = room_token.strip_edges()
	_is_server_role = false
	_unique_id = _generate_client_peer_id()
	_connection_status = MultiplayerPeer.CONNECTION_CONNECTING
	_hello_sent = false
	_connected_peers.clear()
	_rx_queue.clear()

	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 1048576
	_ws.outbound_buffer_size = 1048576
	var err := _ws.connect_to_url(full_url)
	if err != OK:
		_close()
		return err
	_last_ping_ms = Time.get_ticks_msec()
	_connect_start_ms = _last_ping_ms
	return OK


func get_relay_url() -> String:
	return _relay_url


func get_room_token() -> String:
	return _room_token


static func _build_room_ws_url(base_url: String, room_token: String) -> String:
	var clean_base := base_url.strip_edges().rstrip("/")
	var clean_tok := room_token.strip_edges()
	if clean_base == "" or clean_tok == "":
		return ""
	if not (clean_base.begins_with("ws://") or clean_base.begins_with("wss://")):
		if clean_base.begins_with("https://"):
			clean_base = "wss://" + clean_base.substr(8)
		elif clean_base.begins_with("http://"):
			clean_base = "ws://" + clean_base.substr(7)
		else:
			clean_base = "wss://" + clean_base
	if clean_base.contains("?"):
		return "%s&room=%s" % [clean_base, clean_tok.uri_encode()]
	return "%s/room/%s" % [clean_base, clean_tok.uri_encode()]


static func _generate_client_peer_id() -> int:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return rng.randi_range(2, 2147483000)


# ---------------------------------------------------------------------------
# MultiplayerPeerExtension Virtual Overrides
# ---------------------------------------------------------------------------
func _get_connection_status() -> MultiplayerPeer.ConnectionStatus:
	return _connection_status


func _get_unique_id() -> int:
	return _unique_id


func _get_max_packet_size() -> int:
	return MAX_PACKET_BYTES


func _is_server() -> bool:
	return _is_server_role


func _is_server_relay_supported() -> bool:
	return true


func _is_refusing_new_connections() -> bool:
	return _refuse_new


func _set_refuse_new_connections(p_enable: bool) -> void:
	_refuse_new = p_enable


func _set_target_peer(p_peer: int) -> void:
	_target_peer = p_peer


func _set_transfer_channel(p_channel: int) -> void:
	_transfer_channel = clampi(p_channel, 0, 255)


func _get_transfer_channel() -> int:
	return _transfer_channel


func _set_transfer_mode(p_mode: MultiplayerPeer.TransferMode) -> void:
	_transfer_mode = p_mode


func _get_transfer_mode() -> MultiplayerPeer.TransferMode:
	return _transfer_mode


func _get_available_packet_count() -> int:
	return _rx_queue.size()


func _get_packet_peer() -> int:
	if _rx_queue.is_empty():
		return 0
	return int(_rx_queue[0]["peer"])


func _get_packet_channel() -> int:
	if _rx_queue.is_empty():
		return 0
	return int(_rx_queue[0]["channel"])


func _get_packet_mode() -> MultiplayerPeer.TransferMode:
	if _rx_queue.is_empty():
		return MultiplayerPeer.TRANSFER_MODE_RELIABLE
	return int(_rx_queue[0]["mode"]) as MultiplayerPeer.TransferMode


func _get_packet_script() -> PackedByteArray:
	if _rx_queue.is_empty():
		return PackedByteArray()
	var item: Dictionary = _rx_queue.pop_front()
	return item["data"] as PackedByteArray


func _put_packet_script(p_buffer: PackedByteArray) -> Error:
	if _ws == null or _connection_status != MultiplayerPeer.CONNECTION_CONNECTED:
		return ERR_UNCONFIGURED
	if _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return ERR_CONNECTION_ERROR
	var dst: int = _target_peer
	if not _is_server_role and dst == 0:
		dst = 1
	var frame := _encode_data_frame(_unique_id, dst, _transfer_channel, int(_transfer_mode), p_buffer)
	return _ws.send(frame, WebSocketPeer.WRITE_MODE_BINARY)


func _disconnect_peer(p_peer: int, _p_force: bool) -> void:
	if _connected_peers.has(p_peer):
		_connected_peers.erase(p_peer)
		peer_disconnected.emit(p_peer)


func _close() -> void:
	var prev_peers := _connected_peers.keys()
	_connected_peers.clear()
	_rx_queue.clear()
	_hello_sent = false
	if _ws != null:
		_ws.close()
		_ws = null
	var was_active := (_connection_status != MultiplayerPeer.CONNECTION_DISCONNECTED)
	_connection_status = MultiplayerPeer.CONNECTION_DISCONNECTED
	if was_active:
		for pid in prev_peers:
			peer_disconnected.emit(int(pid))


func _poll() -> void:
	if _ws == null or _connection_status == MultiplayerPeer.CONNECTION_DISCONNECTED:
		return
	_ws.poll()
	var st := _ws.get_ready_state()

	if st == WebSocketPeer.STATE_CLOSING or st == WebSocketPeer.STATE_CLOSED:
		_close()
		return

	if st == WebSocketPeer.STATE_CONNECTING:
		if _connect_start_ms > 0 and Time.get_ticks_msec() - _connect_start_ms >= CONNECT_TIMEOUT_MS:
			_close()
		return

	if st != WebSocketPeer.STATE_OPEN:
		return

	if not _hello_sent:
		_hello_sent = true
		_ws.send(_encode_hello(_unique_id, _is_server_role), WebSocketPeer.WRITE_MODE_BINARY)
		if _is_server_role:
			_connection_status = MultiplayerPeer.CONNECTION_CONNECTED

	var now_ms := Time.get_ticks_msec()
	if now_ms - _last_ping_ms >= _keepalive_interval_ms:
		_last_ping_ms = now_ms
		_ws.send(PackedByteArray([MSG_PING]), WebSocketPeer.WRITE_MODE_BINARY)

	var safety := 0
	while _ws != null and _ws.get_available_packet_count() > 0 and safety < 128:
		safety += 1
		var pkt: PackedByteArray = _ws.get_packet()
		if pkt.is_empty():
			continue
		_handle_relay_frame(pkt)


# ---------------------------------------------------------------------------
# Binary Frame Codec
# ---------------------------------------------------------------------------
func _handle_relay_frame(buf: PackedByteArray) -> void:
	var mtype: int = int(buf[0])
	match mtype:
		MSG_PING:
			if _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
				_ws.send(PackedByteArray([MSG_PONG]), WebSocketPeer.WRITE_MODE_BINARY)
		MSG_PONG:
			pass
		MSG_PEER_JOINED:
			if buf.size() < 5:
				return
			var pid: int = _read_u32_be(buf, 1)
			if pid <= 0 or pid == _unique_id:
				return
			if _is_server_role:
				if _refuse_new:
					return
				if not _connected_peers.has(pid):
					_connected_peers[pid] = true
					peer_connected.emit(pid)
			else:
				if pid == 1:
					var was_connecting := (_connection_status != MultiplayerPeer.CONNECTION_CONNECTED)
					_connection_status = MultiplayerPeer.CONNECTION_CONNECTED
					if not _connected_peers.has(1):
						_connected_peers[1] = true
					if was_connecting:
						peer_connected.emit(1)
		MSG_PEER_LEFT:
			if buf.size() < 5:
				return
			var lpid: int = _read_u32_be(buf, 1)
			if lpid == 1 and not _is_server_role:
				_close()
				return
			if _connected_peers.has(lpid):
				_connected_peers.erase(lpid)
				peer_disconnected.emit(lpid)
		MSG_DATA:
			if buf.size() < 11:
				return
			var src_peer: int = _read_u32_be(buf, 1)
			var dst_peer: int = _read_i32_be(buf, 5)
			var ch: int = int(buf[9])
			var md: int = clampi(int(buf[10]), 0, 2)
			if src_peer <= 0 or src_peer == _unique_id:
				return
			if dst_peer > 0 and dst_peer != _unique_id:
				return
			if dst_peer < 0 and (-dst_peer) == _unique_id:
				return
			if not _is_server_role and _connection_status != MultiplayerPeer.CONNECTION_CONNECTED and src_peer == 1:
				_connection_status = MultiplayerPeer.CONNECTION_CONNECTED
				if not _connected_peers.has(1):
					_connected_peers[1] = true
					peer_connected.emit(1)
			if _is_server_role and not _connected_peers.has(src_peer) and not _refuse_new:
				_connected_peers[src_peer] = true
				peer_connected.emit(src_peer)
			var payload: PackedByteArray = buf.slice(11)
			if _rx_queue.size() >= MAX_RX_QUEUE:
				_rx_queue.pop_front()
			_rx_queue.append({
				"peer": src_peer,
				"channel": ch,
				"mode": md,
				"data": payload,
			})


static func _encode_hello(peer_id: int, is_host: bool) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(6)
	out[0] = MSG_HELLO
	_write_u32_be(out, 1, peer_id)
	out[5] = 1 if is_host else 0
	return out


static func _encode_data_frame(src_peer: int, dst_peer: int, channel: int, mode: int, payload: PackedByteArray) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(11 + payload.size())
	out[0] = MSG_DATA
	_write_u32_be(out, 1, src_peer)
	_write_u32_be(out, 5, dst_peer & 0xFFFFFFFF)
	out[9] = channel & 0xFF
	out[10] = mode & 0xFF
	for i in range(payload.size()):
		out[11 + i] = payload[i]
	return out


static func _write_u32_be(buf: PackedByteArray, off: int, val: int) -> void:
	buf[off] = (val >> 24) & 0xFF
	buf[off + 1] = (val >> 16) & 0xFF
	buf[off + 2] = (val >> 8) & 0xFF
	buf[off + 3] = val & 0xFF


static func _read_u32_be(buf: PackedByteArray, off: int) -> int:
	return (int(buf[off]) << 24) | (int(buf[off + 1]) << 16) | (int(buf[off + 2]) << 8) | int(buf[off + 3])


static func _read_i32_be(buf: PackedByteArray, off: int) -> int:
	var u: int = _read_u32_be(buf, off)
	if (u & 0x80000000) != 0:
		return u - 0x100000000
	return u

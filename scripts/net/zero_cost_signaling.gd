class_name ZeroCostSignaling
extends Node
## Pluggable Zero-Cost Rendezvous Signaling for USTC: BREACH
## Transports (tried automatically without any developer-owned server):
##   1. Mock / Local UDP Relay (deterministic offline QA & unit testing)
##   2. MQTT 3.1.1 over WSS to free public brokers (broker.emqx.io:8084, broker.hivemq.com:8884)
##   3. HTTPRequest fallback via https://ntfy.sh/<sha256_topic>
## Strict validation: payload <= 512B, valid JSON {type, room_token, client_nonce, pub_ipv4, pub_port},
## port in 1024..65535, matching room_token, and bounded nonce deduplication.

const MAX_PAYLOAD_BYTES: int = 512
const MIN_SIGNAL_PORT: int = 1024
const MAX_SIGNAL_PORT: int = 65535
const NONCE_RING_CAP: int = 64

const WSS_BROKERS: Array[String] = [
	"wss://broker.emqx.io:8084/mqtt",
	"wss://broker.hivemq.com:8884/mqtt",
]
const NTFY_BASE_URL: String = "https://ntfy.sh/"
const WSS_CONNECT_TIMEOUT_SEC: float = 2.5
const NTFY_POLL_INTERVAL_SEC: float = 0.85
const NTFY_BURST_POLL_SEC: float = 0.45
const NTFY_IDLE_POLL_SEC: float = 1.20
const NTFY_BURST_WINDOW_SEC: float = 6.0
const NETWORK_CFG_JSON_PATH: String = "res://data/network_config.json"

signal punch_signal_received(msg: Dictionary)
signal signaling_ready(transport_name: String)
signal signaling_error(reason: String)

var _active: bool = false
var _room_token: String = ""
var _mqtt_topic: String = ""
var _ntfy_topic: String = ""
var _transport_mode: String = "none" # "mock" | "udp_relay" | "wss_mqtt" | "ntfy"

# Mock & Local UDP Relay Hooks (for automated cross-NAT QA)
var _mock_send_cb: Callable = Callable()
var _udp_relay_sock: PacketPeerUDP = null
var _udp_relay_dest_host: String = ""
var _udp_relay_dest_port: int = 0

# WSS MQTT 3.1.1 State
var _ws: WebSocketPeer = null
var _ws_broker_idx: int = 0
var _ws_mqtt_connected: bool = false
var _ws_subscribed: bool = false
var _ws_connect_elapsed: float = 0.0
var _ws_ping_accum: float = 0.0
var _ws_packet_id: int = 1
var _pending_publishes: Array[PackedByteArray] = []

# HTTPRequest ntfy.sh Fallback State
var _http_pub: HTTPRequest = null
var _http_poll: HTTPRequest = null
var _ntfy_poll_accum: float = 0.0
var _ntfy_poll_busy: bool = false
var _ntfy_pub_busy: bool = false
var _ntfy_pub_queue: Array[PackedByteArray] = []
var _ntfy_burst_poll_sec: float = NTFY_BURST_POLL_SEC
var _ntfy_idle_poll_sec: float = NTFY_IDLE_POLL_SEC
var _ntfy_burst_window_sec: float = NTFY_BURST_WINDOW_SEC
var _ntfy_burst_remaining_sec: float = 0.0
var _ntfy_base_urls: Array[String] = [NTFY_BASE_URL]
var _ntfy_url_idx: int = 0
var _ntfy_fail_streak: int = 0

# Bounded deduplication ring
var _seen_nonces: Array[String] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_reload_network_config()


func _exit_tree() -> void:
	stop()
	clear_mock_transport()


func _reload_network_config() -> void:
	if not FileAccess.file_exists(NETWORK_CFG_JSON_PATH):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(NETWORK_CFG_JSON_PATH))
	if parsed is Dictionary:
		apply_wave3_config(parsed as Dictionary)


func apply_wave3_config(cfg: Dictionary) -> void:
	_ntfy_burst_poll_sec = clampf(float(cfg.get("ntfy_burst_poll_sec", NTFY_BURST_POLL_SEC)), 0.2, 2.0)
	_ntfy_idle_poll_sec = clampf(float(cfg.get("ntfy_idle_poll_sec", NTFY_IDLE_POLL_SEC)), _ntfy_burst_poll_sec, 5.0)
	_ntfy_burst_window_sec = clampf(float(cfg.get("ntfy_burst_window_sec", NTFY_BURST_WINDOW_SEC)), 1.5, 20.0)
	var raw_urls: Variant = cfg.get("signaling_ntfy_base_urls", [])
	if raw_urls is Array and not (raw_urls as Array).is_empty():
		var cleaned: Array[String] = []
		for u in (raw_urls as Array):
			var s := str(u).strip_edges()
			if s != "":
				if not s.ends_with("/"):
					s += "/"
				if not cleaned.has(s):
					cleaned.append(s)
		if not cleaned.is_empty():
			_ntfy_base_urls = cleaned
			_ntfy_url_idx = clampi(_ntfy_url_idx, 0, _ntfy_base_urls.size() - 1)


func trigger_burst_polling(duration_sec: float = -1.0) -> void:
	var dur := duration_sec if duration_sec > 0.0 else _ntfy_burst_window_sec
	_ntfy_burst_remaining_sec = maxf(_ntfy_burst_remaining_sec, dur)


func is_burst_polling() -> bool:
	return _ntfy_burst_remaining_sec > 0.0


func get_ntfy_poll_interval() -> float:
	return _ntfy_burst_poll_sec if _ntfy_burst_remaining_sec > 0.0 else _ntfy_idle_poll_sec


func _process(delta: float) -> void:
	if not _active:
		return

	if _transport_mode == "udp_relay" and _udp_relay_sock != null:
		_poll_udp_relay()
		return

	if _transport_mode == "wss_mqtt" and _ws != null:
		_poll_wss_mqtt(delta)
		return

	if _transport_mode == "ntfy":
		if _ntfy_burst_remaining_sec > 0.0:
			_ntfy_burst_remaining_sec = maxf(0.0, _ntfy_burst_remaining_sec - delta)
		var target_interval := get_ntfy_poll_interval()
		_ntfy_poll_accum += delta
		if _ntfy_poll_accum >= target_interval and not _ntfy_poll_busy:
			_ntfy_poll_accum = 0.0
			_start_ntfy_poll()
		if not _ntfy_pub_busy and not _ntfy_pub_queue.is_empty():
			var next_raw: PackedByteArray = _ntfy_pub_queue.pop_front()
			_send_ntfy_publish(next_raw)


# ---------------------------------------------------------------------------
# Topic & Strict Payload Validation Helpers
# ---------------------------------------------------------------------------
static func derive_topic_hash(room_token: String) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(("ustc_breach:" + room_token.strip_edges()).to_utf8_buffer())
	return ctx.finish().hex_encode()


static func derive_mqtt_topic(room_token: String) -> String:
	var clean := room_token.strip_edges()
	var h := derive_topic_hash(clean).left(12)
	return "ustc_breach/%s_%s" % [clean, h]


static func derive_ntfy_topic(room_token: String) -> String:
	return "ustc_breach_" + derive_topic_hash(room_token).left(24)


static func is_valid_ipv4_string(ip: String) -> bool:
	var parts := ip.strip_edges().split(".")
	if parts.size() != 4:
		return false
	for p in parts:
		if not p.is_valid_int():
			return false
		var v := p.to_int()
		if v < 0 or v > 255:
			return false
	return true


static func is_valid_global_ipv6_string(ip: String) -> bool:
	var s := ip.strip_edges()
	if s.length() < 3 or s.length() > 45:
		return false
	if not s.contains(":"):
		return false
	var low := s.to_lower()
	if low == "::" or low == "::1" or low.begins_with("fe80:") or low.begins_with("ff"):
		return false
	for i in range(s.length()):
		var c := s.unicode_at(i)
		var ok := (c >= 48 and c <= 57) or (c >= 65 and c <= 70) or (c >= 97 and c <= 102) or c == 58 or c == 46
		if not ok:
			return false
	return true


static func build_punch_payload(
	msg_type: String,
	room_token: String,
	client_nonce: String,
	pub_ipv4: String,
	pub_port: int,
	pub_ipv6: String = "",
	v6_port: int = 0
) -> PackedByteArray:
	var obj := {
		"type": msg_type,
		"room_token": room_token,
		"client_nonce": client_nonce,
		"pub_ipv4": pub_ipv4,
		"pub_port": pub_port,
	}
	if pub_ipv6.strip_edges() != "" and v6_port >= MIN_SIGNAL_PORT and v6_port <= MAX_SIGNAL_PORT:
		obj["pub_ipv6"] = pub_ipv6.strip_edges()
		obj["v6_port"] = v6_port
	return JSON.stringify(obj).to_utf8_buffer()


static func _is_valid_utf8(raw: PackedByteArray) -> bool:
	var n := raw.size()
	var i := 0
	while i < n:
		var b := int(raw[i])
		if b <= 0x7F:
			i += 1
		elif b >= 0xC2 and b <= 0xDF:
			if i + 1 >= n or (int(raw[i + 1]) & 0xC0) != 0x80:
				return false
			i += 2
		elif b >= 0xE0 and b <= 0xEF:
			if i + 2 >= n:
				return false
			var b1 := int(raw[i + 1])
			var b2 := int(raw[i + 2])
			if (b1 & 0xC0) != 0x80 or (b2 & 0xC0) != 0x80:
				return false
			if (b == 0xE0 and b1 < 0xA0) or (b == 0xED and b1 > 0x9F):
				return false
			i += 3
		elif b >= 0xF0 and b <= 0xF4:
			if i + 3 >= n:
				return false
			var b1 := int(raw[i + 1])
			var b2 := int(raw[i + 2])
			var b3 := int(raw[i + 3])
			if (b1 & 0xC0) != 0x80 or (b2 & 0xC0) != 0x80 or (b3 & 0xC0) != 0x80:
				return false
			if (b == 0xF0 and b1 < 0x90) or (b == 0xF4 and b1 > 0x8F):
				return false
			i += 4
		else:
			return false
	return true


static func validate_signal_payload(raw_bytes: PackedByteArray, expected_room_token: String) -> Dictionary:
	var fail := {"ok": false, "error": "", "data": {}}
	if raw_bytes.is_empty():
		fail["error"] = "empty_payload"
		return fail
	if raw_bytes.size() > MAX_PAYLOAD_BYTES:
		fail["error"] = "payload_too_large"
		return fail
	if not _is_valid_utf8(raw_bytes):
		fail["error"] = "invalid_utf8"
		return fail

	var txt := raw_bytes.get_string_from_utf8()
	if txt == "":
		fail["error"] = "invalid_utf8"
		return fail
	var j := JSON.new()
	if j.parse(txt) != OK or not (j.data is Dictionary):
		fail["error"] = "invalid_json"
		return fail
	var d := j.data as Dictionary

	var msg_type := str(d.get("type", "")).strip_edges()
	if msg_type != "punch_req" and msg_type != "punch_ack":
		fail["error"] = "invalid_type"
		return fail

	var token := str(d.get("room_token", "")).strip_edges()
	if token == "" or token != expected_room_token.strip_edges():
		fail["error"] = "room_token_mismatch"
		return fail

	var nonce := str(d.get("client_nonce", "")).strip_edges()
	if nonce == "" or nonce.length() > 64:
		fail["error"] = "invalid_nonce"
		return fail

	var ip := str(d.get("pub_ipv4", "")).strip_edges()
	var raw_port: Variant = d.get("pub_port", 0)
	var port: int = int(raw_port) if (raw_port is int or raw_port is float) else 0
	var has_valid_v4: bool = (is_valid_ipv4_string(ip) and ip != "0.0.0.0" and port >= MIN_SIGNAL_PORT and port <= MAX_SIGNAL_PORT)

	var ip6 := str(d.get("pub_ipv6", "")).strip_edges()
	var raw_v6_port: Variant = d.get("v6_port", 0)
	var v6_port: int = int(raw_v6_port) if (raw_v6_port is int or raw_v6_port is float) else 0
	var has_valid_v6: bool = (is_valid_global_ipv6_string(ip6) and v6_port >= MIN_SIGNAL_PORT and v6_port <= MAX_SIGNAL_PORT)

	if not has_valid_v4 and not has_valid_v6:
		fail["error"] = "invalid_ipv4" if ip != "" else "no_valid_endpoint"
		return fail
	if ip != "" and not has_valid_v4:
		# Reject malformed IPv4 when caller explicitly provided one without valid IPv6
		if not has_valid_v6:
			fail["error"] = "invalid_ipv4"
			return fail
		ip = ""
		port = 0
	if not has_valid_v6:
		ip6 = ""
		v6_port = 0

	return {
		"ok": true,
		"error": "",
		"data": {
			"type": msg_type,
			"room_token": token,
			"client_nonce": nonce,
			"pub_ipv4": ip,
			"pub_port": port,
			"pub_ipv6": ip6,
			"v6_port": v6_port,
		},
	}


# ---------------------------------------------------------------------------
# Injectable Mock / Local UDP Relay Hooks (Deterministic Cross-NAT QA)
# ---------------------------------------------------------------------------
func set_mock_transport(send_cb: Callable) -> void:
	_mock_send_cb = send_cb


func clear_mock_transport() -> void:
	_mock_send_cb = Callable()
	if _udp_relay_sock != null:
		_udp_relay_sock.close()
		_udp_relay_sock = null
	_udp_relay_dest_host = ""
	_udp_relay_dest_port = 0


func set_udp_relay_transport(listen_port: int, dest_host: String, dest_port: int) -> Error:
	clear_mock_transport()
	var sock := PacketPeerUDP.new()
	var err := sock.bind(clampi(listen_port, 0, 65535), "127.0.0.1")
	if err != OK:
		sock.close()
		return err
	_udp_relay_sock = sock
	_udp_relay_dest_host = dest_host
	_udp_relay_dest_port = clampi(dest_port, 1, 65535)
	return OK


func inject_mock_message(raw_bytes: PackedByteArray) -> void:
	_handle_incoming_payload(raw_bytes)


# ---------------------------------------------------------------------------
# Public Lifecycle API
# ---------------------------------------------------------------------------
func start_room(room_token: String, prefer_http_only: bool = false) -> void:
	stop()
	var clean_token := room_token.strip_edges()
	if clean_token == "":
		return
	_room_token = clean_token
	_mqtt_topic = derive_mqtt_topic(clean_token)
	_ntfy_topic = derive_ntfy_topic(clean_token)
	_seen_nonces.clear()
	_active = true

	if _mock_send_cb.is_valid():
		_transport_mode = "mock"
		signaling_ready.emit("mock")
		return

	if _udp_relay_sock != null:
		_transport_mode = "udp_relay"
		signaling_ready.emit("udp_relay")
		return

	# On Chinese university campus networks, non-standard ports (8084/8884) are frequently blocked
	# while standard HTTPS Port 443 (ntfy.sh) sails right through! Always prefer Port-443 ntfy first
	# instead of wasting 7 seconds timing out on blocked 8084/8884 MQTT ports!
	var _unused_http_only := prefer_http_only
	_switch_to_ntfy()


func stop() -> void:
	_active = false
	_room_token = ""
	_mqtt_topic = ""
	_ntfy_topic = ""
	_transport_mode = "none"
	_ws_mqtt_connected = false
	_ws_subscribed = false
	_ws_connect_elapsed = 0.0
	_ws_ping_accum = 0.0
	_pending_publishes.clear()
	_ntfy_pub_queue.clear()
	_ntfy_poll_busy = false
	_ntfy_pub_busy = false
	_ntfy_burst_remaining_sec = 0.0
	_ntfy_fail_streak = 0
	_seen_nonces.clear()

	if _ws != null:
		_ws.close()
		_ws = null

	if is_instance_valid(_http_poll):
		_http_poll.cancel_request()
		if _http_poll.get_parent() == self:
			remove_child(_http_poll)
		_http_poll.queue_free()
	_http_poll = null

	if is_instance_valid(_http_pub):
		_http_pub.cancel_request()
		if _http_pub.get_parent() == self:
			remove_child(_http_pub)
		_http_pub.queue_free()
	_http_pub = null


func publish_punch_signal(
	msg_type: String,
	client_nonce: String,
	pub_ipv4: String,
	pub_port: int,
	pub_ipv6: String = "",
	v6_port: int = 0
) -> bool:
	if not _active or _room_token == "":
		return false
	var raw := build_punch_payload(msg_type, _room_token, client_nonce, pub_ipv4, pub_port, pub_ipv6, v6_port)
	var check := validate_signal_payload(raw, _room_token)
	if not bool(check.get("ok", false)):
		return false

	if _transport_mode == "mock" and _mock_send_cb.is_valid():
		_mock_send_cb.call(raw)
		return true

	if _transport_mode == "udp_relay" and _udp_relay_sock != null:
		_udp_relay_sock.set_dest_address(_udp_relay_dest_host, _udp_relay_dest_port)
		_udp_relay_sock.put_packet(raw)
		return true

	if _transport_mode == "wss_mqtt":
		if _ws != null and _ws_mqtt_connected and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
			_ws.send(mqtt_build_publish(_mqtt_topic, raw), WebSocketPeer.WRITE_MODE_BINARY)
		else:
			if _pending_publishes.size() < 8:
				_pending_publishes.append(raw)
		return true

	if _transport_mode == "ntfy":
		trigger_burst_polling()
		if _ntfy_pub_busy:
			if _ntfy_pub_queue.size() < 8:
				_ntfy_pub_queue.append(raw)
		else:
			_send_ntfy_publish(raw)
		return true

	return false


func _handle_incoming_payload(raw_bytes: PackedByteArray) -> void:
	if not _active or _room_token == "":
		return
	var res := validate_signal_payload(raw_bytes, _room_token)
	if not bool(res.get("ok", false)):
		return
	var data: Dictionary = res["data"] as Dictionary
	var dedup_key := "%s:%s" % [str(data["type"]), str(data["client_nonce"])]
	if _seen_nonces.has(dedup_key):
		return
	if _seen_nonces.size() >= NONCE_RING_CAP:
		_seen_nonces.remove_at(0)
	_seen_nonces.append(dedup_key)
	trigger_burst_polling()
	punch_signal_received.emit(data)


# ---------------------------------------------------------------------------
# Local UDP Relay Polling
# ---------------------------------------------------------------------------
func _poll_udp_relay() -> void:
	if _udp_relay_sock == null:
		return
	var safety := 0
	while _udp_relay_sock.get_available_packet_count() > 0 and safety < 16:
		safety += 1
		var pkt: PackedByteArray = _udp_relay_sock.get_packet()
		_handle_incoming_payload(pkt)


# ---------------------------------------------------------------------------
# MQTT 3.1.1 over WSS Transport
# ---------------------------------------------------------------------------
func _connect_next_wss_broker() -> void:
	if _ws != null:
		_ws.close()
		_ws = null
	if _ws_broker_idx >= WSS_BROKERS.size():
		_switch_to_ntfy()
		return

	_transport_mode = "wss_mqtt"
	_ws_mqtt_connected = false
	_ws_subscribed = false
	_ws_connect_elapsed = 0.0
	_ws_ping_accum = 0.0

	var url := WSS_BROKERS[_ws_broker_idx]
	_ws = WebSocketPeer.new()
	_ws.supported_protocols = PackedStringArray(["mqtt"])
	var err := _ws.connect_to_url(url)
	if err != OK:
		_ws_broker_idx += 1
		_connect_next_wss_broker()


func _poll_wss_mqtt(delta: float) -> void:
	if _ws == null:
		return
	_ws.poll()
	var st := _ws.get_ready_state()

	if st == WebSocketPeer.STATE_CONNECTING:
		_ws_connect_elapsed += delta
		if _ws_connect_elapsed >= WSS_CONNECT_TIMEOUT_SEC:
			_ws_broker_idx += 1
			_connect_next_wss_broker()
		return

	if st == WebSocketPeer.STATE_CLOSING or st == WebSocketPeer.STATE_CLOSED:
		_ws_broker_idx += 1
		_connect_next_wss_broker()
		return

	if st != WebSocketPeer.STATE_OPEN:
		return

	if not _ws_mqtt_connected:
		# Send MQTT CONNECT immediately on WebSocket open
		var cid := "ustc_%d_%d" % [OS.get_process_id(), Time.get_ticks_msec() % 100000]
		_ws.send(mqtt_build_connect(cid), WebSocketPeer.WRITE_MODE_BINARY)
		_ws_mqtt_connected = true
		_ws_connect_elapsed = 0.0

	while _ws.get_available_packet_count() > 0:
		var pkt: PackedByteArray = _ws.get_packet()
		_process_mqtt_packets(pkt)

	if not _ws_subscribed:
		_ws_connect_elapsed += delta
		if _ws_connect_elapsed >= WSS_CONNECT_TIMEOUT_SEC:
			_ws_broker_idx += 1
			_connect_next_wss_broker()
		return

	_ws_ping_accum += delta
	if _ws_ping_accum >= 20.0:
		_ws_ping_accum = 0.0
		_ws.send(PackedByteArray([0xC0, 0x00]), WebSocketPeer.WRITE_MODE_BINARY)


func _process_mqtt_packets(buf: PackedByteArray) -> void:
	var off: int = 0
	while off + 2 <= buf.size():
		var header_byte: int = int(buf[off])
		var pkt_type: int = (header_byte >> 4) & 0x0F
		var rl := _mqtt_decode_remaining_length(buf, off + 1)
		var rem_len: int = int(rl["value"])
		var len_bytes: int = int(rl["bytes"])
		if rem_len < 0 or off + 1 + len_bytes + rem_len > buf.size():
			break
		var body_start: int = off + 1 + len_bytes
		var body_end: int = body_start + rem_len

		if pkt_type == 2: # CONNACK
			if rem_len >= 2 and int(buf[body_start + 1]) == 0:
				_ws_packet_id = (_ws_packet_id + 1) & 0xFFFF
				if _ws_packet_id == 0:
					_ws_packet_id = 1
				_ws.send(mqtt_build_subscribe(_ws_packet_id, _mqtt_topic), WebSocketPeer.WRITE_MODE_BINARY)
		elif pkt_type == 9: # SUBACK
			_ws_subscribed = true
			signaling_ready.emit("wss_mqtt")
			while not _pending_publishes.is_empty():
				var pending_raw: PackedByteArray = _pending_publishes.pop_front()
				_ws.send(mqtt_build_publish(_mqtt_topic, pending_raw), WebSocketPeer.WRITE_MODE_BINARY)
		elif pkt_type == 3: # PUBLISH
			if body_start + 2 <= body_end:
				var topic_len: int = (int(buf[body_start]) << 8) | int(buf[body_start + 1])
				var qos: int = (header_byte >> 1) & 0x03
				var payload_off: int = body_start + 2 + topic_len + (2 if qos > 0 else 0)
				if payload_off <= body_end:
					var payload := buf.slice(payload_off, body_end)
					_handle_incoming_payload(payload)
		off = body_end


# ---------------------------------------------------------------------------
# HTTPRequest ntfy.sh Fallback Transport
# ---------------------------------------------------------------------------
func _active_ntfy_base_url() -> String:
	if _ntfy_base_urls.is_empty():
		return NTFY_BASE_URL
	return _ntfy_base_urls[clampi(_ntfy_url_idx, 0, _ntfy_base_urls.size() - 1)]


func _switch_to_ntfy() -> void:
	if _ws != null:
		_ws.close()
		_ws = null
	_transport_mode = "ntfy"
	_ntfy_poll_accum = _ntfy_burst_poll_sec # Poll immediately
	if not _pending_publishes.is_empty():
		_ntfy_pub_queue.append_array(_pending_publishes)
		_pending_publishes.clear()

	if _http_poll == null:
		_http_poll = HTTPRequest.new()
		_http_poll.timeout = 4.0
		_http_poll.request_completed.connect(_on_ntfy_poll_completed)
		add_child(_http_poll)
	if _http_pub == null:
		_http_pub = HTTPRequest.new()
		_http_pub.timeout = 4.0
		_http_pub.request_completed.connect(_on_ntfy_pub_completed)
		add_child(_http_pub)

	signaling_ready.emit("ntfy")


func _start_ntfy_poll() -> void:
	if not _active or not is_instance_valid(_http_poll) or _ntfy_topic == "":
		return
	_ntfy_poll_busy = true
	var url := "%s%s/json?poll=1&since=30s" % [_active_ntfy_base_url(), _ntfy_topic]
	var err := _http_poll.request(url)
	if err != OK:
		_ntfy_poll_busy = false


func _on_ntfy_poll_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_ntfy_poll_busy = false
	if not _active or result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		_ntfy_fail_streak += 1
		if _ntfy_fail_streak >= 3 and _ntfy_base_urls.size() > 1:
			_ntfy_fail_streak = 0
			_ntfy_url_idx = (_ntfy_url_idx + 1) % _ntfy_base_urls.size()
		return
	_ntfy_fail_streak = 0
	if body.is_empty() or not _is_valid_utf8(body):
		return
	var text := body.get_string_from_utf8()
	if text == "":
		return
	for line in text.split("\n", false):
		var clean_line := line.strip_edges()
		if clean_line == "":
			continue
		var j := JSON.new()
		if j.parse(clean_line) != OK or not (j.data is Dictionary):
			continue
		var entry := j.data as Dictionary
		if str(entry.get("event", "")) != "message":
			continue
		var msg_str := str(entry.get("message", ""))
		if msg_str != "":
			_handle_incoming_payload(msg_str.to_utf8_buffer())


func _send_ntfy_publish(raw: PackedByteArray) -> void:
	if not _active or not is_instance_valid(_http_pub) or _ntfy_topic == "":
		return
	_ntfy_pub_busy = true
	var url := "%s%s" % [_active_ntfy_base_url(), _ntfy_topic]
	var headers := PackedStringArray(["Content-Type: text/plain; charset=utf-8"])
	var err := _http_pub.request(url, headers, HTTPClient.METHOD_POST, raw.get_string_from_utf8())
	if err != OK:
		_ntfy_pub_busy = false


func _on_ntfy_pub_completed(_result: int, _response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	_ntfy_pub_busy = false


# ---------------------------------------------------------------------------
# Minimal MQTT 3.1.1 Binary Codec (Unit-Testable Static Helpers)
# ---------------------------------------------------------------------------
static func _mqtt_encode_remaining_length(length: int) -> PackedByteArray:
	var out := PackedByteArray()
	var x: int = maxi(length, 0)
	while true:
		var encoded_byte: int = x % 128
		x = int(x / 128)
		if x > 0:
			encoded_byte |= 128
		out.append(encoded_byte)
		if x <= 0:
			break
	return out


static func _mqtt_decode_remaining_length(buf: PackedByteArray, offset: int) -> Dictionary:
	var multiplier: int = 1
	var value: int = 0
	var count: int = 0
	while offset + count < buf.size() and count < 4:
		var encoded_byte: int = int(buf[offset + count])
		value += (encoded_byte & 127) * multiplier
		count += 1
		if (encoded_byte & 128) == 0:
			return {"value": value, "bytes": count}
		multiplier *= 128
	return {"value": -1, "bytes": 0}


static func _mqtt_encode_string(s: String) -> PackedByteArray:
	var utf := s.to_utf8_buffer()
	var out := PackedByteArray()
	out.append((utf.size() >> 8) & 0xFF)
	out.append(utf.size() & 0xFF)
	out.append_array(utf)
	return out


static func mqtt_build_connect(client_id: String, keepalive_sec: int = 30) -> PackedByteArray:
	var var_hdr := PackedByteArray([
		0x00, 0x04, 0x4D, 0x51, 0x54, 0x54, # "MQTT"
		0x04,                               # Protocol level 4 (3.1.1)
		0x02,                               # Clean session
		(keepalive_sec >> 8) & 0xFF,
		keepalive_sec & 0xFF,
	])
	var payload := _mqtt_encode_string(client_id)
	var body := PackedByteArray()
	body.append_array(var_hdr)
	body.append_array(payload)
	var pkt := PackedByteArray([0x10])
	pkt.append_array(_mqtt_encode_remaining_length(body.size()))
	pkt.append_array(body)
	return pkt


static func mqtt_build_subscribe(packet_id: int, topic: String) -> PackedByteArray:
	var body := PackedByteArray([
		(packet_id >> 8) & 0xFF,
		packet_id & 0xFF,
	])
	body.append_array(_mqtt_encode_string(topic))
	body.append(0x00) # QoS 0
	var pkt := PackedByteArray([0x82])
	pkt.append_array(_mqtt_encode_remaining_length(body.size()))
	pkt.append_array(body)
	return pkt


static func mqtt_build_publish(topic: String, payload: PackedByteArray) -> PackedByteArray:
	var body := _mqtt_encode_string(topic)
	body.append_array(payload)
	var pkt := PackedByteArray([0x30])
	pkt.append_array(_mqtt_encode_remaining_length(body.size()))
	pkt.append_array(body)
	return pkt

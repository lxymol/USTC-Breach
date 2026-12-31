class_name LobbyPanel
extends VBoxContainer
## Modern Tactical Multiplayer Room Creator, LAN Radar Browser & Live Squad Roster
## Matte Gunmetal + Tactical Slate + Cobalt/Cyan Technical Frames + Squad Roster + Ping Signal
## Supports Room Code v2 (USTC2-), Virtual-LAN (EasyTier/Tailscale), NAT/IPv6 diagnostics,
## and bidirectional PlayerProfile nickname sync + live active-lobby rename.

const _Kit := preload("res://scripts/ui/aaa_ui_kit.gd")
const _PlayerProfileScript := preload("res://scripts/core/player_profile.gd")

signal multiplayer_match_start_requested(settings: Dictionary)
signal multiplayer_leave_requested()
signal lobby_status_changed(status_text: String)
signal lobby_active_state_changed(is_active_lobby: bool)

var _active_tab: String = "host" # "host" | "join"
var _cjk_font: Font = null

# Host Setup State
var _host_mode: String = "tdm"
var _host_max_players: int = 8
var _host_bot_count: int = 4
var _host_target_score: int = 25
var _host_transport_mode: String = "direct" # "direct" (IPv6 punch / LAN / STUN) | "relay" (Port-443 WSS)

var _host_mode_btns: Dictionary = {}
var _host_maxp_btns: Dictionary = {}
var _host_bots_btns: Dictionary = {}
var _host_target_btns: Dictionary = {}
var _host_transport_btns: Dictionary = {}

# Sub-views
var _host_setup_view: VBoxContainer = null
var _join_browser_view: VBoxContainer = null
var _active_lobby_view: VBoxContainer = null

# Host Setup Widgets
var _host_nick_edit: LineEdit = null
var _host_room_edit: LineEdit = null
var _host_port_edit: LineEdit = null
var _ipv4_value_label: Label = null
var _ipv4_copy_btn: _Kit.KineticButton = null
var _ipv6_row: HBoxContainer = null
var _ipv6_value_label: Label = null
var _ipv6_copy_btn: _Kit.KineticButton = null
var _host_vlan_row: HBoxContainer = null
var _host_vlan_label: Label = null
var _host_vlan_copy_btn: _Kit.KineticButton = null
var _host_relay_row: HBoxContainer = null
var _host_relay_edit: LineEdit = null
var _host_nat_label: Label = null
var _host_status_label: Label = null

# Join Browser Widgets
var _join_nick_edit: LineEdit = null
var _lan_list_box: VBoxContainer = null
var _lan_empty_label: Label = null
var _join_addr_edit: LineEdit = null
var _join_port_edit: LineEdit = null
var _join_diag_label: Label = null
var _join_status_label: Label = null
var _join_connect_btn: _Kit.KineticButton = null

# Active Lobby Widgets (Host & Client)
var _lobby_header_label: Label = null
var _lobby_sub_label: Label = null
var _lobby_nick_edit: LineEdit = null
var _lobby_rename_btn: _Kit.KineticButton = null
var _lobby_addr_strip: VBoxContainer = null
var _lobby_ipv4_label: Label = null
var _lobby_ipv4_copy: _Kit.KineticButton = null
var _lobby_ipv6_row: HBoxContainer = null
var _lobby_ipv6_label: Label = null
var _lobby_ipv6_copy: _Kit.KineticButton = null
var _lobby_vlan_row: HBoxContainer = null
var _lobby_vlan_label: Label = null
var _lobby_vlan_copy: _Kit.KineticButton = null
var _lobby_nat_label: Label = null
var _lobby_room_code_btn: _Kit.KineticButton = null
var _roster_box: VBoxContainer = null
var _lobby_wait_label: Label = null
var _lobby_switch_team_btn: _Kit.KineticButton = null
var _lobby_start_btn: _Kit.KineticButton = null
var _lobby_leave_btn: _Kit.KineticButton = null

var _copy_feedback_timer: float = 0.0
var _cached_ipv4: String = "127.0.0.1"
var _cached_ipv6: String = ""
var _cached_vlan_ip: String = ""
var _cached_vlan_name: String = ""
var _cached_nat_summary: String = ""
var _cached_room_code: String = ""
var _active_lobby_port: int = 7777
var _net_connected: bool = false
var _events_connected: bool = false
var _was_active_lobby: bool = false


func _get_net() -> Node:
	return get_node_or_null("/root/NetworkManager")


func _get_profile() -> Node:
	return get_node_or_null("/root/PlayerProfile")


func _get_events() -> Node:
	return get_node_or_null("/root/GameEvents")


func _resolve_default_nick() -> String:
	var prof := _get_profile()
	if prof != null and prof.has_method("get_nickname"):
		return str(prof.call("get_nickname"))
	var nm := _get_net()
	if nm != null:
		var ln := str(nm.get("local_nickname")).strip_edges()
		if ln != "":
			return ln
	return _PlayerProfileScript.DEFAULT_NICKNAME


func _ready() -> void:
	add_theme_constant_override("separation", 9)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var al := get_node_or_null("/root/AssetLibrary")
	_cjk_font = al.call("get_cjk_font") as Font if al != null else ThemeDB.fallback_font
	_build_ui()
	_sync_nick_fields(_resolve_default_nick())
	_connect_net_signals()
	_connect_event_signals()
	refresh_local_addresses()
	sync_view_from_network()


func _exit_tree() -> void:
	_disconnect_net_signals()
	_disconnect_event_signals()
	var nm := _get_net()
	if nm != null and nm.has_method("stop_lan_discovery"):
		nm.call("stop_lan_discovery")


func _process(delta: float) -> void:
	if _copy_feedback_timer > 0.0:
		_copy_feedback_timer = maxf(_copy_feedback_timer - delta, 0.0)
		if _copy_feedback_timer <= 0.0:
			if _ipv4_copy_btn != null:
				_ipv4_copy_btn.set_label("复制")
			if _ipv6_copy_btn != null:
				_ipv6_copy_btn.set_label("复制")
			if _host_vlan_copy_btn != null:
				_host_vlan_copy_btn.set_label("复制")
			if _lobby_ipv4_copy != null:
				_lobby_ipv4_copy.set_label("复制 IPv4")
			if _lobby_ipv6_copy != null:
				_lobby_ipv6_copy.set_label("复制 IPv6")
			if _lobby_vlan_copy != null:
				_lobby_vlan_copy.set_label("复制虚拟网")
			if _lobby_room_code_btn != null:
				_lobby_room_code_btn.set_label(_default_room_code_btn_label())
	if _lobby_wait_label != null and _lobby_wait_label.visible:
		var pulse := 0.70 + 0.30 * sin(Time.get_ticks_msec() * 0.005)
		_lobby_wait_label.modulate.a = pulse


# ---------------------------------------------------------------------------
# Public API (100% Preserved for GameHUD, main.gd & QA)
# ---------------------------------------------------------------------------
func set_active_tab(tab_key: String) -> void:
	var normalized := "join" if tab_key == "join" else "host"
	_active_tab = normalized
	refresh_local_addresses()
	var nm := _get_net()
	if nm != null and nm.has_method("is_eos_available") and bool(nm.call("is_eos_available")):
		if nm.has_method("prewarm_eos_async"):
			nm.call("prewarm_eos_async")
	var is_mp := nm != null and bool(nm.call("is_multiplayer"))
	if not is_mp:
		if _active_tab == "join":
			_start_lan_scan()
		else:
			_stop_lan_scan()
	sync_view_from_network()


func stop_discovery_if_running() -> void:
	_stop_lan_scan()


func refresh_local_addresses() -> void:
	var setup_port := _read_port(_host_port_edit, 7777)
	var lobby_port := _get_effective_host_port()
	var nm := _get_net()
	_cached_vlan_ip = ""
	_cached_vlan_name = ""
	_cached_nat_summary = ""
	if nm != null and nm.has_method("get_local_addresses"):
		var addrs: Variant = nm.call("get_local_addresses")
		if addrs is Dictionary:
			var d := addrs as Dictionary
			_cached_ipv4 = str(d.get("primary_ipv4", "127.0.0.1"))
			_cached_ipv6 = str(d.get("primary_ipv6", ""))
			_cached_vlan_ip = str(d.get("virtual_lan_ipv4", ""))
			_cached_vlan_name = str(d.get("virtual_lan_name", ""))
	_cached_room_code = _get_current_room_code()
	_cached_nat_summary = _build_nat_diagnostic_summary(nm)

	if _ipv4_value_label != null:
		_ipv4_value_label.text = "%s:%d" % [_cached_ipv4, setup_port]
	if _ipv6_row != null and _ipv6_value_label != null:
		if _cached_ipv6 != "":
			_ipv6_row.visible = true
			_ipv6_value_label.text = "[%s]:%d" % [_cached_ipv6, setup_port]
		else:
			_ipv6_row.visible = false
	if _host_vlan_row != null and _host_vlan_label != null:
		if _cached_vlan_ip != "":
			_host_vlan_row.visible = true
			var vtag := _cached_vlan_name if _cached_vlan_name != "" else "Virtual-LAN"
			_host_vlan_label.text = "%s:%d (%s 已就绪)" % [_cached_vlan_ip, setup_port, vtag]
		else:
			_host_vlan_row.visible = false
	if _host_nat_label != null:
		_host_nat_label.text = _cached_nat_summary

	if _lobby_ipv4_label != null:
		_lobby_ipv4_label.text = "%s:%d" % [_cached_ipv4, lobby_port]
	if _lobby_ipv6_row != null and _lobby_ipv6_label != null:
		if _cached_ipv6 != "":
			_lobby_ipv6_row.visible = true
			_lobby_ipv6_label.text = "[%s]:%d" % [_cached_ipv6, lobby_port]
		else:
			_lobby_ipv6_row.visible = false
	if _lobby_ipv6_copy != null:
		_lobby_ipv6_copy.visible = _cached_ipv6 != ""
	if _lobby_vlan_row != null and _lobby_vlan_label != null:
		if _cached_vlan_ip != "":
			_lobby_vlan_row.visible = true
			var lvtag := _cached_vlan_name if _cached_vlan_name != "" else "Virtual-LAN"
			_lobby_vlan_label.text = "%s:%d (%s)" % [_cached_vlan_ip, lobby_port, lvtag]
		else:
			_lobby_vlan_row.visible = false
	if _lobby_nat_label != null:
		_lobby_nat_label.text = _cached_nat_summary
	if _join_diag_label != null:
		_join_diag_label.text = _cached_nat_summary
	if _lobby_room_code_btn != null and _copy_feedback_timer <= 0.0:
		_lobby_room_code_btn.set_label(_default_room_code_btn_label())


func _build_nat_diagnostic_summary(nm: Node) -> String:
	var parts: Array[String] = []
	if nm != null and nm.has_method("get_nat_status"):
		var ns_v: Variant = nm.call("get_nat_status")
		if ns_v is Dictionary:
			var ns := ns_v as Dictionary
			var upnp_ok := bool(ns.get("upnp_ok", false))
			var nat_type := str(ns.get("nat_type", "unknown")).to_lower()
			var pub_v4 := str(ns.get("pub_ipv4", ""))
			var pub_p := int(ns.get("pub_port", 0))
			if bool(ns.get("eos_mode", false)):
				parts.append("Epic EOS 全球中继已在线（免登免配）")
			elif bool(ns.get("relay_mode", false)):
				parts.append("443 云中继防屏蔽已在线")
			elif bool(ns.get("eos_ready", false)):
				parts.append("Epic EOS 全球节点就绪（匿名免登）")
			elif bool(ns.get("eos_available", false)):
				parts.append("Epic EOS 全球节点可用（开房即连）")
			elif upnp_ok and pub_v4 != "":
				parts.append("UPnP 已映射 (%s:%d)" % [pub_v4, pub_p])
			elif nat_type == "cone" and pub_v4 != "":
				parts.append("STUN Cone NAT 打洞就绪 (%s:%d)" % [pub_v4, pub_p])
			elif nat_type == "symmetric":
				parts.append("对称型 NAT (推荐 IPv6 双向打洞或 443 云中继)")
			elif pub_v4 != "":
				parts.append("STUN 公网 %s:%d" % [pub_v4, pub_p])
	if _cached_vlan_ip != "":
		var vname := _cached_vlan_name if _cached_vlan_name != "" else "EasyTier/Tailscale"
		parts.append("虚拟局域网 %s 在线" % vname)
	if _cached_ipv6 != "":
		parts.append("校园网 IPv6 双向打洞就绪")
	elif nm != null and nm.has_method("is_campus_cgnat_network") and bool(nm.call("is_campus_cgnat_network")):
		parts.append("校园网仅 IPv4 · 推荐 443 云中继或 EasyTier")
	if parts.is_empty():
		return "同路由自动搜房 · 跨校/同寝校园网支持 IPv6 双向打洞 (USTC2) / 443 云中继 (USTC3)"
	return " · ".join(parts)


func sync_view_from_network() -> void:
	var nm := _get_net()
	var is_host := nm != null and bool(nm.call("is_host"))
	var is_client := nm != null and bool(nm.call("is_client"))
	var active_now := is_host or is_client

	if active_now:
		_host_setup_view.visible = false
		_join_browser_view.visible = false
		_active_lobby_view.visible = true
		var p_dict: Dictionary = nm.get("peers") as Dictionary if nm.get("peers") is Dictionary else {}
		var s_dict: Dictionary = nm.get("room_settings") as Dictionary if nm.get("room_settings") is Dictionary else {}
		_populate_active_lobby(p_dict, s_dict, is_host)
	else:
		_active_lobby_view.visible = false
		_host_setup_view.visible = (_active_tab == "host")
		_join_browser_view.visible = (_active_tab == "join")

	if active_now != _was_active_lobby:
		_was_active_lobby = active_now
		lobby_active_state_changed.emit(active_now)


func get_host_form_settings() -> Dictionary:
	var fallback_nick := _resolve_default_nick()
	var raw_nick := _host_nick_edit.text if _host_nick_edit != null else fallback_nick
	var nick := _PlayerProfileScript.sanitize_nickname(raw_nick)
	if raw_nick.strip_edges() == "":
		nick = fallback_nick
	var rname := _host_room_edit.text.strip_edges() if _host_room_edit != null else "中科大东区战局"
	if rname == "":
		rname = "%s的房间" % nick
	var relay_url_val := _host_relay_edit.text.strip_edges() if _host_relay_edit != null else ""
	if relay_url_val == "":
		var nm := _get_net()
		if nm != null and nm.has_method("get_configured_relay_url"):
			relay_url_val = str(nm.call("get_configured_relay_url"))
	return {
		"host_name": nick,
		"room_name": rname,
		"port": _read_port(_host_port_edit, 7777),
		"mode": _host_mode,
		"max_players": _host_max_players,
		"bot_count": _host_bot_count,
		"target_score": _host_target_score,
		"difficulty": "normal",
		"use_eos": _host_transport_mode == "eos",
		"use_relay": _host_transport_mode == "relay",
		"relay_url": relay_url_val,
	}


func get_lobby_state() -> Dictionary:
	var nm := _get_net()
	var role_str := str(nm.call("get_role_name")) if (nm != null and nm.has_method("get_role_name")) else "offline"
	return {
		"active_tab": _active_tab,
		"host_setup_visible": _host_setup_view.visible if _host_setup_view != null else false,
		"join_browser_visible": _join_browser_view.visible if _join_browser_view != null else false,
		"active_lobby_visible": _active_lobby_view.visible if _active_lobby_view != null else false,
		"role": role_str,
		"primary_ipv4": _cached_ipv4,
		"primary_ipv6": _cached_ipv6,
		"virtual_lan_ipv4": _cached_vlan_ip,
		"room_code": _get_current_room_code(),
		"host_settings": get_host_form_settings(),
	}


# ---------------------------------------------------------------------------
# NetworkManager & PlayerProfile Signal Wiring
# ---------------------------------------------------------------------------
func _connect_net_signals() -> void:
	if _net_connected:
		return
	var nm := _get_net()
	if nm == null:
		return
	_net_connected = true
	var pairs := [
		["lobby_updated", _on_lobby_updated],
		["lan_rooms_updated", _on_lan_rooms_updated],
		["connected_to_host", _on_connected_to_host],
		["connection_failed", _on_connection_failed],
		["connection_progress", _on_connection_progress],
		["disconnected_from_network", _on_disconnected_from_network],
		["net_peer_renamed", _on_net_peer_renamed],
		["nat_status_updated", _on_nat_status_updated],
	]
	for pair: Array in pairs:
		var sig_name: String = pair[0]
		var cb: Callable = pair[1]
		if nm.has_signal(sig_name) and not nm.is_connected(sig_name, cb):
			nm.connect(sig_name, cb)


func _disconnect_net_signals() -> void:
	if not _net_connected:
		return
	_net_connected = false
	var nm := _get_net()
	if nm == null:
		return
	var pairs := [
		["lobby_updated", _on_lobby_updated],
		["lan_rooms_updated", _on_lan_rooms_updated],
		["connected_to_host", _on_connected_to_host],
		["connection_failed", _on_connection_failed],
		["connection_progress", _on_connection_progress],
		["disconnected_from_network", _on_disconnected_from_network],
		["net_peer_renamed", _on_net_peer_renamed],
		["nat_status_updated", _on_nat_status_updated],
	]
	for pair: Array in pairs:
		var sig_name: String = pair[0]
		var cb: Callable = pair[1]
		if nm.has_signal(sig_name) and nm.is_connected(sig_name, cb):
			nm.disconnect(sig_name, cb)


func _connect_event_signals() -> void:
	if _events_connected:
		return
	var ev := _get_events()
	if ev == null:
		return
	_events_connected = true
	if ev.has_signal("player_nickname_changed") and not ev.is_connected("player_nickname_changed", _on_profile_nickname_changed):
		ev.connect("player_nickname_changed", _on_profile_nickname_changed)


func _disconnect_event_signals() -> void:
	if not _events_connected:
		return
	_events_connected = false
	var ev := _get_events()
	if ev == null:
		return
	if ev.has_signal("player_nickname_changed") and ev.is_connected("player_nickname_changed", _on_profile_nickname_changed):
		ev.disconnect("player_nickname_changed", _on_profile_nickname_changed)


func _sync_nick_fields(clean_name: String) -> void:
	if _host_nick_edit != null and _host_nick_edit.text != clean_name:
		_host_nick_edit.text = clean_name
	if _join_nick_edit != null and _join_nick_edit.text != clean_name:
		_join_nick_edit.text = clean_name
	if _lobby_nick_edit != null and _lobby_nick_edit.text != clean_name:
		_lobby_nick_edit.text = clean_name


func _on_profile_nickname_changed(new_name: String) -> void:
	_sync_nick_fields(new_name)


func _on_net_peer_renamed(_peer_id: int, _new_name: String) -> void:
	sync_view_from_network()


func _on_nat_status_updated(_status: Dictionary) -> void:
	refresh_local_addresses()


func _on_lobby_updated(peers_dict: Dictionary, settings_dict: Dictionary) -> void:
	var nm := _get_net()
	var is_host := nm != null and bool(nm.call("is_host"))
	_host_setup_view.visible = false
	_join_browser_view.visible = false
	_active_lobby_view.visible = true
	_populate_active_lobby(peers_dict, settings_dict, is_host)
	if not _was_active_lobby:
		_was_active_lobby = true
		lobby_active_state_changed.emit(true)


func _on_lan_rooms_updated(rooms: Array) -> void:
	_populate_lan_rooms(rooms)


func _on_connected_to_host() -> void:
	_stop_lan_scan()
	if _join_connect_btn != null:
		_join_connect_btn.disabled = false
		_join_connect_btn.set_label("连接房间")
	_set_join_status("已连接房主，正在同步小队成员...", _Kit.COL_EMERALD)
	sync_view_from_network()


func _on_connection_failed(reason: String) -> void:
	if _join_connect_btn != null:
		_join_connect_btn.disabled = false
		_join_connect_btn.set_label("连接房间")
	_set_join_status(reason if reason != "" else "连接失败，请检查地址与端口", _Kit.COL_CRIMSON)
	sync_view_from_network()


func _on_connection_progress(status_text: String) -> void:
	if status_text.strip_edges() != "":
		_set_join_status(status_text, _Kit.COL_GOLD_BRIGHT)


func _on_disconnected_from_network(reason: String) -> void:
	if _join_connect_btn != null:
		_join_connect_btn.disabled = false
		_join_connect_btn.set_label("连接房间")
	if reason != "" and reason != "left":
		_set_join_status("连接已断开: " + reason, _Kit.COL_GOLD_BRIGHT)
	sync_view_from_network()
	if _active_tab == "join":
		_start_lan_scan()


# ---------------------------------------------------------------------------
# UI Construction (Chamfered Warm-Obsidian & Brushed Satin Gold — ZERO Pipes!)
# ---------------------------------------------------------------------------
func _build_ui() -> void:
	_build_host_setup_view()
	_build_join_browser_view()
	_build_active_lobby_view()


func _build_host_setup_view() -> void:
	_host_setup_view = VBoxContainer.new()
	_host_setup_view.name = "HostSetupView"
	_host_setup_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_host_setup_view.add_theme_constant_override("separation", 9)
	add_child(_host_setup_view)

	_host_setup_view.add_child(_make_section_header("战局参数配置"))

	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 10)
	_host_setup_view.add_child(row1)
	_host_nick_edit = _make_labeled_input(row1, "干员呼号", _PlayerProfileScript.DEFAULT_NICKNAME, 1.0)
	_host_nick_edit.text_submitted.connect(func(t: String) -> void: _commit_nick_from_input(t))
	_host_room_edit = _make_labeled_input(row1, "房间名称", "中科大东区战局", 1.35)

	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 10)
	_host_setup_view.add_child(row2)
	_host_port_edit = _make_labeled_input(row2, "联机端口", "7777", 0.55)
	_host_port_edit.text_changed.connect(func(_t: String) -> void: refresh_local_addresses())

	var mode_col := VBoxContainer.new()
	mode_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mode_col.size_flags_stretch_ratio = 1.45
	mode_col.add_theme_constant_override("separation", 4)
	row2.add_child(mode_col)
	mode_col.add_child(_make_dim_label("对战模式", 11))
	var mode_tabs := HBoxContainer.new()
	mode_tabs.add_theme_constant_override("separation", 6)
	mode_col.add_child(mode_tabs)
	_populate_chips(mode_tabs, [
		{"key": "ffa", "label": "单人混战 FFA"},
		{"key": "tdm", "label": "红蓝对抗 TDM"},
	], _host_mode_btns, func(k: String) -> void:
		_host_mode = k
		_refresh_chips(_host_mode_btns, k)
	)

	_add_chip_row(_host_setup_view, "人数上限", [
		{"key": "2", "label": "2人"},
		{"key": "4", "label": "4人"},
		{"key": "6", "label": "6人"},
		{"key": "8", "label": "8人"},
	], _host_maxp_btns, func(k: String) -> void:
		_host_max_players = int(k)
		_refresh_chips(_host_maxp_btns, k)
	)

	_add_chip_row(_host_setup_view, "AI 补位", [
		{"key": "0", "label": "0"},
		{"key": "2", "label": "2"},
		{"key": "4", "label": "4"},
		{"key": "6", "label": "6"},
	], _host_bots_btns, func(k: String) -> void:
		_host_bot_count = int(k)
		_refresh_chips(_host_bots_btns, k)
	)

	_add_chip_row(_host_setup_view, "目标击杀", [
		{"key": "15", "label": "15 击杀"},
		{"key": "25", "label": "25 击杀"},
	], _host_target_btns, func(k: String) -> void:
		_host_target_score = int(k)
		_refresh_chips(_host_target_btns, k)
	)

	_add_chip_row(_host_setup_view, "联机通道", [
		{"key": "eos", "label": "Epic EOS 全球节点"},
		{"key": "direct", "label": "IPv6 双向打洞"},
		{"key": "relay", "label": "443 自建中继"},
	], _host_transport_btns, func(k: String) -> void:
		_host_transport_mode = k
		_refresh_chips(_host_transport_btns, k)
		if _host_relay_row != null:
			_host_relay_row.visible = (k == "relay")
	)

	_host_relay_row = HBoxContainer.new()
	_host_relay_row.add_theme_constant_override("separation", 8)
	_host_relay_row.visible = false
	_host_setup_view.add_child(_host_relay_row)
	var r_lbl := _make_dim_label("443 中继", 11)
	r_lbl.custom_minimum_size.x = 68.0
	r_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_host_relay_row.add_child(r_lbl)
	_host_relay_edit = LineEdit.new()
	var nm_init := _get_net()
	var def_relay := str(nm_init.call("get_configured_relay_url")) if (nm_init != null and nm_init.has_method("get_configured_relay_url")) else ""
	var eos_avail := bool(nm_init.call("is_eos_available")) if (nm_init != null and nm_init.has_method("is_eos_available")) else false
	_host_relay_edit.text = def_relay
	_host_relay_edit.placeholder_text = "wss://你的443中继域名 (详见 tools/relay_worker)"
	_host_relay_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_Kit.style_line_edit(_host_relay_edit)
	_host_relay_edit.custom_minimum_size.y = 28.0
	_host_relay_edit.text_submitted.connect(func(t: String) -> void:
		var nm_s := _get_net()
		if nm_s != null and nm_s.has_method("set_custom_relay_url"):
			nm_s.call("set_custom_relay_url", t, true)
	)
	_host_relay_row.add_child(_host_relay_edit)
	if eos_avail:
		_host_transport_mode = "eos"
		_refresh_chips(_host_transport_btns, "eos")
		_host_relay_row.visible = false
	elif def_relay != "":
		_host_transport_mode = "relay"
		_refresh_chips(_host_transport_btns, "relay")
		_host_relay_row.visible = true
	else:
		_host_transport_mode = "direct"
		_refresh_chips(_host_transport_btns, "direct")
		_host_relay_row.visible = false

	# 本机联机坐标盒 (Brushed-Brass Copy Chips!)
	_host_setup_view.add_child(_make_section_header("本机联机地址"))

	var addr_card := _Kit.ChamferPanel.new()
	addr_card.bg_color = _Kit.COL_GUNMETAL
	addr_card.cut_tr = 4.0
	addr_card.cut_bl = 4.0
	addr_card.show_header_stripes = false
	addr_card.show_shadow = false
	addr_card.configure_margins(12.0, 8.0, 12.0, 8.0)
	_host_setup_view.add_child(addr_card)

	var av := VBoxContainer.new()
	av.add_theme_constant_override("separation", 5)
	addr_card.add_child(av)

	var v4_row := HBoxContainer.new()
	v4_row.add_theme_constant_override("separation", 8)
	av.add_child(v4_row)
	var v4_tag := _make_dim_label("局域网 IPv4", 11)
	v4_tag.custom_minimum_size.x = 76.0
	v4_row.add_child(v4_tag)
	_ipv4_value_label = Label.new()
	_ipv4_value_label.text = "127.0.0.1:7777"
	_ipv4_value_label.clip_text = true
	_ipv4_value_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_ipv4_value_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ipv4_value_label.add_theme_font_size_override("font_size", 12)
	_ipv4_value_label.add_theme_color_override("font_color", _Kit.COL_TEXT_PRIMARY)
	v4_row.add_child(_ipv4_value_label)
	_ipv4_copy_btn = _make_brass_btn("复制", 62.0)
	_ipv4_copy_btn.pressed.connect(_on_copy_ipv4)
	v4_row.add_child(_ipv4_copy_btn)

	_host_vlan_row = HBoxContainer.new()
	_host_vlan_row.add_theme_constant_override("separation", 8)
	_host_vlan_row.visible = false
	av.add_child(_host_vlan_row)
	var vlan_tag := _make_dim_label("虚拟局域网", 11)
	vlan_tag.custom_minimum_size.x = 76.0
	_host_vlan_row.add_child(vlan_tag)
	_host_vlan_label = Label.new()
	_host_vlan_label.text = ""
	_host_vlan_label.clip_text = true
	_host_vlan_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_host_vlan_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_host_vlan_label.add_theme_font_size_override("font_size", 11)
	_host_vlan_label.add_theme_color_override("font_color", _Kit.COL_EMERALD)
	_host_vlan_row.add_child(_host_vlan_label)
	_host_vlan_copy_btn = _make_brass_btn("复制", 62.0)
	_host_vlan_copy_btn.pressed.connect(_on_copy_vlan)
	_host_vlan_row.add_child(_host_vlan_copy_btn)

	_ipv6_row = HBoxContainer.new()
	_ipv6_row.add_theme_constant_override("separation", 8)
	av.add_child(_ipv6_row)
	var v6_tag := _make_dim_label("校园网 IPv6", 11)
	v6_tag.custom_minimum_size.x = 76.0
	_ipv6_row.add_child(v6_tag)
	_ipv6_value_label = Label.new()
	_ipv6_value_label.text = ""
	_ipv6_value_label.clip_text = true
	_ipv6_value_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_ipv6_value_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ipv6_value_label.add_theme_font_size_override("font_size", 11)
	_ipv6_value_label.add_theme_color_override("font_color", _Kit.COL_CYAN)
	_ipv6_row.add_child(_ipv6_value_label)
	_ipv6_copy_btn = _make_brass_btn("复制", 62.0)
	_ipv6_copy_btn.pressed.connect(_on_copy_ipv6)
	_ipv6_row.add_child(_ipv6_copy_btn)

	_host_nat_label = Label.new()
	_host_nat_label.text = "同路由自动搜房 · 跨校/跨市支持 USTC2 房间码 / IPv6 / EasyTier"
	_host_nat_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_host_nat_label.add_theme_font_size_override("font_size", 10)
	_host_nat_label.add_theme_color_override("font_color", _Kit.COL_TEXT_MUTED)
	av.add_child(_host_nat_label)

	_host_status_label = Label.new()
	_host_status_label.text = ""
	_host_status_label.visible = false
	_host_status_label.add_theme_font_size_override("font_size", 12)
	_host_status_label.add_theme_color_override("font_color", _Kit.COL_GOLD_BRIGHT)
	_host_setup_view.add_child(_host_status_label)

	var host_spacer := Control.new()
	host_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_host_setup_view.add_child(host_spacer)

	var create_btn := _make_gold_cta("创建房间", 46.0)
	create_btn.pressed.connect(_on_create_room_pressed)
	_host_setup_view.add_child(create_btn)

	_refresh_chips(_host_mode_btns, _host_mode)
	_refresh_chips(_host_maxp_btns, str(_host_max_players))
	_refresh_chips(_host_bots_btns, str(_host_bot_count))
	_refresh_chips(_host_target_btns, str(_host_target_score))
	_refresh_chips(_host_transport_btns, _host_transport_mode)


func _build_join_browser_view() -> void:
	_join_browser_view = VBoxContainer.new()
	_join_browser_view.name = "JoinBrowserView"
	_join_browser_view.visible = false
	_join_browser_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_join_browser_view.add_theme_constant_override("separation", 9)
	add_child(_join_browser_view)

	var nick_row := HBoxContainer.new()
	_join_browser_view.add_child(nick_row)
	_join_nick_edit = _make_labeled_input(nick_row, "干员呼号", _PlayerProfileScript.DEFAULT_NICKNAME, 1.0)
	_join_nick_edit.text_submitted.connect(func(t: String) -> void: _commit_nick_from_input(t))

	# Animated Pulsing Emerald LAN Radar Header
	var lan_hdr := HBoxContainer.new()
	lan_hdr.add_theme_constant_override("separation", 8)
	_join_browser_view.add_child(lan_hdr)

	var radar_dot := _Kit.RadarPulseDot.new()
	radar_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lan_hdr.add_child(radar_dot)

	var lan_lbl := Label.new()
	lan_lbl.text = "局域网搜房雷达"
	lan_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lan_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lan_lbl.add_theme_font_size_override("font_size", 13)
	lan_lbl.add_theme_color_override("font_color", _Kit.COL_IVORY)
	lan_hdr.add_child(lan_lbl)

	var refresh_btn := _make_brass_btn("刷新", 58.0)
	refresh_btn.pressed.connect(_on_refresh_lan_pressed)
	lan_hdr.add_child(refresh_btn)

	# Technical Server List Box
	var lan_panel := _Kit.ChamferPanel.new()
	lan_panel.bg_color = _Kit.COL_GUNMETAL
	lan_panel.cut_tr = 4.0
	lan_panel.cut_bl = 4.0
	lan_panel.show_header_stripes = false
	lan_panel.show_shadow = false
	lan_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lan_panel.custom_minimum_size.y = 162.0
	lan_panel.configure_margins(10.0, 8.0, 10.0, 8.0)
	_join_browser_view.add_child(lan_panel)

	var lan_scroll := ScrollContainer.new()
	lan_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lan_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lan_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lan_panel.add_child(lan_scroll)

	_lan_list_box = VBoxContainer.new()
	_lan_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lan_list_box.add_theme_constant_override("separation", 6)
	lan_scroll.add_child(_lan_list_box)

	_lan_empty_label = Label.new()
	_lan_empty_label.text = _get_empty_lan_hint_text()
	_lan_empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lan_empty_label.add_theme_font_size_override("font_size", 11)
	_lan_empty_label.add_theme_color_override("font_color", _Kit.COL_TEXT_MUTED)
	_lan_list_box.add_child(_lan_empty_label)

	# Manual Direct Connect (USTCE Epic EOS / USTC3 云中继 / USTC2 房间码 / IPv4 / 校园网 IPv6)
	_join_browser_view.add_child(_make_section_header("直连房间 (USTCE / USTC3 / USTC2 房间码 / IPv4 / IPv6)"))

	var addr_row := HBoxContainer.new()
	addr_row.add_theme_constant_override("separation", 8)
	_join_browser_view.add_child(addr_row)
	_join_addr_edit = _make_labeled_input(addr_row, "房间码或房主地址 (支持 USTCE- / USTC3- / USTC2- / IPv4 / [IPv6])", "127.0.0.1", 1.60)
	_join_port_edit = _make_labeled_input(addr_row, "端口", "7777", 0.45)

	_join_diag_label = Label.new()
	_join_diag_label.text = ""
	_join_diag_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_join_diag_label.add_theme_font_size_override("font_size", 10)
	_join_diag_label.add_theme_color_override("font_color", _Kit.COL_CYAN)
	_join_browser_view.add_child(_join_diag_label)

	_join_status_label = Label.new()
	_join_status_label.text = ""
	_join_status_label.visible = false
	_join_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_join_status_label.custom_minimum_size.x = 120.0
	_join_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_join_status_label.add_theme_font_size_override("font_size", 11)
	_join_status_label.add_theme_color_override("font_color", _Kit.COL_GOLD_BRIGHT)
	_join_browser_view.add_child(_join_status_label)

	_join_connect_btn = _make_gold_cta("连接房间", 44.0)
	_join_connect_btn.pressed.connect(_on_direct_connect_pressed)
	_join_browser_view.add_child(_join_connect_btn)


func _build_active_lobby_view() -> void:
	_active_lobby_view = VBoxContainer.new()
	_active_lobby_view.name = "ActiveLobbyView"
	_active_lobby_view.visible = false
	_active_lobby_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_active_lobby_view.add_theme_constant_override("separation", 9)
	add_child(_active_lobby_view)

	# Room Briefing Header
	var hdr_card := _Kit.ChamferPanel.new()
	hdr_card.bg_color = _Kit.COL_GUNMETAL
	hdr_card.cut_tr = 4.0
	hdr_card.cut_bl = 4.0
	hdr_card.show_header_stripes = false
	hdr_card.show_shadow = false
	hdr_card.configure_margins(12.0, 9.0, 12.0, 9.0)
	_active_lobby_view.add_child(hdr_card)

	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", 5)
	hdr_card.add_child(hv)

	_lobby_header_label = Label.new()
	_lobby_header_label.text = "中科大东区战局"
	_lobby_header_label.add_theme_font_size_override("font_size", 17)
	_lobby_header_label.add_theme_color_override("font_color", _Kit.COL_TEXT_PRIMARY)
	hv.add_child(_lobby_header_label)

	_lobby_sub_label = Label.new()
	_lobby_sub_label.text = "东区广场 · 红蓝对抗 TDM · 1/8人 · AI 补位 4 · 目标 25"
	_lobby_sub_label.add_theme_font_size_override("font_size", 11)
	_lobby_sub_label.add_theme_color_override("font_color", _Kit.COL_CYAN)
	hv.add_child(_lobby_sub_label)

	# Active Lobby Callsign Inline Rename Bar
	var nick_bar := HBoxContainer.new()
	nick_bar.add_theme_constant_override("separation", 6)
	hv.add_child(nick_bar)
	var ln_tag := _make_dim_label("干员呼号", 11)
	ln_tag.custom_minimum_size.x = 56.0
	ln_tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	nick_bar.add_child(ln_tag)
	_lobby_nick_edit = LineEdit.new()
	_lobby_nick_edit.text = _resolve_default_nick()
	_lobby_nick_edit.placeholder_text = "输入干员呼号 (1-16字)"
	_lobby_nick_edit.max_length = 16
	_lobby_nick_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_Kit.style_line_edit(_lobby_nick_edit)
	_lobby_nick_edit.custom_minimum_size.y = 26.0
	_lobby_nick_edit.text_submitted.connect(func(_t: String) -> void: _on_lobby_rename_pressed())
	nick_bar.add_child(_lobby_nick_edit)
	_lobby_rename_btn = _make_brass_btn("改名", 58.0)
	_lobby_rename_btn.custom_minimum_size.y = 26.0
	_lobby_rename_btn.pressed.connect(_on_lobby_rename_pressed)
	nick_bar.add_child(_lobby_rename_btn)

	_lobby_addr_strip = VBoxContainer.new()
	_lobby_addr_strip.add_theme_constant_override("separation", 5)
	hv.add_child(_lobby_addr_strip)

	# Readable IPv4 Line + Copy Button
	var lobby_v4_row := HBoxContainer.new()
	lobby_v4_row.add_theme_constant_override("separation", 6)
	_lobby_addr_strip.add_child(lobby_v4_row)
	var lv4_tag := _make_dim_label("IPv4", 11)
	lv4_tag.custom_minimum_size.x = 38.0
	lv4_tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lobby_v4_row.add_child(lv4_tag)
	_lobby_ipv4_label = Label.new()
	_lobby_ipv4_label.text = "127.0.0.1:7777"
	_lobby_ipv4_label.clip_text = true
	_lobby_ipv4_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_lobby_ipv4_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lobby_ipv4_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_lobby_ipv4_label.add_theme_font_size_override("font_size", 11)
	_lobby_ipv4_label.add_theme_color_override("font_color", _Kit.COL_TEXT_PRIMARY)
	lobby_v4_row.add_child(_lobby_ipv4_label)
	_lobby_ipv4_copy = _make_brass_btn("复制 IPv4", 74.0)
	_lobby_ipv4_copy.custom_minimum_size.y = 24.0
	_lobby_ipv4_copy.pressed.connect(_on_copy_ipv4)
	lobby_v4_row.add_child(_lobby_ipv4_copy)

	# Virtual-LAN Line (EasyTier / Tailscale) when detected
	_lobby_vlan_row = HBoxContainer.new()
	_lobby_vlan_row.add_theme_constant_override("separation", 6)
	_lobby_vlan_row.visible = false
	_lobby_addr_strip.add_child(_lobby_vlan_row)
	var lvlan_tag := _make_dim_label("虚拟网", 11)
	lvlan_tag.custom_minimum_size.x = 38.0
	lvlan_tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_lobby_vlan_row.add_child(lvlan_tag)
	_lobby_vlan_label = Label.new()
	_lobby_vlan_label.text = ""
	_lobby_vlan_label.clip_text = true
	_lobby_vlan_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_lobby_vlan_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lobby_vlan_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_lobby_vlan_label.add_theme_font_size_override("font_size", 11)
	_lobby_vlan_label.add_theme_color_override("font_color", _Kit.COL_EMERALD)
	_lobby_vlan_row.add_child(_lobby_vlan_label)
	_lobby_vlan_copy = _make_brass_btn("复制虚拟网", 74.0)
	_lobby_vlan_copy.custom_minimum_size.y = 24.0
	_lobby_vlan_copy.pressed.connect(_on_copy_vlan)
	_lobby_vlan_row.add_child(_lobby_vlan_copy)

	# Readable IPv6 Line + Copy Button (visible when campus IPv6 available)
	_lobby_ipv6_row = HBoxContainer.new()
	_lobby_ipv6_row.add_theme_constant_override("separation", 6)
	_lobby_addr_strip.add_child(_lobby_ipv6_row)
	var lv6_tag := _make_dim_label("IPv6", 11)
	lv6_tag.custom_minimum_size.x = 38.0
	lv6_tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_lobby_ipv6_row.add_child(lv6_tag)
	_lobby_ipv6_label = Label.new()
	_lobby_ipv6_label.text = ""
	_lobby_ipv6_label.clip_text = true
	_lobby_ipv6_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_lobby_ipv6_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lobby_ipv6_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_lobby_ipv6_label.add_theme_font_size_override("font_size", 11)
	_lobby_ipv6_label.add_theme_color_override("font_color", _Kit.COL_CYAN)
	_lobby_ipv6_row.add_child(_lobby_ipv6_label)
	_lobby_ipv6_copy = _make_brass_btn("复制 IPv6", 74.0)
	_lobby_ipv6_copy.custom_minimum_size.y = 24.0
	_lobby_ipv6_copy.pressed.connect(_on_copy_ipv6)
	_lobby_ipv6_row.add_child(_lobby_ipv6_copy)

	_lobby_nat_label = Label.new()
	_lobby_nat_label.text = ""
	_lobby_nat_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lobby_nat_label.add_theme_font_size_override("font_size", 10)
	_lobby_nat_label.add_theme_color_override("font_color", _Kit.COL_TEXT_MUTED)
	_lobby_addr_strip.add_child(_lobby_nat_label)

	# Prominent One-Click Room Code Copy (USTC2 / USTC)
	_lobby_room_code_btn = _make_brass_btn("复制房间码 (USTC2 跨网直连)", 180.0)
	_lobby_room_code_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lobby_room_code_btn.custom_minimum_size.y = 28.0
	_lobby_room_code_btn.pressed.connect(_on_copy_room_code)
	_lobby_addr_strip.add_child(_lobby_room_code_btn)

	_active_lobby_view.add_child(_make_section_header("出战小队名单"))

	# Squad Roster Scroll Area
	var roster_panel := _Kit.ChamferPanel.new()
	roster_panel.bg_color = _Kit.COL_GUNMETAL
	roster_panel.cut_tr = 4.0
	roster_panel.cut_bl = 4.0
	roster_panel.show_header_stripes = false
	roster_panel.show_shadow = false
	roster_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	roster_panel.custom_minimum_size.y = 172.0
	roster_panel.configure_margins(8.0, 8.0, 8.0, 8.0)
	_active_lobby_view.add_child(roster_panel)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	roster_panel.add_child(scroll)

	_roster_box = VBoxContainer.new()
	_roster_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_roster_box.add_theme_constant_override("separation", 6)
	scroll.add_child(_roster_box)

	_lobby_wait_label = Label.new()
	_lobby_wait_label.text = "等待房主发起全员部署..."
	_lobby_wait_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lobby_wait_label.visible = false
	_lobby_wait_label.add_theme_font_size_override("font_size", 13)
	_lobby_wait_label.add_theme_color_override("font_color", _Kit.COL_GOLD_BRIGHT)
	_active_lobby_view.add_child(_lobby_wait_label)

	_lobby_start_btn = _make_gold_cta("全员开始战斗", 46.0)
	_lobby_start_btn.pressed.connect(_on_host_start_pressed)
	_active_lobby_view.add_child(_lobby_start_btn)

	var act_row := HBoxContainer.new()
	act_row.add_theme_constant_override("separation", 8)
	_active_lobby_view.add_child(act_row)

	_lobby_switch_team_btn = _make_secondary_btn("切换红/蓝队", 36.0)
	_lobby_switch_team_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lobby_switch_team_btn.pressed.connect(_on_switch_team_pressed)
	act_row.add_child(_lobby_switch_team_btn)

	_lobby_leave_btn = _make_secondary_btn("解散房间", 36.0, true)
	_lobby_leave_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lobby_leave_btn.pressed.connect(_on_leave_room_pressed)
	act_row.add_child(_lobby_leave_btn)


# ---------------------------------------------------------------------------
# Dynamic Server Cards & AAA Squad Roster Population
# ---------------------------------------------------------------------------
func _populate_lan_rooms(rooms: Array) -> void:
	if _lan_list_box == null:
		return
	for child in _lan_list_box.get_children():
		child.queue_free()

	if rooms.is_empty():
		_lan_empty_label = Label.new()
		_lan_empty_label.text = _get_empty_lan_hint_text()
		_lan_empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_lan_empty_label.add_theme_font_size_override("font_size", 11)
		_lan_empty_label.add_theme_color_override("font_color", _Kit.COL_IVORY_MUTED)
		_lan_list_box.add_child(_lan_empty_label)
		return

	for raw_r in rooms:
		if not (raw_r is Dictionary):
			continue
		var r := raw_r as Dictionary
		var r_addr := str(r.get("address", "127.0.0.1"))
		var r_port := int(r.get("port", 7777))
		var r_name := str(r.get("room_name", "校园房间"))
		var r_host := str(r.get("host_name", "房主"))
		var r_mode := "红蓝对抗" if str(r.get("mode", "tdm")) == "tdm" else "单人混战"
		var r_cnt := int(r.get("player_count", 1))
		var r_max := int(r.get("max_players", 8))
		var in_match := bool(r.get("in_match", false))

		var card := _Kit.ChamferPanel.new()
		card.bg_color = _Kit.COL_SLATE
		card.rim_color = _Kit.COL_AMBER if in_match else _Kit.COL_CYAN
		card.top_accent_color = _Kit.COL_AMBER if in_match else _Kit.COL_EMERALD
		card.cut_tr = 4.0
		card.cut_bl = 4.0
		card.show_header_stripes = false
		card.show_shadow = false
		card.configure_margins(10.0, 6.0, 8.0, 6.0)
		_lan_list_box.add_child(card)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		card.add_child(row)

		var info_v := VBoxContainer.new()
		info_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info_v.add_theme_constant_override("separation", 2)
		row.add_child(info_v)

		var title := Label.new()
		title.text = "%s   (%d/%d)" % [r_name, r_cnt, r_max]
		title.clip_text = true
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		title.add_theme_font_size_override("font_size", 12)
		title.add_theme_color_override("font_color", _Kit.COL_IVORY)
		info_v.add_child(title)

		var meta := Label.new()
		meta.text = "%s · 房主 %s · %s · %s:%d" % [
			r_mode, r_host, ("对战中" if in_match else "等待部署"), r_addr, r_port
		]
		meta.clip_text = true
		meta.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		meta.add_theme_font_size_override("font_size", 10)
		meta.add_theme_color_override("font_color", _Kit.COL_IVORY_MUTED)
		info_v.add_child(meta)

		var join_btn := _Kit.KineticButton.new()
		join_btn.variant = "primary_gold"
		join_btn.label_text = "加入"
		join_btn.cjk_font = _cjk_font
		join_btn.custom_minimum_size = Vector2(68.0, 30.0)
		join_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		join_btn.pressed.connect(func() -> void: _join_address(r_addr, r_port))
		row.add_child(join_btn)


func _populate_active_lobby(peers_dict: Dictionary, settings_dict: Dictionary, is_host: bool) -> void:
	if _roster_box == null:
		return
	var r_name := str(settings_dict.get("room_name", "中科大东区战局"))
	var mode_str := str(settings_dict.get("mode", "tdm")).to_lower()
	var mode_zh := "红蓝对抗 TDM" if mode_str == "tdm" else "单人混战 FFA"
	var max_p := int(settings_dict.get("max_players", 8))
	var bots := int(settings_dict.get("bot_count", 0))
	var target := int(settings_dict.get("target_score", 25))
	_active_lobby_port = int(settings_dict.get("port", _read_port(_host_port_edit, 7777)))

	if _lobby_header_label != null:
		_lobby_header_label.text = "%s  (%s)" % [r_name, "房主" if is_host else "小队成员"]
	if _lobby_sub_label != null:
		_lobby_sub_label.text = "东区广场 · %s · %d/%d人 · AI 补位 %d · 目标 %d" % [
			mode_zh, peers_dict.size(), max_p, bots, target
		]
	if _lobby_addr_strip != null:
		_lobby_addr_strip.visible = is_host
	if is_host:
		refresh_local_addresses()
	if _lobby_start_btn != null:
		_lobby_start_btn.visible = is_host
	if _lobby_wait_label != null:
		_lobby_wait_label.visible = not is_host
	if _lobby_switch_team_btn != null:
		_lobby_switch_team_btn.visible = (mode_str == "tdm")
		_lobby_switch_team_btn.set_label("切换阵营" if is_host else "切换红/蓝队")
	if _lobby_leave_btn != null:
		_lobby_leave_btn.set_label("解散房间" if is_host else "离开房间")

	for child in _roster_box.get_children():
		child.queue_free()

	var nm := _get_net()
	var local_pid := int(nm.call("get_local_peer_id")) if (nm != null and nm.has_method("get_local_peer_id")) else 1
	if _lobby_nick_edit != null and not _lobby_nick_edit.has_focus():
		var local_p: Variant = peers_dict.get(local_pid, null)
		if local_p is Dictionary:
			_lobby_nick_edit.text = str((local_p as Dictionary).get("name", _resolve_default_nick()))
		else:
			_lobby_nick_edit.text = _resolve_default_nick()

	var sorted_pids: Array = peers_dict.keys()
	sorted_pids.sort()
	for pid_v in sorted_pids:
		var p_raw: Variant = peers_dict.get(pid_v)
		if not (p_raw is Dictionary):
			continue
		var p := p_raw as Dictionary
		var pid := int(p.get("id", int(pid_v)))
		var card := _Kit.SquadRosterCard.new()
		card.cjk_font = _cjk_font
		card.peer_name = str(p.get("name", "干员_%d" % pid))
		card.team = str(p.get("team", "blue")).to_lower()
		card.is_host_peer = (pid == 1)
		card.is_local_peer = (pid == local_pid)
		card.ping_ms = int(p.get("ping_ms", 0))
		_roster_box.add_child(card)


# ---------------------------------------------------------------------------
# Actions & Handlers
# ---------------------------------------------------------------------------
func _commit_nick_from_input(raw_nick: String) -> String:
	var clean := _PlayerProfileScript.sanitize_nickname(raw_nick)
	_sync_nick_fields(clean)
	var prof := _get_profile()
	if prof != null and prof.has_method("set_nickname"):
		var persist := true
		if prof.has_method("has_session_override") and bool(prof.call("has_session_override")):
			persist = false
		prof.call("set_nickname", clean, persist)
	else:
		var nm := _get_net()
		if nm != null:
			nm.set("local_nickname", clean)
	return clean


func _on_lobby_rename_pressed() -> void:
	if _lobby_nick_edit == null:
		return
	var clean := _PlayerProfileScript.sanitize_nickname(_lobby_nick_edit.text)
	_sync_nick_fields(clean)
	var prof := _get_profile()
	if prof != null and prof.has_method("set_nickname"):
		var persist := true
		if prof.has_method("has_session_override") and bool(prof.call("has_session_override")):
			persist = false
		prof.call("set_nickname", clean, persist)
	var nm := _get_net()
	if nm != null:
		if nm.has_method("request_nickname_change"):
			nm.call("request_nickname_change", clean)
		else:
			nm.set("local_nickname", clean)


func _on_create_room_pressed() -> void:
	var nm := _get_net()
	if nm == null or not nm.has_method("host_room"):
		_set_host_status("网络模块未加载", _Kit.COL_CRIMSON)
		return
	if _host_nick_edit != null and _host_nick_edit.text.strip_edges() != "":
		var cur := _resolve_default_nick()
		var typed := _PlayerProfileScript.sanitize_nickname(_host_nick_edit.text)
		if typed != cur:
			_commit_nick_from_input(typed)
	var settings := get_host_form_settings()
	if bool(settings.get("use_relay", false)):
		var r_url := str(settings.get("relay_url", "")).strip_edges()
		if r_url == "":
			_set_host_status("请先填写免费 443 云中继地址 (如 wss://xxx.deno.dev，详见 tools/relay_worker/README.md)", _Kit.COL_AMBER)
			return
		if nm.has_method("set_custom_relay_url"):
			nm.call("set_custom_relay_url", r_url, true)
	var err: int = int(nm.call("host_room", settings))
	if err != OK:
		var fail_msg := "连接 443 云中继失败，请检查中继地址是否正确" if bool(settings.get("use_relay", false)) else ("创建房间失败 (端口 %d 可能被占用，可尝试换端口)" % int(settings["port"]))
		_set_host_status(fail_msg, _Kit.COL_CRIMSON)
		return
	_set_host_status("", _Kit.COL_EMERALD)
	refresh_local_addresses()
	sync_view_from_network()


func _on_direct_connect_pressed() -> void:
	var raw_addr := _join_addr_edit.text if _join_addr_edit != null else "127.0.0.1"
	raw_addr = raw_addr.replace("\r", "").replace("\n", "").replace("\t", "").strip_edges()
	if _join_addr_edit != null and _join_addr_edit.text != raw_addr:
		_join_addr_edit.text = raw_addr
	if raw_addr == "":
		raw_addr = "127.0.0.1"
	var port := _read_port(_join_port_edit, 7777)
	_join_address(raw_addr, port)


func _join_address(raw_addr: String, port: int) -> void:
	var nm := _get_net()
	if nm == null or not nm.has_method("join_room"):
		_set_join_status("网络模块未加载", _Kit.COL_CRIMSON)
		return
	var cleaned_addr := raw_addr.replace("\r", "").replace("\n", "").replace("\t", "").strip_edges()
	if cleaned_addr == "":
		cleaned_addr = "127.0.0.1"
	var nick := _PlayerProfileScript.sanitize_nickname(_join_nick_edit.text) if (_join_nick_edit != null and _join_nick_edit.text.strip_edges() != "") else _resolve_default_nick()
	if nick != _resolve_default_nick():
		_commit_nick_from_input(nick)
	if _join_connect_btn != null:
		_join_connect_btn.disabled = true
		_join_connect_btn.set_label("连接中...")
	var preview_disp := cleaned_addr if cleaned_addr.length() <= 34 else (cleaned_addr.substr(0, 31) + "...")
	_set_join_status("正在连接 %s ..." % preview_disp, _Kit.COL_CHAMPAGNE)
	var err: int = int(nm.call("join_room", cleaned_addr, port, nick))
	if err != OK:
		if _join_connect_btn != null:
			_join_connect_btn.disabled = false
			_join_connect_btn.set_label("连接房间")


func _on_switch_team_pressed() -> void:
	var nm := _get_net()
	if nm != null and nm.has_method("request_team_switch"):
		nm.call("request_team_switch")


func _on_host_start_pressed() -> void:
	var nm := _get_net()
	var s_dict: Dictionary = {}
	if nm != null and nm.get("room_settings") is Dictionary:
		s_dict = (nm.get("room_settings") as Dictionary).duplicate(true)
	else:
		s_dict = get_host_form_settings()
	multiplayer_match_start_requested.emit(s_dict)


func _on_leave_room_pressed() -> void:
	var nm := _get_net()
	if nm != null and nm.has_method("leave_room"):
		nm.call("leave_room", true, "left")
	multiplayer_leave_requested.emit()
	sync_view_from_network()


func _on_copy_ipv4() -> void:
	var port := _get_effective_host_port()
	var txt := "%s:%d" % [_cached_ipv4, port]
	if DisplayServer.get_name() != "headless":
		DisplayServer.clipboard_set(txt)
	if _ipv4_copy_btn != null:
		_ipv4_copy_btn.set_label("已复制")
	if _lobby_ipv4_copy != null:
		_lobby_ipv4_copy.set_label("已复制 IPv4")
	_copy_feedback_timer = 1.6


func _on_copy_ipv6() -> void:
	if _cached_ipv6 == "":
		return
	var port := _get_effective_host_port()
	var txt := "[%s]:%d" % [_cached_ipv6, port]
	if DisplayServer.get_name() != "headless":
		DisplayServer.clipboard_set(txt)
	if _ipv6_copy_btn != null:
		_ipv6_copy_btn.set_label("已复制")
	if _lobby_ipv6_copy != null:
		_lobby_ipv6_copy.set_label("已复制 IPv6")
	_copy_feedback_timer = 1.6


func _on_copy_vlan() -> void:
	if _cached_vlan_ip == "":
		return
	var port := _get_effective_host_port()
	var txt := "%s:%d" % [_cached_vlan_ip, port]
	if DisplayServer.get_name() != "headless":
		DisplayServer.clipboard_set(txt)
	if _host_vlan_copy_btn != null:
		_host_vlan_copy_btn.set_label("已复制")
	if _lobby_vlan_copy != null:
		_lobby_vlan_copy.set_label("已复制虚拟网")
	_copy_feedback_timer = 1.6


func _on_copy_room_code() -> void:
	var code := _get_current_room_code()
	if code == "":
		var port := _get_effective_host_port()
		code = "%s:%d" % [_cached_ipv4, port]
	if DisplayServer.get_name() != "headless":
		DisplayServer.clipboard_set(code)
	if _lobby_room_code_btn != null:
		_lobby_room_code_btn.set_label("已复制房间码")
	_copy_feedback_timer = 1.8


func _on_refresh_lan_pressed() -> void:
	var nm := _get_net()
	if nm != null and nm.has_method("refresh_lan_discovery"):
		nm.call("refresh_lan_discovery")
		if nm.has_method("get_discovered_lan_rooms"):
			var rooms: Variant = nm.call("get_discovered_lan_rooms")
			if rooms is Array:
				_populate_lan_rooms(rooms as Array)
	else:
		_start_lan_scan()


func _get_effective_host_port() -> int:
	var nm := _get_net()
	if nm != null and bool(nm.call("is_host")):
		var s: Variant = nm.get("room_settings")
		if s is Dictionary:
			return int((s as Dictionary).get("port", _active_lobby_port))
	return _read_port(_host_port_edit, 7777)


func _get_current_room_code() -> String:
	var nm := _get_net()
	if nm != null:
		if nm.has_method("get_room_code"):
			var rc := str(nm.call("get_room_code"))
			if rc != "":
				return rc
		if nm.has_method("encode_room_code"):
			var rc2 := str(nm.call("encode_room_code", _cached_ipv4, _cached_ipv6, _get_effective_host_port()))
			if rc2 != "":
				return rc2
	return ""


func _default_room_code_btn_label() -> String:
	var rc := _cached_room_code if _cached_room_code != "" else _get_current_room_code()
	if rc.begins_with("USTCE-"):
		return "复制 Epic EOS 房间码 USTCE (校园网穿透)"
	if rc.begins_with("USTC3-"):
		return "复制云中继房间码 USTC3 (443 全校园网必通)"
	if rc.begins_with("USTC2-"):
		return "复制房间码 USTC2 (IPv6 双向打洞 / 跨网直连)"
	if _cached_ipv6 != "":
		return "复制房间码 (含 IPv4+IPv6)"
	return "复制房间码 (含 IPv4)"


func _get_empty_lan_hint_text() -> String:
	var nm := _get_net()
	var busy := nm != null and bool(nm.get("lan_discovery_port_busy"))
	if busy:
		return "端口 7778 被同机其他窗口占用 · 请直接使用下方 127.0.0.1 或房间码连接"
	var is_campus := nm != null and nm.has_method("is_campus_cgnat_network") and bool(nm.call("is_campus_cgnat_network"))
	if is_campus:
		return "未搜到局域网房间 · 校园网 (eduroam/ustcnet) 会拦截广播搜房，请在下方粘贴房主「房间码」或直接输入房主大厅显示的 IPv4 / IPv6 直连"
	return "未发现局域网房间 · 正在多网卡雷达监听中 (也可在下方直接输入房主 IP 或房间码直连)"


func _start_lan_scan() -> void:
	var nm := _get_net()
	if nm != null and nm.has_method("start_lan_discovery"):
		nm.call("start_lan_discovery")
		if nm.has_method("get_discovered_lan_rooms"):
			var rooms: Variant = nm.call("get_discovered_lan_rooms")
			if rooms is Array:
				_populate_lan_rooms(rooms as Array)


func _stop_lan_scan() -> void:
	var nm := _get_net()
	if nm != null and nm.has_method("stop_lan_discovery"):
		nm.call("stop_lan_discovery")


func _set_host_status(msg: String, col: Color) -> void:
	if _host_status_label != null:
		_host_status_label.text = msg
		_host_status_label.visible = msg != ""
		_host_status_label.add_theme_color_override("font_color", col)
	lobby_status_changed.emit(msg)


func _set_join_status(msg: String, col: Color) -> void:
	if _join_status_label != null:
		_join_status_label.text = msg
		_join_status_label.visible = msg != ""
		_join_status_label.add_theme_color_override("font_color", col)
	lobby_status_changed.emit(msg)


func _read_port(edit: LineEdit, fallback: int) -> int:
	if edit == null:
		return fallback
	var s := edit.text.strip_edges()
	if s.is_valid_int():
		return clampi(s.to_int(), 1024, 65535)
	return fallback


# ---------------------------------------------------------------------------
# AAA Styled Widget Builders
# ---------------------------------------------------------------------------
func _make_section_header(title: String) -> _Kit.SectionHeader:
	var sh := _Kit.SectionHeader.new()
	sh.title_text = title
	sh.cjk_font = _cjk_font
	return sh


func _make_dim_label(text: String, font_size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", _Kit.COL_IVORY_MUTED)
	return l


func _make_labeled_input(parent: HBoxContainer, title: String, default_val: String, stretch: float) -> LineEdit:
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_stretch_ratio = stretch
	col.add_theme_constant_override("separation", 4)
	parent.add_child(col)
	col.add_child(_make_dim_label(title, 11))
	var le := LineEdit.new()
	le.text = default_val
	_Kit.style_line_edit(le)
	col.add_child(le)
	return le


func _add_chip_row(parent: VBoxContainer, label_text: String, options: Array, dict_out: Dictionary, on_pick: Callable) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)

	var lbl := _make_dim_label(label_text, 12)
	lbl.custom_minimum_size.x = 68.0
	lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(lbl)

	var tabs := HBoxContainer.new()
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.add_theme_constant_override("separation", 6)
	row.add_child(tabs)
	_populate_chips(tabs, options, dict_out, on_pick)


func _populate_chips(parent: HBoxContainer, options: Array, dict_out: Dictionary, on_pick: Callable) -> void:
	for opt in options:
		var key := str(opt["key"])
		var chip := _Kit.SkewChipButton.new()
		chip.label_text = str(opt["label"])
		chip.cjk_font = _cjk_font
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		chip.custom_minimum_size.y = 30.0
		chip.pressed.connect(func() -> void: on_pick.call(key))
		parent.add_child(chip)
		dict_out[key] = chip


func _refresh_chips(group: Dictionary, selected_key: String) -> void:
	for k in group.keys():
		var chip := group[k] as _Kit.SkewChipButton
		if chip != null:
			chip.set_selected(str(k) == selected_key)


func _make_gold_cta(text: String, height: float) -> _Kit.KineticButton:
	var btn := _Kit.KineticButton.new()
	btn.variant = "primary_gold"
	btn.label_text = text
	btn.cjk_font = _cjk_font
	btn.custom_minimum_size.y = height
	return btn


func _make_secondary_btn(text: String, height: float, danger: bool = false) -> _Kit.KineticButton:
	var btn := _Kit.KineticButton.new()
	btn.variant = "danger" if danger else "secondary"
	btn.label_text = text
	btn.cjk_font = _cjk_font
	btn.custom_minimum_size.y = height
	return btn


func _make_brass_btn(text: String, width: float) -> _Kit.KineticButton:
	var btn := _Kit.KineticButton.new()
	btn.variant = "brass"
	btn.label_text = text
	btn.cjk_font = _cjk_font
	btn.custom_minimum_size = Vector2(width, 26.0)
	return btn

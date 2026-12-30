class_name LobbyPanel
extends VBoxContainer
## AAA Tactical Multiplayer Room Creator, LAN Radar Browser & Live Squad Roster
## Warm Obsidian + Brushed Satin Gold + Champagne Rim + Faction Shields + 3-Bar Ping Signal
## Works seamlessly with NetworkManager autoload (ENet dual-stack IPv4/IPv6 + UDP 7778 LAN discovery)
## while compiling 100% standalone via --check-only (zero bare autoload identifiers).

const _Kit := preload("res://scripts/ui/aaa_ui_kit.gd")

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

var _host_mode_btns: Dictionary = {}
var _host_maxp_btns: Dictionary = {}
var _host_bots_btns: Dictionary = {}
var _host_target_btns: Dictionary = {}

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
var _host_status_label: Label = null

# Join Browser Widgets
var _join_nick_edit: LineEdit = null
var _lan_list_box: VBoxContainer = null
var _lan_empty_label: Label = null
var _join_addr_edit: LineEdit = null
var _join_port_edit: LineEdit = null
var _join_status_label: Label = null
var _join_connect_btn: _Kit.KineticButton = null

# Active Lobby Widgets (Host & Client)
var _lobby_header_label: Label = null
var _lobby_sub_label: Label = null
var _lobby_addr_strip: VBoxContainer = null
var _lobby_ipv4_label: Label = null
var _lobby_ipv4_copy: _Kit.KineticButton = null
var _lobby_ipv6_row: HBoxContainer = null
var _lobby_ipv6_label: Label = null
var _lobby_ipv6_copy: _Kit.KineticButton = null
var _lobby_room_code_btn: _Kit.KineticButton = null
var _roster_box: VBoxContainer = null
var _lobby_wait_label: Label = null
var _lobby_switch_team_btn: _Kit.KineticButton = null
var _lobby_start_btn: _Kit.KineticButton = null
var _lobby_leave_btn: _Kit.KineticButton = null

var _copy_feedback_timer: float = 0.0
var _cached_ipv4: String = "127.0.0.1"
var _cached_ipv6: String = ""
var _cached_room_code: String = ""
var _active_lobby_port: int = 7777
var _net_connected: bool = false
var _was_active_lobby: bool = false


func _get_net() -> Node:
	return get_node_or_null("/root/NetworkManager")


func _ready() -> void:
	add_theme_constant_override("separation", 9)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var al := get_node_or_null("/root/AssetLibrary")
	_cjk_font = al.call("get_cjk_font") as Font if al != null else ThemeDB.fallback_font
	_build_ui()
	_connect_net_signals()
	refresh_local_addresses()
	sync_view_from_network()


func _exit_tree() -> void:
	_disconnect_net_signals()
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
			if _lobby_ipv4_copy != null:
				_lobby_ipv4_copy.set_label("复制 IPv4")
			if _lobby_ipv6_copy != null:
				_lobby_ipv6_copy.set_label("复制 IPv6")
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
	if nm != null and nm.has_method("get_local_addresses"):
		var addrs: Variant = nm.call("get_local_addresses")
		if addrs is Dictionary:
			var d := addrs as Dictionary
			_cached_ipv4 = str(d.get("primary_ipv4", "127.0.0.1"))
			_cached_ipv6 = str(d.get("primary_ipv6", ""))
	_cached_room_code = _get_current_room_code()

	if _ipv4_value_label != null:
		_ipv4_value_label.text = "%s:%d" % [_cached_ipv4, setup_port]
	if _ipv6_row != null and _ipv6_value_label != null:
		if _cached_ipv6 != "":
			_ipv6_row.visible = true
			_ipv6_value_label.text = "[%s]:%d" % [_cached_ipv6, setup_port]
		else:
			_ipv6_row.visible = false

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
	if _lobby_room_code_btn != null and _copy_feedback_timer <= 0.0:
		_lobby_room_code_btn.set_label(_default_room_code_btn_label())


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
	var nick := _host_nick_edit.text.strip_edges() if _host_nick_edit != null else "科大战士"
	if nick == "":
		nick = "科大战士"
	var rname := _host_room_edit.text.strip_edges() if _host_room_edit != null else "中科大东区战局"
	if rname == "":
		rname = "%s的房间" % nick
	return {
		"host_name": nick,
		"room_name": rname,
		"port": _read_port(_host_port_edit, 7777),
		"mode": _host_mode,
		"max_players": _host_max_players,
		"bot_count": _host_bot_count,
		"target_score": _host_target_score,
		"difficulty": "normal",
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
		"room_code": _get_current_room_code(),
		"host_settings": get_host_form_settings(),
	}


# ---------------------------------------------------------------------------
# NetworkManager Signal Wiring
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
	]
	for pair: Array in pairs:
		var sig_name: String = pair[0]
		var cb: Callable = pair[1]
		if nm.has_signal(sig_name) and nm.is_connected(sig_name, cb):
			nm.disconnect(sig_name, cb)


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
	_host_nick_edit = _make_labeled_input(row1, "干员呼号", "科大战士", 1.0)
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

	# 本机联机坐标盒 (Brushed-Brass Copy Chips!)
	_host_setup_view.add_child(_make_section_header("本机联机地址"))

	var addr_card := _Kit.ChamferPanel.new()
	addr_card.bg_color = Color(0.045, 0.055, 0.078, 0.84)
	addr_card.cut_tr = 10.0
	addr_card.cut_bl = 10.0
	addr_card.show_header_stripes = false
	addr_card.show_shadow = false
	addr_card.configure_margins(12.0, 8.0, 12.0, 8.0)
	_host_setup_view.add_child(addr_card)

	var av := VBoxContainer.new()
	av.add_theme_constant_override("separation", 6)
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
	_ipv4_value_label.add_theme_color_override("font_color", _Kit.COL_IVORY)
	v4_row.add_child(_ipv4_value_label)
	_ipv4_copy_btn = _make_brass_btn("复制", 62.0)
	_ipv4_copy_btn.pressed.connect(_on_copy_ipv4)
	v4_row.add_child(_ipv4_copy_btn)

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
	_ipv6_value_label.add_theme_color_override("font_color", _Kit.COL_CHAMPAGNE)
	_ipv6_row.add_child(_ipv6_value_label)
	_ipv6_copy_btn = _make_brass_btn("复制", 62.0)
	_ipv6_copy_btn.pressed.connect(_on_copy_ipv6)
	_ipv6_row.add_child(_ipv6_copy_btn)

	var tip := Label.new()
	tip.text = "同路由器自动搜房 · 校园网 (eduroam/ustcnet) 请用房间码或 IPv6 直连"
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.add_theme_font_size_override("font_size", 10)
	tip.add_theme_color_override("font_color", Color(0.72, 0.70, 0.65, 0.84))
	av.add_child(tip)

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


func _build_join_browser_view() -> void:
	_join_browser_view = VBoxContainer.new()
	_join_browser_view.name = "JoinBrowserView"
	_join_browser_view.visible = false
	_join_browser_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_join_browser_view.add_theme_constant_override("separation", 9)
	add_child(_join_browser_view)

	var nick_row := HBoxContainer.new()
	_join_browser_view.add_child(nick_row)
	_join_nick_edit = _make_labeled_input(nick_row, "干员呼号", "科大校友", 1.0)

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

	# Chamfered Server List Box
	var lan_panel := _Kit.ChamferPanel.new()
	lan_panel.bg_color = Color(0.042, 0.052, 0.072, 0.86)
	lan_panel.cut_tr = 10.0
	lan_panel.cut_bl = 10.0
	lan_panel.show_header_stripes = false
	lan_panel.show_shadow = false
	lan_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lan_panel.custom_minimum_size.y = 175.0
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
	_lan_empty_label.add_theme_color_override("font_color", _Kit.COL_IVORY_MUTED)
	_lan_list_box.add_child(_lan_empty_label)

	# Manual Direct Connect (房间码 / IPv4 / 校园网 IPv6)
	_join_browser_view.add_child(_make_section_header("直连房间 (房间码 / IPv4 / 校园网 IPv6)"))

	var addr_row := HBoxContainer.new()
	addr_row.add_theme_constant_override("separation", 8)
	_join_browser_view.add_child(addr_row)
	_join_addr_edit = _make_labeled_input(addr_row, "房间码或房主地址 (支持 USTC-xxx / IPv4 / [IPv6])", "127.0.0.1", 1.60)
	_join_port_edit = _make_labeled_input(addr_row, "端口", "7777", 0.45)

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
	hdr_card.bg_color = Color(0.045, 0.056, 0.080, 0.88)
	hdr_card.cut_tr = 10.0
	hdr_card.cut_bl = 10.0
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
	_lobby_header_label.add_theme_color_override("font_color", _Kit.COL_IVORY)
	hv.add_child(_lobby_header_label)

	_lobby_sub_label = Label.new()
	_lobby_sub_label.text = "东区广场 · 红蓝对抗 TDM · 1/8人 · AI 补位 4 · 目标 25"
	_lobby_sub_label.add_theme_font_size_override("font_size", 11)
	_lobby_sub_label.add_theme_color_override("font_color", _Kit.COL_CHAMPAGNE)
	hv.add_child(_lobby_sub_label)

	_lobby_addr_strip = VBoxContainer.new()
	_lobby_addr_strip.add_theme_constant_override("separation", 5)
	hv.add_child(_lobby_addr_strip)

	# Readable IPv4 Line + Copy Button
	var lobby_v4_row := HBoxContainer.new()
	lobby_v4_row.add_theme_constant_override("separation", 6)
	_lobby_addr_strip.add_child(lobby_v4_row)
	var lv4_tag := _make_dim_label("IPv4", 11)
	lv4_tag.custom_minimum_size.x = 34.0
	lv4_tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lobby_v4_row.add_child(lv4_tag)
	_lobby_ipv4_label = Label.new()
	_lobby_ipv4_label.text = "127.0.0.1:7777"
	_lobby_ipv4_label.clip_text = true
	_lobby_ipv4_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_lobby_ipv4_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lobby_ipv4_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_lobby_ipv4_label.add_theme_font_size_override("font_size", 11)
	_lobby_ipv4_label.add_theme_color_override("font_color", _Kit.COL_IVORY)
	lobby_v4_row.add_child(_lobby_ipv4_label)
	_lobby_ipv4_copy = _make_brass_btn("复制 IPv4", 74.0)
	_lobby_ipv4_copy.custom_minimum_size.y = 24.0
	_lobby_ipv4_copy.pressed.connect(_on_copy_ipv4)
	lobby_v4_row.add_child(_lobby_ipv4_copy)

	# Readable IPv6 Line + Copy Button (visible when campus IPv6 available)
	_lobby_ipv6_row = HBoxContainer.new()
	_lobby_ipv6_row.add_theme_constant_override("separation", 6)
	_lobby_addr_strip.add_child(_lobby_ipv6_row)
	var lv6_tag := _make_dim_label("IPv6", 11)
	lv6_tag.custom_minimum_size.x = 34.0
	lv6_tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_lobby_ipv6_row.add_child(lv6_tag)
	_lobby_ipv6_label = Label.new()
	_lobby_ipv6_label.text = ""
	_lobby_ipv6_label.clip_text = true
	_lobby_ipv6_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_lobby_ipv6_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lobby_ipv6_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_lobby_ipv6_label.add_theme_font_size_override("font_size", 11)
	_lobby_ipv6_label.add_theme_color_override("font_color", _Kit.COL_CHAMPAGNE)
	_lobby_ipv6_row.add_child(_lobby_ipv6_label)
	_lobby_ipv6_copy = _make_brass_btn("复制 IPv6", 74.0)
	_lobby_ipv6_copy.custom_minimum_size.y = 24.0
	_lobby_ipv6_copy.pressed.connect(_on_copy_ipv6)
	_lobby_ipv6_row.add_child(_lobby_ipv6_copy)

	# Prominent One-Click Room Code Copy (Bundles IPv4 + IPv6 for eduroam/ustcnet!)
	_lobby_room_code_btn = _make_brass_btn("复制房间码 (含 IPv4+IPv6)", 180.0)
	_lobby_room_code_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lobby_room_code_btn.custom_minimum_size.y = 28.0
	_lobby_room_code_btn.pressed.connect(_on_copy_room_code)
	_lobby_addr_strip.add_child(_lobby_room_code_btn)

	_active_lobby_view.add_child(_make_section_header("出战小队名单"))

	# Squad Roster Scroll Area
	var roster_panel := _Kit.ChamferPanel.new()
	roster_panel.bg_color = Color(0.042, 0.052, 0.072, 0.84)
	roster_panel.cut_tr = 10.0
	roster_panel.cut_bl = 10.0
	roster_panel.show_header_stripes = false
	roster_panel.show_shadow = false
	roster_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	roster_panel.custom_minimum_size.y = 200.0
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
		card.bg_color = _Kit.COL_OBSIDIAN_CARD
		card.rim_color = _Kit.COL_GOLD_BRIGHT if in_match else Color(0.22, 0.86, 0.48, 0.55)
		card.top_accent_color = _Kit.COL_GOLD_BRIGHT if in_match else _Kit.COL_EMERALD
		card.cut_tr = 8.0
		card.cut_bl = 8.0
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
func _on_create_room_pressed() -> void:
	var nm := _get_net()
	if nm == null or not nm.has_method("host_room"):
		_set_host_status("网络模块未加载", _Kit.COL_CRIMSON)
		return
	var settings := get_host_form_settings()
	var err: int = int(nm.call("host_room", settings))
	if err != OK:
		_set_host_status("创建房间失败 (端口 %d 可能被占用，可尝试换端口)" % int(settings["port"]), _Kit.COL_CRIMSON)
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
	var nick := _join_nick_edit.text.strip_edges() if _join_nick_edit != null else "科大校友"
	if nick == "":
		nick = "科大校友"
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

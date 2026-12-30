class_name LobbyPanel
extends VBoxContainer
## PvZ: Garden Warfare-Styled Multiplayer Room Creator, LAN Browser & Live Lobby Roster
## Works seamlessly with NetworkManager autoload (ENet dual-stack IPv4/IPv6 + UDP 7778 LAN discovery)
## while compiling 100% standalone via --check-only (zero bare autoload identifiers).

signal multiplayer_match_start_requested(settings: Dictionary)
signal multiplayer_leave_requested()
signal lobby_status_changed(status_text: String)

const COL_SLATE_DARK := Color(0.055, 0.072, 0.105, 0.88)
const COL_SLATE_CARD := Color(0.078, 0.102, 0.148, 0.84)
const COL_BORDER := Color(1.0, 1.0, 1.0, 0.18)
const COL_COBALT := Color(0.11, 0.46, 0.92, 1.0)
const COL_AZURE := Color(0.24, 0.78, 0.98, 1.0)
const COL_GOLD := Color(0.96, 0.74, 0.22, 1.0)
const COL_EMERALD := Color(0.20, 0.88, 0.46, 1.0)
const COL_CRIMSON := Color(0.92, 0.25, 0.22, 1.0)
const COL_WHITE := Color(0.97, 0.98, 1.0, 1.0)
const COL_MUTED := Color(0.72, 0.78, 0.86, 0.92)

var _active_tab: String = "host" # "host" | "join"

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
var _ipv4_copy_btn: Button = null
var _ipv6_row: HBoxContainer = null
var _ipv6_value_label: Label = null
var _ipv6_copy_btn: Button = null
var _host_status_label: Label = null

# Join Browser Widgets
var _join_nick_edit: LineEdit = null
var _lan_list_box: VBoxContainer = null
var _lan_empty_label: Label = null
var _join_addr_edit: LineEdit = null
var _join_port_edit: LineEdit = null
var _join_status_label: Label = null
var _join_connect_btn: Button = null

# Active Lobby Widgets (shared cleanly by Host & Client)
var _lobby_header_label: Label = null
var _lobby_sub_label: Label = null
var _lobby_addr_strip: HBoxContainer = null
var _lobby_ipv4_copy: Button = null
var _lobby_ipv6_copy: Button = null
var _roster_box: VBoxContainer = null
var _lobby_wait_label: Label = null
var _lobby_switch_team_btn: Button = null
var _lobby_start_btn: Button = null
var _lobby_leave_btn: Button = null

var _copy_feedback_timer: float = 0.0
var _cached_ipv4: String = "127.0.0.1"
var _cached_ipv6: String = ""
var _net_connected: bool = false


func _get_net() -> Node:
	return get_node_or_null("/root/NetworkManager")


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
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
				_ipv4_copy_btn.text = "复制"
			if _ipv6_copy_btn != null:
				_ipv6_copy_btn.text = "复制"
			if _lobby_ipv4_copy != null:
				_lobby_ipv4_copy.text = "复制 IPv4"
			if _lobby_ipv6_copy != null:
				_lobby_ipv6_copy.text = "复制 IPv6"
	if _lobby_wait_label != null and _lobby_wait_label.visible:
		var pulse := 0.70 + 0.30 * sin(Time.get_ticks_msec() * 0.005)
		_lobby_wait_label.modulate.a = pulse


# ---------------------------------------------------------------------------
# Public API (Called by GameHUD & QA)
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
	var port := _read_port(_host_port_edit, 7777)
	var nm := _get_net()
	if nm != null and nm.has_method("get_local_addresses"):
		var addrs: Variant = nm.call("get_local_addresses")
		if addrs is Dictionary:
			var d := addrs as Dictionary
			_cached_ipv4 = str(d.get("primary_ipv4", "127.0.0.1"))
			_cached_ipv6 = str(d.get("primary_ipv6", ""))
	if _ipv4_value_label != null:
		_ipv4_value_label.text = "%s:%d" % [_cached_ipv4, port]
	if _ipv6_row != null and _ipv6_value_label != null:
		if _cached_ipv6 != "":
			_ipv6_row.visible = true
			_ipv6_value_label.text = "[%s]:%d" % [_cached_ipv6, port]
		else:
			_ipv6_row.visible = false
	if _lobby_ipv6_copy != null:
		_lobby_ipv6_copy.visible = _cached_ipv6 != ""


func sync_view_from_network() -> void:
	var nm := _get_net()
	var is_host := nm != null and bool(nm.call("is_host"))
	var is_client := nm != null and bool(nm.call("is_client"))

	if is_host or is_client:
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


func _on_lan_rooms_updated(rooms: Array) -> void:
	_populate_lan_rooms(rooms)


func _on_connected_to_host() -> void:
	_stop_lan_scan()
	if _join_connect_btn != null:
		_join_connect_btn.disabled = false
		_join_connect_btn.text = "连接房间"
	_set_join_status("已连接房主，正在同步房间成员...", COL_EMERALD)
	sync_view_from_network()


func _on_connection_failed(reason: String) -> void:
	if _join_connect_btn != null:
		_join_connect_btn.disabled = false
		_join_connect_btn.text = "连接房间"
	_set_join_status(reason if reason != "" else "连接失败，请检查地址与端口", COL_CRIMSON)
	sync_view_from_network()


func _on_disconnected_from_network(reason: String) -> void:
	if _join_connect_btn != null:
		_join_connect_btn.disabled = false
		_join_connect_btn.text = "连接房间"
	if reason != "" and reason != "left":
		_set_join_status("连接已断开: " + reason, COL_GOLD)
	sync_view_from_network()
	if _active_tab == "join":
		_start_lan_scan()


# ---------------------------------------------------------------------------
# UI Construction
# ---------------------------------------------------------------------------
func _build_ui() -> void:
	_build_host_setup_view()
	_build_join_browser_view()
	_build_active_lobby_view()


func _build_host_setup_view() -> void:
	_host_setup_view = VBoxContainer.new()
	_host_setup_view.name = "HostSetupView"
	_host_setup_view.add_theme_constant_override("separation", 8)
	add_child(_host_setup_view)

	# Row 1: Nickname + Room Name
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 8)
	_host_setup_view.add_child(row1)

	_host_nick_edit = _make_labeled_input(row1, "玩家昵称", "科大战士", 1.0)
	_host_room_edit = _make_labeled_input(row1, "房间名称", "中科大东区战局", 1.35)

	# Row 2: Port + Mode
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 8)
	_host_setup_view.add_child(row2)

	_host_port_edit = _make_labeled_input(row2, "联机端口", "7777", 0.55)
	_host_port_edit.text_changed.connect(func(_t: String) -> void: refresh_local_addresses())

	var mode_col := VBoxContainer.new()
	mode_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mode_col.size_flags_stretch_ratio = 1.45
	mode_col.add_theme_constant_override("separation", 3)
	row2.add_child(mode_col)
	mode_col.add_child(_make_dim_label("对战模式", 11))
	var mode_tabs := HBoxContainer.new()
	mode_tabs.add_theme_constant_override("separation", 6)
	mode_col.add_child(mode_tabs)
	_populate_tabs(mode_tabs, [
		{"key": "ffa", "label": "单人混战 FFA"},
		{"key": "tdm", "label": "红蓝对抗 TDM"},
	], _host_mode_btns, func(k: String) -> void:
		_host_mode = k
		_refresh_tabs(_host_mode_btns, k)
	)

	# Selector rows: Max Players / AI Bots / Target Kills
	_add_selector_row(_host_setup_view, "人数上限", [
		{"key": "2", "label": "2人"},
		{"key": "4", "label": "4人"},
		{"key": "6", "label": "6人"},
		{"key": "8", "label": "8人"},
	], _host_maxp_btns, func(k: String) -> void:
		_host_max_players = int(k)
		_refresh_tabs(_host_maxp_btns, k)
	)

	_add_selector_row(_host_setup_view, "AI 补位", [
		{"key": "0", "label": "0"},
		{"key": "2", "label": "2"},
		{"key": "4", "label": "4"},
		{"key": "6", "label": "6"},
	], _host_bots_btns, func(k: String) -> void:
		_host_bot_count = int(k)
		_refresh_tabs(_host_bots_btns, k)
	)

	_add_selector_row(_host_setup_view, "目标击杀", [
		{"key": "15", "label": "15 击杀"},
		{"key": "25", "label": "25 击杀"},
	], _host_target_btns, func(k: String) -> void:
		_host_target_score = int(k)
		_refresh_tabs(_host_target_btns, k)
	)

	# 本机地址信息盒 (IPv4 + IPv6 + Copy buttons + tip)
	var addr_card := PanelContainer.new()
	var asb := StyleBoxFlat.new()
	asb.bg_color = COL_SLATE_DARK
	asb.border_color = Color(0.24, 0.78, 0.98, 0.45)
	asb.set_border_width_all(1)
	asb.border_width_left = 3
	asb.set_corner_radius_all(3)
	asb.content_margin_left = 10.0
	asb.content_margin_right = 10.0
	asb.content_margin_top = 7.0
	asb.content_margin_bottom = 7.0
	addr_card.add_theme_stylebox_override("panel", asb)
	_host_setup_view.add_child(addr_card)

	var av := VBoxContainer.new()
	av.add_theme_constant_override("separation", 5)
	addr_card.add_child(av)

	# IPv4 row
	var v4_row := HBoxContainer.new()
	v4_row.add_theme_constant_override("separation", 8)
	av.add_child(v4_row)
	var v4_tag := _make_dim_label("局域网 IPv4", 11)
	v4_tag.custom_minimum_size.x = 76.0
	v4_row.add_child(v4_tag)
	_ipv4_value_label = Label.new()
	_ipv4_value_label.text = "127.0.0.1:7777"
	_ipv4_value_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ipv4_value_label.add_theme_font_size_override("font_size", 12)
	_ipv4_value_label.add_theme_color_override("font_color", COL_WHITE)
	v4_row.add_child(_ipv4_value_label)
	_ipv4_copy_btn = _make_small_btn("复制")
	_ipv4_copy_btn.pressed.connect(_on_copy_ipv4)
	v4_row.add_child(_ipv4_copy_btn)

	# IPv6 row (auto-hidden when unavailable)
	_ipv6_row = HBoxContainer.new()
	_ipv6_row.add_theme_constant_override("separation", 8)
	av.add_child(_ipv6_row)
	var v6_tag := _make_dim_label("校园网 IPv6", 11)
	v6_tag.custom_minimum_size.x = 76.0
	_ipv6_row.add_child(v6_tag)
	_ipv6_value_label = Label.new()
	_ipv6_value_label.text = ""
	_ipv6_value_label.clip_text = true
	_ipv6_value_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ipv6_value_label.add_theme_font_size_override("font_size", 11)
	_ipv6_value_label.add_theme_color_override("font_color", COL_AZURE)
	_ipv6_row.add_child(_ipv6_value_label)
	_ipv6_copy_btn = _make_small_btn("复制")
	_ipv6_copy_btn.pressed.connect(_on_copy_ipv6)
	_ipv6_row.add_child(_ipv6_copy_btn)

	var tip := Label.new()
	tip.text = "同局域网自动搜房 · 跨网可用校园网 IPv6 或 Tailscale"
	tip.add_theme_font_size_override("font_size", 10)
	tip.add_theme_color_override("font_color", Color(0.68, 0.76, 0.86, 0.82))
	av.add_child(tip)

	_host_status_label = Label.new()
	_host_status_label.text = ""
	_host_status_label.visible = false
	_host_status_label.add_theme_font_size_override("font_size", 12)
	_host_status_label.add_theme_color_override("font_color", COL_GOLD)
	_host_setup_view.add_child(_host_status_label)

	var create_btn := _make_primary_btn("创建房间", 42.0)
	create_btn.pressed.connect(_on_create_room_pressed)
	_host_setup_view.add_child(create_btn)

	_refresh_tabs(_host_mode_btns, _host_mode)
	_refresh_tabs(_host_maxp_btns, str(_host_max_players))
	_refresh_tabs(_host_bots_btns, str(_host_bot_count))
	_refresh_tabs(_host_target_btns, str(_host_target_score))


func _build_join_browser_view() -> void:
	_join_browser_view = VBoxContainer.new()
	_join_browser_view.name = "JoinBrowserView"
	_join_browser_view.visible = false
	_join_browser_view.add_theme_constant_override("separation", 8)
	add_child(_join_browser_view)

	# Nickname input
	var nick_row := HBoxContainer.new()
	_join_browser_view.add_child(nick_row)
	_join_nick_edit = _make_labeled_input(nick_row, "玩家昵称", "科大校友", 1.0)

	# LAN Auto-Discovery Section Header + Refresh
	var lan_hdr := HBoxContainer.new()
	lan_hdr.add_theme_constant_override("separation", 8)
	_join_browser_view.add_child(lan_hdr)
	var bar := ColorRect.new()
	bar.custom_minimum_size = Vector2(3.0, 14.0)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.color = COL_AZURE
	lan_hdr.add_child(bar)
	var lan_lbl := Label.new()
	lan_lbl.text = "局域网自动搜房"
	lan_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lan_lbl.add_theme_font_size_override("font_size", 13)
	lan_lbl.add_theme_color_override("font_color", COL_WHITE)
	lan_hdr.add_child(lan_lbl)
	var refresh_btn := _make_small_btn("刷新")
	refresh_btn.pressed.connect(_start_lan_scan)
	lan_hdr.add_child(refresh_btn)

	# LAN Room List Card
	var lan_panel := PanelContainer.new()
	lan_panel.custom_minimum_size.y = 112.0
	var lsb := StyleBoxFlat.new()
	lsb.bg_color = COL_SLATE_DARK
	lsb.border_color = COL_BORDER
	lsb.set_border_width_all(1)
	lsb.set_corner_radius_all(3)
	lsb.content_margin_left = 8.0
	lsb.content_margin_right = 8.0
	lsb.content_margin_top = 6.0
	lsb.content_margin_bottom = 6.0
	lan_panel.add_theme_stylebox_override("panel", lsb)
	_join_browser_view.add_child(lan_panel)

	var lan_scroll := ScrollContainer.new()
	lan_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lan_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lan_panel.add_child(lan_scroll)

	_lan_list_box = VBoxContainer.new()
	_lan_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lan_list_box.add_theme_constant_override("separation", 6)
	lan_scroll.add_child(_lan_list_box)

	_lan_empty_label = Label.new()
	_lan_empty_label.text = "正在扫描局域网房间... (本机双开可直接下方 127.0.0.1 连接)"
	_lan_empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lan_empty_label.add_theme_font_size_override("font_size", 11)
	_lan_empty_label.add_theme_color_override("font_color", COL_MUTED)
	_lan_list_box.add_child(_lan_empty_label)

	# Manual Direct Connect (IPv4 / [IPv6]:port)
	var direct_hdr := HBoxContainer.new()
	direct_hdr.add_theme_constant_override("separation", 8)
	_join_browser_view.add_child(direct_hdr)
	var dbar := ColorRect.new()
	dbar.custom_minimum_size = Vector2(3.0, 14.0)
	dbar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dbar.color = COL_GOLD
	direct_hdr.add_child(dbar)
	var dlbl := Label.new()
	dlbl.text = "手动直连 (IPv4 / 校园网 IPv6)"
	dlbl.add_theme_font_size_override("font_size", 13)
	dlbl.add_theme_color_override("font_color", COL_WHITE)
	direct_hdr.add_child(dlbl)

	var addr_row := HBoxContainer.new()
	addr_row.add_theme_constant_override("separation", 8)
	_join_browser_view.add_child(addr_row)
	_join_addr_edit = _make_labeled_input(addr_row, "房主地址 (支持 127.0.0.1 / IPv4 / [IPv6])", "127.0.0.1", 1.55)
	_join_port_edit = _make_labeled_input(addr_row, "端口", "7777", 0.50)

	_join_status_label = Label.new()
	_join_status_label.text = ""
	_join_status_label.visible = false
	_join_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_join_status_label.add_theme_font_size_override("font_size", 12)
	_join_status_label.add_theme_color_override("font_color", COL_GOLD)
	_join_browser_view.add_child(_join_status_label)

	_join_connect_btn = _make_primary_btn("连接房间", 42.0)
	_join_connect_btn.pressed.connect(_on_direct_connect_pressed)
	_join_browser_view.add_child(_join_connect_btn)


func _build_active_lobby_view() -> void:
	_active_lobby_view = VBoxContainer.new()
	_active_lobby_view.name = "ActiveLobbyView"
	_active_lobby_view.visible = false
	_active_lobby_view.add_theme_constant_override("separation", 8)
	add_child(_active_lobby_view)

	# Room Summary Banner
	var hdr_card := PanelContainer.new()
	var hsb := StyleBoxFlat.new()
	hsb.bg_color = COL_SLATE_DARK
	hsb.border_color = COL_GOLD
	hsb.border_width_left = 4
	hsb.border_width_bottom = 1
	hsb.set_corner_radius_all(3)
	hsb.content_margin_left = 12.0
	hsb.content_margin_right = 12.0
	hsb.content_margin_top = 8.0
	hsb.content_margin_bottom = 8.0
	hdr_card.add_theme_stylebox_override("panel", hsb)
	_active_lobby_view.add_child(hdr_card)

	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", 4)
	hdr_card.add_child(hv)

	_lobby_header_label = Label.new()
	_lobby_header_label.text = "中科大东区战局"
	_lobby_header_label.add_theme_font_size_override("font_size", 16)
	_lobby_header_label.add_theme_color_override("font_color", COL_WHITE)
	hv.add_child(_lobby_header_label)

	_lobby_sub_label = Label.new()
	_lobby_sub_label.text = "红蓝对抗 TDM · 1/8人 · AI 补位 4 · 目标 25"
	_lobby_sub_label.add_theme_font_size_override("font_size", 11)
	_lobby_sub_label.add_theme_color_override("font_color", COL_AZURE)
	hv.add_child(_lobby_sub_label)

	# Host Quick-Copy Address Row
	_lobby_addr_strip = HBoxContainer.new()
	_lobby_addr_strip.add_theme_constant_override("separation", 8)
	hv.add_child(_lobby_addr_strip)

	_lobby_ipv4_copy = _make_small_btn("复制 IPv4")
	_lobby_ipv4_copy.pressed.connect(_on_copy_ipv4)
	_lobby_addr_strip.add_child(_lobby_ipv4_copy)

	_lobby_ipv6_copy = _make_small_btn("复制 IPv6")
	_lobby_ipv6_copy.pressed.connect(_on_copy_ipv6)
	_lobby_addr_strip.add_child(_lobby_ipv6_copy)

	# Player Roster Box
	var roster_panel := PanelContainer.new()
	roster_panel.custom_minimum_size.y = 148.0
	var rsb := StyleBoxFlat.new()
	rsb.bg_color = COL_SLATE_DARK
	rsb.border_color = COL_BORDER
	rsb.set_border_width_all(1)
	rsb.set_corner_radius_all(3)
	rsb.content_margin_left = 8.0
	rsb.content_margin_right = 8.0
	rsb.content_margin_top = 6.0
	rsb.content_margin_bottom = 6.0
	roster_panel.add_theme_stylebox_override("panel", rsb)
	_active_lobby_view.add_child(roster_panel)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	roster_panel.add_child(scroll)

	_roster_box = VBoxContainer.new()
	_roster_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_roster_box.add_theme_constant_override("separation", 5)
	scroll.add_child(_roster_box)

	_lobby_wait_label = Label.new()
	_lobby_wait_label.text = "等待房主开始战斗..."
	_lobby_wait_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lobby_wait_label.visible = false
	_lobby_wait_label.add_theme_font_size_override("font_size", 13)
	_lobby_wait_label.add_theme_color_override("font_color", COL_GOLD)
	_active_lobby_view.add_child(_lobby_wait_label)

	# Primary Host Launch CTA
	_lobby_start_btn = _make_primary_btn("全员开始战斗", 44.0)
	_lobby_start_btn.pressed.connect(_on_host_start_pressed)
	_active_lobby_view.add_child(_lobby_start_btn)

	# Team Switch + Leave / Disband Row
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
# Dynamic Lists Population
# ---------------------------------------------------------------------------
func _populate_lan_rooms(rooms: Array) -> void:
	if _lan_list_box == null:
		return
	for child in _lan_list_box.get_children():
		child.queue_free()

	if rooms.is_empty():
		var nm := _get_net()
		var busy := nm != null and bool(nm.get("lan_discovery_port_busy"))
		_lan_empty_label = Label.new()
		_lan_empty_label.text = (
			"端口 7778 被同机其他窗口占用 · 请直接使用下方 127.0.0.1 连接房间"
			if busy else
			"未发现局域网房间 · 正在监听中 (同机双开可直接点下方连接 127.0.0.1)"
		)
		_lan_empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_lan_empty_label.add_theme_font_size_override("font_size", 11)
		_lan_empty_label.add_theme_color_override("font_color", COL_MUTED)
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

		var card := PanelContainer.new()
		var csb := StyleBoxFlat.new()
		csb.bg_color = COL_SLATE_CARD
		csb.border_color = COL_AZURE if not in_match else COL_GOLD
		csb.border_width_left = 3
		csb.border_width_bottom = 1
		csb.set_corner_radius_all(2)
		csb.content_margin_left = 10.0
		csb.content_margin_right = 8.0
		csb.content_margin_top = 5.0
		csb.content_margin_bottom = 5.0
		card.add_theme_stylebox_override("panel", csb)
		_lan_list_box.add_child(card)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		card.add_child(row)

		var info_v := VBoxContainer.new()
		info_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info_v.add_theme_constant_override("separation", 1)
		row.add_child(info_v)

		var title := Label.new()
		title.text = "%s  (%d/%d人)" % [r_name, r_cnt, r_max]
		title.add_theme_font_size_override("font_size", 12)
		title.add_theme_color_override("font_color", COL_WHITE)
		info_v.add_child(title)

		var meta := Label.new()
		meta.text = "房主: %s · %s · %s · %s:%d" % [
			r_host, r_mode, ("对战中" if in_match else "等待中"), r_addr, r_port
		]
		meta.add_theme_font_size_override("font_size", 10)
		meta.add_theme_color_override("font_color", COL_MUTED)
		info_v.add_child(meta)

		var join_btn := _make_small_btn("点击加入")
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

	if _lobby_header_label != null:
		_lobby_header_label.text = "%s  (%s)" % [r_name, "房主" if is_host else "已加入"]
	if _lobby_sub_label != null:
		_lobby_sub_label.text = "%s · 玩家 %d/%d · AI 补位 %d · 目标 %d" % [
			mode_zh, peers_dict.size(), max_p, bots, target
		]
	if _lobby_addr_strip != null:
		_lobby_addr_strip.visible = is_host
	if _lobby_start_btn != null:
		_lobby_start_btn.visible = is_host
	if _lobby_wait_label != null:
		_lobby_wait_label.visible = not is_host
	if _lobby_switch_team_btn != null:
		_lobby_switch_team_btn.visible = (mode_str == "tdm")
		_lobby_switch_team_btn.text = "切换阵营" if is_host else "切换红/蓝队"
	if _lobby_leave_btn != null:
		_lobby_leave_btn.text = "解散房间" if is_host else "离开房间"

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
		var pname := str(p.get("name", "战士_%d" % pid))
		var pteam := str(p.get("team", "blue")).to_lower()
		var pping := int(p.get("ping_ms", 0))
		var is_local := (pid == local_pid)

		var row_card := PanelContainer.new()
		var rsb := StyleBoxFlat.new()
		rsb.bg_color = Color(0.11, 0.28, 0.56, 0.42) if is_local else COL_SLATE_CARD
		var team_col := COL_AZURE if pteam == "blue" else (COL_CRIMSON if pteam == "red" else COL_GOLD)
		rsb.border_color = team_col
		rsb.border_width_left = 3
		rsb.set_corner_radius_all(2)
		rsb.content_margin_left = 10.0
		rsb.content_margin_right = 10.0
		rsb.content_margin_top = 4.0
		rsb.content_margin_bottom = 4.0
		row_card.add_theme_stylebox_override("panel", rsb)
		_roster_box.add_child(row_card)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row_card.add_child(row)

		var crown := Label.new()
		crown.text = "★ 房主" if pid == 1 else "● 玩家"
		crown.custom_minimum_size.x = 52.0
		crown.add_theme_font_size_override("font_size", 11)
		crown.add_theme_color_override("font_color", COL_GOLD if pid == 1 else COL_MUTED)
		row.add_child(crown)

		var name_l := Label.new()
		name_l.text = pname + (" (我)" if is_local else "")
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_l.add_theme_font_size_override("font_size", 13)
		name_l.add_theme_color_override("font_color", COL_WHITE)
		row.add_child(name_l)

		var team_l := Label.new()
		team_l.text = "蓝队" if pteam == "blue" else ("红队" if pteam == "red" else "混战")
		team_l.custom_minimum_size.x = 40.0
		team_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		team_l.add_theme_font_size_override("font_size", 11)
		team_l.add_theme_color_override("font_color", team_col)
		row.add_child(team_l)

		var ping_l := Label.new()
		ping_l.text = "本机" if pid == 1 else "%d ms" % pping
		ping_l.custom_minimum_size.x = 52.0
		ping_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		ping_l.add_theme_font_size_override("font_size", 11)
		ping_l.add_theme_color_override("font_color", COL_EMERALD if pping < 60 else (COL_GOLD if pping < 140 else COL_CRIMSON))
		row.add_child(ping_l)


# ---------------------------------------------------------------------------
# Actions & Handlers
# ---------------------------------------------------------------------------
func _on_create_room_pressed() -> void:
	var nm := _get_net()
	if nm == null or not nm.has_method("host_room"):
		_set_host_status("网络模块未加载", COL_CRIMSON)
		return
	var settings := get_host_form_settings()
	var err: int = int(nm.call("host_room", settings))
	if err != OK:
		_set_host_status("创建房间失败 (端口 %d 可能被占用，可尝试换端口)" % int(settings["port"]), COL_CRIMSON)
		return
	_set_host_status("", COL_EMERALD)
	refresh_local_addresses()
	sync_view_from_network()


func _on_direct_connect_pressed() -> void:
	var raw_addr := _join_addr_edit.text.strip_edges() if _join_addr_edit != null else "127.0.0.1"
	if raw_addr == "":
		raw_addr = "127.0.0.1"
	var port := _read_port(_join_port_edit, 7777)
	_join_address(raw_addr, port)


func _join_address(raw_addr: String, port: int) -> void:
	var nm := _get_net()
	if nm == null or not nm.has_method("join_room"):
		_set_join_status("网络模块未加载", COL_CRIMSON)
		return
	var nick := _join_nick_edit.text.strip_edges() if _join_nick_edit != null else "科大校友"
	if nick == "":
		nick = "科大校友"
	if _join_connect_btn != null:
		_join_connect_btn.disabled = true
		_join_connect_btn.text = "连接中..."
	_set_join_status("正在连接 %s ..." % raw_addr, COL_AZURE)
	var err: int = int(nm.call("join_room", raw_addr, port, nick))
	if err != OK:
		if _join_connect_btn != null:
			_join_connect_btn.disabled = false
			_join_connect_btn.text = "连接房间"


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
	var port := _read_port(_host_port_edit, 7777)
	var txt := "%s:%d" % [_cached_ipv4, port]
	if DisplayServer.get_name() != "headless":
		DisplayServer.clipboard_set(txt)
	if _ipv4_copy_btn != null:
		_ipv4_copy_btn.text = "已复制"
	if _lobby_ipv4_copy != null:
		_lobby_ipv4_copy.text = "已复制 IPv4"
	_copy_feedback_timer = 1.6


func _on_copy_ipv6() -> void:
	if _cached_ipv6 == "":
		return
	var port := _read_port(_host_port_edit, 7777)
	var txt := "[%s]:%d" % [_cached_ipv6, port]
	if DisplayServer.get_name() != "headless":
		DisplayServer.clipboard_set(txt)
	if _ipv6_copy_btn != null:
		_ipv6_copy_btn.text = "已复制"
	if _lobby_ipv6_copy != null:
		_lobby_ipv6_copy.text = "已复制 IPv6"
	_copy_feedback_timer = 1.6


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
# Styled Widget Builders (100% Cohesive with GameHUD PvZ:GW Cobalt/Gold Style)
# ---------------------------------------------------------------------------
func _make_dim_label(text: String, font_size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", COL_MUTED)
	return l


func _make_labeled_input(parent: HBoxContainer, title: String, default_val: String, stretch: float) -> LineEdit:
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_stretch_ratio = stretch
	col.add_theme_constant_override("separation", 3)
	parent.add_child(col)

	col.add_child(_make_dim_label(title, 11))

	var le := LineEdit.new()
	le.text = default_val
	le.custom_minimum_size.y = 30.0
	le.add_theme_font_size_override("font_size", 13)
	le.add_theme_color_override("font_color", COL_WHITE)
	var n := StyleBoxFlat.new()
	n.bg_color = COL_SLATE_DARK
	n.border_color = COL_BORDER
	n.set_border_width_all(1)
	n.set_corner_radius_all(2)
	n.content_margin_left = 8.0
	n.content_margin_right = 8.0
	var f := n.duplicate() as StyleBoxFlat
	f.border_color = COL_GOLD
	le.add_theme_stylebox_override("normal", n)
	le.add_theme_stylebox_override("focus", f)
	col.add_child(le)
	return le


func _add_selector_row(parent: VBoxContainer, label_text: String, options: Array, dict_out: Dictionary, on_pick: Callable) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)

	var lbl := _make_dim_label(label_text, 12)
	lbl.custom_minimum_size.x = 68.0
	lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(lbl)

	var tabs := HBoxContainer.new()
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.add_theme_constant_override("separation", 5)
	row.add_child(tabs)
	_populate_tabs(tabs, options, dict_out, on_pick)


func _populate_tabs(parent: HBoxContainer, options: Array, dict_out: Dictionary, on_pick: Callable) -> void:
	for opt in options:
		var key := str(opt["key"])
		var btn := Button.new()
		btn.text = str(opt["label"])
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size.y = 28.0
		btn.add_theme_font_size_override("font_size", 12)
		btn.pressed.connect(func() -> void: on_pick.call(key))
		parent.add_child(btn)
		dict_out[key] = btn


func _refresh_tabs(group: Dictionary, selected_key: String) -> void:
	for k in group.keys():
		var btn := group[k] as Button
		if btn == null:
			continue
		var active := str(k) == selected_key
		var n := StyleBoxFlat.new()
		n.set_corner_radius_all(2)
		n.content_margin_left = 5.0
		n.content_margin_right = 5.0
		if active:
			n.bg_color = Color(0.11, 0.34, 0.72, 0.92)
			n.border_color = COL_GOLD
			n.border_width_bottom = 2
		else:
			n.bg_color = Color(0.06, 0.08, 0.115, 0.68)
			n.border_color = Color(1.0, 1.0, 1.0, 0.16)
			n.border_width_bottom = 1
		var h := n.duplicate() as StyleBoxFlat
		h.bg_color = Color(0.15, 0.42, 0.84, 0.96) if active else Color(0.10, 0.14, 0.20, 0.86)
		btn.add_theme_stylebox_override("normal", n)
		btn.add_theme_stylebox_override("hover", h)
		btn.add_theme_stylebox_override("pressed", n)
		btn.add_theme_color_override("font_color", COL_WHITE if active else COL_MUTED)


func _make_primary_btn(text: String, height: float) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size.y = height
	btn.add_theme_font_size_override("font_size", 16)
	btn.add_theme_color_override("font_color", COL_WHITE)
	var n := StyleBoxFlat.new()
	n.bg_color = COL_COBALT
	n.border_color = COL_GOLD
	n.set_border_width_all(2)
	n.border_width_bottom = 4
	n.set_corner_radius_all(3)
	var h := n.duplicate() as StyleBoxFlat
	h.bg_color = COL_COBALT.lightened(0.12)
	h.border_color = COL_WHITE
	btn.add_theme_stylebox_override("normal", n)
	btn.add_theme_stylebox_override("hover", h)
	btn.add_theme_stylebox_override("pressed", n)
	return btn


func _make_secondary_btn(text: String, height: float, danger: bool = false) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size.y = height
	btn.add_theme_font_size_override("font_size", 13)
	btn.add_theme_color_override("font_color", Color(0.96, 0.74, 0.72) if danger else COL_WHITE)
	var n := StyleBoxFlat.new()
	n.bg_color = Color(0.06, 0.08, 0.12, 0.80)
	n.border_color = Color(COL_CRIMSON.r, COL_CRIMSON.g, COL_CRIMSON.b, 0.65) if danger else COL_BORDER
	n.set_border_width_all(1)
	n.border_width_bottom = 2
	n.set_corner_radius_all(3)
	var h := n.duplicate() as StyleBoxFlat
	h.bg_color = Color(COL_CRIMSON.r, COL_CRIMSON.g, COL_CRIMSON.b, 0.28) if danger else Color(0.12, 0.16, 0.24, 0.92)
	h.border_color = COL_CRIMSON if danger else COL_GOLD
	btn.add_theme_stylebox_override("normal", n)
	btn.add_theme_stylebox_override("hover", h)
	btn.add_theme_stylebox_override("pressed", h)
	return btn


func _make_small_btn(text: String) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(58.0, 24.0)
	btn.add_theme_font_size_override("font_size", 11)
	btn.add_theme_color_override("font_color", COL_WHITE)
	var n := StyleBoxFlat.new()
	n.bg_color = Color(0.10, 0.22, 0.42, 0.90)
	n.border_color = Color(0.32, 0.72, 1.0, 0.55)
	n.set_border_width_all(1)
	n.set_corner_radius_all(2)
	var h := n.duplicate() as StyleBoxFlat
	h.bg_color = COL_COBALT
	h.border_color = COL_GOLD
	btn.add_theme_stylebox_override("normal", n)
	btn.add_theme_stylebox_override("hover", h)
	btn.add_theme_stylebox_override("pressed", n)
	return btn

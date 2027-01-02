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

# Host Setup State (2 Clean Modes: "eos" 全球联机 | "lan" 局域网联机; default FFA)
var _host_mode: String = "ffa"
var _host_max_players: int = 8
var _host_bot_count: int = 4
var _host_target_score: int = 25
var _host_transport_mode: String = "eos" # "eos" (全球联机) | "lan" (局域网联机)

var _host_mode_btns: Dictionary = {}
var _host_maxp_btns: Dictionary = {}
var _host_bots_btns: Dictionary = {}
var _host_target_btns: Dictionary = {}
var _host_transport_btns: Dictionary = {}
var _host_maxp_slider: _Kit.MinimalSlider = null
var _host_bots_slider: _Kit.MinimalSlider = null
var _host_target_slider: _Kit.MinimalSlider = null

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
var _host_create_btn: _Kit.KineticButton = null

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
	if _lobby_room_code_btn != null:
		var eos_pending := nm != null and nm.has_method("is_eos_host_pending") and bool(nm.call("is_eos_host_pending"))
		_lobby_room_code_btn.disabled = eos_pending
		if _copy_feedback_timer <= 0.0:
			_lobby_room_code_btn.set_label(_default_room_code_btn_label())
	if _lobby_start_btn != null:
		var eos_pending_s := nm != null and nm.has_method("is_eos_host_pending") and bool(nm.call("is_eos_host_pending"))
		_lobby_start_btn.disabled = eos_pending_s


func _build_nat_diagnostic_summary(nm: Node) -> String:
	if nm != null and nm.has_method("get_nat_status"):
		var ns_v: Variant = nm.call("get_nat_status")
		if ns_v is Dictionary:
			var ns := ns_v as Dictionary
			if bool(ns.get("eos_host_pending", false)):
				return "正在连接全球联机节点，请稍候..."
			if bool(ns.get("eos_mode", false)):
				return "全球联机已就绪 · 复制房间号发给好友"
	return "局域网联机 · 同网可直接搜房或使用房间号"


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


func _get_mode_zh(mode: String) -> String:
	match mode.strip_edges().to_lower():
		"tdm":
			return "红蓝对抗"
		"domination":
			return "据点争夺"
		"sandbox":
			return "自由沙盒"
		_:
			return "混战模式"


func get_host_form_settings() -> Dictionary:
	var fallback_nick := _resolve_default_nick()
	var raw_nick := _host_nick_edit.text if _host_nick_edit != null else fallback_nick
	var nick := _PlayerProfileScript.sanitize_nickname(raw_nick)
	if raw_nick.strip_edges() == "":
		nick = fallback_nick
	var rname := _host_room_edit.text.strip_edges() if _host_room_edit != null else "Campus Fight"
	if rname == "":
		rname = "%s的房间" % nick
	var eff_target := _host_target_score
	if _host_mode == "domination" and eff_target < 100:
		eff_target = 500
	var eff_duration := 1800.0 if _host_mode == "sandbox" else (720.0 if _host_mode == "domination" else 600.0)
	return {
		"host_name": nick,
		"room_name": rname,
		"port": _read_port(_host_port_edit, 7777),
		"mode": _host_mode,
		"max_players": _host_max_players,
		"bot_count": _host_bot_count,
		"target_score": eff_target,
		"match_duration": eff_duration,
		"difficulty": "normal",
		"use_eos": _host_transport_mode == "eos",
		"use_relay": false,
		"relay_url": "",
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
		_join_connect_btn.set_label("加入房间")
	_set_join_status("已加入房间", _Kit.COL_EMERALD)
	sync_view_from_network()


func _on_connection_failed(reason: String) -> void:
	var msg := reason if reason.strip_edges() != "" else "连接失败，请核对房间号或切换联机方式"
	if _join_connect_btn != null:
		_join_connect_btn.disabled = false
		_join_connect_btn.set_label("加入房间")
	if _host_create_btn != null:
		_host_create_btn.disabled = false
		_host_create_btn.set_label("创建房间")
	if _active_tab == "host":
		_set_host_status(msg, _Kit.COL_CRIMSON)
	else:
		_set_join_status(msg, _Kit.COL_CRIMSON)
	sync_view_from_network()


func _on_connection_progress(status_text: String) -> void:
	if status_text.strip_edges() != "":
		if _active_tab == "host":
			_set_host_status(status_text, _Kit.COL_GOLD_BRIGHT)
		else:
			_set_join_status(status_text, _Kit.COL_GOLD_BRIGHT)


func _on_disconnected_from_network(reason: String) -> void:
	if _join_connect_btn != null:
		_join_connect_btn.disabled = false
		_join_connect_btn.set_label("加入房间")
	if reason != "" and reason != "left":
		_set_join_status("连接已断开", _Kit.COL_GOLD_BRIGHT)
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
	_host_setup_view.add_theme_constant_override("separation", 12)
	add_child(_host_setup_view)

	var h_title := _Kit.make_shadow_label("创建房间", 22, _Kit.COL_TEXT_PRIMARY)
	_host_setup_view.add_child(h_title)
	var h_rule := ColorRect.new()
	h_rule.custom_minimum_size = Vector2(36.0, 2.0)
	h_rule.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	h_rule.color = _Kit.COL_AMBER
	_host_setup_view.add_child(h_rule)

	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 14)
	_host_setup_view.add_child(row1)
	_host_nick_edit = _make_labeled_input(row1, "呼号", _PlayerProfileScript.DEFAULT_NICKNAME, 1.0)
	_host_nick_edit.text_submitted.connect(func(t: String) -> void: _commit_nick_from_input(t))
	_host_room_edit = _make_labeled_input(row1, "房间名称", "Campus Fight", 1.35)

	_add_tab_row(_host_setup_view, "联机", [
		{"key": "eos", "label": "全球联机"},
		{"key": "lan", "label": "局域网"},
	], _host_transport_btns, func(k: String) -> void:
		_host_transport_mode = k
		_refresh_tabs(_host_transport_btns, k)
	)

	_add_tab_row(_host_setup_view, "模式", [
		{"key": "ffa", "label": "混战"},
		{"key": "tdm", "label": "红蓝"},
		{"key": "domination", "label": "据点"},
		{"key": "sandbox", "label": "沙盒"},
	], _host_mode_btns, func(k: String) -> void:
		_host_mode = k
		_refresh_tabs(_host_mode_btns, k)
		_sync_host_target_slider_for_mode(k)
	)

	_host_maxp_slider = _Kit.MinimalSlider.new()
	_host_maxp_slider.cjk_font = _cjk_font
	_host_maxp_slider.configure_range("人数上限", 2.0, 8.0, 1.0, float(_host_max_players), " 人", 0)
	_host_maxp_slider.value_changed.connect(func(v: float) -> void: _host_max_players = clampi(int(round(v)), 2, 8))
	_host_setup_view.add_child(_host_maxp_slider)

	_host_bots_slider = _Kit.MinimalSlider.new()
	_host_bots_slider.cjk_font = _cjk_font
	_host_bots_slider.configure_range("AI 数量", 0.0, 12.0, 1.0, float(_host_bot_count), " 名", 0)
	_host_bots_slider.value_changed.connect(func(v: float) -> void: _host_bot_count = clampi(int(round(v)), 0, 12))
	_host_setup_view.add_child(_host_bots_slider)

	_host_target_slider = _Kit.MinimalSlider.new()
	_host_target_slider.cjk_font = _cjk_font
	_host_target_slider.value_changed.connect(func(v: float) -> void: _host_target_score = maxi(1, int(round(v))))
	_host_setup_view.add_child(_host_target_slider)
	_sync_host_target_slider_for_mode(_host_mode)

	var nm_init := _get_net()
	var eos_avail := bool(nm_init.call("is_eos_available")) if (nm_init != null and nm_init.has_method("is_eos_available")) else false
	_host_transport_mode = "eos" if eos_avail else "lan"

	_host_status_label = Label.new()
	_host_status_label.text = ""
	_host_status_label.visible = false
	_host_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_host_status_label.add_theme_font_size_override("font_size", 12)
	_host_status_label.add_theme_color_override("font_color", _Kit.COL_GOLD_BRIGHT)
	_host_setup_view.add_child(_host_status_label)

	var host_spacer := Control.new()
	host_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_host_setup_view.add_child(host_spacer)

	_host_create_btn = _make_hero_cta("创建房间", 48.0)
	_host_create_btn.pressed.connect(_on_create_room_pressed)
	_host_setup_view.add_child(_host_create_btn)

	_refresh_tabs(_host_mode_btns, _host_mode)
	_refresh_tabs(_host_transport_btns, _host_transport_mode)


func _sync_host_target_slider_for_mode(mode_key: String) -> void:
	if _host_target_slider == null:
		return
	var m := mode_key.strip_edges().to_lower()
	if m == "sandbox":
		_host_target_slider.visible = false
	elif m == "domination":
		_host_target_slider.visible = true
		if _host_target_score < 200:
			_host_target_score = 500
		_host_target_slider.configure_range("目标积分", 200.0, 1000.0, 50.0, float(_host_target_score), " 分", 0)
	else:
		_host_target_slider.visible = true
		if _host_target_score > 60:
			_host_target_score = 25
		_host_target_slider.configure_range("目标击败", 10.0, 50.0, 5.0, float(_host_target_score), " 次", 0)


func _build_join_browser_view() -> void:
	_join_browser_view = VBoxContainer.new()
	_join_browser_view.name = "JoinBrowserView"
	_join_browser_view.visible = false
	_join_browser_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_join_browser_view.add_theme_constant_override("separation", 12)
	add_child(_join_browser_view)

	var j_title := _Kit.make_shadow_label("加入房间", 22, _Kit.COL_TEXT_PRIMARY)
	_join_browser_view.add_child(j_title)
	var j_rule := ColorRect.new()
	j_rule.custom_minimum_size = Vector2(36.0, 2.0)
	j_rule.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	j_rule.color = _Kit.COL_AMBER
	_join_browser_view.add_child(j_rule)

	var nick_row := HBoxContainer.new()
	_join_browser_view.add_child(nick_row)
	_join_nick_edit = _make_labeled_input(nick_row, "呼号", _PlayerProfileScript.DEFAULT_NICKNAME, 1.0)
	_join_nick_edit.text_submitted.connect(func(t: String) -> void: _commit_nick_from_input(t))

	# Clean Minimalist LAN Room List (Zero nested boxes!)
	var lan_hdr := HBoxContainer.new()
	lan_hdr.add_theme_constant_override("separation", 8)
	_join_browser_view.add_child(lan_hdr)

	var radar_dot := _Kit.RadarPulseDot.new()
	radar_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lan_hdr.add_child(radar_dot)

	var lan_lbl := Label.new()
	lan_lbl.text = "局域网房间"
	lan_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lan_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lan_lbl.add_theme_font_size_override("font_size", 12)
	lan_lbl.add_theme_color_override("font_color", _Kit.COL_TEXT_MUTED)
	lan_hdr.add_child(lan_lbl)

	var refresh_btn := _Kit.MinimalTabButton.new()
	refresh_btn.label_text = "刷新"
	refresh_btn.cjk_font = _cjk_font
	refresh_btn.custom_minimum_size = Vector2(44.0, 24.0)
	refresh_btn.pressed.connect(_on_refresh_lan_pressed)
	lan_hdr.add_child(refresh_btn)

	var lan_sep := ColorRect.new()
	lan_sep.custom_minimum_size.y = 1.0
	lan_sep.color = Color(1.0, 1.0, 1.0, 0.12)
	_join_browser_view.add_child(lan_sep)

	var lan_scroll := ScrollContainer.new()
	lan_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lan_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lan_scroll.custom_minimum_size.y = 148.0
	lan_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_join_browser_view.add_child(lan_scroll)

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

	# Clean Room Code Join
	var rc_lbl := _make_dim_label("房间号加入", 11)
	_join_browser_view.add_child(rc_lbl)

	var addr_row := HBoxContainer.new()
	addr_row.add_theme_constant_override("separation", 8)
	_join_browser_view.add_child(addr_row)
	_join_addr_edit = LineEdit.new()
	_join_addr_edit.placeholder_text = "粘贴房间号（支持全球与局域网）"
	_join_addr_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_Kit.style_line_edit(_join_addr_edit)
	_join_addr_edit.custom_minimum_size.y = 34.0
	_join_addr_edit.text_submitted.connect(func(_t: String) -> void: _on_direct_connect_pressed())
	addr_row.add_child(_join_addr_edit)

	_join_status_label = Label.new()
	_join_status_label.text = ""
	_join_status_label.visible = false
	_join_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_join_status_label.custom_minimum_size.x = 120.0
	_join_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_join_status_label.add_theme_font_size_override("font_size", 11)
	_join_status_label.add_theme_color_override("font_color", _Kit.COL_GOLD_BRIGHT)
	_join_browser_view.add_child(_join_status_label)

	_join_connect_btn = _make_hero_cta("加入房间", 46.0)
	_join_connect_btn.pressed.connect(_on_direct_connect_pressed)
	_join_browser_view.add_child(_join_connect_btn)


func _build_active_lobby_view() -> void:
	_active_lobby_view = VBoxContainer.new()
	_active_lobby_view.name = "ActiveLobbyView"
	_active_lobby_view.visible = false
	_active_lobby_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_active_lobby_view.add_theme_constant_override("separation", 11)
	add_child(_active_lobby_view)

	_lobby_header_label = _Kit.make_shadow_label("Campus Fight", 20, _Kit.COL_TEXT_PRIMARY)
	_active_lobby_view.add_child(_lobby_header_label)

	_lobby_sub_label = Label.new()
	_lobby_sub_label.text = "混战模式 · 1/8人 · AI 4 · 目标 25"
	_lobby_sub_label.add_theme_font_size_override("font_size", 11)
	_lobby_sub_label.add_theme_color_override("font_color", _Kit.COL_AMBER)
	_active_lobby_view.add_child(_lobby_sub_label)

	# Active Lobby Callsign Inline Rename Bar
	var nick_bar := HBoxContainer.new()
	nick_bar.add_theme_constant_override("separation", 8)
	_active_lobby_view.add_child(nick_bar)
	var ln_tag := _make_dim_label("呼号", 11)
	ln_tag.custom_minimum_size.x = 34.0
	ln_tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	nick_bar.add_child(ln_tag)
	_lobby_nick_edit = LineEdit.new()
	_lobby_nick_edit.text = _resolve_default_nick()
	_lobby_nick_edit.placeholder_text = "输入呼号"
	_lobby_nick_edit.max_length = 16
	_lobby_nick_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_Kit.style_line_edit(_lobby_nick_edit)
	_lobby_nick_edit.custom_minimum_size.y = 26.0
	_lobby_nick_edit.text_submitted.connect(func(_t: String) -> void: _on_lobby_rename_pressed())
	nick_bar.add_child(_lobby_nick_edit)
	_lobby_rename_btn = _make_brass_btn("改名", 50.0)
	_lobby_rename_btn.custom_minimum_size.y = 26.0
	_lobby_rename_btn.pressed.connect(_on_lobby_rename_pressed)
	nick_bar.add_child(_lobby_rename_btn)

	_lobby_addr_strip = VBoxContainer.new()
	_lobby_addr_strip.add_theme_constant_override("separation", 6)
	_active_lobby_view.add_child(_lobby_addr_strip)

	_lobby_nat_label = Label.new()
	_lobby_nat_label.text = ""
	_lobby_nat_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lobby_nat_label.add_theme_font_size_override("font_size", 11)
	_lobby_nat_label.add_theme_color_override("font_color", _Kit.COL_TEXT_MUTED)
	_lobby_addr_strip.add_child(_lobby_nat_label)

	_lobby_room_code_btn = _make_brass_btn("复制房间号", 180.0)
	_lobby_room_code_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lobby_room_code_btn.custom_minimum_size.y = 32.0
	_lobby_room_code_btn.pressed.connect(_on_copy_room_code)
	_lobby_addr_strip.add_child(_lobby_room_code_btn)

	_active_lobby_view.add_child(_make_section_header("房间成员"))

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size.y = 172.0
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_active_lobby_view.add_child(scroll)

	_roster_box = VBoxContainer.new()
	_roster_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_roster_box.add_theme_constant_override("separation", 4)
	scroll.add_child(_roster_box)

	_lobby_wait_label = Label.new()
	_lobby_wait_label.text = "等待房主开始..."
	_lobby_wait_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lobby_wait_label.visible = false
	_lobby_wait_label.add_theme_font_size_override("font_size", 13)
	_lobby_wait_label.add_theme_color_override("font_color", _Kit.COL_GOLD_BRIGHT)
	_active_lobby_view.add_child(_lobby_wait_label)

	_lobby_start_btn = _make_hero_cta("开始战斗", 48.0)
	_lobby_start_btn.pressed.connect(_on_host_start_pressed)
	_active_lobby_view.add_child(_lobby_start_btn)

	var act_row := HBoxContainer.new()
	act_row.add_theme_constant_override("separation", 12)
	_active_lobby_view.add_child(act_row)

	_lobby_switch_team_btn = _Kit.KineticButton.new()
	_lobby_switch_team_btn.variant = "menu"
	_lobby_switch_team_btn.label_text = "切换阵营"
	_lobby_switch_team_btn.cjk_font = _cjk_font
	_lobby_switch_team_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lobby_switch_team_btn.custom_minimum_size.y = 34.0
	_lobby_switch_team_btn.pressed.connect(_on_switch_team_pressed)
	act_row.add_child(_lobby_switch_team_btn)

	_lobby_leave_btn = _Kit.KineticButton.new()
	_lobby_leave_btn.variant = "ghost"
	_lobby_leave_btn.label_text = "解散房间"
	_lobby_leave_btn.cjk_font = _cjk_font
	_lobby_leave_btn.custom_minimum_size = Vector2(106.0, 32.0)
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
		var r_mode := _get_mode_zh(str(r.get("mode", "ffa")))
		var r_cnt := int(r.get("player_count", 1))
		var r_max := int(r.get("max_players", 8))
		var in_match := bool(r.get("in_match", false))

		var card := PanelContainer.new()
		var csb := StyleBoxFlat.new()
		csb.bg_color = Color(1.0, 1.0, 1.0, 0.04)
		csb.border_color = Color(1.0, 1.0, 1.0, 0.10)
		csb.border_width_bottom = 1
		csb.border_width_left = 2
		csb.border_color = _Kit.COL_AMBER if in_match else _Kit.COL_EMERALD
		csb.set_corner_radius_all(0)
		csb.content_margin_left = 10.0
		csb.content_margin_right = 6.0
		csb.content_margin_top = 6.0
		csb.content_margin_bottom = 6.0
		card.add_theme_stylebox_override("panel", csb)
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
		meta.text = "%s · 房主 %s · %s" % [
			r_mode, r_host, ("对战中" if in_match else "等待部署")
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
	var r_name := str(settings_dict.get("room_name", "Campus Fight"))
	var mode_str := str(settings_dict.get("mode", "ffa")).to_lower()
	var mode_zh := _get_mode_zh(mode_str)
	var max_p := int(settings_dict.get("max_players", 8))
	var bots := int(settings_dict.get("bot_count", 0))
	var target := int(settings_dict.get("target_score", 25))
	_active_lobby_port = int(settings_dict.get("port", _read_port(_host_port_edit, 7777)))

	if _lobby_header_label != null:
		_lobby_header_label.text = "%s  (%s)" % [r_name, "房主" if is_host else "成员"]
	if _lobby_sub_label != null:
		if mode_str == "sandbox":
			_lobby_sub_label.text = "%s · %d/%d人 · AI %d" % [mode_zh, peers_dict.size(), max_p, bots]
		else:
			_lobby_sub_label.text = "%s · %d/%d人 · AI %d · 目标 %d" % [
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
		_lobby_switch_team_btn.visible = (mode_str in ["tdm", "domination"])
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
	_set_host_status("正在创建房间...", _Kit.COL_GOLD_BRIGHT)
	var err: int = int(nm.call("host_room", settings))
	if err != OK:
		var fail_msg := ""
		if bool(settings.get("use_eos", false)) and nm.has_method("get_eos_status"):
			var est: Variant = nm.call("get_eos_status")
			if est is Dictionary:
				var d := est as Dictionary
				fail_msg = str(d.get("error", "")).strip_edges()
				if fail_msg == "":
					fail_msg = str(d.get("detail", "")).strip_edges()
		if fail_msg == "":
			fail_msg = "全球联机暂时不可用，请重试或切换局域网联机" if bool(settings.get("use_eos", false)) else "创建房间失败，请稍后重试"
		_set_host_status(fail_msg, _Kit.COL_CRIMSON)
		return
	if not (nm.has_method("is_eos_host_pending") and bool(nm.call("is_eos_host_pending"))):
		_set_host_status("", _Kit.COL_EMERALD)
	refresh_local_addresses()
	sync_view_from_network()


func _on_direct_connect_pressed() -> void:
	var raw_addr := _join_addr_edit.text if _join_addr_edit != null else ""
	raw_addr = raw_addr.replace("\r", "").replace("\n", "").replace("\t", "").strip_edges()
	if _join_addr_edit != null and _join_addr_edit.text != raw_addr:
		_join_addr_edit.text = raw_addr
	if raw_addr == "":
		_set_join_status("请粘贴房间号", _Kit.COL_AMBER)
		return
	var port := _read_port(_join_port_edit, 7777)
	_join_address(raw_addr, port)


func _join_address(raw_addr: String, port: int) -> void:
	var nm := _get_net()
	if nm == null or not nm.has_method("join_room"):
		_set_join_status("网络模块未加载", _Kit.COL_CRIMSON)
		return
	var cleaned_addr := raw_addr.replace("\r", "").replace("\n", "").replace("\t", "").strip_edges()
	if cleaned_addr == "":
		_set_join_status("请粘贴房间号", _Kit.COL_AMBER)
		return
	var nick := _PlayerProfileScript.sanitize_nickname(_join_nick_edit.text) if (_join_nick_edit != null and _join_nick_edit.text.strip_edges() != "") else _resolve_default_nick()
	if nick != _resolve_default_nick():
		_commit_nick_from_input(nick)
	if _join_connect_btn != null:
		_join_connect_btn.disabled = true
		_join_connect_btn.set_label("加入中...")
	_set_join_status("正在加入房间...", _Kit.COL_CHAMPAGNE)
	var err: int = int(nm.call("join_room", cleaned_addr, port, nick))
	if err != OK:
		if _join_connect_btn != null:
			_join_connect_btn.disabled = false
			_join_connect_btn.set_label("加入房间")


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
	var nm := _get_net()
	if nm != null and nm.has_method("is_eos_host_pending") and bool(nm.call("is_eos_host_pending")):
		if _lobby_room_code_btn != null:
			_lobby_room_code_btn.set_label("正在生成全球房间号...")
		return
	var code := _get_current_room_code()
	if code == "":
		if nm != null and nm.has_method("is_eos_mode") and bool(nm.call("is_eos_mode")):
			return
		var port := _get_effective_host_port()
		code = "%s:%d" % [_cached_ipv4, port]
	if DisplayServer.get_name() != "headless":
		DisplayServer.clipboard_set(code)
	if _lobby_room_code_btn != null:
		_lobby_room_code_btn.set_label("已复制房间号")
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
		if nm.has_method("is_eos_host_pending") and bool(nm.call("is_eos_host_pending")):
			return ""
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
	var nm := _get_net()
	if nm != null:
		if nm.has_method("is_eos_host_pending") and bool(nm.call("is_eos_host_pending")):
			return "正在生成全球房间号..."
		if nm.has_method("is_eos_mode") and bool(nm.call("is_eos_mode")):
			return "复制全球房间号"
	return "复制房间号"


func _get_empty_lan_hint_text() -> String:
	return "暂无局域网房间"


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


func _add_tab_row(parent: VBoxContainer, label_text: String, options: Array, dict_out: Dictionary, on_pick: Callable) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)

	var lbl := _make_dim_label(label_text, 12)
	lbl.custom_minimum_size.x = 52.0
	lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(lbl)

	var tabs := HBoxContainer.new()
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.add_theme_constant_override("separation", 4)
	row.add_child(tabs)
	for opt in options:
		var key := str(opt["key"])
		var btn := _Kit.MinimalTabButton.new()
		btn.label_text = str(opt["label"])
		btn.cjk_font = _cjk_font
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size.y = 28.0
		btn.pressed.connect(func() -> void: on_pick.call(key))
		tabs.add_child(btn)
		dict_out[key] = btn


func _refresh_tabs(group: Dictionary, selected_key: String) -> void:
	for k in group.keys():
		var raw_btn: Variant = group[k]
		if is_instance_valid(raw_btn) and raw_btn is _Kit.MinimalTabButton:
			(raw_btn as _Kit.MinimalTabButton).set_selected(str(k) == selected_key)
		elif is_instance_valid(raw_btn) and raw_btn is _Kit.SkewChipButton:
			(raw_btn as _Kit.SkewChipButton).set_selected(str(k) == selected_key)


func _make_hero_cta(text: String, height: float) -> _Kit.KineticButton:
	var btn := _Kit.KineticButton.new()
	btn.variant = "hero_gold"
	btn.icon_kind = "play"
	btn.label_text = text
	btn.cjk_font = _cjk_font
	btn.custom_minimum_size.y = height
	return btn


func _add_chip_row(parent: VBoxContainer, label_text: String, options: Array, dict_out: Dictionary, on_pick: Callable) -> void:
	_add_tab_row(parent, label_text, options, dict_out, on_pick)


func _refresh_chips(group: Dictionary, selected_key: String) -> void:
	_refresh_tabs(group, selected_key)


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

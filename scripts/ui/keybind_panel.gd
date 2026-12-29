class_name KeybindPanel
extends Control
## Architectural AAA Keybind Settings Modal (Valorant / THE FINALS aesthetic)
## Sharp matte obsidian surfaces, 0-2px architectural edges, 1px crisp hairlines,
## pure white keycap chips, and concise Chinese-only labels.
## Connects seamlessly to InputBindings autoload (persisted to user://keybindings.cfg)
## with safe InputMap fallback for standalone verification.

signal closed()
signal bindings_updated()

const COL_OBSIDIAN := Color(0.055, 0.062, 0.075, 0.94)
const COL_ROW_BG := Color(1.0, 1.0, 1.0, 0.035)
const COL_HAIRLINE := Color(1.0, 1.0, 1.0, 0.14)
const COL_KEYCAP_BG := Color(0.11, 0.125, 0.15, 0.96)
const COL_KEYCAP_BORDER := Color(1.0, 1.0, 1.0, 0.30)
const COL_CRIMSON := Color(0.851, 0.263, 0.212, 1.0)
const COL_GOLD := Color(0.941, 0.706, 0.298, 1.0)
const COL_WHITE := Color(0.96, 0.97, 0.98, 1.0)
const COL_MUTED := Color(0.64, 0.67, 0.72, 0.92)

const FALLBACK_ACTIONS: Array[Dictionary] = [
	{"action": "move_forward", "label_zh": "向前移动", "category": "移动"},
	{"action": "move_back", "label_zh": "向后移动", "category": "移动"},
	{"action": "move_left", "label_zh": "向左移动", "category": "移动"},
	{"action": "move_right", "label_zh": "向右移动", "category": "移动"},
	{"action": "sprint", "label_zh": "疾跑", "category": "移动"},
	{"action": "jump", "label_zh": "跳跃 / 抓钩脱钩", "category": "移动"},
	{"action": "crouch", "label_zh": "蹲伏", "category": "移动"},
	{"action": "grapple", "label_zh": "抓钩飞楼", "category": "技能"},
	{"action": "skill_toggle", "label_zh": "量子奥术爆破", "category": "技能"},
	{"action": "fire", "label_zh": "开火 / 奥术施法", "category": "战斗"},
	{"action": "aim", "label_zh": "开镜瞄准", "category": "战斗"},
	{"action": "reload", "label_zh": "换弹", "category": "战斗"},
	{"action": "weapon_1", "label_zh": "主武器 · 步枪", "category": "武器"},
	{"action": "weapon_2", "label_zh": "副武器 · 霰弹枪", "category": "武器"},
	{"action": "camera_toggle", "label_zh": "切换视角", "category": "界面"},
	{"action": "scoreboard", "label_zh": "战绩面板", "category": "界面"},
]

var _listening_action: String = ""
var _action_buttons: Dictionary = {}
var _grid: GridContainer = null
var _hint_label: Label = null


func _ready() -> void:
	visible = false
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()
	_connect_events()


func _exit_tree() -> void:
	_disconnect_events()


func _get_input_bindings() -> Node:
	return get_node_or_null("/root/InputBindings")


func _get_events() -> Node:
	return get_node_or_null("/root/GameEvents")


func _connect_events() -> void:
	var ev := _get_events()
	if ev != null and ev.has_signal("keybindings_changed") and not ev.is_connected("keybindings_changed", _on_keybindings_changed):
		ev.connect("keybindings_changed", _on_keybindings_changed)


func _disconnect_events() -> void:
	var ev := _get_events()
	if ev != null and ev.has_signal("keybindings_changed") and ev.is_connected("keybindings_changed", _on_keybindings_changed):
		ev.disconnect("keybindings_changed", _on_keybindings_changed)


# ---------------------------------------------------------------------------
# Public API (100% Backward Compatible)
# ---------------------------------------------------------------------------
func open_panel() -> void:
	_listening_action = ""
	visible = true
	refresh_bindings()
	_update_hint("点击任意键位重新绑定 · 支持键盘与鼠标键 · 按 Esc 取消 · 自动保存", COL_MUTED)


func close_panel() -> void:
	_listening_action = ""
	visible = false
	closed.emit()


func is_capturing() -> bool:
	return visible and _listening_action != ""


func refresh_bindings() -> void:
	if _grid == null:
		return
	var entries := _fetch_action_entries()
	if _action_buttons.is_empty():
		_populate_grid(entries)
	for entry in entries:
		if not (entry is Dictionary):
			continue
		var act := str((entry as Dictionary).get("action", ""))
		var btn := _action_buttons.get(act) as Button
		if btn == null:
			continue
		if _listening_action == act:
			btn.text = "请按下新按键..."
			_style_key_button(btn, true)
		else:
			btn.text = _get_display_for_action(act)
			_style_key_button(btn, false)


# ---------------------------------------------------------------------------
# Live Input Capture
# ---------------------------------------------------------------------------
func _input(event: InputEvent) -> void:
	if not visible:
		return
	if _listening_action == "":
		if event is InputEventKey and event.pressed and not event.echo:
			var ke := event as InputEventKey
			if ke.keycode == KEY_ESCAPE or ke.physical_keycode == KEY_ESCAPE:
				get_viewport().set_input_as_handled()
				close_panel()
		return

	if event is InputEventKey:
		var ke := event as InputEventKey
		if not ke.pressed or ke.echo:
			return
		get_viewport().set_input_as_handled()
		if ke.keycode == KEY_ESCAPE or ke.physical_keycode == KEY_ESCAPE:
			_listening_action = ""
			refresh_bindings()
			_update_hint("已取消按键修改", COL_MUTED)
			return
		_apply_rebind(_listening_action, ke.duplicate())
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			return
		if mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
			return
		get_viewport().set_input_as_handled()
		_apply_rebind(_listening_action, mb.duplicate())


func _apply_rebind(action: String, new_event: InputEvent) -> void:
	var ib := _get_input_bindings()
	if ib != null and ib.has_method("rebind_action"):
		ib.call("rebind_action", action, new_event)
	else:
		if InputMap.has_action(action):
			InputMap.action_erase_events(action)
			InputMap.action_add_event(action, new_event)
		var ev := _get_events()
		if ev != null and ev.has_signal("keybindings_changed"):
			ev.emit_signal("keybindings_changed")

	var shown := _get_display_for_action(action)
	_listening_action = ""
	refresh_bindings()
	_update_hint("已更新按键为 [%s] 并保存" % shown, COL_WHITE)
	bindings_updated.emit()

	var ev_sfx := _get_events()
	if ev_sfx != null and ev_sfx.has_signal("sfx_requested"):
		ev_sfx.emit_signal("sfx_requested", "skill_toggle", Vector3.ZERO, -3.0, 1.15)


func _on_reset_defaults_pressed() -> void:
	_listening_action = ""
	var ib := _get_input_bindings()
	if ib != null and ib.has_method("reset_all_defaults"):
		ib.call("reset_all_defaults")
	else:
		var ev := _get_events()
		if ev != null and ev.has_signal("keybindings_changed"):
			ev.emit_signal("keybindings_changed")
	refresh_bindings()
	_update_hint("已恢复全部默认键位", COL_GOLD)
	bindings_updated.emit()


func _on_keybindings_changed() -> void:
	if visible:
		refresh_bindings()


# ---------------------------------------------------------------------------
# Architectural UI Construction (Sharp 0-2px Matte Obsidian + Crimson Rule)
# ---------------------------------------------------------------------------
func _build_ui() -> void:
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.025, 0.032, 0.72)
	add_child(dim)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.16
	panel.anchor_right = 0.84
	panel.anchor_top = 0.08
	panel.anchor_bottom = 0.92
	var sb := StyleBoxFlat.new()
	sb.bg_color = COL_OBSIDIAN
	sb.border_color = COL_HAIRLINE
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(0)
	sb.content_margin_left = 30.0
	sb.content_margin_right = 30.0
	sb.content_margin_top = 24.0
	sb.content_margin_bottom = 22.0
	panel.add_theme_stylebox_override("panel", sb)
	add_child(panel)

	var root_v := VBoxContainer.new()
	root_v.add_theme_constant_override("separation", 12)
	panel.add_child(root_v)

	# Clean editorial header with crimson left bar
	var hdr_row := HBoxContainer.new()
	hdr_row.add_theme_constant_override("separation", 12)
	root_v.add_child(hdr_row)

	var accent := ColorRect.new()
	accent.custom_minimum_size = Vector2(3.0, 26.0)
	accent.color = COL_CRIMSON
	hdr_row.add_child(accent)

	var title := Label.new()
	title.text = "按键设置"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", COL_WHITE)
	hdr_row.add_child(title)

	var spacer_h := Control.new()
	spacer_h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_row.add_child(spacer_h)

	_hint_label = Label.new()
	_hint_label.text = "点击任意键位重新绑定 · 支持键盘与鼠标键 · 按 Esc 取消 · 自动保存"
	_hint_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hint_label.add_theme_font_size_override("font_size", 12)
	_hint_label.add_theme_color_override("font_color", COL_MUTED)
	hdr_row.add_child(_hint_label)

	root_v.add_child(_make_hairline())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_v.add_child(scroll)

	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 20)
	_grid.add_theme_constant_override("v_separation", 6)
	scroll.add_child(_grid)

	root_v.add_child(_make_hairline())

	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	footer.add_theme_constant_override("separation", 12)
	root_v.add_child(footer)

	var reset_btn := _make_footer_btn("恢复默认", false)
	reset_btn.custom_minimum_size.x = 132.0
	reset_btn.pressed.connect(_on_reset_defaults_pressed)
	footer.add_child(reset_btn)

	var done_btn := _make_footer_btn("返回", true)
	done_btn.custom_minimum_size.x = 132.0
	done_btn.pressed.connect(close_panel)
	footer.add_child(done_btn)


func _populate_grid(entries: Array) -> void:
	for child in _grid.get_children():
		child.queue_free()
	_action_buttons.clear()

	for raw_entry in entries:
		if not (raw_entry is Dictionary):
			continue
		var entry := raw_entry as Dictionary
		var act := str(entry.get("action", ""))
		var label_zh := str(entry.get("label_zh", act))
		var cat := str(entry.get("category", ""))

		var row_panel := PanelContainer.new()
		row_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var rsb := StyleBoxFlat.new()
		rsb.bg_color = COL_ROW_BG
		rsb.border_color = Color(1.0, 1.0, 1.0, 0.08)
		rsb.border_width_bottom = 1
		rsb.set_corner_radius_all(0)
		rsb.content_margin_left = 12.0
		rsb.content_margin_right = 8.0
		rsb.content_margin_top = 6.0
		rsb.content_margin_bottom = 6.0
		row_panel.add_theme_stylebox_override("panel", rsb)
		_grid.add_child(row_panel)

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 10)
		row_panel.add_child(hbox)

		var name_lbl := Label.new()
		name_lbl.text = label_zh
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		name_lbl.add_theme_font_size_override("font_size", 14)
		name_lbl.add_theme_color_override("font_color", COL_WHITE)
		hbox.add_child(name_lbl)

		if cat != "":
			var cat_lbl := Label.new()
			cat_lbl.text = cat
			cat_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			cat_lbl.add_theme_font_size_override("font_size", 11)
			cat_lbl.add_theme_color_override("font_color", Color(0.54, 0.57, 0.62, 0.85))
			hbox.add_child(cat_lbl)

		var key_btn := Button.new()
		key_btn.custom_minimum_size = Vector2(128.0, 32.0)
		key_btn.add_theme_font_size_override("font_size", 13)
		key_btn.text = _get_display_for_action(act)
		_style_key_button(key_btn, false)
		key_btn.pressed.connect(func() -> void:
			_listening_action = act
			refresh_bindings()
			_update_hint("请为「%s」按下新的键盘或鼠标按键（按 Esc 取消）" % label_zh, COL_GOLD)
		)
		hbox.add_child(key_btn)
		_action_buttons[act] = key_btn


func _fetch_action_entries() -> Array:
	var ib := _get_input_bindings()
	if ib != null and ib.has_method("get_rebindable_actions"):
		var arr: Variant = ib.call("get_rebindable_actions")
		if arr is Array and not (arr as Array).is_empty():
			return arr as Array
	return FALLBACK_ACTIONS


func _get_display_for_action(action: String) -> String:
	var ib := _get_input_bindings()
	if ib != null and ib.has_method("get_binding_display"):
		return str(ib.call("get_binding_display", action))
	return format_action_from_input_map(action)


## Shared static helper to format live InputMap action labels cleanly even without InputBindings.
static func format_action_from_input_map(action: String, default_txt: String = "-") -> String:
	if not InputMap.has_action(action):
		return default_txt
	var events := InputMap.action_get_events(action)
	if events.is_empty():
		return default_txt
	var ev := events[0]
	if ev is InputEventMouseButton:
		match (ev as InputEventMouseButton).button_index:
			MOUSE_BUTTON_LEFT:
				return "左键"
			MOUSE_BUTTON_RIGHT:
				return "右键"
			MOUSE_BUTTON_MIDDLE:
				return "中键"
			MOUSE_BUTTON_XBUTTON1:
				return "侧键1"
			MOUSE_BUTTON_XBUTTON2:
				return "侧键2"
			_:
				return "鼠标%d" % (ev as InputEventMouseButton).button_index
	if ev is InputEventKey:
		var ke := ev as InputEventKey
		var code := ke.physical_keycode if ke.physical_keycode != 0 else ke.keycode
		match code:
			KEY_SHIFT:
				return "Shift"
			KEY_CTRL:
				return "Ctrl"
			KEY_ALT:
				return "Alt"
			KEY_SPACE:
				return "Space"
			KEY_TAB:
				return "Tab"
			KEY_ESCAPE:
				return "Esc"
			_:
				var s := OS.get_keycode_string(code)
				return s if s != "" else default_txt
	return default_txt


func _update_hint(text: String, col: Color) -> void:
	if _hint_label != null:
		_hint_label.text = text
		_hint_label.add_theme_color_override("font_color", col)


func _style_key_button(btn: Button, is_listening: bool) -> void:
	if is_listening:
		var sb := _make_sharp_box(Color(0.24, 0.18, 0.06, 0.96), COL_GOLD, 2, 1)
		btn.add_theme_stylebox_override("normal", sb)
		btn.add_theme_stylebox_override("hover", sb)
		btn.add_theme_stylebox_override("pressed", sb)
		btn.add_theme_color_override("font_color", COL_GOLD)
	else:
		var sb := _make_sharp_box(COL_KEYCAP_BG, COL_KEYCAP_BORDER, 2, 1)
		var hover := _make_sharp_box(Color(0.18, 0.20, 0.24, 0.98), COL_WHITE, 2, 1)
		btn.add_theme_stylebox_override("normal", sb)
		btn.add_theme_stylebox_override("hover", hover)
		btn.add_theme_stylebox_override("pressed", sb)
		btn.add_theme_color_override("font_color", COL_WHITE)


func _make_footer_btn(text: String, primary: bool) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size.y = 38.0
	btn.add_theme_font_size_override("font_size", 14)
	if primary:
		btn.add_theme_color_override("font_color", COL_WHITE)
		btn.add_theme_stylebox_override("normal", _make_sharp_box(COL_CRIMSON, COL_CRIMSON, 0, 1))
		btn.add_theme_stylebox_override("hover", _make_sharp_box(COL_CRIMSON.lightened(0.10), COL_WHITE, 0, 1))
		btn.add_theme_stylebox_override("pressed", _make_sharp_box(COL_CRIMSON.darkened(0.10), COL_CRIMSON, 0, 1))
	else:
		btn.add_theme_color_override("font_color", COL_MUTED)
		btn.add_theme_stylebox_override("normal", _make_sharp_box(Color(1.0, 1.0, 1.0, 0.04), COL_HAIRLINE, 0, 1))
		btn.add_theme_stylebox_override("hover", _make_sharp_box(Color(1.0, 1.0, 1.0, 0.10), COL_GOLD, 0, 1))
		btn.add_theme_stylebox_override("pressed", _make_sharp_box(Color(1.0, 1.0, 1.0, 0.06), COL_HAIRLINE, 0, 1))
	return btn


func _make_hairline() -> ColorRect:
	var line := ColorRect.new()
	line.custom_minimum_size.y = 1.0
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.color = COL_HAIRLINE
	return line


func _make_sharp_box(bg: Color, border: Color, radius: int, border_w: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	return sb

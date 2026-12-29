class_name KeybindPanel
extends Control
## Sleek Self-Service Keybind Rebinding Modal Panel for USTC Campus Combat
## Accessible from BOTH the Title Menu and Esc Pause Menu.
## Connects seamlessly to InputBindings autoload (persisted to user://keybindings.cfg)
## with safe InputMap fallback so it compiles & functions cleanly standalone.

signal closed()
signal bindings_updated()

const COLOR_BG := Color(0.035, 0.062, 0.105, 0.94)
const COLOR_CARD := Color(0.06, 0.10, 0.16, 0.84)
const COLOR_BORDER := Color(0.24, 0.68, 0.94, 0.52)
const COLOR_CYAN := Color(0.22, 0.82, 0.98, 1.0)
const COLOR_AMBER := Color(0.98, 0.66, 0.16, 1.0)
const COLOR_USTC_BLUE := Color(0.04, 0.34, 0.68, 1.0)
const COLOR_TEXT := Color(0.95, 0.97, 0.99, 1.0)
const COLOR_TEXT_DIM := Color(0.68, 0.76, 0.84, 0.92)

const FALLBACK_ACTIONS: Array[Dictionary] = [
	{"action": "move_forward", "label_zh": "向前移动", "category": "移动"},
	{"action": "move_back", "label_zh": "向后移动", "category": "移动"},
	{"action": "move_left", "label_zh": "向左移动", "category": "移动"},
	{"action": "move_right", "label_zh": "向右移动", "category": "移动"},
	{"action": "sprint", "label_zh": "疾跑", "category": "移动"},
	{"action": "jump", "label_zh": "跳跃 / 抓钩跃顶", "category": "移动"},
	{"action": "crouch", "label_zh": "蹲伏", "category": "移动"},
	{"action": "grapple", "label_zh": "抓钩飞楼", "category": "技能"},
	{"action": "skill_toggle", "label_zh": "爆破技能切换", "category": "技能"},
	{"action": "fire", "label_zh": "开火 / 发射爆破弹", "category": "战斗"},
	{"action": "aim", "label_zh": "开镜瞄准 (ADS)", "category": "战斗"},
	{"action": "reload", "label_zh": "换弹", "category": "战斗"},
	{"action": "weapon_1", "label_zh": "主武器 · 步枪", "category": "武器"},
	{"action": "weapon_2", "label_zh": "副武器 · 霰弹枪", "category": "武器"},
	{"action": "camera_toggle", "label_zh": "切换 1P / 3P 视角", "category": "界面"},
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
# Public API
# ---------------------------------------------------------------------------
func open_panel() -> void:
	_listening_action = ""
	visible = true
	refresh_bindings()
	_update_hint("点击任意按键后输入新键位 (支持键盘与鼠标键) · 按 Esc 取消当前绑定 · 自动保存", COLOR_TEXT_DIM)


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
		var act := str(entry.get("action", ""))
		var btn := _action_buttons.get(act) as Button
		if btn == null:
			continue
		if _listening_action == act:
			btn.text = "按下任意按键... (Esc取消)"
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

	# Currently capturing a new binding for _listening_action
	if event is InputEventKey:
		var ke := event as InputEventKey
		if not ke.pressed or ke.echo:
			return
		get_viewport().set_input_as_handled()
		if ke.keycode == KEY_ESCAPE or ke.physical_keycode == KEY_ESCAPE:
			_listening_action = ""
			refresh_bindings()
			_update_hint("已取消按键修改", COLOR_TEXT_DIM)
			return
		_apply_rebind(_listening_action, ke.duplicate())
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			return
		# Ignore scroll wheel so users can scroll without accidental binds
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
	_update_hint("已保存新按键: [%s] (已自动写入本地配置)" % shown, COLOR_CYAN)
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
	_update_hint("已恢复全部默认键位 (Shift 疾跑 · E 抓钩 · Q 技能)", COLOR_AMBER)
	bindings_updated.emit()


func _on_keybindings_changed() -> void:
	if visible:
		refresh_bindings()


# ---------------------------------------------------------------------------
# UI Construction
# ---------------------------------------------------------------------------
func _build_ui() -> void:
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.01, 0.02, 0.04, 0.68)
	add_child(dim)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.14
	panel.anchor_right = 0.86
	panel.anchor_top = 0.07
	panel.anchor_bottom = 0.93
	var sb := _make_style(COLOR_BG, COLOR_CYAN, 12, 2)
	sb.content_margin_left = 26.0
	sb.content_margin_right = 26.0
	sb.content_margin_top = 20.0
	sb.content_margin_bottom = 20.0
	panel.add_theme_stylebox_override("panel", sb)
	add_child(panel)

	var root_v := VBoxContainer.new()
	root_v.add_theme_constant_override("separation", 10)
	panel.add_child(root_v)

	var title := Label.new()
	title.text = "按键设置  KEYBINDS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", COLOR_TEXT)
	root_v.add_child(title)

	_hint_label = Label.new()
	_hint_label.text = "点击任意按键后输入新键位 (支持键盘与鼠标键) · 按 Esc 取消当前绑定 · 自动保存"
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.add_theme_font_size_override("font_size", 13)
	_hint_label.add_theme_color_override("font_color", COLOR_TEXT_DIM)
	root_v.add_child(_hint_label)

	root_v.add_child(HSeparator.new())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_v.add_child(scroll)

	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 16)
	_grid.add_theme_constant_override("v_separation", 8)
	scroll.add_child(_grid)

	root_v.add_child(HSeparator.new())

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 14)
	root_v.add_child(footer)

	var reset_btn := _make_footer_btn("恢复默认键位  RESET DEFAULTS", Color(0.24, 0.14, 0.04, 0.92), COLOR_AMBER)
	reset_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset_btn.pressed.connect(_on_reset_defaults_pressed)
	footer.add_child(reset_btn)

	var done_btn := _make_footer_btn("完成关闭  DONE", COLOR_USTC_BLUE, COLOR_CYAN)
	done_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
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
		var rsb := _make_style(COLOR_CARD, Color(0.20, 0.36, 0.50, 0.36), 7, 1)
		rsb.content_margin_left = 12.0
		rsb.content_margin_right = 10.0
		rsb.content_margin_top = 6.0
		rsb.content_margin_bottom = 6.0
		row_panel.add_theme_stylebox_override("panel", rsb)
		_grid.add_child(row_panel)

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 8)
		row_panel.add_child(hbox)

		var left_v := VBoxContainer.new()
		left_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		left_v.add_theme_constant_override("separation", 1)
		hbox.add_child(left_v)

		var name_lbl := Label.new()
		name_lbl.text = label_zh
		name_lbl.add_theme_font_size_override("font_size", 14)
		name_lbl.add_theme_color_override("font_color", COLOR_TEXT)
		left_v.add_child(name_lbl)

		if cat != "":
			var cat_lbl := Label.new()
			cat_lbl.text = cat
			cat_lbl.add_theme_font_size_override("font_size", 10)
			cat_lbl.add_theme_color_override("font_color", COLOR_TEXT_DIM)
			left_v.add_child(cat_lbl)

		var key_btn := Button.new()
		key_btn.custom_minimum_size = Vector2(158.0, 34.0)
		key_btn.add_theme_font_size_override("font_size", 13)
		key_btn.text = _get_display_for_action(act)
		_style_key_button(key_btn, false)
		key_btn.pressed.connect(func() -> void:
			_listening_action = act
			refresh_bindings()
			_update_hint("请为「%s」按下新的键盘或鼠标按键 (按 Esc 取消)..." % label_zh, COLOR_AMBER)
		)
		hbox.add_child(key_btn)
		_action_buttons[act] = key_btn


func _fetch_action_entries() -> Array:
	var ib := _get_input_bindings()
	if ib != null and ib.has_method("get_rebindable_actions"):
		var arr = ib.call("get_rebindable_actions")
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
		var sb := _make_style(Color(0.28, 0.16, 0.03, 0.96), COLOR_AMBER, 6, 2)
		btn.add_theme_stylebox_override("normal", sb)
		btn.add_theme_stylebox_override("hover", sb)
		btn.add_theme_stylebox_override("pressed", sb)
		btn.add_theme_color_override("font_color", Color(1.0, 0.92, 0.56))
	else:
		var sb := _make_style(Color(0.08, 0.16, 0.25, 0.92), COLOR_BORDER, 6, 1)
		btn.add_theme_stylebox_override("normal", sb)
		btn.add_theme_stylebox_override("hover", _make_style(Color(0.12, 0.24, 0.36, 0.96), COLOR_CYAN, 6, 2))
		btn.add_theme_stylebox_override("pressed", sb)
		btn.add_theme_color_override("font_color", COLOR_CYAN)


func _make_footer_btn(text: String, bg: Color, border: Color) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size.y = 42.0
	btn.add_theme_font_size_override("font_size", 15)
	btn.add_theme_color_override("font_color", COLOR_TEXT)
	btn.add_theme_stylebox_override("normal", _make_style(bg, border, 8, 2))
	btn.add_theme_stylebox_override("hover", _make_style(bg.lightened(0.14), border.lightened(0.12), 8, 2))
	btn.add_theme_stylebox_override("pressed", _make_style(bg.darkened(0.10), border, 8, 2))
	return btn


func _make_style(bg: Color, border: Color, radius: int, border_w: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	return sb

extends Node
## Runtime Self-Service Keybind Manager for USTC Campus Combat
## Persists custom player keybindings to user://keybindings.cfg and syncs Godot InputMap + GameEvents.
## Default Sprint = Shift, Grapple = E, Skill Toggle = Q, Fire = LMB, Aim = RMB.

const CONFIG_PATH: String = "user://keybindings.cfg"
const CONFIG_SECTION: String = "keybindings"

const ACTION_DEFS: Array[Dictionary] = [
	{"action": "move_forward", "label_zh": "前进", "category": "移动", "type": "key", "code": KEY_W},
	{"action": "move_back", "label_zh": "后退", "category": "移动", "type": "key", "code": KEY_S},
	{"action": "move_left", "label_zh": "左移", "category": "移动", "type": "key", "code": KEY_A},
	{"action": "move_right", "label_zh": "右移", "category": "移动", "type": "key", "code": KEY_D},
	{"action": "sprint", "label_zh": "疾跑", "category": "移动", "type": "key", "code": KEY_SHIFT},
	{"action": "jump", "label_zh": "跳跃 / 立即复活", "category": "移动", "type": "key", "code": KEY_SPACE},
	{"action": "crouch", "label_zh": "蹲伏", "category": "移动", "type": "key", "code": KEY_C, "alt_code": KEY_CTRL},
	{"action": "grapple", "label_zh": "战术抓钩 (通用机动)", "category": "移动", "type": "key", "code": KEY_E},
	{"action": "fire", "label_zh": "开火 / 释放技能", "category": "战斗", "type": "mouse", "code": MOUSE_BUTTON_LEFT},
	{"action": "aim", "label_zh": "瞄准 / 墙体方向", "category": "战斗", "type": "mouse", "code": MOUSE_BUTTON_RIGHT},
	{"action": "skill_toggle", "label_zh": "奥术爆破 (准备)", "category": "技能", "type": "key", "code": KEY_Q},
	{"action": "skill_wall", "label_zh": "构筑墙体 (准备)", "category": "技能", "type": "key", "code": KEY_F},
	{"action": "reload", "label_zh": "换弹", "category": "战斗", "type": "key", "code": KEY_R},
	{"action": "weapon_1", "label_zh": "突击步枪", "category": "武器", "type": "key", "code": KEY_1},
	{"action": "weapon_2", "label_zh": "战术霰弹枪", "category": "武器", "type": "key", "code": KEY_2},
	{"action": "camera_toggle", "label_zh": "切换 1P/3P 视角", "category": "视角", "type": "key", "code": KEY_V},
	{"action": "scoreboard", "label_zh": "战绩面板", "category": "界面", "type": "key", "code": KEY_TAB},
]

var _default_events: Dictionary = {}


func _init() -> void:
	_build_default_events()


func _ready() -> void:
	if _default_events.is_empty():
		_build_default_events()
	_ensure_actions_exist()
	load_bindings()


func _build_default_events() -> void:
	_default_events.clear()
	for d in ACTION_DEFS:
		var act: String = str(d["action"])
		_default_events[act] = _make_event(str(d["type"]), int(d["code"]))


func _ensure_actions_exist() -> void:
	for d in ACTION_DEFS:
		var act: String = str(d["action"])
		if not InputMap.has_action(act):
			InputMap.add_action(act, 0.2)
		if InputMap.action_get_events(act).is_empty():
			InputMap.action_add_event(act, (_default_events[act] as InputEvent).duplicate())
			if d.has("alt_code"):
				InputMap.action_add_event(act, _make_event("key", int(d["alt_code"])))


func _make_event(ev_type: String, code: int) -> InputEvent:
	if ev_type == "mouse":
		var mb := InputEventMouseButton.new()
		mb.button_index = code as MouseButton
		return mb
	var k := InputEventKey.new()
	k.physical_keycode = code as Key
	return k


func _normalize_event(ev: InputEvent) -> InputEvent:
	if ev is InputEventKey:
		var src := ev as InputEventKey
		var code: int = int(src.physical_keycode) if src.physical_keycode != KEY_NONE else int(src.keycode)
		if code == KEY_NONE or code == KEY_ESCAPE:
			return null
		var clean := InputEventKey.new()
		clean.physical_keycode = code as Key
		return clean
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		var idx: int = int(mb.button_index)
		if idx <= 0:
			return null
		var clean_mb := InputEventMouseButton.new()
		clean_mb.button_index = idx as MouseButton
		return clean_mb
	return null


func _events_equal(a: InputEvent, b: InputEvent) -> bool:
	if a == null or b == null:
		return false
	if a is InputEventKey and b is InputEventKey:
		var ka := a as InputEventKey
		var kb := b as InputEventKey
		var ca: int = int(ka.physical_keycode) if ka.physical_keycode != KEY_NONE else int(ka.keycode)
		var cb: int = int(kb.physical_keycode) if kb.physical_keycode != KEY_NONE else int(kb.keycode)
		return ca == cb and ca != KEY_NONE
	if a is InputEventMouseButton and b is InputEventMouseButton:
		return (a as InputEventMouseButton).button_index == (b as InputEventMouseButton).button_index
	return false


func _is_rebindable(action: String) -> bool:
	return _default_events.has(action)


func _emit_changed() -> void:
	if not is_inside_tree():
		return
	var ev := get_node_or_null("/root/GameEvents")
	if ev != null and ev.has_signal("keybindings_changed"):
		ev.emit_signal("keybindings_changed")


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------
func get_rebindable_actions() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for d in ACTION_DEFS:
		var act: String = str(d["action"])
		out.append({
			"action": act,
			"label_zh": str(d["label_zh"]),
			"category": str(d["category"]),
			"default_event": (_default_events[act] as InputEvent).duplicate(),
			"current_display": get_binding_display(act),
		})
	return out


func get_binding_event(action: String) -> InputEvent:
	if InputMap.has_action(action):
		var evs := InputMap.action_get_events(action)
		if not evs.is_empty():
			return evs[0]
	if _default_events.has(action):
		return _default_events[action] as InputEvent
	return null


func get_binding_display(action: String) -> String:
	var ev := get_binding_event(action)
	if ev == null:
		return "--"
	return format_event_display(ev)


func format_event_display(ev: InputEvent) -> String:
	if ev == null:
		return "--"
	if ev is InputEventMouseButton:
		var idx: int = int((ev as InputEventMouseButton).button_index)
		match idx:
			MOUSE_BUTTON_LEFT:
				return "左键"
			MOUSE_BUTTON_RIGHT:
				return "右键"
			MOUSE_BUTTON_MIDDLE:
				return "中键"
			MOUSE_BUTTON_WHEEL_UP:
				return "滚轮上"
			MOUSE_BUTTON_WHEEL_DOWN:
				return "滚轮下"
			MOUSE_BUTTON_XBUTTON1:
				return "侧键1"
			MOUSE_BUTTON_XBUTTON2:
				return "侧键2"
			_:
				return "鼠标%d" % idx
	if ev is InputEventKey:
		var k := ev as InputEventKey
		var code: Key = k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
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
			KEY_CAPSLOCK:
				return "Caps"
			KEY_ENTER, KEY_KP_ENTER:
				return "Enter"
			KEY_BACKSPACE:
				return "Back"
			KEY_UP:
				return "↑"
			KEY_DOWN:
				return "↓"
			KEY_LEFT:
				return "←"
			KEY_RIGHT:
				return "→"
			_:
				var s := OS.get_keycode_string(code)
				return s if s != "" else "?"
	return ev.as_text()


## Rebinds `action` to `event`, swapping cleanly if another gameplay action already used that key/button.
func rebind_action(action: String, event: InputEvent, persist: bool = true) -> bool:
	if not _is_rebindable(action):
		return false
	var clean := _normalize_event(event)
	if clean == null:
		return false

	var prev_primary := get_binding_event(action)
	if _events_equal(prev_primary, clean):
		return true

	# Swap cleanly if another rebindable gameplay action already owns `clean`
	for d in ACTION_DEFS:
		var other_act: String = str(d["action"])
		if other_act == action:
			continue
		var other_ev := get_binding_event(other_act)
		if _events_equal(other_ev, clean):
			InputMap.action_erase_events(other_act)
			if prev_primary != null:
				InputMap.action_add_event(other_act, prev_primary.duplicate())
			elif _default_events.has(other_act):
				InputMap.action_add_event(other_act, (_default_events[other_act] as InputEvent).duplicate())
			break

	InputMap.action_erase_events(action)
	InputMap.action_add_event(action, clean)

	if persist:
		save_bindings()
	_emit_changed()
	return true


func reset_action_default(action: String, persist: bool = true) -> void:
	if not _is_rebindable(action):
		return
	var def_ev := _default_events[action] as InputEvent
	InputMap.action_erase_events(action)
	InputMap.action_add_event(action, def_ev.duplicate())
	for d in ACTION_DEFS:
		if str(d["action"]) == action and d.has("alt_code"):
			InputMap.action_add_event(action, _make_event("key", int(d["alt_code"])))
			break
	if persist:
		save_bindings()
	_emit_changed()


func reset_all_defaults(persist: bool = true) -> void:
	for d in ACTION_DEFS:
		var act: String = str(d["action"])
		InputMap.action_erase_events(act)
		InputMap.action_add_event(act, (_default_events[act] as InputEvent).duplicate())
		if d.has("alt_code"):
			InputMap.action_add_event(act, _make_event("key", int(d["alt_code"])))
	if persist:
		save_bindings()
	_emit_changed()


func save_bindings() -> void:
	var cfg := ConfigFile.new()
	for d in ACTION_DEFS:
		var act: String = str(d["action"])
		var ev := get_binding_event(act)
		if ev is InputEventKey:
			var k := ev as InputEventKey
			var code: int = int(k.physical_keycode) if k.physical_keycode != KEY_NONE else int(k.keycode)
			cfg.set_value(CONFIG_SECTION, act, {"type": "key", "code": code})
		elif ev is InputEventMouseButton:
			cfg.set_value(CONFIG_SECTION, act, {"type": "mouse", "code": int((ev as InputEventMouseButton).button_index)})
	cfg.save(CONFIG_PATH)


func load_bindings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG_PATH) != OK:
		return
	var any_loaded := false
	for d in ACTION_DEFS:
		var act: String = str(d["action"])
		if not cfg.has_section_key(CONFIG_SECTION, act):
			continue
		var raw: Variant = cfg.get_value(CONFIG_SECTION, act, null)
		if raw is Dictionary:
			var rd := raw as Dictionary
			var ev_type := str(rd.get("type", "key"))
			var code := int(rd.get("code", 0))
			if code > 0 and code != KEY_ESCAPE:
				var ev := _make_event(ev_type, code)
				InputMap.action_erase_events(act)
				InputMap.action_add_event(act, ev)
				if d.has("alt_code") and ev_type == "key" and code == int(d["code"]):
					InputMap.action_add_event(act, _make_event("key", int(d["alt_code"])))
				any_loaded = true
	if any_loaded:
		_emit_changed()

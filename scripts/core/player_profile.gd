extends Node
## Persistent Operator Callsign & Profile Manager for 《科大战境 // USTC: BREACH》
## Persists saved nickname to user://player_profile.cfg while keeping CLI --nick as a
## session-only override so dual-instance testing never clobbers the user's saved profile.

const PROFILE_PATH: String = "user://player_profile.cfg"
const PROFILE_SECTION: String = "profile"
const PROFILE_KEY_NICKNAME: String = "nickname"
const DEFAULT_NICKNAME: String = "科大干员"
const MAX_NICKNAME_LENGTH: int = 16

var _saved_nickname: String = DEFAULT_NICKNAME
var _session_override: String = ""


func _ready() -> void:
	load_profile()
	_sync_network_nickname()


func _net() -> Node:
	if not is_inside_tree():
		return null
	return get_node_or_null("/root/NetworkManager")


func _events() -> Node:
	if not is_inside_tree():
		return null
	return get_node_or_null("/root/GameEvents")


static func sanitize_nickname(raw: String) -> String:
	var s := raw.replace("\n", "").replace("\r", "").replace("\t", "")
	s = s.replace("[", "").replace("]", "")
	s = s.strip_edges()
	if s.length() > MAX_NICKNAME_LENGTH:
		s = s.left(MAX_NICKNAME_LENGTH).strip_edges()
	if s.is_empty():
		return DEFAULT_NICKNAME
	return s


func get_nickname() -> String:
	if _session_override != "":
		return _session_override
	return _saved_nickname


func get_saved_nickname() -> String:
	return _saved_nickname


func has_session_override() -> bool:
	return _session_override != ""


func set_session_override(raw: String) -> String:
	var clean := sanitize_nickname(raw)
	_session_override = clean
	_sync_network_nickname()
	_emit_nickname_changed(clean)
	return clean


func clear_session_override() -> void:
	_session_override = ""
	_sync_network_nickname()
	_emit_nickname_changed(_saved_nickname)


func set_nickname(raw: String, persist: bool = true) -> String:
	var clean := sanitize_nickname(raw)
	if persist:
		_saved_nickname = clean
		_session_override = ""
		save_profile()
	else:
		_session_override = clean
	_sync_network_nickname()
	_emit_nickname_changed(clean)
	return clean


func load_profile() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PROFILE_PATH) != OK:
		_saved_nickname = DEFAULT_NICKNAME
		return
	var raw: Variant = cfg.get_value(PROFILE_SECTION, PROFILE_KEY_NICKNAME, DEFAULT_NICKNAME)
	_saved_nickname = sanitize_nickname(str(raw))


func save_profile() -> void:
	var cfg := ConfigFile.new()
	cfg.load(PROFILE_PATH)
	cfg.set_value(PROFILE_SECTION, PROFILE_KEY_NICKNAME, _saved_nickname)
	cfg.save(PROFILE_PATH)


func _sync_network_nickname() -> void:
	var nm := _net()
	if nm != null:
		nm.set("local_nickname", get_nickname())


func _emit_nickname_changed(new_name: String) -> void:
	if not is_inside_tree():
		return
	var ev := _events()
	if ev != null and ev.has_signal("player_nickname_changed"):
		ev.emit_signal("player_nickname_changed", new_name)

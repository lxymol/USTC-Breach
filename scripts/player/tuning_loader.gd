extends RefCounted
## Hot-patchable gameplay tuning loader for Campus Fight (non-autoload RefCounted helper).
## Loaded via load("res://scripts/player/tuning_loader.gd") / preload(...) so delta .pck
## updates never require editing [autoload] scripts or project.godot.

const _GameConfig := preload("res://scripts/core/game_config.gd")
const TUNING_PATH: String = "res://data/gameplay_tuning.json"

const DEFAULT_MOVEMENT: Dictionary = {
	"walk_speed": 5.6,
	"sprint_speed": 9.4,
	"crouch_speed": 3.1,
	"jump_velocity": 7.2,
	"fov_sprint": 81.0,
	"grapple_max_range": 46.0,
	"grapple_pull_speed": 27.0,
	"grapple_cooldown": 1.6,
	"slide_duration": 0.65,
	"slide_initial_speed": 12.2,
	"slide_end_speed": 3.1,
	"slide_min_sprint_speed": 7.2,
	"slide_cooldown": 1.1,
	"slide_camera_roll_deg": 7.0,
	"slide_capsule_height": 1.02,
	"slide_eye_height": 0.80,
}

const DEFAULT_SLIDE_KEYS: Array[String] = [
	"slide_duration",
	"slide_initial_speed",
	"slide_end_speed",
	"slide_min_sprint_speed",
	"slide_cooldown",
	"slide_camera_roll_deg",
	"slide_capsule_height",
	"slide_eye_height",
]

const DEFAULT_COMBAT: Dictionary = {
	"regen_delay_sec": 5.0,
	"regen_rate_hp_s": 12.0,
	"glass_penetration_mult": 0.88,
	"sniper_sway_amp": 0.0012,
	"rifle_recoil_recovery_rate": 8.5,
}

const DEFAULT_AI_TACTICS: Dictionary = {
	"sniper_switch_dist_m": 38.0,
	"barrier_cover_hp_threshold": 45.0,
	"flank_weight": 0.45,
}


static func load_tuning() -> Dictionary:
	if not FileAccess.file_exists(TUNING_PATH):
		return {}
	var raw: String = FileAccess.get_file_as_string(TUNING_PATH)
	while raw.length() > 0 and raw.unicode_at(0) == 0xFEFF:
		raw = raw.substr(1)
	if raw == "":
		return {}
	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary:
		return parsed as Dictionary
	return {}


static func _merge_float_block(defaults: Dictionary, tuning: Dictionary, section_key: String) -> Dictionary:
	var out: Dictionary = defaults.duplicate(true)
	var src_tuning: Dictionary = tuning if not tuning.is_empty() else load_tuning()
	var sec_raw: Variant = src_tuning.get(section_key, null)
	if sec_raw is Dictionary:
		var sec := sec_raw as Dictionary
		for k in defaults.keys():
			if sec.has(k):
				var val: Variant = sec[k]
				if val is float or val is int:
					out[k] = float(val)
	return out


static func get_movement(tuning: Dictionary = {}) -> Dictionary:
	return _merge_float_block(DEFAULT_MOVEMENT, tuning, "movement")


static func get_slide_tuning(tuning: Dictionary = {}) -> Dictionary:
	var mv: Dictionary = get_movement(tuning)
	var out: Dictionary = {}
	for k in DEFAULT_SLIDE_KEYS:
		out[k] = float(mv.get(k, DEFAULT_MOVEMENT.get(k, 0.0)))
	return out


static func get_combat(tuning: Dictionary = {}) -> Dictionary:
	return _merge_float_block(DEFAULT_COMBAT, tuning, "combat")


static func get_ai_tactics(tuning: Dictionary = {}) -> Dictionary:
	return _merge_float_block(DEFAULT_AI_TACTICS, tuning, "ai_tactics")


static func get_weapon(weapon_id: String, tuning: Dictionary = {}) -> Dictionary:
	var base_raw: Variant = _GameConfig.WEAPONS.get(weapon_id, {})
	var out: Dictionary = (base_raw as Dictionary).duplicate(true) if base_raw is Dictionary else {}
	var src_tuning: Dictionary = tuning if not tuning.is_empty() else load_tuning()
	var weapons_raw: Variant = src_tuning.get("weapons", null)
	if weapons_raw is Dictionary:
		var w_dict := weapons_raw as Dictionary
		var w_entry: Variant = w_dict.get(weapon_id, null)
		if w_entry is Dictionary:
			var entry := w_entry as Dictionary
			for k in entry.keys():
				out[k] = entry[k]
	return out

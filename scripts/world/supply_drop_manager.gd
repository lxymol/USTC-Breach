class_name SupplyDropManager
extends Node3D
## Dynamic Quantum Supply Drop Manager for Campus Fight (FFA / TDM / Domination / Sandbox).
## Spawns deterministic match_seed-sequenced USTC Quantum Supply Pods with orbital sky-beams
## onto 6 verified open-sky plaza/courtyard/rooftop locations.
## Pods open via shooting (100 HP) or proximity (2.4m), granting 20.0s Overdrive Buffs:
##   - "overclock" (超频奥术): 2.5x Q recharge + instant +1 Q charge
##   - "shield"    (动能护盾): +50 cyan Over-Shield HP + 15% sprint speed
##   - "grapple"   (极速飞索): 0.75s E grapple cooldown + 1.35x reload speed

const _GameConfig := preload("res://scripts/core/game_config.gd")

signal pod_inbound(loc_name: String, buff_id: String, pos: Vector3, eta: float)
signal pod_landed(loc_name: String, buff_id: String, pos: Vector3)
signal pod_opened(claimer_id: String, claimer_team: int, buff_id: String, pos: Vector3, loc_name: String)

const DROP_LOCATIONS: Array[Dictionary] = [
	{"id": "guo_moruo_plaza", "name": "郭沫若广场", "pos": Vector3(0.0, 0.05, 61.2)},
	{"id": "yj_forecourt", "name": "一教前庭", "pos": Vector3(0.0, 0.05, -24.0)},
	{"id": "yj_rooftop", "name": "一教屋顶", "pos": Vector3(0.0, 16.45, -63.0)},
	{"id": "lib_plaza", "name": "老图书馆广场", "pos": Vector3(14.0, 0.05, 103.5)},
	{"id": "h2o_plaza", "name": "水上报告厅广场", "pos": Vector3(75.3, 0.05, 40.5)},
	{"id": "sgy_courtyard", "name": "少年班学院庭院", "pos": Vector3(83.5, 0.05, 86.0)},
]

const BUFF_IDS: Array[String] = ["overclock", "shield", "grapple"]
const ENABLED_MODES: Array[String] = ["ffa", "tdm", "domination", "sandbox"]

const FIRST_DROP_DELAY: float = 25.0
const SUBSEQUENT_DROP_INTERVAL: float = 55.0
const INBOUND_DURATION: float = 6.0
const POD_MAX_HP: float = 100.0
const POD_PICKUP_RADIUS: float = 2.4
const POD_CRATE_SIZE: float = 1.2
const DROP_START_HEIGHT: float = 42.0
const DROP_REST_HEIGHT: float = 0.65
const SKY_BEAM_HEIGHT: float = 45.0
const OPEN_LINGER_DURATION: float = 1.8
const BUFF_DURATION: float = 20.0
const SEED_SALT: int = 0x51A9D20F

const STATE_RANK: Dictionary = {
	"idle": 0,
	"inbound": 1,
	"landed": 2,
	"opened": 3,
}


## Hitbox StaticBody3D subclass so bullet raycasts, projectiles, and damage_collider
## can directly query metadata "supply_drop_pod" and call apply_damage / take_damage.
class PodHitBody extends StaticBody3D:
	var _manager_iid: int = 0

	func _get_manager() -> SupplyDropManager:
		if _manager_iid <= 0:
			return null
		var obj: Variant = instance_from_id(_manager_iid)
		if is_instance_valid(obj) and obj is SupplyDropManager:
			return obj as SupplyDropManager
		return null

	func apply_damage(dmg: float, attacker_id: String = "", attacker_team: int = -1) -> Dictionary:
		var mgr := _get_manager()
		if mgr != null:
			return mgr.damage_pod(dmg, attacker_id, attacker_team)
		return {"hit": false, "opened": false}

	func take_damage(
		dmg: float,
		_weapon_id: String = "",
		attacker_id: String = "",
		_attacker_name: String = "",
		_hit_pos: Vector3 = Vector3.ZERO,
		_impulse: Vector3 = Vector3.ZERO,
		_is_headshot: bool = false,
		attacker_team: int = -1
	) -> Dictionary:
		var mgr := _get_manager()
		if mgr != null:
			return mgr.damage_pod(dmg, attacker_id, attacker_team)
		return {"hit": false, "opened": false}

	func damage_collider(
		_collider: Variant,
		_shape_idx: int,
		damage: float,
		_hit_pos: Vector3 = Vector3.ZERO,
		_hit_dir: Vector3 = Vector3.ZERO,
		attacker_id: String = "",
		_attacker_name: String = "",
		_source: String = "weapon"
	) -> Dictionary:
		var mgr := _get_manager()
		if mgr != null:
			var res: Dictionary = mgr.damage_pod(damage, attacker_id, -1)
			return {
				"hit": bool(res.get("hit", false)),
				"destroyed": 1 if bool(res.get("opened", false)) else 0,
				"surface": "metal",
				"opened": bool(res.get("opened", false)),
			}
		return {"hit": false, "destroyed": 0}


var _rng := RandomNumberGenerator.new()
var _match_seed: int = 1958
var _mode: String = "ffa"
var _enabled: bool = false

var _seq: int = 0
var _state: String = "idle" # "idle" | "inbound" | "landed" | "opened"
var _drop_pos: Vector3 = Vector3.ZERO
var _loc_id: String = ""
var _loc_name: String = ""
var _buff_id: String = ""
var _eta: float = 0.0
var _hp: float = POD_MAX_HP
var _max_hp: float = POD_MAX_HP
var _claimer_id: String = ""
var _claimer_team: int = -1

var _timer_to_next_drop: float = FIRST_DROP_DELAY
var _opened_linger_timer: float = 0.0
var _last_loc_idx: int = -1
var _buff_start_offset: int = 0
var _pending_open_event: bool = false
var _anim_time: float = 0.0
var _damage_flash_timer: float = 0.0
var _open_flash_timer: float = 0.0

var _vis_inbound_seq: int = -1
var _vis_landed_seq: int = -1
var _vis_opened_seq: int = -1

# Visual & Physics Nodes (built cleanly on demand, freed on cleanup/_exit_tree)
var _visual_root: Node3D = null
var _beam_root: Node3D = null
var _beam_outer: MeshInstance3D = null
var _beam_inner: MeshInstance3D = null
var _beam_outer_mat: StandardMaterial3D = null
var _beam_inner_mat: StandardMaterial3D = null
var _ground_ring: MeshInstance3D = null
var _ground_ring_mat: StandardMaterial3D = null
var _beam_light: OmniLight3D = null

var _pod_pivot: Node3D = null
var _pod_body: PodHitBody = null
var _pod_core_strips: Array[MeshInstance3D] = []
var _pod_core_mat: StandardMaterial3D = null
var _thruster_mesh: MeshInstance3D = null
var _thruster_light: OmniLight3D = null
var _open_flash_mesh: MeshInstance3D = null
var _open_flash_mat: StandardMaterial3D = null


static func get_buff_display_name(buff_id: String) -> String:
	match buff_id:
		"overclock":
			return "超频奥术"
		"shield":
			return "动能护盾"
		"grapple":
			return "极速飞索"
		_:
			return ""


static func get_buff_accent_color(buff_id: String) -> Color:
	match buff_id:
		"overclock":
			return Color(1.0, 0.78, 0.28, 1.0)
		"shield":
			return Color(0.24, 0.88, 1.0, 1.0)
		"grapple":
			return Color(0.32, 0.96, 0.68, 1.0)
		_:
			return Color(0.92, 0.78, 0.36, 1.0)


func _events() -> Node:
	if not is_inside_tree():
		return null
	return get_node_or_null("/root/GameEvents")


func _exit_tree() -> void:
	cleanup()


func setup(match_seed: int, mode: String) -> void:
	reset(match_seed, mode)


func reset(match_seed: int, mode: String) -> void:
	cleanup()
	_match_seed = match_seed
	_mode = mode.strip_edges().to_lower()
	_enabled = _mode in ENABLED_MODES

	_rng.seed = match_seed ^ SEED_SALT
	_buff_start_offset = _rng.randi_range(0, BUFF_IDS.size() - 1)
	_seq = 0
	_state = "idle"
	_drop_pos = Vector3.ZERO
	_loc_id = ""
	_loc_name = ""
	_buff_id = ""
	_eta = 0.0
	_hp = POD_MAX_HP
	_max_hp = POD_MAX_HP
	_claimer_id = ""
	_claimer_team = -1
	_timer_to_next_drop = FIRST_DROP_DELAY
	_opened_linger_timer = 0.0
	_last_loc_idx = -1
	_pending_open_event = false
	_anim_time = 0.0
	_damage_flash_timer = 0.0
	_open_flash_timer = 0.0
	_vis_inbound_seq = -1
	_vis_landed_seq = -1
	_vis_opened_seq = -1


func cleanup() -> void:
	_enabled = false
	_state = "idle"
	_pending_open_event = false
	_eta = 0.0
	_hp = POD_MAX_HP
	_claimer_id = ""
	_claimer_team = -1
	_buff_id = ""
	_loc_id = ""
	_loc_name = ""
	_drop_pos = Vector3.ZERO
	_vis_inbound_seq = -1
	_vis_landed_seq = -1
	_vis_opened_seq = -1

	if is_instance_valid(_pod_body):
		_pod_body.collision_layer = 0
		_pod_body._manager_iid = 0

	if is_instance_valid(_visual_root):
		var vr: Node3D = _visual_root
		_visual_root = null
		if vr.get_parent() == self:
			remove_child(vr)
		if not vr.is_queued_for_deletion():
			vr.free()
	else:
		_visual_root = null
	_beam_root = null
	_beam_outer = null
	_beam_inner = null
	_beam_outer_mat = null
	_beam_inner_mat = null
	_ground_ring = null
	_ground_ring_mat = null
	_beam_light = null
	_pod_pivot = null
	_pod_body = null
	_pod_core_strips.clear()
	_pod_core_mat = null
	_thruster_mesh = null
	_thruster_light = null
	_open_flash_mesh = null
	_open_flash_mat = null


func trigger_manual_drop(location_index: int = -1, buff_override: String = "") -> Dictionary:
	if not _enabled:
		_enabled = true
	_spawn_next_drop(location_index, buff_override)
	return {
		"event": "inbound",
		"loc_name": _loc_name,
		"claimer_id": "",
		"claimer_team": -1,
		"buff_id": _buff_id,
		"pos": _drop_pos,
	}


func tick(dt: float, actors: Array, is_host: bool) -> Dictionary:
	var result: Dictionary = {
		"event": "none",
		"loc_name": _loc_name,
		"claimer_id": "",
		"claimer_team": -1,
		"buff_id": _buff_id,
		"pos": _drop_pos,
	}

	if _pending_open_event:
		_pending_open_event = false
		result["event"] = "opened"
		result["claimer_id"] = _claimer_id
		result["claimer_team"] = _claimer_team
		result["buff_id"] = _buff_id
		result["pos"] = _drop_pos
		result["loc_name"] = _loc_name
		_update_visuals(dt)
		return result

	if not _enabled:
		return result

	var step_dt: float = maxf(0.0, dt)
	if is_host:
		match _state:
			"idle":
				_timer_to_next_drop -= step_dt
				if _timer_to_next_drop <= 0.0:
					_spawn_next_drop()
					result["event"] = "inbound"
					result["loc_name"] = _loc_name
					result["buff_id"] = _buff_id
					result["pos"] = _drop_pos
			"inbound":
				_eta = maxf(0.0, _eta - step_dt)
				if _eta <= 0.0:
					_transition_to_landed()
					result["event"] = "landed"
					result["loc_name"] = _loc_name
					result["buff_id"] = _buff_id
					result["pos"] = _drop_pos
			"landed":
				var claimer := _find_closest_pickup_actor(actors)
				if bool(claimer.get("valid", false)):
					var cid: String = str(claimer.get("id", ""))
					var cteam: int = int(claimer.get("team", -1))
					_open_pod(cid, cteam)
					result["event"] = "opened"
					result["loc_name"] = _loc_name
					result["claimer_id"] = _claimer_id
					result["claimer_team"] = _claimer_team
					result["buff_id"] = _buff_id
					result["pos"] = _drop_pos
			"opened":
				_opened_linger_timer -= step_dt
				_timer_to_next_drop -= step_dt
				if _timer_to_next_drop <= 0.0:
					_spawn_next_drop()
					result["event"] = "inbound"
					result["loc_name"] = _loc_name
					result["buff_id"] = _buff_id
					result["pos"] = _drop_pos
				elif _opened_linger_timer <= 0.0:
					_state = "idle"
					_hide_all_visuals()
	else:
		# Client smooth interpolation between 1Hz Host sync packets
		if _state == "inbound":
			_eta = maxf(0.0, _eta - step_dt)
		elif _state == "opened":
			_opened_linger_timer -= step_dt
			if _opened_linger_timer <= 0.0:
				_hide_all_visuals()

	_update_visuals(step_dt)
	return result


func damage_pod(dmg: float, attacker_id: String, attacker_team: int = -1) -> Dictionary:
	if not _enabled or _state != "landed" or dmg <= 0.0:
		return {
			"hit": false,
			"opened": false,
			"hp": _hp,
			"max_hp": _max_hp,
			"loc_name": _loc_name,
			"claimer_id": _claimer_id,
			"claimer_team": _claimer_team,
			"buff_id": _buff_id,
			"pos": _drop_pos,
		}

	var net: Node = get_node_or_null("/root/NetworkManager") if is_inside_tree() else null
	if is_instance_valid(net) and net.has_method("is_client") and bool(net.call("is_client")):
		_damage_flash_timer = 0.12
		var ev_c := _events()
		if ev_c != null:
			ev_c.emit_signal("impact_vfx_requested", _drop_pos + Vector3(0.0, DROP_REST_HEIGHT, 0.0), Vector3.UP, "metal", 0.9)
			ev_c.emit_signal("sfx_requested", "impact_metal", _drop_pos, -2.5, randf_range(0.95, 1.12))
		net.call("request_damage", "__supply_drop__", dmg, "rifle", _drop_pos, Vector3.ZERO, false)
		return {
			"hit": true,
			"opened": false,
			"hp": _hp,
			"max_hp": _max_hp,
			"loc_name": _loc_name,
			"claimer_id": "",
			"claimer_team": -1,
			"buff_id": _buff_id,
			"pos": _drop_pos,
		}

	_hp = maxf(0.0, _hp - dmg)
	_damage_flash_timer = 0.16

	var ev := _events()
	if ev != null:
		ev.emit_signal("impact_vfx_requested", _drop_pos + Vector3(0.0, DROP_REST_HEIGHT, 0.0), Vector3.UP, "metal", 0.9)
		ev.emit_signal("sfx_requested", "impact_metal", _drop_pos, -2.5, randf_range(0.95, 1.12))

	if _hp <= 0.0:
		_open_pod(attacker_id, attacker_team)
		_pending_open_event = true
		return {
			"hit": true,
			"opened": true,
			"hp": 0.0,
			"max_hp": _max_hp,
			"loc_name": _loc_name,
			"claimer_id": _claimer_id,
			"claimer_team": _claimer_team,
			"buff_id": _buff_id,
			"pos": _drop_pos,
		}

	return {
		"hit": true,
		"opened": false,
		"hp": _hp,
		"max_hp": _max_hp,
		"loc_name": _loc_name,
		"claimer_id": "",
		"claimer_team": -1,
		"buff_id": _buff_id,
		"pos": _drop_pos,
	}


func get_network_state() -> Dictionary:
	return {
		"seq": _seq,
		"state": _state,
		"pos": [_drop_pos.x, _drop_pos.y, _drop_pos.z],
		"buff": _buff_id,
		"eta": snappedf(_eta, 0.05),
		"hp": snappedf(_hp, 0.5),
		"max_hp": _max_hp,
		"claimer": _claimer_id,
	}


func apply_network_state(drop_dict: Dictionary) -> void:
	if drop_dict.is_empty():
		return

	var net_seq: int = int(drop_dict.get("seq", 0))
	var net_state: String = str(drop_dict.get("state", "idle"))
	if not STATE_RANK.has(net_state):
		return

	# Idempotent monotonicity check: ignore stale sequence or regressive state within same seq
	if net_seq < _seq:
		return
	if net_seq == _seq:
		var cur_rank: int = int(STATE_RANK.get(_state, 0))
		var new_rank: int = int(STATE_RANK.get(net_state, 0))
		if new_rank < cur_rank:
			return

	var prev_seq: int = _seq
	var prev_state: String = _state
	_seq = net_seq
	_state = net_state
	_buff_id = str(drop_dict.get("buff", _buff_id))
	_max_hp = maxf(1.0, float(drop_dict.get("max_hp", POD_MAX_HP)))
	_hp = clampf(float(drop_dict.get("hp", _max_hp)), 0.0, _max_hp)
	_claimer_id = str(drop_dict.get("claimer", ""))

	var raw_pos: Variant = drop_dict.get("pos", null)
	if raw_pos is Vector3:
		_drop_pos = raw_pos as Vector3
	elif raw_pos is Array and (raw_pos as Array).size() >= 3:
		var parr := raw_pos as Array
		_drop_pos = Vector3(float(parr[0]), float(parr[1]), float(parr[2]))

	_resolve_location_metadata_from_pos(_drop_pos)

	var net_eta: float = maxf(0.0, float(drop_dict.get("eta", 0.0)))
	if net_seq != prev_seq or prev_state != net_state or absf(_eta - net_eta) > 0.65:
		_eta = net_eta

	if _seq <= 0 or _state == "idle":
		_hide_all_visuals()
		return

	_enabled = true
	_ensure_visuals()
	if _state == "inbound":
		if _vis_inbound_seq != _seq:
			_vis_inbound_seq = _seq
			_on_visual_enter_inbound()
	elif _state == "landed":
		if _vis_landed_seq != _seq:
			_vis_landed_seq = _seq
			_on_visual_enter_landed()
	elif _state == "opened":
		if _vis_opened_seq != _seq:
			_vis_opened_seq = _seq
			_opened_linger_timer = OPEN_LINGER_DURATION
			_on_visual_enter_opened()

	_update_visuals(0.0)


func get_active_drop_info() -> Dictionary:
	return {
		"seq": _seq,
		"state": _state,
		"pos": _drop_pos,
		"loc_id": _loc_id,
		"loc_name": _loc_name,
		"buff_id": _buff_id,
		"buff_name": get_buff_display_name(_buff_id),
		"eta": _eta,
		"hp": _hp,
		"max_hp": _max_hp,
		"claimer_id": _claimer_id,
		"claimer_team": _claimer_team,
		"active": _state == "inbound" or _state == "landed",
	}


# ---------------------------------------------------------------------------
# Internal State Transitions
# ---------------------------------------------------------------------------
func _spawn_next_drop(override_loc_idx: int = -1, override_buff: String = "") -> void:
	_seq += 1
	var loc_idx: int = override_loc_idx
	if loc_idx < 0 or loc_idx >= DROP_LOCATIONS.size():
		if DROP_LOCATIONS.size() > 1:
			loc_idx = _rng.randi_range(0, DROP_LOCATIONS.size() - 1)
			if loc_idx == _last_loc_idx:
				loc_idx = (loc_idx + _rng.randi_range(1, DROP_LOCATIONS.size() - 1)) % DROP_LOCATIONS.size()
		else:
			loc_idx = 0
	_last_loc_idx = loc_idx

	var loc_entry: Dictionary = DROP_LOCATIONS[loc_idx]
	_loc_id = str(loc_entry["id"])
	_loc_name = str(loc_entry["name"])
	_drop_pos = loc_entry["pos"] as Vector3

	if override_buff != "" and override_buff in BUFF_IDS:
		_buff_id = override_buff
	else:
		var buff_idx: int = (_buff_start_offset + _seq - 1) % BUFF_IDS.size()
		_buff_id = BUFF_IDS[buff_idx]

	_state = "inbound"
	_eta = INBOUND_DURATION
	_hp = POD_MAX_HP
	_max_hp = POD_MAX_HP
	_claimer_id = ""
	_claimer_team = -1
	_pending_open_event = false

	_ensure_visuals()
	_vis_inbound_seq = _seq
	_on_visual_enter_inbound()

	pod_inbound.emit(_loc_name, _buff_id, _drop_pos, _eta)
	var ev := _events()
	if ev != null:
		ev.emit_signal("sfx_requested", "supply_drop_inbound", _drop_pos, -1.5, 1.0)


func _transition_to_landed() -> void:
	_state = "landed"
	_eta = 0.0
	_hp = POD_MAX_HP
	_ensure_visuals()
	_vis_landed_seq = _seq
	_on_visual_enter_landed()

	pod_landed.emit(_loc_name, _buff_id, _drop_pos)
	var ev := _events()
	if ev != null:
		ev.emit_signal("impact_vfx_requested", _drop_pos, Vector3.UP, "concrete", 1.5)
		ev.emit_signal("camera_shake_requested", 0.16, 0.24, _drop_pos)
		ev.emit_signal("sfx_requested", "supply_drop_land", _drop_pos, 1.0, 1.0)


func _open_pod(claimer_id: String, claimer_team: int) -> void:
	if _state != "landed":
		return
	_state = "opened"
	_hp = 0.0
	_claimer_id = claimer_id
	_claimer_team = claimer_team
	_timer_to_next_drop = SUBSEQUENT_DROP_INTERVAL
	_opened_linger_timer = OPEN_LINGER_DURATION
	_vis_opened_seq = _seq
	_on_visual_enter_opened()

	pod_opened.emit(_claimer_id, _claimer_team, _buff_id, _drop_pos, _loc_name)
	var ev := _events()
	if ev != null:
		ev.emit_signal("impact_vfx_requested", _drop_pos + Vector3(0.0, DROP_REST_HEIGHT, 0.0), Vector3.UP, "metal", 1.3)
		ev.emit_signal("sfx_requested", "supply_drop_open", _drop_pos, 0.5, 1.0)


func _resolve_location_metadata_from_pos(pos: Vector3) -> void:
	var best_dist: float = 9.0
	var found_idx: int = -1
	for i in range(DROP_LOCATIONS.size()):
		var lp: Vector3 = DROP_LOCATIONS[i]["pos"] as Vector3
		var d: float = lp.distance_to(pos)
		if d < best_dist:
			best_dist = d
			found_idx = i
	if found_idx >= 0:
		_loc_id = str(DROP_LOCATIONS[found_idx]["id"])
		_loc_name = str(DROP_LOCATIONS[found_idx]["name"])
	elif _loc_name == "":
		_loc_id = "custom_drop"
		_loc_name = "校园空投点"


func _find_closest_pickup_actor(actors: Array) -> Dictionary:
	var best: Dictionary = {"valid": false}
	var best_d2: float = INF
	for raw_a in actors:
		var info := _extract_actor_info(raw_a)
		if not bool(info.get("valid", false)):
			continue
		var apos: Vector3 = info["pos"] as Vector3
		var dx: float = apos.x - _drop_pos.x
		var dz: float = apos.z - _drop_pos.z
		var horiz_d2: float = dx * dx + dz * dz
		if horiz_d2 <= POD_PICKUP_RADIUS * POD_PICKUP_RADIUS and absf(apos.y - _drop_pos.y) <= 2.6:
			if horiz_d2 < best_d2:
				best_d2 = horiz_d2
				best = info
	return best


func _extract_actor_info(raw_actor: Variant) -> Dictionary:
	if raw_actor is Dictionary:
		var d := raw_actor as Dictionary
		if not bool(d.get("alive", true)):
			return {"valid": false}
		var pos_v: Variant = d.get("pos", Vector3.ZERO)
		var p: Vector3 = pos_v as Vector3 if pos_v is Vector3 else Vector3.ZERO
		var tid: int = -1
		if d.has("team_id") and (d["team_id"] is int or d["team_id"] is float):
			tid = int(d["team_id"])
		elif d.has("team"):
			var tv: Variant = d["team"]
			if tv is int or tv is float:
				tid = int(tv)
			elif tv is String:
				var ts := (tv as String).to_lower()
				if ts == "blue":
					tid = 0
				elif ts == "red":
					tid = 1
		return {
			"valid": true,
			"id": str(d.get("id", d.get("actor_id", ""))),
			"team": tid,
			"pos": p,
		}

	if not is_instance_valid(raw_actor) or not (raw_actor is Node3D):
		return {"valid": false}
	var n := raw_actor as Node3D
	if not n.is_inside_tree():
		return {"valid": false}

	var is_alive_flag: bool = true
	if n.has_method("is_alive"):
		is_alive_flag = bool(n.call("is_alive"))
	else:
		var alive_prop: Variant = n.get("alive")
		if alive_prop is bool:
			is_alive_flag = bool(alive_prop)
		var hp_prop: Variant = n.get("hp")
		if hp_prop is float or hp_prop is int:
			if float(hp_prop) <= 0.0:
				is_alive_flag = false
	if not is_alive_flag:
		return {"valid": false}

	var aid: String = str(n.get("actor_id"))
	if aid == "":
		aid = n.name
	var tid: int = -1
	var raw_tid: Variant = n.get("team_id")
	if raw_tid is int:
		tid = int(raw_tid)
	else:
		var raw_tstr: Variant = n.get("team")
		if raw_tstr is String:
			var ts := (raw_tstr as String).to_lower()
			if ts == "blue":
				tid = 0
			elif ts == "red":
				tid = 1

	return {
		"valid": true,
		"id": aid,
		"team": tid,
		"pos": n.global_position,
	}


# ---------------------------------------------------------------------------
# 3D Visuals & Hitbox Rig (Obsidian-Gold Quantum Crate + Orbital Sky-Beam)
# ---------------------------------------------------------------------------
func _local_drop_pos() -> Vector3:
	return to_local(_drop_pos) if is_inside_tree() else _drop_pos


func _ensure_visuals() -> void:
	if is_instance_valid(_visual_root):
		return

	_visual_root = Node3D.new()
	_visual_root.name = "SupplyDropVisualRoot"
	add_child(_visual_root)

	# 1. Orbital Sky-Beam & Ground Target Ring
	_beam_root = Node3D.new()
	_beam_root.name = "OrbitalBeamRoot"
	_visual_root.add_child(_beam_root)

	_beam_outer_mat = StandardMaterial3D.new()
	_beam_outer_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beam_outer_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beam_outer_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_beam_outer_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_beam_outer_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_beam_outer_mat.albedo_color = Color(0.26, 0.86, 1.0, 0.24)
	_beam_outer_mat.emission_enabled = true
	_beam_outer_mat.emission = Color(0.32, 0.88, 1.0)
	_beam_outer_mat.emission_energy_multiplier = 2.6

	_beam_outer = MeshInstance3D.new()
	_beam_outer.name = "SkyBeamOuter"
	var outer_cyl := CylinderMesh.new()
	outer_cyl.top_radius = 0.24
	outer_cyl.bottom_radius = 0.62
	outer_cyl.height = SKY_BEAM_HEIGHT
	outer_cyl.radial_segments = 16
	outer_cyl.rings = 1
	outer_cyl.cap_top = false
	outer_cyl.cap_bottom = false
	_beam_outer.mesh = outer_cyl
	_beam_outer.position = Vector3(0.0, SKY_BEAM_HEIGHT * 0.5, 0.0)
	_beam_outer.material_override = _beam_outer_mat
	_beam_outer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam_root.add_child(_beam_outer)

	_beam_inner_mat = StandardMaterial3D.new()
	_beam_inner_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beam_inner_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beam_inner_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_beam_inner_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_beam_inner_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_beam_inner_mat.albedo_color = Color(1.0, 0.84, 0.36, 0.42)
	_beam_inner_mat.emission_enabled = true
	_beam_inner_mat.emission = Color(1.0, 0.82, 0.32)
	_beam_inner_mat.emission_energy_multiplier = 3.4

	_beam_inner = MeshInstance3D.new()
	_beam_inner.name = "SkyBeamInner"
	var inner_cyl := CylinderMesh.new()
	inner_cyl.top_radius = 0.07
	inner_cyl.bottom_radius = 0.16
	inner_cyl.height = SKY_BEAM_HEIGHT
	inner_cyl.radial_segments = 12
	inner_cyl.rings = 1
	inner_cyl.cap_top = false
	inner_cyl.cap_bottom = false
	_beam_inner.mesh = inner_cyl
	_beam_inner.position = Vector3(0.0, SKY_BEAM_HEIGHT * 0.5, 0.0)
	_beam_inner.material_override = _beam_inner_mat
	_beam_inner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam_root.add_child(_beam_inner)

	_ground_ring_mat = StandardMaterial3D.new()
	_ground_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ground_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ground_ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_ground_ring_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_ground_ring_mat.albedo_color = Color(0.98, 0.80, 0.30, 0.82)
	_ground_ring_mat.emission_enabled = true
	_ground_ring_mat.emission = Color(0.98, 0.78, 0.28)
	_ground_ring_mat.emission_energy_multiplier = 2.8

	_ground_ring = MeshInstance3D.new()
	_ground_ring.name = "DropTargetRing"
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = POD_PICKUP_RADIUS - 0.16
	ring_mesh.outer_radius = POD_PICKUP_RADIUS
	ring_mesh.rings = 28
	ring_mesh.ring_segments = 8
	_ground_ring.mesh = ring_mesh
	_ground_ring.position = Vector3(0.0, 0.08, 0.0)
	_ground_ring.scale = Vector3(1.0, 0.28, 1.0)
	_ground_ring.material_override = _ground_ring_mat
	_ground_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam_root.add_child(_ground_ring)

	_beam_light = OmniLight3D.new()
	_beam_light.name = "BeamGlowLight"
	_beam_light.light_color = Color(0.98, 0.82, 0.38)
	_beam_light.light_energy = 2.4
	_beam_light.omni_range = 8.5
	_beam_light.shadow_enabled = false
	_beam_light.position = Vector3(0.0, 1.8, 0.0)
	_beam_root.add_child(_beam_light)

	# 2. Obsidian-Gold 1.2m Quantum Supply Crate & Hitbox
	_pod_pivot = Node3D.new()
	_pod_pivot.name = "SupplyPodPivot"
	_visual_root.add_child(_pod_pivot)

	_pod_body = PodHitBody.new()
	_pod_body.name = "SupplyDropPodBody"
	_pod_body._manager_iid = get_instance_id()
	_pod_body.collision_layer = 0
	_pod_body.collision_mask = 0
	_pod_body.set_meta("supply_drop_pod", true)
	_pod_body.set_meta("destructible", true)
	_pod_body.set_meta("material_key", "metal")
	_pod_pivot.add_child(_pod_body)

	var col_shape := CollisionShape3D.new()
	col_shape.name = "PodCollisionBox"
	var box_sh := BoxShape3D.new()
	box_sh.size = Vector3(POD_CRATE_SIZE, POD_CRATE_SIZE, POD_CRATE_SIZE)
	col_shape.shape = box_sh
	_pod_body.add_child(col_shape)

	var obsidian_mat := StandardMaterial3D.new()
	obsidian_mat.albedo_color = Color(0.09, 0.10, 0.13, 1.0)
	obsidian_mat.metallic = 0.72
	obsidian_mat.roughness = 0.28

	var gold_mat := StandardMaterial3D.new()
	gold_mat.albedo_color = Color(0.88, 0.70, 0.28, 1.0)
	gold_mat.metallic = 0.86
	gold_mat.roughness = 0.24

	_pod_core_mat = StandardMaterial3D.new()
	_pod_core_mat.albedo_color = Color(0.32, 0.90, 1.0, 1.0)
	_pod_core_mat.emission_enabled = true
	_pod_core_mat.emission = Color(0.28, 0.88, 1.0)
	_pod_core_mat.emission_energy_multiplier = 3.2

	var hull := MeshInstance3D.new()
	hull.name = "ObsidianHull"
	var hull_m := BoxMesh.new()
	hull_m.size = Vector3(1.12, 1.12, 1.12)
	hull.mesh = hull_m
	hull.material_override = obsidian_mat
	_pod_pivot.add_child(hull)

	# Gold top & bottom collar frames
	for sy: float in [-0.54, 0.54]:
		var collar := MeshInstance3D.new()
		var cm := BoxMesh.new()
		cm.size = Vector3(1.22, 0.10, 1.22)
		collar.mesh = cm
		collar.position = Vector3(0.0, sy, 0.0)
		collar.material_override = gold_mat
		_pod_pivot.add_child(collar)

	# Gold corner ribs
	for sx: float in [-0.55, 0.55]:
		for sz: float in [-0.55, 0.55]:
			var rib := MeshInstance3D.new()
			var rm := BoxMesh.new()
			rm.size = Vector3(0.11, 1.16, 0.11)
			rib.mesh = rm
			rib.position = Vector3(sx, 0.0, sz)
			rib.material_override = gold_mat
			_pod_pivot.add_child(rib)

	# Glowing quantum core strips on all 4 vertical sides + top lid cap
	_pod_core_strips.clear()
	var side_dirs: Array[Vector3] = [
		Vector3(0.0, 0.0, 0.57),
		Vector3(0.0, 0.0, -0.57),
		Vector3(0.57, 0.0, 0.0),
		Vector3(-0.57, 0.0, 0.0),
	]
	for idx in range(side_dirs.size()):
		var strip := MeshInstance3D.new()
		var sm := BoxMesh.new()
		if idx < 2:
			sm.size = Vector3(0.62, 0.18, 0.04)
		else:
			sm.size = Vector3(0.04, 0.18, 0.62)
		strip.mesh = sm
		strip.position = side_dirs[idx]
		strip.material_override = _pod_core_mat
		strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_pod_pivot.add_child(strip)
		_pod_core_strips.append(strip)

	var lid_core := MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(0.46, 0.06, 0.46)
	lid_core.mesh = lm
	lid_core.position = Vector3(0.0, 0.59, 0.0)
	lid_core.material_override = _pod_core_mat
	lid_core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_pod_pivot.add_child(lid_core)
	_pod_core_strips.append(lid_core)

	# Descent Thruster Plume (visible during "inbound" descent only)
	var thruster_mat := StandardMaterial3D.new()
	thruster_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	thruster_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	thruster_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	thruster_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	thruster_mat.albedo_color = Color(0.32, 0.92, 1.0, 0.78)
	thruster_mat.emission_enabled = true
	thruster_mat.emission = Color(0.38, 0.94, 1.0)
	thruster_mat.emission_energy_multiplier = 4.6

	_thruster_mesh = MeshInstance3D.new()
	_thruster_mesh.name = "DescentThrusterPlume"
	var tm := CylinderMesh.new()
	tm.top_radius = 0.34
	tm.bottom_radius = 0.06
	tm.height = 1.65
	tm.radial_segments = 12
	_thruster_mesh.mesh = tm
	_thruster_mesh.position = Vector3(0.0, -1.35, 0.0)
	_thruster_mesh.material_override = thruster_mat
	_thruster_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_pod_pivot.add_child(_thruster_mesh)

	_thruster_light = OmniLight3D.new()
	_thruster_light.name = "ThrusterLight"
	_thruster_light.light_color = Color(0.35, 0.90, 1.0)
	_thruster_light.light_energy = 3.2
	_thruster_light.omni_range = 7.5
	_thruster_light.shadow_enabled = false
	_thruster_light.position = Vector3(0.0, -0.9, 0.0)
	_pod_pivot.add_child(_thruster_light)

	# 3. Opened Shockwave Ring Flash
	_open_flash_mat = StandardMaterial3D.new()
	_open_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_open_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_open_flash_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_open_flash_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_open_flash_mat.albedo_color = Color(1.0, 0.85, 0.36, 0.85)
	_open_flash_mat.emission_enabled = true
	_open_flash_mat.emission = Color(0.95, 0.82, 0.36)
	_open_flash_mat.emission_energy_multiplier = 4.2

	_open_flash_mesh = MeshInstance3D.new()
	_open_flash_mesh.name = "OpenBurstRing"
	var burst_torus := TorusMesh.new()
	burst_torus.inner_radius = 0.72
	burst_torus.outer_radius = 0.95
	burst_torus.rings = 24
	burst_torus.ring_segments = 8
	_open_flash_mesh.mesh = burst_torus
	_open_flash_mesh.material_override = _open_flash_mat
	_open_flash_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_open_flash_mesh.visible = false
	_visual_root.add_child(_open_flash_mesh)

	_hide_all_visuals()


func _hide_all_visuals() -> void:
	if is_instance_valid(_pod_body):
		_pod_body.collision_layer = 0
	if is_instance_valid(_beam_root):
		_beam_root.visible = false
	if is_instance_valid(_pod_pivot):
		_pod_pivot.visible = false
	if is_instance_valid(_thruster_mesh):
		_thruster_mesh.visible = false
	if is_instance_valid(_thruster_light):
		_thruster_light.visible = false
	if is_instance_valid(_open_flash_mesh):
		_open_flash_mesh.visible = false


func _on_visual_enter_inbound() -> void:
	_ensure_visuals()
	var lp := _local_drop_pos()
	var accent := get_buff_accent_color(_buff_id)
	if is_instance_valid(_pod_core_mat):
		_pod_core_mat.albedo_color = accent
		_pod_core_mat.emission = accent
		_pod_core_mat.emission_energy_multiplier = 3.2
	if is_instance_valid(_beam_root):
		_beam_root.position = lp
		_beam_root.visible = true
	if is_instance_valid(_beam_outer):
		_beam_outer.visible = true
		_beam_outer.scale = Vector3(1.0, 1.0, 1.0)
	if is_instance_valid(_beam_inner):
		_beam_inner.visible = true
	if is_instance_valid(_ground_ring):
		_ground_ring.visible = true
	if is_instance_valid(_beam_light):
		_beam_light.light_color = accent
		_beam_light.light_energy = 2.4
		_beam_light.visible = true
	if is_instance_valid(_pod_pivot):
		_pod_pivot.position = lp + Vector3(0.0, DROP_START_HEIGHT, 0.0)
		_pod_pivot.visible = true
	if is_instance_valid(_pod_body):
		_pod_body.collision_layer = 0
	if is_instance_valid(_thruster_mesh):
		_thruster_mesh.visible = true
	if is_instance_valid(_thruster_light):
		_thruster_light.visible = true
	if is_instance_valid(_open_flash_mesh):
		_open_flash_mesh.visible = false


func _on_visual_enter_landed() -> void:
	_ensure_visuals()
	var lp := _local_drop_pos()
	var accent := get_buff_accent_color(_buff_id)
	if is_instance_valid(_pod_core_mat):
		_pod_core_mat.albedo_color = accent
		_pod_core_mat.emission = accent
		_pod_core_mat.emission_energy_multiplier = 3.4
	if is_instance_valid(_beam_root):
		_beam_root.position = lp
		_beam_root.visible = true
	if is_instance_valid(_beam_outer):
		_beam_outer.visible = true
		_beam_outer.scale = Vector3(0.45, 0.45, 0.45)
	if is_instance_valid(_beam_inner):
		_beam_inner.visible = false
	if is_instance_valid(_ground_ring):
		_ground_ring.visible = true
	if is_instance_valid(_beam_light):
		_beam_light.light_color = accent
		_beam_light.light_energy = 2.8
		_beam_light.visible = true
	if is_instance_valid(_pod_pivot):
		_pod_pivot.position = lp + Vector3(0.0, DROP_REST_HEIGHT, 0.0)
		_pod_pivot.rotation = Vector3.ZERO
		_pod_pivot.visible = true
	if is_instance_valid(_pod_body):
		_pod_body.collision_layer = _GameConfig.LAYER_DESTRUCTIBLE
	if is_instance_valid(_thruster_mesh):
		_thruster_mesh.visible = false
	if is_instance_valid(_thruster_light):
		_thruster_light.visible = false
	if is_instance_valid(_open_flash_mesh):
		_open_flash_mesh.visible = false


func _on_visual_enter_opened() -> void:
	_ensure_visuals()
	var lp := _local_drop_pos()
	_open_flash_timer = 0.65
	if is_instance_valid(_pod_body):
		_pod_body.collision_layer = 0
	if is_instance_valid(_pod_pivot):
		_pod_pivot.visible = false
	if is_instance_valid(_beam_root):
		_beam_root.visible = false
	if is_instance_valid(_thruster_mesh):
		_thruster_mesh.visible = false
	if is_instance_valid(_thruster_light):
		_thruster_light.visible = false
	if is_instance_valid(_open_flash_mesh):
		_open_flash_mesh.position = lp + Vector3(0.0, 0.55, 0.0)
		_open_flash_mesh.scale = Vector3.ONE
		_open_flash_mesh.visible = true
	if is_instance_valid(_open_flash_mat):
		var accent := get_buff_accent_color(_buff_id)
		_open_flash_mat.albedo_color = Color(accent.r, accent.g, accent.b, 0.88)
		_open_flash_mat.emission = accent


func _update_visuals(dt: float) -> void:
	if not is_instance_valid(_visual_root):
		return
	_anim_time += dt
	if _damage_flash_timer > 0.0:
		_damage_flash_timer = maxf(0.0, _damage_flash_timer - dt)

	var lp := _local_drop_pos()
	if _state == "inbound":
		var frac: float = 1.0 - clampf(_eta / INBOUND_DURATION, 0.0, 1.0)
		var ease_frac: float = 1.0 - pow(1.0 - frac, 2.2)
		var cur_y: float = lerpf(DROP_START_HEIGHT, DROP_REST_HEIGHT, ease_frac)
		if is_instance_valid(_pod_pivot):
			_pod_pivot.position = lp + Vector3(0.0, cur_y, 0.0)
			_pod_pivot.rotation.y = _anim_time * 0.9
		if is_instance_valid(_thruster_mesh):
			var flicker: float = 0.88 + 0.16 * sin(_anim_time * 28.0)
			_thruster_mesh.scale = Vector3(flicker, flicker * (1.05 - frac * 0.35), flicker)
		if is_instance_valid(_ground_ring):
			var pulse: float = 0.92 + 0.10 * sin(_anim_time * 6.5)
			_ground_ring.scale = Vector3(pulse, 0.28, pulse)
		if is_instance_valid(_beam_outer_mat):
			_beam_outer_mat.albedo_color.a = 0.20 + 0.08 * sin(_anim_time * 5.0)
	elif _state == "landed":
		if is_instance_valid(_pod_pivot):
			_pod_pivot.position = lp + Vector3(0.0, DROP_REST_HEIGHT + sin(_anim_time * 2.2) * 0.03, 0.0)
		if is_instance_valid(_ground_ring):
			var pulse_l: float = 0.96 + 0.06 * sin(_anim_time * 4.2)
			_ground_ring.scale = Vector3(pulse_l, 0.28, pulse_l)
		if is_instance_valid(_pod_core_mat):
			if _damage_flash_timer > 0.0:
				_pod_core_mat.emission = Color(1.0, 0.35, 0.22)
				_pod_core_mat.emission_energy_multiplier = 6.0
			else:
				var accent := get_buff_accent_color(_buff_id)
				_pod_core_mat.emission = accent
				_pod_core_mat.emission_energy_multiplier = 2.8 + 0.8 * sin(_anim_time * 4.0)
	elif _state == "opened":
		if _open_flash_timer > 0.0:
			_open_flash_timer = maxf(0.0, _open_flash_timer - dt)
			var u: float = 1.0 - (_open_flash_timer / 0.65)
			if is_instance_valid(_open_flash_mesh):
				var sc: float = lerpf(1.0, 3.8, u)
				_open_flash_mesh.scale = Vector3(sc, 0.5, sc)
				_open_flash_mesh.visible = _open_flash_timer > 0.0
			if is_instance_valid(_open_flash_mat):
				_open_flash_mat.albedo_color.a = clampf((1.0 - u) * 0.88, 0.0, 0.88)
		elif is_instance_valid(_open_flash_mesh):
			_open_flash_mesh.visible = false

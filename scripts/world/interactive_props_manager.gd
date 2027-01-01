class_name InteractivePropsManager
extends Node3D
## Interactive Destructible Campus Props & Tactical Mobility Pads for Campus Fight:
##   - 14 Pressurized Energy Canisters (35 HP, 0.35s spark+hiss fuse -> 3.2m blast,
##     115 structural dmg, 85 actor dmg, 0.15s staggered chain-ignition, MP explosion sync).
##   - 4 Tactical Rooftop Updraft Vents (5.2m translucent rising cyan air-ring shader,
##     0.45s per-actor debounce, launches PlayerController & BotAgent via apply_updraft_launch(13.5)).

const GameConfigScript = preload("res://scripts/core/game_config.gd")

const CANISTER_MAX_HP: float = 35.0
const CANISTER_FUSE_SEC: float = 0.35
const CANISTER_CHAIN_FUSE_SEC: float = 0.15
const CANISTER_BLAST_RADIUS: float = 3.2
const CANISTER_STRUCTURAL_DMG: float = 115.0
const CANISTER_ACTOR_DMG: float = 85.0
const CANISTER_CHAIN_MAX_DEPTH: int = 16

const UPDRAFT_LAUNCH_VEL: float = 13.5
const UPDRAFT_DEBOUNCE_SEC: float = 0.45
const UPDRAFT_TRIGGER_RADIUS: float = 1.45
const UPDRAFT_AIR_HEIGHT: float = 5.2

const CANISTER_SPECS: Array[Dictionary] = [
	{"id": "can_yj_w_court", "name": "一教西侧内庭", "pos": Vector3(-28.0, 0.05, -48.5)},
	{"id": "can_yj_e_court", "name": "一教东侧内庭", "pos": Vector3(28.0, 0.05, -48.5)},
	{"id": "can_yj_roof_w", "name": "一教西翼屋顶", "pos": Vector3(-34.0, 16.45, -67.5)},
	{"id": "can_yj_roof_e", "name": "一教东翼屋顶", "pos": Vector3(34.0, 16.45, -67.5)},
	{"id": "can_plaza_nw_walk", "name": "郭沫若广场西步道", "pos": Vector3(-27.8, 0.05, 14.5)},
	{"id": "can_plaza_ne_walk", "name": "郭沫若广场东步道", "pos": Vector3(34.0, 0.05, 14.5)},
	{"id": "can_cafe_patio", "name": "1958 咖啡馆东侧木露台", "pos": Vector3(-37.0, 0.24, 11.4)},
	{"id": "can_plaza_sw_spur", "name": "郭沫若广场西南十字步道", "pos": Vector3(-27.8, 0.05, 65.0)},
	{"id": "can_plaza_se_spur", "name": "郭沫若广场东南十字步道", "pos": Vector3(34.0, 0.05, 65.0)},
	{"id": "can_h2o_north", "name": "水上报告厅北桥头", "pos": Vector3(70.5, 0.05, 10.5)},
	{"id": "can_h2o_south", "name": "水上报告厅南桥头", "pos": Vector3(70.5, 0.05, 34.5)},
	{"id": "can_sgy_apron", "name": "少年班学院西侧广场", "pos": Vector3(77.5, 0.05, 84.0)},
	{"id": "can_sgy_north_roof", "name": "少年班学院北翼屋顶", "pos": Vector3(96.5, 19.70, 56.5)},
	{"id": "can_lib_east", "name": "老图书馆东侧前庭", "pos": Vector3(24.0, 0.05, 114.5)},
]

const VENT_SPECS: Array[Dictionary] = [
	{"id": "yj_west_vent", "name": "一教西侧升力井", "pos": Vector3(-44.0, 0.05, -53.0)},
	{"id": "yj_east_vent", "name": "一教东侧升力井", "pos": Vector3(45.0, 0.05, -53.0)},
	{"id": "lib_north_vent", "name": "老图书馆北侧升力井", "pos": Vector3(-23.0, 0.05, 113.5)},
	{"id": "sgy_west_vent", "name": "少年班学院西侧升力井", "pos": Vector3(84.2, 0.05, 57.5)},
]


class CanisterBody extends StaticBody3D:
	var canister_id: String = ""
	var manager_iid: int = 0

	func apply_damage(
		dmg: float,
		arg2: Variant = "",
		arg3: Variant = "",
		arg4: String = "",
		arg5: String = ""
	) -> bool:
		var att_id: String = ""
		var att_name: String = ""
		if arg2 is String:
			att_id = arg2
			att_name = str(arg3) if arg3 is String else ""
		else:
			att_id = arg4
			att_name = arg5
		if manager_iid <= 0:
			return false
		var mgr: Variant = instance_from_id(manager_iid)
		if is_instance_valid(mgr) and mgr.has_method("damage_canister"):
			return bool(mgr.call("damage_canister", canister_id, dmg, att_id, att_name))
		return false

	func take_damage(
		dmg: float,
		arg2: Variant = "",
		arg3: Variant = "",
		arg4: String = "",
		arg5: String = ""
	) -> bool:
		return apply_damage(dmg, arg2, arg3, arg4, arg5)

	func damage_collider(
		_collider: Variant,
		_shape_idx: int,
		dmg: float,
		_hit_pos: Vector3 = Vector3.ZERO,
		_hit_dir: Vector3 = Vector3.ZERO,
		attacker_id: String = "",
		attacker_name: String = "",
		_source: String = "weapon"
	) -> Dictionary:
		var ok: bool = apply_damage(dmg, attacker_id, attacker_name)
		var destroyed_flag: int = 0
		if manager_iid > 0:
			var mgr: Variant = instance_from_id(manager_iid)
			if is_instance_valid(mgr) and mgr.has_method("get_canister_state"):
				var st: String = str(mgr.call("get_canister_state", canister_id))
				if st != "intact":
					destroyed_flag = 1
		return {
			"hit": ok,
			"destroyed": destroyed_flag,
			"surface": "metal",
		}


var _campus_world: Node3D = null
var _destruction_system: Node = null
var _props_root: Node3D = null

var _canisters: Array[Dictionary] = []
var _canister_by_id: Dictionary = {}
var _vents: Array[Dictionary] = []
var _actor_debounce: Dictionary = {} # String(actor_key) -> float(remaining_sec)

var _mat_can_cap: StandardMaterial3D = null
var _mat_can_band: StandardMaterial3D = null
var _mat_vent_grate: StandardMaterial3D = null
var _mat_vent_ring: StandardMaterial3D = null
var _vent_shader: Shader = null

var _can_cyl_mesh: CylinderMesh = null
var _can_cap_mesh: CylinderMesh = null
var _can_band_mesh: CylinderMesh = null
var _can_valve_mesh: CylinderMesh = null
var _can_shape: CylinderShape3D = null

var _anim_time: float = 0.0
var _last_fuse_step_frame: int = -1
var _built: bool = false


func _ready() -> void:
	name = "InteractivePropsManager"
	if not _built:
		_build_all_props()


func _exit_tree() -> void:
	cleanup()


func _events() -> Node:
	if not is_inside_tree():
		return null
	return get_node_or_null("/root/GameEvents")


func _net() -> Node:
	if not is_inside_tree():
		return null
	return get_node_or_null("/root/NetworkManager")


func _is_mp_client() -> bool:
	var nm := _net()
	return is_instance_valid(nm) and bool(nm.call("is_client"))


func setup(p_campus_world: Node3D, p_destruction_system: Node) -> void:
	_campus_world = p_campus_world if is_instance_valid(p_campus_world) else null
	_destruction_system = p_destruction_system if is_instance_valid(p_destruction_system) else null
	if not _built or not is_instance_valid(_props_root):
		_build_all_props()
	else:
		reset_all()


func reset_all() -> void:
	_actor_debounce.clear()
	_last_fuse_step_frame = -1
	if not _built or not is_instance_valid(_props_root):
		_build_all_props()
		return

	for c in _canisters:
		c["hp"] = CANISTER_MAX_HP
		c["state"] = "intact"
		c["fuse_timer"] = 0.0
		c["spark_accum"] = 0.0
		c["attacker_id"] = ""
		c["attacker_name"] = ""
		c["chain_depth"] = 0
		c["suppress_net"] = false

		var vis := c.get("visual", null) as Node3D
		if is_instance_valid(vis):
			vis.visible = true
			vis.scale = Vector3.ONE

		var body := c.get("body", null) as StaticBody3D
		if is_instance_valid(body):
			body.collision_layer = GameConfigScript.LAYER_DESTRUCTIBLE

		var glow_mat := c.get("glow_mat", null) as StandardMaterial3D
		if is_instance_valid(glow_mat):
			glow_mat.albedo_color = Color(0.86, 0.24, 0.14, 1.0)
			glow_mat.emission = Color(1.0, 0.34, 0.08)
			glow_mat.emission_energy_multiplier = 2.2

	for v in _vents:
		v["boost_flash"] = 0.0


func cleanup() -> void:
	_built = false
	_campus_world = null
	_destruction_system = null
	_canisters.clear()
	_canister_by_id.clear()
	_vents.clear()
	_actor_debounce.clear()

	if is_instance_valid(_props_root):
		var pr: Node3D = _props_root
		_props_root = null
		if pr.get_parent() == self:
			remove_child(pr)
		if not pr.is_queued_for_deletion():
			pr.free()
	else:
		_props_root = null

	_mat_can_cap = null
	_mat_can_band = null
	_mat_vent_grate = null
	_mat_vent_ring = null
	_vent_shader = null
	_can_cyl_mesh = null
	_can_cap_mesh = null
	_can_band_mesh = null
	_can_valve_mesh = null
	_can_shape = null


func _process(delta: float) -> void:
	if not _built:
		return
	_anim_time += delta
	var cur_frame: int = Engine.get_process_frames()
	if _last_fuse_step_frame != cur_frame:
		_step_canister_fuses(delta)
	_update_visual_pulses(delta)


func tick(dt: float, actors: Array) -> void:
	if not _built or not is_instance_valid(_props_root):
		_build_all_props()

	var step_dt: float = maxf(0.0, dt)
	_last_fuse_step_frame = Engine.get_process_frames()

	# 1. Advance canister fuse countdowns & staggered chain-reactions
	_step_canister_fuses(step_dt)

	# 2. Decay per-actor updraft debounce timers
	if not _actor_debounce.is_empty():
		var expired: Array[String] = []
		for akey in _actor_debounce.keys():
			var rem: float = float(_actor_debounce[akey]) - step_dt
			if rem <= 0.0:
				expired.append(str(akey))
			else:
				_actor_debounce[akey] = rem
		for ek in expired:
			_actor_debounce.erase(ek)

	# 3. Check Tactical Rooftop Updraft Vents against alive Player & Bot actors
	if actors.is_empty():
		return

	var ge := _events()
	for raw_actor in actors:
		if not is_instance_valid(raw_actor) or not (raw_actor is Node3D):
			continue
		var actor := raw_actor as Node3D
		if actor.has_method("is_alive") and not bool(actor.call("is_alive")):
			continue
		if not actor.has_method("apply_updraft_launch"):
			continue

		var aid_raw: Variant = actor.get("actor_id")
		var actor_key: String = str(aid_raw) if aid_raw != null and str(aid_raw) != "" else str(actor.get_instance_id())
		if _actor_debounce.has(actor_key):
			continue

		var apos: Vector3 = actor.global_position
		for v in _vents:
			var vpos: Vector3 = v["pos"] as Vector3
			var horiz_dist: float = Vector2(apos.x - vpos.x, apos.z - vpos.z).length()
			if horiz_dist <= UPDRAFT_TRIGGER_RADIUS and apos.y >= vpos.y - 0.45 and apos.y <= vpos.y + 2.4:
				actor.call("apply_updraft_launch", UPDRAFT_LAUNCH_VEL)
				_actor_debounce[actor_key] = UPDRAFT_DEBOUNCE_SEC
				v["boost_flash"] = 1.0
				if ge != null:
					if ge.has_signal("sfx_requested"):
						ge.emit_signal("sfx_requested", "updraft_whoosh", vpos, 0.0, randf_range(0.95, 1.06))
					if ge.has_signal("impact_vfx_requested"):
						ge.emit_signal("impact_vfx_requested", vpos + Vector3(0.0, 0.35, 0.0), Vector3.UP, "water", 1.25)
				break


func damage_canister(
	canister_id: String,
	dmg: float,
	attacker_id: String = "",
	attacker_name: String = ""
) -> bool:
	if dmg <= 0.0 or not _canister_by_id.has(canister_id):
		return false
	var entry: Dictionary = _canister_by_id[canister_id]
	if str(entry["state"]) != "intact":
		return false

	var new_hp: float = float(entry["hp"]) - dmg
	entry["hp"] = new_hp

	var cpos: Vector3 = entry["pos"] as Vector3
	var ge := _events()
	if ge != null and ge.has_signal("impact_vfx_requested"):
		ge.emit_signal("impact_vfx_requested", cpos + Vector3(0.0, 0.55, 0.0), Vector3.UP, "metal", 0.9)

	if new_hp <= 0.0:
		_ignite_canister(entry, CANISTER_FUSE_SEC, attacker_id, attacker_name, 0, false)
	else:
		var glow_mat := entry.get("glow_mat", null) as StandardMaterial3D
		if is_instance_valid(glow_mat):
			var dmg_ratio: float = clampf(1.0 - new_hp / CANISTER_MAX_HP, 0.0, 1.0)
			glow_mat.emission_energy_multiplier = lerpf(2.2, 4.4, dmg_ratio)
	return true


func get_canister_state(canister_id: String) -> String:
	if not _canister_by_id.has(canister_id):
		return "unknown"
	return str((_canister_by_id[canister_id] as Dictionary).get("state", "unknown"))


func get_updraft_positions() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for v in _vents:
		out.append(v["pos"] as Vector3)
	return out


func get_canister_states() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for c in _canisters:
		var st: String = str(c["state"])
		out.append({
			"id": str(c["id"]),
			"name": str(c["name"]),
			"pos": c["pos"],
			"hp": float(c["hp"]),
			"max_hp": CANISTER_MAX_HP,
			"state": st,
			"alive": (st == "intact"),
		})
	return out


func on_explosion_at(
	center: Vector3,
	radius: float,
	attacker_id: String = "",
	attacker_name: String = ""
) -> void:
	var reach: float = maxf(0.1, radius) + 0.35
	var is_client: bool = _is_mp_client()

	for c in _canisters:
		var st: String = str(c["state"])
		if st == "exploded":
			continue
		var cpos: Vector3 = c["pos"] as Vector3
		var dist: float = cpos.distance_to(center)
		if dist <= 0.65:
			# Explosion centered right on this canister (e.g., network sync arrival): mark exploded without re-detonating!
			_mark_canister_exploded_visually(c)
			continue
		if dist <= reach and st == "intact":
			# In MP, Host (or offline) authoritatively drives chain-ignitions so Clients never duplicate broadcasts!
			if is_client:
				continue
			_ignite_canister(c, CANISTER_CHAIN_FUSE_SEC, attacker_id, attacker_name, 1, false)


# ---------------------------------------------------------------------------
# Internal Canister Fuse & Detonation Logic (Recursion-Safe)
# ---------------------------------------------------------------------------
func _ignite_canister(
	entry: Dictionary,
	fuse_sec: float,
	attacker_id: String,
	attacker_name: String,
	chain_depth: int,
	suppress_net: bool
) -> void:
	if str(entry["state"]) != "intact":
		return
	if chain_depth > CANISTER_CHAIN_MAX_DEPTH:
		return

	entry["hp"] = 0.0
	entry["state"] = "fusing"
	entry["fuse_timer"] = maxf(0.01, fuse_sec)
	entry["spark_accum"] = 0.0
	entry["attacker_id"] = attacker_id
	entry["attacker_name"] = attacker_name
	entry["chain_depth"] = chain_depth
	entry["suppress_net"] = suppress_net

	var cpos: Vector3 = entry["pos"] as Vector3
	var ge := _events()
	if ge != null:
		if ge.has_signal("sfx_requested"):
			ge.emit_signal("sfx_requested", "canister_hiss", cpos + Vector3(0.0, 0.55, 0.0), 0.0, 1.08)
		if ge.has_signal("impact_vfx_requested"):
			ge.emit_signal("impact_vfx_requested", cpos + Vector3(0.0, 0.75, 0.0), Vector3.UP, "metal", 1.2)


func _step_canister_fuses(dt: float) -> void:
	if dt <= 0.0:
		return
	var ge := _events()
	var to_detonate: Array[Dictionary] = []
	for c in _canisters:
		if str(c["state"]) != "fusing":
			continue
		var rem: float = float(c["fuse_timer"]) - dt
		c["fuse_timer"] = rem
		var spark_acc: float = float(c["spark_accum"]) + dt
		if spark_acc >= 0.11:
			c["spark_accum"] = 0.0
			if ge != null and ge.has_signal("impact_vfx_requested"):
				var cpos: Vector3 = c["pos"] as Vector3
				ge.emit_signal("impact_vfx_requested", cpos + Vector3(0.0, 0.85, 0.0), Vector3.UP, "metal", 0.9)
		else:
			c["spark_accum"] = spark_acc
		if rem <= 0.0:
			to_detonate.append(c)

	for c in to_detonate:
		_detonate_canister(c)


func _mark_canister_exploded_visually(entry: Dictionary) -> void:
	entry["hp"] = 0.0
	entry["state"] = "exploded"
	entry["fuse_timer"] = 0.0
	var body := entry.get("body", null) as StaticBody3D
	if is_instance_valid(body):
		body.collision_layer = 0
	var vis := entry.get("visual", null) as Node3D
	if is_instance_valid(vis):
		vis.visible = false


func _detonate_canister(entry: Dictionary) -> void:
	if str(entry["state"]) == "exploded":
		return
	_mark_canister_exploded_visually(entry)

	var det_pos: Vector3 = (entry["pos"] as Vector3) + Vector3(0.0, 0.55, 0.0)
	var att_id: String = str(entry.get("attacker_id", ""))
	var att_name: String = str(entry.get("attacker_name", ""))
	var chain_depth: int = int(entry.get("chain_depth", 0))
	var suppress_net: bool = bool(entry.get("suppress_net", false))

	# 1. Staggered chain-ignition for neighboring intact canisters within 3.2m (recursion-safe; Host/Offline authoritative!)
	if not _is_mp_client() and chain_depth < CANISTER_CHAIN_MAX_DEPTH:
		for other in _canisters:
			if str(other["state"]) != "intact":
				continue
			var opos: Vector3 = other["pos"] as Vector3
			if opos.distance_to(entry["pos"] as Vector3) <= CANISTER_BLAST_RADIUS:
				_ignite_canister(other, CANISTER_CHAIN_FUSE_SEC, att_id, att_name, chain_depth + 1, suppress_net)

	# 2. Trigger explosion (Multiplayer-synced via NetworkManager.broadcast_explosion OR direct Offline)
	var ge := _events()
	var nm := _net()
	var is_mp: bool = is_instance_valid(nm) and bool(nm.call("is_multiplayer"))

	if is_mp and not suppress_net:
		var eff_seed: int = int((Time.get_ticks_usec() ^ randi()) & 0x7FFFFFFF)
		if eff_seed == 0:
			eff_seed = 1958
		nm.call("broadcast_explosion", det_pos, CANISTER_BLAST_RADIUS, CANISTER_STRUCTURAL_DMG, att_id, att_name, eff_seed)

		if is_instance_valid(_destruction_system) and _destruction_system.has_method("apply_network_explosion"):
			_destruction_system.call("apply_network_explosion", det_pos, CANISTER_BLAST_RADIUS, CANISTER_STRUCTURAL_DMG, att_id, att_name, eff_seed, false)
		elif is_instance_valid(_campus_world) and _campus_world.has_method("apply_network_explosion"):
			_campus_world.call("apply_network_explosion", det_pos, CANISTER_BLAST_RADIUS, CANISTER_STRUCTURAL_DMG, att_id, att_name, eff_seed, false)

		if ge != null:
			if ge.has_signal("explosion_requested"):
				ge.emit_signal("explosion_requested", det_pos, CANISTER_BLAST_RADIUS, CANISTER_STRUCTURAL_DMG, 18.0, null, "energy_canister")
			if ge.has_signal("camera_shake_requested"):
				ge.emit_signal("camera_shake_requested", 0.65, 0.36, det_pos)
			if ge.has_signal("sfx_requested"):
				ge.emit_signal("sfx_requested", "explosion", det_pos, 2.5, randf_range(0.94, 1.06))
	else:
		if ge != null:
			if ge.has_signal("explosion_requested"):
				ge.emit_signal("explosion_requested", det_pos, CANISTER_BLAST_RADIUS, CANISTER_STRUCTURAL_DMG, 18.0, null, "energy_canister")
			if ge.has_signal("camera_shake_requested"):
				ge.emit_signal("camera_shake_requested", 0.65, 0.36, det_pos)
			if ge.has_signal("sfx_requested"):
				ge.emit_signal("sfx_requested", "explosion", det_pos, 2.5, randf_range(0.94, 1.06))
		elif is_instance_valid(_destruction_system) and _destruction_system.has_method("apply_explosion"):
			_destruction_system.call("apply_explosion", det_pos, CANISTER_BLAST_RADIUS, CANISTER_STRUCTURAL_DMG, att_id, att_name)

	# 3. Actor blast damage (85 HP max over 3.2m radius)
	_apply_canister_actor_damage(det_pos, att_id, att_name)


func _apply_canister_actor_damage(det_pos: Vector3, attacker_id: String, attacker_name: String) -> void:
	if not is_inside_tree() or get_tree() == null:
		return
	var ge := _events()
	var nm := _net()
	var is_mp: bool = is_instance_valid(nm) and bool(nm.call("is_multiplayer"))
	var local_id: String = str(nm.call("get_local_actor_id")) if (is_mp and nm.has_method("get_local_actor_id")) else "player"
	var is_host: bool = is_mp and bool(nm.call("is_host"))

	var world3d := get_world_3d()
	var space_state: PhysicsDirectSpaceState3D = world3d.direct_space_state if world3d != null else null
	var combatants := get_tree().get_nodes_in_group("combatants")
	for node in combatants:
		if not is_instance_valid(node) or not (node is Node3D):
			continue
		var actor := node as Node3D
		if actor.has_method("is_alive") and not bool(actor.call("is_alive")):
			continue
		if not actor.has_method("take_damage"):
			continue

		var target_center: Vector3 = actor.global_position + Vector3(0.0, 0.92, 0.0)
		var to_target: Vector3 = target_center - det_pos
		var dist: float = to_target.length()
		if dist > CANISTER_BLAST_RADIUS:
			continue

		var falloff: float = clampf(1.0 - (dist / CANISTER_BLAST_RADIUS) * 0.75, 0.25, 1.0)
		if dist > 1.0 and space_state != null:
			var cover_q := PhysicsRayQueryParameters3D.create(det_pos + Vector3(0.0, 0.15, 0.0), target_center, GameConfigScript.LAYER_WORLD)
			var cover_hit := space_state.intersect_ray(cover_q)
			if not cover_hit.is_empty():
				falloff *= 0.55

		var final_dmg: float = CANISTER_ACTOR_DMG * falloff
		var knock_dir: Vector3 = to_target.normalized() if dist > 0.05 else Vector3.UP
		knock_dir = (knock_dir + Vector3(0.0, 0.45, 0.0)).normalized()
		var knock_impulse: Vector3 = knock_dir * (10.5 * falloff)
		var target_id: String = str(actor.get("actor_id"))

		if is_mp:
			if attacker_id == local_id and attacker_id != "":
				nm.call("request_damage", target_id, final_dmg, "energy_canister", target_center, knock_impulse, false)
			elif is_host:
				actor.call("take_damage", final_dmg, "energy_canister", attacker_id, attacker_name, target_center, knock_impulse, false)
		else:
			var was_alive: bool = not actor.has_method("is_alive") or bool(actor.call("is_alive"))
			actor.call("take_damage", final_dmg, "energy_canister", attacker_id, attacker_name, target_center, knock_impulse, false)
			if attacker_id == "player" and target_id != "player" and ge != null and is_instance_valid(actor):
				var killed: bool = was_alive and actor.has_method("is_alive") and not bool(actor.call("is_alive"))
				if ge.has_signal("hit_marker_triggered"):
					ge.emit_signal("hit_marker_triggered", false, killed, final_dmg)
				if ge.has_signal("sfx_requested"):
					ge.emit_signal("sfx_requested", "kill_confirm" if killed else "hitmarker", Vector3.ZERO, -3.5, 1.0)


# ---------------------------------------------------------------------------
# Visual Pulse Updates & Scene Builders
# ---------------------------------------------------------------------------
func _update_visual_pulses(delta: float) -> void:
	for i in range(_canisters.size()):
		var c: Dictionary = _canisters[i]
		var st: String = str(c["state"])
		var vis := c.get("visual", null) as Node3D
		if not is_instance_valid(vis) or not vis.visible:
			continue
		var glow_mat := c.get("glow_mat", null) as StandardMaterial3D
		if st == "fusing":
			var flash: float = 0.5 + 0.5 * sin(_anim_time * 42.0)
			if is_instance_valid(glow_mat):
				glow_mat.albedo_color = Color(1.0, 0.45 + flash * 0.45, 0.12, 1.0)
				glow_mat.emission = Color(1.0, 0.55 + flash * 0.40, 0.15)
				glow_mat.emission_energy_multiplier = 4.5 + flash * 3.5
			vis.scale = Vector3.ONE * (1.0 + flash * 0.10)
		else:
			if is_instance_valid(glow_mat):
				var dmg_ratio: float = clampf(1.0 - float(c["hp"]) / CANISTER_MAX_HP, 0.0, 1.0)
				var pulse: float = 0.88 + 0.18 * sin(_anim_time * 3.6 + float(i) * 0.7)
				glow_mat.emission_energy_multiplier = lerpf(2.1, 4.2, dmg_ratio) * pulse

	for v in _vents:
		var bf: float = float(v.get("boost_flash", 0.0))
		if bf > 0.0:
			bf = maxf(0.0, bf - delta * 2.5)
			v["boost_flash"] = bf
			var col_mat := v.get("air_mat", null) as ShaderMaterial
			if is_instance_valid(col_mat):
				col_mat.set_shader_parameter("boost_flash", bf)


func _build_all_props() -> void:
	cleanup()
	_ensure_shared_resources()

	_props_root = Node3D.new()
	_props_root.name = "InteractivePropsRoot"
	add_child(_props_root)

	var self_iid: int = get_instance_id()
	for spec in CANISTER_SPECS:
		var cid: String = str(spec["id"])
		var cname: String = str(spec["name"])
		var cpos: Vector3 = spec["pos"] as Vector3

		var root := Node3D.new()
		root.name = "Canister_%s" % cid
		root.position = cpos
		_props_root.add_child(root)

		var vis := Node3D.new()
		vis.name = "Visual"
		root.add_child(vis)

		var glow_mat := StandardMaterial3D.new()
		glow_mat.albedo_color = Color(0.86, 0.24, 0.14, 1.0)
		glow_mat.roughness = 0.28
		glow_mat.metallic = 0.35
		glow_mat.emission_enabled = true
		glow_mat.emission = Color(1.0, 0.34, 0.08)
		glow_mat.emission_energy_multiplier = 2.2

		var cyl_mi := MeshInstance3D.new()
		cyl_mi.name = "TankBody"
		cyl_mi.mesh = _can_cyl_mesh
		cyl_mi.position = Vector3(0.0, 0.52, 0.0)
		cyl_mi.material_override = glow_mat
		cyl_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		vis.add_child(cyl_mi)

		for cap_y: float in [0.07, 0.97]:
			var cap_mi := MeshInstance3D.new()
			cap_mi.mesh = _can_cap_mesh
			cap_mi.position = Vector3(0.0, cap_y, 0.0)
			cap_mi.material_override = _mat_can_cap
			cap_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			vis.add_child(cap_mi)

		var band_mi := MeshInstance3D.new()
		band_mi.mesh = _can_band_mesh
		band_mi.position = Vector3(0.0, 0.62, 0.0)
		band_mi.material_override = _mat_can_band
		band_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		vis.add_child(band_mi)

		var valve_mi := MeshInstance3D.new()
		valve_mi.mesh = _can_valve_mesh
		valve_mi.position = Vector3(0.0, 1.09, 0.0)
		valve_mi.material_override = _mat_can_cap
		valve_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		vis.add_child(valve_mi)

		var body := CanisterBody.new()
		body.name = "CanisterCollider"
		body.canister_id = cid
		body.manager_iid = self_iid
		body.collision_layer = GameConfigScript.LAYER_DESTRUCTIBLE
		body.collision_mask = 0
		body.set_meta("energy_canister_id", cid)
		body.set_meta("material_key", "metal")
		body.set_meta("surface_type", "metal")
		body.set_meta("destructible", true)
		root.add_child(body)

		var cs := CollisionShape3D.new()
		cs.shape = _can_shape
		cs.position = Vector3(0.0, 0.54, 0.0)
		body.add_child(cs)

		var entry: Dictionary = {
			"id": cid,
			"name": cname,
			"pos": cpos,
			"hp": CANISTER_MAX_HP,
			"state": "intact",
			"fuse_timer": 0.0,
			"spark_accum": 0.0,
			"attacker_id": "",
			"attacker_name": "",
			"chain_depth": 0,
			"suppress_net": false,
			"root": root,
			"visual": vis,
			"body": body,
			"glow_mat": glow_mat,
		}
		_canisters.append(entry)
		_canister_by_id[cid] = entry

	for vspec in VENT_SPECS:
		var vid: String = str(vspec["id"])
		var vname: String = str(vspec["name"])
		var vpos: Vector3 = vspec["pos"] as Vector3

		var vroot := Node3D.new()
		vroot.name = "UpdraftVent_%s" % vid
		vroot.position = vpos
		_props_root.add_child(vroot)

		# Low-profile floor grate pad (zero collision obstruction)
		var pad_mesh := CylinderMesh.new()
		pad_mesh.top_radius = 1.28
		pad_mesh.bottom_radius = 1.38
		pad_mesh.height = 0.06
		pad_mesh.radial_segments = 24
		var pad_mi := MeshInstance3D.new()
		pad_mi.name = "VentGrate"
		pad_mi.mesh = pad_mesh
		pad_mi.position = Vector3(0.0, 0.02, 0.0)
		pad_mi.material_override = _mat_vent_grate
		pad_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		vroot.add_child(pad_mi)

		var rim_mesh := TorusMesh.new()
		rim_mesh.inner_radius = 1.14
		rim_mesh.outer_radius = 1.28
		rim_mesh.rings = 24
		rim_mesh.ring_segments = 6
		var rim_mi := MeshInstance3D.new()
		rim_mi.name = "VentRim"
		rim_mi.mesh = rim_mesh
		rim_mi.position = Vector3(0.0, 0.06, 0.0)
		rim_mi.material_override = _mat_vent_ring
		rim_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		vroot.add_child(rim_mi)

		# 5.2m Translucent Cyan Rising Air-Ring Shader Column
		var air_mat := ShaderMaterial.new()
		air_mat.shader = _vent_shader
		air_mat.set_shader_parameter("boost_flash", 0.0)

		var air_cyl := CylinderMesh.new()
		air_cyl.top_radius = 1.18
		air_cyl.bottom_radius = 1.04
		air_cyl.height = UPDRAFT_AIR_HEIGHT
		air_cyl.radial_segments = 28
		air_cyl.rings = 1
		air_cyl.cap_top = false
		air_cyl.cap_bottom = false

		var air_mi := MeshInstance3D.new()
		air_mi.name = "UpdraftAirRings"
		air_mi.mesh = air_cyl
		air_mi.position = Vector3(0.0, UPDRAFT_AIR_HEIGHT * 0.5 + 0.05, 0.0)
		air_mi.material_override = air_mat
		air_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		vroot.add_child(air_mi)

		_vents.append({
			"id": vid,
			"name": vname,
			"pos": vpos,
			"root": vroot,
			"air_mat": air_mat,
			"boost_flash": 0.0,
		})

	_built = true


func _ensure_shared_resources() -> void:
	if _mat_can_cap == null:
		_mat_can_cap = StandardMaterial3D.new()
		_mat_can_cap.albedo_color = Color(0.16, 0.17, 0.20, 1.0)
		_mat_can_cap.metallic = 0.72
		_mat_can_cap.roughness = 0.34

	if _mat_can_band == null:
		_mat_can_band = StandardMaterial3D.new()
		_mat_can_band.albedo_color = Color(1.0, 0.76, 0.18, 1.0)
		_mat_can_band.emission_enabled = true
		_mat_can_band.emission = Color(1.0, 0.68, 0.14)
		_mat_can_band.emission_energy_multiplier = 1.8

	if _mat_vent_grate == null:
		_mat_vent_grate = StandardMaterial3D.new()
		_mat_vent_grate.albedo_color = Color(0.14, 0.18, 0.22, 1.0)
		_mat_vent_grate.metallic = 0.75
		_mat_vent_grate.roughness = 0.38

	if _mat_vent_ring == null:
		_mat_vent_ring = StandardMaterial3D.new()
		_mat_vent_ring.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mat_vent_ring.albedo_color = Color(0.28, 0.90, 1.0, 0.92)
		_mat_vent_ring.emission_enabled = true
		_mat_vent_ring.emission = Color(0.24, 0.88, 1.0)
		_mat_vent_ring.emission_energy_multiplier = 2.8

	if _vent_shader == null:
		_vent_shader = Shader.new()
		_vent_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

uniform vec3 air_color : source_color = vec3(0.24, 0.90, 1.0);
uniform float boost_flash : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	float v = UV.y;
	float base_fade = smoothstep(0.0, 0.08, v) * pow(clamp(1.0 - v, 0.0, 1.0), 1.45);
	float rings = 1.0 - smoothstep(0.0, 0.11, abs(fract(v * 3.8 - TIME * 1.85) - 0.5));
	float streaks = 0.55 + 0.45 * sin(UV.x * 37.6991 + v * 6.0 - TIME * 3.2);
	float intensity = 1.8 + boost_flash * 2.2;
	float alpha = base_fade * (0.08 + rings * 0.38) * streaks * (1.0 + boost_flash * 0.8);
	ALBEDO = air_color * intensity;
	ALPHA = clamp(alpha, 0.0, 0.55);
}
"""

	if _can_cyl_mesh == null:
		_can_cyl_mesh = CylinderMesh.new()
		_can_cyl_mesh.top_radius = 0.24
		_can_cyl_mesh.bottom_radius = 0.24
		_can_cyl_mesh.height = 0.92
		_can_cyl_mesh.radial_segments = 16

	if _can_cap_mesh == null:
		_can_cap_mesh = CylinderMesh.new()
		_can_cap_mesh.top_radius = 0.255
		_can_cap_mesh.bottom_radius = 0.255
		_can_cap_mesh.height = 0.12
		_can_cap_mesh.radial_segments = 16

	if _can_band_mesh == null:
		_can_band_mesh = CylinderMesh.new()
		_can_band_mesh.top_radius = 0.252
		_can_band_mesh.bottom_radius = 0.252
		_can_band_mesh.height = 0.14
		_can_band_mesh.radial_segments = 16

	if _can_valve_mesh == null:
		_can_valve_mesh = CylinderMesh.new()
		_can_valve_mesh.top_radius = 0.08
		_can_valve_mesh.bottom_radius = 0.10
		_can_valve_mesh.height = 0.14
		_can_valve_mesh.radial_segments = 12

	if _can_shape == null:
		_can_shape = CylinderShape3D.new()
		_can_shape.radius = 0.28
		_can_shape.height = 1.08

class_name TreeManager
extends Node3D
## Authentic USTC East Campus Destructible Branching Tree Manager
## Places real wind-animated branching trees from AssetLibrary (sakura_tree, plane_tree with iconic
## USTC whitewashed 0-1.2m lower trunks, cedar_tree / Dawn Redwoods) at photo-verified OSM coordinates.
## Playable-zone trees have destructible trunks (LAYER_DESTRUCTIBLE): snapping the trunk leaves a
## splintered stump and spawns a heavy 180 kg toppling RigidBody3D trunk+crown capable of crushing players/bots!

const GameConfigScript = preload("res://scripts/core/game_config.gd")

const TREE_MASS_KG: float = 180.0
const MAX_FALLING_TREES: int = 8
const TOPPLE_LIFETIME: float = 12.0
const SETTLE_SPEED_SQ: float = 0.0625
const SETTLE_TIME: float = 1.5
const CRUSH_MIN_SPEED: float = 3.0
const CRUSH_MIN_DAMAGE: float = 18.0
const CRUSH_MAX_DAMAGE: float = 85.0
const CRUSH_COOLDOWN_SEC: float = 0.45

var _trees: Dictionary = {}             # tree_id -> Dictionary
var _tree_order: Array[String] = []
var _falling_trees: Array[Dictionary] = []
var _victim_crush_times: Dictionary = {}

var _playable_root: Node3D
var _vista_root: Node3D
var _falling_root: Node3D

var _total_tree_count: int = 0
var _playable_tree_count: int = 0
var _felled_tree_count: int = 0

var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	name = "TreeManager"
	_rng.seed = 19580921

	_playable_root = Node3D.new()
	_playable_root.name = "PlayableTrees"
	add_child(_playable_root)

	_vista_root = Node3D.new()
	_vista_root.name = "VistaTrees"
	add_child(_vista_root)

	_falling_root = Node3D.new()
	_falling_root.name = "FallingTrees"
	add_child(_falling_root)

	_populate_authentic_ustc_trees()


func _events() -> Node:
	return get_node_or_null("/root/GameEvents")


func _assets() -> Node:
	return get_node_or_null("/root/AssetLibrary")


func _safe_node3d(raw: Variant) -> Node3D:
	if is_instance_valid(raw) and raw is Node3D:
		return raw as Node3D
	return null


func _safe_rigidbody(raw: Variant) -> RigidBody3D:
	if is_instance_valid(raw) and raw is RigidBody3D:
		return raw as RigidBody3D
	return null


func _safe_staticbody(raw: Variant) -> StaticBody3D:
	if is_instance_valid(raw) and raw is StaticBody3D:
		return raw as StaticBody3D
	return null


func _obj_id(raw: Variant) -> int:
	if is_instance_valid(raw) and raw is Object:
		return (raw as Object).get_instance_id()
	return 0


func _safe_node3d_from_id(id: int) -> Node3D:
	if id <= 0:
		return null
	var obj: Variant = instance_from_id(id)
	if is_instance_valid(obj) and obj is Node3D:
		return obj as Node3D
	return null


func _safe_rigidbody_from_id(id: int) -> RigidBody3D:
	if id <= 0:
		return null
	var obj: Variant = instance_from_id(id)
	if is_instance_valid(obj) and obj is RigidBody3D:
		return obj as RigidBody3D
	return null


func _dispose_falling_tree_entry(entry: Dictionary) -> void:
	var rb := _safe_rigidbody(entry.get("body", null))
	entry["body"] = null
	entry["visual"] = null
	var cb: Variant = entry.get("body_entered_cb", null)
	entry["body_entered_cb"] = null
	if rb != null:
		rb.contact_monitor = false
		rb.max_contacts_reported = 0
		if cb is Callable and rb.body_entered.is_connected(cb as Callable):
			rb.body_entered.disconnect(cb as Callable)
		rb.queue_free()


func _physics_process(delta: float) -> void:
	if _falling_trees.is_empty():
		return
	var i: int = _falling_trees.size() - 1
	while i >= 0:
		var entry: Dictionary = _falling_trees[i]
		var rb: RigidBody3D = _safe_rigidbody(entry.get("body", null))
		if rb == null:
			_falling_trees.remove_at(i)
			i -= 1
			continue
		var age: float = float(entry["age"]) + delta
		entry["age"] = age
		var life: float = float(entry["lifetime"])
		if not bool(entry.get("settled", false)):
			var lv: Vector3 = rb.linear_velocity
			var av: Vector3 = rb.angular_velocity
			entry["prev_velocity"] = lv
			entry["prev_angular"] = av
			if lv.length_squared() < SETTLE_SPEED_SQ and av.length_squared() < 0.08:
				var st: float = float(entry.get("settle_time", 0.0)) + delta
				entry["settle_time"] = st
				if st >= SETTLE_TIME:
					entry["settled"] = true
					rb.contact_monitor = false
					rb.max_contacts_reported = 0
					rb.linear_velocity = Vector3.ZERO
					rb.angular_velocity = Vector3.ZERO
					rb.freeze = true
			else:
				entry["settle_time"] = 0.0
		if age >= life - 1.2:
			var t: float = clampf((life - age) / 1.2, 0.02, 1.0)
			var vis: Node3D = _safe_node3d(entry.get("visual", null))
			if vis != null:
				vis.scale = (entry["base_scale"] as Vector3) * t
		if age >= life or rb.global_position.y < -25.0:
			_dispose_falling_tree_entry(entry)
			_falling_trees.remove_at(i)
		i -= 1


# ---------------------------------------------------------------------------
# Authentic USTC East Campus Tree Placement (1:1 Coordinates from #41)
# ---------------------------------------------------------------------------
func _populate_authentic_ustc_trees() -> void:
	# 1. Twin Towering Himalayan Cedars (雪松, H=17m) framing 老图书馆 entrance!
	_place_tree("cedar_lib_west", "cedar_tree", Vector3(-15.0, 0.0, 114.0), Vector3(1.04, 1.04, 1.04), false, true)
	_place_tree("cedar_lib_east", "cedar_tree", Vector3(17.0, 0.0, 114.0), Vector3(1.04, 1.04, 1.04), false, true)

	# 2. Iconic French Plane Trees (法国梧桐) WITH USTC Whitewashed Lower Trunk (0-1.2m)!
	# Along 天使路 (X=+75.3): West side X=+69.2 and East side X=+81.0 (clear around H2O pond Z=+4..+40)
	var tianshi_west_z: Array[float] = [-26.0, -8.0, 6.0, 22.0, 38.0, 54.0, 70.0, 86.0, 104.0]
	for idx in range(tianshi_west_z.size()):
		var zpos: float = tianshi_west_z[idx]
		var s: float = _rng.randf_range(0.92, 1.10)
		_place_tree("plane_tianshi_w_%d" % idx, "plane_tree", Vector3(69.2, 0.0, zpos), Vector3(s, s, s), true, true)

	var tianshi_east_z: Array[float] = [-24.0, -6.0, 46.0, 64.0, 82.0, 102.0]
	for idx in range(tianshi_east_z.size()):
		var zpos: float = tianshi_east_z[idx]
		var s: float = _rng.randf_range(0.95, 1.12)
		_place_tree("plane_tianshi_e_%d" % idx, "plane_tree", Vector3(81.2, 0.0, zpos), Vector3(s, s, s), true, true)

	# Along 郭沫若路 (X=-77.6): East shoulder X=-70.8
	var gmr_road_z: Array[float] = [-26.0, -4.0, 16.0, 36.0, 56.0, 76.0, 100.0]
	for idx in range(gmr_road_z.size()):
		var zpos: float = gmr_road_z[idx]
		var s: float = _rng.randf_range(0.92, 1.08)
		_place_tree("plane_gmr_%d" % idx, "plane_tree", Vector3(-70.8, 0.0, zpos), Vector3(s, s, s), true, true)

	# Along 勤奋路 (Z=-11.5): South curb Z=-7.0 & North curb Z=-16.5 (respecting 一教 3 drives X=-37.7, 0.0, +38.8)
	var qinfen_x: Array[float] = [-58.0, -45.5, -24.0, 24.0, 46.5, 59.0]
	for idx in range(qinfen_x.size()):
		var xpos: float = qinfen_x[idx]
		var s: float = _rng.randf_range(0.88, 1.05)
		_place_tree("plane_qinfen_n_%d" % idx, "plane_tree", Vector3(xpos, 0.0, -16.8), Vector3(s, s, s), true, true)

	# Along 红专路 (Z=+93.0) framing South edge of Guo Moruo Plaza
	var hongzhuan_x: Array[float] = [-56.0, -36.0, -18.0, 18.0, 36.0, 56.0]
	for idx in range(hongzhuan_x.size()):
		var xpos: float = hongzhuan_x[idx]
		var s: float = _rng.randf_range(0.90, 1.06)
		_place_tree("plane_hongzhuan_%d" % idx, "plane_tree", Vector3(xpos, 0.0, 97.8), Vector3(s, s, s), true, true)

	# 3. Soaring Conical Dawn Redwoods (水杉, 18-20m) framing 水上报告厅!
	var h2o_redwoods: Array[Vector3] = [
		Vector3(83.5, 0.0, 3.0),
		Vector3(83.5, 0.0, 41.5),
		Vector3(101.0, 0.0, 41.8),
		Vector3(122.2, 0.0, 6.5),
		Vector3(122.2, 0.0, 37.5),
		Vector3(114.0, 0.0, 2.5),
	]
	for idx in range(h2o_redwoods.size()):
		var sy: float = _rng.randf_range(1.10, 1.22)
		var sxz: float = _rng.randf_range(0.72, 0.84)
		_place_tree("redwood_h2o_%d" % idx, "cedar_tree", h2o_redwoods[idx], Vector3(sxz, sy, sxz), false, true)

	# 4. Playable-Zone Accent Pink 关山樱 Sakura Trees (一教 Forecourt, 1958 Café, 老图书馆 flanks)
	var accent_sakura: Array[Vector3] = [
		Vector3(-32.5, 0.0, -25.0),
		Vector3(33.5, 0.0, -25.0),
		Vector3(-32.5, 0.0, -44.5),
		Vector3(33.5, 0.0, -44.5),
		Vector3(-57.5, 0.0, 4.5),
		Vector3(-31.2, 0.0, 9.5),
		Vector3(-32.0, 0.0, -3.2),
		Vector3(57.5, 0.0, 3.5),
		Vector3(-44.0, 0.0, 112.5),
		Vector3(46.0, 0.0, 112.5),
		Vector3(-24.5, 0.0, 12.0),
		Vector3(24.5, 0.0, 12.0),
	]
	for idx in range(accent_sakura.size()):
		var s: float = _rng.randf_range(0.92, 1.15)
		_place_tree("sakura_accent_%d" % idx, "sakura_tree", accent_sakura[idx], Vector3(s, s, s), false, true)

	# 5. North Vista — Iconic 樱花大道 (玉泉北路, X=0, Z=-96..-216) + 眼镜湖 Shore!
	# Lightweight non-destructible vista trees (zero physics overhead while completing the authentic USTC horizon!)
	for step in range(10):
		var zpos: float = -98.0 - float(step) * 12.5
		var sl: float = _rng.randf_range(1.05, 1.25)
		var sr: float = _rng.randf_range(1.05, 1.25)
		_place_tree("vista_sakura_l_%d" % step, "sakura_tree", Vector3(-6.8, 0.0, zpos), Vector3(sl, sl, sl), false, false, step == 4)
		_place_tree("vista_sakura_r_%d" % step, "sakura_tree", Vector3(6.8, 0.0, zpos), Vector3(sr, sr, sr), false, false, false)
		if step % 2 == 1:
			_place_tree("vista_redwood_l_%d" % step, "cedar_tree", Vector3(-13.5, 0.0, zpos - 3.0), Vector3(0.80, 1.18, 0.80), false, false)
			_place_tree("vista_redwood_r_%d" % step, "cedar_tree", Vector3(13.5, 0.0, zpos - 3.0), Vector3(0.80, 1.18, 0.80), false, false)

	# Glasses Lake (眼镜湖) weeping/sakura shoreline accents
	var lake_trees: Array[Vector3] = [
		Vector3(-22.0, 0.0, -116.0),
		Vector3(-42.0, 0.0, -118.0),
		Vector3(-58.0, 0.0, -142.0),
		Vector3(-44.0, 0.0, -168.0),
		Vector3(-20.0, 0.0, -158.0),
	]
	for idx in range(lake_trees.size()):
		var k: String = "sakura_tree" if idx % 2 == 0 else "plane_tree"
		var s: float = _rng.randf_range(0.95, 1.18)
		_place_tree("vista_lake_%d" % idx, k, lake_trees[idx], Vector3(s, s, s), false, false)


func _place_tree(
	tree_id: String,
	scene_key: String,
	base_pos: Vector3,
	tree_scale: Vector3,
	whitewash_band: bool,
	is_destructible: bool,
	green_sakura_variant: bool = false
) -> void:
	var root := Node3D.new()
	root.name = tree_id
	root.position = base_pos
	root.rotation.y = _rng.randf_range(0.0, TAU)
	if is_destructible:
		_playable_root.add_child(root)
	else:
		_vista_root.add_child(root)

	var intact_holder := Node3D.new()
	intact_holder.name = "IntactTree"
	root.add_child(intact_holder)

	var al := _assets()
	if al == null:
		return
	var visual: Node3D = al.call("instantiate_scene", scene_key)
	if visual == null:
		return
	visual.scale = tree_scale
	intact_holder.add_child(visual)

	# Iconic pale-green 御衣黄 rare sakura tree on Cherry Avenue!
	if green_sakura_variant:
		var foliage := visual.get_node_or_null("Foliage") as MeshInstance3D
		if foliage != null and foliage.mesh != null:
			var gmat := StandardMaterial3D.new()
			gmat.albedo_color = Color(0.76, 0.89, 0.66, 1.0)
			gmat.roughness = 0.72
			gmat.cull_mode = BaseMaterial3D.CULL_DISABLED
			foliage.material_override = gmat

	# Iconic USTC whitewashed lower 0-1.2m lime-painted trunk band on French Plane Trees (法国梧桐)!
	var trunk_radius: float = _get_trunk_radius(scene_key) * ((tree_scale.x + tree_scale.z) * 0.5)
	if whitewash_band:
		var band := MeshInstance3D.new()
		band.name = "USTCWhitewashBand"
		var cyl := CylinderMesh.new()
		cyl.bottom_radius = trunk_radius * 1.16
		cyl.top_radius = trunk_radius * 1.02
		cyl.height = 1.24
		cyl.radial_segments = 12
		band.mesh = cyl
		band.material_override = al.call("get_material", "bark_whitewash")
		band.position = Vector3(0.0, 0.62, 0.0)
		intact_holder.add_child(band)

	_total_tree_count += 1
	if not is_destructible:
		# Disable expensive CSM shadow casting on distant North Vista trees (Z < -95m)
		_disable_shadows_recursive(visual)
		return

	_playable_tree_count += 1

	# Hidden splintered stump revealed when tree is felled
	var stump := _build_splintered_stump(trunk_radius, whitewash_band)
	stump.visible = false
	root.add_child(stump)

	# Trunk collision StaticBody3D on LAYER_DESTRUCTIBLE
	var trunk_body := StaticBody3D.new()
	trunk_body.name = "TrunkCollider"
	trunk_body.collision_layer = GameConfigScript.LAYER_DESTRUCTIBLE
	trunk_body.collision_mask = 0
	trunk_body.set_meta("destructible_tree_id", tree_id)
	trunk_body.set_meta("material_key", "wood")
	root.add_child(trunk_body)

	var cshape := CollisionShape3D.new()
	var cyl_shape := CylinderShape3D.new()
	cyl_shape.radius = clampf(trunk_radius * 1.25, 0.28, 0.62)
	cyl_shape.height = 4.2
	cshape.shape = cyl_shape
	cshape.position = Vector3(0.0, 2.1, 0.0)
	trunk_body.add_child(cshape)

	var max_hp: float = float(GameConfigScript.DESTRUCTION.get("tree_trunk_hp", 90.0))
	if scene_key == "cedar_tree":
		max_hp *= 1.35

	_trees[tree_id] = {
		"id": tree_id,
		"scene_key": scene_key,
		"root": root,
		"intact": intact_holder,
		"stump": stump,
		"collider": trunk_body,
		"base_pos": base_pos,
		"yaw": root.rotation.y,
		"scale": tree_scale,
		"trunk_radius": trunk_radius,
		"hp": max_hp,
		"max_hp": max_hp,
		"alive": true,
	}
	_tree_order.append(tree_id)


func _get_trunk_radius(scene_key: String) -> float:
	match scene_key:
		"cedar_tree":
			return 0.42
		"plane_tree":
			return 0.34
		_:
			return 0.26


func _build_splintered_stump(radius: float, whitewash_band: bool) -> Node3D:
	var stump_root := Node3D.new()
	stump_root.name = "SplinteredStump"
	var al := _assets()

	var base_cyl := CylinderMesh.new()
	base_cyl.bottom_radius = radius * 1.22
	base_cyl.top_radius = radius * 1.02
	base_cyl.height = 0.85
	base_cyl.radial_segments = 10
	var base_mi := MeshInstance3D.new()
	base_mi.mesh = base_cyl
	base_mi.material_override = al.call("get_material", "bark_whitewash" if whitewash_band else "bark")
	base_mi.position = Vector3(0.0, 0.425, 0.0)
	stump_root.add_child(base_mi)

	# Exposed jagged wood core splinters on top of the snap
	var wood_mat: StandardMaterial3D = al.call("get_material", "wood")
	var cap := CylinderMesh.new()
	cap.bottom_radius = radius * 0.96
	cap.top_radius = radius * 0.88
	cap.height = 0.12
	cap.radial_segments = 10
	var cap_mi := MeshInstance3D.new()
	cap_mi.mesh = cap
	cap_mi.material_override = wood_mat
	cap_mi.position = Vector3(0.0, 0.86, 0.0)
	stump_root.add_child(cap_mi)

	for s in range(5):
		var ang: float = float(s) * (TAU / 5.0) + 0.3
		var spike := PrismMesh.new()
		spike.size = Vector3(radius * 0.48, 0.42 + float(s % 2) * 0.18, radius * 0.32)
		var smi := MeshInstance3D.new()
		smi.mesh = spike
		smi.material_override = wood_mat
		smi.position = Vector3(cos(ang) * radius * 0.45, 0.98, sin(ang) * radius * 0.45)
		smi.rotation = Vector3(_rng.randf_range(-0.18, 0.18), ang, _rng.randf_range(-0.18, 0.18))
		stump_root.add_child(smi)

	# Keep low stump collider on LAYER_WORLD so players don't walk straight through the solid stump
	var sb := StaticBody3D.new()
	sb.collision_layer = GameConfigScript.LAYER_WORLD
	sb.collision_mask = 0
	var cs := CollisionShape3D.new()
	var csh := CylinderShape3D.new()
	csh.radius = radius * 1.1
	csh.height = 0.95
	cs.shape = csh
	cs.position = Vector3(0.0, 0.475, 0.0)
	sb.add_child(cs)
	stump_root.add_child(sb)
	return stump_root


# ---------------------------------------------------------------------------
# Public Damage, Explosion & Reset API
# ---------------------------------------------------------------------------
func damage_tree(
	tree_id: String,
	damage: float,
	hit_pos: Vector3,
	hit_dir: Vector3,
	attacker_id: String = "",
	attacker_name: String = "",
	attacker_node: Variant = null
) -> bool:
	if not _trees.has(tree_id):
		return false
	var tree: Dictionary = _trees[tree_id]
	if not bool(tree["alive"]):
		return false

	tree["hp"] = float(tree["hp"]) - damage
	var ge := _events()
	if ge != null:
		ge.block_damaged.emit("campus_trees", hit_pos, damage, "wood")

	if float(tree["hp"]) <= 0.0:
		_fell_tree(tree, hit_dir, attacker_id, attacker_name, _safe_node3d(attacker_node))
		return true
	return false


func apply_explosion(
	center: Vector3,
	radius: float,
	max_damage: float,
	attacker_id: String = "",
	attacker_name: String = "",
	attacker_node: Variant = null
) -> int:
	var safe_att: Node3D = _safe_node3d(attacker_node)
	var felled: int = 0
	var check_r: float = radius + 1.8
	for tid in _tree_order:
		var tree: Dictionary = _trees[tid]
		if not bool(tree["alive"]):
			continue
		var base_pos: Vector3 = tree["base_pos"]
		var trunk_mid := base_pos + Vector3(0.0, 1.8, 0.0)
		var dist: float = trunk_mid.distance_to(center)
		if dist > check_r:
			continue
		var falloff: float = clampf(1.0 - dist / check_r, 0.25, 1.0)
		var out_dir := Vector3(base_pos.x - center.x, 0.0, base_pos.z - center.z)
		if out_dir.length_squared() < 0.01:
			out_dir = Vector3(1.0, 0.0, 0.0)
		if damage_tree(tid, max_damage * falloff, trunk_mid, out_dir.normalized(), attacker_id, attacker_name, safe_att):
			felled += 1
	return felled


func _fell_tree(
	tree: Dictionary,
	hit_dir: Vector3,
	attacker_id: String,
	attacker_name: String,
	attacker_node: Variant
) -> void:
	tree["alive"] = false
	_felled_tree_count += 1

	var intact: Node3D = _safe_node3d(tree.get("intact", null))
	var stump: Node3D = _safe_node3d(tree.get("stump", null))
	var col: StaticBody3D = _safe_staticbody(tree.get("collider", null))
	if intact != null:
		intact.visible = false
	if stump != null:
		stump.visible = true
	if col != null:
		col.collision_layer = 0

	var base_pos: Vector3 = tree["base_pos"]
	var fall_dir := Vector3(hit_dir.x, 0.0, hit_dir.z)
	if fall_dir.length_squared() < 0.01:
		fall_dir = Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0))
	fall_dir = fall_dir.normalized()

	# Cap concurrent falling tree rigid bodies so Jolt stays lean under heavy bombardment
	while _falling_trees.size() >= MAX_FALLING_TREES:
		_dispose_falling_tree_entry(_falling_trees[0])
		_falling_trees.remove_at(0)

	# Spawn heavy 180 kg toppling RigidBody3D trunk + crown on LAYER_DEBRIS!
	var rb := RigidBody3D.new()
	rb.name = "FallingTree_%s" % str(tree["id"])
	rb.collision_layer = GameConfigScript.LAYER_DEBRIS
	rb.collision_mask = GameConfigScript.LAYER_WORLD | GameConfigScript.LAYER_DESTRUCTIBLE | GameConfigScript.LAYER_DEBRIS | GameConfigScript.LAYER_PLAYER | GameConfigScript.LAYER_BOT
	rb.mass = TREE_MASS_KG
	rb.linear_damp = 0.12
	rb.angular_damp = 0.25
	rb.contact_monitor = true
	rb.max_contacts_reported = 4
	rb.can_sleep = true

	var scene_key: String = tree["scene_key"]
	var t_scale: Vector3 = tree["scale"]
	var al := _assets()
	var vis: Node3D = al.call("instantiate_scene", scene_key) if al != null else null
	if vis != null:
		vis.scale = t_scale
		# Offset visual so center of mass sits cleanly around mid-trunk (~4.2m above snap)
		vis.position = Vector3(0.0, -4.2, 0.0)
		rb.add_child(vis)

	var trunk_h: float = 9.5 if scene_key == "cedar_tree" else (7.6 if scene_key == "plane_tree" else 5.6)
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = clampf(float(tree["trunk_radius"]) * 1.4, 0.35, 0.72)
	cap.height = trunk_h
	cs.shape = cap
	rb.add_child(cs)

	# Secondary crown collider so falling branches sweep & crush enemies below!
	var crown_cs := CollisionShape3D.new()
	var crown_sph := SphereShape3D.new()
	crown_sph.radius = 1.65
	crown_cs.shape = crown_sph
	crown_cs.position = Vector3(0.0, trunk_h * 0.32, 0.0)
	rb.add_child(crown_cs)

	_falling_root.add_child(rb)
	rb.global_position = base_pos + Vector3(0.0, 5.1, 0.0)
	rb.rotation.y = float(tree["yaw"])

	# Apply realistic snap topple impulse + rotational torque in fall_dir
	var torque_axis: Vector3 = Vector3.UP.cross(fall_dir).normalized()
	rb.linear_velocity = fall_dir * 3.8 + Vector3(0.0, 1.2, 0.0)
	rb.angular_velocity = torque_axis * 1.65

	var safe_att: Node3D = _safe_node3d(attacker_node)
	var entry: Dictionary = {
		"body": rb,
		"visual": vis,
		"base_scale": t_scale,
		"age": 0.0,
		"lifetime": TOPPLE_LIFETIME,
		"settle_time": 0.0,
		"settled": false,
		"prev_velocity": rb.linear_velocity,
		"prev_angular": rb.angular_velocity,
		"attacker_id": attacker_id,
		"attacker_name": attacker_name,
		"attacker_obj_id": _obj_id(safe_att),
		"body_entered_cb": null,
	}
	var cb := _on_falling_tree_body_entered.bind(entry)
	entry["body_entered_cb"] = cb
	_falling_trees.append(entry)
	rb.body_entered.connect(cb)

	var ge := _events()
	if ge != null:
		ge.tree_felled.emit(str(tree["id"]), base_pos, fall_dir, safe_att)
		ge.sfx_requested.emit("wood_snap", base_pos + Vector3(0.0, 2.0, 0.0), 1.5, _rng.randf_range(0.86, 1.05))


func _on_falling_tree_body_entered(other: Variant, entry: Dictionary) -> void:
	# NEVER call take_damage or mutate physics state synchronously inside Jolt body_entered contact flush!
	# Always check is_instance_valid() BEFORE any class check (Release-template Object::is_class safety!).
	if bool(entry.get("settled", false)):
		return
	if not is_instance_valid(other) or not (other is Node):
		return
	var other_node := other as Node
	var rb: RigidBody3D = _safe_rigidbody(entry.get("body", null))
	if rb == null:
		return

	var victim: Node3D = null
	if other_node.has_meta("bot_owner"):
		var bo: Variant = other_node.get_meta("bot_owner")
		if is_instance_valid(bo) and bo is Node3D:
			victim = bo as Node3D
	elif other_node is Node3D and (other_node.is_in_group("combatants") or other_node.is_in_group("player") or other_node.is_in_group("bots") or other_node.has_method("take_damage")):
		victim = other_node as Node3D
	if victim == null:
		return

	var prev_lin: Vector3 = entry.get("prev_velocity", rb.linear_velocity)
	var prev_ang: Vector3 = entry.get("prev_angular", rb.angular_velocity)
	var speed_now: float = rb.linear_velocity.length() + rb.angular_velocity.length() * 2.5
	var speed_pre: float = prev_lin.length() + prev_ang.length() * 2.5
	var speed: float = maxf(speed_now, speed_pre)
	if speed <= CRUSH_MIN_SPEED:
		return

	var now: float = Time.get_ticks_msec() * 0.001
	var vid: int = victim.get_instance_id()
	if _victim_crush_times.has(vid) and (now - float(_victim_crush_times[vid])) < CRUSH_COOLDOWN_SEC:
		return
	_victim_crush_times[vid] = now

	var dmg: float = clampf(speed * 11.5, CRUSH_MIN_DAMAGE, CRUSH_MAX_DAMAGE)
	var contact_pos: Vector3 = victim.global_position + Vector3(0.0, 1.0, 0.0)
	var impulse: Vector3 = (rb.linear_velocity + Vector3(0.0, -3.0, 0.0)).normalized() * 12.0
	var att_id: String = str(entry["attacker_id"])
	var att_name: String = str(entry["attacker_name"])
	var att_obj_id: int = int(entry.get("attacker_obj_id", 0))

	# Pass plain int ObjectIDs so deferred dispatch can NEVER dereference a freed Object* in Release builds!
	call_deferred("_apply_deferred_tree_crush", vid, rb.get_instance_id(), dmg, contact_pos, impulse, att_id, att_name, att_obj_id)


func _apply_deferred_tree_crush(
	victim_id: int,
	rb_id: int,
	dmg: float,
	contact_pos: Vector3,
	impulse: Vector3,
	att_id: String,
	att_name: String,
	att_obj_id: int
) -> void:
	var victim: Node3D = _safe_node3d_from_id(victim_id)
	if victim == null:
		return
	var safe_rb: RigidBody3D = _safe_rigidbody_from_id(rb_id)
	var safe_att: Node3D = _safe_node3d_from_id(att_obj_id)
	if victim.has_method("take_damage"):
		victim.call("take_damage", dmg, "debris", att_id, att_name, contact_pos, impulse, false)
	var ge := _events()
	if ge != null:
		ge.debris_crush_impact.emit(victim, safe_rb, dmg, contact_pos, safe_att)
		ge.sfx_requested.emit("debris_crush", contact_pos, 2.0, 0.85)


func _disable_shadows_recursive(node: Variant) -> void:
	if not is_instance_valid(node) or not (node is Node):
		return
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for ch in (node as Node).get_children():
		_disable_shadows_recursive(ch)


func get_total_tree_count() -> int:
	return _total_tree_count


func get_playable_tree_count() -> int:
	return _playable_tree_count


func get_felled_tree_count() -> int:
	return _felled_tree_count


func reset() -> void:
	_victim_crush_times.clear()
	for entry in _falling_trees:
		_dispose_falling_tree_entry(entry)
	_falling_trees.clear()

	for tid in _tree_order:
		var tree: Dictionary = _trees[tid]
		tree["alive"] = true
		tree["hp"] = float(tree["max_hp"])
		var intact := _safe_node3d(tree.get("intact", null))
		var stump := _safe_node3d(tree.get("stump", null))
		var col := _safe_staticbody(tree.get("collider", null))
		if intact != null:
			intact.visible = true
		if stump != null:
			stump.visible = false
		if col != null:
			col.collision_layer = GameConfigScript.LAYER_DESTRUCTIBLE

	_felled_tree_count = 0

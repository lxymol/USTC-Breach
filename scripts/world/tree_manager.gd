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
const TREE_CRUSH_MIN_OWN_SPEED: float = 4.8
const TREE_CRUSH_MIN_IMPACT_SPEED: float = 4.2
const TREE_CRUSH_ACTIVE_WINDOW: float = 2.4
const CRUSH_MIN_DAMAGE: float = 14.0
const CRUSH_MAX_DAMAGE: float = 58.0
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


func _net() -> Node:
	return get_node_or_null("/root/NetworkManager")


func _is_multiplayer() -> bool:
	var nm := _net()
	return nm != null and bool(nm.call("is_multiplayer"))


func _is_host() -> bool:
	var nm := _net()
	return nm != null and bool(nm.call("is_host"))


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
			var tip_speed: float = lv.length() + av.length() * 2.2
			if bool(entry.get("can_damage", false)) and (age > TREE_CRUSH_ACTIVE_WINDOW or (age >= 0.25 and tip_speed < 2.5 and lv.y > -2.0)):
				entry["can_damage"] = false
			if lv.length_squared() < SETTLE_SPEED_SQ and av.length_squared() < 0.08:
				var st: float = float(entry.get("settle_time", 0.0)) + delta
				entry["settle_time"] = st
				if st >= SETTLE_TIME:
					entry["settled"] = true
					entry["can_damage"] = false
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
# Authentic williamjoe-hub/USTC v6.0.0 East Campus Forest & Boulevard Canopy!
#   - Loads res://assets/models/ustc_ext/ustc_nature_manifest.json (971 real trees aligned to (0,0,0)!)
#   - Tier A (~80-95 inner combat-zone trees): real destructible individual Jolt trees using ustc_tree_00..10.scn!
#   - Tier B (~500-600 boulevard, 樱花大道, 眼镜湖 & surrounding campus trees <= 265m):
#     ultra-fast GPU-instanced MultiMeshInstance3D (<= 11 draw calls, SHADOW_CASTING_SETTING_OFF!)
# ---------------------------------------------------------------------------
func _populate_authentic_ustc_trees() -> void:
	var al := _assets()
	var manifest: Dictionary = al.call("load_ustc_nature_manifest") if (al != null and al.has_method("load_ustc_nature_manifest")) else {}
	var manifest_trees: Array = manifest.get("trees", []) as Array

	# Always guarantee the iconic twin Old Library front Himalayan Cedars (雪松) at (-15, 114) & (+17, 114)!
	var cedar_key: String = "ustc_tree_09" if (al != null and al.call("load_ustc_tree_mesh", 9) != null) else "cedar_tree"
	_place_tree("cedar_lib_west", cedar_key, Vector3(-15.0, 0.0, 114.0), Vector3(1.12, 1.38, 1.12), false, true, false, 0.4)
	_place_tree("cedar_lib_east", cedar_key, Vector3(17.0, 0.0, 114.0), Vector3(1.12, 1.38, 1.12), false, true, false, 2.1)

	if manifest_trees.is_empty():
		# Graceful fallback if manifest missing
		_place_tree("fallback_plane_1", "plane_tree", Vector3(69.2, 0.0, 22.0), Vector3.ONE, true, true)
		_place_tree("fallback_sakura_1", "sakura_tree", Vector3(-32.5, 0.0, -25.0), Vector3.ONE, false, true)
		return

	# Tight exclusion zones ONLY for our 3 enterable hero buildings, H2O Pond water & plaza monuments!
	# Leaves 100% of outer campus trees (樱花大道, 眼镜湖 shore, dorms, sports fields, avenues) at exact planting.json spots!
	var excl_rects: Array[Rect2] = [
		Rect2(-62.5, -78.8, 126.0, 20.6),  # 一教 Main Spine
		Rect2(-17.0, -59.2, 34.6, 11.0),   # 一教 South Portico & Steps
		Rect2(-62.5, -59.2, 22.2, 36.6),   # 一教 West Wing & Pavilion
		Rect2(41.5, -59.2, 21.8, 37.6),    # 一教 East Wing & Pavilion
		Rect2(-56.8, 118.0, 119.4, 34.2),  # 老图书馆
		Rect2(81.8, 3.8, 41.8, 36.4),      # 水上报告厅 + Pond water
		Rect2(-55.4, -2.8, 22.0, 14.5),    # 1958 咖啡馆 + wooden patio
		Rect2(-10.6, -7.6, 21.2, 12.8),    # 郭沫若像 terrace
		Rect2(-3.2, 10.2, 6.4, 20.2),      # 倒影水池
		Rect2(-8.8, 73.8, 18.4, 18.4),     # 国旗台 terrace
		Rect2(-17.5, 111.5, 5.0, 5.0),     # Avoid duplicating West Library Cedar
		Rect2(14.5, 111.5, 5.0, 5.0),      # Avoid duplicating East Library Cedar
		Rect2(-10.0, -18.0, 20.0, 10.0),   # Central 勤奋路 portico vista
		Rect2(-61.8, 45.2, 7.6, 5.6),      # West Lawn Rest Pergola
		Rect2(55.2, 42.2, 7.6, 5.6),       # East Lawn Rest Pergola
		Rect2(48.8, 8.8, 6.2, 4.6),        # 校风纪念碑
	]
	var raised_plaza_lawns: Array[Rect2] = [
		Rect2(-67.0, 15.0, 36.0, 12.0), Rect2(-67.0, 33.0, 36.0, 29.0), Rect2(-67.0, 68.0, 36.0, 20.0),
		Rect2(-24.5, 18.0, 10.5, 12.0), Rect2(-24.5, 34.0, 10.5, 28.0), Rect2(-24.5, 68.0, 10.5, 18.0),
		Rect2(37.5, -5.0, 30.0, 13.0),  Rect2(37.5, 17.0, 30.0, 12.0),  Rect2(37.5, 33.0, 30.0, 29.0),
		Rect2(37.5, 68.0, 30.0, 20.0),  Rect2(15.0, 18.0, 15.5, 12.0),  Rect2(15.0, 34.0, 15.5, 28.0),
		Rect2(15.0, 68.0, 15.5, 18.0),
	]
	var yj_forecourt_lawns: Array[Rect2] = [
		Rect2(-32.0, -40.8, 26.0, 17.5),
		Rect2(6.0, -40.8, 27.0, 17.5),
	]

	# Prototype batches for Tier B ultra-fast GPU-instanced trees (<= 11 draw calls for ALL ~1,900+ campus trees!)
	var proto_xforms: Dictionary = {} # int(proto) -> Array[Transform3D]
	var destructible_cap: int = 95
	var destructible_placed: int = 0

	for idx in range(manifest_trees.size()):
		var td: Dictionary = manifest_trees[idx]
		var tx: float = float(td.get("x", 0.0))
		var tz: float = float(td.get("z", 0.0))
		if _tree_pt_excluded(tx, tz, excl_rects):
			continue
		# Keep playable plaza road carriageways clear of tree trunks (outer planting.json already avoids outer roads!)
		if tx >= -84.0 and tx <= 128.0 and tz >= -88.0 and tz <= 156.0 and _is_on_road_lane(tx, tz):
			continue

		var proto: int = clampi(int(td.get("p", 3)), 0, 10)
		var ry: float = float(td.get("ry", 0.0))
		var sx: float = clampf(float(td.get("sx", 1.0)), 0.55, 1.85)
		var sy: float = clampf(float(td.get("sy", 1.0)), 0.55, 1.95)
		var sz: float = clampf(float(td.get("sz", 1.0)), 0.55, 1.85)
		var base_y: float = 0.0
		if _tree_pt_in_rects(tx, tz, raised_plaza_lawns):
			base_y = 0.55
		elif _tree_pt_in_rects(tx, tz, yj_forecourt_lawns):
			base_y = 0.38

		var in_combat_core: bool = (tx >= -78.0 and tx <= 122.0 and tz >= -82.0 and tz <= 146.0)
		if in_combat_core and destructible_placed < destructible_cap:
			var skey: String = "ustc_tree_%02d" % proto
			_place_tree("ustc_m_%03d" % idx, skey, Vector3(tx, base_y, tz), Vector3(sx, sy, sz), false, true, false, ry)
			destructible_placed += 1
		else:
			if not proto_xforms.has(proto):
				proto_xforms[proto] = [] as Array[Transform3D]
			var basis := Basis(Vector3.UP, ry).scaled(Vector3(sx, sy, sz))
			(proto_xforms[proto] as Array).append(Transform3D(basis, Vector3(tx, base_y, tz)))

	# Build <= 11 GPU-instanced MultiMeshInstance3D canopy layers for ALL boulevard, 樱花大道, 眼镜湖 & full campus trees!
	for proto_k in proto_xforms.keys():
		var p_idx: int = int(proto_k)
		var xforms: Array = proto_xforms[p_idx]
		if xforms.is_empty():
			continue
		var tmesh: Mesh = al.call("load_ustc_tree_mesh", p_idx) if al != null else null
		if tmesh == null:
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = false # Preserve baked per-vertex canopy & whitewashed bark shading on ustc_tree_00..10.res!
		mm.mesh = tmesh
		mm.instance_count = xforms.size()
		for i in range(xforms.size()):
			mm.set_instance_transform(i, xforms[i] as Transform3D)
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "USTCTreeCanopy_P%02d" % p_idx
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = 780.0
		_vista_root.add_child(mmi)
		_total_tree_count += xforms.size()


func _tree_pt_excluded(x: float, z: float, rects: Array[Rect2]) -> bool:
	return _tree_pt_in_rects(x, z, rects)


func _tree_pt_in_rects(x: float, z: float, rects: Array[Rect2]) -> bool:
	var p := Vector2(x, z)
	for r in rects:
		if r.has_point(p):
			return true
	return false


func _is_on_road_lane(x: float, z: float) -> bool:
	# Keep main asphalt carriageways clear while permitting shoulder avenue trees!
	if absf(z - (-11.5)) <= 3.9 and x >= -84.0 and x <= 128.0:
		return true
	if absf(z - 93.0) <= 3.6 and x >= -84.0 and x <= 160.0:
		return true
	if absf(x - 75.3) <= 3.9 and z >= -160.0 and z <= 220.0:
		return true
	if absf(x - (-77.6)) <= 3.9 and z >= -95.0 and z <= 155.0:
		return true
	if absf(x) <= 4.3 and z <= -86.0 and z >= -245.0:
		return true # 樱花大道 central walkway clear (cherries stand at x ≈ ±6.2m!)
	if absf(z - (-93.8)) <= 3.9 and x >= -130.0 and x <= 150.0:
		return true # 瀚海路
	if absf(z - 44.5) <= 4.1 and x >= -210.0 and x <= -76.0:
		return true # 中直路
	return false


func _place_tree(
	tree_id: String,
	scene_key: String,
	base_pos: Vector3,
	tree_scale: Vector3,
	whitewash_band: bool,
	is_destructible: bool,
	green_sakura_variant: bool = false,
	explicit_yaw: float = -999.0
) -> void:
	var root := Node3D.new()
	root.name = tree_id
	root.position = base_pos
	root.rotation.y = explicit_yaw if explicit_yaw > -900.0 else _rng.randf_range(0.0, TAU)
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
		"cedar_tree", "ustc_tree_09":
			return 0.40
		"plane_tree", "ustc_tree_03", "ustc_tree_04", "ustc_tree_05", "ustc_tree_06", "ustc_tree_07", "ustc_tree_08", "ustc_tree_10":
			return 0.34
		_:
			return 0.28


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
# Public Damage, Network Sync, Explosion & Reset API
# ---------------------------------------------------------------------------
func damage_tree(
	tree_id: String,
	damage: float,
	hit_pos: Vector3,
	hit_dir: Vector3,
	attacker_id: String = "",
	attacker_name: String = "",
	attacker_node: Variant = null,
	from_network: bool = false,
	silent_replay: bool = false
) -> bool:
	if not _trees.has(tree_id):
		return false
	var tree: Dictionary = _trees[tree_id]
	if not bool(tree["alive"]):
		return false

	tree["hp"] = float(tree["hp"]) - damage
	if not silent_replay:
		var ge := _events()
		if ge != null:
			ge.block_damaged.emit("campus_trees", hit_pos, damage, "wood")

	if float(tree["hp"]) <= 0.0:
		if not from_network and not silent_replay and _is_multiplayer():
			var nm := _net()
			if nm != null and nm.has_method("broadcast_tree_fell"):
				nm.call("broadcast_tree_fell", tree_id, hit_dir, attacker_id, attacker_name)
		_fell_tree(tree, hit_dir, attacker_id, attacker_name, _safe_node3d(attacker_node), silent_replay)
		return true
	return false


## Direct RPC / late-join replay handler (NEVER re-broadcasts!).
func apply_network_tree_fell(
	tree_id: String,
	hit_dir: Vector3,
	attacker_id: String = "",
	attacker_name: String = "",
	silent_replay: bool = false
) -> bool:
	if not _trees.has(tree_id):
		return false
	var tree: Dictionary = _trees[tree_id]
	if not bool(tree["alive"]):
		return false
	tree["hp"] = 0.0
	_fell_tree(tree, hit_dir, attacker_id, attacker_name, null, silent_replay)
	return true


func apply_explosion(
	center: Vector3,
	radius: float,
	max_damage: float,
	attacker_id: String = "",
	attacker_name: String = "",
	attacker_node: Variant = null,
	from_network: bool = false,
	silent_replay: bool = false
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
		if damage_tree(tid, max_damage * falloff, trunk_mid, out_dir.normalized(), attacker_id, attacker_name, safe_att, from_network, silent_replay):
			felled += 1
	return felled


func _fell_tree(
	tree: Dictionary,
	hit_dir: Vector3,
	attacker_id: String,
	attacker_name: String,
	attacker_node: Variant,
	silent_replay: bool = false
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

	# Late-join silent replay: leave clean splintered stump immediately with zero falling RigidBody3D / audio!
	if silent_replay:
		return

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

	var trunk_h: float = 9.2 if (scene_key == "cedar_tree" or scene_key == "ustc_tree_09") else (7.6 if (scene_key == "plane_tree" or scene_key.begins_with("ustc_tree_0") and scene_key > "ustc_tree_02" or scene_key == "ustc_tree_10") else 5.8)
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
		"can_damage": true,
		"ground_hits": 0,
		"hit_victims": {},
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
		# Track ground landings -> permanently disarm once fallen trunk bounces on ground twice!
		if other_node is StaticBody3D:
			var gh: int = int(entry.get("ground_hits", 0)) + 1
			entry["ground_hits"] = gh
			if gh >= 2:
				entry["can_damage"] = false
		return

	if not bool(entry.get("can_damage", false)):
		return
	var age: float = float(entry.get("age", 0.0))
	if age > TREE_CRUSH_ACTIVE_WINDOW:
		entry["can_damage"] = false
		return

	# Strict velocity-only check: compute trunk's OWN point velocity at impact height (NEVER player running speed!)
	var victim_center: Vector3 = victim.global_position + Vector3(0.0, 0.9, 0.0)
	var r_vec: Vector3 = victim_center - rb.global_position
	var r_len: float = r_vec.length()
	var to_victim: Vector3 = (r_vec / r_len) if r_len > 0.001 else Vector3.DOWN
	var r_clamped: Vector3 = to_victim * minf(r_len, 4.5)

	var cur_pt_vel: Vector3 = rb.linear_velocity + rb.angular_velocity.cross(r_clamped)
	var prev_lin: Vector3 = entry.get("prev_velocity", rb.linear_velocity)
	var prev_ang: Vector3 = entry.get("prev_angular", rb.angular_velocity)
	var prev_pt_vel: Vector3 = prev_lin + prev_ang.cross(r_clamped)

	var own_speed: float = maxf(cur_pt_vel.length(), prev_pt_vel.length())
	if own_speed < TREE_CRUSH_MIN_OWN_SPEED:
		return
	var impact_speed: float = maxf(cur_pt_vel.dot(to_victim), prev_pt_vel.dot(to_victim))
	if impact_speed < TREE_CRUSH_MIN_IMPACT_SPEED:
		return

	# Max 1 crush hit per felled tree per victim
	var vid: int = victim.get_instance_id()
	var hit_victims: Dictionary = entry.get("hit_victims", {})
	if hit_victims.has(vid):
		return
	var now: float = Time.get_ticks_msec() * 0.001
	if _victim_crush_times.has(vid) and (now - float(_victim_crush_times[vid])) < CRUSH_COOLDOWN_SEC:
		return
	hit_victims[vid] = true
	_victim_crush_times[vid] = now

	var dmg: float = clampf(impact_speed * 8.5, CRUSH_MIN_DAMAGE, CRUSH_MAX_DAMAGE)
	var contact_pos: Vector3 = victim.global_position + Vector3(0.0, 1.0, 0.0)
	var best_vel: Vector3 = prev_pt_vel if prev_pt_vel.length_squared() >= cur_pt_vel.length_squared() else cur_pt_vel
	var impulse: Vector3 = (best_vel.normalized() if best_vel.length_squared() > 0.001 else to_victim) * 11.0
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

	if _is_multiplayer():
		var nm := _net()
		var victim_actor_id: String = str(victim.get("actor_id")) if victim.get("actor_id") != null else ""
		var local_actor_id: String = str(nm.call("get_local_actor_id")) if nm != null else ""
		var is_local_player: bool = (victim_actor_id != "" and victim_actor_id == local_actor_id)
		var is_host_ai_bot: bool = (_is_host() and victim_actor_id != "" and not victim_actor_id.begins_with("peer_"))
		if (is_local_player or is_host_ai_bot) and nm != null and nm.has_method("request_debris_crush"):
			nm.call("request_debris_crush", victim_actor_id, dmg, att_id, att_name, contact_pos, impulse)
			var ge_mp := _events()
			if ge_mp != null:
				ge_mp.sfx_requested.emit("debris_crush", contact_pos, 2.0, 0.85)
		return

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

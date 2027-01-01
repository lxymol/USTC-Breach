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
const TREE_CRUSH_MIN_OWN_SPEED: float = 4.6
const TREE_CRUSH_MIN_IMPACT_SPEED: float = 4.2
const TREE_CRUSH_ACTIVE_WINDOW: float = 2.4
const CRUSH_MIN_DAMAGE: float = 14.0
const CRUSH_MAX_DAMAGE: float = 58.0
const CRUSH_COOLDOWN_SEC: float = 0.45

var _trees: Dictionary = {}             # tree_id -> Dictionary
var _tree_order: Array[String] = []
var _batched_tree_groups: Dictionary = {} # species -> {mmi, body, owner_to_idx, idx_to_owner, orig_xforms, trees}
var _batched_id_lookup: Dictionary = {}   # "mm_<species>_<idx>" -> {species, idx}
var _spawned_stumps: Array[Node3D] = []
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
					rb.sleeping = true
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
# Photorealistic Summer USTC Corridor Forest & Boulevard Canopy!
#   - Uses #227 AssetLibrary.get_summer_tree_mesh(...) (platanus, camphor, cedar, cherry_summer, willow)
#   - Strictly culls ~1,200+ far unseen trees outside our L-shaped corridor (+18m foliage rim)
#   - Tier A (~90 active combat-zone trees): individual destructible Jolt toppling trees (deterministic IDs!)
#   - Tier B (corridor avenues, 樱花大道, 眼镜湖, 中直路): 5 ultra-fast GPU MultiMeshInstance3D layers!
#   - Plus 68 floating emerald summer lotus pads (荷叶) & pink-white lotus blossoms (荷花) on 眼镜湖!
# ---------------------------------------------------------------------------
func _populate_authentic_ustc_trees() -> void:
	var al := _assets()
	var manifest: Dictionary = al.call("load_ustc_nature_manifest") if (al != null and al.has_method("load_ustc_nature_manifest")) else {}
	var manifest_trees: Array = manifest.get("trees", []) as Array

	# Always guarantee the iconic twin Old Library front Himalayan Cedars (雪松) at (-15, 114) & (+17, 114)!
	_place_tree("cedar_lib_west", "cedar", Vector3(-15.0, 0.0, 114.0), Vector3(1.08, 1.16, 1.08), false, true, false, 0.4)
	_place_tree("cedar_lib_east", "cedar", Vector3(17.0, 0.0, 114.0), Vector3(1.08, 1.16, 1.08), false, true, false, 2.1)

	# Track every placed tree XZ coordinate for strict >= 2.8m trunk-to-trunk spacing (zero double-spawned / clipping trunks!)
	var placed_tree_pts: Array[Vector2] = [Vector2(-15.0, 114.0), Vector2(17.0, 114.0)]

	# Complete exclusion zones for all 4 hero buildings (+1.6m wall clearance), imported corridor buildings, H2O Pond,
	# 1958 Café, plaza monuments, scientist busts, planters, pergolas, guardhouse, and portals!
	var excl_rects: Array[Rect2] = [
		Rect2(-63.2, -80.2, 127.4, 22.0),  # 一教 Main Spine (+2.4m north buffer!)
		Rect2(-17.4, -59.6, 35.4, 11.6),   # 一教 South Portico & Steps
		Rect2(-63.2, -59.6, 23.0, 37.4),   # 一教 West Wing & Pavilion
		Rect2(41.0, -59.6, 22.8, 38.4),    # 一教 East Wing & Pavilion
		Rect2(-57.4, 117.6, 120.6, 35.0),  # 老图书馆
		Rect2(-58.0, 150.5, 124.0, 38.0),  # 新图书馆 6F Crown
		Rect2(81.0, 3.2, 43.2, 37.6),      # 水上报告厅 + Pond water
		Rect2(86.2, 48.6, 20.2, 51.8),     # 少年班学院 Main Footprint
		Rect2(76.8, 66.2, 12.2, 13.4),     # 少年班学院 Grand Granite Staircase & Apron
		Rect2(104.2, 46.2, 81.0, 65.5),    # 第二教学楼 (shifted east +3.8m)
		Rect2(18.0, -231.5, 72.5, 44.5),   # 专家楼 (FullUSTC_bldg_270537516)
		Rect2(35.6, -169.8, 14.2, 13.0),   # 一鉴亭 Pavilion Island
		Rect2(-55.6, -3.2, 22.4, 17.6),    # 1958 咖啡馆 + wooden patio
		Rect2(-10.8, -7.8, 21.6, 13.2),    # 郭沫若像 terrace
		Rect2(-3.4, 9.8, 6.8, 21.0),       # 倒影水池
		Rect2(-3.6, 37.6, 6.8, 21.4),      # 中轴北花坛
		Rect2(-6.8, 63.6, 14.6, 9.0),      # 中轴南花坛
		Rect2(-9.2, 73.4, 19.2, 19.2),     # 国旗台 terrace
		Rect2(-4.4, 107.0, 9.8, 9.8),      # 老图书馆北门圆形花坛
		Rect2(-17.8, 111.2, 5.6, 5.6),     # Avoid duplicating West Library Cedar
		Rect2(14.2, 111.2, 5.6, 5.6),      # Avoid duplicating East Library Cedar
		Rect2(-10.0, -18.0, 20.0, 10.0),   # Central 勤奋路 portico vista
		Rect2(-62.2, 44.8, 8.4, 6.4),      # West Lawn Rest Pergola
		Rect2(54.8, 41.8, 8.4, 6.4),       # East Lawn Rest Pergola
		Rect2(47.8, 7.0, 8.4, 8.0),        # 校风纪念碑
		Rect2(-53.4, 32.2, 7.0, 7.0),      # 华罗庚像 pad
		Rect2(-52.7, 63.4, 7.0, 7.0),      # 郭永怀像 pad
		Rect2(50.2, 57.6, 7.0, 7.0),       # 钱临照像 pad
		Rect2(-47.0, 19.5, 10.0, 3.0),     # West-North Garden Wall
		Rect2(39.0, 19.5, 10.0, 3.0),      # East-North Garden Wall
		Rect2(-47.0, 48.5, 10.0, 3.0),     # West-South Garden Wall
		Rect2(39.0, 48.5, 10.0, 3.0),      # East-South Garden Wall
		Rect2(-202.0, 16.8, 7.4, 5.8),     # West Gate Guardhouse
		Rect2(-193.2, 39.2, 10.4, 10.4),   # 3D I❤科大 monument pad
		Rect2(-212.5, 20.5, 15.0, 17.0),   # West Gate portal clearance
		Rect2(-12.5, -248.5, 23.0, 15.0),  # Old North Gate portal clearance
	]

	# Key streetscape prop positions (lamps, benches, signs, signposts, lanterns) to keep >= 2.2m clear of tree trunks!
	var prop_excl_pts: Array[Vector2] = [
		Vector2(70.5, 12.0), Vector2(70.5, 62.0), Vector2(18.0, -7.2), Vector2(-22.0, 88.5), Vector2(-72.2, 28.5),
		Vector2(68.5, -6.5), Vector2(-26.5, 16.0), Vector2(32.5, 87.5),
		Vector2(-27.0, -4.5), Vector2(29.0, -4.5), Vector2(-29.2, 48.0), Vector2(35.0, 48.0), Vector2(-64.0, 74.0), Vector2(64.0, 74.0),
		Vector2(-5.0, -108.0), Vector2(5.0, -214.0), Vector2(5.1, -154.0),
		Vector2(-164.0, 39.2), Vector2(-104.0, 49.4), Vector2(-174.5, 49.8), Vector2(-136.0, 37.6),
		# Cherry Ave lamps & benches
		Vector2(-4.85, -106.0), Vector2(4.85, -106.0), Vector2(-4.85, -134.0), Vector2(4.85, -134.0),
		Vector2(-4.85, -162.0), Vector2(4.85, -162.0), Vector2(-4.85, -190.0), Vector2(4.85, -190.0),
		Vector2(-4.85, -218.0), Vector2(4.85, -218.0),
		Vector2(-4.95, -120.0), Vector2(4.95, -148.0), Vector2(-4.95, -176.0), Vector2(4.95, -204.0),
		# 中直路 lamps & benches
		Vector2(-162.0, 39.0), Vector2(-162.0, 49.4), Vector2(-142.0, 39.0), Vector2(-142.0, 49.4),
		Vector2(-122.0, 39.0), Vector2(-122.0, 49.4), Vector2(-102.0, 39.0), Vector2(-102.0, 49.4),
		Vector2(-84.0, 39.0), Vector2(-84.0, 49.4),
		Vector2(-152.0, 38.8), Vector2(-132.0, 49.6), Vector2(-112.0, 38.8), Vector2(-92.0, 49.6),
		# Glasses Lake stone benches & lanterns
		Vector2(12.2, -174.0), Vector2(24.0, -186.2), Vector2(16.0, -118.2), Vector2(-12.2, -168.0), Vector2(-22.0, -109.5),
		Vector2(11.5, -177.5), Vector2(30.0, -187.0), Vector2(66.2, -160.0), Vector2(66.2, -138.0),
		Vector2(11.5, -122.0), Vector2(-11.5, -173.5), Vector2(-11.5, -118.0),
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

	# 5 photorealistic summer species MultiMesh batches for all non-destructible corridor trees!
	var species_xforms: Dictionary = {
		"platanus": [] as Array[Transform3D],
		"camphor": [] as Array[Transform3D],
		"cedar": [] as Array[Transform3D],
		"cherry_summer": [] as Array[Transform3D],
		"willow": [] as Array[Transform3D],
	}
	var destructible_cap: int = 92
	var destructible_placed: int = 0

	for idx in range(manifest_trees.size()):
		var td: Dictionary = manifest_trees[idx]
		var tx: float = float(td.get("x", 0.0))
		var tz: float = float(td.get("z", 0.0))
		# Outer-campus memory diet: cull ~1,200+ far unseen trees outside L-shaped corridor + 18m rim!
		if not _is_in_summer_corridor(tx, tz, 18.0):
			continue
		if _tree_pt_excluded(tx, tz, excl_rects) or _is_in_glasses_lake_water(tx, tz):
			continue
		if _is_on_road_lane(tx, tz):
			continue
		if _is_near_points(tx, tz, prop_excl_pts, 2.2) or _is_near_points(tx, tz, placed_tree_pts, 2.8):
			continue

		var proto: int = clampi(int(td.get("p", 3)), 0, 10)
		var ry: float = float(td.get("ry", 0.0))
		var species: String = _pick_summer_species(tx, tz, proto, idx)
		var s_base: float = clampf((float(td.get("sx", 1.0)) + float(td.get("sy", 1.0))) * 0.5, 0.80, 1.24)
		var sx: float = s_base * _rng.randf_range(0.94, 1.06)
		var sy: float = s_base * _rng.randf_range(0.94, 1.12)
		if species == "cedar":
			sy = clampf(sy * 1.06, 0.90, 1.22)
		elif species == "platanus":
			sx = clampf(sx * 1.04, 0.88, 1.24)
			sy = clampf(sy * 1.04, 0.90, 1.22)

		# Snap curb-straddling trunks cleanly inside raised lawn (Y=0.55) or outside curb (Y=0.0) so ZERO trunks slice granite curbs!
		var resolved_p: Vector3 = _resolve_tree_lawn_curb_pos(tx, tz, raised_plaza_lawns, yj_forecourt_lawns)
		tx = resolved_p.x
		var base_y: float = resolved_p.y
		tz = resolved_p.z

		var in_combat_core: bool = (tx >= -78.0 and tx <= 122.0 and tz >= -82.0 and tz <= 146.0)
		# Keep the Water Auditorium South bridge crosswalk (Z=32.0) 100% clear of overhanging roadside branches!
		if absf(tx - 69.25) < 1.5 and absf(tz - 34.0) < 2.0:
			tz = 37.8
			ry += 1.25
		placed_tree_pts.append(Vector2(tx, tz))
		if in_combat_core and destructible_placed < destructible_cap:
			_place_tree("ustc_m_%03d" % idx, species, Vector3(tx, base_y, tz), Vector3(sx, sy, sx), false, true, false, ry)
			destructible_placed += 1
		else:
			var basis := Basis(Vector3.UP, ry).scaled(Vector3(sx, sy, sx))
			(species_xforms[species] as Array).append(Transform3D(basis, Vector3(tx, base_y, tz)))

	# Curated Corridor Guarantees (all verified against excl_rects, lake water, props & >= 2.8m trunk spacing!):
	# 1. Lush weeping willows strictly on verified dry shoreline banks framing Glasses Lake & crimson 一鉴亭!
	var willow_spots: Array[Vector3] = [
		Vector3(-12.5, 0.0, -177.5), Vector3(14.5, 0.0, -178.5), Vector3(28.0, 0.0, -188.0),
		Vector3(66.8, 0.0, -166.0), Vector3(66.8, 0.0, -144.0), Vector3(54.0, 0.0, -114.0),
		Vector3(17.0, 0.0, -115.0), Vector3(-14.5, 0.0, -112.0), Vector3(46.0, 0.0, -188.5),
	]
	for wi in range(willow_spots.size()):
		var wp: Vector3 = willow_spots[wi]
		if _tree_pt_excluded(wp.x, wp.z, excl_rects) or _is_in_glasses_lake_water(wp.x, wp.z):
			continue
		if _is_near_points(wp.x, wp.z, prop_excl_pts, 2.2) or _is_near_points(wp.x, wp.z, placed_tree_pts, 2.8):
			continue
		placed_tree_pts.append(Vector2(wp.x, wp.z))
		var wb := Basis(Vector3.UP, float(wi) * 1.15).scaled(Vector3.ONE * _rng.randf_range(0.95, 1.22))
		(species_xforms["willow"] as Array).append(Transform3D(wb, wp))

	# 2. Towering summer French Sycamores (法国梧桐) & Camphors shading 中直路 (set cleanly outside curb lamps/benches!)
	for zx_i in range(7):
		var bx: float = -168.0 + float(zx_i) * 14.0
		for side in [-1.0, 1.0]:
			var bz: float = 44.2 + side * 7.4
			if _tree_pt_excluded(bx, bz, excl_rects) or _is_near_points(bx, bz, prop_excl_pts, 2.2) or _is_near_points(bx, bz, placed_tree_pts, 2.8):
				continue
			placed_tree_pts.append(Vector2(bx, bz))
			var sp_k: String = "platanus" if (zx_i % 2 == 0) else "camphor"
			var sc: float = _rng.randf_range(0.96, 1.18)
			var bb := Basis(Vector3.UP, float(zx_i) * 1.7 + side).scaled(Vector3(sc, sc * 1.04, sc))
			(species_xforms[sp_k] as Array).append(Transform3D(bb, Vector3(bx, 0.0, bz)))

	# 3. Lush summer-emerald Cherry Avenue (樱花大道) arching from 一教 North toward 老北门 (strictly spaced from manifest trees & props!)
	for ci in range(9):
		var cz: float = -98.0 - float(ci) * 15.0
		for side in [-1.0, 1.0]:
			var cx: float = side * 7.15
			if _tree_pt_excluded(cx, cz, excl_rects) or _is_in_glasses_lake_water(cx, cz) or _is_near_points(cx, cz, prop_excl_pts, 2.2) or _is_near_points(cx, cz, placed_tree_pts, 2.8):
				continue
			placed_tree_pts.append(Vector2(cx, cz))
			var sc: float = _rng.randf_range(0.95, 1.15)
			var cb := Basis(Vector3.UP, float(ci) * 1.4 + side).scaled(Vector3(sc, sc, sc))
			(species_xforms["cherry_summer"] as Array).append(Transform3D(cb, Vector3(cx, 0.0, cz)))

	# Build 5 ultra-fast GPU-instanced photorealistic summer tree MultiMesh layers + 100% Jolt trunk physics!
	for sp_name in species_xforms.keys():
		var sp_str: String = str(sp_name)
		var xforms: Array = species_xforms[sp_name]
		if xforms.is_empty():
			continue
		var tmesh: Mesh = al.call("get_summer_tree_mesh", sp_str) if (al != null and al.has_method("get_summer_tree_mesh")) else null
		if tmesh == null:
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = false
		mm.mesh = tmesh
		mm.instance_count = xforms.size()
		var orig_xforms: Array[Transform3D] = []
		orig_xforms.resize(xforms.size())
		for i in range(xforms.size()):
			var xf: Transform3D = xforms[i] as Transform3D
			mm.set_instance_transform(i, xf)
			orig_xforms[i] = xf
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "SummerUSTCTrees_%s" % sp_str
		mmi.multimesh = mm
		# Real dappled summer leaf shadows across avenues & plaza (< 5 batched draw calls total!)
		# NEVER set visibility_range_end on wide MultiMeshes (Godot culls the ENTIRE batch when camera leaves AABB center!)
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mmi.visibility_range_end = 0.0
		mmi.ignore_occlusion_culling = true
		_apply_multimesh_world_aabb(mmi, orig_xforms, 18.0)
		_vista_root.add_child(mmi)
		_total_tree_count += xforms.size()

		# Wire EVERY corridor MultiMesh tree to an unscaled CylinderShape3D shape_owner on LAYER_DESTRUCTIBLE!
		var batch_body := StaticBody3D.new()
		batch_body.name = "BatchedTreeBody_%s" % sp_str
		batch_body.collision_layer = GameConfigScript.LAYER_DESTRUCTIBLE
		batch_body.collision_mask = 0
		batch_body.set_meta("batched_tree_species", sp_str)
		batch_body.set_meta("material_key", "wood")
		_playable_root.add_child(batch_body)

		var owner_to_idx: Dictionary = {}
		var idx_to_owner := PackedInt32Array()
		idx_to_owner.resize(xforms.size())
		var b_trees: Array[Dictionary] = []
		var base_trunk_r: float = _get_trunk_radius(sp_str)
		var base_max_hp: float = float(GameConfigScript.DESTRUCTION.get("tree_trunk_hp", 90.0))
		if sp_str == "cedar" or sp_str == "cedar_tree":
			base_max_hp *= 1.35

		for i in range(xforms.size()):
			var xf: Transform3D = orig_xforms[i]
			var pos: Vector3 = xf.origin
			var sx: float = maxf(xf.basis.x.length(), 0.5)
			var sy: float = maxf(xf.basis.y.length(), 0.5)
			var yaw: float = xf.basis.orthonormalized().get_euler().y
			var trunk_r: float = base_trunk_r * sx

			var oid: int = batch_body.create_shape_owner(batch_body)
			var cyl := CylinderShape3D.new()
			cyl.radius = clampf(trunk_r * 1.25, 0.28, 0.65)
			cyl.height = 4.2
			batch_body.shape_owner_add_shape(oid, cyl)
			# Unscaled (Basis.IDENTITY) shape_owner transform for Jolt stability
			batch_body.shape_owner_set_transform(oid, Transform3D(Basis.IDENTITY, pos + Vector3(0.0, 2.1, 0.0)))

			owner_to_idx[oid] = i
			idx_to_owner[i] = oid
			var tid: String = "mm_%s_%d" % [sp_str, i]
			b_trees.append({
				"id": tid,
				"species": sp_str,
				"idx": i,
				"owner_id": oid,
				"base_pos": pos,
				"yaw": yaw,
				"scale": Vector3(sx, sy, sx),
				"trunk_radius": trunk_r,
				"hp": base_max_hp,
				"max_hp": base_max_hp,
				"alive": true,
			})
			_batched_id_lookup[tid] = {"species": sp_str, "idx": i}
			_playable_tree_count += 1

		_batched_tree_groups[sp_str] = {
			"mmi": mmi,
			"body": batch_body,
			"owner_to_idx": owner_to_idx,
			"idx_to_owner": idx_to_owner,
			"orig_xforms": orig_xforms,
			"trees": b_trees,
		}

	# 4. Floating Summer Notched Emerald Lotus Pads (荷叶) & Multi-Petal Cupped Blooms (荷花) across 眼镜湖!
	_build_glasses_lake_summer_lotus()

	# 5. Zero-Shadow Perimeter Summer Treeline Belt (~96 GPU-instanced trees) hiding outer culled pads!
	_build_outer_perimeter_treeline_belt()


## Lush zero-shadow GPU-instanced perimeter summer treeline belt strictly outside our L-shaped corridor airwalls,
## seamlessly disguising culled outer residential/dorm footprint pads into the 360° panoramic skyline ring!
func _build_outer_perimeter_treeline_belt() -> void:
	var al := _assets()
	if al == null or not al.has_method("get_summer_tree_mesh"):
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 19580799
	var belt_xforms: Dictionary = {
		"platanus": [] as Array[Transform3D],
		"camphor": [] as Array[Transform3D],
		"cedar": [] as Array[Transform3D],
	}
	# Dense outer forest zones strictly OUTSIDE corridor airwalls & clear of 二教/食堂/专家楼!
	var zones: Array[Dictionary] = [
		# NE behind 水上报告厅 & 一教 (top-right of aerial panorama — hides all culled East apartment pads!)
		{"rect": Rect2(98.0, -210.0, 138.0, 122.0), "count": 32},
		{"rect": Rect2(142.0, -82.0, 102.0, 122.0), "count": 22},
		# Far-East behind 二教 & 食堂
		{"rect": Rect2(186.0, 48.0, 62.0, 155.0), "count": 14},
		# Far-NW outside 西大门 / West of 樱花大道
		{"rect": Rect2(-236.0, -224.0, 138.0, 158.0), "count": 24},
		# SW South of 中直路
		{"rect": Rect2(-232.0, 96.0, 134.0, 125.0), "count": 18},
		# South behind 新图书馆
		{"rect": Rect2(-110.0, 194.0, 220.0, 52.0), "count": 14},
	]
	var sp_cycle: Array[String] = ["platanus", "camphor", "cedar", "camphor", "platanus"]
	var total_belt: int = 0
	for zspec in zones:
		var r: Rect2 = zspec["rect"] as Rect2
		var cnt: int = int(zspec["count"])
		for i in range(cnt):
			var tx: float = rng.randf_range(r.position.x, r.end.x)
			var tz: float = rng.randf_range(r.position.y, r.end.y)
			# Keep clear of 专家楼 (59.4,-211), 高科技北一座 (-155,-59), 北二座 (-61,-195)
			if Vector2(tx - 59.4, tz - (-211.0)).length() < 42.0:
				continue
			if Vector2(tx - (-154.8), tz - (-59.2)).length() < 40.0:
				continue
			var sp: String = sp_cycle[(total_belt + i) % sp_cycle.size()]
			var sc: float = rng.randf_range(1.12, 1.48)
			var b := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(sc, sc * rng.randf_range(0.96, 1.15), sc))
			(belt_xforms[sp] as Array).append(Transform3D(b, Vector3(tx, 0.05, tz)))
			total_belt += 1

	for sp_name in belt_xforms.keys():
		var xforms: Array = belt_xforms[sp_name]
		if xforms.is_empty():
			continue
		var tmesh: Mesh = al.call("get_summer_tree_mesh", str(sp_name)) as Mesh
		if tmesh == null:
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = false
		mm.mesh = tmesh
		mm.instance_count = xforms.size()
		for i in range(xforms.size()):
			mm.set_instance_transform(i, xforms[i] as Transform3D)
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "OuterPerimeterForest_%s" % str(sp_name)
		mmi.multimesh = mm
		# Zero shadow rasterization cost for outer horizon forest belt!
		# Keep visibility_range_end = 0.0 + exact custom_aabb so outer treeline NEVER vanishes at corridor corners!
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = 0.0
		mmi.ignore_occlusion_culling = true
		_apply_multimesh_world_aabb(mmi, xforms, 22.0)
		_vista_root.add_child(mmi)
		_total_tree_count += xforms.size()


func _is_in_summer_corridor(x: float, z: float, margin: float = 18.0) -> bool:
	# Central Hero Core: X[-88..+138], Z[-82..+164]
	if x >= -88.0 - margin and x <= 138.0 + margin and z >= -82.0 - margin and z <= 164.0 + margin:
		return true
	# North Approach (老北门 -> 樱花大道 -> 眼镜湖 -> 一教): X[-92..+88], Z[-252..-75]
	if x >= -92.0 - margin and x <= 88.0 + margin and z >= -252.0 - margin and z <= -75.0 + margin:
		return true
	# West Approach (东区西大门 -> 中直路 -> 1958 Café): X[-216..-72], Z[-52..+88]
	if x >= -216.0 - margin and x <= -72.0 + margin and z >= -52.0 - margin and z <= 88.0 + margin:
		return true
	return false


func _pick_summer_species(x: float, z: float, proto: int, idx: int) -> String:
	# 眼镜湖 shore -> graceful weeping willows!
	if x >= -26.0 and x <= 68.0 and z >= -192.0 and z <= -118.0 and absf(x) > 9.0:
		return "willow" if (idx % 3 != 0) else "camphor"
	# 樱花大道 corridor -> lush emerald summer cherry canopy!
	if absf(x) <= 17.0 and z <= -82.0 and z >= -238.0:
		return "cherry_summer"
	# Manifest conifer / cedar spots flanking Guo Moruo Plaza, 一教 & 老图书馆
	if proto == 9 or proto == 2:
		return "cedar"
	# Iconic plaza flanks & road avenues -> French Sycamore (platanus) & Camphor (camphor)!
	if absf(z - 44.5) <= 14.0 and x < -70.0:
		return "platanus" if (idx % 2 == 0) else "camphor"
	if absf(x - 75.3) <= 14.0 or absf(x - (-77.6)) <= 14.0 or absf(z - (-11.5)) <= 12.0 or absf(z - 93.0) <= 12.0:
		return "platanus" if (idx % 3 != 2) else "camphor"
	# General courtyard & lawn trees: rich summer blend of camphor, platanus, and stately cedar accents
	var m: int = idx % 5
	if m == 0:
		return "cedar"
	if m == 1 or m == 3:
		return "platanus"
	return "camphor"


func _build_glasses_lake_summer_lotus() -> void:
	# Floating July emerald lotus pads (荷叶) & delicate pink-white lotus blossoms (荷花) across 眼镜湖 around 一鉴亭!
	var pad_xforms: Array[Transform3D] = []
	var bloom_xforms: Array[Transform3D] = []
	var lrng := RandomNumberGenerator.new()
	lrng.seed = 19580715
	# Curated water cluster centers verified strictly INSIDE East & West water basins of Glasses Lake (water Y = +0.145m!)
	var cluster_centers: Array[Vector2] = [
		Vector2(28.5, -155.0), Vector2(35.0, -148.0), Vector2(48.0, -151.0),
		Vector2(26.0, -164.0), Vector2(36.0, -176.0), Vector2(54.5, -156.0),
		Vector2(43.0, -145.0), Vector2(22.0, -152.0), Vector2(-42.0, -146.0),
		Vector2(-36.0, -134.0), Vector2(-48.0, -140.0),
	]
	for cc in cluster_centers:
		for k in range(8):
			var ang: float = lrng.randf_range(0.0, TAU)
			var dist: float = lrng.randf_range(0.5, 4.6)
			var px: float = cc.x + cos(ang) * dist
			var pz: float = cc.y + sin(ang) * dist
			# Keep clear of central Cherry Avenue bridge & 一鉴亭 pavilion island (R=7.2m around (42.6,-163.2))
			if absf(px) < 7.5 or Vector2(px - 42.6, pz - (-163.2)).length() < 7.2:
				continue
			var s_pad: float = lrng.randf_range(0.42, 0.74)
			var pb := Basis(Vector3.UP, lrng.randf_range(0.0, TAU)).scaled(Vector3(s_pad, 1.0, s_pad))
			pad_xforms.append(Transform3D(pb, Vector3(px, 0.168, pz)))
			if k % 3 == 0:
				var sb: float = lrng.randf_range(0.30, 0.44)
				var bb := Basis(Vector3.UP, lrng.randf_range(0.0, TAU)).scaled(Vector3(sb, sb * 1.12, sb))
				bloom_xforms.append(Transform3D(bb, Vector3(px + lrng.randf_range(-0.10, 0.10), 0.186, pz + lrng.randf_range(-0.10, 0.10))))

	if not pad_xforms.is_empty():
		var pad_mesh: ArrayMesh = create_summer_lotus_pad_mesh()
		var pmm := MultiMesh.new()
		pmm.transform_format = MultiMesh.TRANSFORM_3D
		pmm.mesh = pad_mesh
		pmm.instance_count = pad_xforms.size()
		for i in range(pad_xforms.size()):
			pmm.set_instance_transform(i, pad_xforms[i])
		var pmmi := MultiMeshInstance3D.new()
		pmmi.name = "GlassesLakeLotusPads"
		pmmi.multimesh = pmm
		pmmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pmmi.visibility_range_end = 0.0
		pmmi.ignore_occlusion_culling = true
		_apply_multimesh_world_aabb(pmmi, pad_xforms, 4.0)
		_vista_root.add_child(pmmi)

	if not bloom_xforms.is_empty():
		var bloom_mesh: ArrayMesh = create_summer_lotus_bloom_mesh()
		var bmm := MultiMesh.new()
		bmm.transform_format = MultiMesh.TRANSFORM_3D
		bmm.mesh = bloom_mesh
		bmm.instance_count = bloom_xforms.size()
		for i in range(bloom_xforms.size()):
			bmm.set_instance_transform(i, bloom_xforms[i])
		var bmmi := MultiMeshInstance3D.new()
		bmmi.name = "GlassesLakeLotusBlooms"
		bmmi.multimesh = bmm
		bmmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bmmi.visibility_range_end = 0.0
		bmmi.ignore_occlusion_culling = true
		_apply_multimesh_world_aabb(bmmi, bloom_xforms, 4.0)
		_vista_root.add_child(bmmi)


## Computes a rock-solid enclosing custom_aabb for any MultiMeshInstance3D so frustum/occlusion culling
## NEVER drops corridor or perimeter trees when walking across the map or after felling individual instances!
func _apply_multimesh_world_aabb(mmi: MultiMeshInstance3D, xforms: Array, pad: float = 16.0) -> void:
	if mmi == null or mmi.multimesh == null or xforms.is_empty():
		return
	var mesh_aabb := AABB(Vector3(-4.0, 0.0, -4.0), Vector3(8.0, 14.0, 8.0))
	if mmi.multimesh.mesh != null:
		mesh_aabb = mmi.multimesh.mesh.get_aabb()
	var total := AABB()
	var has_any: bool = false
	for xf_v in xforms:
		if not (xf_v is Transform3D):
			continue
		var xf: Transform3D = xf_v as Transform3D
		var inst_aabb: AABB = xf * mesh_aabb
		if not has_any:
			total = inst_aabb
			has_any = true
		else:
			total = total.merge(inst_aabb)
	if has_any:
		var padded := total.grow(pad)
		mmi.custom_aabb = padded
		mmi.extra_cull_margin = pad
		mmi.multimesh.custom_aabb = padded


## Builds a botanical notched, slightly cupped deep-emerald radial-veined summer lotus pad (荷叶) ArrayMesh!
## Unit radius ~1.0m, 1 single surface with vertex-colored radial leaf veins (zero textures needed, 1 MultiMesh draw call!).
static func create_summer_lotus_pad_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const SEGS: int = 16
	# Leave a crisp iconic V-notch spanning 1.35 sectors (from 0.0 to ~30 deg)
	var a_start: float = 0.24
	var a_end: float = TAU - 0.24
	var col_core := Color(0.05, 0.26, 0.06, 1.0)
	var col_vein := Color(0.22, 0.56, 0.16, 1.0)
	var col_rim := Color(0.09, 0.38, 0.09, 1.0)
	var col_edge := Color(0.14, 0.46, 0.13, 1.0)
	var ctr := Vector3(0.0, 0.004, 0.0)
	for i in range(SEGS):
		var t0: float = float(i) / float(SEGS)
		var t1: float = float(i + 1) / float(SEGS)
		var a0: float = lerpf(a_start, a_end, t0)
		var a1: float = lerpf(a_start, a_end, t1)
		var r0: float = 0.96 + 0.06 * sin(float(i) * 2.1)
		var r1: float = 0.96 + 0.06 * sin(float(i + 1) * 2.1)
		var mid_r0: float = r0 * 0.56
		var mid_r1: float = r1 * 0.56
		var m0 := Vector3(cos(a0) * mid_r0, 0.016, sin(a0) * mid_r0)
		var m1 := Vector3(cos(a1) * mid_r1, 0.016, sin(a1) * mid_r1)
		var e0 := Vector3(cos(a0) * r0, 0.042 + 0.012 * sin(float(i) * 3.0), sin(a0) * r0)
		var e1 := Vector3(cos(a1) * r1, 0.042 + 0.012 * sin(float(i + 1) * 3.0), sin(a1) * r1)
		var cm0: Color = col_vein if (i % 2 == 0) else col_rim
		var cm1: Color = col_vein if ((i + 1) % 2 == 0) else col_rim
		# Inner fan triangle (center -> mid ring)
		st.set_normal(Vector3.UP); st.set_color(col_core); st.add_vertex(ctr)
		st.set_normal(Vector3.UP); st.set_color(cm1); st.add_vertex(m1)
		st.set_normal(Vector3.UP); st.set_color(cm0); st.add_vertex(m0)
		# Outer cupped ring quad (mid -> ruffled edge)
		st.set_normal(Vector3.UP); st.set_color(cm0); st.add_vertex(m0)
		st.set_normal(Vector3.UP); st.set_color(cm1); st.add_vertex(m1)
		st.set_normal(Vector3.UP); st.set_color(col_edge); st.add_vertex(e1)
		st.set_normal(Vector3.UP); st.set_color(cm0); st.add_vertex(m0)
		st.set_normal(Vector3.UP); st.set_color(col_edge); st.add_vertex(e1)
		st.set_normal(Vector3.UP); st.set_color(col_edge); st.add_vertex(e0)
	var mesh: ArrayMesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.64
	mat.metallic_specular = 0.10
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.surface_set_material(0, mat)
	return mesh


## Builds a sculpted multi-petal cupped pink-white summer lotus flower (荷花) with golden stamen heart!
## Radius ~0.9m, height ~0.78m (scaled per instance in MultiMesh), 1 single vertex-colored surface!
static func create_summer_lotus_bloom_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Helper closure via inline loops: 2 rings of cupped curved lotus petals (8 outer + 6 inner)!
	var rings: Array[Dictionary] = [
		{"count": 8, "ang_off": 0.0,  "r_base": 0.14, "r_mid": 0.62, "r_tip": 0.96, "y_mid": 0.22, "y_tip": 0.52, "w_mid": 0.28, "c_base": Color(0.99, 0.92, 0.94), "c_mid": Color(0.98, 0.64, 0.78), "c_tip": Color(0.92, 0.30, 0.56)},
		{"count": 6, "ang_off": 0.52, "r_base": 0.10, "r_mid": 0.42, "r_tip": 0.60, "y_mid": 0.34, "y_tip": 0.74, "w_mid": 0.22, "c_base": Color(1.00, 0.95, 0.96), "c_mid": Color(0.98, 0.58, 0.74), "c_tip": Color(0.90, 0.24, 0.52)},
	]
	for rd in rings:
		var cnt: int = int(rd["count"])
		var a_off: float = float(rd["ang_off"])
		var rb: float = float(rd["r_base"])
		var rm: float = float(rd["r_mid"])
		var rt: float = float(rd["r_tip"])
		var ym: float = float(rd["y_mid"])
		var yt: float = float(rd["y_tip"])
		var wm: float = float(rd["w_mid"])
		var cb: Color = rd["c_base"] as Color
		var cm: Color = rd["c_mid"] as Color
		var ct: Color = rd["c_tip"] as Color
		for i in range(cnt):
			var a: float = a_off + float(i) * (TAU / float(cnt))
			var dir := Vector3(cos(a), 0.0, sin(a))
			var side := Vector3(-sin(a), 0.0, cos(a))
			var p_base := dir * rb + Vector3(0.0, 0.02, 0.0)
			var p_ml := dir * rm - side * wm + Vector3(0.0, ym + 0.05, 0.0)
			var p_mc := dir * (rm * 0.96) + Vector3(0.0, ym - 0.03, 0.0)
			var p_mr := dir * rm + side * wm + Vector3(0.0, ym + 0.05, 0.0)
			var p_tip := dir * rt + Vector3(0.0, yt, 0.0)
			var nrm := (Vector3.UP * 0.65 - dir * 0.35).normalized()
			# Cupped 4-triangle lotus petal (left lower, right lower, left upper, right upper)
			st.set_normal(nrm); st.set_color(cb); st.add_vertex(p_base)
			st.set_normal(nrm); st.set_color(cm); st.add_vertex(p_ml)
			st.set_normal(nrm); st.set_color(cm); st.add_vertex(p_mc)

			st.set_normal(nrm); st.set_color(cb); st.add_vertex(p_base)
			st.set_normal(nrm); st.set_color(cm); st.add_vertex(p_mc)
			st.set_normal(nrm); st.set_color(cm); st.add_vertex(p_mr)

			st.set_normal(nrm); st.set_color(cm); st.add_vertex(p_ml)
			st.set_normal(nrm); st.set_color(ct); st.add_vertex(p_tip)
			st.set_normal(nrm); st.set_color(cm); st.add_vertex(p_mc)

			st.set_normal(nrm); st.set_color(cm); st.add_vertex(p_mc)
			st.set_normal(nrm); st.set_color(ct); st.add_vertex(p_tip)
			st.set_normal(nrm); st.set_color(cm); st.add_vertex(p_mr)

	# Sculpted Golden Stamen & Seedpod Heart nestled inside the petals!
	var col_pod := Color(0.98, 0.78, 0.10, 1.0)
	var col_stamen := Color(1.00, 0.88, 0.18, 1.0)
	var top_ctr := Vector3(0.0, 0.38, 0.0)
	const P_SEGS: int = 8
	for i in range(P_SEGS):
		var a0: float = float(i) * (TAU / float(P_SEGS))
		var a1: float = float(i + 1) * (TAU / float(P_SEGS))
		var q0 := Vector3(cos(a0) * 0.25, 0.32, sin(a0) * 0.25)
		var q1 := Vector3(cos(a1) * 0.25, 0.32, sin(a1) * 0.25)
		var b0 := Vector3(cos(a0) * 0.15, 0.06, sin(a0) * 0.15)
		var b1 := Vector3(cos(a1) * 0.15, 0.06, sin(a1) * 0.15)
		st.set_normal(Vector3.UP); st.set_color(col_pod); st.add_vertex(top_ctr)
		st.set_normal(Vector3.UP); st.set_color(col_stamen); st.add_vertex(q1)
		st.set_normal(Vector3.UP); st.set_color(col_stamen); st.add_vertex(q0)
		st.set_normal(Vector3(cos(a0), 0.2, sin(a0)).normalized()); st.set_color(col_pod); st.add_vertex(b0)
		st.set_normal(Vector3(cos(a0), 0.2, sin(a0)).normalized()); st.set_color(col_stamen); st.add_vertex(q0)
		st.set_normal(Vector3(cos(a1), 0.2, sin(a1)).normalized()); st.set_color(col_stamen); st.add_vertex(q1)
		st.set_normal(Vector3(cos(a0), 0.2, sin(a0)).normalized()); st.set_color(col_pod); st.add_vertex(b0)
		st.set_normal(Vector3(cos(a1), 0.2, sin(a1)).normalized()); st.set_color(col_stamen); st.add_vertex(q1)
		st.set_normal(Vector3(cos(a1), 0.2, sin(a1)).normalized()); st.set_color(col_pod); st.add_vertex(b1)

	var mesh: ArrayMesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.42
	mat.metallic_specular = 0.16
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh.surface_set_material(0, mat)
	return mesh


func _tree_pt_excluded(x: float, z: float, rects: Array[Rect2]) -> bool:
	return _tree_pt_in_rects(x, z, rects)


func _tree_pt_in_rects(x: float, z: float, rects: Array[Rect2]) -> bool:
	var p := Vector2(x, z)
	for r in rects:
		if r.has_point(p):
			return true
	return false


func _is_near_points(x: float, z: float, pts: Array[Vector2], min_dist: float) -> bool:
	var min_sq: float = min_dist * min_dist
	for p in pts:
		var dx: float = x - p.x
		var dz: float = z - p.y
		if dx * dx + dz * dz < min_sq:
			return true
	return false


func _is_in_glasses_lake_water(x: float, z: float) -> bool:
	# Exact organic East & West water basins of Glasses Lake (verified against GlassesLakeAnimatedWater triangles + 1.4m dry bank buffer!)
	if z < -187.0 or z > -109.5:
		return false
	# East Basin oval: center (38.5, -151.0), rx=26.5, rz=35.5
	var edx: float = (x - 38.5) / 26.8
	var edz: float = (z - (-151.0)) / 35.8
	if edx * edx + edz * edz <= 1.0:
		return true
	# West Basin oval: center (-39.5, -141.0), rx=23.5, rz=31.0
	var wdx: float = (x - (-39.5)) / 23.8
	var wdz: float = (z - (-141.0)) / 31.2
	if wdx * wdx + wdz * wdz <= 1.0:
		return true
	return false


func _resolve_tree_lawn_curb_pos(tx: float, tz: float, raised_plaza_lawns: Array[Rect2], yj_forecourt_lawns: Array[Rect2]) -> Vector3:
	# Prevents trunks from straddling a 0.55m/0.38m retaining curb edge: snap cleanly inside on lawn top or cleanly outside onto flat ground!
	for lr in raised_plaza_lawns:
		if lr.grow(-0.65).has_point(Vector2(tx, tz)):
			return Vector3(tx, 0.55, tz)
		if lr.grow(0.85).has_point(Vector2(tx, tz)):
			var dx_l: float = absf(tx - lr.position.x)
			var dx_r: float = absf(tx - lr.end.x)
			var dz_t: float = absf(tz - lr.position.y)
			var dz_b: float = absf(tz - lr.end.y)
			var m: float = minf(minf(dx_l, dx_r), minf(dz_t, dz_b))
			var nx: float = tx
			var nz: float = tz
			if lr.has_point(Vector2(tx, tz)):
				if m == dx_l: nx = lr.position.x + 0.90
				elif m == dx_r: nx = lr.end.x - 0.90
				elif m == dz_t: nz = lr.position.y + 0.90
				else: nz = lr.end.y - 0.90
				return Vector3(nx, 0.55, nz)
			else:
				if m == dx_l: nx = lr.position.x - 0.95
				elif m == dx_r: nx = lr.end.x + 0.95
				elif m == dz_t: nz = lr.position.y - 0.95
				else: nz = lr.end.y + 0.95
				return Vector3(nx, 0.0, nz)
	for ylr in yj_forecourt_lawns:
		if ylr.grow(-0.55).has_point(Vector2(tx, tz)):
			return Vector3(tx, 0.38, tz)
		if ylr.grow(0.75).has_point(Vector2(tx, tz)):
			if ylr.has_point(Vector2(tx, tz)):
				return Vector3(clampf(tx, ylr.position.x + 0.75, ylr.end.x - 0.75), 0.38, clampf(tz, ylr.position.y + 0.75, ylr.end.y - 0.75))
	return Vector3(tx, 0.0, tz)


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
	var visual: Node3D = _instantiate_summer_tree_visual(al, scene_key, tree_scale)
	if visual == null:
		return
	intact_holder.add_child(visual)

	var trunk_radius: float = _get_trunk_radius(scene_key) * ((tree_scale.x + tree_scale.z) * 0.5)
	var has_whitewash: bool = whitewash_band or (scene_key == "platanus" or scene_key == "camphor" or scene_key == "cherry_summer")

	_total_tree_count += 1
	if not is_destructible:
		_disable_shadows_recursive(visual)
		return

	_playable_tree_count += 1

	# Hidden splintered stump revealed when tree is felled
	var stump := _build_splintered_stump(trunk_radius, has_whitewash)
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
	if scene_key == "cedar" or scene_key == "cedar_tree":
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
	var _unused_green := green_sakura_variant


func _instantiate_summer_tree_visual(al: Node, species_key: String, tree_scale: Vector3) -> Node3D:
	if al != null and al.has_method("get_summer_tree_mesh"):
		var mesh: Variant = al.call("get_summer_tree_mesh", species_key)
		if mesh is Mesh:
			var mi := MeshInstance3D.new()
			mi.name = "SummerTreeMesh"
			mi.mesh = mesh as Mesh
			mi.scale = tree_scale
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			mi.extra_cull_margin = 4.0
			mi.visibility_range_end = 0.0
			mi.ignore_occlusion_culling = true
			return mi
	var fallback: Node3D = al.call("instantiate_scene", species_key) if al != null else null
	if fallback != null:
		fallback.scale = tree_scale
		_disable_occlusion_culling_recursive(fallback)
	return fallback


func _disable_occlusion_culling_recursive(node: Variant) -> void:
	if not is_instance_valid(node) or not (node is Node):
		return
	if node is GeometryInstance3D:
		var gi := node as GeometryInstance3D
		gi.visibility_range_end = 0.0
		gi.ignore_occlusion_culling = true
	for ch in (node as Node).get_children():
		_disable_occlusion_culling_recursive(ch)


func _get_trunk_radius(scene_key: String) -> float:
	match scene_key:
		"cedar", "cedar_tree", "ustc_tree_09":
			return 0.42
		"platanus", "camphor", "plane_tree":
			return 0.36
		"willow":
			return 0.32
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
func get_batched_tree_id(species: String, shape_owner_id: int, hit_pos: Vector3 = Vector3.INF) -> String:
	if not _batched_tree_groups.has(species):
		return ""
	var grp: Dictionary = _batched_tree_groups[species]
	var owner_to_idx: Dictionary = grp["owner_to_idx"]
	if owner_to_idx.has(shape_owner_id):
		var idx: int = int(owner_to_idx[shape_owner_id])
		return "mm_%s_%d" % [species, idx]
	if hit_pos != Vector3.INF:
		var b_trees: Array = grp["trees"]
		var best_idx: int = -1
		var best_d2: float = 6.25 # 2.5m search fallback
		for ti in range(b_trees.size()):
			var td: Dictionary = b_trees[ti]
			if not bool(td["alive"]):
				continue
			var bp: Vector3 = td["base_pos"] as Vector3
			var dx: float = bp.x - hit_pos.x
			var dz: float = bp.z - hit_pos.z
			var d2: float = dx * dx + dz * dz
			if d2 < best_d2:
				best_d2 = d2
				best_idx = ti
		if best_idx >= 0:
			return "mm_%s_%d" % [species, best_idx]
	return ""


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
	if _trees.has(tree_id):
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

	if _batched_id_lookup.has(tree_id):
		var info: Dictionary = _batched_id_lookup[tree_id]
		var species: String = str(info["species"])
		var idx: int = int(info["idx"])
		if not _batched_tree_groups.has(species):
			return false
		var grp: Dictionary = _batched_tree_groups[species]
		var b_trees: Array = grp["trees"]
		if idx < 0 or idx >= b_trees.size():
			return false
		var tree: Dictionary = b_trees[idx]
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
			_fell_batched_tree(species, idx, hit_dir, attacker_id, attacker_name, _safe_node3d(attacker_node), silent_replay)
			return true
		return false

	return false


## Direct RPC / late-join replay handler (NEVER re-broadcasts!).
func apply_network_tree_fell(
	tree_id: String,
	hit_dir: Vector3,
	attacker_id: String = "",
	attacker_name: String = "",
	silent_replay: bool = false
) -> bool:
	if _trees.has(tree_id):
		var tree: Dictionary = _trees[tree_id]
		if not bool(tree["alive"]):
			return false
		tree["hp"] = 0.0
		_fell_tree(tree, hit_dir, attacker_id, attacker_name, null, silent_replay)
		return true

	if _batched_id_lookup.has(tree_id):
		var info: Dictionary = _batched_id_lookup[tree_id]
		var species: String = str(info["species"])
		var idx: int = int(info["idx"])
		if not _batched_tree_groups.has(species):
			return false
		var grp: Dictionary = _batched_tree_groups[species]
		var b_trees: Array = grp["trees"]
		if idx < 0 or idx >= b_trees.size():
			return false
		var tree: Dictionary = b_trees[idx]
		if not bool(tree["alive"]):
			return false
		tree["hp"] = 0.0
		_fell_batched_tree(species, idx, hit_dir, attacker_id, attacker_name, null, silent_replay)
		return true

	return false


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
	var check_r_sq: float = check_r * check_r
	for tid in _tree_order:
		var tree: Dictionary = _trees[tid]
		if not bool(tree["alive"]):
			continue
		var base_pos: Vector3 = tree["base_pos"]
		var trunk_mid := base_pos + Vector3(0.0, 1.8, 0.0)
		var dist_sq: float = trunk_mid.distance_squared_to(center)
		if dist_sq > check_r_sq:
			continue
		var dist: float = sqrt(dist_sq)
		var falloff: float = clampf(1.0 - dist / check_r, 0.25, 1.0)
		var out_dir := Vector3(base_pos.x - center.x, 0.0, base_pos.z - center.z)
		if out_dir.length_squared() < 0.01:
			out_dir = Vector3(1.0, 0.0, 0.0)
		if damage_tree(tid, max_damage * falloff, trunk_mid, out_dir.normalized(), attacker_id, attacker_name, safe_att, from_network, silent_replay):
			felled += 1

	for sp_str in _batched_tree_groups.keys():
		var grp: Dictionary = _batched_tree_groups[sp_str]
		var b_trees: Array = grp["trees"]
		for td in b_trees:
			if not bool(td["alive"]):
				continue
			var base_pos: Vector3 = td["base_pos"] as Vector3
			var trunk_mid := base_pos + Vector3(0.0, 1.8, 0.0)
			var dist_sq: float = trunk_mid.distance_squared_to(center)
			if dist_sq > check_r_sq:
				continue
			var dist: float = sqrt(dist_sq)
			var falloff: float = clampf(1.0 - dist / check_r, 0.25, 1.0)
			var out_dir := Vector3(base_pos.x - center.x, 0.0, base_pos.z - center.z)
			if out_dir.length_squared() < 0.01:
				out_dir = Vector3(1.0, 0.0, 0.0)
			if damage_tree(str(td["id"]), max_damage * falloff, trunk_mid, out_dir.normalized(), attacker_id, attacker_name, safe_att, from_network, silent_replay):
				felled += 1
	return felled


func _fell_batched_tree(
	species: String,
	idx: int,
	hit_dir: Vector3,
	attacker_id: String,
	attacker_name: String,
	attacker_node: Variant,
	silent_replay: bool = false
) -> void:
	var grp: Dictionary = _batched_tree_groups[species]
	var b_trees: Array = grp["trees"]
	var tree: Dictionary = b_trees[idx]
	tree["alive"] = false
	_felled_tree_count += 1

	var base_pos: Vector3 = tree["base_pos"] as Vector3
	var mmi_v: Variant = grp.get("mmi", null)
	if is_instance_valid(mmi_v) and mmi_v is MultiMeshInstance3D:
		var mmi := mmi_v as MultiMeshInstance3D
		if mmi.multimesh != null:
			# Hide IN PLACE with zero scale (NEVER teleport to Y=-500 which corrupts MultiMesh AABB & culls ALL trees!)
			mmi.multimesh.set_instance_transform(idx, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), base_pos))

	var body := _safe_staticbody(grp.get("body", null))
	var oid: int = int(tree["owner_id"])
	if body != null and oid >= 0:
		body.shape_owner_set_disabled(oid, true)

	var yaw: float = float(tree["yaw"])
	var t_scale: Vector3 = tree["scale"] as Vector3
	var trunk_r: float = float(tree["trunk_radius"])
	var has_whitewash: bool = (species == "platanus" or species == "camphor" or species == "cherry_summer")

	var stump := _build_splintered_stump(trunk_r, has_whitewash)
	stump.position = base_pos
	stump.rotation.y = yaw
	_playable_root.add_child(stump)
	_spawned_stumps.append(stump)

	if silent_replay:
		return

	_spawn_falling_tree_body(str(tree["id"]), species, base_pos, yaw, t_scale, trunk_r, hit_dir, attacker_id, attacker_name, attacker_node)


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

	_spawn_falling_tree_body(
		str(tree["id"]),
		str(tree["scene_key"]),
		tree["base_pos"] as Vector3,
		float(tree["yaw"]),
		tree["scale"] as Vector3,
		float(tree["trunk_radius"]),
		hit_dir,
		attacker_id,
		attacker_name,
		attacker_node
	)


func _spawn_falling_tree_body(
	tree_id: String,
	scene_key: String,
	base_pos: Vector3,
	yaw: float,
	t_scale: Vector3,
	trunk_radius: float,
	hit_dir: Vector3,
	attacker_id: String,
	attacker_name: String,
	attacker_node: Variant
) -> void:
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
	rb.name = "FallingTree_%s" % tree_id
	rb.collision_layer = GameConfigScript.LAYER_DEBRIS
	rb.collision_mask = GameConfigScript.LAYER_WORLD | GameConfigScript.LAYER_DESTRUCTIBLE | GameConfigScript.LAYER_DEBRIS | GameConfigScript.LAYER_PLAYER | GameConfigScript.LAYER_BOT
	rb.mass = TREE_MASS_KG
	rb.linear_damp = 0.12
	rb.angular_damp = 0.25
	rb.contact_monitor = true
	rb.max_contacts_reported = 4
	rb.can_sleep = true

	var al := _assets()
	var vis: Node3D = _instantiate_summer_tree_visual(al, scene_key, t_scale)
	if vis != null:
		# Offset visual so center of mass sits cleanly around mid-trunk (~4.5m above snap)
		vis.position = Vector3(0.0, -4.5, 0.0)
		rb.add_child(vis)

	var trunk_h: float = 9.4 if (scene_key == "cedar" or scene_key == "cedar_tree") else (8.0 if (scene_key == "platanus" or scene_key == "camphor") else 6.2)
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = clampf(trunk_radius * 1.4, 0.35, 0.72)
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
	rb.rotation.y = yaw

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
		ge.tree_felled.emit(tree_id, base_pos, fall_dir, safe_att)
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
		# Track ground landings -> permanently disarm once fallen trunk hits ground after tipping,
		# or bounces on static structures twice (ignore t<0.15s initial stump contact!).
		var contact_age: float = float(entry.get("age", 0.0))
		if other_node.has_meta("destructible_ground") and contact_age >= 0.35:
			entry["ground_hits"] = maxi(2, int(entry.get("ground_hits", 0)) + 1)
			entry["can_damage"] = false
		elif other_node is StaticBody3D and contact_age >= 0.15:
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


func get_physical_tree_count() -> int:
	var batched_cnt: int = 0
	for sp_str in _batched_tree_groups.keys():
		var grp: Dictionary = _batched_tree_groups[sp_str]
		batched_cnt += (grp["trees"] as Array).size()
	return _trees.size() + batched_cnt


func get_felled_tree_count() -> int:
	return _felled_tree_count


func reset() -> void:
	_victim_crush_times.clear()
	for entry in _falling_trees:
		_dispose_falling_tree_entry(entry)
	_falling_trees.clear()

	for stump_node in _spawned_stumps:
		if is_instance_valid(stump_node):
			stump_node.queue_free()
	_spawned_stumps.clear()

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

	for sp_str in _batched_tree_groups.keys():
		var grp: Dictionary = _batched_tree_groups[sp_str]
		var mmi_v: Variant = grp.get("mmi", null)
		var mm: MultiMesh = (mmi_v as MultiMeshInstance3D).multimesh if (is_instance_valid(mmi_v) and mmi_v is MultiMeshInstance3D) else null
		var orig_xforms: Array = grp["orig_xforms"]
		var body := _safe_staticbody(grp.get("body", null))
		var b_trees: Array = grp["trees"]
		for idx in range(b_trees.size()):
			var td: Dictionary = b_trees[idx]
			td["alive"] = true
			td["hp"] = float(td["max_hp"])
			if mm != null and idx < orig_xforms.size():
				mm.set_instance_transform(idx, orig_xforms[idx] as Transform3D)
			var oid: int = int(td["owner_id"])
			if body != null and oid >= 0:
				body.shape_owner_set_disabled(oid, false)

	_felled_tree_count = 0

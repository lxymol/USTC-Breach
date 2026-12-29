class_name DestructionSystem
extends Node3D
## 2-Tier Fine-Grained Structural Destruction System for USTC East Campus (Godot 4.8 / Jolt Physics)
##
## Tier 1 — Fine Masonry Sub-Block Grid (~0.55m x 0.45m individual bricks/blocks):
##   - GPU-instanced via MultiMeshInstance3D per panel with real AmbientCG PBR materials & per-block damage tinting.
##   - Paired with Jolt StaticBody3D compound shape owners on LAYER_DESTRUCTIBLE so raycasts & explosions hit
##     the EXACT 0.55m x 0.45m sub-block and carve crisp peepholes or organic jagged craters!
##   - Weighted Structural BFS Collapse detaches unsupported overhanging columns/arches/slabs with cinematic stagger.
##
## Tier 2 — Heavy Falling/Flying Jolt RigidBody3D Debris Chunks (LAYER_DEBRIS) with Kinetic Crush Damage:
##   - Irregular multi-faceted fractured 3D chunk meshes (25-260 kg) with exposed brick/concrete fracture materials.
##   - Hard cap (~110 active debris bodies) with oldest settled fade-out for silky 60-120 FPS.
##   - contact_monitor enabled: high-speed debris impacts (> 3.0 m/s) deal 14-85 HP kinetic crush damage to Players/Bots!

const GameConfigScript = preload("res://scripts/core/game_config.gd")

const MAX_ACTIVE_DEBRIS: int = 110
const DEBRIS_LIFETIME: float = 13.5
const CRUSH_MIN_SPEED: float = 3.0
const CRUSH_MIN_MASS: float = 14.0
const CRUSH_MIN_DAMAGE: float = 14.0
const CRUSH_MAX_DAMAGE: float = 85.0
const CRUSH_COOLDOWN_SEC: float = 0.35

const SUPPORT_COST_UP: int = 1
const SUPPORT_COST_SIDE: int = 3
const SUPPORT_COST_DOWN: int = 5
const SUPPORT_COST_SLAB: int = 2

var tree_manager: Node = null

var _panels: Array[Dictionary] = []
var _body_to_panel: Dictionary = {}        # int(instance_id) -> int(panel_idx)
var _props: Dictionary = {}               # int(body_instance_id) -> Dictionary
var _active_debris: Array[Dictionary] = []
var _pending_collapses: Array[Dictionary] = []
var _victim_crush_times: Dictionary = {}  # int(victim_instance_id) -> float(time_sec)

var _panels_root: Node3D
var _debris_root: Node3D

var _total_block_count: int = 0
var _destroyed_block_count: int = 0
var _next_prop_id: int = 1

var _instanced_materials: Dictionary = {} # material_key -> StandardMaterial3D (vertex_color_use_as_albedo=true)
var _fracture_materials: Dictionary = {}  # material_key -> StandardMaterial3D (exposed fractured core)
var _chunk_meshes: Array[ArrayMesh] = []
var _chunk_shapes: Array[ConvexPolygonShape3D] = []
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	name = "DestructionSystem"
	_rng.seed = 19580920 # USTC Founding Date: 1958-09-20!

	_panels_root = Node3D.new()
	_panels_root.name = "DestructiblePanels"
	add_child(_panels_root)

	_debris_root = Node3D.new()
	_debris_root.name = "ActiveDebris"
	add_child(_debris_root)

	_build_fractured_chunk_variants()

	var ge := _events()
	if ge != null and not ge.explosion_requested.is_connected(_on_explosion_requested):
		ge.explosion_requested.connect(_on_explosion_requested)


func _exit_tree() -> void:
	var ge := _events()
	if ge != null and ge.explosion_requested.is_connected(_on_explosion_requested):
		ge.explosion_requested.disconnect(_on_explosion_requested)


func _events() -> Node:
	return get_node_or_null("/root/GameEvents")


func _assets() -> Node:
	return get_node_or_null("/root/AssetLibrary")


func _physics_process(delta: float) -> void:
	if not _pending_collapses.is_empty():
		_process_pending_collapses(delta)
	if not _active_debris.is_empty():
		_process_active_debris(delta)


# ---------------------------------------------------------------------------
# Material & Fractured Chunk Builders
# ---------------------------------------------------------------------------
func _get_instanced_material(material_key: String) -> StandardMaterial3D:
	if _instanced_materials.has(material_key):
		return _instanced_materials[material_key] as StandardMaterial3D
	var al := _assets()
	var base_mat: StandardMaterial3D = al.call("get_material", material_key) if al != null else StandardMaterial3D.new()
	var mat := base_mat.duplicate() as StandardMaterial3D
	mat.vertex_color_use_as_albedo = true
	if material_key == "glass_window" or material_key == "glass_clear":
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_instanced_materials[material_key] = mat
	return mat


func _get_fracture_material(material_key: String) -> StandardMaterial3D:
	if _fracture_materials.has(material_key):
		return _fracture_materials[material_key] as StandardMaterial3D
	var al := _assets()
	var mat: StandardMaterial3D
	match material_key:
		"red_brick", "red_brick_alt", "terracotta_tower":
			mat = (al.call("get_material", "red_brick_alt") as StandardMaterial3D).duplicate() as StandardMaterial3D
			mat.albedo_color = Color(0.76, 0.44, 0.34, 1.0)
			mat.roughness = 0.94
		"plaster_cream", "plaster_sage":
			mat = (al.call("get_material", "concrete") as StandardMaterial3D).duplicate() as StandardMaterial3D
			mat.albedo_color = Color(0.82, 0.80, 0.75, 1.0)
			mat.roughness = 0.92
		"wood", "h2o_slats":
			mat = (al.call("get_material", "wood") as StandardMaterial3D).duplicate() as StandardMaterial3D
			mat.albedo_color = Color(0.68, 0.48, 0.32, 1.0)
			mat.roughness = 0.88
		"glass_window", "glass_clear":
			mat = (al.call("get_material", "glass_window") as StandardMaterial3D).duplicate() as StandardMaterial3D
		"granite_maroon":
			mat = (al.call("get_material", "granite_maroon") as StandardMaterial3D).duplicate() as StandardMaterial3D
			mat.roughness = 0.75
		"mullion_white":
			mat = (al.call("get_material", "mullion_white") as StandardMaterial3D).duplicate() as StandardMaterial3D
			mat.albedo_color = Color(0.90, 0.90, 0.88, 1.0)
			mat.roughness = 0.62
		"mullion_black":
			mat = (al.call("get_material", "mullion_black") as StandardMaterial3D).duplicate() as StandardMaterial3D
			mat.roughness = 0.50
		_:
			mat = (al.call("get_material", "concrete") as StandardMaterial3D).duplicate() as StandardMaterial3D
			mat.albedo_color = Color(0.66, 0.67, 0.68, 1.0)
			mat.roughness = 0.92
	_fracture_materials[material_key] = mat
	return mat


func _build_fractured_chunk_variants() -> void:
	_chunk_meshes.clear()
	_chunk_shapes.clear()
	# Generate 6 distinct irregular faceted convex masonry rubble chunks (radius ~0.5m unit normalized)
	var variant_seeds: Array[int] = [101, 207, 313, 419, 523, 631]
	for s in variant_seeds:
		var lrng := RandomNumberGenerator.new()
		lrng.seed = s
		var pts := _generate_fractured_hull_points(lrng)
		var built := _build_convex_chunk_from_points(pts)
		_chunk_meshes.append(built["mesh"] as ArrayMesh)
		_chunk_shapes.append(built["shape"] as ConvexPolygonShape3D)


func _generate_fractured_hull_points(lrng: RandomNumberGenerator) -> PackedVector3Array:
	# 12 irregular vertices on a sheared fractured prism / masonry lump
	var base_dirs: Array[Vector3] = [
		Vector3(-0.52, -0.45, -0.46), Vector3(0.50, -0.48, -0.42),
		Vector3(0.48, -0.42, 0.50), Vector3(-0.46, -0.48, 0.44),
		Vector3(-0.44, 0.46, -0.48), Vector3(0.52, 0.42, -0.38),
		Vector3(0.42, 0.48, 0.46), Vector3(-0.50, 0.44, 0.42),
		Vector3(0.0, 0.58, 0.04), Vector3(0.02, -0.55, -0.04),
		Vector3(0.58, 0.04, -0.02), Vector3(-0.56, -0.06, 0.05),
	]
	var pts := PackedVector3Array()
	for d in base_dirs:
		var j := Vector3(
			lrng.randf_range(0.76, 1.18),
			lrng.randf_range(0.74, 1.16),
			lrng.randf_range(0.76, 1.18)
		)
		pts.append(d * j)
	return pts


func _build_convex_chunk_from_points(pts: PackedVector3Array) -> Dictionary:
	# Build faceted triangular mesh directly from the 12-vertex triangulated fractured polyhedron
	# (octahedron-capped cube topology -> always watertight convex-like irregular rubble!)
	var tris: Array[Vector3i] = [
		# Top faces around apex 8
		Vector3i(8, 4, 5), Vector3i(8, 5, 6), Vector3i(8, 6, 7), Vector3i(8, 7, 4),
		# Bottom faces around apex 9
		Vector3i(9, 1, 0), Vector3i(9, 2, 1), Vector3i(9, 3, 2), Vector3i(9, 0, 3),
		# East faces around apex 10
		Vector3i(10, 1, 2), Vector3i(10, 2, 6), Vector3i(10, 6, 5), Vector3i(10, 5, 1),
		# West faces around apex 11
		Vector3i(11, 3, 0), Vector3i(11, 0, 4), Vector3i(11, 4, 7), Vector3i(11, 7, 3),
		# North faces (-Z: 0,1,5,4)
		Vector3i(0, 1, 5), Vector3i(0, 5, 4),
		# South faces (+Z: 2,3,7,6)
		Vector3i(2, 3, 7), Vector3i(2, 7, 6),
	]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for tri in tris:
		var a := pts[tri.x]
		var b := pts[tri.y]
		var c := pts[tri.z]
		var n := (c - a).cross(b - a).normalized()
		if n.dot((a + b + c) / 3.0) < 0.0:
			var tmp := b
			b = c
			c = tmp
			n = -n
		st.set_normal(n)
		st.set_uv(Vector2(a.x + 0.5, a.y + 0.5))
		st.add_vertex(a)
		st.set_normal(n)
		st.set_uv(Vector2(b.x + 0.5, b.y + 0.5))
		st.add_vertex(b)
		st.set_normal(n)
		st.set_uv(Vector2(c.x + 0.5, c.y + 0.5))
		st.add_vertex(c)
	var mesh := st.commit()
	var shape := ConvexPolygonShape3D.new()
	shape.points = pts
	return {"mesh": mesh, "shape": shape}


func _get_material_max_hp(material_key: String) -> float:
	var cfg: Dictionary = GameConfigScript.DESTRUCTION
	match material_key:
		"glass_window", "glass_clear":
			return float(cfg.get("glass_hp", 12.0))
		"plaster_cream", "plaster_sage":
			return float(cfg.get("plaster_hp", 35.0))
		"wood", "h2o_slats":
			return float(cfg.get("wood_hp", 38.0))
		"concrete", "concrete_dark", "granite_plaza", "granite_maroon", "terrazzo":
			return float(cfg.get("concrete_hp", 85.0))
		_:
			return float(cfg.get("brick_hp", 45.0))


func _get_material_block_mass(material_key: String) -> float:
	var cfg: Dictionary = GameConfigScript.DESTRUCTION
	match material_key:
		"glass_window", "glass_clear":
			return 4.5
		"wood", "h2o_slats":
			return 18.0
		"plaster_cream", "plaster_sage":
			return 22.0
		"concrete", "concrete_dark", "granite_plaza", "granite_maroon", "terrazzo":
			return float(cfg.get("debris_mass_concrete", 42.0))
		_:
			return float(cfg.get("debris_mass_brick", 26.0))


func _get_material_surface_tag(material_key: String) -> String:
	match material_key:
		"glass_window", "glass_clear":
			return "glass"
		"wood", "h2o_slats":
			return "wood"
		"concrete", "concrete_dark", "granite_plaza", "granite_maroon", "terrazzo":
			return "concrete"
		"plaster_cream", "plaster_sage":
			return "plaster"
		_:
			return "brick"


# ---------------------------------------------------------------------------
# Tier 1 Registration — Fine Masonry Sub-Block Grid (~0.55m x 0.45m)
# ---------------------------------------------------------------------------
## Registers a fine-grained destructible wall panel or horizontal floor slab span.
## origin: world-space bottom-left corner of the panel when viewed along -basis.z (u in [0..width] along basis.x, v in [0..height] along basis.y).
## openings: Array[Rect2] in panel-local (u, v) coordinates where cells are omitted (windows/doors).
func register_wall_panel(
	building_id: String,
	origin: Vector3,
	panel_basis: Basis,
	width: float,
	height: float,
	thickness: float,
	material_key: String,
	block_w: float = 0.55,
	block_h: float = 0.45,
	is_horizontal_slab: bool = false,
	anchored_bottom: bool = true,
	anchored_sides: bool = true,
	openings: Array = []
) -> int:
	if width < 0.25 or height < 0.25:
		return -1

	var cols: int = maxi(1, int(round(width / block_w)))
	var rows: int = maxi(1, int(round(height / block_h)))
	var cell_w: float = width / float(cols)
	var cell_h: float = height / float(rows)
	var max_hp: float = _get_material_max_hp(material_key)
	var is_glass: bool = (material_key == "glass_window" or material_key == "glass_clear")

	# Determine which grid cells exist (skipping doorway/window openings)
	var grid_to_cell := PackedInt32Array()
	grid_to_cell.resize(cols * rows)
	grid_to_cell.fill(-1)

	var cell_cols := PackedInt32Array()
	var cell_rows := PackedInt32Array()
	var cell_local_pos: Array[Vector3] = []
	var cell_world_pos: Array[Vector3] = []
	var cell_base_colors: Array[Color] = []

	for r in range(rows):
		var v_center: float = (float(r) + 0.5) * cell_h
		for c in range(cols):
			var u_center: float = (float(c) + 0.5) * cell_w
			var skip: bool = false
			for op in openings:
				if op is Rect2 and (op as Rect2).has_point(Vector2(u_center, v_center)):
					skip = true
					break
			if skip:
				continue

			var cell_idx: int = cell_cols.size()
			grid_to_cell[r * cols + c] = cell_idx
			cell_cols.append(c)
			cell_rows.append(r)

			# Subtle alternating micro-relief prevents coplanar z-fighting on flush 1.002x sub-blocks
			var z_jitter: float = 0.0
			if not is_glass:
				var parity: float = 1.0 if ((c + r) % 2 == 0) else -1.0
				if is_horizontal_slab:
					z_jitter = parity * 0.0008
				else:
					z_jitter = parity * 0.0018 + _rng.randf_range(-0.0010, 0.0010)
			var lp := Vector3(u_center, v_center, z_jitter)
			cell_local_pos.append(lp)
			cell_world_pos.append(origin + panel_basis * lp)

			# Subtle authentic brick/stone tonal variation (smooth on interior painted plaster!)
			var shade: float = 1.0
			if not is_glass:
				if material_key == "plaster_cream" or material_key == "plaster_sage":
					shade = clampf(1.0 + _rng.randf_range(-0.015, 0.015), 0.97, 1.02)
				else:
					var checker: float = 0.022 if ((c + r) % 2 == 0) else -0.022
					shade = clampf(1.0 + checker + _rng.randf_range(-0.04, 0.04), 0.88, 1.09)
			cell_base_colors.append(Color(shade, shade, shade, 1.0))

	var active_count: int = cell_cols.size()
	if active_count == 0:
		return -1

	var panel_idx: int = _panels.size()
	var panel_node := Node3D.new()
	panel_node.name = "Panel_%d_%s" % [panel_idx, building_id]
	panel_node.transform = Transform3D(panel_basis, origin)
	_panels_root.add_child(panel_node)

	# GPU-instanced MultiMeshInstance3D for all fine blocks in this panel
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	# Close hairline light-bleed grid gaps: opaque blocks sized 1.002x flush; glass exact 1.000x
	var gap_w: float = 1.000 if is_glass else 1.002
	var gap_h: float = 1.000 if is_glass else 1.002
	var use_dual_slab_mat: bool = (is_horizontal_slab and material_key == "terrazzo")
	if use_dual_slab_mat:
		mm.mesh = _build_dual_surface_slab_mesh(
			Vector3(cell_w * gap_w, cell_h * gap_h, thickness),
			_get_instanced_material(material_key),
			_get_instanced_material("plaster_cream")
		)
	else:
		var bmesh := BoxMesh.new()
		bmesh.size = Vector3(cell_w * gap_w, cell_h * gap_h, thickness)
		mm.mesh = bmesh
	mm.instance_count = active_count

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "BlocksMultiMesh"
	mmi.multimesh = mm
	if not use_dual_slab_mat:
		mmi.material_override = _get_instanced_material(material_key)
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if is_glass else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	panel_node.add_child(mmi)

	# Jolt Physics StaticBody3D compound collider on LAYER_DESTRUCTIBLE
	var body := StaticBody3D.new()
	body.name = "PanelCollider"
	body.collision_layer = GameConfigScript.LAYER_DESTRUCTIBLE
	body.collision_mask = 0
	body.set_meta("destructible_panel_idx", panel_idx)
	body.set_meta("building_id", building_id)
	body.set_meta("material_key", material_key)
	panel_node.add_child(body)

	var shared_shape := BoxShape3D.new()
	shared_shape.size = Vector3(cell_w, cell_h, thickness)

	var cell_owner_ids := PackedInt32Array()
	cell_owner_ids.resize(active_count)
	var owner_to_cell: Dictionary = {}
	var cell_hp := PackedFloat32Array()
	cell_hp.resize(active_count)
	var cell_alive := PackedByteArray()
	cell_alive.resize(active_count)

	for i in range(active_count):
		var lp: Vector3 = cell_local_pos[i]
		var xform := Transform3D(Basis.IDENTITY, lp)
		mm.set_instance_transform(i, xform)
		mm.set_instance_color(i, cell_base_colors[i])

		var oid: int = body.create_shape_owner(body)
		body.shape_owner_set_transform(oid, xform)
		body.shape_owner_add_shape(oid, shared_shape)
		cell_owner_ids[i] = oid
		owner_to_cell[oid] = i
		cell_hp[i] = max_hp
		cell_alive[i] = 1

	var panel_center := origin + panel_basis * Vector3(width * 0.5, height * 0.5, 0.0)
	var bounding_radius: float = Vector3(width * 0.5, height * 0.5, thickness * 0.5).length() + 0.5

	var panel_data: Dictionary = {
		"id": panel_idx,
		"building_id": building_id,
		"origin": origin,
		"basis": panel_basis,
		"inv_basis": panel_basis.inverse(),
		"width": width,
		"height": height,
		"thickness": thickness,
		"cols": cols,
		"rows": rows,
		"cell_w": cell_w,
		"cell_h": cell_h,
		"material_key": material_key,
		"surface_tag": _get_material_surface_tag(material_key),
		"max_hp": max_hp,
		"is_glass": is_glass,
		"is_horizontal_slab": is_horizontal_slab,
		"anchored_bottom": anchored_bottom,
		"anchored_sides": anchored_sides,
		"center": panel_center,
		"bounding_radius": bounding_radius,
		"node": panel_node,
		"mmi": mmi,
		"mm": mm,
		"body": body,
		"grid_to_cell": grid_to_cell,
		"cell_cols": cell_cols,
		"cell_rows": cell_rows,
		"cell_local_pos": cell_local_pos,
		"cell_world_pos": cell_world_pos,
		"cell_base_colors": cell_base_colors,
		"cell_owner_ids": cell_owner_ids,
		"owner_to_cell": owner_to_cell,
		"cell_hp": cell_hp,
		"cell_alive": cell_alive,
		"alive_count": active_count,
		"total_count": active_count,
		"attached_props": [] as Array[int],
	}

	_panels.append(panel_data)
	_body_to_panel[body.get_instance_id()] = panel_idx
	_total_block_count += active_count
	return panel_idx


## Convenience helper for axis-aligned or rotated center-positioned walls.
func register_wall_box(
	building_id: String,
	center: Vector3,
	size: Vector3,
	material_key: String,
	yaw_rad: float = 0.0,
	block_w: float = 0.55,
	block_h: float = 0.45,
	anchored_bottom: bool = true,
	anchored_sides: bool = true,
	openings: Array = []
) -> int:
	var b := Basis(Vector3.UP, yaw_rad)
	var origin := center - b * Vector3(size.x * 0.5, size.y * 0.5, 0.0)
	return register_wall_panel(
		building_id,
		origin,
		b,
		size.x,
		size.y,
		size.z,
		material_key,
		block_w,
		block_h,
		false,
		anchored_bottom,
		anchored_sides,
		openings
	)


## Convenience helper for batching multiple window glass panes along a single wall into ONE MultiMesh + ONE StaticBody3D!
## window_rects: Array[Rect2] in panel-local (u, v) coordinates (same coordinate frame as register_wall_panel).
func register_window_glass_batch(
	building_id: String,
	origin: Vector3,
	panel_basis: Basis,
	width: float,
	height: float,
	window_rects: Array,
	material_key: String = "glass_window",
	pane_w: float = 0.55,
	pane_h: float = 0.52
) -> int:
	if window_rects.is_empty():
		return -1
	# Invert the openings logic: only KEEP cells whose center falls INSIDE one of window_rects!
	var cols: int = maxi(1, int(round(width / pane_w)))
	var rows: int = maxi(1, int(round(height / pane_h)))
	var cell_w: float = width / float(cols)
	var cell_h: float = height / float(rows)
	var thickness: float = 0.08
	var max_hp: float = _get_material_max_hp(material_key)

	var grid_to_cell := PackedInt32Array()
	grid_to_cell.resize(cols * rows)
	grid_to_cell.fill(-1)

	var cell_cols := PackedInt32Array()
	var cell_rows := PackedInt32Array()
	var cell_local_pos: Array[Vector3] = []
	var cell_world_pos: Array[Vector3] = []
	var cell_base_colors: Array[Color] = []

	for r in range(rows):
		var v_center: float = (float(r) + 0.5) * cell_h
		for c in range(cols):
			var u_center: float = (float(c) + 0.5) * cell_w
			var inside: bool = false
			for wr in window_rects:
				if wr is Rect2 and (wr as Rect2).has_point(Vector2(u_center, v_center)):
					inside = true
					break
			if not inside:
				continue
			var cell_idx: int = cell_cols.size()
			grid_to_cell[r * cols + c] = cell_idx
			cell_cols.append(c)
			cell_rows.append(r)
			var lp := Vector3(u_center, v_center, 0.0)
			cell_local_pos.append(lp)
			cell_world_pos.append(origin + panel_basis * lp)
			cell_base_colors.append(Color.WHITE)

	var active_count: int = cell_cols.size()
	if active_count == 0:
		return -1

	var panel_idx: int = _panels.size()
	var panel_node := Node3D.new()
	panel_node.name = "GlassBatch_%d_%s" % [panel_idx, building_id]
	panel_node.transform = Transform3D(panel_basis, origin)
	_panels_root.add_child(panel_node)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var bmesh := BoxMesh.new()
	bmesh.size = Vector3(cell_w * 1.000, cell_h * 1.000, thickness)
	mm.mesh = bmesh
	mm.instance_count = active_count

	var mmi := MultiMeshInstance3D.new()
	mmi.name = "GlassMultiMesh"
	mmi.multimesh = mm
	mmi.material_override = _get_instanced_material(material_key)
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	panel_node.add_child(mmi)

	var body := StaticBody3D.new()
	body.name = "GlassBatchCollider"
	body.collision_layer = GameConfigScript.LAYER_DESTRUCTIBLE
	body.collision_mask = 0
	body.set_meta("destructible_panel_idx", panel_idx)
	body.set_meta("building_id", building_id)
	body.set_meta("material_key", material_key)
	panel_node.add_child(body)

	var shared_shape := BoxShape3D.new()
	shared_shape.size = Vector3(cell_w, cell_h, thickness)

	var cell_owner_ids := PackedInt32Array()
	cell_owner_ids.resize(active_count)
	var owner_to_cell: Dictionary = {}
	var cell_hp := PackedFloat32Array()
	cell_hp.resize(active_count)
	var cell_alive := PackedByteArray()
	cell_alive.resize(active_count)

	for i in range(active_count):
		var lp: Vector3 = cell_local_pos[i]
		var xform := Transform3D(Basis.IDENTITY, lp)
		mm.set_instance_transform(i, xform)
		mm.set_instance_color(i, Color.WHITE)
		var oid: int = body.create_shape_owner(body)
		body.shape_owner_set_transform(oid, xform)
		body.shape_owner_add_shape(oid, shared_shape)
		cell_owner_ids[i] = oid
		owner_to_cell[oid] = i
		cell_hp[i] = max_hp
		cell_alive[i] = 1

	var panel_center := origin + panel_basis * Vector3(width * 0.5, height * 0.5, 0.0)
	var bounding_radius: float = Vector3(width * 0.5, height * 0.5, thickness * 0.5).length() + 0.5
	var panel_data: Dictionary = {
		"id": panel_idx,
		"building_id": building_id,
		"origin": origin,
		"basis": panel_basis,
		"inv_basis": panel_basis.inverse(),
		"width": width,
		"height": height,
		"thickness": thickness,
		"cols": cols,
		"rows": rows,
		"cell_w": cell_w,
		"cell_h": cell_h,
		"material_key": material_key,
		"surface_tag": "glass",
		"max_hp": max_hp,
		"is_glass": true,
		"is_horizontal_slab": false,
		"anchored_bottom": false,
		"anchored_sides": false,
		"center": panel_center,
		"bounding_radius": bounding_radius,
		"node": panel_node,
		"mmi": mmi,
		"mm": mm,
		"body": body,
		"grid_to_cell": grid_to_cell,
		"cell_cols": cell_cols,
		"cell_rows": cell_rows,
		"cell_local_pos": cell_local_pos,
		"cell_world_pos": cell_world_pos,
		"cell_base_colors": cell_base_colors,
		"cell_owner_ids": cell_owner_ids,
		"owner_to_cell": owner_to_cell,
		"cell_hp": cell_hp,
		"cell_alive": cell_alive,
		"alive_count": active_count,
		"total_count": active_count,
		"attached_props": [] as Array[int],
	}
	_panels.append(panel_data)
	_body_to_panel[body.get_instance_id()] = panel_idx
	_total_block_count += active_count
	return panel_idx


## Builds a 2-surface horizontal floor slab block: top+sides use terrazzo, underside (+Z = world -Y) uses bright cream plaster!
func _build_dual_surface_slab_mesh(size: Vector3, top_mat: Material, ceiling_mat: Material) -> ArrayMesh:
	var hx: float = size.x * 0.5
	var hy: float = size.y * 0.5
	var hz: float = size.z * 0.5
	var mesh := ArrayMesh.new()

	# Surface 0: Top face (-Z = world +Y) & 4 side faces
	var st_top := SurfaceTool.new()
	st_top.begin(Mesh.PRIMITIVE_TRIANGLES)
	_append_oriented_quad(st_top, Vector3(-hx, -hy, -hz), Vector3(hx, -hy, -hz), Vector3(hx, hy, -hz), Vector3(-hx, hy, -hz), Vector3(0, 0, -1))
	_append_oriented_quad(st_top, Vector3(hx, -hy, -hz), Vector3(hx, -hy, hz), Vector3(hx, hy, hz), Vector3(hx, hy, -hz), Vector3(1, 0, 0))
	_append_oriented_quad(st_top, Vector3(-hx, -hy, hz), Vector3(-hx, -hy, -hz), Vector3(-hx, hy, -hz), Vector3(-hx, hy, hz), Vector3(-1, 0, 0))
	_append_oriented_quad(st_top, Vector3(-hx, hy, -hz), Vector3(hx, hy, -hz), Vector3(hx, hy, hz), Vector3(-hx, hy, hz), Vector3(0, 1, 0))
	_append_oriented_quad(st_top, Vector3(-hx, -hy, hz), Vector3(hx, -hy, hz), Vector3(hx, -hy, -hz), Vector3(-hx, -hy, -hz), Vector3(0, -1, 0))
	st_top.commit(mesh)
	mesh.surface_set_material(0, top_mat)

	# Surface 1: Ceiling underside (+Z = world -Y)
	var st_ceil := SurfaceTool.new()
	st_ceil.begin(Mesh.PRIMITIVE_TRIANGLES)
	_append_oriented_quad(st_ceil, Vector3(-hx, -hy, hz), Vector3(-hx, hy, hz), Vector3(hx, hy, hz), Vector3(hx, -hy, hz), Vector3(0, 0, 1))
	st_ceil.commit(mesh)
	mesh.surface_set_material(1, ceiling_mat)
	return mesh


func _append_oriented_quad(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, outward_n: Vector3) -> void:
	var a := p0
	var b := p1
	var c := p2
	var d := p3
	if (c - a).cross(b - a).dot(outward_n) < 0.0:
		var tmp := b
		b = d
		d = tmp
	st.set_normal(outward_n)
	st.set_color(Color.WHITE)
	st.set_uv(Vector2(0.0, 0.0))
	st.add_vertex(a)
	st.set_normal(outward_n)
	st.set_color(Color.WHITE)
	st.set_uv(Vector2(1.0, 0.0))
	st.add_vertex(b)
	st.set_normal(outward_n)
	st.set_color(Color.WHITE)
	st.set_uv(Vector2(1.0, 1.0))
	st.add_vertex(c)

	st.set_normal(outward_n)
	st.set_color(Color.WHITE)
	st.set_uv(Vector2(0.0, 0.0))
	st.add_vertex(a)
	st.set_normal(outward_n)
	st.set_color(Color.WHITE)
	st.set_uv(Vector2(1.0, 1.0))
	st.add_vertex(c)
	st.set_normal(outward_n)
	st.set_color(Color.WHITE)
	st.set_uv(Vector2(0.0, 1.0))
	st.add_vertex(d)


## Convenience helper for horizontal destructible floor/ceiling slabs (size.x = E-W, size.y = thickness, size.z = N-S).
func register_floor_slab(
	building_id: String,
	center: Vector3,
	size_x: float,
	size_z: float,
	thickness: float,
	material_key: String = "terrazzo",
	block_size: float = 0.65
) -> int:
	# Rotate panel basis so panel +X = world +X, panel +Y = world +Z, panel +Z = world -Y (normal vertical)
	var b := Basis(Vector3(1.0, 0.0, 0.0), Vector3(0.0, 0.0, 1.0), Vector3(0.0, -1.0, 0.0))
	var origin := center - Vector3(size_x * 0.5, 0.0, size_z * 0.5)
	return register_wall_panel(
		building_id,
		origin,
		b,
		size_x,
		size_z,
		thickness,
		material_key,
		block_size,
		block_size,
		true,
		true,
		true,
		[]
	)


## Registers a standalone destructible architectural prop / window frame / pillar / furniture piece.
## When support_panel_id >= 0, tracks surrounding panel masonry blocks so the prop automatically detaches
## if its supporting wall/opening collapses (zero floating window frames inside craters!).
func register_destructible_prop(
	building_id: String,
	body: StaticBody3D,
	visual_node: Node3D,
	hp: float,
	material_key: String,
	chunk_size: Vector3 = Vector3(0.7, 0.7, 0.7),
	mass: float = 55.0,
	support_panel_id: int = -1,
	support_rect: Rect2 = Rect2()
) -> int:
	var pid: int = _next_prop_id
	_next_prop_id += 1
	body.collision_layer = GameConfigScript.LAYER_DESTRUCTIBLE
	body.set_meta("destructible_prop_id", pid)
	body.set_meta("building_id", building_id)
	body.set_meta("material_key", material_key)

	var ring_cells := PackedInt32Array()
	var body_iid: int = body.get_instance_id()
	if support_panel_id >= 0 and support_panel_id < _panels.size() and support_rect.size.x > 0.01 and support_rect.size.y > 0.01:
		var spanel: Dictionary = _panels[support_panel_id]
		var cw: float = float(spanel["cell_w"])
		var ch: float = float(spanel["cell_h"])
		var expanded := support_rect.grow_individual(cw * 1.15, ch * 1.15, cw * 1.15, ch * 1.15)
		var local_pos_arr: Array[Vector3] = spanel["cell_local_pos"]
		for ci in range(local_pos_arr.size()):
			var lp: Vector3 = local_pos_arr[ci]
			if expanded.has_point(Vector2(lp.x, lp.y)):
				ring_cells.append(ci)
		var attached: Array[int] = spanel["attached_props"]
		attached.append(body_iid)

	_props[body_iid] = {
		"id": pid,
		"building_id": building_id,
		"body": body,
		"visual": visual_node,
		"hp": hp,
		"max_hp": hp,
		"alive": true,
		"material_key": material_key,
		"surface_tag": _get_material_surface_tag(material_key),
		"chunk_size": chunk_size,
		"mass": mass,
		"support_panel_id": support_panel_id,
		"ring_cells": ring_cells,
	}
	_total_block_count += 1
	return pid


# ---------------------------------------------------------------------------
# Public Damage & Explosion API
# ---------------------------------------------------------------------------
func damage_collider(
	collider: Object,
	shape_idx: int,
	damage: float,
	hit_pos: Vector3,
	hit_dir: Vector3,
	attacker_id: String = "",
	attacker_name: String = "",
	source: String = "weapon",
	attacker_node: Node3D = null
) -> Dictionary:
	if collider == null or damage <= 0.0:
		return {"hit": false, "destroyed": 0}

	# 1. Check destructible tree trunk
	if collider is Node and (collider as Node).has_meta("destructible_tree_id"):
		if tree_manager != null and tree_manager.has_method("damage_tree"):
			var tid: String = str((collider as Node).get_meta("destructible_tree_id"))
			var felled: bool = tree_manager.damage_tree(tid, damage, hit_pos, hit_dir, attacker_id, attacker_name, attacker_node)
			return {"hit": true, "destroyed": 1 if felled else 0, "surface": "wood", "tree_felled": felled}

	# 2. Check standalone destructible prop
	var cid: int = collider.get_instance_id()
	if _props.has(cid):
		return _damage_prop(_props[cid], damage, hit_pos, hit_dir, attacker_id, attacker_name, attacker_node)

	# 3. Check fine-grained destructible wall/slab grid panel
	if not _body_to_panel.has(cid):
		return {"hit": false, "destroyed": 0}

	var panel_idx: int = int(_body_to_panel[cid])
	var panel: Dictionary = _panels[panel_idx]
	var cell_idx: int = _resolve_cell_index(panel, collider as StaticBody3D, shape_idx, hit_pos)
	if cell_idx < 0:
		return {"hit": false, "destroyed": 0}

	var cell_alive: PackedByteArray = panel["cell_alive"]
	if cell_alive[cell_idx] == 0:
		return {"hit": false, "destroyed": 0}

	var cell_hp: PackedFloat32Array = panel["cell_hp"]
	cell_hp[cell_idx] -= damage
	var cell_wpos: Vector3 = (panel["cell_world_pos"] as Array[Vector3])[cell_idx]
	var surface_tag: String = panel["surface_tag"]
	var building_id: String = panel["building_id"]

	var ge := _events()
	if ge != null:
		ge.block_damaged.emit(building_id, cell_wpos, damage, surface_tag)

	var destroyed_count: int = 0
	if cell_hp[cell_idx] <= 0.0:
		_destroy_panel_cell(panel, cell_idx, hit_dir.normalized() * clampf(damage * 0.14, 3.5, 11.0), attacker_id, attacker_name, attacker_node, true)
		destroyed_count = 1
		# Glass panes sympathetically shatter immediate adjacent glass cells for realistic window bursts!
		if bool(panel["is_glass"]) and damage >= 10.0:
			destroyed_count += _shatter_neighbor_glass(panel, cell_idx, hit_dir, attacker_id, attacker_name, attacker_node)
		# Shotgun / heavy caliber splash chips 20% damage to immediate neighbors for organic chipped peepholes
		elif source == "shotgun" or damage >= 48.0:
			_chip_neighbor_cells(panel, cell_idx, damage * 0.32)

		_check_panel_structural_support(panel, cell_wpos, attacker_id, attacker_name, attacker_node)

		if ge != null:
			ge.blocks_destroyed.emit(building_id, destroyed_count, cell_wpos, surface_tag)
			var sfx_id := "glass_shatter" if bool(panel["is_glass"]) else "brick_crumble"
			ge.sfx_requested.emit(sfx_id, cell_wpos, -2.0, _rng.randf_range(0.88, 1.15))
	else:
		_mark_cell_cracked_visual(panel, cell_idx)

	return {
		"hit": true,
		"destroyed": destroyed_count,
		"surface": surface_tag,
		"building_id": building_id,
		"world_pos": cell_wpos,
	}


func apply_explosion(
	center: Vector3,
	radius: float,
	max_damage: float,
	attacker_id: String = "",
	attacker_name: String = "",
	source_node: Node3D = null,
	impulse_strength: float = 24.0
) -> Dictionary:
	var total_destroyed: int = 0
	var total_collapsed: int = 0
	var affected_buildings: Dictionary = {}

	# 1. Carve organic jagged circular craters across all fine-grained panels inside blast sphere
	for panel in _panels:
		if int(panel["alive_count"]) <= 0:
			continue
		var p_center: Vector3 = panel["center"]
		var p_rad: float = float(panel["bounding_radius"])
		if p_center.distance_to(center) > radius + p_rad:
			continue

		var cell_alive: PackedByteArray = panel["cell_alive"]
		var cell_hp: PackedFloat32Array = panel["cell_hp"]
		var cell_wpos_arr: Array[Vector3] = panel["cell_world_pos"]
		var panel_destroyed_cells: Array[int] = []
		var blast_radius_sq: float = (radius * 1.18) * (radius * 1.18)

		for i in range(cell_alive.size()):
			if cell_alive[i] == 0:
				continue
			var cpos: Vector3 = cell_wpos_arr[i]
			var dist_sq: float = cpos.distance_squared_to(center)
			if dist_sq > blast_radius_sq:
				continue
			var dist: float = sqrt(dist_sq)
			# Organic jagged crater boundary (slight deterministic noise per cell!)
			var jagged_mult: float = 0.84 + 0.32 * absf(sin(cpos.x * 3.7 + cpos.y * 5.3 + cpos.z * 4.1))
			var eff_radius: float = radius * jagged_mult
			if dist > eff_radius:
				continue

			var falloff: float = clampf(1.0 - (dist / eff_radius), 0.0, 1.0)
			var cell_dmg: float = max_damage * (0.25 + 0.75 * falloff * falloff)
			cell_hp[i] -= cell_dmg
			if cell_hp[i] <= 0.0:
				panel_destroyed_cells.append(i)
			else:
				_mark_cell_cracked_visual(panel, i)

		if not panel_destroyed_cells.is_empty():
			# Cluster debris spawning so large explosions spawn punchy heavy multi-brick rubble chunks
			# while staying silky smooth under the active debris cap!
			var stride: int = maxi(1, int(ceil(float(panel_destroyed_cells.size()) / 14.0)))
			for k in range(panel_destroyed_cells.size()):
				var cidx: int = panel_destroyed_cells[k]
				var cpos: Vector3 = cell_wpos_arr[cidx]
				var out_dir: Vector3 = (cpos - center)
				var d: float = maxf(out_dir.length(), 0.25)
				out_dir = (out_dir / d) + Vector3(0.0, 0.32, 0.0)
				var speed: float = clampf(impulse_strength * (1.0 - d / (radius * 1.35)) * _rng.randf_range(0.55, 1.05), 4.5, 22.0)
				var spawn_chunk: bool = (k % stride == 0)
				var chunk_scale: float = 1.0 if stride == 1 else clampf(1.0 + float(stride - 1) * 0.22, 1.15, 1.85)
				_destroy_panel_cell(panel, cidx, out_dir.normalized() * speed, attacker_id, attacker_name, source_node, spawn_chunk, chunk_scale)

			total_destroyed += panel_destroyed_cells.size()
			var b_id: String = panel["building_id"]
			affected_buildings[b_id] = int(affected_buildings.get(b_id, 0)) + panel_destroyed_cells.size()
			total_collapsed += _check_panel_structural_support(panel, center, attacker_id, attacker_name, source_node)

	# 2. Damage standalone destructible props inside blast radius (accounting for prop extent!)
	for pid_key in _props.keys():
		var prop: Dictionary = _props[pid_key]
		if not bool(prop["alive"]):
			continue
		var body: StaticBody3D = prop["body"]
		if not is_instance_valid(body):
			continue
		var ppos: Vector3 = body.global_position
		var csize: Vector3 = prop["chunk_size"]
		var half_ext: float = maxf(csize.x, maxf(csize.y, csize.z)) * 0.65
		var eff_dist: float = maxf(0.0, ppos.distance_to(center) - half_ext)
		if eff_dist > radius * 1.15:
			continue
		var falloff: float = clampf(1.0 - eff_dist / (radius * 1.15), 0.15, 1.0)
		var out_dir: Vector3 = (ppos - center)
		out_dir = out_dir.normalized() if out_dir.length_squared() > 0.001 else Vector3.UP
		var res := _damage_prop(prop, max_damage * falloff, ppos, out_dir, attacker_id, attacker_name, source_node)
		total_destroyed += int(res.get("destroyed", 0))

	# 3. Blast nearby existing RigidBody3D debris outward (chain-reaction rubble scatter!)
	for entry in _active_debris:
		var rb: RigidBody3D = entry["body"]
		if not is_instance_valid(rb):
			continue
		var diff: Vector3 = rb.global_position - center
		var dist: float = diff.length()
		if dist < radius * 1.4 and dist > 0.05:
			var falloff: float = 1.0 - dist / (radius * 1.4)
			var push_dir: Vector3 = (diff / dist + Vector3(0.0, 0.45, 0.0)).normalized()
			rb.apply_central_impulse(push_dir * rb.mass * impulse_strength * 0.45 * falloff)
			entry["attacker_id"] = attacker_id
			entry["attacker_name"] = attacker_name
			entry["attacker_node"] = source_node

	# 4. Fell/damage destructible USTC trees inside blast radius
	var trees_felled: int = 0
	if tree_manager != null and tree_manager.has_method("apply_explosion"):
		trees_felled = int(tree_manager.apply_explosion(center, radius, max_damage, attacker_id, attacker_name, source_node))

	var ge := _events()
	if total_destroyed > 0 and ge != null:
		for b_id in affected_buildings.keys():
			ge.blocks_destroyed.emit(str(b_id), int(affected_buildings[b_id]), center, "brick")

	return {
		"destroyed": total_destroyed,
		"collapsed_queued": total_collapsed,
		"trees_felled": trees_felled,
	}


func _on_explosion_requested(
	position: Vector3,
	radius: float,
	structural_damage: float,
	impulse: float,
	source: Node3D,
	_weapon_id: String
) -> void:
	var att_id: String = ""
	var att_name: String = ""
	if source != null and is_instance_valid(source):
		if source.get("actor_id") != null:
			att_id = str(source.get("actor_id"))
		elif source.name != "":
			att_id = source.name
		if source.get("actor_name") != null:
			att_name = str(source.get("actor_name"))
		else:
			att_name = att_id
	apply_explosion(position, radius, structural_damage, att_id, att_name, source, impulse)


# ---------------------------------------------------------------------------
# Internal Cell Damage, Structural BFS Collapse & Prop Shatter
# ---------------------------------------------------------------------------
func _resolve_cell_index(panel: Dictionary, body: StaticBody3D, shape_idx: int, hit_pos: Vector3) -> int:
	if body != null and shape_idx >= 0:
		var oid: int = body.shape_find_owner(shape_idx)
		var owner_to_cell: Dictionary = panel["owner_to_cell"]
		if owner_to_cell.has(oid):
			return int(owner_to_cell[oid])

	# Fallback: transform hit_pos into panel-local coordinates and locate nearest alive cell
	var local_hit: Vector3 = (panel["inv_basis"] as Basis) * (hit_pos - (panel["origin"] as Vector3))
	var cols: int = int(panel["cols"])
	var rows: int = int(panel["rows"])
	var c: int = clampi(int(floor(local_hit.x / float(panel["cell_w"]))), 0, cols - 1)
	var r: int = clampi(int(floor(local_hit.y / float(panel["cell_h"]))), 0, rows - 1)
	var grid_to_cell: PackedInt32Array = panel["grid_to_cell"]
	var cell_alive: PackedByteArray = panel["cell_alive"]
	var direct: int = grid_to_cell[r * cols + c]
	if direct >= 0 and cell_alive[direct] == 1:
		return direct

	# Search 3x3 neighborhood if direct hit landed on mortar gap or recently broken cell
	var best_idx: int = -1
	var best_d2: float = 1e9
	var cell_wpos_arr: Array[Vector3] = panel["cell_world_pos"]
	for dr in range(-1, 2):
		var rr: int = r + dr
		if rr < 0 or rr >= rows:
			continue
		for dc in range(-1, 2):
			var cc: int = c + dc
			if cc < 0 or cc >= cols:
				continue
			var cand: int = grid_to_cell[rr * cols + cc]
			if cand >= 0 and cell_alive[cand] == 1:
				var d2: float = cell_wpos_arr[cand].distance_squared_to(hit_pos)
				if d2 < best_d2:
					best_d2 = d2
					best_idx = cand
	return best_idx


func _mark_cell_cracked_visual(panel: Dictionary, cell_idx: int) -> void:
	var cell_hp: PackedFloat32Array = panel["cell_hp"]
	var max_hp: float = float(panel["max_hp"])
	var ratio: float = clampf(cell_hp[cell_idx] / maxf(max_hp, 1.0), 0.0, 1.0)
	var mm: MultiMesh = panel["mm"]
	var base_col: Color = (panel["cell_base_colors"] as Array[Color])[cell_idx]
	# Darken and char cracked masonry rim blocks
	var dark: float = lerpf(0.42, 1.0, ratio)
	mm.set_instance_color(cell_idx, Color(base_col.r * dark, base_col.g * dark * 0.96, base_col.b * dark * 0.92, base_col.a))
	# Slight structural shift/tilt on heavily cracked blocks
	if ratio < 0.65 and not bool(panel["is_glass"]):
		var lp: Vector3 = (panel["cell_local_pos"] as Array[Vector3])[cell_idx]
		var jitter_rot := Basis.from_euler(Vector3(
			_rng.randf_range(-0.045, 0.045),
			_rng.randf_range(-0.045, 0.045),
			_rng.randf_range(-0.055, 0.055)
		))
		var jitter_pos := lp + Vector3(_rng.randf_range(-0.015, 0.015), _rng.randf_range(-0.018, 0.008), _rng.randf_range(-0.02, 0.02))
		mm.set_instance_transform(cell_idx, Transform3D(jitter_rot, jitter_pos))


func _chip_neighbor_cells(panel: Dictionary, cell_idx: int, splash_dmg: float) -> void:
	var cols: int = int(panel["cols"])
	var rows: int = int(panel["rows"])
	var c: int = (panel["cell_cols"] as PackedInt32Array)[cell_idx]
	var r: int = (panel["cell_rows"] as PackedInt32Array)[cell_idx]
	var grid_to_cell: PackedInt32Array = panel["grid_to_cell"]
	var cell_alive: PackedByteArray = panel["cell_alive"]
	var cell_hp: PackedFloat32Array = panel["cell_hp"]
	var offsets: Array[Vector2i] = [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]
	for off in offsets:
		var nc: int = c + off.x
		var nr: int = r + off.y
		if nc >= 0 and nc < cols and nr >= 0 and nr < rows:
			var nidx: int = grid_to_cell[nr * cols + nc]
			if nidx >= 0 and cell_alive[nidx] == 1:
				cell_hp[nidx] = maxf(2.0, cell_hp[nidx] - splash_dmg)
				_mark_cell_cracked_visual(panel, nidx)


func _shatter_neighbor_glass(
	panel: Dictionary,
	cell_idx: int,
	hit_dir: Vector3,
	attacker_id: String,
	attacker_name: String,
	attacker_node: Node3D
) -> int:
	var cols: int = int(panel["cols"])
	var rows: int = int(panel["rows"])
	var c0: int = (panel["cell_cols"] as PackedInt32Array)[cell_idx]
	var r0: int = (panel["cell_rows"] as PackedInt32Array)[cell_idx]
	var grid_to_cell: PackedInt32Array = panel["grid_to_cell"]
	var cell_alive: PackedByteArray = panel["cell_alive"]
	var count: int = 0
	for dr in range(-1, 2):
		for dc in range(-1, 2):
			if dc == 0 and dr == 0:
				continue
			var nc: int = c0 + dc
			var nr: int = r0 + dr
			if nc >= 0 and nc < cols and nr >= 0 and nr < rows:
				var nidx: int = grid_to_cell[nr * cols + nc]
				if nidx >= 0 and cell_alive[nidx] == 1:
					_destroy_panel_cell(panel, nidx, hit_dir.normalized() * _rng.randf_range(2.5, 6.0), attacker_id, attacker_name, attacker_node, (count < 2), 0.75)
					count += 1
	return count


func _destroy_panel_cell(
	panel: Dictionary,
	cell_idx: int,
	launch_vel: Vector3,
	attacker_id: String,
	attacker_name: String,
	attacker_node: Node3D,
	spawn_chunk: bool = true,
	chunk_scale: float = 1.0
) -> void:
	var cell_alive: PackedByteArray = panel["cell_alive"]
	if cell_alive[cell_idx] == 0:
		return

	cell_alive[cell_idx] = 0
	panel["alive_count"] = maxi(0, int(panel["alive_count"]) - 1)
	_destroyed_block_count += 1

	# Hide MultiMesh instance immediately (zero rebuild cost)
	var mm: MultiMesh = panel["mm"]
	mm.set_instance_transform(cell_idx, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3(0.0, -500.0, 0.0)))

	# Disable Jolt shape owner so bullets/players/bots/debris pass cleanly through the breach!
	var body: StaticBody3D = panel["body"]
	var oid: int = (panel["cell_owner_ids"] as PackedInt32Array)[cell_idx]
	body.shape_owner_set_disabled(oid, true)

	if spawn_chunk:
		var wpos: Vector3 = (panel["cell_world_pos"] as Array[Vector3])[cell_idx]
		var mat_key: String = panel["material_key"]
		var cw: float = float(panel["cell_w"]) * chunk_scale
		var ch: float = float(panel["cell_h"]) * chunk_scale
		var ct: float = float(panel["thickness"]) * clampf(chunk_scale, 0.9, 1.35)
		var size := Vector3(cw, ch, ct)
		var mass: float = clampf(_get_material_block_mass(mat_key) * chunk_scale * chunk_scale, 6.0, 220.0)
		var ang := Vector3(_rng.randf_range(-5.5, 5.5), _rng.randf_range(-5.5, 5.5), _rng.randf_range(-5.5, 5.5))
		spawn_debris_chunk(wpos, size, mat_key, mass, launch_vel, ang, attacker_id, attacker_name, attacker_node)


## Weighted Structural Support BFS: detects unsupported overhanging arches, upper columns, or floor spans!
func _check_panel_structural_support(
	panel: Dictionary,
	epicenter: Vector3,
	attacker_id: String,
	attacker_name: String,
	attacker_node: Node3D
) -> int:
	var alive_count: int = int(panel["alive_count"])
	if alive_count <= 0:
		_check_attached_props_support(panel, attacker_id, attacker_name, attacker_node)
		return 0
	var is_slab: bool = bool(panel["is_horizontal_slab"])
	var anchored_bottom: bool = bool(panel["anchored_bottom"])
	var anchored_sides: bool = bool(panel["anchored_sides"])
	# Window-frame-mounted glass batches are supported by their window mullions; skip whole-wall BFS collapse.
	if bool(panel["is_glass"]) and not anchored_bottom and not anchored_sides:
		return 0

	var cols: int = int(panel["cols"])
	var rows: int = int(panel["rows"])
	var grid_to_cell: PackedInt32Array = panel["grid_to_cell"]
	var cell_alive: PackedByteArray = panel["cell_alive"]
	var cell_cols: PackedInt32Array = panel["cell_cols"]
	var cell_rows: PackedInt32Array = panel["cell_rows"]
	var total_cells: int = cell_alive.size()

	var max_cost: int = 10 if is_slab else (6 if bool(panel["is_glass"]) else 13)

	var dist_cost := PackedInt32Array()
	dist_cost.resize(total_cells)
	dist_cost.fill(999999)

	# Bucketed queue (Dijkstra-lite with small integer weights 1..5 -> O(N) ultra-fast!)
	var queue: Array[int] = []
	for i in range(total_cells):
		if cell_alive[i] == 0:
			continue
		var c: int = cell_cols[i]
		var r: int = cell_rows[i]
		var is_anchor: bool = false
		if is_slab:
			if c == 0 or c == cols - 1 or r == 0 or r == rows - 1:
				is_anchor = true
		else:
			if anchored_bottom and r == 0:
				is_anchor = true
			elif anchored_sides and (c == 0 or c == cols - 1):
				is_anchor = true
		if is_anchor:
			dist_cost[i] = 0
			queue.append(i)

	var head: int = 0
	var dirs: Array[Vector2i] = [Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1)]
	while head < queue.size():
		var cur: int = queue[head]
		head += 1
		var cur_cost: int = dist_cost[cur]
		if cur_cost >= max_cost:
			continue
		var cc: int = cell_cols[cur]
		var rr: int = cell_rows[cur]
		for d in dirs:
			var nc: int = cc + d.x
			var nr: int = rr + d.y
			if nc < 0 or nc >= cols or nr < 0 or nr >= rows:
				continue
			var nidx: int = grid_to_cell[nr * cols + nc]
			if nidx < 0 or cell_alive[nidx] == 0:
				continue
			var step_cost: int = SUPPORT_COST_SLAB
			if not is_slab:
				if d.y > 0:
					step_cost = SUPPORT_COST_UP
				elif d.y < 0:
					step_cost = SUPPORT_COST_DOWN
				else:
					step_cost = SUPPORT_COST_SIDE
			var ncost: int = cur_cost + step_cost
			if ncost < dist_cost[nidx] and ncost <= max_cost:
				dist_cost[nidx] = ncost
				queue.append(nidx)

	# Queue unsupported cells for staggered cinematic collapse!
	var unsupported: Array[int] = []
	var cell_wpos_arr: Array[Vector3] = panel["cell_world_pos"]
	var center_acc := Vector3.ZERO
	for i in range(total_cells):
		if cell_alive[i] == 1 and dist_cost[i] > max_cost:
			unsupported.append(i)
			center_acc += cell_wpos_arr[i]

	if unsupported.is_empty():
		_check_attached_props_support(panel, attacker_id, attacker_name, attacker_node)
		return 0

	var collapse_center: Vector3 = center_acc / float(unsupported.size())
	var stride: int = maxi(1, int(ceil(float(unsupported.size()) / 12.0)))
	for k in range(unsupported.size()):
		var cidx: int = unsupported[k]
		var wpos: Vector3 = cell_wpos_arr[cidx]
		var dist_epicenter: float = wpos.distance_to(epicenter)
		var delay: float = clampf(0.05 + dist_epicenter * 0.035 + _rng.randf_range(0.0, 0.08), 0.04, 0.42)
		_pending_collapses.append({
			"panel_id": int(panel["id"]),
			"cell_idx": cidx,
			"delay": delay,
			"spawn_chunk": (k % stride == 0),
			"chunk_scale": 1.15 if stride == 1 else clampf(1.25 + float(stride - 1) * 0.25, 1.3, 2.0),
			"attacker_id": attacker_id,
			"attacker_name": attacker_name,
			"attacker_node": attacker_node,
		})

	_check_attached_props_support(panel, attacker_id, attacker_name, attacker_node)
	var ge := _events()
	if ge != null:
		ge.structural_collapse_triggered.emit(str(panel["building_id"]), unsupported.size(), collapse_center)
		ge.sfx_requested.emit("brick_crumble", collapse_center, 1.5, _rng.randf_range(0.82, 0.98))
	return unsupported.size()


func _check_attached_props_support(
	panel: Dictionary,
	attacker_id: String,
	attacker_name: String,
	attacker_node: Node3D
) -> void:
	var attached: Array[int] = panel.get("attached_props", [])
	if attached.is_empty():
		return
	var cell_alive: PackedByteArray = panel["cell_alive"]
	for body_iid in attached:
		if not _props.has(body_iid):
			continue
		var prop: Dictionary = _props[body_iid]
		if not bool(prop["alive"]):
			continue
		var ring_cells: PackedInt32Array = prop.get("ring_cells", PackedInt32Array())
		if ring_cells.is_empty():
			continue
		var alive_ring: int = 0
		for ci in ring_cells:
			if ci >= 0 and ci < cell_alive.size() and cell_alive[ci] == 1:
				alive_ring += 1
		if float(alive_ring) / float(ring_cells.size()) < 0.45:
			var body: StaticBody3D = prop["body"]
			var bpos: Vector3 = body.global_position if is_instance_valid(body) else (panel["center"] as Vector3)
			_damage_prop(prop, float(prop["hp"]) + 10.0, bpos, Vector3(0.0, -0.4, 0.0), attacker_id, attacker_name, attacker_node)


func _process_pending_collapses(delta: float) -> void:
	var touched_panels: Dictionary = {}
	var last_att_id: String = ""
	var last_att_name: String = ""
	var last_att_node: Node3D = null
	var i: int = _pending_collapses.size() - 1
	while i >= 0:
		var item: Dictionary = _pending_collapses[i]
		item["delay"] = float(item["delay"]) - delta
		if float(item["delay"]) <= 0.0:
			var pid: int = int(item["panel_id"])
			var cidx: int = int(item["cell_idx"])
			if pid >= 0 and pid < _panels.size():
				var panel: Dictionary = _panels[pid]
				var vel := Vector3(_rng.randf_range(-1.6, 1.6), -1.8, _rng.randf_range(-1.6, 1.6))
				last_att_id = str(item["attacker_id"])
				last_att_name = str(item["attacker_name"])
				last_att_node = item["attacker_node"] as Node3D
				_destroy_panel_cell(
					panel,
					cidx,
					vel,
					last_att_id,
					last_att_name,
					last_att_node,
					bool(item["spawn_chunk"]),
					float(item["chunk_scale"])
				)
				touched_panels[pid] = true
			_pending_collapses.remove_at(i)
		i -= 1
	for pid in touched_panels.keys():
		_check_attached_props_support(_panels[int(pid)], last_att_id, last_att_name, last_att_node)


func _damage_prop(
	prop: Dictionary,
	damage: float,
	hit_pos: Vector3,
	hit_dir: Vector3,
	attacker_id: String,
	attacker_name: String,
	attacker_node: Node3D
) -> Dictionary:
	if not bool(prop["alive"]):
		return {"hit": false, "destroyed": 0}

	prop["hp"] = float(prop["hp"]) - damage
	var surface_tag: String = prop["surface_tag"]
	var building_id: String = prop["building_id"]
	var ge := _events()
	if ge != null:
		ge.block_damaged.emit(building_id, hit_pos, damage, surface_tag)

	if float(prop["hp"]) <= 0.0:
		prop["alive"] = false
		_destroyed_block_count += 1
		var body: StaticBody3D = prop["body"]
		var visual: Node3D = prop["visual"]
		var base_pos: Vector3 = body.global_position
		body.collision_layer = 0
		if is_instance_valid(visual):
			visual.visible = false
		# Shatter into 3-4 jagged heavy rubble chunks!
		var csize: Vector3 = prop["chunk_size"]
		var total_mass: float = float(prop["mass"])
		for k in range(3):
			var off := Vector3(_rng.randf_range(-0.35, 0.35), _rng.randf_range(0.1, 0.65), _rng.randf_range(-0.35, 0.35))
			var v := (hit_dir.normalized() + Vector3(_rng.randf_range(-0.5, 0.5), 0.45, _rng.randf_range(-0.5, 0.5))).normalized() * _rng.randf_range(4.0, 10.5)
			var ang := Vector3(_rng.randf_range(-5.0, 5.0), _rng.randf_range(-5.0, 5.0), _rng.randf_range(-5.0, 5.0))
			spawn_debris_chunk(base_pos + off, csize * _rng.randf_range(0.65, 0.95), str(prop["material_key"]), total_mass * 0.4, v, ang, attacker_id, attacker_name, attacker_node)
		if ge != null:
			ge.blocks_destroyed.emit(building_id, 1, base_pos, surface_tag)
			ge.sfx_requested.emit("brick_crumble", base_pos, 0.0, _rng.randf_range(0.82, 1.05))
		return {"hit": true, "destroyed": 1, "surface": surface_tag}

	return {"hit": true, "destroyed": 0, "surface": surface_tag}


# ---------------------------------------------------------------------------
# Tier 2 — Heavy Jolt RigidBody3D Debris Chunks with Kinetic Crush Damage
# ---------------------------------------------------------------------------
func spawn_debris_chunk(
	world_pos: Vector3,
	size: Vector3,
	material_key: String,
	mass: float,
	velocity: Vector3,
	ang_vel: Vector3,
	attacker_id: String = "",
	attacker_name: String = "",
	attacker_node: Node3D = null
) -> RigidBody3D:
	# Enforce hard cap for silky 60-120 FPS by retiring oldest settled debris first
	while _active_debris.size() >= MAX_ACTIVE_DEBRIS:
		_retire_oldest_debris()

	var variant: int = _rng.randi_range(0, _chunk_meshes.size() - 1)
	var rb := RigidBody3D.new()
	rb.name = "DebrisChunk"
	rb.collision_layer = GameConfigScript.LAYER_DEBRIS
	rb.collision_mask = GameConfigScript.LAYER_WORLD | GameConfigScript.LAYER_DESTRUCTIBLE | GameConfigScript.LAYER_DEBRIS | GameConfigScript.LAYER_PLAYER | GameConfigScript.LAYER_BOT
	rb.mass = clampf(mass, 4.0, 260.0)
	rb.gravity_scale = 1.0
	rb.linear_damp = 0.08
	rb.angular_damp = 0.14
	rb.contact_monitor = true
	rb.max_contacts_reported = 4
	rb.can_sleep = true

	var scale_vec := Vector3(
		clampf(size.x, 0.22, 1.65),
		clampf(size.y, 0.18, 1.45),
		clampf(size.z, 0.16, 1.35)
	)

	var mi := MeshInstance3D.new()
	mi.mesh = _chunk_meshes[variant]
	mi.material_override = _get_fracture_material(material_key)
	mi.scale = scale_vec
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	rb.add_child(mi)

	var cs := CollisionShape3D.new()
	# BoxShape3D scaled to chunk size is rock-solid in Jolt with zero non-uniform convex scaling issues
	var cbox := BoxShape3D.new()
	cbox.size = scale_vec * 0.88
	cs.shape = cbox
	rb.add_child(cs)

	_debris_root.add_child(rb)
	rb.global_position = world_pos
	rb.rotation = Vector3(_rng.randf_range(0.0, TAU), _rng.randf_range(0.0, TAU), _rng.randf_range(0.0, TAU))
	rb.linear_velocity = velocity
	rb.angular_velocity = ang_vel

	var entry: Dictionary = {
		"body": rb,
		"mesh_node": mi,
		"base_scale": scale_vec,
		"age": 0.0,
		"lifetime": DEBRIS_LIFETIME + _rng.randf_range(-2.0, 2.5),
		"spawn_y": world_pos.y,
		"mass": rb.mass,
		"prev_velocity": velocity,
		"attacker_id": attacker_id,
		"attacker_name": attacker_name,
		"attacker_node": attacker_node,
	}
	_active_debris.append(entry)

	rb.body_entered.connect(_on_debris_body_entered.bind(entry))
	return rb


func _on_debris_body_entered(other: Node, entry: Dictionary) -> void:
	if other == null or not is_instance_valid(other):
		return
	var rb: RigidBody3D = entry["body"]
	if not is_instance_valid(rb):
		return

	var victim: Node3D = _resolve_crush_victim(other)
	if victim == null:
		return

	var mass: float = float(entry["mass"])
	if mass < CRUSH_MIN_MASS:
		return

	var victim_vel := Vector3.ZERO
	if victim is CharacterBody3D:
		victim_vel = (victim as CharacterBody3D).velocity
	# Use pre-impact closing velocity because Jolt resolves bounce impulse before emitting body_entered!
	var prev_vel: Vector3 = entry.get("prev_velocity", rb.linear_velocity)
	var rel_now: Vector3 = rb.linear_velocity - victim_vel
	var rel_pre: Vector3 = prev_vel - victim_vel
	var best_rel: Vector3 = rel_pre if rel_pre.length_squared() >= rel_now.length_squared() else rel_now
	var speed: float = best_rel.length()
	if speed <= CRUSH_MIN_SPEED:
		return

	var now: float = Time.get_ticks_msec() * 0.001
	var vid: int = victim.get_instance_id()
	if _victim_crush_times.has(vid) and (now - float(_victim_crush_times[vid])) < CRUSH_COOLDOWN_SEC:
		return
	_victim_crush_times[vid] = now

	var fall_bonus: float = clampf(maxf(0.0, float(entry["spawn_y"]) - victim.global_position.y) * 2.5, 0.0, 20.0)
	var dmg: float = clampf(mass * speed * 0.16 + fall_bonus, CRUSH_MIN_DAMAGE, CRUSH_MAX_DAMAGE)
	var contact_pos: Vector3 = (rb.global_position + victim.global_position) * 0.5
	var impulse: Vector3 = best_rel.normalized() * clampf(mass * speed * 0.05, 3.0, 14.0)
	var att_id: String = str(entry["attacker_id"])
	var att_name: String = str(entry["attacker_name"])
	var att_node: Node3D = entry["attacker_node"] as Node3D

	if victim.has_method("take_damage"):
		victim.call("take_damage", dmg, "debris", att_id, att_name, contact_pos, impulse, false)

	var ge := _events()
	if ge != null:
		ge.debris_crush_impact.emit(victim, rb, dmg, contact_pos, att_node)
		ge.sfx_requested.emit("debris_crush", contact_pos, 1.0, _rng.randf_range(0.84, 1.08))


func _resolve_crush_victim(node: Node) -> Node3D:
	if node.has_meta("bot_owner"):
		var owner_node: Variant = node.get_meta("bot_owner")
		if owner_node is Node3D and is_instance_valid(owner_node):
			return owner_node as Node3D
	if node is Node3D and (node.is_in_group("combatants") or node.is_in_group("player") or node.is_in_group("bots") or node.has_method("take_damage")):
		return node as Node3D
	return null


func _process_active_debris(delta: float) -> void:
	var i: int = _active_debris.size() - 1
	while i >= 0:
		var entry: Dictionary = _active_debris[i]
		var rb: RigidBody3D = entry["body"]
		if not is_instance_valid(rb):
			_active_debris.remove_at(i)
			i -= 1
			continue

		var age: float = float(entry["age"]) + delta
		entry["age"] = age
		entry["prev_velocity"] = rb.linear_velocity
		var life: float = float(entry["lifetime"])

		# Cleanly shrink & fade out during final 1.2s
		if age >= life - 1.2:
			var t: float = clampf((life - age) / 1.2, 0.01, 1.0)
			var mi: MeshInstance3D = entry["mesh_node"]
			if is_instance_valid(mi):
				mi.scale = (entry["base_scale"] as Vector3) * t

		if age >= life or rb.global_position.y < -25.0:
			rb.queue_free()
			_active_debris.remove_at(i)
		i -= 1


func _retire_oldest_debris() -> void:
	if _active_debris.is_empty():
		return
	# Prefer retiring an older settled/slow chunk so fast midair crush chunks stay alive
	var best_idx: int = 0
	for i in range(mini(16, _active_debris.size())):
		var rb: RigidBody3D = _active_debris[i]["body"]
		if is_instance_valid(rb) and rb.linear_velocity.length_squared() < 1.2:
			best_idx = i
			break
	var victim_entry: Dictionary = _active_debris[best_idx]
	var vrb: RigidBody3D = victim_entry["body"]
	if is_instance_valid(vrb):
		vrb.queue_free()
	_active_debris.remove_at(best_idx)


# ---------------------------------------------------------------------------
# Public Inspection & Reset API
# ---------------------------------------------------------------------------
func get_active_debris_count() -> int:
	return _active_debris.size()


func get_destroyed_block_count() -> int:
	return _destroyed_block_count


func get_total_block_count() -> int:
	return _total_block_count


func get_panel_count() -> int:
	return _panels.size()


func reset() -> void:
	_pending_collapses.clear()
	_victim_crush_times.clear()

	# Clear all active dynamic debris
	for entry in _active_debris:
		var rb: RigidBody3D = entry["body"]
		if is_instance_valid(rb):
			rb.queue_free()
	_active_debris.clear()

	# Restore every fine-grained panel block & Jolt collision shape owner
	for panel in _panels:
		var mm: MultiMesh = panel["mm"]
		var body: StaticBody3D = panel["body"]
		var cell_alive: PackedByteArray = panel["cell_alive"]
		var cell_hp: PackedFloat32Array = panel["cell_hp"]
		var cell_local_pos: Array[Vector3] = panel["cell_local_pos"]
		var cell_base_colors: Array[Color] = panel["cell_base_colors"]
		var cell_owner_ids: PackedInt32Array = panel["cell_owner_ids"]
		var max_hp: float = float(panel["max_hp"])

		for i in range(cell_alive.size()):
			cell_alive[i] = 1
			cell_hp[i] = max_hp
			mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, cell_local_pos[i]))
			mm.set_instance_color(i, cell_base_colors[i])
			body.shape_owner_set_disabled(cell_owner_ids[i], false)

		panel["alive_count"] = int(panel["total_count"])

	# Restore all destructible props
	for pid_key in _props.keys():
		var prop: Dictionary = _props[pid_key]
		prop["alive"] = true
		prop["hp"] = float(prop["max_hp"])
		var body: StaticBody3D = prop["body"]
		var visual: Node3D = prop["visual"]
		if is_instance_valid(body):
			body.collision_layer = GameConfigScript.LAYER_DESTRUCTIBLE
		if is_instance_valid(visual):
			visual.visible = true

	_destroyed_block_count = 0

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

signal wing_stress_warning(building_id: String, wing_id: String, center: Vector3, integrity: float)

const WING_STRESS_MARGIN_THRESHOLD: float = 0.38

const MAX_ACTIVE_DEBRIS_HIGH: int = 56
const MAX_ACTIVE_DEBRIS_PERF: int = 36
const MAX_DEBRIS_PER_EXPLOSION: int = 20
const MAX_LAUNCHED_PROPS_PER_EXPLOSION: int = 10
const MAX_LAUNCHED_BATCHED_PER_EXPLOSION: int = 10
const DEBRIS_LIFETIME: float = 5.2
const SMALL_DEBRIS_LIFETIME: float = 2.9
const SMALL_DEBRIS_SETTLED_GRACE: float = 0.72
const DEBRIS_FADE_DURATION: float = 0.60
const DEBRIS_SETTLE_SPEED_SQ: float = 0.09 # 0.30^2 m/s
const DEBRIS_SETTLE_TIME: float = 0.60
const CRUSH_MIN_OWN_SPEED: float = 5.8       # Debris's OWN speed required (NEVER victim walk/run speed!)
const CRUSH_MIN_IMPACT_SPEED: float = 4.6    # Directional velocity directly TOWARD victim required!
const CRUSH_ACTIVE_WINDOW_SEC: float = 3.0   # Post-blast active kinetic damage window
const CRUSH_FALL_SPEED_Y: float = -5.5       # Active downward fall threshold for upper-story collapse
const CRUSH_MIN_MASS: float = 14.0
const CRUSH_MIN_DAMAGE: float = 10.0
const CRUSH_MAX_DAMAGE: float = 58.0
const CRUSH_COOLDOWN_SEC: float = 0.35

const MAX_DEPLOYED_WALLS_PER_ACTOR: int = 0 # 0 = unlimited per player (no 3-wall cap!)
const MAX_DEPLOYED_WALLS_TOTAL: int = 96    # Generous global anti-OOM safety ring
const SUPPORT_COST_UP: int = 1
const SUPPORT_COST_SIDE: int = 3
const SUPPORT_COST_DOWN: int = 5
const SUPPORT_COST_SLAB: int = 2

var tree_manager: Node = null
var destructible_ground: Node = null

var _panels: Array[Dictionary] = []
var _panel_net_alias: Dictionary = {}     # String("w_" + wall_id) -> int(panel_idx)
var _deployed_walls: Array[Dictionary] = [] # Active deployed walls for FIFO cap retirement
var _body_to_panel: Dictionary = {}        # int(instance_id) -> int(panel_idx)
var _props: Dictionary = {}               # int(body_instance_id) -> Dictionary
var _prop_id_to_body_iid: Dictionary = {} # int(deterministic prop id) -> int(body_instance_id)
var _batched_groups: Array[Dictionary] = [] # GPU-instanced MultiMesh micro-props (bollards, bins, bikes) that blast into RigidBody3Ds!
var _batched_foliage_groups: Array[Dictionary] = [] # GPU-instanced MultiMesh shrubs/hedges with unscaled Jolt colliders!
var _wings: Dictionary = {}               # String(wing_id) -> Dictionary
var _panel_to_wing: Dictionary = {}       # int(panel_idx) -> Dictionary {wing_id, is_ground_support, floor_index}
var _panel_to_column: Dictionary = {}     # int(panel_idx) -> Dictionary {wing_id, col_id, world_pos, floor, is_ground, severed}
var _prop_to_wing: Dictionary = {}        # int(body_iid) -> Dictionary {wing_id, is_ground_support, support_weight, floor_index}
var _reactive_buildings: Array[Dictionary] = [] # Surrounding USTC-East.glb buildings that emit facade rubble spall on blast/hit!
var _pending_wing_cascades: Array[Dictionary] = []
var _collapsed_wing_count: int = 0
var _defer_wing_stress_checks: bool = false
var _deferred_stress_wings: Dictionary = {}
var _active_debris: Array[Dictionary] = []
var _pending_collapses: Array[Dictionary] = []
var _dirty_collider_panels: Dictionary = {} # int(panel_idx) -> true (debounced once-per-frame rebuild)
var _collider_flush_queued: bool = false
var _victim_crush_times: Dictionary = {}  # int(victim_instance_id) -> float(time_sec)
var _max_active_debris: int = MAX_ACTIVE_DEBRIS_HIGH
var _frame_debris_spawned: int = 0
const MAX_DEBRIS_RETIRE_PER_FRAME: int = 10

var _panels_root: Node3D
var _debris_root: Node3D
var _rubble_root: Node3D

var _total_block_count: int = 0
var _destroyed_block_count: int = 0
var _next_prop_id: int = 1
var _next_launch_uid: int = 1

var _instanced_materials: Dictionary = {} # material_key -> StandardMaterial3D (vertex_color_use_as_albedo=true)
var _fracture_materials: Dictionary = {}  # material_key -> StandardMaterial3D (exposed fractured core)
var _chunk_meshes: Array[ArrayMesh] = []
var _chunk_shapes: Array[ConvexPolygonShape3D] = []
var _rng := RandomNumberGenerator.new()
var _active_rng: RandomNumberGenerator = null


func _ready() -> void:
	name = "DestructionSystem"
	_rng.seed = 19580920 # USTC Founding Date: 1958-09-20!

	_panels_root = Node3D.new()
	_panels_root.name = "DestructiblePanels"
	add_child(_panels_root)

	_debris_root = Node3D.new()
	_debris_root.name = "ActiveDebris"
	add_child(_debris_root)

	_rubble_root = Node3D.new()
	_rubble_root.name = "CollapsedWingRubbleMounds"
	add_child(_rubble_root)

	_build_fractured_chunk_variants()

	var ge := _events()
	if ge != null:
		if not ge.explosion_requested.is_connected(_on_explosion_requested):
			ge.explosion_requested.connect(_on_explosion_requested)
		if ge.has_signal("graphics_preset_changed") and not ge.graphics_preset_changed.is_connected(_on_graphics_preset_changed):
			ge.graphics_preset_changed.connect(_on_graphics_preset_changed)


func _exit_tree() -> void:
	var ge := _events()
	if ge != null:
		if ge.explosion_requested.is_connected(_on_explosion_requested):
			ge.explosion_requested.disconnect(_on_explosion_requested)
		if ge.has_signal("graphics_preset_changed") and ge.graphics_preset_changed.is_connected(_on_graphics_preset_changed):
			ge.graphics_preset_changed.disconnect(_on_graphics_preset_changed)


func _on_graphics_preset_changed(preset_name: String) -> void:
	var p := preset_name.strip_edges().to_lower()
	_max_active_debris = MAX_ACTIVE_DEBRIS_PERF if (p == "performance" or p == "low" or p == "fast" or p == "medium" or p == "流畅") else MAX_ACTIVE_DEBRIS_HIGH
	while _active_debris.size() > _max_active_debris:
		_retire_oldest_debris()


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


func _is_client() -> bool:
	var nm := _net()
	return nm != null and bool(nm.call("is_client"))


func _is_offline() -> bool:
	var nm := _net()
	return nm == null or bool(nm.call("is_offline"))


func _get_rng() -> RandomNumberGenerator:
	return _active_rng if _active_rng != null else _rng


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


func _safe_mesh_instance(raw: Variant) -> MeshInstance3D:
	if is_instance_valid(raw) and raw is MeshInstance3D:
		return raw as MeshInstance3D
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


func _dispose_debris_entry(entry: Dictionary) -> void:
	var rb := _safe_rigidbody(entry.get("body", null))
	entry["body"] = null
	entry["mesh_node"] = null
	var cb: Variant = entry.get("body_entered_cb", null)
	entry["body_entered_cb"] = null
	if rb != null:
		rb.contact_monitor = false
		rb.max_contacts_reported = 0
		if cb is Callable and rb.body_entered.is_connected(cb as Callable):
			rb.body_entered.disconnect(cb as Callable)
		rb.queue_free()


func _physics_process(delta: float) -> void:
	_frame_debris_spawned = 0
	if not _pending_wing_cascades.is_empty():
		_process_pending_wing_cascades(delta)
	if not _pending_collapses.is_empty():
		_process_pending_collapses(delta)
	if not _dirty_collider_panels.is_empty():
		_flush_dirty_panel_colliders()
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
	# Calibrate architectural PBR relief & non-clipping albedos for dramatic afternoon sunlight vs cool sky shadows!
	match material_key:
		"red_brick", "red_brick_alt", "terracotta_tower":
			mat.albedo_color = Color(0.84, 0.61, 0.52, 1.0) if material_key != "terracotta_tower" else Color(0.74, 0.31, 0.21, 1.0)
			mat.roughness = 0.90
			if mat.normal_enabled:
				mat.normal_scale = 1.85
			if mat.ao_enabled:
				mat.ao_light_affect = 0.78
		"concrete":
			mat.albedo_color = Color(0.76, 0.77, 0.79, 1.0)
			mat.roughness = 0.88
			if mat.normal_enabled:
				mat.normal_scale = 1.28
			if mat.ao_enabled:
				mat.ao_light_affect = 0.72
		"mullion_white":
			mat.albedo_color = Color(0.82, 0.82, 0.80, 1.0)
			mat.roughness = 0.54
		"plaster_cream":
			mat.albedo_color = Color(0.86, 0.84, 0.79, 1.0)
			mat.roughness = 0.86
			if mat.normal_enabled:
				mat.normal_scale = 0.85
		"plaster_sage":
			mat.albedo_color = Color(0.70, 0.78, 0.70, 1.0)
			mat.roughness = 0.84
			if mat.normal_enabled:
				mat.normal_scale = 0.75
		"glass_window":
			mat.albedo_color = Color(0.06, 0.13, 0.22, 0.74)
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.roughness = 0.04
			mat.metallic = 0.42
		"glass_clear":
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.roughness = 0.04
			mat.metallic = 0.22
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
		"grass_clod", "grass", "lawn":
			mat = (al.call("get_material", "grass") as StandardMaterial3D).duplicate() as StandardMaterial3D
			mat.albedo_color = Color(0.36, 0.68, 0.22, 1.0)
			mat.roughness = 0.90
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
	# Moderate structural durability boost for campus building masonry (still clean to breach with
	# sustained rifle bursts, sniper, or Q Arcane Bomb), while player-deployed Barrier Walls keep
	# their dedicated 52.0 HP override in deploy_player_wall() untouched!
	var cfg: Dictionary = GameConfigScript.DESTRUCTION
	match material_key:
		"glass_window", "glass_clear":
			return float(cfg.get("glass_hp", 12.0))
		"plaster_cream", "plaster_sage":
			return maxf(54.0, float(cfg.get("plaster_hp", 35.0)) * 1.54)
		"wood", "h2o_slats":
			return maxf(56.0, float(cfg.get("wood_hp", 38.0)) * 1.47)
		"concrete", "concrete_dark", "granite_plaza", "granite_maroon", "terrazzo":
			return maxf(120.0, float(cfg.get("concrete_hp", 85.0)) * 1.41)
		_:
			return maxf(72.0, float(cfg.get("brick_hp", 45.0)) * 1.60)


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
		"grass_clod", "grass", "lawn":
			return "grass"
		"concrete", "concrete_dark", "granite_plaza", "granite_maroon", "terrazzo":
			return "concrete"
		"plaster_cream", "plaster_sage":
			return "plaster"
		_:
			return "brick"


# ---------------------------------------------------------------------------
# Tier 1 Registration — Fine Masonry Sub-Block Grid (~0.42m x 0.34m)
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
	block_w: float = 0.42,
	block_h: float = 0.34,
	is_horizontal_slab: bool = false,
	anchored_bottom: bool = true,
	anchored_sides: bool = true,
	openings: Array = [],
	is_ground_supported: bool = false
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

			# Keep horizontal floor/roof slabs perfectly flush (zero vertical step -> zero ceiling sunlight pinpricks!)
			# while giving vertical masonry blocks a tiny micro-offset only along face normal.
			var z_jitter: float = 0.0
			if not is_glass and not is_horizontal_slab:
				var parity: float = 1.0 if ((c + r) % 2 == 0) else -1.0
				z_jitter = parity * 0.0007
			var lp := Vector3(u_center, v_center, z_jitter)
			var wp: Vector3 = origin + panel_basis * lp
			cell_local_pos.append(lp)
			cell_world_pos.append(wp)

			# Rich architectural per-block contact AO, under-eave cornice shadow, window-reveal depth & natural weathering!
			var base_col := Color.WHITE
			if not is_glass:
				var arch_ao: float = 1.0
				if is_horizontal_slab:
					# Wall-junction edge occlusion around floor & roof slab perimeters
					var edge_d: float = minf(minf(u_center, width - u_center), minf(v_center, height - v_center))
					if edge_d < 1.10:
						arch_ao *= lerpf(0.80, 1.0, clampf(edge_d / 1.10, 0.0, 1.0))
				else:
					# 1. Grounding / splash contact AO at bottom of every wall story & foundation!
					if v_center < 1.05:
						var bot_floor: float = 0.66 if wp.y < 1.45 else 0.76
						arch_ao *= lerpf(bot_floor, 1.0, clampf(v_center / 1.05, 0.0, 1.0))
					# 2. Under-eave / under-slab cornice overhang shadow band along top of every story wall!
					var dist_top: float = height - v_center
					if dist_top < 0.85:
						arch_ao *= lerpf(0.70, 1.0, clampf(dist_top / 0.85, 0.0, 1.0))
					# 3. Structural corner & pilaster crevice occlusion at wall ends!
					var edge_u: float = minf(u_center, width - u_center)
					if edge_u < 0.65 and width > 1.6:
						arch_ao *= lerpf(0.82, 1.0, clampf(edge_u / 0.65, 0.0, 1.0))
					# 4. Recessed window / doorway reveal & sill rain-streak shading!
					if not openings.is_empty():
						var min_op_d: float = 99.0
						var under_sill: bool = false
						for op in openings:
							if op is Rect2:
								var r2 := op as Rect2
								var cx_op: float = clampf(u_center, r2.position.x, r2.position.x + r2.size.x)
								var cy_op: float = clampf(v_center, r2.position.y, r2.position.y + r2.size.y)
								var d_op: float = Vector2(u_center - cx_op, v_center - cy_op).length()
								if d_op < min_op_d:
									min_op_d = d_op
								if u_center >= r2.position.x - 0.14 and u_center <= r2.position.x + r2.size.x + 0.14:
									var below_sill: float = r2.position.y - v_center
									if below_sill > 0.0 and below_sill < 0.72:
										under_sill = true
						if min_op_d < 0.58:
							arch_ao *= lerpf(0.78, 1.0, clampf(min_op_d / 0.58, 0.0, 1.0))
						if under_sill:
							arch_ao *= 0.87
					# 5. Subtle street-canyon height sky-exposure gradient (lower stories sit slightly deeper in bounce shadow)
					arch_ao *= lerpf(0.90, 1.03, clampf(wp.y / 18.0, 0.0, 1.0))

				# Smooth world-space macro & micro masonry weathering (eliminates flat uniform wallpaper look!)
				var macro_w: float = (sin(wp.x * 0.17 + wp.z * 0.13) + cos(wp.y * 0.42 - wp.x * 0.09)) * 0.5
				var micro_w: float = sin(wp.x * 0.85 - wp.z * 0.73 + wp.y * 1.15) * 0.5
				if material_key == "plaster_cream" or material_key == "plaster_sage":
					var p_sh: float = clampf((1.0 + macro_w * 0.03 + _rng.randf_range(-0.015, 0.015)) * arch_ao, 0.68, 1.04)
					base_col = Color(p_sh, p_sh, p_sh * 0.99, 1.0)
				elif material_key == "red_brick" or material_key == "red_brick_alt" or material_key == "terracotta_tower":
					var checker: float = 0.024 if ((c + r) % 2 == 0) else -0.024
					var b_sh: float = clampf((1.0 + checker + macro_w * 0.075 + micro_w * 0.04 + _rng.randf_range(-0.045, 0.045)) * arch_ao, 0.62, 1.10)
					# Subtle kiln-fired warm/terracotta batch shift across brick walls
					var warm_t: float = clampf(macro_w * 0.035, -0.04, 0.04)
					base_col = Color(clampf(b_sh * (1.0 + warm_t), 0.55, 1.12), clampf(b_sh * (1.0 - warm_t * 0.35), 0.52, 1.08), clampf(b_sh * (1.0 - warm_t * 0.70), 0.50, 1.06), 1.0)
				else:
					var checker2: float = 0.020 if ((c + r) % 2 == 0) else -0.020
					var c_sh: float = clampf((1.0 + checker2 + macro_w * 0.065 + micro_w * 0.035 + _rng.randf_range(-0.035, 0.035)) * arch_ao, 0.64, 1.08)
					base_col = Color(c_sh, c_sh, clampf(c_sh * 1.01, 0.64, 1.09), 1.0)
			cell_base_colors.append(base_col)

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
	# Close hairline light-bleed grid gaps: exact 1.000x on horizontal slabs (zero coplanar seam pinpricks!),
	# 1.002x on opaque vertical masonry, exact 1.000x on glass.
	var gap_w: float = 1.000 if (is_glass or is_horizontal_slab) else 1.002
	var gap_h: float = 1.000 if (is_glass or is_horizontal_slab) else 1.002
	var use_dual_slab_mat: bool = (is_horizontal_slab and not is_ground_supported and material_key == "terrazzo")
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
	var panel_aabb := AABB(Vector3(-0.25, -0.25, -thickness * 0.5 - 0.25), Vector3(width + 0.5, height + 0.5, thickness + 0.5))
	mm.custom_aabb = panel_aabb
	mmi.custom_aabb = panel_aabb
	mmi.extra_cull_margin = 2.0
	mmi.visibility_range_end = 0.0
	mmi.ignore_occlusion_culling = true
	panel_node.add_child(mmi)

	# Jolt Physics StaticBody3D using lazy intact-box / greedy 2D merged strip colliders (40x+ fewer shapes!)
	var body := StaticBody3D.new()
	body.name = "PanelCollider"
	body.collision_layer = GameConfigScript.LAYER_DESTRUCTIBLE
	body.collision_mask = 0
	body.set_meta("destructible_panel_idx", panel_idx)
	body.set_meta("building_id", building_id)
	body.set_meta("material_key", material_key)
	panel_node.add_child(body)

	var cell_hp := PackedFloat32Array()
	cell_hp.resize(active_count)
	var cell_alive := PackedByteArray()
	cell_alive.resize(active_count)

	for i in range(active_count):
		var lp: Vector3 = cell_local_pos[i]
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, lp))
		mm.set_instance_color(i, cell_base_colors[i])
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
		"is_column": false,
		"is_horizontal_slab": is_horizontal_slab,
		"is_ground_supported": is_ground_supported,
		"is_solid_intact": (active_count == cols * rows),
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
		"merged_owner_ids": PackedInt32Array(),
		"collider_dirty": false,
		"was_damaged": false,
		"cell_hp": cell_hp,
		"cell_alive": cell_alive,
		"alive_count": active_count,
		"total_count": active_count,
		"attached_props": [] as Array[int],
	}

	_rebuild_panel_collider(panel_data)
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
	block_w: float = 0.42,
	block_h: float = 0.34,
	anchored_bottom: bool = true,
	anchored_sides: bool = true,
	openings: Array = [],
	is_ground_supported: bool = false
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
		openings,
		is_ground_supported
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
	pane_w: float = 0.42,
	pane_h: float = 0.38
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
	var glass_aabb := AABB(Vector3(-0.25, -0.25, -thickness * 0.5 - 0.25), Vector3(width + 0.5, height + 0.5, thickness + 0.5))
	mm.custom_aabb = glass_aabb
	mmi.custom_aabb = glass_aabb
	mmi.extra_cull_margin = 2.0
	mmi.visibility_range_end = 0.0
	mmi.ignore_occlusion_culling = true
	panel_node.add_child(mmi)

	var body := StaticBody3D.new()
	body.name = "GlassBatchCollider"
	body.collision_layer = GameConfigScript.LAYER_DESTRUCTIBLE
	body.collision_mask = 0
	body.set_meta("destructible_panel_idx", panel_idx)
	body.set_meta("building_id", building_id)
	body.set_meta("material_key", material_key)
	panel_node.add_child(body)

	var cell_hp := PackedFloat32Array()
	cell_hp.resize(active_count)
	var cell_alive := PackedByteArray()
	cell_alive.resize(active_count)

	for i in range(active_count):
		var lp: Vector3 = cell_local_pos[i]
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, lp))
		mm.set_instance_color(i, Color.WHITE)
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
		"is_solid_intact": false,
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
		"merged_owner_ids": PackedInt32Array(),
		"collider_dirty": false,
		"was_damaged": false,
		"cell_hp": cell_hp,
		"cell_alive": cell_alive,
		"alive_count": active_count,
		"total_count": active_count,
		"attached_props": [] as Array[int],
	}
	_rebuild_panel_collider(panel_data)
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
	block_size: float = 0.65,
	is_ground_supported: bool = false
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
		[],
		is_ground_supported
	)


## Rotated horizontal destructible slab / plinth / terrace / deck helper.
func register_floor_slab_rotated(
	building_id: String,
	center: Vector3,
	size_x: float,
	size_z: float,
	thickness: float,
	yaw_rad: float = 0.0,
	material_key: String = "terrazzo",
	block_size: float = 0.85,
	is_ground_supported: bool = false
) -> int:
	if absf(yaw_rad) < 0.0005:
		return register_floor_slab(building_id, center, size_x, size_z, thickness, material_key, block_size, is_ground_supported)
	var slab_b := Basis(Vector3.UP, yaw_rad) * Basis(Vector3(1.0, 0.0, 0.0), Vector3(0.0, 0.0, 1.0), Vector3(0.0, -1.0, 0.0))
	var origin := center - slab_b * Vector3(size_x * 0.5, size_z * 0.5, 0.0)
	return register_wall_panel(
		building_id,
		origin,
		slab_b,
		size_x,
		size_z,
		thickness,
		material_key,
		block_size,
		block_size,
		true,
		true,
		true,
		[],
		is_ground_supported
	)


## Automatically subdivides any large architectural box (>= 2.1m span) into fine GPU-instanced
## floor tiles or masonry blocks so small hits ONLY carve localized areas (never deleting a huge box!).
## Returns panel_idx >= 0 if subdivided, or -1 if compact enough for a single prop.
func register_destructible_box_auto(
	building_id: String,
	center: Vector3,
	size: Vector3,
	yaw_rad: float,
	material_key: String,
	block_size: float = 0.88,
	is_ground_supported: bool = false
) -> int:
	var max_h_span: float = maxf(size.x, size.z)
	if max_h_span < 2.10:
		return -1
	var min_h_span: float = minf(size.x, size.z)
	if size.y <= 1.50 and min_h_span >= 0.80:
		var eff_bs: float = clampf(block_size, 0.65, 1.05)
		return register_floor_slab_rotated(
			building_id,
			center,
			size.x,
			size.z,
			size.y,
			yaw_rad,
			material_key,
			eff_bs,
			is_ground_supported
		)
	var wall_w: float = size.x if size.x >= size.z else size.z
	var wall_t: float = size.z if size.x >= size.z else size.x
	var wall_yaw: float = yaw_rad if size.x >= size.z else (yaw_rad + PI * 0.5)
	var bw: float = clampf(block_size, 0.54, 0.92)
	var bh: float = clampf(minf(size.y, 0.72), 0.34, 0.72)
	var pid: int = register_wall_box(building_id, center, Vector3(wall_w, size.y, wall_t), material_key, wall_yaw, bw, bh, true, true, [])
	if pid >= 0 and is_ground_supported:
		_panels[pid]["is_ground_supported"] = true
	return pid


func _append_oriented_tri(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, outward_n: Vector3, uv0: Vector2, uv1: Vector2, uv2: Vector2) -> void:
	var a := p0
	var b := p1
	var c := p2
	var u0 := uv0
	var u1 := uv1
	var u2 := uv2
	if (c - a).cross(b - a).dot(outward_n) < 0.0:
		var tmp_v := b
		b = c
		c = tmp_v
		var tmp_u := u1
		u1 = u2
		u2 = tmp_u
	st.set_normal(outward_n); st.set_color(Color.WHITE); st.set_uv(u0); st.add_vertex(a)
	st.set_normal(outward_n); st.set_color(Color.WHITE); st.set_uv(u1); st.add_vertex(b)
	st.set_normal(outward_n); st.set_color(Color.WHITE); st.set_uv(u2); st.add_vertex(c)


## Builds a locally destructible circular step annulus [r_inner, r_outer] spanning [y_bottom, y_top],
## subdivided radially into seamless trapezoidal (or pie) stone wedges so hits chip ONLY the struck arc!
func register_circular_step_ring(
	building_id: String,
	center_xz: Vector3,
	r_inner: float,
	r_outer: float,
	y_bottom: float,
	y_top: float,
	seg_count: int,
	material_key: String,
	parent_visual: Node3D,
	parent_static: Node3D,
	hp: float = 68.0
) -> int:
	if r_outer <= r_inner + 0.05 or y_top <= y_bottom + 0.02 or seg_count < 3:
		return 0
	var al := _assets()
	var mat: Material = al.call("get_material", material_key) if al != null else null
	var is_pie: bool = r_inner <= 0.06
	var h: float = y_top - y_bottom
	var y_mid: float = (y_bottom + y_top) * 0.5
	var created: int = 0

	for k in range(seg_count):
		var a0: float = TAU * float(k) / float(seg_count)
		var a1: float = TAU * float(k + 1) / float(seg_count)
		var a_mid: float = (a0 + a1) * 0.5
		var r_mid: float = (r_outer * 0.55) if is_pie else ((r_inner + r_outer) * 0.5)
		var w_center := Vector3(center_xz.x + cos(a_mid) * r_mid, y_mid, center_xz.z + sin(a_mid) * r_mid)

		var o0_b := Vector3(center_xz.x + cos(a0) * r_outer, y_bottom, center_xz.z + sin(a0) * r_outer) - w_center
		var o1_b := Vector3(center_xz.x + cos(a1) * r_outer, y_bottom, center_xz.z + sin(a1) * r_outer) - w_center
		var o0_t := Vector3(center_xz.x + cos(a0) * r_outer, y_top, center_xz.z + sin(a0) * r_outer) - w_center
		var o1_t := Vector3(center_xz.x + cos(a1) * r_outer, y_top, center_xz.z + sin(a1) * r_outer) - w_center

		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var hull_pts := PackedVector3Array()
		var out_n := Vector3(cos(a_mid), 0.0, sin(a_mid)).normalized()
		var side0_n := Vector3(sin(a0), 0.0, -cos(a0)).normalized()
		var side1_n := Vector3(-sin(a1), 0.0, cos(a1)).normalized()

		if is_pie:
			var c_b := Vector3(center_xz.x, y_bottom, center_xz.z) - w_center
			var c_t := Vector3(center_xz.x, y_top, center_xz.z) - w_center
			hull_pts.append_array([c_b, o0_b, o1_b, c_t, o0_t, o1_t])
			_append_oriented_tri(st, c_t, o0_t, o1_t, Vector3.UP, Vector2(0.0, 0.0), Vector2(r_outer * 0.45, 0.0), Vector2(r_outer * 0.45, 0.45))
			_append_oriented_tri(st, c_b, o1_b, o0_b, Vector3.DOWN, Vector2(0.0, 0.0), Vector2(r_outer * 0.45, 0.45), Vector2(r_outer * 0.45, 0.0))
			_append_oriented_quad(st, o0_b, o1_b, o1_t, o0_t, out_n)
			_append_oriented_quad(st, c_b, o0_b, o0_t, c_t, side0_n)
			_append_oriented_quad(st, o1_b, c_b, c_t, o1_t, side1_n)
		else:
			var i0_b := Vector3(center_xz.x + cos(a0) * r_inner, y_bottom, center_xz.z + sin(a0) * r_inner) - w_center
			var i1_b := Vector3(center_xz.x + cos(a1) * r_inner, y_bottom, center_xz.z + sin(a1) * r_inner) - w_center
			var i0_t := Vector3(center_xz.x + cos(a0) * r_inner, y_top, center_xz.z + sin(a0) * r_inner) - w_center
			var i1_t := Vector3(center_xz.x + cos(a1) * r_inner, y_top, center_xz.z + sin(a1) * r_inner) - w_center
			hull_pts.append_array([i0_b, i1_b, o1_b, o0_b, i0_t, i1_t, o1_t, o0_t])
			_append_oriented_quad(st, i0_t, o0_t, o1_t, i1_t, Vector3.UP)
			_append_oriented_quad(st, i0_b, i1_b, o1_b, o0_b, Vector3.DOWN)
			_append_oriented_quad(st, o0_b, o1_b, o1_t, o0_t, out_n)
			_append_oriented_quad(st, i1_b, i0_b, i0_t, i1_t, -out_n)
			_append_oriented_quad(st, i0_b, o0_b, o0_t, i0_t, side0_n)
			_append_oriented_quad(st, o1_b, i1_b, i1_t, o1_t, side1_n)

		var wedge_mesh: ArrayMesh = st.commit()
		var mi := MeshInstance3D.new()
		mi.name = "StepWedge_%d" % k
		mi.mesh = wedge_mesh
		if mat != null:
			mi.material_override = mat
		mi.position = w_center
		parent_visual.add_child(mi)

		var sb := StaticBody3D.new()
		sb.collision_mask = 0
		sb.position = w_center
		var cs := CollisionShape3D.new()
		var csh := ConvexPolygonShape3D.new()
		csh.points = hull_pts
		cs.shape = csh
		sb.add_child(cs)
		parent_static.add_child(sb)

		var arc_w: float = clampf((a1 - a0) * r_outer, 0.55, 1.05)
		var rad_d: float = clampf(r_outer - r_inner, 0.45, 1.05)
		register_destructible_prop(building_id, sb, mi, hp, material_key, Vector3(arc_w, clampf(h, 0.22, 0.95), rad_d), 54.0)
		created += 1
	return created


## Subdivides any interior or exterior staircase into fine localized destructible (segment x lane) chunks
## while keeping seamless walkable sloped ramp colliders when intact and optional segmented launchable handrails!
func register_destructible_stair_flight(
	building_id: String,
	p_start: Vector3,
	p_end: Vector3,
	width: float,
	steps: int,
	material_key: String,
	parent_visual: Node3D,
	parent_static: Node3D,
	with_handrails: bool = false,
	solid_underneath: bool = false,
	seg_steps: int = 2,
	lane_width: float = 1.45,
	base_y_floor: float = 0.0,
	add_nosings: bool = false
) -> int:
	var diff := p_end - p_start
	var horiz_vec := Vector3(diff.x, 0.0, diff.z)
	var horiz_len: float = horiz_vec.length()
	if horiz_len < 0.05 or steps < 1 or width < 0.25:
		return 0

	var al := _assets()
	var step_mat: Material = al.call("get_material", material_key) if al != null else null
	var nosing_mat: Material = al.call("get_material", "concrete_dark") if (add_nosings and al != null) else null
	var rail_mat: Material = al.call("get_material", "wood") if (with_handrails and al != null) else null

	var fwd: Vector3 = horiz_vec / horiz_len
	var right: Vector3 = fwd.cross(Vector3.UP).normalized()
	var yaw: float = atan2(fwd.x, fwd.z)
	var rise: float = p_end.y - p_start.y
	var pitch: float = atan2(rise, horiz_len)
	var tread_d: float = horiz_len / float(steps)
	var riser_h: float = rise / float(steps)
	var ramp_basis := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -pitch)

	var n_segs: int = maxi(2, int(round(float(steps) / float(maxi(1, seg_steps)))))
	var n_lanes: int = maxi(1, int(round(width / maxf(0.65, lane_width))))
	var lane_w: float = width / float(n_lanes)
	var created: int = 0

	for seg_idx in range(n_segs):
		var s0: int = int(floor(float(seg_idx) * float(steps) / float(n_segs)))
		var s1: int = int(floor(float(seg_idx + 1) * float(steps) / float(n_segs)))
		if seg_idx == n_segs - 1:
			s1 = steps
		if s1 <= s0:
			continue

		var f0: float = float(s0) / float(steps)
		var f1: float = float(s1) / float(steps)
		var seg_start: Vector3 = p_start.lerp(p_end, f0)
		var seg_end: Vector3 = p_start.lerp(p_end, f1)
		var seg_len: float = seg_start.distance_to(seg_end)
		var seg_mid_center: Vector3 = (seg_start + seg_end) * 0.5

		for lane_idx in range(n_lanes):
			var lat_off: float = -width * 0.5 + (float(lane_idx) + 0.5) * lane_w
			var lane_shift: Vector3 = right * lat_off

			var chunk_vis := Node3D.new()
			chunk_vis.name = "StairChunk_%d_%d" % [seg_idx, lane_idx]
			parent_visual.add_child(chunk_vis)

			var chunk_sb := StaticBody3D.new()
			chunk_sb.name = "StairChunkBody_%d_%d" % [seg_idx, lane_idx]
			chunk_sb.collision_mask = 0
			var sb_pos: Vector3 = seg_mid_center + lane_shift - Vector3(0.0, 0.10, 0.0)
			chunk_sb.position = sb_pos

			# Seamless tilted walk ramp collider aligned identically to continuous flight slope (ZERO snag!)
			var ramp_cs := CollisionShape3D.new()
			var ramp_bsh := BoxShape3D.new()
			ramp_bsh.size = Vector3(lane_w + 0.02, 0.20, seg_len + 0.14)
			ramp_cs.shape = ramp_bsh
			ramp_cs.basis = ramp_basis
			chunk_sb.add_child(ramp_cs)

			var st_steps := SurfaceTool.new()
			st_steps.begin(Mesh.PRIMITIVE_TRIANGLES)
			var has_steps_geo: bool = false
			var st_nosings := SurfaceTool.new()
			st_nosings.begin(Mesh.PRIMITIVE_TRIANGLES)
			var has_nosings_geo: bool = false
			var yaw_basis := Basis(Vector3.UP, yaw)

			for s in range(s0, s1):
				var frac: float = (float(s) + 0.5) / float(steps)
				var s_pos := p_start.lerp(p_end, frac) + lane_shift
				var top_y: float = p_start.y + float(s + 1) * riser_h
				var box_h: float = (top_y - base_y_floor) if solid_underneath else (absf(riser_h) * 1.15)
				box_h = maxf(box_h, 0.08)
				var box_cy: float = (base_y_floor + box_h * 0.5) if solid_underneath else (p_start.y + (float(s) + 0.5) * riser_h)

				append_box_to_surface_tool(
					st_steps,
					Transform3D(yaw_basis, Vector3(s_pos.x, box_cy, s_pos.z)),
					Vector3(lane_w + 0.015, box_h, tread_d * 1.06)
				)
				has_steps_geo = true

				if add_nosings and nosing_mat != null:
					var np: Vector3 = Vector3(s_pos.x, top_y + 0.006, s_pos.z) - fwd * (tread_d * 0.44)
					append_box_to_surface_tool(
						st_nosings,
						Transform3D(yaw_basis, np),
						Vector3(lane_w + 0.015, 0.014, 0.05)
					)
					has_nosings_geo = true

				if solid_underneath:
					var under_h: float = (p_start.y + float(s) * riser_h) - base_y_floor - 0.06
					if under_h >= 0.12:
						var core_cs := CollisionShape3D.new()
						var core_bsh := BoxShape3D.new()
						core_bsh.size = Vector3(lane_w, under_h, tread_d + 0.02)
						core_cs.shape = core_bsh
						core_cs.position = Vector3(s_pos.x, base_y_floor + under_h * 0.5, s_pos.z) - sb_pos
						core_cs.rotation.y = yaw
						chunk_sb.add_child(core_cs)

			if has_steps_geo:
				var chunk_mesh := ArrayMesh.new()
				st_steps.commit(chunk_mesh)
				if step_mat != null:
					chunk_mesh.surface_set_material(0, step_mat)
				if has_nosings_geo and nosing_mat != null:
					var n_surf_idx: int = chunk_mesh.get_surface_count()
					st_nosings.commit(chunk_mesh)
					chunk_mesh.surface_set_material(n_surf_idx, nosing_mat)
				var chunk_mi := MeshInstance3D.new()
				chunk_mi.mesh = chunk_mesh
				chunk_vis.add_child(chunk_mi)

			parent_static.add_child(chunk_sb)
			register_destructible_prop(
				building_id,
				chunk_sb,
				chunk_vis,
				64.0,
				material_key,
				Vector3(clampf(lane_w * 0.65, 0.45, 0.90), clampf(absf(riser_h) * float(s1 - s0), 0.35, 0.85), clampf(seg_len * 0.65, 0.45, 0.90)),
				50.0
			)
			created += 1

		# Segmented launchable handrails along each flight segment
		if with_handrails and rail_mat != null:
			for side in [-1.0, 1.0]:
				var rail_pos: Vector3 = seg_mid_center + right * (side * (width * 0.48)) + Vector3(0.0, 0.92, 0.0)
				var rail_mi := MeshInstance3D.new()
				var rbox := BoxMesh.new()
				rbox.size = Vector3(0.08, 0.08, seg_len + 0.04)
				rail_mi.mesh = rbox
				rail_mi.material_override = rail_mat
				rail_mi.position = rail_pos
				rail_mi.basis = ramp_basis
				parent_visual.add_child(rail_mi)

				var rail_sb := StaticBody3D.new()
				rail_sb.collision_mask = 0
				rail_sb.position = rail_pos
				rail_sb.basis = ramp_basis
				var rcs := CollisionShape3D.new()
				var rbsh := BoxShape3D.new()
				rbsh.size = Vector3(0.14, 0.16, seg_len + 0.04)
				rcs.shape = rbsh
				rail_sb.add_child(rcs)
				parent_static.add_child(rail_sb)
				register_launchable_prop(building_id, rail_sb, rail_mi, 22.0, "wood", Vector3(0.16, 0.16, seg_len), 14.0, Vector3.ZERO, "wood")

	return created


## Spatially slices a monolithic imported MeshInstance3D (e.g. Guo Moruo Statue terrace + pedestal + bronze figure)
## into localized independently destructible / launchable sub-meshes preserving original materials, normals & UVs!
## Automatically subdivides oversized triangles (edge > max_edge_len) at their longest-edge midpoint first so
## giant terrace/pedestal quads split into fine local tiles instead of monolithic blocks!
func slice_mesh_instance_into_destructible_parts(
	building_id: String,
	src_mesh_inst: MeshInstance3D,
	root_node: Node3D,
	parent_visual: Node3D,
	parent_static: Node3D,
	world_pos: Vector3,
	yaw_rad: float,
	part_classifier: Callable,
	max_edge_len: float = 1.55
) -> int:
	if not is_instance_valid(src_mesh_inst) or src_mesh_inst.mesh == null or not part_classifier.is_valid():
		return 0
	var src_mesh: Mesh = src_mesh_inst.mesh
	var rel_xf := Transform3D.IDENTITY
	var cur: Node = src_mesh_inst
	while cur != null and cur != root_node:
		if cur is Node3D:
			rel_xf = (cur as Node3D).transform * rel_xf
		cur = cur.get_parent()
	var normal_xf: Basis = rel_xf.basis.inverse().transposed()
	var world_xf := Transform3D(Basis(Vector3.UP, yaw_rad), world_pos)
	var max_edge_sq: float = max_edge_len * max_edge_len

	# Bucket triangles per (part_key -> surface_idx -> list of vertices)
	var parts: Dictionary = {} # key -> {meta, min_p, max_p, surfaces: {s_idx: {mat, v, n, uv, uv2, col}}}
	for s_idx in range(src_mesh.get_surface_count()):
		var arrs: Array = src_mesh.surface_get_arrays(s_idx)
		if arrs.size() <= Mesh.ARRAY_VERTEX:
			continue
		var raw_v: Variant = arrs[Mesh.ARRAY_VERTEX]
		if not (raw_v is PackedVector3Array):
			continue
		var verts: PackedVector3Array = raw_v as PackedVector3Array
		var raw_i: Variant = arrs[Mesh.ARRAY_INDEX] if arrs.size() > Mesh.ARRAY_INDEX else null
		var indices: PackedInt32Array = raw_i as PackedInt32Array if raw_i is PackedInt32Array else PackedInt32Array()
		var raw_n: Variant = arrs[Mesh.ARRAY_NORMAL] if arrs.size() > Mesh.ARRAY_NORMAL else null
		var norms: PackedVector3Array = raw_n as PackedVector3Array if raw_n is PackedVector3Array else PackedVector3Array()
		var raw_uv: Variant = arrs[Mesh.ARRAY_TEX_UV] if arrs.size() > Mesh.ARRAY_TEX_UV else null
		var uvs: PackedVector2Array = raw_uv as PackedVector2Array if raw_uv is PackedVector2Array else PackedVector2Array()
		var raw_uv2: Variant = arrs[Mesh.ARRAY_TEX_UV2] if arrs.size() > Mesh.ARRAY_TEX_UV2 else null
		var uv2s: PackedVector2Array = raw_uv2 as PackedVector2Array if raw_uv2 is PackedVector2Array else PackedVector2Array()
		var raw_c: Variant = arrs[Mesh.ARRAY_COLOR] if arrs.size() > Mesh.ARRAY_COLOR else null
		var cols: PackedColorArray = raw_c as PackedColorArray if raw_c is PackedColorArray else PackedColorArray()

		var has_n_src: bool = not norms.is_empty()
		var has_uv_src: bool = not uvs.is_empty()
		var has_uv2_src: bool = not uv2s.is_empty()
		var has_col_src: bool = not cols.is_empty()

		var orig_mat: Material = src_mesh_inst.get_surface_override_material(s_idx)
		if orig_mat == null:
			orig_mat = src_mesh.surface_get_material(s_idx)
		if orig_mat == null:
			orig_mat = src_mesh_inst.material_override

		var total_v: int = indices.size() if not indices.is_empty() else verts.size()
		var k: int = 0
		var sub_stack: Array = []
		while k + 2 < total_v:
			var i0: int = indices[k] if not indices.is_empty() else k
			var i1: int = indices[k + 1] if not indices.is_empty() else (k + 1)
			var i2: int = indices[k + 2] if not indices.is_empty() else (k + 2)
			k += 3
			if i0 >= verts.size() or i1 >= verts.size() or i2 >= verts.size():
				continue
			var tv0: Vector3 = rel_xf * verts[i0]
			var tv1: Vector3 = rel_xf * verts[i1]
			var tv2: Vector3 = rel_xf * verts[i2]
			var tn0: Vector3 = (normal_xf * norms[i0]).normalized() if has_n_src else Vector3.UP
			var tn1: Vector3 = (normal_xf * norms[i1]).normalized() if has_n_src else Vector3.UP
			var tn2: Vector3 = (normal_xf * norms[i2]).normalized() if has_n_src else Vector3.UP
			var tu0: Vector2 = uvs[i0] if has_uv_src else Vector2.ZERO
			var tu1: Vector2 = uvs[i1] if has_uv_src else Vector2.ZERO
			var tu2: Vector2 = uvs[i2] if has_uv_src else Vector2.ZERO
			var t20: Vector2 = uv2s[i0] if has_uv2_src else Vector2.ZERO
			var t21: Vector2 = uv2s[i1] if has_uv2_src else Vector2.ZERO
			var t22: Vector2 = uv2s[i2] if has_uv2_src else Vector2.ZERO
			var tc0: Color = cols[i0] if has_col_src else Color.WHITE
			var tc1: Color = cols[i1] if has_col_src else Color.WHITE
			var tc2: Color = cols[i2] if has_col_src else Color.WHITE

			# Iterative longest-edge midpoint subdivision for oversized terrace/pedestal triangles!
			sub_stack.clear()
			sub_stack.append([tv0, tv1, tv2, tn0, tn1, tn2, tu0, tu1, tu2, t20, t21, t22, tc0, tc1, tc2, 0])
			while not sub_stack.is_empty():
				var tri: Array = sub_stack.pop_back()
				var v0: Vector3 = tri[0]; var v1: Vector3 = tri[1]; var v2: Vector3 = tri[2]
				var depth: int = int(tri[15])
				if max_edge_len > 0.1 and depth < 6:
					var e01: float = v0.distance_squared_to(v1)
					var e12: float = v1.distance_squared_to(v2)
					var e20: float = v2.distance_squared_to(v0)
					var longest: float = maxf(e01, maxf(e12, e20))
					if longest > max_edge_sq:
						var n0: Vector3 = tri[3]; var n1: Vector3 = tri[4]; var n2: Vector3 = tri[5]
						var u0: Vector2 = tri[6]; var u1: Vector2 = tri[7]; var u2: Vector2 = tri[8]
						var w0: Vector2 = tri[9]; var w1: Vector2 = tri[10]; var w2: Vector2 = tri[11]
						var c0: Color = tri[12]; var c1: Color = tri[13]; var c2: Color = tri[14]
						if e01 >= e12 and e01 >= e20:
							var vm := (v0 + v1) * 0.5
							var nm := (n0 + n1).normalized()
							var um := (u0 + u1) * 0.5
							var wm := (w0 + w1) * 0.5
							var cm := c0.lerp(c1, 0.5)
							sub_stack.append([v0, vm, v2, n0, nm, n2, u0, um, u2, w0, wm, w2, c0, cm, c2, depth + 1])
							sub_stack.append([vm, v1, v2, nm, n1, n2, um, u1, u2, wm, w1, w2, cm, c1, c2, depth + 1])
						elif e12 >= e20:
							var vm := (v1 + v2) * 0.5
							var nm := (n1 + n2).normalized()
							var um := (u1 + u2) * 0.5
							var wm := (w1 + w2) * 0.5
							var cm := c1.lerp(c2, 0.5)
							sub_stack.append([v0, v1, vm, n0, n1, nm, u0, u1, um, w0, w1, wm, c0, c1, cm, depth + 1])
							sub_stack.append([v0, vm, v2, n0, nm, n2, u0, um, u2, w0, wm, w2, c0, cm, c2, depth + 1])
						else:
							var vm := (v2 + v0) * 0.5
							var nm := (n2 + n0).normalized()
							var um := (u2 + u0) * 0.5
							var wm := (w2 + w0) * 0.5
							var cm := c2.lerp(c0, 0.5)
							sub_stack.append([v0, v1, vm, n0, n1, nm, u0, u1, um, w0, w1, wm, c0, c1, cm, depth + 1])
							sub_stack.append([vm, v1, v2, nm, n1, n2, um, u1, u2, wm, w1, w2, cm, c1, c2, depth + 1])
						continue

				var cent: Vector3 = (v0 + v1 + v2) / 3.0
				var meta_v: Variant = part_classifier.call(cent)
				if not (meta_v is Dictionary):
					continue
				var meta: Dictionary = meta_v as Dictionary
				var pkey: String = str(meta.get("key", ""))
				if pkey == "":
					continue

				if not parts.has(pkey):
					parts[pkey] = {
						"meta": meta,
						"min_p": v0,
						"max_p": v0,
						"surfaces": {},
					}
				var pd: Dictionary = parts[pkey]
				var pmin: Vector3 = pd["min_p"] as Vector3
				var pmax: Vector3 = pd["max_p"] as Vector3
				pmin = Vector3(minf(pmin.x, minf(v0.x, minf(v1.x, v2.x))), minf(pmin.y, minf(v0.y, minf(v1.y, v2.y))), minf(pmin.z, minf(v0.z, minf(v1.z, v2.z))))
				pmax = Vector3(maxf(pmax.x, maxf(v0.x, maxf(v1.x, v2.x))), maxf(pmax.y, maxf(v0.y, maxf(v1.y, v2.y))), maxf(pmax.z, maxf(v0.z, maxf(v1.z, v2.z))))
				pd["min_p"] = pmin
				pd["max_p"] = pmax

				var surfs: Dictionary = pd["surfaces"] as Dictionary
				if not surfs.has(s_idx):
					surfs[s_idx] = {
						"mat": orig_mat,
						"v": PackedVector3Array(),
						"n": PackedVector3Array(),
						"uv": PackedVector2Array(),
						"uv2": PackedVector2Array(),
						"col": PackedColorArray(),
						"has_n": has_n_src,
						"has_uv": has_uv_src,
						"has_uv2": has_uv2_src,
						"has_col": has_col_src,
					}
				var sd: Dictionary = surfs[s_idx]
				var pv: PackedVector3Array = sd["v"] as PackedVector3Array
				pv.append(v0); pv.append(v1); pv.append(v2)
				sd["v"] = pv
				if has_n_src:
					var pn: PackedVector3Array = sd["n"] as PackedVector3Array
					pn.append(tri[3] as Vector3); pn.append(tri[4] as Vector3); pn.append(tri[5] as Vector3)
					sd["n"] = pn
				if has_uv_src:
					var puv: PackedVector2Array = sd["uv"] as PackedVector2Array
					puv.append(tri[6] as Vector2); puv.append(tri[7] as Vector2); puv.append(tri[8] as Vector2)
					sd["uv"] = puv
				if has_uv2_src:
					var puv2: PackedVector2Array = sd["uv2"] as PackedVector2Array
					puv2.append(tri[9] as Vector2); puv2.append(tri[10] as Vector2); puv2.append(tri[11] as Vector2)
					sd["uv2"] = puv2
				if has_col_src:
					var pc: PackedColorArray = sd["col"] as PackedColorArray
					pc.append(tri[12] as Color); pc.append(tri[13] as Color); pc.append(tri[14] as Color)
					sd["col"] = pc

	var created: int = 0
	for pkey in parts.keys():
		var pd: Dictionary = parts[pkey]
		var meta: Dictionary = pd["meta"] as Dictionary
		var pmin: Vector3 = pd["min_p"] as Vector3
		var pmax: Vector3 = pd["max_p"] as Vector3
		var p_size: Vector3 = pmax - pmin
		if p_size.length() < 0.05:
			continue
		var p_center: Vector3 = (pmin + pmax) * 0.5
		var part_mesh := ArrayMesh.new()
		var surfs: Dictionary = pd["surfaces"] as Dictionary
		for s_idx in surfs.keys():
			var sd: Dictionary = surfs[s_idx]
			var pv: PackedVector3Array = sd["v"] as PackedVector3Array
			if pv.size() < 3:
				continue
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			var pn: PackedVector3Array = sd["n"] as PackedVector3Array
			var puv: PackedVector2Array = sd["uv"] as PackedVector2Array
			var puv2: PackedVector2Array = sd["uv2"] as PackedVector2Array
			var pc: PackedColorArray = sd["col"] as PackedColorArray
			var has_n: bool = bool(sd["has_n"]) and pn.size() == pv.size()
			var has_uv: bool = bool(sd["has_uv"]) and puv.size() == pv.size()
			var has_uv2: bool = bool(sd["has_uv2"]) and puv2.size() == pv.size()
			var has_col: bool = bool(sd["has_col"]) and pc.size() == pv.size()
			for vi in range(pv.size()):
				if has_n:
					st.set_normal(pn[vi])
				if has_uv:
					st.set_uv(puv[vi])
				if has_uv2:
					st.set_uv2(puv2[vi])
				if has_col:
					st.set_color(pc[vi])
				st.add_vertex(pv[vi] - p_center)
			if not has_n:
				st.generate_normals()
			var out_idx: int = part_mesh.get_surface_count()
			st.commit(part_mesh)
			var smat: Material = sd["mat"] as Material
			if smat != null:
				part_mesh.surface_set_material(out_idx, smat)

		if part_mesh.get_surface_count() == 0:
			continue

		var part_world_pos: Vector3 = world_xf * p_center
		var col_size := Vector3(maxf(p_size.x, 0.24), maxf(p_size.y, 0.22), maxf(p_size.z, 0.24))

		var mi := MeshInstance3D.new()
		mi.name = "SlicedPart_%s" % pkey
		mi.mesh = part_mesh
		mi.position = part_world_pos
		mi.rotation.y = yaw_rad
		parent_visual.add_child(mi)

		var sb := StaticBody3D.new()
		sb.name = "SlicedPartBody_%s" % pkey
		sb.collision_mask = 0
		sb.position = part_world_pos
		sb.rotation.y = yaw_rad
		var cs := CollisionShape3D.new()
		var bsh := BoxShape3D.new()
		bsh.size = col_size
		cs.shape = bsh
		sb.add_child(cs)
		parent_static.add_child(sb)

		var mat_key: String = str(meta.get("mat_key", "granite_plaza"))
		var hp: float = float(meta.get("hp", 72.0))
		var mass: float = float(meta.get("mass", 58.0))
		var is_launch: bool = bool(meta.get("launchable", false))
		var sfx_tag: String = str(meta.get("sfx_tag", "brick_crumble"))
		if is_launch:
			register_launchable_prop(building_id, sb, mi, hp, mat_key, col_size, mass, Vector3.ZERO, sfx_tag)
		else:
			register_destructible_prop(building_id, sb, mi, hp, mat_key, Vector3(minf(col_size.x, 0.95), minf(col_size.y, 0.85), minf(col_size.z, 0.95)), mass)
		created += 1

	return created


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

	var world_aabb: AABB = _compute_body_world_aabb(body, chunk_size)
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
		"chunk_size": Vector3(minf(chunk_size.x, 1.05), minf(chunk_size.y, 1.05), minf(chunk_size.z, 1.05)),
		"world_aabb": world_aabb,
		"mass": mass,
		"support_panel_id": support_panel_id,
		"ring_cells": ring_cells,
		"is_launchable": false,
		"collider_size": chunk_size,
		"local_center_offset": Vector3.ZERO,
		"sfx_tag": "brick_crumble",
	}
	_prop_id_to_body_iid[pid] = body_iid
	_total_block_count += 1
	return pid


func _compute_body_world_aabb(body: StaticBody3D, fallback_size: Vector3) -> AABB:
	var body_xf: Transform3D = body.global_transform if body.is_inside_tree() else body.transform
	var has_any: bool = false
	var total := AABB()
	for ch in body.get_children():
		if ch is CollisionShape3D:
			var cs := ch as CollisionShape3D
			if cs.shape == null:
				continue
			var local_sz := Vector3.ONE
			if cs.shape is BoxShape3D:
				local_sz = (cs.shape as BoxShape3D).size
			elif cs.shape is CylinderShape3D:
				var cyl := cs.shape as CylinderShape3D
				local_sz = Vector3(cyl.radius * 2.0, cyl.height, cyl.radius * 2.0)
			elif cs.shape is CapsuleShape3D:
				var cap := cs.shape as CapsuleShape3D
				local_sz = Vector3(cap.radius * 2.0, cap.height, cap.radius * 2.0)
			elif cs.shape is SphereShape3D:
				var sph := cs.shape as SphereShape3D
				local_sz = Vector3.ONE * (sph.radius * 2.0)
			var local_aabb := AABB(-local_sz * 0.5, local_sz)
			var shape_world_aabb: AABB = (body_xf * cs.transform) * local_aabb
			if not has_any:
				total = shape_world_aabb
				has_any = true
			else:
				total = total.merge(shape_world_aabb)
	if has_any:
		return total
	var fs := Vector3(maxf(fallback_size.x, 0.4), maxf(fallback_size.y, 0.4), maxf(fallback_size.z, 0.4))
	return AABB(body_xf.origin - fs * 0.5, fs)


static func append_box_to_surface_tool(st: SurfaceTool, xform: Transform3D, size: Vector3) -> void:
	var bm := BoxMesh.new()
	bm.size = size
	var arrs: Array = bm.get_mesh_arrays()
	var verts: PackedVector3Array = arrs[Mesh.ARRAY_VERTEX] as PackedVector3Array
	var norms: PackedVector3Array = arrs[Mesh.ARRAY_NORMAL] as PackedVector3Array
	var uvs: PackedVector2Array = arrs[Mesh.ARRAY_TEX_UV] as PackedVector2Array
	var indices: PackedInt32Array = arrs[Mesh.ARRAY_INDEX] as PackedInt32Array
	var nbasis: Basis = xform.basis.orthonormalized()
	for idx in indices:
		st.set_normal((nbasis * norms[idx]).normalized())
		st.set_uv(uvs[idx])
		st.add_vertex(xform * verts[idx])


static func build_merged_box_array_mesh(parts_by_mat: Dictionary, al: Node) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for mat_key_v in parts_by_mat.keys():
		var mat_key: String = str(mat_key_v)
		var parts: Array = parts_by_mat[mat_key_v] as Array
		if parts.is_empty():
			continue
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for p_v in parts:
			var pd: Dictionary = p_v as Dictionary
			var xf: Transform3D = pd.get("xform", Transform3D.IDENTITY) as Transform3D
			var sz: Vector3 = pd.get("size", Vector3.ONE) as Vector3
			append_box_to_surface_tool(st, xf, sz)
		var surf_idx: int = mesh.get_surface_count()
		st.commit(mesh)
		if is_instance_valid(al):
			var mat: Variant = al.call("get_material", mat_key)
			if is_instance_valid(mat) and mat is Material:
				mesh.surface_set_material(surf_idx, mat as Material)
	return mesh


static func create_batched_prop_mmi(
	mm_name: String,
	mesh: Mesh,
	xforms: Array[Transform3D],
	parent: Node3D,
	cast_shadows: bool = true,
	pad: float = 3.0
) -> MultiMeshInstance3D:
	if xforms.is_empty() or mesh == null or not is_instance_valid(parent):
		return null
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	var b_min := Vector3(INF, INF, INF)
	var b_max := Vector3(-INF, -INF, -INF)
	for i in range(xforms.size()):
		var xf: Transform3D = xforms[i]
		mm.set_instance_transform(i, xf)
		b_min = b_min.min(xf.origin)
		b_max = b_max.max(xf.origin)
	var aabb := AABB(b_min - Vector3.ONE * pad, (b_max - b_min) + Vector3.ONE * (pad * 2.0))
	mm.custom_aabb = aabb
	var mmi := MultiMeshInstance3D.new()
	mmi.name = mm_name
	mmi.multimesh = mm
	mmi.custom_aabb = aabb
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = 0.0
	mmi.ignore_occlusion_culling = true
	parent.add_child(mmi)
	return mmi


func bind_prop_multimesh(body: StaticBody3D, mmi: MultiMeshInstance3D, mm_idx: int, orig_xform: Transform3D) -> void:
	if not is_instance_valid(body) or not is_instance_valid(mmi):
		return
	var body_iid: int = body.get_instance_id()
	if _props.has(body_iid):
		var prop: Dictionary = _props[body_iid]
		prop["mmi"] = mmi
		prop["mm_idx"] = mm_idx
		prop["orig_xform"] = orig_xform


## Registers an intact campus streetscape / courtyard prop (road sign, directional signpost,
## bulletin board, bench, street lamp, patio parasol/table) as a zero-cost StaticBody3D while intact
## that snaps off and launches as a spinning dynamic Jolt RigidBody3D when blasted or shot!
func register_launchable_prop(
	building_id: String,
	body: StaticBody3D,
	visual_node: Node3D,
	hp: float,
	material_key: String,
	collider_size: Vector3,
	mass: float = 34.0,
	local_center_offset: Vector3 = Vector3.ZERO,
	sfx_tag: String = "brick_crumble"
) -> int:
	var pid: int = register_destructible_prop(building_id, body, visual_node, hp, material_key, collider_size, mass)
	var body_iid: int = body.get_instance_id()
	if _props.has(body_iid):
		var p: Dictionary = _props[body_iid]
		p["is_launchable"] = true
		p["collider_size"] = collider_size
		p["local_center_offset"] = local_center_offset
		p["sfx_tag"] = sfx_tag
	return pid


## Registers a GPU-instanced MultiMeshInstance3D micro-prop group (granite bollards, waste bins,
## campus bicycles) so intact props stay 1-draw-call GPU instanced while explosions zero out hit
## instances and launch dynamic tumbling Jolt RigidBody3D proxy props across the plaza!
func register_batched_launchable_group(
	group_id: String,
	building_id: String,
	multimeshes: Array,
	instances_per_item: Array,
	item_origins: Array[Vector3],
	item_yaws: PackedFloat32Array,
	collider_size: Vector3,
	mass: float,
	material_key: String,
	proxy_parts: Array
) -> int:
	var item_count: int = item_origins.size()
	if item_count <= 0 or multimeshes.is_empty():
		return -1
	var orig_xforms_per_mm: Array = []
	for m_idx in range(multimeshes.size()):
		var raw_mm: Variant = multimeshes[m_idx]
		var mm: MultiMesh = null
		if is_instance_valid(raw_mm) and raw_mm is MultiMeshInstance3D:
			var mmi_b := raw_mm as MultiMeshInstance3D
			mmi_b.visibility_range_end = 0.0
			mmi_b.ignore_occlusion_culling = true
			mm = mmi_b.multimesh
		elif is_instance_valid(raw_mm) and raw_mm is MultiMesh:
			mm = raw_mm as MultiMesh
		var xf_arr: Array[Transform3D] = []
		if mm != null:
			xf_arr.resize(mm.instance_count)
			for i in range(mm.instance_count):
				xf_arr[i] = mm.get_instance_transform(i)
		orig_xforms_per_mm.append(xf_arr)

	var alive_arr := PackedByteArray()
	alive_arr.resize(item_count)
	alive_arr.fill(1)

	var max_hp: float = clampf(mass * 0.55, 14.0, 32.0)
	var hp_arr := PackedFloat32Array()
	hp_arr.resize(item_count)
	hp_arr.fill(max_hp)

	var gid: int = _batched_groups.size()
	var body := StaticBody3D.new()
	body.name = "BatchedPropBody_%s" % group_id
	body.collision_layer = GameConfigScript.LAYER_DESTRUCTIBLE
	body.collision_mask = 0
	body.set_meta("batched_prop_gid", gid)
	body.set_meta("building_id", building_id)
	body.set_meta("material_key", material_key)
	_panels_root.add_child(body)

	var owner_to_idx: Dictionary = {}
	var idx_to_owner := PackedInt32Array()
	idx_to_owner.resize(item_count)
	for i in range(item_count):
		var oid: int = body.create_shape_owner(body)
		var bsh := BoxShape3D.new()
		bsh.size = collider_size
		body.shape_owner_add_shape(oid, bsh)
		var yaw_i: float = item_yaws[i] if i < item_yaws.size() else 0.0
		body.shape_owner_set_transform(oid, Transform3D(Basis(Vector3.UP, yaw_i), item_origins[i]))
		owner_to_idx[oid] = i
		idx_to_owner[i] = oid

	_batched_groups.append({
		"id": gid,
		"group_id": group_id,
		"building_id": building_id,
		"multimeshes": multimeshes,
		"instances_per_item": instances_per_item,
		"orig_xforms_per_mm": orig_xforms_per_mm,
		"item_origins": item_origins,
		"item_yaws": item_yaws,
		"item_alive": alive_arr,
		"item_hp": hp_arr,
		"max_hp": max_hp,
		"body": body,
		"owner_to_idx": owner_to_idx,
		"idx_to_owner": idx_to_owner,
		"collider_size": collider_size,
		"mass": mass,
		"material_key": material_key,
		"surface_tag": _get_material_surface_tag(material_key),
		"proxy_parts": proxy_parts,
	})
	_total_block_count += item_count
	return gid


## Registers a GPU-instanced MultiMeshInstance3D shrub/hedge group with unscaled Jolt colliders on LAYER_DESTRUCTIBLE.
## Gunfire emits leaf-burst VFX; blasts clear hit shrubs cleanly; reset() restores transforms & shape owners.
func register_batched_foliage_group(
	group_id: String,
	mmi: MultiMeshInstance3D,
	origins: Array[Vector3],
	radii: PackedFloat32Array,
	heights: PackedFloat32Array,
	wing_id: String = ""
) -> int:
	var item_count: int = origins.size()
	if item_count <= 0 or not is_instance_valid(mmi) or mmi.multimesh == null:
		return -1

	mmi.visibility_range_end = 0.0
	mmi.ignore_occlusion_culling = true
	var mm: MultiMesh = mmi.multimesh
	var orig_xforms: Array[Transform3D] = []
	orig_xforms.resize(mm.instance_count)
	for i in range(mm.instance_count):
		orig_xforms[i] = mm.get_instance_transform(i)

	var fgid: int = _batched_foliage_groups.size()
	var body := StaticBody3D.new()
	body.name = "BatchedFoliageBody_%s_%d" % [group_id, fgid]
	body.collision_layer = GameConfigScript.LAYER_DESTRUCTIBLE
	body.collision_mask = 0
	body.set_meta("batched_foliage_gid", fgid)
	body.set_meta("building_id", "campus_foliage")
	body.set_meta("material_key", "wood")
	_panels_root.add_child(body)

	var owner_to_idx: Dictionary = {}
	var idx_to_owner := PackedInt32Array()
	idx_to_owner.resize(item_count)
	var alive_arr := PackedByteArray()
	alive_arr.resize(item_count)
	alive_arr.fill(1)
	const FOLIAGE_HP: float = 25.0
	var hp_arr := PackedFloat32Array()
	hp_arr.resize(item_count)
	hp_arr.fill(FOLIAGE_HP)

	for i in range(item_count):
		var r: float = clampf(radii[i] if i < radii.size() else 0.65, 0.28, 2.2)
		var h: float = clampf(heights[i] if i < heights.size() else 0.85, 0.42, 3.2)
		var oid: int = body.create_shape_owner(body)
		if h >= r * 2.02:
			var cap := CapsuleShape3D.new()
			cap.radius = r
			cap.height = h
			body.shape_owner_add_shape(oid, cap)
		else:
			var bsh := BoxShape3D.new()
			bsh.size = Vector3(r * 1.72, h, r * 1.72)
			body.shape_owner_add_shape(oid, bsh)
		# Unscaled Basis.IDENTITY transform for Jolt stability; origin is base of shrub
		body.shape_owner_set_transform(oid, Transform3D(Basis.IDENTITY, origins[i] + Vector3(0.0, h * 0.5, 0.0)))
		owner_to_idx[oid] = i
		idx_to_owner[i] = oid

	_batched_foliage_groups.append({
		"id": fgid,
		"group_id": group_id,
		"mmi": mmi,
		"orig_xforms": orig_xforms,
		"origins": origins,
		"radii": radii,
		"heights": heights,
		"item_alive": alive_arr,
		"item_hp": hp_arr,
		"max_hp": FOLIAGE_HP,
		"body": body,
		"owner_to_idx": owner_to_idx,
		"idx_to_owner": idx_to_owner,
		"wing_id": wing_id,
	})
	return fgid


# ---------------------------------------------------------------------------
# R5 Deployable Destructible Physical Barrier Wall (Ground & Mid-Air)
# Tombstone retirement invariant: NEVER calls _panels.remove_at() so static panel indices never shift!
# ---------------------------------------------------------------------------
func deploy_player_wall(
	wall_id: String,
	center: Vector3,
	yaw_rad: float,
	owner_id: String,
	owner_name: String,
	silent_replay: bool = false,
	pitch_rad: float = 0.0
) -> int:
	if wall_id == "":
		return -1
	var net_id: String = "w_" + wall_id
	if _panel_net_alias.has(net_id):
		return int(_panel_net_alias[net_id])

	# Optional per-actor wall cap (default 0 = unlimited per player!)
	var per_actor_cap: int = int(GameConfigScript.BARRIER_SKILL.get("max_active_per_owner", MAX_DEPLOYED_WALLS_PER_ACTOR))
	if owner_id != "" and per_actor_cap > 0:
		var actor_indices: Array[int] = []
		for i in range(_deployed_walls.size()):
			if str(_deployed_walls[i].get("owner_id", "")) == owner_id:
				actor_indices.append(i)
		while actor_indices.size() >= per_actor_cap:
			var retire_idx: int = actor_indices[0]
			actor_indices.remove_at(0)
			_retire_deployed_wall_at(retire_idx)
			for j in range(actor_indices.size()):
				actor_indices[j] -= 1

	# Generous global safety ring (96 simultaneous walls) so normal play NEVER deletes walls!
	while _deployed_walls.size() >= MAX_DEPLOYED_WALLS_TOTAL:
		_retire_deployed_wall_at(0)

	var wall_w: float = 3.78
	var wall_h: float = 2.72
	var wall_t: float = 0.34
	var wall_basis := Basis(Vector3.UP, yaw_rad) * Basis(Vector3.RIGHT, pitch_rad)
	var wall_origin := center - wall_basis * Vector3(wall_w * 0.5, wall_h * 0.5, 0.0)
	var is_tilted_or_flat: bool = absf(pitch_rad) > deg_to_rad(15.0)
	var is_flat_slab: bool = absf(pitch_rad) >= deg_to_rad(60.0)

	var panel_idx: int = register_wall_panel(
		"player_barrier",
		wall_origin,
		wall_basis,
		wall_w,
		wall_h,
		wall_t,
		"concrete",
		0.42,
		0.34,
		is_flat_slab,
		true,
		is_tilted_or_flat,
		[]
	)
	if panel_idx < 0:
		return -1

	set_panel_block_hp(panel_idx, 52.0)
	var panel: Dictionary = _panels[panel_idx]
	panel["net_id"] = net_id
	panel["is_deployed_wall"] = true
	panel["retired"] = false
	panel["orig_total_count"] = int(panel["total_count"])
	_panel_net_alias[net_id] = panel_idx

	_deployed_walls.append({
		"wall_id": wall_id,
		"net_id": net_id,
		"panel_idx": panel_idx,
		"owner_id": owner_id,
		"owner_name": owner_name,
		"center": center,
		"yaw": yaw_rad,
		"pitch": pitch_rad,
	})

	if not silent_replay:
		var ge := _events()
		if ge != null:
			ge.sfx_requested.emit("brick_crumble", center, -4.0, 1.15)
	return panel_idx


func _retire_deployed_wall_at(dep_idx: int) -> void:
	if dep_idx < 0 or dep_idx >= _deployed_walls.size():
		return
	var entry: Dictionary = _deployed_walls[dep_idx]
	_deployed_walls.remove_at(dep_idx)
	var net_id: String = str(entry.get("net_id", ""))
	if net_id != "":
		_panel_net_alias.erase(net_id)
	var panel_idx: int = int(entry.get("panel_idx", -1))
	if panel_idx < 0 or panel_idx >= _panels.size():
		return

	var panel: Dictionary = _panels[panel_idx]
	var orig_tot: int = int(panel.get("orig_total_count", 0))
	if orig_tot > 0:
		_total_block_count = maxi(0, _total_block_count - orig_tot)
	_dirty_collider_panels.erase(panel_idx)
	var pc_idx: int = _pending_collapses.size() - 1
	while pc_idx >= 0:
		if int(_pending_collapses[pc_idx].get("panel_id", -1)) == panel_idx:
			_pending_collapses.remove_at(pc_idx)
		pc_idx -= 1
	panel["retired"] = true
	panel["alive_count"] = 0
	panel["total_count"] = 0
	panel["was_damaged"] = false
	panel["collider_dirty"] = false

	var body := _safe_staticbody(panel.get("body", null))
	if body != null:
		_body_to_panel.erase(body.get_instance_id())
		body.collision_layer = 0
		var owners: PackedInt32Array = panel.get("merged_owner_ids", PackedInt32Array())
		for oid in owners:
			body.remove_shape_owner(oid)
		owners.clear()
		panel["merged_owner_ids"] = owners

	var pnode := _safe_node3d(panel.get("node", null))
	if pnode != null:
		pnode.queue_free()

	panel["node"] = null
	panel["body"] = null
	panel["mmi"] = null
	panel["mm"] = null


# ---------------------------------------------------------------------------
# Multi-Story Structural Wing / Bay Directional Physics Collapse Registry
# Tracks exact (x, z) ground-floor structural columns & load-bearing walls per wing.
# Severing >= 55% of ground columns (or crossing support threshold) computes the true
# physical topple direction (intact centroid -> destroyed centroid), launches heavy
# rolling/tipping upper-story slabs along collapse_dir, shifts the walkable rubble
# ruins toward collapse_dir, and emits building_collapsed + building_collapsed_directional!
# ---------------------------------------------------------------------------
func register_structural_wing(
	wing_id: String,
	building_id: String,
	center: Vector3,
	footprint: Vector3,
	collapse_threshold: float = 0.52,
	outward_dir: Vector3 = Vector3.ZERO
) -> void:
	if wing_id == "":
		return
	var out_xz := Vector3(outward_dir.x, 0.0, outward_dir.z)
	if out_xz.length_squared() > 0.001:
		out_xz = out_xz.normalized()
	_wings[wing_id] = {
		"id": wing_id,
		"building_id": building_id,
		"center": center,
		"footprint": footprint,
		"threshold": clampf(collapse_threshold, 0.25, 0.85),
		"outward_dir": out_xz,
		"collapse_dir": Vector3.ZERO,
		"collapsed": false,
		"stress_warned": false,
		"total_support": 0,
		"destroyed_support": 0,
		"destroyed_support_pos_sum": Vector3.ZERO,
		"destroyed_support_pos_cnt": 0,
		"last_hit_pos": center,
		"ground_columns_total": 0,
		"ground_columns_severed": 0,
		"columns": [] as Array[Dictionary],     # {col_id, panel_id, world_pos, floor, is_ground, severed}
		"panels": [] as Array[Dictionary],      # {panel_id, floor, is_ground}
		"props": [] as Array[Dictionary],       # {body_iid, floor, is_ground, weight}
		"static_nodes": [] as Array[Dictionary],# {visual, collider, orig_layer, floor}
		"rubble_mound": null,
	}


## Registers a fine-grained destructible structural concrete/marble column (0.42m vertical blocks).
## Cutting horizontally across the column severs it, drops the upper overhang, and feeds exact (x, z)
## load-bearing coordinates into directional wing collapse toppling!
func register_structural_column(
	wing_id: String,
	building_id: String,
	col_id: String,
	base_pos: Vector3,
	width: float,
	height: float,
	depth: float,
	material_key: String = "concrete",
	floor_index: int = 0,
	is_ground_support: bool = false,
	yaw_rad: float = 0.0
) -> int:
	var w_clamped: float = maxf(width, 0.34)
	var d_clamped: float = maxf(depth, 0.34)
	var h_clamped: float = maxf(height, 0.42)
	var col_center := base_pos + Vector3(0.0, h_clamped * 0.5, 0.0)
	var blk_w: float = clampf(w_clamped * 0.52, 0.32, 0.44)
	var pid: int = register_wall_box(
		building_id,
		col_center,
		Vector3(w_clamped, h_clamped, d_clamped),
		material_key,
		yaw_rad,
		blk_w,
		0.42,
		true,
		false
	)
	if pid < 0:
		return -1

	var panel: Dictionary = _panels[pid]
	panel["is_column"] = true
	# Tuned concrete column block HP (58 HP): resists stray pistol taps, severs cleanly on a direct 3.8m Magic Blast!
	var col_hp: float = 58.0
	panel["max_hp"] = col_hp
	var cell_hp: PackedFloat32Array = panel["cell_hp"]
	for i in range(cell_hp.size()):
		cell_hp[i] = col_hp

	var col_info: Dictionary = {
		"col_id": col_id,
		"wing_id": wing_id,
		"panel_id": pid,
		"world_pos": Vector3(base_pos.x, base_pos.y + h_clamped * 0.5, base_pos.z),
		"floor": floor_index,
		"is_ground": is_ground_support,
		"severed": false,
	}
	_panel_to_column[pid] = col_info

	if wing_id != "" and _wings.has(wing_id):
		var wing: Dictionary = _wings[wing_id]
		(wing["columns"] as Array).append(col_info)
		# Register on wing panels (is_ground=false so column counts via sever logic, not per-brick noise)
		register_wing_panel(wing_id, pid, false, floor_index)
		if is_ground_support:
			wing["ground_columns_total"] = int(wing["ground_columns_total"]) + 1
			wing["total_support"] = int(wing["total_support"]) + 120
	return pid


## Registers a surrounding USTC campus landmark / building so gunfire & blasts emit masonry spall
## AND when visual_node is provided, the landmark takes cumulative HP damage and genuinely collapses into rubble!
func register_reactive_building(
	body: Variant,
	building_name: String,
	world_aabb: AABB,
	material_key: String = "concrete",
	visual_node: Variant = null,
	max_hp: float = -1.0
) -> void:
	if not is_instance_valid(body) or not (body is StaticBody3D):
		return
	var sb := body as StaticBody3D
	var surface_tag: String = _get_material_surface_tag(material_key)
	var safe_vis: Node3D = _safe_node3d(visual_node)
	var can_collapse: bool = safe_vis != null
	if can_collapse:
		sb.collision_layer = GameConfigScript.LAYER_DESTRUCTIBLE
	var eff_hp: float = max_hp
	if eff_hp <= 0.0:
		var span: float = maxf(world_aabb.size.x, maxf(world_aabb.size.y, world_aabb.size.z))
		eff_hp = clampf(span * 8.5, 130.0, 360.0)
	var rb_idx: int = _reactive_buildings.size()
	sb.set_meta("campus_building_surface", surface_tag)
	sb.set_meta("campus_building_mat", material_key)
	sb.set_meta("campus_building_name", building_name)
	sb.set_meta("reactive_bldg_idx", rb_idx)
	_reactive_buildings.append({
		"idx": rb_idx,
		"name": building_name,
		"body": sb,
		"visual": safe_vis,
		"can_collapse": can_collapse,
		"alive": true,
		"hp": eff_hp,
		"max_hp": eff_hp,
		"orig_layer": sb.collision_layer,
		"aabb": world_aabb,
		"center": world_aabb.get_center(),
		"radius": world_aabb.size.length() * 0.5,
		"mat_key": material_key,
		"surface_tag": surface_tag,
	})
	if can_collapse:
		_total_block_count += 12


func _damage_reactive_building(
	rb_info: Dictionary,
	damage: float,
	hit_pos: Vector3,
	hit_dir: Vector3,
	attacker_id: String,
	attacker_name: String,
	attacker_node: Variant,
	silent_replay: bool = false
) -> Dictionary:
	if not bool(rb_info.get("alive", true)):
		return {"hit": false, "destroyed": 0}
	var m_key: String = str(rb_info.get("mat_key", "concrete"))
	var s_tag: String = str(rb_info.get("surface_tag", "concrete"))
	var b_name: String = str(rb_info.get("name", "campus_landmark"))
	var safe_att: Node3D = _safe_node3d(attacker_node)
	var rng := _get_rng()
	var ge := _events()

	var can_collapse: bool = bool(rb_info.get("can_collapse", false))
	if can_collapse:
		rb_info["hp"] = float(rb_info["hp"]) - damage
	var collapsed_now: bool = can_collapse and float(rb_info["hp"]) <= 0.0

	if not collapsed_now:
		if not silent_replay:
			var out_n: Vector3 = -hit_dir.normalized() if hit_dir.length_squared() > 0.001 else Vector3.UP
			var spall_vel := (out_n + Vector3(rng.randf_range(-0.4, 0.4), rng.randf_range(0.2, 0.6), rng.randf_range(-0.4, 0.4))).normalized() * rng.randf_range(2.8, 6.2)
			var spall_sz := Vector3(rng.randf_range(0.18, 0.30), rng.randf_range(0.16, 0.26), rng.randf_range(0.14, 0.24))
			spawn_debris_chunk(hit_pos + out_n * 0.14, spall_sz, m_key, 12.0, spall_vel, Vector3(rng.randf_range(-7, 7), rng.randf_range(-7, 7), rng.randf_range(-7, 7)), attacker_id, attacker_name, safe_att)
			if ge != null:
				ge.impact_vfx_requested.emit(hit_pos, out_n, s_tag, 1.1)
				ge.sfx_requested.emit("brick_crumble", hit_pos, -4.0, rng.randf_range(0.92, 1.16))
		return {"hit": true, "destroyed": 0, "surface": s_tag, "spall": true}

	# Full Landmark Collapse!
	rb_info["alive"] = false
	_destroyed_block_count += 12
	var sb := _safe_staticbody(rb_info.get("body", null))
	var vis := _safe_node3d(rb_info.get("visual", null))
	if sb != null:
		sb.collision_layer = 0
	if vis != null:
		vis.visible = false

	if not silent_replay:
		var aabb: AABB = rb_info["aabb"] as AABB
		var center: Vector3 = aabb.get_center()
		var chunk_cnt: int = mini(8, maxi(4, int(aabb.size.length() * 0.25)))
		for _i in range(chunk_cnt):
			var cpos := Vector3(
				rng.randf_range(aabb.position.x + 0.4, maxf(aabb.position.x + 0.5, aabb.end.x - 0.4)),
				rng.randf_range(aabb.position.y + 0.6, maxf(aabb.position.y + 1.0, aabb.end.y * 0.72)),
				rng.randf_range(aabb.position.z + 0.4, maxf(aabb.position.z + 0.5, aabb.end.z - 0.4))
			)
			var out_v := (cpos - center)
			out_v.y = 0.0
			out_v = out_v.normalized() if out_v.length_squared() > 0.01 else Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0)).normalized()
			var vel := out_v * rng.randf_range(4.5, 11.0) + Vector3(0.0, rng.randf_range(3.0, 8.5), 0.0)
			var sz := Vector3(rng.randf_range(0.55, 1.05), rng.randf_range(0.45, 0.90), rng.randf_range(0.45, 0.95))
			spawn_debris_chunk(cpos, sz, m_key, rng.randf_range(36.0, 68.0), vel, Vector3(rng.randf_range(-5, 5), rng.randf_range(-5, 5), rng.randf_range(-5, 5)), attacker_id, attacker_name, safe_att)
		if ge != null:
			ge.blocks_destroyed.emit(b_name, 12, center, s_tag)
			ge.building_collapsed.emit(b_name, b_name, center, 1.15)
			ge.camera_shake_requested.emit(0.42, 0.45, center)
	return {"hit": true, "destroyed": 12, "surface": s_tag, "collapsed": true}


## Helper to set a panel's custom cell HP (e.g. horizontal floor trim belts = 50 HP so blasts breach cleanly!)
func set_panel_block_hp(panel_id: int, hp: float) -> void:
	if panel_id < 0 or panel_id >= _panels.size():
		return
	var panel: Dictionary = _panels[panel_id]
	var clamped_hp: float = maxf(8.0, hp)
	panel["max_hp"] = clamped_hp
	var cell_hp: PackedFloat32Array = panel["cell_hp"]
	for i in range(cell_hp.size()):
		cell_hp[i] = clamped_hp


func register_wing_panel(
	wing_id: String,
	panel_id: int,
	is_ground_support: bool,
	floor_index: int = 0
) -> void:
	if not _wings.has(wing_id) or panel_id < 0 or panel_id >= _panels.size():
		return
	var wing: Dictionary = _wings[wing_id]
	var panel: Dictionary = _panels[panel_id]
	var p_list: Array = wing["panels"]
	p_list.append({
		"panel_id": panel_id,
		"floor": floor_index,
		"is_ground": is_ground_support,
	})
	_panel_to_wing[panel_id] = {
		"wing_id": wing_id,
		"is_ground": is_ground_support,
		"floor": floor_index,
	}
	if is_ground_support and not bool(panel["is_glass"]):
		wing["total_support"] = int(wing["total_support"]) + int(panel["total_count"])


func register_wing_prop(
	wing_id: String,
	prop_body: Variant,
	floor_index: int = 0,
	is_ground_support: bool = false,
	support_weight: int = 120
) -> void:
	if not _wings.has(wing_id) or not is_instance_valid(prop_body) or not (prop_body is Object):
		return
	var body_iid: int = (prop_body as Object).get_instance_id()
	var wing: Dictionary = _wings[wing_id]
	var pr_list: Array = wing["props"]
	pr_list.append({
		"body_iid": body_iid,
		"floor": floor_index,
		"is_ground": is_ground_support,
		"weight": support_weight,
	})
	_prop_to_wing[body_iid] = {
		"wing_id": wing_id,
		"is_ground": is_ground_support,
		"weight": support_weight,
		"floor": floor_index,
	}
	if is_ground_support:
		wing["total_support"] = int(wing["total_support"]) + maxi(1, support_weight)


func register_wing_static_node(
	wing_id: String,
	visual_node: Variant,
	collider_body: Variant = null,
	floor_index: int = 0
) -> void:
	if not _wings.has(wing_id):
		return
	var wing: Dictionary = _wings[wing_id]
	var orig_layer: int = GameConfigScript.LAYER_WORLD
	var sb := _safe_staticbody(collider_body)
	if sb != null:
		orig_layer = sb.collision_layer
	var s_list: Array = wing["static_nodes"]
	s_list.append({
		"visual": visual_node,
		"collider": collider_body,
		"orig_layer": orig_layer,
		"floor": floor_index,
	})


func _record_wing_support_loss(
	wing_id: String,
	lost_weight: int,
	attacker_id: String,
	attacker_name: String,
	attacker_node: Variant,
	hit_world_pos: Vector3 = Vector3.ZERO
) -> void:
	if wing_id == "" or lost_weight <= 0 or not _wings.has(wing_id):
		return
	var wing: Dictionary = _wings[wing_id]
	if bool(wing["collapsed"]):
		return
	var total_sup: int = int(wing["total_support"])
	if total_sup <= 0:
		return
	var destroyed_sup: int = int(wing["destroyed_support"]) + lost_weight
	wing["destroyed_support"] = destroyed_sup
	if hit_world_pos != Vector3.ZERO:
		wing["destroyed_support_pos_sum"] = (wing["destroyed_support_pos_sum"] as Vector3) + hit_world_pos * float(lost_weight)
		wing["destroyed_support_pos_cnt"] = int(wing["destroyed_support_pos_cnt"]) + lost_weight
		wing["last_hit_pos"] = hit_world_pos
	var lost_ratio: float = float(destroyed_sup) / float(total_sup)
	var col_tot: int = int(wing["ground_columns_total"])
	var col_sev: int = int(wing["ground_columns_severed"])
	var col_ratio: float = (float(col_sev) / float(col_tot)) if col_tot > 0 else 0.0
	if (col_tot > 0 and col_sev >= 2 and col_ratio >= 0.495) or lost_ratio >= float(wing["threshold"]):
		# In multiplayer, ONLY Host triggers & broadcasts structural wing collapses (Clients wait for Host RPC)!
		if _is_client():
			return
		var collapse_dir: Vector3 = _compute_wing_collapse_dir(wing)
		var collapse_seed: int = 0
		if _is_host():
			collapse_seed = maxi(1, int(Time.get_ticks_usec() & 0x7FFFFFFF))
			var nm := _net()
			if nm != null and nm.has_method("broadcast_wing_collapse"):
				nm.call("broadcast_wing_collapse", wing_id, collapse_dir, attacker_id, attacker_name, collapse_seed)
		_collapse_structural_wing(wing_id, attacker_id, attacker_name, _obj_id(attacker_node), collapse_dir, collapse_seed, false)
	else:
		_queue_or_check_wing_stress(wing_id)


func _queue_or_check_wing_stress(wing_id: String, silent_replay: bool = false) -> void:
	if silent_replay or wing_id == "" or not _wings.has(wing_id):
		return
	if _defer_wing_stress_checks:
		_deferred_stress_wings[wing_id] = true
	else:
		_maybe_emit_wing_stress_warning(wing_id, false)


func _compute_wing_structural_state(wing: Dictionary) -> Dictionary:
	if bool(wing.get("collapsed", false)):
		return {
			"lost_ratio": 1.0,
			"col_progress": 1.0,
			"collapse_triggered": true,
			"structural_margin": 0.0,
		}
	var total_sup: int = int(wing.get("total_support", 0))
	var destroyed_sup: int = int(wing.get("destroyed_support", 0))
	var lost_ratio: float = (float(destroyed_sup) / float(total_sup)) if total_sup > 0 else 0.0
	var threshold: float = maxf(float(wing.get("threshold", 0.52)), 0.01)
	var col_tot: int = int(wing.get("ground_columns_total", 0))
	var col_sev: int = int(wing.get("ground_columns_severed", 0))

	var partial_col_damage: float = 0.0
	if col_tot > 0:
		var cols_arr: Array = wing.get("columns", [])
		for raw_col in cols_arr:
			if not (raw_col is Dictionary):
				continue
			var col_info := raw_col as Dictionary
			if not bool(col_info.get("is_ground", false)) or bool(col_info.get("severed", false)):
				continue
			var pid: int = int(col_info.get("panel_id", -1))
			if pid >= 0 and pid < _panels.size():
				var p: Dictionary = _panels[pid]
				var ptot: int = maxi(1, int(p.get("total_count", 1)))
				var palive: int = int(p.get("alive_count", ptot))
				var cell_frac: float = clampf(1.0 - float(palive) / float(ptot), 0.0, 1.0)
				var max_row_frac: float = 0.0
				var pcols: int = maxi(1, int(p.get("cols", 1)))
				var prows: int = int(p.get("rows", 0))
				var grid_to_cell: PackedInt32Array = p.get("grid_to_cell", PackedInt32Array())
				var cell_alive: PackedByteArray = p.get("cell_alive", PackedByteArray())
				if prows > 0 and grid_to_cell.size() >= prows * pcols:
					for r in range(prows):
						var row_damaged: int = 0
						var row_valid: int = 0
						var r_off: int = r * pcols
						for c in range(pcols):
							var ci: int = grid_to_cell[r_off + c]
							if ci >= 0 and ci < cell_alive.size():
								row_valid += 1
								if cell_alive[ci] == 0:
									row_damaged += 1
						if row_valid > 0:
							max_row_frac = maxf(max_row_frac, float(row_damaged) / float(row_valid))
				partial_col_damage += maxf(cell_frac, max_row_frac)

	var col_progress: float = clampf((float(col_sev) + partial_col_damage) / float(col_tot) / 0.495, 0.0, 1.0) if col_tot > 0 else 0.0
	var collapse_triggered: bool = (col_tot > 0 and col_sev >= 2 and (float(col_sev) / float(col_tot)) >= 0.495) or (total_sup > 0 and lost_ratio >= threshold)
	var structural_margin: float = 0.0 if collapse_triggered else clampf(1.0 - maxf(lost_ratio / threshold, col_progress), 0.0, 1.0)
	return {
		"lost_ratio": lost_ratio,
		"col_progress": col_progress,
		"collapse_triggered": collapse_triggered,
		"structural_margin": structural_margin,
	}


func _maybe_emit_wing_stress_warning(wing_id: String, silent_replay: bool = false) -> void:
	if silent_replay or wing_id == "" or not _wings.has(wing_id):
		return
	var wing: Dictionary = _wings[wing_id]
	if bool(wing.get("collapsed", false)) or bool(wing.get("stress_warned", false)):
		return
	var state: Dictionary = _compute_wing_structural_state(wing)
	if bool(state["collapse_triggered"]):
		return
	var margin: float = float(state["structural_margin"])
	if margin < WING_STRESS_MARGIN_THRESHOLD:
		wing["stress_warned"] = true
		var b_id: String = str(wing.get("building_id", ""))
		var center: Vector3 = wing.get("center", Vector3.ZERO) as Vector3
		wing_stress_warning.emit(b_id, wing_id, center, margin)
		var ge := _events()
		if ge != null:
			ge.sfx_requested.emit("building_stress_creak", center, 2.5, 1.0)


func _check_column_severed(
	panel: Dictionary,
	attacker_id: String,
	attacker_name: String,
	attacker_node: Variant,
	silent_replay: bool = false
) -> void:
	var pid: int = int(panel["id"])
	if not _panel_to_column.has(pid):
		return
	var col_info: Dictionary = _panel_to_column[pid]
	if bool(col_info["severed"]):
		return

	var cols: int = int(panel["cols"])
	var rows: int = int(panel["rows"])
	var grid_to_cell: PackedInt32Array = panel["grid_to_cell"]
	var cell_alive: PackedByteArray = panel["cell_alive"]
	var alive_cnt: int = int(panel["alive_count"])
	var tot_cnt: int = maxi(1, int(panel["total_count"]))

	# Column is severed if ANY horizontal slice (row) is completely cut through, OR >= 55% of column mass is gone!
	var severed: bool = (float(alive_cnt) / float(tot_cnt)) <= 0.45
	if not severed:
		for r in range(rows):
			var row_has_alive: bool = false
			for c in range(cols):
				var ci: int = grid_to_cell[r * cols + c]
				if ci >= 0 and cell_alive[ci] == 1:
					row_has_alive = true
					break
			if not row_has_alive:
				severed = true
				break

	var wid: String = str(col_info["wing_id"])
	if not severed:
		if not silent_replay and bool(col_info["is_ground"]) and wid != "":
			_queue_or_check_wing_stress(wid, silent_replay)
		return

	col_info["severed"] = true
	if wid == "" or not _wings.has(wid):
		return
	var wing: Dictionary = _wings[wid]
	if bool(wing["collapsed"]):
		return
	if bool(col_info["is_ground"]):
		wing["ground_columns_severed"] = int(wing["ground_columns_severed"]) + 1
		var col_pos: Vector3 = col_info["world_pos"] as Vector3
		_record_wing_support_loss(wid, 120, attacker_id, attacker_name, attacker_node, col_pos)


func _compute_wing_collapse_dir(wing: Dictionary) -> Vector3:
	var center: Vector3 = wing["center"]
	var center_xz := Vector3(center.x, 0.0, center.z)
	var destroyed_sum := Vector3.ZERO
	var destroyed_cnt: int = 0
	var intact_sum := Vector3.ZERO
	var intact_cnt: int = 0

	for col_info in (wing["columns"] as Array):
		if not bool(col_info["is_ground"]):
			continue
		var cp: Vector3 = col_info["world_pos"] as Vector3
		var cp_xz := Vector3(cp.x, 0.0, cp.z)
		if bool(col_info["severed"]):
			destroyed_sum += cp_xz
			destroyed_cnt += 1
		else:
			intact_sum += cp_xz
			intact_cnt += 1

	# 1. Exact column physics fulcrum: vector from intact-column centroid -> destroyed-column centroid!
	if destroyed_cnt > 0 and intact_cnt > 0:
		var c_intact: Vector3 = intact_sum / float(intact_cnt)
		var c_destroyed: Vector3 = destroyed_sum / float(destroyed_cnt)
		var diff: Vector3 = c_destroyed - c_intact
		diff.y = 0.0
		if diff.length() > 0.25:
			return diff.normalized()

	# 2. If all columns gone symmetrically, check destroyed-support centroid vs wing center!
	var sup_cnt: int = int(wing.get("destroyed_support_pos_cnt", 0))
	if sup_cnt > 0:
		var sup_avg: Vector3 = (wing["destroyed_support_pos_sum"] as Vector3) / float(sup_cnt)
		var diff2 := Vector3(sup_avg.x - center_xz.x, 0.0, sup_avg.z - center_xz.z)
		if diff2.length() > 0.35:
			return diff2.normalized()

	# 3. Last hit offset from wing center
	var last_p: Vector3 = wing.get("last_hit_pos", center) as Vector3
	var diff3 := Vector3(last_p.x - center_xz.x, 0.0, last_p.z - center_xz.z)
	if diff3.length() > 0.35:
		return diff3.normalized()

	# 4. Wing natural outward facing normal (away from building core toward open plaza)
	var out_d: Vector3 = wing.get("outward_dir", Vector3.ZERO) as Vector3
	if out_d.length_squared() > 0.01:
		return Vector3(out_d.x, 0.0, out_d.z).normalized()
	return Vector3(0.0, 0.0, 1.0)


func _collapse_structural_wing(
	wing_id: String,
	attacker_id: String,
	attacker_name: String,
	attacker_obj_id: int,
	override_dir: Vector3 = Vector3.ZERO,
	rng_seed: int = 0,
	silent_replay: bool = false
) -> void:
	if not _wings.has(wing_id):
		return
	var wing: Dictionary = _wings[wing_id]
	if bool(wing["collapsed"]):
		return
	wing["collapsed"] = true
	_collapsed_wing_count += 1

	var collapse_dir := Vector3(override_dir.x, 0.0, override_dir.z)
	if collapse_dir.length_squared() > 0.01:
		collapse_dir = collapse_dir.normalized()
	else:
		collapse_dir = _compute_wing_collapse_dir(wing)
	wing["collapse_dir"] = collapse_dir

	var building_id: String = str(wing["building_id"])
	var center: Vector3 = wing["center"]
	var fp: Vector3 = wing["footprint"]
	var intensity: float = clampf((fp.x * fp.z * fp.y) / 3600.0, 0.75, 1.85)

	# Determine highest floor index present in this wing for staggered directional collapse cascade!
	var max_floor: int = 0
	for pinfo in (wing["panels"] as Array):
		max_floor = maxi(max_floor, int(pinfo["floor"]))
	for sinfo in (wing["static_nodes"] as Array):
		max_floor = maxi(max_floor, int(sinfo["floor"]))

	# Late-join silent replay: instantly clear all floors, reveal walkable rubble mound & carve silent collapse crater!
	if silent_replay:
		for fl in range(0, max_floor + 1):
			_execute_wing_floor_collapse(wing, fl, attacker_id, attacker_name, attacker_obj_id, rng_seed, true)
		_reveal_wing_rubble_mound(wing)
		if is_instance_valid(destructible_ground) and destructible_ground.has_method("carve_crater"):
			var shift := collapse_dir * 3.5
			var cr: float = clampf(4.6 + intensity * 2.2, 4.6, 7.2)
			var cd: float = clampf(0.80 + intensity * 0.36, 0.80, 1.25)
			destructible_ground.call("carve_crater", Vector3(center.x + shift.x, 0.1, center.z + shift.z), cr, cd, false, false, attacker_id, attacker_name, null, true, rng_seed)
		return

	# Queue directional cascade (lower floors buckle -> upper stories lean, tip, and roll toward collapse_dir!)
	var step_idx: int = 0
	for fl in range(0, max_floor + 1):
		_pending_wing_cascades.append({
			"kind": "floor",
			"wing_id": wing_id,
			"floor": fl,
			"delay": float(step_idx) * 0.095,
			"attacker_id": attacker_id,
			"attacker_name": attacker_name,
			"attacker_obj_id": attacker_obj_id,
			"rng_seed": rng_seed,
		})
		step_idx += 1

	_pending_wing_cascades.append({
		"kind": "rubble_mound",
		"wing_id": wing_id,
		"floor": 0,
		"delay": 0.28,
		"attacker_id": attacker_id,
		"attacker_name": attacker_name,
		"attacker_obj_id": attacker_obj_id,
		"rng_seed": rng_seed,
	})

	var ge := _events()
	if ge != null:
		if ge.has_signal("building_collapsed_directional"):
			ge.building_collapsed_directional.emit(building_id, wing_id, center, collapse_dir, intensity)
		if ge.has_signal("building_collapsed"):
			ge.building_collapsed.emit(building_id, wing_id, center, intensity)
		ge.structural_collapse_triggered.emit(building_id, maxi(40, int(wing["total_support"])), center + collapse_dir * 3.0)
		ge.sfx_requested.emit("building_collapse", center, 3.0, _get_rng().randf_range(0.92, 1.04))


func _process_pending_wing_cascades(delta: float) -> void:
	var i: int = _pending_wing_cascades.size() - 1
	while i >= 0:
		var step: Dictionary = _pending_wing_cascades[i]
		step["delay"] = float(step["delay"]) - delta
		if float(step["delay"]) <= 0.0:
			var wing_id: String = str(step["wing_id"])
			var kind: String = str(step["kind"])
			var fl: int = int(step["floor"])
			var att_id: String = str(step["attacker_id"])
			var att_name: String = str(step["attacker_name"])
			var att_obj_id: int = int(step["attacker_obj_id"])
			var rseed: int = int(step.get("rng_seed", 0))
			_pending_wing_cascades.remove_at(i)
			if _wings.has(wing_id):
				if kind == "floor":
					_execute_wing_floor_collapse(_wings[wing_id], fl, att_id, att_name, att_obj_id, rseed, false)
				elif kind == "rubble_mound":
					_reveal_wing_rubble_mound(_wings[wing_id])
		i -= 1


func _execute_wing_floor_collapse(
	wing: Dictionary,
	floor_idx: int,
	attacker_id: String,
	attacker_name: String,
	attacker_obj_id: int,
	rng_seed: int = 0,
	silent_replay: bool = false
) -> void:
	var prev_rng: RandomNumberGenerator = _active_rng
	if rng_seed != 0:
		var seeded := RandomNumberGenerator.new()
		seeded.seed = rng_seed + floor_idx * 7919
		_active_rng = seeded
	var rng := _get_rng()

	var att_node: Node3D = _safe_node3d_from_id(attacker_obj_id)
	var center: Vector3 = wing["center"]
	var fp: Vector3 = wing["footprint"]
	var floor_y: float = 0.8 + float(floor_idx) * 3.9
	var collapse_dir: Vector3 = wing.get("collapse_dir", Vector3(0.0, 0.0, 1.0)) as Vector3
	if collapse_dir.length_squared() < 0.01:
		collapse_dir = Vector3(0.0, 0.0, 1.0)
	else:
		collapse_dir = Vector3(collapse_dir.x, 0.0, collapse_dir.z).normalized()
	# Exact right-hand-rule forward tipping axis: UP x collapse_dir pitches top (+Y) directly toward +collapse_dir!
	var roll_axis: Vector3 = Vector3.UP.cross(collapse_dir)
	roll_axis = roll_axis.normalized() if roll_axis.length_squared() > 0.001 else Vector3.RIGHT
	var floor_ratio: float = clampf(float(floor_idx + 1) / 4.0, 0.25, 1.25)
	var tip_speed: float = lerpf(4.2, 8.6, floor_ratio)

	# 1. Shatter all remaining fine blocks in panels on this floor, sweeping bricks toward collapse_dir!
	var frame_remaining: int = maxi(0, MAX_DEBRIS_PER_EXPLOSION - _frame_debris_spawned)
	var slab_chunks_wanted: int = 0 if silent_replay else mini(4 if floor_idx >= 2 else 3, frame_remaining)
	var fine_budget: int = 0 if silent_replay else mini(4, maxi(0, frame_remaining - slab_chunks_wanted))
	for pinfo in (wing["panels"] as Array):
		if int(pinfo["floor"]) != floor_idx:
			continue
		var pid: int = int(pinfo["panel_id"])
		if pid < 0 or pid >= _panels.size():
			continue
		var panel: Dictionary = _panels[pid]
		var cell_alive: PackedByteArray = panel["cell_alive"]
		var alive_cnt: int = int(panel["alive_count"])
		if alive_cnt <= 0:
			continue
		var stride: int = maxi(1, int(ceil(float(alive_cnt) / float(maxi(1, fine_budget)))))
		var seen: int = 0
		for ci in range(cell_alive.size()):
			if cell_alive[ci] == 1:
				var do_chunk: bool = (not silent_replay) and (fine_budget > 0) and (seen % stride == 0)
				if do_chunk:
					fine_budget -= 1
				var v := collapse_dir * (tip_speed * rng.randf_range(0.65, 1.15)) + Vector3(
					rng.randf_range(-1.8, 1.8),
					rng.randf_range(-2.6, 0.8),
					rng.randf_range(-1.8, 1.8)
				)
				_destroy_panel_cell(panel, ci, v, attacker_id, attacker_name, att_node, do_chunk, rng.randf_range(0.85, 1.45), false)
				seen += 1
		_check_attached_props_support(panel, attacker_id, attacker_name, att_node, true)

	# 2. Shatter props belonging to this floor (window frames, AC units, pilasters!)
	for pr_info in (wing["props"] as Array):
		if int(pr_info["floor"]) != floor_idx:
			continue
		var biid: int = int(pr_info["body_iid"])
		if _props.has(biid):
			var prop: Dictionary = _props[biid]
			if bool(prop["alive"]):
				var b := _safe_staticbody(prop.get("body", null))
				var bp: Vector3 = b.global_position if b != null else Vector3(center.x, floor_y, center.z)
				_damage_prop(prop, float(prop["hp"]) + 10.0, bp, (collapse_dir + Vector3(0.0, -0.5, 0.0)).normalized(), attacker_id, attacker_name, att_node, 0, false, silent_replay)

	# 3. Collapse all static floor slabs, ceilings, pilasters, and parapets registered on this floor!
	for sinfo in (wing["static_nodes"] as Array):
		if int(sinfo["floor"]) != floor_idx:
			continue
		var vis := _safe_node3d(sinfo.get("visual", null))
		if vis != null:
			vis.visible = false
		var col := _safe_staticbody(sinfo.get("collider", null))
		if col != null:
			col.collision_layer = 0

	# 3B. Clear any wing-bound batched foliage groups when ground floor collapses
	if floor_idx == 0:
		var wid_str: String = str(wing.get("id", ""))
		if wid_str != "":
			for fgrp in _batched_foliage_groups:
				if str(fgrp.get("wing_id", "")) == wid_str:
					var alive_f: PackedByteArray = fgrp["item_alive"]
					for fi in range(alive_f.size()):
						if alive_f[fi] == 1:
							_destroy_batched_foliage_item(fgrp, fi, (fgrp["origins"] as Array[Vector3])[fi], collapse_dir, true)

	# 4. Launch 3-4 MASSIVE directional toppling concrete/brick upper-story slab assemblies (skipped on silent_replay!)
	if not silent_replay and slab_chunks_wanted > 0:
		var slab_chunks: int = slab_chunks_wanted
		for k in range(slab_chunks):
			var ox: float = rng.randf_range(-fp.x * 0.34, fp.x * 0.34)
			var oz: float = rng.randf_range(-fp.z * 0.34, fp.z * 0.34)
			var forward_bias: float = floor_ratio * rng.randf_range(0.6, 2.2)
			var spos := Vector3(center.x + ox, clampf(floor_y + rng.randf_range(0.4, 1.8), 2.2, fp.y + 1.5), center.z + oz) + collapse_dir * forward_bias
			var ssz := Vector3(rng.randf_range(1.35, 2.15), rng.randf_range(0.38, 0.65), rng.randf_range(1.15, 1.85))
			var mass_kg: float = rng.randf_range(380.0, 650.0)
			var vel := collapse_dir * (tip_speed * rng.randf_range(0.85, 1.25)) + Vector3(
				rng.randf_range(-1.4, 1.4),
				rng.randf_range(-3.6, -0.8) - floor_ratio * 1.4,
				rng.randf_range(-1.4, 1.4)
			)
			var ang := roll_axis * rng.randf_range(1.4, 2.8) + Vector3(
				rng.randf_range(-0.6, 0.6),
				rng.randf_range(-0.5, 0.5),
				rng.randf_range(-0.6, 0.6)
			)
			var mat_k: String = "concrete" if (k % 2 == 0) else "red_brick"
			spawn_debris_chunk(spos, ssz, mat_k, mass_kg, vel, ang, attacker_id, attacker_name, att_node)

	_active_rng = prev_rng


func _reveal_wing_rubble_mound(wing: Dictionary) -> void:
	var raw_mound: Variant = wing.get("rubble_mound", null)
	var mound: Node3D = _safe_node3d(raw_mound)
	if mound == null:
		mound = _build_wing_rubble_mound(wing)
		wing["rubble_mound"] = mound
	if mound != null:
		var center: Vector3 = wing["center"]
		var collapse_dir: Vector3 = wing.get("collapse_dir", Vector3.ZERO) as Vector3
		var shift := Vector3(collapse_dir.x, 0.0, collapse_dir.z)
		if shift.length_squared() > 0.01:
			shift = shift.normalized()
			mound.position = Vector3(center.x, 0.0, center.z) + shift * 3.5
			mound.rotation.y = atan2(shift.x, shift.z)
		else:
			mound.position = Vector3(center.x, 0.0, center.z)
			mound.rotation.y = 0.0
		mound.visible = true
		var raw_body: Variant = mound.get_meta("rubble_collider", null)
		var sb := _safe_staticbody(raw_body)
		if sb != null:
			sb.collision_layer = GameConfigScript.LAYER_WORLD


func _build_wing_rubble_mound(wing: Dictionary) -> Node3D:
	var center: Vector3 = wing["center"]
	var fp: Vector3 = wing["footprint"]
	var mound := Node3D.new()
	mound.name = "RubbleMound_%s" % str(wing["id"])
	mound.position = Vector3(center.x, 0.0, center.z)
	_rubble_root.add_child(mound)

	var w: float = clampf(fp.x * 0.92, 6.0, 32.0)
	var d: float = clampf(fp.z * 0.92, 6.0, 24.0)
	var peak_h: float = clampf(fp.y * 0.13, 1.5, 2.3)

	# Stepped walkable fractured concrete & brick rubble pyramid (players & bots can climb right over ruins!)
	var tiers: Array[Dictionary] = [
		{"sx": w * 0.96, "sy": peak_h * 0.34, "sz": d * 0.96, "y": peak_h * 0.17, "mat": "concrete"},
		{"sx": w * 0.76, "sy": peak_h * 0.34, "sz": d * 0.76, "y": peak_h * 0.50, "mat": "red_brick"},
		{"sx": w * 0.52, "sy": peak_h * 0.32, "sz": d * 0.52, "y": peak_h * 0.82, "mat": "concrete"},
	]
	var sb := StaticBody3D.new()
	sb.name = "RubbleMoundCollider"
	sb.collision_layer = GameConfigScript.LAYER_WORLD
	sb.collision_mask = 0
	mound.add_child(sb)
	mound.set_meta("rubble_collider", sb)

	for td in tiers:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		var sz := Vector3(float(td["sx"]), float(td["sy"]), float(td["sz"]))
		bm.size = sz
		mi.mesh = bm
		mi.material_override = _get_fracture_material(str(td["mat"]))
		mi.position = Vector3(_rng.randf_range(-0.35, 0.35), float(td["y"]), _rng.randf_range(-0.35, 0.35))
		mi.rotation.y = _rng.randf_range(-0.08, 0.08)
		mound.add_child(mi)

		var cs := CollisionShape3D.new()
		var bsh := BoxShape3D.new()
		bsh.size = sz
		cs.shape = bsh
		cs.position = mi.position
		cs.rotation.y = mi.rotation.y
		sb.add_child(cs)

	# GPU-instanced jagged fractured masonry boulders & slabs crowning the rubble pile!
	var chunk_cnt: int = 24
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _chunk_meshes[0]
	mm.instance_count = chunk_cnt
	for k in range(chunk_cnt):
		var frac: float = float(k) / float(chunk_cnt)
		var ring_r: float = lerpf(0.15, 0.48, frac)
		var ang: float = float(k) * 2.39996 # Golden angle spread
		var lx: float = cos(ang) * w * ring_r
		var lz: float = sin(ang) * d * ring_r
		var ly: float = lerpf(peak_h * 1.02, peak_h * 0.25, frac)
		var sc := Vector3(_rng.randf_range(0.75, 1.85), _rng.randf_range(0.45, 1.05), _rng.randf_range(0.70, 1.65))
		var rot := Basis.from_euler(Vector3(_rng.randf_range(-0.5, 0.5), _rng.randf_range(0.0, TAU), _rng.randf_range(-0.5, 0.5))).scaled(sc)
		mm.set_instance_transform(k, Transform3D(rot, Vector3(lx, ly, lz)))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = _get_fracture_material("red_brick")
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var rubble_aabb := AABB(Vector3(-w * 0.65, -0.25, -d * 0.65), Vector3(w * 1.3, peak_h + 2.0, d * 1.3))
	mm.custom_aabb = rubble_aabb
	mmi.custom_aabb = rubble_aabb
	mmi.extra_cull_margin = 2.0
	mmi.visibility_range_end = 0.0
	mmi.ignore_occlusion_culling = true
	mound.add_child(mmi)

	return mound


func get_collapsed_wing_count() -> int:
	return _collapsed_wing_count


func get_wing_ids() -> Array[String]:
	var out: Array[String] = []
	for k in _wings.keys():
		out.append(str(k))
	return out


func get_wing_integrity(wing_id: String) -> float:
	if not _wings.has(wing_id):
		return 1.0
	var wing: Dictionary = _wings[wing_id]
	if bool(wing["collapsed"]):
		return 0.0
	var tot: int = int(wing["total_support"])
	if tot <= 0:
		return 1.0
	return clampf(1.0 - float(int(wing["destroyed_support"])) / float(tot), 0.0, 1.0)


func get_wing_structural_margin(wing_id: String) -> float:
	if not _wings.has(wing_id):
		return 1.0
	var wing: Dictionary = _wings[wing_id]
	var state: Dictionary = _compute_wing_structural_state(wing)
	return float(state["structural_margin"])


func has_wing_stress_warned(wing_id: String) -> bool:
	if not _wings.has(wing_id):
		return false
	return bool((_wings[wing_id] as Dictionary).get("stress_warned", false))


func get_wing_collapse_dir(wing_id: String) -> Vector3:
	if not _wings.has(wing_id):
		return Vector3.ZERO
	return _wings[wing_id].get("collapse_dir", Vector3.ZERO) as Vector3


func get_wing_column_stats(wing_id: String) -> Dictionary:
	if not _wings.has(wing_id):
		return {"total": 0, "severed": 0}
	var wing: Dictionary = _wings[wing_id]
	return {
		"total": int(wing.get("ground_columns_total", 0)),
		"severed": int(wing.get("ground_columns_severed", 0)),
	}


func force_collapse_wing_for_qa(
	wing_id: String,
	attacker_id: String = "qa",
	attacker_name: String = "QA",
	override_dir: Vector3 = Vector3.ZERO
) -> bool:
	if not _wings.has(wing_id):
		return false
	if bool(_wings[wing_id]["collapsed"]):
		return true
	_collapse_structural_wing(wing_id, attacker_id, attacker_name, 0, override_dir)
	return true


# ---------------------------------------------------------------------------
# Public Damage & Explosion API
# ---------------------------------------------------------------------------
func damage_collider(
	collider: Variant,
	shape_idx: int,
	damage: float,
	hit_pos: Vector3,
	hit_dir: Vector3,
	attacker_id: String = "",
	attacker_name: String = "",
	source: String = "weapon",
	attacker_node: Variant = null
) -> Dictionary:
	if not is_instance_valid(collider) or damage <= 0.0:
		return {"hit": false, "destroyed": 0}
	if not (collider is Object):
		return {"hit": false, "destroyed": 0}
	var safe_att: Node3D = _safe_node3d(attacker_node)

	# 1. Check destructible tree trunk (individual & batched MultiMesh corridor trees)
	if collider is Node and (collider as Node).has_meta("destructible_tree_id"):
		if is_instance_valid(tree_manager) and tree_manager.has_method("damage_tree"):
			var tid: String = str((collider as Node).get_meta("destructible_tree_id"))
			var felled: bool = tree_manager.damage_tree(tid, damage, hit_pos, hit_dir, attacker_id, attacker_name, safe_att)
			return {"hit": true, "destroyed": 1 if felled else 0, "surface": "wood", "tree_felled": felled}

	if collider is Node and (collider as Node).has_meta("batched_tree_species"):
		if is_instance_valid(tree_manager) and tree_manager.has_method("get_batched_tree_id"):
			var species: String = str((collider as Node).get_meta("batched_tree_species"))
			var owner_id: int = (collider as CollisionObject3D).shape_find_owner(shape_idx) if collider is CollisionObject3D else -1
			var tid: String = str(tree_manager.call("get_batched_tree_id", species, owner_id, hit_pos))
			if tid != "":
				var felled: bool = tree_manager.damage_tree(tid, damage, hit_pos, hit_dir, attacker_id, attacker_name, safe_att)
				return {"hit": true, "destroyed": 1 if felled else 0, "surface": "wood", "tree_felled": felled}
		return {"hit": false, "destroyed": 0}

	# 1B. Check reactive/collapsible USTC campus landmark building -> spall & full destruction when HP <= 0!
	if collider is Node and (collider as Node).has_meta("campus_building_surface"):
		var rb_idx: int = int((collider as Node).get_meta("reactive_bldg_idx", -1))
		if rb_idx >= 0 and rb_idx < _reactive_buildings.size():
			var rb_info: Dictionary = _reactive_buildings[rb_idx]
			var r_res: Dictionary = _damage_reactive_building(rb_info, damage, hit_pos, hit_dir, attacker_id, attacker_name, safe_att, false)
			if _is_multiplayer():
				var nm_r := _net()
				if nm_r != null and nm_r.has_method("broadcast_block_chip"):
					if bool(r_res.get("collapsed", false)):
						nm_r.call("broadcast_block_chip", "rbldg:%d" % rb_idx, 0, 0, hit_pos, hit_dir, attacker_id, attacker_name, source)
					else:
						nm_r.call("broadcast_block_chip", "reactive:%s" % str(rb_info["mat_key"]), 0, 0, hit_pos, hit_dir, attacker_id, attacker_name, source)
			return r_res
		return {"hit": false, "destroyed": 0}

	# 1C. Check batched launchable micro-props (bollards, waste bins, campus bicycles)
	if collider is Node and (collider as Node).has_meta("batched_prop_gid"):
		var gid: int = int((collider as Node).get_meta("batched_prop_gid"))
		if gid >= 0 and gid < _batched_groups.size():
			var grp: Dictionary = _batched_groups[gid]
			var owner_id: int = (collider as CollisionObject3D).shape_find_owner(shape_idx) if collider is CollisionObject3D else -1
			var idx: int = _resolve_batched_item_idx(grp, owner_id, hit_pos)
			if idx >= 0:
				var res_bp: Dictionary = _damage_batched_prop_item(grp, idx, damage, hit_pos, hit_dir, attacker_id, attacker_name, safe_att, false)
				if int(res_bp.get("destroyed", 0)) > 0 and _is_multiplayer():
					var nm_bp := _net()
					if nm_bp != null and nm_bp.has_method("broadcast_block_chip"):
						nm_bp.call("broadcast_block_chip", "bprop:%d:%d" % [gid, idx], 0, 0, hit_pos, hit_dir, attacker_id, attacker_name, source)
				return res_bp
		return {"hit": false, "destroyed": 0}

	# 1D. Check batched destructible shrubs & hedges
	if collider is Node and (collider as Node).has_meta("batched_foliage_gid"):
		var fgid: int = int((collider as Node).get_meta("batched_foliage_gid"))
		if fgid >= 0 and fgid < _batched_foliage_groups.size():
			var fgrp: Dictionary = _batched_foliage_groups[fgid]
			var owner_id: int = (collider as CollisionObject3D).shape_find_owner(shape_idx) if collider is CollisionObject3D else -1
			var idx: int = _resolve_batched_foliage_idx(fgrp, owner_id, hit_pos)
			if idx >= 0:
				var res_bf: Dictionary = _damage_batched_foliage_item(fgrp, idx, damage, hit_pos, hit_dir, false)
				if int(res_bf.get("destroyed", 0)) > 0 and _is_multiplayer():
					var nm_bf := _net()
					if nm_bf != null and nm_bf.has_method("broadcast_block_chip"):
						nm_bf.call("broadcast_block_chip", "bfol:%d:%d" % [fgid, idx], 0, 0, hit_pos, hit_dir, attacker_id, attacker_name, source)
				return res_bf
		return {"hit": false, "destroyed": 0}

	# 2. Check standalone destructible prop
	var cid: int = (collider as Object).get_instance_id()
	if _props.has(cid):
		var prop_d: Dictionary = _props[cid]
		var pres: Dictionary = _damage_prop(prop_d, damage, hit_pos, hit_dir, attacker_id, attacker_name, safe_att)
		if int(pres.get("destroyed", 0)) > 0 and _is_multiplayer():
			var nm_p := _net()
			if nm_p != null and nm_p.has_method("broadcast_block_chip"):
				nm_p.call("broadcast_block_chip", "prop:%d" % int(prop_d["id"]), 0, 0, hit_pos, hit_dir, attacker_id, attacker_name, source)
		return pres

	# 3. Check fine-grained destructible wall/slab grid panel
	if not _body_to_panel.has(cid):
		return {"hit": false, "destroyed": 0}

	var panel_idx: int = int(_body_to_panel[cid])
	var panel: Dictionary = _panels[panel_idx]
	if bool(panel.get("retired", false)):
		return {"hit": false, "destroyed": 0}
	var cell_idx: int = _resolve_cell_index(panel, hit_pos, hit_dir)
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
		var cell_col: int = (panel["cell_cols"] as PackedInt32Array)[cell_idx]
		var cell_row: int = (panel["cell_rows"] as PackedInt32Array)[cell_idx]
		# Broadcast broken fine brick to all remote peers & Host's late-join _destruction_log!
		if _is_multiplayer():
			var nm_c := _net()
			if nm_c != null and nm_c.has_method("broadcast_block_chip"):
				var net_pid: String = str(panel.get("net_id", "p_%d" % panel_idx))
				nm_c.call("broadcast_block_chip", net_pid, cell_col, cell_row, cell_wpos, hit_dir, attacker_id, attacker_name, source)
		# Crisp small 0.18-0.36m fractured bricks/shards for gunfire chipping!
		var chip_scale: float = _rng.randf_range(0.52, 0.84)
		_destroy_panel_cell(panel, cell_idx, hit_dir.normalized() * clampf(damage * 0.14, 3.5, 11.0), attacker_id, attacker_name, safe_att, true, chip_scale)
		destroyed_count = 1
		# Glass panes sympathetically shatter immediate adjacent glass cells for realistic window bursts!
		if bool(panel["is_glass"]) and damage >= 10.0:
			destroyed_count += _shatter_neighbor_glass(panel, cell_idx, hit_dir, attacker_id, attacker_name, safe_att, false)
		# Sniper / heavy caliber splash chips 32% damage to immediate neighbors for organic chipped peepholes
		elif source == "sniper" or source == "shotgun" or damage >= 48.0:
			_chip_neighbor_cells(panel, cell_idx, damage * 0.32)

		_check_panel_structural_support(panel, cell_wpos, attacker_id, attacker_name, safe_att, false)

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


# ---------------------------------------------------------------------------
# Direct RPC & Late-Join Silent Replay APIs (NEVER re-broadcast!)
# ---------------------------------------------------------------------------
func apply_network_block_chip(
	panel_id: String,
	col: int,
	row: int,
	hit_pos: Vector3,
	hit_dir: Vector3,
	attacker_id: String = "",
	attacker_name: String = "",
	source: String = "weapon",
	silent_replay: bool = false
) -> Dictionary:
	# Case A: Reactive surrounding USTC-East.glb building facade spall
	if panel_id.begins_with("reactive:"):
		if silent_replay:
			return {"hit": true, "destroyed": 0, "spall": true}
		var m_key: String = panel_id.substr(9)
		if m_key == "":
			m_key = "red_brick"
		var s_tag: String = _get_material_surface_tag(m_key)
		var out_n: Vector3 = -hit_dir.normalized() if hit_dir.length_squared() > 0.001 else Vector3.UP
		var spall_vel := (out_n + Vector3(_rng.randf_range(-0.4, 0.4), _rng.randf_range(0.2, 0.6), _rng.randf_range(-0.4, 0.4))).normalized() * _rng.randf_range(2.8, 6.2)
		var spall_sz := Vector3(_rng.randf_range(0.18, 0.30), _rng.randf_range(0.16, 0.26), _rng.randf_range(0.14, 0.24))
		spawn_debris_chunk(hit_pos + out_n * 0.14, spall_sz, m_key, 12.0, spall_vel, Vector3(_rng.randf_range(-7, 7), _rng.randf_range(-7, 7), _rng.randf_range(-7, 7)), attacker_id, attacker_name, null)
		var ge_s := _events()
		if ge_s != null:
			ge_s.impact_vfx_requested.emit(hit_pos, out_n, s_tag, 1.1)
			ge_s.sfx_requested.emit("brick_crumble", hit_pos, -4.0, _rng.randf_range(0.92, 1.16))
		return {"hit": true, "destroyed": 0, "spall": true}

	# Case A2: Collapsible campus landmark ("rbldg:<idx>")
	if panel_id.begins_with("rbldg:"):
		var ridx_str: String = panel_id.substr(6)
		if ridx_str.is_valid_int():
			var ridx: int = ridx_str.to_int()
			if ridx >= 0 and ridx < _reactive_buildings.size():
				var rbi: Dictionary = _reactive_buildings[ridx]
				if bool(rbi.get("alive", true)):
					return _damage_reactive_building(rbi, float(rbi.get("hp", 200.0)) + 50.0, hit_pos, hit_dir, attacker_id, attacker_name, null, silent_replay)
		return {"hit": false, "destroyed": 0}

	# Case B: Deterministic standalone destructible prop (window frame, parasol, chalkboard, AC unit)
	if panel_id.begins_with("prop:"):
		var pid_str: String = panel_id.substr(5)
		if pid_str.is_valid_int():
			var pid_i: int = pid_str.to_int()
			if _prop_id_to_body_iid.has(pid_i):
				var biid: int = int(_prop_id_to_body_iid[pid_i])
				if _props.has(biid):
					var prop: Dictionary = _props[biid]
					if bool(prop["alive"]):
						return _damage_prop(prop, float(prop["hp"]) + 10.0, hit_pos, hit_dir, attacker_id, attacker_name, null, 0 if silent_replay else 2, true, silent_replay)
		return {"hit": false, "destroyed": 0}

	# Case B2: Batched launchable micro-prop ("bprop:<gid>:<idx>")
	if panel_id.begins_with("bprop:"):
		var parts := panel_id.substr(6).split(":")
		if parts.size() >= 2 and parts[0].is_valid_int() and parts[1].is_valid_int():
			var gid_i: int = parts[0].to_int()
			var idx_i: int = parts[1].to_int()
			if gid_i >= 0 and gid_i < _batched_groups.size():
				var grp: Dictionary = _batched_groups[gid_i]
				var alive_b: PackedByteArray = grp["item_alive"]
				if idx_i >= 0 and idx_i < alive_b.size() and alive_b[idx_i] == 1:
					return _damage_batched_prop_item(grp, idx_i, 999.0, hit_pos, hit_dir, attacker_id, attacker_name, null, silent_replay)
		return {"hit": false, "destroyed": 0}

	# Case B3: Batched destructible shrub/hedge ("bfol:<fgid>:<idx>")
	if panel_id.begins_with("bfol:"):
		var parts := panel_id.substr(5).split(":")
		if parts.size() >= 2 and parts[0].is_valid_int() and parts[1].is_valid_int():
			var fgid_i: int = parts[0].to_int()
			var idx_i: int = parts[1].to_int()
			if fgid_i >= 0 and fgid_i < _batched_foliage_groups.size():
				var fgrp: Dictionary = _batched_foliage_groups[fgid_i]
				var alive_f: PackedByteArray = fgrp["item_alive"]
				if idx_i >= 0 and idx_i < alive_f.size() and alive_f[idx_i] == 1:
					return _damage_batched_foliage_item(fgrp, idx_i, 999.0, hit_pos, hit_dir, silent_replay)
		return {"hit": false, "destroyed": 0}

	# Case C: Fine-grained destructible wall/slab grid panel (_panel_net_alias "w_..." or "p_42" or "42")
	var panel_idx: int = -1
	if _panel_net_alias.has(panel_id):
		panel_idx = int(_panel_net_alias[panel_id])
	else:
		var num_str: String = panel_id.substr(2) if panel_id.begins_with("p_") else panel_id
		if not num_str.is_valid_int():
			return {"hit": false, "destroyed": 0}
		panel_idx = num_str.to_int()
	if panel_idx < 0 or panel_idx >= _panels.size():
		return {"hit": false, "destroyed": 0}

	var panel: Dictionary = _panels[panel_idx]
	if bool(panel.get("retired", false)):
		return {"hit": false, "destroyed": 0}
	var cols: int = int(panel["cols"])
	var rows: int = int(panel["rows"])
	var grid_to_cell: PackedInt32Array = panel["grid_to_cell"]
	var cell_alive: PackedByteArray = panel["cell_alive"]
	var cell_idx: int = -1
	if col >= 0 and col < cols and row >= 0 and row < rows:
		cell_idx = grid_to_cell[row * cols + col]
	if cell_idx < 0 or cell_alive[cell_idx] == 0:
		cell_idx = _resolve_cell_index(panel, hit_pos, hit_dir)
	if cell_idx < 0 or cell_alive[cell_idx] == 0:
		return {"hit": false, "destroyed": 0}

	var cell_wpos: Vector3 = (panel["cell_world_pos"] as Array[Vector3])[cell_idx]
	var surface_tag: String = str(panel["surface_tag"])
	var building_id: String = str(panel["building_id"])
	var launch_v: Vector3 = (hit_dir.normalized() if hit_dir.length_squared() > 0.001 else Vector3.UP) * 6.5
	_destroy_panel_cell(panel, cell_idx, launch_v, attacker_id, attacker_name, null, not silent_replay, 0.70, not silent_replay)
	var destroyed_count: int = 1
	if bool(panel["is_glass"]):
		destroyed_count += _shatter_neighbor_glass(panel, cell_idx, hit_dir, attacker_id, attacker_name, null, silent_replay)
	elif source == "sniper" or source == "shotgun":
		_chip_neighbor_cells(panel, cell_idx, 12.0)

	_check_panel_structural_support(panel, cell_wpos, attacker_id, attacker_name, null, silent_replay)
	if not silent_replay:
		var ge := _events()
		if ge != null:
			ge.blocks_destroyed.emit(building_id, destroyed_count, cell_wpos, surface_tag)
			var sfx_id := "glass_shatter" if bool(panel["is_glass"]) else "brick_crumble"
			ge.sfx_requested.emit(sfx_id, cell_wpos, -2.0, _rng.randf_range(0.88, 1.15))

	return {
		"hit": true,
		"destroyed": destroyed_count,
		"surface": surface_tag,
		"building_id": building_id,
		"world_pos": cell_wpos,
	}


func apply_network_explosion(
	center: Vector3,
	radius: float,
	structural_dmg: float,
	attacker_id: String = "",
	attacker_name: String = "",
	rng_seed: int = 0,
	silent_replay: bool = false
) -> Dictionary:
	var res: Dictionary = apply_explosion(center, radius, structural_dmg, attacker_id, attacker_name, null, 24.0, rng_seed, silent_replay, true)
	if is_instance_valid(destructible_ground) and destructible_ground.has_method("carve_crater_for_explosion"):
		var cres: Variant = destructible_ground.call("carve_crater_for_explosion", center, radius, attacker_id, attacker_name, null, silent_replay, rng_seed)
		if cres is Dictionary:
			res["crater"] = cres
	return res


func apply_network_wing_collapse(
	wing_id: String,
	collapse_dir: Vector3,
	attacker_id: String = "",
	attacker_name: String = "",
	rng_seed: int = 0,
	silent_replay: bool = false
) -> bool:
	if not _wings.has(wing_id):
		return false
	if bool(_wings[wing_id]["collapsed"]):
		return false
	_collapse_structural_wing(wing_id, attacker_id, attacker_name, 0, collapse_dir, rng_seed, silent_replay)
	return true


func _resolve_batched_item_idx(grp: Dictionary, owner_id: int, hit_pos: Vector3) -> int:
	var owner_to_idx: Dictionary = grp.get("owner_to_idx", {})
	if owner_to_idx.has(owner_id):
		return int(owner_to_idx[owner_id])
	var origins: Array[Vector3] = grp["item_origins"]
	var alive_arr: PackedByteArray = grp["item_alive"]
	var best_idx: int = -1
	var best_d2: float = 4.0
	for i in range(origins.size()):
		if alive_arr[i] == 0:
			continue
		var d2: float = origins[i].distance_squared_to(hit_pos)
		if d2 < best_d2:
			best_d2 = d2
			best_idx = i
	return best_idx


func _damage_batched_prop_item(
	grp: Dictionary,
	idx: int,
	damage: float,
	hit_pos: Vector3,
	hit_dir: Vector3,
	attacker_id: String,
	attacker_name: String,
	safe_att: Node3D,
	silent_replay: bool
) -> Dictionary:
	var alive_arr: PackedByteArray = grp["item_alive"]
	if idx < 0 or idx >= alive_arr.size() or alive_arr[idx] == 0:
		return {"hit": false, "destroyed": 0}
	var hp_arr: PackedFloat32Array = grp["item_hp"]
	hp_arr[idx] -= damage
	var surface_tag: String = str(grp["surface_tag"])
	var building_id: String = str(grp["building_id"])
	var ge := _events()
	if not silent_replay and ge != null:
		ge.block_damaged.emit(building_id, hit_pos, damage, surface_tag)

	if hp_arr[idx] > 0.0:
		return {"hit": true, "destroyed": 0, "surface": surface_tag}

	alive_arr[idx] = 0
	_destroyed_block_count += 1
	var b_body := _safe_staticbody(grp.get("body", null))
	var idx_to_owner: PackedInt32Array = grp.get("idx_to_owner", PackedInt32Array())
	if b_body != null and idx < idx_to_owner.size():
		b_body.shape_owner_set_disabled(idx_to_owner[idx], true)

	var mms: Array = grp["multimeshes"]
	var per_item: Array = grp["instances_per_item"]
	var hide_pos: Vector3 = (grp["item_origins"] as Array[Vector3])[idx]
	var hidden_xf := Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), hide_pos)
	for m_i in range(mms.size()):
		var raw_m: Variant = mms[m_i]
		var mm: MultiMesh = null
		if is_instance_valid(raw_m) and raw_m is MultiMeshInstance3D:
			mm = (raw_m as MultiMeshInstance3D).multimesh
		elif is_instance_valid(raw_m) and raw_m is MultiMesh:
			mm = raw_m as MultiMesh
		if mm == null:
			continue
		var stride_i: int = int(per_item[m_i])
		var base_i: int = idx * stride_i
		for sub in range(stride_i):
			if base_i + sub < mm.instance_count:
				mm.set_instance_transform(base_i + sub, hidden_xf)

	if not silent_replay:
		var ipos: Vector3 = (grp["item_origins"] as Array[Vector3])[idx]
		var yaws: PackedFloat32Array = grp["item_yaws"]
		var yaw_i: float = yaws[idx] if idx < yaws.size() else 0.0
		var rng := _get_rng()
		var out_dir: Vector3 = Vector3(hit_dir.x, 0.0, hit_dir.z)
		out_dir = out_dir.normalized() if out_dir.length_squared() > 0.001 else Vector3.FORWARD
		var launch_v := out_dir * rng.randf_range(5.5, 10.5) + Vector3(0.0, rng.randf_range(2.6, 5.2), 0.0)
		var spin_v := Vector3(rng.randf_range(-8.0, 8.0), rng.randf_range(-8.0, 8.0), rng.randf_range(-8.0, 8.0))
		_spawn_batched_proxy_body(grp, ipos, yaw_i, launch_v, spin_v, attacker_id, attacker_name, safe_att)
		if ge != null:
			ge.impact_vfx_requested.emit(ipos, Vector3.UP, surface_tag, 0.85)
			ge.blocks_destroyed.emit(building_id, 1, ipos, surface_tag)
			ge.sfx_requested.emit("brick_crumble", ipos, -2.0, rng.randf_range(0.90, 1.20))

	return {"hit": true, "destroyed": 1, "surface": surface_tag}


func _resolve_batched_foliage_idx(fgrp: Dictionary, owner_id: int, hit_pos: Vector3) -> int:
	var owner_to_idx: Dictionary = fgrp.get("owner_to_idx", {})
	if owner_to_idx.has(owner_id):
		return int(owner_to_idx[owner_id])
	var origins: Array[Vector3] = fgrp["origins"]
	var alive_arr: PackedByteArray = fgrp["item_alive"]
	var best_idx: int = -1
	var best_d2: float = 4.0
	for i in range(origins.size()):
		if alive_arr[i] == 0:
			continue
		var d2: float = origins[i].distance_squared_to(hit_pos)
		if d2 < best_d2:
			best_d2 = d2
			best_idx = i
	return best_idx


func _damage_batched_foliage_item(
	fgrp: Dictionary,
	idx: int,
	damage: float,
	hit_pos: Vector3,
	hit_dir: Vector3,
	silent_replay: bool
) -> Dictionary:
	var alive_arr: PackedByteArray = fgrp["item_alive"]
	if idx < 0 or idx >= alive_arr.size() or alive_arr[idx] == 0:
		return {"hit": false, "destroyed": 0}
	var hp_arr: PackedFloat32Array = fgrp["item_hp"]
	hp_arr[idx] -= damage
	var out_n: Vector3 = -hit_dir.normalized() if hit_dir.length_squared() > 0.001 else Vector3.UP
	var ge := _events()
	if not silent_replay and ge != null:
		ge.block_damaged.emit("campus_foliage", hit_pos, damage, "wood")
		ge.impact_vfx_requested.emit(hit_pos, out_n, "wood", 0.95)
	if hp_arr[idx] <= 0.0:
		_destroy_batched_foliage_item(fgrp, idx, hit_pos, hit_dir, silent_replay)
		return {"hit": true, "destroyed": 1, "surface": "wood"}
	return {"hit": true, "destroyed": 0, "surface": "wood"}


func _destroy_batched_foliage_item(
	fgrp: Dictionary,
	idx: int,
	hit_pos: Vector3,
	_hit_dir: Vector3,
	silent_replay: bool
) -> void:
	var alive_arr: PackedByteArray = fgrp["item_alive"]
	if idx < 0 or idx >= alive_arr.size() or alive_arr[idx] == 0:
		return
	alive_arr[idx] = 0
	var f_body := _safe_staticbody(fgrp.get("body", null))
	var idx_to_owner: PackedInt32Array = fgrp.get("idx_to_owner", PackedInt32Array())
	if f_body != null and idx < idx_to_owner.size():
		f_body.shape_owner_set_disabled(idx_to_owner[idx], true)
	var mmi: Variant = fgrp.get("mmi", null)
	if is_instance_valid(mmi) and mmi is MultiMeshInstance3D and (mmi as MultiMeshInstance3D).multimesh != null:
		var origins_arr: Array[Vector3] = fgrp.get("origins", [] as Array[Vector3])
		var f_hide_pos: Vector3 = origins_arr[idx] if idx < origins_arr.size() else hit_pos
		(mmi as MultiMeshInstance3D).multimesh.set_instance_transform(
			idx,
			Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), f_hide_pos)
		)
	if not silent_replay:
		var ge := _events()
		if ge != null:
			ge.impact_vfx_requested.emit(hit_pos, Vector3.UP, "wood", 1.2)
			ge.sfx_requested.emit("wood_snap", hit_pos, -4.0, _get_rng().randf_range(0.95, 1.18))


func flush_dirty_colliders_now() -> void:
	_flush_dirty_panel_colliders()


func apply_explosion(
	center: Vector3,
	radius: float,
	max_damage: float,
	attacker_id: String = "",
	attacker_name: String = "",
	source_or_seed: Variant = null,
	impulse_or_silent: Variant = 24.0,
	rng_seed: int = 0,
	silent_replay: bool = false,
	from_network: bool = false
) -> Dictionary:
	# Support BOTH legacy (..., source_node, impulse_strength) AND deterministic (..., rng_seed, silent_replay)!
	var safe_source: Node3D = null
	var impulse_strength: float = 24.0
	var eff_seed: int = rng_seed
	var eff_silent: bool = silent_replay
	if source_or_seed is int:
		eff_seed = int(source_or_seed)
	else:
		safe_source = _safe_node3d(source_or_seed)
	if impulse_or_silent is bool:
		eff_silent = bool(impulse_or_silent) or silent_replay
	elif impulse_or_silent is float or impulse_or_silent is int:
		impulse_strength = float(impulse_or_silent)

	var prev_rng: RandomNumberGenerator = _active_rng
	if eff_seed != 0:
		var seeded := RandomNumberGenerator.new()
		seeded.seed = eff_seed
		_active_rng = seeded
	var rng := _get_rng()

	var safe_source_id: int = _obj_id(safe_source)
	var total_destroyed: int = 0
	var total_collapsed: int = 0
	var affected_buildings: Dictionary = {}
	var prev_defer_stress: bool = _defer_wing_stress_checks
	_defer_wing_stress_checks = true
	if not prev_defer_stress:
		_deferred_stress_wings.clear()

	# 1. Collect all fine blocks destroyed across panels in blast sphere so we can enforce a strict
	#    per-explosion rubble budget (<= MAX_DEBRIS_PER_EXPLOSION) fairly across every impacted wall!
	var hit_batches: Array[Dictionary] = []
	var total_panel_cells_hit: int = 0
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
			# Surgical organic jagged crater boundary (100% deterministic math across every peer!)
			var jagged_mult: float = 0.82 + 0.26 * absf(sin(cpos.x * 3.7 + cpos.y * 5.3 + cpos.z * 4.1))
			var eff_radius: float = radius * jagged_mult
			if dist > eff_radius:
				continue

			var falloff: float = clampf(1.0 - (dist / eff_radius), 0.0, 1.0)
			var cell_dmg: float = max_damage * pow(falloff, 1.75)
			cell_hp[i] -= cell_dmg
			if cell_hp[i] <= 0.0:
				panel_destroyed_cells.append(i)
			elif cell_dmg >= 4.0:
				_mark_cell_cracked_visual(panel, i)

		if not panel_destroyed_cells.is_empty():
			hit_batches.append({"panel": panel, "cells": panel_destroyed_cells})
			total_panel_cells_hit += panel_destroyed_cells.size()

	var explosion_debris_budget: int = 0 if eff_silent else MAX_DEBRIS_PER_EXPLOSION
	var panel_budget: int = mini(explosion_debris_budget, maxi(1, total_panel_cells_hit))
	var global_stride: int = maxi(1, int(ceil(float(maxi(1, total_panel_cells_hit)) / float(maxi(1, panel_budget)))))
	var global_cell_counter: int = 0

	for batch in hit_batches:
		var panel: Dictionary = batch["panel"]
		var panel_destroyed_cells: Array[int] = batch["cells"]
		var cell_wpos_arr: Array[Vector3] = panel["cell_world_pos"]
		for k in range(panel_destroyed_cells.size()):
			var cidx: int = panel_destroyed_cells[k]
			var cpos: Vector3 = cell_wpos_arr[cidx]
			var out_dir: Vector3 = (cpos - center)
			var d: float = maxf(out_dir.length(), 0.25)
			out_dir = (out_dir / d) + Vector3(0.0, 0.32, 0.0)
			var speed: float = clampf(impulse_strength * (1.0 - d / (radius * 1.35)) * rng.randf_range(0.55, 1.05), 4.5, 22.0)
			var spawn_chunk: bool = (not eff_silent) and (explosion_debris_budget > 0) and (global_cell_counter % global_stride == 0)
			if spawn_chunk:
				explosion_debris_budget -= 1
			# Multi-scale jagged blast debris: chunky 0.45-0.85m reinforced-concrete/masonry fragments!
			var chunk_scale: float = rng.randf_range(1.15, 1.95)
			_destroy_panel_cell(panel, cidx, out_dir.normalized() * speed, attacker_id, attacker_name, safe_source, spawn_chunk, chunk_scale, not eff_silent)
			global_cell_counter += 1

		total_destroyed += panel_destroyed_cells.size()
		var b_id: String = panel["building_id"]
		affected_buildings[b_id] = int(affected_buildings.get(b_id, 0)) + panel_destroyed_cells.size()
		total_collapsed += _check_panel_structural_support(panel, center, attacker_id, attacker_name, safe_source, eff_silent)

	# 2. Damage standalone destructible & launchable streetscape/structural props inside blast radius!
	# Uses exact closest-point AABB distance so tall flagpoles, wide stairs, & statues register blasts cleanly!
	var launched_props_budget: int = 0 if eff_silent else MAX_LAUNCHED_PROPS_PER_EXPLOSION
	for pid_key in _props.keys():
		var prop: Dictionary = _props[pid_key]
		if not bool(prop["alive"]):
			continue
		var body: StaticBody3D = _safe_staticbody(prop.get("body", null))
		if body == null:
			continue
		var ppos: Vector3 = body.global_position
		var is_launch: bool = bool(prop.get("is_launchable", false))
		var eff_dist: float = 0.0
		var closest_pt: Vector3 = ppos
		if prop.has("world_aabb"):
			var wa: AABB = prop["world_aabb"] as AABB
			closest_pt = Vector3(
				clampf(center.x, wa.position.x, wa.end.x),
				clampf(center.y, wa.position.y, wa.end.y),
				clampf(center.z, wa.position.z, wa.end.z)
			)
			eff_dist = center.distance_to(closest_pt)
		else:
			var csize: Vector3 = prop["chunk_size"]
			var half_ext: float = maxf(csize.x, maxf(csize.y, csize.z)) * 0.65
			eff_dist = maxf(0.0, ppos.distance_to(center) - half_ext)
		var blast_reach: float = (radius + 2.2) if is_launch else (radius * 1.18)
		if eff_dist > blast_reach:
			continue
		var falloff: float = clampf(1.0 - eff_dist / blast_reach, 0.25 if is_launch else 0.18, 1.0)
		var out_dir: Vector3 = (closest_pt - center)
		out_dir = out_dir.normalized() if out_dir.length_squared() > 0.001 else Vector3.UP
		var prop_chunk_cap: int = 0
		if not eff_silent:
			if is_launch:
				prop_chunk_cap = 1 if launched_props_budget > 0 else 0
			else:
				var wa_sz: float = (prop["world_aabb"] as AABB).size.length() if prop.has("world_aabb") else 1.0
				var want_chunks: int = 3 if wa_sz > 6.0 else (2 if wa_sz > 3.0 else 1)
				prop_chunk_cap = mini(want_chunks, explosion_debris_budget)
		var res := _damage_prop(prop, max_damage * falloff, closest_pt, out_dir, attacker_id, attacker_name, safe_source, prop_chunk_cap, true, eff_silent, center, radius)
		if int(res.get("destroyed", 0)) > 0:
			total_destroyed += int(res.get("destroyed", 0))
			if is_launch:
				launched_props_budget = maxi(0, launched_props_budget - prop_chunk_cap)
			else:
				explosion_debris_budget = maxi(0, explosion_debris_budget - prop_chunk_cap)

	# 2B. Blast GPU-instanced campus micro-props (granite bollards, waste bins, shared bicycles!)
	var batched_budget: int = 0 if eff_silent else MAX_LAUNCHED_BATCHED_PER_EXPLOSION
	var batched_reach: float = radius + 2.2
	var batched_reach_sq: float = batched_reach * batched_reach
	for grp in _batched_groups:
		var origins: Array[Vector3] = grp["item_origins"]
		var yaws: PackedFloat32Array = grp["item_yaws"]
		var alive_arr: PackedByteArray = grp["item_alive"]
		var mms: Array = grp["multimeshes"]
		var per_item: Array = grp["instances_per_item"]
		var b_body := _safe_staticbody(grp.get("body", null))
		var idx_to_owner: PackedInt32Array = grp.get("idx_to_owner", PackedInt32Array())
		for idx in range(origins.size()):
			if alive_arr[idx] == 0:
				continue
			var ipos: Vector3 = origins[idx]
			var d2: float = ipos.distance_squared_to(center)
			if d2 > batched_reach_sq:
				continue
			alive_arr[idx] = 0
			_destroyed_block_count += 1
			total_destroyed += 1
			if b_body != null and idx < idx_to_owner.size():
				b_body.shape_owner_set_disabled(idx_to_owner[idx], true)
			var hidden_xf := Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), ipos)
			for m_i in range(mms.size()):
				var raw_m: Variant = mms[m_i]
				var mm: MultiMesh = null
				if is_instance_valid(raw_m) and raw_m is MultiMeshInstance3D:
					mm = (raw_m as MultiMeshInstance3D).multimesh
				elif is_instance_valid(raw_m) and raw_m is MultiMesh:
					mm = raw_m as MultiMesh
				if mm == null:
					continue
				var stride_i: int = int(per_item[m_i])
				var base_i: int = idx * stride_i
				for sub in range(stride_i):
					if base_i + sub < mm.instance_count:
						mm.set_instance_transform(base_i + sub, hidden_xf)
			if not eff_silent and batched_budget > 0:
				batched_budget -= 1
				var dist_b: float = sqrt(d2)
				var b_falloff: float = clampf(1.0 - dist_b / batched_reach, 0.25, 1.0)
				var out_b: Vector3 = ipos - center
				out_b.y = 0.0
				out_b = out_b.normalized() if out_b.length_squared() > 0.001 else Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0)).normalized()
				var mass_b: float = float(grp["mass"])
				var mass_scale: float = clampf(30.0 / maxf(mass_b, 12.0), 0.65, 1.35)
				var spd_b: float = clampf(rng.randf_range(10.5, 19.5) * b_falloff * mass_scale, 9.0, 22.0)
				var up_b: float = rng.randf_range(5.2, 10.5) * clampf(b_falloff + 0.25, 0.5, 1.15)
				var launch_v := out_b * spd_b + Vector3(rng.randf_range(-1.4, 1.4), up_b, rng.randf_range(-1.4, 1.4))
				var spin_v := Vector3(rng.randf_range(-12.5, 12.5), rng.randf_range(-10.5, 10.5), rng.randf_range(-12.5, 12.5))
				if spin_v.length() < 5.5:
					spin_v = spin_v.normalized() * 7.5 if spin_v.length_squared() > 0.01 else Vector3(6.5, 4.0, -5.5)
				_spawn_batched_proxy_body(grp, ipos, yaws[idx], launch_v, spin_v, attacker_id, attacker_name, safe_source)
				var ge_b := _events()
				if ge_b != null:
					ge_b.impact_vfx_requested.emit(ipos, Vector3.UP, str(grp["surface_tag"]), 0.85)
					if batched_budget % 3 == 0:
						ge_b.sfx_requested.emit("brick_crumble", ipos, -2.0, rng.randf_range(0.92, 1.24))

	# 2C. Blast GPU-instanced corridor shrubs & hedges cleanly
	for fgrp in _batched_foliage_groups:
		var f_origins: Array[Vector3] = fgrp["origins"]
		var f_radii: PackedFloat32Array = fgrp["radii"]
		var f_heights: PackedFloat32Array = fgrp["heights"]
		var f_alive: PackedByteArray = fgrp["item_alive"]
		var f_hp: PackedFloat32Array = fgrp["item_hp"]
		for idx in range(f_origins.size()):
			if f_alive[idx] == 0:
				continue
			var r_s: float = f_radii[idx] if idx < f_radii.size() else 0.7
			var h_s: float = f_heights[idx] if idx < f_heights.size() else 0.9
			var ipos: Vector3 = f_origins[idx] + Vector3(0.0, h_s * 0.45, 0.0)
			var reach_s: float = radius + r_s + 0.8
			var d2: float = ipos.distance_squared_to(center)
			if d2 > reach_s * reach_s:
				continue
			var falloff_s: float = clampf(1.0 - sqrt(d2) / reach_s, 0.25, 1.0)
			f_hp[idx] -= max_damage * falloff_s
			if f_hp[idx] <= 0.0:
				_destroy_batched_foliage_item(fgrp, idx, ipos, (ipos - center).normalized(), eff_silent)
				total_destroyed += 1

	# 3. Blast nearby active unfrozen RigidBody3D debris outward (skipped on silent_replay!)
	if not eff_silent:
		for entry in _active_debris:
			if bool(entry.get("settled", false)):
				continue
			var rb: RigidBody3D = _safe_rigidbody(entry.get("body", null))
			if rb == null:
				continue
			var diff: Vector3 = rb.global_position - center
			var dist: float = diff.length()
			if dist < radius * 1.4 and dist > 0.05:
				var falloff: float = 1.0 - dist / (radius * 1.4)
				var push_dir: Vector3 = (diff / dist + Vector3(0.0, 0.45, 0.0)).normalized()
				rb.apply_central_impulse(push_dir * rb.mass * impulse_strength * 0.45 * falloff)
				entry["attacker_id"] = attacker_id
				entry["attacker_name"] = attacker_name
				entry["attacker_obj_id"] = safe_source_id

	# 4. Fell/damage destructible USTC trees inside blast radius (never re-broadcasts per-tree inside synced blast!)
	var trees_felled: int = 0
	if is_instance_valid(tree_manager) and tree_manager.has_method("apply_explosion"):
		trees_felled = int(tree_manager.apply_explosion(center, radius, max_damage, attacker_id, attacker_name, safe_source, from_network or _is_multiplayer(), eff_silent))

	# 5. Damage & collapse surrounding USTC campus landmarks inside blast radius (runs in silent_replay too so late-joiners see collapsed gates!)
	var spall_budget: int = 0 if eff_silent else mini(6, maxi(4, explosion_debris_budget))
	var ge_r := _events()
	for rb_info in _reactive_buildings:
		if not bool(rb_info.get("alive", true)):
			continue
		var r_aabb: AABB = rb_info["aabb"] as AABB
		var expanded := r_aabb.grow(radius + 1.4)
		if not expanded.has_point(center):
			continue
		var closest := Vector3(
			clampf(center.x, r_aabb.position.x, r_aabb.end.x),
			clampf(center.y, r_aabb.position.y, r_aabb.end.y),
			clampf(center.z, r_aabb.position.z, r_aabb.end.z)
		)
		var dist_rb: float = center.distance_to(closest)
		var out_n: Vector3 = center - closest
		out_n = out_n.normalized() if out_n.length_squared() > 0.001 else Vector3.UP
		var falloff_rb: float = clampf(1.0 - dist_rb / (radius + 1.6), 0.25, 1.0)
		var rb_res: Dictionary = _damage_reactive_building(rb_info, max_damage * falloff_rb, closest, -out_n, attacker_id, attacker_name, safe_source, eff_silent)
		if int(rb_res.get("destroyed", 0)) > 0:
			total_destroyed += int(rb_res.get("destroyed", 0))
			continue
		if not eff_silent and spall_budget > 0:
			var mat_k: String = str(rb_info["mat_key"])
			var s_tag: String = str(rb_info["surface_tag"])
			var chunks_here: int = mini(3, spall_budget)
			spall_budget -= chunks_here
			for _sc in range(chunks_here):
				var jitter := Vector3(rng.randf_range(-1.1, 1.1), rng.randf_range(-0.6, 1.1), rng.randf_range(-1.1, 1.1))
				var sp_pos := closest + out_n * 0.22 + jitter * 0.5
				var sp_vel := (out_n + Vector3(rng.randf_range(-0.5, 0.5), rng.randf_range(0.25, 0.75), rng.randf_range(-0.5, 0.5))).normalized() * rng.randf_range(4.5, 11.5)
				var sp_sz := Vector3(rng.randf_range(0.32, 0.62), rng.randf_range(0.26, 0.48), rng.randf_range(0.24, 0.45))
				spawn_debris_chunk(sp_pos, sp_sz, mat_k, rng.randf_range(22.0, 48.0), sp_vel, Vector3(rng.randf_range(-6, 6), rng.randf_range(-6, 6), rng.randf_range(-6, 6)), attacker_id, attacker_name, safe_source)
			if ge_r != null:
				ge_r.impact_vfx_requested.emit(closest + out_n * 0.12, out_n, s_tag, 1.45)
				ge_r.sfx_requested.emit("brick_crumble", closest, -1.0, rng.randf_range(0.84, 1.06))

	if not eff_silent:
		var ge := _events()
		if total_destroyed > 0 and ge != null:
			for b_id in affected_buildings.keys():
				ge.blocks_destroyed.emit(str(b_id), int(affected_buildings[b_id]), center, "brick")

	_defer_wing_stress_checks = prev_defer_stress
	if not prev_defer_stress:
		var stress_wings: Array = _deferred_stress_wings.keys()
		_deferred_stress_wings.clear()
		if not eff_silent:
			for sw_id in stress_wings:
				_maybe_emit_wing_stress_warning(str(sw_id), false)

	_active_rng = prev_rng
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
	source: Variant,
	_weapon_id: String
) -> void:
	# ONLY execute direct local explosion on GameEvents.explosion_requested in OFFLINE mode!
	# In multiplayer, NetworkManager.net_explosion_received -> apply_network_explosion drives all blasts (ZERO double-explosion!).
	if not _is_offline():
		return
	var att_id: String = ""
	var att_name: String = ""
	var safe_src: Node3D = _safe_node3d(source)
	if safe_src != null:
		if safe_src.get("actor_id") != null:
			att_id = str(safe_src.get("actor_id"))
		elif safe_src.name != "":
			att_id = safe_src.name
		if safe_src.get("actor_name") != null:
			att_name = str(safe_src.get("actor_name"))
		else:
			att_name = att_id
	apply_explosion(position, radius, structural_damage, att_id, att_name, safe_src, impulse)


# ---------------------------------------------------------------------------
# Lazy Intact-Box -> Greedy 2D Rectangle-Merged Strip Colliders (Debounced!)
# ---------------------------------------------------------------------------
func _mark_panel_collider_dirty(panel: Dictionary) -> void:
	panel["was_damaged"] = true
	panel["collider_dirty"] = true
	_dirty_collider_panels[int(panel["id"])] = true
	if not _collider_flush_queued:
		_collider_flush_queued = true
		call_deferred("_flush_dirty_panel_colliders")


func _flush_dirty_panel_colliders() -> void:
	_collider_flush_queued = false
	if _dirty_collider_panels.is_empty():
		return
	var panel_ids: Array = _dirty_collider_panels.keys()
	_dirty_collider_panels.clear()
	for pid in panel_ids:
		var idx: int = int(pid)
		if idx >= 0 and idx < _panels.size():
			_rebuild_panel_collider(_panels[idx])


func _rebuild_panel_collider(panel: Dictionary) -> void:
	var body: StaticBody3D = _safe_staticbody(panel.get("body", null))
	if body == null:
		panel["collider_dirty"] = false
		return

	var owners: PackedInt32Array = panel["merged_owner_ids"]
	for oid in owners:
		body.remove_shape_owner(oid)
	owners.clear()

	var alive_count: int = int(panel["alive_count"])
	if alive_count <= 0:
		body.collision_layer = 0
		panel["merged_owner_ids"] = owners
		panel["collider_dirty"] = false
		return

	body.collision_layer = GameConfigScript.LAYER_DESTRUCTIBLE
	var thickness: float = float(panel["thickness"])
	var width: float = float(panel["width"])
	var height: float = float(panel["height"])

	# Fast intact path: 1 single BoxShape3D for any 100%-intact solid panel!
	if alive_count == int(panel["total_count"]) and bool(panel["is_solid_intact"]):
		var bsh := BoxShape3D.new()
		bsh.size = Vector3(width, height, thickness)
		var oid: int = body.create_shape_owner(body)
		body.shape_owner_set_transform(oid, Transform3D(Basis.IDENTITY, Vector3(width * 0.5, height * 0.5, 0.0)))
		body.shape_owner_add_shape(oid, bsh)
		owners.append(oid)
		panel["merged_owner_ids"] = owners
		panel["collider_dirty"] = false
		return

	# General path (openings or damaged craters): Greedy 2D Maximal-Rectangle merging!
	var cell_w: float = float(panel["cell_w"])
	var cell_h: float = float(panel["cell_h"])
	var rects: Array[Rect2i] = _compute_greedy_merged_rects(panel)
	for rect in rects:
		var rw: float = float(rect.size.x) * cell_w
		var rh: float = float(rect.size.y) * cell_h
		var cx: float = (float(rect.position.x) + float(rect.size.x) * 0.5) * cell_w
		var cy: float = (float(rect.position.y) + float(rect.size.y) * 0.5) * cell_h
		var bsh := BoxShape3D.new()
		bsh.size = Vector3(rw, rh, thickness)
		var oid: int = body.create_shape_owner(body)
		body.shape_owner_set_transform(oid, Transform3D(Basis.IDENTITY, Vector3(cx, cy, 0.0)))
		body.shape_owner_add_shape(oid, bsh)
		owners.append(oid)

	panel["merged_owner_ids"] = owners
	panel["collider_dirty"] = false


func _compute_greedy_merged_rects(panel: Dictionary) -> Array[Rect2i]:
	var cols: int = int(panel["cols"])
	var rows: int = int(panel["rows"])
	var grid_to_cell: PackedInt32Array = panel["grid_to_cell"]
	var cell_alive: PackedByteArray = panel["cell_alive"]

	var visited := PackedByteArray()
	visited.resize(cols * rows)
	visited.fill(0)

	var rects: Array[Rect2i] = []
	for r in range(rows):
		var row_off: int = r * cols
		for c in range(cols):
			var idx: int = row_off + c
			if visited[idx] == 1:
				continue
			var cidx: int = grid_to_cell[idx]
			if cidx < 0 or cell_alive[cidx] == 0:
				continue

			# Expand contiguous horizontal run along row r
			var w: int = 1
			while (c + w) < cols:
				var nidx: int = row_off + (c + w)
				if visited[nidx] == 1:
					break
				var ncidx: int = grid_to_cell[nidx]
				if ncidx < 0 or cell_alive[ncidx] == 0:
					break
				w += 1

			# Expand contiguous vertical strip of width w
			var h: int = 1
			while (r + h) < rows:
				var next_off: int = (r + h) * cols
				var can_extend: bool = true
				for cc in range(c, c + w):
					var nidx: int = next_off + cc
					if visited[nidx] == 1:
						can_extend = false
						break
					var ncidx: int = grid_to_cell[nidx]
					if ncidx < 0 or cell_alive[ncidx] == 0:
						can_extend = false
						break
				if not can_extend:
					break
				h += 1

			# Mark merged rectangle cells visited
			for rr in range(r, r + h):
				var ro: int = rr * cols
				for cc in range(c, c + w):
					visited[ro + cc] = 1

			rects.append(Rect2i(c, r, w, h))
	return rects


# ---------------------------------------------------------------------------
# Internal Cell Damage, Structural BFS Collapse & Prop Shatter
# ---------------------------------------------------------------------------
func _resolve_cell_index(panel: Dictionary, hit_pos: Vector3, hit_dir: Vector3 = Vector3.ZERO) -> int:
	# Compute exact (col, row) mathematically in panel-local coordinates from ray hit point
	var probe_pos: Vector3 = hit_pos
	if hit_dir.length_squared() > 0.0001:
		probe_pos = hit_pos + hit_dir.normalized() * 0.015
	var local_hit: Vector3 = (panel["inv_basis"] as Basis) * (probe_pos - (panel["origin"] as Vector3))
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
		var rng := _get_rng()
		var lp: Vector3 = (panel["cell_local_pos"] as Array[Vector3])[cell_idx]
		var jitter_rot := Basis.from_euler(Vector3(
			rng.randf_range(-0.045, 0.045),
			rng.randf_range(-0.045, 0.045),
			rng.randf_range(-0.055, 0.055)
		))
		var jitter_pos := lp + Vector3(rng.randf_range(-0.015, 0.015), rng.randf_range(-0.018, 0.008), rng.randf_range(-0.02, 0.02))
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
	attacker_node: Node3D,
	silent_replay: bool = false
) -> int:
	var cols: int = int(panel["cols"])
	var rows: int = int(panel["rows"])
	var c0: int = (panel["cell_cols"] as PackedInt32Array)[cell_idx]
	var r0: int = (panel["cell_rows"] as PackedInt32Array)[cell_idx]
	var grid_to_cell: PackedInt32Array = panel["grid_to_cell"]
	var cell_alive: PackedByteArray = panel["cell_alive"]
	var count: int = 0
	var rng := _get_rng()
	for dr in range(-1, 2):
		for dc in range(-1, 2):
			if dc == 0 and dr == 0:
				continue
			var nc: int = c0 + dc
			var nr: int = r0 + dr
			if nc >= 0 and nc < cols and nr >= 0 and nr < rows:
				var nidx: int = grid_to_cell[nr * cols + nc]
				if nidx >= 0 and cell_alive[nidx] == 1:
					_destroy_panel_cell(panel, nidx, hit_dir.normalized() * rng.randf_range(2.5, 6.0), attacker_id, attacker_name, attacker_node, (not silent_replay) and (count < 2), 0.75)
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
	chunk_scale: float = 1.0,
	track_wing_support: bool = true
) -> void:
	if bool(panel.get("retired", false)):
		return
	var mm_v: Variant = panel.get("mm", null)
	if not is_instance_valid(mm_v) or not (mm_v is MultiMesh):
		return
	var mm := mm_v as MultiMesh
	var cell_alive: PackedByteArray = panel["cell_alive"]
	if cell_idx < 0 or cell_idx >= cell_alive.size() or cell_alive[cell_idx] == 0:
		return

	cell_alive[cell_idx] = 0
	panel["alive_count"] = maxi(0, int(panel["alive_count"]) - 1)
	_destroyed_block_count += 1

	# Hide MultiMesh instance IN PLACE with zero scale (never corrupt MultiMesh AABB with Y=-500!)
	var hide_lp: Vector3 = (panel["cell_local_pos"] as Array[Vector3])[cell_idx]
	mm.set_instance_transform(cell_idx, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), hide_lp))

	# Schedule debounced greedy 2D merged collider rebuild (at most once per frame per damaged panel!)
	_mark_panel_collider_dirty(panel)

	if spawn_chunk:
		var rng := _get_rng()
		var wpos: Vector3 = (panel["cell_world_pos"] as Array[Vector3])[cell_idx]
		var mat_key: String = panel["material_key"]
		var cw: float = float(panel["cell_w"]) * chunk_scale
		var ch: float = float(panel["cell_h"]) * chunk_scale
		var ct: float = float(panel["thickness"]) * clampf(chunk_scale, 0.72, 1.45)
		var size := Vector3(cw, ch, ct)
		var mass: float = clampf(_get_material_block_mass(mat_key) * chunk_scale * chunk_scale, 5.0, 220.0)
		var ang := Vector3(rng.randf_range(-6.5, 6.5), rng.randf_range(-6.5, 6.5), rng.randf_range(-6.5, 6.5))
		spawn_debris_chunk(wpos, size, mat_key, mass, launch_vel, ang, attacker_id, attacker_name, attacker_node)

	# Track structural column severing & ground-floor wing support loss -> directional building collapse!
	if track_wing_support and not bool(panel["is_glass"]):
		var pid: int = int(panel["id"])
		var cell_wpos: Vector3 = (panel["cell_world_pos"] as Array[Vector3])[cell_idx]
		if bool(panel.get("is_column", false)):
			_check_column_severed(panel, attacker_id, attacker_name, attacker_node)
		elif _panel_to_wing.has(pid):
			var winfo: Dictionary = _panel_to_wing[pid]
			if bool(winfo["is_ground"]):
				_record_wing_support_loss(str(winfo["wing_id"]), 1, attacker_id, attacker_name, attacker_node, cell_wpos)


## Weighted Structural Support BFS: detects unsupported overhanging arches, upper columns, or floor spans!
func _check_panel_structural_support(
	panel: Dictionary,
	epicenter: Vector3,
	attacker_id: String,
	attacker_name: String,
	attacker_node: Node3D,
	silent_replay: bool = false
) -> int:
	var alive_count: int = int(panel["alive_count"])
	if alive_count <= 0:
		_check_attached_props_support(panel, attacker_id, attacker_name, attacker_node, silent_replay)
		return 0
	var is_slab: bool = bool(panel["is_horizontal_slab"])
	var anchored_bottom: bool = bool(panel["anchored_bottom"])
	var anchored_sides: bool = bool(panel["anchored_sides"])
	# Ground-resting plinths/terraces/decks sit on solid earth -> ONLY directly struck tiles break!
	if bool(panel.get("is_ground_supported", false)):
		_check_attached_props_support(panel, attacker_id, attacker_name, attacker_node, silent_replay)
		return 0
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

	# Horizontal floor slabs stay supported everywhere connected to ANY slab edge (only severed floating islands fall!).
	# Tall walls never collapse their intact upper courses from a single bottom brick chip.
	var max_cost: int = 999998 if is_slab else (6 if bool(panel["is_glass"]) else maxi(13, rows + 2))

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
		_check_attached_props_support(panel, attacker_id, attacker_name, attacker_node, silent_replay)
		return 0

	# Late-join silent replay: instantly clear unsupported BFS blocks without staggered queue, debris or SFX!
	if silent_replay:
		for cidx in unsupported:
			_destroy_panel_cell(panel, cidx, Vector3.ZERO, attacker_id, attacker_name, attacker_node, false, 1.0, false)
		_check_attached_props_support(panel, attacker_id, attacker_name, attacker_node, true)
		return unsupported.size()

	var rng := _get_rng()
	var collapse_center: Vector3 = center_acc / float(unsupported.size())
	var stride: int = maxi(1, int(ceil(float(unsupported.size()) / 6.0)))
	var safe_att_id: int = _obj_id(attacker_node)
	for k in range(unsupported.size()):
		var cidx: int = unsupported[k]
		var wpos: Vector3 = cell_wpos_arr[cidx]
		var dist_epicenter: float = wpos.distance_to(epicenter)
		var delay: float = clampf(0.05 + dist_epicenter * 0.035 + rng.randf_range(0.0, 0.08), 0.04, 0.42)
		_pending_collapses.append({
			"panel_id": int(panel["id"]),
			"cell_idx": cidx,
			"delay": delay,
			"spawn_chunk": (k % stride == 0),
			"chunk_scale": 1.15 if stride == 1 else clampf(1.25 + float(stride - 1) * 0.14, 1.3, 1.8),
			"attacker_id": attacker_id,
			"attacker_name": attacker_name,
			"attacker_obj_id": safe_att_id,
		})

	_check_attached_props_support(panel, attacker_id, attacker_name, attacker_node, false)
	var ge := _events()
	if ge != null:
		ge.structural_collapse_triggered.emit(str(panel["building_id"]), unsupported.size(), collapse_center)
		ge.sfx_requested.emit("brick_crumble", collapse_center, 1.5, rng.randf_range(0.82, 0.98))
	return unsupported.size()


func _check_attached_props_support(
	panel: Dictionary,
	attacker_id: String,
	attacker_name: String,
	attacker_node: Node3D,
	silent_replay: bool = false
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
			var body: StaticBody3D = _safe_staticbody(prop.get("body", null))
			var bpos: Vector3 = body.global_position if body != null else (panel["center"] as Vector3)
			_damage_prop(prop, float(prop["hp"]) + 10.0, bpos, Vector3(0.0, -0.4, 0.0), attacker_id, attacker_name, attacker_node, 0 if silent_replay else 1, true, silent_replay)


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
				var mm_v: Variant = panel.get("mm", null)
				if not bool(panel.get("retired", false)) and is_instance_valid(mm_v) and (mm_v is MultiMesh):
					var vel := Vector3(_rng.randf_range(-1.6, 1.6), -1.8, _rng.randf_range(-1.6, 1.6))
					last_att_id = str(item["attacker_id"])
					last_att_name = str(item["attacker_name"])
					last_att_node = _safe_node3d_from_id(int(item.get("attacker_obj_id", 0)))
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
		var tp_panel: Dictionary = _panels[int(pid)]
		if not bool(tp_panel.get("retired", false)):
			_check_attached_props_support(tp_panel, last_att_id, last_att_name, last_att_node)


func _damage_prop(
	prop: Dictionary,
	damage: float,
	hit_pos: Vector3,
	hit_dir: Vector3,
	attacker_id: String,
	attacker_name: String,
	attacker_node: Variant,
	max_chunks: int = 2,
	track_wing_support: bool = true,
	silent_replay: bool = false,
	blast_center: Vector3 = Vector3.INF,
	blast_radius: float = 0.0
) -> Dictionary:
	if not bool(prop["alive"]):
		return {"hit": false, "destroyed": 0}

	prop["hp"] = float(prop["hp"]) - damage
	var surface_tag: String = prop["surface_tag"]
	var building_id: String = prop["building_id"]
	var ge := _events()
	if not silent_replay and ge != null:
		ge.block_damaged.emit(building_id, hit_pos, damage, surface_tag)

	if float(prop["hp"]) <= 0.0:
		prop["alive"] = false
		_destroyed_block_count += 1
		var body: StaticBody3D = _safe_staticbody(prop.get("body", null))
		var visual: Node3D = _safe_node3d(prop.get("visual", null))
		var base_pos: Vector3 = body.global_position if body != null else hit_pos
		var body_iid: int = body.get_instance_id() if body != null else 0
		if body != null:
			body.collision_layer = 0
		if visual != null:
			visual.visible = false
		var prop_mmi_v: Variant = prop.get("mmi", null)
		if is_instance_valid(prop_mmi_v) and prop_mmi_v is MultiMeshInstance3D:
			var prop_mmi := prop_mmi_v as MultiMeshInstance3D
			if prop_mmi.multimesh != null:
				var mm_idx: int = int(prop.get("mm_idx", -1))
				if mm_idx >= 0 and mm_idx < prop_mmi.multimesh.instance_count:
					prop_mmi.multimesh.set_instance_transform(mm_idx, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), base_pos))
		var csize: Vector3 = prop["chunk_size"]
		var total_mass: float = float(prop["mass"])
		var safe_att: Node3D = _safe_node3d(attacker_node)
		var rng := _get_rng()
		if not silent_replay:
			if bool(prop.get("is_launchable", false)) and max_chunks > 0 and visual != null:
				var col_size: Vector3 = prop.get("collider_size", csize) as Vector3
				var center_off: Vector3 = prop.get("local_center_offset", Vector3.ZERO) as Vector3
				var horiz_dir: Vector3 = (base_pos - blast_center) if blast_center != Vector3.INF else hit_dir
				horiz_dir.y = 0.0
				if horiz_dir.length_squared() < 0.001:
					horiz_dir = Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0))
				horiz_dir = horiz_dir.normalized()
				var falloff_l: float = 1.0
				if blast_center != Vector3.INF and blast_radius > 0.1:
					falloff_l = clampf(1.0 - base_pos.distance_to(blast_center) / (blast_radius + 2.4), 0.35, 1.0)
				var mass_scale: float = clampf(38.0 / maxf(total_mass, 14.0), 0.68, 1.32)
				var horiz_spd: float = clampf(rng.randf_range(9.5, 17.5) * falloff_l * mass_scale, 8.8, 21.5)
				var up_spd: float = rng.randf_range(5.2, 9.8) * clampf(falloff_l + 0.2, 0.55, 1.15)
				var launch_vel := horiz_dir * horiz_spd + Vector3(rng.randf_range(-1.2, 1.2), up_spd, rng.randf_range(-1.2, 1.2))
				var spin_axis: Vector3 = Vector3.UP.cross(horiz_dir)
				spin_axis = spin_axis.normalized() if spin_axis.length_squared() > 0.001 else Vector3.RIGHT
				var ang_vel := spin_axis * rng.randf_range(5.5, 10.5) + Vector3(rng.randf_range(-4.5, 4.5), rng.randf_range(-6.5, 6.5), rng.randf_range(-4.5, 4.5))
				_spawn_launchable_prop_body(visual, col_size, center_off, total_mass, launch_vel, ang_vel, attacker_id, attacker_name, safe_att)
				if ge != null:
					ge.impact_vfx_requested.emit(base_pos, Vector3.UP, surface_tag, 1.15)
					ge.blocks_destroyed.emit(building_id, 1, base_pos, surface_tag)
					ge.sfx_requested.emit("brick_crumble", base_pos, 0.5, rng.randf_range(0.88, 1.20))
			else:
				for k in range(maxi(0, max_chunks)):
					var off := Vector3(rng.randf_range(-0.35, 0.35), rng.randf_range(0.1, 0.65), rng.randf_range(-0.35, 0.35))
					var v := (hit_dir.normalized() + Vector3(rng.randf_range(-0.5, 0.5), 0.45, rng.randf_range(-0.5, 0.5))).normalized() * rng.randf_range(4.0, 10.5)
					var ang := Vector3(rng.randf_range(-5.0, 5.0), rng.randf_range(-5.0, 5.0), rng.randf_range(-5.0, 5.0))
					spawn_debris_chunk(base_pos + off, csize * rng.randf_range(0.65, 0.95), str(prop["material_key"]), total_mass * 0.45, v, ang, attacker_id, attacker_name, safe_att)
				if ge != null:
					ge.blocks_destroyed.emit(building_id, 1, base_pos, surface_tag)
					ge.sfx_requested.emit("brick_crumble", base_pos, 0.0, rng.randf_range(0.82, 1.05))
		if track_wing_support and not silent_replay and body_iid > 0 and _prop_to_wing.has(body_iid):
			var pw: Dictionary = _prop_to_wing[body_iid]
			if bool(pw["is_ground"]):
				_record_wing_support_loss(str(pw["wing_id"]), int(pw["weight"]), attacker_id, attacker_name, safe_att, base_pos)
		return {"hit": true, "destroyed": 1, "surface": surface_tag}

	return {"hit": true, "destroyed": 0, "surface": surface_tag}


func _strip_physics_bodies_recursive(node: Node) -> void:
	var children := node.get_children()
	for ch in children:
		if ch is CollisionObject3D:
			node.remove_child(ch)
			ch.free()
		else:
			_strip_physics_bodies_recursive(ch)


func _spawn_launchable_prop_body(
	src_visual: Node3D,
	collider_size: Vector3,
	local_center_offset: Vector3,
	mass: float,
	velocity: Vector3,
	ang_vel: Vector3,
	attacker_id: String,
	attacker_name: String,
	attacker_node: Variant
) -> RigidBody3D:
	if not is_instance_valid(src_visual):
		return null
	while _active_debris.size() >= _max_active_debris:
		_retire_oldest_debris()

	var rng := _get_rng()
	var rb := RigidBody3D.new()
	rb.name = "LaunchedProp_%d" % _next_launch_uid
	_next_launch_uid += 1
	rb.collision_layer = GameConfigScript.LAYER_DEBRIS
	rb.collision_mask = GameConfigScript.LAYER_WORLD | GameConfigScript.LAYER_DESTRUCTIBLE | GameConfigScript.LAYER_DEBRIS | GameConfigScript.LAYER_PLAYER | GameConfigScript.LAYER_BOT
	rb.mass = clampf(mass, 10.0, 260.0)
	rb.gravity_scale = 1.0
	rb.linear_damp = 0.08
	rb.angular_damp = 0.14
	rb.contact_monitor = true
	rb.max_contacts_reported = 4
	rb.can_sleep = true

	var pivot := Node3D.new()
	pivot.name = "VisualPivot"
	var clone: Node = src_visual.duplicate(0)
	if clone is Node3D:
		var clone_n3 := clone as Node3D
		_strip_physics_bodies_recursive(clone_n3)
		clone_n3.visible = true
		clone_n3.position = -local_center_offset
		clone_n3.rotation = Vector3.ZERO
		clone_n3.scale = src_visual.scale
		pivot.add_child(clone_n3)
	elif clone != null:
		clone.free()
	rb.add_child(pivot)

	var cs := CollisionShape3D.new()
	var cbox := BoxShape3D.new()
	cbox.size = Vector3(
		maxf(0.18, collider_size.x * 0.90),
		maxf(0.18, collider_size.y * 0.90),
		maxf(0.18, collider_size.z * 0.90)
	)
	cs.shape = cbox
	rb.add_child(cs)

	var src_basis: Basis = src_visual.global_basis.orthonormalized()
	var spawn_pos: Vector3 = src_visual.global_position + src_basis * local_center_offset + Vector3(0.0, 0.08, 0.0)
	_debris_root.add_child(rb)
	rb.global_transform = Transform3D(src_basis, spawn_pos)
	rb.linear_velocity = velocity
	rb.angular_velocity = ang_vel

	var entry: Dictionary = {
		"body": rb,
		"mesh_node": pivot,
		"base_scale": Vector3.ONE,
		"age": 0.0,
		"lifetime": DEBRIS_LIFETIME + rng.randf_range(-0.5, 2.0),
		"settle_time": 0.0,
		"settled": false,
		"can_damage": true,
		"ground_hits": 0,
		"hit_victims": {},
		"spawn_y": spawn_pos.y,
		"mass": rb.mass,
		"prev_velocity": velocity,
		"attacker_id": attacker_id,
		"attacker_name": attacker_name,
		"attacker_obj_id": _obj_id(attacker_node),
		"body_entered_cb": null,
	}
	var cb := _on_debris_body_entered.bind(entry)
	entry["body_entered_cb"] = cb
	_active_debris.append(entry)
	_frame_debris_spawned += 1
	rb.body_entered.connect(cb)
	return rb


func _spawn_batched_proxy_body(
	grp: Dictionary,
	world_pos: Vector3,
	yaw: float,
	velocity: Vector3,
	ang_vel: Vector3,
	attacker_id: String,
	attacker_name: String,
	attacker_node: Variant
) -> RigidBody3D:
	while _active_debris.size() >= _max_active_debris:
		_retire_oldest_debris()

	var rng := _get_rng()
	var rb := RigidBody3D.new()
	rb.name = "LaunchedMicroProp_%s_%d" % [str(grp["group_id"]), _next_launch_uid]
	_next_launch_uid += 1
	rb.collision_layer = GameConfigScript.LAYER_DEBRIS
	rb.collision_mask = GameConfigScript.LAYER_WORLD | GameConfigScript.LAYER_DESTRUCTIBLE | GameConfigScript.LAYER_DEBRIS | GameConfigScript.LAYER_PLAYER | GameConfigScript.LAYER_BOT
	rb.mass = clampf(float(grp["mass"]), 8.0, 180.0)
	rb.gravity_scale = 1.0
	rb.linear_damp = 0.08
	rb.angular_damp = 0.14
	rb.contact_monitor = true
	rb.max_contacts_reported = 4
	rb.can_sleep = true

	var pivot := Node3D.new()
	pivot.name = "ProxyPivot"
	for part_v in (grp["proxy_parts"] as Array):
		if not (part_v is Dictionary):
			continue
		var pd: Dictionary = part_v as Dictionary
		var pmi := MeshInstance3D.new()
		pmi.mesh = pd.get("mesh", null) as Mesh
		pmi.material_override = pd.get("material", null) as Material
		pmi.position = pd.get("local_pos", Vector3.ZERO) as Vector3
		pmi.rotation = pd.get("local_rot", Vector3.ZERO) as Vector3
		pmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		pivot.add_child(pmi)
	rb.add_child(pivot)

	var col_sz: Vector3 = grp["collider_size"] as Vector3
	var cs := CollisionShape3D.new()
	var cbox := BoxShape3D.new()
	cbox.size = col_sz * 0.90
	cs.shape = cbox
	rb.add_child(cs)

	var spawn_pos: Vector3 = world_pos + Vector3(0.0, 0.10, 0.0)
	_debris_root.add_child(rb)
	rb.global_transform = Transform3D(Basis(Vector3.UP, yaw), spawn_pos)
	rb.linear_velocity = velocity
	rb.angular_velocity = ang_vel

	var entry: Dictionary = {
		"body": rb,
		"mesh_node": pivot,
		"base_scale": Vector3.ONE,
		"age": 0.0,
		"lifetime": DEBRIS_LIFETIME + rng.randf_range(-0.5, 1.8),
		"settle_time": 0.0,
		"settled": false,
		"can_damage": true,
		"ground_hits": 0,
		"hit_victims": {},
		"spawn_y": spawn_pos.y,
		"mass": rb.mass,
		"prev_velocity": velocity,
		"attacker_id": attacker_id,
		"attacker_name": attacker_name,
		"attacker_obj_id": _obj_id(attacker_node),
		"body_entered_cb": null,
	}
	var cb := _on_debris_body_entered.bind(entry)
	entry["body_entered_cb"] = cb
	_active_debris.append(entry)
	_frame_debris_spawned += 1
	rb.body_entered.connect(cb)
	return rb


# ---------------------------------------------------------------------------
# Tier 2 — Heavy Jolt RigidBody3D Debris Chunks with Deferred Kinetic Crush Damage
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
	attacker_node: Variant = null
) -> RigidBody3D:
	# Enforce aggressive hard cap (48 High / 32 Perf) by retiring oldest settled debris first
	while _active_debris.size() >= _max_active_debris:
		_retire_oldest_debris()

	var rng := _get_rng()
	var variant: int = rng.randi_range(0, _chunk_meshes.size() - 1)
	var rb := RigidBody3D.new()
	rb.name = "DebrisChunk"
	rb.collision_layer = GameConfigScript.LAYER_DEBRIS
	rb.collision_mask = GameConfigScript.LAYER_WORLD | GameConfigScript.LAYER_DESTRUCTIBLE | GameConfigScript.LAYER_DEBRIS | GameConfigScript.LAYER_PLAYER | GameConfigScript.LAYER_BOT
	rb.mass = clampf(mass, 4.0, 650.0)
	rb.gravity_scale = 1.0
	rb.linear_damp = 0.10
	rb.angular_damp = 0.18
	rb.contact_monitor = true
	rb.max_contacts_reported = 4
	rb.can_sleep = true

	var scale_vec := Vector3(
		clampf(size.x, 0.18, 2.25),
		clampf(size.y, 0.16, 1.55),
		clampf(size.z, 0.14, 1.95)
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
	rb.rotation = Vector3(rng.randf_range(0.0, TAU), rng.randf_range(0.0, TAU), rng.randf_range(0.0, TAU))
	rb.linear_velocity = velocity
	rb.angular_velocity = ang_vel

	var is_small_brick: bool = (rb.mass < 80.0 and maxf(scale_vec.x, maxf(scale_vec.y, scale_vec.z)) <= 1.05)
	var chunk_life: float = (SMALL_DEBRIS_LIFETIME + rng.randf_range(-0.35, 0.55)) if is_small_brick else (DEBRIS_LIFETIME + rng.randf_range(-0.6, 1.0))
	var entry: Dictionary = {
		"body": rb,
		"mesh_node": mi,
		"base_scale": scale_vec,
		"age": 0.0,
		"lifetime": chunk_life,
		"is_small": is_small_brick,
		"settle_time": 0.0,
		"settled": false,
		"can_damage": true,
		"ground_hits": 0,
		"hit_victims": {},
		"spawn_y": world_pos.y,
		"mass": rb.mass,
		"prev_velocity": velocity,
		"attacker_id": attacker_id,
		"attacker_name": attacker_name,
		"attacker_obj_id": _obj_id(attacker_node),
		"body_entered_cb": null,
	}
	var cb := _on_debris_body_entered.bind(entry)
	entry["body_entered_cb"] = cb
	_active_debris.append(entry)
	_frame_debris_spawned += 1

	rb.body_entered.connect(cb)
	return rb


func _on_debris_body_entered(other: Variant, entry: Dictionary) -> void:
	# NEVER mutate physics state, add/free nodes, or call take_damage synchronously inside Jolt contact flush!
	# Always use Variant + is_instance_valid() BEFORE any class check (Release-template Object::is_class safety!).
	if bool(entry.get("settled", false)):
		return
	if not is_instance_valid(other):
		return
	var rb: RigidBody3D = _safe_rigidbody(entry.get("body", null))
	if rb == null:
		return

	# Resolve combatant victim FIRST (head hitboxes are StaticBody3D with bot_owner meta!)
	var victim: Node3D = _resolve_crush_victim(other)
	if victim == null:
		# Track ground/world impacts -> permanently disarm immediately upon hitting destructible_ground,
		# or after 2 static structural bounces!
		if other is Node and (other as Node).has_meta("destructible_ground"):
			entry["ground_hits"] = maxi(2, int(entry.get("ground_hits", 0)) + 1)
			entry["can_damage"] = false
		elif other is StaticBody3D:
			var gh: int = int(entry.get("ground_hits", 0)) + 1
			entry["ground_hits"] = gh
			if gh >= 2:
				entry["can_damage"] = false
		return

	if not bool(entry.get("can_damage", false)):
		return

	var mass: float = float(entry["mass"])
	if mass < CRUSH_MIN_MASS:
		return

	# Strict velocity-only kinetic check: ONLY the debris chunk's OWN velocity counts (NEVER victim walk/run speed!)
	var cur_vel: Vector3 = rb.linear_velocity
	var prev_vel: Vector3 = entry.get("prev_velocity", cur_vel)
	var age: float = float(entry.get("age", 0.0))
	var min_vy: float = minf(cur_vel.y, prev_vel.y)
	if age > CRUSH_ACTIVE_WINDOW_SEC and min_vy > CRUSH_FALL_SPEED_Y:
		entry["can_damage"] = false
		return

	var debris_own_speed: float = maxf(cur_vel.length(), prev_vel.length())
	if debris_own_speed < CRUSH_MIN_OWN_SPEED:
		return

	# Require directional velocity pointing TOWARD the victim (walking into a resting or perpendicular chunk = 0 HP!)
	var to_vec: Vector3 = (victim.global_position + Vector3(0.0, 0.9, 0.0)) - rb.global_position
	if to_vec.length_squared() < 0.0001:
		return
	var to_victim: Vector3 = to_vec.normalized()
	var impact_speed: float = maxf(cur_vel.dot(to_victim), prev_vel.dot(to_victim))
	if impact_speed < CRUSH_MIN_IMPACT_SPEED:
		return

	# Max 1 hit per chunk per victim + brief per-victim crush cooldown
	var vid: int = victim.get_instance_id()
	var hit_victims: Dictionary = entry.get("hit_victims", {})
	if hit_victims.has(vid):
		return
	var now: float = Time.get_ticks_msec() * 0.001
	if _victim_crush_times.has(vid) and (now - float(_victim_crush_times[vid])) < CRUSH_COOLDOWN_SEC:
		return
	hit_victims[vid] = true
	_victim_crush_times[vid] = now

	var dmg: float = clampf(mass * impact_speed * 0.11, CRUSH_MIN_DAMAGE, CRUSH_MAX_DAMAGE)
	var contact_pos: Vector3 = (rb.global_position + victim.global_position) * 0.5
	var best_vel: Vector3 = prev_vel if prev_vel.length_squared() >= cur_vel.length_squared() else cur_vel
	var impulse: Vector3 = (best_vel.normalized() if best_vel.length_squared() > 0.001 else to_victim) * clampf(mass * impact_speed * 0.045, 3.0, 12.0)
	var att_id: String = str(entry["attacker_id"])
	var att_name: String = str(entry["attacker_name"])
	var att_obj_id: int = int(entry.get("attacker_obj_id", 0))

	# Pass plain int ObjectIDs so deferred dispatch can NEVER dereference a freed Object* in Release builds!
	call_deferred("_apply_deferred_debris_crush", vid, rb.get_instance_id(), dmg, contact_pos, impulse, att_id, att_name, att_obj_id)


func _apply_deferred_debris_crush(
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

	# In multiplayer, only local victim (or Host for AI bots) reports debris crush to Host for authoritative HP/kill credit!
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
				ge_mp.sfx_requested.emit("debris_crush", contact_pos, 1.0, _rng.randf_range(0.84, 1.08))
		return

	if victim.has_method("take_damage"):
		victim.call("take_damage", dmg, "debris", att_id, att_name, contact_pos, impulse, false)

	var ge := _events()
	if ge != null:
		ge.debris_crush_impact.emit(victim, safe_rb, dmg, contact_pos, safe_att)
		ge.sfx_requested.emit("debris_crush", contact_pos, 1.0, _rng.randf_range(0.84, 1.08))


func _resolve_crush_victim(raw_node: Variant) -> Node3D:
	if not is_instance_valid(raw_node) or not (raw_node is Node):
		return null
	var node := raw_node as Node
	if node.has_meta("bot_owner"):
		var owner_node: Variant = node.get_meta("bot_owner")
		if is_instance_valid(owner_node) and owner_node is Node3D:
			return owner_node as Node3D
	if node is Node3D and (node.is_in_group("combatants") or node.is_in_group("player") or node.is_in_group("bots") or node.has_method("take_damage")):
		return node as Node3D
	return null


func _process_active_debris(delta: float) -> void:
	var retired_this_frame: int = 0
	var i: int = _active_debris.size() - 1
	while i >= 0:
		var entry: Dictionary = _active_debris[i]
		var rb: RigidBody3D = _safe_rigidbody(entry.get("body", null))
		if rb == null:
			_active_debris.remove_at(i)
			i -= 1
			continue

		var age: float = float(entry["age"]) + delta
		entry["age"] = age
		var life: float = float(entry["lifetime"])

		# Auto-sleep & freeze settled rubble chunks (speed < 0.25 m/s for 1.5s) to zero out Jolt solver cost!
		# Permanently disarm landed/settled rubble (never falsely disarming slow-tipping upper-story slabs in freefall!).
		if not bool(entry["settled"]):
			var lv: Vector3 = rb.linear_velocity
			entry["prev_velocity"] = lv
			var spd: float = lv.length()
			if bool(entry.get("can_damage", false)):
				if int(entry.get("ground_hits", 0)) >= 1 and spd < CRUSH_MIN_OWN_SPEED:
					entry["can_damage"] = false
				elif age >= 0.35 and spd < 2.4 and absf(lv.y) < 1.2:
					entry["can_damage"] = false
			if lv.length_squared() < DEBRIS_SETTLE_SPEED_SQ and rb.angular_velocity.length_squared() < 0.25:
				var st: float = float(entry["settle_time"]) + delta
				entry["settle_time"] = st
				if st >= 0.25:
					entry["can_damage"] = false
				if st >= DEBRIS_SETTLE_TIME:
					entry["settled"] = true
					entry["can_damage"] = false
					rb.contact_monitor = false
					rb.max_contacts_reported = 0
					rb.linear_velocity = Vector3.ZERO
					rb.angular_velocity = Vector3.ZERO
					rb.sleeping = true
					rb.freeze = true
					if bool(entry.get("is_small", false)):
						life = minf(life, age + SMALL_DEBRIS_SETTLED_GRACE)
						entry["lifetime"] = life
			else:
				entry["settle_time"] = 0.0

		# Cleanly shrink & fade out during final DEBRIS_FADE_DURATION (works for both MeshInstance3D chunks and Node3D launched props!)
		if age >= life - DEBRIS_FADE_DURATION:
			var t: float = clampf((life - age) / DEBRIS_FADE_DURATION, 0.01, 1.0)
			var vis_node: Node3D = _safe_node3d(entry.get("mesh_node", null))
			if vis_node != null:
				vis_node.scale = (entry["base_scale"] as Vector3) * t

		if rb.global_position.y < -25.0 or (age >= life and retired_this_frame < MAX_DEBRIS_RETIRE_PER_FRAME):
			_dispose_debris_entry(entry)
			_active_debris.remove_at(i)
			retired_this_frame += 1
		i -= 1


func _retire_oldest_debris() -> void:
	if _active_debris.is_empty():
		return
	# Prefer retiring an older settled/frozen chunk first so live falling crush chunks stay active
	var best_idx: int = 0
	var found_settled: bool = false
	for i in range(mini(20, _active_debris.size())):
		if bool(_active_debris[i].get("settled", false)):
			best_idx = i
			found_settled = true
			break
	if not found_settled:
		for i in range(mini(16, _active_debris.size())):
			var rb: RigidBody3D = _safe_rigidbody(_active_debris[i].get("body", null))
			if rb != null and rb.linear_velocity.length_squared() < 1.2:
				best_idx = i
				break
	var victim_entry: Dictionary = _active_debris[best_idx]
	_dispose_debris_entry(victim_entry)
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


func get_static_shape_count() -> int:
	var count: int = 0
	for panel in _panels:
		count += (panel["merged_owner_ids"] as PackedInt32Array).size()
	return count


func reset_all() -> void:
	reset()


func reset() -> void:
	_pending_wing_cascades.clear()
	_pending_collapses.clear()
	_dirty_collider_panels.clear()
	_collider_flush_queued = false
	_victim_crush_times.clear()

	# Restore all collapsed structural wings, columns, static slabs/pilasters, and hide rubble mounds
	_defer_wing_stress_checks = false
	_deferred_stress_wings.clear()
	for wid in _wings.keys():
		var wing: Dictionary = _wings[wid]
		wing["collapsed"] = false
		wing["stress_warned"] = false
		wing["collapse_dir"] = Vector3.ZERO
		wing["destroyed_support"] = 0
		wing["destroyed_support_pos_sum"] = Vector3.ZERO
		wing["destroyed_support_pos_cnt"] = 0
		wing["last_hit_pos"] = wing["center"]
		wing["ground_columns_severed"] = 0
		for col_info in (wing["columns"] as Array):
			col_info["severed"] = false
		for sinfo in (wing["static_nodes"] as Array):
			var vis := _safe_node3d(sinfo.get("visual", null))
			if vis != null:
				vis.visible = true
			var col := _safe_staticbody(sinfo.get("collider", null))
			if col != null:
				col.collision_layer = int(sinfo.get("orig_layer", GameConfigScript.LAYER_WORLD))
		var mound := _safe_node3d(wing.get("rubble_mound", null))
		if mound != null:
			mound.visible = false
			var sb := _safe_staticbody(mound.get_meta("rubble_collider", null))
			if sb != null:
				sb.collision_layer = 0
	_collapsed_wing_count = 0

	# Clear all active dynamic debris safely (disconnecting signals before queue_free!)
	for entry in _active_debris:
		_dispose_debris_entry(entry)
	_active_debris.clear()

	# Retire all deployed player barrier walls in-place as tombstones and clear alias table
	while not _deployed_walls.is_empty():
		_retire_deployed_wall_at(_deployed_walls.size() - 1)
	_deployed_walls.clear()
	_panel_net_alias.clear()

	# Restore every damaged fine-grained panel block & rebuild its intact merged Jolt collider
	for panel in _panels:
		if bool(panel.get("retired", false)):
			continue
		var mm: MultiMesh = panel["mm"]
		var cell_alive: PackedByteArray = panel["cell_alive"]
		var cell_hp: PackedFloat32Array = panel["cell_hp"]
		var cell_local_pos: Array[Vector3] = panel["cell_local_pos"]
		var cell_base_colors: Array[Color] = panel["cell_base_colors"]
		var max_hp: float = float(panel["max_hp"])

		for i in range(cell_alive.size()):
			cell_alive[i] = 1
			cell_hp[i] = max_hp
			mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, cell_local_pos[i]))
			mm.set_instance_color(i, cell_base_colors[i])

		var needs_rebuild: bool = bool(panel.get("was_damaged", false)) or (int(panel["alive_count"]) != int(panel["total_count"]))
		panel["alive_count"] = int(panel["total_count"])
		panel["was_damaged"] = false
		if needs_rebuild:
			_rebuild_panel_collider(panel)

	# Restore all destructible & launchable props
	for pid_key in _props.keys():
		var prop: Dictionary = _props[pid_key]
		prop["alive"] = true
		prop["hp"] = float(prop["max_hp"])
		var body: StaticBody3D = _safe_staticbody(prop.get("body", null))
		var visual: Node3D = _safe_node3d(prop.get("visual", null))
		if body != null:
			body.collision_layer = GameConfigScript.LAYER_DESTRUCTIBLE
		if visual != null:
			visual.visible = true
		var prop_mmi_v: Variant = prop.get("mmi", null)
		if is_instance_valid(prop_mmi_v) and prop_mmi_v is MultiMeshInstance3D:
			var prop_mmi := prop_mmi_v as MultiMeshInstance3D
			if prop_mmi.multimesh != null:
				var mm_idx: int = int(prop.get("mm_idx", -1))
				if mm_idx >= 0 and mm_idx < prop_mmi.multimesh.instance_count:
					prop_mmi.multimesh.set_instance_transform(mm_idx, prop.get("orig_xform", Transform3D.IDENTITY) as Transform3D)

	# Restore all collapsible campus landmark buildings
	for rb_info in _reactive_buildings:
		rb_info["alive"] = true
		rb_info["hp"] = float(rb_info.get("max_hp", 200.0))
		var r_body: StaticBody3D = _safe_staticbody(rb_info.get("body", null))
		var r_vis: Node3D = _safe_node3d(rb_info.get("visual", null))
		if r_body != null:
			r_body.collision_layer = int(rb_info.get("orig_layer", GameConfigScript.LAYER_DESTRUCTIBLE))
		if r_vis != null:
			r_vis.visible = true

	# Restore all GPU-instanced batched launchable micro-props (bollards, waste bins, campus bicycles!)
	for grp in _batched_groups:
		var alive_arr: PackedByteArray = grp["item_alive"]
		alive_arr.fill(1)
		var hp_arr: PackedFloat32Array = grp.get("item_hp", PackedFloat32Array())
		var max_hp_b: float = float(grp.get("max_hp", 18.0))
		if hp_arr.size() == alive_arr.size():
			hp_arr.fill(max_hp_b)
		var b_body := _safe_staticbody(grp.get("body", null))
		var idx_to_owner: PackedInt32Array = grp.get("idx_to_owner", PackedInt32Array())
		if b_body != null:
			for oid in idx_to_owner:
				b_body.shape_owner_set_disabled(oid, false)
		var mms: Array = grp["multimeshes"]
		var orig_per_mm: Array = grp["orig_xforms_per_mm"]
		for m_i in range(mms.size()):
			var raw_m: Variant = mms[m_i]
			var mm: MultiMesh = null
			if is_instance_valid(raw_m) and raw_m is MultiMeshInstance3D:
				mm = (raw_m as MultiMeshInstance3D).multimesh
			elif is_instance_valid(raw_m) and raw_m is MultiMesh:
				mm = raw_m as MultiMesh
			if mm == null:
				continue
			var xfs: Array = orig_per_mm[m_i]
			var cnt: int = mini(mm.instance_count, xfs.size())
			for idx in range(cnt):
				mm.set_instance_transform(idx, xfs[idx] as Transform3D)

	# Restore all GPU-instanced batched shrubs & hedges
	for fgrp in _batched_foliage_groups:
		var alive_f: PackedByteArray = fgrp["item_alive"]
		alive_f.fill(1)
		var hp_f: PackedFloat32Array = fgrp["item_hp"]
		hp_f.fill(float(fgrp.get("max_hp", 25.0)))
		var f_body := _safe_staticbody(fgrp.get("body", null))
		var f_owners: PackedInt32Array = fgrp["idx_to_owner"]
		if f_body != null:
			for oid in f_owners:
				f_body.shape_owner_set_disabled(oid, false)
		var mmi_f: Variant = fgrp.get("mmi", null)
		if is_instance_valid(mmi_f) and mmi_f is MultiMeshInstance3D and (mmi_f as MultiMeshInstance3D).multimesh != null:
			var mm_f: MultiMesh = (mmi_f as MultiMeshInstance3D).multimesh
			var orig_f: Array = fgrp["orig_xforms"]
			var cnt_f: int = mini(mm_f.instance_count, orig_f.size())
			for idx in range(cnt_f):
				mm_f.set_instance_transform(idx, orig_f[idx] as Transform3D)

	_destroyed_block_count = 0

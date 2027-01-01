class_name USTCFirstTeaching
extends Node3D
## Hero #1: USTC First Teaching Building (第一教学楼 201#) — Exact 1:1 Metric Architecture
## Footprint: X[-61.4..+62.4], Z[-77.8..-22.4] (123.8m x 55.4m), 4F, FLAT concrete roof H=17.7m + central attic +1.4m.
## Authentic 1958 Soviet-style symmetrical 凹 (U-shaped) building opening SOUTH toward Guo Moruo Plaza:
##   - USTC terracotta red brick (Bricks059) fine-grained 0.55m x 0.45m destructible wall bays!
##   - Cool light-grey concrete plinth & horizontal belt bands, crisp off-white window mullions & shatterable glass.
##   - South central portico with 4 stout pale stone columns, 5 granite steps, plaque "第一教学楼 201#".
##   - Fully enterable 1F-4F + Flat Roof with double-return terrazzo staircases, classrooms (Poly Haven desks/chairs/chalkboards),
##     fine-grained destructible interior partitions & wing floor spans!

const BUILDING_ID: String = "first_teaching"
const BASE_Y: float = 0.45
const FLOOR_H: float = 4.0
const NUM_FLOORS: int = 4
const ROOF_Y: float = BASE_Y + FLOOR_H * NUM_FLOORS # 16.45m
const PARAPET_TOP_Y: float = 17.70                  # Exact 17.7m total roof parapet height!

const GameConfigScript = preload("res://scripts/core/game_config.gd")
const DestructionSystemScript = preload("res://scripts/world/destruction_system.gd")

var _destruction: DestructionSystemScript
var _static_root: Node3D
var _decor_root: Node3D
var _al: Node = null
var _rich_lawn_mat: Material = null
var _destructible_ground: Node = null
var _raised_lawn_seq: int = 0
var _queued_mullion_batches: Dictionary = {} # key -> {w, h, d, items: [{body, xform}]}
var _queued_ac_batch: Array[Dictionary] = [] # [{body, xform}]
var _shared_light_strip_mat: StandardMaterial3D = null


func set_rich_lawn_material(mat: Material) -> void:
	_rich_lawn_mat = mat


func set_destructible_ground(dg: Node) -> void:
	_destructible_ground = dg


func build(destruction: DestructionSystemScript) -> void:
	name = "USTCFirstTeaching"
	_destruction = destruction
	_al = get_node_or_null("/root/AssetLibrary")

	_static_root = Node3D.new()
	_static_root.name = "StaticStructure"
	add_child(_static_root)

	_decor_root = Node3D.new()
	_decor_root.name = "InteriorsAndDetails"
	add_child(_decor_root)

	# Register 5 multi-story collapsible structural wings/bays (with outward facing normal for symmetric topple fallback!)
	_destruction.register_structural_wing("yj_west_pavilion", BUILDING_ID, Vector3(-51.1, 8.5, -29.8), Vector3(20.6, 17.7, 12.4), 0.52, Vector3(-0.25, 0.0, 1.0))
	_destruction.register_structural_wing("yj_east_pavilion", BUILDING_ID, Vector3(52.25, 8.5, -28.65), Vector3(19.9, 17.7, 12.3), 0.52, Vector3(0.25, 0.0, 1.0))
	_destruction.register_structural_wing("yj_west_wing", BUILDING_ID, Vector3(-54.55, 8.5, -47.5), Vector3(13.7, 17.7, 23.0), 0.52, Vector3(1.0, 0.0, 0.15))
	_destruction.register_structural_wing("yj_east_wing", BUILDING_ID, Vector3(55.65, 8.5, -46.9), Vector3(13.3, 17.7, 24.2), 0.52, Vector3(-1.0, 0.0, 0.15))
	_destruction.register_structural_wing("yj_center_portico", BUILDING_ID, Vector3(0.3, 8.5, -56.7), Vector3(32.6, 17.7, 4.6), 0.52, Vector3(0.0, 0.0, 1.0))

	_build_forecourt()
	_build_foundation_plinth()
	_build_floor_and_roof_slabs()
	_build_structural_frame_and_facades()
	_build_south_portico_and_north_entrance()
	_build_staircases()
	_build_interiors_and_classrooms()
	_build_architectural_micro_details()
	_flush_batched_building_props()


# ---------------------------------------------------------------------------
# Forecourt (96.7m x 35m) — DestructibleGround owns the granite surface & carves real craters!
# Keep raised lawn beds & subtle drive curbs!
# ---------------------------------------------------------------------------
func _build_forecourt() -> void:
	# Raised rectangular green lawn beds flanking central drive in forecourt
	_add_raised_lawn_bed(Vector3(-19.0, 0.0, -32.0), Vector3(26.0, 0.38, 17.5))
	_add_raised_lawn_bed(Vector3(19.5, 0.0, -32.0), Vector3(27.0, 0.38, 17.5))
	_build_forecourt_summer_gardens()


func _build_forecourt_summer_gardens() -> void:
	if _al == null or not _al.has_method("get_summer_shrub_mesh"):
		return
	var sphere_mesh: Mesh = _al.call("get_summer_shrub_mesh", "boxwood_sphere") as Mesh
	var loro_mesh: Mesh = _al.call("get_summer_shrub_mesh", "loropetalum_hedge") as Mesh
	if sphere_mesh != null:
		# Sculpted boxwood globes framing the South central portico steps & forecourt lawn corners!
		var s_pts: Array[Vector3] = [
			Vector3(-9.2, 0.0, -49.6), Vector3(9.8, 0.0, -49.6),
			Vector3(-7.0, 0.40, -24.2), Vector3(-7.0, 0.40, -39.8),
			Vector3(7.0, 0.40, -24.2), Vector3(7.0, 0.40, -39.8),
			Vector3(-31.0, 0.40, -24.2), Vector3(-31.0, 0.40, -39.8),
			Vector3(32.0, 0.40, -24.2), Vector3(32.0, 0.40, -39.8),
		]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = sphere_mesh
		mm.instance_count = s_pts.size()
		var s_radii := PackedFloat32Array()
		var s_heights := PackedFloat32Array()
		for i in range(s_pts.size()):
			var sc: float = 0.94 if i < 2 else 0.84
			mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3(sc, sc * 0.92, sc)), s_pts[i]))
			s_radii.append(0.56 * sc)
			s_heights.append(0.95 * sc)
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "FirstTeachingForecourtBoxwood"
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mmi.visibility_range_end = 0.0
		mmi.ignore_occlusion_culling = true
		_decor_root.add_child(mmi)
		_destruction.register_batched_foliage_group("FirstTeachingForecourtBoxwood", mmi, s_pts, s_radii, s_heights, "")

	if loro_mesh != null:
		# Low manicured burgundy 红花继木 accent hedges lining the central approach edges of both forecourt lawns!
		var l_xforms: Array[Transform3D] = []
		var l_origins: Array[Vector3] = []
		var l_radii := PackedFloat32Array()
		var l_heights := PackedFloat32Array()
		for tz in [-27.6, -32.0, -36.4]:
			l_xforms.append(Transform3D(Basis(Vector3.UP, PI * 0.5).scaled(Vector3(1.15, 0.78, 0.85)), Vector3(-6.8, 0.40, tz)))
			l_origins.append(Vector3(-6.8, 0.40, tz))
			l_radii.append(0.75)
			l_heights.append(0.74)
			l_xforms.append(Transform3D(Basis(Vector3.UP, PI * 0.5).scaled(Vector3(1.15, 0.78, 0.85)), Vector3(6.8, 0.40, tz)))
			l_origins.append(Vector3(6.8, 0.40, tz))
			l_radii.append(0.75)
			l_heights.append(0.74)
		var mm2 := MultiMesh.new()
		mm2.transform_format = MultiMesh.TRANSFORM_3D
		mm2.mesh = loro_mesh
		mm2.instance_count = l_xforms.size()
		for i in range(l_xforms.size()):
			mm2.set_instance_transform(i, l_xforms[i])
		var mmi2 := MultiMeshInstance3D.new()
		mmi2.name = "FirstTeachingForecourtLoropetalum"
		mmi2.multimesh = mm2
		mmi2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mmi2.visibility_range_end = 0.0
		mmi2.ignore_occlusion_culling = true
		_decor_root.add_child(mmi2)
		_destruction.register_batched_foliage_group("FirstTeachingForecourtLoropetalum", mmi2, l_origins, l_radii, l_heights, "")


func _add_raised_lawn_bed(pos: Vector3, size: Vector3) -> void:
	_raised_lawn_seq += 1
	var rect := Rect2(pos.x - size.x * 0.5, pos.z - size.z * 0.5, size.x, size.z)
	var top_y: float = size.y + 0.02
	# Perimeter granite retaining curbs + physically 3D deformable forecourt green lawn!
	if is_instance_valid(_destructible_ground) and _destructible_ground.has_method("register_raised_deformable_lawn"):
		var curb_w: float = 0.26
		var cy: float = top_y * 0.5
		var inner_z: float = maxf(0.1, rect.size.y - curb_w * 2.0)
		_add_static_box(Vector3(pos.x, cy, rect.position.y + curb_w * 0.5), Vector3(rect.size.x, top_y, curb_w), "concrete_dark", true, true)
		_add_static_box(Vector3(pos.x, cy, rect.position.y + rect.size.y - curb_w * 0.5), Vector3(rect.size.x, top_y, curb_w), "concrete_dark", true, true)
		_add_static_box(Vector3(rect.position.x + curb_w * 0.5, cy, pos.z), Vector3(curb_w, top_y, inner_z), "concrete_dark", true, true)
		_add_static_box(Vector3(rect.position.x + rect.size.x - curb_w * 0.5, cy, pos.z), Vector3(curb_w, top_y, inner_z), "concrete_dark", true, true)
		_destructible_ground.call("register_raised_deformable_lawn", "yj_lawn_%d" % _raised_lawn_seq, rect.grow(-0.24), top_y, 0.34)
	else:
		var curb := _add_static_box(Vector3(pos.x, size.y * 0.5, pos.z), size, "concrete_dark", true, true)
		var top_mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(size.x - 0.5, 0.06, size.z - 0.5)
		top_mi.mesh = bm
		top_mi.material_override = _rich_lawn_mat if _rich_lawn_mat != null else _al.call("get_material", "grass")
		top_mi.position = Vector3(0.0, size.y * 0.5 + 0.02, 0.0)
		curb.add_child(top_mi)


# ---------------------------------------------------------------------------
# Foundation Plinth (0..0.45m Fine-Subdivided Ground-Supported Terrazzo Tiles — Local Destruction!)
# ---------------------------------------------------------------------------
func _build_foundation_plinth() -> void:
	var plinths: Array[Array] = [
		[Vector3(0.5, BASE_Y * 0.5, -68.4), Vector3(123.8, BASE_Y, 18.8)],
		[Vector3(0.3, BASE_Y * 0.5, -56.7), Vector3(32.6, BASE_Y, 4.6)],
		[Vector3(-54.55, BASE_Y * 0.5, -47.5), Vector3(13.7, BASE_Y, 23.0)],
		[Vector3(-51.1, BASE_Y * 0.5, -29.8), Vector3(20.6, BASE_Y, 12.4)],
		[Vector3(55.65, BASE_Y * 0.5, -46.9), Vector3(13.3, BASE_Y, 24.2)],
		[Vector3(52.25, BASE_Y * 0.5, -28.65), Vector3(19.9, BASE_Y, 12.3)],
	]
	for pl in plinths:
		var c: Vector3 = pl[0] as Vector3
		var sz: Vector3 = pl[1] as Vector3
		_destruction.register_floor_slab(BUILDING_ID, c, sz.x, sz.z, sz.y, "terrazzo", 0.92, true)


# ---------------------------------------------------------------------------
# Multi-Story Floor Slabs (2F, 3F, 4F) & Flat Roof Slab + Raised Central Attic
# Leaves crisp stairwell openings at West (-25.5, -73.7) & East (+25.5, -73.7) + Wing Stairs!
# Includes fine-grained destructible floor slab spans in key classrooms!
# ---------------------------------------------------------------------------
func _build_floor_and_roof_slabs() -> void:
	for f in range(1, NUM_FLOORS + 1):
		var fy: float = BASE_Y + float(f) * FLOOR_H
		var is_roof: bool = (f == NUM_FLOORS)
		var slab_mat: String = "concrete" if is_roof else "terrazzo"
		var slab_t: float = 0.28

		# PERIMETER-ONLY DESTRUCTIBLE horizontal concrete trim belts at every floor!
		# Zero solid full-footprint slabs cutting across stairwells AND zero floating indestructible stripes across blast holes!
		_add_destructible_trim_belt("", f, Vector3(-31.85, fy, -59.0), 31.7, 0.0, "concrete")
		_add_destructible_trim_belt("", f, Vector3(32.8, fy, -59.0), 32.4, 0.0, "concrete")
		_add_destructible_trim_belt("", f, Vector3(0.5, fy, -77.8), 124.2, 0.0, "concrete")
		_add_destructible_trim_belt("", f, Vector3(-61.4, fy, -68.4), 18.8, PI * 0.5, "concrete")
		_add_destructible_trim_belt("", f, Vector3(62.4, fy, -68.4), 18.8, PI * 0.5, "concrete")

		_add_destructible_trim_belt("yj_center_portico", f, Vector3(0.3, fy, -54.4), 33.0, 0.0, "concrete")
		_add_destructible_trim_belt("yj_center_portico", f, Vector3(-16.0, fy, -56.7), 4.6, PI * 0.5, "concrete")
		_add_destructible_trim_belt("yj_center_portico", f, Vector3(16.6, fy, -56.7), 4.6, PI * 0.5, "concrete")

		_add_destructible_trim_belt("yj_west_wing", f, Vector3(-47.7, fy, -47.5), 23.0, PI * 0.5, "concrete")
		_add_destructible_trim_belt("yj_west_wing", f, Vector3(-61.4, fy, -47.5), 23.0, PI * 0.5, "concrete")
		_add_destructible_trim_belt("yj_west_pavilion", f, Vector3(-51.1, fy, -23.6), 21.0, 0.0, "concrete")
		_add_destructible_trim_belt("yj_west_pavilion", f, Vector3(-40.8, fy, -29.8), 12.6, PI * 0.5, "concrete")
		_add_destructible_trim_belt("yj_west_pavilion", f, Vector3(-61.4, fy, -29.8), 12.6, PI * 0.5, "concrete")

		_add_destructible_trim_belt("yj_east_wing", f, Vector3(49.0, fy, -46.9), 24.2, PI * 0.5, "concrete")
		_add_destructible_trim_belt("yj_east_wing", f, Vector3(62.3, fy, -46.9), 24.2, PI * 0.5, "concrete")
		_add_destructible_trim_belt("yj_east_pavilion", f, Vector3(52.25, fy, -22.5), 20.3, 0.0, "concrete")
		_add_destructible_trim_belt("yj_east_pavilion", f, Vector3(42.3, fy, -28.65), 12.5, PI * 0.5, "concrete")
		_add_destructible_trim_belt("yj_east_pavilion", f, Vector3(62.2, fy, -28.65), 12.5, PI * 0.5, "concrete")

		# --- ALL 2F-4F & Roof Floor Slabs: 100% FINE-GRAINED DESTRUCTIBLE (ZERO floating static floor dividers!) ---
		# Leaves 100% OPEN stair shafts at X[-30..-21] & X[+21..+30], Z[-77.4..-70.0]!
		# Main Spine South corridor + classrooms (Z[-70.0..-59.3])
		_add_destructible_floor_slab("", f, Vector3(-54.4, fy - slab_t * 0.5, -64.65), 13.6, 10.7, slab_t, slab_mat, 0.80)
		_add_destructible_floor_slab("", f, Vector3(-37.2, fy - slab_t * 0.5, -64.65), 20.8, 10.7, slab_t, slab_mat, 0.80)
		_add_destructible_floor_slab("", f, Vector3(38.0, fy - slab_t * 0.5, -64.65), 20.8, 10.7, slab_t, slab_mat, 0.80)
		_add_destructible_floor_slab("", f, Vector3(55.3, fy - slab_t * 0.5, -64.65), 13.8, 10.7, slab_t, slab_mat, 0.80)

		# Central corridor spine (Z[-70.0..-65.8]) & South classroom bays (Z[-65.8..-59.2])
		_add_destructible_floor_slab("", f, Vector3(-13.2, fy - slab_t * 0.5, -67.9), 27.2, 4.2, slab_t, slab_mat, 0.78)
		_add_destructible_floor_slab("", f, Vector3(14.0, fy - slab_t * 0.5, -67.9), 27.2, 4.2, slab_t, slab_mat, 0.78)
		_add_destructible_floor_slab("", f, Vector3(-19.0, fy - slab_t * 0.5, -62.5), 15.6, 6.6, slab_t, slab_mat, 0.74)
		_add_destructible_floor_slab("", f, Vector3(0.0, fy - slab_t * 0.5, -62.5), 22.4, 6.6, slab_t, slab_mat, 0.74)
		_add_destructible_floor_slab("", f, Vector3(19.4, fy - slab_t * 0.5, -62.5), 16.4, 6.6, slab_t, slab_mat, 0.74)

		# North classroom row (Z[-77.5..-70.0]) split cleanly around West & East Stair Cores (X[-30..-21], X[+21..+30])!
		_add_destructible_floor_slab("", f, Vector3(-45.7, fy - slab_t * 0.5, -73.75), 31.4, 7.5, slab_t, slab_mat, 0.82)
		_add_destructible_floor_slab("", f, Vector3(0.0, fy - slab_t * 0.5, -73.75), 42.0, 7.5, slab_t, slab_mat, 0.82)
		_add_destructible_floor_slab("", f, Vector3(46.2, fy - slab_t * 0.5, -73.75), 32.4, 7.5, slab_t, slab_mat, 0.82)

		# Central Projecting Hall slab: X[-16.0..+16.6], Z[-59.0..-54.7] — 100% destructible on ALL 4 levels!
		_add_destructible_floor_slab("yj_center_portico", f, Vector3(0.3, fy - slab_t * 0.5, -56.85), 32.0, 4.3, slab_t, slab_mat, 0.68)

		# West Wing & West South Pavilion Head — 100% destructible on ALL 4 levels (2F, 3F, 4F, Roof)!
		_add_destructible_floor_slab("yj_west_wing", f, Vector3(-54.55, fy - slab_t * 0.5, -47.5), 13.1, 23.0, slab_t, slab_mat, 0.76)
		_add_destructible_floor_slab("yj_west_pavilion", f, Vector3(-51.1, fy - slab_t * 0.5, -29.95), 20.0, 12.1, slab_t, slab_mat, 0.74)

		# East Wing & East South Pavilion Head — 100% destructible on ALL 4 levels (2F, 3F, 4F, Roof)!
		_add_destructible_floor_slab("yj_east_wing", f, Vector3(55.65, fy - slab_t * 0.5, -46.9), 12.7, 24.2, slab_t, slab_mat, 0.76)
		_add_destructible_floor_slab("yj_east_pavilion", f, Vector3(52.25, fy - slab_t * 0.5, -28.8), 19.3, 12.0, slab_t, slab_mat, 0.74)

	# --- FLAT Roof Parapet Cornice (Y = 16.45..17.70, H=17.7m exact!) & Raised Central Attic (+1.4m) ---
	# 100% DESTRUCTIBLE parapets, cornices, attic walls & stairwell roof shelters (ZERO floating roof skeletons!)
	var ph: float = PARAPET_TOP_Y - ROOF_Y # 1.25m
	var py: float = ROOF_Y + ph * 0.5
	# Front parapet bays overlooking Guo Moruo Plaza (fine 0.48m blocks!)
	_destruction.register_wall_box(BUILDING_ID, Vector3(-32.0, py, -59.1), Vector3(31.0, ph, 0.36), "concrete", 0.0, 0.48, 0.38, true, true)
	_destruction.register_wall_box(BUILDING_ID, Vector3(32.8, py, -59.1), Vector3(31.6, ph, 0.36), "concrete", 0.0, 0.48, 0.38, true, true)
	var p_wp: int = _destruction.register_wall_box(BUILDING_ID, Vector3(-51.1, py, -23.75), Vector3(20.2, ph, 0.36), "concrete", 0.0, 0.48, 0.38, true, true)
	_destruction.register_wing_panel("yj_west_pavilion", p_wp, false, 4)
	var p_ep: int = _destruction.register_wall_box(BUILDING_ID, Vector3(52.25, py, -22.65), Vector3(19.5, ph, 0.36), "concrete", 0.0, 0.48, 0.38, true, true)
	_destruction.register_wing_panel("yj_east_pavilion", p_ep, false, 4)
	var p_cp: int = _destruction.register_wall_box(BUILDING_ID, Vector3(0.3, py + 0.7, -54.55), Vector3(32.2, ph + 1.4, 0.38), "concrete", 0.0, 0.50, 0.40, true, true)
	_destruction.register_wing_panel("yj_center_portico", p_cp, false, 4)

	# Outer perimeter concrete parapets (ALL destructible!)
	_add_destructible_parapet("", 4, Vector3(0.5, py, -77.65), 123.8, ph, 0.36, 0.0)
	_add_destructible_parapet("", 4, Vector3(-61.25, py, -68.4), 18.8, ph, 0.36, PI * 0.5)
	_add_destructible_parapet("", 4, Vector3(62.2, py, -68.4), 18.8, ph, 0.36, PI * 0.5)
	_add_destructible_parapet("yj_west_wing", 4, Vector3(-61.25, py, -47.5), 23.0, ph, 0.36, PI * 0.5)
	_add_destructible_parapet("yj_west_wing", 4, Vector3(-47.85, py, -47.5), 23.0, ph, 0.36, PI * 0.5)
	_add_destructible_parapet("yj_west_pavilion", 4, Vector3(-61.25, py, -29.8), 12.4, ph, 0.36, PI * 0.5)
	_add_destructible_parapet("yj_west_pavilion", 4, Vector3(-40.95, py, -29.8), 12.4, ph, 0.36, PI * 0.5)
	_add_destructible_parapet("yj_east_wing", 4, Vector3(62.2, py, -46.9), 24.2, ph, 0.36, PI * 0.5)
	_add_destructible_parapet("yj_east_wing", 4, Vector3(49.15, py, -46.9), 24.2, ph, 0.36, PI * 0.5)
	_add_destructible_parapet("yj_east_pavilion", 4, Vector3(62.2, py, -28.65), 12.3, ph, 0.36, PI * 0.5)
	_add_destructible_parapet("yj_east_pavilion", 4, Vector3(42.45, py, -28.65), 12.3, ph, 0.36, PI * 0.5)

	# Destructible projecting stepped concrete roof cornice crown along front facades!
	_add_destructible_trim_belt("", 4, Vector3(-31.85, PARAPET_TOP_Y + 0.10, -59.05), 31.7, 0.0, "concrete")
	_add_destructible_trim_belt("", 4, Vector3(32.8, PARAPET_TOP_Y + 0.10, -59.05), 32.4, 0.0, "concrete")
	_add_destructible_trim_belt("yj_west_pavilion", 4, Vector3(-51.1, PARAPET_TOP_Y + 0.10, -23.65), 20.9, 0.0, "concrete")
	_add_destructible_trim_belt("yj_east_pavilion", 4, Vector3(52.25, PARAPET_TOP_Y + 0.10, -22.55), 20.2, 0.0, "concrete")
	_add_destructible_trim_belt("yj_center_portico", 4, Vector3(0.3, PARAPET_TOP_Y + 1.50, -54.45), 33.0, 0.0, "concrete")

	# Destructible raised central attic penthouse crown (+1.4m to Y=19.1m) + Stairwell roof shelters!
	_add_destructible_parapet("", 4, Vector3(0.3, PARAPET_TOP_Y + 0.7, -77.65), 32.6, 1.4, 0.40, 0.0)
	_add_destructible_parapet("", 4, Vector3(-15.9, PARAPET_TOP_Y + 0.7, -68.35), 18.7, 1.4, 0.40, PI * 0.5)
	_add_destructible_parapet("", 4, Vector3(16.5, PARAPET_TOP_Y + 0.7, -68.35), 18.7, 1.4, 0.40, PI * 0.5)
	_add_destructible_parapet("yj_center_portico", 4, Vector3(-15.9, PARAPET_TOP_Y + 0.7, -56.75), 4.5, 1.4, 0.40, PI * 0.5)
	_add_destructible_parapet("yj_center_portico", 4, Vector3(16.5, PARAPET_TOP_Y + 0.7, -56.75), 4.5, 1.4, 0.40, PI * 0.5)

	# Destructible roof stairwell shelters over West (-25.5, -73.8) and East (+25.5, -73.8) stairs!
	for sx in [-25.5, 25.5]:
		_add_destructible_floor_slab("", 4, Vector3(sx, ROOF_Y + 3.25, -73.8), 9.4, 7.8, 0.25, "concrete", 0.78)
		_destruction.register_wall_box(BUILDING_ID, Vector3(sx, ROOF_Y + 1.6, -77.55), Vector3(9.4, 3.2, 0.30), "red_brick", 0.0, 0.56, 0.44)
		_destruction.register_wall_box(BUILDING_ID, Vector3(sx - 4.55, ROOF_Y + 1.6, -73.8), Vector3(7.6, 3.2, 0.30), "red_brick", PI * 0.5, 0.56, 0.44)
		_destruction.register_wall_box(BUILDING_ID, Vector3(sx + 4.55, ROOF_Y + 1.6, -73.8), Vector3(7.6, 3.2, 0.30), "red_brick", PI * 0.5, 0.56, 0.44)


# ---------------------------------------------------------------------------
# Exterior Terracotta Red-Brick Facades (Fine 0.55m x 0.45m Destructible Bays!)
# With Rhythmic Paired Windows (1.6m x 2.1m every 3.4m) + Crisp Off-White Mullions
# ---------------------------------------------------------------------------
func _build_structural_frame_and_facades() -> void:
	# ALL exterior structural pilasters & columns are FINE-GRAINED DESTRUCTIBLE concrete columns (0.42m segments)!
	# Zero indestructible static white pillars anywhere on 第一教学楼!
	var spine_pilasters: Array[Vector2] = [
		Vector2(-61.4, -77.8), Vector2(-47.7, -77.8), Vector2(-16.0, -77.8), Vector2(16.6, -77.8), Vector2(49.0, -77.8), Vector2(62.4, -77.8),
		Vector2(-61.4, -59.0), Vector2(-47.7, -59.0), Vector2(-16.0, -59.0), Vector2(16.6, -59.0), Vector2(49.0, -59.0), Vector2(62.3, -59.0),
	]
	for sp_i in range(spine_pilasters.size()):
		var p: Vector2 = spine_pilasters[sp_i]
		for pf in range(NUM_FLOORS):
			var base_y: float = BASE_Y + float(pf) * FLOOR_H
			_destruction.register_structural_column("", BUILDING_ID, "yj_spine_%d_f%d" % [sp_i, pf], Vector3(p.x, base_y, p.y), 0.66, FLOOR_H, 0.66, "concrete", pf, false)

	# Wing load-bearing structural columns (1F columns track exact (x,z) coordinates for TRUE directional toppling!)
	var wing_pilasters: Array[Dictionary] = [
		# Central Portico (4 perimeter corners + 4 South portico columns registered below!)
		{"pos": Vector2(-16.0, -54.4), "wing": "yj_center_portico"},
		{"pos": Vector2(-6.5, -54.4),  "wing": "yj_center_portico"},
		{"pos": Vector2(6.5, -54.4),   "wing": "yj_center_portico"},
		{"pos": Vector2(16.6, -54.4),  "wing": "yj_center_portico"},
		# West Wing (4 balanced columns: 2 West + 2 East)
		{"pos": Vector2(-61.4, -47.5), "wing": "yj_west_wing"},
		{"pos": Vector2(-47.7, -47.5), "wing": "yj_west_wing"},
		{"pos": Vector2(-61.4, -36.8), "wing": "yj_west_wing"},
		{"pos": Vector2(-47.7, -36.0), "wing": "yj_west_wing"},
		# West South Pavilion (6 balanced columns: 3 West-side + 3 East-side -> crisp directional collapse!)
		{"pos": Vector2(-61.4, -35.4), "wing": "yj_west_pavilion"},
		{"pos": Vector2(-61.4, -29.8), "wing": "yj_west_pavilion"},
		{"pos": Vector2(-61.4, -23.6), "wing": "yj_west_pavilion"},
		{"pos": Vector2(-40.8, -35.4), "wing": "yj_west_pavilion"},
		{"pos": Vector2(-40.8, -29.8), "wing": "yj_west_pavilion"},
		{"pos": Vector2(-40.8, -23.6), "wing": "yj_west_pavilion"},
		# East Wing (4 balanced columns: 2 West + 2 East)
		{"pos": Vector2(49.0, -46.9),  "wing": "yj_east_wing"},
		{"pos": Vector2(62.3, -46.9),  "wing": "yj_east_wing"},
		{"pos": Vector2(49.0, -34.8),  "wing": "yj_east_wing"},
		{"pos": Vector2(62.3, -35.6),  "wing": "yj_east_wing"},
		# East South Pavilion (6 balanced columns: 3 West-side + 3 East-side -> crisp directional collapse!)
		{"pos": Vector2(42.3, -34.2),  "wing": "yj_east_pavilion"},
		{"pos": Vector2(42.3, -28.6),  "wing": "yj_east_pavilion"},
		{"pos": Vector2(42.3, -22.5),  "wing": "yj_east_pavilion"},
		{"pos": Vector2(62.2, -34.2),  "wing": "yj_east_pavilion"},
		{"pos": Vector2(62.2, -28.6),  "wing": "yj_east_pavilion"},
		{"pos": Vector2(62.2, -22.5),  "wing": "yj_east_pavilion"},
	]
	for wp_i in range(wing_pilasters.size()):
		var wp: Dictionary = wing_pilasters[wp_i]
		var pt: Vector2 = wp["pos"] as Vector2
		var wid: String = str(wp["wing"])
		for pf in range(NUM_FLOORS):
			var base_y: float = BASE_Y + float(pf) * FLOOR_H
			_destruction.register_structural_column(wid, BUILDING_ID, "%s_col%d_f%d" % [wid, wp_i, pf], Vector3(pt.x, base_y, pt.y), 0.66, FLOOR_H, 0.66, "concrete", pf, (pf == 0))

	for f in range(NUM_FLOORS):
		var fy: float = BASE_Y + float(f) * FLOOR_H
		var wall_h: float = FLOOR_H - 0.28
		var wall_cy: float = fy + wall_h * 0.5
		var is_gnd: bool = (f == 0)

		# 1. Central Projecting Hall South Facade (Z = -54.4): FINE 0.42m x 0.34m DESTRUCTIBLE + Collapsible Wing!
		if f == 0:
			# 1F flanks around South central portico doorway (X[-6.5..+6.5] open portico!)
			_build_destructible_windowed_wall(Vector3(-11.25, wall_cy, -54.4), 9.5, wall_h, 0.36, 0.0, 2, "yj_center_portico", f, is_gnd)
			_build_destructible_windowed_wall(Vector3(11.55, wall_cy, -54.4), 10.1, wall_h, 0.36, 0.0, 2, "yj_center_portico", f, is_gnd)
			# Recessed entry side glass flanking wide central doors (X[-6.5..-3.2] & [+3.2..+6.5])
			var g_cl: int = _destruction.register_wall_box(BUILDING_ID, Vector3(-4.85, wall_cy, -54.4), Vector3(3.3, wall_h, 0.16), "glass_window", 0.0, 0.42, 0.38)
			var g_cr: int = _destruction.register_wall_box(BUILDING_ID, Vector3(4.85, wall_cy, -54.4), Vector3(3.3, wall_h, 0.16), "glass_window", 0.0, 0.42, 0.38)
			_destruction.register_wing_panel("yj_center_portico", g_cl, false, f)
			_destruction.register_wing_panel("yj_center_portico", g_cr, false, f)
		else:
			_build_destructible_windowed_wall(Vector3(-11.25, wall_cy, -54.4), 9.5, wall_h, 0.36, 0.0, 2, "yj_center_portico", f, false)
			_build_destructible_windowed_wall(Vector3(0.3, wall_cy, -54.4), 13.0, wall_h, 0.36, 0.0, 3, "yj_center_portico", f, false)
			_build_destructible_windowed_wall(Vector3(11.55, wall_cy, -54.4), 10.1, wall_h, 0.36, 0.0, 2, "yj_center_portico", f, false)

		# Central Hall East & West return walls (Z[-59.0..-54.4]) — 100% destructible!
		var ret_cl: int = _destruction.register_wall_box(BUILDING_ID, Vector3(-16.0, wall_cy, -56.7), Vector3(4.6, wall_h, 0.38), "red_brick", PI * 0.5, 0.46, 0.38)
		var ret_cr: int = _destruction.register_wall_box(BUILDING_ID, Vector3(16.6, wall_cy, -56.7), Vector3(4.6, wall_h, 0.38), "red_brick", PI * 0.5, 0.46, 0.38)
		_destruction.register_wing_panel("yj_center_portico", ret_cl, is_gnd, f)
		_destruction.register_wing_panel("yj_center_portico", ret_cr, is_gnd, f)

		# 2. Main Spine South Courtyard Facade (Z = -59.0, X[-47.7..-16.0] & [+16.6..+49.0]) — FINE 0.42m x 0.34m!
		_build_destructible_windowed_wall(Vector3(-39.75, wall_cy, -59.0), 15.8, wall_h, 0.36, 0.0, 4, "", f, false)
		_build_destructible_windowed_wall(Vector3(-23.9, wall_cy, -59.0), 15.8, wall_h, 0.36, 0.0, 4, "", f, false)
		_build_destructible_windowed_wall(Vector3(24.7, wall_cy, -59.0), 16.2, wall_h, 0.36, 0.0, 4, "", f, false)
		_build_destructible_windowed_wall(Vector3(40.9, wall_cy, -59.0), 16.2, wall_h, 0.36, 0.0, 4, "", f, false)

		# 3. West Wing Inner Courtyard Wall (X = -47.7, Z[-59.0..-36.0]) — Collapsible Wing!
		if f == 0:
			# Leave open wing doorway at Z[-46.2..-42.2]
			_build_destructible_windowed_wall(Vector3(-47.7, wall_cy, -52.6), 12.8, wall_h, 0.36, PI * 0.5, 3, "yj_west_wing", f, true)
			_build_destructible_windowed_wall(Vector3(-47.7, wall_cy, -39.1), 6.2, wall_h, 0.36, PI * 0.5, 1, "yj_west_wing", f, true)
		else:
			_build_destructible_windowed_wall(Vector3(-47.7, wall_cy, -47.5), 23.0, wall_h, 0.36, PI * 0.5, 5, "yj_west_wing", f, false)

		# West South Pavilion Head Facades (Z = -23.6 facing Plaza, X = -40.8 facing Forecourt!) — Collapsible Wing!
		if f == 0:
			# South doorway into West pavilion at X[-52.8..-49.4]
			_build_destructible_windowed_wall(Vector3(-57.1, wall_cy, -23.6), 8.6, wall_h, 0.36, 0.0, 2, "yj_west_pavilion", f, true)
			_build_destructible_windowed_wall(Vector3(-45.1, wall_cy, -23.6), 8.6, wall_h, 0.36, 0.0, 2, "yj_west_pavilion", f, true)
		else:
			_build_destructible_windowed_wall(Vector3(-51.1, wall_cy, -23.6), 20.6, wall_h, 0.36, 0.0, 5, "yj_west_pavilion", f, false)
		_build_destructible_windowed_wall(Vector3(-40.8, wall_cy, -29.8), 12.4, wall_h, 0.36, PI * 0.5, 3, "yj_west_pavilion", f, is_gnd)
		var wp_ret: int = _destruction.register_wall_box(BUILDING_ID, Vector3(-44.25, wall_cy, -36.0), Vector3(6.9, wall_h, 0.38), "red_brick", 0.0, 0.46, 0.38)
		_destruction.register_wing_panel("yj_west_pavilion", wp_ret, is_gnd, f)

		# 4. East Wing Inner Courtyard Wall (X = +49.0, Z[-59.0..-34.8]) — Collapsible Wing!
		if f == 0:
			_build_destructible_windowed_wall(Vector3(49.0, wall_cy, -52.6), 12.8, wall_h, 0.36, -PI * 0.5, 3, "yj_east_wing", f, true)
			_build_destructible_windowed_wall(Vector3(49.0, wall_cy, -38.5), 7.4, wall_h, 0.36, -PI * 0.5, 2, "yj_east_wing", f, true)
		else:
			_build_destructible_windowed_wall(Vector3(49.0, wall_cy, -46.9), 24.2, wall_h, 0.36, -PI * 0.5, 5, "yj_east_wing", f, false)

		# East South Pavilion Head Facades (Z = -22.5 facing Plaza, X = +42.3 facing Forecourt!) — Collapsible Wing!
		if f == 0:
			_build_destructible_windowed_wall(Vector3(46.2, wall_cy, -22.5), 7.8, wall_h, 0.36, 0.0, 2, "yj_east_pavilion", f, true)
			_build_destructible_windowed_wall(Vector3(58.0, wall_cy, -22.5), 8.4, wall_h, 0.36, 0.0, 2, "yj_east_pavilion", f, true)
		else:
			_build_destructible_windowed_wall(Vector3(52.25, wall_cy, -22.5), 19.9, wall_h, 0.36, 0.0, 5, "yj_east_pavilion", f, false)
		_build_destructible_windowed_wall(Vector3(42.3, wall_cy, -28.65), 12.3, wall_h, 0.36, -PI * 0.5, 3, "yj_east_pavilion", f, is_gnd)
		var ep_ret: int = _destruction.register_wall_box(BUILDING_ID, Vector3(45.65, wall_cy, -34.8), Vector3(6.7, wall_h, 0.38), "red_brick", 0.0, 0.46, 0.38)
		_destruction.register_wing_panel("yj_east_pavilion", ep_ret, is_gnd, f)

		# 5. Outer Perimeter Walls (ALL 100% FINE-GRAINED DESTRUCTIBLE — zero indestructible outer shells!)
		if f == 0:
			_build_destructible_windowed_wall(Vector3(-33.45, wall_cy, -77.8), 55.9, wall_h, 0.40, 0.0, 12, "", f, false, 0.62, 0.48)
			_build_destructible_windowed_wall(Vector3(33.95, wall_cy, -77.8), 56.9, wall_h, 0.40, 0.0, 12, "", f, false, 0.62, 0.48)
		else:
			_build_destructible_windowed_wall(Vector3(-30.5, wall_cy, -77.8), 61.8, wall_h, 0.40, 0.0, 14, "", f, false, 0.62, 0.48)
			_build_destructible_windowed_wall(Vector3(31.4, wall_cy, -77.8), 62.0, wall_h, 0.40, 0.0, 14, "", f, false, 0.62, 0.48)

		# Spine & Wing outer West/East walls — 100% destructible & wing-bound!
		_build_destructible_windowed_wall(Vector3(-61.4, wall_cy, -68.4), 18.8, wall_h, 0.40, PI * 0.5, 4, "", f, false, 0.56, 0.44)
		_build_destructible_windowed_wall(Vector3(62.3, wall_cy, -68.4), 18.8, wall_h, 0.40, -PI * 0.5, 4, "", f, false, 0.56, 0.44)
		_build_destructible_windowed_wall(Vector3(-61.4, wall_cy, -47.5), 23.0, wall_h, 0.40, PI * 0.5, 5, "yj_west_wing", f, is_gnd, 0.54, 0.44)
		_build_destructible_windowed_wall(Vector3(-61.4, wall_cy, -29.8), 12.4, wall_h, 0.40, PI * 0.5, 3, "yj_west_pavilion", f, is_gnd, 0.50, 0.40)
		_build_destructible_windowed_wall(Vector3(62.3, wall_cy, -46.9), 24.2, wall_h, 0.40, -PI * 0.5, 5, "yj_east_wing", f, is_gnd, 0.54, 0.44)
		_build_destructible_windowed_wall(Vector3(62.3, wall_cy, -28.65), 12.3, wall_h, 0.40, -PI * 0.5, 3, "yj_east_pavilion", f, is_gnd, 0.50, 0.40)


## Builds a fine-grained 0.42m x 0.34m destructible terracotta red-brick wall with crisp white-mullion windows,
## shatterable glass, destructible exterior AC condensers, and optional structural wing binding!
func _build_destructible_windowed_wall(
	center: Vector3,
	width: float,
	height: float,
	thickness: float,
	yaw_rad: float,
	window_count: int,
	wing_id: String = "",
	floor_idx: int = 0,
	is_ground_support: bool = false,
	block_w: float = 0.42,
	block_h: float = 0.34
) -> void:
	var win_w: float = 1.60
	var win_h: float = 2.05
	var sill_y: float = 0.95
	var openings: Array = []
	var b := Basis(Vector3.UP, yaw_rad)
	var origin := center - b * Vector3(width * 0.5, height * 0.5, 0.0)

	if window_count > 0:
		var step: float = width / float(window_count)
		for i in range(window_count):
			var cx: float = (float(i) + 0.5) * step
			var rect := Rect2(cx - win_w * 0.5, sill_y, win_w, win_h)
			openings.append(rect)

	var panel_id: int = _destruction.register_wall_panel(
		BUILDING_ID,
		origin,
		b,
		width,
		height,
		thickness,
		"red_brick",
		block_w,
		block_h,
		false,
		true,
		true,
		openings
	)
	if wing_id != "":
		_destruction.register_wing_panel(wing_id, panel_id, is_ground_support, floor_idx)

	if window_count > 0:
		var step: float = width / float(window_count)
		for i in range(window_count):
			var cx: float = (float(i) + 0.5) * step
			var rect: Rect2 = openings[i]
			var win_center := origin + b * Vector3(cx, sill_y + win_h * 0.5, 0.0)
			# Destructible white mullion frame bound to wall panel so craters NEVER leave floating window frames!
			_add_destructible_window_mullion_frame(win_center, win_w, win_h, thickness + 0.04, yaw_rad, panel_id, rect, wing_id, floor_idx)
			# Iconic USTC exterior wall-mounted AC condenser unit beside alternating upper-floor windows!
			if floor_idx >= 1 and (i % 2 == 0) and step >= 3.2:
				var ac_u: float = cx + win_w * 0.5 + 0.45
				if ac_u < width - 0.5:
					var ac_pos := origin + b * Vector3(ac_u, 0.62, thickness * 0.5 + 0.22)
					_add_destructible_ac_unit(ac_pos, yaw_rad, panel_id, Rect2(ac_u - 0.45, 0.25, 0.9, 0.75), wing_id, floor_idx)

		# Batch all shatterable glass panes along this wall bay into ONE GPU MultiMesh + ONE Jolt collider!
		var glass_pid: int = _destruction.register_window_glass_batch(BUILDING_ID, origin, b, width, height, openings, "glass_window", 0.42, 0.38)
		if wing_id != "":
			_destruction.register_wing_panel(wing_id, glass_pid, false, floor_idx)


func _build_static_windowed_wall(
	center: Vector3,
	width: float,
	height: float,
	thickness: float,
	yaw_rad: float,
	window_count: int,
	wing_id: String = "",
	floor_idx: int = 0
) -> void:
	var b := Basis(Vector3.UP, yaw_rad)
	var wall_grp := Node3D.new()
	wall_grp.position = center
	wall_grp.rotation.y = yaw_rad
	_static_root.add_child(wall_grp)

	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(width, height, thickness)
	mi.mesh = bm
	mi.material_override = _al.call("get_material", "red_brick")
	wall_grp.add_child(mi)

	var sb := StaticBody3D.new()
	sb.collision_layer = GameConfigScript.LAYER_WORLD
	sb.collision_mask = 0
	sb.position = center
	sb.rotation.y = yaw_rad
	var cs := CollisionShape3D.new()
	var bsh := BoxShape3D.new()
	bsh.size = Vector3(width, height, thickness)
	cs.shape = bsh
	sb.add_child(cs)
	_static_root.add_child(sb)

	if wing_id != "":
		_destruction.register_wing_static_node(wing_id, wall_grp, sb, floor_idx)

	if window_count <= 0:
		return
	var step: float = width / float(window_count)
	for i in range(window_count):
		var lx: float = -width * 0.5 + (float(i) + 0.5) * step
		var ly: float = -height * 0.5 + 1.98
		var bar: float = 0.09
		_add_child_box(wall_grp, Vector3(lx, ly, 0.0), Vector3(1.55, 2.05, thickness + 0.04), "glass_window")
		_add_child_box(wall_grp, Vector3(lx, ly + 1.04, 0.0), Vector3(1.76, bar * 1.4, thickness + 0.12), "mullion_white")
		_add_child_box(wall_grp, Vector3(lx, ly - 1.04, 0.0), Vector3(1.80, bar * 1.6, thickness + 0.16), "concrete")
		_add_child_box(wall_grp, Vector3(lx - 0.80, ly, 0.0), Vector3(bar, 2.08, thickness + 0.08), "mullion_white")
		_add_child_box(wall_grp, Vector3(lx, ly, 0.0), Vector3(bar * 0.75, 2.08, thickness + 0.06), "mullion_white")
		_add_child_box(wall_grp, Vector3(lx + 0.80, ly, 0.0), Vector3(bar, 2.08, thickness + 0.08), "mullion_white")
		_add_child_box(wall_grp, Vector3(lx, ly + 0.45, 0.0), Vector3(1.60, bar * 0.75, thickness + 0.06), "mullion_white")
	var _unused_b := b


func _add_window_mullion_frame(center: Vector3, w: float, h: float, d: float, yaw_rad: float) -> void:
	var b := Basis(Vector3.UP, yaw_rad)
	var bar: float = 0.09
	# Top & bottom white stone sill/lintel
	_add_decor_box_rotated(center + b * Vector3(0.0, h * 0.5, 0.0), Vector3(w + 0.16, bar * 1.4, d + 0.04), yaw_rad, "mullion_white")
	_add_decor_box_rotated(center + b * Vector3(0.0, -h * 0.5, 0.0), Vector3(w + 0.20, bar * 1.6, d + 0.08), yaw_rad, "concrete")
	# Left, center, right vertical off-white mullions (paired rhythmic USTC windows!)
	_add_decor_box_rotated(center + b * Vector3(-w * 0.5, 0.0, 0.0), Vector3(bar, h, d), yaw_rad, "mullion_white")
	_add_decor_box_rotated(center + b * Vector3(0.0, 0.0, 0.0), Vector3(bar * 0.75, h, d * 0.85), yaw_rad, "mullion_white")
	_add_decor_box_rotated(center + b * Vector3(w * 0.5, 0.0, 0.0), Vector3(bar, h, d), yaw_rad, "mullion_white")
	# Horizontal transom bar at upper third
	_add_decor_box_rotated(center + b * Vector3(0.0, h * 0.22, 0.0), Vector3(w, bar * 0.75, d * 0.85), yaw_rad, "mullion_white")


## Registers a destructible window mullion frame (hp=38) with open-aperture perimeter colliders
## bound to its parent brick wall panel so explosions/collapses blow frames away cleanly!
func _add_destructible_window_mullion_frame(
	center: Vector3,
	w: float,
	h: float,
	d: float,
	yaw_rad: float,
	support_panel_id: int,
	support_rect: Rect2,
	wing_id: String = "",
	floor_idx: int = 0
) -> void:
	# Perimeter-only collider on LAYER_DESTRUCTIBLE (leaves center aperture clear for glass & gunfire!)
	var body := StaticBody3D.new()
	body.collision_mask = 0
	body.position = center
	body.rotation.y = yaw_rad
	_add_collider_box(body, Vector3(0.0, h * 0.5, 0.0), Vector3(w + 0.14, 0.12, d))
	_add_collider_box(body, Vector3(0.0, -h * 0.5, 0.0), Vector3(w + 0.14, 0.14, d))
	_add_collider_box(body, Vector3(-w * 0.5, 0.0, 0.0), Vector3(0.11, h, d))
	_add_collider_box(body, Vector3(w * 0.5, 0.0, 0.0), Vector3(0.11, h, d))
	_static_root.add_child(body)

	_destruction.register_destructible_prop(
		BUILDING_ID,
		body,
		null,
		38.0,
		"mullion_white",
		Vector3(w * 0.5, h * 0.45, d),
		32.0,
		support_panel_id,
		support_rect
	)
	if wing_id != "":
		_destruction.register_wing_prop(wing_id, body, floor_idx, false, 0)

	var bkey := "%.3f_%.3f_%.3f" % [w, h, d]
	if not _queued_mullion_batches.has(bkey):
		_queued_mullion_batches[bkey] = {"w": w, "h": h, "d": d, "items": [] as Array[Dictionary]}
	var items: Array = (_queued_mullion_batches[bkey] as Dictionary)["items"]
	items.append({"body": body, "xform": Transform3D(Basis(Vector3.UP, yaw_rad), center)})


## Destructible exterior wall-mounted AC condenser unit with dark fan grille & twin steel brackets!
func _add_destructible_ac_unit(
	center: Vector3,
	yaw_rad: float,
	support_panel_id: int,
	support_rect: Rect2,
	wing_id: String,
	floor_idx: int
) -> void:
	var body := StaticBody3D.new()
	body.collision_mask = 0
	body.position = center
	body.rotation.y = yaw_rad
	_add_collider_box(body, Vector3.ZERO, Vector3(0.78, 0.56, 0.34))
	_static_root.add_child(body)

	_destruction.register_destructible_prop(
		BUILDING_ID,
		body,
		null,
		28.0,
		"mullion_white",
		Vector3(0.45, 0.35, 0.25),
		24.0,
		support_panel_id,
		support_rect
	)
	if wing_id != "":
		_destruction.register_wing_prop(wing_id, body, floor_idx, false, 0)

	_queued_ac_batch.append({"body": body, "xform": Transform3D(Basis(Vector3.UP, yaw_rad), center)})


func _flush_batched_building_props() -> void:
	var bar: float = 0.09
	var batch_idx: int = 0
	for bkey in _queued_mullion_batches.keys():
		var spec: Dictionary = _queued_mullion_batches[bkey]
		var w: float = float(spec["w"])
		var h: float = float(spec["h"])
		var d: float = float(spec["d"])
		var items: Array = spec["items"]
		if items.is_empty():
			continue
		var parts_by_mat: Dictionary = {
			"mullion_white": [
				{"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, h * 0.5 + 0.03, 0.04)), "size": Vector3(w + 0.28, bar * 1.65, d + 0.14)},
				{"xform": Transform3D(Basis.IDENTITY, Vector3(-w * 0.5, 0.0, 0.0)), "size": Vector3(bar, h, d)},
				{"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 0.0)), "size": Vector3(bar * 0.75, h, d * 0.85)},
				{"xform": Transform3D(Basis.IDENTITY, Vector3(w * 0.5, 0.0, 0.0)), "size": Vector3(bar, h, d)},
				{"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, h * 0.22, 0.0)), "size": Vector3(w, bar * 0.75, d * 0.85)},
			],
			"concrete": [
				{"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, h * 0.5 + 0.10, 0.07)), "size": Vector3(0.24, 0.14, d + 0.16)},
				{"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, -h * 0.5 - 0.03, 0.06)), "size": Vector3(w + 0.30, bar * 1.8, d + 0.18)},
			],
			"concrete_dark": [
				{"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, -h * 0.5 - 0.11, 0.10)), "size": Vector3(w + 0.26, 0.05, 0.14)},
			],
		}
		var mesh: ArrayMesh = DestructionSystemScript.build_merged_box_array_mesh(parts_by_mat, _al)
		var xforms: Array[Transform3D] = []
		xforms.resize(items.size())
		for i in range(items.size()):
			xforms[i] = items[i]["xform"] as Transform3D
		var mmi: MultiMeshInstance3D = DestructionSystemScript.create_batched_prop_mmi("FirstTeachWindowFrames_%d" % batch_idx, mesh, xforms, _decor_root, true, 2.5)
		if mmi != null:
			for i in range(items.size()):
				_destruction.bind_prop_multimesh(items[i]["body"] as StaticBody3D, mmi, i, xforms[i])
		batch_idx += 1
	_queued_mullion_batches.clear()

	if not _queued_ac_batch.is_empty():
		var ac_parts: Dictionary = {
			"mullion_white": [
				{"xform": Transform3D(Basis.IDENTITY, Vector3.ZERO), "size": Vector3(0.76, 0.52, 0.30)},
			],
			"concrete_dark": [
				{"xform": Transform3D(Basis.IDENTITY, Vector3(-0.12, 0.0, 0.155)), "size": Vector3(0.36, 0.36, 0.02)},
			],
			"steel_silver": [
				{"xform": Transform3D(Basis.IDENTITY, Vector3(0.24, 0.0, 0.155)), "size": Vector3(0.16, 0.34, 0.02)},
				{"xform": Transform3D(Basis.IDENTITY, Vector3(-0.26, -0.30, -0.02)), "size": Vector3(0.05, 0.08, 0.34)},
				{"xform": Transform3D(Basis.IDENTITY, Vector3(0.26, -0.30, -0.02)), "size": Vector3(0.05, 0.08, 0.34)},
			],
		}
		var ac_mesh: ArrayMesh = DestructionSystemScript.build_merged_box_array_mesh(ac_parts, _al)
		var ac_xforms: Array[Transform3D] = []
		ac_xforms.resize(_queued_ac_batch.size())
		for i in range(_queued_ac_batch.size()):
			ac_xforms[i] = _queued_ac_batch[i]["xform"] as Transform3D
		# < 0.65m wall AC condensers skip 4-split shadow casting (saves shadow work with zero visual change!)
		var ac_mmi: MultiMeshInstance3D = DestructionSystemScript.create_batched_prop_mmi("FirstTeachACUnits", ac_mesh, ac_xforms, _decor_root, false, 1.5)
		if ac_mmi != null:
			for i in range(_queued_ac_batch.size()):
				_destruction.bind_prop_multimesh(_queued_ac_batch[i]["body"] as StaticBody3D, ac_mmi, i, ac_xforms[i])
		_queued_ac_batch.clear()


# ---------------------------------------------------------------------------
# South Central Portico (4 Stout Pale Stone Columns + 5 Steps + 第一教学楼 201#)
# & North Central Recessed 3-Bay Glass Entrance (facing 樱花大道)
# ---------------------------------------------------------------------------
func _build_south_portico_and_north_entrance() -> void:
	# Portico stone terrace & 5 fine-subdivided granite steps (Z = -54.4 .. -48.4) — Local Destruction!
	_add_static_box(Vector3(0.0, BASE_Y * 0.5, -52.5), Vector3(13.4, BASE_Y, 4.0), "granite_plaza", true)
	_destruction.register_destructible_stair_flight(
		BUILDING_ID,
		Vector3(0.0, 0.0, -48.4),
		Vector3(0.0, BASE_Y, -50.5),
		11.6,
		5,
		"granite_plaza",
		_decor_root,
		_static_root,
		false,
		true,
		2,
		1.45,
		0.0,
		false
	)

	# 4 Stout Pale Stone Columns (H = 4.1m) — 100% DESTRUCTIBLE structural columns bound to yj_center_portico!
	var col_xs: Array[float] = [-5.4, -1.8, 1.8, 5.4]
	for ci in range(col_xs.size()):
		var cx: float = col_xs[ci]
		_destruction.register_structural_column("yj_center_portico", BUILDING_ID, "yj_portico_col_%d" % ci, Vector3(cx, BASE_Y, -51.1), 0.72, 4.10, 0.72, "marble_white", 0, true)
		_add_wing_box("yj_center_portico", 0, Vector3(cx, BASE_Y + 0.16, -51.1), Vector3(0.92, 0.32, 0.92), "concrete", false)
		_add_wing_box("yj_center_portico", 1, Vector3(cx, BASE_Y + 3.96, -51.1), Vector3(0.96, 0.28, 0.96), "concrete", false)

	# Portico upper canopy slab & balcony parapet (Y = 4.45..5.65, 100% destructible & bound to yj_center_portico!)
	_add_destructible_floor_slab("yj_center_portico", 1, Vector3(0.0, BASE_Y + 4.25, -52.5), 13.8, 4.4, 0.52, "concrete", 0.68)
	_add_destructible_parapet("yj_center_portico", 1, Vector3(0.0, BASE_Y + 4.95, -50.45), 13.8, 0.95, 0.30, 0.0)

	# Courtyard wing doorway ramps so ground entry into wings is effortless
	_add_stair_ramp(Vector3(-46.0, 0.0, -44.2), Vector3(-47.7, BASE_Y, -44.2), 4.0)
	_add_stair_ramp(Vector3(47.3, 0.0, -44.2), Vector3(49.0, BASE_Y, -44.2), 4.0)
	_add_stair_ramp(Vector3(-51.1, 0.0, -21.8), Vector3(-51.1, BASE_Y, -23.6), 3.4)
	_add_stair_ramp(Vector3(52.0, 0.0, -20.7), Vector3(52.0, BASE_Y, -22.5), 3.4)

	# North Entrance (X=0, Z=-77.8) facing 樱花大道 (recessed 3-bay glass transom + ramp + destructible canopy!)
	_add_stair_ramp(Vector3(0.0, 0.0, -79.6), Vector3(0.0, BASE_Y, -77.8), 6.2)
	_add_destructible_floor_slab("", 1, Vector3(0.0, BASE_Y + 3.7, -78.6), 11.4, 2.2, 0.35, "concrete", 0.72)


# ---------------------------------------------------------------------------
# Smooth Double-Return Terrazzo Staircases (1F -> 2F -> 3F -> 4F -> Roof!)
# Uses gentle collision ramps (<= 23 deg) + authentic terrazzo treads & dark-green steel handrails!
# ---------------------------------------------------------------------------
func _build_staircases() -> void:
	# West Stair Core (X[-30..-21], Z[-77.4..-70.0]) & East Stair Core (X[+21..+30], Z[-77.4..-70.0])
	for core_x in [-25.5, 25.5]:
		for f in range(NUM_FLOORS):
			var y0: float = BASE_Y + float(f) * FLOOR_H
			var y_mid: float = y0 + FLOOR_H * 0.5
			var y1: float = y0 + FLOOR_H

			# Mid-landing on West side of stairwell (X = core_x - 3.3, Z = -73.7)
			_add_static_box(Vector3(core_x - 3.3, y_mid - 0.12, -73.7), Vector3(2.4, 0.24, 7.2), "terrazzo", true)

			# Lower flight (South side Z=-71.8): ascends East->West from (core_x + 2.8, y0) to (core_x - 2.1, y_mid)
			_build_visual_and_physics_stair_flight(
				Vector3(core_x + 2.8, y0, -71.8),
				Vector3(core_x - 2.1, y_mid, -71.8),
				2.8
			)

			# Upper flight (North side Z=-75.5): ascends West->East from (core_x - 2.1, y_mid) to (core_x + 2.8, y1)
			_build_visual_and_physics_stair_flight(
				Vector3(core_x - 2.1, y_mid, -75.5),
				Vector3(core_x + 2.8, y1, -75.5),
				2.8
			)

			# Upper landing strip connecting back into corridor (X = core_x + 3.6, Z = -73.7)
			_add_static_box(Vector3(core_x + 3.65, y1 - 0.12, -73.7), Vector3(1.7, 0.24, 7.2), "terrazzo", true)


func _build_visual_and_physics_stair_flight(p_start: Vector3, p_end: Vector3, width: float) -> void:
	_destruction.register_destructible_stair_flight(
		BUILDING_ID,
		p_start,
		p_end,
		width,
		10,
		"terrazzo",
		_decor_root,
		_static_root,
		true,
		false,
		2,
		1.40,
		0.0,
		false
	)


# ---------------------------------------------------------------------------
# Authentic Classrooms, Fine Destructible Interior Partitions & Photoscanned Furniture
# ---------------------------------------------------------------------------
func _build_interiors_and_classrooms() -> void:
	var partition_panels: Dictionary = {} # "f_px" -> panel_id

	# Fine-grained destructible interior corridor/classroom walls on 1F-3F!
	for f in range(3):
		var fy: float = BASE_Y + float(f) * FLOOR_H
		var wall_h: float = FLOOR_H - 0.28
		var wall_cy: float = fy + wall_h * 0.5

		# Corridor South partition walls (Z = -66.0, width 10.5m, thickness 0.24m -> South face Z = -65.88)
		# Shift doorways to the side edge of each bay so classroom chalkboards mount flush on solid plaster walls!
		var partition_specs: Array[Dictionary] = [
			{"px": -40.0, "door_u": 0.8}, # Door X[-44.45..-42.65]; solid wall X[-42.65..-34.75] for 2101 chalkboard!
			{"px": -14.0, "door_u": 1.4}, # Door X[-17.85..-16.05]; solid wall X[-16.05..-8.75] for 2102/2202!
			{"px": 14.0,  "door_u": 7.3}, # Door X[+16.05..+17.85]; solid wall X[+8.75..+16.05] for 2103/2203!
			{"px": 40.0,  "door_u": 7.9}, # Door X[+42.65..+44.45]; solid wall X[+34.75..+42.65] for 2104!
		]
		for ps in partition_specs:
			var px: float = float(ps["px"])
			var door_u: float = float(ps["door_u"])
			var door_op: Array = [Rect2(door_u, 0.0, 1.8, 2.5)]
			var pid: int = _destruction.register_wall_box(BUILDING_ID, Vector3(px, wall_cy, -66.0), Vector3(10.5, wall_h, 0.24), "plaster_cream", 0.0, 0.42, 0.34, true, true, door_op)
			partition_panels["%d_%d" % [f, int(px)]] = pid

		# Cross-partitions separating classrooms (aligned cleanly with wall ends, zero doorway overlap!)
		for cx in [-34.8, -19.2, 19.2, 34.8]:
			_destruction.register_wall_box(BUILDING_ID, Vector3(cx, wall_cy, -62.6), Vector3(6.2, wall_h, 0.22), "plaster_sage", PI * 0.5, 0.42, 0.34, true, true)

		# Wing interior classroom divider walls (door shifted to edge clear of 2111/2112 chalkboards!)
		var wp_w: int = _destruction.register_wall_box(BUILDING_ID, Vector3(-54.5, wall_cy, -36.0), Vector3(8.5, wall_h, 0.22), "plaster_cream", 0.0, 0.42, 0.34, true, true, [Rect2(0.8, 0.0, 2.0, 2.5)])
		var wp_e: int = _destruction.register_wall_box(BUILDING_ID, Vector3(55.5, wall_cy, -34.8), Vector3(8.5, wall_h, 0.22), "plaster_cream", 0.0, 0.42, 0.34, true, true, [Rect2(5.7, 0.0, 2.0, 2.5)])
		_destruction.register_wing_panel("yj_west_pavilion", wp_w, false, f)
		_destruction.register_wing_panel("yj_east_pavilion", wp_e, false, f)
		partition_panels["%d_wing_w" % f] = wp_w
		partition_panels["%d_wing_e" % f] = wp_e

		# Glowing warm-white fluorescent corridor & classroom ceiling light strips (pure emissive, zero light spam!)
		for lx in [-45.0, -30.0, -15.0, 0.0, 15.0, 30.0, 45.0]:
			_add_emissive_light_strip(Vector3(lx, fy + wall_h - 0.07, -68.0), Vector3(3.2, 0.06, 0.24))
		for clx in [-39.5, -12.0, 12.0, 39.5]:
			_add_emissive_light_strip(Vector3(clx, fy + wall_h - 0.07, -62.4), Vector3(3.6, 0.06, 0.26))

	# Furnish iconic classrooms on 1F & 2F with real Poly Haven SchoolDesk_01, SchoolChair_01, standing_chalkboard_01!
	var classroom_spots: Array[Dictionary] = [
		{"pos": Vector3(-39.5, BASE_Y, -62.8), "cb_z": -65.84, "cb_u0": 3.55, "panel_key": "0_-40", "room": "2101", "wing": "", "floor": 0, "eq": "iℏ ∂ψ/∂t = Ĥψ\nE = mc²"},
		{"pos": Vector3(-12.0, BASE_Y, -62.8), "cb_z": -65.84, "cb_u0": 5.05, "panel_key": "0_-14", "room": "2102", "wing": "", "floor": 0, "eq": "∇ × E = -∂B/∂t\n∇ · B = 0"},
		{"pos": Vector3(12.0, BASE_Y, -62.8),  "cb_z": -65.84, "cb_u0": 1.05, "panel_key": "0_14",  "room": "2103", "wing": "", "floor": 0, "eq": "∫_{-∞}^{∞} e^{-x²} dx = √π"},
		{"pos": Vector3(39.5, BASE_Y, -62.8),  "cb_z": -65.84, "cb_u0": 2.55, "panel_key": "0_40",  "room": "2104", "wing": "", "floor": 0, "eq": "F = dp/dt · USTC 物理"},
		{"pos": Vector3(-52.5, BASE_Y, -31.8), "cb_z": -35.84, "cb_u0": 4.05, "panel_key": "0_wing_w", "room": "2111", "wing": "yj_west_pavilion", "floor": 0, "eq": "大学物理实验中心"},
		{"pos": Vector3(53.5, BASE_Y, -30.6),  "cb_z": -34.64, "cb_u0": 0.05, "panel_key": "0_wing_e", "room": "2112", "wing": "yj_east_pavilion", "floor": 0, "eq": "量子力学导论"},
		{"pos": Vector3(-12.0, BASE_Y + FLOOR_H, -62.8), "cb_z": -65.84, "cb_u0": 5.05, "panel_key": "1_-14", "room": "2202", "wing": "", "floor": 1, "eq": "S = k_B ln Ω"},
		{"pos": Vector3(12.0, BASE_Y + FLOOR_H, -62.8),  "cb_z": -65.84, "cb_u0": 1.05, "panel_key": "1_14",  "room": "2203", "wing": "", "floor": 1, "eq": "det(A - λI) = 0"},
	]
	for cr in classroom_spots:
		var pkey: String = str(cr["panel_key"])
		var spid: int = int(partition_panels.get(pkey, -1))
		_furnish_classroom(cr["pos"] as Vector3, float(cr["cb_z"]), float(cr["cb_u0"]), spid, str(cr["room"]), str(cr["eq"]), str(cr["wing"]), int(cr["floor"]))


func _furnish_classroom(center: Vector3, cb_z: float, cb_u0: float, support_panel_id: int, room_code: String, equation_text: String, wing_id: String = "", floor_idx: int = 0) -> void:
	# Authentic 4-panel wall-mounted matte dark-green chalkboard mounted FLUSH on solid partition wall (Z = -65.84)!
	var cb_pos := Vector3(center.x, center.y + 1.68, cb_z)
	var cb_root := Node3D.new()
	cb_root.position = cb_pos
	_decor_root.add_child(cb_root)

	_add_child_box(cb_root, Vector3.ZERO, Vector3(4.4, 1.35, 0.08), "chalkboard_green")
	# Subtle timber frame & bottom chalk tray
	_add_child_box(cb_root, Vector3(0.0, -0.70, 0.06), Vector3(4.50, 0.07, 0.14), "wood")
	_add_child_box(cb_root, Vector3(0.0, 0.70, 0.01), Vector3(4.50, 0.06, 0.09), "wood")

	var eq_lbl := Label3D.new()
	eq_lbl.font = _al.call("get_cjk_font")
	eq_lbl.text = equation_text
	eq_lbl.modulate = Color(0.92, 0.96, 0.92, 0.95)
	eq_lbl.font_size = 42
	eq_lbl.pixel_size = 0.0044
	eq_lbl.position = Vector3(0.0, 0.05, 0.055)
	cb_root.add_child(eq_lbl)

	# Register chalkboard as destructible prop so blasting its partition wall shatters it cleanly (zero floating boards!)
	var cb_body := StaticBody3D.new()
	cb_body.collision_mask = 0
	cb_body.position = cb_pos
	_add_collider_box(cb_body, Vector3.ZERO, Vector3(4.4, 1.35, 0.12))
	_static_root.add_child(cb_body)
	_destruction.register_destructible_prop(
		BUILDING_ID,
		cb_body,
		cb_root,
		35.0,
		"wood",
		Vector3(1.1, 0.7, 0.18),
		28.0,
		support_panel_id,
		Rect2(cb_u0, 1.0, 4.4, 1.4)
	)
	if wing_id != "":
		_destruction.register_wing_prop(wing_id, cb_body, 0, false, 0)

	# Timber lecturer podium + overhead classroom projector & pull-down screen (bound to wing when inside a collapsible pavilion!)
	if wing_id != "":
		_add_wing_box(wing_id, 0, Vector3(center.x - 1.5, center.y + 0.52, cb_z + 0.95), Vector3(1.1, 1.04, 0.7), "wood", true)
	else:
		_add_static_box(Vector3(center.x - 1.5, center.y + 0.52, cb_z + 0.95), Vector3(1.1, 1.04, 0.7), "wood", true)
	var proj_mi := _add_decor_box_rotated(Vector3(center.x, center.y + 3.25, center.z - 0.8), Vector3(0.38, 0.16, 0.34), 0.0, "mullion_white")
	var rod_mi := _add_decor_box_rotated(Vector3(center.x, center.y + 3.52, center.z - 0.8), Vector3(0.06, 0.42, 0.06), 0.0, "steel_silver")
	# Rolled pull-down white projection screen casing above chalkboard
	var scr_mi := _add_decor_box_rotated(Vector3(center.x, center.y + 2.54, cb_z + 0.14), Vector3(2.8, 0.12, 0.12), 0.0, "mullion_white")
	if wing_id != "":
		_destruction.register_wing_static_node(wing_id, proj_mi, null, 0)
		_destruction.register_wing_static_node(wing_id, rod_mi, null, 0)
		_destruction.register_wing_static_node(wing_id, scr_mi, null, 0)

	# Standing Poly Haven chalkboard in select rooms (placed neatly inside classroom clear of doorway & cross-wall)
	if room_code == "2101" or room_code == "2111":
		var stand_cb: Node3D = _al.call("instantiate_scene", "chalkboard")
		if stand_cb != null:
			var scb_pos := Vector3(center.x + 2.35, center.y, cb_z + 1.15)
			stand_cb.position = scb_pos
			stand_cb.rotation.y = -0.35
			_decor_root.add_child(stand_cb)
			var scb_body := _create_prop_body(scb_pos + Vector3(0.0, 0.88, 0.0), Vector3(1.15, 1.75, 0.58), -0.35)
			_destruction.register_launchable_prop(BUILDING_ID, scb_body, stand_cb, 24.0, "wood", Vector3(1.15, 1.75, 0.58), 26.0, Vector3(0.0, 0.88, 0.0), "wood")
			if wing_id != "":
				_destruction.register_wing_prop(wing_id, scb_body, floor_idx, false, 0)

	# Rows of real Poly Haven SchoolDesk_01 + SchoolChair_01 (launchable physics + wing-bound!)
	for row in range(2):
		for col in range(3):
			var dx: float = (float(col) - 1.0) * 1.95
			var dz: float = 0.25 + float(row) * 1.65
			var d_pos := Vector3(center.x + dx, center.y, center.z + dz)
			var desk: Node3D = _al.call("instantiate_scene", "school_desk")
			if desk != null:
				desk.position = d_pos
				desk.rotation.y = PI
				_decor_root.add_child(desk)
				var d_body := _create_prop_body(d_pos + Vector3(0.0, 0.42, 0.0), Vector3(1.15, 0.84, 0.72), PI)
				_destruction.register_launchable_prop(BUILDING_ID, d_body, desk, 20.0, "wood", Vector3(1.15, 0.84, 0.72), 20.0, Vector3(0.0, 0.42, 0.0), "wood")
				if wing_id != "":
					_destruction.register_wing_prop(wing_id, d_body, floor_idx, false, 0)
			var c_pos := Vector3(center.x + dx, center.y, center.z + dz + 0.42)
			var chair: Node3D = _al.call("instantiate_scene", "school_chair")
			if chair != null:
				chair.position = c_pos
				chair.rotation.y = PI
				_decor_root.add_child(chair)
				var c_body := _create_prop_body(c_pos + Vector3(0.0, 0.44, 0.0), Vector3(0.56, 0.88, 0.56), PI)
				_destruction.register_launchable_prop(BUILDING_ID, c_body, chair, 14.0, "wood", Vector3(0.56, 0.88, 0.56), 12.0, Vector3(0.0, 0.44, 0.0), "wood")
				if wing_id != "":
					_destruction.register_wing_prop(wing_id, c_body, floor_idx, false, 0)

	# Hanging Chinese room number plaque mounted cleanly on the corridor face of the partition wall
	var plaque: Node3D = _al.call("create_sign_node", room_code, "", Vector2(0.78, 0.30), Color(0.12, 0.34, 0.62), Color.WHITE, Color(0.85, 0.85, 0.85), true)
	plaque.position = Vector3(center.x, center.y + 2.85, cb_z - 0.32)
	plaque.rotation.y = PI
	_decor_root.add_child(plaque)
	if wing_id != "":
		_destruction.register_wing_static_node(wing_id, plaque, null, 0)


# ---------------------------------------------------------------------------
# Architectural Micro-Details: Vertical Rainwater Downspouts & Entrance Notice Boards
# Every exterior corner downspout & notice board is registered to its structural wing
# so collapsing a wing cleanly brings down all attached pipes/clamps/boards with zero floating ruins!
# ---------------------------------------------------------------------------
func _build_architectural_micro_details() -> void:
	var pipe_specs: Array[Dictionary] = [
		{"pos": Vector2(-47.3, -58.75), "wing": "yj_west_wing"},
		{"pos": Vector2(-16.3, -58.75), "wing": "yj_center_portico"},
		{"pos": Vector2(16.9, -58.75),  "wing": "yj_center_portico"},
		{"pos": Vector2(48.7, -58.75),  "wing": "yj_east_wing"},
		{"pos": Vector2(-40.5, -23.35), "wing": "yj_west_pavilion"},
		{"pos": Vector2(42.0, -22.25),  "wing": "yj_east_pavilion"},
	]
	for ps in pipe_specs:
		var pc: Vector2 = ps["pos"] as Vector2
		var pwing: String = str(ps["wing"])
		# Split each downspout cleanly by floor (1F..4F) so segments collapse floor-by-floor in the wing cascade!
		for f in range(NUM_FLOORS):
			var seg_cy: float = BASE_Y + (float(f) + 0.5) * FLOOR_H
			var seg_mi := _add_decor_box_rotated(Vector3(pc.x, seg_cy, pc.y), Vector3(0.12, FLOOR_H + 0.04, 0.12), 0.0, "steel_silver")
			var clamp_y: float = BASE_Y + float(f + 1) * FLOOR_H - 0.25
			var clamp_mi := _add_decor_box_rotated(Vector3(pc.x, clamp_y, pc.y), Vector3(0.18, 0.10, 0.18), 0.0, "concrete_dark")
			if pwing != "":
				_destruction.register_wing_static_node(pwing, seg_mi, null, f)
				_destruction.register_wing_static_node(pwing, clamp_mi, null, f)

	# Glass-fronted academic timetable notice boards flanking the South portico steps (launchable + bound to yj_center_portico!)
	for side in [-1.0, 1.0]:
		var nx: float = side * 8.4
		var nb_pos := Vector3(nx, BASE_Y + 1.85, -54.05)
		var nb: Node3D = _al.call("create_sign_node", "教务公告栏", "第一教学楼 · 课表与讲座通知", Vector2(2.1, 1.15), Color(0.16, 0.24, 0.36), Color.WHITE, Color(0.84, 0.88, 0.94))
		nb.position = nb_pos
		_decor_root.add_child(nb)
		var nb_body := _create_prop_body(nb_pos, Vector3(2.15, 1.20, 0.16), 0.0)
		_destruction.register_launchable_prop(BUILDING_ID, nb_body, nb, 26.0, "wood", Vector3(2.15, 1.20, 0.16), 24.0, Vector3.ZERO, "wood")
		_destruction.register_wing_prop("yj_center_portico", nb_body, 0, false, 0)


func _create_prop_body(center: Vector3, size: Vector3, yaw_rad: float) -> StaticBody3D:
	var sb := StaticBody3D.new()
	sb.collision_mask = 0
	sb.position = center
	sb.rotation.y = yaw_rad
	var cs := CollisionShape3D.new()
	var bsh := BoxShape3D.new()
	bsh.size = size
	cs.shape = bsh
	sb.add_child(cs)
	_static_root.add_child(sb)
	return sb


# ---------------------------------------------------------------------------
# Geometry Helpers (with Structural Wing & Destructible Trim Registration!)
# ---------------------------------------------------------------------------
func _add_destructible_floor_slab(wing_id: String, floor_idx: int, center: Vector3, width_x: float, depth_z: float, thickness: float, mat_key: String, block_size: float = 0.78) -> int:
	var pid: int = _destruction.register_floor_slab(BUILDING_ID, center, width_x, depth_z, thickness, mat_key, block_size)
	if pid >= 0:
		_destruction.set_panel_block_hp(pid, 58.0)
		if wing_id != "":
			_destruction.register_wing_panel(wing_id, pid, false, floor_idx)
	return pid


func _add_destructible_parapet(wing_id: String, floor_idx: int, center: Vector3, length: float, height: float, thickness: float, yaw_rad: float) -> int:
	var pid: int = _destruction.register_wall_box(BUILDING_ID, center, Vector3(length, height, thickness), "concrete", yaw_rad, 0.58, 0.44, true, true)
	if pid >= 0:
		_destruction.set_panel_block_hp(pid, 54.0)
		if wing_id != "":
			_destruction.register_wing_panel(wing_id, pid, false, floor_idx)
	return pid


func _add_destructible_trim_belt(wing_id: String, floor_idx: int, center: Vector3, width: float, yaw_rad: float, mat_key: String) -> void:
	var pid: int = _destruction.register_wall_box(BUILDING_ID, center, Vector3(width, 0.34, 0.48), mat_key, yaw_rad, 0.48, 0.34, false, true)
	if pid >= 0:
		_destruction.set_panel_block_hp(pid, 50.0)
		if wing_id != "":
			_destruction.register_wing_panel(wing_id, pid, false, floor_idx)


func _add_wing_box(wing_id: String, floor_idx: int, center: Vector3, size: Vector3, mat_key: String, with_collider: bool) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _al.call("get_material", mat_key)
	mi.position = center
	_static_root.add_child(mi)

	var sb: StaticBody3D = null
	if with_collider:
		sb = StaticBody3D.new()
		sb.collision_mask = 0
		sb.position = center
		var cs := CollisionShape3D.new()
		var bsh := BoxShape3D.new()
		bsh.size = size
		cs.shape = bsh
		sb.add_child(cs)
		_static_root.add_child(sb)
		_destruction.register_destructible_prop(BUILDING_ID, sb, mi, clampf(maxf(size.x, maxf(size.y, size.z)) * 12.0, 45.0, 95.0), mat_key, Vector3(minf(size.x, 0.95), minf(size.y, 0.95), minf(size.z, 0.95)), 48.0)
		if wing_id != "":
			_destruction.register_wing_prop(wing_id, sb, floor_idx, false, 0)
	elif wing_id != "":
		_destruction.register_wing_static_node(wing_id, mi, null, floor_idx)


func _add_wing_slab_with_ceiling(wing_id: String, floor_idx: int, center: Vector3, size: Vector3, slab_mat: String, with_collider: bool) -> void:
	_add_wing_box(wing_id, floor_idx, center, size, slab_mat, with_collider)
	var ceil_size := Vector3(maxf(0.2, size.x - 0.08), 0.035, maxf(0.2, size.z - 0.08))
	var ceil_center := Vector3(center.x, center.y - size.y * 0.5 - 0.018, center.z)
	var cmi := _add_decor_box_rotated(ceil_center, ceil_size, 0.0, "plaster_cream")
	if wing_id != "":
		_destruction.register_wing_static_node(wing_id, cmi, null, floor_idx)


func _add_slab_with_ceiling(center: Vector3, size: Vector3, slab_mat: String, with_collider: bool) -> void:
	_add_static_box(center, size, slab_mat, with_collider)
	# Thin cream painted plaster ceiling underside so classroom/corridor ceilings never show dark speckled terrazzo!
	var ceil_size := Vector3(maxf(0.2, size.x - 0.08), 0.035, maxf(0.2, size.z - 0.08))
	var ceil_center := Vector3(center.x, center.y - size.y * 0.5 - 0.018, center.z)
	_add_decor_box_rotated(ceil_center, ceil_size, 0.0, "plaster_cream")


func _add_child_box(parent: Node3D, local_pos: Vector3, size: Vector3, mat_key: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _al.call("get_material", mat_key)
	mi.position = local_pos
	parent.add_child(mi)
	return mi


func _add_collider_box(body: StaticBody3D, local_pos: Vector3, size: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var bsh := BoxShape3D.new()
	bsh.size = size
	cs.shape = bsh
	cs.position = local_pos
	body.add_child(cs)
func _add_static_box(center: Vector3, size: Vector3, mat_key: String, with_collider: bool, keep_static: bool = false) -> Node3D:
	return _add_static_box_rotated(center, size, 0.0, mat_key, with_collider, keep_static)


func _add_static_box_rotated(center: Vector3, size: Vector3, yaw_rad: float, mat_key: String, with_collider: bool, keep_static: bool = false) -> Node3D:
	if not keep_static and with_collider and _destruction != null and _destruction.has_method("register_destructible_box_auto"):
		var auto_pid: int = int(_destruction.call("register_destructible_box_auto", BUILDING_ID, center, size, yaw_rad, mat_key, 0.85, center.y <= 0.65))
		if auto_pid >= 0:
			return null
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _al.call("get_material", mat_key)
	mi.position = center
	mi.rotation.y = yaw_rad
	_static_root.add_child(mi)

	if with_collider:
		var sb := StaticBody3D.new()
		sb.collision_layer = GameConfigScript.LAYER_WORLD
		sb.collision_mask = 0
		sb.position = center
		sb.rotation.y = yaw_rad
		var cs := CollisionShape3D.new()
		var bsh := BoxShape3D.new()
		bsh.size = size
		cs.shape = bsh
		sb.add_child(cs)
		_static_root.add_child(sb)
		if not keep_static and _destruction != null:
			var hp_est: float = clampf(maxf(size.x, maxf(size.y, size.z)) * 10.0, 58.0, 115.0)
			_destruction.register_destructible_prop(BUILDING_ID, sb, mi, hp_est, mat_key, Vector3(minf(size.x, 1.0), minf(size.y, 0.9), minf(size.z, 1.0)), 62.0)
	return mi


func _add_decor_box_rotated(center: Vector3, size: Vector3, yaw_rad: float, mat_key: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _al.call("get_material", mat_key)
	mi.position = center
	mi.rotation.y = yaw_rad
	_decor_root.add_child(mi)
	return mi


func _add_wing_cylinder(wing_id: String, floor_idx: int, center: Vector3, radius: float, height: float, mat_key: String) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius * 1.05
	cm.height = height
	cm.radial_segments = 16
	mi.mesh = cm
	mi.material_override = _al.call("get_material", mat_key)
	mi.position = center
	_static_root.add_child(mi)

	var sb := StaticBody3D.new()
	sb.collision_layer = GameConfigScript.LAYER_WORLD
	sb.collision_mask = 0
	sb.position = center
	var cs := CollisionShape3D.new()
	var csh := CylinderShape3D.new()
	csh.radius = radius * 1.04
	csh.height = height
	cs.shape = csh
	sb.add_child(cs)
	_static_root.add_child(sb)
	if wing_id != "":
		_destruction.register_wing_static_node(wing_id, mi, sb, floor_idx)


func _add_static_cylinder(center: Vector3, radius: float, height: float, mat_key: String) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius * 1.05
	cm.height = height
	cm.radial_segments = 16
	mi.mesh = cm
	mi.material_override = _al.call("get_material", mat_key)
	mi.position = center
	_static_root.add_child(mi)

	var sb := StaticBody3D.new()
	sb.collision_layer = GameConfigScript.LAYER_WORLD
	sb.collision_mask = 0
	sb.position = center
	var cs := CollisionShape3D.new()
	var csh := CylinderShape3D.new()
	csh.radius = radius * 1.04
	csh.height = height
	cs.shape = csh
	sb.add_child(cs)
	_static_root.add_child(sb)


func _add_stair_ramp(p_start: Vector3, p_end: Vector3, width: float, register_standalone: bool = true) -> StaticBody3D:
	var diff := p_end - p_start
	var horiz_len: float = Vector2(diff.x, diff.z).length()
	if horiz_len < 0.05:
		return null
	var ramp_len: float = diff.length()
	var yaw: float = atan2(diff.x, diff.z)
	var pitch: float = atan2(diff.y, horiz_len)

	var sb := StaticBody3D.new()
	sb.collision_layer = GameConfigScript.LAYER_DESTRUCTIBLE
	sb.collision_mask = 0
	sb.position = (p_start + p_end) * 0.5 - Vector3(0.0, 0.10, 0.0)
	sb.basis = Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -pitch)
	var cs := CollisionShape3D.new()
	var bsh := BoxShape3D.new()
	bsh.size = Vector3(width, 0.20, ramp_len + 0.18)
	cs.shape = bsh
	sb.add_child(cs)
	_static_root.add_child(sb)
	if register_standalone and _destruction != null:
		_destruction.register_destructible_prop(BUILDING_ID, sb, null, 58.0, "granite_plaza", Vector3(0.9, 0.28, 0.9), 42.0)
	return sb


func _add_emissive_light_strip(center: Vector3, size: Vector3) -> void:
	if _shared_light_strip_mat == null:
		_shared_light_strip_mat = StandardMaterial3D.new()
		_shared_light_strip_mat.albedo_color = Color(0.98, 0.96, 0.90)
		_shared_light_strip_mat.emission_enabled = true
		_shared_light_strip_mat.emission = Color(1.0, 0.96, 0.86)
		_shared_light_strip_mat.emission_energy_multiplier = 1.65
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _shared_light_strip_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = center
	_decor_root.add_child(mi)
	var body := StaticBody3D.new()
	body.collision_mask = 0
	body.position = center
	_add_collider_box(body, Vector3.ZERO, Vector3(size.x, 0.16, size.z))
	_static_root.add_child(body)
	_destruction.register_destructible_prop(BUILDING_ID, body, mi, 15.0, "mullion_white", Vector3(size.x * 0.45, 0.12, size.z), 8.0)

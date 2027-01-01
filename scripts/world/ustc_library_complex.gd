class_name USTCLibraryComplex
extends Node3D
## Hero #2: USTC East Campus Old Library (东区老图书馆 4F, Z:+118.4..+151.1)
##        + East Campus New Library Crown (东区图书馆新馆 6F, Z:+150.9..+185.6)
## Photo-verified 2023 Renovated USTC Signature Facade:
##   - USTC terracotta red brick (Bricks059) fine-grained 0.55m x 0.45m destructible bays framed by crisp WHITE
##     vertical pilasters & horizontal floor bands!
##   - 15 ICONIC SEMI-CIRCULAR ARCHED 4TH-FLOOR WINDOWS (9 central projecting + 3 West + 3 East flanking!).
##   - Rectangular white-mullion windows on 2F-3F, recessed dark-glass entrance lobby under canopy bearing
##     golden Guo Moruo calligraphy "图 书 馆", circular trimmed green topiary mound at (+0.5, +112.0)!
##   - Fully enterable 1F-4F reading halls + central stairs to 3F wing roofs & 4F roof, furnished with
##     Poly Haven wooden_bookshelf_worn stacks & study desks!
##   - Directly behind (+150.9..+185.6): 6F New Library skyline crown with twin bold terracotta orange-red
##     corner towers framing the recessed silver-grey aluminum & blue-glass central atrium!

const BUILDING_ID: String = "old_library"
const BASE_Y: float = 0.45
const FLOOR_H: float = 3.85
const WING_ROOF_Y: float = BASE_Y + FLOOR_H * 3.0   # 12.00m (parapet 12.80m!)
const CENTER_ROOF_Y: float = BASE_Y + FLOOR_H * 4.0 # 15.85m (parapet 16.50m!)

const GameConfigScript = preload("res://scripts/core/game_config.gd")
const DestructionSystemScript = preload("res://scripts/world/destruction_system.gd")

var _destruction: DestructionSystemScript
var _static_root: Node3D
var _decor_root: Node3D
var _al: Node = null
var _destructible_ground: Node = null
var _queued_rect_win_batches: Dictionary = {}
var _queued_arch_win_batches: Dictionary = {}


func set_destructible_ground(dg: Node) -> void:
	_destructible_ground = dg


func build(destruction: DestructionSystemScript) -> void:
	name = "USTCLibraryComplex"
	_destruction = destruction
	_al = get_node_or_null("/root/AssetLibrary")

	_static_root = Node3D.new()
	_static_root.name = "StaticStructure"
	add_child(_static_root)

	_decor_root = Node3D.new()
	_decor_root.name = "DetailsAndFurniture"
	add_child(_decor_root)

	# Register 3 collapsible multi-story structural wings for 东区老图书馆 (directional column physics!)
	_destruction.register_structural_wing("lib_west_wing", BUILDING_ID, Vector3(-35.4, 6.2, 132.5), Vector3(40.8, 12.8, 26.0), 0.52, Vector3(-0.2, 0.0, -1.0))
	_destruction.register_structural_wing("lib_east_wing", BUILDING_ID, Vector3(40.35, 6.2, 132.5), Vector3(42.3, 12.8, 26.0), 0.52, Vector3(0.2, 0.0, -1.0))
	_destruction.register_structural_wing("lib_center_hall", BUILDING_ID, Vector3(2.1, 8.2, 138.25), Vector3(34.2, 16.5, 24.5), 0.52, Vector3(0.0, 0.0, -1.0))

	_build_forecourt_and_topiary()
	_build_old_library_slabs_and_plinth()
	_build_old_library_facades_and_15_arches()
	_build_old_library_entrance_and_stairs()
	_build_old_library_interiors()
	_build_new_library_crown()
	_flush_batched_library_props()


# ---------------------------------------------------------------------------
# Entrance Forecourt (DestructibleGround owns the granite surface!) & Circular Topiary Mound
# ---------------------------------------------------------------------------
func _build_forecourt_and_topiary() -> void:
	# Circular trimmed green grass mound at (+0.5, 0, +112.0), R = 3.5m — maroon ring curb + physically 3D deformable green turf mound!
	var tpos := Vector3(0.5, 0.0, 112.0)
	if is_instance_valid(_destructible_ground) and _destructible_ground.has_method("register_circular_deformable_lawn"):
		var ring_segs: int = 16
		var ring_r: float = 3.54
		var seg_len: float = (TAU * ring_r / float(ring_segs)) + 0.14
		var ring_parts: Array = []
		for si in range(ring_segs):
			var ang: float = float(si) * (TAU / float(ring_segs))
			var sp := Vector3(tpos.x + cos(ang) * ring_r, 0.22, tpos.z + sin(ang) * ring_r)
			ring_parts.append({"xform": Transform3D(Basis(Vector3.UP, -ang), sp), "size": Vector3(0.32, 0.44, seg_len)})
			var rsb := StaticBody3D.new()
			rsb.collision_layer = GameConfigScript.LAYER_WORLD
			rsb.collision_mask = 0
			rsb.position = sp
			rsb.rotation.y = -ang
			var rcs := CollisionShape3D.new()
			var rsh := BoxShape3D.new()
			rsh.size = Vector3(0.32, 0.44, seg_len)
			rcs.shape = rsh
			rsb.add_child(rcs)
			_static_root.add_child(rsb)
		var rmi := MeshInstance3D.new()
		rmi.name = "OldLibTopiaryCurbRing"
		rmi.mesh = DestructionSystemScript.build_merged_box_array_mesh({"granite_maroon": ring_parts}, _al)
		_static_root.add_child(rmi)
		_destructible_ground.call("register_circular_deformable_lawn", "lib_topiary_mound", Vector2(tpos.x, tpos.z), 3.44, 0.44, 0.56, 0.42)
	else:
		var mound_root := Node3D.new()
		mound_root.name = "OldLibraryTopiaryMound"
		mound_root.position = tpos
		_decor_root.add_child(mound_root)
		var curb_mi := MeshInstance3D.new()
		var curb_cm := CylinderMesh.new()
		curb_cm.top_radius = 3.65
		curb_cm.bottom_radius = 3.65
		curb_cm.height = 0.44
		curb_cm.radial_segments = 24
		curb_mi.mesh = curb_cm
		curb_mi.material_override = _al.call("get_material", "granite_maroon")
		curb_mi.position = Vector3(0.0, 0.22, 0.0)
		mound_root.add_child(curb_mi)
		var dome := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 3.25
		sm.height = 3.1
		sm.radial_segments = 20
		sm.rings = 10
		dome.mesh = sm
		var hedge_mat := (_al.call("get_material", "grass") as StandardMaterial3D).duplicate() as StandardMaterial3D
		hedge_mat.albedo_color = Color(0.26, 0.48, 0.22, 1.0)
		dome.material_override = hedge_mat
		dome.position = Vector3(0.0, 0.42, 0.0)
		dome.scale = Vector3(1.0, 0.56, 1.0)
		mound_root.add_child(dome)
		var mound_sb := StaticBody3D.new()
		mound_sb.collision_layer = GameConfigScript.LAYER_WORLD
		mound_sb.collision_mask = 0
		mound_sb.position = Vector3(tpos.x, 0.65, tpos.z)
		var m_cs := CollisionShape3D.new()
		var m_csh := CylinderShape3D.new()
		m_csh.radius = 3.65
		m_csh.height = 1.30
		m_cs.shape = m_csh
		mound_sb.add_child(m_cs)
		_static_root.add_child(mound_sb)

	# Sculpted summer boxwood globes & burgundy 红花继木 collar around the circular topiary mound + library entrance steps!
	# Replaces 4x 156k-tri shrub_01 instances with ultra-clean multi-surface summer botanicals!
	if _al != null and _al.has_method("get_summer_shrub_mesh"):
		var sphere_mesh: Mesh = _al.call("get_summer_shrub_mesh", "boxwood_sphere") as Mesh
		var loro_mesh: Mesh = _al.call("get_summer_shrub_mesh", "loropetalum_hedge") as Mesh
		if sphere_mesh != null:
			var s_xforms: Array[Transform3D] = [
				Transform3D(Basis.IDENTITY.scaled(Vector3(1.02, 0.94, 1.02)), Vector3(-9.5, 0.0, 121.0)),
				Transform3D(Basis.IDENTITY.scaled(Vector3(1.02, 0.94, 1.02)), Vector3(13.5, 0.0, 121.0)),
				Transform3D(Basis.IDENTITY.scaled(Vector3(0.88, 0.86, 0.88)), Vector3(-13.8, 0.0, 118.2)),
				Transform3D(Basis.IDENTITY.scaled(Vector3(0.88, 0.86, 0.88)), Vector3(17.8, 0.0, 118.2)),
			]
			var s_origins: Array[Vector3] = [
				Vector3(-9.5, 0.0, 121.0), Vector3(13.5, 0.0, 121.0),
				Vector3(-13.8, 0.0, 118.2), Vector3(17.8, 0.0, 118.2),
			]
			var s_radii := PackedFloat32Array([0.60, 0.60, 0.52, 0.52])
			var s_heights := PackedFloat32Array([0.96, 0.96, 0.86, 0.86])
			for k in range(6):
				var a: float = float(k) * (TAU / 6.0)
				var sp_k := Vector3(tpos.x + cos(a) * 2.85, 0.42, tpos.z + sin(a) * 2.85)
				s_xforms.append(Transform3D(Basis(Vector3.UP, a).scaled(Vector3(0.76, 0.72, 0.76)), sp_k))
				s_origins.append(sp_k)
				s_radii.append(0.46)
				s_heights.append(0.74)
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = sphere_mesh
			mm.instance_count = s_xforms.size()
			for i in range(s_xforms.size()):
				mm.set_instance_transform(i, s_xforms[i])
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "OldLibraryTopiaryBoxwood"
			mmi.multimesh = mm
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			mmi.visibility_range_end = 0.0
			mmi.ignore_occlusion_culling = true
			_decor_root.add_child(mmi)
			_destruction.register_batched_foliage_group("OldLibraryTopiaryBoxwood", mmi, s_origins, s_radii, s_heights, "")
		if loro_mesh != null:
			var l_xforms: Array[Transform3D] = []
			var l_origins: Array[Vector3] = []
			var l_radii := PackedFloat32Array()
			var l_heights := PackedFloat32Array()
			for k in range(6):
				var a: float = float(k) * (TAU / 6.0) + (PI / 6.0)
				var lp_k := Vector3(tpos.x + cos(a) * 3.05, 0.42, tpos.z + sin(a) * 3.05)
				l_xforms.append(Transform3D(Basis(Vector3.UP, -a).scaled(Vector3(0.68, 0.66, 0.72)), lp_k))
				l_origins.append(lp_k)
				l_radii.append(0.56)
				l_heights.append(0.68)
			var mm2 := MultiMesh.new()
			mm2.transform_format = MultiMesh.TRANSFORM_3D
			mm2.mesh = loro_mesh
			mm2.instance_count = l_xforms.size()
			for i in range(l_xforms.size()):
				mm2.set_instance_transform(i, l_xforms[i])
			var mmi2 := MultiMeshInstance3D.new()
			mmi2.name = "OldLibraryTopiaryLoropetalum"
			mmi2.multimesh = mm2
			mmi2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			mmi2.visibility_range_end = 0.0
			mmi2.ignore_occlusion_culling = true
			_decor_root.add_child(mmi2)
			_destruction.register_batched_foliage_group("OldLibraryTopiaryLoropetalum", mmi2, l_origins, l_radii, l_heights, "")


# ---------------------------------------------------------------------------
# Plinth, Multi-Floor Slabs (1F-4F) & Roofs (West/East 3F + Central 4F)
# ---------------------------------------------------------------------------
func _build_old_library_slabs_and_plinth() -> void:
	# Foundation Plinth + 1F Terrazzo floors — fine ground-supported terrazzo tile slabs (0.95m)!
	_destruction.register_floor_slab(BUILDING_ID, Vector3(2.1, BASE_Y * 0.5, 138.25), 34.2, 24.5, BASE_Y, "terrazzo", 0.95, true)
	_destruction.register_floor_slab(BUILDING_ID, Vector3(-35.4, BASE_Y * 0.5, 132.5), 40.8, 26.0, BASE_Y, "terrazzo", 0.95, true)
	_destruction.register_floor_slab(BUILDING_ID, Vector3(40.35, BASE_Y * 0.5, 132.5), 42.3, 26.0, BASE_Y, "terrazzo", 0.95, true)

	var slab_t: float = 0.28
	for f in range(1, 5):
		var fy: float = BASE_Y + float(f) * FLOOR_H
		var is_center_roof: bool = (f == 4)
		var is_wing_roof: bool = (f == 3)
		var c_mat: String = "concrete" if is_center_roof else "terrazzo"

		# PERIMETER-ONLY DESTRUCTIBLE crisp WHITE horizontal floor trim belts (zero stairwell overlap & zero floating white stripes!)
		_add_destructible_trim_belt("lib_center_hall", f, Vector3(2.1, fy, 126.0), 34.7, 0.0, "mullion_white")
		_add_destructible_trim_belt("lib_center_hall", f, Vector3(2.1, fy, 150.5), 34.7, 0.0, "mullion_white")

		# Central block slabs — 100% DESTRUCTIBLE on ALL levels, leaving 100% OPEN stairwell cutout X[-4.5..+6.5], Z[+140.0..+148.0]!
		_add_destructible_floor_slab("lib_center_hall", f, Vector3(2.1, fy - slab_t * 0.5, 133.15), 33.8, 13.7, slab_t, c_mat, 0.78)
		_add_destructible_floor_slab("lib_center_hall", f, Vector3(-9.75, fy - slab_t * 0.5, 145.0), 10.5, 10.4, slab_t, c_mat, 0.78)
		_add_destructible_floor_slab("lib_center_hall", f, Vector3(12.85, fy - slab_t * 0.5, 145.0), 12.7, 10.4, slab_t, c_mat, 0.78)
		_add_destructible_floor_slab("lib_center_hall", f, Vector3(1.0, fy - slab_t * 0.5, 149.15), 11.0, 2.3, slab_t, c_mat, 0.76)

		# Flanking 3F Wings (floors 1..3; 3F roof at f==3!) — 100% FINE-GRAINED DESTRUCTIBLE SLABS!
		if f <= 3:
			var w_mat: String = "concrete" if is_wing_roof else "terrazzo"
			_add_destructible_trim_belt("lib_west_wing", f, Vector3(-35.4, fy, 119.5), 41.2, 0.0, "mullion_white")
			_add_destructible_trim_belt("lib_west_wing", f, Vector3(-55.8, fy, 132.5), 26.4, PI * 0.5, "mullion_white")
			_add_destructible_trim_belt("lib_east_wing", f, Vector3(40.35, fy, 119.5), 42.7, 0.0, "mullion_white")
			_add_destructible_trim_belt("lib_east_wing", f, Vector3(61.5, fy, 132.5), 26.4, PI * 0.5, "mullion_white")

			_add_destructible_floor_slab("lib_west_wing", f, Vector3(-45.5, fy - slab_t * 0.5, 132.65), 20.0, 25.3, slab_t, w_mat, 0.80)
			_add_destructible_floor_slab("lib_west_wing", f, Vector3(-25.4, fy - slab_t * 0.5, 132.65), 20.2, 25.3, slab_t, w_mat, 0.80)
			_add_destructible_floor_slab("lib_east_wing", f, Vector3(30.0, fy - slab_t * 0.5, 132.65), 20.8, 25.3, slab_t, w_mat, 0.80)
			_add_destructible_floor_slab("lib_east_wing", f, Vector3(50.8, fy - slab_t * 0.5, 132.65), 20.8, 25.3, slab_t, w_mat, 0.80)

	# 4F flanking arched clerestory gallery roofs (3+3 setback arched bays — 100% destructible!)
	_add_destructible_floor_slab("lib_west_wing", 3, Vector3(-21.6, CENTER_ROOF_Y - 0.14, 136.5), 13.2, 17.5, 0.28, "concrete", 0.78)
	_add_destructible_floor_slab("lib_east_wing", 3, Vector3(25.8, CENTER_ROOF_Y - 0.14, 136.5), 13.2, 17.5, 0.28, "concrete", 0.78)

	# Roof Parapets (ALL destructible — zero floating roof skeletons!)
	var w_py: float = WING_ROOF_Y + 0.45
	var pw_p: int = _destruction.register_wall_box(BUILDING_ID, Vector3(-35.4, w_py, 119.65), Vector3(40.4, 0.90, 0.34), "mullion_white", 0.0, 0.48, 0.38)
	_destruction.register_wing_panel("lib_west_wing", pw_p, false, 3)
	var pe_p: int = _destruction.register_wall_box(BUILDING_ID, Vector3(40.35, w_py, 119.65), Vector3(41.9, 0.90, 0.34), "mullion_white", 0.0, 0.48, 0.38)
	_destruction.register_wing_panel("lib_east_wing", pe_p, false, 3)
	var pw_s: int = _destruction.register_wall_box(BUILDING_ID, Vector3(-55.65, w_py, 132.5), Vector3(26.0, 0.90, 0.34), "mullion_white", PI * 0.5, 0.58, 0.44)
	_destruction.register_wing_panel("lib_west_wing", pw_s, false, 3)
	var pe_s: int = _destruction.register_wall_box(BUILDING_ID, Vector3(61.35, w_py, 132.5), Vector3(26.0, 0.90, 0.34), "mullion_white", PI * 0.5, 0.58, 0.44)
	_destruction.register_wing_panel("lib_east_wing", pe_s, false, 3)

	var c_py: float = CENTER_ROOF_Y + 0.40
	var pc_p: int = _destruction.register_wall_box(BUILDING_ID, Vector3(2.1, c_py, 126.15), Vector3(33.8, 0.80, 0.36), "mullion_white", 0.0, 0.48, 0.38)
	_destruction.register_wing_panel("lib_center_hall", pc_p, false, 4)
	var pc_r: int = _destruction.register_wall_box(BUILDING_ID, Vector3(2.1, c_py, 150.3), Vector3(34.2, 0.80, 0.36), "mullion_white", 0.0, 0.58, 0.44)
	_destruction.register_wing_panel("lib_center_hall", pc_r, false, 4)

	# Central Stairwell Roof Pavilion (X[-4.5..+6.5], Z[+140..+148], open North onto 4F Roof — destructible!)
	_add_destructible_floor_slab("", 4, Vector3(1.0, CENTER_ROOF_Y + 3.1, 144.0), 11.4, 8.4, 0.25, "concrete", 0.78)
	_destruction.register_wall_box(BUILDING_ID, Vector3(1.0, CENTER_ROOF_Y + 1.5, 148.0), Vector3(11.4, 3.0, 0.32), "red_brick", 0.0, 0.56, 0.44)
	_destruction.register_wall_box(BUILDING_ID, Vector3(-4.55, CENTER_ROOF_Y + 1.5, 144.0), Vector3(8.2, 3.0, 0.32), "red_brick", PI * 0.5, 0.56, 0.44)
	_destruction.register_wall_box(BUILDING_ID, Vector3(6.55, CENTER_ROOF_Y + 1.5, 144.0), Vector3(8.2, 3.0, 0.32), "red_brick", PI * 0.5, 0.56, 0.44)


# ---------------------------------------------------------------------------
# 2023 Renovated Facade: Red Brick + White Pilasters + 15 ICONIC ARCHED 4F WINDOWS!
# ---------------------------------------------------------------------------
func _build_old_library_facades_and_15_arches() -> void:
	# 1. Central Block 1F-3F North Facade (Z = +126.0, X[-15.0..+19.2])
	for f in range(3):
		var fy: float = BASE_Y + float(f) * FLOOR_H
		var wall_h: float = FLOOR_H - 0.28
		var wall_cy: float = fy + wall_h * 0.5

		if f == 0:
			# 1F recessed lobby flanking open entrance X[-3.0..+4.0]
			_build_brick_pilaster_bay(Vector3(-9.0, wall_cy, 126.0), 12.0, wall_h, 0.36, 0.0, 3, "lib_center_hall", f, true)
			_build_brick_pilaster_bay(Vector3(11.6, wall_cy, 126.0), 15.2, wall_h, 0.36, 0.0, 4, "lib_center_hall", f, true)
		else:
			_build_brick_pilaster_bay(Vector3(-6.45, wall_cy, 126.0), 17.1, wall_h, 0.36, 0.0, 4, "lib_center_hall", f, false)
			_build_brick_pilaster_bay(Vector3(10.65, wall_cy, 126.0), 17.1, wall_h, 0.36, 0.0, 4, "lib_center_hall", f, false)

	# 2. Central Block 4F North Facade (Y = 12.0..15.85): 9 ICONIC SEMI-CIRCULAR ARCHED WINDOWS!
	var f4_y: float = BASE_Y + 3.0 * FLOOR_H
	var f4_h: float = FLOOR_H - 0.28
	var f4_cy: float = f4_y + f4_h * 0.5
	# Destructible red-brick 4F spandrel + upper wall with 9 arched window openings (0.42m x 0.34m fine!)
	var c_openings: Array = []
	var c_width: float = 34.2
	var c_step: float = c_width / 9.0
	for i in range(9):
		var u_mid: float = (float(i) + 0.5) * c_step
		c_openings.append(Rect2(u_mid - 1.05, 0.80, 2.10, 2.35))
		# Crisp DESTRUCTIBLE white vertical pilaster separating each arched bay!
		var pil_x: float = -15.0 + float(i) * c_step
		_destruction.register_structural_column("lib_center_hall", BUILDING_ID, "lib_arch_c_p%d" % i, Vector3(pil_x, f4_y, 125.92), 0.44, f4_h, 0.52, "mullion_white", 3, false)
	_destruction.register_structural_column("lib_center_hall", BUILDING_ID, "lib_arch_c_p9", Vector3(19.2, f4_y, 125.92), 0.44, f4_h, 0.52, "mullion_white", 3, false)
	var c_panel_id: int = _destruction.register_wall_box(BUILDING_ID, Vector3(2.1, f4_cy, 126.0), Vector3(c_width, f4_h, 0.36), "red_brick", 0.0, 0.42, 0.34, true, true, c_openings)
	_destruction.register_wing_panel("lib_center_hall", c_panel_id, false, 3)
	for i in range(9):
		var u_mid: float = (float(i) + 0.5) * c_step
		var arch_world := Vector3(-15.0 + u_mid, f4_y + 1.98, 126.0)
		_add_semi_circular_arched_window(arch_world, 2.10, 2.35, 0.44, 0.0, c_panel_id, c_openings[i] as Rect2, "lib_center_hall", 3)

	# 3. Flanking 3 + 3 Set-Back 4F Semi-Circular Arched Bays (Total = 9 + 3 + 3 = EXACT 15 ARCHES!)
	var west_arch_origin_x: float = -28.2
	var east_arch_origin_x: float = 19.2
	var flank_w: float = 13.2
	var flank_step: float = flank_w / 3.0
	for side in range(2):
		var ox: float = west_arch_origin_x if side == 0 else east_arch_origin_x
		var f_wing: String = "lib_west_wing" if side == 0 else "lib_east_wing"
		var f_openings: Array = []
		for j in range(3):
			var u_mid: float = (float(j) + 0.5) * flank_step
			f_openings.append(Rect2(u_mid - 1.05, 0.80, 2.10, 2.35))
			_destruction.register_structural_column(f_wing, BUILDING_ID, "lib_arch_s%d_p%d" % [side, j], Vector3(ox + float(j) * flank_step, f4_y, 127.72), 0.44, f4_h, 0.50, "mullion_white", 3, false)
		_destruction.register_structural_column(f_wing, BUILDING_ID, "lib_arch_s%d_p3" % side, Vector3(ox + flank_w, f4_y, 127.72), 0.44, f4_h, 0.50, "mullion_white", 3, false)
		var f_panel_id: int = _destruction.register_wall_box(BUILDING_ID, Vector3(ox + flank_w * 0.5, f4_cy, 127.8), Vector3(flank_w, f4_h, 0.36), "red_brick", 0.0, 0.42, 0.34, true, true, f_openings)
		_destruction.register_wing_panel(f_wing, f_panel_id, false, 3)
		for j in range(3):
			var u_mid: float = (float(j) + 0.5) * flank_step
			var arch_wpos := Vector3(ox + u_mid, f4_y + 1.98, 127.8)
			_add_semi_circular_arched_window(arch_wpos, 2.10, 2.35, 0.44, 0.0, f_panel_id, f_openings[j] as Rect2, f_wing, 3)

	# 4F side walls & rear wall — 100% destructible & bound to wings!
	var w4_w: int = _destruction.register_wall_box(BUILDING_ID, Vector3(-28.2, f4_cy, 136.5), Vector3(17.5, f4_h, 0.38), "red_brick", PI * 0.5, 0.58, 0.46)
	var w4_e: int = _destruction.register_wall_box(BUILDING_ID, Vector3(32.4, f4_cy, 136.5), Vector3(17.5, f4_h, 0.38), "red_brick", PI * 0.5, 0.58, 0.46)
	var w4_r: int = _destruction.register_wall_box(BUILDING_ID, Vector3(2.1, f4_cy, 150.3), Vector3(34.2, f4_h, 0.42), "red_brick", 0.0, 0.62, 0.48)
	_destruction.register_wing_panel("lib_west_wing", w4_w, false, 3)
	_destruction.register_wing_panel("lib_east_wing", w4_e, false, 3)
	_destruction.register_wing_panel("lib_center_hall", w4_r, false, 3)

	# 4. West & East 3F Wing North Facades (Z = +119.5, stepping forward toward Guo Moruo Plaza!) — FINE 0.42m x 0.34m!
	for f in range(3):
		var fy: float = BASE_Y + float(f) * FLOOR_H
		var wall_h: float = FLOOR_H - 0.28
		var wall_cy: float = fy + wall_h * 0.5
		var is_gnd: bool = (f == 0)

		# West Wing North Facade: X[-55.8..-15.0] (split into 2 crisp bays, bound to lib_west_wing!)
		_build_brick_pilaster_bay(Vector3(-45.6, wall_cy, 119.5), 20.4, wall_h, 0.36, 0.0, 5, "lib_west_wing", f, is_gnd)
		_build_brick_pilaster_bay(Vector3(-25.2, wall_cy, 119.5), 20.4, wall_h, 0.36, 0.0, 5, "lib_west_wing", f, is_gnd)
		var lw_ret: int = _destruction.register_wall_box(BUILDING_ID, Vector3(-15.0, wall_cy, 122.75), Vector3(6.5, wall_h, 0.38), "red_brick", PI * 0.5, 0.48, 0.38)
		_destruction.register_wing_panel("lib_west_wing", lw_ret, is_gnd, f)

		# East Wing North Facade: X[+19.2..+61.5] (split into 2 crisp bays, bound to lib_east_wing!)
		_build_brick_pilaster_bay(Vector3(29.75, wall_cy, 119.5), 21.1, wall_h, 0.36, 0.0, 5, "lib_east_wing", f, is_gnd)
		_build_brick_pilaster_bay(Vector3(50.9, wall_cy, 119.5), 21.2, wall_h, 0.36, 0.0, 5, "lib_east_wing", f, is_gnd)
		var le_ret: int = _destruction.register_wall_box(BUILDING_ID, Vector3(19.2, wall_cy, 122.75), Vector3(6.5, wall_h, 0.38), "red_brick", PI * 0.5, 0.48, 0.38)
		_destruction.register_wing_panel("lib_east_wing", le_ret, is_gnd, f)

		# Outer West/East/South perimeter walls of Old Library wings — 100% DESTRUCTIBLE & wing-bound!
		var lw_out: int = _destruction.register_wall_box(BUILDING_ID, Vector3(-55.8, wall_cy, 132.5), Vector3(26.0, wall_h, 0.42), "red_brick", PI * 0.5, 0.60, 0.46)
		var le_out: int = _destruction.register_wall_box(BUILDING_ID, Vector3(61.5, wall_cy, 132.5), Vector3(26.0, wall_h, 0.42), "red_brick", PI * 0.5, 0.60, 0.46)
		var lw_bak: int = _destruction.register_wall_box(BUILDING_ID, Vector3(-35.4, wall_cy, 145.5), Vector3(40.8, wall_h, 0.42), "red_brick", 0.0, 0.64, 0.48)
		var le_bak: int = _destruction.register_wall_box(BUILDING_ID, Vector3(40.35, wall_cy, 145.5), Vector3(42.3, wall_h, 0.42), "red_brick", 0.0, 0.64, 0.48)
		var lc_bak: int = _destruction.register_wall_box(BUILDING_ID, Vector3(2.1, wall_cy, 150.5), Vector3(34.2, wall_h, 0.42), "red_brick", 0.0, 0.64, 0.48)
		_destruction.register_wing_panel("lib_west_wing", lw_out, is_gnd, f)
		_destruction.register_wing_panel("lib_west_wing", lw_bak, is_gnd, f)
		_destruction.register_wing_panel("lib_east_wing", le_out, is_gnd, f)
		_destruction.register_wing_panel("lib_east_wing", le_bak, is_gnd, f)
		_destruction.register_wing_panel("lib_center_hall", lc_bak, is_gnd, f)


## Builds a fine-grained 0.42m x 0.34m destructible terracotta red-brick bay with crisp white vertical pilasters & shatterable rectangular windows!
func _build_brick_pilaster_bay(
	center: Vector3,
	width: float,
	height: float,
	thickness: float,
	yaw_rad: float,
	win_count: int,
	wing_id: String = "",
	floor_idx: int = 0,
	is_ground_support: bool = false
) -> void:
	var b := Basis(Vector3.UP, yaw_rad)
	var origin := center - b * Vector3(width * 0.5, height * 0.5, 0.0)
	var openings: Array = []
	var win_w: float = 1.90
	var win_h: float = 2.05
	var sill_y: float = 0.88

	if win_count > 0:
		var step: float = width / float(win_count)
		for i in range(win_count):
			var u_mid: float = (float(i) + 0.5) * step
			openings.append(Rect2(u_mid - win_w * 0.5, sill_y, win_w, win_h))

	var panel_id: int = _destruction.register_wall_panel(
		BUILDING_ID,
		origin,
		b,
		width,
		height,
		thickness,
		"red_brick",
		0.42,
		0.34,
		false,
		true,
		true,
		openings
	)
	if wing_id != "":
		_destruction.register_wing_panel(wing_id, panel_id, is_ground_support, floor_idx)

	if win_count > 0:
		var step: float = width / float(win_count)
		for i in range(win_count):
			var u_mid: float = (float(i) + 0.5) * step
			var wpos := origin + b * Vector3(u_mid, sill_y + win_h * 0.5, 0.0)
			# Destructible white window frame bound to wall panel so craters NEVER leave floating frames!
			_add_rect_white_window_frame(wpos, win_w, win_h, thickness + 0.05, yaw_rad, panel_id, openings[i] as Rect2, wing_id, floor_idx)

			# Crisp DESTRUCTIBLE white vertical pilaster + sculpted classical stone capital between windows!
			var pil_base := origin + b * Vector3(float(i) * step, 0.0, -0.06)
			_destruction.register_structural_column(wing_id, BUILDING_ID, "%s_f%d_p%d" % [wing_id, floor_idx, i], pil_base, 0.42, height, thickness + 0.16, "mullion_white", floor_idx, is_ground_support, yaw_rad)
			var cap_mi := _add_decor_box_rotated(pil_base + Vector3(0.0, height - 0.10, 0.0), Vector3(0.58, 0.16, thickness + 0.24), yaw_rad, "mullion_white")
			if wing_id != "":
				_destruction.register_wing_static_node(wing_id, cap_mi, null, floor_idx)

		var end_pil_base := origin + b * Vector3(width, 0.0, -0.06)
		_destruction.register_structural_column(wing_id, BUILDING_ID, "%s_f%d_pend" % [wing_id, floor_idx], end_pil_base, 0.42, height, thickness + 0.16, "mullion_white", floor_idx, is_ground_support, yaw_rad)
		var end_cap := _add_decor_box_rotated(end_pil_base + Vector3(0.0, height - 0.10, 0.0), Vector3(0.58, 0.16, thickness + 0.24), yaw_rad, "mullion_white")
		if wing_id != "":
			_destruction.register_wing_static_node(wing_id, end_cap, null, floor_idx)
		var g_pid: int = _destruction.register_window_glass_batch(BUILDING_ID, origin, b, width, height, openings, "glass_window", 0.42, 0.38)
		if wing_id != "":
			_destruction.register_wing_panel(wing_id, g_pid, false, floor_idx)


func _add_rect_white_window_frame(
	center: Vector3,
	w: float,
	h: float,
	d: float,
	yaw_rad: float,
	support_panel_id: int = -1,
	support_rect: Rect2 = Rect2(),
	wing_id: String = "",
	floor_idx: int = 0
) -> void:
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
	if not _queued_rect_win_batches.has(bkey):
		_queued_rect_win_batches[bkey] = {"w": w, "h": h, "d": d, "items": [] as Array[Dictionary]}
	var items: Array = (_queued_rect_win_batches[bkey] as Dictionary)["items"]
	items.append({"body": body, "xform": Transform3D(Basis(Vector3.UP, yaw_rad), center)})


## Builds one of the 15 iconic semi-circular arched 4th-floor Old Library windows with curved white architrave & shatterable glass!
func _add_semi_circular_arched_window(
	center: Vector3,
	w: float,
	h: float,
	d: float,
	yaw_rad: float,
	support_panel_id: int = -1,
	support_rect: Rect2 = Rect2(),
	wing_id: String = "",
	floor_idx: int = 3
) -> void:
	var radius: float = w * 0.5
	var rect_h: float = h - radius

	# Shatterable dark glass panel filling the arched bay
	var g_pid: int = _destruction.register_wall_box(BUILDING_ID, center, Vector3(w - 0.14, h - 0.14, 0.08), "glass_window", yaw_rad, 0.44, 0.42)
	if wing_id != "":
		_destruction.register_wing_panel(wing_id, g_pid, false, floor_idx)

	var body := StaticBody3D.new()
	body.collision_mask = 0
	body.position = center
	body.rotation.y = yaw_rad
	_add_collider_box(body, Vector3(0.0, -h * 0.5, 0.0), Vector3(w + 0.18, 0.14, d))
	_add_collider_box(body, Vector3(0.0, h * 0.45, 0.0), Vector3(w * 0.85, 0.14, d))
	_add_collider_box(body, Vector3(-radius, -h * 0.5 + rect_h * 0.5, 0.0), Vector3(0.12, rect_h, d))
	_add_collider_box(body, Vector3(radius, -h * 0.5 + rect_h * 0.5, 0.0), Vector3(0.12, rect_h, d))
	_static_root.add_child(body)

	_destruction.register_destructible_prop(
		BUILDING_ID,
		body,
		null,
		38.0,
		"mullion_white",
		Vector3(w * 0.52, h * 0.48, d),
		36.0,
		support_panel_id,
		support_rect
	)
	if wing_id != "":
		_destruction.register_wing_prop(wing_id, body, floor_idx, false, 0)

	var bkey := "%.3f_%.3f_%.3f" % [w, h, d]
	if not _queued_arch_win_batches.has(bkey):
		_queued_arch_win_batches[bkey] = {"w": w, "h": h, "d": d, "items": [] as Array[Dictionary]}
	var items: Array = (_queued_arch_win_batches[bkey] as Dictionary)["items"]
	items.append({"body": body, "xform": Transform3D(Basis(Vector3.UP, yaw_rad), center)})


func _flush_batched_library_props() -> void:
	var bar: float = 0.09
	var r_idx: int = 0
	for bkey in _queued_rect_win_batches.keys():
		var spec: Dictionary = _queued_rect_win_batches[bkey]
		var w: float = float(spec["w"])
		var h: float = float(spec["h"])
		var d: float = float(spec["d"])
		var items: Array = spec["items"]
		if items.is_empty():
			continue
		var parts: Array = [
			{"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, h * 0.5, 0.0)), "size": Vector3(w + 0.14, bar * 1.3, d)},
			{"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, -h * 0.5, 0.0)), "size": Vector3(w + 0.18, bar * 1.5, d + 0.06)},
			{"xform": Transform3D(Basis.IDENTITY, Vector3(-w * 0.5, 0.0, 0.0)), "size": Vector3(bar, h, d)},
			{"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 0.0)), "size": Vector3(bar * 0.7, h, d * 0.8)},
			{"xform": Transform3D(Basis.IDENTITY, Vector3(w * 0.5, 0.0, 0.0)), "size": Vector3(bar, h, d)},
			{"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, h * 0.18, 0.0)), "size": Vector3(w, bar * 0.7, d * 0.8)},
		]
		var mesh: ArrayMesh = DestructionSystemScript.build_merged_box_array_mesh({"mullion_white": parts}, _al)
		var xforms: Array[Transform3D] = []
		xforms.resize(items.size())
		for i in range(items.size()):
			xforms[i] = items[i]["xform"] as Transform3D
		var mmi: MultiMeshInstance3D = DestructionSystemScript.create_batched_prop_mmi("OldLibRectWinFrames_%d" % r_idx, mesh, xforms, _decor_root, true, 2.5)
		if mmi != null:
			for i in range(items.size()):
				_destruction.bind_prop_multimesh(items[i]["body"] as StaticBody3D, mmi, i, xforms[i])
		r_idx += 1
	_queued_rect_win_batches.clear()

	var a_idx: int = 0
	for bkey in _queued_arch_win_batches.keys():
		var spec: Dictionary = _queued_arch_win_batches[bkey]
		var w: float = float(spec["w"])
		var h: float = float(spec["h"])
		var d: float = float(spec["d"])
		var items: Array = spec["items"]
		if items.is_empty():
			continue
		var radius: float = w * 0.5
		var rect_h: float = h - radius
		var arch_cy: float = -h * 0.5 + rect_h
		var parts: Array = [
			{"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, -h * 0.5, 0.0)), "size": Vector3(w + 0.22, 0.14, d + 0.08)},
			{"xform": Transform3D(Basis.IDENTITY, Vector3(-radius, -h * 0.5 + rect_h * 0.5, 0.0)), "size": Vector3(0.11, rect_h, d)},
			{"xform": Transform3D(Basis.IDENTITY, Vector3(radius, -h * 0.5 + rect_h * 0.5, 0.0)), "size": Vector3(0.11, rect_h, d)},
			{"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, arch_cy, 0.0)), "size": Vector3(w, 0.08, d * 0.82)},
			{"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, -h * 0.5 + (rect_h + radius * 0.85) * 0.5, 0.0)), "size": Vector3(0.07, rect_h + radius * 0.85, d * 0.82)},
			{"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, arch_cy + radius + 0.04, -0.04)), "size": Vector3(0.24, 0.34, d + 0.16)},
			{"xform": Transform3D(Basis.IDENTITY, Vector3(-radius - 0.04, arch_cy, 0.0)), "size": Vector3(0.24, 0.12, d + 0.10)},
			{"xform": Transform3D(Basis.IDENTITY, Vector3(radius + 0.04, arch_cy, 0.0)), "size": Vector3(0.24, 0.12, d + 0.10)},
		]
		var segs: int = 8
		for s in range(segs):
			var a0: float = PI * float(s) / float(segs)
			var a1: float = PI * float(s + 1) / float(segs)
			var am: float = (a0 + a1) * 0.5
			var seg_len: float = 2.0 * radius * sin(PI / (2.0 * float(segs))) + 0.06
			var lx: float = cos(am) * radius
			var ly: float = arch_cy + sin(am) * radius
			parts.append({"xform": Transform3D(Basis(Vector3.FORWARD, am - PI * 0.5), Vector3(lx, ly, 0.0)), "size": Vector3(seg_len, 0.14, d + 0.05)})
		var mesh: ArrayMesh = DestructionSystemScript.build_merged_box_array_mesh({"mullion_white": parts}, _al)
		var xforms: Array[Transform3D] = []
		xforms.resize(items.size())
		for i in range(items.size()):
			xforms[i] = items[i]["xform"] as Transform3D
		var mmi: MultiMeshInstance3D = DestructionSystemScript.create_batched_prop_mmi("OldLibArchWinFrames_%d" % a_idx, mesh, xforms, _decor_root, true, 2.5)
		if mmi != null:
			for i in range(items.size()):
				_destruction.bind_prop_multimesh(items[i]["body"] as StaticBody3D, mmi, i, xforms[i])
		a_idx += 1
	_queued_arch_win_batches.clear()


# ---------------------------------------------------------------------------
# Entrance Canopy ("图 书 馆" Golden Guo Moruo Calligraphy) & Central Stairs
# ---------------------------------------------------------------------------
func _build_old_library_entrance_and_stairs() -> void:
	# Entrance stone apron, smooth step ramp & destructible entrance canopy (X=+0.5, Z=+122..+126)
	_add_stair_ramp(Vector3(0.5, 0.0, 123.5), Vector3(0.5, BASE_Y, 126.0), 8.2)
	_add_destructible_floor_slab("lib_center_hall", 1, Vector3(0.5, BASE_Y + 3.65, 123.8), 13.2, 4.4, 0.42, "concrete", 0.68)

	# Sleek square support piers for entrance canopy (DESTRUCTIBLE structural columns bound to lib_center_hall!)
	_destruction.register_structural_column("lib_center_hall", BUILDING_ID, "lib_canopy_w", Vector3(-5.4, BASE_Y, 122.0), 0.46, 3.6, 0.46, "concrete", 0, true)
	_destruction.register_structural_column("lib_center_hall", BUILDING_ID, "lib_canopy_e", Vector3(6.4, BASE_Y, 122.0), 0.46, 3.6, 0.46, "concrete", 0, true)

	# Central Double-Return Terrazzo Staircase (X[-4.5..+6.5], Z[+140..+148], 1F -> 2F -> 3F -> 4F -> Roof!)
	for f in range(4):
		var y0: float = BASE_Y + float(f) * FLOOR_H
		var y_mid: float = y0 + FLOOR_H * 0.5
		var y1: float = y0 + FLOOR_H

		# Mid-landing on South side of stair shaft (Z = +146.8)
		_add_static_box(Vector3(1.0, y_mid - 0.12, 146.8), Vector3(10.8, 0.24, 2.4), "terrazzo", true)
		# Lower flight (West side X = -1.6): North->South (Z = 140.0 -> 145.6, flush with landing!)
		_build_stair_flight(Vector3(-1.6, y0, 140.0), Vector3(-1.6, y_mid, 145.6), 3.4)
		# Upper flight (East side X = +3.6): South->North (Z = 145.6 -> 140.0, flush with upper landing!)
		_build_stair_flight(Vector3(3.6, y_mid, 145.6), Vector3(3.6, y1, 140.0), 3.4)


func _build_stair_flight(p_start: Vector3, p_end: Vector3, width: float) -> void:
	_destruction.register_destructible_stair_flight(
		BUILDING_ID,
		p_start,
		p_end,
		width,
		10,
		"terrazzo",
		_decor_root,
		_static_root,
		false,
		false,
		2,
		1.70,
		0.0,
		false
	)


# ---------------------------------------------------------------------------
# Enterable Reading Halls (Poly Haven wooden_bookshelf_worn Stacks + Study Desks)
# ---------------------------------------------------------------------------
func _build_old_library_interiors() -> void:
	# Fine-grained destructible interior reading-hall partitions on 1F & 2F
	for f in range(2):
		var fy: float = BASE_Y + float(f) * FLOOR_H
		var wh: float = FLOOR_H - 0.28
		var wy: float = fy + wh * 0.5
		var lw_part: int = _destruction.register_wall_box(BUILDING_ID, Vector3(-15.0, wy, 134.5), Vector3(13.0, wh, 0.24), "plaster_cream", PI * 0.5, 0.42, 0.34, true, true, [Rect2(4.5, 0.0, 3.2, 2.7)])
		var le_part: int = _destruction.register_wall_box(BUILDING_ID, Vector3(19.2, wy, 134.5), Vector3(13.0, wh, 0.24), "plaster_cream", PI * 0.5, 0.42, 0.34, true, true, [Rect2(4.5, 0.0, 3.2, 2.7)])
		_destruction.register_wing_panel("lib_west_wing", lw_part, false, f)
		_destruction.register_wing_panel("lib_east_wing", le_part, false, f)

	# Furnish 1F & 2F Reading Halls with photoscanned Poly Haven wooden_bookshelf_worn rows & reading desks (bound to wings!)
	for f in range(2):
		var fy: float = BASE_Y + float(f) * FLOOR_H
		# West Reading Hall stacks (X[-46..-24], Z[+125..+140])
		for col in range(3):
			for row in range(2):
				var bx: float = -44.0 + float(col) * 7.5
				var bz: float = 126.5 + float(row) * 7.2
				_place_bookshelf(Vector3(bx, fy, bz), 0.0, "lib_west_wing", f)
				_place_bookshelf(Vector3(bx + 1.4, fy, bz), PI, "lib_west_wing", f)
		# East Reading Hall stacks (X[+26..+50], Z[+125..+140])
		for col in range(3):
			for row in range(2):
				var bx: float = 28.0 + float(col) * 7.5
				var bz: float = 126.5 + float(row) * 7.2
				_place_bookshelf(Vector3(bx, fy, bz), 0.0, "lib_east_wing", f)
				_place_bookshelf(Vector3(bx + 1.4, fy, bz), PI, "lib_east_wing", f)
		# Central study tables & chairs in atrium (launchable + wing-bound!)
		for sx in [-8.5, 9.5]:
			for sz in [131.0, 135.5]:
				var d_pos := Vector3(sx, fy, sz)
				var desk: Node3D = _al.call("instantiate_scene", "school_desk")
				if desk != null:
					desk.position = d_pos
					_decor_root.add_child(desk)
					var d_body := _create_prop_body(d_pos + Vector3(0.0, 0.42, 0.0), Vector3(1.15, 0.84, 0.72), 0.0)
					_destruction.register_launchable_prop(BUILDING_ID, d_body, desk, 20.0, "wood", Vector3(1.15, 0.84, 0.72), 20.0, Vector3(0.0, 0.42, 0.0), "wood")
					_destruction.register_wing_prop("lib_center_hall", d_body, f, false, 0)
				var c_pos := Vector3(sx, fy, sz - 0.5)
				var chair: Node3D = _al.call("instantiate_scene", "school_chair")
				if chair != null:
					chair.position = c_pos
					_decor_root.add_child(chair)
					var c_body := _create_prop_body(c_pos + Vector3(0.0, 0.44, 0.0), Vector3(0.56, 0.88, 0.56), 0.0)
					_destruction.register_launchable_prop(BUILDING_ID, c_body, chair, 14.0, "wood", Vector3(0.56, 0.88, 0.56), 12.0, Vector3(0.0, 0.44, 0.0), "wood")
					_destruction.register_wing_prop("lib_center_hall", c_body, f, false, 0)

	# 4F Arched Gallery Reading Hall desks (launchable + bound to lib_center_hall floor 3!)
	var f4_y: float = BASE_Y + 3.0 * FLOOR_H
	for sx in [-9.0, 0.5, 10.5]:
		var d4_pos := Vector3(sx, f4_y, 132.0)
		var desk: Node3D = _al.call("instantiate_scene", "school_desk")
		if desk != null:
			desk.position = d4_pos
			_decor_root.add_child(desk)
			var d4_body := _create_prop_body(d4_pos + Vector3(0.0, 0.42, 0.0), Vector3(1.15, 0.84, 0.72), 0.0)
			_destruction.register_launchable_prop(BUILDING_ID, d4_body, desk, 20.0, "wood", Vector3(1.15, 0.84, 0.72), 20.0, Vector3(0.0, 0.42, 0.0), "wood")
			_destruction.register_wing_prop("lib_center_hall", d4_body, 3, false, 0)

	# Interior lobby circulation desk & sign
	_add_wing_box("lib_center_hall", 0, Vector3(0.5, BASE_Y + 0.55, 134.5), Vector3(6.2, 1.1, 1.2), "wood", true)
	var hall_sign: Node3D = _al.call("create_sign_node", "东区老图书馆 · 总服务台", "中文书库 / 阅览厅", Vector2(3.8, 0.8), Color(0.14, 0.24, 0.42), Color(0.96, 0.90, 0.65))
	hall_sign.position = Vector3(0.5, BASE_Y + 2.8, 134.5)
	hall_sign.rotation.y = PI
	_decor_root.add_child(hall_sign)
	_destruction.register_wing_static_node("lib_center_hall", hall_sign, null, 0)


func _place_bookshelf(pos: Vector3, yaw: float, wing_id: String = "", floor_idx: int = 0) -> void:
	var bs: Node3D = _al.call("instantiate_scene", "bookshelf")
	if bs != null:
		bs.position = pos
		bs.rotation.y = yaw
		_decor_root.add_child(bs)
	# Destructible bookshelf prop (wood debris on blast!) + wing-bound
	var sb := StaticBody3D.new()
	sb.collision_mask = 0
	sb.position = pos + Vector3(0.0, 1.02, 0.0)
	sb.rotation.y = yaw
	var cs := CollisionShape3D.new()
	var bsh := BoxShape3D.new()
	bsh.size = Vector3(1.15, 2.04, 0.46)
	cs.shape = bsh
	sb.add_child(cs)
	_static_root.add_child(sb)
	if bs != null:
		_destruction.register_destructible_prop(BUILDING_ID, sb, bs, 42.0, "wood", Vector3(1.15, 1.85, 0.46), 45.0)
	if wing_id != "":
		_destruction.register_wing_prop(wing_id, sb, floor_idx, false, 0)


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
# Rear Skyline Crown: Museum-Grade 6F 东区图书馆新馆 (imported from williamjoe-hub/USTC v6.0.0!)
# Snapped to exact aligned coordinates pos=(4.0, 0.0, 167.7), rot_y=-0.43°!
# ---------------------------------------------------------------------------
func _build_new_library_crown() -> void:
	var nl: Node3D = _al.call("instantiate_scene", "ustc_new_library") if _al != null else null
	if nl != null:
		nl.name = "USTCNewLibrary6FCrown"
		nl.position = Vector3(4.0, 0.0, 167.7)
		nl.rotation.y = deg_to_rad(-0.43)
		_optimize_foliage_node(nl, 360.0) # Distant >150m skyline vista: shadows off for silky RTX 5060 FPS!
		_decor_root.add_child(nl)
		# Clean solid backstop box collider behind Old Library so nothing falls through
		var sb := StaticBody3D.new()
		sb.collision_layer = GameConfigScript.LAYER_WORLD
		sb.collision_mask = 0
		sb.position = Vector3(4.0, 13.5, 169.5)
		var cs := CollisionShape3D.new()
		var bsh := BoxShape3D.new()
		bsh.size = Vector3(122.0, 27.0, 36.0)
		cs.shape = bsh
		sb.add_child(cs)
		_static_root.add_child(sb)
		_destruction.register_reactive_building(sb, "USTCNewLibrary6FCrown", AABB(Vector3(-57.0, 0.0, 151.5), Vector3(122.0, 27.0, 36.0)), "red_brick", nl, 360.0)
		return

	# Fallback procedural silhouette only if scene missing
	_add_static_box(Vector3(0.5, 12.0, 169.0), Vector3(120.0, 24.0, 32.0), "concrete", true)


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


func _add_destructible_trim_belt(wing_id: String, floor_idx: int, center: Vector3, width: float, yaw_rad: float, mat_key: String) -> void:
	var pid: int = _destruction.register_wall_box(BUILDING_ID, center, Vector3(width, 0.34, 0.50), mat_key, yaw_rad, 0.48, 0.34, false, true)
	if pid >= 0:
		_destruction.set_panel_block_hp(pid, 50.0)
		if wing_id != "":
			_destruction.register_wing_panel(wing_id, pid, false, floor_idx)


func _add_wing_box(wing_id: String, floor_idx: int, center: Vector3, size: Vector3, mat_key: String, with_collider: bool) -> void:
	_add_wing_box_rotated(wing_id, floor_idx, center, size, 0.0, mat_key, with_collider)


func _add_wing_box_rotated(wing_id: String, floor_idx: int, center: Vector3, size: Vector3, yaw_rad: float, mat_key: String, with_collider: bool) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _al.call("get_material", mat_key)
	mi.position = center
	mi.rotation.y = yaw_rad
	_static_root.add_child(mi)

	var sb: StaticBody3D = null
	if with_collider:
		sb = StaticBody3D.new()
		sb.collision_mask = 0
		sb.position = center
		sb.rotation.y = yaw_rad
		var cs := CollisionShape3D.new()
		var bsh := BoxShape3D.new()
		bsh.size = size
		cs.shape = bsh
		sb.add_child(cs)
		_static_root.add_child(sb)
		_destruction.register_destructible_prop(BUILDING_ID, sb, mi, clampf(maxf(size.x, maxf(size.y, size.z)) * 12.0, 48.0, 96.0), mat_key, Vector3(minf(size.x, 1.0), minf(size.y, 0.9), minf(size.z, 1.0)), 52.0)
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
	var ceil_size := Vector3(maxf(0.2, size.x - 0.08), 0.035, maxf(0.2, size.z - 0.08))
	var ceil_center := Vector3(center.x, center.y - size.y * 0.5 - 0.018, center.z)
	_add_decor_box_rotated(ceil_center, ceil_size, 0.0, "plaster_cream")


func _optimize_foliage_node(node: Node, max_dist: float) -> void:
	if node is GeometryInstance3D:
		var gi := node as GeometryInstance3D
		gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		gi.visibility_range_end = max_dist
	for ch in node.get_children():
		_optimize_foliage_node(ch, max_dist)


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
			var hp_est: float = clampf(maxf(size.x, maxf(size.y, size.z)) * 10.0, 56.0, 115.0)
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


func _add_static_cylinder(center: Vector3, radius: float, height: float, mat_key: String) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = 24
	mi.mesh = cm
	mi.material_override = _al.call("get_material", mat_key)
	mi.position = center
	_static_root.add_child(mi)

	var sb := StaticBody3D.new()
	sb.collision_mask = 0
	sb.position = center
	var cs := CollisionShape3D.new()
	var csh := CylinderShape3D.new()
	csh.radius = radius
	csh.height = height
	cs.shape = csh
	sb.add_child(cs)
	_static_root.add_child(sb)
	if _destruction != null:
		var hp_est: float = clampf(maxf(radius * 2.0, height) * 10.0, 48.0, 105.0)
		_destruction.register_destructible_prop(BUILDING_ID, sb, mi, hp_est, mat_key, Vector3(minf(radius * 1.4, 1.0), minf(height, 0.9), minf(radius * 1.4, 1.0)), 58.0)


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

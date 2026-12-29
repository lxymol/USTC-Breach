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


# ---------------------------------------------------------------------------
# Entrance Forecourt (DestructibleGround owns the granite surface!) & Circular Topiary Mound
# ---------------------------------------------------------------------------
func _build_forecourt_and_topiary() -> void:
	# Circular trimmed green topiary mound at (+0.5, 0, +112.0), R = 3.5m
	var tpos := Vector3(0.5, 0.0, 112.0)
	_add_static_cylinder(Vector3(tpos.x, 0.22, tpos.z), 3.65, 0.44, "granite_maroon")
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
	dome.position = Vector3(tpos.x, 0.42, tpos.z)
	dome.scale = Vector3(1.0, 0.56, 1.0)
	_decor_root.add_child(dome)

	# Accent shrubs hugging the circular topiary rim (4 lean non-shadow-casting clusters to save 5M+ CSM tris!)
	for k in range(4):
		var a: float = float(k) * (TAU / 4.0) + 0.4
		var shrub: Node3D = _al.call("instantiate_scene", "shrub")
		if shrub != null:
			shrub.position = Vector3(tpos.x + cos(a) * 2.75, 0.42, tpos.z + sin(a) * 2.75)
			shrub.rotation.y = -a + PI * 0.5
			shrub.scale = Vector3(1.35, 1.35, 2.6)
			_optimize_foliage_node(shrub, 95.0)
			_decor_root.add_child(shrub)


# ---------------------------------------------------------------------------
# Plinth, Multi-Floor Slabs (1F-4F) & Roofs (West/East 3F + Central 4F)
# ---------------------------------------------------------------------------
func _build_old_library_slabs_and_plinth() -> void:
	# Foundation Plinth: Central block X[-15.0..+19.2], Z[+126.0..+150.5] + Wings X[-55.8..-15.0] & [+19.2..+61.5], Z[+119.5..+145.5]
	_add_static_box(Vector3(2.1, BASE_Y * 0.5, 138.25), Vector3(34.2, BASE_Y, 24.5), "concrete", true)
	_add_static_box(Vector3(-35.4, BASE_Y * 0.5, 132.5), Vector3(40.8, BASE_Y, 26.0), "concrete", true)
	_add_static_box(Vector3(40.35, BASE_Y * 0.5, 132.5), Vector3(42.3, BASE_Y, 26.0), "concrete", true)

	# 1F Terrazzo floors
	_add_static_box(Vector3(2.1, BASE_Y + 0.02, 138.25), Vector3(33.4, 0.05, 23.7), "terrazzo", false)
	_add_static_box(Vector3(-35.4, BASE_Y + 0.02, 132.5), Vector3(40.0, 0.05, 25.2), "terrazzo", false)
	_add_static_box(Vector3(40.35, BASE_Y + 0.02, 132.5), Vector3(41.5, 0.05, 25.2), "terrazzo", false)

	var slab_t: float = 0.28
	for f in range(1, 5):
		var fy: float = BASE_Y + float(f) * FLOOR_H
		var is_center_roof: bool = (f == 4)
		var is_wing_roof: bool = (f == 3)
		var c_mat: String = "concrete" if is_center_roof else "terrazzo"

		# PERIMETER-ONLY DESTRUCTIBLE crisp WHITE horizontal floor trim belts (zero stairwell overlap & zero floating white stripes!)
		_add_destructible_trim_belt("lib_center_hall", f, Vector3(2.1, fy, 126.0), 34.7, 0.0, "mullion_white")
		_add_destructible_trim_belt("lib_center_hall", f, Vector3(2.1, fy, 150.5), 34.7, 0.0, "mullion_white")

		# Central block slabs leaving 100% OPEN stairwell cutout at X[-4.5..+6.5], Z[+140.0..+148.0] (with destructible North plaza edge!)
		if not is_center_roof:
			var ch_edge: int = _destruction.register_floor_slab(BUILDING_ID, Vector3(2.1, fy - slab_t * 0.5, 127.4), 33.4, 2.2, slab_t, "terrazzo", 0.56)
			_destruction.register_wing_panel("lib_center_hall", ch_edge, false, f)
			_add_wing_slab_with_ceiling("lib_center_hall", f, Vector3(2.1, fy - slab_t * 0.5, 134.25), Vector3(33.8, slab_t, 11.5), c_mat, true)
		else:
			_add_wing_slab_with_ceiling("lib_center_hall", f, Vector3(2.1, fy - slab_t * 0.5, 133.15), Vector3(33.8, slab_t, 13.7), c_mat, true)
		_add_wing_slab_with_ceiling("lib_center_hall", f, Vector3(-9.75, fy - slab_t * 0.5, 145.0), Vector3(10.5, slab_t, 10.4), c_mat, true)
		_add_wing_slab_with_ceiling("lib_center_hall", f, Vector3(12.85, fy - slab_t * 0.5, 145.0), Vector3(12.7, slab_t, 10.4), c_mat, true)
		_add_wing_slab_with_ceiling("lib_center_hall", f, Vector3(1.0, fy - slab_t * 0.5, 149.15), Vector3(11.0, slab_t, 2.3), c_mat, true)

		# Flanking 3F Wings (floors 1..3; 3F roof at f==3!)
		if f <= 3:
			var w_mat: String = "concrete" if is_wing_roof else "terrazzo"
			_add_destructible_trim_belt("lib_west_wing", f, Vector3(-35.4, fy, 119.5), 41.2, 0.0, "mullion_white")
			_add_destructible_trim_belt("lib_west_wing", f, Vector3(-55.8, fy, 132.5), 26.4, PI * 0.5, "mullion_white")
			_add_destructible_trim_belt("lib_east_wing", f, Vector3(40.35, fy, 119.5), 42.7, 0.0, "mullion_white")
			_add_destructible_trim_belt("lib_east_wing", f, Vector3(61.5, fy, 132.5), 26.4, PI * 0.5, "mullion_white")

			# On 2F (f==1), include fine-grained destructible reading-hall floor spans & front plaza edges!
			if f == 1:
				_add_wing_slab_with_ceiling("lib_west_wing", f, Vector3(-47.4, fy - slab_t * 0.5, 133.6), Vector3(16.4, slab_t, 23.4), w_mat, true)
				_add_wing_slab_with_ceiling("lib_west_wing", f, Vector3(-27.0, fy - slab_t * 0.5, 139.0), Vector3(24.0, slab_t, 12.6), w_mat, true)
				var lw_slab: int = _destruction.register_floor_slab(BUILDING_ID, Vector3(-27.0, fy - slab_t * 0.5, 126.2), 16.0, 12.6, slab_t, "terrazzo", 0.58)
				_destruction.register_wing_panel("lib_west_wing", lw_slab, false, f)
				var lw_edge: int = _destruction.register_floor_slab(BUILDING_ID, Vector3(-47.4, fy - slab_t * 0.5, 120.9), 16.4, 2.2, slab_t, "terrazzo", 0.56)
				_destruction.register_wing_panel("lib_west_wing", lw_edge, false, f)
				_add_wing_slab_with_ceiling("lib_west_wing", f, Vector3(-17.0, fy - slab_t * 0.5, 126.2), Vector3(4.0, slab_t, 12.6), w_mat, true)

				_add_wing_slab_with_ceiling("lib_east_wing", f, Vector3(52.5, fy - slab_t * 0.5, 133.6), Vector3(17.6, slab_t, 23.4), w_mat, true)
				_add_wing_slab_with_ceiling("lib_east_wing", f, Vector3(31.35, fy - slab_t * 0.5, 139.0), Vector3(24.3, slab_t, 12.6), w_mat, true)
				var le_slab: int = _destruction.register_floor_slab(BUILDING_ID, Vector3(31.35, fy - slab_t * 0.5, 126.2), 16.0, 12.6, slab_t, "terrazzo", 0.58)
				_destruction.register_wing_panel("lib_east_wing", le_slab, false, f)
				var le_edge: int = _destruction.register_floor_slab(BUILDING_ID, Vector3(52.5, fy - slab_t * 0.5, 120.9), 17.6, 2.2, slab_t, "terrazzo", 0.56)
				_destruction.register_wing_panel("lib_east_wing", le_edge, false, f)
				_add_wing_slab_with_ceiling("lib_east_wing", f, Vector3(21.3, fy - slab_t * 0.5, 126.2), Vector3(4.2, slab_t, 12.6), w_mat, true)
			else:
				if not is_wing_roof:
					var lw_e2: int = _destruction.register_floor_slab(BUILDING_ID, Vector3(-35.4, fy - slab_t * 0.5, 120.9), 40.0, 2.2, slab_t, "terrazzo", 0.56)
					_destruction.register_wing_panel("lib_west_wing", lw_e2, false, f)
					_add_wing_slab_with_ceiling("lib_west_wing", f, Vector3(-35.4, fy - slab_t * 0.5, 133.6), Vector3(40.2, slab_t, 23.4), w_mat, true)
					var le_e2: int = _destruction.register_floor_slab(BUILDING_ID, Vector3(40.35, fy - slab_t * 0.5, 120.9), 41.4, 2.2, slab_t, "terrazzo", 0.56)
					_destruction.register_wing_panel("lib_east_wing", le_e2, false, f)
					_add_wing_slab_with_ceiling("lib_east_wing", f, Vector3(40.35, fy - slab_t * 0.5, 133.6), Vector3(41.7, slab_t, 23.4), w_mat, true)
				else:
					_add_wing_slab_with_ceiling("lib_west_wing", f, Vector3(-35.4, fy - slab_t * 0.5, 132.65), Vector3(40.2, slab_t, 25.3), w_mat, true)
					_add_wing_slab_with_ceiling("lib_east_wing", f, Vector3(40.35, fy - slab_t * 0.5, 132.65), Vector3(41.7, slab_t, 25.3), w_mat, true)

	# 4F flanking arched clerestory gallery extensions (3+3 setback arched bays!)
	_add_wing_box("lib_west_wing", 3, Vector3(-21.6, CENTER_ROOF_Y - 0.14, 136.5), Vector3(13.2, 0.28, 17.5), "concrete", true)
	_add_wing_box("lib_east_wing", 3, Vector3(25.8, CENTER_ROOF_Y - 0.14, 136.5), Vector3(13.2, 0.28, 17.5), "concrete", true)

	# Roof Parapets (destructible front parapets overlooking Guo Moruo Plaza!)
	var w_py: float = WING_ROOF_Y + 0.45
	var pw_p: int = _destruction.register_wall_box(BUILDING_ID, Vector3(-35.4, w_py, 119.65), Vector3(40.4, 0.90, 0.34), "mullion_white", 0.0, 0.48, 0.38)
	_destruction.register_wing_panel("lib_west_wing", pw_p, false, 3)
	var pe_p: int = _destruction.register_wall_box(BUILDING_ID, Vector3(40.35, w_py, 119.65), Vector3(41.9, 0.90, 0.34), "mullion_white", 0.0, 0.48, 0.38)
	_destruction.register_wing_panel("lib_east_wing", pe_p, false, 3)
	_add_wing_box("lib_west_wing", 3, Vector3(-55.65, w_py, 132.5), Vector3(0.34, 0.90, 26.0), "mullion_white", true)
	_add_wing_box("lib_east_wing", 3, Vector3(61.35, w_py, 132.5), Vector3(0.34, 0.90, 26.0), "mullion_white", true)

	var c_py: float = CENTER_ROOF_Y + 0.40
	var pc_p: int = _destruction.register_wall_box(BUILDING_ID, Vector3(2.1, c_py, 126.15), Vector3(33.8, 0.80, 0.36), "mullion_white", 0.0, 0.48, 0.38)
	_destruction.register_wing_panel("lib_center_hall", pc_p, false, 4)
	_add_wing_box("lib_center_hall", 4, Vector3(2.1, c_py, 150.3), Vector3(34.2, 0.80, 0.36), "mullion_white", true)

	# Central Stairwell Roof Pavilion (X[-4.5..+6.5], Z[+140..+148], open North onto 4F Roof!)
	_add_static_box(Vector3(1.0, CENTER_ROOF_Y + 3.1, 144.0), Vector3(11.4, 0.25, 8.4), "concrete", true)
	_add_static_box(Vector3(1.0, CENTER_ROOF_Y + 1.5, 148.0), Vector3(11.4, 3.0, 0.32), "red_brick", true)
	_add_static_box(Vector3(-4.55, CENTER_ROOF_Y + 1.5, 144.0), Vector3(0.32, 3.0, 8.2), "red_brick", true)
	_add_static_box(Vector3(6.55, CENTER_ROOF_Y + 1.5, 144.0), Vector3(0.32, 3.0, 8.2), "red_brick", true)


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

	# 4F side walls & rear wall bound to wings
	_add_wing_box("lib_west_wing", 3, Vector3(-28.2, f4_cy, 136.5), Vector3(0.38, f4_h, 17.5), "red_brick", true)
	_add_wing_box("lib_east_wing", 3, Vector3(32.4, f4_cy, 136.5), Vector3(0.38, f4_h, 17.5), "red_brick", true)
	_add_wing_box("lib_center_hall", 3, Vector3(2.1, f4_cy, 150.3), Vector3(34.2, f4_h, 0.42), "red_brick", true)

	# 4. West & East 3F Wing North Facades (Z = +119.5, stepping forward toward Guo Moruo Plaza!) — FINE 0.42m x 0.34m!
	for f in range(3):
		var fy: float = BASE_Y + float(f) * FLOOR_H
		var wall_h: float = FLOOR_H - 0.28
		var wall_cy: float = fy + wall_h * 0.5
		var is_gnd: bool = (f == 0)

		# West Wing North Facade: X[-55.8..-15.0] (split into 2 crisp bays, bound to lib_west_wing!)
		_build_brick_pilaster_bay(Vector3(-45.6, wall_cy, 119.5), 20.4, wall_h, 0.36, 0.0, 5, "lib_west_wing", f, is_gnd)
		_build_brick_pilaster_bay(Vector3(-25.2, wall_cy, 119.5), 20.4, wall_h, 0.36, 0.0, 5, "lib_west_wing", f, is_gnd)
		_add_wing_box("lib_west_wing", f, Vector3(-15.0, wall_cy, 122.75), Vector3(0.38, wall_h, 6.5), "red_brick", true)

		# East Wing North Facade: X[+19.2..+61.5] (split into 2 crisp bays, bound to lib_east_wing!)
		_build_brick_pilaster_bay(Vector3(29.75, wall_cy, 119.5), 21.1, wall_h, 0.36, 0.0, 5, "lib_east_wing", f, is_gnd)
		_build_brick_pilaster_bay(Vector3(50.9, wall_cy, 119.5), 21.2, wall_h, 0.36, 0.0, 5, "lib_east_wing", f, is_gnd)
		_add_wing_box("lib_east_wing", f, Vector3(19.2, wall_cy, 122.75), Vector3(0.38, wall_h, 6.5), "red_brick", true)

		# Outer West/East/South perimeter walls of Old Library wings
		_add_wing_box("lib_west_wing", f, Vector3(-55.8, wall_cy, 132.5), Vector3(0.42, wall_h, 26.0), "red_brick", true)
		_add_wing_box("lib_east_wing", f, Vector3(61.5, wall_cy, 132.5), Vector3(0.42, wall_h, 26.0), "red_brick", true)
		_add_wing_box("lib_west_wing", f, Vector3(-35.4, wall_cy, 145.5), Vector3(40.8, wall_h, 0.42), "red_brick", true)
		_add_wing_box("lib_east_wing", f, Vector3(40.35, wall_cy, 145.5), Vector3(42.3, wall_h, 0.42), "red_brick", true)
		_add_wing_box("lib_center_hall", f, Vector3(2.1, wall_cy, 150.5), Vector3(34.2, wall_h, 0.42), "red_brick", true)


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

			# Crisp DESTRUCTIBLE white vertical pilaster between windows (tracks ground column physics!)
			var pil_base := origin + b * Vector3(float(i) * step, 0.0, -0.06)
			_destruction.register_structural_column(wing_id, BUILDING_ID, "%s_f%d_p%d" % [wing_id, floor_idx, i], pil_base, 0.42, height, thickness + 0.16, "mullion_white", floor_idx, is_ground_support, yaw_rad)

		var end_pil_base := origin + b * Vector3(width, 0.0, -0.06)
		_destruction.register_structural_column(wing_id, BUILDING_ID, "%s_f%d_pend" % [wing_id, floor_idx], end_pil_base, 0.42, height, thickness + 0.16, "mullion_white", floor_idx, is_ground_support, yaw_rad)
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
	var frame_root := Node3D.new()
	frame_root.position = center
	frame_root.rotation.y = yaw_rad
	_decor_root.add_child(frame_root)

	var bar: float = 0.09
	_add_child_box(frame_root, Vector3(0.0, h * 0.5, 0.0), Vector3(w + 0.14, bar * 1.3, d), "mullion_white")
	_add_child_box(frame_root, Vector3(0.0, -h * 0.5, 0.0), Vector3(w + 0.18, bar * 1.5, d + 0.06), "mullion_white")
	_add_child_box(frame_root, Vector3(-w * 0.5, 0.0, 0.0), Vector3(bar, h, d), "mullion_white")
	_add_child_box(frame_root, Vector3(0.0, 0.0, 0.0), Vector3(bar * 0.7, h, d * 0.8), "mullion_white")
	_add_child_box(frame_root, Vector3(w * 0.5, 0.0, 0.0), Vector3(bar, h, d), "mullion_white")
	_add_child_box(frame_root, Vector3(0.0, h * 0.18, 0.0), Vector3(w, bar * 0.7, d * 0.8), "mullion_white")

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
		frame_root,
		38.0,
		"mullion_white",
		Vector3(w * 0.5, h * 0.45, d),
		32.0,
		support_panel_id,
		support_rect
	)
	if wing_id != "":
		_destruction.register_wing_prop(wing_id, body, floor_idx, false, 0)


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
	var arch_cy: float = -h * 0.5 + rect_h

	# Shatterable dark glass panel filling the arched bay
	var g_pid: int = _destruction.register_wall_box(BUILDING_ID, center, Vector3(w - 0.14, h - 0.14, 0.08), "glass_window", yaw_rad, 0.44, 0.42)
	if wing_id != "":
		_destruction.register_wing_panel(wing_id, g_pid, false, floor_idx)

	var frame_root := Node3D.new()
	frame_root.position = center
	frame_root.rotation.y = yaw_rad
	_decor_root.add_child(frame_root)

	# White sill, jambs, and interior cross mullions
	_add_child_box(frame_root, Vector3(0.0, -h * 0.5, 0.0), Vector3(w + 0.22, 0.14, d + 0.08), "mullion_white")
	_add_child_box(frame_root, Vector3(-radius, -h * 0.5 + rect_h * 0.5, 0.0), Vector3(0.11, rect_h, d), "mullion_white")
	_add_child_box(frame_root, Vector3(radius, -h * 0.5 + rect_h * 0.5, 0.0), Vector3(0.11, rect_h, d), "mullion_white")
	_add_child_box(frame_root, Vector3(0.0, arch_cy, 0.0), Vector3(w, 0.08, d * 0.82), "mullion_white")
	_add_child_box(frame_root, Vector3(0.0, -h * 0.5 + (rect_h + radius * 0.85) * 0.5, 0.0), Vector3(0.07, rect_h + radius * 0.85, d * 0.82), "mullion_white")

	# True 8-segment semi-circular white architrave molding crowning the window!
	var segs: int = 8
	for s in range(segs):
		var a0: float = PI * float(s) / float(segs)
		var a1: float = PI * float(s + 1) / float(segs)
		var am: float = (a0 + a1) * 0.5
		var seg_len: float = 2.0 * radius * sin(PI / (2.0 * float(segs))) + 0.06
		var lx: float = cos(am) * radius
		var ly: float = arch_cy + sin(am) * radius

		var seg_mi := MeshInstance3D.new()
		var sbox := BoxMesh.new()
		sbox.size = Vector3(seg_len, 0.14, d + 0.05)
		seg_mi.mesh = sbox
		seg_mi.material_override = _al.call("get_material", "mullion_white")
		seg_mi.position = Vector3(lx, ly, 0.0)
		seg_mi.basis = Basis(Vector3.FORWARD, am - PI * 0.5)
		frame_root.add_child(seg_mi)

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
		frame_root,
		38.0,
		"mullion_white",
		Vector3(w * 0.52, h * 0.48, d),
		36.0,
		support_panel_id,
		support_rect
	)
	if wing_id != "":
		_destruction.register_wing_prop(wing_id, body, floor_idx, false, 0)


# ---------------------------------------------------------------------------
# Entrance Canopy ("图 书 馆" Golden Guo Moruo Calligraphy) & Central Stairs
# ---------------------------------------------------------------------------
func _build_old_library_entrance_and_stairs() -> void:
	# Entrance stone apron & smooth step ramp (X=+0.5, Z=+122..+126)
	_add_stair_ramp(Vector3(0.5, 0.0, 123.5), Vector3(0.5, BASE_Y, 126.0), 8.2)
	_add_wing_box("lib_center_hall", 1, Vector3(0.5, BASE_Y + 3.65, 123.8), Vector3(13.2, 0.42, 4.4), "concrete", true)

	# Sleek square support piers for entrance canopy (DESTRUCTIBLE structural columns bound to lib_center_hall!)
	_destruction.register_structural_column("lib_center_hall", BUILDING_ID, "lib_canopy_w", Vector3(-5.4, BASE_Y, 122.0), 0.46, 3.6, 0.46, "concrete", 0, true)
	_destruction.register_structural_column("lib_center_hall", BUILDING_ID, "lib_canopy_e", Vector3(6.4, BASE_Y, 122.0), 0.46, 3.6, 0.46, "concrete", 0, true)

	# Iconic Golden Guo Moruo Calligraphy Sign: 图 书 馆 (facing North -Z toward Guo Moruo Plaza!)
	var lib_sign: Node3D = _al.call("create_sign_node",
		"图  书  馆",
		"UNIVERSITY OF SCIENCE AND TECHNOLOGY OF CHINA",
		Vector2(6.8, 1.45),
		Color(0.24, 0.25, 0.27, 1.0),
		Color(0.97, 0.82, 0.32, 1.0),
		Color(0.92, 0.76, 0.28, 1.0)
	)
	lib_sign.position = Vector3(0.5, BASE_Y + 4.45, 121.65)
	lib_sign.rotation.y = PI
	_decor_root.add_child(lib_sign)
	_destruction.register_wing_static_node("lib_center_hall", lib_sign, null, 1)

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
	_add_stair_ramp(p_start, p_end, width)
	var steps: int = 10
	var horiz := Vector3(p_end.x - p_start.x, 0.0, p_end.z - p_start.z)
	var yaw: float = atan2(horiz.x, horiz.z)
	var tread_d: float = horiz.length() / float(steps)
	var riser_h: float = (p_end.y - p_start.y) / float(steps)
	for i in range(steps):
		var frac: float = (float(i) + 0.5) / float(steps)
		var pos := p_start.lerp(p_end, frac)
		pos.y = p_start.y + (float(i) + 0.5) * riser_h
		_add_decor_box_rotated(pos, Vector3(width, riser_h * 1.15, tread_d * 1.06), yaw, "terrazzo")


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
		# Central study tables & chairs in atrium
		for sx in [-8.5, 9.5]:
			for sz in [131.0, 135.5]:
				var desk: Node3D = _al.call("instantiate_scene", "school_desk")
				if desk != null:
					desk.position = Vector3(sx, fy, sz)
					_decor_root.add_child(desk)
					_destruction.register_wing_static_node("lib_center_hall", desk, null, f)
				var chair: Node3D = _al.call("instantiate_scene", "school_chair")
				if chair != null:
					chair.position = Vector3(sx, fy, sz - 0.5)
					_decor_root.add_child(chair)
					_destruction.register_wing_static_node("lib_center_hall", chair, null, f)

	# 4F Arched Gallery Reading Hall desks (bound to lib_center_hall floor 3!)
	var f4_y: float = BASE_Y + 3.0 * FLOOR_H
	for sx in [-9.0, 0.5, 10.5]:
		var desk: Node3D = _al.call("instantiate_scene", "school_desk")
		if desk != null:
			desk.position = Vector3(sx, f4_y, 132.0)
			_decor_root.add_child(desk)
			_destruction.register_wing_static_node("lib_center_hall", desk, null, 3)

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
	# Solid low-cost box collider so players & bots can use library bookshelves as tactical CQB cover!
	var sb := StaticBody3D.new()
	sb.collision_layer = GameConfigScript.LAYER_WORLD
	sb.collision_mask = 0
	sb.position = pos + Vector3(0.0, 1.02, 0.0)
	sb.rotation.y = yaw
	var cs := CollisionShape3D.new()
	var bsh := BoxShape3D.new()
	bsh.size = Vector3(1.15, 2.04, 0.46)
	cs.shape = bsh
	sb.add_child(cs)
	_static_root.add_child(sb)
	if wing_id != "":
		_destruction.register_wing_static_node(wing_id, bs, sb, floor_idx)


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
		return

	# Fallback procedural silhouette only if scene missing
	_add_static_box(Vector3(0.5, 12.0, 169.0), Vector3(120.0, 24.0, 32.0), "concrete", true)


# ---------------------------------------------------------------------------
# Geometry Helpers (with Structural Wing & Destructible Trim Registration!)
# ---------------------------------------------------------------------------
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

	if wing_id != "":
		_destruction.register_wing_static_node(wing_id, mi, sb, floor_idx)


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


func _add_static_box(center: Vector3, size: Vector3, mat_key: String, with_collider: bool) -> Node3D:
	return _add_static_box_rotated(center, size, 0.0, mat_key, with_collider)


func _add_static_box_rotated(center: Vector3, size: Vector3, yaw_rad: float, mat_key: String, with_collider: bool) -> Node3D:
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
	sb.collision_layer = GameConfigScript.LAYER_WORLD
	sb.collision_mask = 0
	sb.position = center
	var cs := CollisionShape3D.new()
	var csh := CylinderShape3D.new()
	csh.radius = radius
	csh.height = height
	cs.shape = csh
	sb.add_child(cs)
	_static_root.add_child(sb)


func _add_stair_ramp(p_start: Vector3, p_end: Vector3, width: float) -> void:
	var diff := p_end - p_start
	var horiz_len: float = Vector2(diff.x, diff.z).length()
	if horiz_len < 0.05:
		return
	var ramp_len: float = diff.length()
	var yaw: float = atan2(diff.x, diff.z)
	var pitch: float = atan2(diff.y, horiz_len)

	var sb := StaticBody3D.new()
	sb.collision_layer = GameConfigScript.LAYER_WORLD
	sb.collision_mask = 0
	sb.position = (p_start + p_end) * 0.5 - Vector3(0.0, 0.10, 0.0)
	sb.basis = Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -pitch)
	var cs := CollisionShape3D.new()
	var bsh := BoxShape3D.new()
	bsh.size = Vector3(width, 0.20, ramp_len + 0.18)
	cs.shape = bsh
	sb.add_child(cs)
	_static_root.add_child(sb)

class_name USTCSGYBuilding
extends Node3D
## Hero #4: USTC School of the Gifted Young (少年班学院 204#) — True 3D Enterable, Fine-Destructible & Collapsible!
## Exact 1:1 Aligned Footprint: X[+88.5..+104.8] (16.3m E-W), Z[+49.9..+98.9] (49.0m N-S), 4F (H=17.0m),
## facing WEST directly onto 天使路 & 郭沫若广场!
## Authentic Architecture:
##   - Modern terracotta red-brick (Bricks059) & crisp pale-grey concrete (Concrete034) academic wings
##   - Central projecting vertical glass atrium lobby with granite entry steps & "少年班学院 204#" plaque
##   - Real 3D recessed window bays with protruding concrete lintels/sills, destructible mullions & shatterable glass
##   - 100% fine-grained destructible walls, columns, horizontal trim belts, floor slabs & roof parapets!
##   - Enterable 1F-4F classrooms, seminar rooms & 100%-clear open-shaft double-return staircase (1F->Roof!)
##   - 2 Directionally Collapsible Structural Wings: "sgy_north_wing" & "sgy_south_wing" (6 balanced ground columns each!)

const BUILDING_ID: String = "sgy_building"
const BASE_Y: float = 0.45
const FLOOR_H: float = 3.85
const NUM_FLOORS: int = 4
const ROOF_Y: float = BASE_Y + FLOOR_H * NUM_FLOORS # 15.85m
const PARAPET_TOP_Y: float = 17.00

const X_MIN: float = 88.5
const X_MAX: float = 104.8
const X_MID: float = 96.65
const WIDTH_X: float = 16.3

const Z_MIN: float = 49.9
const Z_N_LOBBY: float = 68.5
const Z_S_LOBBY: float = 80.3
const Z_MAX: float = 98.9
const Z_MID: float = 74.4

const GameConfigScript = preload("res://scripts/core/game_config.gd")
const DestructionSystemScript = preload("res://scripts/world/destruction_system.gd")

var _destruction: DestructionSystemScript
var _static_root: Node3D
var _decor_root: Node3D
var _al: Node = null


func build(destruction: DestructionSystemScript) -> void:
	name = "USTCSGYBuilding"
	_destruction = destruction
	_al = get_node_or_null("/root/AssetLibrary")

	_static_root = Node3D.new()
	_static_root.name = "StaticStructure"
	add_child(_static_root)

	_decor_root = Node3D.new()
	_decor_root.name = "InteriorsAndDetails"
	add_child(_decor_root)

	# Register 2 directionally collapsible 4F structural wings (6 balanced ground columns each: 3 West + 3 East!)
	_destruction.register_structural_wing("sgy_north_wing", BUILDING_ID, Vector3(X_MID, 8.2, 59.2), Vector3(WIDTH_X, PARAPET_TOP_Y, 18.6), 0.50, Vector3(-1.0, 0.0, -0.15))
	_destruction.register_structural_wing("sgy_south_wing", BUILDING_ID, Vector3(X_MID, 8.2, 89.6), Vector3(WIDTH_X, PARAPET_TOP_Y, 18.6), 0.50, Vector3(-1.0, 0.0, 0.15))

	_build_foundation_plinth()
	_build_destructible_slabs_and_roof()
	_build_columns_and_facades()
	_build_west_atrium_entrance_and_stairs()
	_build_interiors_and_classrooms()
	_build_courtyard_summer_beds()


# ---------------------------------------------------------------------------
# Foundation Plinth & 1F Terrazzo Floor
# ---------------------------------------------------------------------------
func _build_foundation_plinth() -> void:
	_add_static_box(Vector3(X_MID, BASE_Y * 0.5, Z_MID), Vector3(WIDTH_X, BASE_Y, Z_MAX - Z_MIN), "concrete", true)
	_add_static_box(Vector3(X_MID, BASE_Y + 0.02, Z_MID), Vector3(WIDTH_X - 0.6, 0.05, (Z_MAX - Z_MIN) - 0.6), "terrazzo", false)


## Manicured summer boxwood & burgundy 红花继木 courtyard beds framing 少年班学院 West entrance steps along 天使路!
func _build_courtyard_summer_beds() -> void:
	if _al == null or not _al.has_method("get_summer_shrub_mesh"):
		return
	var bx_hedge: Mesh = _al.call("get_summer_shrub_mesh", "boxwood_hedge") as Mesh
	var loro_hedge: Mesh = _al.call("get_summer_shrub_mesh", "loropetalum_hedge") as Mesh
	var bx_sphere: Mesh = _al.call("get_summer_shrub_mesh", "boxwood_sphere") as Mesh

	if bx_hedge != null:
		var g_xforms: Array[Transform3D] = []
		var g_origins: Array[Vector3] = []
		var g_radii := PackedFloat32Array()
		var g_heights := PackedFloat32Array()
		for wz in [54.0, 58.2, 62.4, 86.4, 90.6, 94.8]:
			var gp := Vector3(X_MIN - 1.45, 0.0, wz)
			g_xforms.append(Transform3D(Basis(Vector3.UP, PI * 0.5).scaled(Vector3(1.12, 0.84, 0.86)), gp))
			g_origins.append(gp)
			g_radii.append(0.78)
			g_heights.append(0.78)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = bx_hedge
		mm.instance_count = g_xforms.size()
		for i in range(g_xforms.size()):
			mm.set_instance_transform(i, g_xforms[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "SGYWestBoxwoodHedges"
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mmi.visibility_range_end = 125.0
		_decor_root.add_child(mmi)
		_destruction.register_batched_foliage_group("SGYWestBoxwoodHedges", mmi, g_origins, g_radii, g_heights, "")

	if loro_hedge != null:
		var r_xforms: Array[Transform3D] = []
		var r_origins: Array[Vector3] = []
		var r_radii := PackedFloat32Array()
		var r_heights := PackedFloat32Array()
		for wz in [56.1, 60.3, 88.5, 92.7]:
			var rp := Vector3(X_MIN - 2.45, 0.0, wz)
			r_xforms.append(Transform3D(Basis(Vector3.UP, PI * 0.5).scaled(Vector3(1.02, 0.80, 0.82)), rp))
			r_origins.append(rp)
			r_radii.append(0.74)
			r_heights.append(0.74)
		var mm2 := MultiMesh.new()
		mm2.transform_format = MultiMesh.TRANSFORM_3D
		mm2.mesh = loro_hedge
		mm2.instance_count = r_xforms.size()
		for i in range(r_xforms.size()):
			mm2.set_instance_transform(i, r_xforms[i])
		var mmi2 := MultiMeshInstance3D.new()
		mmi2.name = "SGYWestLoropetalumHedges"
		mmi2.multimesh = mm2
		mmi2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mmi2.visibility_range_end = 125.0
		_decor_root.add_child(mmi2)
		_destruction.register_batched_foliage_group("SGYWestLoropetalumHedges", mmi2, r_origins, r_radii, r_heights, "")

	if bx_sphere != null:
		var sp_pts: Array[Vector3] = [
			Vector3(X_MIN - 2.2, 0.0, 67.2), Vector3(X_MIN - 2.2, 0.0, 81.6),
			Vector3(X_MIN - 1.5, 0.0, 50.8), Vector3(X_MIN - 1.5, 0.0, 98.0),
		]
		var sp_radii := PackedFloat32Array()
		var sp_heights := PackedFloat32Array()
		var mm3 := MultiMesh.new()
		mm3.transform_format = MultiMesh.TRANSFORM_3D
		mm3.mesh = bx_sphere
		mm3.instance_count = sp_pts.size()
		for i in range(sp_pts.size()):
			mm3.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3(0.92, 0.88, 0.92)), sp_pts[i]))
			sp_radii.append(0.54)
			sp_heights.append(0.90)
		var mmi3 := MultiMeshInstance3D.new()
		mmi3.name = "SGYEntranceBoxwoodGlobes"
		mmi3.multimesh = mm3
		mmi3.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mmi3.visibility_range_end = 125.0
		_decor_root.add_child(mmi3)
		_destruction.register_batched_foliage_group("SGYEntranceBoxwoodGlobes", mmi3, sp_pts, sp_radii, sp_heights, "")


# ---------------------------------------------------------------------------
# 100% Destructible Floor Slabs (2F-4F & Roof) + Destructible Perimeter Floor Trim Belts
# Leaves a 100% OPEN stairwell shaft at X[+98.0..+104.2], Z[+70.4..+78.4] (zero white ceiling blocks!)
# ---------------------------------------------------------------------------
func _build_destructible_slabs_and_roof() -> void:
	var slab_t: float = 0.28
	for f in range(1, NUM_FLOORS + 1):
		var fy: float = BASE_Y + float(f) * FLOOR_H
		var is_roof: bool = (f == NUM_FLOORS)
		var slab_mat: String = "concrete" if is_roof else "terrazzo"

		# Destructible perimeter horizontal concrete floor trim belts (zero stairwell overlap!)
		_add_destructible_trim_belt("sgy_north_wing", f, Vector3(X_MIN, fy, 59.2), 18.6, -PI * 0.5, "concrete")
		_add_destructible_trim_belt("sgy_north_wing", f, Vector3(X_MAX, fy, 59.2), 18.6, PI * 0.5, "concrete")
		_add_destructible_trim_belt("sgy_north_wing", f, Vector3(X_MID, fy, Z_MIN), WIDTH_X, 0.0, "concrete")

		_add_destructible_trim_belt("sgy_south_wing", f, Vector3(X_MIN, fy, 89.6), 18.6, -PI * 0.5, "concrete")
		_add_destructible_trim_belt("sgy_south_wing", f, Vector3(X_MAX, fy, 89.6), 18.6, PI * 0.5, "concrete")
		_add_destructible_trim_belt("sgy_south_wing", f, Vector3(X_MID, fy, Z_MAX), WIDTH_X, 0.0, "concrete")

		_add_destructible_trim_belt("", f, Vector3(X_MIN, fy, Z_MID), Z_S_LOBBY - Z_N_LOBBY, -PI * 0.5, "mullion_white")
		_add_destructible_trim_belt("", f, Vector3(X_MAX, fy, Z_MID), Z_S_LOBBY - Z_N_LOBBY, PI * 0.5, "concrete")

		# North Wing (Z[+50.2..+68.5]): 100% fine-destructible concrete/terrazzo floor slab!
		var ns_id: int = _destruction.register_floor_slab(BUILDING_ID, Vector3(X_MID, fy - slab_t * 0.5, 59.35), WIDTH_X - 0.6, 18.3, slab_t, slab_mat, 0.78)
		_destruction.set_panel_block_hp(ns_id, 58.0)
		_destruction.register_wing_panel("sgy_north_wing", ns_id, false, f)

		# South Wing (Z[+80.3..+98.6]): 100% fine-destructible concrete/terrazzo floor slab!
		var ss_id: int = _destruction.register_floor_slab(BUILDING_ID, Vector3(X_MID, fy - slab_t * 0.5, 89.45), WIDTH_X - 0.6, 18.3, slab_t, slab_mat, 0.78)
		_destruction.set_panel_block_hp(ss_id, 58.0)
		_destruction.register_wing_panel("sgy_south_wing", ss_id, false, f)

		# Central Lobby Floor Slab (Z[+68.5..+80.3]): split cleanly around OPEN stairwell shaft X[+98.0..+104.2], Z[+70.4..+78.4]!
		# West lobby deck X[+88.8..+98.0], Z[+68.5..+80.3] -> destructible!
		var lw_id: int = _destruction.register_floor_slab(BUILDING_ID, Vector3(93.4, fy - slab_t * 0.5, Z_MID), 9.2, 11.8, slab_t, slab_mat, 0.76)
		_destruction.set_panel_block_hp(lw_id, 58.0)
		# Narrow North & South strips flanking stair shaft (X[+98.0..+104.5], Z[+68.5..+70.4] & Z[+78.4..+80.3]) — destructible!
		var ln_id: int = _destruction.register_floor_slab(BUILDING_ID, Vector3(101.25, fy - slab_t * 0.5, 69.45), 6.5, 1.9, slab_t, slab_mat, 0.72)
		var ls_id: int = _destruction.register_floor_slab(BUILDING_ID, Vector3(101.25, fy - slab_t * 0.5, 79.35), 6.5, 1.9, slab_t, slab_mat, 0.72)
		if ln_id >= 0:
			_destruction.set_panel_block_hp(ln_id, 58.0)
		if ls_id >= 0:
			_destruction.set_panel_block_hp(ls_id, 58.0)

	# Destructible Flat Roof Parapets (Y = 15.85..17.00)
	var ph: float = PARAPET_TOP_Y - ROOF_Y
	var py: float = ROOF_Y + ph * 0.5
	var p_nw := _destruction.register_wall_box(BUILDING_ID, Vector3(X_MIN + 0.18, py, 59.2), Vector3(18.4, ph, 0.34), "concrete", -PI * 0.5, 0.48, 0.38)
	var p_ne := _destruction.register_wall_box(BUILDING_ID, Vector3(X_MAX - 0.18, py, 59.2), Vector3(18.4, ph, 0.34), "concrete", PI * 0.5, 0.48, 0.38)
	var p_nn := _destruction.register_wall_box(BUILDING_ID, Vector3(X_MID, py, Z_MIN + 0.18), Vector3(WIDTH_X - 0.4, ph, 0.34), "concrete", 0.0, 0.48, 0.38)
	for pid in [p_nw, p_ne, p_nn]:
		_destruction.register_wing_panel("sgy_north_wing", pid, false, 4)

	var p_sw := _destruction.register_wall_box(BUILDING_ID, Vector3(X_MIN + 0.18, py, 89.6), Vector3(18.4, ph, 0.34), "concrete", -PI * 0.5, 0.48, 0.38)
	var p_se := _destruction.register_wall_box(BUILDING_ID, Vector3(X_MAX - 0.18, py, 89.6), Vector3(18.4, ph, 0.34), "concrete", PI * 0.5, 0.48, 0.38)
	var p_ss := _destruction.register_wall_box(BUILDING_ID, Vector3(X_MID, py, Z_MAX - 0.18), Vector3(WIDTH_X - 0.4, ph, 0.34), "concrete", 0.0, 0.48, 0.38)
	for pid in [p_sw, p_se, p_ss]:
		_destruction.register_wing_panel("sgy_south_wing", pid, false, 4)

	_destruction.register_wall_box(BUILDING_ID, Vector3(X_MIN + 0.18, py + 0.4, Z_MID), Vector3(11.8, ph + 0.8, 0.36), "mullion_white", -PI * 0.5, 0.48, 0.38)
	_destruction.register_wall_box(BUILDING_ID, Vector3(X_MAX - 0.18, py, Z_MID), Vector3(11.8, ph, 0.34), "concrete", PI * 0.5, 0.48, 0.38)

	# Roof Stairwell Penthouse Shelter over X[+97.8..+104.6], Z[+70.2..+78.6] (open West onto 4F Roof — destructible!)
	var ph_roof: int = _destruction.register_floor_slab(BUILDING_ID, Vector3(101.2, ROOF_Y + 3.25, Z_MID), 6.8, 8.4, 0.24, "concrete", 0.78)
	if ph_roof >= 0:
		_destruction.set_panel_block_hp(ph_roof, 58.0)
	_destruction.register_wall_box(BUILDING_ID, Vector3(104.5, ROOF_Y + 1.6, Z_MID), Vector3(8.4, 3.2, 0.30), "red_brick", PI * 0.5, 0.56, 0.44)
	_destruction.register_wall_box(BUILDING_ID, Vector3(101.2, ROOF_Y + 1.6, 70.35), Vector3(6.6, 3.2, 0.30), "red_brick", 0.0, 0.56, 0.44)
	_destruction.register_wall_box(BUILDING_ID, Vector3(101.2, ROOF_Y + 1.6, 78.45), Vector3(6.6, 3.2, 0.30), "red_brick", 0.0, 0.56, 0.44)


# ---------------------------------------------------------------------------
# 100% Destructible Structural Columns & Recessed 3D Windowed Facades
# ---------------------------------------------------------------------------
func _build_columns_and_facades() -> void:
	# 6 Balanced Ground/Upper Columns per Wing (3 West facing 天使路 + 3 East) + 4 Central Lobby Columns!
	var col_specs: Array[Dictionary] = [
		# North Wing (3 West + 3 East)
		{"pos": Vector2(X_MIN, 50.1), "wing": "sgy_north_wing"},
		{"pos": Vector2(X_MIN, 59.2), "wing": "sgy_north_wing"},
		{"pos": Vector2(X_MIN, 68.3), "wing": "sgy_north_wing"},
		{"pos": Vector2(X_MAX, 50.1), "wing": "sgy_north_wing"},
		{"pos": Vector2(X_MAX, 59.2), "wing": "sgy_north_wing"},
		{"pos": Vector2(X_MAX, 68.3), "wing": "sgy_north_wing"},
		# South Wing (3 West + 3 East)
		{"pos": Vector2(X_MIN, 80.5), "wing": "sgy_south_wing"},
		{"pos": Vector2(X_MIN, 89.6), "wing": "sgy_south_wing"},
		{"pos": Vector2(X_MIN, 98.7), "wing": "sgy_south_wing"},
		{"pos": Vector2(X_MAX, 80.5), "wing": "sgy_south_wing"},
		{"pos": Vector2(X_MAX, 89.6), "wing": "sgy_south_wing"},
		{"pos": Vector2(X_MAX, 98.7), "wing": "sgy_south_wing"},
		# Central Atrium Framing Piers
		{"pos": Vector2(X_MIN, 71.2), "wing": ""},
		{"pos": Vector2(X_MIN, 77.6), "wing": ""},
		{"pos": Vector2(X_MAX, 71.2), "wing": ""},
		{"pos": Vector2(X_MAX, 77.6), "wing": ""},
	]
	for ci in range(col_specs.size()):
		var cs: Dictionary = col_specs[ci]
		var pt: Vector2 = cs["pos"] as Vector2
		var wid: String = str(cs["wing"])
		var mat_k: String = "mullion_white" if wid == "" else "concrete"
		for pf in range(NUM_FLOORS):
			var by: float = BASE_Y + float(pf) * FLOOR_H
			_destruction.register_structural_column(wid, BUILDING_ID, "sgy_c%d_f%d" % [ci, pf], Vector3(pt.x, by, pt.y), 0.62, FLOOR_H, 0.62, mat_k, pf, (pf == 0 and wid != ""))

	for f in range(NUM_FLOORS):
		var fy: float = BASE_Y + float(f) * FLOOR_H
		var wh: float = FLOOR_H - 0.28
		var wcy: float = fy + wh * 0.5
		var is_gnd: bool = (f == 0)

		# North Wing Facades (West facing 天使路, East, North end)
		_build_windowed_wall(Vector3(X_MIN, wcy, 59.2), 18.2, wh, 0.36, -PI * 0.5, 4, "red_brick", "sgy_north_wing", f, is_gnd)
		_build_windowed_wall(Vector3(X_MAX, wcy, 59.2), 18.2, wh, 0.36, PI * 0.5, 4, "red_brick", "sgy_north_wing", f, is_gnd)
		_build_windowed_wall(Vector3(X_MID, wcy, Z_MIN), WIDTH_X - 0.6, wh, 0.36, 0.0, 3, "concrete", "sgy_north_wing", f, is_gnd)

		# South Wing Facades (West facing 天使路, East, South end)
		_build_windowed_wall(Vector3(X_MIN, wcy, 89.6), 18.2, wh, 0.36, -PI * 0.5, 4, "red_brick", "sgy_south_wing", f, is_gnd)
		_build_windowed_wall(Vector3(X_MAX, wcy, 89.6), 18.2, wh, 0.36, PI * 0.5, 4, "red_brick", "sgy_south_wing", f, is_gnd)
		_build_windowed_wall(Vector3(X_MID, wcy, Z_MAX), WIDTH_X - 0.6, wh, 0.36, 0.0, 3, "concrete", "sgy_south_wing", f, is_gnd)

		# Central Glass Atrium West Facade (X = X_MIN, Z[+68.5..+80.3]): 1F wide open entrance at Z[+71.8..+77.0]!
		if f == 0:
			_destruction.register_wall_box(BUILDING_ID, Vector3(X_MIN, wcy, 70.1), Vector3(3.1, wh, 0.16), "glass_window", -PI * 0.5, 0.44, 0.40)
			_destruction.register_wall_box(BUILDING_ID, Vector3(X_MIN, wcy, 78.7), Vector3(3.1, wh, 0.16), "glass_window", -PI * 0.5, 0.44, 0.40)
		else:
			_destruction.register_wall_box(BUILDING_ID, Vector3(X_MIN, wcy, Z_MID), Vector3(11.4, wh, 0.16), "glass_window", -PI * 0.5, 0.48, 0.42)
		# East Rear Wall behind Stairwell
		_build_windowed_wall(Vector3(X_MAX, wcy, Z_MID), 11.4, wh, 0.36, PI * 0.5, 2, "concrete", "", f, false)


func _build_windowed_wall(
	center: Vector3,
	width: float,
	height: float,
	thickness: float,
	yaw_rad: float,
	win_count: int,
	mat_key: String,
	wing_id: String,
	floor_idx: int,
	is_ground_support: bool
) -> void:
	var b := Basis(Vector3.UP, yaw_rad)
	var origin := center - b * Vector3(width * 0.5, height * 0.5, 0.0)
	var openings: Array = []
	var win_w: float = 1.95
	var win_h: float = 2.05
	var sill_y: float = 0.88

	if win_count > 0:
		var step: float = width / float(win_count)
		for i in range(win_count):
			var u_mid: float = (float(i) + 0.5) * step
			openings.append(Rect2(u_mid - win_w * 0.5, sill_y, win_w, win_h))

	var pid: int = _destruction.register_wall_panel(BUILDING_ID, origin, b, width, height, thickness, mat_key, 0.44, 0.36, false, true, true, openings)
	if wing_id != "":
		_destruction.register_wing_panel(wing_id, pid, is_ground_support, floor_idx)

	if win_count > 0:
		var step: float = width / float(win_count)
		for i in range(win_count):
			var u_mid: float = (float(i) + 0.5) * step
			var wpos := origin + b * Vector3(u_mid, sill_y + win_h * 0.5, 0.0)
			_add_3d_recessed_window_frame(wpos, win_w, win_h, thickness + 0.08, yaw_rad, pid, openings[i] as Rect2, wing_id, floor_idx)
		var g_pid: int = _destruction.register_window_glass_batch(BUILDING_ID, origin, b, width, height, openings, "glass_window", 0.44, 0.40)
		if wing_id != "":
			_destruction.register_wing_panel(wing_id, g_pid, false, floor_idx)


func _add_3d_recessed_window_frame(
	center: Vector3,
	w: float,
	h: float,
	d: float,
	yaw_rad: float,
	support_panel_id: int,
	support_rect: Rect2,
	wing_id: String,
	floor_idx: int
) -> void:
	var frame_root := Node3D.new()
	frame_root.position = center
	frame_root.rotation.y = yaw_rad
	_decor_root.add_child(frame_root)

	var bar: float = 0.09
	# Projecting architectural white lintel & sill giving crisp real 3D facade shadow depth!
	_add_child_box(frame_root, Vector3(0.0, h * 0.5 + 0.03, 0.05), Vector3(w + 0.28, bar * 1.6, d + 0.14), "mullion_white")
	_add_child_box(frame_root, Vector3(0.0, -h * 0.5 - 0.03, 0.06), Vector3(w + 0.30, bar * 1.8, d + 0.18), "concrete")
	_add_child_box(frame_root, Vector3(-w * 0.5, 0.0, 0.0), Vector3(bar, h, d), "mullion_black")
	_add_child_box(frame_root, Vector3(0.0, 0.0, 0.0), Vector3(bar * 0.75, h, d * 0.85), "mullion_black")
	_add_child_box(frame_root, Vector3(w * 0.5, 0.0, 0.0), Vector3(bar, h, d), "mullion_black")
	_add_child_box(frame_root, Vector3(0.0, h * 0.20, 0.0), Vector3(w, bar * 0.75, d * 0.85), "mullion_black")

	var body := StaticBody3D.new()
	body.collision_mask = 0
	body.position = center
	body.rotation.y = yaw_rad
	_add_collider_box(body, Vector3(0.0, h * 0.5, 0.0), Vector3(w + 0.18, 0.14, d))
	_add_collider_box(body, Vector3(0.0, -h * 0.5, 0.0), Vector3(w + 0.18, 0.14, d))
	_add_collider_box(body, Vector3(-w * 0.5, 0.0, 0.0), Vector3(0.11, h, d))
	_add_collider_box(body, Vector3(w * 0.5, 0.0, 0.0), Vector3(0.11, h, d))
	_static_root.add_child(body)

	_destruction.register_destructible_prop(BUILDING_ID, body, frame_root, 36.0, "mullion_white", Vector3(w * 0.5, h * 0.45, d), 30.0, support_panel_id, support_rect)
	if wing_id != "":
		_destruction.register_wing_prop(wing_id, body, floor_idx, false, 0)


# ---------------------------------------------------------------------------
# West Atrium Entrance Canopy ("少年班学院 204#") & Open-Shaft Double-Return Stairs (1F->Roof!)
# ---------------------------------------------------------------------------
func _build_west_atrium_entrance_and_stairs() -> void:
	# Wide Granite Steps ascending from 天使路 Sidewalk (X=85.5, Y=0.0) to Lobby (X=88.5, Y=BASE_Y) with step nosings!
	_add_stair_ramp(Vector3(85.5, 0.0, Z_MID), Vector3(88.5, BASE_Y, Z_MID), 6.2)
	for s in range(4):
		var sh: float = BASE_Y * (float(s + 1) / 4.0)
		var sx_step: float = 86.1 + float(s) * 0.62
		_add_decor_box_rotated(Vector3(sx_step, sh * 0.5, Z_MID), Vector3(0.64, sh, 6.2), 0.0, "granite_plaza")
		_add_decor_box_rotated(Vector3(sx_step - 0.28, sh + 0.008, Z_MID), Vector3(0.08, 0.018, 6.22), 0.0, "concrete_dark")

	# Projecting Glass-and-Steel Entrance Canopy, Structural Tension Rods & Destructible Canopy Piers
	_destruction.register_floor_slab(BUILDING_ID, Vector3(86.6, BASE_Y + 3.65, Z_MID), 3.8, 9.6, 0.34, "concrete", 0.72)
	_add_decor_box_rotated(Vector3(86.4, BASE_Y + 3.84, Z_MID), Vector3(3.4, 0.05, 9.2), 0.0, "glass_clear")
	for tz in [70.2, 74.4, 78.6]:
		_add_decor_box_rotated(Vector3(86.5, BASE_Y + 3.84, tz), Vector3(3.6, 0.09, 0.10), 0.0, "mullion_black")
		# Angled structural steel tension tie-rod from upper facade to canopy rim
		var rod_p0 := Vector3(88.45, BASE_Y + 5.75, tz)
		var rod_p1 := Vector3(85.15, BASE_Y + 3.88, tz)
		var rod_mid := (rod_p0 + rod_p1) * 0.5
		var rod_vec := rod_p1 - rod_p0
		var rod_mi := MeshInstance3D.new()
		var rod_cm := CylinderMesh.new()
		rod_cm.top_radius = 0.028
		rod_cm.bottom_radius = 0.028
		rod_cm.height = rod_vec.length()
		rod_cm.radial_segments = 8
		rod_mi.mesh = rod_cm
		rod_mi.material_override = _al.call("get_material", "steel_silver")
		rod_mi.position = rod_mid
		var up_d := rod_vec.normalized()
		var rx_d := Vector3.FORWARD.cross(up_d).normalized()
		var rz_d := rx_d.cross(up_d).normalized()
		rod_mi.basis = Basis(rx_d, up_d, rz_d)
		_decor_root.add_child(rod_mi)
		_add_decor_box_rotated(rod_p0, Vector3(0.12, 0.18, 0.18), 0.0, "mullion_black")
	_destruction.register_structural_column("", BUILDING_ID, "sgy_canopy_n", Vector3(85.1, BASE_Y, 70.2), 0.44, 3.6, 0.44, "concrete", 0, false)
	_destruction.register_structural_column("", BUILDING_ID, "sgy_canopy_s", Vector3(85.1, BASE_Y, 78.6), 0.44, 3.6, 0.44, "concrete", 0, false)

	# Authentic USTC Plaque: 少年班学院 204# facing West onto 天使路 & 郭沫若广场!
	var sgy_sign: Node3D = _al.call("create_sign_node",
		"少年班学院 204#",
		"SCHOOL OF THE GIFTED YOUNG · USTC",
		Vector2(6.6, 1.35),
		Color(0.22, 0.12, 0.12, 1.0),
		Color(0.96, 0.84, 0.46, 1.0),
		Color(0.90, 0.82, 0.56, 1.0)
	)
	sgy_sign.position = Vector3(84.72, BASE_Y + 4.35, Z_MID)
	sgy_sign.rotation.y = -PI * 0.5
	_decor_root.add_child(sgy_sign)

	# Open-Shaft Double-Return Terrazzo Staircase in X[+98.0..+104.2], Z[+70.4..+78.4] (1F -> 2F -> 3F -> 4F -> Roof!)
	for f in range(NUM_FLOORS):
		var y0: float = BASE_Y + float(f) * FLOOR_H
		var y_mid: float = y0 + FLOOR_H * 0.5
		var y1: float = y0 + FLOOR_H

		# East Mid-Landing at X = 103.1 (X[+102.0..+104.2], Z[+70.5..+78.3])
		_add_static_box(Vector3(103.1, y_mid - 0.12, Z_MID), Vector3(2.2, 0.24, 7.8), "terrazzo", true)
		# Lower Flight (North half Z = 72.3): West->East (X = 98.0 -> 102.0, y0 -> y_mid)
		_build_stair_flight(Vector3(98.0, y0, 72.3), Vector3(102.0, y_mid, 72.3), 3.2)
		# Upper Flight (South half Z = 76.5): East->West (X = 102.0 -> 98.0, y_mid -> y1)
		_build_stair_flight(Vector3(102.0, y_mid, 76.5), Vector3(98.0, y1, 76.5), 3.2)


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
# Enterable Classrooms, Seminar Partitions & Photoscanned Desks/Chairs (Wing-Bound!)
# ---------------------------------------------------------------------------
func _build_interiors_and_classrooms() -> void:
	for f in range(3):
		var fy: float = BASE_Y + float(f) * FLOOR_H
		var wh: float = FLOOR_H - 0.28
		var wcy: float = fy + wh * 0.5

		# Fine-grained destructible wing/lobby partition walls with wide central doors!
		var p_n: int = _destruction.register_wall_box(BUILDING_ID, Vector3(X_MID, wcy, Z_N_LOBBY), Vector3(WIDTH_X - 1.2, wh, 0.24), "plaster_cream", 0.0, 0.44, 0.36, true, true, [Rect2(6.2, 0.0, 2.8, 2.6)])
		var p_s: int = _destruction.register_wall_box(BUILDING_ID, Vector3(X_MID, wcy, Z_S_LOBBY), Vector3(WIDTH_X - 1.2, wh, 0.24), "plaster_cream", 0.0, 0.44, 0.36, true, true, [Rect2(6.2, 0.0, 2.8, 2.6)])
		_destruction.register_wing_panel("sgy_north_wing", p_n, false, f)
		_destruction.register_wing_panel("sgy_south_wing", p_s, false, f)

		# Mid-wing classroom dividers
		var p_nm: int = _destruction.register_wall_box(BUILDING_ID, Vector3(X_MID, wcy, 59.2), Vector3(WIDTH_X - 1.2, wh, 0.22), "plaster_sage", 0.0, 0.44, 0.36, true, true, [Rect2(1.4, 0.0, 2.4, 2.5)])
		var p_sm: int = _destruction.register_wall_box(BUILDING_ID, Vector3(X_MID, wcy, 89.6), Vector3(WIDTH_X - 1.2, wh, 0.22), "plaster_sage", 0.0, 0.44, 0.36, true, true, [Rect2(1.4, 0.0, 2.4, 2.5)])
		_destruction.register_wing_panel("sgy_north_wing", p_nm, false, f)
		_destruction.register_wing_panel("sgy_south_wing", p_sm, false, f)

		# Warm emissive fluorescent ceiling strips (destructible + bound to wings so zero floating lights!)
		for lz in [54.5, 63.8, 85.0, 94.2]:
			var lwing: String = "sgy_north_wing" if lz < Z_MID else "sgy_south_wing"
			_add_destructible_light_strip(Vector3(X_MID, fy + wh - 0.07, lz), Vector3(0.24, 0.06, 3.6), lwing, f)

		# Furnish 1F & 2F seminar rooms with Poly Haven SchoolDesk_01 & SchoolChair_01 (bound to wings!)
		if f < 2:
			for room_spec in [
				{"center": Vector3(X_MID + 0.8, fy, 54.6), "wing": "sgy_north_wing"},
				{"center": Vector3(X_MID + 0.8, fy, 64.0), "wing": "sgy_north_wing"},
				{"center": Vector3(X_MID + 0.8, fy, 84.8), "wing": "sgy_south_wing"},
				{"center": Vector3(X_MID + 0.8, fy, 94.2), "wing": "sgy_south_wing"},
			]:
				var rc: Vector3 = room_spec["center"] as Vector3
				var rw: String = str(room_spec["wing"])
				for row in range(2):
					for col in range(2):
						var dx: float = (float(col) - 0.5) * 2.4
						var dz: float = (float(row) - 0.5) * 2.0
						var d_pos := Vector3(rc.x + dx, rc.y, rc.z + dz)
						var desk: Node3D = _al.call("instantiate_scene", "school_desk")
						if desk != null:
							desk.position = d_pos
							_decor_root.add_child(desk)
							var d_body := _create_prop_body(d_pos + Vector3(0.0, 0.42, 0.0), Vector3(1.15, 0.84, 0.72), 0.0)
							_destruction.register_launchable_prop(BUILDING_ID, d_body, desk, 20.0, "wood", Vector3(1.15, 0.84, 0.72), 20.0, Vector3(0.0, 0.42, 0.0), "wood")
							_destruction.register_wing_prop(rw, d_body, f, false, 0)
						var c_pos := Vector3(rc.x + dx, rc.y, rc.z + dz + 0.45)
						var chair: Node3D = _al.call("instantiate_scene", "school_chair")
						if chair != null:
							chair.position = c_pos
							_decor_root.add_child(chair)
							var c_body := _create_prop_body(c_pos + Vector3(0.0, 0.44, 0.0), Vector3(0.56, 0.88, 0.56), 0.0)
							_destruction.register_launchable_prop(BUILDING_ID, c_body, chair, 14.0, "wood", Vector3(0.56, 0.88, 0.56), 12.0, Vector3(0.0, 0.44, 0.0), "wood")
							_destruction.register_wing_prop(rw, c_body, f, false, 0)


# ---------------------------------------------------------------------------
# Geometry Helpers
# ---------------------------------------------------------------------------
func _add_destructible_trim_belt(wing_id: String, floor_idx: int, center: Vector3, width: float, yaw_rad: float, mat_key: String) -> void:
	var pid: int = _destruction.register_wall_box(BUILDING_ID, center, Vector3(width, 0.34, 0.48), mat_key, yaw_rad, 0.48, 0.34, false, true)
	if pid >= 0:
		_destruction.set_panel_block_hp(pid, 50.0)
		if wing_id != "":
			_destruction.register_wing_panel(wing_id, pid, false, floor_idx)


func _add_slab_with_ceiling(center: Vector3, size: Vector3, slab_mat: String, with_collider: bool) -> void:
	_add_static_box(center, size, slab_mat, with_collider)
	var ceil_size := Vector3(maxf(0.2, size.x - 0.08), 0.035, maxf(0.2, size.z - 0.08))
	_add_decor_box_rotated(Vector3(center.x, center.y - size.y * 0.5 - 0.018, center.z), ceil_size, 0.0, "plaster_cream")


func _add_static_box(center: Vector3, size: Vector3, mat_key: String, with_collider: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _al.call("get_material", mat_key)
	mi.position = center
	_static_root.add_child(mi)
	if with_collider:
		var sb := StaticBody3D.new()
		sb.collision_layer = GameConfigScript.LAYER_WORLD
		sb.collision_mask = 0
		sb.position = center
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


func _add_destructible_light_strip(center: Vector3, size: Vector3, wing_id: String, floor_idx: int) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.98, 0.96, 0.90)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.96, 0.86)
	mat.emission_energy_multiplier = 1.60
	mi.mesh = bm
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = center
	_decor_root.add_child(mi)
	var body := StaticBody3D.new()
	body.collision_mask = 0
	body.position = center
	_add_collider_box(body, Vector3.ZERO, Vector3(size.x, 0.16, size.z))
	_static_root.add_child(body)
	_destruction.register_destructible_prop(BUILDING_ID, body, mi, 15.0, "mullion_white", Vector3(size.x, 0.12, size.z * 0.45), 8.0)
	if wing_id != "":
		_destruction.register_wing_prop(wing_id, body, floor_idx, false, 0)

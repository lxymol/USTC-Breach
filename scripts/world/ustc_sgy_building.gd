class_name USTCSGYBuilding
extends Node3D
## Hero #4: Authentic USTC School of the Gifted Young (少年班学院楼) — True 3D Enterable, Fine-Destructible & Collapsible!
## Reconstructed 1:1 from real USTC East Campus architecture (`ustc_sgy.scn` & manifest `bldg_1135310337`):
##   - Exact Footprint: X[+88.5..+104.8] (16.3m E-W), Z[+49.9..+98.9] (49.0m N-S), 5 Stories (Roof Y=19.70m, Parapet Y=20.90m)
##   - Asymmetric Two-Tone Dual-Wing Facade facing WEST onto 天使路 & 郭沫若广场:
##       1. North Wing (Z=49.9..68.2): 5F Terracotta Red Brick + wide recessed windows + Ground-Floor Pass-Through Breezeway Tunnel (Z=63.6..67.8)
##       2. Central Projecting Glass Atrium Tower (Z=68.2..77.8, projecting to X=86.6): 5F full-height dark glass curtain wall
##          divided by 5 crisp white vertical concrete pilasters + Iconic Broad Elevated Granite Staircase rising directly to 2F Main Foyer!
##       3. Red-Brick Transition Bay (Z=77.8..81.2) with crisp white horizontal floor reveal bands
##       4. South Wing (Z=81.2..98.9): 5F Pale Light-Grey Concrete with 6 full-height bright-white vertical structural pilasters,
##          recessed 2F-5F balconies with 3-bar horizontal steel railings, white top cornice band & Twin Rooftop Parabolic Satellite Dishes!
##       5. East Rear Facade: Asymmetric two-tone (North terracotta brick + South pale grey concrete) with full-height pilasters & 2F-5F balconies
##   - 100% fine-grained destructible walls, columns, balconies, floor slabs & parapets + 2 Collapsible Wings ("sgy_north_wing" & "sgy_south_wing")
##   - 100% enterable 1F-5F & 5F Roof via Grand 2F Staircase, 1F Breezeway/Side Doors & Open-Shaft Internal Double-Return Staircase!

const BUILDING_ID: String = "sgy_building"
const BASE_Y: float = 0.45
const FLOOR_H: float = 3.85
const NUM_FLOORS: int = 5
const ROOF_Y: float = BASE_Y + FLOOR_H * NUM_FLOORS # 19.70m
const PARAPET_TOP_Y: float = 20.90

const X_MIN: float = 88.5
const X_MAX: float = 104.8
const X_MID: float = 96.65
const WIDTH_X: float = 16.3
const X_PROJ: float = 86.6 # Central glass atrium projects 1.9m West toward 天使路

const Z_MIN: float = 49.9
const Z_BREEZE_N: float = 63.6
const Z_BREEZE_S: float = 67.8
const Z_ATRIUM_N: float = 68.2
const Z_ATRIUM_S: float = 77.8
const Z_ATRIUM_MID: float = 73.0
const Z_SOUTH_START: float = 81.2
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

	# Register 2 directionally collapsible 5F structural wings (6 balanced ground columns each!)
	_destruction.register_structural_wing("sgy_north_wing", BUILDING_ID, Vector3(X_MID, 10.2, 59.05), Vector3(WIDTH_X, PARAPET_TOP_Y, 18.3), 0.50, Vector3(-1.0, 0.0, -0.14))
	_destruction.register_structural_wing("sgy_south_wing", BUILDING_ID, Vector3(X_MID, 10.2, 90.05), Vector3(WIDTH_X, PARAPET_TOP_Y, 17.7), 0.50, Vector3(-1.0, 0.0, 0.14))

	_build_foundation_plinth_and_breezeway()
	_build_destructible_slabs_and_roof()
	_build_columns_and_facades()
	_build_grand_staircase_and_internal_stairs()
	_build_rooftop_dishes_and_penthouse()
	_build_interiors_and_classrooms()
	_build_courtyard_summer_beds()


# ---------------------------------------------------------------------------
# 1. Foundation Plinth (split cleanly at Z[63.6..67.8] for ground-level Breezeway Tunnel!)
# ---------------------------------------------------------------------------
func _build_foundation_plinth_and_breezeway() -> void:
	# North Plinth: Z[49.9..63.6] (terrazzo parented so zero floating sheet!)
	var n_len: float = Z_BREEZE_N - Z_MIN # 13.7m
	var n_cz: float = (Z_MIN + Z_BREEZE_N) * 0.5 # 56.75
	var n_plinth := _add_static_box(Vector3(X_MID, BASE_Y * 0.5, n_cz), Vector3(WIDTH_X, BASE_Y, n_len), "concrete_dark", true)
	_add_child_box(n_plinth, Vector3(0.0, BASE_Y * 0.5 + 0.02, 0.0), Vector3(WIDTH_X - 0.6, 0.05, n_len - 0.5), "terrazzo")

	# Central + South Plinth: Z[67.8..98.9]
	var s_len: float = Z_MAX - Z_BREEZE_S # 31.1m
	var s_cz: float = (Z_BREEZE_S + Z_MAX) * 0.5 # 83.35
	var s_plinth := _add_static_box(Vector3(X_MID, BASE_Y * 0.5, s_cz), Vector3(WIDTH_X, BASE_Y, s_len), "concrete_dark", true)
	_add_child_box(s_plinth, Vector3(0.0, BASE_Y * 0.5 + 0.02, 0.0), Vector3(WIDTH_X - 0.6, 0.05, s_len - 0.5), "terrazzo")

	# Projecting Atrium 1F Floor Extension: X[86.6..88.5], Z[68.2..77.8]
	var a_plinth := _add_static_box(Vector3((X_PROJ + X_MIN) * 0.5, BASE_Y * 0.5, Z_ATRIUM_MID), Vector3(X_MIN - X_PROJ, BASE_Y, Z_ATRIUM_S - Z_ATRIUM_N), "concrete_dark", true)
	_add_child_box(a_plinth, Vector3(0.0, BASE_Y * 0.5 + 0.02, 0.0), Vector3(X_MIN - X_PROJ - 0.2, 0.05, Z_ATRIUM_S - Z_ATRIUM_N - 0.4), "terrazzo")

	# Ground-Floor Pass-Through Breezeway Paved Walkway (Z[63.6..67.8], X[84.0..107.6], Y=0.05m)
	var b_mid_z: float = (Z_BREEZE_N + Z_BREEZE_S) * 0.5 # 65.7
	var b_w: float = Z_BREEZE_S - Z_BREEZE_N # 4.2m
	_add_static_box(Vector3(95.8, 0.03, b_mid_z), Vector3(23.6, 0.06, b_w + 0.4), "granite_plaza", true)

	# Crisp White-Concrete Rectangular Portal Frames at West (X=88.5) & East (X=104.8) Breezeway Openings (solid!)
	for px in [X_MIN - 0.08, X_MAX + 0.08]:
		_add_static_box(Vector3(px, 1.85, Z_BREEZE_N + 0.14), Vector3(0.46, 3.70, 0.28), "mullion_white", true)
		_add_static_box(Vector3(px, 1.85, Z_BREEZE_S - 0.14), Vector3(0.46, 3.70, 0.28), "mullion_white", true)
		_add_static_box(Vector3(px, 3.68, b_mid_z), Vector3(0.48, 0.30, b_w + 0.16), "mullion_white", true)

	# Breezeway Interior Side Walls (North Z=63.6 & South Z=67.8) with Wide Walkable Doorways & Ramps into 1F!
	var b_wall_h: float = BASE_Y + FLOOR_H - 0.30 # 4.00m
	var b_wall_cy: float = b_wall_h * 0.5
	var bw_n: int = _destruction.register_wall_box(BUILDING_ID, Vector3(X_MID, b_wall_cy, Z_BREEZE_N), Vector3(WIDTH_X - 0.8, b_wall_h, 0.28), "concrete", 0.0, 0.46, 0.36, true, true, [Rect2(5.2, 0.0, 2.6, 2.8)])
	var bw_s: int = _destruction.register_wall_box(BUILDING_ID, Vector3(X_MID, b_wall_cy, Z_BREEZE_S), Vector3(WIDTH_X - 0.8, b_wall_h, 0.28), "concrete", 0.0, 0.46, 0.36, true, true, [Rect2(5.2, 0.0, 2.8, 2.8)])
	_destruction.register_wing_panel("sgy_north_wing", bw_n, false, 0)
	# Smooth low entry ramps from breezeway floor (Y=0.06) up into 1F North Room & 1F Central Lobby (Y=0.45)
	_add_stair_ramp(Vector3(95.0, 0.06, Z_BREEZE_N + 0.9), Vector3(95.0, BASE_Y, Z_BREEZE_N - 0.5), 2.5)
	_add_stair_ramp(Vector3(95.1, 0.06, Z_BREEZE_S - 0.9), Vector3(95.1, BASE_Y, Z_BREEZE_S + 0.5), 2.7)


# ---------------------------------------------------------------------------
# 2. 100% Destructible Floor Slabs (2F-5F & 5F Roof) + Parapets & White Cornices
#    Leaves 100% OPEN stairwell shaft at X[+98.0..+104.2], Z[+70.4..+78.4]!
# ---------------------------------------------------------------------------
func _build_destructible_slabs_and_roof() -> void:
	var slab_t: float = 0.28
	var north_len: float = Z_ATRIUM_N - Z_MIN # 18.3m
	var north_cz: float = (Z_MIN + Z_ATRIUM_N) * 0.5 # 59.05
	var south_len: float = Z_MAX - Z_SOUTH_START # 17.7m
	var south_cz: float = (Z_SOUTH_START + Z_MAX) * 0.5 # 90.05
	var core_len: float = Z_SOUTH_START - Z_ATRIUM_N # 13.0m (68.2..81.2)
	var core_cz: float = (Z_ATRIUM_N + Z_SOUTH_START) * 0.5 # 74.7

	for f in range(1, NUM_FLOORS + 1):
		var fy: float = BASE_Y + float(f) * FLOOR_H
		var is_roof: bool = (f == NUM_FLOORS)
		var slab_mat: String = "concrete" if is_roof else "terrazzo"

		# Subtle architectural horizontal floor bands matching real SGY facade
		_add_destructible_trim_belt("sgy_north_wing", f, Vector3(X_MIN, fy, north_cz), north_len, -PI * 0.5, "red_brick")
		_add_destructible_trim_belt("sgy_north_wing", f, Vector3(X_MAX, fy, north_cz), north_len, PI * 0.5, "concrete")
		_add_destructible_trim_belt("sgy_north_wing", f, Vector3(X_MID, fy, Z_MIN), WIDTH_X, 0.0, "red_brick")

		_add_destructible_trim_belt("sgy_south_wing", f, Vector3(X_MIN, fy, south_cz), south_len, -PI * 0.5, "concrete")
		_add_destructible_trim_belt("sgy_south_wing", f, Vector3(X_MAX, fy, south_cz), south_len, PI * 0.5, "concrete")
		_add_destructible_trim_belt("sgy_south_wing", f, Vector3(X_MID, fy, Z_MAX), WIDTH_X, 0.0, "concrete")

		# Crisp thin white reveal lines across Red-Brick Transition Bay (Z=77.8..81.2) & Atrium Side Cheeks!
		_add_destructible_trim_belt("", f, Vector3(X_MIN - 0.05, fy, 79.5), 3.4, -PI * 0.5, "mullion_white")
		_add_destructible_trim_belt("", f, Vector3((X_PROJ + X_MIN) * 0.5, fy, Z_ATRIUM_N - 0.04), X_MIN - X_PROJ + 0.1, 0.0, "mullion_white")
		_add_destructible_trim_belt("", f, Vector3((X_PROJ + X_MIN) * 0.5, fy, Z_ATRIUM_S + 0.04), X_MIN - X_PROJ + 0.1, 0.0, "mullion_white")

		# North Wing Floor Slab (Z[50.2..68.2]): 100% fine-destructible!
		var ns_id: int = _destruction.register_floor_slab(BUILDING_ID, Vector3(X_MID, fy - slab_t * 0.5, 59.2), WIDTH_X - 0.6, 18.0, slab_t, slab_mat, 0.78)
		_destruction.set_panel_block_hp(ns_id, 58.0)
		_destruction.register_wing_panel("sgy_north_wing", ns_id, false, f)

		# South Wing Floor Slab (Z[81.2..98.6]): 100% fine-destructible!
		var ss_id: int = _destruction.register_floor_slab(BUILDING_ID, Vector3(X_MID, fy - slab_t * 0.5, 89.9), WIDTH_X - 0.6, 17.4, slab_t, slab_mat, 0.78)
		_destruction.set_panel_block_hp(ss_id, 58.0)
		_destruction.register_wing_panel("sgy_south_wing", ss_id, false, f)

		# Central Core Floor Slab (Z[68.2..81.2]): split cleanly around OPEN stairwell shaft X[98.0..104.2], Z[70.4..78.4]!
		# West Lobby Deck X[88.6..98.0], Z[68.2..81.2]
		var lw_id: int = _destruction.register_floor_slab(BUILDING_ID, Vector3(93.3, fy - slab_t * 0.5, core_cz), 9.4, core_len, slab_t, slab_mat, 0.76)
		_destruction.set_panel_block_hp(lw_id, 58.0)
		# Projecting Glass Atrium Bay Deck X[86.7..88.6], Z[68.3..77.7]
		var lp_id: int = _destruction.register_floor_slab(BUILDING_ID, Vector3((X_PROJ + X_MIN) * 0.5 + 0.05, fy - slab_t * 0.5, Z_ATRIUM_MID), (X_MIN - X_PROJ) - 0.1, 9.4, slab_t, slab_mat, 0.72)
		if lp_id >= 0:
			_destruction.set_panel_block_hp(lp_id, 58.0)
		# North & South narrow strips flanking East stairwell shaft
		var ln_id: int = _destruction.register_floor_slab(BUILDING_ID, Vector3(101.25, fy - slab_t * 0.5, 69.3), 6.5, 2.2, slab_t, slab_mat, 0.72)
		var ls_id: int = _destruction.register_floor_slab(BUILDING_ID, Vector3(101.25, fy - slab_t * 0.5, 79.8), 6.5, 2.8, slab_t, slab_mat, 0.72)
		if ln_id >= 0:
			_destruction.set_panel_block_hp(ln_id, 58.0)
		if ls_id >= 0:
			_destruction.set_panel_block_hp(ls_id, 58.0)

	# 5F Flat Roof Parapets & Signature Bold White/Light-Grey Top Cornice Fascia (Y = 19.70..20.90)
	var ph: float = PARAPET_TOP_Y - ROOF_Y
	var py: float = ROOF_Y + ph * 0.5

	# North Wing Parapets: West & North terracotta red brick; East bold pale concrete cornice (matches sgy_front_1!)
	var p_nw := _destruction.register_wall_box(BUILDING_ID, Vector3(X_MIN + 0.18, py, north_cz), Vector3(north_len, ph, 0.36), "red_brick", -PI * 0.5, 0.48, 0.38)
	var p_ne := _destruction.register_wall_box(BUILDING_ID, Vector3(X_MAX - 0.18, py, north_cz), Vector3(north_len, ph + 0.18, 0.44), "concrete", PI * 0.5, 0.48, 0.38)
	var p_nn := _destruction.register_wall_box(BUILDING_ID, Vector3(X_MID, py, Z_MIN + 0.18), Vector3(WIDTH_X - 0.4, ph, 0.36), "red_brick", 0.0, 0.48, 0.38)
	for pid in [p_nw, p_ne, p_nn]:
		_destruction.register_wing_panel("sgy_north_wing", pid, false, NUM_FLOORS)

	# South Wing Parapets: Bold bright-white projecting top cornice fascia on West + crisp pale concrete East/South!
	var p_sw := _destruction.register_wall_box(BUILDING_ID, Vector3(X_MIN - 0.08, py + 0.08, south_cz), Vector3(south_len + 0.2, ph + 0.22, 0.52), "mullion_white", -PI * 0.5, 0.48, 0.38)
	var p_se := _destruction.register_wall_box(BUILDING_ID, Vector3(X_MAX - 0.18, py + 0.05, south_cz), Vector3(south_len + 0.2, ph + 0.18, 0.46), "concrete", PI * 0.5, 0.48, 0.38)
	var p_ss := _destruction.register_wall_box(BUILDING_ID, Vector3(X_MID, py, Z_MAX - 0.18), Vector3(WIDTH_X - 0.4, ph, 0.36), "concrete", 0.0, 0.48, 0.38)
	for pid in [p_sw, p_se, p_ss]:
		_destruction.register_wing_panel("sgy_south_wing", pid, false, NUM_FLOORS)

	# Central Glass Atrium Projecting White Crown Cornice (Y = 19.70..21.15) & Red-Brick Transition Parapet
	_destruction.register_wall_box(BUILDING_ID, Vector3(X_PROJ - 0.08, py + 0.18, Z_ATRIUM_MID), Vector3((Z_ATRIUM_S - Z_ATRIUM_N) + 0.5, ph + 0.35, 0.56), "mullion_white", -PI * 0.5, 0.48, 0.38)
	_destruction.register_wall_box(BUILDING_ID, Vector3((X_PROJ + X_MIN) * 0.5, py + 0.18, Z_ATRIUM_N + 0.14), Vector3(X_MIN - X_PROJ + 0.2, ph + 0.35, 0.32), "mullion_white", 0.0, 0.48, 0.38)
	_destruction.register_wall_box(BUILDING_ID, Vector3((X_PROJ + X_MIN) * 0.5, py + 0.18, Z_ATRIUM_S - 0.14), Vector3(X_MIN - X_PROJ + 0.2, ph + 0.35, 0.32), "mullion_white", 0.0, 0.48, 0.38)
	_destruction.register_wall_box(BUILDING_ID, Vector3(X_MIN + 0.18, py, 79.5), Vector3(3.4, ph, 0.36), "red_brick", -PI * 0.5, 0.48, 0.38)
	_destruction.register_wall_box(BUILDING_ID, Vector3(X_MAX - 0.18, py + 0.05, core_cz), Vector3(core_len, ph + 0.18, 0.44), "concrete", PI * 0.5, 0.48, 0.38)


# ---------------------------------------------------------------------------
# 3. Columns, Asymmetric Two-Tone Facades, 5F Glass Atrium & 2F-5F Recessed Balconies!
# ---------------------------------------------------------------------------
func _build_columns_and_facades() -> void:
	# 6 Balanced Ground/Upper Structural Columns per Collapsible Wing (3 West + 3 East)
	var col_specs: Array[Dictionary] = [
		# North Wing (Red Brick structural piers aligned cleanly between the 4 upper window bays!)
		{"pos": Vector2(X_MIN, 50.1), "wing": "sgy_north_wing", "mat": "red_brick"},
		{"pos": Vector2(X_MIN, 59.05), "wing": "sgy_north_wing", "mat": "red_brick"},
		{"pos": Vector2(X_MIN, 63.4), "wing": "sgy_north_wing", "mat": "red_brick"},
		{"pos": Vector2(X_MAX, 50.1), "wing": "sgy_north_wing", "mat": "concrete"},
		{"pos": Vector2(X_MAX, 59.05), "wing": "sgy_north_wing", "mat": "concrete"},
		{"pos": Vector2(X_MAX, 63.4), "wing": "sgy_north_wing", "mat": "concrete"},
		# South Wing (Bright-White / Pale-Concrete vertical pilasters spaced evenly at 3.46m!)
		{"pos": Vector2(X_MIN - 0.16, 81.40), "wing": "sgy_south_wing", "mat": "mullion_white"},
		{"pos": Vector2(X_MIN - 0.16, 88.32), "wing": "sgy_south_wing", "mat": "mullion_white"},
		{"pos": Vector2(X_MIN - 0.16, 98.70), "wing": "sgy_south_wing", "mat": "mullion_white"},
		{"pos": Vector2(X_MAX + 0.10, 81.40), "wing": "sgy_south_wing", "mat": "concrete"},
		{"pos": Vector2(X_MAX + 0.10, 88.32), "wing": "sgy_south_wing", "mat": "concrete"},
		{"pos": Vector2(X_MAX + 0.10, 98.70), "wing": "sgy_south_wing", "mat": "concrete"},
	]
	for ci in range(col_specs.size()):
		var cs: Dictionary = col_specs[ci]
		var pt: Vector2 = cs["pos"] as Vector2
		var wid: String = str(cs["wing"])
		var mat_k: String = str(cs["mat"])
		for pf in range(NUM_FLOORS):
			var by: float = BASE_Y + float(pf) * FLOOR_H
			_destruction.register_structural_column(wid, BUILDING_ID, "sgy_c%d_f%d" % [ci, pf], Vector3(pt.x, by, pt.y), 0.56, FLOOR_H, 0.56, mat_k, pf, (pf == 0 and wid != ""))

	# Intermediate Signature Full-Height Bright-White Pilasters on South Wing West Face (6 evenly spaced fins -> 5 clean bays!)
	var south_west_fins: Array[float] = [84.86, 91.78, 95.24]
	for fi in range(south_west_fins.size()):
		var fz: float = south_west_fins[fi]
		for pf in range(NUM_FLOORS):
			var by: float = BASE_Y + float(pf) * FLOOR_H
			_destruction.register_structural_column("sgy_south_wing", BUILDING_ID, "sgy_sw_fin_%d_%d" % [fi, pf], Vector3(X_MIN - 0.18, by, fz), 0.44, FLOOR_H, 0.42, "mullion_white", pf, false)

	# 5 Full-Height Crisp Bright-White Vertical Pilasters across the Projecting Central Glass Atrium (4 sleek glass bays!)
	var atrium_fins: Array[float] = [68.42, 70.71, 73.00, 75.29, 77.58]
	for ai in range(atrium_fins.size()):
		var az: float = atrium_fins[ai]
		for pf in range(NUM_FLOORS):
			var by: float = BASE_Y + float(pf) * FLOOR_H
			_destruction.register_structural_column("", BUILDING_ID, "sgy_atr_fin_%d_%d" % [ai, pf], Vector3(X_PROJ - 0.08, by, az), 0.44, FLOOR_H, 0.36, "mullion_white", pf, false)

	# Full-Height Pale-Concrete Vertical Pilasters across East Rear Facade (matches sgy_front_1.png!)
	var east_fins: Array[float] = [53.4, 60.1, 68.1, 74.5, 85.4, 94.4]
	for ei in range(east_fins.size()):
		var ez: float = east_fins[ei]
		var ewing: String = "sgy_north_wing" if ez < Z_ATRIUM_N else ("sgy_south_wing" if ez > Z_SOUTH_START else "")
		for pf in range(NUM_FLOORS):
			var by: float = BASE_Y + float(pf) * FLOOR_H
			_destruction.register_structural_column(ewing, BUILDING_ID, "sgy_e_fin_%d_%d" % [ei, pf], Vector3(X_MAX + 0.10, by, ez), 0.42, FLOOR_H, 0.42, "concrete", pf, false)

	var north_len: float = Z_ATRIUM_N - Z_MIN # 18.3m
	var north_cz: float = (Z_MIN + Z_ATRIUM_N) * 0.5 # 59.05
	var south_len: float = Z_MAX - Z_SOUTH_START # 17.7m
	var south_cz: float = (Z_SOUTH_START + Z_MAX) * 0.5 # 90.05

	for f in range(NUM_FLOORS):
		var fy: float = BASE_Y + float(f) * FLOOR_H
		var wh: float = FLOOR_H - 0.28
		var wcy: float = fy + wh * 0.5
		var is_gnd: bool = (f == 0)

		# --- A. NORTH TERRACOTTA RED-BRICK WING (Z=49.9..68.2) ---
		if f == 0:
			# 1F West & East: solid red brick ONLY North of Breezeway (Z=49.9..63.6); Z=63.6..67.8 is OPEN tunnel!
			var g_len: float = Z_BREEZE_N - Z_MIN # 13.7m
			var g_cz: float = (Z_MIN + Z_BREEZE_N) * 0.5 # 56.75
			_build_windowed_wall(Vector3(X_MIN, wcy, g_cz), g_len, wh, 0.36, -PI * 0.5, 3, "red_brick", "sgy_north_wing", f, true, false)
			_build_windowed_wall(Vector3(X_MAX, wcy, g_cz), g_len, wh, 0.36, PI * 0.5, 3, "red_brick", "sgy_north_wing", f, true, false)
		else:
			# 2F-5F West: Full 4-bay wide-window red-brick facade (clean flush look, NO white balcony rails on West North Wing!)
			_build_windowed_wall(Vector3(X_MIN, wcy, north_cz), north_len, wh, 0.36, -PI * 0.5, 4, "red_brick", "sgy_north_wing", f, false, false)
			# 2F-5F East Rear: Red-brick wall with recessed horizontal 3-bar balcony rails (matches sgy_front_1.png!)
			_build_windowed_wall(Vector3(X_MAX, wcy, north_cz), north_len, wh, 0.36, PI * 0.5, 4, "red_brick", "sgy_north_wing", f, false, true)
		# North Gable End (Z=49.9): 5F Terracotta Red Brick with 3 crisp window columns (matches sgy_iso.png!)
		_build_windowed_wall(Vector3(X_MID, wcy, Z_MIN), WIDTH_X - 0.6, wh, 0.36, 0.0, 3, "red_brick", "sgy_north_wing", f, is_gnd, false)

		# --- B. SOUTH PALE LIGHT-GREY CONCRETE BALCONY WING (Z=81.2..98.9) ---
		# West Front: Pale light-grey concrete + 5 bays; 2F-5F have recessed horizontal 3-bar steel balconies!
		var s_balc: bool = (f >= 1)
		_build_windowed_wall(Vector3(X_MIN + (0.28 if s_balc else 0.0), wcy, south_cz), south_len, wh, 0.34, -PI * 0.5, 5, "concrete", "sgy_south_wing", f, is_gnd, s_balc)
		# East Rear: Pale light-grey concrete + 5 bays with 2F-5F recessed balconies (matches sgy_front_1.png!)
		_build_windowed_wall(Vector3(X_MAX - (0.24 if s_balc else 0.0), wcy, south_cz), south_len, wh, 0.34, PI * 0.5, 5, "concrete", "sgy_south_wing", f, is_gnd, s_balc)
		# South End Wall (Z=98.9): Pale light-grey concrete with 3 window columns
		_build_windowed_wall(Vector3(X_MID, wcy, Z_MAX), WIDTH_X - 0.6, wh, 0.36, 0.0, 3, "concrete", "sgy_south_wing", f, is_gnd, false)

		# --- C. CENTRAL PROJECTING GLASS ATRIUM TOWER (Z=68.2..77.8, X_PROJ=86.6) & RED-BRICK TRANSITION BAY (Z=77.8..81.2) ---
		# Red-brick projecting side cheeks (North Z=68.2 & South Z=77.8, X=86.6..88.5)
		_destruction.register_wall_box(BUILDING_ID, Vector3((X_PROJ + X_MIN) * 0.5, wcy, Z_ATRIUM_N), Vector3(X_MIN - X_PROJ, wh, 0.28), "red_brick", 0.0, 0.44, 0.36)
		_destruction.register_wall_box(BUILDING_ID, Vector3((X_PROJ + X_MIN) * 0.5, wcy, Z_ATRIUM_S), Vector3(X_MIN - X_PROJ, wh, 0.28), "red_brick", 0.0, 0.44, 0.36)
		# Solid Terracotta Red-Brick Transition Bay (Z=77.8..81.2, X=88.5) between Atrium and Grey South Wing!
		_destruction.register_wall_box(BUILDING_ID, Vector3(X_MIN, wcy, 79.5), Vector3(3.4, wh, 0.36), "red_brick", -PI * 0.5, 0.46, 0.38)

		# Projecting West Glass Curtain Wall (X = X_PROJ = 86.6, Z[68.2..77.8]):
		if f == 0:
			# 1F: Glass curtain north of stair + open 1F ground doorway on South flank (Z=75.6..77.6) for direct 1F entry!
			_destruction.register_wall_box(BUILDING_ID, Vector3(X_PROJ, wcy, 71.9), Vector3(7.2, wh, 0.14), "glass_window", -PI * 0.5, 0.46, 0.40)
		elif f == 1:
			# 2F Main Grand Staircase Foyer Entrance: Wide open 3.8m doorway at Z[71.1..74.9] flanked by full glass!
			_destruction.register_wall_box(BUILDING_ID, Vector3(X_PROJ, wcy, 69.65), Vector3(2.8, wh, 0.14), "glass_window", -PI * 0.5, 0.46, 0.40)
			_destruction.register_wall_box(BUILDING_ID, Vector3(X_PROJ, wcy, 76.35), Vector3(2.8, wh, 0.14), "glass_window", -PI * 0.5, 0.46, 0.40)
			_destruction.register_wall_box(BUILDING_ID, Vector3(X_PROJ, fy + 3.15, Z_ATRIUM_MID), Vector3(3.8, 0.72, 0.14), "glass_window", -PI * 0.5, 0.46, 0.40)
		else:
			# 3F-5F: Full-width sleek dark glass curtain wall behind the 5 bright-white vertical pilasters!
			_destruction.register_wall_box(BUILDING_ID, Vector3(X_PROJ, wcy, Z_ATRIUM_MID), Vector3(9.2, wh, 0.14), "glass_window", -PI * 0.5, 0.48, 0.42)

		# East Rear Wall of Central Core (Z=68.2..81.2): North half red-brick, South half pale grey concrete (exact split in sgy_front_1!)
		_build_windowed_wall(Vector3(X_MAX, wcy, 71.35), 6.3, wh, 0.36, PI * 0.5, 2, "red_brick", "", f, false, (f >= 1))
		_build_windowed_wall(Vector3(X_MAX, wcy, 77.85), 6.7, wh, 0.36, PI * 0.5, 2, "concrete", "", f, false, (f >= 1))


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
	is_ground_support: bool,
	with_balcony_rail: bool = false
) -> void:
	var b := Basis(Vector3.UP, yaw_rad)
	var origin := center - b * Vector3(width * 0.5, height * 0.5, 0.0)
	var openings: Array = []
	var step: float = width / float(maxi(1, win_count))
	var win_w: float = clampf(step * 0.74, 1.85, 3.15)
	var win_h: float = 2.25 if with_balcony_rail else 2.15
	var sill_y: float = 0.68 if with_balcony_rail else 0.85

	if win_count > 0:
		for i in range(win_count):
			var u_mid: float = (float(i) + 0.5) * step
			openings.append(Rect2(u_mid - win_w * 0.5, sill_y, win_w, win_h))

	var pid: int = _destruction.register_wall_panel(BUILDING_ID, origin, b, width, height, thickness, mat_key, 0.44, 0.36, false, true, true, openings)
	if wing_id != "":
		_destruction.register_wing_panel(wing_id, pid, is_ground_support, floor_idx)

	if win_count > 0:
		for i in range(win_count):
			var u_mid: float = (float(i) + 0.5) * step
			var wpos := origin + b * Vector3(u_mid, sill_y + win_h * 0.5, 0.0)
			_add_3d_recessed_window_frame(wpos, win_w, win_h, thickness + 0.08, yaw_rad, pid, openings[i] as Rect2, wing_id, floor_idx, with_balcony_rail)
		var g_pid: int = _destruction.register_window_glass_batch(BUILDING_ID, origin, b, width, height, openings, "glass_window", 0.44, 0.40)
		if wing_id != "":
			_destruction.register_wing_panel(wing_id, g_pid, false, floor_idx)

	# Authentic 2F-5F Recessed Horizontal 3-Bar Steel Balcony Railing + Narrow Balcony Deck!
	if with_balcony_rail:
		var out_n: Vector3 = b.z # Normal pointing outward from facade
		var rail_root := Node3D.new()
		rail_root.position = center + Vector3(0.0, -height * 0.5, 0.0) + out_n * (thickness * 0.5 + 0.24)
		rail_root.rotation.y = yaw_rad
		_decor_root.add_child(rail_root)
		# Balcony slab lip
		_add_child_box(rail_root, Vector3(0.0, 0.06, -0.14), Vector3(width - 0.16, 0.12, 0.44), "concrete")
		# 3 crisp horizontal dark-steel railing bars (Y = 0.36, 0.68, 1.00m) + vertical balusters
		for ry in [0.36, 0.68, 1.00]:
			_add_child_box(rail_root, Vector3(0.0, ry, 0.06), Vector3(width - 0.18, 0.045, 0.045), "mullion_black")
		var post_cnt: int = maxi(4, int(round(width / 1.8)))
		for pi in range(post_cnt + 1):
			var px: float = -width * 0.5 + 0.12 + float(pi) * ((width - 0.24) / float(post_cnt))
			_add_child_box(rail_root, Vector3(px, 0.52, 0.06), Vector3(0.045, 1.00, 0.045), "mullion_black")
		var r_body := _create_prop_body(rail_root.position + Vector3(0.0, 0.52, 0.0), Vector3(width - 0.2, 1.0, 0.22), yaw_rad)
		_destruction.register_destructible_prop(BUILDING_ID, r_body, rail_root, 34.0, "mullion_black", Vector3(width * 0.4, 0.6, 0.18), 26.0, pid, Rect2(0.0, 0.0, width, 1.2))
		if wing_id != "":
			_destruction.register_wing_prop(wing_id, r_body, floor_idx, false, 0)


func _add_3d_recessed_window_frame(
	center: Vector3,
	w: float,
	h: float,
	d: float,
	yaw_rad: float,
	support_panel_id: int,
	support_rect: Rect2,
	wing_id: String,
	floor_idx: int,
	is_balcony_bay: bool = false
) -> void:
	var frame_root := Node3D.new()
	frame_root.position = center
	frame_root.rotation.y = yaw_rad
	_decor_root.add_child(frame_root)

	var bar: float = 0.085
	var trim_mat: String = "concrete" if is_balcony_bay else "mullion_black"
	_add_child_box(frame_root, Vector3(0.0, h * 0.5 + 0.025, 0.04), Vector3(w + 0.18, bar * 1.4, d + 0.10), trim_mat)
	_add_child_box(frame_root, Vector3(0.0, -h * 0.5 - 0.025, 0.05), Vector3(w + 0.22, bar * 1.5, d + 0.14), "concrete")
	_add_child_box(frame_root, Vector3(-w * 0.5, 0.0, 0.0), Vector3(bar, h, d), "mullion_black")
	_add_child_box(frame_root, Vector3(0.0, 0.0, 0.0), Vector3(bar * 0.72, h, d * 0.84), "mullion_black")
	_add_child_box(frame_root, Vector3(w * 0.5, 0.0, 0.0), Vector3(bar, h, d), "mullion_black")
	_add_child_box(frame_root, Vector3(0.0, h * 0.22, 0.0), Vector3(w, bar * 0.72, d * 0.84), "mullion_black")

	var body := StaticBody3D.new()
	body.collision_mask = 0
	body.position = center
	body.rotation.y = yaw_rad
	_add_collider_box(body, Vector3(0.0, h * 0.5, 0.0), Vector3(w + 0.14, 0.12, d))
	_add_collider_box(body, Vector3(0.0, -h * 0.5, 0.0), Vector3(w + 0.14, 0.12, d))
	_add_collider_box(body, Vector3(-w * 0.5, 0.0, 0.0), Vector3(0.10, h, d))
	_add_collider_box(body, Vector3(w * 0.5, 0.0, 0.0), Vector3(0.10, h, d))
	_static_root.add_child(body)

	_destruction.register_destructible_prop(BUILDING_ID, body, frame_root, 34.0, "mullion_black", Vector3(w * 0.48, h * 0.44, d), 28.0, support_panel_id, support_rect)
	if wing_id != "":
		_destruction.register_wing_prop(wing_id, body, floor_idx, false, 0)


# ---------------------------------------------------------------------------
# 4. Iconic Grand Broad Granite Staircase to 2F Main Foyer + 1F Side Door + Internal 1F->5F->Roof Stairs!
#    (Clean architectural white entrance canopy fascia — ZERO abrupt floating text plaques!)
# ---------------------------------------------------------------------------
func _build_grand_staircase_and_internal_stairs() -> void:
	var f2_y: float = BASE_Y + FLOOR_H # 4.30m exact 2F floor height!
	var stair_w: float = 6.0
	var x_apron_w: float = 76.6
	var x_foot: float = 78.6
	var x_top: float = 84.8 # 6.2m run for 4.30m rise -> smooth 34.7 deg climb!

	# Paved Granite Forecourt Apron connecting 天使路 sidewalk to foot of Grand Staircase
	_add_static_box(Vector3((x_apron_w + x_foot) * 0.5, 0.03, Z_ATRIUM_MID), Vector3(x_foot - x_apron_w + 0.4, 0.06, stair_w + 1.0), "granite_plaza", true)

	# Elevated 2nd-Floor Broad Entrance Landing Terrace (X[84.8..86.8], Z[69.7..76.3], Y=4.30m) — 100% DESTRUCTIBLE!
	var land_mi := _add_static_box(Vector3(85.8, f2_y * 0.5, Z_ATRIUM_MID), Vector3(2.0, f2_y, stair_w + 0.6), "concrete", true)
	_add_child_box(land_mi, Vector3(0.0, f2_y * 0.5 + 0.02, 0.0), Vector3(2.1, 0.05, stair_w + 0.7), "granite_plaza")

	# 18 Solid Physical Granite Steps split into 3 DESTRUCTIBLE ascending segments (steps 0..5, 6..11, 12..17)!
	# Each segment keeps a smooth tilted walk ramp + strictly recessed solid step cores underneath (ZERO snag, 100% blastable!)
	var steps: int = 18
	var run_len: float = x_top - x_foot
	var tread: float = run_len / float(steps)
	var pitch_rad: float = atan2(f2_y - 0.02, run_len + 0.20)
	for seg_idx in range(3):
		var s0: int = seg_idx * 6
		var s1: int = s0 + 6
		var seg_root := Node3D.new()
		seg_root.name = "SGYGrandStairSeg_%d" % seg_idx
		_decor_root.add_child(seg_root)

		var seg_sb := StaticBody3D.new()
		seg_sb.name = "SGYGrandStairBody_%d" % seg_idx
		seg_sb.collision_mask = 0
		var seg_x0: float = x_foot + float(s0) * tread - (0.10 if seg_idx == 0 else 0.0)
		var seg_x1: float = x_foot + float(s1) * tread + (0.10 if seg_idx == 2 else 0.0)
		var seg_y0: float = 0.06 + (f2_y - 0.02) * (float(s0) / float(steps))
		var seg_y1: float = 0.06 + (f2_y - 0.02) * (float(s1) / float(steps))
		var seg_mid := Vector3((seg_x0 + seg_x1) * 0.5, (seg_y0 + seg_y1) * 0.5, Z_ATRIUM_MID)
		seg_sb.position = seg_mid

		# Segment smooth ramp collider
		var seg_span: float = Vector2(seg_x1 - seg_x0, seg_y1 - seg_y0).length()
		var ramp_cs := CollisionShape3D.new()
		var ramp_bsh := BoxShape3D.new()
		ramp_bsh.size = Vector3(seg_span + 0.14, 0.20, stair_w)
		ramp_cs.shape = ramp_bsh
		ramp_cs.position = Vector3(0.0, -0.10, 0.0)
		ramp_cs.rotation.z = pitch_rad
		seg_sb.add_child(ramp_cs)

		for s in range(s0, s1):
			var sh: float = f2_y * (float(s + 1) / float(steps))
			var sx: float = x_foot + (float(s) + 0.5) * tread
			_add_child_box(seg_root, Vector3(sx, sh * 0.5, Z_ATRIUM_MID), Vector3(tread + 0.03, sh, stair_w), "granite_plaza")
			_add_child_box(seg_root, Vector3(sx - tread * 0.44, sh + 0.006, Z_ATRIUM_MID), Vector3(0.05, 0.014, stair_w + 0.02), "concrete_dark")
			var lower_h: float = f2_y * (float(s) / float(steps)) - 0.06
			if lower_h >= 0.10:
				var core_cs := CollisionShape3D.new()
				var core_bsh := BoxShape3D.new()
				core_bsh.size = Vector3(tread + 0.04, lower_h, stair_w)
				core_cs.shape = core_bsh
				core_cs.position = Vector3(sx - seg_mid.x, lower_h * 0.5 - seg_mid.y, 0.0)
				seg_sb.add_child(core_cs)

		_static_root.add_child(seg_sb)
		_destruction.register_destructible_prop(BUILDING_ID, seg_sb, seg_root, 78.0, "granite_plaza", Vector3(1.0, 0.72, 1.0), 70.0)

	# Flanking Physical Destructible Concrete Cheek Walls + Launchable Stainless-Steel Handrails on Both Sides!
	var steel_mat: Material = _al.call("get_material", "steel_silver")
	for side_z in [-1.0, 1.0]:
		var cz: float = Z_ATRIUM_MID + side_z * (stair_w * 0.5 + 0.16)
		var cheek_len: float = Vector2(run_len, f2_y).length()
		var cheek_pitch: float = atan2(f2_y, run_len)
		var cheek_center := Vector3((x_foot + x_top) * 0.5, f2_y * 0.5 + 0.18, cz)
		var cheek_size := Vector3(cheek_len + 0.25, 0.72, 0.26)
		# Sloped concrete cheek wall (solid + destructible!)
		var cheek_mi := MeshInstance3D.new()
		var cheek_bm := BoxMesh.new()
		cheek_bm.size = cheek_size
		cheek_mi.mesh = cheek_bm
		cheek_mi.material_override = _al.call("get_material", "concrete")
		cheek_mi.position = cheek_center
		cheek_mi.rotation.z = cheek_pitch
		_decor_root.add_child(cheek_mi)
		var cheek_body := StaticBody3D.new()
		cheek_body.collision_mask = 0
		cheek_body.position = cheek_center
		cheek_body.rotation.z = cheek_pitch
		_add_collider_box(cheek_body, Vector3.ZERO, cheek_size)
		_static_root.add_child(cheek_body)
		_destruction.register_destructible_prop(BUILDING_ID, cheek_body, cheek_mi, 68.0, "concrete", Vector3(1.1, 0.65, 0.30), 65.0)

		# Ascending stainless steel handrail assembly (solid + blastable Jolt RigidBody3D!)
		var rail_root := Node3D.new()
		rail_root.position = Vector3((x_foot + x_top) * 0.5, f2_y * 0.5 + 0.83, cz)
		rail_root.rotation.z = cheek_pitch
		_decor_root.add_child(rail_root)
		for rh_off in [0.15, -0.15]:
			var rail_mi := MeshInstance3D.new()
			var rail_bm := BoxMesh.new()
			rail_bm.size = Vector3(cheek_len + 0.3, 0.05, 0.05)
			rail_mi.mesh = rail_bm
			rail_mi.material_override = steel_mat
			rail_mi.position = Vector3(0.0, rh_off, 0.0)
			rail_root.add_child(rail_mi)
		var rail_body := StaticBody3D.new()
		rail_body.collision_mask = 0
		rail_body.position = rail_root.position
		rail_body.rotation.z = cheek_pitch
		_add_collider_box(rail_body, Vector3.ZERO, Vector3(cheek_len + 0.3, 0.38, 0.14))
		_static_root.add_child(rail_body)
		_destruction.register_launchable_prop(BUILDING_ID, rail_body, rail_root, 32.0, "steel_silver", Vector3(cheek_len * 0.45, 0.36, 0.16), 28.0, Vector3.ZERO, "metal")

		# Upper terrace guard railing at X[84.8..86.6] (solid + blastable!)
		var guard_root := Node3D.new()
		guard_root.position = Vector3(85.7, f2_y + 0.52, cz)
		_decor_root.add_child(guard_root)
		_add_child_box(guard_root, Vector3(0.0, 0.44, 0.0), Vector3(1.85, 0.05, 0.05), "steel_silver")
		_add_child_box(guard_root, Vector3(0.0, 0.06, 0.0), Vector3(1.85, 0.04, 0.04), "steel_silver")
		_add_child_box(guard_root, Vector3(-0.85, -0.02, 0.0), Vector3(0.05, 1.00, 0.05), "steel_silver")
		var guard_body := _create_prop_body(guard_root.position, Vector3(1.85, 1.00, 0.14), 0.0)
		_destruction.register_launchable_prop(BUILDING_ID, guard_body, guard_root, 26.0, "steel_silver", Vector3(1.85, 1.00, 0.14), 22.0, Vector3.ZERO, "metal")

		# Flanking Classic Black Campus Entrance Lamps at Staircase Foot (blastable dynamic physics!)
		var lamp_pos := Vector3(x_foot + 0.85, 0.0, Z_ATRIUM_MID + side_z * (stair_w * 0.5 + 1.05))
		var lamp: Node3D = _al.call("instantiate_scene", "street_lamp")
		if lamp != null:
			lamp.position = lamp_pos
			lamp.scale = Vector3.ONE * 0.84
			_decor_root.add_child(lamp)
			var l_body := _create_prop_body(lamp_pos + Vector3(0.0, 1.8, 0.0), Vector3(0.50, 3.6, 0.50), 0.0)
			_destruction.register_launchable_prop(BUILDING_ID, l_body, lamp, 26.0, "steel_silver", Vector3(0.50, 3.6, 0.50), 34.0, Vector3(0.0, 1.8, 0.0), "metal")

	# Twin Sculpted Terracotta-Pot Topiary Planters on 2F Entrance Landing (solid + launchable!)
	for pz in [70.85, 75.15]:
		var pot_pos := Vector3(85.25, f2_y, pz)
		var pot_mi := _add_decor_box_rotated(pot_pos + Vector3(0.0, 0.28, 0.0), Vector3(0.56, 0.56, 0.56), 0.0, "red_brick")
		var pot_body := _create_prop_body(pot_pos + Vector3(0.0, 0.28, 0.0), Vector3(0.56, 0.56, 0.56), 0.0)
		_destruction.register_launchable_prop(BUILDING_ID, pot_body, pot_mi, 22.0, "red_brick", Vector3(0.56, 0.56, 0.56), 24.0, Vector3.ZERO, "brick_crumble")

	# Sleek Bright-White Cantilevered 2F Entrance Canopy Fascia (Y = f2_y + 3.15 = 7.45m, ZERO floating text box!)
	_destruction.register_floor_slab(BUILDING_ID, Vector3(85.55, f2_y + 3.22, Z_ATRIUM_MID), 2.35, 10.2, 0.44, "mullion_white", 0.68)

	# 1F Ground-Level Side Entry Ramp South of Grand Staircase (Z=76.5..77.7 -> direct 1F lobby entry!)
	_add_stair_ramp(Vector3(84.4, 0.0, 76.7), Vector3(86.7, BASE_Y, 76.7), 1.9)

	# Internal Open-Shaft Double-Return Terrazzo Staircase in X[+98.0..+104.2], Z[+70.4..+78.4] (1F -> 2F -> 3F -> 4F -> 5F -> 5F Roof!)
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
	var ramp_sb := _add_stair_ramp(p_start, p_end, width, false)
	var flight_root := Node3D.new()
	flight_root.name = "SGYStairFlight"
	_decor_root.add_child(flight_root)
	var steps: int = 10
	var horiz := Vector3(p_end.x - p_start.x, 0.0, p_end.z - p_start.z)
	var yaw: float = atan2(horiz.x, horiz.z)
	var tread_d: float = horiz.length() / float(steps)
	var riser_h: float = (p_end.y - p_start.y) / float(steps)
	for i in range(steps):
		var frac: float = (float(i) + 0.5) / float(steps)
		var pos := p_start.lerp(p_end, frac)
		pos.y = p_start.y + (float(i) + 0.5) * riser_h
		var step_mi := _add_child_box(flight_root, pos, Vector3(width, riser_h * 1.15, tread_d * 1.06), "terrazzo")
		step_mi.rotation.y = yaw
	if ramp_sb != null:
		_destruction.register_destructible_prop(BUILDING_ID, ramp_sb, flight_root, 75.0, "terrazzo", Vector3(0.95, 0.65, 0.95), 62.0)


# ---------------------------------------------------------------------------
# 5. Signature Twin Rooftop Satellite Dishes & 5F Roof Stair Penthouse (matches sgy_front_2 / sgy_iso!)
# ---------------------------------------------------------------------------
func _build_rooftop_dishes_and_penthouse() -> void:
	# 5F Roof Stairwell Penthouse Shelter over X[+97.8..+104.6], Z[+70.2..+78.6] (open West onto 5F Roof!)
	var ph_roof: int = _destruction.register_floor_slab(BUILDING_ID, Vector3(101.2, ROOF_Y + 3.25, Z_MID), 6.8, 8.4, 0.24, "concrete", 0.78)
	if ph_roof >= 0:
		_destruction.set_panel_block_hp(ph_roof, 58.0)
	_destruction.register_wall_box(BUILDING_ID, Vector3(104.5, ROOF_Y + 1.6, Z_MID), Vector3(8.4, 3.2, 0.30), "red_brick", PI * 0.5, 0.56, 0.44)
	_destruction.register_wall_box(BUILDING_ID, Vector3(101.2, ROOF_Y + 1.6, 70.35), Vector3(6.6, 3.2, 0.30), "red_brick", 0.0, 0.56, 0.44)
	_destruction.register_wall_box(BUILDING_ID, Vector3(101.2, ROOF_Y + 1.6, 78.45), Vector3(6.6, 3.2, 0.30), "red_brick", 0.0, 0.56, 0.44)

	# South-East Rooftop Terracotta Mechanical Room Accent (visible on top-right skyline of sgy_front_2.png!)
	var mech_n := _destruction.register_wall_box(BUILDING_ID, Vector3(99.8, ROOF_Y + 1.15, 92.5), Vector3(6.2, 2.3, 0.28), "red_brick", 0.0, 0.56, 0.44)
	var mech_s := _destruction.register_wall_box(BUILDING_ID, Vector3(99.8, ROOF_Y + 1.15, 97.5), Vector3(6.2, 2.3, 0.28), "red_brick", 0.0, 0.56, 0.44)
	var mech_w := _destruction.register_wall_box(BUILDING_ID, Vector3(96.8, ROOF_Y + 1.15, 95.0), Vector3(5.0, 2.3, 0.28), "red_brick", -PI * 0.5, 0.56, 0.44)
	var mech_e := _destruction.register_wall_box(BUILDING_ID, Vector3(102.8, ROOF_Y + 1.15, 95.0), Vector3(5.0, 2.3, 0.28), "red_brick", PI * 0.5, 0.56, 0.44)
	var mech_r := _destruction.register_floor_slab(BUILDING_ID, Vector3(99.8, ROOF_Y + 2.36, 95.0), 6.2, 5.2, 0.22, "concrete", 0.78)
	for mpid in [mech_n, mech_s, mech_w, mech_e, mech_r]:
		if mpid >= 0:
			_destruction.register_wing_panel("sgy_south_wing", mpid, false, NUM_FLOORS)

	# Twin Iconic White Parabolic Satellite Dishes on South Wing Roof (X=94.2, Z=86.2 & Z=91.0, destructible & wing-bound!)
	var dish_mat: Material = _al.call("get_material", "mullion_white")
	var steel_mat: Material = _al.call("get_material", "steel_silver")
	for dz in [86.2, 91.0]:
		var d_root := Node3D.new()
		d_root.name = "SGYSatelliteDish"
		d_root.position = Vector3(94.2, ROOF_Y, dz)
		d_root.rotation.y = deg_to_rad(-118.0)
		_decor_root.add_child(d_root)
		# Steel mast pedestal
		var mast := MeshInstance3D.new()
		var mast_m := CylinderMesh.new()
		mast_m.top_radius = 0.14
		mast_m.bottom_radius = 0.22
		mast_m.height = 1.45
		mast_m.radial_segments = 10
		mast.mesh = mast_m
		mast.material_override = steel_mat
		mast.position = Vector3(0.0, 0.72, 0.0)
		d_root.add_child(mast)
		# Tilted Parabolic Reflector Bowl (wide shallow white dish)
		var dish := MeshInstance3D.new()
		var dish_m := CylinderMesh.new()
		dish_m.top_radius = 1.55
		dish_m.bottom_radius = 0.36
		dish_m.height = 0.42
		dish_m.radial_segments = 16
		dish.mesh = dish_m
		dish.material_override = dish_mat
		dish.position = Vector3(0.0, 1.85, 0.18)
		dish.rotation.x = deg_to_rad(52.0)
		d_root.add_child(dish)
		# Feed horn boom rod
		var boom := MeshInstance3D.new()
		var boom_m := CylinderMesh.new()
		boom_m.top_radius = 0.04
		boom_m.bottom_radius = 0.05
		boom_m.height = 1.15
		boom_m.radial_segments = 8
		boom.mesh = boom_m
		boom.material_override = steel_mat
		boom.position = Vector3(0.0, 2.25, 0.56)
		boom.rotation.x = deg_to_rad(52.0)
		d_root.add_child(boom)

		var d_body := _create_prop_body(Vector3(94.2, ROOF_Y + 1.5, dz), Vector3(2.4, 2.6, 2.4), 0.0)
		_destruction.register_launchable_prop(BUILDING_ID, d_body, d_root, 32.0, "steel_silver", Vector3(2.4, 2.6, 2.4), 52.0, Vector3(0.0, 1.5, 0.0), "metal")
		_destruction.register_wing_prop("sgy_south_wing", d_body, NUM_FLOORS, false, 0)


# ---------------------------------------------------------------------------
# 6. Enterable Classrooms, Seminar Partitions & Photoscanned Desks/Chairs (Wing-Bound!)
# ---------------------------------------------------------------------------
func _build_interiors_and_classrooms() -> void:
	for f in range(4):
		var fy: float = BASE_Y + float(f) * FLOOR_H
		var wh: float = FLOOR_H - 0.28
		var wcy: float = fy + wh * 0.5

		# Wing/Lobby partition walls with wide central doors (skip 1F North since breezeway walls occupy Z=63.6/67.8!)
		if f >= 1:
			var p_n: int = _destruction.register_wall_box(BUILDING_ID, Vector3(X_MID, wcy, Z_ATRIUM_N), Vector3(WIDTH_X - 1.2, wh, 0.24), "plaster_cream", 0.0, 0.44, 0.36, true, true, [Rect2(5.6, 0.0, 2.8, 2.6)])
			_destruction.register_wing_panel("sgy_north_wing", p_n, false, f)
			var p_nm: int = _destruction.register_wall_box(BUILDING_ID, Vector3(X_MID, wcy, 59.0), Vector3(WIDTH_X - 1.2, wh, 0.22), "plaster_sage", 0.0, 0.44, 0.36, true, true, [Rect2(1.4, 0.0, 2.4, 2.5)])
			_destruction.register_wing_panel("sgy_north_wing", p_nm, false, f)

		var p_s: int = _destruction.register_wall_box(BUILDING_ID, Vector3(X_MID, wcy, Z_SOUTH_START), Vector3(WIDTH_X - 1.2, wh, 0.24), "plaster_cream", 0.0, 0.44, 0.36, true, true, [Rect2(5.6, 0.0, 2.8, 2.6)])
		var p_sm: int = _destruction.register_wall_box(BUILDING_ID, Vector3(X_MID, wcy, 90.0), Vector3(WIDTH_X - 1.2, wh, 0.22), "plaster_sage", 0.0, 0.44, 0.36, true, true, [Rect2(1.4, 0.0, 2.4, 2.5)])
		_destruction.register_wing_panel("sgy_south_wing", p_s, false, f)
		_destruction.register_wing_panel("sgy_south_wing", p_sm, false, f)

		# Warm emissive fluorescent ceiling strips (destructible + bound to wings!)
		for lz in [54.8, 61.5, 85.6, 94.4]:
			if f == 0 and lz > 60.0 and lz < 68.0:
				continue
			var lwing: String = "sgy_north_wing" if lz < Z_MID else "sgy_south_wing"
			_add_destructible_light_strip(Vector3(X_MID, fy + wh - 0.07, lz), Vector3(0.24, 0.06, 3.4), lwing, f)

		# Furnish 1F & 2F seminar rooms with Poly Haven SchoolDesk_01 & SchoolChair_01 (bound to wings!)
		if f < 2:
			var room_specs: Array[Dictionary] = [
				{"center": Vector3(X_MID + 0.8, fy, 54.6), "wing": "sgy_north_wing"},
				{"center": Vector3(X_MID + 0.8, fy, 85.6), "wing": "sgy_south_wing"},
				{"center": Vector3(X_MID + 0.8, fy, 94.4), "wing": "sgy_south_wing"},
			]
			if f >= 1:
				room_specs.append({"center": Vector3(X_MID + 0.8, fy, 63.6), "wing": "sgy_north_wing"})
			for room_spec in room_specs:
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
# 7. Manicured Summer Courtyard Shrubs Flanking Grand Staircase & Building Facade
#    (Zero visibility_range_end + ignore_occlusion_culling = true -> NEVER disappear!)
# ---------------------------------------------------------------------------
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
		# Sculpted green hedges flanking BOTH sides of the iconic Grand Granite Staircase!
		# Keep X>=83 on South side clear for direct 1F side doorway ramp at (84.4..86.7, Z=76.7)
		for side_z in [-1.0, 1.0]:
			var sx_list: Array = [79.8, 81.8, 83.8] if side_z < 0.0 else [79.6, 81.6]
			for sx in sx_list:
				var gp := Vector3(sx, 0.0, Z_ATRIUM_MID + side_z * 4.15)
				g_xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(1.02, 0.88, 0.84)), gp))
				g_origins.append(gp)
				g_radii.append(0.76)
				g_heights.append(0.80)
		for wz in [53.2, 57.6, 61.6, 84.4, 89.2, 94.0]:
			var gp2 := Vector3(X_MIN - 1.45, 0.0, wz)
			g_xforms.append(Transform3D(Basis(Vector3.UP, PI * 0.5).scaled(Vector3(1.12, 0.84, 0.86)), gp2))
			g_origins.append(gp2)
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
		mmi.visibility_range_end = 0.0
		mmi.ignore_occlusion_culling = true
		_decor_root.add_child(mmi)
		_destruction.register_batched_foliage_group("SGYWestBoxwoodHedges", mmi, g_origins, g_radii, g_heights, "")

	if loro_hedge != null:
		var r_xforms: Array[Transform3D] = []
		var r_origins: Array[Vector3] = []
		var r_radii := PackedFloat32Array()
		var r_heights := PackedFloat32Array()
		for wz in [55.4, 59.6, 86.8, 91.6]:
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
		mmi2.visibility_range_end = 0.0
		mmi2.ignore_occlusion_culling = true
		_decor_root.add_child(mmi2)
		_destruction.register_batched_foliage_group("SGYWestLoropetalumHedges", mmi2, r_origins, r_radii, r_heights, "")

	if bx_sphere != null:
		var f2_y: float = BASE_Y + FLOOR_H
		var sp_pts: Array[Vector3] = [
			# Twin topiary globes sitting atop the 2F entrance terracotta pots!
			Vector3(85.25, f2_y + 0.48, 70.85),
			Vector3(85.25, f2_y + 0.48, 75.15),
			Vector3(X_MIN - 1.5, 0.0, 50.8),
			Vector3(X_MIN - 1.5, 0.0, 98.0),
		]
		var sp_radii := PackedFloat32Array()
		var sp_heights := PackedFloat32Array()
		var mm3 := MultiMesh.new()
		mm3.transform_format = MultiMesh.TRANSFORM_3D
		mm3.mesh = bx_sphere
		mm3.instance_count = sp_pts.size()
		for i in range(sp_pts.size()):
			var sc: float = 0.62 if i < 2 else 0.90
			mm3.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3(sc, sc * 0.96, sc)), sp_pts[i]))
			sp_radii.append(0.54 * sc)
			sp_heights.append(0.90 * sc)
		var mmi3 := MultiMeshInstance3D.new()
		mmi3.name = "SGYEntranceBoxwoodGlobes"
		mmi3.multimesh = mm3
		mmi3.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mmi3.visibility_range_end = 0.0
		mmi3.ignore_occlusion_culling = true
		_decor_root.add_child(mmi3)
		_destruction.register_batched_foliage_group("SGYEntranceBoxwoodGlobes", mmi3, sp_pts, sp_radii, sp_heights, "")


# ---------------------------------------------------------------------------
# Geometry Helpers
# ---------------------------------------------------------------------------
func _add_destructible_trim_belt(wing_id: String, floor_idx: int, center: Vector3, width: float, yaw_rad: float, mat_key: String) -> void:
	var pid: int = _destruction.register_wall_box(BUILDING_ID, center, Vector3(width, 0.30, 0.44), mat_key, yaw_rad, 0.48, 0.34, false, true)
	if pid >= 0:
		_destruction.set_panel_block_hp(pid, 50.0)
		if wing_id != "":
			_destruction.register_wing_panel(wing_id, pid, false, floor_idx)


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
		sb.collision_mask = 0
		sb.position = center
		var cs := CollisionShape3D.new()
		var bsh := BoxShape3D.new()
		bsh.size = size
		cs.shape = bsh
		sb.add_child(cs)
		_static_root.add_child(sb)
		if _destruction != null:
			var hp_est: float = clampf(maxf(size.x, maxf(size.y, size.z)) * 10.0, 56.0, 110.0)
			_destruction.register_destructible_prop(BUILDING_ID, sb, mi, hp_est, mat_key, Vector3(minf(size.x, 1.0), minf(size.y, 0.9), minf(size.z, 1.0)), 60.0)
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

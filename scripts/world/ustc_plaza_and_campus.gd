class_name USTCPlazaAndCampus
extends Node3D
## Hero #4: Guo Moruo Plaza (郭沫若广场), USTC 1958 East Campus Café, Monuments,
## Authentic USTC Streetscape, Playable Perimeter, & True-Coordinate Skyline Vistas!
## Every single landmark placed at verified 1:1 OSM + photo coordinates from Blueprint #41:
##   - Origin (0,0,0): 郭沫若先生铜像 (standing bronze figure, arms folded "抱臂而立", facing South)
##   - Z=+10.9..+29.6: Reflecting Basin (4.4m x 18.7m) with calm animated water
##   - Z=+38.7..+71.6: Maroon-coping raised planters with boxwood & deep magenta 红花继木
##   - (0.4, +83.0): Semi-circular 6-step granite Flagpole Terrace + 3 silver flagpoles (17m / 15.5m) with wind-ripple shader!
##   - X[-54.2..-34.7], Z[-1.9..+8.6]: Enterable & fine-grained destructible USTC 1958 东区咖啡馆 + outdoor cream parasols!
##   - (+51.9, +11.0): 校风纪念碑 "勤奋学习 红专并进"
##   - Scientist Busts: 华罗庚像 (-49.9, +35.8), 郭永怀像 (-49.2, +67.0), 钱临照像 (+53.7, +61.2)
##   - Roads: 勤奋路, 红专路, 郭沫若路, 天使路, 瀚海路, 中直路, 樱花大道
##   - True-Coordinate Vistas: North 眼镜湖 + 东区老北门, East 少年班学院 + 8F 第二教学楼, West 东区西大门 + I❤科大!

const CAFE_ID: String = "ustc_1958_cafe"
const PLAZA_ID: String = "guo_moruo_plaza"

const GameConfigScript = preload("res://scripts/core/game_config.gd")
const DestructionSystemScript = preload("res://scripts/world/destruction_system.gd")
const H2OAuditoriumScript = preload("res://scripts/world/ustc_h2o_auditorium.gd")

var _destruction: DestructionSystemScript
var _static_root: Node3D
var _decor_root: Node3D
var _vista_root: Node3D
var _al: Node = null


func build(destruction: DestructionSystemScript) -> void:
	name = "USTCPlazaAndCampus"
	_destruction = destruction
	_al = get_node_or_null("/root/AssetLibrary")

	_static_root = Node3D.new()
	_static_root.name = "GroundAndRoads"
	add_child(_static_root)

	_decor_root = Node3D.new()
	_decor_root.name = "PlazaMonumentsAndStreetscape"
	add_child(_decor_root)

	_vista_root = Node3D.new()
	_vista_root.name = "TrueCoordinateVistas"
	add_child(_vista_root)

	_build_ground_and_roads()
	_build_guo_moruo_plaza_surface_and_lawns()
	_build_guo_moruo_statue()
	_build_reflecting_basin_and_planters()
	_build_flagpole_terrace()
	_build_ustc_1958_cafe()
	_build_motto_stele_and_scientist_busts()
	_build_streetscape_and_perimeter()
	_build_true_coordinate_skyline_vistas()


# ---------------------------------------------------------------------------
# Continuous Campus Ground Plane (cleanly cut around H2O Pond & Glasses Lake!)
# & Authentic USTC Asphalt Roads with White Lane Lines & Stone Curbs
# ---------------------------------------------------------------------------
func _build_ground_and_roads() -> void:
	# Split ground slab around H2O Pond cutout X[+81.5..+123.5], Z[+4.0..+40.0] so pond sits cleanly at Y=-0.55m!
	# West of pond: X[-280..+81.5], Z[-290..+250]
	_add_static_box(Vector3(-99.25, -0.25, -20.0), Vector3(361.5, 0.50, 540.0), "grass", true)
	# East of pond: X[+123.5..+260], Z[-290..+250]
	_add_static_box(Vector3(191.75, -0.25, -20.0), Vector3(136.5, 0.50, 540.0), "grass", true)
	# North of pond strip: X[+81.5..+123.5], Z[-290..+4.0]
	_add_static_box(Vector3(102.5, -0.25, -143.0), Vector3(42.0, 0.50, 294.0), "grass", true)
	# South of pond strip: X[+81.5..+123.5], Z[+40.0..+250]
	_add_static_box(Vector3(102.5, -0.25, 145.0), Vector3(42.0, 0.50, 210.0), "grass", true)

	# Authentic USTC Roads (Y = +0.012m to prevent z-fighting with grass base)
	# 1. 勤奋路 (Z = -11.5, E-W separating 一教 from 郭沫若广场)
	_build_road_strip(Vector3(24.0, 0.0, -11.5), 212.0, 8.2, 0.0, true)
	# 2. 红专路 (Z = +93.0, E-W pedestrian road north of 老图书馆)
	_build_road_strip(Vector3(18.0, 0.0, 93.0), 196.0, 7.6, 0.0, false)
	# 3. 郭沫若路 (X = -77.6, N-S west boundary road)
	_build_road_strip(Vector3(-77.6, 0.0, 32.0), 260.0, 8.4, PI * 0.5, true)
	# 4. 天使路 (X = +75.3, N-S iconic plane-tree road between Plaza & 水上报告厅!)
	_build_road_strip(Vector3(75.3, 0.0, 32.0), 260.0, 8.2, PI * 0.5, true)
	# 5. 瀚海路 (Z = -93.8, E-W north of 一教 leading into 樱花大道)
	_build_road_strip(Vector3(0.0, 0.0, -93.8), 220.0, 8.4, 0.0, true)
	# 6. 中直路 (Z = +44.5, West vista axis leading straight to 东区西大门 at X=-205.6!)
	_build_road_strip(Vector3(-145.0, 0.0, 44.5), 140.0, 9.0, 0.0, true)
	# 7. 樱花大道 / 玉泉北路 (X = 0.0, Z = -93..-242, leading straight North to 东区老北门!)
	_build_road_strip(Vector3(0.0, 0.0, -168.0), 152.0, 9.2, PI * 0.5, false)


func _build_road_strip(center: Vector3, length: float, width: float, yaw_rad: float, dashed_center: bool) -> void:
	_add_decor_box_rotated(Vector3(center.x, 0.015, center.z), Vector3(length, 0.03, width), yaw_rad, "asphalt")
	var b := Basis(Vector3.UP, yaw_rad)
	# Grey granite roadside curbs
	for side in [-1.0, 1.0]:
		var curb_pos := center + b * Vector3(0.0, 0.055, side * (width * 0.5 + 0.14))
		_add_decor_box_rotated(curb_pos, Vector3(length, 0.11, 0.28), yaw_rad, "concrete")
		# Crisp white road edge lines
		var line_pos := center + b * Vector3(0.0, 0.034, side * (width * 0.5 - 0.35))
		_add_decor_box_rotated(line_pos, Vector3(length, 0.008, 0.12), yaw_rad, "mullion_white")

	if dashed_center:
		var dash_count: int = int(length / 8.0)
		for i in range(dash_count):
			var u: float = -length * 0.5 + 4.0 + float(i) * 8.0
			var dpos := center + b * Vector3(u, 0.035, 0.0)
			_add_decor_box_rotated(dpos, Vector3(3.4, 0.008, 0.13), yaw_rad, "mullion_white")


# ---------------------------------------------------------------------------
# Guo Moruo Plaza 4m x 4m Cream-Grey Granite Grid + Inlaid Terracotta-Maroon Stripes
# + Flanking Raised Lawns Behind 0.55m Dark Charcoal-Green Granite Curbs
# ---------------------------------------------------------------------------
func _build_guo_moruo_plaza_surface_and_lawns() -> void:
	# Main Plaza Granite Surface: X[-68.5..+72.5], Z[-7.9..+90.7] (141.0m x 98.6m)
	_add_decor_box_rotated(Vector3(2.0, 0.02, 41.4), Vector3(141.0, 0.04, 98.6), 0.0, "granite_plaza")

	# MultiMesh inlaid terracotta-maroon granite stripes forming the exact 4m x 4m plaza grid!
	var stripe_transforms: Array[Transform3D] = []
	# Central wide ceremonial plaza zone X[-24..+28], Z[-7.5..+90.0]
	for gx in range(-24, 32, 4):
		var t := Transform3D(Basis.IDENTITY.scaled(Vector3(0.18, 0.015, 97.5)), Vector3(float(gx), 0.044, 41.25))
		stripe_transforms.append(t)
	for gz in range(-6, 92, 4):
		var t := Transform3D(Basis.IDENTITY.scaled(Vector3(52.0, 0.015, 0.18)), Vector3(2.0, 0.044, float(gz)))
		stripe_transforms.append(t)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	mm.mesh = bm
	mm.instance_count = stripe_transforms.size()
	for i in range(stripe_transforms.size()):
		mm.set_instance_transform(i, stripe_transforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "PlazaMaroonGridStripes"
	mmi.multimesh = mm
	mmi.material_override = _al.call("get_material", "granite_maroon")
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_decor_root.add_child(mmi)

	# Flanking Raised Lawns (H = 0.55m) behind dark charcoal-green granite retaining curbs,
	# cleanly bisected by N-S walkways (X=-28, +34) & E-W spurs (Z=16, 30, 65) + leaving clear footprints
	# for USTC 1958 Café, 校风纪念碑, and 3 Scientist Bust lawn pads!
	var lawn_rects: Array[Rect2] = [
		# West side raised lawns
		Rect2(-67.0, 12.0, 36.0, 15.0),   # West-North lawn (south of 1958 Café)
		Rect2(-67.0, 33.0, 36.0, 29.0),   # West-Mid lawn (around 华罗庚像)
		Rect2(-67.0, 68.0, 36.0, 20.0),   # West-South lawn (around 郭永怀像)
		Rect2(-24.5, 18.0, 10.5, 12.0),   # Inner West-North grass bay
		Rect2(-24.5, 34.0, 10.5, 28.0),   # Inner West-Mid grass bay
		Rect2(-24.5, 68.0, 10.5, 18.0),   # Inner West-South grass bay
		# East side raised lawns
		Rect2(37.5, -5.0, 30.0, 13.0),    # East-North lawn (north of 校风纪念碑)
		Rect2(37.5, 17.0, 30.0, 12.0),    # East-Mid-North lawn
		Rect2(37.5, 33.0, 30.0, 29.0),    # East-Mid lawn (around 钱临照像)
		Rect2(37.5, 68.0, 30.0, 20.0),    # East-South lawn
		Rect2(15.0, 18.0, 15.5, 12.0),    # Inner East-North grass bay
		Rect2(15.0, 34.0, 15.5, 28.0),    # Inner East-Mid grass bay
		Rect2(15.0, 68.0, 15.5, 18.0),    # Inner East-South grass bay
	]
	for lr in lawn_rects:
		var cx: float = lr.position.x + lr.size.x * 0.5
		var cz: float = lr.position.y + lr.size.y * 0.5
		# 0.55m dark charcoal-green granite retaining curb block + vibrant lush grass top
		_add_static_box(Vector3(cx, 0.275, cz), Vector3(lr.size.x, 0.55, lr.size.y), "concrete_dark", true)
		_add_decor_box_rotated(Vector3(cx, 0.56, cz), Vector3(lr.size.x - 0.55, 0.05, lr.size.y - 0.55), 0.0, "grass")


# ---------------------------------------------------------------------------
# Origin (0, 0, 0): 郭沫若先生铜像 ("抱臂而立", H=2.8m, Facing SOUTH +Z!)
# ---------------------------------------------------------------------------
func _build_guo_moruo_statue() -> void:
	# Raised Granite Terrace: X[-10.2..+10.4], Z[-7.8..+5.0], 3 perimeter steps ascending to Y=0.45m
	_add_static_box(Vector3(0.1, 0.08, -1.4), Vector3(20.6, 0.16, 12.8), "granite_plaza", true)
	_add_static_box(Vector3(0.1, 0.23, -1.4), Vector3(19.0, 0.15, 11.4), "granite_plaza", true)
	_add_static_box(Vector3(0.1, 0.38, -1.4), Vector3(17.4, 0.15, 10.0), "granite_plaza", true)

	# Stepped Granite Pedestal (2.4m x 2.2m x 2.0m) atop terrace (Y = 0.45..2.65m)
	_add_static_box(Vector3(0.0, 0.65, 0.0), Vector3(3.4, 0.40, 3.0), "granite_maroon", true)
	_add_static_box(Vector3(0.0, 1.72, 0.0), Vector3(2.4, 1.75, 2.0), "granite_plaza", true)
	_add_static_box(Vector3(0.0, 2.65, 0.0), Vector3(2.6, 0.16, 2.2), "granite_maroon", true)

	# Front Deng Xiaoping Calligraphy Plaque: 郭沫若像 (facing SOUTH +Z!)
	var plaque: Node3D = _al.call("create_sign_node",
		"郭 沫 若 像",
		"GUO MORUO · FIRST PRESIDENT OF USTC",
		Vector2(2.0, 0.72),
		Color(0.26, 0.14, 0.13, 1.0),
		Color(0.95, 0.84, 0.46, 1.0),
		Color(0.84, 0.72, 0.38, 1.0)
	)
	plaque.position = Vector3(0.0, 1.65, 1.04)
	_decor_root.add_child(plaque)

	# Detailed Sculpted Full-Body Standing Dark-Bronze Statue (H = 2.8m, Y = 2.73..5.53m, facing SOUTH +Z!)
	var statue := Node3D.new()
	statue.name = "GuoMoruoBronzeStatue"
	statue.position = Vector3(0.0, 2.73, 0.0)
	_decor_root.add_child(statue)

	var bronze: StandardMaterial3D = _al.call("get_material", "bronze_statue")
	# Bronze plinth base under shoes
	_add_sculpt_box(statue, Vector3(0.0, 0.07, 0.0), Vector3(0.95, 0.14, 0.82), Vector3.ZERO, bronze)
	# Trousers / lower legs standing calmly shoulder-width
	_add_sculpt_cyl(statue, Vector3(-0.18, 0.62, 0.02), 0.13, 0.15, 1.02, Vector3(0.04, 0.0, 0.02), bronze)
	_add_sculpt_cyl(statue, Vector3(0.18, 0.62, -0.02), 0.13, 0.15, 1.02, Vector3(-0.04, 0.0, -0.02), bronze)
	# Sculpted scholar's long overcoat drape (classic Guo Moruo trench/Chinese tunic coat!)
	_add_sculpt_cyl(statue, Vector3(0.0, 1.28, -0.02), 0.36, 0.46, 1.18, Vector3.ZERO, bronze)
	# Broad chest & tailored shoulders
	_add_sculpt_box(statue, Vector3(0.0, 1.86, 0.0), Vector3(0.84, 0.56, 0.38), Vector3.ZERO, bronze)
	# Upper arms angling inward into iconic "抱臂而立" (arms folded across chest!)
	_add_sculpt_cyl(statue, Vector3(-0.40, 1.72, 0.08), 0.11, 0.12, 0.54, Vector3(0.35, 0.0, 0.25), bronze)
	_add_sculpt_cyl(statue, Vector3(0.40, 1.72, 0.08), 0.11, 0.12, 0.54, Vector3(0.35, 0.0, -0.25), bronze)
	# Folded forearms crossed calmly across front of chest!
	_add_sculpt_cyl(statue, Vector3(0.02, 1.56, 0.25), 0.10, 0.10, 0.68, Vector3(0.0, 0.12, PI * 0.48), bronze)
	_add_sculpt_cyl(statue, Vector3(-0.02, 1.66, 0.23), 0.095, 0.095, 0.66, Vector3(0.0, -0.10, PI * 0.52), bronze)
	# Coat collar & neck
	_add_sculpt_cyl(statue, Vector3(0.0, 2.20, 0.02), 0.14, 0.16, 0.18, Vector3.ZERO, bronze)
	# Sculpted dignified head + swept-back hair crest + glasses bridge
	var head := MeshInstance3D.new()
	var hsph := SphereMesh.new()
	hsph.radius = 0.20
	hsph.height = 0.48
	head.mesh = hsph
	head.material_override = bronze
	head.position = Vector3(0.0, 2.46, 0.03)
	statue.add_child(head)
	# Swept-back hair crown
	_add_sculpt_box(statue, Vector3(0.0, 2.63, -0.02), Vector3(0.36, 0.16, 0.34), Vector3(-0.18, 0.0, 0.0), bronze)

	# Solid collider wrapping statue figure so bullets spark cleanly on bronze!
	var sb := StaticBody3D.new()
	sb.collision_layer = GameConfigScript.LAYER_WORLD
	sb.collision_mask = 0
	sb.position = Vector3(0.0, 4.1, 0.0)
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.48
	cap.height = 2.75
	cs.shape = cap
	sb.add_child(cs)
	_static_root.add_child(sb)


# ---------------------------------------------------------------------------
# Central Spine: Reflecting Basin (Z=+10.9..+29.6) & Maroon-Coping Raised Planters
# ---------------------------------------------------------------------------
func _build_reflecting_basin_and_planters() -> void:
	# 1. Reflecting Basin: X[-2.1..+2.3], Z[+10.9..+29.6] (4.4m x 18.7m, low dark granite coping H=0.45m)
	var bx: float = 0.1
	var bz: float = 20.25
	_add_static_box(Vector3(bx - 2.2, 0.225, bz), Vector3(0.38, 0.45, 19.1), "concrete_dark", true)
	_add_static_box(Vector3(bx + 2.2, 0.225, bz), Vector3(0.38, 0.45, 19.1), "concrete_dark", true)
	_add_static_box(Vector3(bx, 0.225, 10.9), Vector3(4.8, 0.45, 0.38), "concrete_dark", true)
	_add_static_box(Vector3(bx, 0.225, 29.6), Vector3(4.8, 0.45, 0.38), "concrete_dark", true)
	_add_static_box(Vector3(bx, 0.06, bz), Vector3(4.2, 0.12, 18.5), "concrete_dark", true)

	# Calm animated water surface inside Reflecting Basin
	var basin_water := MeshInstance3D.new()
	var bp := PlaneMesh.new()
	bp.size = Vector2(4.05, 18.35)
	bp.subdivide_width = 8
	bp.subdivide_depth = 16
	basin_water.mesh = bp
	basin_water.material_override = H2OAuditoriumScript.create_animated_water_material(Color(0.08, 0.25, 0.30, 0.85), Color(0.20, 0.44, 0.50, 0.90))
	basin_water.position = Vector3(bx, 0.34, bz)
	basin_water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_decor_root.add_child(basin_water)

	# 5 subtle axial bronze water-jet nozzles along basin centerline
	for jz in [13.5, 16.8, 20.2, 23.6, 27.0]:
		_add_sculpt_cyl(_decor_root, Vector3(bx, 0.42, jz), 0.08, 0.12, 0.32, Vector3.ZERO, _al.call("get_material", "steel_silver"))

	# 2. Raised Axial Planters with Maroon Granite Coping + Dual Boxwood & Magenta 红花继木 Bands!
	# North Planter: X[-2.6..+2.2], Z[+38.7..+58.0]
	_build_maroon_planter(Vector3(-0.2, 0.0, 48.35), Vector3(4.8, 0.65, 19.3))
	# South Planter: X[-5.8..+6.8], Z[+64.6..+71.6]
	_build_maroon_planter(Vector3(0.5, 0.0, 68.1), Vector3(12.6, 0.65, 7.0))


func _build_maroon_planter(pos: Vector3, size: Vector3) -> void:
	# Dark speckled granite base + maroon granite coping trim
	_add_static_box(Vector3(pos.x, size.y * 0.5, pos.z), size, "concrete_dark", true)
	_add_static_box(Vector3(pos.x, size.y + 0.07, pos.z), Vector3(size.x + 0.18, 0.14, size.z + 0.18), "granite_maroon", true)

	# Textured AmbientCG grass/hedge base bed recessed cleanly inside the maroon granite coping (zero untextured flat blocks!)
	var turf_mat := (_al.call("get_material", "grass") as StandardMaterial3D).duplicate() as StandardMaterial3D
	turf_mat.albedo_color = Color(0.24, 0.42, 0.20, 1.0)
	turf_mat.roughness = 0.94
	turf_mat.normal_scale = 1.25
	var turf_mi := MeshInstance3D.new()
	var turf_bm := BoxMesh.new()
	turf_bm.size = Vector3(size.x - 0.34, 0.22, size.z - 0.34)
	turf_mi.mesh = turf_bm
	turf_mi.material_override = turf_mat
	turf_mi.position = Vector3(pos.x, size.y + 0.15, pos.z)
	_decor_root.add_child(turf_mi)

	# Low textured burgundy mulch/foliage core under the central 红花继木 shrubs
	var core_mat := (_al.call("get_material", "grass") as StandardMaterial3D).duplicate() as StandardMaterial3D
	core_mat.albedo_color = Color(0.42, 0.15, 0.24, 1.0)
	core_mat.roughness = 0.92
	core_mat.normal_scale = 1.25
	var core_mi := MeshInstance3D.new()
	var core_bm := BoxMesh.new()
	core_bm.size = Vector3(maxf(0.8, size.x - 1.9), 0.28, maxf(0.8, size.z - 1.9))
	core_mi.mesh = core_bm
	core_mi.material_override = core_mat
	core_mi.position = Vector3(pos.x, size.y + 0.22, pos.z)
	_decor_root.add_child(core_mi)

	# GPU-instanced clusters of real Poly Haven shrub_01 meshes: dark-green boxwood rim + deep burgundy 红花继木 center!
	_populate_planter_shrub_clusters(pos, size)


func _populate_planter_shrub_clusters(pos: Vector3, size: Vector3) -> void:
	var template: Node3D = _al.call("instantiate_scene", "shrub")
	if template == null:
		return
	var src_mi: MeshInstance3D = _find_first_mesh_instance(template)
	if src_mi == null or src_mi.mesh == null:
		template.free()
		return

	var shrub_mesh: Mesh = src_mi.mesh
	var aabb: AABB = shrub_mesh.get_aabb()
	var local_center_offset := Vector3(
		-(aabb.position.x + aabb.size.x * 0.5),
		-aabb.position.y,
		-(aabb.position.z + aabb.size.z * 0.5)
	)
	var base_mat: Material = src_mi.get_active_material(0)
	if base_mat == null and shrub_mesh.get_surface_count() > 0:
		base_mat = shrub_mesh.surface_get_material(0)

	var green_mat: StandardMaterial3D = _make_tinted_shrub_material(base_mat, Color(0.58, 0.78, 0.48, 1.0))
	var burgundy_mat: StandardMaterial3D = _make_tinted_shrub_material(base_mat, Color(0.72, 0.22, 0.34, 1.0))
	template.free()

	var green_xforms: Array[Transform3D] = []
	var burgundy_xforms: Array[Transform3D] = []
	var base_y: float = pos.y + size.y + 0.14
	var half_x: float = size.x * 0.5 - 0.65
	var half_z: float = size.z * 0.5 - 0.65

	# Perimeter dark-green boxwood hedge clusters along North/South edges (aligned along X)
	var nx: int = maxi(1, int(round((size.x - 1.0) / 2.8)))
	for ix in range(nx):
		var frac: float = (float(ix) + 0.5) / float(nx)
		var wx: float = pos.x - (size.x * 0.5 - 0.5) + frac * (size.x - 1.0)
		var sx: float = clampf(((size.x - 0.8) / float(nx)) / maxf(aabb.size.x, 0.5), 0.75, 1.45)
		green_xforms.append(_make_shrub_xform(Vector3(wx, base_y, pos.z - half_z), 0.04 * float((ix % 2) * 2 - 1), Vector3(sx, 1.55, 3.9), local_center_offset))
		green_xforms.append(_make_shrub_xform(Vector3(wx, base_y, pos.z + half_z), -0.04 * float((ix % 2) * 2 - 1), Vector3(sx, 1.55, 3.9), local_center_offset))

	# Perimeter dark-green boxwood hedge clusters along West/East edges (rotated 90 deg along Z)
	var nz: int = maxi(1, int(round((size.z - 1.4) / 2.9)))
	for iz in range(nz):
		var frac: float = (float(iz) + 0.5) / float(nz)
		var wz: float = pos.z - (size.z * 0.5 - 0.7) + frac * (size.z - 1.4)
		var sz: float = clampf(((size.z - 1.2) / float(nz)) / maxf(aabb.size.x, 0.5), 0.75, 1.45)
		green_xforms.append(_make_shrub_xform(Vector3(pos.x - half_x, base_y, wz), PI * 0.5 + 0.03 * float((iz % 2) * 2 - 1), Vector3(sz, 1.55, 3.9), local_center_offset))
		green_xforms.append(_make_shrub_xform(Vector3(pos.x + half_x, base_y, wz), PI * 0.5 - 0.03 * float((iz % 2) * 2 - 1), Vector3(sz, 1.55, 3.9), local_center_offset))

	# Lush inner deep-burgundy 红花继木 (Loropetalum) ornamental clusters!
	var inner_w: float = maxf(1.2, size.x - 2.6)
	var inner_d: float = maxf(1.2, size.z - 2.6)
	var b_y: float = base_y + 0.12
	if inner_d >= inner_w:
		# North-South elongated planter -> single axial burgundy ridge along Z
		var bn: int = maxi(2, int(round(inner_d / 2.8)))
		for k in range(bn):
			var frac: float = (float(k) + 0.5) / float(bn)
			var wz: float = pos.z - inner_d * 0.5 + frac * inner_d
			var yaw: float = PI * 0.5 + (0.08 if (k % 2 == 0) else -0.08)
			burgundy_xforms.append(_make_shrub_xform(Vector3(pos.x, b_y, wz), yaw, Vector3(1.22, 1.95, 5.4), local_center_offset))
	else:
		# East-West wide planter -> twin lush burgundy rows along X
		var bn: int = maxi(2, int(round(inner_w / 2.9)))
		for r in [-0.95, 0.95]:
			for k in range(bn):
				var frac: float = (float(k) + 0.5) / float(bn)
				var wx: float = pos.x - inner_w * 0.5 + frac * inner_w
				var yaw: float = 0.08 if ((k + int(r > 0.0)) % 2 == 0) else -0.08
				burgundy_xforms.append(_make_shrub_xform(Vector3(wx, b_y, pos.z + r), yaw, Vector3(1.18, 1.95, 5.2), local_center_offset))

	_add_shrub_multimesh(shrub_mesh, green_mat, green_xforms)
	_add_shrub_multimesh(shrub_mesh, burgundy_mat, burgundy_xforms)


func _make_shrub_xform(world_pos: Vector3, yaw: float, scale_vec: Vector3, center_offset: Vector3) -> Transform3D:
	var rot_scale := Basis(Vector3.UP, yaw).scaled(scale_vec)
	return Transform3D(rot_scale, world_pos + rot_scale * center_offset)


func _make_tinted_shrub_material(base_mat: Material, tint: Color) -> StandardMaterial3D:
	var mat: StandardMaterial3D
	if base_mat is StandardMaterial3D:
		mat = (base_mat as StandardMaterial3D).duplicate() as StandardMaterial3D
	else:
		mat = (_al.call("get_material", "grass") as StandardMaterial3D).duplicate() as StandardMaterial3D
	mat.albedo_color = tint
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 0.86
	return mat


func _add_shrub_multimesh(mesh: Mesh, mat: Material, xforms: Array[Transform3D]) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	# Planter base & textured hedge bed cast grounded shadows; skip expensive CSM rasterization on 156k-tri leaf cards
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = 145.0
	_decor_root.add_child(mmi)


func _find_first_mesh_instance(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D:
		return node as MeshInstance3D
	for ch in node.get_children():
		var found := _find_first_mesh_instance(ch)
		if found != null:
			return found
	return null


# ---------------------------------------------------------------------------
# (0.4, +83.0): Semi-Circular 6-Step Granite Flagpole Terrace + 3 Silver Flagpoles
# Center 17m Red National Flag + Flank 15.5m Blue CAS & USTC Flags with Wind-Ripple Shader!
# ---------------------------------------------------------------------------
func _build_flagpole_terrace() -> void:
	var fc := Vector3(0.4, 0.0, 83.0)
	# 6 concentric curved grey granite steps ascending cleanly Y = 0..1.02m!
	for s in range(6):
		var r: float = 8.5 - float(s) * 0.72
		var sy: float = float(s) * 0.17 + 0.085
		_add_static_cylinder(Vector3(fc.x, sy, fc.z), r, 0.17, "granite_plaza")

	# Maroon granite podium crowning the flagpole terrace (Y = 1.02..1.52m)
	_add_static_cylinder(Vector3(fc.x, 1.27, fc.z), 4.0, 0.50, "granite_maroon")

	# 3 Tall Silver Flagpoles + Animated Wind-Rippling Flags!
	var poles: Array[Dictionary] = [
		{"x": fc.x, "h": 17.0, "col": Color(0.84, 0.12, 0.12), "accent": Color(0.98, 0.84, 0.22), "name": "NationalFlag"},
		{"x": fc.x - 2.6, "h": 15.5, "col": Color(0.08, 0.30, 0.62), "accent": Color(0.94, 0.96, 1.0), "name": "CASFlag"},
		{"x": fc.x + 2.6, "h": 15.5, "col": Color(0.02, 0.34, 0.64), "accent": Color(0.96, 0.86, 0.42), "name": "USTCFlag"},
	]
	for p in poles:
		var px: float = float(p["x"])
		var ph: float = float(p["h"])
		_add_static_cylinder(Vector3(px, 1.52 + ph * 0.5, fc.z), 0.11, ph, "steel_silver")
		# Golden finial orb atop each flagpole
		var finial := MeshInstance3D.new()
		var fs := SphereMesh.new()
		fs.radius = 0.20
		finial.mesh = fs
		finial.material_override = _al.call("get_material", "gold_calligraphy")
		finial.position = Vector3(px, 1.52 + ph + 0.14, fc.z)
		_decor_root.add_child(finial)

		# Animated Wind-Ripple Flag Mesh (2.6m x 1.7m)
		var flag_mi := MeshInstance3D.new()
		flag_mi.name = str(p["name"])
		var fmesh := PlaneMesh.new()
		fmesh.size = Vector2(2.6, 1.7)
		fmesh.subdivide_width = 16
		fmesh.subdivide_depth = 8
		fmesh.orientation = PlaneMesh.FACE_Z
		flag_mi.mesh = fmesh
		flag_mi.material_override = _create_flag_wind_material(p["col"] as Color, p["accent"] as Color)
		flag_mi.position = Vector3(px + 1.35, 1.52 + ph - 0.95, fc.z)
		_decor_root.add_child(flag_mi)


func _create_flag_wind_material(base_col: Color, accent_col: Color) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_disabled;

uniform vec4 base_color : source_color = vec4(0.85, 0.12, 0.12, 1.0);
uniform vec4 accent_color : source_color = vec4(0.98, 0.84, 0.22, 1.0);

void vertex() {
	float pin = clamp(UV.x, 0.0, 1.0);
	float wave = sin(UV.x * 7.5 - TIME * 4.2 + UV.y * 1.6) * 0.16 * pin;
	float ripple = sin(UV.x * 14.0 - TIME * 7.1) * 0.04 * pin;
	VERTEX.z += wave + ripple;
	VERTEX.y += cos(UV.x * 5.0 - TIME * 3.5) * 0.04 * pin;
}

void fragment() {
	float emblem = step(0.10, UV.x) * step(UV.x, 0.34) * step(0.15, UV.y) * step(UV.y, 0.45);
	float stripe = step(0.46, UV.y) * step(UV.y, 0.54) * step(0.35, UV.x) * step(UV.x, 0.88);
	vec3 col = mix(base_color.rgb, accent_color.rgb, clamp(emblem * 0.85 + stripe * 0.22, 0.0, 1.0));
	ALBEDO = col;
	ROUGHNESS = 0.72;
}
"""
	var smat := ShaderMaterial.new()
	smat.shader = sh
	smat.set_shader_parameter("base_color", base_col)
	smat.set_shader_parameter("accent_color", accent_col)
	return smat


# ---------------------------------------------------------------------------
# USTC 1958 东区咖啡馆 (X[-54.2..-34.7], Z[-1.9..+8.6], H=4.5m)
# Fully Enterable & Fine-Grained 0.55m x 0.45m Destructible Brick/Wood/Glass Café + Outdoor Parasols!
# ---------------------------------------------------------------------------
func _build_ustc_1958_cafe() -> void:
	var cx: float = -44.45
	var cz: float = 3.35
	var w: float = 19.5
	var d: float = 10.5
	var h: float = 4.5
	var floor_y: float = 0.25

	# Timber patio deck extending East toward Guo Moruo Plaza + interior terrazzo floor
	_add_static_box(Vector3(cx + 2.2, floor_y * 0.5, cz), Vector3(w + 6.5, floor_y, d + 3.2), "wood", true)
	_add_static_box(Vector3(cx, floor_y + 0.02, cz), Vector3(w - 0.5, 0.04, d - 0.5), "terrazzo", false)

	# Structural corner wooden/steel columns so roof frame stays legible during demolition
	for sx in [-54.2, -44.5, -34.7]:
		for sz in [-1.9, 8.6]:
			_add_static_box(Vector3(sx, floor_y + h * 0.5, sz), Vector3(0.42, h, 0.42), "wood", true)

	# Fine-grained 0.55m x 0.45m destructible café walls (red brick + large shatterable café windows + open entries!)
	var wy: float = floor_y + h * 0.5
	# East Plaza-facing wall (X = -34.7, open double entry in center Z[+1.8..+4.9] + flanking windows!)
	_destruction.register_wall_box(CAFE_ID, Vector3(-34.7, wy, 3.35), Vector3(d, h, 0.30), "red_brick", PI * 0.5, 0.55, 0.45, true, true, [Rect2(3.7, 0.0, 3.1, 2.8), Rect2(0.8, 0.9, 2.2, 2.2), Rect2(7.5, 0.9, 2.2, 2.2)])
	_destruction.register_wall_box(CAFE_ID, Vector3(-34.7, floor_y + 2.0, -0.05), Vector3(2.1, 2.1, 0.08), "glass_window", PI * 0.5, 0.52, 0.52)
	_destruction.register_wall_box(CAFE_ID, Vector3(-34.7, floor_y + 2.0, 6.75), Vector3(2.1, 2.1, 0.08), "glass_window", PI * 0.5, 0.52, 0.52)

	# South wall facing Guo Moruo Plaza (Z = +8.6, wide café glass window openings!)
	_destruction.register_wall_box(CAFE_ID, Vector3(cx, wy, 8.6), Vector3(w, h, 0.30), "red_brick", 0.0, 0.55, 0.45, true, true, [Rect2(2.2, 0.9, 4.0, 2.3), Rect2(8.0, 0.0, 2.8, 2.7), Rect2(12.8, 0.9, 4.2, 2.3)])
	_destruction.register_wall_box(CAFE_ID, Vector3(-50.0, floor_y + 2.05, 8.6), Vector3(3.9, 2.2, 0.08), "glass_window", 0.0, 0.55, 0.55)
	_destruction.register_wall_box(CAFE_ID, Vector3(-39.3, floor_y + 2.05, 8.6), Vector3(4.1, 2.2, 0.08), "glass_window", 0.0, 0.55, 0.55)

	# North & West fine-grained destructible brick/wood walls
	_destruction.register_wall_box(CAFE_ID, Vector3(cx, wy, -1.9), Vector3(w, h, 0.30), "red_brick", 0.0, 0.55, 0.45, true, true, [Rect2(3.5, 1.0, 3.6, 2.1), Rect2(12.0, 1.0, 3.6, 2.1)])
	_destruction.register_wall_box(CAFE_ID, Vector3(-54.2, wy, cz), Vector3(d, h, 0.30), "wood", PI * 0.5, 0.55, 0.45, true, true)

	# Flat wooden-eave café roof (playable grapple rooftop at Y = 4.8m!) + ivy-draped fascia!
	_add_static_box(Vector3(cx, floor_y + h + 0.16, cz), Vector3(w + 1.2, 0.32, d + 1.2), "wood", true)
	_destruction.register_wall_box(CAFE_ID, Vector3(cx, floor_y + h + 0.65, 8.65), Vector3(w, 0.72, 0.24), "wood", 0.0, 0.60, 0.36)

	# Lush textured green ivy strips draping along the USTC 1958 Café eaves!
	var ivy_mat := (_al.call("get_material", "grass") as StandardMaterial3D).duplicate() as StandardMaterial3D
	ivy_mat.albedo_color = Color(0.24, 0.48, 0.20, 1.0)
	ivy_mat.roughness = 0.88
	ivy_mat.normal_scale = 1.25
	for ix in [-52.0, -47.0, -41.5, -36.5]:
		var ivy := MeshInstance3D.new()
		var im := BoxMesh.new()
		im.size = Vector3(2.8, 0.95, 0.24)
		ivy.mesh = im
		ivy.material_override = ivy_mat
		ivy.position = Vector3(ix, floor_y + h - 0.15, 8.85)
		_decor_root.add_child(ivy)

	# Prominent Illuminated Café Signage: USTC 1958!
	var cafe_sign: Node3D = _al.call("create_sign_node",
		"USTC 1958",
		"中国科大东区咖啡馆 · CAFÉ",
		Vector2(4.6, 1.1),
		Color(0.20, 0.13, 0.09, 1.0),
		Color(0.98, 0.86, 0.56, 1.0),
		Color(0.84, 0.62, 0.34, 1.0)
	)
	cafe_sign.position = Vector3(-34.2, floor_y + h + 0.75, 3.35)
	cafe_sign.rotation.y = PI * 0.5
	_decor_root.add_child(cafe_sign)

	# Interior Espresso Counter & Café Tables
	_add_static_box(Vector3(-48.5, floor_y + 0.55, 1.2), Vector3(5.8, 1.1, 1.0), "wood", true)
	for tx in [-46.0, -40.5]:
		var desk: Node3D = _al.call("instantiate_scene", "school_desk")
		if desk != null:
			desk.position = Vector3(tx, floor_y, 5.2)
			_decor_root.add_child(desk)

	# Outdoor Café Terrace Tables + Iconic Cream Parasols on East/South Patio!
	var parasol_spots: Array[Vector3] = [
		Vector3(-32.2, floor_y, 0.5),
		Vector3(-32.2, floor_y, 6.2),
		Vector3(-39.5, floor_y, 10.6),
		Vector3(-47.5, floor_y, 10.6),
	]
	for ppos in parasol_spots:
		_build_cafe_parasol_table(ppos)


func _build_cafe_parasol_table(base_pos: Vector3) -> void:
	# Round café table + central pole + cream octagonal canopy parasol
	_add_static_cylinder(base_pos + Vector3(0.0, 0.38, 0.0), 0.08, 0.76, "mullion_black")
	_add_static_cylinder(base_pos + Vector3(0.0, 0.78, 0.0), 0.68, 0.08, "wood")
	_add_sculpt_cyl(_decor_root, base_pos + Vector3(0.0, 1.45, 0.0), 0.03, 0.03, 2.2, Vector3.ZERO, _al.call("get_material", "wood"))
	var canopy := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.08
	cone.bottom_radius = 1.45
	cone.height = 0.42
	cone.radial_segments = 8
	canopy.mesh = cone
	canopy.material_override = _al.call("get_material", "plaster_cream")
	canopy.position = base_pos + Vector3(0.0, 2.48, 0.0)
	_decor_root.add_child(canopy)


# ---------------------------------------------------------------------------
# 校风纪念碑 (+51.9, +11.0, "勤奋学习 红专并进") & 3 Scientist Bronze Busts
# ---------------------------------------------------------------------------
func _build_motto_stele_and_scientist_busts() -> void:
	# 1. 校风纪念碑 (+51.9, 0.0, +11.0): Exact 3.0m L x 1.5m H x 0.32m D dark granite horizontal stele!
	var mp := Vector3(51.9, 0.0, 11.0)
	_add_static_box(Vector3(mp.x, 0.20, mp.z), Vector3(5.6, 0.40, 4.2), "granite_plaza", true)
	_add_static_box(Vector3(mp.x, 0.52, mp.z), Vector3(3.6, 0.28, 0.85), "granite_maroon", true)
	_add_static_box(Vector3(mp.x, 1.41, mp.z), Vector3(3.0, 1.50, 0.32), "concrete_dark", true)

	var motto_front: Node3D = _al.call("create_sign_node",
		"勤奋学习  红专并进",
		"郭沫若题 · 中国科学技术大学校风",
		Vector2(2.85, 1.32),
		Color(0.16, 0.17, 0.18, 1.0),
		Color(0.96, 0.84, 0.44, 1.0),
		Color(0.75, 0.65, 0.38, 1.0)
	)
	motto_front.position = Vector3(mp.x, 1.41, mp.z + 0.17)
	_decor_root.add_child(motto_front)

	var motto_back: Node3D = _al.call("create_sign_node",
		"永恒的东风",
		"迎接着永恒的东风，把红旗高举起来",
		Vector2(2.85, 1.32),
		Color(0.16, 0.17, 0.18, 1.0),
		Color(0.92, 0.84, 0.55, 1.0),
		Color(0.72, 0.64, 0.40, 1.0)
	)
	motto_back.position = Vector3(mp.x, 1.41, mp.z - 0.17)
	motto_back.rotation.y = PI
	_decor_root.add_child(motto_back)

	# 2. 3 Scientist Bronze Busts on Polished Dark-Maroon Square Granite Columns (0.8 x 1.8 x 0.8m) in 5m x 5m Pads!
	var busts: Array[Dictionary] = [
		{"name": "华罗庚像", "sub": "HUA LUOGENG", "pos": Vector3(-49.9, 0.55, 35.8), "yaw": PI * 0.5},
		{"name": "郭永怀像", "sub": "GUO YONGHUAI", "pos": Vector3(-49.2, 0.55, 67.0), "yaw": PI * 0.5},
		{"name": "钱临照像", "sub": "QIAN LINZHAO", "pos": Vector3(53.7, 0.55, 61.2), "yaw": -PI * 0.5},
	]
	for b in busts:
		_build_scientist_bust(b["pos"] as Vector3, float(b["yaw"]), str(b["name"]), str(b["sub"]))


func _build_scientist_bust(base_pos: Vector3, yaw: float, title: String, subtitle: String) -> void:
	# 5m x 5m granite-bordered lawn pad
	_add_static_box(base_pos + Vector3(0.0, 0.06, 0.0), Vector3(5.0, 0.12, 5.0), "granite_plaza", true)
	# Polished dark-maroon square granite column (0.8 x 1.8 x 0.8m)
	_add_static_box(base_pos + Vector3(0.0, 1.02, 0.0), Vector3(0.80, 1.80, 0.80), "granite_maroon", true)

	# Sculpted dark-bronze scientist bust (H = 0.85m)
	var bronze: StandardMaterial3D = _al.call("get_material", "bronze_statue")
	var bust := Node3D.new()
	bust.position = base_pos + Vector3(0.0, 1.92, 0.0)
	bust.rotation.y = yaw
	_decor_root.add_child(bust)
	_add_sculpt_box(bust, Vector3(0.0, 0.24, 0.0), Vector3(0.56, 0.44, 0.30), Vector3.ZERO, bronze)
	_add_sculpt_cyl(bust, Vector3(0.0, 0.52, 0.0), 0.10, 0.12, 0.14, Vector3.ZERO, bronze)
	var hd := MeshInstance3D.new()
	var hs := SphereMesh.new()
	hs.radius = 0.16
	hs.height = 0.38
	hd.mesh = hs
	hd.material_override = bronze
	hd.position = Vector3(0.0, 0.69, 0.02)
	bust.add_child(hd)

	# Front engraved plaque on column
	var lbl: Node3D = _al.call("create_sign_node", title, subtitle, Vector2(0.72, 0.36), Color(0.22, 0.10, 0.10), Color(0.96, 0.86, 0.52))
	var fwd := Basis(Vector3.UP, yaw) * Vector3(0.0, 0.0, 0.43)
	lbl.position = base_pos + Vector3(0.0, 1.35, 0.0) + fwd
	lbl.rotation.y = yaw
	_decor_root.add_child(lbl)


# ---------------------------------------------------------------------------
# Authentic USTC Streetscape: Green Road Signs, Blue Directional Signposts,
# Poly Haven Street Lamps, Benches, Shrubs, Bulletin Boards & Playable Perimeter!
# ---------------------------------------------------------------------------
func _build_streetscape_and_perimeter() -> void:
	# 1. Iconic Curved-Top Forest-Green USTC Street Signs on Silver Poles
	_build_ustc_street_sign(Vector3(70.5, 0.0, 12.0), PI * 0.5, "←南  天使路  北→", "Tian Shi Lu")
	_build_ustc_street_sign(Vector3(70.5, 0.0, 62.0), PI * 0.5, "←南  天使路  北→", "Tian Shi Lu")
	_build_ustc_street_sign(Vector3(18.0, 0.0, -7.2), 0.0, "←西  勤奋路  东→", "Qin Fen Lu")
	_build_ustc_street_sign(Vector3(-22.0, 0.0, 88.5), 0.0, "←西  红专路  东→", "Hong Zhuan Lu")
	_build_ustc_street_sign(Vector3(-72.5, 0.0, 32.0), -PI * 0.5, "←南  郭沫若路  北→", "Guo Mo Ruo Lu")

	# 2. Iconic Royal-Blue Multi-Blade USTC Directional Signposts!
	_build_directional_signpost(Vector3(68.5, 0.0, -6.5), ["↑ 第一教学楼", "→ 水上报告厅", "↓ 东区图书馆", "← 郭沫若广场"])
	_build_directional_signpost(Vector3(-26.5, 0.0, 16.0), ["↑ 第一教学楼", "← 1958 咖啡馆", "↓ 老图书馆", "→ 水上报告厅"])
	_build_directional_signpost(Vector3(28.0, 0.0, 86.0), ["↑ 郭沫若像", "→ 第二教学楼", "↓ 东区图书馆", "← 郭沫若路"])

	# 3. Red-Header USTC 宣传栏 Bulletin Boards (tactical plaza cover + authentic campus vibe!)
	_build_bulletin_board(Vector3(-27.0, 0.0, -4.5), 0.0, "中国科大新闻宣传栏", "科教报国 · 追求卓越")
	_build_bulletin_board(Vector3(29.0, 0.0, -4.5), 0.0, "东区校园文化公告", "红专并进 · 理实交融")

	# 4. Real Poly Haven Street Lamps (street_lamp_01) lining Plaza Walkways & Roads!
	var lamp_positions: Array[Vector3] = [
		Vector3(-12.5, 0.0, 8.0), Vector3(13.0, 0.0, 8.0),
		Vector3(-12.5, 0.0, 34.0), Vector3(13.0, 0.0, 34.0),
		Vector3(-12.5, 0.0, 60.0), Vector3(13.0, 0.0, 60.0),
		Vector3(-12.5, 0.0, 86.0), Vector3(13.0, 0.0, 86.0),
		Vector3(-34.0, 0.0, -6.5), Vector3(35.0, 0.0, -6.5),
		Vector3(69.8, 0.0, 22.0), Vector3(69.8, 0.0, 48.0),
		Vector3(-26.0, 0.0, 108.0), Vector3(26.0, 0.0, 108.0),
	]
	for lp in lamp_positions:
		var lamp: Node3D = _al.call("instantiate_scene", "street_lamp")
		if lamp != null:
			lamp.position = lp
			_decor_root.add_child(lamp)

	# 5. Real Poly Haven Wooden Benches (painted_wooden_bench) along Plaza & Lawns!
	var bench_specs: Array[Dictionary] = [
		{"pos": Vector3(-13.5, 0.0, 20.0), "yaw": PI * 0.5},
		{"pos": Vector3(14.0, 0.0, 20.0), "yaw": -PI * 0.5},
		{"pos": Vector3(-13.5, 0.0, 48.0), "yaw": PI * 0.5},
		{"pos": Vector3(14.0, 0.0, 48.0), "yaw": -PI * 0.5},
		{"pos": Vector3(-28.0, 0.0, 31.0), "yaw": 0.0},
		{"pos": Vector3(34.0, 0.0, 31.0), "yaw": 0.0},
		{"pos": Vector3(-28.0, 0.0, 65.0), "yaw": PI},
		{"pos": Vector3(34.0, 0.0, 65.0), "yaw": PI},
		{"pos": Vector3(-18.0, 0.0, -19.0), "yaw": 0.0},
		{"pos": Vector3(18.0, 0.0, -19.0), "yaw": 0.0},
	]
	for bs in bench_specs:
		var bench: Node3D = _al.call("instantiate_scene", "bench")
		if bench != null:
			bench.position = bs["pos"] as Vector3
			bench.rotation.y = float(bs["yaw"])
			_decor_root.add_child(bench)

	# 6. Concrete Road Barriers (concrete_road_barrier) marking tactical Playable Combat Bounds
	#    X in [-76, +124], Z in [-82, +154] + Clean Invisible Boundary Walls so players stay in arena!
	var barrier_spots: Array[Dictionary] = [
		# West boundary along 郭沫若路 (X = -75.5)
		{"pos": Vector3(-75.5, 0.0, -11.5), "yaw": PI * 0.5},
		{"pos": Vector3(-75.5, 0.0, 44.5), "yaw": PI * 0.5},
		{"pos": Vector3(-75.5, 0.0, 93.0), "yaw": PI * 0.5},
		# North boundary behind 一教 (Z = -81.5)
		{"pos": Vector3(0.0, 0.0, -81.5), "yaw": 0.0},
		{"pos": Vector3(-36.0, 0.0, -81.5), "yaw": 0.0},
		{"pos": Vector3(36.0, 0.0, -81.5), "yaw": 0.0},
		{"pos": Vector3(75.3, 0.0, -81.5), "yaw": 0.0},
		# East boundary along 天使路 exits & South edge
		{"pos": Vector3(122.5, 0.0, -11.5), "yaw": PI * 0.5},
		{"pos": Vector3(122.5, 0.0, 93.0), "yaw": PI * 0.5},
		{"pos": Vector3(75.3, 0.0, 148.0), "yaw": 0.0},
	]
	for br in barrier_spots:
		var bar: Node3D = _al.call("instantiate_scene", "road_barrier")
		if bar != null:
			bar.position = br["pos"] as Vector3
			bar.rotation.y = float(br["yaw"])
			_decor_root.add_child(bar)

	# Invisible boundary walls enforcing PLAYABLE_BOUNDS X[-76..+124], Z[-82..+154]
	_add_invisible_wall(Vector3(-76.5, 18.0, 36.0), Vector3(1.0, 38.0, 240.0))
	_add_invisible_wall(Vector3(124.5, 18.0, 36.0), Vector3(1.0, 38.0, 240.0))
	_add_invisible_wall(Vector3(24.0, 18.0, -82.5), Vector3(204.0, 38.0, 1.0))
	_add_invisible_wall(Vector3(24.0, 18.0, 154.5), Vector3(204.0, 38.0, 1.0))


func _build_ustc_street_sign(pos: Vector3, yaw: float, title: String, pinyin: String) -> void:
	_add_static_cylinder(pos + Vector3(0.0, 1.45, 0.0), 0.045, 2.9, "steel_silver")
	var sign_node: Node3D = _al.call("create_sign_node",
		title,
		pinyin,
		Vector2(1.45, 0.52),
		Color(0.11, 0.42, 0.26, 1.0),
		Color(0.98, 0.99, 0.98, 1.0),
		Color(0.86, 0.90, 0.88, 1.0),
		true
	)
	sign_node.position = pos + Vector3(0.0, 2.75, 0.0)
	sign_node.rotation.y = yaw
	_decor_root.add_child(sign_node)


func _build_directional_signpost(pos: Vector3, blades: Array[String]) -> void:
	_add_static_cylinder(pos + Vector3(0.0, 1.65, 0.0), 0.055, 3.3, "steel_silver")
	for i in range(blades.size()):
		var b_yaw: float = float(i) * (PI * 0.5)
		var blade: Node3D = _al.call("create_sign_node",
			blades[i],
			"",
			Vector2(1.35, 0.30),
			Color(0.10, 0.36, 0.71, 1.0),
			Color.WHITE,
			Color(0.86, 0.90, 0.96, 1.0),
			true
		)
		var dir := Basis(Vector3.UP, b_yaw) * Vector3(0.62, 0.0, 0.0)
		blade.position = pos + Vector3(0.0, 3.05 - float(i) * 0.36, 0.0) + dir
		blade.rotation.y = b_yaw
		_decor_root.add_child(blade)


func _build_bulletin_board(pos: Vector3, yaw: float, header: String, body_txt: String) -> void:
	var b := Basis(Vector3.UP, yaw)
	_add_static_box_rotated(pos + b * Vector3(-1.8, 1.15, 0.0), Vector3(0.14, 2.3, 0.14), yaw, "steel_silver", true)
	_add_static_box_rotated(pos + b * Vector3(1.8, 1.15, 0.0), Vector3(0.14, 2.3, 0.14), yaw, "steel_silver", true)
	_add_static_box_rotated(pos + Vector3(0.0, 2.35, 0.0), Vector3(4.1, 0.22, 0.65), yaw, "terracotta_tower", false)
	var board: Node3D = _al.call("create_sign_node", header, body_txt, Vector2(3.5, 1.35), Color(0.95, 0.94, 0.90), Color(0.68, 0.14, 0.12), Color(0.75, 0.18, 0.16), true)
	board.position = pos + Vector3(0.0, 1.48, 0.0)
	board.rotation.y = yaw
	_decor_root.add_child(board)


# ---------------------------------------------------------------------------
# True-Coordinate Background Skyline Vistas (Zero Distortion!)
#   1. North: 眼镜湖 (X[-62..-16], Z[-172..-111]) + 东区老北门 (X=-1.1, Z=-241.3, 紫藤!)
#   2. East/SE: 少年班学院 204# (5F) + 第二教学楼 二教 (8F, H=31m with terracotta stairwell towers!)
#   3. West down 中直路: 东区西大门 (X=-205.6, Z=+29.6) + I ❤ 科大!
# ---------------------------------------------------------------------------
func _build_true_coordinate_skyline_vistas() -> void:
	# 1. NORTH VISTA — 眼镜湖 (Glasses Lake, X[-62..-16], Z[-172..-111])
	var lake_water := MeshInstance3D.new()
	var lm := PlaneMesh.new()
	lm.size = Vector2(44.0, 58.0)
	lake_water.mesh = lm
	lake_water.material_override = _al.call("get_material", "water_pool")
	lake_water.position = Vector3(-39.0, 0.05, -141.5)
	_vista_root.add_child(lake_water)
	# Iconic arched stone bridge waist giving 眼镜湖 its "eyeglasses" silhouette!
	_add_vista_box(Vector3(-39.0, 0.65, -141.5), Vector3(44.5, 0.55, 3.6), "granite_plaza")

	# 1B. NORTH VISTA — 东区老北门 (X[-12..+9.7], Z=-241.3, 21.7 x 4.9 x 7.5m + Purple Wisteria!)
	var ng_x: float = -1.1
	var ng_z: float = -241.3
	for px in [-11.0, -4.4, 2.2, 8.8]:
		_add_vista_box(Vector3(px, 3.5, ng_z), Vector3(1.8, 7.0, 3.6), "plaster_cream")
	# Flat stepped lintel beam
	_add_vista_box(Vector3(ng_x, 7.35, ng_z), Vector3(22.4, 1.45, 4.9), "plaster_cream")
	# Purple wisteria (紫藤) foliage clusters draping the Old North Gate!
	var wisteria_mat := StandardMaterial3D.new()
	wisteria_mat.albedo_color = Color(0.56, 0.36, 0.72, 1.0)
	wisteria_mat.roughness = 0.80
	for wx in [-8.0, -1.0, 5.5]:
		var wm := MeshInstance3D.new()
		var wbm := BoxMesh.new()
		wbm.size = Vector3(5.6, 1.2, 5.4)
		wm.mesh = wbm
		wm.material_override = wisteria_mat
		wm.position = Vector3(wx, 8.35, ng_z)
		_vista_root.add_child(wm)
	var north_gate_sign: Node3D = _al.call("create_sign_node", "中国科学技术大学", "东区老北门 · 樱花大道", Vector2(14.5, 1.6), Color(0.86, 0.83, 0.77), Color(0.76, 0.14, 0.12), Color(0.68, 0.64, 0.58), true)
	north_gate_sign.position = Vector3(ng_x, 7.35, ng_z + 2.55)
	_vista_root.add_child(north_gate_sign)

	# 2. EAST/SE BACKDROP — 少年班学院 (204#, 5F, X[88.5..104.8], Z[49.9..98.9], H=20m)
	_add_vista_box(Vector3(96.65, 10.0, 74.4), Vector3(16.3, 20.0, 49.0), "red_brick_alt")
	for fy in [4.0, 8.0, 12.0, 16.0, 20.0]:
		_add_vista_box(Vector3(96.65, fy, 74.4), Vector3(16.7, 0.35, 49.4), "concrete")
	var scgy_sign: Node3D = _al.call("create_sign_node", "少年班学院 204#", "SCHOOL OF THE GIFTED YOUNG", Vector2(7.0, 1.3), Color(0.18, 0.22, 0.28), Color(0.96, 0.86, 0.48))
	scgy_sign.position = Vector3(88.35, 17.5, 74.4)
	scgy_sign.rotation.y = -PI * 0.5
	_vista_root.add_child(scgy_sign)

	# 2B. EAST/SE SKYLINE — 第二教学楼 (二教, 8F H=31m, X[104.6..178.6], Z[52.6..108.2])
	# Pale light-grey main/annex slabs + Iconic Terracotta-Orange Vertical Corner Stairwell Towers!
	_add_vista_box(Vector3(141.6, 15.5, 80.4), Vector3(74.0, 31.0, 55.6), "concrete")
	for hy in [6.0, 10.0, 14.0, 18.0, 22.0, 26.0, 29.5]:
		_add_vista_box(Vector3(104.5, hy, 80.4), Vector3(0.35, 1.65, 46.0), "glass_window")
	# Bold terracotta-orange corner stairwell towers!
	_add_vista_box(Vector3(108.0, 16.8, 54.0), Vector3(8.5, 33.6, 8.5), "terracotta_tower")
	_add_vista_box(Vector3(108.0, 16.8, 106.0), Vector3(8.5, 33.6, 8.5), "terracotta_tower")
	_add_vista_box(Vector3(174.0, 16.8, 54.0), Vector3(8.5, 33.6, 8.5), "terracotta_tower")
	var erjiao_sign: Node3D = _al.call("create_sign_node", "第二教学楼", "SECOND TEACHING BUILDING", Vector2(9.2, 1.6), Color(0.20, 0.22, 0.26), Color(0.98, 0.96, 0.92))
	erjiao_sign.position = Vector3(104.2, 28.5, 80.4)
	erjiao_sign.rotation.y = -PI * 0.5
	_vista_root.add_child(erjiao_sign)

	# 3. WEST VISTA down 中直路 (Z=+44.5) — 东区西大门 (X=-205.6, Z=+29.6, 24.0 x 5.6 x 10.5m)
	var wg_x: float = -205.6
	var wg_z: float = 29.6
	# Warm beige granite ashlar portal piers & top lintel
	_add_vista_box(Vector3(wg_x, 5.25, wg_z - 9.2), Vector3(5.6, 10.5, 5.6), "plaster_cream")
	_add_vista_box(Vector3(wg_x, 5.25, wg_z + 9.2), Vector3(5.6, 10.5, 5.6), "plaster_cream")
	_add_vista_box(Vector3(wg_x, 9.2, wg_z), Vector3(5.8, 2.8, 24.0), "plaster_cream")
	# Recessed dark oxblood-maroon granite inner frame!
	_add_vista_box(Vector3(wg_x + 0.3, 7.6, wg_z), Vector3(4.6, 1.1, 16.0), "granite_maroon")
	var west_gate_sign: Node3D = _al.call("create_sign_node", "中国科学技术大学", "金寨路96号 · 东区西大门", Vector2(15.5, 1.8), Color(0.41, 0.16, 0.13), Color(0.97, 0.84, 0.36), Color(0.88, 0.74, 0.32), true)
	west_gate_sign.position = Vector3(wg_x + 3.05, 9.2, wg_z)
	west_gate_sign.rotation.y = PI * 0.5
	_vista_root.add_child(west_gate_sign)
	# Iconic "I ❤ 科大" sculpture just inside the West Gate along 中直路!
	var ilove_sign: Node3D = _al.call("create_sign_node", "I ❤ 科大", "USTC · 1958", Vector2(5.4, 2.1), Color(0.82, 0.14, 0.16), Color.WHITE, Color(0.96, 0.86, 0.42), true)
	ilove_sign.position = Vector3(-188.0, 1.35, 44.5)
	ilove_sign.rotation.y = PI * 0.5
	_vista_root.add_child(ilove_sign)


# ---------------------------------------------------------------------------
# Geometry Helpers
# ---------------------------------------------------------------------------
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


func _add_vista_box(center: Vector3, size: Vector3, mat_key: String) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _al.call("get_material", mat_key)
	mi.position = center
	_vista_root.add_child(mi)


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


func _add_invisible_wall(center: Vector3, size: Vector3) -> void:
	var sb := StaticBody3D.new()
	sb.name = "PerimeterBoundary"
	sb.collision_layer = GameConfigScript.LAYER_WORLD
	sb.collision_mask = 0
	sb.position = center
	var cs := CollisionShape3D.new()
	var bsh := BoxShape3D.new()
	bsh.size = size
	cs.shape = bsh
	sb.add_child(cs)
	_static_root.add_child(sb)


func _add_sculpt_box(parent: Node3D, pos: Vector3, size: Vector3, rot: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)


func _add_sculpt_cyl(parent: Node3D, pos: Vector3, r_top: float, r_bot: float, h: float, rot: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = 14
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)

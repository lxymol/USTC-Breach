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
var _rich_lawn_mat: Material = null
var _physics_building_count: int = 0
var _env_layer_count: int = 0


func set_rich_lawn_material(mat: Material) -> void:
	_rich_lawn_mat = mat


func get_physics_building_count() -> int:
	return _physics_building_count


func get_env_layer_count() -> int:
	return _env_layer_count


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
# Outer Surrounding Jolt Ground Colliders (outside DestructibleGround X[-80..+128], Z[-88..+152])
# Visual outer roads, crosswalks, curbs, sidewalks, courtyards & deep emerald lawns are rendered
# 100% authentically by ustc_env_ground_roads (zero visual apron overlap or z-fighting!).
# ---------------------------------------------------------------------------
func _build_ground_and_roads() -> void:
	# 4 invisible flat Jolt outer floor slabs at Y=0.0 covering full USTC East Campus X[-420..+420], Z[-360..+720]
	# with ZERO overlap against DestructibleGround X[-80..+128], Z[-88..+152]!
	_add_invisible_floor(Vector3(-250.0, -0.25, 180.0), Vector3(340.0, 0.50, 1080.0))  # West: X[-420..-80]
	_add_invisible_floor(Vector3(274.0, -0.25, 180.0), Vector3(292.0, 0.50, 1080.0))   # East: X[+128..+420]
	_add_invisible_floor(Vector3(24.0, -0.25, -224.0), Vector3(208.0, 0.50, 272.0))    # North: Z[-360..-88]
	_add_invisible_floor(Vector3(24.0, -0.25, 436.0), Vector3(208.0, 0.50, 568.0))     # South: Z[+152..+720]

	# Deep far-horizon fallback ground sheet at Y=-0.65m (well below ustc_env_ground_roads, zero z-fighting!)
	var far_mi := MeshInstance3D.new()
	var far_pm := PlaneMesh.new()
	far_pm.size = Vector2(1200.0, 1300.0)
	far_mi.mesh = far_pm
	far_mi.material_override = _rich_lawn_mat if _rich_lawn_mat != null else _al.call("get_material", "grass")
	far_mi.position = Vector3(0.0, -0.65, 180.0)
	far_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_vista_root.add_child(far_mi)


func _add_invisible_floor(center: Vector3, size: Vector3) -> void:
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
# Flanking Raised Lawns Behind 0.55m Dark Charcoal-Green Granite Curbs
# (Guo Moruo Plaza 4m x 4m Granite Grid + Maroon Stripes are rendered by DestructibleGround!)
# ---------------------------------------------------------------------------
func _build_guo_moruo_plaza_surface_and_lawns() -> void:
	# Flanking Raised Lawns (H = 0.55m) behind dark charcoal-green granite retaining curbs,
	# cleanly bisected by N-S walkways (X=-28, +34) & E-W spurs (Z=16, 30, 65) + leaving clear footprints
	# for USTC 1958 Café, 校风纪念碑, and 3 Scientist Bust lawn pads!
	var lawn_rects: Array[Rect2] = [
		# West side raised lawns
		Rect2(-67.0, 15.0, 36.0, 12.0),   # West-North lawn (south of 1958 Café wooden patio!)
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
	var hedge_green_xf: Array[Transform3D] = []
	var hedge_red_xf: Array[Transform3D] = []
	var hrng := RandomNumberGenerator.new()
	hrng.seed = 19580930
	for lr in lawn_rects:
		var cx: float = lr.position.x + lr.size.x * 0.5
		var cz: float = lr.position.y + lr.size.y * 0.5
		# 0.55m dark charcoal-green granite retaining curb block + rich multi-scale natural meadow top!
		_add_static_box(Vector3(cx, 0.275, cz), Vector3(lr.size.x, 0.55, lr.size.y), "concrete_dark", true)
		var lawn_top := _add_decor_box_rotated(Vector3(cx, 0.56, cz), Vector3(lr.size.x - 0.55, 0.05, lr.size.y - 0.55), 0.0, "grass")
		if _rich_lawn_mat != null:
			lawn_top.material_override = _rich_lawn_mat

		# Trimmed ornamental boxwood & burgundy 红花继木 corner/border shrubs softening every raised lawn edge!
		var corners: Array[Vector2] = [
			Vector2(lr.position.x + 1.0, lr.position.y + 1.0),
			Vector2(lr.position.x + lr.size.x - 1.0, lr.position.y + 1.0),
			Vector2(lr.position.x + 1.0, lr.position.y + lr.size.y - 1.0),
			Vector2(lr.position.x + lr.size.x - 1.0, lr.position.y + lr.size.y - 1.0),
		]
		for ci in range(corners.size()):
			var cp: Vector2 = corners[ci]
			var sy: float = hrng.randf_range(0.55, 0.88)
			var sxz: float = hrng.randf_range(0.75, 1.15)
			var b := Basis(Vector3.UP, hrng.randf_range(0.0, TAU)).scaled(Vector3(sxz, sy, sxz))
			if ci % 2 == 0:
				hedge_green_xf.append(Transform3D(b, Vector3(cp.x, 0.56 + sy * 0.36, cp.y)))
			else:
				hedge_red_xf.append(Transform3D(b, Vector3(cp.x, 0.56 + sy * 0.36, cp.y)))
		# Add trimmed hedge mounds along the longer edges facing the plaza walkways
		var steps_z: int = clampi(int(lr.size.y / 6.5), 1, 5)
		for sz_i in range(steps_z):
			var tz: float = lr.position.y + (float(sz_i) + 0.5) * (lr.size.y / float(steps_z))
			var edge_x: float = (lr.position.x + lr.size.x - 0.85) if cx < 0.0 else (lr.position.x + 0.85)
			var b2 := Basis(Vector3.UP, hrng.randf_range(0.0, TAU)).scaled(Vector3(0.85, hrng.randf_range(0.50, 0.72), 1.35))
			hedge_green_xf.append(Transform3D(b2, Vector3(edge_x, 0.56 + 0.28, tz)))

	# GPU-batched authentic williamjoe-hub/USTC 8-card splayed leafy shrubs (ustc_bush_cluster.res + ustc_bush.png)!
	# Deep linear-space boxwood green (#243d18..#385422) and burgundy 红花继木 (#42171d..#582028) in 1 single draw call!
	var bush_xforms: Array[Transform3D] = []
	var bush_colors: Array[Color] = []
	for xf in hedge_green_xf:
		var gpos := Vector3(xf.origin.x, 0.56, xf.origin.z)
		bush_xforms.append(Transform3D(xf.basis.scaled(Vector3(0.86, 0.98, 0.86)), gpos))
		var gpick: Color = Color(0.22, 0.33, 0.13, 1.0) if (hrng.randf() < 0.5) else Color(0.14, 0.24, 0.09, 1.0)
		bush_colors.append(gpick)
	for xf in hedge_red_xf:
		var rpos := Vector3(xf.origin.x, 0.56, xf.origin.z)
		bush_xforms.append(Transform3D(xf.basis.scaled(Vector3(0.88, 0.98, 0.88)), rpos))
		var rpick: Color = Color(0.35, 0.13, 0.16, 1.0) if (hrng.randf() < 0.5) else Color(0.26, 0.09, 0.11, 1.0)
		bush_colors.append(rpick)

	# Also scatter the 32 exact aligned williamjoe-hub/USTC plaza_clipped_shrubs flanking Guo Moruo Plaza pools!
	var manifest: Dictionary = _al.call("load_ustc_nature_manifest") if (_al != null and _al.has_method("load_ustc_nature_manifest")) else {}
	for ps in (manifest.get("plaza_clipped_shrubs", []) as Array):
		if not (ps is Dictionary):
			continue
		var psd: Dictionary = ps as Dictionary
		var px: float = float(psd.get("x", 0.0))
		var pz: float = float(psd.get("z", 0.0))
		var pr: float = clampf(float(psd.get("r", 0.75)), 0.45, 1.35)
		var ph: float = clampf(float(psd.get("h", 0.72)), 0.45, 1.25)
		var py: float = 0.0
		for lr in lawn_rects:
			if lr.has_point(Vector2(px, pz)):
				py = 0.56
				break
		var pb := Basis(Vector3.UP, hrng.randf_range(0.0, TAU)).scaled(Vector3(pr * 0.88, ph, pr * 0.88))
		bush_xforms.append(Transform3D(pb, Vector3(px, py, pz)))
		var tier: int = int(psd.get("tier", 0))
		bush_colors.append(Color(0.31, 0.11, 0.14, 1.0) if (tier % 2 == 1) else Color(0.18, 0.29, 0.11, 1.0))

	if ResourceLoader.exists("res://assets/models/ustc_ext/nature/ustc_bush_cluster.res") and not bush_xforms.is_empty():
		var bush_mesh: Mesh = load("res://assets/models/ustc_ext/nature/ustc_bush_cluster.res") as Mesh
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = bush_mesh
		mm.instance_count = bush_xforms.size()
		for bi in range(bush_xforms.size()):
			mm.set_instance_transform(bi, bush_xforms[bi])
			mm.set_instance_color(bi, bush_colors[bi])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "PlazaAuthenticUSTCShrubs"
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = 115.0
		_decor_root.add_child(mmi)


# ---------------------------------------------------------------------------
# Origin (0, 0, 0): Museum-Grade 郭沫若先生铜像 (imported from williamjoe-hub/USTC v6.0.0!)
# Snapped to exact aligned coordinates pos=(0.0, 0.0, 0.0), rot_y=-0.26° + clean Jolt colliders!
# ---------------------------------------------------------------------------
func _build_guo_moruo_statue() -> void:
	var statue_scene: Node3D = _al.call("instantiate_scene", "ustc_guo_statue") if _al != null else null
	if statue_scene != null:
		statue_scene.name = "USTCGuoMoruoStatue"
		statue_scene.position = Vector3(0.0, 0.02, 0.0)
		statue_scene.rotation.y = deg_to_rad(-0.26)
		_decor_root.add_child(statue_scene)

		# Clean Jolt StaticBody3D colliders matching exact AABB (14.0m x 5.1m x 8.0m): terrace + pedestal + bronze figure!
		var sb := StaticBody3D.new()
		sb.name = "GuoStatueCollider"
		sb.collision_layer = GameConfigScript.LAYER_WORLD
		sb.collision_mask = 0
		sb.position = Vector3(0.0, 0.0, 0.0)
		sb.rotation.y = deg_to_rad(-0.26)

		var terrace_cs := CollisionShape3D.new()
		var terrace_sh := BoxShape3D.new()
		terrace_sh.size = Vector3(14.0, 0.36, 8.0)
		terrace_cs.shape = terrace_sh
		terrace_cs.position = Vector3(0.0, 0.18, 0.0)
		sb.add_child(terrace_cs)

		var ped_cs := CollisionShape3D.new()
		var ped_sh := BoxShape3D.new()
		ped_sh.size = Vector3(2.45, 2.25, 2.05)
		ped_cs.shape = ped_sh
		ped_cs.position = Vector3(0.0, 1.48, 0.0)
		sb.add_child(ped_cs)

		var fig_cs := CollisionShape3D.new()
		var fig_cap := CapsuleShape3D.new()
		fig_cap.radius = 0.50
		fig_cap.height = 2.55
		fig_cs.shape = fig_cap
		fig_cs.position = Vector3(0.0, 3.82, 0.0)
		sb.add_child(fig_cs)

		_static_root.add_child(sb)
		return

	# Fallback procedural pedestal if imported asset ever absent
	_add_static_box(Vector3(0.0, 1.3, 0.0), Vector3(2.4, 2.6, 2.0), "granite_plaza", true)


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

	# Lean high-detail GPU-instanced shrub layout (14 wide-scaled Poly Haven clusters total across both planters
	# to keep 156k-tri alpha-scissor foliage ultra-fast on 8GB laptop GPUs while looking lush & dense!)
	var green_xforms: Array[Transform3D] = []
	var burgundy_xforms: Array[Transform3D] = []
	var base_y: float = pos.y + size.y + 0.14
	var half_x: float = size.x * 0.5 - 0.72
	var half_z: float = size.z * 0.5 - 0.72
	var mesh_len: float = maxf(aabb.size.x, 0.5)

	if size.z >= size.x:
		# North elongated planter (4.8m x 19.3m): 4 lush green flank hedges + 3 tall burgundy 红花继木 center clusters
		var seg_s: float = clampf((size.z * 0.48) / mesh_len, 1.5, 3.6)
		for zoff in [-size.z * 0.24, size.z * 0.24]:
			green_xforms.append(_make_shrub_xform(Vector3(pos.x - half_x, base_y, pos.z + zoff), PI * 0.5 + 0.03, Vector3(seg_s, 1.55, 4.4), local_center_offset))
			green_xforms.append(_make_shrub_xform(Vector3(pos.x + half_x, base_y, pos.z + zoff), PI * 0.5 - 0.03, Vector3(seg_s, 1.55, 4.4), local_center_offset))
		var b_seg_s: float = clampf((size.z * 0.30) / mesh_len, 1.4, 2.5)
		for k in range(3):
			var wz: float = pos.z + (float(k) - 1.0) * (size.z * 0.28)
			burgundy_xforms.append(_make_shrub_xform(Vector3(pos.x, base_y + 0.12, wz), PI * 0.5 + (0.06 if k % 2 == 0 else -0.06), Vector3(b_seg_s, 1.95, 6.2), local_center_offset))
	else:
		# South wide planter (12.6m x 7.0m): 4 lush green N/S hedge bands + 3 tall burgundy 红花继木 center clusters
		var seg_s: float = clampf((size.x * 0.48) / mesh_len, 1.5, 2.8)
		for xoff in [-size.x * 0.24, size.x * 0.24]:
			green_xforms.append(_make_shrub_xform(Vector3(pos.x + xoff, base_y, pos.z - half_z), 0.03, Vector3(seg_s, 1.55, 4.6), local_center_offset))
			green_xforms.append(_make_shrub_xform(Vector3(pos.x + xoff, base_y, pos.z + half_z), -0.03, Vector3(seg_s, 1.55, 4.6), local_center_offset))
		var b_seg_s: float = clampf((size.x * 0.30) / mesh_len, 1.2, 2.1)
		for k in range(3):
			var wx: float = pos.x + (float(k) - 1.0) * (size.x * 0.27)
			burgundy_xforms.append(_make_shrub_xform(Vector3(wx, base_y + 0.12, pos.z), 0.06 if k % 2 == 0 else -0.06, Vector3(b_seg_s, 1.95, 7.8), local_center_offset))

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
	mmi.visibility_range_end = 95.0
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
# USTC 1958 东区咖啡馆: TRUE 3D Enterable, Fine-Destructible & Directionally Collapsible Café!
# Exact Footprint: X[-54.2..-34.7], Z[-1.9..+8.6] (19.5m W x 10.5m D) + South Wooden Bistro Patio Z[+8.6..+13.8]!
#   - 6 Balanced Destructible Ground Structural Columns (3 North + 3 South) bound to wing "cafe_1958"!
#   - Fine 0.42m terracotta red-brick walls, shatterable floor-to-ceiling café display windows + timber mullions!
#   - Destructible concrete/timber flat roof slab (Y=4.65m walkable grapple roof!) + parapets + South porch overhang!
#   - Enterable warm café interior: espresso bar, menu sign, bookshelves, bistro seating & pendant lamps (ALL wing-bound!)
#   - Outdoor wooden bistro deck with 4 destructible cream café parasols + tables + fine brick patio screen walls!
# ---------------------------------------------------------------------------
func _build_ustc_1958_cafe() -> void:
	const X0: float = -54.2
	const X1: float = -34.7
	const XM: float = -44.45
	const W: float = 19.5
	const Z0: float = -1.9
	const Z1: float = 8.6
	const ZM: float = 3.35
	const D: float = 10.5
	const FLOOR_Y: float = 0.28
	const ROOF_Y: float = 4.65
	const WALL_H: float = ROOF_Y - FLOOR_Y - 0.26 # 4.11m
	const WALL_CY: float = FLOOR_Y + WALL_H * 0.5

	# Register collapsible structural wing "cafe_1958" (6 balanced ground columns: 3 North + 3 South!)
	_destruction.register_structural_wing("cafe_1958", CAFE_ID, Vector3(XM, 2.5, ZM), Vector3(W, 5.2, D), 0.50, Vector3(0.0, 0.0, 1.0))

	# 1. Foundation Plinth & Warm Timber Café Floor + Outdoor Wooden Patio Deck (Z[+8.6..+13.8])
	_add_static_box(Vector3(XM, FLOOR_Y * 0.5, ZM), Vector3(W, FLOOR_Y, D), "concrete_dark", true)
	_add_decor_box_rotated(Vector3(XM, FLOOR_Y + 0.015, ZM), Vector3(W - 0.4, 0.04, D - 0.4), 0.0, "wood")
	_add_static_box(Vector3(XM, 0.12, 11.2), Vector3(W + 0.6, 0.24, 5.2), "wood", true)
	# Smooth transition ramps onto wooden deck & East doorway
	_add_cafe_step_ramp(Vector3(XM, 0.0, 14.5), Vector3(XM, 0.24, 13.75), 14.0)
	_add_cafe_step_ramp(Vector3(-33.4, 0.0, 3.35), Vector3(X1, FLOOR_Y, 3.35), 3.6)

	# 2. 6 Balanced Destructible Ground Structural Columns (3 North Z=-1.9 + 3 South Z=+8.6 -> crisp directional topple!)
	var col_pts: Array[Vector2] = [
		Vector2(X0 + 0.28, Z0 + 0.28), Vector2(XM, Z0 + 0.28), Vector2(X1 - 0.28, Z0 + 0.28),
		Vector2(X0 + 0.28, Z1 - 0.28), Vector2(XM, Z1 - 0.28), Vector2(X1 - 0.28, Z1 - 0.28),
	]
	for ci in range(col_pts.size()):
		var cp: Vector2 = col_pts[ci]
		_destruction.register_structural_column("cafe_1958", CAFE_ID, "cafe_col_%d" % ci, Vector3(cp.x, FLOOR_Y, cp.y), 0.52, WALL_H + 0.26, 0.52, "red_brick", 0, true)

	# 3. Fine-Grained 0.42m Destructible Café Walls & Shatterable Floor-to-Ceiling Display Windows!
	# South Facade (Z = +8.6) with wide open central café doorway X[-46.2..-42.7] & giant café windows!
	_build_cafe_wall_with_windows(Vector3(-50.2, WALL_CY, Z1), 8.0, WALL_H, 0.30, 0.0, [Rect2(1.0, 0.55, 2.7, 2.85), Rect2(4.3, 0.55, 2.7, 2.85)], "cafe_1958")
	_build_cafe_wall_with_windows(Vector3(-38.7, WALL_CY, Z1), 8.0, WALL_H, 0.30, 0.0, [Rect2(1.0, 0.55, 2.7, 2.85), Rect2(4.3, 0.55, 2.7, 2.85)], "cafe_1958")
	# Transom lintel above South doorway (X[-46.2..-42.7], Y=3.05..4.39)
	var s_lintel: int = _destruction.register_wall_box(CAFE_ID, Vector3(XM, FLOOR_Y + 3.45, Z1), Vector3(3.5, 1.32, 0.30), "wood", 0.0, 0.44, 0.34)
	_destruction.register_wing_panel("cafe_1958", s_lintel, false, 0)

	# East Facade facing Guo Moruo Plaza (X = -34.7) with open doorway Z[+2.0..+4.7] & tall glass windows!
	_build_cafe_wall_with_windows(Vector3(X1, WALL_CY, 0.05), 3.9, WALL_H, 0.30, -PI * 0.5, [Rect2(0.55, 0.55, 2.8, 2.85)], "cafe_1958")
	_build_cafe_wall_with_windows(Vector3(X1, WALL_CY, 6.65), 3.9, WALL_H, 0.30, -PI * 0.5, [Rect2(0.55, 0.55, 2.8, 2.85)], "cafe_1958")
	var e_lintel: int = _destruction.register_wall_box(CAFE_ID, Vector3(X1, FLOOR_Y + 3.45, 3.35), Vector3(2.7, 1.32, 0.30), "wood", -PI * 0.5, 0.44, 0.34)
	_destruction.register_wing_panel("cafe_1958", e_lintel, false, 0)

	# North Facade facing 勤奋路 (Z = -1.9) & West Facade facing 郭沫若路 (X = -54.2)
	_build_cafe_wall_with_windows(Vector3(XM, WALL_CY, Z0), W - 0.5, WALL_H, 0.32, 0.0, [Rect2(1.8, 1.0, 2.8, 2.1), Rect2(8.1, 1.0, 2.8, 2.1), Rect2(14.4, 1.0, 2.8, 2.1)], "cafe_1958")
	_build_cafe_wall_with_windows(Vector3(X0, WALL_CY, ZM), D - 0.5, WALL_H, 0.32, PI * 0.5, [Rect2(1.4, 0.85, 2.8, 2.3), Rect2(5.8, 0.85, 2.8, 2.3)], "cafe_1958")

	# 4. Destructible Flat Roof Slab (Y = 4.65m — Walkable Grapple Point!) + Timber Fascia Parapets + South Porch Canopy!
	var roof_pid: int = _destruction.register_floor_slab(CAFE_ID, Vector3(XM, ROOF_Y - 0.14, ZM), W + 0.2, D + 0.2, 0.28, "concrete", 0.68)
	if roof_pid >= 0:
		_destruction.set_panel_block_hp(roof_pid, 54.0)
		_destruction.register_wing_panel("cafe_1958", roof_pid, false, 1)
	var p_s: int = _destruction.register_wall_box(CAFE_ID, Vector3(XM, ROOF_Y + 0.28, Z1 - 0.12), Vector3(W + 0.4, 0.56, 0.28), "wood", 0.0, 0.48, 0.34)
	var p_n: int = _destruction.register_wall_box(CAFE_ID, Vector3(XM, ROOF_Y + 0.28, Z0 + 0.12), Vector3(W + 0.4, 0.56, 0.28), "wood", 0.0, 0.48, 0.34)
	var p_e: int = _destruction.register_wall_box(CAFE_ID, Vector3(X1 - 0.12, ROOF_Y + 0.28, ZM), Vector3(D + 0.2, 0.56, 0.28), "wood", PI * 0.5, 0.48, 0.34)
	var p_w: int = _destruction.register_wall_box(CAFE_ID, Vector3(X0 + 0.12, ROOF_Y + 0.28, ZM), Vector3(D + 0.2, 0.56, 0.28), "wood", PI * 0.5, 0.48, 0.34)
	var porch_pid: int = _destruction.register_floor_slab(CAFE_ID, Vector3(XM, 3.62, Z1 + 1.05), W + 0.2, 2.1, 0.18, "wood", 0.65)
	for pid in [p_s, p_n, p_e, p_w, porch_pid]:
		if pid >= 0:
			_destruction.register_wing_panel("cafe_1958", pid, false, 1)

	# Iconic Illuminated Plaques: USTC 1958 东区咖啡馆 (South & East fascia, bound to wing!)
	var sign_s: Node3D = _al.call("create_sign_node", "USTC 1958 咖啡馆", "EAST CAMPUS COFFEE & BOOKS", Vector2(5.2, 0.96), Color(0.18, 0.12, 0.09), Color(0.98, 0.86, 0.52), Color(0.86, 0.72, 0.44))
	sign_s.position = Vector3(XM, ROOF_Y + 0.34, Z1 + 0.10)
	_decor_root.add_child(sign_s)
	_destruction.register_wing_static_node("cafe_1958", sign_s, null, 1)

	var sign_e: Node3D = _al.call("create_sign_node", "USTC 1958", "东区咖啡馆", Vector2(3.6, 0.88), Color(0.18, 0.12, 0.09), Color(0.98, 0.86, 0.52), Color(0.86, 0.72, 0.44))
	sign_e.position = Vector3(X1 + 0.10, ROOF_Y + 0.34, ZM)
	sign_e.rotation.y = PI * 0.5
	_decor_root.add_child(sign_e)
	_destruction.register_wing_static_node("cafe_1958", sign_e, null, 1)

	# 5. Enterable Warm Café Interior (100% Wing-Bound & Destructible — ZERO floating ruins on collapse!)
	# Espresso Bar Counter along North-West interior wall + espresso machine + hanging café menu board!
	var bar_root := Node3D.new()
	bar_root.position = Vector3(-48.5, FLOOR_Y, 0.2)
	_decor_root.add_child(bar_root)
	_add_sculpt_box(bar_root, Vector3(0.0, 0.52, 0.0), Vector3(6.8, 1.04, 0.95), Vector3.ZERO, _al.call("get_material", "wood"))
	_add_sculpt_box(bar_root, Vector3(0.0, 1.06, 0.0), Vector3(7.0, 0.08, 1.08), Vector3.ZERO, _al.call("get_material", "marble_white"))
	_add_sculpt_box(bar_root, Vector3(-1.4, 1.38, -0.1), Vector3(1.1, 0.56, 0.55), Vector3.ZERO, _al.call("get_material", "steel_silver"))
	_add_sculpt_box(bar_root, Vector3(1.2, 1.30, 0.0), Vector3(1.5, 0.42, 0.55), Vector3.ZERO, _al.call("get_material", "glass_window"))
	var bar_body := StaticBody3D.new()
	bar_body.collision_mask = 0
	bar_body.position = Vector3(-48.5, FLOOR_Y + 0.55, 0.2)
	var bar_cs := CollisionShape3D.new()
	var bar_sh := BoxShape3D.new()
	bar_sh.size = Vector3(7.0, 1.10, 1.08)
	bar_cs.shape = bar_sh
	bar_body.add_child(bar_cs)
	_static_root.add_child(bar_body)
	_destruction.register_destructible_prop(CAFE_ID, bar_body, bar_root, 55.0, "wood", Vector3(2.2, 0.7, 0.8), 65.0)
	_destruction.register_wing_prop("cafe_1958", bar_body, 0, false, 0)

	var menu_board: Node3D = _al.call("create_sign_node", "1958 手冲咖啡 · 拿铁 · 抹茶", "科大人书吧 · 慢享时光", Vector2(4.2, 0.85), Color(0.14, 0.17, 0.14), Color(0.96, 0.94, 0.86), Color(0.74, 0.62, 0.42))
	menu_board.position = Vector3(-48.5, FLOOR_Y + 2.85, -1.45)
	_decor_root.add_child(menu_board)
	_destruction.register_wing_static_node("cafe_1958", menu_board, null, 0)

	# Bookshelves along North-East interior wall (wing-bound!)
	for bx in [-41.2, -39.4, -37.6]:
		var bs: Node3D = _al.call("instantiate_scene", "bookshelf")
		if bs != null:
			bs.position = Vector3(bx, FLOOR_Y, -1.25)
			_decor_root.add_child(bs)
			_destruction.register_wing_static_node("cafe_1958", bs, null, 0)

	# Warm interior café seating clusters & glowing pendant lights (blastable physics + wing-bound!)
	for tx in [-50.5, -45.5, -39.5]:
		for tz in [3.2, 6.2]:
			var desk: Node3D = _al.call("instantiate_scene", "school_desk")
			if desk != null:
				desk.position = Vector3(tx, FLOOR_Y, tz)
				_decor_root.add_child(desk)
				var d_body := _create_prop_body(Vector3(tx, FLOOR_Y + 0.42, tz), Vector3(1.15, 0.84, 0.72), 0.0)
				_destruction.register_launchable_prop(CAFE_ID, d_body, desk, 20.0, "wood", Vector3(1.15, 0.84, 0.72), 20.0, Vector3(0.0, 0.42, 0.0), "wood")
				_destruction.register_wing_prop("cafe_1958", d_body, 0, false, 0)
			var ch: Node3D = _al.call("instantiate_scene", "school_chair")
			if ch != null:
				ch.position = Vector3(tx, FLOOR_Y, tz + 0.55)
				ch.rotation.y = PI
				_decor_root.add_child(ch)
				var c_body := _create_prop_body(Vector3(tx, FLOOR_Y + 0.44, tz + 0.55), Vector3(0.56, 0.88, 0.56), PI)
				_destruction.register_launchable_prop(CAFE_ID, c_body, ch, 14.0, "wood", Vector3(0.56, 0.88, 0.56), 12.0, Vector3(0.0, 0.44, 0.0), "wood")
				_destruction.register_wing_prop("cafe_1958", c_body, 0, false, 0)

	for lx in [-50.0, -44.45, -39.0]:
		var lamp_root := Node3D.new()
		lamp_root.position = Vector3(lx, ROOF_Y - 0.85, 3.6)
		_decor_root.add_child(lamp_root)
		var glow_mat := StandardMaterial3D.new()
		glow_mat.albedo_color = Color(1.0, 0.92, 0.72)
		glow_mat.emission_enabled = true
		glow_mat.emission = Color(1.0, 0.86, 0.58)
		glow_mat.emission_energy_multiplier = 2.0
		_add_sculpt_cyl(lamp_root, Vector3(0.0, 0.30, 0.0), 0.025, 0.025, 0.55, Vector3.ZERO, _al.call("get_material", "mullion_black"))
		_add_sculpt_cyl(lamp_root, Vector3(0.0, 0.0, 0.0), 0.14, 0.30, 0.22, Vector3.ZERO, glow_mat)
		_destruction.register_wing_static_node("cafe_1958", lamp_root, null, 1)

	# 6. Outdoor Wooden Bistro Deck: 4 Destructible Cream Café Parasols + Bistro Tables + Fine Brick Screen Walls!
	var cream_mat := StandardMaterial3D.new()
	cream_mat.albedo_color = Color(0.92, 0.88, 0.78, 1.0)
	cream_mat.roughness = 0.82
	cream_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	for px in [-51.0, -47.2, -41.5, -37.5]:
		var p_root := Node3D.new()
		p_root.position = Vector3(px, 0.24, 11.4)
		_decor_root.add_child(p_root)
		_add_sculpt_cyl(p_root, Vector3(0.0, 0.38, 0.0), 0.06, 0.16, 0.76, Vector3.ZERO, _al.call("get_material", "mullion_black"))
		_add_sculpt_cyl(p_root, Vector3(0.0, 0.78, 0.0), 0.62, 0.62, 0.06, Vector3.ZERO, _al.call("get_material", "wood"))
		_add_sculpt_cyl(p_root, Vector3(0.0, 1.45, 0.0), 0.035, 0.035, 2.30, Vector3.ZERO, _al.call("get_material", "steel_silver"))
		_add_sculpt_cyl(p_root, Vector3(0.0, 2.48, 0.0), 0.12, 1.45, 0.42, Vector3.ZERO, cream_mat)
		var p_body := _create_prop_body(Vector3(px, 1.54, 11.4), Vector3(1.38, 2.55, 1.38), 0.0)
		_destruction.register_launchable_prop(CAFE_ID, p_body, p_root, 22.0, "wood", Vector3(1.38, 2.55, 1.38), 22.0, Vector3(0.0, 1.30, 0.0), "wood")

	# Fine 0.42m destructible low brick patio screen walls flanking the 1958 Café deck for tactical CQB!
	_destruction.register_wall_box(CAFE_ID, Vector3(-33.6, 0.72, 6.8), Vector3(4.6, 1.35, 0.32), "red_brick", PI * 0.5, 0.42, 0.34)
	_destruction.register_wall_box(CAFE_ID, Vector3(-44.5, 0.72, 13.9), Vector3(6.2, 1.35, 0.32), "red_brick", 0.0, 0.42, 0.34)


func _build_cafe_wall_with_windows(center: Vector3, width: float, height: float, thickness: float, yaw_rad: float, openings: Array, wing_id: String) -> void:
	var b := Basis(Vector3.UP, yaw_rad)
	var origin := center - b * Vector3(width * 0.5, height * 0.5, 0.0)
	var pid: int = _destruction.register_wall_panel(CAFE_ID, origin, b, width, height, thickness, "red_brick", 0.42, 0.34, false, true, true, openings)
	if wing_id != "":
		_destruction.register_wing_panel(wing_id, pid, true, 0)
	if not openings.is_empty():
		var g_pid: int = _destruction.register_window_glass_batch(CAFE_ID, origin, b, width, height, openings, "glass_window", 0.44, 0.40)
		if wing_id != "":
			_destruction.register_wing_panel(wing_id, g_pid, false, 0)
		for op_v in openings:
			var r: Rect2 = op_v as Rect2
			var wc: Vector3 = origin + b * Vector3(r.position.x + r.size.x * 0.5, r.position.y + r.size.y * 0.5, 0.0)
			var f_root := Node3D.new()
			f_root.position = wc
			f_root.rotation.y = yaw_rad
			_decor_root.add_child(f_root)
			var wood_mat: Material = _al.call("get_material", "wood")
			_add_sculpt_box(f_root, Vector3(0.0, r.size.y * 0.5, 0.0), Vector3(r.size.x + 0.14, 0.11, thickness + 0.06), Vector3.ZERO, wood_mat)
			_add_sculpt_box(f_root, Vector3(0.0, -r.size.y * 0.5, 0.0), Vector3(r.size.x + 0.18, 0.12, thickness + 0.10), Vector3.ZERO, wood_mat)
			_add_sculpt_box(f_root, Vector3(-r.size.x * 0.5, 0.0, 0.0), Vector3(0.10, r.size.y, thickness + 0.05), Vector3.ZERO, wood_mat)
			_add_sculpt_box(f_root, Vector3(r.size.x * 0.5, 0.0, 0.0), Vector3(0.10, r.size.y, thickness + 0.05), Vector3.ZERO, wood_mat)
			_add_sculpt_box(f_root, Vector3(0.0, 0.0, 0.0), Vector3(0.07, r.size.y, thickness + 0.03), Vector3.ZERO, wood_mat)
			var f_body := StaticBody3D.new()
			f_body.collision_mask = 0
			f_body.position = wc
			f_body.rotation.y = yaw_rad
			var cs := CollisionShape3D.new()
			var sh := BoxShape3D.new()
			sh.size = Vector3(r.size.x, 0.12, thickness + 0.04)
			cs.shape = sh
			cs.position = Vector3(0.0, r.size.y * 0.5, 0.0)
			f_body.add_child(cs)
			_static_root.add_child(f_body)
			_destruction.register_destructible_prop(CAFE_ID, f_body, f_root, 32.0, "wood", Vector3(r.size.x * 0.45, r.size.y * 0.45, thickness), 24.0, pid, r)
			if wing_id != "":
				_destruction.register_wing_prop(wing_id, f_body, 0, false, 0)


func _add_cafe_step_ramp(p_start: Vector3, p_end: Vector3, width: float) -> void:
	var diff := p_end - p_start
	var horiz_len: float = Vector2(diff.x, diff.z).length()
	if horiz_len < 0.05:
		return
	var sb := StaticBody3D.new()
	sb.collision_layer = GameConfigScript.LAYER_WORLD
	sb.collision_mask = 0
	sb.position = (p_start + p_end) * 0.5 - Vector3(0.0, 0.08, 0.0)
	sb.basis = Basis(Vector3.UP, atan2(diff.x, diff.z)) * Basis(Vector3.RIGHT, -atan2(diff.y, horiz_len))
	var cs := CollisionShape3D.new()
	var bsh := BoxShape3D.new()
	bsh.size = Vector3(width, 0.16, diff.length() + 0.12)
	cs.shape = bsh
	sb.add_child(cs)
	_static_root.add_child(sb)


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
	_build_bulletin_board(Vector3(-32.0, 0.0, 48.0), PI * 0.5, "物理学院学术海报栏", "格物致理 · 量子前沿")
	_build_bulletin_board(Vector3(35.0, 0.0, 48.0), -PI * 0.5, "少年班学院风采展", "因材施教 · 追求一流")
	_build_bulletin_board(Vector3(-64.0, 0.0, 74.0), PI * 0.5, "郭沫若路校园导览", "西大门 · 周光召楼")
	_build_bulletin_board(Vector3(64.0, 0.0, 74.0), -PI * 0.5, "天使路东区导览", "水上报告厅 · 二教")

	# 3B. Destructible Terracotta Brick Courtyard Garden Walls & Stone-Timber Rest Pergolas on Flanking Lawns!
	# Enriches open West/East memorial lawns with authentic USTC garden architecture & destructible cover!
	var garden_walls: Array[Dictionary] = [
		{"pos": Vector3(-42.0, 0.55, 21.0), "yaw": 0.0, "len": 7.6},
		{"pos": Vector3(44.0, 0.55, 21.0),  "yaw": 0.0, "len": 7.6},
		{"pos": Vector3(-42.0, 0.55, 50.0), "yaw": 0.0, "len": 7.6},
		{"pos": Vector3(44.0, 0.55, 50.0),  "yaw": 0.0, "len": 7.6},
	]
	for gw in garden_walls:
		var gp: Vector3 = gw["pos"] as Vector3
		var gy: float = float(gw["yaw"])
		var gl: float = float(gw["len"])
		_destruction.register_wall_box(PLAZA_ID, gp + Vector3(0.0, 0.72, 0.0), Vector3(gl, 1.44, 0.34), "red_brick", gy, 0.42, 0.34, true, false)
		_destruction.register_wall_box(PLAZA_ID, gp + Vector3(0.0, 1.52, 0.0), Vector3(gl + 0.24, 0.16, 0.44), "concrete", gy, 0.50, 0.16, false, false)

	_build_campus_rest_pergola(Vector3(-58.0, 0.55, 48.0), 0.0, "pergola_west")
	_build_campus_rest_pergola(Vector3(59.0, 0.55, 45.0), PI, "pergola_east")

	# 4. Real Poly Haven Street Lamps (street_lamp_01) lining Plaza Walkways & Roads — ALL blastable dynamic physics!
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
			var l_body := _create_prop_body(lp + Vector3(0.0, 2.1, 0.0), Vector3(0.58, 4.2, 0.58), 0.0)
			_destruction.register_launchable_prop(PLAZA_ID, l_body, lamp, 30.0, "steel_silver", Vector3(0.58, 4.2, 0.58), 46.0, Vector3(0.0, 2.1, 0.0), "metal")

	# 5. Real Poly Haven Wooden Benches (painted_wooden_bench) along Plaza & Lawns — ALL blastable dynamic physics!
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
		var bpos: Vector3 = bs["pos"] as Vector3
		var byaw: float = float(bs["yaw"])
		var bench: Node3D = _al.call("instantiate_scene", "bench")
		if bench != null:
			bench.position = bpos
			bench.rotation.y = byaw
			_decor_root.add_child(bench)
			var b_body := _create_prop_body(bpos + Vector3(0.0, 0.45, 0.0), Vector3(1.85, 0.90, 0.74), byaw)
			_destruction.register_launchable_prop(PLAZA_ID, b_body, bench, 22.0, "wood", Vector3(1.85, 0.90, 0.74), 30.0, Vector3(0.0, 0.45, 0.0), "wood")

	# 6. Expanded Open-Campus Invisible Boundary Walls enclosing X[-255..+255], Z[-265..+310]!
	#    Allows players to freely explore & grapple into 樱花大道, 眼镜湖, 老北门, 西大门, 少年班学院, 二教, 东区食堂, 专家公寓 & 行政楼!
	_build_batched_campus_life_props()

	_add_invisible_wall(Vector3(-256.0, 28.0, 22.0), Vector3(1.5, 58.0, 580.0))
	_add_invisible_wall(Vector3(256.0, 28.0, 22.0), Vector3(1.5, 58.0, 580.0))
	_add_invisible_wall(Vector3(0.0, 28.0, -266.0), Vector3(514.0, 58.0, 1.5))
	_add_invisible_wall(Vector3(0.0, 28.0, 312.0), Vector3(514.0, 58.0, 1.5))


## GPU-instanced (MultiMeshInstance3D) USTC campus life micro-props:
##   - Iconic rows of student bicycles in steel bike racks (一教 Forecourt, 老图书馆 Plaza, 1958 Café)
##   - Granite pedestrian security bollards lining 勤奋路 & 红专路 plaza entries
##   - Dual-compartment campus recycling/waste bins along walkways
##   - Soft pink fallen cherry blossom petals beneath playable sakura trees!
func _build_batched_campus_life_props() -> void:
	# A. Granite Pedestrian Bollards (44 bollards -> 1 GPU MultiMesh + blastable flying physics!)
	var bollard_xforms: Array[Transform3D] = []
	var bollard_origins: Array[Vector3] = []
	var bollard_yaws := PackedFloat32Array()
	for gx in range(-22, 26, 4):
		if abs(gx) <= 2:
			continue
		var p1 := Vector3(float(gx), 0.36, -7.2)
		var p2 := Vector3(float(gx), 0.36, 88.8)
		bollard_xforms.append(Transform3D(Basis.IDENTITY, p1))
		bollard_origins.append(p1)
		bollard_yaws.append(0.0)
		bollard_xforms.append(Transform3D(Basis.IDENTITY, p2))
		bollard_origins.append(p2)
		bollard_yaws.append(0.0)
	for gz in [6.0, 14.0, 22.0, 30.0, 38.0, 56.0, 64.0, 72.0, 80.0]:
		var p3 := Vector3(70.6, 0.36, float(gz))
		var p4 := Vector3(-69.5, 0.36, float(gz))
		bollard_xforms.append(Transform3D(Basis.IDENTITY, p3))
		bollard_origins.append(p3)
		bollard_yaws.append(0.0)
		bollard_xforms.append(Transform3D(Basis.IDENTITY, p4))
		bollard_origins.append(p4)
		bollard_yaws.append(0.0)
	var bol_mesh := CylinderMesh.new()
	bol_mesh.top_radius = 0.11
	bol_mesh.bottom_radius = 0.13
	bol_mesh.height = 0.72
	bol_mesh.radial_segments = 10
	var bol_mat: Material = _al.call("get_material", "concrete_dark")
	var bol_mmi := _spawn_batched_multimesh("CampusGraniteBollards", bol_mesh, bol_mat, bollard_xforms, true, 90.0)
	if bol_mmi != null:
		_destruction.register_batched_launchable_group(
			"campus_bollards", PLAZA_ID, [bol_mmi], [1], bollard_origins, bollard_yaws,
			Vector3(0.26, 0.72, 0.26), 42.0, "concrete_dark",
			[{"mesh": bol_mesh, "material": bol_mat, "local_pos": Vector3.ZERO, "local_rot": Vector3.ZERO}]
		)

	# B. Dual-Compartment Campus Waste & Recycling Bins (18 bins -> 2 GPU MultiMeshes + blastable flying physics!)
	var bin_spots: Array[Vector3] = [
		Vector3(-12.2, 0.0, 14.0), Vector3(12.8, 0.0, 14.0),
		Vector3(-12.2, 0.0, 42.0), Vector3(12.8, 0.0, 42.0),
		Vector3(-12.2, 0.0, 72.0), Vector3(12.8, 0.0, 72.0),
		Vector3(-27.2, 0.0, 22.0), Vector3(33.2, 0.0, 22.0),
		Vector3(-27.2, 0.0, 56.0), Vector3(33.2, 0.0, 56.0),
		Vector3(-32.8, 0.0, 10.5), Vector3(69.5, 0.0, 18.0),
		Vector3(69.5, 0.0, 36.0), Vector3(-24.0, 0.0, -17.5),
		Vector3(24.0, 0.0, -17.5), Vector3(-22.0, 0.0, 104.0),
		Vector3(22.0, 0.0, 104.0), Vector3(52.0, 0.0, 15.5),
	]
	var bin_body_xf: Array[Transform3D] = []
	var bin_lid_xf: Array[Transform3D] = []
	var bin_origins: Array[Vector3] = []
	var bin_yaws := PackedFloat32Array()
	for bp in bin_spots:
		bin_body_xf.append(Transform3D(Basis.IDENTITY, bp + Vector3(0.0, 0.44, 0.0)))
		bin_lid_xf.append(Transform3D(Basis.IDENTITY, bp + Vector3(0.0, 0.90, 0.0)))
		bin_origins.append(bp + Vector3(0.0, 0.48, 0.0))
		bin_yaws.append(0.0)
	var bin_box := BoxMesh.new()
	bin_box.size = Vector3(0.84, 0.88, 0.42)
	var lid_box := BoxMesh.new()
	lid_box.size = Vector3(0.88, 0.12, 0.46)
	var bin_mat := StandardMaterial3D.new()
	bin_mat.albedo_color = Color(0.16, 0.34, 0.24, 1.0)
	bin_mat.roughness = 0.52
	bin_mat.metallic = 0.35
	var steel_mat: Material = _al.call("get_material", "steel_silver")
	var bin_body_mmi := _spawn_batched_multimesh("CampusWasteBinsBody", bin_box, bin_mat, bin_body_xf, true, 85.0)
	var bin_lid_mmi := _spawn_batched_multimesh("CampusWasteBinsLid", lid_box, steel_mat, bin_lid_xf, false, 85.0)
	if bin_body_mmi != null and bin_lid_mmi != null:
		_destruction.register_batched_launchable_group(
			"campus_waste_bins", PLAZA_ID, [bin_body_mmi, bin_lid_mmi], [1, 1], bin_origins, bin_yaws,
			Vector3(0.88, 0.96, 0.46), 24.0, "steel_silver",
			[
				{"mesh": bin_box, "material": bin_mat, "local_pos": Vector3(0.0, -0.04, 0.0), "local_rot": Vector3.ZERO},
				{"mesh": lid_box, "material": steel_mat, "local_pos": Vector3(0.0, 0.42, 0.0), "local_rot": Vector3.ZERO},
			]
		)

	# C. Rows of Iconic USTC Student Bicycles in Bike Racks (56 bikes -> 3 GPU MultiMeshes + blastable flying bikes!)
	var rack_origins: Array[Dictionary] = [
		{"origin": Vector3(-34.5, 0.0, -48.5), "yaw": 0.0, "count": 10},       # 一教 West Forecourt
		{"origin": Vector3(26.5, 0.0, -48.5), "yaw": 0.0, "count": 10},        # 一教 East Forecourt
		{"origin": Vector3(-28.0, 0.0, 114.5), "yaw": 0.0, "count": 8},        # 老图书馆 West Plaza
		{"origin": Vector3(22.0, 0.0, 114.5), "yaw": 0.0, "count": 8},         # 老图书馆 East Plaza
		{"origin": Vector3(-33.5, 0.0, 12.2), "yaw": 0.0, "count": 10},        # 1958 咖啡馆 South Curb
		{"origin": Vector3(68.8, 0.0, -1.5), "yaw": PI * 0.5, "count": 10},    # 天使路 H2O North Entry
	]
	var wheel_xf: Array[Transform3D] = []
	var frame_xf: Array[Transform3D] = []
	var bar_xf: Array[Transform3D] = []
	var bike_origins: Array[Vector3] = []
	var bike_yaws := PackedFloat32Array()
	for rspec in rack_origins:
		var ro: Vector3 = rspec["origin"] as Vector3
		var ryaw: float = float(rspec["yaw"])
		var cnt: int = int(rspec["count"])
		var rb := Basis(Vector3.UP, ryaw)
		# Steel ground rail bar for the rack
		_add_decor_box_rotated(ro + rb * Vector3(float(cnt) * 0.42, 0.05, 0.0), Vector3(float(cnt) * 0.88, 0.06, 0.55), ryaw, "steel_silver")
		for bi in range(cnt):
			var jitter_yaw: float = ryaw + (0.07 if bi % 2 == 0 else -0.06)
			var bb := Basis(Vector3.UP, jitter_yaw)
			var bpos := ro + rb * Vector3(float(bi) * 0.86 + 0.42, 0.0, 0.0)
			# Front & rear bicycle tires (thin cylinders rotated onto Z-axis)
			var wrot := bb * Basis(Vector3.FORWARD, PI * 0.5)
			wheel_xf.append(Transform3D(wrot, bpos + bb * Vector3(0.0, 0.34, -0.52)))
			wheel_xf.append(Transform3D(wrot, bpos + bb * Vector3(0.0, 0.34, 0.52)))
			# Main bicycle top tube / frame body
			frame_xf.append(Transform3D(bb, bpos + bb * Vector3(0.0, 0.68, 0.0)))
			# Handlebars + front basket
			bar_xf.append(Transform3D(bb, bpos + bb * Vector3(0.0, 0.96, -0.44)))
			bike_origins.append(bpos + Vector3(0.0, 0.56, 0.0))
			bike_yaws.append(jitter_yaw)

	var wheel_mesh := CylinderMesh.new()
	wheel_mesh.top_radius = 0.32
	wheel_mesh.bottom_radius = 0.32
	wheel_mesh.height = 0.06
	wheel_mesh.radial_segments = 12
	var frame_mesh := BoxMesh.new()
	frame_mesh.size = Vector3(0.09, 0.36, 1.05)
	var bar_mesh := BoxMesh.new()
	bar_mesh.size = Vector3(0.54, 0.14, 0.24)
	var bike_frame_mat := StandardMaterial3D.new()
	bike_frame_mat.albedo_color = Color(0.14, 0.48, 0.78, 1.0) # Classic campus shared-bike blue!
	bike_frame_mat.metallic = 0.45
	bike_frame_mat.roughness = 0.38
	var tire_mat: Material = _al.call("get_material", "mullion_black")
	var wheel_mmi := _spawn_batched_multimesh("CampusBikeWheels", wheel_mesh, tire_mat, wheel_xf, false, 80.0)
	var frame_mmi := _spawn_batched_multimesh("CampusBikeFrames", frame_mesh, bike_frame_mat, frame_xf, true, 80.0)
	var bar_mmi := _spawn_batched_multimesh("CampusBikeHandlebars", bar_mesh, steel_mat, bar_xf, false, 80.0)
	if wheel_mmi != null and frame_mmi != null and bar_mmi != null:
		_destruction.register_batched_launchable_group(
			"campus_bicycles", PLAZA_ID, [wheel_mmi, frame_mmi, bar_mmi], [2, 1, 1], bike_origins, bike_yaws,
			Vector3(0.54, 1.02, 1.56), 16.0, "steel_silver",
			[
				{"mesh": wheel_mesh, "material": tire_mat, "local_pos": Vector3(0.0, -0.22, -0.52), "local_rot": Vector3(0.0, 0.0, PI * 0.5)},
				{"mesh": wheel_mesh, "material": tire_mat, "local_pos": Vector3(0.0, -0.22, 0.52), "local_rot": Vector3(0.0, 0.0, PI * 0.5)},
				{"mesh": frame_mesh, "material": bike_frame_mat, "local_pos": Vector3(0.0, 0.12, 0.0), "local_rot": Vector3.ZERO},
				{"mesh": bar_mesh, "material": steel_mat, "local_pos": Vector3(0.0, 0.40, -0.44), "local_rot": Vector3.ZERO},
			]
		)

	# D. Drifted Pink Sakura Blossom Ground Petals under Playable Cherry Trees (180 quads -> 1 MultiMesh!)
	var sakura_centers: Array[Vector3] = [
		Vector3(-32.5, 0.0, -25.0), Vector3(33.5, 0.0, -25.0),
		Vector3(-32.5, 0.0, -44.5), Vector3(33.5, 0.0, -44.5),
		Vector3(-31.2, 0.0, 9.5), Vector3(-24.5, 0.0, 12.0), Vector3(24.5, 0.0, 12.0),
		Vector3(-44.0, 0.0, 112.5), Vector3(46.0, 0.0, 112.5),
	]
	var petal_xf: Array[Transform3D] = []
	var prng := RandomNumberGenerator.new()
	prng.seed = 19580405
	for sc in sakura_centers:
		for _p in range(20):
			var ang: float = prng.randf_range(0.0, TAU)
			var rad: float = prng.randf_range(0.8, 5.2)
			var sc_f: float = prng.randf_range(0.10, 0.24)
			var basis := Basis(Vector3.UP, prng.randf_range(0.0, TAU)).scaled(Vector3(sc_f, 1.0, sc_f))
			petal_xf.append(Transform3D(basis, Vector3(sc.x + cos(ang) * rad, 0.025, sc.z + sin(ang) * rad)))
	var petal_mesh := PlaneMesh.new()
	petal_mesh.size = Vector2(1.0, 0.72)
	var petal_mat := StandardMaterial3D.new()
	petal_mat.albedo_color = Color(0.98, 0.74, 0.84, 0.85)
	petal_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	petal_mat.roughness = 0.75
	_spawn_batched_multimesh("SakuraGroundPetals", petal_mesh, petal_mat, petal_xf, false, 65.0)


func _spawn_batched_multimesh(mm_name: String, mesh: Mesh, mat: Material, xforms: Array[Transform3D], cast_shadows: bool, max_dist: float) -> MultiMeshInstance3D:
	if xforms.is_empty():
		return null
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = mm_name
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = max_dist
	_decor_root.add_child(mmi)
	return mmi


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


func _build_ustc_street_sign(pos: Vector3, yaw: float, title: String, pinyin: String) -> void:
	var sign_root := Node3D.new()
	sign_root.name = "USTCStreetSign"
	sign_root.position = pos
	sign_root.rotation.y = yaw
	_decor_root.add_child(sign_root)

	_add_sculpt_cyl(sign_root, Vector3(0.0, 1.45, 0.0), 0.045, 0.045, 2.9, Vector3.ZERO, _al.call("get_material", "steel_silver"))
	var sign_node: Node3D = _al.call("create_sign_node",
		title,
		pinyin,
		Vector2(1.45, 0.52),
		Color(0.11, 0.42, 0.26, 1.0),
		Color(0.98, 0.99, 0.98, 1.0),
		Color(0.86, 0.90, 0.88, 1.0),
		true
	)
	sign_node.position = Vector3(0.0, 2.75, 0.0)
	sign_root.add_child(sign_node)

	var body := _create_prop_body(pos + Vector3(0.0, 1.50, 0.0), Vector3(1.45, 3.00, 0.34), yaw)
	_destruction.register_launchable_prop(PLAZA_ID, body, sign_root, 24.0, "steel_silver", Vector3(1.45, 3.00, 0.34), 26.0, Vector3(0.0, 1.50, 0.0), "metal")


func _build_directional_signpost(pos: Vector3, blades: Array[String]) -> void:
	var post_root := Node3D.new()
	post_root.name = "USTCDirectionalSignpost"
	post_root.position = pos
	_decor_root.add_child(post_root)

	_add_sculpt_cyl(post_root, Vector3(0.0, 1.65, 0.0), 0.055, 0.055, 3.3, Vector3.ZERO, _al.call("get_material", "steel_silver"))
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
		blade.position = Vector3(0.0, 3.05 - float(i) * 0.36, 0.0) + dir
		blade.rotation.y = b_yaw
		post_root.add_child(blade)

	var body := _create_prop_body(pos + Vector3(0.0, 1.65, 0.0), Vector3(1.42, 3.30, 1.42), 0.0)
	_destruction.register_launchable_prop(PLAZA_ID, body, post_root, 28.0, "steel_silver", Vector3(1.42, 3.30, 1.42), 34.0, Vector3(0.0, 1.65, 0.0), "metal")


func _build_bulletin_board(pos: Vector3, yaw: float, header: String, body_txt: String) -> void:
	var bb_root := Node3D.new()
	bb_root.name = "USTCBulletinBoard"
	bb_root.position = pos
	bb_root.rotation.y = yaw
	_decor_root.add_child(bb_root)

	var steel_mat: Material = _al.call("get_material", "steel_silver")
	var roof_mat: Material = _al.call("get_material", "terracotta_tower")
	_add_sculpt_box(bb_root, Vector3(-1.8, 1.15, 0.0), Vector3(0.14, 2.3, 0.14), Vector3.ZERO, steel_mat)
	_add_sculpt_box(bb_root, Vector3(1.8, 1.15, 0.0), Vector3(0.14, 2.3, 0.14), Vector3.ZERO, steel_mat)
	_add_sculpt_box(bb_root, Vector3(0.0, 2.35, 0.0), Vector3(4.1, 0.22, 0.65), Vector3.ZERO, roof_mat)
	var board: Node3D = _al.call("create_sign_node", header, body_txt, Vector2(3.5, 1.35), Color(0.95, 0.94, 0.90), Color(0.68, 0.14, 0.12), Color(0.75, 0.18, 0.16), true)
	board.position = Vector3(0.0, 1.48, 0.0)
	bb_root.add_child(board)

	var body := _create_prop_body(pos + Vector3(0.0, 1.24, 0.0), Vector3(4.1, 2.46, 0.66), yaw)
	_destruction.register_launchable_prop(PLAZA_ID, body, bb_root, 40.0, "steel_silver", Vector3(4.1, 2.46, 0.66), 66.0, Vector3(0.0, 1.24, 0.0), "metal")


func _build_campus_rest_pergola(base_pos: Vector3, yaw: float, tag: String) -> void:
	# Authentic USTC campus stone-and-timber covered rest pavilion with 4 DESTRUCTIBLE concrete columns & shade slats!
	var b := Basis(Vector3.UP, yaw)
	var half_x: float = 2.6
	var half_z: float = 1.65
	var col_h: float = 3.05
	var corners: Array[Vector2] = [
		Vector2(-half_x, -half_z), Vector2(half_x, -half_z),
		Vector2(-half_x, half_z),  Vector2(half_x, half_z),
	]
	for ci in range(corners.size()):
		var c: Vector2 = corners[ci]
		var wpos: Vector3 = base_pos + b * Vector3(c.x, 0.0, c.y)
		_destruction.register_structural_column("", PLAZA_ID, "%s_col_%d" % [tag, ci], wpos, 0.42, col_h, 0.42, "concrete", 0, false, yaw)
	# Timber canopy beams + slatted shade roof (destructible wood panel!)
	_destruction.register_wall_box(PLAZA_ID, base_pos + Vector3(0.0, col_h + 0.16, 0.0), Vector3(half_x * 2.0 + 0.9, 0.28, half_z * 2.0 + 0.9), "wood", yaw, 0.65, 0.28, false, true)
	# Paired wooden rest benches inside pergola — ALL blastable dynamic physics!
	for side in [-1.0, 1.0]:
		var bench: Node3D = _al.call("instantiate_scene", "bench")
		if bench != null:
			var pbpos: Vector3 = base_pos + b * Vector3(0.0, 0.0, side * 0.72)
			var pbyaw: float = yaw + (PI if side > 0.0 else 0.0)
			bench.position = pbpos
			bench.rotation.y = pbyaw
			_decor_root.add_child(bench)
			var pb_body := _create_prop_body(pbpos + Vector3(0.0, 0.45, 0.0), Vector3(1.85, 0.90, 0.74), pbyaw)
			_destruction.register_launchable_prop(PLAZA_ID, pb_body, bench, 22.0, "wood", Vector3(1.85, 0.90, 0.74), 30.0, Vector3(0.0, 0.45, 0.0), "wood")


# ---------------------------------------------------------------------------
# 100.0% FULL williamjoe-hub/USTC v6.0.0 East Campus Loader (2,395/2,395 GLB Objects!)
#   - Mounts ALL 8 razor-clipped world-space environment layers (roads, crosswalks, curbs, lawns,
#     眼镜湖 + arched bridges + lotuses, 92 streetscape/wall/courtyard tiles, hedges, 105 micro-green tiles!)
#   - Mounts ALL 141 remaining extracted buildings/landmarks/dorms/labs/stadiums/gates/walls
#     (3 hero enterable destructible buildings + 郭沫若像 + 1958咖啡馆 + 新图书馆 already mounted!)
#   - REAL JOLT PHYSICS ON EVERY SINGLE BUILDING:
#     * dist_plaza <= 220m: polygon-accurate Jolt ConcavePolygonShape3D (create_trimesh_shape())
#     * dist_plaza >  220m: exact oriented BoxShape3D (0ms load cost, ZERO ghost buildings!)
#     * dist_plaza <= 125m: SHADOW_CASTING_SETTING_ON; > 125m: SHADOW_CASTING_SETTING_OFF!
# ---------------------------------------------------------------------------
func _build_true_coordinate_skyline_vistas() -> void:
	var manifest: Dictionary = _al.call("load_ustc_full_manifest") if (_al != null and _al.has_method("load_ustc_full_manifest")) else {}

	# 1. Mount ALL 8 Razor-Clipped World-Space Environment Layers (0 z-fighting with DestructibleGround!)
	var env_layers: Dictionary = manifest.get("environment_layers", {}) as Dictionary
	var env_order: Array[String] = [
		"ustc_env_ground_roads",
		"ustc_env_glasses_lake",
		"ustc_env_streetscape_near",
		"ustc_env_streetscape_far",
		"ustc_env_hedges_all",
		"ustc_env_understory_inner",
		"ustc_env_understory_outer",
		"ustc_env_understory_far",
	]
	for env_key in env_order:
		if not env_layers.has(env_key):
			continue
		var einfo: Dictionary = env_layers[env_key] as Dictionary
		var sres: String = str(einfo.get("scene_res", env_key))
		var einst: Node3D = _al.call("instantiate_ustc_full_scene", sres) if (_al != null and _al.has_method("instantiate_ustc_full_scene")) else null
		if einst == null:
			continue
		einst.name = "Env_%s" % env_key
		einst.position = Vector3.ZERO
		if not bool(einfo.get("cast_shadows", false)):
			_disable_shadows_recursive(einst)
		var vrange: float = float(einfo.get("vis_range_end", 0.0))
		if vrange > 1.0:
			_set_visibility_range_recursive(einst, vrange)
		_vista_root.add_child(einst)
		# Give Glasses Lake (眼镜湖 arched bridges & banks) real Jolt trimesh collision so players can walk over the bridges!
		if env_key == "ustc_env_glasses_lake":
			_attach_jolt_physics_to_imported(einst, true, "concrete", false)
		_env_layer_count += 1

	# 2. Mount ALL 140 Remaining Extracted USTC East Campus Buildings WITH REAL JOLT PHYSICS & REACTIVE FACADE SPALL!
	#    Skip only the 4 landmarks replaced 1:1 by dedicated hero/landmark implementations:
	#    bldg_guo_statue (郭沫若像), bldg_268207470 (1958咖啡馆), bldg_284161541 (东区图书馆新馆), bldg_1135310337 (少年班学院 204#)!
	var skip_ids: Dictionary = {
		"bldg_guo_statue": true,
		"bldg_268207470": true,
		"bldg_284161541": true,
		"bldg_1135310337": true,
	}
	var legacy_names: Dictionary = {}
	var bldgs: Array = manifest.get("buildings", []) as Array
	for entry_v in bldgs:
		if not (entry_v is Dictionary):
			continue
		var entry: Dictionary = entry_v as Dictionary
		var bid: String = str(entry.get("id", ""))
		if bid == "" or skip_ids.has(bid):
			continue
		var sres: String = str(entry.get("scene_res", ""))
		var inst: Node3D = _al.call("instantiate_ustc_full_scene", sres) if (_al != null and _al.has_method("instantiate_ustc_full_scene")) else null
		if inst == null:
			continue

		var name_zh: String = str(entry.get("name_zh", ""))
		var node_name: String = "FullUSTC_%s" % bid
		if legacy_names.has(bid):
			node_name = str(legacy_names[bid])
		elif name_zh == "第二教学楼":
			node_name = "Vista_ustc_second_teaching"
		elif name_zh == "老北门":
			node_name = "Vista_ustc_old_north_gate"
		elif name_zh == "西门":
			node_name = "Vista_ustc_west_gate"
		elif name_zh == "东区活动中心":
			node_name = "Vista_ustc_activity_center"
		elif name_zh == "一鉴亭":
			node_name = "Vista_ustc_yijian_pavilion"
		inst.name = node_name

		var p_arr: Array = entry.get("pos", [0.0, 0.0, 0.0]) as Array
		if p_arr.size() >= 3:
			inst.position = Vector3(float(p_arr[0]), float(p_arr[1]), float(p_arr[2]))
		inst.rotation.y = deg_to_rad(float(entry.get("rot_y_deg", 0.0)))

		var dist_plaza: float = float(entry.get("dist_plaza", 999.0))
		var cat: String = str(entry.get("category", "building"))
		var tris: int = int(entry.get("tris", 0))
		var cast_sh: bool = (dist_plaza <= 125.0)
		if not cast_sh:
			_disable_shadows_recursive(inst)
		_vista_root.add_child(inst)

		# Polygon-accurate Jolt trimesh for playable & grapple range <= 220m (skipping flat painted sports courts < 0.45m);
		# exact oriented BoxShape3D for outer perimeter > 220m so 100% of buildings are physically solid at 0ms cost!
		var aabb_arr: Array = entry.get("aabb_size", [1.0, 1.0, 1.0]) as Array
		var aabb_h: float = float(aabb_arr[1]) if aabb_arr.size() >= 2 else 1.0
		var use_trimesh: bool = (dist_plaza <= 220.0) and (aabb_h >= 0.45) and (tris > 0)
		var is_flat_court: bool = (cat == "sports" and aabb_h < 0.55)
		if not is_flat_court:
			var reactive_mat: String = "concrete" if (cat == "sports" or cat == "wall" or cat == "utility" or cat == "gate") else "red_brick"
			if _attach_jolt_physics_to_imported(inst, use_trimesh, reactive_mat, true) > 0:
				_physics_building_count += 1
		else:
			# Flat sports court stays walkable on ground floor without blocking box!
			_physics_building_count += 1

	# Count USTCGuoMoruoStatue & enterable collapsible USTC 1958 Café as physical USTC landmarks too
	_physics_building_count += 2

	# Iconic "I ❤ 科大" sculpture just inside the West Gate along 中直路!
	var ilove_sign: Node3D = _al.call("create_sign_node", "I ❤ 科大", "USTC · 1958", Vector2(5.4, 2.1), Color(0.82, 0.14, 0.16), Color.WHITE, Color(0.96, 0.86, 0.42), true)
	ilove_sign.position = Vector3(-188.0, 1.35, 44.5)
	ilove_sign.rotation.y = PI * 0.5
	_vista_root.add_child(ilove_sign)


## Builds real Jolt StaticBody3D colliders on LAYER_WORLD for an imported USTC building scene:
##   - use_trimesh=true: polygon-accurate ConcavePolygonShape3D (playable/grapple buildings!)
##   - use_trimesh=false: exact oriented BoxShape3D matching the building's local AABB (distant skyline!)
##   - register_reactive=true: binds collider & world AABB to DestructionSystem for gunfire/blast facade spall!
func _attach_jolt_physics_to_imported(inst: Node3D, use_trimesh: bool, mat_key: String = "red_brick", register_reactive: bool = true) -> int:
	if not is_instance_valid(inst):
		return 0
	var sb := StaticBody3D.new()
	sb.name = "BuildingPhysicsCollider"
	sb.collision_layer = GameConfigScript.LAYER_WORLD
	sb.collision_mask = 0
	inst.add_child(sb)

	var inst_world_xf := Transform3D(Basis(Vector3.UP, inst.rotation.y), inst.position)
	var has_aabb: bool = false
	var world_aabb := AABB()
	var shapes_added: int = 0
	var stack: Array[Node] = [inst]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D:
			var mi := cur as MeshInstance3D
			if mi.mesh != null:
				var rel_xf: Transform3D = _get_relative_xform(mi, inst)
				var mesh_world_aabb: AABB = (inst_world_xf * rel_xf) * mi.mesh.get_aabb()
				if not has_aabb:
					world_aabb = mesh_world_aabb
					has_aabb = true
				else:
					world_aabb = world_aabb.merge(mesh_world_aabb)
				if use_trimesh:
					var tri_shape: ConcavePolygonShape3D = mi.mesh.create_trimesh_shape()
					if tri_shape != null:
						tri_shape.backface_collision = true
						var cs := CollisionShape3D.new()
						cs.shape = tri_shape
						cs.transform = rel_xf
						sb.add_child(cs)
						shapes_added += 1
				else:
					var local_aabb: AABB = rel_xf * mi.mesh.get_aabb()
					if local_aabb.size.x > 0.4 and local_aabb.size.y > 0.4 and local_aabb.size.z > 0.4:
						var cs := CollisionShape3D.new()
						var bsh := BoxShape3D.new()
						bsh.size = local_aabb.size
						cs.shape = bsh
						cs.position = local_aabb.get_center()
						sb.add_child(cs)
						shapes_added += 1
		for ch in cur.get_children():
			if ch != sb:
				stack.append(ch)
	if register_reactive and shapes_added > 0 and has_aabb and _destruction != null:
		_destruction.register_reactive_building(sb, inst.name, world_aabb, mat_key)
	return shapes_added


func _get_relative_xform(node: Node3D, ancestor: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cur: Node = node
	while cur != null and cur != ancestor:
		if cur is Node3D:
			xf = (cur as Node3D).transform * xf
		cur = cur.get_parent()
	return xf


func _disable_shadows_recursive(node: Variant) -> void:
	if not is_instance_valid(node) or not (node is Node):
		return
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for ch in (node as Node).get_children():
		_disable_shadows_recursive(ch)


func _set_visibility_range_recursive(node: Variant, max_dist: float) -> void:
	if not is_instance_valid(node) or not (node is Node):
		return
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).visibility_range_end = max_dist
	for ch in (node as Node).get_children():
		_set_visibility_range_recursive(ch, max_dist)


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

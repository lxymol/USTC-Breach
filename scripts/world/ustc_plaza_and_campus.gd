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
var _outer_grass_match_mat: Material = null
var _destructible_ground: Node = null
var _physics_building_count: int = 0
var _env_layer_count: int = 0
var _planter_seq: int = 0


func set_rich_lawn_material(mat: Material) -> void:
	_rich_lawn_mat = mat


func set_destructible_ground(dg: Node) -> void:
	_destructible_ground = dg


func _add_perimeter_curb_frame(rect: Rect2, base_y: float, height: float, curb_w: float, mat_key: String) -> void:
	var cy: float = base_y + height * 0.5
	var x0: float = rect.position.x
	var x1: float = rect.position.x + rect.size.x
	var z0: float = rect.position.y
	var z1: float = rect.position.y + rect.size.y
	var cx: float = (x0 + x1) * 0.5
	var cz: float = (z0 + z1) * 0.5
	var inner_z: float = maxf(0.1, rect.size.y - curb_w * 2.0)
	_add_static_box(Vector3(cx, cy, z0 + curb_w * 0.5), Vector3(rect.size.x, height, curb_w), mat_key, true, true)
	_add_static_box(Vector3(cx, cy, z1 - curb_w * 0.5), Vector3(rect.size.x, height, curb_w), mat_key, true, true)
	_add_static_box(Vector3(x0 + curb_w * 0.5, cy, cz), Vector3(curb_w, height, inner_z), mat_key, true, true)
	_add_static_box(Vector3(x1 - curb_w * 0.5, cy, cz), Vector3(curb_w, height, inner_z), mat_key, true, true)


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

	# Deep far-horizon fallback ground sheet at Y=-1.85m (below -1.60m blast craters & H2O sunken pond!)
	var far_mi := MeshInstance3D.new()
	var far_pm := PlaneMesh.new()
	far_pm.size = Vector2(1200.0, 1300.0)
	far_mi.mesh = far_pm
	far_mi.material_override = _rich_lawn_mat if _rich_lawn_mat != null else _al.call("get_material", "grass")
	far_mi.position = Vector3(0.0, -1.85, 180.0)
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
	var sphere_xforms: Array[Transform3D] = []
	var box_hedge_xforms: Array[Transform3D] = []
	var loro_hedge_xforms: Array[Transform3D] = []
	var hrng := RandomNumberGenerator.new()
	hrng.seed = 19580930
	var lawn_idx: int = 0
	for lr in lawn_rects:
		var cx: float = lr.position.x + lr.size.x * 0.5
		var cz: float = lr.position.y + lr.size.y * 0.5
		# 0.55m dark-granite perimeter curb frame + physically 3D deformable raised green lawn interior!
		if is_instance_valid(_destructible_ground) and _destructible_ground.has_method("register_raised_deformable_lawn"):
			_add_perimeter_curb_frame(lr, 0.0, 0.55, 0.28, "concrete_dark")
			_destructible_ground.call("register_raised_deformable_lawn", "plaza_lawn_%d" % lawn_idx, lr.grow(-0.26), 0.55, 0.46)
		else:
			var curb_mi := _add_static_box(Vector3(cx, 0.275, cz), Vector3(lr.size.x, 0.55, lr.size.y), "concrete_dark", true, true)
			var lawn_top := MeshInstance3D.new()
			var lawn_bm := BoxMesh.new()
			lawn_bm.size = Vector3(lr.size.x - 0.55, 0.05, lr.size.y - 0.55)
			lawn_top.mesh = lawn_bm
			lawn_top.material_override = _rich_lawn_mat if _rich_lawn_mat != null else _al.call("get_material", "grass")
			lawn_top.position = Vector3(0.0, 0.285, 0.0)
			curb_mi.add_child(lawn_top)
		lawn_idx += 1

		# Sculpted summer boxwood spheres & burgundy 红花继木 hedges softening every raised lawn corner!
		var corners: Array[Vector2] = [
			Vector2(lr.position.x + 1.15, lr.position.y + 1.15),
			Vector2(lr.position.x + lr.size.x - 1.15, lr.position.y + 1.15),
			Vector2(lr.position.x + 1.15, lr.position.y + lr.size.y - 1.15),
			Vector2(lr.position.x + lr.size.x - 1.15, lr.position.y + lr.size.y - 1.15),
		]
		for ci in range(corners.size()):
			var cp: Vector2 = corners[ci]
			if ci % 2 == 0:
				var sc: float = hrng.randf_range(0.76, 1.02)
				var b := Basis(Vector3.UP, hrng.randf_range(0.0, TAU)).scaled(Vector3(sc, sc * 0.92, sc))
				sphere_xforms.append(Transform3D(b, Vector3(cp.x, 0.56, cp.y)))
			else:
				var sy: float = hrng.randf_range(0.78, 0.98)
				var b_l := Basis(Vector3.UP, 0.0 if (ci < 2) else PI * 0.5).scaled(Vector3(0.84, sy, 0.88))
				loro_hedge_xforms.append(Transform3D(b_l, Vector3(cp.x, 0.56, cp.y)))

		# Crisp manicured boxwood hedge rows lining the walkway-facing edges of every raised lawn!
		var steps_z: int = clampi(int(lr.size.y / 3.2), 2, 7)
		var seg_span: float = (lr.size.y - 2.6) / float(steps_z)
		for sz_i in range(steps_z):
			var tz: float = lr.position.y + 1.3 + (float(sz_i) + 0.5) * seg_span
			var edge_x: float = (lr.position.x + lr.size.x - 0.88) if cx < 0.0 else (lr.position.x + 0.88)
			var sy2: float = hrng.randf_range(0.74, 0.92)
			var sx2: float = clampf(seg_span * 0.46, 0.78, 1.18)
			var b2 := Basis(Vector3.UP, PI * 0.5).scaled(Vector3(sx2, sy2, 0.86))
			if sz_i % 3 == 1:
				loro_hedge_xforms.append(Transform3D(b2, Vector3(edge_x, 0.56, tz)))
			else:
				box_hedge_xforms.append(Transform3D(b2, Vector3(edge_x, 0.56, tz)))

	# Place sculpted summer boxwood spheres ONLY for manifest plaza_clipped_shrubs sitting inside raised lawns
	# (keeps Guo Moruo Square's inlaid granite walkways 100% crisp and free of stray shrubs on stone tiles!)
	var manifest: Dictionary = _al.call("load_ustc_nature_manifest") if (_al != null and _al.has_method("load_ustc_nature_manifest")) else {}
	for ps in (manifest.get("plaza_clipped_shrubs", []) as Array):
		if not (ps is Dictionary):
			continue
		var psd: Dictionary = ps as Dictionary
		var px: float = float(psd.get("x", 0.0))
		var pz: float = float(psd.get("z", 0.0))
		var on_lawn: bool = false
		for lr in lawn_rects:
			if lr.grow(-0.9).has_point(Vector2(px, pz)):
				on_lawn = true
				break
		if not on_lawn:
			continue
		var pr: float = clampf(float(psd.get("r", 0.75)), 0.55, 1.05)
		var ph: float = clampf(float(psd.get("h", 0.75)), 0.58, 0.98)
		var pb := Basis(Vector3.UP, hrng.randf_range(0.0, TAU)).scaled(Vector3(pr, ph, pr))
		sphere_xforms.append(Transform3D(pb, Vector3(px, 0.56, pz)))

	# GPU-batched photorealistic summer sculpted botanicals (ZERO material_override so multi-surface core + alpha-leaf ShaderMaterial render intact!)
	_spawn_summer_shrub_multimesh("PlazaBoxwoodSpheres", "boxwood_sphere", sphere_xforms, true, 125.0)
	_spawn_summer_shrub_multimesh("PlazaBoxwoodHedges", "boxwood_hedge", box_hedge_xforms, true, 125.0)
	_spawn_summer_shrub_multimesh("PlazaLoropetalumHedges", "loropetalum_hedge", loro_hedge_xforms, true, 125.0)


# ---------------------------------------------------------------------------
# Origin (0, 0, 0): Museum-Grade 郭沫若先生铜像 (imported from williamjoe-hub/USTC v6.0.0!)
# Snapped to exact aligned coordinates pos=(0.0, 0.0, 0.0), rot_y=-0.26° + clean Jolt colliders!
# ---------------------------------------------------------------------------
func _build_guo_moruo_statue() -> void:
	var statue_scene: Node3D = _al.call("instantiate_scene", "ustc_guo_statue") if _al != null else null
	if statue_scene != null:
		var statue_pos := Vector3(0.0, 0.02, 0.0)
		var statue_yaw: float = deg_to_rad(-0.26)
		# Spatially slice monolithic GEO-guo-郭沫若像 (14m x 5.1m x 8m) into ~45 localized destructible parts:
		#   - 2m x 2m granite terrace tiles (Y < 0.44m)
		#   - 2x3x2 pedestal stone blocks (0.44m <= Y < 2.68m)
		#   - 3 independent launchable bronze figure sections (lower robe/legs, torso/arms, head)
		var src_mi: MeshInstance3D = null
		var stack: Array[Node] = [statue_scene]
		while not stack.is_empty():
			var cur: Node = stack.pop_back()
			if cur is MeshInstance3D and (cur as MeshInstance3D).mesh != null:
				src_mi = cur as MeshInstance3D
				break
			for ch in cur.get_children():
				stack.append(ch)

		if src_mi != null and _destruction != null and _destruction.has_method("slice_mesh_instance_into_destructible_parts"):
			var slice_root := Node3D.new()
			slice_root.name = "USTCGuoMoruoStatueParts"
			_decor_root.add_child(slice_root)
			var classifier := func(c: Vector3) -> Dictionary:
				if c.y < 0.44:
					var gx: int = int(floor(c.x / 2.0))
					var gz: int = int(floor(c.z / 2.0))
					return {"key": "terrace_%d_%d" % [gx, gz], "mat_key": "granite_plaza", "hp": 66.0, "mass": 56.0, "launchable": false}
				if c.y < 2.68:
					var px: int = 0 if c.x < 0.0 else 1
					var py: int = clampi(int(floor((c.y - 0.44) / 0.75)), 0, 2)
					var pz: int = 0 if c.z < 0.0 else 1
					return {"key": "ped_%d_%d_%d" % [px, py, pz], "mat_key": "granite_plaza", "hp": 76.0, "mass": 62.0, "launchable": false}
				if c.y < 3.65:
					return {"key": "bronze_lower", "mat_key": "bronze_statue", "hp": 80.0, "mass": 72.0, "launchable": true, "sfx_tag": "metal"}
				if c.y < 4.42:
					return {"key": "bronze_torso", "mat_key": "bronze_statue", "hp": 76.0, "mass": 64.0, "launchable": true, "sfx_tag": "metal"}
				return {"key": "bronze_head", "mat_key": "bronze_statue", "hp": 64.0, "mass": 42.0, "launchable": true, "sfx_tag": "metal"}
			var sliced_cnt: int = int(_destruction.call(
				"slice_mesh_instance_into_destructible_parts",
				PLAZA_ID,
				src_mi,
				statue_scene,
				slice_root,
				_static_root,
				statue_pos,
				statue_yaw,
				classifier
			))
			if sliced_cnt > 0:
				statue_scene.free()
				return

		statue_scene.name = "USTCGuoMoruoStatue"
		statue_scene.position = statue_pos
		statue_scene.rotation.y = statue_yaw
		_decor_root.add_child(statue_scene)

		var sb := StaticBody3D.new()
		sb.name = "GuoStatueCollider"
		sb.collision_layer = GameConfigScript.LAYER_WORLD
		sb.collision_mask = 0
		sb.position = Vector3.ZERO
		sb.rotation.y = statue_yaw
		var ped_cs := CollisionShape3D.new()
		var ped_sh := BoxShape3D.new()
		ped_sh.size = Vector3(2.45, 2.25, 2.05)
		ped_cs.shape = ped_sh
		ped_cs.position = Vector3(0.0, 1.48, 0.0)
		sb.add_child(ped_cs)
		_static_root.add_child(sb)
		if _destruction != null:
			_destruction.register_destructible_prop(PLAZA_ID, sb, statue_scene, 110.0, "bronze_statue", Vector3(1.05, 1.05, 1.05), 85.0)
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
	_planter_seq += 1
	var base_rect := Rect2(pos.x - size.x * 0.5, pos.z - size.z * 0.5, size.x, size.z)
	var coping_rect := Rect2(pos.x - (size.x + 0.18) * 0.5, pos.z - (size.z + 0.18) * 0.5, size.x + 0.18, size.z + 0.18)
	# Perimeter dark granite wall + maroon coping frame enclosing physically 3D deformable raised green turf!
	if is_instance_valid(_destructible_ground) and _destructible_ground.has_method("register_raised_deformable_lawn"):
		_add_perimeter_curb_frame(base_rect, 0.0, size.y, 0.28, "concrete_dark")
		_add_perimeter_curb_frame(coping_rect, size.y, 0.14, 0.34, "granite_maroon")
		_destructible_ground.call("register_raised_deformable_lawn", "plaza_planter_%d" % _planter_seq, base_rect.grow(-0.24), size.y + 0.14, 0.52)
	else:
		_add_static_box(Vector3(pos.x, size.y * 0.5, pos.z), size, "concrete_dark", true, true)
		var coping_mi := _add_static_box(Vector3(pos.x, size.y + 0.07, pos.z), Vector3(size.x + 0.18, 0.14, size.z + 0.18), "granite_maroon", true, true)
		var turf_mat := (_al.call("get_material", "grass") as StandardMaterial3D).duplicate() as StandardMaterial3D
		turf_mat.albedo_color = Color(0.24, 0.42, 0.20, 1.0)
		turf_mat.roughness = 0.94
		turf_mat.normal_scale = 1.25
		var turf_mi := MeshInstance3D.new()
		var turf_bm := BoxMesh.new()
		turf_bm.size = Vector3(size.x - 0.34, 0.22, size.z - 0.34)
		turf_mi.mesh = turf_bm
		turf_mi.material_override = turf_mat
		turf_mi.position = Vector3(0.0, 0.08, 0.0)
		coping_mi.add_child(turf_mi)

	# GPU-instanced clusters of real summer botanical hedges (100% destructible on top!)
	_populate_planter_shrub_clusters(pos, size)


func _populate_planter_shrub_clusters(pos: Vector3, size: Vector3) -> void:
	# Crisp manicured summer botanical hedges using AssetLibrary.get_summer_shrub_mesh(...) —
	# emerald boxwood collar around raised burgundy 红花继木 crown + sculpted boxwood globe endcaps!
	# Replaces 156k-tri shrub_01 for silky frame pacing & razor-authentic Guo Moruo Plaza horticulture!
	var green_xforms: Array[Transform3D] = []
	var burgundy_xforms: Array[Transform3D] = []
	var sphere_xforms: Array[Transform3D] = []
	var base_y: float = pos.y + size.y + 0.14
	var half_x: float = size.x * 0.5 - 0.68
	var half_z: float = size.z * 0.5 - 0.68

	if size.z >= size.x:
		# North elongated planter (4.8m x 19.3m): flanking emerald boxwood hedges + raised central burgundy 红花继木 ribbon
		var n_seg: int = 8
		var seg_z: float = (size.z - 1.6) / float(n_seg)
		for i in range(n_seg):
			var wz: float = pos.z - (size.z - 1.6) * 0.5 + (float(i) + 0.5) * seg_z
			var bx := Basis(Vector3.UP, PI * 0.5).scaled(Vector3(seg_z * 0.54, 0.86, 0.82))
			green_xforms.append(Transform3D(bx, Vector3(pos.x - half_x, base_y, wz)))
			green_xforms.append(Transform3D(bx, Vector3(pos.x + half_x, base_y, wz)))
		for j in range(7):
			var cz: float = pos.z - (size.z - 3.6) * 0.5 + (float(j) + 0.5) * ((size.z - 3.6) / 7.0)
			var bl := Basis(Vector3.UP, PI * 0.5).scaled(Vector3(1.18, 1.15, 1.38))
			burgundy_xforms.append(Transform3D(bl, Vector3(pos.x, base_y + 0.08, cz)))
		sphere_xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(0.95, 0.92, 0.95)), Vector3(pos.x, base_y + 0.06, pos.z - size.z * 0.5 + 1.05)))
		sphere_xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(0.95, 0.92, 0.95)), Vector3(pos.x, base_y + 0.06, pos.z + size.z * 0.5 - 1.05)))
	else:
		# South wide planter (12.6m x 7.0m): N/S emerald boxwood collar + lush central burgundy 红花继木 terrace + corner globes
		var n_seg: int = 5
		var seg_x: float = (size.x - 1.8) / float(n_seg)
		for i in range(n_seg):
			var wx: float = pos.x - (size.x - 1.8) * 0.5 + (float(i) + 0.5) * seg_x
			var bx := Basis(Vector3.UP, 0.0).scaled(Vector3(seg_x * 0.54, 0.88, 0.86))
			green_xforms.append(Transform3D(bx, Vector3(wx, base_y, pos.z - half_z)))
			green_xforms.append(Transform3D(bx, Vector3(wx, base_y, pos.z + half_z)))
		for j in range(4):
			var cx: float = pos.x - (size.x - 3.8) * 0.5 + (float(j) + 0.5) * ((size.x - 3.8) / 4.0)
			var bl := Basis(Vector3.UP, 0.0).scaled(Vector3(1.22, 1.18, 1.95))
			burgundy_xforms.append(Transform3D(bl, Vector3(cx, base_y + 0.08, pos.z)))
		for sx_s in [-1.0, 1.0]:
			for sz_s in [-1.0, 1.0]:
				sphere_xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(0.88, 0.86, 0.88)), Vector3(pos.x + sx_s * (half_x - 0.15), base_y + 0.04, pos.z + sz_s * (half_z - 0.15))))

	var p_tag: int = _planter_seq
	_planter_seq += 1
	_spawn_summer_shrub_multimesh("PlanterBoxwoodHedge_%d" % p_tag, "boxwood_hedge", green_xforms, true, 125.0, true)
	_spawn_summer_shrub_multimesh("PlanterLoropetalumCrown_%d" % p_tag, "loropetalum_hedge", burgundy_xforms, true, 125.0, true)
	_spawn_summer_shrub_multimesh("PlanterBoxwoodGlobes_%d" % p_tag, "boxwood_sphere", sphere_xforms, true, 125.0, true)


func _spawn_summer_shrub_multimesh(
	mm_name: String,
	shrub_kind: String,
	xforms: Array[Transform3D],
	cast_shadows: bool,
	max_dist: float,
	register_physics: bool = true,
	wing_id: String = ""
) -> MultiMeshInstance3D:
	if xforms.is_empty() or _al == null or not _al.has_method("get_summer_shrub_mesh"):
		return null
	var smesh: Mesh = _al.call("get_summer_shrub_mesh", shrub_kind) as Mesh
	if smesh == null:
		return null
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = false
	mm.mesh = smesh
	mm.instance_count = xforms.size()
	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = mm_name
	mmi.multimesh = mm
	# Leave material_override null so multi-surface core + alpha-cutout summer foliage ShaderMaterials render intact!
	# NEVER cull wide shrub batches via visibility_range_end (Godot measures from AABB center and drops the entire batch!)
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = 0.0
	mmi.ignore_occlusion_culling = true
	_apply_multimesh_custom_aabb(mmi, xforms, 6.0)
	var _unused_max_dist: float = max_dist
	_decor_root.add_child(mmi)

	if register_physics and _destruction != null and shrub_kind != "wisteria_curtain":
		var origins: Array[Vector3] = []
		var radii := PackedFloat32Array()
		var heights := PackedFloat32Array()
		origins.resize(xforms.size())
		radii.resize(xforms.size())
		heights.resize(xforms.size())
		for i in range(xforms.size()):
			var xf: Transform3D = xforms[i]
			var sx: float = maxf(xf.basis.x.length(), 0.35)
			var sy: float = maxf(xf.basis.y.length(), 0.35)
			var sz: float = maxf(xf.basis.z.length(), 0.35)
			origins[i] = xf.origin
			if shrub_kind == "boxwood_sphere":
				radii[i] = 0.56 * maxf(sx, sz)
				heights[i] = 0.94 * sy
			else:
				radii[i] = 0.72 * maxf(sx, sz)
				heights[i] = 0.86 * sy
		_destruction.register_batched_foliage_group(mm_name, mmi, origins, radii, heights, wing_id)

	return mmi


# ---------------------------------------------------------------------------
# (0.4, +83.0): Semi-Circular 6-Step Granite Flagpole Terrace + 3 Silver Flagpoles
# Center 17m Red National Flag + Flank 15.5m Blue CAS & USTC Flags with Wind-Ripple Shader!
# ---------------------------------------------------------------------------
func _build_flagpole_terrace() -> void:
	var fc := Vector3(0.4, 0.0, 83.0)
	# 6 concentric curved grey granite step rings subdivided into localized radial stone wedges (Y = 0..1.02m)!
	var ring_specs: Array[Array] = [
		[7.78, 8.50, 0.0, 0.17, 24, "granite_plaza"],
		[7.06, 7.78, 0.0, 0.34, 22, "granite_plaza"],
		[6.34, 7.06, 0.0, 0.51, 20, "granite_plaza"],
		[5.62, 6.34, 0.0, 0.68, 18, "granite_plaza"],
		[4.90, 5.62, 0.0, 0.85, 16, "granite_plaza"],
		[4.00, 4.90, 0.0, 1.02, 14, "granite_plaza"],
		# Maroon granite podium crowning the flagpole terrace (Y = 0..1.52m, outer ring + center pie wedges!)
		[2.00, 4.00, 0.0, 1.52, 12, "granite_maroon"],
		[0.00, 2.00, 0.0, 1.52, 6,  "granite_maroon"],
	]
	for rs in ring_specs:
		_destruction.register_circular_step_ring(
			PLAZA_ID,
			fc,
			float(rs[0]),
			float(rs[1]),
			float(rs[2]),
			float(rs[3]),
			int(rs[4]),
			str(rs[5]),
			_static_root,
			_static_root,
			68.0
		)

	# 3 Tall Silver Flagpoles + Animated Wind-Rippling Flags!
	var poles: Array[Dictionary] = [
		{"x": fc.x, "h": 17.0, "col": Color(0.84, 0.12, 0.12), "accent": Color(0.98, 0.84, 0.22), "name": "NationalFlag"},
		{"x": fc.x - 2.6, "h": 15.5, "col": Color(0.08, 0.30, 0.62), "accent": Color(0.94, 0.96, 1.0), "name": "CASFlag"},
		{"x": fc.x + 2.6, "h": 15.5, "col": Color(0.02, 0.34, 0.64), "accent": Color(0.96, 0.86, 0.42), "name": "USTCFlag"},
	]
	for p in poles:
		var px: float = float(p["x"])
		var ph: float = float(p["h"])
		var pole_root := Node3D.new()
		pole_root.name = "Flagpole_%s" % str(p["name"])
		pole_root.position = Vector3(px, 1.52, fc.z)
		_decor_root.add_child(pole_root)

		_add_sculpt_cyl(pole_root, Vector3(0.0, ph * 0.5, 0.0), 0.11, 0.13, ph, Vector3.ZERO, _al.call("get_material", "steel_silver"))
		# Golden finial orb atop each flagpole
		var finial := MeshInstance3D.new()
		var fs := SphereMesh.new()
		fs.radius = 0.20
		finial.mesh = fs
		finial.material_override = _al.call("get_material", "gold_calligraphy")
		finial.position = Vector3(0.0, ph + 0.14, 0.0)
		pole_root.add_child(finial)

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
		flag_mi.position = Vector3(1.35, ph - 0.95, 0.0)
		pole_root.add_child(flag_mi)

		var pole_body := _create_prop_body(Vector3(px, 1.52 + ph * 0.5, fc.z), Vector3(0.42, ph + 0.3, 0.42), 0.0)
		_destruction.register_launchable_prop(PLAZA_ID, pole_body, pole_root, 42.0, "steel_silver", Vector3(0.48, minf(ph, 6.5), 0.48), 38.0, Vector3(0.0, ph * 0.5, 0.0), "metal")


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

	# 1. Fine-Grained Ground-Supported Timber Café Floor Plinth & Outdoor Wooden Patio Deck (0.85m tiles!)
	_destruction.register_floor_slab(CAFE_ID, Vector3(XM, FLOOR_Y * 0.5, ZM), W, D, FLOOR_Y, "wood", 0.85, true)
	_destruction.register_floor_slab(CAFE_ID, Vector3(XM, 0.12, 11.2), W + 0.6, 5.2, 0.24, "wood", 0.85, true)
	_add_static_box(Vector3(XM, 0.07, 13.88), Vector3(W + 0.85, 0.14, 0.24), "granite_plaza", true)
	_add_static_box(Vector3(XM - W * 0.5 - 0.36, 0.07, 11.2), Vector3(0.24, 0.14, 5.45), "granite_plaza", true)
	_add_static_box(Vector3(XM + W * 0.5 + 0.36, 0.07, 11.2), Vector3(0.24, 0.14, 5.45), "granite_plaza", true)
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

	# Exposed dark timber eave rafters & warm glowing bistro string-light bulbs under South porch overhang (wing-bound!)
	var eave_trim_root := Node3D.new()
	eave_trim_root.name = "CafeTimberEavesAndStringLights"
	_decor_root.add_child(eave_trim_root)
	var wood_eave_mat: Material = _al.call("get_material", "wood")
	var bulb_mat := StandardMaterial3D.new()
	bulb_mat.albedo_color = Color(1.0, 0.94, 0.78)
	bulb_mat.emission_enabled = true
	bulb_mat.emission = Color(1.0, 0.86, 0.52)
	bulb_mat.emission_energy_multiplier = 2.4
	var bulb_sphere := SphereMesh.new()
	bulb_sphere.radius = 0.055
	bulb_sphere.height = 0.11
	for ri in range(9):
		var rx: float = X0 + 0.8 + float(ri) * ((W - 1.6) / 8.0)
		_add_sculpt_box(eave_trim_root, Vector3(rx, 3.49, Z1 + 1.05), Vector3(0.11, 0.14, 2.25), Vector3.ZERO, wood_eave_mat)
		_add_sculpt_box(eave_trim_root, Vector3(rx, 3.28, Z1 + 0.25), Vector3(0.10, 0.42, 0.10), Vector3(0.55, 0.0, 0.0), wood_eave_mat)
		var b_mi := MeshInstance3D.new()
		b_mi.mesh = bulb_sphere
		b_mi.material_override = bulb_mat
		b_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		b_mi.position = Vector3(rx, 3.36, Z1 + 2.02)
		eave_trim_root.add_child(b_mi)
	_destruction.register_wing_static_node("cafe_1958", eave_trim_root, null, 1)

	# (Exterior roof billboards removed for clean authentic campus architecture; keep interior café menu board)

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

	# Bookshelves along North-East interior wall (destructible wood props + wing-bound!)
	for bx in [-41.2, -39.4, -37.6]:
		var bs_pos := Vector3(bx, FLOOR_Y, -1.25)
		var bs: Node3D = _al.call("instantiate_scene", "bookshelf")
		if bs != null:
			bs.position = bs_pos
			_decor_root.add_child(bs)
			var bs_body := _create_prop_body(bs_pos + Vector3(0.0, 1.02, 0.0), Vector3(1.15, 2.04, 0.46), 0.0)
			_destruction.register_destructible_prop(CAFE_ID, bs_body, bs, 42.0, "wood", Vector3(1.15, 1.85, 0.46), 45.0)
			_destruction.register_wing_prop("cafe_1958", bs_body, 0, false, 0)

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

	# Lush July hanging summer wisteria vines draping along 1958 Café's timber porch overhang (wing-bound!) + manicured patio boxwood globes!
	if _al != null and _al.has_method("get_summer_shrub_mesh"):
		var w_mesh: Mesh = _al.call("get_summer_shrub_mesh", "wisteria_curtain") as Mesh
		if w_mesh != null:
			var cafe_vines := Node3D.new()
			cafe_vines.name = "CafeSummerWisteriaDrapes"
			cafe_vines.position = Vector3(XM, 3.58, Z1 + 2.02)
			_decor_root.add_child(cafe_vines)
			for vi in range(7):
				var vx: float = -8.2 + float(vi) * 2.72
				var vmi := MeshInstance3D.new()
				vmi.mesh = w_mesh
				vmi.position = Vector3(vx, 0.0, 0.0)
				vmi.scale = Vector3(1.02, 0.72 if (vi % 2 == 0) else 0.86, 1.0)
				vmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
				cafe_vines.add_child(vmi)
			_destruction.register_wing_static_node("cafe_1958", cafe_vines, null, 1)
		var cafe_spheres: Array[Transform3D] = [
			Transform3D(Basis.IDENTITY.scaled(Vector3(0.86, 0.84, 0.86)), Vector3(X0 - 0.85, 0.24, Z1 + 4.4)),
			Transform3D(Basis.IDENTITY.scaled(Vector3(0.86, 0.84, 0.86)), Vector3(X1 + 0.85, 0.24, Z1 + 4.4)),
			Transform3D(Basis.IDENTITY.scaled(Vector3(0.82, 0.80, 0.82)), Vector3(X1 + 0.95, 0.0, 1.2)),
			Transform3D(Basis.IDENTITY.scaled(Vector3(0.82, 0.80, 0.82)), Vector3(X1 + 0.95, 0.0, 5.5)),
		]
		_spawn_summer_shrub_multimesh("CafePatioBoxwoodGlobes", "boxwood_sphere", cafe_spheres, true, 110.0)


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
			var w_parts: Array = [
				{"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, r.size.y * 0.5, 0.0)), "size": Vector3(r.size.x + 0.14, 0.11, thickness + 0.06)},
				{"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, -r.size.y * 0.5, 0.0)), "size": Vector3(r.size.x + 0.18, 0.12, thickness + 0.10)},
				{"xform": Transform3D(Basis.IDENTITY, Vector3(-r.size.x * 0.5, 0.0, 0.0)), "size": Vector3(0.10, r.size.y, thickness + 0.05)},
				{"xform": Transform3D(Basis.IDENTITY, Vector3(r.size.x * 0.5, 0.0, 0.0)), "size": Vector3(0.10, r.size.y, thickness + 0.05)},
				{"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 0.0)), "size": Vector3(0.07, r.size.y, thickness + 0.03)},
			]
			var f_mi := MeshInstance3D.new()
			f_mi.mesh = DestructionSystemScript.build_merged_box_array_mesh({"wood": w_parts}, _al)
			f_mi.position = wc
			f_mi.rotation.y = yaw_rad
			_decor_root.add_child(f_mi)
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
			_destruction.register_destructible_prop(CAFE_ID, f_body, f_mi, 32.0, "wood", Vector3(r.size.x * 0.45, r.size.y * 0.45, thickness), 24.0, pid, r)
			if wing_id != "":
				_destruction.register_wing_prop(wing_id, f_body, 0, false, 0)


func _add_cafe_step_ramp(p_start: Vector3, p_end: Vector3, width: float) -> void:
	var diff := p_end - p_start
	var horiz_len: float = Vector2(diff.x, diff.z).length()
	if horiz_len < 0.05:
		return
	var sb := StaticBody3D.new()
	sb.collision_mask = 0
	sb.position = (p_start + p_end) * 0.5 - Vector3(0.0, 0.08, 0.0)
	sb.basis = Basis(Vector3.UP, atan2(diff.x, diff.z)) * Basis(Vector3.RIGHT, -atan2(diff.y, horiz_len))
	var cs := CollisionShape3D.new()
	var bsh := BoxShape3D.new()
	bsh.size = Vector3(width, 0.16, diff.length() + 0.12)
	cs.shape = bsh
	sb.add_child(cs)
	_static_root.add_child(sb)
	if _destruction != null:
		_destruction.register_destructible_prop(CAFE_ID, sb, null, 55.0, "wood", Vector3(0.8, 0.25, 0.8), 35.0)


# ---------------------------------------------------------------------------
# 校风纪念碑 (+51.9, +11.0, "勤奋学习 红专并进") & 3 Scientist Bronze Busts
# ---------------------------------------------------------------------------
func _build_motto_stele_and_scientist_busts() -> void:
	# 1. 校风纪念碑 (+51.9, 0.0, +11.0): Exact 3.0m L x 1.5m H x 0.32m D dark granite horizontal stele (100% launchable!)
	var mp := Vector3(51.9, 0.0, 11.0)
	_add_static_box(Vector3(mp.x, 0.20, mp.z), Vector3(5.6, 0.40, 4.2), "granite_plaza", true)
	_add_static_box(Vector3(mp.x, 0.52, mp.z), Vector3(3.6, 0.28, 0.85), "granite_maroon", true)

	var stele_root := Node3D.new()
	stele_root.name = "USTCMottoStele"
	stele_root.position = Vector3(mp.x, 0.66, mp.z)
	_decor_root.add_child(stele_root)
	_add_sculpt_box(stele_root, Vector3(0.0, 0.75, 0.0), Vector3(3.0, 1.50, 0.32), Vector3.ZERO, _al.call("get_material", "concrete_dark"))

	var motto_front: Node3D = _al.call("create_sign_node",
		"勤奋学习  红专并进",
		"郭沫若题 · 中国科学技术大学校风",
		Vector2(2.85, 1.32),
		Color(0.16, 0.17, 0.18, 1.0),
		Color(0.96, 0.84, 0.44, 1.0),
		Color(0.75, 0.65, 0.38, 1.0)
	)
	motto_front.position = Vector3(0.0, 0.75, 0.17)
	stele_root.add_child(motto_front)

	var motto_back: Node3D = _al.call("create_sign_node",
		"永恒的东风",
		"迎接着永恒的东风，把红旗高举起来",
		Vector2(2.85, 1.32),
		Color(0.16, 0.17, 0.18, 1.0),
		Color(0.92, 0.84, 0.55, 1.0),
		Color(0.72, 0.64, 0.40, 1.0)
	)
	motto_back.position = Vector3(0.0, 0.75, -0.17)
	motto_back.rotation.y = PI
	stele_root.add_child(motto_back)

	var stele_body := _create_prop_body(Vector3(mp.x, 1.41, mp.z), Vector3(3.0, 1.50, 0.38), 0.0)
	_destruction.register_launchable_prop(PLAZA_ID, stele_body, stele_root, 58.0, "concrete_dark", Vector3(3.0, 1.50, 0.38), 58.0, Vector3(0.0, 0.75, 0.0), "brick_crumble")

	# 2. 3 Scientist Bronze Busts on Polished Dark-Maroon Square Granite Columns (100% launchable!)
	var busts: Array[Dictionary] = [
		{"name": "华罗庚像", "sub": "HUA LUOGENG", "pos": Vector3(-49.9, 0.55, 35.8), "yaw": PI * 0.5},
		{"name": "郭永怀像", "sub": "GUO YONGHUAI", "pos": Vector3(-49.2, 0.55, 67.0), "yaw": PI * 0.5},
		{"name": "钱临照像", "sub": "QIAN LINZHAO", "pos": Vector3(53.7, 0.55, 61.2), "yaw": -PI * 0.5},
	]
	for b in busts:
		_build_scientist_bust(b["pos"] as Vector3, float(b["yaw"]), str(b["name"]), str(b["sub"]))


func _build_scientist_bust(base_pos: Vector3, yaw: float, title: String, subtitle: String) -> void:
	# 5m x 5m granite-bordered lawn pad (auto-subdivided into fine 0.85m granite tiles!)
	_add_static_box(base_pos + Vector3(0.0, 0.06, 0.0), Vector3(5.0, 0.12, 5.0), "granite_plaza", true)

	# 1. Independently destructible maroon granite pedestal column + plaque
	var ped_root := Node3D.new()
	ped_root.name = "ScientistPedestal_%s" % title
	ped_root.position = base_pos + Vector3(0.0, 0.12, 0.0)
	ped_root.rotation.y = yaw
	_decor_root.add_child(ped_root)
	_add_sculpt_box(ped_root, Vector3(0.0, 0.90, 0.0), Vector3(0.80, 1.80, 0.80), Vector3.ZERO, _al.call("get_material", "granite_maroon"))
	var lbl: Node3D = _al.call("create_sign_node", title, subtitle, Vector2(0.72, 0.36), Color(0.22, 0.10, 0.10), Color(0.96, 0.86, 0.52))
	lbl.position = Vector3(0.0, 1.23, 0.43)
	ped_root.add_child(lbl)
	var ped_body := _create_prop_body(base_pos + Vector3(0.0, 1.02, 0.0), Vector3(0.84, 1.80, 0.84), yaw)
	_destruction.register_destructible_prop(PLAZA_ID, ped_body, ped_root, 58.0, "granite_maroon", Vector3(0.78, 0.82, 0.78), 52.0)

	# 2. Independently launchable dark-bronze scientist bust atop the pedestal!
	var bust_root := Node3D.new()
	bust_root.name = "ScientistBust_%s" % title
	bust_root.position = base_pos + Vector3(0.0, 1.92, 0.0)
	bust_root.rotation.y = yaw
	_decor_root.add_child(bust_root)
	var bronze: StandardMaterial3D = _al.call("get_material", "bronze_statue")
	_add_sculpt_box(bust_root, Vector3(0.0, 0.24, 0.0), Vector3(0.56, 0.44, 0.30), Vector3.ZERO, bronze)
	_add_sculpt_cyl(bust_root, Vector3(0.0, 0.52, 0.0), 0.10, 0.12, 0.14, Vector3.ZERO, bronze)
	var hd := MeshInstance3D.new()
	var hs := SphereMesh.new()
	hs.radius = 0.16
	hs.height = 0.38
	hd.mesh = hs
	hd.material_override = bronze
	hd.position = Vector3(0.0, 0.69, 0.02)
	bust_root.add_child(hd)
	var bust_body := _create_prop_body(base_pos + Vector3(0.0, 2.38, 0.0), Vector3(0.62, 0.90, 0.48), yaw)
	_destruction.register_launchable_prop(PLAZA_ID, bust_body, bust_root, 36.0, "bronze_statue", Vector3(0.62, 0.90, 0.48), 32.0, Vector3(0.0, 0.45, 0.0), "metal")


# ---------------------------------------------------------------------------
# Authentic USTC Streetscape: Green Road Signs, Blue Directional Signposts,
# Poly Haven Street Lamps, Benches, Shrubs, Bulletin Boards & Playable Perimeter!
# ---------------------------------------------------------------------------
func _build_streetscape_and_perimeter() -> void:
	# 1. Iconic Curved-Top Forest-Green USTC Street Signs on Silver Poles
	_build_ustc_street_sign(Vector3(70.5, 0.0, 12.0), PI * 0.5, "←南  天使路  北→", "Tian Shi Lu")
	_build_ustc_street_sign(Vector3(70.5, 0.0, 62.0), PI * 0.5, "←南  天使路  北→", "Tian Shi Lu")
	_build_ustc_street_sign(Vector3(18.0, 0.0, -7.2), 0.0, "←西  勤奋路  东→", "Qin Fen Lu")
	_build_ustc_street_sign(Vector3(-18.5, 0.0, 88.5), 0.0, "←西  红专路  东→", "Hong Zhuan Lu")
	_build_ustc_street_sign(Vector3(-72.2, 0.0, 28.5), -PI * 0.5, "←南  郭沫若路  北→", "Guo Mo Ruo Lu")

	# 2. Iconic Royal-Blue Multi-Blade USTC Directional Signposts!
	_build_directional_signpost(Vector3(68.5, 0.0, -6.5), ["↑ 第一教学楼", "→ 水上报告厅", "↓ 东区图书馆", "← 郭沫若广场"])
	_build_directional_signpost(Vector3(-26.5, 0.0, 16.0), ["↑ 第一教学楼", "← 1958 咖啡馆", "↓ 老图书馆", "→ 水上报告厅"])
	_build_directional_signpost(Vector3(32.5, 0.0, 87.5), ["↑ 郭沫若像", "→ 第二教学楼", "↓ 东区图书馆", "← 郭沫若路"])

	# 3. Red-Header USTC 宣传栏 Bulletin Boards (tactical plaza cover + authentic campus vibe!)
	_build_bulletin_board(Vector3(-27.0, 0.0, -4.5), 0.0, "中国科大新闻宣传栏", "科教报国 · 追求卓越")
	_build_bulletin_board(Vector3(29.0, 0.0, -4.5), 0.0, "东区校园文化公告", "红专并进 · 理实交融")
	_build_bulletin_board(Vector3(-29.2, 0.0, 48.0), PI * 0.5, "物理学院学术海报栏", "格物致理 · 量子前沿")
	_build_bulletin_board(Vector3(35.0, 0.0, 48.0), -PI * 0.5, "少年班学院风采展", "因材施教 · 追求一流")
	_build_bulletin_board(Vector3(-64.0, 0.55, 74.0), PI * 0.5, "郭沫若路校园导览", "西大门 · 周光召楼")
	_build_bulletin_board(Vector3(64.0, 0.55, 74.0), -PI * 0.5, "天使路东区导览", "水上报告厅 · 二教")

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

	# 6. High-Detail Summer Corridor Landmarks (老北门, 樱花大道, 东区西大门, 3D I❤科大, 中直路) + Tight L-Shaped Corridor Airwalls!
	_build_corridor_landmarks()
	_build_batched_campus_life_props()
	_build_tight_corridor_airwalls_and_cues()


## Builds the tight 10-segment L-shaped playable corridor airwall enclosing:
##   - Central Hero Core: X[-88..+136], Z[-82..+162]
##   - North Approach (老北门 -> 樱花大道 -> 眼镜湖 -> 一教): X[-90..+88], Z[-250..-75]
##   - West Approach (东区西大门 -> I❤科大 -> 中直路 -> Plaza): X[-214..-72], Z[-52..+88]
## Zero interior seams blocking passage; visual road-cut bollards cue outer boundary exits cleanly!
func _build_tight_corridor_airwalls_and_cues() -> void:
	# 1. North-most wall behind 老北门 (Z = -250.5, X[-90.5..+88.5])
	_add_invisible_wall(Vector3(-1.0, 28.0, -250.5), Vector3(180.5, 58.0, 1.5))
	# 2. North-East wall along North Approach east rim (X = +88.5, Z[-250.5..-82.5])
	_add_invisible_wall(Vector3(88.5, 28.0, -166.5), Vector3(1.5, 58.0, 169.5))
	# 3. East-North step wall above H2O / SGY (Z = -82.5, X[+88.5..+136.5])
	_add_invisible_wall(Vector3(112.5, 28.0, -82.5), Vector3(49.5, 58.0, 1.5))
	# 4. East-most wall behind H2O, SGY, East edge of Old Library (X = +136.5, Z[-82.5..+162.5])
	_add_invisible_wall(Vector3(136.5, 28.0, 40.0), Vector3(1.5, 58.0, 246.5))
	# 5. South-most wall behind Old Library / New Library front (Z = +162.5, X[-88.5..+136.5])
	_add_invisible_wall(Vector3(24.0, 28.0, 162.5), Vector3(226.5, 58.0, 1.5))
	# 6. South-West wall south of West Approach (X = -88.5, Z[+88.0..+162.5])
	_add_invisible_wall(Vector3(-88.5, 28.0, 125.25), Vector3(1.5, 58.0, 76.0))
	# 7. West-South step wall below 中直路 (Z = +88.0, X[-214.5..-88.5])
	_add_invisible_wall(Vector3(-151.5, 28.0, 88.0), Vector3(127.5, 58.0, 1.5))
	# 8. West-most wall behind 东区西大门 (X = -214.5, Z[-52.5..+88.0])
	_add_invisible_wall(Vector3(-214.5, 28.0, 17.75), Vector3(1.5, 58.0, 142.0))
	# 9. West-North step wall above 西大门 & 中直路 (Z = -52.5, X[-214.5..-90.0])
	_add_invisible_wall(Vector3(-152.25, 28.0, -52.5), Vector3(126.0, 58.0, 1.5))
	# 10. North-West wall west of 樱花大道 (X = -90.0, Z[-250.5..-52.5])
	_add_invisible_wall(Vector3(-90.0, 28.0, -151.5), Vector3(1.5, 58.0, 199.5))

	# Visual low-profile road-cut boundary barriers / granite piers at corridor road cuts so edges read authentically!
	var cut_posts: Array[Dictionary] = [
		{"pos": Vector3(134.0, 0.0, -11.5), "yaw": PI * 0.5, "len": 11.0},  # 勤奋路 East exit
		{"pos": Vector3(134.0, 0.0, 93.0),  "yaw": PI * 0.5, "len": 11.0},  # 红专路 East exit
		{"pos": Vector3(75.3, 0.0, 159.5),  "yaw": 0.0,      "len": 11.0},  # 天使路 South exit
		{"pos": Vector3(-77.6, 0.0, 159.5), "yaw": 0.0,      "len": 11.0},  # 郭沫若路 South exit
	]
	for cp in cut_posts:
		var p: Vector3 = cp["pos"] as Vector3
		var yaw: float = float(cp["yaw"])
		var length: float = float(cp["len"])
		var b := Basis(Vector3.UP, yaw)
		for k in range(5):
			var u: float = -length * 0.5 + float(k) * (length / 4.0)
			var wpos := p + b * Vector3(u, 0.45, 0.0)
			_add_static_cylinder(wpos, 0.16, 0.90, "granite_maroon")


## High-Detail Summer Corridor Landmarks:
##   1. 老北门 (-1.16, -241.1): Guo Moruo calligraphy plaques + 14 summer wisteria vine curtains + climbing vine stems + flanking red-brick campus walls + 樱花大道 streetscape!
##   2. 东区西大门 (-205.38, 28.79): Portal header plaque + modern guardhouse + blastable barrier arm + flanking red-brick campus walls!
##   3. Sculpted 3D "I ❤ 科大 · 1958" Monument at (-188.0, 44.2) on stepped granite plinth + circular boxwood/loropetalum summer flowerbed!
##   4. 中直路 (X=-172..-82, Z=44.2) Boulevard Streetscape: blastable street lamps, wooden benches, green road signs & blue signpost!
func _build_corridor_landmarks() -> void:
	# ------------------------------------------------------------------
	# 1. 老北门 (Old North Gate at (-1.16, 0.0, -241.1), aabb 21.0 x 7.0 x 11.9)
	#    Authentic modeled "中国科学技术大学" calligraphy already exists on ustc_old_north_gate.scn!
	#    Do NOT paste floating overlay plaques or backing slabs over the gate arch.
	# ------------------------------------------------------------------
	var ng_x: float = -1.16
	var ng_z: float = -241.1

	# Lush Cascading Summer Wisteria Vine Curtains draped across 老北门's upper arch & pergola beams!
	var ng_vine_xf: Array[Transform3D] = []
	for side_z in [-4.9, -1.6, 1.6, 4.9]:
		for gx in [-8.4, -5.6, -2.8, 0.0, 2.8, 5.6, 8.4]:
			# Leave central calligraphy plaque unobstructed while draping lush overhanging vines!
			if absf(side_z) > 4.0 and absf(gx) < 4.4:
				continue
			var h_sc: float = 0.92 if absf(gx) > 4.5 else 0.68
			var y_anchor: float = 6.72 if absf(side_z) > 3.5 else 6.45
			var b := Basis(Vector3.UP, 0.0 if side_z > 0.0 else PI).scaled(Vector3(1.06, h_sc, 1.0))
			ng_vine_xf.append(Transform3D(b, Vector3(ng_x + gx, y_anchor, ng_z + side_z)))
	_spawn_summer_shrub_multimesh("OldNorthGateWisteriaCurtains", "wisteria_curtain", ng_vine_xf, true, 165.0, false)

	# Organic multi-branch twisted 50-year wisteria trunks coiling up 老北门's 4 flanking piers!
	var bark_mat: Material = _al.call("get_material", "bark")
	var pier_pts: Array[Vector2] = [
		Vector2(ng_x - 8.8, ng_z + 4.4), Vector2(ng_x + 8.8, ng_z + 4.4),
		Vector2(ng_x - 8.8, ng_z - 4.4), Vector2(ng_x + 8.8, ng_z - 4.4),
	]
	for pi in range(pier_pts.size()):
		var pp: Vector2 = pier_pts[pi]
		_build_twisted_wisteria_trunk(Vector3(pp.x, 0.0, pp.y), float(pi) * 1.4, bark_mat)

	# Flanking classic USTC red-brick + wrought-iron campus perimeter walls extending E/W from 老北门!
	_build_ustc_brick_iron_wall(Vector3(-32.0, 0.0, ng_z - 1.2), 38.0, 0.0)
	_build_ustc_brick_iron_wall(Vector3(29.5, 0.0, ng_z - 1.2), 38.0, 0.0)

	# Sculpted boxwood & loropetalum flowerbeds flanking 老北门 entrance apron!
	var ng_shrubs_g: Array[Transform3D] = []
	var ng_shrubs_r: Array[Transform3D] = []
	for side_x in [-1.0, 1.0]:
		for k in range(4):
			var sx: float = ng_x + side_x * (11.8 + float(k) * 2.2)
			ng_shrubs_g.append(Transform3D(Basis.IDENTITY.scaled(Vector3(1.05, 0.95, 0.95)), Vector3(sx, 0.0, ng_z + 4.8)))
			ng_shrubs_r.append(Transform3D(Basis.IDENTITY.scaled(Vector3(0.95, 0.88, 0.92)), Vector3(sx, 0.0, ng_z + 6.4)))
	_spawn_summer_shrub_multimesh("OldNorthGateBoxwood", "boxwood_hedge", ng_shrubs_g, true, 145.0, true)
	_spawn_summer_shrub_multimesh("OldNorthGateLoropetalum", "loropetalum_hedge", ng_shrubs_r, true, 145.0, true)

	# Crisp PBR Asphalt031 carriageway + Beveled Granite Curbs & Drainage Grates linking 老北门 south down 樱花大道!
	var ng_road_mi := MeshInstance3D.new()
	ng_road_mi.name = "OldNorthGateAsphaltApproach"
	var ng_road_bm := BoxMesh.new()
	ng_road_bm.size = Vector3(8.8, 0.026, 48.0)
	ng_road_mi.mesh = ng_road_bm
	ng_road_mi.material_override = _al.call("get_material", "asphalt")
	ng_road_mi.position = Vector3(-0.35, 0.163, -212.0)
	ng_road_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_decor_root.add_child(ng_road_mi)
	for side_x in [-4.05, 4.05]:
		var edge_line := _add_decor_box_rotated(Vector3(-0.35 + side_x, 0.179, -212.0), Vector3(0.14, 0.006, 47.4), 0.0, "mullion_white")
		edge_line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Beveled weathered granite road curb
		_add_decor_box_rotated(Vector3(-0.35 + signf(side_x) * 4.54, 0.21, -212.0), Vector3(0.28, 0.11, 48.0), 0.0, "granite_plaza")
		_add_decor_box_rotated(Vector3(-0.35 + signf(side_x) * 4.41, 0.25, -212.0), Vector3(0.06, 0.04, 48.0), 0.0, "weathered_stone")
	for gz in [-228.0, -212.0, -196.0]:
		for side_x in [-3.82, 3.82]:
			_add_decor_box_rotated(Vector3(-0.35 + side_x, 0.178, gz), Vector3(0.42, 0.014, 0.72), 0.0, "mullion_black")
	for di in range(7):
		var dash_mi := _add_decor_box_rotated(Vector3(-0.35, 0.180, -233.5 + float(di) * 7.2), Vector3(0.14, 0.006, 3.2), 0.0, "mullion_white")
		dash_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# 眼镜湖 & 一鉴亭: Continuous Granite Coping Curbs, Stepped Walkway, Stone Benches & Garden Lanterns!
	_build_glasses_lake_shoreline_polish()

	# 樱花大道 (Z=-96..-226) Summer Boulevard Streetscape: blastable lamps, benches & USTC signs!
	_build_ustc_street_sign(Vector3(-5.0, 0.0, -108.0), -PI * 0.5, "←南  樱花大道  北→", "Ying Hua Da Dao")
	_build_ustc_street_sign(Vector3(5.0, 0.0, -214.0), PI * 0.5, "←南  樱花大道  北→", "Ying Hua Da Dao")
	_build_directional_signpost(Vector3(5.1, 0.0, -154.0), ["↑ 东区老北门", "→ 眼镜湖 · 一鉴亭", "↓ 第一教学楼", "← 高科技广场"])
	for nz in [-106.0, -134.0, -162.0, -190.0, -218.0]:
		for sx_s in [-1.0, 1.0]:
			var lp := Vector3(sx_s * 4.85, 0.0, nz)
			var lamp: Node3D = _al.call("instantiate_scene", "street_lamp")
			if lamp != null:
				lamp.position = lp
				_decor_root.add_child(lamp)
				var l_body := _create_prop_body(lp + Vector3(0.0, 2.1, 0.0), Vector3(0.58, 4.2, 0.58), 0.0)
				_destruction.register_launchable_prop(PLAZA_ID, l_body, lamp, 30.0, "steel_silver", Vector3(0.58, 4.2, 0.58), 46.0, Vector3(0.0, 2.1, 0.0), "metal")
	for nb in [
		{"pos": Vector3(-4.95, 0.0, -120.0), "yaw": PI * 0.5},
		{"pos": Vector3(4.95, 0.0, -148.0), "yaw": -PI * 0.5},
		{"pos": Vector3(-4.95, 0.0, -176.0), "yaw": PI * 0.5},
		{"pos": Vector3(4.95, 0.0, -204.0), "yaw": -PI * 0.5},
	]:
		var bpos: Vector3 = nb["pos"] as Vector3
		var byaw: float = float(nb["yaw"])
		var bench: Node3D = _al.call("instantiate_scene", "bench")
		if bench != null:
			bench.position = bpos
			bench.rotation.y = byaw
			_decor_root.add_child(bench)
			var b_body := _create_prop_body(bpos + Vector3(0.0, 0.45, 0.0), Vector3(1.85, 0.90, 0.74), byaw)
			_destruction.register_launchable_prop(PLAZA_ID, b_body, bench, 22.0, "wood", Vector3(1.85, 0.90, 0.74), 30.0, Vector3(0.0, 0.45, 0.0), "wood")

	# ------------------------------------------------------------------
	# 2. 东区西大门 (East Campus West Gate at (-205.38, 0.0, 28.79), rot=-92.4°, aabb 24.1x14.0x9.0)
	#    Authentic golden "中国科学技术大学" & "96" house plaque are already modeled on ustc_west_gate.scn!
	# ------------------------------------------------------------------
	var wg_x: float = -205.38
	var wg_z: float = 28.79

	# Modern Stone-and-Glass Campus Guardhouse (门卫室) — Fine Panel-Subdivided Walls, Glass & Roof!
	var gh_pos := Vector3(-198.2, 0.0, 19.6)
	_destruction.register_floor_slab(PLAZA_ID, gh_pos + Vector3(0.0, 0.15, 0.0), 4.2, 3.2, 0.30, "concrete_dark", 0.72, true)
	# 4 fine concrete knee-walls + shatterable upper glass panes!
	_destruction.register_wall_box(PLAZA_ID, gh_pos + Vector3(0.0, 0.72, -1.30), Vector3(3.6, 0.84, 0.24), "concrete", 0.0, 0.48, 0.42, true, true)
	_destruction.register_wall_box(PLAZA_ID, gh_pos + Vector3(0.0, 0.72, 1.30), Vector3(3.6, 0.84, 0.24), "concrete", 0.0, 0.48, 0.42, true, true)
	_destruction.register_wall_box(PLAZA_ID, gh_pos + Vector3(-1.80, 0.72, 0.0), Vector3(2.6, 0.84, 0.24), "concrete", PI * 0.5, 0.48, 0.42, true, true)
	_destruction.register_wall_box(PLAZA_ID, gh_pos + Vector3(1.80, 0.72, 0.0), Vector3(2.6, 0.84, 0.24), "concrete", PI * 0.5, 0.48, 0.42, true, true)
	_destruction.register_wall_box(PLAZA_ID, gh_pos + Vector3(0.0, 1.94, -1.30), Vector3(3.5, 1.56, 0.10), "glass_window", 0.0, 0.58, 0.52, true, true)
	_destruction.register_wall_box(PLAZA_ID, gh_pos + Vector3(0.0, 1.94, 1.30), Vector3(3.5, 1.56, 0.10), "glass_window", 0.0, 0.58, 0.52, true, true)
	_destruction.register_wall_box(PLAZA_ID, gh_pos + Vector3(-1.80, 1.94, 0.0), Vector3(2.5, 1.56, 0.10), "glass_window", PI * 0.5, 0.58, 0.52, true, true)
	_destruction.register_wall_box(PLAZA_ID, gh_pos + Vector3(1.80, 1.94, 0.0), Vector3(2.5, 1.56, 0.10), "glass_window", PI * 0.5, 0.58, 0.52, true, true)
	# Fine destructible guardhouse roof overhang slabs
	_destruction.register_floor_slab(PLAZA_ID, gh_pos + Vector3(0.0, 2.86, 0.0), 4.55, 3.55, 0.22, "terracotta_tower", 0.76, false)
	_destruction.register_floor_slab(PLAZA_ID, gh_pos + Vector3(0.0, 3.08, 0.0), 3.85, 2.85, 0.20, "terracotta_tower", 0.76, false)

	# Classic Red-and-White Striped Security Barrier Gate Arm (blastable dynamic physics!)
	var bar_root := Node3D.new()
	bar_root.name = "WestGateBarrier"
	bar_root.position = Vector3(-197.8, 0.0, 24.4)
	_decor_root.add_child(bar_root)
	var red_mat := StandardMaterial3D.new()
	red_mat.albedo_color = Color(0.84, 0.14, 0.14, 1.0)
	red_mat.roughness = 0.35
	var white_mat: Material = _al.call("get_material", "mullion_white")
	_add_sculpt_box(bar_root, Vector3(0.0, 0.56, 0.0), Vector3(0.42, 1.12, 0.42), Vector3.ZERO, red_mat)
	for seg_i in range(6):
		_add_sculpt_box(bar_root, Vector3(0.0, 1.02, 0.55 + float(seg_i) * 0.68), Vector3(0.07, 0.11, 0.66), Vector3.ZERO, red_mat if (seg_i % 2 == 0) else white_mat)
	var bar_body := _create_prop_body(Vector3(-197.8, 0.72, 26.6), Vector3(0.45, 1.25, 4.6), 0.0)
	_destruction.register_launchable_prop(PLAZA_ID, bar_body, bar_root, 20.0, "steel_silver", Vector3(0.45, 1.25, 4.6), 28.0, Vector3(0.0, 0.72, 2.2), "metal")

	# Flanking classic USTC red-brick + wrought-iron campus perimeter walls extending N/S from 东区西大门!
	_build_ustc_brick_iron_wall(Vector3(wg_x - 2.2, 0.0, -8.5), 46.0, PI * 0.5)
	_build_ustc_brick_iron_wall(Vector3(wg_x - 2.2, 0.0, 65.5), 46.0, PI * 0.5)

	# ------------------------------------------------------------------
	# 3. Sculpted 3D "I ❤ 科大 · 1958" Monument at (-188.0, 0.0, 44.2)!
	# ------------------------------------------------------------------
	_build_ilove_ustc_3d_monument(Vector3(-188.0, 0.0, 44.2), PI * 0.46)

	# ------------------------------------------------------------------
	# 4. 中直路 (X=-172..-82, Z=44.2) Shaded Summer Boulevard Streetscape!
	# ------------------------------------------------------------------
	_build_ustc_street_sign(Vector3(-164.0, 0.0, 39.2), 0.0, "←西  中直路  东→", "Zhong Zhi Lu")
	_build_ustc_street_sign(Vector3(-104.0, 0.0, 49.4), PI, "←东  中直路  西→", "Zhong Zhi Lu")
	_build_directional_signpost(Vector3(-174.5, 0.0, 49.8), ["→ 郭沫若广场 · 1958咖啡馆", "← 东区西大门 · I❤科大", "↑ 第一教学楼", "↓ 老图书馆"])
	_build_bulletin_board(Vector3(-136.0, 0.0, 37.6), 0.0, "中国科大西门迎新导览", "红专并进 · 理实交融 · 科教报国")
	for zx in [-162.0, -142.0, -122.0, -102.0, -84.0]:
		for side_z in [-1.0, 1.0]:
			var lp := Vector3(zx, 0.0, 44.2 + side_z * 5.2)
			var lamp: Node3D = _al.call("instantiate_scene", "street_lamp")
			if lamp != null:
				lamp.position = lp
				_decor_root.add_child(lamp)
				var l_body := _create_prop_body(lp + Vector3(0.0, 2.1, 0.0), Vector3(0.58, 4.2, 0.58), 0.0)
				_destruction.register_launchable_prop(PLAZA_ID, l_body, lamp, 30.0, "steel_silver", Vector3(0.58, 4.2, 0.58), 46.0, Vector3(0.0, 2.1, 0.0), "metal")
	for zb in [
		{"pos": Vector3(-152.0, 0.0, 38.8), "yaw": 0.0},
		{"pos": Vector3(-132.0, 0.0, 49.6), "yaw": PI},
		{"pos": Vector3(-112.0, 0.0, 38.8), "yaw": 0.0},
		{"pos": Vector3(-92.0, 0.0, 49.6), "yaw": PI},
	]:
		var bpos: Vector3 = zb["pos"] as Vector3
		var byaw: float = float(zb["yaw"])
		var bench: Node3D = _al.call("instantiate_scene", "bench")
		if bench != null:
			bench.position = bpos
			bench.rotation.y = byaw
			_decor_root.add_child(bench)
			var b_body := _create_prop_body(bpos + Vector3(0.0, 0.45, 0.0), Vector3(1.85, 0.90, 0.74), byaw)
			_destruction.register_launchable_prop(PLAZA_ID, b_body, bench, 22.0, "wood", Vector3(1.85, 0.90, 0.74), 30.0, Vector3(0.0, 0.45, 0.0), "wood")


## Classic USTC East Campus Red-Brick Base + Concrete Coping + Dark Wrought-Iron Perimeter Fence Wall (Segmented 100% Destructible!)
func _build_ustc_brick_iron_wall(center: Vector3, length: float, yaw_rad: float) -> void:
	var b := Basis(Vector3.UP, yaw_rad)
	var bays: int = maxi(4, int(round(length / 2.6)))
	var bay_len: float = length / float(bays)
	var parts_by_mat: Dictionary = {
		"red_brick": [
			{"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, 0.55, 0.0)), "size": Vector3(bay_len, 1.10, 0.40)},
			{"xform": Transform3D(Basis.IDENTITY, Vector3(-bay_len * 0.5, 1.32, 0.0)), "size": Vector3(0.54, 2.64, 0.54)},
		],
		"concrete": [
			{"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, 1.16, 0.0)), "size": Vector3(bay_len + 0.04, 0.12, 0.48)},
			{"xform": Transform3D(Basis.IDENTITY, Vector3(-bay_len * 0.5, 2.70, 0.0)), "size": Vector3(0.64, 0.12, 0.64)},
		],
		"mullion_black": [
			{"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, 2.38, 0.0)), "size": Vector3(bay_len, 0.07, 0.07)},
			{"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, 1.38, 0.0)), "size": Vector3(bay_len, 0.06, 0.06)},
		],
	}
	var bay_mesh: ArrayMesh = DestructionSystemScript.build_merged_box_array_mesh(parts_by_mat, _al)
	var xforms: Array[Transform3D] = []
	var bodies: Array[StaticBody3D] = []
	for i in range(bays):
		var u_mid: float = -length * 0.5 + (float(i) + 0.5) * bay_len
		var seg_center := center + b * Vector3(u_mid, 0.0, 0.0)
		xforms.append(Transform3D(b, seg_center))
		var seg_body := _create_prop_body(seg_center + Vector3(0.0, 1.32, 0.0), Vector3(bay_len, 2.64, 0.52), yaw_rad)
		_destruction.register_destructible_prop(PLAZA_ID, seg_body, null, 68.0, "red_brick", Vector3(0.95, 0.80, 0.48), 64.0)
		bodies.append(seg_body)
	var mmi: MultiMeshInstance3D = DestructionSystemScript.create_batched_prop_mmi("CampusBrickIronWall", bay_mesh, xforms, _decor_root, true, 3.0)
	if mmi != null:
		for i in range(bays):
			_destruction.bind_prop_multimesh(bodies[i], mmi, i, xforms[i])

	# End pillar cap on the final bay
	var end_pos := center + b * Vector3(length * 0.5, 0.0, 0.0)
	var end_mi := MeshInstance3D.new()
	end_mi.mesh = DestructionSystemScript.build_merged_box_array_mesh({
		"red_brick": [{"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, 1.32, 0.0)), "size": Vector3(0.54, 2.64, 0.54)}],
		"concrete": [{"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, 2.70, 0.0)), "size": Vector3(0.64, 0.12, 0.64)}],
	}, _al)
	end_mi.position = end_pos
	end_mi.rotation.y = yaw_rad
	_decor_root.add_child(end_mi)
	var end_body := _create_prop_body(end_pos + Vector3(0.0, 1.32, 0.0), Vector3(0.54, 2.64, 0.54), yaw_rad)
	_destruction.register_destructible_prop(PLAZA_ID, end_body, end_mi, 68.0, "red_brick", Vector3(0.65, 0.80, 0.65), 48.0)


## Sculpted 3D "I ❤ 科大 · 1958" Landmark Monument on Localized Stepped Granite Plinth + Independent Launchable Letters!
func _build_ilove_ustc_3d_monument(center: Vector3, yaw_rad: float) -> void:
	# 1. Stepped circular granite monument plinth subdivided into localized stone wedges!
	_destruction.register_circular_step_ring(PLAZA_ID, center, 3.35, 4.35, 0.0, 0.24, 14, "granite_maroon", _static_root, _static_root, 64.0)
	_destruction.register_circular_step_ring(PLAZA_ID, center, 1.65, 3.35, 0.0, 0.43, 12, "granite_plaza", _static_root, _static_root, 66.0)
	_destruction.register_circular_step_ring(PLAZA_ID, center, 0.0,  1.65, 0.0, 0.43, 6,  "granite_plaza", _static_root, _static_root, 66.0)

	# 2. Circular manicured summer flowerbed ring alternating emerald boxwood & burgundy 红花继木!
	var ring_g: Array[Transform3D] = []
	var ring_r: Array[Transform3D] = []
	for k in range(12):
		var a: float = float(k) * (TAU / 12.0)
		var pt := center + Vector3(cos(a) * 3.78, 0.18, sin(a) * 3.78)
		var rb := Basis(Vector3.UP, -a).scaled(Vector3(0.64, 0.56, 0.64))
		if k % 2 == 0:
			ring_g.append(Transform3D(rb, pt))
		else:
			ring_r.append(Transform3D(rb, pt))
	_spawn_summer_shrub_multimesh("ILoveUSTCBoxwoodRing", "boxwood_sphere", ring_g, true, 145.0)
	_spawn_summer_shrub_multimesh("ILoveUSTCLoropetalumRing", "loropetalum_hedge", ring_r, true, 145.0)

	# 3. Materials for independent sculpted sections: Base Beam + "I" + "❤" + "科 大"!
	var base_xf := Transform3D(Basis(Vector3.UP, yaw_rad), center + Vector3(0.0, 0.43, 0.0))
	var white_enamel := StandardMaterial3D.new()
	white_enamel.albedo_color = Color(0.96, 0.96, 0.95, 1.0)
	white_enamel.roughness = 0.24
	white_enamel.metallic = 0.08
	var crimson_heart := StandardMaterial3D.new()
	crimson_heart.albedo_color = Color(0.84, 0.09, 0.13, 1.0)
	crimson_heart.roughness = 0.18
	crimson_heart.metallic = 0.12
	crimson_heart.clearcoat_enabled = true
	crimson_heart.clearcoat = 0.72
	var gold_mat: Material = _al.call("get_material", "gold_calligraphy")
	var dark_stone: Material = _al.call("get_material", "concrete_dark")
	var ustc_cobalt := StandardMaterial3D.new()
	ustc_cobalt.albedo_color = Color(0.06, 0.32, 0.64, 1.0)
	ustc_cobalt.roughness = 0.28
	ustc_cobalt.metallic = 0.24
	var plinth_glow := StandardMaterial3D.new()
	plinth_glow.albedo_color = Color(1.0, 0.96, 0.86)
	plinth_glow.emission_enabled = true
	plinth_glow.emission = Color(1.0, 0.90, 0.68)
	plinth_glow.emission_energy_multiplier = 1.65

	# 3A. Fine-subdivided dark granite engraved base beam (5.6m -> 3 independent localized blocks!)
	var base_segs: Array[Array] = [[-2.0, 1.6], [0.0, 2.4], [2.0, 1.6]]
	for bi in range(base_segs.size()):
		var bx_loc: float = float(base_segs[bi][0])
		var bw_loc: float = float(base_segs[bi][1])
		var b_root := Node3D.new()
		b_root.name = "ILoveBaseSeg_%d" % bi
		b_root.position = base_xf * Vector3(bx_loc, 0.24, 0.0)
		b_root.rotation.y = yaw_rad
		_decor_root.add_child(b_root)
		_add_sculpt_box(b_root, Vector3.ZERO, Vector3(bw_loc, 0.48, 0.68), Vector3.ZERO, dark_stone)
		if bi == 1:
			var base_plaque_f: Node3D = _al.call("create_sign_node", "USTC · 1958", "中国科学技术大学东区", Vector2(2.3, 0.36), Color(0.14, 0.15, 0.17), Color(0.98, 0.86, 0.48), Color(0.84, 0.74, 0.42))
			base_plaque_f.position = Vector3(0.0, 0.0, 0.35)
			b_root.add_child(base_plaque_f)
			var base_plaque_b: Node3D = _al.call("create_sign_node", "USTC · 1958", "红专并进 · 理实交融", Vector2(2.3, 0.36), Color(0.14, 0.15, 0.17), Color(0.98, 0.86, 0.48), Color(0.84, 0.74, 0.42))
			base_plaque_b.position = Vector3(0.0, 0.0, -0.35)
			base_plaque_b.rotation.y = PI
			b_root.add_child(base_plaque_b)
		var b_sb := _create_prop_body(b_root.position, Vector3(bw_loc, 0.48, 0.68), yaw_rad)
		_destruction.register_destructible_prop(PLAZA_ID, b_sb, b_root, 58.0, "concrete_dark", Vector3(0.85, 0.48, 0.65), 48.0)

	# 3B. Independent Launchable 3D "I" (left side X = -2.15)
	var i_root := Node3D.new()
	i_root.name = "ILovePart_I"
	i_root.position = base_xf * Vector3(-2.15, 1.50, 0.0)
	i_root.rotation.y = yaw_rad
	_decor_root.add_child(i_root)
	_add_sculpt_box(i_root, Vector3.ZERO, Vector3(0.38, 1.84, 0.38), Vector3.ZERO, white_enamel)
	_add_sculpt_box(i_root, Vector3(0.0, 0.88, 0.0), Vector3(0.92, 0.24, 0.40), Vector3.ZERO, white_enamel)
	_add_sculpt_box(i_root, Vector3(0.0, -0.88, 0.0), Vector3(0.92, 0.24, 0.40), Vector3.ZERO, white_enamel)
	var i_sb := _create_prop_body(i_root.position, Vector3(0.94, 2.00, 0.44), yaw_rad)
	_destruction.register_launchable_prop(PLAZA_ID, i_sb, i_root, 48.0, "marble_white", Vector3(0.94, 2.00, 0.44), 38.0, Vector3.ZERO, "brick_crumble")

	# 3C. Independent Launchable Glossy Crimson Heart "❤" (center-left X = -0.68)
	var h_root := Node3D.new()
	h_root.name = "ILovePart_Heart"
	h_root.position = base_xf * Vector3(-0.68, 1.52, 0.0)
	h_root.rotation.y = yaw_rad
	_decor_root.add_child(h_root)
	_add_sculpt_box(h_root, Vector3(0.0, -0.18, 0.0), Vector3(1.06, 1.06, 0.44), Vector3(0.0, 0.0, PI * 0.25), crimson_heart)
	for lobe_s in [-1.0, 1.0]:
		var lobe := MeshInstance3D.new()
		var lm := CylinderMesh.new()
		lm.top_radius = 0.54
		lm.bottom_radius = 0.54
		lm.height = 0.46
		lm.radial_segments = 24
		lobe.mesh = lm
		lobe.material_override = crimson_heart
		lobe.position = Vector3(lobe_s * 0.38, 0.24, 0.0)
		lobe.rotation = Vector3(PI * 0.5, 0.0, 0.0)
		h_root.add_child(lobe)
	_add_sculpt_box(h_root, Vector3(0.0, -0.96, 0.0), Vector3(0.46, 0.14, 0.48), Vector3.ZERO, gold_mat)
	var h_sb := _create_prop_body(h_root.position, Vector3(1.80, 1.92, 0.50), yaw_rad)
	_destruction.register_launchable_prop(PLAZA_ID, h_sb, h_root, 52.0, "marble_white", Vector3(1.80, 1.92, 0.50), 44.0, Vector3.ZERO, "brick_crumble")

	# 3D. Independent Launchable 3D "科 大" Architectural Tablet (right side X = +1.38)
	var k_root := Node3D.new()
	k_root.name = "ILovePart_Keda"
	k_root.position = base_xf * Vector3(1.38, 1.56, 0.0)
	k_root.rotation.y = yaw_rad
	_decor_root.add_child(k_root)
	_add_sculpt_box(k_root, Vector3(0.0, -0.04, 0.0), Vector3(2.58, 2.08, 0.36), Vector3.ZERO, white_enamel)
	_add_sculpt_box(k_root, Vector3(-1.24, -0.04, 0.0), Vector3(0.20, 2.22, 0.48), Vector3.ZERO, ustc_cobalt)
	_add_sculpt_box(k_root, Vector3(1.24, -0.04, 0.0), Vector3(0.20, 2.22, 0.48), Vector3.ZERO, ustc_cobalt)
	_add_sculpt_box(k_root, Vector3(0.0, 1.02, 0.0), Vector3(2.74, 0.18, 0.52), Vector3.ZERO, white_enamel)
	_add_sculpt_box(k_root, Vector3(0.0, 1.14, 0.0), Vector3(2.50, 0.10, 0.42), Vector3.ZERO, gold_mat)
	_add_sculpt_box(k_root, Vector3(0.0, -1.06, 0.26), Vector3(2.26, 0.06, 0.08), Vector3.ZERO, plinth_glow)
	_add_sculpt_box(k_root, Vector3(0.0, -1.06, -0.26), Vector3(2.26, 0.06, 0.08), Vector3.ZERO, plinth_glow)
	for face_dir in [1.0, -1.0]:
		var z_off: float = face_dir * 0.22
		var ry: float = 0.0 if face_dir > 0.0 else PI
		_add_sculpt_box(k_root, Vector3(0.0, -0.04, face_dir * 0.19), Vector3(2.24, 1.78, 0.06), Vector3.ZERO, white_enamel)
		var keda_lbl := Label3D.new()
		keda_lbl.font = _al.call("get_cjk_font")
		keda_lbl.text = "科 大"
		keda_lbl.modulate = Color(0.04, 0.30, 0.62, 1.0)
		keda_lbl.outline_modulate = Color(0.84, 0.12, 0.16, 0.85)
		keda_lbl.outline_size = 8
		keda_lbl.font_size = 128
		keda_lbl.pixel_size = 0.0072
		keda_lbl.position = Vector3(0.0, 0.10, z_off + face_dir * 0.015)
		keda_lbl.rotation.y = ry
		k_root.add_child(keda_lbl)
		var sub_lbl := Label3D.new()
		sub_lbl.font = _al.call("get_cjk_font")
		sub_lbl.text = "U S T C"
		sub_lbl.modulate = Color(0.82, 0.14, 0.16, 1.0)
		sub_lbl.outline_size = 4
		sub_lbl.font_size = 54
		sub_lbl.pixel_size = 0.0052
		sub_lbl.position = Vector3(0.0, -0.62, z_off + face_dir * 0.015)
		sub_lbl.rotation.y = ry
		k_root.add_child(sub_lbl)
	var k_sb := _create_prop_body(k_root.position, Vector3(2.74, 2.28, 0.56), yaw_rad)
	_destruction.register_launchable_prop(PLAZA_ID, k_sb, k_root, 62.0, "marble_white", Vector3(2.74, 2.28, 0.56), 54.0, Vector3.ZERO, "brick_crumble")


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
		bollard_xforms.append(Transform3D(Basis.IDENTITY, p1))
		bollard_origins.append(p1)
		bollard_yaws.append(0.0)
		# Keep Flagpole Terrace outer granite step ring (center (0.4, 83.0), R=8.5m) 100% clear of bollards!
		if Vector2(float(gx) - 0.4, 88.8 - 83.0).length() >= 9.2:
			var p2 := Vector3(float(gx), 0.36, 88.8)
			bollard_xforms.append(Transform3D(Basis.IDENTITY, p2))
			bollard_origins.append(p2)
			bollard_yaws.append(0.0)
	for gz in [8.0, 18.0, 26.0, 34.0, 48.0, 58.0, 68.0, 78.0]:
		var p3 := Vector3(71.2, 0.36, float(gz))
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
		# 中直路 & 樱花大道 summer corridor waste bins (100% blastable!)
		Vector3(-156.0, 0.0, 39.2), Vector3(-118.0, 0.0, 49.2), Vector3(-90.0, 0.0, 39.2),
		Vector3(-5.2, 0.0, -128.0), Vector3(5.2, 0.0, -172.0), Vector3(-5.2, 0.0, -216.0),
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
		{"origin": Vector3(-34.5, 0.0, -44.8), "yaw": 0.0, "count": 10},       # 一教 West Forecourt (clear of trees!)
		{"origin": Vector3(26.5, 0.0, -44.8), "yaw": 0.0, "count": 10},        # 一教 East Forecourt (clear of trees!)
		{"origin": Vector3(-28.0, 0.0, 111.0), "yaw": 0.0, "count": 8},        # 老图书馆 West Plaza (clear of cedars!)
		{"origin": Vector3(22.0, 0.0, 111.0), "yaw": 0.0, "count": 8},         # 老图书馆 East Plaza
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
	var frame_mesh: Mesh = _al.call("get_bicycle_frame_mesh") if (_al != null and _al.has_method("get_bicycle_frame_mesh")) else null
	if frame_mesh == null:
		var fallback_frame := BoxMesh.new()
		fallback_frame.size = Vector3(0.09, 0.36, 1.05)
		frame_mesh = fallback_frame
	var bar_mesh := BoxMesh.new()
	bar_mesh.size = Vector3(0.42, 0.18, 0.24)
	var steel_mat_b: Material = _al.call("get_material", "steel_silver")
	var tire_mat: Material = _al.call("get_material", "mullion_black")
	var wheel_mmi := _spawn_batched_multimesh("CampusBikeWheels", wheel_mesh, tire_mat, wheel_xf, false, 80.0)
	var frame_mmi := _spawn_batched_multimesh("CampusBikeFrames", frame_mesh, null, frame_xf, false, 80.0)
	var bar_mmi := _spawn_batched_multimesh("CampusBikeHandlebars", bar_mesh, steel_mat_b, bar_xf, false, 80.0)
	if wheel_mmi != null and frame_mmi != null and bar_mmi != null:
		_destruction.register_batched_launchable_group(
			"campus_bicycles", PLAZA_ID, [wheel_mmi, frame_mmi, bar_mmi], [2, 1, 1], bike_origins, bike_yaws,
			Vector3(0.54, 1.02, 1.56), 16.0, "steel_silver",
			[
				{"mesh": wheel_mesh, "material": tire_mat, "local_pos": Vector3(0.0, -0.22, -0.52), "local_rot": Vector3(0.0, 0.0, PI * 0.5)},
				{"mesh": wheel_mesh, "material": tire_mat, "local_pos": Vector3(0.0, -0.22, 0.52), "local_rot": Vector3(0.0, 0.0, PI * 0.5)},
				{"mesh": frame_mesh, "material": null, "local_pos": Vector3(0.0, 0.12, 0.0), "local_rot": Vector3.ZERO},
				{"mesh": bar_mesh, "material": steel_mat_b, "local_pos": Vector3(0.0, 0.40, -0.44), "local_rot": Vector3.ZERO},
			]
		)

	# D. Retired spring fallen sakura petals in July summer build (crisp summer granite & manicured emerald turf!)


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
	mmi.visibility_range_end = 0.0
	mmi.ignore_occlusion_culling = true
	_apply_multimesh_custom_aabb(mmi, xforms, 4.0)
	var _unused_md: float = max_dist
	_decor_root.add_child(mmi)
	return mmi


func _apply_multimesh_custom_aabb(mmi: MultiMeshInstance3D, xforms: Array[Transform3D], pad: float = 6.0) -> void:
	if mmi == null or mmi.multimesh == null or xforms.is_empty():
		return
	var mesh_aabb := AABB(Vector3(-1.5, 0.0, -1.5), Vector3(3.0, 3.0, 3.0))
	if mmi.multimesh.mesh != null:
		mesh_aabb = mmi.multimesh.mesh.get_aabb()
	var total := AABB()
	var has_any: bool = false
	for xf in xforms:
		var ia: AABB = xf * mesh_aabb
		if not has_any:
			total = ia
			has_any = true
		else:
			total = total.merge(ia)
	if has_any:
		var padded := total.grow(pad)
		mmi.custom_aabb = padded
		mmi.extra_cull_margin = pad
		mmi.multimesh.custom_aabb = padded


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
	# Lush summer hanging wisteria curtains draping from the pergola eaves!
	var p_vines: Array[Transform3D] = []
	for side_z in [-1.0, 1.0]:
		for u_x in [-1.35, 1.35]:
			var vpos: Vector3 = base_pos + b * Vector3(u_x, col_h + 0.06, side_z * (half_z + 0.35))
			var vb: Basis = b * Basis(Vector3.UP, 0.0 if side_z > 0.0 else PI).scaled(Vector3(0.98, 0.76, 1.0))
			p_vines.append(Transform3D(vb, vpos))
	for side_x in [-1.0, 1.0]:
		var vpos2: Vector3 = base_pos + b * Vector3(side_x * (half_x + 0.35), col_h + 0.06, 0.0)
		var vb2: Basis = b * Basis(Vector3.UP, PI * 0.5 if side_x > 0.0 else -PI * 0.5).scaled(Vector3(1.15, 0.74, 1.0))
		p_vines.append(Transform3D(vb2, vpos2))
	_spawn_summer_shrub_multimesh("PergolaWisteria_%s" % tag, "wisteria_curtain", p_vines, true, 115.0, false)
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
# High-Detail Summer Corridor Loader + Outer-Campus Memory Diet + Panoramic Skyline Ring!
#   - Mounts ONLY the 5 corridor-relevant environment layers (drops far/outer waste layers!)
#   - Mounts ONLY the 12 corridor & immediate-sightline manifest buildings (~222k tris vs ~1.8M tris!)
#     with full polygon-accurate Jolt physics & reactive facade spall!
#   - Surrounds the entire corridor with a seamless 16-segment Panoramic Summer USTC Skyline Ring
#     (R=268m, center (-28,0,-24), H=84m, u tiled 4x, 32 tris, cast_shadow=OFF, 0 physics)!
# ---------------------------------------------------------------------------
func _build_true_coordinate_skyline_vistas() -> void:
	var manifest: Dictionary = _al.call("load_ustc_full_manifest") if (_al != null and _al.has_method("load_ustc_full_manifest")) else {}

	# 1. Mount ONLY the 5 Corridor Environment Layers (cuts ustc_env_streetscape_far, understory_outer, understory_far!)
	var env_layers: Dictionary = manifest.get("environment_layers", {}) as Dictionary
	var env_order: Array[String] = [
		"ustc_env_ground_roads",
		"ustc_env_glasses_lake",
		"ustc_env_streetscape_near",
		"ustc_env_hedges_all",
		"ustc_env_understory_inner",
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
		# Corridor environment layers span the full walkable corridor (-240..+160);
		# never apply single-AABB visibility_range_end culling that drops foliage/props abruptly!
		if env_key == "ustc_env_understory_inner" or env_key == "ustc_env_hedges_all":
			_set_ignore_occlusion_recursive(einst)
		_vista_root.add_child(einst)
		# Give Glasses Lake (眼镜湖 arched bridges & banks) real Jolt trimesh collision + shimmering emerald animated water overlay!
		if env_key == "ustc_env_ground_roads" or env_key == "ustc_env_streetscape_near":
			_stratify_env_ground_layers(einst, env_key)
		elif env_key == "ustc_env_glasses_lake":
			_attach_jolt_physics_to_imported(einst, true, "concrete", false)
			_overlay_glasses_lake_animated_water(einst)
		elif env_key == "ustc_env_hedges_all":
			_convert_corridor_env_hedges_to_destructible(einst)
		_env_layer_count += 1

	# 2. Outer-Campus Memory Diet: Mount ONLY Corridor + Immediate Sightline Buildings (~128 unseen outer buildings cut!)
	var keep_ids: Dictionary = {
		"bldg_1135310350": true,      # 老北门 (Old North Gate)
		"bldg_298813543": true,       # 东区西大门 (West Gate)
		"bldg_yijian_pavilion": true, # 一鉴亭 (Glasses Lake Pavilion)
		"bldg_306371639": true,       # 高科技广场北一座 (NW corridor flank)
		"bldg_267646978": true,       # 高科技广场北二座 (North-West flank)
		"bldg_271958257": true,       # 第二教学楼 (二教 East skyline anchor)
		"bldg_284161542": true,       # 东区学生食堂 (SE skyline anchor)
		"bldg_270537516": true,       # 专家楼 (NE inside North Corridor behind 眼镜湖)
		"bldg_306371643": true,       # West/NW edge service building (dist 98m)
		"bldg_306371641": true,       # West/NW edge service building (dist 136m)
		"bldg_306371640": true,       # 校车队 (dist 142m)
		"bldg_306371644": true,       # West/NW edge service building (dist 144m)
	}
	var bldgs: Array = manifest.get("buildings", []) as Array
	for entry_v in bldgs:
		if not (entry_v is Dictionary):
			continue
		var entry: Dictionary = entry_v as Dictionary
		var bid: String = str(entry.get("id", ""))
		if bid == "" or not keep_ids.has(bid):
			continue
		var sres: String = str(entry.get("scene_res", ""))
		var inst: Node3D = _al.call("instantiate_ustc_full_scene", sres) if (_al != null and _al.has_method("instantiate_ustc_full_scene")) else null
		if inst == null:
			continue

		var name_zh: String = str(entry.get("name_zh", ""))
		var node_name: String = "FullUSTC_%s" % bid
		if name_zh == "第二教学楼":
			node_name = "Vista_ustc_second_teaching"
		elif name_zh == "老北门":
			node_name = "Vista_ustc_old_north_gate"
		elif name_zh == "西门":
			node_name = "Vista_ustc_west_gate"
		elif name_zh == "一鉴亭":
			node_name = "Vista_ustc_yijian_pavilion"
		inst.name = node_name

		var p_arr: Array = entry.get("pos", [0.0, 0.0, 0.0]) as Array
		if p_arr.size() >= 3:
			inst.position = Vector3(float(p_arr[0]), float(p_arr[1]), float(p_arr[2]))
		# Shift imported Second Teaching Building +3.8m east to maintain a crisp 3.3m pedestrian lane behind SGY East wall (X=104.8)!
		if bid == "bldg_271958257":
			inst.position.x += 3.8
		# Prevent West Gate & NW corridor base aprons/granite pads from Z-fighting with ustc_env_ground_roads grass/pavers!
		if bid == "bldg_298813543":
			inst.position.y += 0.062
			_strip_ground_backfaces(inst, 0.25)
		elif bid in ["bldg_306371639", "bldg_306371640", "bldg_306371641", "bldg_306371643", "bldg_306371644"]:
			inst.position.y += 0.064
			_strip_ground_backfaces(inst, 0.25)
		inst.rotation.y = deg_to_rad(float(entry.get("rot_y_deg", 0.0)))

		var dist_plaza: float = float(entry.get("dist_plaza", 999.0))
		var cat: String = str(entry.get("category", "building"))
		var tris: int = int(entry.get("tris", 0))
		# All retained corridor & sightline buildings cast real afternoon directional shadows & use rich PBR contrast!
		var cast_sh: bool = (dist_plaza <= 200.0) or (bid == "bldg_1135310350") or (bid == "bldg_298813543")
		if not cast_sh:
			_disable_shadows_recursive(inst)
		_enhance_imported_building_shading(inst)
		_vista_root.add_child(inst)

		# Polygon-accurate Jolt trimesh for corridor buildings & gates!
		var aabb_arr: Array = entry.get("aabb_size", [1.0, 1.0, 1.0]) as Array
		var aabb_h: float = float(aabb_arr[1]) if aabb_arr.size() >= 2 else 1.0
		var use_trimesh: bool = (aabb_h >= 0.45) and (tris > 0)
		var reactive_mat: String = "concrete" if (cat == "wall" or cat == "utility" or cat == "gate") else "red_brick"
		if _attach_jolt_physics_to_imported(inst, use_trimesh, reactive_mat, true) > 0:
			_physics_building_count += 1

	# Count USTCGuoMoruoStatue & enterable collapsible USTC 1958 Café as physical USTC landmarks too
	_physics_building_count += 2

	# 3. Seamless 360° Panoramic Summer USTC / Hefei Skyline Billboard Cylinder (32 tris, 0 physics, 1 draw call!)
	_build_summer_skyline_ring()


## Clones ONLY the flat water triangles (Y≈0.12m, cyan-teal vertex color) out of ustc_env_glasses_lake
## into an exact shoreline-hugging animated reflective emerald-teal water mesh (+0.025m above matte GLB water)!
func _overlay_glasses_lake_animated_water(lake_inst: Node3D) -> void:
	if not is_instance_valid(lake_inst):
		return
	var mi := lake_inst.find_child("LayerMesh", true, false) as MeshInstance3D
	if mi == null or mi.mesh == null or mi.mesh.get_surface_count() <= 0:
		return
	var arrs: Array = mi.mesh.surface_get_arrays(0)
	if arrs.size() <= Mesh.ARRAY_COLOR:
		return
	var raw_verts: Variant = arrs[Mesh.ARRAY_VERTEX]
	var raw_cols: Variant = arrs[Mesh.ARRAY_COLOR]
	if not (raw_verts is PackedVector3Array) or not (raw_cols is PackedColorArray):
		return
	var verts: PackedVector3Array = raw_verts as PackedVector3Array
	var cols: PackedColorArray = raw_cols as PackedColorArray
	var raw_idx: Variant = arrs[Mesh.ARRAY_INDEX] if arrs.size() > Mesh.ARRAY_INDEX else null
	var indices: PackedInt32Array = raw_idx as PackedInt32Array if raw_idx is PackedInt32Array else PackedInt32Array()
	if verts.is_empty() or cols.is_empty():
		return

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tri_count: int = 0
	var count: int = indices.size() if not indices.is_empty() else verts.size()
	var i: int = 0
	while i + 2 < count:
		var i0: int = indices[i] if not indices.is_empty() else i
		var i1: int = indices[i + 1] if not indices.is_empty() else (i + 1)
		var i2: int = indices[i + 2] if not indices.is_empty() else (i + 2)
		i += 3
		if i0 >= verts.size() or i1 >= verts.size() or i2 >= verts.size():
			continue
		var v0: Vector3 = verts[i0]
		var v1: Vector3 = verts[i1]
		var v2: Vector3 = verts[i2]
		if v0.z > -105.0 or absf(v0.y - 0.09) > 0.05 or absf(v1.y - 0.09) > 0.05 or absf(v2.y - 0.09) > 0.05:
			continue
		var c0: Color = cols[i0]
		if c0.b < 0.36 or c0.g < 0.32 or c0.r > 0.36:
			continue
		for v in [v0, v1, v2]:
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(v.x * 0.035, v.z * 0.035))
			st.add_vertex(Vector3(v.x, 0.145, v.z))
		tri_count += 1

	if tri_count <= 0:
		return
	var wmesh: ArrayMesh = st.commit()
	var wmi := MeshInstance3D.new()
	wmi.name = "GlassesLakeAnimatedWater"
	wmi.mesh = wmesh
	wmi.material_override = H2OAuditoriumScript.create_animated_water_material(
		Color(0.05, 0.22, 0.22, 0.94),
		Color(0.12, 0.38, 0.34, 0.96)
	)
	wmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_vista_root.add_child(wmi)


func _build_summer_skyline_ring() -> void:
	if _al == null or not _al.has_method("get_summer_foliage_material"):
		return
	var sky_mat: Material = _al.call("get_summer_foliage_material", "skyline") as Material
	if sky_mat == null:
		return

	const SEGMENTS: int = 16
	const RADIUS: float = 325.0
	const Y_BOT: float = -8.0
	const Y_TOP: float = 64.0
	const UV_TILES: float = 5.0
	# Clamp V strictly inside [0.025..0.985] so mipmap repeat_enable never bleeds solid bottom canopy into top transparent sky!
	const V_TOP: float = 0.025
	const V_BOT: float = 0.985

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(SEGMENTS):
		var a0: float = float(i) * (TAU / float(SEGMENTS))
		var a1: float = float(i + 1) * (TAU / float(SEGMENTS))
		var u0: float = (float(i) / float(SEGMENTS)) * UV_TILES
		var u1: float = (float(i + 1) / float(SEGMENTS)) * UV_TILES

		var p0b := Vector3(cos(a0) * RADIUS, Y_BOT, sin(a0) * RADIUS)
		var p0t := Vector3(cos(a0) * RADIUS, Y_TOP, sin(a0) * RADIUS)
		var p1b := Vector3(cos(a1) * RADIUS, Y_BOT, sin(a1) * RADIUS)
		var p1t := Vector3(cos(a1) * RADIUS, Y_TOP, sin(a1) * RADIUS)
		var n0 := Vector3(-cos(a0), 0.0, -sin(a0))
		var n1 := Vector3(-cos(a1), 0.0, -sin(a1))

		# Two triangles facing inward (v=V_TOP at top transparent sky, v=V_BOT at bottom lush canopy!)
		st.set_color(Color.WHITE)
		st.set_normal(n0)
		st.set_uv(Vector2(u0, V_BOT))
		st.add_vertex(p0b)

		st.set_color(Color.WHITE)
		st.set_normal(n0)
		st.set_uv(Vector2(u0, V_TOP))
		st.add_vertex(p0t)

		st.set_color(Color.WHITE)
		st.set_normal(n1)
		st.set_uv(Vector2(u1, V_TOP))
		st.add_vertex(p1t)

		st.set_color(Color.WHITE)
		st.set_normal(n0)
		st.set_uv(Vector2(u0, V_BOT))
		st.add_vertex(p0b)

		st.set_color(Color.WHITE)
		st.set_normal(n1)
		st.set_uv(Vector2(u1, V_TOP))
		st.add_vertex(p1t)

		st.set_color(Color.WHITE)
		st.set_normal(n1)
		st.set_uv(Vector2(u1, V_BOT))
		st.add_vertex(p1b)

	var ring_mesh: ArrayMesh = st.commit()
	var ring_mi := MeshInstance3D.new()
	ring_mi.name = "SummerPanoramicSkylineRing"
	ring_mi.mesh = ring_mesh
	ring_mi.material_override = sky_mat
	ring_mi.position = Vector3(-45.0, 0.0, -45.0)
	ring_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_vista_root.add_child(ring_mi)

	# Rich summer emerald ground-cover sheets strictly OUTSIDE our L-shaped corridor airwalls (Y=+0.065m, 0 physics, 0 shadows)
	# disguising empty white footprint pads from culled distant residential/dorm buildings for seamless aerial panoramas!
	var outer_lawn_mat: Material = _rich_lawn_mat if _rich_lawn_mat != null else _al.call("get_material", "grass")
	var cover_rects: Array[Rect2] = [
		Rect2(91.0, -255.0, 185.0, 172.0),   # NE behind 水上报告厅 & 一教
		Rect2(139.0, -83.0, 140.0, 130.0),   # East-Mid behind 水上报告厅 / North of 二教
		Rect2(180.0, 47.0, 105.0, 200.0),    # Far-East behind 二教 & 东区食堂
		Rect2(-275.0, -255.0, 183.0, 198.0), # Far-NW outside 西大门 / West of 樱花大道
		Rect2(-275.0, 91.0, 184.0, 170.0),   # SW South of 中直路
		Rect2(-135.0, 190.0, 275.0, 95.0),   # South behind 新图书馆
	]
	for ci in range(cover_rects.size()):
		var cr: Rect2 = cover_rects[ci]
		var cmi := MeshInstance3D.new()
		cmi.name = "OuterForestGroundCover_%d" % ci
		var pm := PlaneMesh.new()
		pm.size = Vector2(cr.size.x, cr.size.y)
		cmi.mesh = pm
		# Match ustc_full_grass seamlessly on NW & SW west-corridor borders to avoid 2-tone color jumps!
		cmi.material_override = _outer_grass_match_mat if ((ci == 3 or ci == 4) and _outer_grass_match_mat != null) else outer_lawn_mat
		cmi.position = Vector3(cr.position.x + cr.size.x * 0.5, 0.195, cr.position.y + cr.size.y * 0.5)
		cmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_vista_root.add_child(cmi)

	# Seamless outer grass underlay strictly OUTSIDE DestructibleGround X[-80..+128], Z[-88..+152]
	# at Y=-0.078m (33mm below main ustc_full_grass at -0.045m): seals polygon slits/gaps in imported
	# ground_roads (e.g. south lawn Z=62..71 & NW West Gate edge) with zero Z-fighting and zero craters/pond overlap!
	var underlay_mat: Material = _outer_grass_match_mat if _outer_grass_match_mat != null else outer_lawn_mat
	var underlay_specs: Array[Array] = [
		[Vector3(-250.0, -0.078, 180.0), Vector2(340.0, 1080.0)], # West: X[-420..-80]
		[Vector3(274.0, -0.078, 180.0), Vector2(292.0, 1080.0)],  # East: X[+128..+420]
		[Vector3(24.0, -0.078, -224.0), Vector2(208.0, 272.0)],   # North: Z[-360..-88]
		[Vector3(24.0, -0.078, 436.0), Vector2(208.0, 568.0)],    # South: Z[+152..+720]
	]
	for ui in range(underlay_specs.size()):
		var umi := MeshInstance3D.new()
		umi.name = "OuterGrassUnderlay_%d" % ui
		var upm := PlaneMesh.new()
		upm.size = underlay_specs[ui][1] as Vector2
		umi.mesh = upm
		umi.material_override = underlay_mat
		umi.position = underlay_specs[ui][0] as Vector3
		umi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_vista_root.add_child(umi)


## Rebuilds imported USTC ground & streetscape meshes per-triangle:
##   1. Drops all downward-facing bottom faces (gny > +0.5, which render pitch-black under CULL_DISABLED!)
##      and underground crust/skirt polygons (y <= -0.12) that caused black-and-white Z-fighting slits
##      across the grass and a 47k-pixel flickering asphalt slab right outside West Gate.
##   2. Drops the hidden beige road base slab (d8c89d at y~0.082) and interior DestructibleGround duplicates.
##   3. Strictly stratifies remaining upward layers (underlay < grass < dark grass < pavers < asphalt <
##      streetscape road decals < sidewalk caps < lane markings) with >= 12-35mm clean vertical clearance.
func _stratify_env_ground_layers(einst: Node3D, env_key: String) -> void:
	if not is_instance_valid(einst):
		return
	var is_roads: bool = (env_key == "ustc_env_ground_roads")
	var is_street: bool = (env_key == "ustc_env_streetscape_near")
	if not is_roads and not is_street:
		return
	var stack: Array[Node] = [einst]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		for ch in cur.get_children():
			stack.append(ch)
		if not (cur is MeshInstance3D):
			continue
		var mi := cur as MeshInstance3D
		if mi.mesh == null or mi.mesh.get_surface_count() <= 0:
			continue
		var src_mesh: Mesh = mi.mesh
		var new_mesh := ArrayMesh.new()
		var changed: bool = false
		for s in range(src_mesh.get_surface_count()):
			var arr: Array = src_mesh.surface_get_arrays(s)
			var mat: Material = mi.get_active_material(s)
			if arr.is_empty() or arr[Mesh.ARRAY_VERTEX] == null:
				continue
			var mname: String = str(mat.resource_name).to_lower() if mat != null else ""
			if is_roads and mname.contains("grass") and _outer_grass_match_mat == null and mat is StandardMaterial3D:
				var gm := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
				# ustc_full_grass uses vertex_color_is_srgb=false (raw linear vertex color #5f8c3b),
				# while StandardMaterial3D.albedo_color is sRGB-encoded -> convert linear->sRGB for exact RGB match!
				var vcol_lin := Color(0.3725, 0.5490, 0.2314, 1.0)
				var base_lin: Color = gm.albedo_color.srgb_to_linear()
				gm.vertex_color_use_as_albedo = false
				gm.albedo_color = Color(
					base_lin.r * vcol_lin.r,
					base_lin.g * vcol_lin.g,
					base_lin.b * vcol_lin.b,
					1.0
				).linear_to_srgb()
				gm.uv1_triplanar = true
				gm.uv1_scale = Vector3(0.08, 0.08, 0.08)
				gm.cull_mode = BaseMaterial3D.CULL_BACK
				_outer_grass_match_mat = gm
			# Leave 3D bushhammer stone street props untouched for speed & fidelity
			if is_street and mname.contains("bushhammer"):
				new_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
				if mat != null:
					new_mesh.surface_set_material(new_mesh.get_surface_count() - 1, mat)
				continue

			var verts: PackedVector3Array = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).duplicate()
			var cols: PackedColorArray = arr[Mesh.ARRAY_COLOR] as PackedColorArray if (arr.size() > Mesh.ARRAY_COLOR and arr[Mesh.ARRAY_COLOR] is PackedColorArray) else PackedColorArray()
			var raw_idx: Variant = arr[Mesh.ARRAY_INDEX] if arr.size() > Mesh.ARRAY_INDEX else null
			var idxs: PackedInt32Array = raw_idx as PackedInt32Array if raw_idx is PackedInt32Array else PackedInt32Array()
			var has_idx: bool = not idxs.is_empty()
			var n_tris: int = (idxs.size() / 3) if has_idx else (verts.size() / 3)
			var kept_idxs := PackedInt32Array()
			kept_idxs.resize(n_tris * 3)
			var kept_n: int = 0
			var dropped_any: bool = false

			for ti in range(n_tris):
				var i0: int = idxs[ti * 3] if has_idx else (ti * 3)
				var i1: int = idxs[ti * 3 + 1] if has_idx else (ti * 3 + 1)
				var i2: int = idxs[ti * 3 + 2] if has_idx else (ti * 3 + 2)
				if i0 >= verts.size() or i1 >= verts.size() or i2 >= verts.size():
					dropped_any = true
					continue
				var v0: Vector3 = verts[i0]
				var v1: Vector3 = verts[i1]
				var v2: Vector3 = verts[i2]
				var cv: Vector3 = (v1 - v0).cross(v2 - v0)
				var area2: float = cv.length()
				if area2 < 1e-6:
					dropped_any = true
					continue
				var gny: float = cv.y / area2
				var min_y: float = minf(v0.y, minf(v1.y, v2.y))
				var max_y: float = maxf(v0.y, maxf(v1.y, v2.y))
				var avg_y: float = (v0.y + v1.y + v2.y) / 3.0

				if is_roads:
					# Drop downward-facing bottom faces (gny > +0.5), underground sheets (max_y <= -0.12),
					# and underground vertical boundary skirts (min_y <= -0.15 and near-vertical)!
					if gny > 0.5 or max_y <= -0.12 or (min_y <= -0.15 and absf(gny) < 0.5):
						dropped_any = true
						continue
					# Drop triangles fully inside DestructibleGround X[-79.5..+127.5], Z[-87.5..+151.5]
					if v0.x > -79.5 and v0.x < 127.5 and v1.x > -79.5 and v1.x < 127.5 and v2.x > -79.5 and v2.x < 127.5:
						if v0.z > -87.5 and v0.z < 151.5 and v1.z > -87.5 and v1.z < 151.5 and v2.z > -87.5 and v2.z < 151.5:
							dropped_any = true
							continue
					# Drop hidden beige road under-slab (d8c89d at y~0.082 sitting right beneath asphalt!)
					if mname.contains("plain") and avg_y >= 0.072 and avg_y <= 0.088 and i0 < cols.size():
						var c0: Color = cols[i0]
						if c0.r > 0.70 and c0.g > 0.65 and c0.b > 0.50:
							dropped_any = true
							continue
				elif is_street:
					# Drop ground-level downward-facing bottom faces (leave elevated lamps/canopies > 0.30m untouched!)
					if max_y <= 0.30 and gny > 0.5:
						dropped_any = true
						continue
					# Drop duplicate lower layer of West Gate yellow no-parking hatching (y~0.116 vs 0.118)
					if mname.contains("plain") and avg_y >= 0.112 and avg_y < 0.117 and i0 < cols.size():
						var cs0: Color = cols[i0]
						if cs0.r > 0.70 and cs0.g > 0.35 and cs0.b < 0.20:
							dropped_any = true
							continue

				kept_idxs[kept_n] = i0
				kept_idxs[kept_n + 1] = i1
				kept_idxs[kept_n + 2] = i2
				kept_n += 3

			if kept_n <= 0:
				changed = true
				continue
			kept_idxs.resize(kept_n)

			# Strictly stratify Y on remaining upward-facing surfaces (>= 12-35mm clearance everywhere!)
			var surf_changed: bool = dropped_any
			if is_roads:
				if mname.contains("grass"):
					for i in range(verts.size()):
						var v := verts[i]
						if v.y >= -0.05 and v.y <= 0.006:
							v.y = -0.045
							verts[i] = v
							surf_changed = true
						elif v.y > 0.006 and v.y <= 0.025:
							v.y = -0.012
							verts[i] = v
							surf_changed = true
						elif v.y > 0.025 and v.y <= 0.060:
							v.y = 0.014
							verts[i] = v
							surf_changed = true
				elif mname.contains("paver"):
					for i in range(verts.size()):
						var v := verts[i]
						if v.y >= 0.010 and v.y <= 0.036:
							v.y = 0.028
							verts[i] = v
							surf_changed = true
						elif v.y > 0.036 and v.y <= 0.053:
							v.y = 0.050
							verts[i] = v
							surf_changed = true
						elif v.y > 0.053 and v.y <= 0.064:
							v.y = 0.072
							verts[i] = v
							surf_changed = true
						elif v.y > 0.064 and v.y <= 0.085:
							v.y = 0.092
							verts[i] = v
							surf_changed = true
						elif v.y > 0.085 and v.y <= 0.130:
							v.y = 0.128
							verts[i] = v
							surf_changed = true
				elif mname.contains("asphalt"):
					for i in range(verts.size()):
						var v := verts[i]
						# Only touch top-surface asphalt vertices (leave vertical side bases y~0.036 untouched!)
						if v.y >= 0.080 and v.y < 0.088:
							v.y = 0.098
							verts[i] = v
							surf_changed = true
						elif v.y >= 0.088 and v.y <= 0.105:
							v.y = 0.112
							verts[i] = v
							surf_changed = true
				elif mname.contains("plain"):
					for i in range(verts.size()):
						var v := verts[i]
						if v.y >= 0.072 and v.y <= 0.088:
							v.y = 0.054
							verts[i] = v
							surf_changed = true
						elif v.y >= 0.115 and v.y < 0.132:
							v.y = 0.130
							verts[i] = v
							surf_changed = true
						elif v.y >= 0.132 and v.y < 0.145:
							v.y = 0.146
							verts[i] = v
							surf_changed = true
						elif v.y >= 0.145 and v.y <= 0.165:
							v.y = 0.162
							verts[i] = v
							surf_changed = true
			elif is_street:
				if mname.contains("paver"):
					for i in range(verts.size()):
						var v := verts[i]
						if v.y >= 0.095 and v.y <= 0.135:
							v.y = 0.136
							verts[i] = v
							surf_changed = true
				elif mname.contains("grass"):
					for i in range(verts.size()):
						var v := verts[i]
						if v.y >= 0.088 and v.y <= 0.108:
							v.y = 0.122
							verts[i] = v
							surf_changed = true
				elif mname.contains("plain"):
					for i in range(verts.size()):
						var v := verts[i]
						if v.y >= 0.090 and v.y <= 0.109:
							# Preserve internal manhole/grate sub-layer height deltas while clearing asphalt (0.112)
							v.y += 0.024
							verts[i] = v
							surf_changed = true
						elif v.y >= 0.112 and v.y <= 0.122:
							v.y = 0.134
							verts[i] = v
							surf_changed = true
						elif v.y > 0.122 and v.y <= 0.132:
							v.y = 0.146
							verts[i] = v
							surf_changed = true

			if surf_changed:
				arr[Mesh.ARRAY_VERTEX] = verts
				arr[Mesh.ARRAY_INDEX] = kept_idxs
				changed = true
			new_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			if mat != null:
				new_mesh.surface_set_material(new_mesh.get_surface_count() - 1, mat)
		if changed:
			mi.mesh = new_mesh


## Drops downward-facing ground-apron bottom faces (gny > +0.5, local y <= max_y_cutoff) on imported
## buildings/gates so plinth undersides never Z-fight black-and-white with their own top faces or pavers.
func _strip_ground_backfaces(inst: Node3D, max_y_cutoff: float = 0.25) -> void:
	if not is_instance_valid(inst):
		return
	var stack: Array[Node] = [inst]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		for ch in cur.get_children():
			stack.append(ch)
		if not (cur is MeshInstance3D):
			continue
		var mi := cur as MeshInstance3D
		if mi.mesh == null or mi.mesh.get_surface_count() <= 0:
			continue
		var src_mesh: Mesh = mi.mesh
		var new_mesh := ArrayMesh.new()
		var changed: bool = false
		for s in range(src_mesh.get_surface_count()):
			var arr: Array = src_mesh.surface_get_arrays(s)
			var mat: Material = mi.get_active_material(s)
			if arr.is_empty() or arr[Mesh.ARRAY_VERTEX] == null:
				continue
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX] as PackedVector3Array
			var raw_idx: Variant = arr[Mesh.ARRAY_INDEX] if arr.size() > Mesh.ARRAY_INDEX else null
			var idxs: PackedInt32Array = raw_idx as PackedInt32Array if raw_idx is PackedInt32Array else PackedInt32Array()
			var has_idx: bool = not idxs.is_empty()
			var n_tris: int = (idxs.size() / 3) if has_idx else (verts.size() / 3)
			var kept_idxs := PackedInt32Array()
			kept_idxs.resize(n_tris * 3)
			var kept_n: int = 0
			var dropped: bool = false
			for ti in range(n_tris):
				var i0: int = idxs[ti * 3] if has_idx else (ti * 3)
				var i1: int = idxs[ti * 3 + 1] if has_idx else (ti * 3 + 1)
				var i2: int = idxs[ti * 3 + 2] if has_idx else (ti * 3 + 2)
				if i0 >= verts.size() or i1 >= verts.size() or i2 >= verts.size():
					dropped = true
					continue
				var v0: Vector3 = verts[i0]
				var v1: Vector3 = verts[i1]
				var v2: Vector3 = verts[i2]
				var max_y: float = maxf(v0.y, maxf(v1.y, v2.y))
				if max_y <= max_y_cutoff:
					var cv: Vector3 = (v1 - v0).cross(v2 - v0)
					var a2: float = cv.length()
					if a2 < 1e-6 or (cv.y / a2) > 0.5:
						dropped = true
						continue
				kept_idxs[kept_n] = i0
				kept_idxs[kept_n + 1] = i1
				kept_idxs[kept_n + 2] = i2
				kept_n += 3
			if kept_n <= 0:
				changed = true
				continue
			if dropped:
				kept_idxs.resize(kept_n)
				arr[Mesh.ARRAY_INDEX] = kept_idxs
				changed = true
			new_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			if mat != null:
				new_mesh.surface_set_material(new_mesh.get_surface_count() - 1, mat)
		if changed:
			mi.mesh = new_mesh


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
		_destruction.register_reactive_building(sb, inst.name, world_aabb, mat_key, inst)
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


func _enhance_imported_building_shading(node: Variant) -> void:
	if not is_instance_valid(node) or not (node is Node):
		return
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		var mesh: Mesh = mi.mesh
		if is_instance_valid(mesh):
			var surf_count: int = mesh.get_surface_count()
			for si in range(surf_count):
				var mat: Material = mi.get_surface_override_material(si)
				if not is_instance_valid(mat):
					mat = mesh.surface_get_material(si)
				if not is_instance_valid(mat) or not (mat is StandardMaterial3D):
					continue
				var sm := mat as StandardMaterial3D
				if sm.shading_mode != BaseMaterial3D.SHADING_MODE_PER_PIXEL:
					continue
				if sm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
					continue
				var dup := sm.duplicate() as StandardMaterial3D
				if not is_instance_valid(dup):
					continue
				if dup.roughness >= 0.45:
					var c: Color = dup.albedo_color
					var lum: float = c.r * 0.299 + c.g * 0.587 + c.b * 0.114
					if lum > 0.62:
						var scale_down: float = lerpf(0.95, 0.87, clampf((lum - 0.62) / 0.38, 0.0, 1.0))
						dup.albedo_color = Color(c.r * scale_down, c.g * scale_down, c.b * scale_down, c.a)
					dup.roughness = clampf(dup.roughness, 0.48, 0.93)
				else:
					dup.roughness = clampf(dup.roughness, 0.06, 0.38)
				if dup.normal_enabled:
					dup.normal_scale = maxf(dup.normal_scale, 1.35)
				if dup.ao_enabled:
					dup.ao_light_affect = maxf(dup.ao_light_affect, 0.58)
				mi.set_surface_override_material(si, dup)
	for ch in (node as Node).get_children():
		_enhance_imported_building_shading(ch)


func _set_visibility_range_recursive(node: Variant, max_dist: float) -> void:
	if not is_instance_valid(node) or not (node is Node):
		return
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).visibility_range_end = max_dist
	for ch in (node as Node).get_children():
		_set_visibility_range_recursive(ch, max_dist)


func _set_ignore_occlusion_recursive(node: Variant) -> void:
	if not is_instance_valid(node) or not (node is Node):
		return
	if node is GeometryInstance3D:
		var gi := node as GeometryInstance3D
		gi.visibility_range_end = 0.0
		gi.ignore_occlusion_culling = true
	for ch in (node as Node).get_children():
		_set_ignore_occlusion_recursive(ch)


# ---------------------------------------------------------------------------
# Geometry Helpers
# ---------------------------------------------------------------------------
func _add_static_box(center: Vector3, size: Vector3, mat_key: String, with_collider: bool, keep_static: bool = false) -> Node3D:
	return _add_static_box_rotated(center, size, 0.0, mat_key, with_collider, keep_static)


func _add_static_box_rotated(center: Vector3, size: Vector3, yaw_rad: float, mat_key: String, with_collider: bool, keep_static: bool = false) -> Node3D:
	if not keep_static and with_collider and _destruction != null and _destruction.has_method("register_destructible_box_auto"):
		var auto_pid: int = int(_destruction.call("register_destructible_box_auto", PLAZA_ID, center, size, yaw_rad, mat_key, 0.88, true))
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
			var hp_est: float = clampf(maxf(size.x, maxf(size.y, size.z)) * 12.0, 52.0, 115.0)
			_destruction.register_destructible_prop(PLAZA_ID, sb, mi, hp_est, mat_key, Vector3(minf(size.x, 1.0), minf(size.y, 0.9), minf(size.z, 1.0)), 62.0)
	return mi


func _add_decor_box_rotated(center: Vector3, size: Vector3, yaw_rad: float, mat_key: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _al.call("get_material", mat_key)
	mi.position = center
	mi.rotation.y = yaw_rad
	if size.y < 0.65 and center.y < 0.65:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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
	if _destruction != null:
		var hp_est: float = clampf(maxf(radius * 2.0, height) * 10.0, 48.0, 105.0)
		_destruction.register_destructible_prop(PLAZA_ID, sb, mi, hp_est, mat_key, Vector3(minf(radius * 1.4, 1.0), minf(height, 0.9), minf(radius * 1.4, 1.0)), 58.0)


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


## Organic multi-branch twisted 50-year wisteria bark trunk coiling up 老北门 piers onto the pergola lintel!
func _build_twisted_wisteria_trunk(base_pos: Vector3, phase: float, bark_mat: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const SEGS: int = 8
	const SIDES: int = 7
	var pts: Array[Vector3] = []
	var rads: Array[float] = []
	for s in range(SEGS + 1):
		var t: float = float(s) / float(SEGS)
		var ang: float = phase + t * TAU * 1.35
		var helix_r: float = 0.24 * (1.0 - t * 0.35)
		pts.append(Vector3(cos(ang) * helix_r, t * 6.35, sin(ang) * helix_r))
		rads.append(lerpf(0.13, 0.045, t))

	# Helper tube segments along main twisted vine + secondary intertwined branch + upper canopy forks
	for s in range(SEGS):
		_append_bark_tube(st, pts[s], pts[s + 1], rads[s], rads[s + 1], SIDES)
		# Intertwined twin Tendril around lower/mid trunk
		if s < SEGS - 1:
			var a0: float = phase + PI + float(s) * 0.85
			var a1: float = phase + PI + float(s + 1) * 0.85
			var q0 := Vector3(cos(a0) * 0.19, float(s) * 0.78, sin(a0) * 0.19)
			var q1 := Vector3(cos(a1) * 0.19, float(s + 1) * 0.78, sin(a1) * 0.19)
			_append_bark_tube(st, q0, q1, 0.055, 0.036, 5)
	# Upper pergola lateral branches spreading out at Y = 6.2m
	var top_pt: Vector3 = pts[SEGS]
	for b_ang in [phase, phase + 2.1, phase + 4.2]:
		var b_mid := top_pt + Vector3(cos(b_ang) * 0.65, 0.22, sin(b_ang) * 0.65)
		var b_tip := top_pt + Vector3(cos(b_ang) * 1.35, 0.10, sin(b_ang) * 1.35)
		_append_bark_tube(st, top_pt, b_mid, 0.045, 0.030, 5)
		_append_bark_tube(st, b_mid, b_tip, 0.030, 0.015, 5)

	var mesh: ArrayMesh = st.commit()
	var mi := MeshInstance3D.new()
	mi.name = "WisteriaTwistedTrunk"
	mi.mesh = mesh
	mi.material_override = bark_mat
	mi.position = base_pos
	_decor_root.add_child(mi)
	if _destruction != null:
		var sb := _create_prop_body(base_pos + Vector3(0.0, 3.2, 0.0), Vector3(0.55, 6.4, 0.55), 0.0)
		_destruction.register_destructible_prop(PLAZA_ID, sb, mi, 36.0, "wood", Vector3(0.45, 0.9, 0.45), 30.0)


func _append_bark_tube(st: SurfaceTool, p0: Vector3, p1: Vector3, r0: float, r1: float, sides: int) -> void:
	var axis := p1 - p0
	var slen: float = axis.length()
	if slen < 0.002:
		return
	var dir := axis / slen
	var ref := Vector3.RIGHT if absf(dir.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
	var u_ax := dir.cross(ref).normalized()
	var w_ax := dir.cross(u_ax).normalized()
	for i in range(sides):
		var a0: float = TAU * float(i) / float(sides)
		var a1: float = TAU * float(i + 1) / float(sides)
		var n0 := (u_ax * cos(a0) + w_ax * sin(a0)).normalized()
		var n1 := (u_ax * cos(a1) + w_ax * sin(a1)).normalized()
		var q00 := p0 + n0 * r0
		var q10 := p0 + n1 * r0
		var q01 := p1 + n0 * r1
		var q11 := p1 + n1 * r1
		st.set_normal(n0); st.set_uv(Vector2(float(i) / float(sides), 0.0)); st.add_vertex(q00)
		st.set_normal(n1); st.set_uv(Vector2(float(i + 1) / float(sides), 0.0)); st.add_vertex(q10)
		st.set_normal(n1); st.set_uv(Vector2(float(i + 1) / float(sides), 1.0)); st.add_vertex(q11)
		st.set_normal(n0); st.set_uv(Vector2(float(i) / float(sides), 0.0)); st.add_vertex(q00)
		st.set_normal(n1); st.set_uv(Vector2(float(i + 1) / float(sides), 1.0)); st.add_vertex(q11)
		st.set_normal(n0); st.set_uv(Vector2(float(i) / float(sides), 1.0)); st.add_vertex(q01)


## Traditional stone benches & carved stone garden lanterns strictly on verified dry shoreline banks
## framing 眼镜湖 (East & West basins) & 一鉴亭 — zero submerged boxes or clipping curbs!
func _build_glasses_lake_shoreline_polish() -> void:
	# 1. Traditional granite lakeside stone benches strictly on verified dry shoreline banks!
	var stone_bench_specs: Array[Dictionary] = [
		{"pos": Vector3(12.2, 0.0, -174.0), "yaw": PI * 0.5},
		{"pos": Vector3(24.0, 0.0, -186.2), "yaw": 0.0},
		{"pos": Vector3(16.0, 0.0, -118.2), "yaw": PI},
		{"pos": Vector3(-12.2, 0.0, -168.0), "yaw": -PI * 0.5},
		{"pos": Vector3(-22.0, 0.0, -109.5), "yaw": PI},
	]
	for sb_spec in stone_bench_specs:
		var sp: Vector3 = sb_spec["pos"] as Vector3
		var syaw: float = float(sb_spec["yaw"])
		var sb_mi := MeshInstance3D.new()
		sb_mi.mesh = DestructionSystemScript.build_merged_box_array_mesh({
			"granite_plaza": [{"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, 0.44, 0.0)), "size": Vector3(1.95, 0.11, 0.56)}],
			"concrete_dark": [
				{"xform": Transform3D(Basis.IDENTITY, Vector3(-0.68, 0.21, 0.0)), "size": Vector3(0.22, 0.42, 0.44)},
				{"xform": Transform3D(Basis.IDENTITY, Vector3(0.68, 0.21, 0.0)), "size": Vector3(0.22, 0.42, 0.44)},
			],
		}, _al)
		sb_mi.position = sp
		sb_mi.rotation.y = syaw
		sb_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_decor_root.add_child(sb_mi)
		var sb_body := _create_prop_body(sp + Vector3(0.0, 0.25, 0.0), Vector3(1.95, 0.50, 0.56), syaw)
		_destruction.register_launchable_prop(PLAZA_ID, sb_body, sb_mi, 42.0, "concrete", Vector3(1.95, 0.50, 0.56), 55.0, Vector3(0.0, 0.25, 0.0), "brick_crumble")

	# 2. Carved Stone Garden Lanterns (石灯笼) with warm amber glowing core strictly on verified dry banks!
	var lantern_glow := StandardMaterial3D.new()
	lantern_glow.albedo_color = Color(1.0, 0.90, 0.65)
	lantern_glow.emission_enabled = true
	lantern_glow.emission = Color(1.0, 0.82, 0.45)
	lantern_glow.emission_energy_multiplier = 2.0
	var st_mat: Material = _al.call("get_material", "weathered_stone")
	var lantern_pts: Array[Vector3] = [
		Vector3(11.5, 0.0, -177.5), Vector3(30.0, 0.0, -187.0),
		Vector3(66.2, 0.0, -160.0), Vector3(66.2, 0.0, -138.0),
		Vector3(11.5, 0.0, -122.0), Vector3(-11.5, 0.0, -173.5),
		Vector3(-11.5, 0.0, -118.0),
	]
	for lp in lantern_pts:
		var l_root := Node3D.new()
		l_root.position = lp
		_decor_root.add_child(l_root)
		_add_sculpt_box(l_root, Vector3(0.0, 0.12, 0.0), Vector3(0.62, 0.24, 0.62), Vector3.ZERO, st_mat)
		_add_sculpt_cyl(l_root, Vector3(0.0, 0.66, 0.0), 0.12, 0.16, 0.86, Vector3.ZERO, st_mat)
		_add_sculpt_box(l_root, Vector3(0.0, 1.14, 0.0), Vector3(0.46, 0.10, 0.46), Vector3.ZERO, st_mat)
		_add_sculpt_box(l_root, Vector3(0.0, 1.36, 0.0), Vector3(0.28, 0.34, 0.28), Vector3.ZERO, lantern_glow)
		_add_sculpt_cyl(l_root, Vector3(0.0, 1.62, 0.0), 0.08, 0.44, 0.24, Vector3.ZERO, st_mat)
		var l_body := _create_prop_body(lp + Vector3(0.0, 0.88, 0.0), Vector3(0.62, 1.76, 0.62), 0.0)
		_destruction.register_launchable_prop(PLAZA_ID, l_body, l_root, 32.0, "concrete", Vector3(0.62, 1.76, 0.62), 42.0, Vector3(0.0, 0.88, 0.0), "brick_crumble")


func _should_cull_env_hedge_point(x: float, z: float) -> bool:
	# Drop imported ground-level hedges that would bury inside our 0.55m raised plaza lawns, hero buildings, pergolas, busts, or monuments!
	if x >= -62.5 and x <= 63.5 and z >= -78.8 and z <= -22.2:
		return true
	if x >= -56.8 and x <= 62.5 and z >= 118.0 and z <= 152.0:
		return true
	if x >= 81.5 and x <= 123.5 and z >= 4.0 and z <= 40.0:
		return true
	if x >= 77.0 and x <= 106.0 and z >= 49.0 and z <= 100.0:
		return true
	if x >= -55.0 and x <= -34.0 and z >= -2.5 and z <= 14.5:
		return true
	# Raised plaza lawns (already populated cleanly by PlazaBoxwoodHedges/Spheres at Y=0.56!) + monuments/pergolas
	if x >= -68.0 and x <= 68.5 and z >= -6.0 and z <= 91.0:
		return true
	# Shifted Second Teaching & Expert Building footprints
	if x >= 104.5 and x <= 185.0 and z >= 46.5 and z <= 112.0:
		return true
	if x >= 18.0 and x <= 90.0 and z >= -231.5 and z <= -187.5:
		return true
	if x >= -202.0 and x <= -182.0 and z >= 16.0 and z <= 50.0:
		return true
	return false


func _is_in_corridor_hedge_zone(x: float, z: float) -> bool:
	var in_corridor: bool = false
	if x >= -88.0 and x <= 136.0 and z >= -82.0 and z <= 162.0:
		in_corridor = true
	elif x >= -90.0 and x <= 88.0 and z >= -250.0 and z <= -75.0:
		in_corridor = true
	elif x >= -214.0 and x <= -72.0 and z >= -52.0 and z <= 88.0:
		in_corridor = true
	if not in_corridor:
		return false
	if _should_cull_env_hedge_point(x, z):
		return false
	return true


## Converts corridor hedges inside Env_ustc_env_hedges_all into batched destructible summer foliage
## (MultiMeshInstance3D + unscaled shape_owner Jolt colliders), while keeping outer hedges static!
func _convert_corridor_env_hedges_to_destructible(einst: Node3D) -> void:
	if not is_instance_valid(einst) or _destruction == null:
		return
	var mesh_nodes: Array[MeshInstance3D] = []
	var stack: Array[Node] = [einst]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MeshInstance3D and (cur as MeshInstance3D).mesh != null:
			mesh_nodes.append(cur as MeshInstance3D)
		for ch in cur.get_children():
			stack.append(ch)
	if mesh_nodes.is_empty():
		return

	var cells: Dictionary = {} # Vector2i(gx, gz) -> {min_p, max_p, cnt, red_acc}
	const CELL_SZ: float = 2.6

	for mi in mesh_nodes:
		var src_mesh: Mesh = mi.mesh
		var rel_xf: Transform3D = _get_relative_xform(mi, einst)
		var outer_mesh := ArrayMesh.new()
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
			var raw_c: Variant = arrs[Mesh.ARRAY_COLOR] if arrs.size() > Mesh.ARRAY_COLOR else null
			var cols: PackedColorArray = raw_c as PackedColorArray if raw_c is PackedColorArray else PackedColorArray()
			var raw_uv: Variant = arrs[Mesh.ARRAY_TEX_UV] if arrs.size() > Mesh.ARRAY_TEX_UV else null
			var uvs: PackedVector2Array = raw_uv as PackedVector2Array if raw_uv is PackedVector2Array else PackedVector2Array()

			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			var outer_tris: int = 0
			var tri_verts_total: int = indices.size() if not indices.is_empty() else verts.size()
			var k: int = 0
			while k + 2 < tri_verts_total:
				var i0: int = indices[k] if not indices.is_empty() else k
				var i1: int = indices[k + 1] if not indices.is_empty() else (k + 1)
				var i2: int = indices[k + 2] if not indices.is_empty() else (k + 2)
				k += 3
				if i0 >= verts.size() or i1 >= verts.size() or i2 >= verts.size():
					continue
				var v0: Vector3 = rel_xf * verts[i0]
				var v1: Vector3 = rel_xf * verts[i1]
				var v2: Vector3 = rel_xf * verts[i2]
				var cent: Vector3 = (v0 + v1 + v2) / 3.0
				if _should_cull_env_hedge_point(cent.x, cent.z):
					continue
				if _is_in_corridor_hedge_zone(cent.x, cent.z):
					var gx: int = int(floor(cent.x / CELL_SZ))
					var gz: int = int(floor(cent.z / CELL_SZ))
					var key := Vector2i(gx, gz)
					var is_red: float = 0.0
					if i0 < cols.size() and cols[i0].r > cols[i0].g * 1.15:
						is_red = 1.0
					if not cells.has(key):
						var pmin := Vector3(minf(v0.x, minf(v1.x, v2.x)), minf(v0.y, minf(v1.y, v2.y)), minf(v0.z, minf(v1.z, v2.z)))
						var pmax := Vector3(maxf(v0.x, maxf(v1.x, v2.x)), maxf(v0.y, maxf(v1.y, v2.y)), maxf(v0.z, maxf(v1.z, v2.z)))
						cells[key] = {"min_p": pmin, "max_p": pmax, "cnt": 1, "red_acc": is_red}
					else:
						var cd: Dictionary = cells[key]
						var pmin: Vector3 = cd["min_p"] as Vector3
						var pmax: Vector3 = cd["max_p"] as Vector3
						cd["min_p"] = Vector3(minf(pmin.x, minf(v0.x, minf(v1.x, v2.x))), minf(pmin.y, minf(v0.y, minf(v1.y, v2.y))), minf(pmin.z, minf(v0.z, minf(v1.z, v2.z))))
						cd["max_p"] = Vector3(maxf(pmax.x, maxf(v0.x, maxf(v1.x, v2.x))), maxf(pmax.y, maxf(v0.y, maxf(v1.y, v2.y))), maxf(pmax.z, maxf(v0.z, maxf(v1.z, v2.z))))
						cd["cnt"] = int(cd["cnt"]) + 1
						cd["red_acc"] = float(cd["red_acc"]) + is_red
				else:
					for vi in [i0, i1, i2]:
						if vi < norms.size():
							st.set_normal(norms[vi])
						if vi < cols.size():
							st.set_color(cols[vi])
						if vi < uvs.size():
							st.set_uv(uvs[vi])
						st.add_vertex(verts[vi])
					outer_tris += 1

			if outer_tris > 0:
				var out_s_idx: int = outer_mesh.get_surface_count()
				st.commit(outer_mesh)
				var orig_mat: Material = src_mesh.surface_get_material(s_idx)
				if orig_mat != null:
					outer_mesh.surface_set_material(out_s_idx, orig_mat)

		mi.mesh = outer_mesh
		if outer_mesh.get_surface_count() == 0:
			mi.visible = false

	var env_box_xforms: Array[Transform3D] = []
	var env_loro_xforms: Array[Transform3D] = []
	for key in cells.keys():
		var cd: Dictionary = cells[key]
		if int(cd["cnt"]) < 3:
			continue
		var pmin: Vector3 = cd["min_p"] as Vector3
		var pmax: Vector3 = cd["max_p"] as Vector3
		var sz: Vector3 = pmax - pmin
		if sz.y < 0.20 or pmax.y > 2.5 or pmax.y < 0.15:
			continue
		var center_xz := Vector3((pmin.x + pmax.x) * 0.5, maxf(0.0, pmin.y), (pmin.z + pmax.z) * 0.5)
		var yaw: float = 0.0 if sz.x >= sz.z else (PI * 0.5)
		var long_dim: float = maxf(sz.x, sz.z)
		var short_dim: float = minf(sz.x, sz.z)
		var sx: float = clampf(long_dim / 2.0, 0.55, 1.42)
		var sy: float = clampf(sz.y / 0.86, 0.55, 1.45)
		var sz_s: float = clampf(short_dim / 0.96, 0.58, 1.38)
		var xf := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(sx, sy, sz_s)), center_xz)
		if float(cd["red_acc"]) > float(cd["cnt"]) * 0.45:
			env_loro_xforms.append(xf)
		else:
			env_box_xforms.append(xf)

	_spawn_summer_shrub_multimesh("EnvCorridorBoxwoodHedges", "boxwood_hedge", env_box_xforms, true, 160.0, true)
	_spawn_summer_shrub_multimesh("EnvCorridorLoropetalumHedges", "loropetalum_hedge", env_loro_xforms, true, 160.0, true)

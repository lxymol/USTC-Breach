class_name CampusWorld
extends Node3D
## Master USTC East Campus World Orchestrator (Guo Moruo Plaza Hero Core — 1:1 OSM & Photo Verified)
## Mounts:
##   - DestructionSystem (Fine-grained 0.55m x 0.45m sub-block grid + BFS collapse + crushable Jolt debris)
##   - TreeManager (Real wind-animated branching sakura/plane/cedar trees with toppling trunks)
##   - USTCFirstTeaching (Hero #1: 第一教学楼 201#, 4F + Flat Roof)
##   - USTCLibraryComplex (Hero #2: 东区老图书馆 4F 15-Arch + 东区图书馆新馆 6F Crown)
##   - USTCH2OAuditorium (Hero #3: 水上报告厅 + Pond + 5-Bar Bridges + Roof)
##   - USTCPlazaAndCampus (Hero #4: 郭沫若广场 + 郭沫若像 + 1958咖啡馆 + Streetscape + True-Coordinate Vistas)
##   - CampusNav (Bidirectional multi-story 3D NavGraph with rooftop grapple targets)

const GameConfigScript = preload("res://scripts/core/game_config.gd")
const DestructionSystemScript = preload("res://scripts/world/destruction_system.gd")
const DestructibleGroundScript = preload("res://scripts/world/destructible_ground.gd")
const TreeManagerScript = preload("res://scripts/world/tree_manager.gd")
const FirstTeachingScript = preload("res://scripts/world/ustc_first_teaching.gd")
const LibraryComplexScript = preload("res://scripts/world/ustc_library_complex.gd")
const H2OAuditoriumScript = preload("res://scripts/world/ustc_h2o_auditorium.gd")
const SGYBuildingScript = preload("res://scripts/world/ustc_sgy_building.gd")
const PlazaAndCampusScript = preload("res://scripts/world/ustc_plaza_and_campus.gd")
const CampusNavScript = preload("res://scripts/world/campus_nav.gd")

var destruction_system: DestructionSystemScript
var destructible_ground: DestructibleGroundScript
var tree_manager: TreeManagerScript
var first_teaching: FirstTeachingScript
var library_complex: LibraryComplexScript
var h2o_auditorium: H2OAuditoriumScript
var sgy_building: SGYBuildingScript
var plaza_and_campus: PlazaAndCampusScript
var campus_nav: CampusNavScript
var nav_graph: Array[Dictionary] = []

var _is_built: bool = false


func _ready() -> void:
	name = "CampusWorld"
	if not _is_built:
		build_world()


func build_world() -> void:
	if _is_built:
		return
	_is_built = true

	# 1. Fine-Grained 2-Tier Structural Destruction Engine (0.42m x 0.34m + Multi-Story Wing Collapse!)
	destruction_system = DestructionSystemScript.new()
	add_child(destruction_system)

	# 1B. Physically Deformable Chunked 16m x 16m Ground & 3D Blast Crater System!
	destructible_ground = DestructibleGroundScript.new()
	destructible_ground.destruction_system = destruction_system
	add_child(destructible_ground)

	# 2. Destructible Real Branching USTC Trees (wired directly to DestructionSystem!)
	tree_manager = TreeManagerScript.new()
	add_child(tree_manager)
	destruction_system.tree_manager = tree_manager

	# 3. Hero #4 — Guo Moruo Plaza, 1958 Café, Streetscape & Dense 360° Physical USTC Campus
	plaza_and_campus = PlazaAndCampusScript.new()
	plaza_and_campus.set_rich_lawn_material(destructible_ground.get_rich_lawn_material())
	add_child(plaza_and_campus)
	plaza_and_campus.build(destruction_system)

	# 4. Hero #1 — 第一教学楼 (一教 201#)
	first_teaching = FirstTeachingScript.new()
	first_teaching.set_rich_lawn_material(destructible_ground.get_rich_lawn_material())
	add_child(first_teaching)
	first_teaching.build(destruction_system)

	# 5. Hero #2 — 东区老图书馆 (4F 15-Arch) + 东区图书馆新馆 (6F Crown)
	library_complex = LibraryComplexScript.new()
	add_child(library_complex)
	library_complex.build(destruction_system)

	# 6. Hero #3 — 水上报告厅 (H2O Auditorium 203#)
	h2o_auditorium = H2OAuditoriumScript.new()
	add_child(h2o_auditorium)
	h2o_auditorium.build(destruction_system)

	# 6B. Hero #4 — 少年班学院 (204#, 4F Enterable + Fine Destructible + 2 Collapsible Wings!)
	sgy_building = SGYBuildingScript.new()
	add_child(sgy_building)
	sgy_building.build(destruction_system)

	# 7. Multi-Story Connected 3D Campus NavGraph
	campus_nav = CampusNavScript.new()
	nav_graph = campus_nav.build_graph()


# ---------------------------------------------------------------------------
# Public Campus Query & Match Integration APIs
# ---------------------------------------------------------------------------
func get_location_name(pos: Vector3) -> String:
	# 1. 第一教学楼 201# (X[-61.4..+62.4], Z[-77.8..-22.4])
	if pos.x >= -62.0 and pos.x <= 63.0 and pos.z >= -78.5 and pos.z <= -22.0:
		var in_spine: bool = pos.z <= -54.0
		var in_w_wing: bool = pos.x <= -40.5
		var in_e_wing: bool = pos.x >= 42.0
		if in_spine or in_w_wing or in_e_wing:
			if pos.y >= 15.8:
				return "第一教学楼 · 屋顶"
			var fl: int = clampi(int(floor((pos.y - 0.2) / 4.0)) + 1, 1, 4)
			return "第一教学楼 %dF" % fl
		return "第一教学楼 · 前庭广场"

	# 2. 东区老图书馆 (X[-55.8..+61.5], Z[+118.4..+151.1])
	if pos.x >= -56.5 and pos.x <= 62.0 and pos.z >= 118.0 and pos.z <= 152.0:
		if pos.y >= 15.2:
			return "东区老图书馆 · 4F 屋顶"
		if pos.y >= 11.4 and (pos.x < -15.0 or pos.x > 19.2):
			return "东区老图书馆 · 翼楼屋顶"
		var fl: int = clampi(int(floor((pos.y - 0.2) / 3.85)) + 1, 1, 4)
		return "东区老图书馆 %dF" % fl

	# 3. 水上报告厅 (H2O Auditorium, X[+81.5..+123.5], Z[+4.0..+40.0])
	if pos.x >= 81.0 and pos.x <= 124.0 and pos.z >= 3.5 and pos.z <= 40.5:
		if pos.y >= 9.0:
			return "水上报告厅 · 屋顶"
		if pos.x < 88.2:
			return "水上报告厅 · 景观石桥"
		return "水上报告厅"

	# 4. USTC 1958 东区咖啡馆 (X[-54.2..-34.7], Z[-1.9..+8.6])
	if pos.x >= -55.0 and pos.x <= -31.0 and pos.z >= -3.0 and pos.z <= 11.5:
		if pos.y >= 4.2:
			return "USTC 1958 咖啡馆 · 屋顶"
		return "USTC 1958 咖啡馆"

	# 4B. 少年班学院 204# (X[+88.0..+105.5], Z[+49.5..+99.5]) — Enterable 4F Hero Building!
	if pos.x >= 88.0 and pos.x <= 105.5 and pos.z >= 49.5 and pos.z <= 99.5:
		if pos.y >= 15.2:
			return "少年班学院 · 屋顶"
		var sgy_fl: int = clampi(int(floor((pos.y - 0.2) / 3.85)) + 1, 1, 4)
		return "少年班学院 %dF" % sgy_fl

	# 5. Surrounding Dense USTC East Campus Buildings (with real Jolt physics!)
	if pos.x >= 82.0 and pos.x <= 116.0 and pos.z >= 48.0 and pos.z <= 100.0:
		return "少年班学院"
	if pos.x >= 116.0 and pos.x <= 172.0 and pos.z >= 50.0 and pos.z <= 112.0:
		return "第二教学楼"
	if pos.x >= 96.0 and pos.x <= 176.0 and pos.z >= 140.0:
		return "东区学生食堂"
	if pos.x <= -82.0 and pos.z >= -115.0 and pos.z <= -20.0:
		return "西侧配套楼 / 校车队"
	if pos.x <= -82.0 and pos.z >= 40.0:
		return "周光召楼 / 学生公寓区"
	if pos.z <= -90.0:
		if pos.x >= 95.0:
			return "专家公寓区"
		if pos.x >= 24.0:
			return "一鉴亭"
		return "樱花大道 / 眼镜湖"

	# 6. Campus Roads
	if absf(pos.z - (-11.5)) <= 4.6:
		return "勤奋路"
	if absf(pos.z - 93.0) <= 4.5:
		return "红专路"
	if absf(pos.x - 75.3) <= 5.0:
		return "天使路"
	if pos.x <= -71.0:
		return "郭沫若路"

	# 6. Guo Moruo Plaza Specific Sub-Landmarks
	if pos.distance_to(Vector3(0.0, pos.y, 0.0)) <= 12.0:
		return "郭沫若广场 · 郭沫若像"
	if pos.distance_to(Vector3(0.4, pos.y, 83.0)) <= 10.5:
		return "郭沫若广场 · 国旗台"
	if pos.distance_to(Vector3(51.9, pos.y, 11.0)) <= 8.0:
		return "郭沫若广场 · 校风碑"
	if pos.z >= 98.0 and pos.z < 118.5:
		return "老图书馆北广场"
	return "郭沫若广场"


func get_spawn_points(team: String = "all") -> Array[Vector3]:
	var key := team.to_lower()
	if key == "blue" or key == "defenders" or key == "0":
		return GameConfigScript.SPAWN_POINTS_DEFENDERS.duplicate()
	if key == "red" or key == "raiders" or key == "1":
		return GameConfigScript.SPAWN_POINTS_RAIDERS.duplicate()

	var combined: Array[Vector3] = []
	for p in GameConfigScript.SPAWN_POINTS_DEFENDERS:
		combined.append(p)
	for p in GameConfigScript.SPAWN_POINTS_RAIDERS:
		combined.append(p)
	return combined


func get_minimap_landmarks() -> Array[Dictionary]:
	return [
		{
			"id": "first_teaching_spine",
			"name": "第一教学楼 201#",
			"label": "一教",
			"rect": Rect2(-61.4, -77.8, 123.8, 18.8),
			"pos": Vector3(0.0, 0.0, -68.4),
			"color": Color(0.76, 0.36, 0.27, 0.92),
			"kind": "building",
		},
		{
			"id": "first_teaching_west",
			"name": "一教西翼",
			"label": "",
			"rect": Rect2(-61.4, -59.0, 18.0, 35.4),
			"pos": Vector3(-52.0, 0.0, -41.0),
			"color": Color(0.76, 0.36, 0.27, 0.92),
			"kind": "building",
		},
		{
			"id": "first_teaching_east",
			"name": "一教东翼",
			"label": "",
			"rect": Rect2(44.5, -59.0, 17.8, 36.5),
			"pos": Vector3(53.5, 0.0, -40.5),
			"color": Color(0.76, 0.36, 0.27, 0.92),
			"kind": "building",
		},
		{
			"id": "old_library",
			"name": "东区老图书馆",
			"label": "老图书馆",
			"rect": Rect2(-55.8, 118.4, 117.3, 32.7),
			"pos": Vector3(2.0, 0.0, 134.0),
			"color": Color(0.78, 0.38, 0.28, 0.92),
			"kind": "building",
		},
		{
			"id": "new_library",
			"name": "东区图书馆新馆",
			"label": "新馆",
			"rect": Rect2(-58.5, 150.9, 122.7, 34.7),
			"pos": Vector3(2.0, 0.0, 168.0),
			"color": Color(0.55, 0.62, 0.70, 0.80),
			"kind": "vista",
		},
		{
			"id": "h2o_pond",
			"name": "水上报告厅水池",
			"label": "",
			"rect": Rect2(81.5, 4.0, 42.0, 36.0),
			"pos": Vector3(102.5, 0.0, 22.0),
			"color": Color(0.14, 0.48, 0.56, 0.82),
			"kind": "water",
		},
		{
			"id": "h2o_auditorium",
			"name": "水上报告厅",
			"label": "水上报告厅",
			"rect": Rect2(88.2, 7.3, 32.6, 29.0),
			"pos": Vector3(104.0, 0.0, 21.6),
			"color": Color(0.58, 0.34, 0.22, 0.94),
			"kind": "building",
		},
		{
			"id": "ustc_1958_cafe",
			"name": "USTC 1958 咖啡馆",
			"label": "1958咖啡",
			"rect": Rect2(-54.2, -1.9, 19.5, 10.5),
			"pos": Vector3(-44.45, 0.0, 3.35),
			"color": Color(0.66, 0.42, 0.26, 0.92),
			"kind": "building",
		},
		{
			"id": "guo_moruo_statue",
			"name": "郭沫若像",
			"label": "郭沫若像",
			"rect": Rect2(-4.0, -4.0, 8.0, 8.0),
			"pos": Vector3(0.0, 0.0, 0.0),
			"color": Color(0.92, 0.78, 0.38, 1.0),
			"kind": "monument",
		},
		{
			"id": "reflecting_basin",
			"name": "倒影水池",
			"label": "",
			"rect": Rect2(-2.1, 10.9, 4.4, 18.7),
			"pos": Vector3(0.1, 0.0, 20.25),
			"color": Color(0.16, 0.54, 0.64, 0.85),
			"kind": "water",
		},
		{
			"id": "flagpole_terrace",
			"name": "国旗台",
			"label": "国旗台",
			"rect": Rect2(-6.5, 76.5, 13.8, 13.0),
			"pos": Vector3(0.4, 0.0, 83.0),
			"color": Color(0.84, 0.24, 0.22, 0.95),
			"kind": "monument",
		},
		{
			"id": "motto_stele",
			"name": "校风纪念碑",
			"label": "校风碑",
			"rect": Rect2(49.5, 9.5, 4.8, 3.0),
			"pos": Vector3(51.9, 0.0, 11.0),
			"color": Color(0.75, 0.72, 0.64, 0.92),
			"kind": "monument",
		},
		{
			"id": "ustc_sgy",
			"name": "少年班学院 204#",
			"label": "少年班",
			"rect": Rect2(88.5, 49.9, 16.3, 49.0),
			"pos": Vector3(96.65, 0.0, 74.4),
			"color": Color(0.76, 0.36, 0.28, 0.92),
			"kind": "building",
		},
		{
			"id": "ustc_second_teaching",
			"name": "第二教学楼",
			"label": "二教",
			"rect": Rect2(124.0, 58.0, 35.0, 44.0),
			"pos": Vector3(141.5, 0.0, 80.1),
			"color": Color(0.62, 0.56, 0.50, 0.86),
			"kind": "building",
		},
	]


func get_physics_building_count() -> int:
	# 4 enterable hero buildings (一教 + 老图书馆 + 水上报告厅 + 少年班学院) + 1 New Library 6F crown + all imported physical USTC buildings!
	var plaza_cnt: int = plaza_and_campus.get_physics_building_count() if plaza_and_campus != null else 0
	return 5 + plaza_cnt


func get_crater_count() -> int:
	return destructible_ground.get_crater_count() if destructible_ground != null else 0


func get_ground_height_at(x: float, z: float) -> float:
	return destructible_ground.get_ground_height_at(x, z) if destructible_ground != null else 0.0


func get_collapsed_wing_count() -> int:
	return destruction_system.get_collapsed_wing_count() if destruction_system != null else 0


func get_world_stats() -> Dictionary:
	return {
		"total_blocks": destruction_system.get_total_block_count() if destruction_system != null else 0,
		"destroyed_blocks": destruction_system.get_destroyed_block_count() if destruction_system != null else 0,
		"destructible_panels": destruction_system.get_panel_count() if destruction_system != null else 0,
		"static_jolt_shapes": destruction_system.get_static_shape_count() if destruction_system != null else 0,
		"structural_wings": destruction_system.get_wing_ids().size() if destruction_system != null else 0,
		"collapsed_wings": destruction_system.get_collapsed_wing_count() if destruction_system != null else 0,
		"crater_count": destructible_ground.get_crater_count() if destructible_ground != null else 0,
		"grass_tufts": destructible_ground.get_grass_tuft_count() if destructible_ground != null else 0,
		"physics_buildings": get_physics_building_count(),
		"env_layers": plaza_and_campus.get_env_layer_count() if plaza_and_campus != null else 0,
		"active_debris": destruction_system.get_active_debris_count() if destruction_system != null else 0,
		"total_trees": tree_manager.get_total_tree_count() if tree_manager != null else 0,
		"playable_trees": tree_manager.get_playable_tree_count() if tree_manager != null else 0,
		"nav_nodes": nav_graph.size(),
		"grapple_nodes": campus_nav.get_grapple_nodes().size() if campus_nav != null else 0,
		"nav_connected": campus_nav.is_fully_connected() if campus_nav != null else false,
		"minimap_landmarks": get_minimap_landmarks().size(),
	}


func reset_world() -> void:
	if destruction_system != null:
		destruction_system.reset()
	if destructible_ground != null:
		destructible_ground.reset()
	if tree_manager != null:
		tree_manager.reset()

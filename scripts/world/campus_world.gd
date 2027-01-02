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
const InteractivePropsManagerScript = preload("res://scripts/world/interactive_props_manager.gd")
const CampusAmbienceScript = preload("res://scripts/effects/campus_ambience.gd")

var destruction_system: DestructionSystemScript
var destructible_ground: DestructibleGroundScript
var tree_manager: TreeManagerScript
var first_teaching: FirstTeachingScript
var library_complex: LibraryComplexScript
var h2o_auditorium: H2OAuditoriumScript
var sgy_building: SGYBuildingScript
var plaza_and_campus: PlazaAndCampusScript
var campus_nav: CampusNavScript
var interactive_props_manager: InteractivePropsManagerScript = null
var campus_ambience: CampusAmbienceScript = null
var nav_graph: Array[Dictionary] = []

var _is_built: bool = false
var _net_signals_connected: bool = false
var auto_bind_network_signals: bool = true


func _ready() -> void:
	name = "CampusWorld"
	if not _is_built:
		build_world()
	if auto_bind_network_signals:
		_connect_network_signals()


func _exit_tree() -> void:
	_disconnect_network_signals()
	if is_instance_valid(interactive_props_manager):
		interactive_props_manager.cleanup()
		if interactive_props_manager.get_parent() == self:
			remove_child(interactive_props_manager)
		if not interactive_props_manager.is_queued_for_deletion():
			interactive_props_manager.free()
	interactive_props_manager = null
	if is_instance_valid(campus_ambience):
		campus_ambience.cleanup()
		if campus_ambience.get_parent() == self:
			remove_child(campus_ambience)
		if not campus_ambience.is_queued_for_deletion():
			campus_ambience.free()
	campus_ambience = null


func _net() -> Node:
	return get_node_or_null("/root/NetworkManager")


func _connect_network_signals() -> void:
	if _net_signals_connected:
		return
	var nm := _net()
	if nm == null:
		return
	_net_signals_connected = true
	if nm.has_signal("net_block_chip_received") and not nm.net_block_chip_received.is_connected(_on_net_block_chip_received):
		nm.net_block_chip_received.connect(_on_net_block_chip_received)
	if nm.has_signal("net_explosion_received") and not nm.net_explosion_received.is_connected(_on_net_explosion_received):
		nm.net_explosion_received.connect(_on_net_explosion_received)
	if nm.has_signal("net_wing_collapse_received") and not nm.net_wing_collapse_received.is_connected(_on_net_wing_collapse_received):
		nm.net_wing_collapse_received.connect(_on_net_wing_collapse_received)
	if nm.has_signal("net_tree_fell_received") and not nm.net_tree_fell_received.is_connected(_on_net_tree_fell_received):
		nm.net_tree_fell_received.connect(_on_net_tree_fell_received)
	if nm.has_signal("net_wall_deployed_received") and not nm.net_wall_deployed_received.is_connected(_on_net_wall_deployed_received):
		nm.net_wall_deployed_received.connect(_on_net_wall_deployed_received)
	if nm.has_signal("net_destruction_replay_received") and not nm.net_destruction_replay_received.is_connected(_on_net_destruction_replay_received):
		nm.net_destruction_replay_received.connect(_on_net_destruction_replay_received)


func _disconnect_network_signals() -> void:
	if not _net_signals_connected:
		return
	_net_signals_connected = false
	var nm := _net()
	if nm == null:
		return
	if nm.has_signal("net_block_chip_received") and nm.net_block_chip_received.is_connected(_on_net_block_chip_received):
		nm.net_block_chip_received.disconnect(_on_net_block_chip_received)
	if nm.has_signal("net_explosion_received") and nm.net_explosion_received.is_connected(_on_net_explosion_received):
		nm.net_explosion_received.disconnect(_on_net_explosion_received)
	if nm.has_signal("net_wing_collapse_received") and nm.net_wing_collapse_received.is_connected(_on_net_wing_collapse_received):
		nm.net_wing_collapse_received.disconnect(_on_net_wing_collapse_received)
	if nm.has_signal("net_tree_fell_received") and nm.net_tree_fell_received.is_connected(_on_net_tree_fell_received):
		nm.net_tree_fell_received.disconnect(_on_net_tree_fell_received)
	if nm.has_signal("net_wall_deployed_received") and nm.net_wall_deployed_received.is_connected(_on_net_wall_deployed_received):
		nm.net_wall_deployed_received.disconnect(_on_net_wall_deployed_received)
	if nm.has_signal("net_destruction_replay_received") and nm.net_destruction_replay_received.is_connected(_on_net_destruction_replay_received):
		nm.net_destruction_replay_received.disconnect(_on_net_destruction_replay_received)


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
	destruction_system.destructible_ground = destructible_ground

	# 2. Destructible Real Branching USTC Trees (wired directly to DestructionSystem!)
	tree_manager = TreeManagerScript.new()
	add_child(tree_manager)
	destruction_system.tree_manager = tree_manager

	# 3. Hero #4 — Guo Moruo Plaza, 1958 Café, Streetscape & Dense 360° Physical USTC Campus
	plaza_and_campus = PlazaAndCampusScript.new()
	plaza_and_campus.set_rich_lawn_material(destructible_ground.get_rich_lawn_material())
	plaza_and_campus.set_destructible_ground(destructible_ground)
	add_child(plaza_and_campus)
	plaza_and_campus.build(destruction_system)

	# 4. Hero #1 — 第一教学楼 (一教 201#)
	first_teaching = FirstTeachingScript.new()
	first_teaching.set_rich_lawn_material(destructible_ground.get_rich_lawn_material())
	first_teaching.set_destructible_ground(destructible_ground)
	add_child(first_teaching)
	first_teaching.build(destruction_system)

	# 5. Hero #2 — 东区老图书馆 (4F 15-Arch) + 东区图书馆新馆 (6F Crown)
	library_complex = LibraryComplexScript.new()
	library_complex.set_destructible_ground(destructible_ground)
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

	# 6C. Calibrate static architectural PBR relief & highlights (zero Autoload edit -> keeps lightweight delta updates!)
	_calibrate_architectural_lighting_materials()

	# 7. Multi-Story Connected 3D Campus NavGraph
	campus_nav = CampusNavScript.new()
	nav_graph = campus_nav.build_graph()

	# 8. Interactive Campus Props (Energy Canisters + Updraft Vents) & Living Summer Ambience
	interactive_props_manager = InteractivePropsManagerScript.new()
	add_child(interactive_props_manager)
	interactive_props_manager.setup(self, destruction_system)

	campus_ambience = CampusAmbienceScript.new()
	add_child(campus_ambience)
	campus_ambience.setup(self)


func _calibrate_architectural_lighting_materials() -> void:
	var al := get_node_or_null("/root/AssetLibrary")
	if al == null or not al.has_method("get_material"):
		return
	var specs: Dictionary = {
		"red_brick": {"albedo": Color(0.84, 0.61, 0.52, 1.0), "rough": 0.90, "norm": 1.85, "ao": 0.78},
		"red_brick_alt": {"albedo": Color(0.81, 0.58, 0.49, 1.0), "rough": 0.88, "norm": 1.75, "ao": 0.75},
		"concrete": {"albedo": Color(0.76, 0.77, 0.79, 1.0), "rough": 0.88, "norm": 1.28, "ao": 0.72},
		"mullion_white": {"albedo": Color(0.82, 0.82, 0.80, 1.0), "rough": 0.54},
		"plaster_cream": {"albedo": Color(0.86, 0.84, 0.79, 1.0), "rough": 0.86, "norm": 0.85},
		"plaster_sage": {"albedo": Color(0.70, 0.78, 0.70, 1.0), "rough": 0.84, "norm": 0.75},
		"granite_plaza": {"albedo": Color(0.80, 0.79, 0.76, 1.0), "rough": 0.72, "norm": 1.05, "ao": 0.65},
		"terrazzo": {"albedo": Color(0.78, 0.78, 0.76, 1.0), "rough": 0.44, "norm": 0.52},
		"glass_window": {"albedo": Color(0.06, 0.13, 0.22, 0.74), "rough": 0.04, "metal": 0.42},
	}
	for k in specs.keys():
		var m: Variant = al.call("get_material", str(k))
		if m is StandardMaterial3D:
			var sm := m as StandardMaterial3D
			var cfg: Dictionary = specs[k] as Dictionary
			if cfg.has("albedo"):
				sm.albedo_color = cfg["albedo"] as Color
			if cfg.has("rough"):
				sm.roughness = float(cfg["rough"])
			if cfg.has("metal"):
				sm.metallic = float(cfg["metal"])
			if cfg.has("norm") and sm.normal_enabled:
				sm.normal_scale = float(cfg["norm"])
			if cfg.has("ao") and sm.ao_enabled:
				sm.ao_light_affect = float(cfg["ao"])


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

	# 4B. 少年班学院 (X[+86.0..+105.5], Z[+49.5..+99.5]) — Authentic Enterable 5F Hero Building!
	if pos.x >= 86.0 and pos.x <= 105.5 and pos.z >= 49.5 and pos.z <= 99.5:
		if pos.y >= 19.0:
			return "少年班学院 · 屋顶"
		var sgy_fl: int = clampi(int(floor((pos.y - 0.2) / 3.85)) + 1, 1, 5)
		return "少年班学院 %dF" % sgy_fl

	# 5. Corridor Approach Landmarks (老北门, 眼镜湖, 一鉴亭, 东区西大门, 中直路) & Edge Buildings!
	if pos.z <= -225.0:
		return "东区老北门 · 紫藤拱门"
	if pos.z <= -90.0:
		if pos.x >= 12.0 and pos.z <= -122.0:
			return "眼镜湖 · 一鉴亭"
		return "樱花大道 · 玉泉北路"
	if pos.x <= -192.0:
		return "东区西大门 · 金寨路正门"
	if pos.x <= -82.0 and pos.z >= 26.0 and pos.z <= 62.0:
		if pos.x <= -175.0:
			return "I ❤ 科大 · 中直路"
		return "中直路 · 梧桐大道"
	if pos.x >= 82.0 and pos.x <= 116.0 and pos.z >= 48.0 and pos.z <= 100.0:
		return "少年班学院"
	if pos.x >= 116.0 and pos.x <= 172.0 and pos.z >= 50.0 and pos.z <= 112.0:
		return "第二教学楼"
	if pos.x >= 96.0 and pos.x <= 176.0 and pos.z >= 140.0:
		return "东区学生食堂"
	if pos.x <= -82.0 and pos.z >= -115.0 and pos.z <= -20.0:
		return "西侧配套楼 / 校车队"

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
	var def_spawns: Array[Vector3] = GameConfigScript.SPAWN_POINTS_DEFENDERS.duplicate()
	# Balanced corridor approach spawns centered on 樱花大道 / 老北门 road (X=-0.35) & 中直路 (Z=44.2)
	def_spawns.append(Vector3(-0.35, 0.25, -118.0))
	def_spawns.append(Vector3(-0.35, 0.25, -192.0))

	var raid_spawns: Array[Vector3] = GameConfigScript.SPAWN_POINTS_RAIDERS.duplicate()
	raid_spawns.append(Vector3(-135.0, 0.25, 44.2))
	raid_spawns.append(Vector3(-176.0, 0.25, 43.2))

	var key := team.to_lower()
	if key == "blue" or key == "defenders" or key == "0":
		return def_spawns
	if key == "red" or key == "raiders" or key == "1":
		return raid_spawns

	var combined: Array[Vector3] = []
	for p in def_spawns:
		combined.append(p)
	for p in raid_spawns:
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
		"physical_trees": tree_manager.get_physical_tree_count() if (tree_manager != null and tree_manager.has_method("get_physical_tree_count")) else 0,
		"nav_nodes": nav_graph.size(),
		"grapple_nodes": campus_nav.get_grapple_nodes().size() if campus_nav != null else 0,
		"nav_connected": campus_nav.is_fully_connected() if campus_nav != null else false,
		"minimap_landmarks": get_minimap_landmarks().size(),
	}


# ---------------------------------------------------------------------------
# Multiplayer Deterministic Destruction & Late-Join Silent Replay Handlers
# ---------------------------------------------------------------------------
func _on_net_block_chip_received(
	panel_id: String,
	col: int,
	row: int,
	hit_pos: Vector3,
	hit_dir: Vector3,
	attacker_id: String,
	attacker_name: String,
	source: String
) -> void:
	if is_instance_valid(destruction_system):
		destruction_system.apply_network_block_chip(panel_id, col, row, hit_pos, hit_dir, attacker_id, attacker_name, source, false)


func _on_net_explosion_received(
	center: Vector3,
	radius: float,
	structural_dmg: float,
	attacker_id: String,
	attacker_name: String,
	rng_seed: int
) -> void:
	apply_network_explosion(center, radius, structural_dmg, attacker_id, attacker_name, rng_seed, false)


func _on_net_wing_collapse_received(
	wing_id: String,
	collapse_dir: Vector3,
	attacker_id: String,
	attacker_name: String,
	rng_seed: int
) -> void:
	if is_instance_valid(destruction_system):
		destruction_system.apply_network_wing_collapse(wing_id, collapse_dir, attacker_id, attacker_name, rng_seed, false)


func _on_net_tree_fell_received(
	tree_id: String,
	hit_dir: Vector3,
	attacker_id: String,
	attacker_name: String
) -> void:
	if is_instance_valid(tree_manager):
		tree_manager.apply_network_tree_fell(tree_id, hit_dir, attacker_id, attacker_name, false)


func _on_net_wall_deployed_received(
	wall_id: String,
	center: Vector3,
	yaw_rad: float,
	owner_id: String,
	owner_name: String,
	pitch_rad: float = 0.0
) -> void:
	if is_instance_valid(destruction_system) and destruction_system.has_method("deploy_player_wall"):
		destruction_system.deploy_player_wall(wall_id, center, yaw_rad, owner_id, owner_name, true, pitch_rad)


func _on_net_destruction_replay_received(events: Array) -> void:
	apply_network_replay_events(events)


func get_interactive_props_manager() -> InteractivePropsManagerScript:
	return interactive_props_manager


func get_campus_ambience() -> CampusAmbienceScript:
	return campus_ambience


func is_point_indoors(pos: Vector3) -> bool:
	if pos.y < 0.1:
		return false
	# 1. 第一教学楼 201# (Main Spine, Central Portico, West Wing/Pavilion, East Wing/Pavilion; Roof at Y=16.45m)
	if pos.y < 16.1:
		if pos.x >= -61.2 and pos.x <= 62.1 and pos.z >= -77.6 and pos.z <= -59.2:
			return true
		if pos.x >= -15.8 and pos.x <= 16.4 and pos.z >= -59.2 and pos.z <= -54.6:
			return true
		if pos.x >= -61.2 and pos.x <= -47.9 and pos.z >= -59.2 and pos.z <= -36.0:
			return true
		if pos.x >= -61.2 and pos.x <= -41.0 and pos.z >= -36.0 and pos.z <= -23.8:
			return true
		if pos.x >= 49.2 and pos.x <= 62.1 and pos.z >= -59.2 and pos.z <= -34.8:
			return true
		if pos.x >= 42.5 and pos.x <= 62.1 and pos.z >= -34.8 and pos.z <= -22.7:
			return true
	# 2. 少年班学院 204# (5F Main Volume + Projecting West Glass Atrium; Roof at Y=19.70m)
	if pos.y < 19.35:
		if pos.x >= 88.6 and pos.x <= 104.7 and pos.z >= 50.0 and pos.z <= 98.8:
			return true
		if pos.x >= 86.7 and pos.x <= 88.6 and pos.z >= 68.3 and pos.z <= 77.7:
			return true
	# 3. 东区老图书馆 (4F Central Hall + 4F Clerestory Gallery + 3F West/East Wings)
	if pos.y < 15.5:
		if pos.x >= -14.8 and pos.x <= 19.0 and pos.z >= 126.2 and pos.z <= 150.4:
			return true
		if pos.y < 11.7:
			if pos.x >= -55.6 and pos.x <= -14.8 and pos.z >= 119.7 and pos.z <= 145.4:
				return true
			if pos.x >= 19.0 and pos.x <= 61.3 and pos.z >= 119.7 and pos.z <= 145.4:
				return true
		elif pos.z >= 127.8 and pos.z <= 145.4:
			if (pos.x >= -28.0 and pos.x <= -14.8) or (pos.x >= 19.0 and pos.x <= 32.2):
				return true
	# 4. 水上报告厅 (West Auditorium Hall Y[1.0..11.15) + East Lobby Y[0.8..9.2))
	if pos.x >= 88.4 and pos.x <= 106.4 and pos.z >= 12.4 and pos.z <= 30.8 and pos.y >= 1.0 and pos.y < 11.15:
		return true
	if pos.x >= 106.4 and pos.x <= 120.6 and pos.z >= 7.5 and pos.z <= 36.1 and pos.y >= 0.8 and pos.y < 9.2:
		return true
	# 5. USTC 1958 咖啡馆 (Interior X[-54.0..-34.9], Z[-1.7..+8.4], Roof at Y=4.65m)
	if pos.x >= -54.0 and pos.x <= -34.9 and pos.z >= -1.7 and pos.z <= 8.4 and pos.y < 4.35:
		return true
	return false


func apply_network_explosion(
	center: Vector3,
	radius: float,
	structural_dmg: float,
	attacker_id: String = "",
	attacker_name: String = "",
	rng_seed: int = 0,
	silent_replay: bool = false
) -> Dictionary:
	if not is_instance_valid(destruction_system):
		return {}
	if not silent_replay and is_instance_valid(interactive_props_manager):
		interactive_props_manager.on_explosion_at(center, radius, attacker_id, attacker_name)
	return destruction_system.apply_network_explosion(center, radius, structural_dmg, attacker_id, attacker_name, rng_seed, silent_replay)


## Replays a Host _destruction_log batch ("chip", "explosion", "collapse", "tree") silently
## so late-joining clients catch up 100% of broken bricks, ground craters, fallen trees,
## and collapsed building wings with ZERO debris spam or audio bursts (~30ms)!
func apply_network_replay_events(events: Array) -> int:
	if events.is_empty():
		return 0
	var applied: int = 0
	for raw_evt in events:
		if not (raw_evt is Dictionary):
			continue
		var evt: Dictionary = raw_evt as Dictionary
		var etype: String = str(evt.get("type", ""))
		match etype:
			"chip":
				if is_instance_valid(destruction_system):
					destruction_system.apply_network_block_chip(
						str(evt.get("panel_id", "")),
						int(evt.get("col", 0)),
						int(evt.get("row", 0)),
						evt.get("hit_pos", Vector3.ZERO) as Vector3,
						evt.get("hit_dir", Vector3.FORWARD) as Vector3,
						str(evt.get("attacker_id", "")),
						str(evt.get("attacker_name", "")),
						str(evt.get("source", "weapon")),
						true
					)
					applied += 1
			"explosion":
				if is_instance_valid(destruction_system):
					destruction_system.apply_network_explosion(
						evt.get("center", Vector3.ZERO) as Vector3,
						float(evt.get("radius", 3.8)),
						float(evt.get("structural_dmg", 135.0)),
						str(evt.get("attacker_id", "")),
						str(evt.get("attacker_name", "")),
						int(evt.get("rng_seed", 0)),
						true
					)
					applied += 1
			"collapse":
				if is_instance_valid(destruction_system):
					destruction_system.apply_network_wing_collapse(
						str(evt.get("wing_id", "")),
						evt.get("collapse_dir", Vector3.ZERO) as Vector3,
						str(evt.get("attacker_id", "")),
						str(evt.get("attacker_name", "")),
						int(evt.get("rng_seed", 0)),
						true
					)
					applied += 1
			"tree":
				if is_instance_valid(tree_manager):
					tree_manager.apply_network_tree_fell(
						str(evt.get("tree_id", "")),
						evt.get("hit_dir", Vector3.RIGHT) as Vector3,
						str(evt.get("attacker_id", "")),
						str(evt.get("attacker_name", "")),
						true
					)
					applied += 1
			"deploy_wall":
				if is_instance_valid(destruction_system) and destruction_system.has_method("deploy_player_wall"):
					destruction_system.deploy_player_wall(
						str(evt.get("wall_id", "")),
						evt.get("center", Vector3.ZERO) as Vector3,
						float(evt.get("yaw_rad", 0.0)),
						str(evt.get("owner_id", "")),
						str(evt.get("owner_name", "")),
						true,
						float(evt.get("pitch_rad", 0.0))
					)
					applied += 1

	# Flush all rebuilt Jolt panel strip colliders & carved ground tile colliders immediately!
	if is_instance_valid(destruction_system):
		destruction_system.flush_dirty_colliders_now()
	if is_instance_valid(destructible_ground):
		destructible_ground.flush_dirty_tiles_now()
	return applied


func reset_world() -> void:
	if destruction_system != null:
		destruction_system.reset()
	if destructible_ground != null:
		destructible_ground.reset()
	if tree_manager != null:
		tree_manager.reset()
	if is_instance_valid(interactive_props_manager):
		interactive_props_manager.reset_all()

class_name CampusNav
extends RefCounted
## Multi-Story Connected Bidirectional 3D Navigation Graph for USTC East Campus
## Produces Array[Dictionary] directly matching BotNav contract:
##   { id: int, pos: Vector3, floor: int, building: String, kind: String, neighbors: Array[int], grapple_point: bool, wing: String }
## Covers: Guo Moruo Plaza, Campus Roads, 一教 (1F-4F + Roof), 老图书馆 (1F-4F + 3F Wing Roofs + 4F Roof),
##         水上报告厅 (Bridges + Colonnade + Foyer + Auditorium + Roofs), 少年班学院 (1F-5F + Roof), and USTC 1958 Café (+ Roof)!

## Exact world-space AABBs for all 12 collapsible structural wings across the campus.
## Used by BotNav to disable elevated (pos.y > 2.0) nav nodes when a wing collapses.
const WING_COLLAPSE_AABBS: Dictionary = {
	"yj_west_pavilion": AABB(Vector3(-61.9, -0.5, -36.5), Vector3(21.6, 19.5, 13.4)),
	"yj_east_pavilion": AABB(Vector3(41.8, -0.5, -35.3), Vector3(20.9, 19.5, 13.3)),
	"yj_west_wing": AABB(Vector3(-61.9, -0.5, -59.5), Vector3(14.7, 19.5, 24.0)),
	"yj_east_wing": AABB(Vector3(48.5, -0.5, -59.5), Vector3(14.3, 19.5, 25.2)),
	"yj_center_portico": AABB(Vector3(-16.5, -0.5, -59.5), Vector3(33.6, 19.5, 5.6)),
	"lib_west_wing": AABB(Vector3(-56.3, -0.5, 119.0), Vector3(41.8, 17.5, 27.0)),
	"lib_east_wing": AABB(Vector3(18.7, -0.5, 119.0), Vector3(43.3, 17.5, 27.0)),
	"lib_center_hall": AABB(Vector3(-15.5, -0.5, 125.5), Vector3(35.2, 18.5, 25.5)),
	"sgy_north_wing": AABB(Vector3(88.0, -0.5, 49.4), Vector3(17.3, 22.5, 19.3)),
	"sgy_south_wing": AABB(Vector3(88.0, -0.5, 80.7), Vector3(17.3, 22.5, 18.7)),
	"h2o_cantilever": AABB(Vector3(87.55, -0.5, 11.5), Vector3(19.6, 14.0, 20.2)),
	"cafe_1958": AABB(Vector3(-54.7, -0.5, -2.4), Vector3(20.5, 7.0, 11.5)),
}

var nodes: Array[Dictionary] = []
var _id_by_tag: Dictionary = {}


static func get_wing_collapse_aabb(wing_id: String) -> AABB:
	if WING_COLLAPSE_AABBS.has(wing_id):
		return WING_COLLAPSE_AABBS[wing_id] as AABB
	return AABB()


static func resolve_elevated_wing_id(pos: Vector3) -> String:
	if pos.y <= 2.0:
		return ""
	for wid in WING_COLLAPSE_AABBS.keys():
		var box: AABB = WING_COLLAPSE_AABBS[wid] as AABB
		if box.has_point(pos):
			return str(wid)
	return ""


func build_graph() -> Array[Dictionary]:
	nodes.clear()
	_id_by_tag.clear()

	_build_plaza_and_road_nodes()
	_build_cafe_1958_nodes()
	_build_first_teaching_nodes()
	_build_old_library_nodes()
	_build_h2o_auditorium_nodes()
	_build_sgy_building_nodes()
	_build_corridor_approach_nodes()
	_connect_cross_zone_links()
	_ensure_bidirectional()
	return nodes


func _add(
	tag: String,
	pos: Vector3,
	floor_idx: int,
	building: String,
	kind: String,
	grapple_point: bool = false,
	wing_id: String = ""
) -> int:
	var id: int = nodes.size()
	var neighbors: Array[int] = []
	var resolved_wing: String = wing_id if wing_id != "" else resolve_elevated_wing_id(pos)
	nodes.append({
		"id": id,
		"tag": tag,
		"pos": pos,
		"floor": floor_idx,
		"building": building,
		"kind": kind,
		"neighbors": neighbors,
		"grapple_point": grapple_point,
		"wing": resolved_wing,
	})
	_id_by_tag[tag] = id
	return id


func _link(tag_a: String, tag_b: String) -> void:
	if not _id_by_tag.has(tag_a) or not _id_by_tag.has(tag_b):
		return
	var a: int = int(_id_by_tag[tag_a])
	var b: int = int(_id_by_tag[tag_b])
	if a == b:
		return
	var na: Array[int] = nodes[a]["neighbors"]
	var nb: Array[int] = nodes[b]["neighbors"]
	if not na.has(b):
		na.append(b)
	if not nb.has(a):
		nb.append(a)


func _chain(tags: Array[String]) -> void:
	for i in range(tags.size() - 1):
		_link(tags[i], tags[i + 1])


# ---------------------------------------------------------------------------
# 1. Guo Moruo Plaza & Campus Roads (Ground Floor)
# ---------------------------------------------------------------------------
func _build_plaza_and_road_nodes() -> void:
	# 勤奋路 (Z = -11.5) E-W arterial spine
	_add("qf_w2", Vector3(-62.0, 0.1, -11.5), 0, "roads", "road")
	_add("qf_w1", Vector3(-37.7, 0.1, -11.5), 0, "roads", "road")
	_add("qf_c", Vector3(0.0, 0.1, -11.5), 0, "roads", "road")
	_add("qf_e1", Vector3(38.8, 0.1, -11.5), 0, "roads", "road")
	_add("qf_e2", Vector3(75.3, 0.1, -11.5), 0, "roads", "road")
	_chain(["qf_w2", "qf_w1", "qf_c", "qf_e1", "qf_e2"])

	# Central Guo Moruo Plaza West & East ceremonial flanks (Z = 0..86)
	_add("plaza_nw", Vector3(-11.0, 0.1, 2.0), 0, "plaza", "plaza")
	_add("plaza_ne", Vector3(11.5, 0.1, 2.0), 0, "plaza", "plaza")
	_add("plaza_mw1", Vector3(-10.0, 0.1, 18.0), 0, "plaza", "plaza")
	_add("plaza_me1", Vector3(10.5, 0.1, 18.0), 0, "plaza", "plaza")
	_add("plaza_c_mid", Vector3(0.0, 0.1, 33.5), 0, "plaza", "plaza")
	_add("plaza_mw2", Vector3(-10.0, 0.1, 48.0), 0, "plaza", "plaza")
	_add("plaza_me2", Vector3(10.5, 0.1, 48.0), 0, "plaza", "plaza")
	_add("plaza_c_s", Vector3(0.0, 0.1, 61.2), 0, "plaza", "plaza")
	_add("plaza_sw", Vector3(-11.0, 0.1, 78.0), 0, "plaza", "plaza")
	_add("plaza_se", Vector3(11.5, 0.1, 78.0), 0, "plaza", "plaza")
	_add("flagpole_top", Vector3(0.4, 1.55, 83.0), 0, "plaza", "cover")

	_chain(["qf_c", "plaza_nw", "plaza_mw1", "plaza_c_mid", "plaza_mw2", "plaza_c_s", "plaza_sw"])
	_chain(["qf_c", "plaza_ne", "plaza_me1", "plaza_c_mid", "plaza_me2", "plaza_c_s", "plaza_se"])
	_link("plaza_nw", "plaza_ne")
	_link("plaza_mw1", "plaza_me1")
	_link("plaza_mw2", "plaza_me2")
	_link("plaza_sw", "flagpole_top")
	_link("plaza_se", "flagpole_top")

	# West & East Lawn Walkways (X = -28 & X = +34) + E-W Spurs (Z = 14, 31, 65)
	_add("walk_w1", Vector3(-28.0, 0.1, 14.0), 0, "plaza", "plaza")
	_add("walk_w2", Vector3(-28.0, 0.1, 31.0), 0, "plaza", "plaza")
	_add("walk_w3", Vector3(-28.0, 0.1, 65.0), 0, "plaza", "plaza")
	_chain(["qf_w1", "walk_w1", "walk_w2", "walk_w3"])
	_link("walk_w1", "plaza_mw1")
	_link("walk_w2", "plaza_c_mid")
	_link("walk_w3", "plaza_sw")

	_add("walk_e1", Vector3(34.0, 0.1, 14.0), 0, "plaza", "plaza")
	_add("walk_e2", Vector3(34.0, 0.1, 31.0), 0, "plaza", "plaza")
	_add("walk_e3", Vector3(34.0, 0.1, 65.0), 0, "plaza", "plaza")
	_chain(["qf_e1", "walk_e1", "walk_e2", "walk_e3"])
	_link("walk_e1", "plaza_me1")
	_link("walk_e2", "plaza_c_mid")
	_link("walk_e3", "plaza_se")

	# 校风纪念碑 & Scientist Bust flanks
	_add("motto_stele", Vector3(51.9, 0.1, 14.5), 0, "plaza", "cover")
	_link("walk_e1", "motto_stele")
	_add("bust_hua", Vector3(-56.0, 0.1, 31.0), 0, "plaza", "cover")
	_add("bust_guo", Vector3(-56.0, 0.1, 65.0), 0, "plaza", "cover")
	_add("bust_qian", Vector3(54.0, 0.1, 65.0), 0, "plaza", "cover")
	_link("walk_w2", "bust_hua")
	_link("walk_w3", "bust_guo")
	_link("walk_e3", "bust_qian")

	# 天使路 (X = +75.3) N-S spine connecting 勤奋路, 水上报告厅 bridges, and 红专路
	_add("ts_1", Vector3(75.3, 0.1, 14.8), 0, "roads", "road")
	_add("ts_2", Vector3(75.3, 0.1, 32.0), 0, "roads", "road")
	_add("ts_3", Vector3(75.3, 0.1, 65.0), 0, "roads", "road")
	_add("ts_4", Vector3(75.3, 0.1, 93.0), 0, "roads", "road")
	_chain(["qf_e2", "ts_1", "ts_2", "ts_3", "ts_4"])
	_link("motto_stele", "ts_1")
	_link("walk_e2", "ts_2")
	_link("bust_qian", "ts_3")

	# 郭沫若路 (X = -71.5) West flank walkway
	_add("gmr_1", Vector3(-71.5, 0.1, 31.0), 0, "roads", "road")
	_add("gmr_2", Vector3(-71.5, 0.1, 65.0), 0, "roads", "road")
	_add("gmr_3", Vector3(-71.5, 0.1, 93.0), 0, "roads", "road")
	_chain(["qf_w2", "gmr_1", "gmr_2", "gmr_3"])
	_link("gmr_1", "bust_hua")
	_link("gmr_2", "bust_guo")

	# 红专路 (Z = +93.0) E-W avenue facing 老图书馆
	_add("hz_w", Vector3(-34.0, 0.1, 93.0), 0, "roads", "road")
	_add("hz_c", Vector3(0.5, 0.1, 93.0), 0, "roads", "road")
	_add("hz_e", Vector3(36.0, 0.1, 93.0), 0, "roads", "road")
	_chain(["gmr_3", "hz_w", "hz_c", "hz_e", "ts_4"])
	_link("walk_w3", "hz_w")
	_link("plaza_sw", "hz_c")
	_link("plaza_se", "hz_c")
	_link("walk_e3", "hz_e")


# ---------------------------------------------------------------------------
# 2. USTC 1958 东区咖啡馆 (Enterable Destructible Café + Wooden Bistro Deck + Rooftop Grapple)
# ---------------------------------------------------------------------------
func _build_cafe_1958_nodes() -> void:
	_add("cafe_patio", Vector3(-31.5, 0.12, 3.3), 0, "cafe_1958", "cover")
	_add("cafe_interior_e", Vector3(-39.5, 0.35, 3.8), 0, "cafe_1958", "room")
	_add("cafe_interior_w", Vector3(-48.5, 0.35, 3.8), 0, "cafe_1958", "room")
	_add("cafe_in_e", Vector3(-39.0, 0.30, 10.6), 0, "cafe_1958", "cover")
	_add("cafe_in_w", Vector3(-49.5, 0.30, 10.6), 0, "cafe_1958", "cover")
	_add("cafe_south", Vector3(-44.45, 0.30, 11.4), 0, "cafe_1958", "cover")
	_add("cafe_roof", Vector3(-44.45, 4.78, 3.35), 1, "cafe_1958", "roof", true)
	_chain(["walk_w1", "cafe_patio", "cafe_interior_e", "cafe_interior_w"])
	_link("cafe_interior_e", "cafe_south")
	_link("cafe_interior_w", "cafe_south")
	_link("cafe_patio", "cafe_in_e")
	_link("cafe_in_e", "cafe_south")
	_link("cafe_in_w", "cafe_south")
	_link("cafe_south", "walk_w1")
	_link("cafe_patio", "qf_w1")
	_link("cafe_patio", "cafe_roof")


# ---------------------------------------------------------------------------
# 3. Hero #1 — 第一教学楼 (一教 201#): Forecourt + 1F-4F + Flat Roof (Y=16.55m)!
# ---------------------------------------------------------------------------
func _build_first_teaching_nodes() -> void:
	# Forecourt
	_add("yj_fc_w", Vector3(-37.7, 0.1, -30.0), 0, "first_teaching", "plaza")
	_add("yj_fc_c", Vector3(0.0, 0.1, -36.0), 0, "first_teaching", "plaza")
	_add("yj_fc_e", Vector3(38.8, 0.1, -30.0), 0, "first_teaching", "plaza")
	_add("yj_portico", Vector3(0.0, 0.50, -52.0), 0, "first_teaching", "plaza")
	_link("qf_w1", "yj_fc_w")
	_link("qf_c", "yj_fc_c")
	_link("qf_e1", "yj_fc_e")
	_link("yj_fc_w", "yj_fc_c")
	_link("yj_fc_c", "yj_fc_e")
	_link("yj_fc_c", "yj_portico")

	# Multi-story 1F..4F corridor, wings, classrooms & stair cores!
	for f in range(4):
		var fy: float = 0.52 + float(f) * 4.0
		var pfx: String = "yj_f%d" % (f + 1)
		_add("%s_lobby" % pfx, Vector3(0.0, fy, -61.0), f, "first_teaching", "corridor")
		_add("%s_cor_c" % pfx, Vector3(0.0, fy, -68.0), f, "first_teaching", "corridor")
		_add("%s_cor_w1" % pfx, Vector3(-20.0, fy, -68.0), f, "first_teaching", "corridor")
		_add("%s_cor_w2" % pfx, Vector3(-42.0, fy, -68.0), f, "first_teaching", "corridor")
		_add("%s_cor_e1" % pfx, Vector3(20.0, fy, -68.0), f, "first_teaching", "corridor")
		_add("%s_cor_e2" % pfx, Vector3(42.0, fy, -68.0), f, "first_teaching", "corridor")
		_add("%s_wing_w1" % pfx, Vector3(-54.5, fy, -52.0), f, "first_teaching", "corridor")
		_add("%s_wing_w2" % pfx, Vector3(-51.0, fy, -30.0), f, "first_teaching", "room")
		_add("%s_wing_e1" % pfx, Vector3(55.5, fy, -52.0), f, "first_teaching", "corridor")
		_add("%s_wing_e2" % pfx, Vector3(52.0, fy, -29.0), f, "first_teaching", "room")
		_add("%s_room_w" % pfx, Vector3(-12.0, fy, -62.5), f, "first_teaching", "room")
		_add("%s_room_e" % pfx, Vector3(12.0, fy, -62.5), f, "first_teaching", "room")
		# Stair landings (West & East cores)
		_add("%s_stw_b" % pfx, Vector3(-22.2, fy, -71.8), f, "first_teaching", "stair")
		_add("%s_ste_b" % pfx, Vector3(28.5, fy, -71.8), f, "first_teaching", "stair")

		_chain(["%s_wing_w2" % pfx, "%s_wing_w1" % pfx, "%s_cor_w2" % pfx, "%s_cor_w1" % pfx, "%s_cor_c" % pfx, "%s_cor_e1" % pfx, "%s_cor_e2" % pfx, "%s_wing_e1" % pfx, "%s_wing_e2" % pfx])
		_link("%s_cor_c" % pfx, "%s_lobby" % pfx)
		_link("%s_lobby" % pfx, "%s_room_w" % pfx)
		_link("%s_lobby" % pfx, "%s_room_e" % pfx)
		_link("%s_cor_w1" % pfx, "%s_stw_b" % pfx)
		_link("%s_cor_e1" % pfx, "%s_ste_b" % pfx)

		if f > 0:
			var prev: String = "yj_f%d" % f
			_link("%s_stw_b" % prev, "%s_stw_b" % pfx)
			_link("%s_ste_b" % prev, "%s_ste_b" % pfx)

	# 1F entrances to forecourt
	_link("yj_portico", "yj_f1_lobby")
	_link("yj_fc_w", "yj_f1_wing_w1")
	_link("yj_fc_w", "yj_f1_wing_w2")
	_link("yj_fc_e", "yj_f1_wing_e1")
	_link("yj_fc_e", "yj_f1_wing_e2")

	# 一教 Flat Roof (Y = 16.55m) — Prime Grapple Sniper Vantage Overlooking Entire Campus!
	var ry: float = 16.55
	_add("yj_roof_w_stair", Vector3(-25.5, ry, -68.5), 4, "first_teaching", "roof", true)
	_add("yj_roof_c", Vector3(0.0, ry, -56.5), 4, "first_teaching", "roof", true)
	_add("yj_roof_e_stair", Vector3(25.5, ry, -68.5), 4, "first_teaching", "roof", true)
	_add("yj_roof_wing_w", Vector3(-51.0, ry, -26.5), 4, "first_teaching", "roof", true)
	_add("yj_roof_wing_e", Vector3(52.0, ry, -25.5), 4, "first_teaching", "roof", true)
	_chain(["yj_roof_wing_w", "yj_roof_w_stair", "yj_roof_c", "yj_roof_e_stair", "yj_roof_wing_e"])
	_link("yj_f4_stw_b", "yj_roof_w_stair")
	_link("yj_f4_ste_b", "yj_roof_e_stair")


# ---------------------------------------------------------------------------
# 4. Hero #2 — 东区老图书馆 (1F-4F + 3F Wing Roofs + 4F Roof!)
# ---------------------------------------------------------------------------
func _build_old_library_nodes() -> void:
	_add("lib_plaza_c", Vector3(0.5, 0.1, 106.0), 0, "old_library", "plaza")
	_add("lib_plaza_w", Vector3(-24.0, 0.1, 108.0), 0, "old_library", "plaza")
	_add("lib_plaza_e", Vector3(25.0, 0.1, 108.0), 0, "old_library", "plaza")
	_add("lib_entry", Vector3(0.5, 0.52, 125.0), 0, "old_library", "plaza")
	_link("hz_c", "lib_plaza_c")
	_link("hz_w", "lib_plaza_w")
	_link("hz_e", "lib_plaza_e")
	_link("lib_plaza_w", "lib_plaza_c")
	_link("lib_plaza_c", "lib_plaza_e")
	_link("lib_plaza_c", "lib_entry")

	for f in range(4):
		var fy: float = 0.52 + float(f) * 3.85
		var pfx: String = "lib_f%d" % (f + 1)
		_add("%s_atrium" % pfx, Vector3(0.5, fy, 131.5), f, "old_library", "corridor")
		_add("%s_stair" % pfx, Vector3(1.0, fy, 139.5), f, "old_library", "stair")
		_link("%s_atrium" % pfx, "%s_stair" % pfx)

		if f < 3:
			_add("%s_west" % pfx, Vector3(-32.0, fy, 131.0), f, "old_library", "room")
			_add("%s_east" % pfx, Vector3(36.0, fy, 131.0), f, "old_library", "room")
			_link("%s_atrium" % pfx, "%s_west" % pfx)
			_link("%s_atrium" % pfx, "%s_east" % pfx)
		if f > 0:
			_link("lib_f%d_stair" % f, "%s_stair" % pfx)

	_link("lib_entry", "lib_f1_atrium")

	# 3F Wing Roofs (Y = 12.1m) & 4F Central Roof (Y = 15.95m) — Prime Rooftop Grapple Targets!
	_add("lib_roof_w", Vector3(-35.0, 12.1, 123.5), 3, "old_library", "roof", true)
	_add("lib_roof_e", Vector3(40.0, 12.1, 123.5), 3, "old_library", "roof", true)
	_add("lib_roof_c", Vector3(1.0, 15.95, 131.0), 4, "old_library", "roof", true)
	_link("lib_f4_stair", "lib_roof_c")
	_link("lib_f4_atrium", "lib_roof_w")
	_link("lib_f4_atrium", "lib_roof_e")
	_link("lib_roof_w", "lib_roof_c")
	_link("lib_roof_e", "lib_roof_c")


# ---------------------------------------------------------------------------
# 5. Hero #3 — 水上报告厅 (Bridges + Colonnade + Lobby + Auditorium + Roofs!)
# ---------------------------------------------------------------------------
func _build_h2o_auditorium_nodes() -> void:
	_add("h2o_bridge_n", Vector3(84.2, 0.32, 9.8), 0, "h2o_auditorium", "bridge")
	_add("h2o_bridge_s", Vector3(84.2, 0.32, 32.0), 0, "h2o_auditorium", "bridge")
	_add("h2o_deck_w", Vector3(90.5, 0.32, 22.0), 0, "h2o_auditorium", "plaza")
	_add("h2o_lobby_n", Vector3(109.5, 1.32, 9.8), 0, "h2o_auditorium", "corridor")
	_add("h2o_lobby_s", Vector3(109.5, 1.32, 32.0), 0, "h2o_auditorium", "corridor")
	_add("h2o_foyer", Vector3(111.5, 1.32, 22.0), 0, "h2o_auditorium", "corridor")
	_add("h2o_aud_stage", Vector3(93.5, 1.50, 21.6), 0, "h2o_auditorium", "room")
	_add("h2o_aud_seats", Vector3(101.0, 2.20, 21.6), 0, "h2o_auditorium", "room")
	_add("h2o_stair_mid", Vector3(117.0, 5.45, 10.5), 1, "h2o_auditorium", "stair")
	_add("h2o_roof_lobby", Vector3(112.0, 9.60, 22.0), 2, "h2o_auditorium", "roof", true)
	_add("h2o_roof_main", Vector3(96.5, 11.60, 21.6), 3, "h2o_auditorium", "roof", true)

	_link("ts_1", "h2o_bridge_n")
	_link("ts_2", "h2o_bridge_s")
	_link("h2o_bridge_n", "h2o_deck_w")
	_link("h2o_bridge_s", "h2o_deck_w")
	_link("h2o_bridge_n", "h2o_lobby_n")
	_link("h2o_bridge_s", "h2o_lobby_s")
	_chain(["h2o_lobby_n", "h2o_foyer", "h2o_lobby_s"])
	_link("h2o_foyer", "h2o_aud_seats")
	_link("h2o_aud_seats", "h2o_aud_stage")
	_chain(["h2o_foyer", "h2o_stair_mid", "h2o_roof_lobby", "h2o_roof_main"])


# ---------------------------------------------------------------------------
# 6. Hero #4 — 少年班学院 (Authentic 5F Two-Tone Building, X[+88.5..+104.8], Z[+49.9..+98.9], 1F-5F + 5F Roof!)
# ---------------------------------------------------------------------------
func _build_sgy_building_nodes() -> void:
	_add("sgy_entry", Vector3(77.8, 0.14, 73.0), 0, "sgy_building", "plaza")
	_add("dom_c_courtyard", Vector3(92.5, 0.10, 44.95), 0, "h2o_auditorium", "plaza")
	_add("sgy_breezeway", Vector3(95.0, 0.14, 65.7), 0, "sgy_building", "corridor")
	_add("sgy_f2_terrace", Vector3(85.8, 4.38, 73.0), 1, "sgy_building", "plaza")
	_link("ts_2", "dom_c_courtyard")
	_link("ts_3", "dom_c_courtyard")
	_link("h2o_bridge_s", "dom_c_courtyard")
	_link("dom_c_courtyard", "sgy_entry")
	_link("ts_3", "sgy_entry")
	_link("ts_4", "sgy_entry")
	_link("sgy_entry", "sgy_breezeway")
	_link("sgy_entry", "sgy_f2_terrace")

	for f in range(5):
		var fy: float = 0.52 + float(f) * 3.85
		var pfx: String = "sgy_f%d" % (f + 1)
		_add("%s_lobby" % pfx, Vector3(92.8, fy, 74.4), f, "sgy_building", "corridor")
		_add("%s_north" % pfx, Vector3(94.2, fy, 56.8), f, "sgy_building", "room")
		_add("%s_south" % pfx, Vector3(94.2, fy, 86.0), f, "sgy_building", "room")
		_add("%s_stair" % pfx, Vector3(97.2, fy, 74.4), f, "sgy_building", "stair")
		_link("%s_lobby" % pfx, "%s_north" % pfx)
		_link("%s_lobby" % pfx, "%s_south" % pfx)
		_link("%s_lobby" % pfx, "%s_stair" % pfx)
		if f > 0:
			_link("sgy_f%d_stair" % f, "%s_stair" % pfx)

	_link("sgy_breezeway", "sgy_f1_lobby")
	_link("sgy_breezeway", "sgy_f1_north")
	_link("sgy_f2_terrace", "sgy_f2_lobby")

	# 少年班学院 5F Flat Roof (Y = 19.80m) — Prime Eastern Grapple Vantage!
	var ry: float = 19.80
	_add("sgy_roof_n", Vector3(96.0, ry, 58.0), 5, "sgy_building", "roof", true)
	_add("sgy_roof_c", Vector3(94.2, ry, 74.4), 5, "sgy_building", "roof", true)
	_add("sgy_roof_s", Vector3(96.0, ry, 90.0), 5, "sgy_building", "roof", true)
	_chain(["sgy_roof_n", "sgy_roof_c", "sgy_roof_s"])
	_link("sgy_f5_stair", "sgy_roof_c")


# ---------------------------------------------------------------------------
# 7. High-Detail Summer Corridor Approaches:
#    - North Approach: 一教 North -> 樱花大道 -> 眼镜湖 -> 东区老北门!
#    - West Approach: 郭沫若路 -> 中直路 -> 3D I❤科大 -> 东区西大门!
# ---------------------------------------------------------------------------
func _build_corridor_approach_nodes() -> void:
	# North Approach (樱花大道 -> 眼镜湖 -> 老北门), linking cleanly around 一教 West/East flanks & North door!
	_add("yj_north_entry", Vector3(0.0, 0.25, -83.5), 0, "roads", "road")
	_add("yj_nw_flank", Vector3(-68.0, 0.1, -66.0), 0, "roads", "road")
	_add("yj_ne_flank", Vector3(72.0, 0.1, -66.0), 0, "roads", "road")
	_add("sakura_s", Vector3(-0.35, 0.1, -112.0), 0, "roads", "road")
	_add("sakura_mid", Vector3(-0.35, 0.1, -155.0), 0, "roads", "road")
	_add("glasses_lake_w", Vector3(18.0, 0.1, -156.0), 0, "plaza", "plaza")
	_add("sakura_n", Vector3(-0.35, 0.1, -196.0), 0, "roads", "road")
	_add("old_north_gate", Vector3(-0.35, 0.1, -230.0), 0, "plaza", "plaza")
	_chain(["yj_f1_cor_c", "yj_north_entry", "sakura_s", "sakura_mid", "sakura_n", "old_north_gate"])
	_link("sakura_mid", "glasses_lake_w")
	_link("qf_w2", "yj_nw_flank")
	_link("yj_nw_flank", "yj_north_entry")
	_link("qf_e2", "yj_ne_flank")
	_link("yj_ne_flank", "yj_north_entry")

	# West Approach (郭沫若路 -> 中直路 -> 3D I❤科大 -> 东区西大门! <=20m spacing prevents backtrack loops)
	_add("zhongzhi_e", Vector3(-92.0, 0.1, 44.2), 0, "roads", "road")
	_add("zhongzhi_e2", Vector3(-114.0, 0.1, 44.2), 0, "roads", "road")
	_add("zhongzhi_mid", Vector3(-135.0, 0.1, 44.2), 0, "roads", "road")
	_add("zhongzhi_w2", Vector3(-155.0, 0.1, 44.2), 0, "roads", "road")
	_add("zhongzhi_w", Vector3(-174.0, 0.1, 43.2), 0, "roads", "road")
	_add("ilove_ustc_pad", Vector3(-184.0, 0.1, 41.0), 0, "plaza", "cover")
	_add("west_gate_entry", Vector3(-194.0, 0.1, 29.0), 0, "plaza", "plaza")
	_chain(["gmr_1", "zhongzhi_e", "zhongzhi_e2", "zhongzhi_mid", "zhongzhi_w2", "zhongzhi_w", "ilove_ustc_pad", "west_gate_entry"])
	_link("gmr_2", "zhongzhi_e")


func _connect_cross_zone_links() -> void:
	# Cross-rooftop grapple sightline links (bots can evaluate rooftop flanking cleanly!)
	_link("yj_fc_c", "yj_roof_c")
	_link("lib_plaza_c", "lib_roof_c")
	_link("ts_1", "h2o_roof_main")
	_link("ts_3", "sgy_roof_c")


func _ensure_bidirectional() -> void:
	for n in nodes:
		var id_a: int = int(n["id"])
		var nb_a: Array[int] = n["neighbors"]
		for id_b in nb_a:
			if id_b >= 0 and id_b < nodes.size():
				var nb_b: Array[int] = nodes[id_b]["neighbors"]
				if not nb_b.has(id_a):
					nb_b.append(id_a)


func get_grapple_nodes() -> Array[Dictionary]:
	var res: Array[Dictionary] = []
	for n in nodes:
		if bool(n.get("grapple_point", false)):
			res.append(n)
	return res


func is_fully_connected() -> bool:
	if nodes.is_empty():
		return true
	var visited: Dictionary = {0: true}
	var queue: Array[int] = [0]
	var head: int = 0
	while head < queue.size():
		var cur: int = queue[head]
		head += 1
		for nb in nodes[cur]["neighbors"]:
			if not visited.has(nb):
				visited[nb] = true
				queue.append(nb)
	return visited.size() == nodes.size()

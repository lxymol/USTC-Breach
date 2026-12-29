class_name MinimapControl
extends Control

const _GameConfig := preload("res://scripts/core/game_config.gd")
## Circular Tactical Radar Minimap rendering real 1:1 USTC East Campus footprints
## (一教, 郭沫若像, 老图书馆, 水上报告厅, USTC 1958咖啡馆, Campus Roads),
## player facing cone, allies (blue), enemies (red), grapple anchors, and explosion shock rings.

const RADAR_WORLD_RADIUS: float = 92.0
const MAX_EXPLOSION_PINGS: int = 12

var player_pos: Vector3 = Vector3(0.0, 0.0, -32.0)
var player_yaw: float = PI # Facing South from 一教 forecourt toward Guo Moruo Statue
var entities: Array = []
var custom_landmarks: Array = []

var _grapple_active: bool = false
var _grapple_pos: Vector3 = Vector3.ZERO
var _explosion_pings: Array[Dictionary] = []
var _domination_owners: Dictionary = {}
var _sweep_angle: float = 0.0
var _cjk_font: Font = null


func _get_events() -> Node:
	return get_node_or_null("/root/GameEvents")


func _get_assets() -> Node:
	return get_node_or_null("/root/AssetLibrary")


func _ready() -> void:
	custom_minimum_size = Vector2(186.0, 186.0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var al := _get_assets()
	_cjk_font = al.call("get_cjk_font") as Font if al != null else ThemeDB.fallback_font
	_connect_events()


func _exit_tree() -> void:
	_disconnect_events()


func _connect_events() -> void:
	var ev := _get_events()
	if ev == null:
		return
	var pairs := [
		["explosion_requested", _on_explosion_requested],
		["bomb_detonated", _on_bomb_detonated],
		["grapple_state_changed", _on_grapple_state_changed],
		["domination_point_updated", _on_domination_updated],
	]
	for pair: Array in pairs:
		var sig_name: String = pair[0]
		var cb: Callable = pair[1]
		if ev.has_signal(sig_name) and not ev.is_connected(sig_name, cb):
			ev.connect(sig_name, cb)


func _disconnect_events() -> void:
	var ev := _get_events()
	if ev == null:
		return
	var pairs := [
		["explosion_requested", _on_explosion_requested],
		["bomb_detonated", _on_bomb_detonated],
		["grapple_state_changed", _on_grapple_state_changed],
		["domination_point_updated", _on_domination_updated],
	]
	for pair: Array in pairs:
		var sig_name: String = pair[0]
		var cb: Callable = pair[1]
		if ev.has_signal(sig_name) and ev.is_connected(sig_name, cb):
			ev.disconnect(sig_name, cb)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_sweep_angle = fmod(_sweep_angle + delta * 1.15, TAU)
	var i := _explosion_pings.size() - 1
	while i >= 0:
		_explosion_pings[i]["age"] = float(_explosion_pings[i]["age"]) + delta
		if float(_explosion_pings[i]["age"]) >= float(_explosion_pings[i]["duration"]):
			_explosion_pings.remove_at(i)
		i -= 1
	queue_redraw()


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------
func update_radar(p_pos: Vector3, p_yaw: float, entity_list: Array = []) -> void:
	player_pos = p_pos
	player_yaw = p_yaw
	entities = entity_list
	queue_redraw()


func set_landmarks(landmarks: Array) -> void:
	custom_landmarks = landmarks
	queue_redraw()


func add_explosion_ping(world_pos: Vector3, radius: float = 7.2) -> void:
	_explosion_pings.append({
		"pos": world_pos,
		"radius": maxf(radius, 4.0),
		"age": 0.0,
		"duration": 1.65,
	})
	while _explosion_pings.size() > MAX_EXPLOSION_PINGS:
		_explosion_pings.pop_front()
	queue_redraw()


func set_grapple_anchor(active: bool, world_pos: Vector3 = Vector3.ZERO) -> void:
	_grapple_active = active
	_grapple_pos = world_pos


func clear_pings() -> void:
	_explosion_pings.clear()
	_grapple_active = false
	queue_redraw()


# ---------------------------------------------------------------------------
# Event Hooks
# ---------------------------------------------------------------------------
func _on_explosion_requested(pos: Vector3, radius: float, _sd: float, _imp: float, _src: Variant, _w: String) -> void:
	add_explosion_ping(pos, radius)


func _on_bomb_detonated(pos: Vector3, _normal: Vector3, radius: float, _shooter: Variant) -> void:
	add_explosion_ping(pos, radius)


func _on_grapple_state_changed(state: String, anchor_pos: Vector3, _cd: float) -> void:
	var s := state.to_lower()
	if s in ["pulling", "active", "swinging", "locked", "target"]:
		_grapple_active = anchor_pos != Vector3.ZERO
		_grapple_pos = anchor_pos
	else:
		_grapple_active = false


func _on_domination_updated(point_id: String, owner_team: int, _progress: float) -> void:
	_domination_owners[point_id] = owner_team


# ---------------------------------------------------------------------------
# Circular Radar Drawing
# ---------------------------------------------------------------------------
func _world_to_radar(world_xz: Vector2, center: Vector2, radius_px: float) -> Vector2:
	var rel := world_xz - Vector2(player_pos.x, player_pos.z)
	var px_per_meter := radius_px / RADAR_WORLD_RADIUS
	return center + rel * px_per_meter


func _draw() -> void:
	var r := minf(size.x, size.y) * 0.5 - 3.0
	if r < 24.0:
		return
	var center := size * 0.5
	var inner_r := r - 3.0
	var px_per_m := inner_r / RADAR_WORLD_RADIUS

	# 1. Dark glass radar background circle
	draw_circle(center, r, Color(0.04, 0.07, 0.11, 0.84))
	draw_circle(center, inner_r, Color(0.06, 0.10, 0.15, 0.88))

	# Subtle tactical concentric range rings (30m, 60m) & crosshairs
	draw_arc(center, inner_r * 0.34, 0.0, TAU, 48, Color(0.24, 0.52, 0.72, 0.16), 1.0, true)
	draw_arc(center, inner_r * 0.68, 0.0, TAU, 48, Color(0.24, 0.52, 0.72, 0.14), 1.0, true)
	draw_line(center + Vector2(-inner_r, 0.0), center + Vector2(inner_r, 0.0), Color(0.24, 0.52, 0.72, 0.10), 1.0)
	draw_line(center + Vector2(0.0, -inner_r), center + Vector2(0.0, inner_r), Color(0.24, 0.52, 0.72, 0.10), 1.0)

	# 2. Campus Roads (clipped strictly inside inner_r)
	_draw_campus_roads(center, inner_r, px_per_m)

	# 3. Real USTC East Campus Building Footprints (from GameConfig.LANDMARKS)
	_draw_campus_landmarks(center, inner_r, px_per_m)

	# 4. Subtle animated radar sweep wedge
	var sweep_end := center + Vector2(cos(_sweep_angle), sin(_sweep_angle)) * inner_r
	draw_line(center, sweep_end, Color(0.22, 0.74, 0.96, 0.16), 1.5, true)

	# 5. Active Explosion Shockwave Rings
	for ping in _explosion_pings:
		var p_world := ping["pos"] as Vector3
		var p_screen := _world_to_radar(Vector2(p_world.x, p_world.z), center, inner_r)
		var age := float(ping["age"])
		var dur := maxf(0.01, float(ping["duration"]))
		var t := clampf(age / dur, 0.0, 1.0)
		var dist := p_screen.distance_to(center)
		if dist < inner_r + 12.0:
			var ring_r := lerpf(3.0, maxf(10.0, float(ping["radius"]) * px_per_m * 1.9), 1.0 - pow(1.0 - t, 2.2))
			var alpha := (1.0 - t) * 0.92
			var clipped_pos := p_screen
			if dist > inner_r - 2.0:
				clipped_pos = center + (p_screen - center).normalized() * (inner_r - 2.0)
				ring_r = minf(ring_r, 8.0)
			draw_arc(clipped_pos, minf(ring_r, inner_r * 0.42), 0.0, TAU, 28, Color(1.0, 0.52, 0.12, alpha), 2.2, true)
			draw_circle(clipped_pos, 2.5 * (1.0 - t * 0.5), Color(1.0, 0.85, 0.35, alpha))

	# 6. Grapple Anchor Ping (Cyan diamond)
	if _grapple_active:
		var gp := _world_to_radar(Vector2(_grapple_pos.x, _grapple_pos.z), center, inner_r)
		var g_rel := gp - center
		if g_rel.length() > inner_r - 5.0:
			gp = center + g_rel.normalized() * (inner_r - 5.0)
		draw_line(center, gp, Color(0.22, 0.86, 1.0, 0.65), 1.4, true)
		draw_arc(gp, 4.5, 0.0, TAU, 16, Color(0.25, 0.92, 1.0, 0.95), 1.6, true)

	# 7. Combatant Entities (Allies = USTC Blue, Enemies = Crimson Red)
	for ent in entities:
		if not (ent is Dictionary):
			continue
		if not bool(ent.get("alive", true)):
			continue
		if bool(ent.get("is_player", false)):
			continue
		var e_pos_v = ent.get("pos", Vector3.ZERO)
		var e_xz := Vector2(e_pos_v.x, e_pos_v.z) if e_pos_v is Vector3 else Vector2(e_pos_v.x, e_pos_v.y)
		var sp := _world_to_radar(e_xz, center, inner_r)
		var rel := sp - center
		var clamped := false
		if rel.length() > inner_r - 5.5:
			sp = center + rel.normalized() * (inner_r - 5.5)
			clamped = true

		var is_ally := _is_entity_ally(ent)
		var dot_col := Color(0.22, 0.68, 1.0, 0.96) if is_ally else Color(0.98, 0.28, 0.24, 0.96)
		var dot_r := 3.1 if clamped else 4.0
		draw_circle(sp, dot_r + 1.2, Color(0.03, 0.05, 0.08, 0.85))
		draw_circle(sp, dot_r, dot_col)

	# 8. Player Facing FOV Cone & Directional Arrow (Center)
	var fwd_2d := Vector2(-sin(player_yaw), -cos(player_yaw)).normalized()
	var right_2d := Vector2(-fwd_2d.y, fwd_2d.x)
	var fov_len := inner_r * 0.44
	var half_angle := deg_to_rad(32.0)
	var cone_pts := PackedVector2Array([center])
	for s in range(9):
		var a := lerpf(-half_angle, half_angle, float(s) / 8.0)
		var dir_v := fwd_2d.rotated(a)
		cone_pts.append(center + dir_v * fov_len)
	draw_colored_polygon(cone_pts, Color(0.22, 0.78, 1.0, 0.18))

	var arrow_pts := PackedVector2Array([
		center + fwd_2d * 7.8,
		center - fwd_2d * 4.2 + right_2d * 4.8,
		center - fwd_2d * 2.0,
		center - fwd_2d * 4.2 - right_2d * 4.8,
	])
	draw_colored_polygon(arrow_pts, Color(1.0, 1.0, 1.0, 0.98))
	draw_polyline(PackedVector2Array([arrow_pts[0], arrow_pts[1], arrow_pts[2], arrow_pts[3], arrow_pts[0]]), Color(0.08, 0.62, 0.98, 0.95), 1.4, true)

	# 9. Crisp Circular Outer Bezel & Cardinal Markers
	draw_arc(center, r, 0.0, TAU, 72, Color(0.24, 0.72, 0.96, 0.72), 2.2, true)
	draw_arc(center, inner_r, 0.0, TAU, 72, Color(0.10, 0.24, 0.36, 0.85), 1.2, true)

	if _cjk_font != null:
		draw_string(_cjk_font, center + Vector2(-5.0, -inner_r + 12.0), "北", HORIZONTAL_ALIGNMENT_CENTER, -1, 10, Color(0.45, 0.88, 1.0, 0.95))
		draw_string(_cjk_font, center + Vector2(-5.0, inner_r - 3.0), "南", HORIZONTAL_ALIGNMENT_CENTER, -1, 9, Color(0.68, 0.78, 0.88, 0.55))
		draw_string(_cjk_font, center + Vector2(inner_r - 12.0, 4.0), "东", HORIZONTAL_ALIGNMENT_CENTER, -1, 9, Color(0.68, 0.78, 0.88, 0.55))
		draw_string(_cjk_font, center + Vector2(-inner_r + 3.0, 4.0), "西", HORIZONTAL_ALIGNMENT_CENTER, -1, 9, Color(0.68, 0.78, 0.88, 0.55))


func _draw_campus_roads(center: Vector2, inner_r: float, _px_per_m: float) -> void:
	var road_col := Color(0.16, 0.21, 0.28, 0.78)
	var rw := float(_GameConfig.ROADS.get("road_width", 8.4))
	var half_rw := rw * 0.5
	# E-W roads: 勤奋路, 红专路, 瀚海路
	for z_key: String in ["qinfen_z", "hongzhuan_z", "hanhai_z"]:
		var z := float(_GameConfig.ROADS[z_key])
		_draw_clipped_world_rect(Rect2(-95.0, z - half_rw, 235.0, rw), road_col, center, inner_r)
	# N-S roads: 郭沫若路, 天使路
	for x_key: String in ["guomoruo_x", "tianshi_x"]:
		var x := float(_GameConfig.ROADS[x_key])
		_draw_clipped_world_rect(Rect2(x - half_rw, -105.0, rw, 275.0), road_col, center, inner_r)


func _draw_campus_landmarks(center: Vector2, inner_r: float, _px_per_m: float) -> void:
	var lm := _GameConfig.LANDMARKS

	# Guo Moruo Plaza lawn & paving subtle tint
	var plaza_rect: Rect2 = lm["guo_moruo_plaza"]["bounds"]
	_draw_clipped_world_rect(plaza_rect, Color(0.14, 0.22, 0.24, 0.35), center, inner_r)

	# Reflecting basin (subtle teal)
	var basin_rect: Rect2 = lm["guo_moruo_plaza"]["reflecting_basin"]
	_draw_clipped_world_rect(basin_rect, Color(0.12, 0.42, 0.52, 0.72), center, inner_r)

	# 水上报告厅 pond + cantilevered hall
	var h2o := lm["h2o_auditorium"] as Dictionary
	_draw_clipped_world_rect(h2o["pond_rect"] as Rect2, Color(0.10, 0.38, 0.48, 0.78), center, inner_r)
	_draw_clipped_world_rect(h2o["main_box"] as Rect2, Color(0.68, 0.44, 0.32, 0.90), center, inner_r)
	_draw_clipped_world_rect(h2o["lobby_box"] as Rect2, Color(0.56, 0.60, 0.65, 0.85), center, inner_r)
	_draw_landmark_label(Vector2(104.0, 22.0), "水报", center, inner_r, Color(0.86, 0.94, 1.0, 0.92))

	# 第一教学楼 (一教) authentic U-shaped terracotta red-brick footprint
	var yj := lm["first_teaching_building"] as Dictionary
	var brick_col := Color(0.74, 0.38, 0.30, 0.92)
	for part: String in ["main_spine", "central_hall", "west_wing", "west_head", "east_wing", "east_head"]:
		_draw_clipped_world_rect(yj[part] as Rect2, brick_col, center, inner_r)
	_draw_landmark_label(Vector2(0.0, -68.0), "一教", center, inner_r, Color(1.0, 0.92, 0.86, 0.95))

	# 东区老图书馆 + 新馆 crown
	var lib := lm["old_library"] as Dictionary
	var lib_col := Color(0.78, 0.45, 0.35, 0.90)
	for part: String in ["center_block", "west_wing", "east_wing"]:
		_draw_clipped_world_rect(lib[part] as Rect2, lib_col, center, inner_r)
	var new_lib := lm["new_library_crown"] as Dictionary
	_draw_clipped_world_rect(new_lib["bounds"] as Rect2, Color(0.46, 0.52, 0.60, 0.72), center, inner_r)
	_draw_landmark_label(Vector2(2.0, 134.0), "老图书馆", center, inner_r, Color(1.0, 0.94, 0.88, 0.95))

	# USTC 1958 咖啡馆
	var cafe := lm["ustc_1958_cafe"] as Dictionary
	_draw_clipped_world_rect(cafe["bounds"] as Rect2, Color(0.66, 0.46, 0.34, 0.88), center, inner_r)
	_draw_landmark_label(Vector2(-44.5, 3.5), "1958", center, inner_r, Color(0.95, 0.86, 0.70, 0.90))

	# Flagpole terrace
	var flag_v: Vector3 = lm["guo_moruo_plaza"]["flagpole_center"]
	var fp := _world_to_radar(Vector2(flag_v.x, flag_v.z), center, inner_r)
	if fp.distance_to(center) < inner_r - 8.0:
		draw_circle(fp, 4.0, Color(0.68, 0.28, 0.26, 0.82))

	# 郭沫若像 golden diamond marker at Origin (0, 0)
	var stat_p := _world_to_radar(Vector2(0.0, 0.0), center, inner_r)
	if stat_p.distance_to(center) < inner_r - 6.0:
		var d_pts := PackedVector2Array([
			stat_p + Vector2(0.0, -4.5),
			stat_p + Vector2(4.5, 0.0),
			stat_p + Vector2(0.0, 4.5),
			stat_p + Vector2(-4.5, 0.0),
		])
		draw_colored_polygon(d_pts, Color(0.96, 0.80, 0.34, 0.96))
		_draw_landmark_label(Vector2(0.0, -7.0), "郭像", center, inner_r, Color(1.0, 0.88, 0.50, 0.95))


func _draw_landmark_label(world_xz: Vector2, text: String, center: Vector2, inner_r: float, col: Color) -> void:
	if _cjk_font == null:
		return
	var p := _world_to_radar(world_xz, center, inner_r)
	if p.distance_to(center) > inner_r - 14.0:
		return
	var text_w := float(text.length()) * 9.5
	draw_string(_cjk_font, p + Vector2(-text_w * 0.5, 4.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, col)


func _draw_clipped_world_rect(world_rect: Rect2, color: Color, center: Vector2, inner_r: float) -> void:
	var p0 := _world_to_radar(world_rect.position, center, inner_r)
	var p1 := _world_to_radar(Vector2(world_rect.end.x, world_rect.position.y), center, inner_r)
	var p2 := _world_to_radar(world_rect.end, center, inner_r)
	var p3 := _world_to_radar(Vector2(world_rect.position.x, world_rect.end.y), center, inner_r)

	# Quick bounding reject
	var min_x := minf(minf(p0.x, p1.x), minf(p2.x, p3.x))
	var max_x := maxf(maxf(p0.x, p1.x), maxf(p2.x, p3.x))
	var min_y := minf(minf(p0.y, p1.y), minf(p2.y, p3.y))
	var max_y := maxf(maxf(p0.y, p1.y), maxf(p2.y, p3.y))
	if max_x < center.x - inner_r or min_x > center.x + inner_r or max_y < center.y - inner_r or min_y > center.y + inner_r:
		return

	var poly: Array[Vector2] = [p0, p1, p2, p3]
	var clipped := _clip_polygon_to_circle(poly, center, inner_r - 1.5, 16)
	if clipped.size() >= 3:
		draw_colored_polygon(PackedVector2Array(clipped), color)


func _clip_polygon_to_circle(poly: Array[Vector2], center: Vector2, radius: float, sides: int) -> Array[Vector2]:
	var current: Array[Vector2] = poly
	for i in range(sides):
		if current.size() < 3:
			return []
		var a0 := float(i) * TAU / float(sides)
		var a1 := float(i + 1) * TAU / float(sides)
		var e0 := center + Vector2(cos(a0), sin(a0)) * radius
		var e1 := center + Vector2(cos(a1), sin(a1)) * radius
		var edge := e1 - e0
		# Inward normal for CCW circle in screen coords (+Y down -> CW visually, inward is left/right check)
		var inward := Vector2(-edge.y, edge.x).normalized()
		if inward.dot(center - e0) < 0.0:
			inward = -inward

		var next_poly: Array[Vector2] = []
		var count := current.size()
		for j in range(count):
			var s_pt := current[j]
			var e_pt := current[(j + 1) % count]
			var s_in := (s_pt - e0).dot(inward) >= 0.0
			var e_in := (e_pt - e0).dot(inward) >= 0.0
			if s_in and e_in:
				next_poly.append(e_pt)
			elif s_in and not e_in:
				next_poly.append(_line_plane_intersect(s_pt, e_pt, e0, inward))
			elif not s_in and e_in:
				next_poly.append(_line_plane_intersect(s_pt, e_pt, e0, inward))
				next_poly.append(e_pt)
		current = next_poly
	return current


func _line_plane_intersect(a: Vector2, b: Vector2, plane_pt: Vector2, normal: Vector2) -> Vector2:
	var ab := b - a
	var denom := ab.dot(normal)
	if absf(denom) < 0.00001:
		return a
	var t := clampf((plane_pt - a).dot(normal) / denom, 0.0, 1.0)
	return a + ab * t


func _is_entity_ally(ent: Dictionary) -> bool:
	if ent.has("is_ally"):
		return bool(ent["is_ally"])
	var team_val = ent.get("team", "red")
	if team_val is int:
		return int(team_val) == _GameConfig.TEAM_DEFENDERS
	var t_str := str(team_val).to_lower()
	return t_str == "blue" or t_str == "defender" or t_str == "ally"

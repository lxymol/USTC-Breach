class_name MinimapControl
extends Control

const _GameConfig := preload("res://scripts/core/game_config.gd")
const _Kit := preload("res://scripts/ui/aaa_ui_kit.gd")
## Modern Tactical Military Radar Minimap (《科大战境 // USTC: BREACH》)
## Renders 1:1 USTC East Campus architectural footprints on a matte gunmetal radar disc
## with crisp Cobalt/Cyan tactical bezel, North badge, player FOV cone,
## distinct Human (◆ Diamond) vs AI Bot (● Circle) markers, and micro legend strip.

const RADAR_WORLD_RADIUS: float = 92.0
const MAX_EXPLOSION_PINGS: int = 12

const COL_BG_OUTER := Color(0.036, 0.044, 0.056, 0.62)
const COL_BG_INNER := Color(0.030, 0.038, 0.050, 0.64)
const COL_RIM_MAIN := Color(1.0, 1.0, 1.0, 0.22)
const COL_RIM_COBALT := Color(1.0, 1.0, 1.0, 0.08)
const COL_RING_SUBTLE := Color(1.0, 1.0, 1.0, 0.07)
const COL_ROAD := Color(0.90, 0.93, 0.98, 0.11)
const COL_WATER := Color(0.18, 0.44, 0.60, 0.48)
const COL_BRICK := Color(0.76, 0.44, 0.36, 0.56)
const COL_STONE := Color(0.78, 0.82, 0.88, 0.34)

const COL_HUMAN_ALLY := Color(0.133, 0.722, 0.812, 1.0)      # #22B8CF Cyan-Blue Diamond
const COL_HUMAN_ENEMY := Color(0.937, 0.267, 0.267, 1.0)     # #EF4444 Bright Red Diamond
const COL_HUMAN_ENEMY_RIM := Color(0.961, 0.620, 0.043, 1.0) # #F59E0B Amber Rim
const COL_BOT_ALLY := Color(0.30, 0.62, 0.96, 0.85)          # Soft-Blue Circle (alpha 0.85)
const COL_BOT_ENEMY := Color(0.92, 0.38, 0.36, 0.85)         # Coral-Red Circle (alpha 0.85)
const COL_GOLD := Color(0.961, 0.620, 0.043, 0.98)
const COL_WHITE := Color(0.945, 0.961, 0.976, 1.0)

var player_pos: Vector3 = Vector3(0.0, 0.0, -32.0)
var player_yaw: float = PI
var entities: Array = []
var custom_landmarks: Array = []

var _grapple_active: bool = false
var _grapple_pos: Vector3 = Vector3.ZERO
var _explosion_pings: Array[Dictionary] = []
var _domination_owners: Dictionary = {}
var _cjk_font: Font = null


func _get_events() -> Node:
	return get_node_or_null("/root/GameEvents")


func _get_assets() -> Node:
	return get_node_or_null("/root/AssetLibrary")


func _ready() -> void:
	custom_minimum_size = Vector2(174.0, 194.0)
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
	var dirty := false
	var i := _explosion_pings.size() - 1
	while i >= 0:
		_explosion_pings[i]["age"] = float(_explosion_pings[i]["age"]) + delta
		dirty = true
		if float(_explosion_pings[i]["age"]) >= float(_explosion_pings[i]["duration"]):
			_explosion_pings.remove_at(i)
		i -= 1
	if dirty:
		queue_redraw()


# ---------------------------------------------------------------------------
# Public API (100% Backward Compatible)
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
		"radius": maxf(radius, 3.8),
		"age": 0.0,
		"duration": 1.45,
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
# Crisp Tactical Radar Rendering
# ---------------------------------------------------------------------------
func _world_to_radar(world_xz: Vector2, center: Vector2, radius_px: float) -> Vector2:
	var rel := world_xz - Vector2(player_pos.x, player_pos.z)
	var px_per_meter := radius_px / RADAR_WORLD_RADIUS
	return center + rel * px_per_meter


func _draw() -> void:
	var legend_reserve := 20.0
	var radar_diam := minf(size.x, size.y - legend_reserve)
	var r := radar_diam * 0.5 - 6.0
	if r < 24.0:
		return
	var center := Vector2(size.x * 0.5, radar_diam * 0.5 + 1.0)
	var inner_r := r - 3.0
	var px_per_m := inner_r / RADAR_WORLD_RADIUS

	# 1. Soft drop shadow + matte gunmetal radar disc
	draw_circle(center + Vector2(0.0, 2.0), r + 1.5, Color(0.0, 0.0, 0.0, 0.44))
	draw_circle(center, r, COL_BG_OUTER)
	draw_circle(center, inner_r, COL_BG_INNER)

	# Clean range circle & subtle crosshairs
	draw_arc(center, inner_r * 0.50, 0.0, TAU, 48, COL_RING_SUBTLE, 1.0, true)
	draw_line(center + Vector2(-inner_r, 0.0), center + Vector2(inner_r, 0.0), Color(1.0, 1.0, 1.0, 0.06), 1.0)
	draw_line(center + Vector2(0.0, -inner_r), center + Vector2(0.0, inner_r), Color(1.0, 1.0, 1.0, 0.06), 1.0)

	# 2. Campus Roads & Authentic Architectural Footprints
	_draw_campus_roads(center, inner_r)
	_draw_campus_landmarks(center, inner_r)

	# 3. Active Explosion Rings (Amber -> Crimson pulse)
	for ping in _explosion_pings:
		var p_world := ping["pos"] as Vector3
		var p_screen := _world_to_radar(Vector2(p_world.x, p_world.z), center, inner_r)
		var age := float(ping["age"])
		var dur := maxf(0.01, float(ping["duration"]))
		var t := clampf(age / dur, 0.0, 1.0)
		var dist := p_screen.distance_to(center)
		if dist < inner_r + 12.0:
			var ring_r := lerpf(3.0, maxf(9.0, float(ping["radius"]) * px_per_m * 1.85), 1.0 - pow(1.0 - t, 2.2))
			var alpha := (1.0 - t) * 0.94
			var clipped_pos := p_screen
			if dist > inner_r - 2.0:
				clipped_pos = center + (p_screen - center).normalized() * (inner_r - 2.0)
				ring_r = minf(ring_r, 7.5)
			var ring_col := COL_GOLD.lerp(COL_HUMAN_ENEMY, t)
			ring_col.a = alpha
			draw_arc(clipped_pos, minf(ring_r, inner_r * 0.42), 0.0, TAU, 28, ring_col, 1.8, true)
			draw_circle(clipped_pos, 2.2 * (1.0 - t * 0.5), Color(COL_WHITE.r, COL_WHITE.g, COL_WHITE.b, alpha))

	# 4. Grapple Anchor Tether & Diamond
	if _grapple_active:
		var gp := _world_to_radar(Vector2(_grapple_pos.x, _grapple_pos.z), center, inner_r)
		var g_rel := gp - center
		if g_rel.length() > inner_r - 5.0:
			gp = center + g_rel.normalized() * (inner_r - 5.0)
		draw_line(center, gp, Color(0.133, 0.722, 0.812, 0.72), 1.4, true)
		var d_pts := PackedVector2Array([
			gp + Vector2(0.0, -3.6),
			gp + Vector2(3.6, 0.0),
			gp + Vector2(0.0, 3.6),
			gp + Vector2(-3.6, 0.0),
			gp + Vector2(0.0, -3.6),
		])
		draw_polyline(d_pts, Color(0.133, 0.722, 0.812, 0.98), 1.4, true)

	# 5. Combatants: Distinct Human (◆ Diamond) vs AI Bot (● Circle) Markers
	# Draw AI Bots first, then Human Diamonds on top so players remain crisp & readable!
	var bot_ents: Array[Dictionary] = []
	var human_ents: Array[Dictionary] = []
	for ent in entities:
		if not (ent is Dictionary):
			continue
		var ed := ent as Dictionary
		if not bool(ed.get("alive", true)):
			continue
		if bool(ed.get("is_player", false)):
			continue
		var e_pos_raw: Variant = ed.get("pos", null)
		if typeof(e_pos_raw) != TYPE_VECTOR3 and typeof(e_pos_raw) != TYPE_VECTOR2:
			continue
		if _is_entity_bot(ed):
			bot_ents.append(ed)
		else:
			human_ents.append(ed)

	for ed in bot_ents:
		var sp := _project_entity_pos(ed, center, inner_r, 4.5)
		var is_ally := _is_entity_ally(ed)
		var dot_col := COL_BOT_ALLY if is_ally else COL_BOT_ENEMY
		draw_circle(sp, 3.9, Color(0.02, 0.03, 0.05, 0.76))
		draw_circle(sp, 3.0, dot_col)

	for ed in human_ents:
		var sp := _project_entity_pos(ed, center, inner_r, 6.0)
		var is_ally := _is_entity_ally(ed)
		var dr := 5.0
		var diamond := PackedVector2Array([
			sp + Vector2(0.0, -dr),
			sp + Vector2(dr, 0.0),
			sp + Vector2(0.0, dr),
			sp + Vector2(-dr, 0.0),
		])
		var outer_diamond := PackedVector2Array([
			sp + Vector2(0.0, -dr - 1.3),
			sp + Vector2(dr + 1.3, 0.0),
			sp + Vector2(0.0, dr + 1.3),
			sp + Vector2(-dr - 1.3, 0.0),
		])
		_Kit.Poly.safe_fill(self, outer_diamond, Color(0.02, 0.03, 0.05, 0.94))
		if is_ally:
			_Kit.Poly.safe_fill(self, diamond, COL_HUMAN_ALLY)
			_Kit.Poly.outline(self, diamond, Color(0.02, 0.04, 0.06, 0.85), 1.0)
			draw_circle(sp, 1.6, COL_WHITE)
		else:
			_Kit.Poly.safe_fill(self, diamond, COL_HUMAN_ENEMY)
			_Kit.Poly.outline(self, diamond, COL_HUMAN_ENEMY_RIM, 1.2)

	# 6. Player FOV Cone & Crisp White Directional Chevron
	var fwd_2d := Vector2(-sin(player_yaw), -cos(player_yaw)).normalized()
	var right_2d := Vector2(-fwd_2d.y, fwd_2d.x)
	var fov_len := inner_r * 0.44
	var half_angle := deg_to_rad(30.0)
	var cone_pts := PackedVector2Array([center])
	for s in range(9):
		var a := lerpf(-half_angle, half_angle, float(s) / 8.0)
		cone_pts.append(center + fwd_2d.rotated(a) * fov_len)
	_Kit.Poly.safe_fill(self, cone_pts, Color(0.133, 0.722, 0.812, 0.16))

	var arrow_pts := PackedVector2Array([
		center + fwd_2d * 7.6,
		center - fwd_2d * 4.0 + right_2d * 4.6,
		center - fwd_2d * 1.6,
		center - fwd_2d * 4.0 - right_2d * 4.6,
	])
	_Kit.Poly.safe_fill(self, arrow_pts, COL_WHITE)
	draw_polyline(
		PackedVector2Array([arrow_pts[0], arrow_pts[1], arrow_pts[2], arrow_pts[3], arrow_pts[0]]),
		Color(0.04, 0.18, 0.42, 0.95),
		1.2,
		true
	)

	# 7. Crisp Whisper-Thin Bezel + North Indicator
	draw_arc(center, r, 0.0, TAU, 72, COL_RIM_MAIN, 1.1, true)
	draw_arc(center, inner_r, 0.0, TAU, 72, COL_RIM_COBALT, 0.8, true)
	for tick_idx in range(4):
		if tick_idx == 3:
			continue
		var ang := float(tick_idx) * (PI * 0.5)
		var dir := Vector2(cos(ang), sin(ang))
		draw_line(center + dir * (r - 3.0), center + dir * (r + 0.5), Color(0.95, 0.96, 0.98, 0.32), 1.0, true)

	var nc := center + Vector2(0.0, -r)
	var n_rect := Rect2(nc.x - 8.0, nc.y - 5.5, 16.0, 11.0)
	draw_rect(n_rect, Color(0.04, 0.05, 0.068, 0.82), true)
	draw_rect(n_rect, Color(1.0, 1.0, 1.0, 0.24), false, 1.0)
	if _cjk_font != null:
		draw_string(_cjk_font, nc + Vector2(-3.8, 3.5), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, COL_WHITE)

	# 8. Borderless Whisper-Clean Micro Legend ("◆ 玩家  ● AI") Beneath Radar
	var leg_w := 108.0
	var leg_h := 14.0
	var leg_x := center.x - leg_w * 0.5
	var leg_y := minf(center.y + r + 4.0, size.y - leg_h - 1.0)
	if leg_y > center.y + r - 4.0 and leg_w > 40.0:
		var ly := leg_y + leg_h * 0.5
		var dx := leg_x + 12.0
		var ld := PackedVector2Array([
			Vector2(dx, ly - 3.6), Vector2(dx + 3.6, ly), Vector2(dx, ly + 3.6), Vector2(dx - 3.6, ly)
		])
		_Kit.Poly.safe_fill(self, ld, COL_HUMAN_ALLY)
		draw_circle(Vector2(dx, ly), 1.1, COL_WHITE)
		var cx_pos := leg_x + 62.0
		draw_circle(Vector2(cx_pos, ly), 2.6, COL_BOT_ALLY)
		if _cjk_font != null:
			draw_string(_cjk_font, Vector2(dx + 7.5, ly + 4.0), "玩家", HORIZONTAL_ALIGNMENT_LEFT, 36.0, 9, Color(0.0, 0.0, 0.0, 0.72))
			draw_string(_cjk_font, Vector2(dx + 7.0, ly + 3.2), "玩家", HORIZONTAL_ALIGNMENT_LEFT, 36.0, 9, Color(0.92, 0.95, 0.98, 0.86))
			draw_string(_cjk_font, Vector2(cx_pos + 6.5, ly + 4.0), "AI", HORIZONTAL_ALIGNMENT_LEFT, 30.0, 9, Color(0.0, 0.0, 0.0, 0.72))
			draw_string(_cjk_font, Vector2(cx_pos + 6.0, ly + 3.2), "AI", HORIZONTAL_ALIGNMENT_LEFT, 30.0, 9, Color(0.76, 0.80, 0.86, 0.80))


func _project_entity_pos(ent: Dictionary, center: Vector2, inner_r: float, margin: float) -> Vector2:
	var e_pos_v: Variant = ent.get("pos", null)
	if typeof(e_pos_v) != TYPE_VECTOR3 and typeof(e_pos_v) != TYPE_VECTOR2:
		return Vector2.ZERO
	var e_xz := Vector2(e_pos_v.x, e_pos_v.z) if e_pos_v is Vector3 else Vector2(e_pos_v.x, e_pos_v.y)
	var sp := _world_to_radar(e_xz, center, inner_r)
	var rel := sp - center
	if rel.length() > inner_r - margin:
		sp = center + rel.normalized() * (inner_r - margin)
	return sp


func _is_entity_bot(ent: Dictionary) -> bool:
	if ent.has("is_bot"):
		return bool(ent["is_bot"])
	var eid := str(ent.get("id", ""))
	if eid.begins_with("peer_") or str(ent.get("state", "")) == "remote":
		return false
	return true


func _draw_campus_roads(center: Vector2, inner_r: float) -> void:
	var rw := float(_GameConfig.ROADS.get("road_width", 8.4))
	var half_rw := rw * 0.5
	for z_key: String in ["qinfen_z", "hongzhuan_z", "hanhai_z"]:
		var z := float(_GameConfig.ROADS[z_key])
		_draw_clipped_world_rect(Rect2(-95.0, z - half_rw, 235.0, rw), COL_ROAD, center, inner_r)
	for x_key: String in ["guomoruo_x", "tianshi_x"]:
		var x := float(_GameConfig.ROADS[x_key])
		_draw_clipped_world_rect(Rect2(x - half_rw, -105.0, rw, 275.0), COL_ROAD, center, inner_r)


func _draw_campus_landmarks(center: Vector2, inner_r: float) -> void:
	var lm := _GameConfig.LANDMARKS

	_draw_clipped_world_rect(lm["guo_moruo_plaza"]["bounds"] as Rect2, Color(0.24, 0.56, 0.30, 0.12), center, inner_r)
	_draw_clipped_world_rect(lm["guo_moruo_plaza"]["reflecting_basin"] as Rect2, COL_WATER, center, inner_r)

	var h2o := lm["h2o_auditorium"] as Dictionary
	_draw_clipped_world_rect(h2o["pond_rect"] as Rect2, COL_WATER, center, inner_r)
	_draw_clipped_world_rect(h2o["main_box"] as Rect2, COL_BRICK, center, inner_r)
	_draw_clipped_world_rect(h2o["lobby_box"] as Rect2, COL_STONE, center, inner_r)
	_draw_landmark_label(Vector2(104.0, 22.0), "水报", center, inner_r, Color(0.94, 0.96, 1.0, 0.86))

	var yj := lm["first_teaching_building"] as Dictionary
	for part: String in ["main_spine", "central_hall", "west_wing", "west_head", "east_wing", "east_head"]:
		_draw_clipped_world_rect(yj[part] as Rect2, COL_BRICK, center, inner_r)
	_draw_landmark_label(Vector2(0.0, -68.0), "一教", center, inner_r, Color(1.0, 0.96, 0.92, 0.90))

	var lib := lm["old_library"] as Dictionary
	for part: String in ["center_block", "west_wing", "east_wing"]:
		_draw_clipped_world_rect(lib[part] as Rect2, COL_BRICK, center, inner_r)
	var new_lib := lm["new_library_crown"] as Dictionary
	_draw_clipped_world_rect(new_lib["bounds"] as Rect2, COL_STONE, center, inner_r)
	_draw_landmark_label(Vector2(2.0, 134.0), "老图", center, inner_r, Color(1.0, 0.96, 0.92, 0.90))

	var cafe := lm["ustc_1958_cafe"] as Dictionary
	_draw_clipped_world_rect(cafe["bounds"] as Rect2, COL_STONE, center, inner_r)
	_draw_landmark_label(Vector2(-44.5, 3.5), "1958", center, inner_r, Color(0.94, 0.90, 0.82, 0.82))

	var stat_p := _world_to_radar(Vector2(0.0, 0.0), center, inner_r)
	if stat_p.distance_to(center) < inner_r - 6.0:
		var d_pts := PackedVector2Array([
			stat_p + Vector2(0.0, -4.0),
			stat_p + Vector2(4.0, 0.0),
			stat_p + Vector2(0.0, 4.0),
			stat_p + Vector2(-4.0, 0.0),
		])
		_Kit.Poly.safe_fill(self, d_pts, COL_GOLD)


func _draw_landmark_label(world_xz: Vector2, text: String, center: Vector2, inner_r: float, col: Color) -> void:
	if _cjk_font == null:
		return
	var p := _world_to_radar(world_xz, center, inner_r)
	if p.distance_to(center) > inner_r - 15.0:
		return
	var text_w := float(text.length()) * 9.0
	var draw_p := p + Vector2(-text_w * 0.5, 3.5)
	draw_string(_cjk_font, draw_p + Vector2(0.0, 1.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(0.0, 0.0, 0.0, 0.82))
	draw_string(_cjk_font, draw_p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, col)


func _draw_clipped_world_rect(world_rect: Rect2, color: Color, center: Vector2, inner_r: float) -> void:
	var p0 := _world_to_radar(world_rect.position, center, inner_r)
	var p1 := _world_to_radar(Vector2(world_rect.end.x, world_rect.position.y), center, inner_r)
	var p2 := _world_to_radar(world_rect.end, center, inner_r)
	var p3 := _world_to_radar(Vector2(world_rect.position.x, world_rect.end.y), center, inner_r)

	var min_x := minf(minf(p0.x, p1.x), minf(p2.x, p3.x))
	var max_x := maxf(maxf(p0.x, p1.x), maxf(p2.x, p3.x))
	var min_y := minf(minf(p0.y, p1.y), minf(p2.y, p3.y))
	var max_y := maxf(maxf(p0.y, p1.y), maxf(p2.y, p3.y))
	if max_x < center.x - inner_r or min_x > center.x + inner_r or max_y < center.y - inner_r or min_y > center.y + inner_r:
		return

	var poly: Array[Vector2] = [p0, p1, p2, p3]
	var clipped := _clip_polygon_to_circle(poly, center, inner_r - 1.2, 16)
	var cleaned: Array[Vector2] = []
	for pt in clipped:
		if cleaned.is_empty() or pt.distance_squared_to(cleaned[cleaned.size() - 1]) > 0.04:
			cleaned.append(pt)
	while cleaned.size() >= 2 and cleaned[0].distance_squared_to(cleaned[cleaned.size() - 1]) <= 0.04:
		cleaned.pop_back()
	if cleaned.size() < 3:
		return
	var area2 := 0.0
	var n := cleaned.size()
	for i in range(n):
		var a := cleaned[i]
		var b := cleaned[(i + 1) % n]
		area2 += a.x * b.y - b.x * a.y
	if absf(area2) * 0.5 > 0.5:
		draw_colored_polygon(PackedVector2Array(cleaned), color)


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
	var team_val: Variant = ent.get("team", "red")
	if team_val is int:
		return int(team_val) == _GameConfig.TEAM_DEFENDERS
	var t_str := str(team_val).to_lower()
	return t_str == "blue" or t_str == "defender" or t_str == "ally"

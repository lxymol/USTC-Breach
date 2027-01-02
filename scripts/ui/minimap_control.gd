class_name MinimapControl
extends Control

const _GameConfig := preload("res://scripts/core/game_config.gd")
const _Kit := preload("res://scripts/ui/aaa_ui_kit.gd")
const _DominationManager := preload("res://scripts/world/domination_manager.gd")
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
var _game_mode: String = "ffa"
var _domination_owners: Dictionary = {}
var _domination_points_state: Array[Dictionary] = []
var _supply_drop_active: bool = false
var _supply_drop_pos: Vector3 = Vector3.ZERO
var _supply_drop_state: String = ""
var _updraft_vents: Array[Vector3] = []
var _marker_anim_time: float = 0.0
var _cjk_font: Font = null
var _redraw_accum: float = 0.0
var _last_drawn_pos: Vector3 = Vector3(INF, INF, INF)
var _last_drawn_yaw: float = -999.0
var _radar_dirty: bool = true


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
	var anim_dirty := false
	var i := _explosion_pings.size() - 1
	while i >= 0:
		_explosion_pings[i]["age"] = float(_explosion_pings[i]["age"]) + delta
		anim_dirty = true
		if float(_explosion_pings[i]["age"]) >= float(_explosion_pings[i]["duration"]):
			_explosion_pings.remove_at(i)
		i -= 1
	if _supply_drop_active or _game_mode == "domination":
		_marker_anim_time += delta
		anim_dirty = true
	_redraw_accum += delta
	if (anim_dirty or _radar_dirty) and _redraw_accum >= 0.05:
		_redraw_accum = 0.0
		_radar_dirty = false
		_last_drawn_pos = player_pos
		_last_drawn_yaw = player_yaw
		queue_redraw()


# ---------------------------------------------------------------------------
# Public API (100% Backward Compatible)
# ---------------------------------------------------------------------------
func update_radar(p_pos: Vector3, p_yaw: float, entity_list: Array = []) -> void:
	if p_pos.is_finite():
		player_pos = p_pos
	if is_finite(p_yaw):
		player_yaw = p_yaw
	entities = entity_list
	var pos_moved: bool = player_pos.distance_squared_to(_last_drawn_pos) > 0.16
	var yaw_moved: bool = absf(wrapf(player_yaw - _last_drawn_yaw, -PI, PI)) > 0.02
	if pos_moved or yaw_moved:
		_last_drawn_pos = player_pos
		_last_drawn_yaw = player_yaw
		_redraw_accum = 0.0
		_radar_dirty = false
		queue_redraw()
	else:
		_radar_dirty = true


func set_landmarks(landmarks: Array) -> void:
	custom_landmarks = landmarks
	_radar_dirty = false
	queue_redraw()


func add_explosion_ping(world_pos: Vector3, radius: float = 7.2) -> void:
	if not world_pos.is_finite() or not is_finite(radius):
		return
	_explosion_pings.append({
		"pos": world_pos,
		"radius": maxf(radius, 3.8),
		"age": 0.0,
		"duration": 1.45,
	})
	while _explosion_pings.size() > MAX_EXPLOSION_PINGS:
		_explosion_pings.pop_front()
	_redraw_accum = 0.0
	_radar_dirty = false
	queue_redraw()


func set_grapple_anchor(active: bool, world_pos: Vector3 = Vector3.ZERO) -> void:
	if not world_pos.is_finite():
		_grapple_active = false
		return
	_grapple_active = active
	_grapple_pos = world_pos


func clear_pings() -> void:
	_explosion_pings.clear()
	_grapple_active = false
	_supply_drop_active = false
	_supply_drop_state = ""
	queue_redraw()


func set_game_mode(mode: String) -> void:
	var norm := mode.strip_edges().to_lower()
	if norm == "":
		norm = "ffa"
	if _game_mode != norm:
		_game_mode = norm
		if _game_mode != "domination":
			_domination_owners.clear()
			_domination_points_state.clear()
		queue_redraw()


func set_domination_points(points_state: Array) -> void:
	_domination_points_state.clear()
	for raw_p in points_state:
		if raw_p is Dictionary:
			var pd := (raw_p as Dictionary).duplicate()
			_domination_points_state.append(pd)
			var pid := str(pd.get("id", "")).strip_edges()
			if pid != "":
				_domination_owners[pid] = int(pd.get("owner", -1))
	queue_redraw()


func set_supply_drop_marker(active: bool, pos: Vector3, state: String = "") -> void:
	if not active or not pos.is_finite():
		if _supply_drop_active:
			_supply_drop_active = false
			_supply_drop_state = ""
			queue_redraw()
		return
	_supply_drop_active = true
	_supply_drop_pos = pos
	_supply_drop_state = state.strip_edges().to_lower()
	queue_redraw()


func set_updraft_vents(positions: Array) -> void:
	_updraft_vents.clear()
	for raw_p in positions:
		if raw_p is Vector3:
			var v := raw_p as Vector3
			if v.is_finite():
				_updraft_vents.append(v)
		elif raw_p is Dictionary:
			var pv: Variant = (raw_p as Dictionary).get("pos", null)
			if pv is Vector3 and (pv as Vector3).is_finite():
				_updraft_vents.append(pv as Vector3)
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


func _on_domination_updated(point_id: String, owner_team: int, progress: float) -> void:
	_domination_owners[point_id] = owner_team
	for pt in _domination_points_state:
		if str(pt.get("id", "")) == point_id:
			pt["owner"] = owner_team
			pt["progress"] = progress
	if _game_mode == "domination":
		queue_redraw()


# ---------------------------------------------------------------------------
# Crisp Tactical Radar Rendering
# ---------------------------------------------------------------------------
func _world_to_radar(world_xz: Vector2, center: Vector2, radius_px: float) -> Vector2:
	var rel := world_xz - Vector2(player_pos.x, player_pos.z)
	var px_per_meter := radius_px / RADAR_WORLD_RADIUS
	return center + rel * px_per_meter


func _draw() -> void:
	if not player_pos.is_finite() or not is_finite(player_yaw):
		return
	var legend_reserve := 20.0
	var radar_diam := minf(size.x, size.y - legend_reserve)
	var r := radar_diam * 0.5 - 6.0
	if r < 24.0 or not is_finite(r):
		return
	var center := Vector2(size.x * 0.5, radar_diam * 0.5 + 1.0)
	if not center.is_finite():
		return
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
	_draw_updraft_vents(center, inner_r)
	if _game_mode == "domination":
		_draw_domination_zones(center, inner_r, px_per_m)
	if _supply_drop_active:
		_draw_supply_drop_beacon(center, inner_r)

	# 3. Active Explosion Rings (Amber -> Crimson pulse)
	for ping in _explosion_pings:
		var p_raw: Variant = ping.get("pos", null)
		if not (p_raw is Vector3) or not (p_raw as Vector3).is_finite():
			continue
		var p_world := p_raw as Vector3
		var p_screen := _world_to_radar(Vector2(p_world.x, p_world.z), center, inner_r)
		if not p_screen.is_finite():
			continue
		var age := float(ping["age"])
		var dur := maxf(0.01, float(ping["duration"]))
		var t := clampf(age / dur, 0.0, 1.0)
		var dist := p_screen.distance_to(center)
		if dist < inner_r + 12.0:
			var ring_r := lerpf(3.0, maxf(9.0, float(ping["radius"]) * px_per_m * 1.85), 1.0 - pow(1.0 - t, 2.2))
			var alpha := (1.0 - t) * 0.94
			var clipped_pos := p_screen
			if dist > inner_r - 2.0 and dist > 0.001:
				clipped_pos = center + ((p_screen - center) / dist) * (inner_r - 2.0)
				ring_r = minf(ring_r, 7.5)
			var ring_col := COL_GOLD.lerp(COL_HUMAN_ENEMY, t)
			ring_col.a = alpha
			draw_arc(clipped_pos, minf(ring_r, inner_r * 0.42), 0.0, TAU, 28, ring_col, 1.8, true)
			draw_circle(clipped_pos, 2.2 * (1.0 - t * 0.5), Color(COL_WHITE.r, COL_WHITE.g, COL_WHITE.b, alpha))

	# 4. Grapple Anchor Tether & Diamond
	if _grapple_active and _grapple_pos.is_finite():
		var gp := _world_to_radar(Vector2(_grapple_pos.x, _grapple_pos.z), center, inner_r)
		if gp.is_finite():
			var g_rel := gp - center
			var g_len := g_rel.length()
			if g_len > inner_r - 5.0 and g_len > 0.001:
				gp = center + (g_rel / g_len) * (inner_r - 5.0)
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
		if not _read_flag(ed.get("alive", true), true):
			continue
		if _read_flag(ed.get("is_player", false), false):
			continue
		var e_pos_raw: Variant = ed.get("pos", null)
		if e_pos_raw is Vector3:
			if not (e_pos_raw as Vector3).is_finite():
				continue
		elif e_pos_raw is Vector2:
			if not (e_pos_raw as Vector2).is_finite():
				continue
		else:
			continue
		if _is_entity_bot(ed):
			bot_ents.append(ed)
		else:
			human_ents.append(ed)

	for ed in bot_ents:
		var sp := _project_entity_pos(ed, center, inner_r, 4.5)
		if not sp.is_finite():
			continue
		var is_ally := _is_entity_ally(ed)
		var dot_col := COL_BOT_ALLY if is_ally else COL_BOT_ENEMY
		draw_circle(sp, 3.9, Color(0.02, 0.03, 0.05, 0.76))
		draw_circle(sp, 3.0, dot_col)

	for ed in human_ents:
		var sp := _project_entity_pos(ed, center, inner_r, 6.0)
		if not sp.is_finite():
			continue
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
	var raw_fwd := Vector2(-sin(player_yaw), -cos(player_yaw))
	var fwd_2d := raw_fwd.normalized() if (raw_fwd.is_finite() and raw_fwd.length_squared() > 0.0001) else Vector2.UP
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


static func _read_flag(val: Variant, fallback: bool = false) -> bool:
	return val if val is bool else fallback


func _project_entity_pos(ent: Dictionary, center: Vector2, inner_r: float, margin: float) -> Vector2:
	var e_pos_v: Variant = ent.get("pos", null)
	var e_xz := Vector2.ZERO
	if e_pos_v is Vector3:
		var v3 := e_pos_v as Vector3
		if not v3.is_finite():
			return center
		e_xz = Vector2(v3.x, v3.z)
	elif e_pos_v is Vector2:
		var v2 := e_pos_v as Vector2
		if not v2.is_finite():
			return center
		e_xz = v2
	else:
		return center
	if not e_xz.is_finite():
		return center
	var sp := _world_to_radar(e_xz, center, inner_r)
	if not sp.is_finite():
		return center
	var rel := sp - center
	var rel_len := rel.length()
	if not is_finite(rel_len):
		return center
	var max_r := maxf(1.0, inner_r - margin)
	if rel_len > max_r and rel_len > 0.001:
		sp = center + (rel / rel_len) * max_r
	return sp


func _is_entity_bot(ent: Dictionary) -> bool:
	var is_bot_v: Variant = ent.get("is_bot", null)
	if is_bot_v is bool:
		return is_bot_v
	var eid := str(ent.get("id", ""))
	if eid.begins_with("peer_") or str(ent.get("state", "")) == "remote":
		return false
	return true


func _draw_campus_roads(center: Vector2, inner_r: float) -> void:
	var rw := float(_GameConfig.ROADS.get("road_width", 8.4))
	var half_rw := rw * 0.5

	# East-West roads: 勤奋路, 红专路, 瀚海路, 中直路
	var qinfen_z := float(_GameConfig.ROADS.get("qinfen_z", -11.5))
	_draw_clipped_world_rect(Rect2(-82.0, qinfen_z - half_rw, 162.0, rw), COL_ROAD, center, inner_r)

	var hongzhuan_z := float(_GameConfig.ROADS.get("hongzhuan_z", 93.0))
	_draw_clipped_world_rect(Rect2(-82.0, hongzhuan_z - half_rw, 210.0, rw), COL_ROAD, center, inner_r)

	var hanhai_z := float(_GameConfig.ROADS.get("hanhai_z", -93.8))
	_draw_clipped_world_rect(Rect2(-88.0, hanhai_z - half_rw, 170.0, rw), COL_ROAD, center, inner_r)

	var zhongzhi_z := float(_GameConfig.ROADS.get("zhongzhi_z", 44.5))
	_draw_clipped_world_rect(Rect2(-214.0, zhongzhi_z - half_rw, 140.0, rw), COL_ROAD, center, inner_r)

	# North-South roads: 郭沫若路, 天使路, 樱花大道
	var guomoruo_x := float(_GameConfig.ROADS.get("guomoruo_x", -77.6))
	_draw_clipped_world_rect(Rect2(guomoruo_x - half_rw, -98.0, rw, 255.0), COL_ROAD, center, inner_r)

	var tianshi_x := float(_GameConfig.ROADS.get("tianshi_x", 75.3))
	_draw_clipped_world_rect(Rect2(tianshi_x - half_rw, -98.0, rw, 255.0), COL_ROAD, center, inner_r)

	var vistas: Dictionary = _GameConfig.LANDMARKS.get("vistas", {}) as Dictionary
	var cherry_x := float(vistas.get("cherry_avenue_x", 0.0))
	_draw_clipped_world_rect(Rect2(cherry_x - half_rw, -244.0, rw, 152.0), COL_ROAD, center, inner_r)

	# Subtle campus road labels inside radar disc bounds
	var road_col := Color(0.84, 0.88, 0.94, 0.46)
	_draw_landmark_label(Vector2(cherry_x, -152.0), "樱花大道", center, inner_r, road_col)
	_draw_landmark_label(Vector2(-132.0, zhongzhi_z), "中直路", center, inner_r, road_col)
	_draw_landmark_label(Vector2(tianshi_x, 45.0), "天使路", center, inner_r, road_col)
	_draw_landmark_label(Vector2(-24.0, qinfen_z), "勤奋路", center, inner_r, road_col)
	_draw_landmark_label(Vector2(34.0, hongzhuan_z), "红专路", center, inner_r, road_col)


func _draw_campus_landmarks(center: Vector2, inner_r: float) -> void:
	var lm := _GameConfig.LANDMARKS

	# Guo Moruo Plaza lawn tint & Glasses Lake basins
	_draw_clipped_world_rect(lm["guo_moruo_plaza"]["bounds"] as Rect2, Color(0.24, 0.56, 0.30, 0.12), center, inner_r)
	_draw_clipped_world_rect(Rect2(13.0, -183.0, 50.0, 61.0), COL_WATER, center, inner_r)
	_draw_clipped_world_rect(Rect2(-54.0, -172.0, 41.0, 54.0), COL_WATER, center, inner_r)

	var label_queue: Array[Dictionary] = []

	if not custom_landmarks.is_empty():
		var has_west_gate := false
		var has_north_gate := false
		var has_statue := false
		for raw_item in custom_landmarks:
			if not (raw_item is Dictionary):
				continue
			var item := raw_item as Dictionary
			var lid := str(item.get("id", "")).to_lower()
			var lname := str(item.get("name", ""))
			var llabel := str(item.get("label", ""))
			var kind := str(item.get("kind", "building")).to_lower()

			if lid.contains("west_gate") or lid.contains("west_main_gate") or lname.contains("西大门") or llabel.contains("西大门"):
				has_west_gate = true
			if lid.contains("north_gate") or lname.contains("老北门") or llabel.contains("老北门"):
				has_north_gate = true
			if lid == "guo_moruo_statue":
				has_statue = true

			var draw_col := COL_BRICK
			var raw_col_v: Variant = item.get("color", null)
			if kind == "water":
				draw_col = COL_WATER
			elif kind == "vista":
				draw_col = COL_STONE
			elif kind == "monument":
				if lid == "guo_moruo_statue":
					draw_col = COL_GOLD
				elif raw_col_v is Color:
					var mc := raw_col_v as Color
					draw_col = Color(mc.r, mc.g, mc.b, 0.62)
				else:
					draw_col = COL_STONE
			elif raw_col_v is Color:
				var bc := raw_col_v as Color
				draw_col = Color(bc.r, bc.g, bc.b, 0.56)

			var rect_v: Variant = item.get("rect", null)
			if rect_v is Rect2 and lid != "guo_moruo_statue":
				_draw_clipped_world_rect(rect_v as Rect2, draw_col, center, inner_r)

			var pos_xz := Vector2.ZERO
			var has_pos := false
			var pos_v: Variant = item.get("pos", null)
			if pos_v is Vector3:
				pos_xz = Vector2((pos_v as Vector3).x, (pos_v as Vector3).z)
				has_pos = true
			elif pos_v is Vector2:
				pos_xz = pos_v as Vector2
				has_pos = true
			elif rect_v is Rect2:
				pos_xz = (rect_v as Rect2).get_center()
				has_pos = true

			if lid == "guo_moruo_statue" and has_pos:
				_draw_statue_diamond(pos_xz, center, inner_r)

			if llabel != "" and has_pos and lid != "guo_moruo_statue":
				var lbl_col := Color(1.0, 0.96, 0.92, 0.90) if kind == "building" else Color(0.92, 0.94, 0.98, 0.80)
				label_queue.append({"pos": pos_xz, "text": llabel, "col": lbl_col})

		# Supplement First Teaching Building central hall & side wing heads for crisp silhouette
		var yj := lm["first_teaching_building"] as Dictionary
		for part: String in ["central_hall", "west_head", "east_head"]:
			_draw_clipped_world_rect(yj[part] as Rect2, COL_BRICK, center, inner_r)

		if not has_statue:
			_draw_statue_diamond(Vector2.ZERO, center, inner_r)

		var vistas := lm.get("vistas", {}) as Dictionary
		if not has_west_gate:
			var wg_v: Variant = vistas.get("west_main_gate", Vector3(-205.6, 0.0, 29.6))
			var wg_xz := Vector2((wg_v as Vector3).x, (wg_v as Vector3).z) if wg_v is Vector3 else Vector2(-205.6, 29.6)
			_draw_clipped_world_rect(Rect2(wg_xz.x - 6.0, wg_xz.y - 8.5, 12.0, 17.0), COL_BRICK, center, inner_r)
			label_queue.append({"pos": wg_xz, "text": "西大门", "col": Color(1.0, 0.96, 0.92, 0.90)})

		if not has_north_gate:
			var ng_v: Variant = vistas.get("old_north_gate", Vector3(-1.1, 0.0, -241.3))
			var ng_xz := Vector2((ng_v as Vector3).x, (ng_v as Vector3).z) if ng_v is Vector3 else Vector2(-1.1, -241.3)
			_draw_clipped_world_rect(Rect2(ng_xz.x - 10.5, ng_xz.y - 3.8, 21.0, 7.6), COL_BRICK, center, inner_r)
			label_queue.append({"pos": ng_xz, "text": "老北门", "col": Color(1.0, 0.96, 0.92, 0.90)})
	else:
		# Fallback when MinimapControl is used standalone without set_landmarks()
		_draw_clipped_world_rect(lm["guo_moruo_plaza"]["reflecting_basin"] as Rect2, COL_WATER, center, inner_r)

		var h2o := lm["h2o_auditorium"] as Dictionary
		_draw_clipped_world_rect(h2o["pond_rect"] as Rect2, COL_WATER, center, inner_r)
		_draw_clipped_world_rect(h2o["main_box"] as Rect2, COL_BRICK, center, inner_r)
		_draw_clipped_world_rect(h2o["lobby_box"] as Rect2, COL_STONE, center, inner_r)
		label_queue.append({"pos": Vector2(104.0, 21.6), "text": "水上报告厅", "col": Color(0.94, 0.96, 1.0, 0.88)})

		var yj := lm["first_teaching_building"] as Dictionary
		for part: String in ["main_spine", "central_hall", "west_wing", "west_head", "east_wing", "east_head"]:
			_draw_clipped_world_rect(yj[part] as Rect2, COL_BRICK, center, inner_r)
		label_queue.append({"pos": Vector2(0.0, -68.4), "text": "一教", "col": Color(1.0, 0.96, 0.92, 0.90)})

		var lib := lm["old_library"] as Dictionary
		for part: String in ["center_block", "west_wing", "east_wing"]:
			_draw_clipped_world_rect(lib[part] as Rect2, COL_BRICK, center, inner_r)
		var new_lib := lm["new_library_crown"] as Dictionary
		_draw_clipped_world_rect(new_lib["bounds"] as Rect2, COL_STONE, center, inner_r)
		label_queue.append({"pos": Vector2(2.0, 134.0), "text": "老图书馆", "col": Color(1.0, 0.96, 0.92, 0.90)})

		var cafe := lm["ustc_1958_cafe"] as Dictionary
		_draw_clipped_world_rect(cafe["bounds"] as Rect2, COL_STONE, center, inner_r)
		label_queue.append({"pos": Vector2(-44.45, 3.35), "text": "1958咖啡", "col": Color(0.94, 0.90, 0.82, 0.86)})

		var vistas := lm.get("vistas", {}) as Dictionary
		var sgy_rect := vistas.get("scgy_building", Rect2(88.5, 49.9, 16.3, 49.0)) as Rect2
		_draw_clipped_world_rect(sgy_rect, COL_BRICK, center, inner_r)
		label_queue.append({"pos": sgy_rect.get_center(), "text": "少年班", "col": Color(1.0, 0.96, 0.92, 0.90)})

		var erj_rect := Rect2(124.0, 58.0, 35.0, 44.0)
		_draw_clipped_world_rect(erj_rect, COL_STONE, center, inner_r)
		label_queue.append({"pos": erj_rect.get_center(), "text": "二教", "col": Color(0.94, 0.96, 1.0, 0.86)})

		var wg_v: Variant = vistas.get("west_main_gate", Vector3(-205.6, 0.0, 29.6))
		var wg_xz := Vector2((wg_v as Vector3).x, (wg_v as Vector3).z) if wg_v is Vector3 else Vector2(-205.6, 29.6)
		_draw_clipped_world_rect(Rect2(wg_xz.x - 6.0, wg_xz.y - 8.5, 12.0, 17.0), COL_BRICK, center, inner_r)
		label_queue.append({"pos": wg_xz, "text": "西大门", "col": Color(1.0, 0.96, 0.92, 0.90)})

		_draw_statue_diamond(Vector2.ZERO, center, inner_r)

	label_queue.append({"pos": Vector2(36.0, -152.0), "text": "眼镜湖", "col": Color(0.72, 0.90, 1.0, 0.78)})

	for lbl in label_queue:
		_draw_landmark_label(lbl["pos"] as Vector2, str(lbl["text"]), center, inner_r, lbl["col"] as Color)


func _draw_statue_diamond(world_xz: Vector2, center: Vector2, inner_r: float) -> void:
	var stat_p := _world_to_radar(world_xz, center, inner_r)
	if stat_p.distance_to(center) < inner_r - 6.0:
		var d_pts := PackedVector2Array([
			stat_p + Vector2(0.0, -4.0),
			stat_p + Vector2(4.0, 0.0),
			stat_p + Vector2(0.0, 4.0),
			stat_p + Vector2(-4.0, 0.0),
		])
		_Kit.Poly.safe_fill(self, d_pts, COL_GOLD)


func _draw_landmark_label(world_xz: Vector2, text: String, center: Vector2, inner_r: float, col: Color) -> void:
	if _cjk_font == null or text == "":
		return
	var p := _world_to_radar(world_xz, center, inner_r)
	var text_w := _cjk_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
	if text_w < 4.0:
		text_w = float(text.length()) * 8.5
	var margin_r := maxf(15.0, text_w * 0.5 + 3.0)
	if p.distance_to(center) > maxf(0.0, inner_r - margin_r):
		return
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
		if edge.length_squared() < 0.000001:
			continue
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
	var is_ally_v: Variant = ent.get("is_ally", null)
	if is_ally_v is bool:
		return is_ally_v
	var team_val: Variant = ent.get("team", "red")
	if team_val == null:
		return false
	if team_val is int:
		return int(team_val) == _GameConfig.TEAM_DEFENDERS
	var t_str := str(team_val).to_lower()
	return t_str == "blue" or t_str == "defender" or t_str == "ally"


func _draw_domination_zones(center: Vector2, inner_r: float, px_per_m: float) -> void:
	var state_by_id: Dictionary = {}
	for pt in _domination_points_state:
		var pid := str(pt.get("id", "")).strip_edges()
		if pid != "":
			state_by_id[pid] = pt

	for cfg in _DominationManager.DOMINATION_POINTS:
		var pid := str(cfg.get("id", "A")).strip_edges()
		var st: Dictionary = state_by_id.get(pid, {}) as Dictionary
		var p_world: Vector3 = st.get("pos", cfg.get("pos", Vector3.ZERO)) as Vector3
		var z_radius_m := maxf(2.0, float(st.get("radius", cfg.get("radius", 8.0))))
		var own := int(st.get("owner", _domination_owners.get(pid, -1)))
		var contested := bool(st.get("contested", false))

		var z_col := Color(0.902, 0.827, 0.588, 1.0) # Neutral Ivory-Gold
		if contested:
			var pulse := 0.5 + 0.5 * sin(_marker_anim_time * 7.5)
			z_col = Color(0.961, 0.620, 0.043, 1.0).lerp(Color(1.0, 0.86, 0.40, 1.0), pulse * 0.45)
		elif own == 0:
			z_col = Color(0.231, 0.510, 0.965, 1.0)
		elif own == 1:
			z_col = Color(0.937, 0.267, 0.267, 1.0)

		var sp := _world_to_radar(Vector2(p_world.x, p_world.z), center, inner_r)
		if not sp.is_finite():
			continue
		var rel := sp - center
		var dist := rel.length()
		var edge_r := maxf(4.0, inner_r - 7.5)
		if dist <= inner_r - 3.0:
			var draw_r := clampf(z_radius_m * px_per_m, 5.0, inner_r * 0.26)
			draw_circle(sp, draw_r, Color(z_col.r, z_col.g, z_col.b, 0.22))
			draw_arc(sp, draw_r, 0.0, TAU, 28, Color(z_col.r, z_col.g, z_col.b, 0.92), 1.4, true)
			if _cjk_font != null:
				draw_string(_cjk_font, sp + Vector2(-4.0, 4.0), pid, HORIZONTAL_ALIGNMENT_CENTER, 8.0, 9, Color(0.0, 0.0, 0.0, 0.88))
				draw_string(_cjk_font, sp + Vector2(-4.0, 3.2), pid, HORIZONTAL_ALIGNMENT_CENTER, 8.0, 9, COL_WHITE)
		elif dist > 0.001:
			var clamped_p := center + (rel / dist) * edge_r
			draw_circle(clamped_p, 6.0, Color(0.03, 0.04, 0.06, 0.86))
			draw_arc(clamped_p, 6.0, 0.0, TAU, 18, Color(z_col.r, z_col.g, z_col.b, 0.95), 1.4, true)
			if _cjk_font != null:
				draw_string(_cjk_font, clamped_p + Vector2(-4.0, 3.2), pid, HORIZONTAL_ALIGNMENT_CENTER, 8.0, 8, z_col)


func _draw_supply_drop_beacon(center: Vector2, inner_r: float) -> void:
	if not _supply_drop_pos.is_finite():
		return
	var sp := _world_to_radar(Vector2(_supply_drop_pos.x, _supply_drop_pos.z), center, inner_r)
	if not sp.is_finite():
		return
	var rel := sp - center
	var dist := rel.length()
	var max_r := maxf(2.0, inner_r - 6.0)
	if dist > max_r and dist > 0.001:
		sp = center + (rel / dist) * max_r

	var pulse := 0.5 + 0.5 * sin(_marker_anim_time * 5.2)
	var ring_r := lerpf(5.8, 9.2, pulse)
	var ring_alpha := lerpf(0.85, 0.25, pulse)
	draw_arc(sp, ring_r, 0.0, TAU, 20, Color(COL_GOLD.r, COL_GOLD.g, COL_GOLD.b, ring_alpha), 1.3, true)

	var dr := 4.8
	var outer_d := PackedVector2Array([
		sp + Vector2(0.0, -dr - 1.2), sp + Vector2(dr + 1.2, 0.0),
		sp + Vector2(0.0, dr + 1.2), sp + Vector2(-dr - 1.2, 0.0),
	])
	var inner_d := PackedVector2Array([
		sp + Vector2(0.0, -dr), sp + Vector2(dr, 0.0),
		sp + Vector2(0.0, dr), sp + Vector2(-dr, 0.0),
	])
	_Kit.Poly.safe_fill(self, outer_d, Color(0.02, 0.03, 0.05, 0.92))
	_Kit.Poly.safe_fill(self, inner_d, COL_GOLD)
	draw_circle(sp, 1.5, COL_WHITE)


func _draw_updraft_vents(center: Vector2, inner_r: float) -> void:
	if _updraft_vents.is_empty():
		return
	var cyan_col := Color(0.24, 0.90, 1.0, 0.80)
	var shadow_col := Color(0.02, 0.04, 0.06, 0.72)
	for vpos in _updraft_vents:
		if not vpos.is_finite():
			continue
		var sp := _world_to_radar(Vector2(vpos.x, vpos.z), center, inner_r)
		if not sp.is_finite() or sp.distance_to(center) > inner_r - 5.0:
			continue
		var top_chev := PackedVector2Array([
			sp + Vector2(-3.2, 0.2), sp + Vector2(0.0, -3.0), sp + Vector2(3.2, 0.2)
		])
		var bot_chev := PackedVector2Array([
			sp + Vector2(-3.2, 3.0), sp + Vector2(0.0, -0.2), sp + Vector2(3.2, 3.0)
		])
		draw_polyline(top_chev, shadow_col, 2.2, true)
		draw_polyline(top_chev, cyan_col, 1.25, true)
		draw_polyline(bot_chev, shadow_col, 2.2, true)
		draw_polyline(bot_chev, Color(cyan_col.r, cyan_col.g, cyan_col.b, 0.58), 1.15, true)

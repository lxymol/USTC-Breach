class_name DominationManager
extends Node3D
## Authoritative & Client-Interpolated 3-Point Domination Mode Manager for Campus Fight.
## Uses GameConfig.DOMINATION_POINTS (A: 一教前庭, B: 郭沫若广场, C: 天使路/水上报告厅).
## Builds pure-visual 3D holographic capture rings, rising perimeter energy curtains, and
## floating glowing A/B/C world beacons with zero physics colliders.

const GameConfigScript = preload("res://scripts/core/game_config.gd")

const DOMINATION_POINTS: Array[Dictionary] = [
	{"id": "A", "name": "一教前庭", "pos": Vector3(0.0, 0.0, -40.0), "radius": 8.0},
	{"id": "B", "name": "国旗台", "pos": Vector3(0.4, 0.0, 83.0), "radius": 9.2},
	{"id": "C", "name": "水报·少院", "pos": Vector3(92.5, 0.0, 44.95), "radius": 4.8},
]

const COLOR_NEUTRAL: Color = Color(0.902, 0.827, 0.588, 1.0)    # #E6D396 Ivory-Gold
const COLOR_BLUE: Color = Color(0.231, 0.510, 0.965, 1.0)       # #3B82F6 USTC Cobalt Blue
const COLOR_RED: Color = Color(0.937, 0.267, 0.267, 1.0)        # #EF4444 Raiders Crimson Red
const COLOR_CONTESTED: Color = Color(0.961, 0.620, 0.043, 1.0)  # #F59E0B Pulsing Amber

const VERTICAL_TOLERANCE: float = 6.5
const BASE_CAPTURE_RATE: float = 0.16
const ALLY_BONUS_RATE: float = 0.05
const MAX_CAPTURE_RATE: float = 0.30
const SCORE_TICK_INTERVAL: float = 2.0
const SCORE_PER_HELD_ZONE: int = 5
const CAPTURE_PERSONAL_BONUS: int = 150
const CLIENT_INTERP_SPEED: float = 8.0

var _points: Array[Dictionary] = []
var _points_by_id: Dictionary = {}
var _visual_root: Node3D = null
var _ring_shader: Shader = null
var _curtain_shader: Shader = null

var _score_tick_accum: float = 0.0
var _anim_time: float = 0.0
var _client_interp_active: bool = false
var _initialized: bool = false


func _ready() -> void:
	name = "DominationManager"
	if not _initialized:
		initialize()


func _exit_tree() -> void:
	cleanup()


func _events() -> Node:
	if not is_inside_tree():
		return null
	return get_node_or_null("/root/GameEvents")


func _assets() -> Node:
	if not is_inside_tree():
		return null
	return get_node_or_null("/root/AssetLibrary")


func initialize() -> void:
	if _initialized and is_instance_valid(_visual_root):
		reset()
		return

	cleanup()
	_ensure_shaders()

	_visual_root = Node3D.new()
	_visual_root.name = "DominationVisuals"
	add_child(_visual_root)

	_points.clear()
	_points_by_id.clear()
	_score_tick_accum = 0.0
	_anim_time = 0.0
	_client_interp_active = false

	var pts_cfg: Array[Dictionary] = DOMINATION_POINTS
	for cfg in pts_cfg:
		var pt_id: String = str(cfg.get("id", "A")).strip_edges()
		var raw_name: String = str(cfg.get("name", pt_id))
		var pt_name: String = raw_name.replace(" / ", "/")
		var pt_pos: Vector3 = cfg.get("pos", Vector3.ZERO) as Vector3
		var pt_radius: float = maxf(1.0, float(cfg.get("radius", 8.0)))

		var visuals: Dictionary = _build_point_visuals(pt_id, pt_pos, pt_radius)
		var entry: Dictionary = {
			"id": pt_id,
			"name": pt_name,
			"pos": pt_pos,
			"radius": pt_radius,
			"owner": -1,
			"capturing": -1,
			"progress": 0.0,
			"visual_progress": 0.0,
			"target_progress": 0.0,
			"last_emitted_owner": -1,
			"last_emitted_progress": 0.0,
			"contested": false,
			"blue_count": 0,
			"red_count": 0,
			"current_color": COLOR_NEUTRAL,
			"visuals": visuals,
		}
		_points.append(entry)
		_points_by_id[pt_id] = entry

	_points.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a.get("id", "")) < str(b.get("id", ""))
	)
	_initialized = true
	_sync_all_point_visuals(0.0, true)


func reset() -> void:
	if not _initialized or _points.is_empty():
		initialize()
		return

	_score_tick_accum = 0.0
	_client_interp_active = false
	var ge := _events()
	for pt in _points:
		pt["owner"] = -1
		pt["capturing"] = -1
		pt["progress"] = 0.0
		pt["visual_progress"] = 0.0
		pt["target_progress"] = 0.0
		pt["last_emitted_owner"] = -1
		pt["last_emitted_progress"] = 0.0
		pt["contested"] = false
		pt["blue_count"] = 0
		pt["red_count"] = 0
		pt["current_color"] = COLOR_NEUTRAL
		if ge != null and ge.has_signal("domination_point_updated"):
			ge.emit_signal("domination_point_updated", str(pt["id"]), -1, 0.0)
	_sync_all_point_visuals(0.0, true)


func cleanup() -> void:
	_initialized = false
	_client_interp_active = false
	_score_tick_accum = 0.0
	_points.clear()
	_points_by_id.clear()

	if is_instance_valid(_visual_root):
		var vr: Node3D = _visual_root
		_visual_root = null
		if vr.get_parent() == self:
			remove_child(vr)
		if not vr.is_queued_for_deletion():
			vr.free()
	else:
		_visual_root = null

	_ring_shader = null
	_curtain_shader = null


func _process(delta: float) -> void:
	if not _initialized or _points.is_empty():
		return

	_anim_time += delta
	if _client_interp_active:
		var ge := _events()
		var t_lerp: float = clampf(CLIENT_INTERP_SPEED * delta, 0.0, 1.0)
		for pt in _points:
			var cur_vis: float = float(pt["visual_progress"])
			var tgt: float = float(pt["target_progress"])
			var next_vis: float = lerpf(cur_vis, tgt, t_lerp)
			if absf(tgt - next_vis) < 0.002:
				next_vis = tgt
			pt["visual_progress"] = next_vis

			var cur_owner: int = int(pt["owner"])
			var last_owner: int = int(pt["last_emitted_owner"])
			var last_prog: float = float(pt["last_emitted_progress"])
			if cur_owner != last_owner or absf(next_vis - last_prog) > 0.02:
				pt["last_emitted_owner"] = cur_owner
				pt["last_emitted_progress"] = next_vis
				if ge != null and ge.has_signal("domination_point_updated"):
					ge.emit_signal("domination_point_updated", str(pt["id"]), cur_owner, next_vis)

	_sync_all_point_visuals(delta, false)


func tick(dt: float, actors: Array) -> Dictionary:
	if not _initialized or _points.is_empty():
		initialize()

	_client_interp_active = false
	var step_dt: float = maxf(0.0, dt)
	var ge := _events()
	var captures: Array = []

	for pt in _points:
		var pt_id: String = str(pt["id"])
		var pt_name: String = str(pt["name"])
		var pt_pos: Vector3 = pt["pos"] as Vector3
		var radius: float = float(pt["radius"])

		var blue_ids: Array[String] = []
		var red_ids: Array[String] = []

		for raw_actor in actors:
			var info: Dictionary = _extract_actor_info(raw_actor)
			if not bool(info.get("valid", false)) or not bool(info.get("alive", false)):
				continue
			var team_idx: int = int(info.get("team", -1))
			if team_idx != 0 and team_idx != 1:
				continue
			var apos: Vector3 = info.get("pos", Vector3.ZERO) as Vector3
			var horiz_dist: float = Vector2(apos.x - pt_pos.x, apos.z - pt_pos.z).length()
			if horiz_dist <= radius and absf(apos.y - pt_pos.y) <= VERTICAL_TOLERANCE:
				var aid: String = str(info.get("actor_id", ""))
				if team_idx == 0:
					blue_ids.append(aid)
				else:
					red_ids.append(aid)

		var blue_cnt: int = blue_ids.size()
		var red_cnt: int = red_ids.size()
		pt["blue_count"] = blue_cnt
		pt["red_count"] = red_cnt

		var prev_owner: int = int(pt["owner"])
		var prev_prog: float = float(pt["progress"])
		var new_owner: int = prev_owner
		var new_prog: float = prev_prog
		var is_contested: bool = (blue_cnt > 0 and red_cnt > 0)
		var capturing_team: int = -1

		if is_contested:
			pt["contested"] = true
			pt["capturing"] = -1
		elif blue_cnt > 0:
			pt["contested"] = false
			if prev_owner == 0 and prev_prog >= 1.0:
				capturing_team = -1
			else:
				capturing_team = 0
				var rate_b: float = minf(MAX_CAPTURE_RATE, BASE_CAPTURE_RATE + float(blue_cnt - 1) * ALLY_BONUS_RATE)
				new_prog = clampf(prev_prog + rate_b * step_dt, -1.0, 1.0)
				if prev_owner == 1 and new_prog >= 0.0:
					new_owner = -1
				if new_prog >= 1.0:
					new_prog = 1.0
					new_owner = 0
					capturing_team = -1
					if prev_owner != 0:
						captures.append({
							"point_id": pt_id,
							"point_name": pt_name,
							"new_owner": 0,
							"bonus": CAPTURE_PERSONAL_BONUS,
							"contributors": blue_ids,
						})
						if ge != null and ge.has_signal("sfx_requested"):
							ge.emit_signal("sfx_requested", "point_capture", pt_pos, 0.0, 1.0)
		elif red_cnt > 0:
			pt["contested"] = false
			if prev_owner == 1 and prev_prog <= -1.0:
				capturing_team = -1
			else:
				capturing_team = 1
				var rate_r: float = minf(MAX_CAPTURE_RATE, BASE_CAPTURE_RATE + float(red_cnt - 1) * ALLY_BONUS_RATE)
				new_prog = clampf(prev_prog - rate_r * step_dt, -1.0, 1.0)
				if prev_owner == 0 and new_prog <= 0.0:
					new_owner = -1
				if new_prog <= -1.0:
					new_prog = -1.0
					new_owner = 1
					capturing_team = -1
					if prev_owner != 1:
						captures.append({
							"point_id": pt_id,
							"point_name": pt_name,
							"new_owner": 1,
							"bonus": CAPTURE_PERSONAL_BONUS,
							"contributors": red_ids,
						})
						if ge != null and ge.has_signal("sfx_requested"):
							ge.emit_signal("sfx_requested", "point_capture", pt_pos, 0.0, 1.0)
		else:
			pt["contested"] = false
			capturing_team = -1

		pt["owner"] = new_owner
		pt["capturing"] = capturing_team
		pt["progress"] = new_prog
		pt["visual_progress"] = new_prog
		pt["target_progress"] = new_prog

		var last_owner: int = int(pt["last_emitted_owner"])
		var last_prog: float = float(pt["last_emitted_progress"])
		if new_owner != last_owner or absf(new_prog - last_prog) > 0.02:
			pt["last_emitted_owner"] = new_owner
			pt["last_emitted_progress"] = new_prog
			if ge != null and ge.has_signal("domination_point_updated"):
				ge.emit_signal("domination_point_updated", pt_id, new_owner, new_prog)

	var blue_delta: int = 0
	var red_delta: int = 0
	_score_tick_accum += step_dt
	while _score_tick_accum >= SCORE_TICK_INTERVAL:
		_score_tick_accum -= SCORE_TICK_INTERVAL
		for pt in _points:
			var own: int = int(pt["owner"])
			if own == 0:
				blue_delta += SCORE_PER_HELD_ZONE
			elif own == 1:
				red_delta += SCORE_PER_HELD_ZONE

	return {
		"blue_delta": blue_delta,
		"red_delta": red_delta,
		"captures": captures,
		"points": get_points_state(),
	}


func get_network_state() -> Array:
	var out: Array = []
	for pt in _points:
		out.append({
			"id": str(pt["id"]),
			"owner": int(pt["owner"]),
			"capturing": int(pt["capturing"]),
			"progress": snappedf(float(pt["progress"]), 0.002),
			"contested": bool(pt["contested"]),
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a.get("id", "")) < str(b.get("id", ""))
	)
	return out


func apply_network_state(dom_array: Array) -> void:
	if not _initialized or _points.is_empty():
		initialize()
	_client_interp_active = true
	var ge := _events()

	for raw_d in dom_array:
		if not (raw_d is Dictionary):
			continue
		var d := raw_d as Dictionary
		var pt_id: String = str(d.get("id", "")).strip_edges()
		if not _points_by_id.has(pt_id):
			continue
		var pt: Dictionary = _points_by_id[pt_id]
		var prev_owner: int = int(pt["owner"])
		var new_owner: int = int(d.get("owner", -1))
		var new_capturing: int = int(d.get("capturing", -1))
		var new_target: float = clampf(float(d.get("progress", 0.0)), -1.0, 1.0)
		var new_contested: bool = bool(d.get("contested", false))

		pt["owner"] = new_owner
		pt["capturing"] = new_capturing
		pt["contested"] = new_contested
		pt["progress"] = new_target
		pt["target_progress"] = new_target

		if new_owner != prev_owner:
			pt["last_emitted_owner"] = new_owner
			if ge != null and ge.has_signal("domination_point_updated"):
				ge.emit_signal("domination_point_updated", pt_id, new_owner, float(pt["visual_progress"]))


func get_points_state() -> Array:
	var out: Array = []
	for pt in _points:
		out.append({
			"id": str(pt["id"]),
			"name": str(pt["name"]),
			"pos": pt["pos"],
			"radius": float(pt["radius"]),
			"owner": int(pt["owner"]),
			"capturing": int(pt["capturing"]),
			"progress": float(pt["progress"]),
			"visual_progress": float(pt["visual_progress"]),
			"contested": bool(pt["contested"]),
			"blue_count": int(pt["blue_count"]),
			"red_count": int(pt["red_count"]),
		})
	return out


func get_player_zone_status(pos: Vector3) -> Dictionary:
	for pt in _points:
		var pt_pos: Vector3 = pt["pos"] as Vector3
		var radius: float = float(pt["radius"])
		var horiz_dist: float = Vector2(pos.x - pt_pos.x, pos.z - pt_pos.z).length()
		if horiz_dist <= radius and absf(pos.y - pt_pos.y) <= VERTICAL_TOLERANCE:
			return {
				"in_zone": true,
				"id": str(pt["id"]),
				"name": str(pt["name"]),
				"owner": int(pt["owner"]),
				"capturing": int(pt["capturing"]),
				"progress": float(pt["visual_progress"]),
				"contested": bool(pt["contested"]),
				"blue_count": int(pt["blue_count"]),
				"red_count": int(pt["red_count"]),
			}
	return {
		"in_zone": false,
		"id": "",
		"name": "",
		"owner": -1,
		"capturing": -1,
		"progress": 0.0,
		"contested": false,
		"blue_count": 0,
		"red_count": 0,
	}


# ---------------------------------------------------------------------------
# Actor Extraction Helpers (Release-Safe: is_instance_valid before is / as)
# ---------------------------------------------------------------------------
func _extract_actor_info(raw_actor: Variant) -> Dictionary:
	if raw_actor is Dictionary:
		var d := raw_actor as Dictionary
		var t_raw: Variant = d.get("team", d.get("team_id", -1))
		return {
			"valid": true,
			"alive": bool(d.get("alive", true)),
			"pos": d.get("pos", Vector3.ZERO),
			"team": _normalize_team_int(t_raw),
			"actor_id": str(d.get("actor_id", d.get("id", ""))),
		}

	if not is_instance_valid(raw_actor) or not (raw_actor is Node3D):
		return {"valid": false}

	var node := raw_actor as Node3D
	var alive_ok: bool = true
	if node.has_method("is_alive"):
		alive_ok = bool(node.call("is_alive"))
	else:
		var alive_prop: Variant = node.get("alive")
		if alive_prop is bool:
			alive_ok = bool(alive_prop)
		else:
			var hp_prop: Variant = node.get("hp")
			if hp_prop != null:
				alive_ok = float(hp_prop) > 0.0

	var team_val: Variant = node.get("team_id")
	var norm_team: int = _normalize_team_int(team_val)
	if norm_team < 0:
		norm_team = _normalize_team_int(node.get("team"))

	var aid_raw: Variant = node.get("actor_id")
	var aid: String = str(aid_raw) if aid_raw != null and str(aid_raw) != "" else str(node.name)

	return {
		"valid": true,
		"alive": alive_ok,
		"pos": node.global_position,
		"team": norm_team,
		"actor_id": aid,
	}


static func _normalize_team_int(val: Variant) -> int:
	if val is int:
		var iv := int(val)
		if iv == 0 or iv == 1:
			return iv
		return -1
	var s := str(val).strip_edges().to_lower()
	if s == "0" or s == "blue" or s == "defenders" or s == "ustc":
		return 0
	if s == "1" or s == "red" or s == "raiders":
		return 1
	return -1


# ---------------------------------------------------------------------------
# Pure-Visual 3D Holographic Rings, Perimeter Curtains & Floating Beacons
# ---------------------------------------------------------------------------
func _ensure_shaders() -> void:
	if _ring_shader == null:
		_ring_shader = Shader.new()
		_ring_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

uniform vec3 ring_color : source_color = vec3(0.902, 0.827, 0.588);
uniform float progress_abs : hint_range(0.0, 1.0) = 0.0;
uniform float pulse_speed = 2.0;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float ang = atan(p.y, p.x);
	float ang_norm = (ang + 3.14159265) / 6.2831853;

	float outer_ring = 1.0 - smoothstep(0.008, 0.040, abs(r - 0.965));
	float mid_ring = 1.0 - smoothstep(0.006, 0.024, abs(r - 0.885));
	float prog_band = (1.0 - smoothstep(0.010, 0.036, abs(r - 0.925))) * step(ang_norm, clamp(progress_abs, 0.02, 1.0));
	float ticks = step(0.55, sin(ang * 24.0 - TIME * pulse_speed)) * (1.0 - smoothstep(0.010, 0.045, abs(r - 0.84)));
	float inner_glow = (1.0 - smoothstep(0.65, 0.98, r)) * (0.04 + 0.06 * smoothstep(0.70, 0.98, r));

	float mask = clamp(outer_ring * 1.15 + mid_ring * 0.55 + prog_band * 0.95 + ticks * 0.65 + inner_glow, 0.0, 1.0);
	mask *= (1.0 - smoothstep(0.975, 1.0, r));
	float pulse = 0.88 + 0.14 * sin(TIME * 3.4);
	ALBEDO = ring_color * (2.6 * pulse);
	ALPHA = mask * 0.82;
}
"""

	if _curtain_shader == null:
		_curtain_shader = Shader.new()
		_curtain_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

uniform vec3 curtain_color : source_color = vec3(0.902, 0.827, 0.588);
uniform float contested_mix : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	float v = UV.y;
	float bottom_fade = smoothstep(0.0, 0.08, v);
	float top_fade = pow(clamp(1.0 - v, 0.0, 1.0), 1.85);
	float rise_wave = 1.0 - smoothstep(0.0, 0.14, abs(fract(v * 2.5 - TIME * 0.55) - 0.5));
	float vert_ribs = 0.55 + 0.45 * sin(UV.x * 50.26548 + TIME * 0.9);
	float pulse = 0.85 + 0.25 * contested_mix * sin(TIME * 9.0);
	float alpha = bottom_fade * top_fade * (0.14 + rise_wave * 0.22) * vert_ribs * pulse;
	ALBEDO = curtain_color * (2.0 + rise_wave * 1.5);
	ALPHA = clamp(alpha, 0.0, 0.48);
}
"""


func _build_point_visuals(pt_id: String, pt_pos: Vector3, radius: float) -> Dictionary:
	var pt_root := Node3D.new()
	pt_root.name = "DomPoint_%s" % pt_id
	pt_root.position = pt_pos
	_visual_root.add_child(pt_root)

	# 1. Ground Holographic Capture Ring (pure visual, zero collider)
	var ring_mat := ShaderMaterial.new()
	ring_mat.shader = _ring_shader
	ring_mat.set_shader_parameter("ring_color", Vector3(COLOR_NEUTRAL.r, COLOR_NEUTRAL.g, COLOR_NEUTRAL.b))
	ring_mat.set_shader_parameter("progress_abs", 0.0)

	var ring_quad := QuadMesh.new()
	ring_quad.size = Vector2(radius * 2.04, radius * 2.04)

	var ring_mi := MeshInstance3D.new()
	ring_mi.name = "CaptureRing"
	ring_mi.mesh = ring_quad
	ring_mi.position = Vector3(0.0, 0.06, 0.0)
	ring_mi.rotation = Vector3(-PI * 0.5, 0.0, 0.0)
	ring_mi.material_override = ring_mat
	ring_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pt_root.add_child(ring_mi)

	# 2. Translucent Rising Perimeter Energy Curtain (open cylinder)
	var curtain_mat := ShaderMaterial.new()
	curtain_mat.shader = _curtain_shader
	curtain_mat.set_shader_parameter("curtain_color", Vector3(COLOR_NEUTRAL.r, COLOR_NEUTRAL.g, COLOR_NEUTRAL.b))
	curtain_mat.set_shader_parameter("contested_mix", 0.0)

	var cyl_mesh := CylinderMesh.new()
	cyl_mesh.top_radius = radius
	cyl_mesh.bottom_radius = radius
	cyl_mesh.height = 2.85
	cyl_mesh.radial_segments = 48
	cyl_mesh.rings = 1
	cyl_mesh.cap_top = false
	cyl_mesh.cap_bottom = false

	var curtain_mi := MeshInstance3D.new()
	curtain_mi.name = "PerimeterCurtain"
	curtain_mi.mesh = cyl_mesh
	curtain_mi.position = Vector3(0.0, 1.45, 0.0)
	curtain_mi.material_override = curtain_mat
	curtain_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pt_root.add_child(curtain_mi)

	# 3. Floating Glowing World Beacon (Diamond core + orbital halo + A/B/C Label3D)
	var beacon_pivot := Node3D.new()
	beacon_pivot.name = "WorldBeacon"
	beacon_pivot.position = Vector3(0.0, 5.2, 0.0)
	pt_root.add_child(beacon_pivot)

	var beacon_mat := StandardMaterial3D.new()
	beacon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beacon_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beacon_mat.albedo_color = Color(COLOR_NEUTRAL.r, COLOR_NEUTRAL.g, COLOR_NEUTRAL.b, 0.92)
	beacon_mat.emission_enabled = true
	beacon_mat.emission = COLOR_NEUTRAL
	beacon_mat.emission_energy_multiplier = 2.6

	var diamond_mesh := PrismMesh.new()
	diamond_mesh.size = Vector3(0.95, 1.35, 0.95)
	var diamond_mi := MeshInstance3D.new()
	diamond_mi.name = "BeaconCrystal"
	diamond_mi.mesh = diamond_mesh
	diamond_mi.material_override = beacon_mat
	diamond_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beacon_pivot.add_child(diamond_mi)

	var halo_mesh := TorusMesh.new()
	halo_mesh.inner_radius = 0.88
	halo_mesh.outer_radius = 1.02
	halo_mesh.rings = 24
	halo_mesh.ring_segments = 6
	var halo_mi := MeshInstance3D.new()
	halo_mi.name = "BeaconHalo"
	halo_mi.mesh = halo_mesh
	halo_mi.rotation = Vector3(deg_to_rad(68.0), 0.0, 0.0)
	halo_mi.material_override = beacon_mat
	halo_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beacon_pivot.add_child(halo_mi)

	var label := Label3D.new()
	label.name = "BeaconLetter"
	label.text = pt_id
	label.position = Vector3(0.0, 1.45, 0.0)
	label.font_size = 96
	label.outline_size = 18
	label.pixel_size = 0.012
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.modulate = COLOR_NEUTRAL
	label.outline_modulate = Color(0.05, 0.06, 0.09, 0.95)
	var al := _assets()
	if al != null and al.has_method("get_cjk_font"):
		var fnt: Variant = al.call("get_cjk_font")
		if is_instance_valid(fnt) and fnt is Font:
			label.font = fnt as Font
	beacon_pivot.add_child(label)

	return {
		"root": pt_root,
		"ring_mat": ring_mat,
		"curtain_mat": curtain_mat,
		"beacon_pivot": beacon_pivot,
		"diamond": diamond_mi,
		"halo": halo_mi,
		"beacon_mat": beacon_mat,
		"label": label,
	}


func _resolve_target_color(pt: Dictionary) -> Color:
	if bool(pt.get("contested", false)):
		var pulse: float = 0.5 + 0.5 * sin(_anim_time * 7.5)
		return COLOR_CONTESTED.lerp(Color(1.0, 0.85, 0.35, 1.0), pulse * 0.45)
	var own: int = int(pt.get("owner", -1))
	if own == 0:
		return COLOR_BLUE
	if own == 1:
		return COLOR_RED
	var cap: int = int(pt.get("capturing", -1))
	var vprog: float = absf(float(pt.get("visual_progress", 0.0)))
	if cap == 0 or float(pt.get("visual_progress", 0.0)) > 0.01:
		return COLOR_NEUTRAL.lerp(COLOR_BLUE, clampf(vprog, 0.18, 0.95))
	if cap == 1 or float(pt.get("visual_progress", 0.0)) < -0.01:
		return COLOR_NEUTRAL.lerp(COLOR_RED, clampf(vprog, 0.18, 0.95))
	return COLOR_NEUTRAL


func _sync_all_point_visuals(delta: float, snap: bool) -> void:
	if not is_instance_valid(_visual_root) and _initialized == false:
		pass
	for idx in range(_points.size()):
		var pt: Dictionary = _points[idx]
		var vis: Dictionary = pt.get("visuals", {}) as Dictionary
		if vis.is_empty():
			continue

		var target_col: Color = _resolve_target_color(pt)
		var cur_col: Color = pt.get("current_color", COLOR_NEUTRAL) as Color
		cur_col = target_col if snap else cur_col.lerp(target_col, clampf(8.0 * delta, 0.0, 1.0))
		pt["current_color"] = cur_col

		var c_vec := Vector3(cur_col.r, cur_col.g, cur_col.b)
		var vprog_abs: float = clampf(absf(float(pt.get("visual_progress", 0.0))), 0.0, 1.0)
		var is_contested: bool = bool(pt.get("contested", false))
		var pulse_spd: float = 5.5 if is_contested else 2.0
		var cont_mix: float = 1.0 if is_contested else 0.0

		var prev_vec: Vector3 = pt.get("_pushed_col_vec", Vector3(-1.0, -1.0, -1.0)) as Vector3
		var col_changed: bool = snap or prev_vec.distance_squared_to(c_vec) > 0.00001
		var prog_changed: bool = snap or absf(float(pt.get("_pushed_prog", -1.0)) - vprog_abs) > 0.002
		var cont_changed: bool = snap or absf(float(pt.get("_pushed_cont", -1.0)) - cont_mix) > 0.002

		if col_changed or prog_changed or cont_changed:
			pt["_pushed_col_vec"] = c_vec
			pt["_pushed_prog"] = vprog_abs
			pt["_pushed_cont"] = cont_mix

			var ring_mat := vis.get("ring_mat", null) as ShaderMaterial
			if is_instance_valid(ring_mat):
				if col_changed:
					ring_mat.set_shader_parameter("ring_color", c_vec)
				if prog_changed:
					ring_mat.set_shader_parameter("progress_abs", vprog_abs)
				if cont_changed:
					ring_mat.set_shader_parameter("pulse_speed", pulse_spd)

			var curtain_mat := vis.get("curtain_mat", null) as ShaderMaterial
			if is_instance_valid(curtain_mat):
				if col_changed:
					curtain_mat.set_shader_parameter("curtain_color", c_vec)
				if cont_changed:
					curtain_mat.set_shader_parameter("contested_mix", cont_mix)

			var beacon_mat := vis.get("beacon_mat", null) as StandardMaterial3D
			if is_instance_valid(beacon_mat):
				if col_changed:
					beacon_mat.albedo_color = Color(cur_col.r, cur_col.g, cur_col.b, 0.92)
					beacon_mat.emission = cur_col
				if cont_changed:
					beacon_mat.emission_energy_multiplier = 3.2 if is_contested else 2.4

			var label := vis.get("label", null) as Label3D
			if is_instance_valid(label) and col_changed:
				label.modulate = cur_col

		var beacon_pivot := vis.get("beacon_pivot", null) as Node3D
		if is_instance_valid(beacon_pivot):
			var phase: float = float(idx) * 1.3
			beacon_pivot.position.y = 5.2 + sin(_anim_time * 2.1 + phase) * 0.28

		var diamond := vis.get("diamond", null) as MeshInstance3D
		if is_instance_valid(diamond):
			diamond.rotation.y = _anim_time * 1.25 + float(idx) * 0.8

		var halo := vis.get("halo", null) as MeshInstance3D
		if is_instance_valid(halo):
			halo.rotation.z = -_anim_time * 1.8

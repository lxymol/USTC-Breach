class_name DestructibleGround
extends Node3D
## Chunked 16m x 16m Physically Deformable Ground & 3D Blast Crater System for USTC East Campus
## Covers playable combat zone X[-80..+128], Z[-88..+152] at 0.8m vertex resolution (20x20 cells/tile).
##   - Renders Guo Moruo Plaza 4m x 4m Granite Grid w/ inlaid maroon stripes, Asphalt Roads w/ lane lines,
##     Forecourts, and Campus Lawns in a single Forward+ PBR shader using real AmbientCG textures!
##   - Any explosion or building collapse within (radius + 1.8m) of ground carves an organic jagged 3D sunken
##     crater (-0.55m..-1.35m, clamped to -1.60m max) with raised fractured rim (+0.10m) & scorched rubble bowl!
##   - Intact tiles use ultra-fast 1-box Jolt colliders; touched tiles lazily rebuild ArrayMesh + ConcavePolygonShape3D
##     via call_deferred (< 1.5ms/tile) so players & bots physically walk down into craters and climb out!

const GameConfigScript = preload("res://scripts/core/game_config.gd")

const GRID_MIN_X: float = -80.0
const GRID_MIN_Z: float = -88.0
const TILE_SIZE: float = 16.0
const TILE_CELLS: int = 20
const CELL_SIZE: float = TILE_SIZE / float(TILE_CELLS) # 0.80m vertex spacing!
const TILES_X: int = 13                                # X[-80..+128] = 208m
const TILES_Z: int = 15                                # Z[-88..+152] = 240m
const VERTS_X: int = TILES_X * TILE_CELLS + 1          # 261
const VERTS_Z: int = TILES_Z * TILE_CELLS + 1          # 301

const MAX_CRATER_DEPTH: float = 1.60
const MAX_RIM_HEIGHT: float = 0.16

# H2O Auditorium Sunken Pond Cutout (terrain quads omitted here so pond water at Y=-0.55 sits cleanly!)
const POND_CUTOUT := Rect2(81.6, 4.1, 41.8, 35.8)

var destruction_system: Node = null

var _heights := PackedFloat32Array()
var _scorch := PackedFloat32Array()
var _surface_weights: Array[Color] = [] # Precomputed intact (r=granite, g=asphalt, b=grass, a=0)
var _tiles: Array[Dictionary] = []      # Flat array [tz * TILES_X + tx]
var _dirty_tiles: Dictionary = {}       # int(tile_idx) -> true
var _carved_tiles: Dictionary = {}      # int(tile_idx) -> true (for ultra-fast reset)
var _flush_queued: bool = false
var _crater_count: int = 0

var _protected_rects: Array[Rect2] = []
var _terrain_material: ShaderMaterial = null
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	name = "DestructibleGround"
	_rng.seed = 19580922
	_init_protected_rects()
	_build_terrain_shader_material()
	_init_shared_grid()
	_build_all_tiles()

	var ge := _events()
	if ge != null:
		if not ge.explosion_requested.is_connected(_on_explosion_requested):
			ge.explosion_requested.connect(_on_explosion_requested)
		if ge.has_signal("building_collapsed") and not ge.building_collapsed.is_connected(_on_building_collapsed):
			ge.building_collapsed.connect(_on_building_collapsed)


func _exit_tree() -> void:
	var ge := _events()
	if ge != null:
		if ge.explosion_requested.is_connected(_on_explosion_requested):
			ge.explosion_requested.disconnect(_on_explosion_requested)
		if ge.has_signal("building_collapsed") and ge.building_collapsed.is_connected(_on_building_collapsed):
			ge.building_collapsed.disconnect(_on_building_collapsed)


func _events() -> Node:
	return get_node_or_null("/root/GameEvents")


func _assets() -> Node:
	return get_node_or_null("/root/AssetLibrary")


# ---------------------------------------------------------------------------
# Protected Building Plinth / Monument Footprints (prevent holes under interior 1F slabs!)
# ---------------------------------------------------------------------------
func _init_protected_rects() -> void:
	_protected_rects = [
		# 第一教学楼 201# spine, central portico & wing plinths
		Rect2(-62.0, -78.4, 125.0, 20.0),
		Rect2(-16.6, -59.5, 33.8, 11.4),
		Rect2(-62.0, -59.5, 14.8, 24.0),
		Rect2(-62.0, -36.6, 21.8, 13.6),
		Rect2(48.4, -59.5, 14.5, 25.2),
		Rect2(41.7, -35.4, 21.2, 13.5),
		# 东区老图书馆 plinths
		Rect2(-56.4, 119.0, 118.5, 32.5),
		# 水上报告厅 pond & deck envelope
		Rect2(80.6, 3.2, 43.8, 37.6),
		# 郭沫若像 terrace & 倒影水池 & 国旗台 terrace & 1958 咖啡馆 footprint
		Rect2(-8.0, -5.0, 16.0, 10.0),
		Rect2(-2.8, 10.2, 5.8, 20.1),
		Rect2(-8.8, 73.8, 18.4, 18.4),
		Rect2(-55.5, -2.5, 22.0, 16.5),
		Rect2(48.6, 8.6, 6.6, 4.8),
	]


func _is_protected_point(x: float, z: float) -> bool:
	var p := Vector2(x, z)
	for r in _protected_rects:
		if r.has_point(p):
			return true
	return false


func get_surface_type_at(x: float, z: float) -> String:
	# 1. Campus Asphalt Roads
	if absf(z - (-11.5)) <= 4.15:
		return "asphalt"
	if absf(z - 93.0) <= 3.85:
		return "asphalt"
	if absf(x - 75.3) <= 4.15:
		return "asphalt"
	if absf(x - (-77.6)) <= 4.25:
		return "asphalt"
	# 2. Granite Plazas & Forecourts
	if x >= -68.5 and x <= 71.2 and z >= -7.4 and z <= 89.2:
		return "granite"
	if x >= -48.5 and x <= 49.5 and z >= -55.5 and z <= -15.6:
		return "granite"
	if x >= -56.5 and x <= 62.5 and z >= 96.8 and z <= 126.5:
		return "granite"
	return "grass"


func _sample_surface_weights(x: float, z: float) -> Color:
	# Smoothly encode (r=granite, g=asphalt, b=grass, a=scorch)
	var surf := get_surface_type_at(x, z)
	match surf:
		"asphalt":
			return Color(0.0, 1.0, 0.0, 0.0)
		"granite":
			return Color(1.0, 0.0, 0.0, 0.0)
		_:
			return Color(0.0, 0.0, 1.0, 0.0)


# ---------------------------------------------------------------------------
# Forward+ Multi-Surface PBR Ground + 3D Crater Blending Shader
# Samples real AmbientCG textures directly from AssetLibrary (zero extra VRAM!)
# ---------------------------------------------------------------------------
func _build_terrain_shader_material() -> void:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_back, specular_schlick_ggx;

uniform sampler2D tex_granite : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_asphalt : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_grass   : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_crater  : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D nor_crater  : hint_normal, filter_linear_mipmap, repeat_enable;

varying vec3 v_world_pos;
varying vec4 v_surf;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_surf = COLOR;
}

void fragment() {
	vec2 wp = v_world_pos.xz;
	vec3 w = max(v_surf.rgb, vec3(0.0));
	float wsum = max(w.r + w.g + w.b, 0.001);
	w /= wsum;

	// Real AmbientCG photographic PBR albedo samples
	vec3 c_granite = texture(tex_granite, wp * 0.24).rgb * vec3(0.90, 0.88, 0.84);
	vec3 c_asphalt = texture(tex_asphalt, wp * 0.20).rgb * vec3(0.60, 0.62, 0.65);
	vec3 c_grass   = texture(tex_grass,   wp * 0.22).rgb * vec3(0.74, 0.84, 0.62);

	// 1. Authentic Guo Moruo Plaza 4m x 4m Inlaid Terracotta-Maroon Granite Stripes!
	if (wp.x > -24.2 && wp.x < 28.2 && wp.y > -7.5 && wp.y < 89.2 && w.r > 0.5) {
		float gx = abs(fract((wp.x + 0.09) * 0.25) * 4.0 - 0.09);
		float gz = abs(fract((wp.y + 2.09) * 0.25) * 4.0 - 0.09);
		float stripe = step(min(gx, gz), 0.11);
		c_granite = mix(c_granite, vec3(0.44, 0.19, 0.17), stripe * 0.82);
	}

	// 2. Crisp White Road Edge Lines & Dashed Centerlines on 勤奋路, 红专路, 天使路, 郭沫若路!
	if (w.g > 0.5) {
		float line_mask = 0.0;
		// 勤奋路 (Z = -11.5, width 8.2 -> edges ±3.75)
		float d_qf = abs(wp.y + 11.5);
		if (d_qf < 4.1) {
			line_mask = max(line_mask, step(abs(d_qf - 3.72), 0.08));
			float dash = step(fract(wp.x * 0.125), 0.44);
			line_mask = max(line_mask, step(d_qf, 0.075) * dash);
		}
		// 红专路 (Z = +93.0, width 7.6)
		float d_hz = abs(wp.y - 93.0);
		if (d_hz < 3.8) {
			line_mask = max(line_mask, step(abs(d_hz - 3.42), 0.08));
		}
		// 天使路 (X = +75.3, width 8.2)
		float d_ts = abs(wp.x - 75.3);
		if (d_ts < 4.1) {
			line_mask = max(line_mask, step(abs(d_ts - 3.72), 0.08));
			float dash_ts = step(fract(wp.y * 0.125), 0.44);
			line_mask = max(line_mask, step(d_ts, 0.075) * dash_ts);
		}
		// 郭沫若路 (X = -77.6, width 8.4)
		float d_gm = abs(wp.x + 77.6);
		if (d_gm < 4.2) {
			line_mask = max(line_mask, step(abs(d_gm - 3.80), 0.08));
			float dash_gm = step(fract(wp.y * 0.125), 0.44);
			line_mask = max(line_mask, step(d_gm, 0.075) * dash_gm);
		}
		c_asphalt = mix(c_asphalt, vec3(0.90, 0.90, 0.88), line_mask * 0.85);
	}

	vec3 base_albedo = c_granite * w.r + c_asphalt * w.g + c_grass * w.b;
	float base_rough = 0.74 * w.r + 0.86 * w.g + 0.92 * w.b;

	// 3. Physical 3D Crater Blending: Fractured Concrete Rim -> Scorched Soil & Rubble Core!
	float depth = clamp(-v_world_pos.y / 0.42, 0.0, 1.0);
	float rim = clamp(v_world_pos.y / 0.06, 0.0, 1.0);
	float scorch = clamp(v_surf.a, 0.0, 1.0);
	float n_detail = sin(wp.x * 2.9 + wp.y * 2.3) * 0.5 + 0.5;

	vec3 c_broken = texture(tex_crater, wp * 0.48).rgb * vec3(0.56, 0.54, 0.50);
	vec3 c_soot   = texture(tex_crater, wp * 0.65).rgb * vec3(0.18, 0.15, 0.12);

	// Raised jagged lip shows cracked broken concrete/granite chunks
	base_albedo = mix(base_albedo, c_broken * 1.15, rim * 0.72 * clamp(scorch * 1.5, 0.25, 1.0));
	// Sunken crater walls & floor reveal crushed concrete -> dark scorched crater earth!
	float crater_mask = clamp(depth * 1.15 + scorch * 0.55, 0.0, 1.0);
	vec3 crater_col = mix(c_broken, c_soot, clamp(depth * 0.85 + scorch * 0.45 + n_detail * 0.15, 0.0, 1.0));
	// Ambient occlusion darkening deep inside the crater bowl
	float bowl_ao = 1.0 - clamp(-v_world_pos.y * 0.35, 0.0, 0.42);
	ALBEDO = mix(base_albedo, crater_col * bowl_ao, crater_mask);
	ROUGHNESS = mix(base_rough, 0.96, crater_mask);
	METALLIC = 0.0;
	NORMAL_MAP = texture(nor_crater, wp * 0.45).rgb;
	NORMAL_MAP_DEPTH = mix(0.28, 1.15, crater_mask);
}
"""
	_terrain_material = ShaderMaterial.new()
	_terrain_material.shader = sh

	var al := _assets()
	if al != null:
		var m_granite: Variant = al.call("get_material", "granite_plaza")
		var m_asphalt: Variant = al.call("get_material", "asphalt")
		var m_grass: Variant = al.call("get_material", "grass")
		var m_conc: Variant = al.call("get_material", "concrete")
		if m_granite is StandardMaterial3D and (m_granite as StandardMaterial3D).albedo_texture != null:
			_terrain_material.set_shader_parameter("tex_granite", (m_granite as StandardMaterial3D).albedo_texture)
		if m_asphalt is StandardMaterial3D and (m_asphalt as StandardMaterial3D).albedo_texture != null:
			_terrain_material.set_shader_parameter("tex_asphalt", (m_asphalt as StandardMaterial3D).albedo_texture)
		if m_grass is StandardMaterial3D and (m_grass as StandardMaterial3D).albedo_texture != null:
			_terrain_material.set_shader_parameter("tex_grass", (m_grass as StandardMaterial3D).albedo_texture)
		if m_conc is StandardMaterial3D:
			var sm := m_conc as StandardMaterial3D
			if sm.albedo_texture != null:
				_terrain_material.set_shader_parameter("tex_crater", sm.albedo_texture)
			if sm.normal_texture != null:
				_terrain_material.set_shader_parameter("nor_crater", sm.normal_texture)


# ---------------------------------------------------------------------------
# Shared Heightfield & 16m x 16m Tile Construction
# ---------------------------------------------------------------------------
func _init_shared_grid() -> void:
	var total_v: int = VERTS_X * VERTS_Z
	_heights.resize(total_v)
	_heights.fill(0.0)
	_scorch.resize(total_v)
	_scorch.fill(0.0)
	_surface_weights.resize(total_v)

	for gz in range(VERTS_Z):
		var wz: float = GRID_MIN_Z + float(gz) * CELL_SIZE
		var row_off: int = gz * VERTS_X
		for gx in range(VERTS_X):
			var wx: float = GRID_MIN_X + float(gx) * CELL_SIZE
			_surface_weights[row_off + gx] = _sample_surface_weights(wx, wz)


func _build_all_tiles() -> void:
	_tiles.clear()
	_tiles.resize(TILES_X * TILES_Z)

	for tz in range(TILES_Z):
		for tx in range(TILES_X):
			var tile_idx: int = tz * TILES_X + tx
			var min_x: float = GRID_MIN_X + float(tx) * TILE_SIZE
			var min_z: float = GRID_MIN_Z + float(tz) * TILE_SIZE
			var tile_rect := Rect2(min_x, min_z, TILE_SIZE, TILE_SIZE)
			var overlaps_pond: bool = tile_rect.intersects(POND_CUTOUT)

			var mi := MeshInstance3D.new()
			mi.name = "GroundTile_%d_%d" % [tx, tz]
			mi.material_override = _terrain_material
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)

			var body := StaticBody3D.new()
			body.name = "GroundBody_%d_%d" % [tx, tz]
			body.collision_layer = GameConfigScript.LAYER_WORLD
			body.collision_mask = 0
			body.set_meta("destructible_ground", true)
			body.set_meta("ground_tile_idx", tile_idx)
			add_child(body)

			var cshape := CollisionShape3D.new()
			body.add_child(cshape)

			var tile: Dictionary = {
				"idx": tile_idx,
				"tx": tx,
				"tz": tz,
				"min_x": min_x,
				"min_z": min_z,
				"overlaps_pond": overlaps_pond,
				"carved": false,
				"mi": mi,
				"body": body,
				"cshape": cshape,
			}
			_tiles[tile_idx] = tile
			_rebuild_tile(tile, false)


func _rebuild_tile(tile: Dictionary, use_concave_collider: bool) -> void:
	var tx: int = int(tile["tx"])
	var tz: int = int(tile["tz"])
	var gx0: int = tx * TILE_CELLS
	var gz0: int = tz * TILE_CELLS
	var overlaps_pond: bool = bool(tile["overlaps_pond"])
	var is_carved: bool = bool(tile["carved"])

	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()

	var v_side: int = TILE_CELLS + 1
	var v_count: int = v_side * v_side
	verts.resize(v_count)
	normals.resize(v_count)
	colors.resize(v_count)
	uvs.resize(v_count)

	for lz in range(v_side):
		var gz: int = gz0 + lz
		var wz: float = GRID_MIN_Z + float(gz) * CELL_SIZE
		var g_row: int = gz * VERTS_X
		var l_row: int = lz * v_side
		for lx in range(v_side):
			var gx: int = gx0 + lx
			var wx: float = GRID_MIN_X + float(gx) * CELL_SIZE
			var gidx: int = g_row + gx
			var lidx: int = l_row + lx
			var h: float = _heights[gidx]
			verts[lidx] = Vector3(wx, h, wz)

			# Compute smooth world-space normal from shared heightfield neighbors
			if is_carved:
				var h_l: float = _heights[g_row + maxi(0, gx - 1)]
				var h_r: float = _heights[g_row + mini(VERTS_X - 1, gx + 1)]
				var h_u: float = _heights[maxi(0, gz - 1) * VERTS_X + gx]
				var h_d: float = _heights[mini(VERTS_Z - 1, gz + 1) * VERTS_X + gx]
				normals[lidx] = Vector3(h_l - h_r, 2.0 * CELL_SIZE, h_u - h_d).normalized()
			else:
				normals[lidx] = Vector3.UP

			var sw: Color = _surface_weights[gidx]
			colors[lidx] = Color(sw.r, sw.g, sw.b, _scorch[gidx])
			uvs[lidx] = Vector2(wx * 0.25, wz * 0.25)

	var collision_faces := PackedVector3Array()
	var build_concave: bool = use_concave_collider or overlaps_pond

	for lz in range(TILE_CELLS):
		var l_row0: int = lz * v_side
		var l_row1: int = (lz + 1) * v_side
		var cell_cz: float = GRID_MIN_Z + (float(gz0 + lz) + 0.5) * CELL_SIZE
		for lx in range(TILE_CELLS):
			if overlaps_pond:
				var cell_cx: float = GRID_MIN_X + (float(gx0 + lx) + 0.5) * CELL_SIZE
				if POND_CUTOUT.has_point(Vector2(cell_cx, cell_cz)):
					continue
			var i00: int = l_row0 + lx
			var i10: int = i00 + 1
			var i01: int = l_row1 + lx
			var i11: int = i01 + 1

			# Godot CW front-face viewed from +Y: (i00, i10, i11) and (i00, i11, i01)
			indices.append(i00)
			indices.append(i10)
			indices.append(i11)
			indices.append(i00)
			indices.append(i11)
			indices.append(i01)

			if build_concave:
				var v00: Vector3 = verts[i00]
				var v10: Vector3 = verts[i10]
				var v01: Vector3 = verts[i01]
				var v11: Vector3 = verts[i11]
				collision_faces.append(v00)
				collision_faces.append(v10)
				collision_faces.append(v11)
				collision_faces.append(v00)
				collision_faces.append(v11)
				collision_faces.append(v01)

	var raw_mi: Variant = tile.get("mi", null)
	var mi: MeshInstance3D = raw_mi as MeshInstance3D if (is_instance_valid(raw_mi) and raw_mi is MeshInstance3D) else null
	var raw_cs: Variant = tile.get("cshape", null)
	var cshape: CollisionShape3D = raw_cs as CollisionShape3D if (is_instance_valid(raw_cs) and raw_cs is CollisionShape3D) else null

	if indices.is_empty():
		if mi != null:
			mi.mesh = null
		if cshape != null:
			cshape.shape = null
		return

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices

	var arr_mesh := ArrayMesh.new()
	arr_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if mi != null:
		mi.mesh = arr_mesh

	if cshape != null:
		if build_concave:
			var concave := ConcavePolygonShape3D.new()
			concave.set_faces(collision_faces)
			cshape.position = Vector3.ZERO
			cshape.shape = concave
		else:
			# Ultra-fast 1-shape flat BoxShape3D for every intact non-pond ground tile!
			var box := BoxShape3D.new()
			box.size = Vector3(TILE_SIZE, 0.50, TILE_SIZE)
			cshape.position = Vector3(float(tile["min_x"]) + TILE_SIZE * 0.5, -0.25, float(tile["min_z"]) + TILE_SIZE * 0.5)
			cshape.shape = box


# ---------------------------------------------------------------------------
# Public Physical 3D Ground Crater Carving API
# ---------------------------------------------------------------------------
func carve_crater(
	center: Vector3,
	radius: float,
	max_depth: float = 0.95,
	emit_event: bool = true,
	spawn_debris: bool = true,
	attacker_id: String = "",
	attacker_name: String = "",
	attacker_node: Variant = null
) -> Dictionary:
	# Only carve when explosion reaches ground plane within radius + 1.8m
	if center.y > radius + 1.8 or center.y < -4.0:
		return {"carved": false, "depth": 0.0, "tiles_touched": 0}

	var eff_radius: float = clampf(radius * 0.88, 1.8, 7.5)
	var height_atten: float = clampf(1.0 - maxf(0.0, center.y) / (radius + 1.8), 0.32, 1.0)
	var target_depth: float = clampf(max_depth * height_atten, 0.55, 1.35)
	var outer_r: float = eff_radius * 1.28

	var min_gx: int = clampi(int(floor((center.x - outer_r - GRID_MIN_X) / CELL_SIZE)), 1, VERTS_X - 2)
	var max_gx: int = clampi(int(ceil((center.x + outer_r - GRID_MIN_X) / CELL_SIZE)), 1, VERTS_X - 2)
	var min_gz: int = clampi(int(floor((center.z - outer_r - GRID_MIN_Z) / CELL_SIZE)), 1, VERTS_Z - 2)
	var max_gz: int = clampi(int(ceil((center.z + outer_r - GRID_MIN_Z) / CELL_SIZE)), 1, VERTS_Z - 2)
	if min_gx > max_gx or min_gz > max_gz:
		return {"carved": false, "depth": 0.0, "tiles_touched": 0}

	var verts_modified: int = 0
	var deepest_y: float = 0.0
	var touched_tiles: Dictionary = {}

	for gz in range(min_gz, max_gz + 1):
		var wz: float = GRID_MIN_Z + float(gz) * CELL_SIZE
		var dz: float = wz - center.z
		var row_off: int = gz * VERTS_X
		for gx in range(min_gx, max_gx + 1):
			var wx: float = GRID_MIN_X + float(gx) * CELL_SIZE
			if _is_protected_point(wx, wz):
				continue
			var dx: float = wx - center.x
			var dist: float = sqrt(dx * dx + dz * dz)
			# Organic jagged multi-harmonic crater profile (no sterile circular bowl!)
			var angle: float = atan2(dz, dx)
			var jag: float = 0.86 + 0.16 * sin(angle * 3.0 + center.x * 0.7) + 0.10 * cos(angle * 5.0 - center.z * 0.9)
			var local_r: float = eff_radius * jag
			var local_rim_r: float = local_r * 1.24
			if dist > local_rim_r:
				continue

			var idx: int = row_off + gx
			var cur_h: float = _heights[idx]
			if dist <= local_r:
				var t: float = 1.0 - (dist / local_r)
				var bowl: float = pow(t, 1.35) * target_depth
				# Subtle rough rubble floor micro-bumpiness
				var micro: float = 0.06 * sin(wx * 4.3 + wz * 3.7) * (1.0 - t * 0.5)
				var new_h: float = clampf(minf(cur_h, 0.0) - bowl + micro, -MAX_CRATER_DEPTH, MAX_RIM_HEIGHT)
				_heights[idx] = new_h
				_scorch[idx] = maxf(_scorch[idx], clampf(0.42 + t * 0.58, 0.0, 1.0))
				deepest_y = minf(deepest_y, new_h)
				verts_modified += 1
			else:
				# Fractured raised crater lip (+0.08..+0.12m) around rim!
				var rt: float = 1.0 - (dist - local_r) / maxf(0.1, local_rim_r - local_r)
				var lip: float = sin(rt * PI) * 0.11
				if cur_h > -0.04:
					_heights[idx] = clampf(cur_h + lip, -MAX_CRATER_DEPTH, MAX_RIM_HEIGHT)
				_scorch[idx] = maxf(_scorch[idx], rt * 0.45)
				verts_modified += 1

			# Mark all tiles sharing this vertex (including shared tile borders so seams NEVER appear!)
			var tx_lo: int = clampi((gx - 1) / TILE_CELLS, 0, TILES_X - 1)
			var tx_hi: int = clampi(gx / TILE_CELLS, 0, TILES_X - 1)
			var tz_lo: int = clampi((gz - 1) / TILE_CELLS, 0, TILES_Z - 1)
			var tz_hi: int = clampi(gz / TILE_CELLS, 0, TILES_Z - 1)
			for tzz in range(tz_lo, tz_hi + 1):
				for txx in range(tx_lo, tx_hi + 1):
					touched_tiles[tzz * TILES_X + txx] = true

	if verts_modified == 0:
		return {"carved": false, "depth": 0.0, "tiles_touched": 0}

	_crater_count += 1
	for tidx in touched_tiles.keys():
		var idx_i: int = int(tidx)
		_tiles[idx_i]["carved"] = true
		_carved_tiles[idx_i] = true
		_dirty_tiles[idx_i] = true

	if not _flush_queued:
		_flush_queued = true
		call_deferred("_flush_dirty_tiles")

	var surface_type: String = get_surface_type_at(center.x, center.z)
	var achieved_depth: float = absf(deepest_y)

	# Spawn 4-6 upward-blasting fractured granite/asphalt/dirt slab chunks!
	if spawn_debris and is_instance_valid(destruction_system) and destruction_system.has_method("spawn_debris_chunk"):
		var mat_key: String = "concrete_dark" if surface_type == "asphalt" else ("granite_plaza" if surface_type == "granite" else "concrete")
		var chunk_count: int = clampi(int(round(eff_radius * 1.15)), 4, 6)
		for k in range(chunk_count):
			var ang: float = float(k) * (TAU / float(chunk_count)) + _rng.randf_range(-0.3, 0.3)
			var rad_off: float = _rng.randf_range(0.3, eff_radius * 0.65)
			var spawn_p := Vector3(center.x + cos(ang) * rad_off, 0.28, center.z + sin(ang) * rad_off)
			var vel := Vector3(cos(ang) * _rng.randf_range(3.5, 8.5), _rng.randf_range(7.0, 13.5), sin(ang) * _rng.randf_range(3.5, 8.5))
			var ang_v := Vector3(_rng.randf_range(-6.0, 6.0), _rng.randf_range(-6.0, 6.0), _rng.randf_range(-6.0, 6.0))
			var csz := Vector3(_rng.randf_range(0.36, 0.68), _rng.randf_range(0.14, 0.26), _rng.randf_range(0.32, 0.60))
			destruction_system.call("spawn_debris_chunk", spawn_p, csz, mat_key, _rng.randf_range(24.0, 52.0), vel, ang_v, attacker_id, attacker_name, attacker_node)

	if emit_event:
		var ge := _events()
		if ge != null and ge.has_signal("ground_crater_requested"):
			ge.ground_crater_requested.emit(Vector3(center.x, 0.0, center.z), eff_radius, achieved_depth, surface_type)

	return {
		"carved": true,
		"depth": achieved_depth,
		"radius": eff_radius,
		"surface": surface_type,
		"tiles_touched": touched_tiles.size(),
	}


func _flush_dirty_tiles() -> void:
	_flush_queued = false
	if _dirty_tiles.is_empty():
		return
	var keys: Array = _dirty_tiles.keys()
	_dirty_tiles.clear()
	for tidx in keys:
		var idx_i: int = int(tidx)
		if idx_i >= 0 and idx_i < _tiles.size():
			_rebuild_tile(_tiles[idx_i], bool(_tiles[idx_i]["carved"]))


func _on_explosion_requested(
	position: Vector3,
	radius: float,
	_structural_damage: float,
	_impulse: float,
	source: Variant,
	_weapon_id: String
) -> void:
	var att_id: String = ""
	var att_name: String = ""
	var safe_src: Node3D = source as Node3D if (is_instance_valid(source) and source is Node3D) else null
	if safe_src != null:
		if safe_src.get("actor_id") != null:
			att_id = str(safe_src.get("actor_id"))
		elif safe_src.name != "":
			att_id = safe_src.name
		if safe_src.get("actor_name") != null:
			att_name = str(safe_src.get("actor_name"))
		else:
			att_name = att_id
	var depth: float = clampf(radius * 0.21, 0.60, 1.25)
	carve_crater(position, radius, depth, true, true, att_id, att_name, safe_src)


func _on_building_collapsed(_building_id: String, _wing_id: String, center: Vector3, intensity: float) -> void:
	var r: float = clampf(4.8 + intensity * 2.5, 4.8, 7.5)
	var d: float = clampf(0.85 + intensity * 0.40, 0.85, 1.35)
	carve_crater(Vector3(center.x, 0.1, center.z), r, d, true, false)


# ---------------------------------------------------------------------------
# Public Height Query, Stats & Reset API
# ---------------------------------------------------------------------------
func get_ground_height_at(x: float, z: float) -> float:
	var fx: float = (x - GRID_MIN_X) / CELL_SIZE
	var fz: float = (z - GRID_MIN_Z) / CELL_SIZE
	if fx < 0.0 or fz < 0.0 or fx > float(VERTS_X - 1) or fz > float(VERTS_Z - 1):
		return 0.0
	var gx0: int = clampi(int(floor(fx)), 0, VERTS_X - 2)
	var gz0: int = clampi(int(floor(fz)), 0, VERTS_Z - 2)
	var tx: float = clampf(fx - float(gx0), 0.0, 1.0)
	var tz: float = clampf(fz - float(gz0), 0.0, 1.0)
	var h00: float = _heights[gz0 * VERTS_X + gx0]
	var h10: float = _heights[gz0 * VERTS_X + gx0 + 1]
	var h01: float = _heights[(gz0 + 1) * VERTS_X + gx0]
	var h11: float = _heights[(gz0 + 1) * VERTS_X + gx0 + 1]
	var h0: float = lerpf(h00, h10, tx)
	var h1: float = lerpf(h01, h11, tx)
	return lerpf(h0, h1, tz)


func get_crater_count() -> int:
	return _crater_count


func reset() -> void:
	_dirty_tiles.clear()
	_flush_queued = false
	if _carved_tiles.is_empty():
		_crater_count = 0
		return

	_heights.fill(0.0)
	_scorch.fill(0.0)
	var keys: Array = _carved_tiles.keys()
	_carved_tiles.clear()
	for tidx in keys:
		var idx_i: int = int(tidx)
		if idx_i >= 0 and idx_i < _tiles.size():
			_tiles[idx_i]["carved"] = false
			_rebuild_tile(_tiles[idx_i], false)
	_crater_count = 0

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

const SUPER_TILE_SPAN: int = 4

var _heights := PackedFloat32Array()
var _scorch := PackedFloat32Array()
var _surface_weights: Array[Color] = [] # Precomputed intact (r=granite, g=asphalt, b=grass, a=0)
var _tiles: Array[Dictionary] = []      # Flat array [tz * TILES_X + tx]
var _super_chunks: Array[Dictionary] = [] # Merged 4x4 intact tile meshes (cuts ~195 ground draw calls -> ~16!)
var _dirty_tiles: Dictionary = {}       # int(tile_idx) -> true
var _carved_tiles: Dictionary = {}      # int(tile_idx) -> true (for ultra-fast reset)
var _flush_queued: bool = false
var _crater_count: int = 0

var _protected_rects: Array[Rect2] = []
var _terrain_material: ShaderMaterial = null
var _rich_lawn_material: ShaderMaterial = null
var _deformable_lawn_material: ShaderMaterial = null
var _raised_lawns: Array[Dictionary] = []
var _dirty_raised_lawns: Dictionary = {}
var _carved_raised_lawns: Dictionary = {}
var _grass_mm: MultiMesh = null
var _grass_mmi: MultiMeshInstance3D = null
var _grass_positions: Array[Vector3] = []
var _grass_orig_xforms: Array[Transform3D] = []
var _grass_buckets: Dictionary = {} # Vector2i -> Array[int]
var _cleared_grass: Dictionary = {} # int(idx) -> true
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	name = "DestructibleGround"
	_rng.seed = 19580922
	_init_protected_rects()
	_build_terrain_shader_material()
	_build_rich_lawn_shader_material()
	_build_deformable_lawn_shader_material()
	_init_shared_grid()
	_build_all_tiles()
	# Manicured July USTC lawns rely on velvety Poly Haven Grass004 + sculpted summer boxwood/loropetalum hedges
	# (sparse spiky ustc_grass_tuft stubble intentionally retired for crisp photorealistic lawns & higher FPS!).

	var ge := _events()
	if ge != null:
		if not ge.explosion_requested.is_connected(_on_explosion_requested):
			ge.explosion_requested.connect(_on_explosion_requested)
		if ge.has_signal("building_collapsed_directional") and not ge.building_collapsed_directional.is_connected(_on_building_collapsed_directional):
			ge.building_collapsed_directional.connect(_on_building_collapsed_directional)
		if ge.has_signal("building_collapsed") and not ge.building_collapsed.is_connected(_on_building_collapsed):
			ge.building_collapsed.connect(_on_building_collapsed)


func _exit_tree() -> void:
	var ge := _events()
	if ge != null:
		if ge.explosion_requested.is_connected(_on_explosion_requested):
			ge.explosion_requested.disconnect(_on_explosion_requested)
		if ge.has_signal("building_collapsed_directional") and ge.building_collapsed_directional.is_connected(_on_building_collapsed_directional):
			ge.building_collapsed_directional.disconnect(_on_building_collapsed_directional)
		if ge.has_signal("building_collapsed") and ge.building_collapsed.is_connected(_on_building_collapsed):
			ge.building_collapsed.disconnect(_on_building_collapsed)


func _events() -> Node:
	return get_node_or_null("/root/GameEvents")


func _assets() -> Node:
	return get_node_or_null("/root/AssetLibrary")


func _net() -> Node:
	return get_node_or_null("/root/NetworkManager")


func _is_offline() -> bool:
	var nm := _net()
	return nm == null or bool(nm.call("is_offline"))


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
		# 少年班学院 204# 1F plinth
		Rect2(88.0, 49.4, 17.3, 50.0),
		# 郭沫若像 terrace & 倒影水池 & 国旗台 terrace & 1958 咖啡馆 footprint
		Rect2(-8.0, -5.0, 16.0, 10.0),
		Rect2(-2.8, 10.2, 5.8, 20.1),
		Rect2(-8.8, 73.8, 18.4, 18.4),
		Rect2(-55.5, -2.5, 22.0, 16.5),
		Rect2(48.6, 8.6, 6.6, 4.8),
		# Raised permanent plaza grass lawns & axial planters (ground terrain — never carved!)
		Rect2(-67.2, 14.8, 36.4, 12.4),
		Rect2(-67.2, 32.8, 36.4, 29.4),
		Rect2(-67.2, 67.8, 36.4, 20.4),
		Rect2(-24.7, 17.8, 10.9, 12.4),
		Rect2(-24.7, 33.8, 10.9, 28.4),
		Rect2(-24.7, 67.8, 10.9, 18.4),
		Rect2(37.3, -5.2, 30.4, 13.4),
		Rect2(37.3, 16.8, 30.4, 12.4),
		Rect2(37.3, 32.8, 30.4, 29.4),
		Rect2(37.3, 67.8, 30.4, 20.4),
		Rect2(14.8, 17.8, 15.9, 12.4),
		Rect2(14.8, 33.8, 15.9, 28.4),
		Rect2(14.8, 67.8, 15.9, 18.4),
		Rect2(-2.9, 38.4, 5.4, 19.9),
		Rect2(-6.1, 64.3, 13.2, 7.6),
		# 一教 forecourt raised lawns & 老图书馆 circular grass mound
		Rect2(-34.6, -42.5, 31.6, 24.4),
		Rect2(4.0, -42.5, 31.6, 24.4),
		Rect2(-1.8, 108.0, 7.6, 7.6),
	]


func _is_protected_point(x: float, z: float) -> bool:
	var p := Vector2(x, z)
	for r in _protected_rects:
		if r.has_point(p):
			return true
	return false


func _is_point_on_raised_lawn(x: float, z: float) -> bool:
	var p := Vector2(x, z)
	for lawn_d in _raised_lawns:
		if bool(lawn_d.get("circular", false)):
			var c_xz: Vector2 = lawn_d["center_xz"] as Vector2
			var rad: float = float(lawn_d["radius"])
			if p.distance_squared_to(c_xz) <= rad * rad:
				return true
		elif (lawn_d["rect"] as Rect2).has_point(p):
			return true
	return false


func get_surface_type_at(x: float, z: float) -> String:
	if _is_point_on_raised_lawn(x, z):
		return "grass"
	# 1. Campus Asphalt Roads & 一教 Forecourt Vehicular Drives
	if absf(z - (-11.5)) <= 4.15:
		return "asphalt"
	if absf(z - 93.0) <= 3.85:
		return "asphalt"
	if absf(x - 75.3) <= 4.15:
		return "asphalt"
	if absf(x - (-77.6)) <= 4.25:
		return "asphalt"
	# 一教 Forecourt vehicular drives (X=-37.7, 0.0, +38.8, plus front drop-off loop Z=-49.5..-44.5)
	if z >= -51.5 and z <= -15.6:
		if absf(x - (-37.7)) <= 3.4 or absf(x) <= 4.0 or absf(x - 38.8) <= 3.4:
			return "asphalt"
		if z <= -45.0 and x >= -41.0 and x <= 42.0:
			return "asphalt"
	# 2. Granite Plazas, Sidewalks & Building Forecourts
	if x >= -71.5 and x <= 71.2 and z >= -7.4 and z <= 89.2:
		return "granite"
	if x >= -48.5 and x <= 49.5 and z >= -55.5 and z <= -15.6:
		return "granite"
	if x >= -56.5 and x <= 62.5 and z >= 96.8 and z <= 126.5:
		return "granite"
	if x >= 80.5 and x <= 89.2 and z >= 67.0 and z <= 82.0:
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
uniform sampler2D nor_granite : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_asphalt : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D nor_asphalt : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_brick   : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_grass   : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D nor_grass   : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_crater  : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D nor_crater  : hint_normal, filter_linear_mipmap, repeat_enable;

varying vec3 v_world_pos;
varying vec4 v_surf;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_surf = COLOR;
}

void fragment() {
	vec2 wp = v_world_pos.xz;

	// =========================================================================
	// EXACT PIXEL-SHARP 5-SURFACE CAMPUS CLASSIFICATION (ZERO SANDY DIRT CAST!)
	// 1. Dark Charcoal Asphalt Roads + Crosswalks + Curbs + 一教 Drives
	// 2. Interlocking Terracotta/Grey Brick Sidewalks + Yellow Tactile 盲道
	// 3. Cool Multi-Toned Silver/Slate Flamed Granite Plaza + Maroon 4m Grid
	// 4. Dark Polished Slate Monument Terraces & Aprons
	// 5. Deep Linear-Space Emerald Meadow Grass
	// =========================================================================
	bool in_qf = abs(wp.y + 11.5) <= 4.10;
	bool in_hz = abs(wp.y - 93.0) <= 3.80;
	bool in_ts = abs(wp.x - 75.3) <= 4.10;
	bool in_gm = abs(wp.x + 77.6) <= 4.20;
	bool in_yj_drive = (wp.y >= -51.5 && wp.y <= -15.6) && (
		abs(wp.x + 37.7) <= 3.35 || abs(wp.x) <= 3.95 || abs(wp.x - 38.8) <= 3.35 ||
		(wp.y <= -45.2 && wp.x >= -41.0 && wp.x <= 42.0)
	);
	bool is_road = in_qf || in_hz || in_ts || in_gm || in_yj_drive;

	bool is_sidewalk = (!is_road) && (
		(wp.y >= -7.4 && wp.y <= -5.2 && wp.x >= -73.4 && wp.x <= 71.2) ||
		(wp.y >= -17.8 && wp.y <= -15.6 && wp.x >= -73.4 && wp.x <= 71.2) ||
		(wp.x >= 69.0 && wp.x <= 71.2 && wp.y >= -78.0 && wp.y <= 145.0) ||
		(wp.x >= 79.4 && wp.x <= 81.6 && wp.y >= -78.0 && wp.y <= 145.0) ||
		(wp.x >= -73.4 && wp.x <= -71.2 && wp.y >= -78.0 && wp.y <= 145.0) ||
		(wp.y >= 87.0 && wp.y <= 89.2 && wp.x >= -73.4 && wp.x <= 71.2) ||
		(wp.y >= 96.8 && wp.y <= 99.0 && wp.x >= -73.4 && wp.x <= 71.2)
	);

	bool is_slate_terrace = (!is_road && !is_sidewalk) && (
		(wp.x >= -11.8 && wp.x <= 11.8 && wp.y >= -7.2 && wp.y <= 6.2) ||          // 郭沫若像 terrace apron
		(length(wp - vec2(0.4, 83.0)) <= 10.6) ||                                  // Flagpole terrace ring
		(wp.x >= -56.0 && wp.x <= -32.8 && wp.y >= -3.2 && wp.y <= 14.8) ||        // 1958 咖啡馆 terrace
		(wp.x >= -14.0 && wp.x <= 15.0 && wp.y >= 115.0 && wp.y <= 126.2) ||       // 老图书馆 entry apron
		(wp.x >= 79.4 && wp.x <= 88.5 && wp.y >= 46.0 && wp.y <= 101.0)            // 少年班学院 West entry apron
	);

	bool is_plaza_granite = (!is_road && !is_sidewalk && !is_slate_terrace) && (
		(wp.x >= -71.2 && wp.x <= 69.0 && wp.y >= -5.2 && wp.y <= 87.0) ||
		(wp.x >= -48.5 && wp.x <= 49.5 && wp.y >= -55.5 && wp.y <= -17.8) ||
		(wp.x >= -56.5 && wp.x <= 62.5 && wp.y >= 99.0 && wp.y <= 126.5)
	);

	// --- Material 1: Real Dark-Charcoal Weathered Asphalt (Asphalt031) ---
	vec3 asp_tex = texture(tex_asphalt, wp * 0.22).rgb;
	float asp_grain = vnoise(wp * 4.5) * 0.14 + 0.93;
	vec3 c_asphalt = asp_tex * vec3(0.062, 0.065, 0.072) * asp_grain;
	float r_asphalt = 0.84;
	if (is_road) {
		float line_mask = 0.0;
		float curb_mask = 0.0;
		float xwalk_mask = 0.0;
		if (in_qf) {
			float d = abs(wp.y + 11.5);
			curb_mask = max(curb_mask, step(3.86, d));
			line_mask = max(line_mask, step(abs(d - 3.60), 0.07));
			line_mask = max(line_mask, step(d, 0.07) * step(fract(wp.x * 0.125), 0.44));
			// Crisp white zebra crosswalks at central axis, forecourt drives & 天使路!
			if (abs(wp.x) < 2.2 || abs(wp.x + 37.7) < 1.8 || abs(wp.x - 38.8) < 1.8 || abs(wp.x - 67.5) < 1.8) {
				xwalk_mask = max(xwalk_mask, step(d, 3.25) * step(fract((wp.y + 11.5) * 1.35), 0.52));
			}
			float tire = exp(-pow(abs(d - 1.85) * 2.2, 2.0));
			r_asphalt = mix(r_asphalt, 0.68, tire * 0.6);
		}
		if (in_hz) {
			float d = abs(wp.y - 93.0);
			curb_mask = max(curb_mask, step(3.56, d));
			line_mask = max(line_mask, step(abs(d - 3.30), 0.07));
			if (abs(wp.x - 0.5) < 2.4 || abs(wp.x - 67.5) < 1.8) {
				xwalk_mask = max(xwalk_mask, step(d, 3.0) * step(fract((wp.y - 93.0) * 1.35), 0.52));
			}
		}
		if (in_ts) {
			float d = abs(wp.x - 75.3);
			curb_mask = max(curb_mask, step(3.86, d));
			line_mask = max(line_mask, step(abs(d - 3.60), 0.07));
			line_mask = max(line_mask, step(d, 0.07) * step(fract(wp.y * 0.125), 0.44));
			// Crosswalks to H2O Auditorium bridges & 少年班学院 main entrance!
			if (abs(wp.y - 9.8) < 1.8 || abs(wp.y - 32.0) < 1.8 || abs(wp.y - 74.4) < 2.2) {
				xwalk_mask = max(xwalk_mask, step(d, 3.25) * step(fract((wp.x - 75.3) * 1.35), 0.52));
			}
			float tire = exp(-pow(abs(d - 1.85) * 2.2, 2.0));
			r_asphalt = mix(r_asphalt, 0.68, tire * 0.6);
		}
		if (in_gm) {
			float d = abs(wp.x + 77.6);
			curb_mask = max(curb_mask, step(3.96, d));
			line_mask = max(line_mask, step(abs(d - 3.68), 0.07));
			line_mask = max(line_mask, step(d, 0.07) * step(fract(wp.y * 0.125), 0.44));
			if (abs(wp.y - 44.5) < 2.2) {
				xwalk_mask = max(xwalk_mask, step(d, 3.35) * step(fract((wp.x + 77.6) * 1.35), 0.52));
			}
		}
		if (in_yj_drive && !in_qf) {
			float d_c = min(abs(wp.x), min(abs(wp.x + 37.7), abs(wp.x - 38.8)));
			curb_mask = max(curb_mask, step(3.15, d_c) * step(wp.y, -15.6) * step(-45.2, wp.y));
		}
		// Raised cool-grey concrete roadside curb strip
		c_asphalt = mix(c_asphalt, vec3(0.24, 0.25, 0.27), curb_mask * 0.92);
		// Crisp high-contrast painted traffic markings & zebra stripes
		float paint = clamp(max(line_mask * 0.85, xwalk_mask * 0.88), 0.0, 1.0);
		c_asphalt = mix(c_asphalt, vec3(0.76, 0.77, 0.78), paint);
		r_asphalt = mix(r_asphalt, 0.62, paint);
	}

	// --- Material 2: Interlocking Terracotta/Grey Brick Sidewalks + Tactile Yellow 盲道 ---
	vec2 b_uv = wp * vec2(4.0, 8.0);
	float row_id = floor(b_uv.y);
	vec2 b_cell = fract(vec2(b_uv.x + mod(row_id, 2.0) * 0.5, b_uv.y));
	float b_grout = step(0.06, b_cell.x) * step(0.09, b_cell.y);
	float b_hash = hash21(vec2(floor(b_uv.x + mod(row_id, 2.0) * 0.5), row_id));
	vec3 br_tex = texture(tex_brick, wp * 0.45).rgb;
	float br_lum = dot(br_tex, vec3(0.30, 0.55, 0.15));
	// Alternating cool grey sidewalk pavers & warm terracotta-rose accent bricks
	vec3 paver_base = (b_hash > 0.28)
		? mix(vec3(0.17, 0.18, 0.20), vec3(0.23, 0.24, 0.26), b_hash)
		: mix(vec3(0.23, 0.12, 0.10), vec3(0.29, 0.15, 0.12), b_hash * 3.0);
	vec3 c_sidewalk = paver_base * mix(0.75, 1.15, br_lum) * mix(0.36, 1.0, b_grout);
	if (is_sidewalk) {
		// Tactile yellow blind-guide strip (盲道) running down the centerline of main sidewalks!
		bool on_blind_x = (abs(wp.y + 6.3) < 0.19) || (abs(wp.y + 16.7) < 0.19) || (abs(wp.y - 88.1) < 0.19) || (abs(wp.y - 97.9) < 0.19);
		bool on_blind_z = (abs(wp.x - 70.1) < 0.19) || (abs(wp.x - 80.5) < 0.19) || (abs(wp.x + 72.3) < 0.19);
		if (on_blind_x || on_blind_z) {
			float ridge = 0.86 + 0.14 * sin((on_blind_x ? wp.y : wp.x) * 95.0);
			c_sidewalk = vec3(0.56, 0.40, 0.04) * ridge;
		}
	}

	// --- Material 3: Cool Multi-Toned Flamed Silver/Slate-Grey Granite Ashlar Paving (ZERO SANDY YELLOW!) ---
	vec3 gr_raw = texture(tex_granite, wp * 0.26).rgb;
	float gr_lum = dot(gr_raw, vec3(0.30, 0.55, 0.15)); // Desaturate warm beige cast completely!
	vec2 slab_id = floor(wp * 1.0); // Crisp 1.0m x 1.0m ashlar granite paving slabs
	vec2 slab_uv = fract(wp * 1.0);
	float slab_hash = hash21(slab_id);
	float slab_grout = step(0.024, slab_uv.x) * step(0.024, slab_uv.y);
	// Multi-toned architectural cool silver-grey / blue-grey / slate-grey flamed granite (calibrated for rich sun/shadow contrast!)
	vec3 slab_tint = mix(vec3(0.16, 0.18, 0.21), vec3(0.25, 0.26, 0.29), slab_hash);
	// Subtle checkerboard contrast on 2m rhythm
	float checker = mod(floor(wp.x * 0.5) + floor(wp.y * 0.5), 2.0);
	slab_tint *= mix(0.93, 1.06, checker);
	vec3 c_granite = slab_tint * mix(0.76, 1.24, gr_lum) * mix(0.32, 1.0, slab_grout);
	float r_granite = mix(0.80, 0.64, slab_hash);

	// Iconic Guo Moruo Plaza 4m x 4m Inlaid Dark Oxblood-Maroon Polished Granite Grid Bands!
	if (wp.x > -24.5 && wp.x < 28.5 && wp.y > -5.5 && wp.y < 87.2 && is_plaza_granite) {
		float gx = abs(fract((wp.x + 0.11) * 0.25) * 4.0 - 0.11);
		float gz = abs(fract((wp.y + 2.11) * 0.25) * 4.0 - 0.11);
		float stripe = step(min(gx, gz), 0.13);
		vec3 maroon_pol = vec3(0.18, 0.048, 0.042) * mix(0.84, 1.16, gr_lum);
		c_granite = mix(c_granite, maroon_pol, stripe * 0.94);
		r_granite = mix(r_granite, 0.42, stripe);
	}

	// --- Material 4: Dark Polished Slate/Granite Terraces & Monument Aprons ---
	vec2 sl_uv = fract(wp * 0.85);
	float sl_grout = step(0.02, sl_uv.x) * step(0.02, sl_uv.y);
	float sl_h = hash21(floor(wp * 0.85));
	vec3 c_slate = mix(vec3(0.085, 0.095, 0.108), vec3(0.135, 0.145, 0.160), sl_h) * mix(0.82, 1.18, gr_lum) * mix(0.40, 1.0, sl_grout);

	// --- Material 5: Velvety Manicured July Emerald Lawn (Poly Haven Grass004) ---
	vec2 rot_uv = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80)) * wp;
	vec3 g_fine = texture(tex_grass, wp * 0.34).rgb;
	vec3 g_broad = texture(tex_grass, rot_uv * 0.105).rgb;
	float macro_n = vnoise(wp * 0.048) * 0.62 + vnoise(wp * 0.15) * 0.38;
	float mower_stripe = sin(wp.x * 0.72) * 0.035;
	float micro_n = vnoise(wp * 0.90);
	vec3 grass_tint = mix(vec3(0.32, 0.56, 0.18), vec3(0.46, 0.70, 0.24), clamp(macro_n + mower_stripe, 0.0, 1.0));
	vec3 c_grass = mix(g_fine, g_broad, 0.44) * grass_tint * mix(0.92, 1.08, micro_n);

	// Select exact crisp surface!
	vec3 base_albedo = c_grass;
	float base_rough = 0.92;
	vec3 base_norm = texture(nor_grass, wp * 0.30).rgb;
	float base_norm_depth = 0.78;
	if (is_road) {
		base_albedo = c_asphalt;
		base_rough = r_asphalt;
		base_norm = texture(nor_asphalt, wp * 0.28).rgb;
		base_norm_depth = 0.65;
	} else if (is_sidewalk) {
		base_albedo = c_sidewalk;
		base_rough = 0.80;
		base_norm = texture(nor_granite, wp * 0.45).rgb;
		base_norm_depth = 0.55;
	} else if (is_slate_terrace) {
		base_albedo = c_slate;
		base_rough = 0.48;
		base_norm = texture(nor_granite, wp * 0.30).rgb;
		base_norm_depth = 0.35;
	} else if (is_plaza_granite) {
		base_albedo = c_granite;
		base_rough = r_granite;
		base_norm = texture(nor_granite, wp * 0.32).rgb;
		base_norm_depth = 0.64;
	}

	// --- Physical 3D Blast Crater Blending (ONLY where carved/scorched!) ---
	float depth = clamp(-v_world_pos.y / 0.38, 0.0, 1.0);
	float rim = clamp(v_world_pos.y / 0.06, 0.0, 1.0);
	float scorch = clamp(v_surf.a, 0.0, 1.0);
	float n_detail = sin(wp.x * 2.9 + wp.y * 2.3) * 0.5 + 0.5;
	bool is_grass_surf = !(is_road || is_sidewalk || is_slate_terrace || is_plaza_granite);

	vec3 c_broken = texture(tex_crater, wp * 0.48).rgb * vec3(0.22, 0.21, 0.20);
	vec3 c_soot   = texture(tex_crater, wp * 0.65).rgb * vec3(0.06, 0.05, 0.04);
	if (is_grass_surf) {
		vec3 g_torn = texture(tex_grass, wp * 0.52).rgb;
		c_broken = g_torn * vec3(0.32, 0.58, 0.16);
		c_soot   = mix(g_torn * vec3(0.08, 0.18, 0.045), texture(tex_crater, wp * 0.65).rgb * vec3(0.05, 0.11, 0.03), 0.40);
	}

	base_albedo = mix(base_albedo, c_broken * 1.12, rim * 0.75 * clamp(scorch * 1.6, 0.28, 1.0));
	float crater_mask = clamp(depth * 1.20 + scorch * 0.55, 0.0, 1.0);
	vec3 crater_col = mix(c_broken, c_soot, clamp(depth * 0.90 + scorch * 0.42 + n_detail * 0.14, 0.0, 1.0));
	float bowl_ao = 1.0 - clamp(-v_world_pos.y * (is_grass_surf ? 0.56 : 0.38), 0.0, is_grass_surf ? 0.60 : 0.45);
	ALBEDO = mix(base_albedo, crater_col * bowl_ao, crater_mask);
	ROUGHNESS = mix(base_rough, 0.96, crater_mask);
	METALLIC = 0.0;
	vec3 n_crater = texture(nor_crater, wp * 0.45).rgb;
	NORMAL_MAP = mix(base_norm, n_crater, crater_mask);
	NORMAL_MAP_DEPTH = mix(base_norm_depth, 1.15, crater_mask);
}
"""
	_terrain_material = ShaderMaterial.new()
	_terrain_material.shader = sh

	var al := _assets()
	if al != null:
		if al.has_method("load_pbr_texture"):
			var t_gran: Variant = al.call("load_pbr_texture", "PavingStones138", "color")
			var n_gran: Variant = al.call("load_pbr_texture", "PavingStones138", "normal")
			var t_asph: Variant = al.call("load_pbr_texture", "Asphalt031", "color")
			var n_asph: Variant = al.call("load_pbr_texture", "Asphalt031", "normal")
			var t_brk: Variant = al.call("load_pbr_texture", "Bricks059", "color")
			var t_grs: Variant = al.call("load_pbr_texture", "Grass004", "color")
			var n_grs: Variant = al.call("load_pbr_texture", "Grass004", "normal")
			var t_cnc: Variant = al.call("load_pbr_texture", "Concrete034", "color")
			var n_cnc: Variant = al.call("load_pbr_texture", "Concrete034", "normal")
			if t_gran is Texture2D:
				_terrain_material.set_shader_parameter("tex_granite", t_gran)
			if n_gran is Texture2D:
				_terrain_material.set_shader_parameter("nor_granite", n_gran)
			if t_asph is Texture2D:
				_terrain_material.set_shader_parameter("tex_asphalt", t_asph)
			if n_asph is Texture2D:
				_terrain_material.set_shader_parameter("nor_asphalt", n_asph)
			if t_brk is Texture2D:
				_terrain_material.set_shader_parameter("tex_brick", t_brk)
			if t_grs is Texture2D:
				_terrain_material.set_shader_parameter("tex_grass", t_grs)
			if n_grs is Texture2D:
				_terrain_material.set_shader_parameter("nor_grass", n_grs)
			if t_cnc is Texture2D:
				_terrain_material.set_shader_parameter("tex_crater", t_cnc)
			if n_cnc is Texture2D:
				_terrain_material.set_shader_parameter("nor_crater", n_cnc)
		var m_granite: Variant = al.call("get_material", "granite_plaza")
		var m_asphalt: Variant = al.call("get_material", "asphalt")
		var m_brick: Variant = al.call("get_material", "red_brick")
		var m_grass: Variant = al.call("get_material", "grass")
		var m_conc: Variant = al.call("get_material", "concrete")
		if _terrain_material.get_shader_parameter("tex_granite") == null and m_granite is StandardMaterial3D:
			var grm := m_granite as StandardMaterial3D
			if grm.albedo_texture != null:
				_terrain_material.set_shader_parameter("tex_granite", grm.albedo_texture)
			if grm.normal_texture != null:
				_terrain_material.set_shader_parameter("nor_granite", grm.normal_texture)
		if _terrain_material.get_shader_parameter("tex_asphalt") == null and m_asphalt is StandardMaterial3D:
			var am := m_asphalt as StandardMaterial3D
			if am.albedo_texture != null:
				_terrain_material.set_shader_parameter("tex_asphalt", am.albedo_texture)
			if am.normal_texture != null:
				_terrain_material.set_shader_parameter("nor_asphalt", am.normal_texture)
		if _terrain_material.get_shader_parameter("tex_brick") == null and m_brick is StandardMaterial3D and (m_brick as StandardMaterial3D).albedo_texture != null:
			_terrain_material.set_shader_parameter("tex_brick", (m_brick as StandardMaterial3D).albedo_texture)
		if _terrain_material.get_shader_parameter("tex_grass") == null and m_grass is StandardMaterial3D:
			var gm := m_grass as StandardMaterial3D
			if gm.albedo_texture != null:
				_terrain_material.set_shader_parameter("tex_grass", gm.albedo_texture)
			if gm.normal_texture != null:
				_terrain_material.set_shader_parameter("nor_grass", gm.normal_texture)
		if _terrain_material.get_shader_parameter("tex_crater") == null and m_conc is StandardMaterial3D:
			var sm := m_conc as StandardMaterial3D
			if sm.albedo_texture != null:
				_terrain_material.set_shader_parameter("tex_crater", sm.albedo_texture)
			if sm.normal_texture != null:
				_terrain_material.set_shader_parameter("nor_crater", sm.normal_texture)


## Shared rich multi-scale natural meadow lawn shader for raised plaza lawns & outer campus aprons!
func _build_rich_lawn_shader_material() -> void:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_back, specular_schlick_ggx;

uniform sampler2D tex_grass : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D nor_grass : hint_normal, filter_linear_mipmap, repeat_enable;

varying vec3 v_world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 wp = v_world_pos.xz;
	vec2 rot_uv = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80)) * wp;
	vec3 g_fine = texture(tex_grass, wp * 0.34).rgb;
	vec3 g_broad = texture(tex_grass, rot_uv * 0.105).rgb;
	float macro_n = vnoise(wp * 0.048) * 0.62 + vnoise(wp * 0.15) * 0.38;
	float mower_stripe = sin(wp.x * 0.72) * 0.035;
	float micro_n = vnoise(wp * 0.90);
	// Velvety manicured July USTC emerald lawn (Poly Haven Grass004 — zero patchy grey sandpaper!)
	vec3 tint = mix(vec3(0.32, 0.56, 0.18), vec3(0.46, 0.70, 0.24), clamp(macro_n + mower_stripe, 0.0, 1.0));
	ALBEDO = mix(g_fine, g_broad, 0.44) * tint * mix(0.92, 1.08, micro_n);
	ROUGHNESS = mix(0.84, 0.92, 1.0 - macro_n);
	METALLIC = 0.0;
	NORMAL_MAP = texture(nor_grass, wp * 0.34).rgb;
	NORMAL_MAP_DEPTH = 0.74;
}
"""
	_rich_lawn_material = ShaderMaterial.new()
	_rich_lawn_material.shader = sh
	var al := _assets()
	if al != null:
		if al.has_method("load_pbr_texture"):
			var t_g: Variant = al.call("load_pbr_texture", "Grass004", "color")
			var n_g: Variant = al.call("load_pbr_texture", "Grass004", "normal")
			if t_g is Texture2D:
				_rich_lawn_material.set_shader_parameter("tex_grass", t_g)
			if n_g is Texture2D:
				_rich_lawn_material.set_shader_parameter("nor_grass", n_g)
		var m_grass: Variant = al.call("get_material", "grass")
		if _rich_lawn_material.get_shader_parameter("tex_grass") == null and m_grass is StandardMaterial3D:
			var gm := m_grass as StandardMaterial3D
			if gm.albedo_texture != null:
				_rich_lawn_material.set_shader_parameter("tex_grass", gm.albedo_texture)
			if gm.normal_texture != null:
				_rich_lawn_material.set_shader_parameter("nor_grass", gm.normal_texture)


func get_rich_lawn_material() -> ShaderMaterial:
	return _rich_lawn_material


## Dedicated vertex-color-aware lush green lawn shader for physically deformable raised & circular grass beds!
## Vertex COLOR channels: r = normalized crater depth (0..1), g = normalized rim lift (0..1), a = scorch (0..1).
func _build_deformable_lawn_shader_material() -> void:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_back, specular_schlick_ggx;

uniform sampler2D tex_grass  : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D nor_grass  : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D nor_crater : hint_normal, filter_linear_mipmap, repeat_enable;

varying vec3 v_world_pos;
varying vec4 v_crater;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_crater = COLOR;
}

void fragment() {
	vec2 wp = v_world_pos.xz;
	vec2 rot_uv = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80)) * wp;
	vec3 g_fine = texture(tex_grass, wp * 0.34).rgb;
	vec3 g_broad = texture(tex_grass, rot_uv * 0.105).rgb;
	float macro_n = vnoise(wp * 0.048) * 0.62 + vnoise(wp * 0.15) * 0.38;
	float mower_stripe = sin(wp.x * 0.72) * 0.035;
	float micro_n = vnoise(wp * 0.90);
	vec3 tint = mix(vec3(0.32, 0.56, 0.18), vec3(0.46, 0.70, 0.24), clamp(macro_n + mower_stripe, 0.0, 1.0));
	vec3 base_albedo = mix(g_fine, g_broad, 0.44) * tint * mix(0.92, 1.08, micro_n);

	float depth = clamp(v_crater.r, 0.0, 1.0);
	float rim = clamp(v_crater.g, 0.0, 1.0);
	float scorch = clamp(v_crater.a, 0.0, 1.0);
	float n_detail = sin(wp.x * 3.1 + wp.y * 2.5) * 0.5 + 0.5;

	// Torn green turf rim + rich dark mossy forest-green crater depression with strong 3D bowl AO!
	vec3 g_torn = texture(tex_grass, wp * 0.54).rgb;
	vec3 c_rim = g_torn * vec3(0.34, 0.62, 0.18);
	vec3 c_deep = g_torn * vec3(0.07, 0.17, 0.04);
	base_albedo = mix(base_albedo, c_rim, rim * 0.74 * clamp(scorch * 1.6, 0.28, 1.0));
	float crater_mask = clamp(depth * 1.22 + scorch * 0.48, 0.0, 1.0);
	vec3 crater_col = mix(c_rim * 0.78, c_deep, clamp(depth * 0.92 + scorch * 0.36 + n_detail * 0.14, 0.0, 1.0));
	float bowl_ao = 1.0 - clamp(depth * 0.60, 0.0, 0.62);

	ALBEDO = mix(base_albedo, crater_col * bowl_ao, crater_mask);
	ROUGHNESS = mix(mix(0.84, 0.92, 1.0 - macro_n), 0.96, crater_mask);
	METALLIC = 0.0;
	vec3 n_g = texture(nor_grass, wp * 0.34).rgb;
	vec3 n_c = texture(nor_crater, wp * 0.48).rgb;
	NORMAL_MAP = mix(n_g, n_c, crater_mask);
	NORMAL_MAP_DEPTH = mix(0.74, 1.18, crater_mask);
}
"""
	_deformable_lawn_material = ShaderMaterial.new()
	_deformable_lawn_material.shader = sh
	var al := _assets()
	if al != null:
		if al.has_method("load_pbr_texture"):
			var t_g: Variant = al.call("load_pbr_texture", "Grass004", "color")
			var n_g: Variant = al.call("load_pbr_texture", "Grass004", "normal")
			var n_c: Variant = al.call("load_pbr_texture", "Concrete034", "normal")
			if t_g is Texture2D:
				_deformable_lawn_material.set_shader_parameter("tex_grass", t_g)
			if n_g is Texture2D:
				_deformable_lawn_material.set_shader_parameter("nor_grass", n_g)
			if n_c is Texture2D:
				_deformable_lawn_material.set_shader_parameter("nor_crater", n_c)
		if _deformable_lawn_material.get_shader_parameter("tex_grass") == null and _rich_lawn_material != null:
			_deformable_lawn_material.set_shader_parameter("tex_grass", _rich_lawn_material.get_shader_parameter("tex_grass"))
			_deformable_lawn_material.set_shader_parameter("nor_grass", _rich_lawn_material.get_shader_parameter("nor_grass"))


# ---------------------------------------------------------------------------
# Physically Deformable Raised & Circular Grass Lawns (Guo Moruo Plaza, 一教, 老图书馆)
# Intact beds start as ultra-fast 1-box / simple dome; any bomb hit lazily subdivides and
# carves a real walkable 3D sunken green crater + raised green turf rim sealed cleanly to curbs!
# ---------------------------------------------------------------------------
func register_raised_deformable_lawn(lawn_id: String, rect: Rect2, top_y: float, max_crater_depth: float = 0.44) -> int:
	if rect.size.x < 0.8 or rect.size.y < 0.8:
		return -1
	var nx: int = clampi(int(round(rect.size.x / 0.80)), 2, 64)
	var nz: int = clampi(int(round(rect.size.y / 0.80)), 2, 64)
	var v_cnt: int = (nx + 1) * (nz + 1)
	var heights := PackedFloat32Array()
	heights.resize(v_cnt)
	heights.fill(0.0)
	var scorch := PackedFloat32Array()
	scorch.resize(v_cnt)
	scorch.fill(0.0)

	var mi := MeshInstance3D.new()
	mi.name = "RaisedLawnMesh_%s" % lawn_id
	mi.material_override = _deformable_lawn_material
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 0.0
	mi.ignore_occlusion_culling = true
	add_child(mi)

	var body := StaticBody3D.new()
	body.name = "RaisedLawnBody_%s" % lawn_id
	body.collision_layer = GameConfigScript.LAYER_WORLD
	body.collision_mask = 0
	body.set_meta("surface_type", "grass")
	body.set_meta("destructible_ground", true)
	add_child(body)

	var cshape := CollisionShape3D.new()
	body.add_child(cshape)

	var idx: int = _raised_lawns.size()
	var entry: Dictionary = {
		"idx": idx,
		"id": lawn_id,
		"circular": false,
		"rect": rect,
		"top_y": top_y,
		"max_depth": clampf(max_crater_depth, 0.22, maxf(0.24, top_y - 0.05)),
		"nx": nx,
		"nz": nz,
		"heights": heights,
		"scorch": scorch,
		"carved": false,
		"mi": mi,
		"body": body,
		"cshape": cshape,
	}
	_raised_lawns.append(entry)
	_rebuild_raised_lawn(entry, false)
	return idx


func register_circular_deformable_lawn(
	lawn_id: String,
	center_xz: Vector2,
	radius: float,
	rim_y: float,
	dome_height: float = 0.50,
	max_crater_depth: float = 0.42
) -> int:
	if radius < 0.8:
		return -1
	var rings: int = clampi(int(round(radius / 0.55)), 4, 14)
	var sectors: int = 24
	var v_cnt: int = 1 + rings * sectors
	var base_h := PackedFloat32Array()
	base_h.resize(v_cnt)
	base_h[0] = dome_height
	for r_i in range(1, rings + 1):
		var frac: float = float(r_i) / float(rings)
		var bh: float = dome_height * maxf(0.0, 1.0 - frac * frac)
		for s_i in range(sectors):
			base_h[1 + (r_i - 1) * sectors + s_i] = bh

	var heights := PackedFloat32Array()
	heights.resize(v_cnt)
	heights.fill(0.0)
	var scorch := PackedFloat32Array()
	scorch.resize(v_cnt)
	scorch.fill(0.0)

	var mi := MeshInstance3D.new()
	mi.name = "CircularLawnMesh_%s" % lawn_id
	mi.material_override = _deformable_lawn_material
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	mi.visibility_range_end = 0.0
	mi.ignore_occlusion_culling = true
	add_child(mi)

	var body := StaticBody3D.new()
	body.name = "CircularLawnBody_%s" % lawn_id
	body.collision_layer = GameConfigScript.LAYER_WORLD
	body.collision_mask = 0
	body.set_meta("surface_type", "grass")
	body.set_meta("destructible_ground", true)
	add_child(body)

	var cshape := CollisionShape3D.new()
	body.add_child(cshape)

	var idx: int = _raised_lawns.size()
	var entry: Dictionary = {
		"idx": idx,
		"id": lawn_id,
		"circular": true,
		"center_xz": center_xz,
		"radius": radius,
		"rect": Rect2(center_xz.x - radius, center_xz.y - radius, radius * 2.0, radius * 2.0),
		"top_y": rim_y,
		"dome_height": dome_height,
		"max_depth": clampf(max_crater_depth, 0.24, maxf(0.28, rim_y + dome_height - 0.10)),
		"rings": rings,
		"sectors": sectors,
		"base_heights": base_h,
		"heights": heights,
		"scorch": scorch,
		"carved": false,
		"mi": mi,
		"body": body,
		"cshape": cshape,
	}
	_raised_lawns.append(entry)
	_rebuild_raised_lawn(entry, false)
	return idx


func _rebuild_raised_lawn(lawn: Dictionary, use_concave_collider: bool) -> void:
	if bool(lawn.get("circular", false)):
		_rebuild_circular_lawn(lawn, use_concave_collider)
		return
	var rect: Rect2 = lawn["rect"] as Rect2
	var top_y: float = float(lawn["top_y"])
	var max_d: float = maxf(0.20, float(lawn["max_depth"]))
	var nx: int = int(lawn["nx"])
	var nz: int = int(lawn["nz"])
	var is_carved: bool = bool(lawn["carved"])
	var heights: PackedFloat32Array = lawn["heights"] as PackedFloat32Array
	var scorch: PackedFloat32Array = lawn["scorch"] as PackedFloat32Array

	var raw_mi: Variant = lawn.get("mi", null)
	var mi: MeshInstance3D = raw_mi as MeshInstance3D if (is_instance_valid(raw_mi) and raw_mi is MeshInstance3D) else null
	var raw_cs: Variant = lawn.get("cshape", null)
	var cshape: CollisionShape3D = raw_cs as CollisionShape3D if (is_instance_valid(raw_cs) and raw_cs is CollisionShape3D) else null

	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var collision_faces := PackedVector3Array()

	if not is_carved:
		var x0: float = rect.position.x
		var x1: float = rect.position.x + rect.size.x
		var z0: float = rect.position.y
		var z1: float = rect.position.y + rect.size.y
		verts = PackedVector3Array([
			Vector3(x0, top_y, z0),
			Vector3(x1, top_y, z0),
			Vector3(x0, top_y, z1),
			Vector3(x1, top_y, z1),
		])
		normals = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
		colors = PackedColorArray([Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, 0)])
		uvs = PackedVector2Array([Vector2(x0 * 0.25, z0 * 0.25), Vector2(x1 * 0.25, z0 * 0.25), Vector2(x0 * 0.25, z1 * 0.25), Vector2(x1 * 0.25, z1 * 0.25)])
		indices = PackedInt32Array([0, 1, 3, 0, 3, 2])
	else:
		var vx: int = nx + 1
		var vz: int = nz + 1
		var dx_step: float = rect.size.x / float(nx)
		var dz_step: float = rect.size.y / float(nz)
		verts.resize(vx * vz)
		normals.resize(vx * vz)
		colors.resize(vx * vz)
		uvs.resize(vx * vz)

		for lz in range(vz):
			var wz: float = rect.position.y + float(lz) * dz_step
			var row: int = lz * vx
			for lx in range(vx):
				var wx: float = rect.position.x + float(lx) * dx_step
				var vi: int = row + lx
				var h: float = heights[vi]
				verts[vi] = Vector3(wx, top_y + h, wz)
				var h_l: float = heights[row + maxi(0, lx - 1)]
				var h_r: float = heights[row + mini(nx, lx + 1)]
				var h_u: float = heights[maxi(0, lz - 1) * vx + lx]
				var h_d: float = heights[mini(nz, lz + 1) * vx + lx]
				normals[vi] = Vector3((h_l - h_r) / maxf(0.1, dx_step), 2.0, (h_u - h_d) / maxf(0.1, dz_step)).normalized()
				var d_norm: float = clampf(-h / (max_d * 0.72), 0.0, 1.0)
				var r_norm: float = clampf(h / 0.06, 0.0, 1.0)
				colors[vi] = Color(d_norm, r_norm, 0.0, scorch[vi])
				uvs[vi] = Vector2(wx * 0.25, wz * 0.25)

		for lz in range(nz):
			var r0: int = lz * vx
			var r1: int = (lz + 1) * vx
			for lx in range(nx):
				var i00: int = r0 + lx
				var i10: int = i00 + 1
				var i01: int = r1 + lx
				var i11: int = i01 + 1
				indices.append(i00)
				indices.append(i10)
				indices.append(i11)
				indices.append(i00)
				indices.append(i11)
				indices.append(i01)
				if use_concave_collider:
					collision_faces.append(verts[i00])
					collision_faces.append(verts[i10])
					collision_faces.append(verts[i11])
					collision_faces.append(verts[i00])
					collision_faces.append(verts[i11])
					collision_faces.append(verts[i01])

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
		if is_carved and use_concave_collider and not collision_faces.is_empty():
			var concave := ConcavePolygonShape3D.new()
			concave.set_faces(collision_faces)
			cshape.position = Vector3.ZERO
			cshape.shape = concave
		else:
			var box := BoxShape3D.new()
			box.size = Vector3(rect.size.x, maxf(0.12, top_y), rect.size.y)
			cshape.position = Vector3(rect.position.x + rect.size.x * 0.5, top_y * 0.5, rect.position.y + rect.size.y * 0.5)
			cshape.shape = box


func _rebuild_circular_lawn(lawn: Dictionary, use_concave_collider: bool) -> void:
	var c_xz: Vector2 = lawn["center_xz"] as Vector2
	var radius: float = float(lawn["radius"])
	var rim_y: float = float(lawn["top_y"])
	var dome_h: float = float(lawn["dome_height"])
	var max_d: float = maxf(0.20, float(lawn["max_depth"]))
	var rings: int = int(lawn["rings"])
	var sectors: int = int(lawn["sectors"])
	var base_h: PackedFloat32Array = lawn["base_heights"] as PackedFloat32Array
	var heights: PackedFloat32Array = lawn["heights"] as PackedFloat32Array
	var scorch: PackedFloat32Array = lawn["scorch"] as PackedFloat32Array
	var is_carved: bool = bool(lawn["carved"])

	var raw_mi: Variant = lawn.get("mi", null)
	var mi: MeshInstance3D = raw_mi as MeshInstance3D if (is_instance_valid(raw_mi) and raw_mi is MeshInstance3D) else null
	var raw_cs: Variant = lawn.get("cshape", null)
	var cshape: CollisionShape3D = raw_cs as CollisionShape3D if (is_instance_valid(raw_cs) and raw_cs is CollisionShape3D) else null

	var v_cnt: int = 1 + rings * sectors
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var collision_faces := PackedVector3Array()
	verts.resize(v_cnt)
	normals.resize(v_cnt)
	colors.resize(v_cnt)
	uvs.resize(v_cnt)

	var h0: float = heights[0]
	verts[0] = Vector3(c_xz.x, rim_y + base_h[0] + h0, c_xz.y)
	normals[0] = Vector3.UP
	colors[0] = Color(clampf(-h0 / (max_d * 0.72), 0.0, 1.0), clampf(h0 / 0.06, 0.0, 1.0), 0.0, scorch[0])
	uvs[0] = Vector2(c_xz.x * 0.25, c_xz.y * 0.25)

	for r_i in range(1, rings + 1):
		var frac: float = float(r_i) / float(rings)
		var rr: float = radius * frac
		for s_i in range(sectors):
			var ang: float = float(s_i) * (TAU / float(sectors))
			var wx: float = c_xz.x + cos(ang) * rr
			var wz: float = c_xz.y + sin(ang) * rr
			var vi: int = 1 + (r_i - 1) * sectors + s_i
			var h: float = heights[vi]
			verts[vi] = Vector3(wx, rim_y + base_h[vi] + h, wz)
			var slope: float = 2.0 * dome_h * frac / maxf(0.5, radius)
			normals[vi] = Vector3(cos(ang) * slope, 1.0, sin(ang) * slope).normalized()
			colors[vi] = Color(clampf(-h / (max_d * 0.72), 0.0, 1.0), clampf(h / 0.06, 0.0, 1.0), 0.0, scorch[vi])
			uvs[vi] = Vector2(wx * 0.25, wz * 0.25)

	# Build CW front-faces viewed from +Y!
	for s_i in range(sectors):
		var s_next: int = (s_i + 1) % sectors
		var v1: int = 1 + s_i
		var v2: int = 1 + s_next
		indices.append(0)
		indices.append(v1)
		indices.append(v2)
		if is_carved and use_concave_collider:
			collision_faces.append(verts[0])
			collision_faces.append(verts[v1])
			collision_faces.append(verts[v2])

	for r_i in range(1, rings):
		var r0_off: int = 1 + (r_i - 1) * sectors
		var r1_off: int = 1 + r_i * sectors
		for s_i in range(sectors):
			var s_next: int = (s_i + 1) % sectors
			var a: int = r0_off + s_i
			var b: int = r0_off + s_next
			var c: int = r1_off + s_i
			var d: int = r1_off + s_next
			indices.append(a)
			indices.append(c)
			indices.append(d)
			indices.append(a)
			indices.append(d)
			indices.append(b)
			if is_carved and use_concave_collider:
				collision_faces.append(verts[a])
				collision_faces.append(verts[c])
				collision_faces.append(verts[d])
				collision_faces.append(verts[a])
				collision_faces.append(verts[d])
				collision_faces.append(verts[b])

	# Recompute smooth vertex normals from carved triangles so bowl shading looks crisp in 3D!
	if is_carved:
		var n_acc := PackedVector3Array()
		n_acc.resize(v_cnt)
		n_acc.fill(Vector3.ZERO)
		for ti in range(0, indices.size(), 3):
			var ia: int = indices[ti]
			var ib: int = indices[ti + 1]
			var ic: int = indices[ti + 2]
			var fn: Vector3 = (verts[ic] - verts[ia]).cross(verts[ib] - verts[ia])
			n_acc[ia] += fn
			n_acc[ib] += fn
			n_acc[ic] += fn
		for vi in range(v_cnt):
			normals[vi] = n_acc[vi].normalized() if n_acc[vi].length_squared() > 0.0001 else Vector3.UP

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
		if is_carved and use_concave_collider and not collision_faces.is_empty():
			var concave := ConcavePolygonShape3D.new()
			concave.set_faces(collision_faces)
			cshape.position = Vector3.ZERO
			cshape.shape = concave
		else:
			var cyl := CylinderShape3D.new()
			cyl.radius = radius
			cyl.height = maxf(0.40, rim_y + dome_h * 0.72)
			cshape.position = Vector3(c_xz.x, cyl.height * 0.5, c_xz.y)
			cshape.shape = cyl


func _carve_raised_lawns(center: Vector3, eff_radius: float, radius: float, max_depth: float) -> Dictionary:
	var outer_r: float = eff_radius * 1.28
	var total_mod: int = 0
	var deepest_abs: float = 0.0
	var hit_top_y: float = 0.0
	var hit_count: int = 0

	for li in range(_raised_lawns.size()):
		var lawn: Dictionary = _raised_lawns[li]
		var top_y: float = float(lawn["top_y"])
		var dome_extra: float = float(lawn.get("dome_height", 0.0))
		if center.y > top_y + dome_extra + radius + 1.8 or center.y < -2.0:
			continue
		var rect: Rect2 = lawn["rect"] as Rect2
		if not rect.grow(outer_r).has_point(Vector2(center.x, center.z)):
			continue

		var max_d: float = float(lawn["max_depth"])
		var h_atten: float = clampf(1.0 - maxf(0.0, center.y - (top_y + dome_extra * 0.5)) / (radius + 1.8), 0.35, 1.0)
		var target_d: float = clampf(max_depth * h_atten, 0.34, max_d)
		var heights: PackedFloat32Array = lawn["heights"] as PackedFloat32Array
		var scorch: PackedFloat32Array = lawn["scorch"] as PackedFloat32Array
		var lawn_mod: int = 0

		if bool(lawn.get("circular", false)):
			var c_xz: Vector2 = lawn["center_xz"] as Vector2
			var rad: float = float(lawn["radius"])
			var rings: int = int(lawn["rings"])
			var sectors: int = int(lawn["sectors"])
			var v_cnt: int = heights.size()
			for vi in range(v_cnt):
				var wx: float = c_xz.x
				var wz: float = c_xz.y
				var r_from_c: float = 0.0
				if vi > 0:
					var r_i: int = ((vi - 1) / sectors) + 1
					var s_i: int = (vi - 1) % sectors
					r_from_c = rad * (float(r_i) / float(rings))
					var ang_c: float = float(s_i) * (TAU / float(sectors))
					wx = c_xz.x + cos(ang_c) * r_from_c
					wz = c_xz.y + sin(ang_c) * r_from_c
				var edge_fade: float = clampf((rad - r_from_c) / 0.50, 0.0, 1.0)
				if edge_fade <= 0.001:
					continue
				var dx: float = wx - center.x
				var dz: float = wz - center.z
				var dist: float = sqrt(dx * dx + dz * dz)
				var angle: float = atan2(dz, dx)
				var jag: float = 0.86 + 0.16 * sin(angle * 3.0 + center.x * 0.7) + 0.10 * cos(angle * 5.0 - center.z * 0.9)
				var local_r: float = eff_radius * jag
				var local_rim_r: float = local_r * 1.24
				if dist > local_rim_r:
					continue
				var cur_h: float = heights[vi]
				if dist <= local_r:
					var t: float = 1.0 - (dist / local_r)
					var bowl: float = pow(t, 1.30) * target_d * edge_fade
					var micro: float = 0.04 * sin(wx * 4.3 + wz * 3.7) * (1.0 - t * 0.5) * edge_fade
					var new_h: float = clampf(minf(cur_h, 0.0) - bowl + micro, -max_d, 0.12)
					heights[vi] = new_h
					scorch[vi] = maxf(scorch[vi], clampf((0.45 + t * 0.55) * edge_fade, 0.0, 1.0))
					deepest_abs = maxf(deepest_abs, absf(minf(0.0, new_h)))
					lawn_mod += 1
				else:
					var rt: float = 1.0 - (dist - local_r) / maxf(0.1, local_rim_r - local_r)
					var lip: float = sin(rt * PI) * 0.09 * edge_fade
					if cur_h > -0.04:
						heights[vi] = clampf(cur_h + lip, -max_d, 0.12)
					scorch[vi] = maxf(scorch[vi], rt * 0.42 * edge_fade)
					lawn_mod += 1
		else:
			var nx: int = int(lawn["nx"])
			var nz: int = int(lawn["nz"])
			var vx: int = nx + 1
			var dx_step: float = rect.size.x / float(nx)
			var dz_step: float = rect.size.y / float(nz)
			var lx0: int = clampi(int(floor((center.x - outer_r - rect.position.x) / dx_step)), 1, nx - 1)
			var lx1: int = clampi(int(ceil((center.x + outer_r - rect.position.x) / dx_step)), 1, nx - 1)
			var lz0: int = clampi(int(floor((center.z - outer_r - rect.position.y) / dz_step)), 1, nz - 1)
			var lz1: int = clampi(int(ceil((center.z + outer_r - rect.position.y) / dz_step)), 1, nz - 1)
			if lx0 <= lx1 and lz0 <= lz1:
				for lz in range(lz0, lz1 + 1):
					var wz: float = rect.position.y + float(lz) * dz_step
					var edge_z: float = minf(wz - rect.position.y, (rect.position.y + rect.size.y) - wz)
					var dz: float = wz - center.z
					var row: int = lz * vx
					for lx in range(lx0, lx1 + 1):
						var wx: float = rect.position.x + float(lx) * dx_step
						var edge_x: float = minf(wx - rect.position.x, (rect.position.x + rect.size.x) - wx)
						var edge_fade: float = clampf(minf(edge_x, edge_z) / 0.55, 0.0, 1.0)
						if edge_fade <= 0.001:
							continue
						var dx: float = wx - center.x
						var dist: float = sqrt(dx * dx + dz * dz)
						var angle: float = atan2(dz, dx)
						var jag: float = 0.86 + 0.16 * sin(angle * 3.0 + center.x * 0.7) + 0.10 * cos(angle * 5.0 - center.z * 0.9)
						var local_r: float = eff_radius * jag
						var local_rim_r: float = local_r * 1.24
						if dist > local_rim_r:
							continue
						var vi: int = row + lx
						var cur_h: float = heights[vi]
						if dist <= local_r:
							var t: float = 1.0 - (dist / local_r)
							var bowl: float = pow(t, 1.30) * target_d * edge_fade
							var micro: float = 0.045 * sin(wx * 4.3 + wz * 3.7) * (1.0 - t * 0.5) * edge_fade
							var new_h: float = clampf(minf(cur_h, 0.0) - bowl + micro, -max_d, 0.13)
							heights[vi] = new_h
							scorch[vi] = maxf(scorch[vi], clampf((0.46 + t * 0.54) * edge_fade, 0.0, 1.0))
							deepest_abs = maxf(deepest_abs, absf(minf(0.0, new_h)))
							lawn_mod += 1
						else:
							var rt: float = 1.0 - (dist - local_r) / maxf(0.1, local_rim_r - local_r)
							var lip: float = sin(rt * PI) * 0.095 * edge_fade
							if cur_h > -0.04:
								heights[vi] = clampf(cur_h + lip, -max_d, 0.13)
							scorch[vi] = maxf(scorch[vi], rt * 0.44 * edge_fade)
							lawn_mod += 1

		if lawn_mod > 0:
			# PackedFloat32Array is copy-on-write in GDScript — MUST write mutated arrays back into lawn dict!
			lawn["heights"] = heights
			lawn["scorch"] = scorch
			lawn["carved"] = true
			_carved_raised_lawns[li] = true
			_dirty_raised_lawns[li] = true
			total_mod += lawn_mod
			hit_top_y = maxf(hit_top_y, top_y + dome_extra * 0.5)
			hit_count += 1

	return {
		"modified": total_mod,
		"deepest": deepest_abs,
		"top_y": hit_top_y,
		"lawns_touched": hit_count,
	}


# ---------------------------------------------------------------------------
# 12,000+ GPU-Instanced Wind-Swaying 3D Grass Blade Tufts & Campus Wildflowers
# Blankets all raised Guo Moruo Plaza lawns, 一教 forecourt beds, and roadside lawn strips
# in 1 single GPU MultiMesh draw call (SHADOW_CASTING_SETTING_OFF, visibility_range_end=78m)
# and automatically clears tufts inside any carved bomb ground crater!
# ---------------------------------------------------------------------------
func _build_3d_instanced_grass_tufts() -> void:
	# Prefer authentic 65-blade alpha-cutout williamjoe-hub/USTC 3D crossed grass tuft mesh + wind shader!
	var use_ustc_tuft: bool = ResourceLoader.exists("res://assets/models/ustc_ext/nature/ustc_grass_tuft.res") and ResourceLoader.exists("res://assets/models/ustc_ext/nature/textures/ustc_tuft.png")
	var tuft_mesh: Mesh = load("res://assets/models/ustc_ext/nature/ustc_grass_tuft.res") as Mesh if use_ustc_tuft else _create_grass_tuft_mesh()
	var grass_mat: Material = _create_ustc_tuft_wind_material() if use_ustc_tuft else _create_wind_grass_material()

	var grng := RandomNumberGenerator.new()
	grng.seed = 19580925
	var xforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	_grass_positions.clear()
	_grass_buckets.clear()
	_cleared_grass.clear()

	# Exclusion pads inside raised lawns (busts, pergolas, garden walls, motto stele!)
	var excl_rects: Array[Rect2] = [
		Rect2(-53.5, 32.5, 7.2, 6.8),   # 华罗庚像
		Rect2(-52.8, 63.8, 7.2, 6.8),   # 郭永怀像
		Rect2(50.0, 58.0, 7.2, 6.8),    # 钱临照像
		Rect2(-61.8, 45.2, 7.6, 5.6),   # West Rest Pergola
		Rect2(55.2, 42.2, 7.6, 5.6),    # East Rest Pergola
		Rect2(-46.5, 20.1, 9.0, 1.8),   # Garden walls
		Rect2(39.5, 20.1, 9.0, 1.8),
		Rect2(-46.5, 49.1, 9.0, 1.8),
		Rect2(39.5, 49.1, 9.0, 1.8),
		Rect2(48.8, 8.8, 6.4, 4.6),     # 校风纪念碑
	]

	# A. All 13 Raised Guo Moruo Plaza Lawns (Y = 0.56m) — Lush Dense Meadow Carpet!
	var raised_plaza_lawns: Array[Rect2] = [
		Rect2(-66.4, 15.6, 34.8, 10.8),
		Rect2(-66.4, 33.6, 34.8, 27.8),
		Rect2(-66.4, 68.6, 34.8, 18.8),
		Rect2(-24.0, 18.5, 9.5, 11.0),
		Rect2(-24.0, 34.5, 9.5, 27.0),
		Rect2(-24.0, 68.5, 9.5, 17.0),
		Rect2(38.1, -4.4, 28.8, 11.8),
		Rect2(38.1, 17.6, 28.8, 10.8),
		Rect2(38.1, 33.6, 28.8, 27.8),
		Rect2(38.1, 68.6, 28.8, 18.8),
		Rect2(15.5, 18.5, 14.5, 11.0),
		Rect2(15.5, 34.5, 14.5, 27.0),
		Rect2(15.5, 68.5, 14.5, 17.0),
	]
	for lr in raised_plaza_lawns:
		var area: float = lr.size.x * lr.size.y
		var cnt: int = clampi(int(area * 2.85), 140, 2600)
		for _i in range(cnt):
			var gx: float = grng.randf_range(lr.position.x, lr.position.x + lr.size.x)
			var gz: float = grng.randf_range(lr.position.y, lr.position.y + lr.size.y)
			if _pt_in_rects(gx, gz, excl_rects):
				continue
			_append_grass_tuft(Vector3(gx, 0.56, gz), grng, xforms, colors)

	# B. Both 一教 Forecourt Raised Lawn Beds (Y = 0.40m)
	var yj_lawns: Array[Rect2] = [
		Rect2(-31.6, -40.3, 25.2, 16.6),
		Rect2(6.4, -40.3, 26.2, 16.6),
	]
	for lr in yj_lawns:
		var cnt: int = int(lr.size.x * lr.size.y * 2.65)
		for _i in range(cnt):
			var gx: float = grng.randf_range(lr.position.x, lr.position.x + lr.size.x)
			var gz: float = grng.randf_range(lr.position.y, lr.position.y + lr.size.y)
			_append_grass_tuft(Vector3(gx, 0.40, gz), grng, xforms, colors)

	# C. Ground-Level Campus Roadside & Courtyard Lawn Strips inside DestructibleGround (Y = 0.0m, Crater-Clearable!)
	var ground_samples: int = 5600
	for _i in range(ground_samples):
		var gx: float = grng.randf_range(-74.0, 120.0)
		var gz: float = grng.randf_range(-82.0, 148.0)
		if get_surface_type_at(gx, gz) != "grass":
			continue
		if _is_protected_point(gx, gz) or POND_CUTOUT.has_point(Vector2(gx, gz)):
			continue
		_append_grass_tuft(Vector3(gx, 0.0, gz), grng, xforms, colors)

	if xforms.is_empty():
		return

	_grass_orig_xforms = xforms
	_grass_mm = MultiMesh.new()
	_grass_mm.transform_format = MultiMesh.TRANSFORM_3D
	_grass_mm.use_colors = true
	_grass_mm.mesh = tuft_mesh
	_grass_mm.instance_count = xforms.size()
	for idx in range(xforms.size()):
		_grass_mm.set_instance_transform(idx, xforms[idx])
		_grass_mm.set_instance_color(idx, colors[idx])

	_grass_mmi = MultiMeshInstance3D.new()
	_grass_mmi.name = "Instanced3DGrassTufts"
	_grass_mmi.multimesh = _grass_mm
	_grass_mmi.material_override = grass_mat
	_grass_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_grass_mmi.visibility_range_end = 0.0
	_grass_mmi.ignore_occlusion_culling = true
	add_child(_grass_mmi)


func _pt_in_rects(x: float, z: float, rects: Array[Rect2]) -> bool:
	var p := Vector2(x, z)
	for r in rects:
		if r.has_point(p):
			return true
	return false


func _append_grass_tuft(pos: Vector3, grng: RandomNumberGenerator, xforms: Array[Transform3D], colors: Array[Color]) -> void:
	var idx: int = xforms.size()
	var sc_xz: float = grng.randf_range(1.35, 2.05)
	var sc_y: float = grng.randf_range(0.85, 1.38)
	var yaw: float = grng.randf_range(0.0, TAU)
	var tilt_x: float = grng.randf_range(-0.12, 0.12)
	var tilt_z: float = grng.randf_range(-0.12, 0.12)
	var basis := Basis.from_euler(Vector3(tilt_x, yaw, tilt_z)).scaled(Vector3(sc_xz, sc_y, sc_xz))
	xforms.append(Transform3D(basis, pos))
	_grass_positions.append(pos)

	# Seamless per-tuft variation factor (0.85..1.16) applied over shader's lawn-matched meadow gradient (zero polka-dot contrast!)
	var col := Color(
		grng.randf_range(0.86, 1.14),
		grng.randf_range(0.90, 1.16),
		grng.randf_range(0.84, 1.08),
		1.0
	)
	colors.append(col)

	var bkey := Vector2i(int(floor(pos.x / 8.0)), int(floor(pos.z / 8.0)))
	if not _grass_buckets.has(bkey):
		_grass_buckets[bkey] = [] as Array[int]
	(_grass_buckets[bkey] as Array).append(idx)


func _create_grass_tuft_mesh() -> ArrayMesh:
	# 5 crossed curved tapered grass blades per tuft (15 triangles, UV.y = 0 at root -> 1 at tip!)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var blade_specs: Array[Dictionary] = [
		{"ang": 0.0,   "ox": 0.00,  "oz": 0.00,  "h": 0.30, "w": 0.055, "lean": 0.08},
		{"ang": 1.25,  "ox": 0.06,  "oz": 0.04,  "h": 0.26, "w": 0.050, "lean": 0.09},
		{"ang": 2.48,  "ox": -0.06, "oz": 0.05,  "h": 0.28, "w": 0.052, "lean": 0.07},
		{"ang": 3.74,  "ox": -0.04, "oz": -0.06, "h": 0.23, "w": 0.048, "lean": 0.10},
		{"ang": 5.02,  "ox": 0.05,  "oz": -0.05, "h": 0.25, "w": 0.048, "lean": 0.08},
	]
	for bs in blade_specs:
		var ang: float = float(bs["ang"])
		var ox: float = float(bs["ox"])
		var oz: float = float(bs["oz"])
		var h: float = float(bs["h"])
		var hw: float = float(bs["w"]) * 0.5
		var lean: float = float(bs["lean"])
		var dir_x := Vector3(cos(ang), 0.0, sin(ang))
		var dir_n := Vector3(-sin(ang), 0.0, cos(ang))
		var base := Vector3(ox, 0.0, oz)
		var p0 := base - dir_x * hw
		var p1 := base + dir_x * hw
		var m0 := base + Vector3(0.0, h * 0.52, 0.0) + dir_n * (lean * 0.35) - dir_x * (hw * 0.62)
		var m1 := base + Vector3(0.0, h * 0.52, 0.0) + dir_n * (lean * 0.35) + dir_x * (hw * 0.62)
		var tip := base + Vector3(0.0, h, 0.0) + dir_n * lean
		var nrm := (dir_n + Vector3(0.0, 0.55, 0.0)).normalized()

		# Lower quad (2 triangles)
		st.set_normal(nrm); st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(p0)
		st.set_normal(nrm); st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(p1)
		st.set_normal(nrm); st.set_uv(Vector2(1.0, 0.52)); st.add_vertex(m1)

		st.set_normal(nrm); st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(p0)
		st.set_normal(nrm); st.set_uv(Vector2(1.0, 0.52)); st.add_vertex(m1)
		st.set_normal(nrm); st.set_uv(Vector2(0.0, 0.52)); st.add_vertex(m0)

		# Upper tapered tip triangle
		st.set_normal(Vector3.UP); st.set_uv(Vector2(0.0, 0.52)); st.add_vertex(m0)
		st.set_normal(Vector3.UP); st.set_uv(Vector2(1.0, 0.52)); st.add_vertex(m1)
		st.set_normal(Vector3.UP); st.set_uv(Vector2(0.5, 1.0)); st.add_vertex(tip)
	return st.commit()


func _create_ustc_tuft_wind_material() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D tex_tuft : source_color, filter_linear_mipmap, repeat_disable;

varying vec3 v_col;
varying float v_tip;

void vertex() {
	v_col = COLOR.rgb;
	v_tip = clamp(VERTEX.y / 0.34, 0.0, 1.0);
	vec3 wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float gust = sin(TIME * 2.0 + wpos.x * 0.32 + wpos.z * 0.28) * 0.65
		+ sin(TIME * 3.5 + wpos.x * 0.70 - wpos.z * 0.58) * 0.35;
	float bend = v_tip * v_tip * 0.075;
	VERTEX.x += gust * bend;
	VERTEX.z += gust * bend * 0.55;
	NORMAL = normalize(mix(NORMAL, vec3(0.0, 1.0, 0.0), 0.78));
}

void fragment() {
	vec4 tex = texture(tex_tuft, UV);
	if (tex.a < 0.35) {
		discard;
	}
	// Match blade root seamlessly to the deep linear emerald lawn shader underneath -> soft sunlit meadow tips!
	float tex_lum = clamp(dot(tex.rgb, vec3(0.30, 0.55, 0.15)) * 1.45, 0.55, 1.25);
	vec3 meadow_grad = mix(vec3(0.11, 0.23, 0.06), vec3(0.24, 0.41, 0.11), smoothstep(0.0, 0.92, v_tip));
	ALBEDO = meadow_grad * tex_lum * v_col;
	ROUGHNESS = mix(0.92, 0.80, v_tip);
	METALLIC = 0.0;
	BACKLIGHT = vec3(0.06, 0.11, 0.03) * v_tip;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("tex_tuft", load("res://assets/models/ustc_ext/nature/textures/ustc_tuft.png"))
	return mat


func _create_wind_grass_material() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

varying float v_tip;
varying vec3 v_col;

void vertex() {
	v_tip = UV.y;
	v_col = COLOR.rgb;
	vec3 wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float gust = sin(TIME * 2.1 + wpos.x * 0.34 + wpos.z * 0.27) * 0.65
		+ sin(TIME * 3.7 + wpos.x * 0.72 - wpos.z * 0.61) * 0.35;
	float bend = UV.y * UV.y * 0.085;
	VERTEX.x += gust * bend;
	VERTEX.z += gust * bend * 0.55;
	NORMAL = normalize(mix(NORMAL, vec3(0.0, 1.0, 0.0), 0.72));
}

void fragment() {
	vec3 root_col = vec3(0.10, 0.20, 0.07);
	vec3 mid_col  = vec3(0.22, 0.43, 0.14);
	vec3 tip_col  = vec3(0.42, 0.63, 0.22);
	vec3 grad = mix(root_col, mid_col, smoothstep(0.0, 0.55, v_tip));
	grad = mix(grad, tip_col, smoothstep(0.45, 1.0, v_tip));
	// Highlight tiny white/yellow wildflower tips when instance color is bright
	float is_flower = step(1.15, v_col.r) * smoothstep(0.76, 0.96, v_tip);
	vec3 final_col = mix(grad * v_col, v_col * vec3(0.88, 0.88, 0.84), is_flower * 0.85);
	ALBEDO = final_col;
	ROUGHNESS = mix(0.88, 0.68, v_tip);
	METALLIC = 0.0;
	BACKLIGHT = vec3(0.22, 0.36, 0.10) * v_tip;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	return mat


func _clear_grass_in_crater(center: Vector3, radius: float) -> void:
	if _grass_mm == null or _grass_buckets.is_empty():
		return
	var r_pad: float = radius + 0.75
	var r_sq: float = r_pad * r_pad
	var bx0: int = int(floor((center.x - r_pad) / 8.0))
	var bx1: int = int(floor((center.x + r_pad) / 8.0))
	var bz0: int = int(floor((center.z - r_pad) / 8.0))
	var bz1: int = int(floor((center.z + r_pad) / 8.0))
	for bz in range(bz0, bz1 + 1):
		for bx in range(bx0, bx1 + 1):
			var bkey := Vector2i(bx, bz)
			if not _grass_buckets.has(bkey):
				continue
			for idx_v in (_grass_buckets[bkey] as Array):
				var idx: int = int(idx_v)
				if _cleared_grass.has(idx):
					continue
				var gp: Vector3 = _grass_positions[idx]
				var dx: float = gp.x - center.x
				var dz: float = gp.z - center.z
				if dx * dx + dz * dz <= r_sq:
					_cleared_grass[idx] = true
					_grass_mm.set_instance_transform(idx, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), gp))


func get_grass_tuft_count() -> int:
	return _grass_orig_xforms.size()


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
			mi.visibility_range_end = 0.0
			mi.ignore_occlusion_culling = true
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
				"super_idx": (tz / SUPER_TILE_SPAN) * ((TILES_X + SUPER_TILE_SPAN - 1) / SUPER_TILE_SPAN) + (tx / SUPER_TILE_SPAN),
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

	_build_super_chunks()


func _build_super_chunks() -> void:
	_super_chunks.clear()
	var sx_count: int = (TILES_X + SUPER_TILE_SPAN - 1) / SUPER_TILE_SPAN
	var sz_count: int = (TILES_Z + SUPER_TILE_SPAN - 1) / SUPER_TILE_SPAN
	for sz in range(sz_count):
		for sx in range(sx_count):
			var sc_idx: int = sz * sx_count + sx
			var sc_mi := MeshInstance3D.new()
			sc_mi.name = "GroundSuperChunk_%d_%d" % [sx, sz]
			sc_mi.material_override = _terrain_material
			sc_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			sc_mi.visibility_range_end = 0.0
			sc_mi.ignore_occlusion_culling = true
			add_child(sc_mi)
			var tile_ids: Array[int] = []
			var tz0: int = sz * SUPER_TILE_SPAN
			var tz1: int = mini(TILES_Z, tz0 + SUPER_TILE_SPAN)
			var tx0: int = sx * SUPER_TILE_SPAN
			var tx1: int = mini(TILES_X, tx0 + SUPER_TILE_SPAN)
			for tz in range(tz0, tz1):
				for tx in range(tx0, tx1):
					tile_ids.append(tz * TILES_X + tx)
			var sc := {"idx": sc_idx, "mi": sc_mi, "tile_ids": tile_ids}
			_super_chunks.append(sc)
			_rebuild_super_chunk(sc)


func _rebuild_super_chunk(sc: Dictionary) -> void:
	var raw_mi: Variant = sc.get("mi", null)
	if not is_instance_valid(raw_mi) or not (raw_mi is MeshInstance3D):
		return
	var sc_mi := raw_mi as MeshInstance3D
	var tile_ids: Array = sc["tile_ids"]

	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()

	var v_side: int = TILE_CELLS + 1
	for tid_v in tile_ids:
		var tile: Dictionary = _tiles[int(tid_v)]
		if bool(tile["carved"]):
			continue
		var tx: int = int(tile["tx"])
		var tz: int = int(tile["tz"])
		var gx0: int = tx * TILE_CELLS
		var gz0: int = tz * TILE_CELLS
		var overlaps_pond: bool = bool(tile["overlaps_pond"])
		var base_v: int = verts.size()
		verts.resize(base_v + v_side * v_side)
		normals.resize(base_v + v_side * v_side)
		colors.resize(base_v + v_side * v_side)
		uvs.resize(base_v + v_side * v_side)

		for lz in range(v_side):
			var gz: int = gz0 + lz
			var wz: float = GRID_MIN_Z + float(gz) * CELL_SIZE
			var g_row: int = gz * VERTS_X
			var l_row: int = base_v + lz * v_side
			for lx in range(v_side):
				var gx: int = gx0 + lx
				var wx: float = GRID_MIN_X + float(gx) * CELL_SIZE
				var gidx: int = g_row + gx
				var lidx: int = l_row + lx
				verts[lidx] = Vector3(wx, _heights[gidx], wz)
				normals[lidx] = Vector3.UP
				var sw: Color = _surface_weights[gidx]
				colors[lidx] = Color(sw.r, sw.g, sw.b, _scorch[gidx])
				uvs[lidx] = Vector2(wx * 0.25, wz * 0.25)

		for lz in range(TILE_CELLS):
			var l_row0: int = base_v + lz * v_side
			var l_row1: int = base_v + (lz + 1) * v_side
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
				indices.append(i00)
				indices.append(i10)
				indices.append(i11)
				indices.append(i00)
				indices.append(i11)
				indices.append(i01)

	if indices.is_empty():
		sc_mi.mesh = null
		sc_mi.visible = false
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
	sc_mi.mesh = arr_mesh
	sc_mi.visible = true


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

	if not is_carved:
		# Intact tiles are rendered by their 4x4 GroundSuperChunk mesh (cuts ~195 draw calls -> ~16!)
		if mi != null:
			mi.mesh = null
			mi.visible = false
		if cshape != null:
			if build_concave:
				var concave_p := ConcavePolygonShape3D.new()
				concave_p.set_faces(collision_faces)
				cshape.position = Vector3.ZERO
				cshape.shape = concave_p
			else:
				var box := BoxShape3D.new()
				box.size = Vector3(TILE_SIZE, 0.50, TILE_SIZE)
				cshape.position = Vector3(float(tile["min_x"]) + TILE_SIZE * 0.5, -0.25, float(tile["min_z"]) + TILE_SIZE * 0.5)
				cshape.shape = box
		return

	if indices.is_empty():
		if mi != null:
			mi.mesh = null
			mi.visible = false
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
		mi.visible = true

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
# Public Physical 3D Ground Crater Carving API (Deterministic + Silent Replay Ready!)
# Supports BOTH legacy signature:
#   carve_crater(center, radius, depth, emit_event: bool, spawn_debris: bool, ...)
# AND multiplayer signature:
#   carve_crater(center, radius, depth, surface_hint: String, silent_replay: bool, ...)
# ---------------------------------------------------------------------------
func carve_crater(
	center: Vector3,
	radius: float,
	max_depth: float = 0.95,
	emit_or_surface: Variant = true,
	spawn_or_silent: bool = true,
	attacker_id: String = "",
	attacker_name: String = "",
	attacker_node: Variant = null,
	silent_replay: bool = false,
	rng_seed: int = 0
) -> Dictionary:
	# Only carve when explosion reaches ground plane within radius + 1.8m
	if center.y > radius + 1.8 or center.y < -4.0:
		return {"carved": false, "depth": 0.0, "tiles_touched": 0}

	var is_silent: bool = silent_replay
	var do_emit: bool = true
	var do_debris: bool = true
	var surface_override: String = ""
	if emit_or_surface is String:
		surface_override = str(emit_or_surface)
		is_silent = spawn_or_silent or silent_replay
		do_emit = not is_silent
		do_debris = not is_silent
	else:
		do_emit = bool(emit_or_surface) and not is_silent
		do_debris = spawn_or_silent and not is_silent

	var eff_radius: float = clampf(radius * 0.88, 1.8, 7.5)
	var height_atten: float = clampf(1.0 - maxf(0.0, center.y) / (radius + 1.8), 0.32, 1.0)
	var target_depth: float = clampf(max_depth * height_atten, 0.55, 1.35)
	var outer_r: float = eff_radius * 1.28

	var min_gx: int = clampi(int(floor((center.x - outer_r - GRID_MIN_X) / CELL_SIZE)), 1, VERTS_X - 2)
	var max_gx: int = clampi(int(ceil((center.x + outer_r - GRID_MIN_X) / CELL_SIZE)), 1, VERTS_X - 2)
	var min_gz: int = clampi(int(floor((center.z - outer_r - GRID_MIN_Z) / CELL_SIZE)), 1, VERTS_Z - 2)
	var max_gz: int = clampi(int(ceil((center.z + outer_r - GRID_MIN_Z) / CELL_SIZE)), 1, VERTS_Z - 2)

	var verts_modified: int = 0
	var deepest_y: float = 0.0
	var touched_tiles: Dictionary = {}

	if min_gx <= max_gx and min_gz <= max_gz:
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
				# Organic jagged multi-harmonic crater profile (100% deterministic math across all peers!)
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

	var raised_res: Dictionary = _carve_raised_lawns(center, eff_radius, radius, max_depth)
	var raised_mod: int = int(raised_res.get("modified", 0))
	var raised_depth: float = float(raised_res.get("deepest", 0.0))
	var raised_top_y: float = float(raised_res.get("top_y", 0.0))
	var lawns_touched: int = int(raised_res.get("lawns_touched", 0))

	if verts_modified == 0 and raised_mod == 0:
		return {"carved": false, "depth": 0.0, "tiles_touched": 0}

	_clear_grass_in_crater(center, eff_radius)
	_crater_count += 1
	for tidx in touched_tiles.keys():
		var idx_i: int = int(tidx)
		_tiles[idx_i]["carved"] = true
		_carved_tiles[idx_i] = true
		_dirty_tiles[idx_i] = true

	if not _flush_queued:
		_flush_queued = true
		call_deferred("_flush_dirty_tiles")

	var center_on_raised_lawn: bool = _is_point_on_raised_lawn(center.x, center.z)
	var surface_type: String = surface_override
	if surface_type == "":
		surface_type = "grass" if (raised_mod > 0 and (center_on_raised_lawn or verts_modified == 0)) else get_surface_type_at(center.x, center.z)
	var achieved_depth: float = maxf(absf(deepest_y), raised_depth)
	var fx_y: float = raised_top_y if (raised_mod > 0 and (center_on_raised_lawn or verts_modified == 0)) else 0.0

	# Spawn 4-6 upward-blasting fractured granite/asphalt/GREEN-TURF chunks (skipped on silent_replay!)
	if do_debris and not is_silent and is_instance_valid(destruction_system) and destruction_system.has_method("spawn_debris_chunk"):
		var lrng: RandomNumberGenerator = _rng
		if rng_seed != 0:
			lrng = RandomNumberGenerator.new()
			lrng.seed = rng_seed ^ 0x51A7B3
		var mat_key: String = (
			"grass_clod" if surface_type == "grass"
			else ("concrete_dark" if surface_type == "asphalt"
			else ("granite_plaza" if surface_type == "granite" else "concrete"))
		)
		var chunk_count: int = clampi(int(round(eff_radius * 1.25)), 5, 7) if surface_type == "grass" else clampi(int(round(eff_radius * 1.15)), 4, 6)
		for k in range(chunk_count):
			var ang: float = float(k) * (TAU / float(chunk_count)) + lrng.randf_range(-0.3, 0.3)
			var rad_off: float = lrng.randf_range(0.3, eff_radius * 0.65)
			var spawn_p := Vector3(center.x + cos(ang) * rad_off, fx_y + 0.28, center.z + sin(ang) * rad_off)
			var vel := Vector3(cos(ang) * lrng.randf_range(3.5, 8.5), lrng.randf_range(7.0, 13.5), sin(ang) * lrng.randf_range(3.5, 8.5))
			var ang_v := Vector3(lrng.randf_range(-6.0, 6.0), lrng.randf_range(-6.0, 6.0), lrng.randf_range(-6.0, 6.0))
			var csz := Vector3(lrng.randf_range(0.34, 0.62), lrng.randf_range(0.16, 0.28), lrng.randf_range(0.30, 0.56))
			destruction_system.call("spawn_debris_chunk", spawn_p, csz, mat_key, lrng.randf_range(18.0, 42.0), vel, ang_v, attacker_id, attacker_name, attacker_node)

	if do_emit and not is_silent:
		var ge := _events()
		if ge != null and ge.has_signal("ground_crater_requested"):
			ge.ground_crater_requested.emit(Vector3(center.x, fx_y, center.z), eff_radius, achieved_depth, surface_type)

	return {
		"carved": true,
		"depth": achieved_depth,
		"radius": eff_radius,
		"surface": surface_type,
		"tiles_touched": touched_tiles.size() + lawns_touched,
		"lawns_touched": lawns_touched,
	}


func carve_crater_for_explosion(
	center: Vector3,
	radius: float,
	attacker_id: String = "",
	attacker_name: String = "",
	attacker_node: Variant = null,
	silent_replay: bool = false,
	rng_seed: int = 0
) -> Dictionary:
	var crater_r: float = clampf(radius * 0.84, 1.8, 5.2)
	var depth: float = clampf(radius * 0.17, 0.45, 1.20)
	return carve_crater(center, crater_r, depth, not silent_replay, not silent_replay, attacker_id, attacker_name, attacker_node, silent_replay, rng_seed)


func flush_dirty_tiles_now() -> void:
	_flush_dirty_tiles()


func _flush_dirty_tiles() -> void:
	_flush_queued = false
	if not _dirty_tiles.is_empty():
		var keys: Array = _dirty_tiles.keys()
		_dirty_tiles.clear()
		var dirty_super: Dictionary = {}
		for tidx in keys:
			var idx_i: int = int(tidx)
			if idx_i >= 0 and idx_i < _tiles.size():
				_rebuild_tile(_tiles[idx_i], bool(_tiles[idx_i]["carved"]))
				dirty_super[int(_tiles[idx_i]["super_idx"])] = true
		for sc_idx_v in dirty_super.keys():
			var sci: int = int(sc_idx_v)
			if sci >= 0 and sci < _super_chunks.size():
				_rebuild_super_chunk(_super_chunks[sci])
	if not _dirty_raised_lawns.is_empty():
		var lkeys: Array = _dirty_raised_lawns.keys()
		_dirty_raised_lawns.clear()
		for lidx in lkeys:
			var li: int = int(lidx)
			if li >= 0 and li < _raised_lawns.size():
				_rebuild_raised_lawn(_raised_lawns[li], bool(_raised_lawns[li]["carved"]))


func _on_explosion_requested(
	position: Vector3,
	radius: float,
	_structural_damage: float,
	_impulse: float,
	source: Variant,
	_weapon_id: String
) -> void:
	# In multiplayer, NetworkManager.net_explosion_received -> DestructionSystem.apply_network_explosion drives ground craters!
	if not _is_offline():
		return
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
	carve_crater_for_explosion(position, radius, att_id, att_name, safe_src, false, 0)


func _on_building_collapsed_directional(_building_id: String, _wing_id: String, center: Vector3, collapse_dir: Vector3, intensity: float) -> void:
	var shift := Vector3(collapse_dir.x, 0.0, collapse_dir.z)
	if shift.length_squared() > 0.01:
		shift = shift.normalized() * 3.5
	var r: float = clampf(4.6 + intensity * 2.2, 4.6, 7.2)
	var d: float = clampf(0.80 + intensity * 0.36, 0.80, 1.25)
	carve_crater(Vector3(center.x + shift.x, 0.1, center.z + shift.z), r, d, true, false)


func _on_building_collapsed(_building_id: String, _wing_id: String, center: Vector3, intensity: float) -> void:
	var ge := _events()
	if ge != null and ge.has_signal("building_collapsed_directional"):
		return # Already carved directionally shifted crater above!
	var r: float = clampf(4.6 + intensity * 2.2, 4.6, 7.2)
	var d: float = clampf(0.80 + intensity * 0.36, 0.80, 1.25)
	carve_crater(Vector3(center.x, 0.1, center.z), r, d, true, false)


# ---------------------------------------------------------------------------
# Public Height Query, Stats & Reset API
# ---------------------------------------------------------------------------
func get_ground_height_at(x: float, z: float) -> float:
	var p := Vector2(x, z)
	for lawn in _raised_lawns:
		var rect: Rect2 = lawn["rect"] as Rect2
		if not rect.has_point(p):
			continue
		var top_y: float = float(lawn["top_y"])
		var heights: PackedFloat32Array = lawn["heights"] as PackedFloat32Array
		if bool(lawn.get("circular", false)):
			var c_xz: Vector2 = lawn["center_xz"] as Vector2
			var rad: float = float(lawn["radius"])
			var d_c: float = p.distance_to(c_xz)
			if d_c > rad:
				continue
			var rings: int = int(lawn["rings"])
			var sectors: int = int(lawn["sectors"])
			var base_h: PackedFloat32Array = lawn["base_heights"] as PackedFloat32Array
			if d_c < 0.15:
				return top_y + base_h[0] + heights[0]
			var r_i: int = clampi(int(round((d_c / rad) * float(rings))), 1, rings)
			var ang: float = wrapf(atan2(z - c_xz.y, x - c_xz.x), 0.0, TAU)
			var s_i: int = clampi(int(round((ang / TAU) * float(sectors))) % sectors, 0, sectors - 1)
			var vi: int = 1 + (r_i - 1) * sectors + s_i
			return top_y + base_h[vi] + heights[vi]
		else:
			var nx: int = int(lawn["nx"])
			var nz: int = int(lawn["nz"])
			var vx: int = nx + 1
			var fx_l: float = clampf((x - rect.position.x) / (rect.size.x / float(nx)), 0.0, float(nx))
			var fz_l: float = clampf((z - rect.position.y) / (rect.size.y / float(nz)), 0.0, float(nz))
			var gx0_l: int = clampi(int(floor(fx_l)), 0, nx - 1)
			var gz0_l: int = clampi(int(floor(fz_l)), 0, nz - 1)
			var tx_l: float = clampf(fx_l - float(gx0_l), 0.0, 1.0)
			var tz_l: float = clampf(fz_l - float(gz0_l), 0.0, 1.0)
			var h00_l: float = heights[gz0_l * vx + gx0_l]
			var h10_l: float = heights[gz0_l * vx + gx0_l + 1]
			var h01_l: float = heights[(gz0_l + 1) * vx + gx0_l]
			var h11_l: float = heights[(gz0_l + 1) * vx + gx0_l + 1]
			return top_y + lerpf(lerpf(h00_l, h10_l, tx_l), lerpf(h01_l, h11_l, tx_l), tz_l)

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
	_dirty_raised_lawns.clear()
	_flush_queued = false
	if not _cleared_grass.is_empty() and _grass_mm != null:
		for idx_v in _cleared_grass.keys():
			var idx: int = int(idx_v)
			if idx >= 0 and idx < _grass_orig_xforms.size():
				_grass_mm.set_instance_transform(idx, _grass_orig_xforms[idx])
		_cleared_grass.clear()
	if not _carved_raised_lawns.is_empty():
		var lkeys: Array = _carved_raised_lawns.keys()
		_carved_raised_lawns.clear()
		for lidx in lkeys:
			var li: int = int(lidx)
			if li >= 0 and li < _raised_lawns.size():
				var lawn: Dictionary = _raised_lawns[li]
				var lh: PackedFloat32Array = lawn["heights"] as PackedFloat32Array
				var ls: PackedFloat32Array = lawn["scorch"] as PackedFloat32Array
				lh.fill(0.0)
				ls.fill(0.0)
				lawn["heights"] = lh
				lawn["scorch"] = ls
				lawn["carved"] = false
				_rebuild_raised_lawn(lawn, false)
	if _carved_tiles.is_empty():
		_crater_count = 0
		return

	_heights.fill(0.0)
	_scorch.fill(0.0)
	var keys: Array = _carved_tiles.keys()
	_carved_tiles.clear()
	var dirty_super: Dictionary = {}
	for tidx in keys:
		var idx_i: int = int(tidx)
		if idx_i >= 0 and idx_i < _tiles.size():
			_tiles[idx_i]["carved"] = false
			_rebuild_tile(_tiles[idx_i], false)
			dirty_super[int(_tiles[idx_i]["super_idx"])] = true
	for sc_idx_v in dirty_super.keys():
		var sci: int = int(sc_idx_v)
		if sci >= 0 and sci < _super_chunks.size():
			_rebuild_super_chunk(_super_chunks[sci])
	_crater_count = 0

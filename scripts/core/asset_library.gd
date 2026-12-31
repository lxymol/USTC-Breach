extends Node
## Frozen Phase 1 Real PBR Material, 3D Model, HDRI & USTC Chinese Signage Library
## Loads & caches all photographic AmbientCG PBR textures, Poly Haven 3D models,
## rigged characters, weapons, VFX meshes, and crisp Chinese/bilingual campus plaques.

const HDRI_PATH: String = "res://assets/hdri/kloofendal_48d_partly_cloudy_puresky_2k.hdr"

# Verified 3D Scene Registry (GLB / GLTF)
const SCENE_PATHS: Dictionary = {
	# Rigged Characters
	"tps_hero": "res://assets/characters/tps_hero/player.glb",
	"soldier": "res://assets/characters/soldier/Soldier.glb",
	# Weapons & FPS Arms
	"weapon_rifle": "res://assets/weapons/classic-assault-rifle.lite.glb",
	"weapon_tactical_carbine": "res://assets/weapons/tactical-carbine.lite.glb",
	"weapon_marksman_rifle": "res://assets/weapons/marksman-rifle.lite.glb",
	"weapon_compact_rifle": "res://assets/weapons/compact-rifle.lite.glb",
	"weapon_shotgun": "res://assets/weapons/bullpup-shotgun.lite.glb",
	"weapon_semi_shotgun": "res://assets/weapons/semi-auto-shotgun.lite.glb",
	"weapon_launcher": "res://assets/weapons/bazooka.lite.glb",
	"weapon_bomb": "res://assets/weapons/demolition-charge.lite.glb",
	"fps_arms": "res://assets/weapons/arms.glb",
	# VFX Meshes
	"vfx_blast": "res://assets/vfx/BlastMesh.glb",
	"vfx_spark": "res://assets/vfx/SparkParticle.glb",
	# Game-ready Branching USTC Campus Trees (CosmoTreeGen + Poly Haven 1K Photoscanned Bark Textures)
	"jacaranda_tree": "res://assets/models/trees/sakura_tree.tscn",
	"sakura_tree": "res://assets/models/trees/sakura_tree.tscn",
	"tree_small": "res://assets/models/trees/plane_tree.tscn",
	"plane_tree": "res://assets/models/trees/plane_tree.tscn",
	"pine_tree": "res://assets/models/trees/cedar_tree.tscn",
	"cedar_tree": "res://assets/models/trees/cedar_tree.tscn",
	# Poly Haven Photoscanned Campus & Interior Models
	"shrub": "res://assets/models/shrub_01/shrub_01_1k.gltf",
	"street_lamp": "res://assets/models/street_lamp_01/street_lamp_01_1k.gltf",
	"bench": "res://assets/models/painted_wooden_bench/painted_wooden_bench_1k.gltf",
	"road_barrier": "res://assets/models/concrete_road_barrier/concrete_road_barrier_1k.gltf",
	"school_desk": "res://assets/models/SchoolDesk_01/SchoolDesk_01_1k.gltf",
	"school_chair": "res://assets/models/SchoolChair_01/SchoolChair_01_1k.gltf",
	"chalkboard": "res://assets/models/standing_chalkboard_01/standing_chalkboard_01_1k.gltf",
	"bookshelf": "res://assets/models/wooden_bookshelf_worn/wooden_bookshelf_worn_1k.gltf",
	# Authentic Photo-Audited USTC East Campus 3D Landmarks (36 buildings extracted from williamjoe-hub/USTC v6.0.0)
	"ustc_guo_statue": "res://assets/models/ustc_ext/ustc_guo_statue.scn",
	"ustc_first_teaching": "res://assets/models/ustc_ext/ustc_first_teaching.scn",
	"ustc_old_library": "res://assets/models/ustc_ext/ustc_old_library.scn",
	"ustc_new_library": "res://assets/models/ustc_ext/ustc_new_library.scn",
	"ustc_h2o_auditorium": "res://assets/models/ustc_ext/ustc_h2o_auditorium.scn",
	"ustc_cafe_1958": "res://assets/models/ustc_ext/ustc_cafe_1958.scn",
	"ustc_sgy": "res://assets/models/ustc_ext/ustc_sgy.scn",
	"ustc_second_teaching": "res://assets/models/ustc_ext/ustc_second_teaching.scn",
	"ustc_activity_center": "res://assets/models/ustc_ext/ustc_activity_center.scn",
	"ustc_old_north_gate": "res://assets/models/ustc_ext/ustc_old_north_gate.scn",
	"ustc_west_gate": "res://assets/models/ustc_ext/ustc_west_gate.scn",
	"ustc_yijian_pavilion": "res://assets/models/ustc_ext/ustc_yijian_pavilion.scn",
	# Dense Surrounding Campus Ring (West / North-NE / East-SE / South Flanks)
	"ustc_west_annex_s": "res://assets/models/ustc_ext/ustc_west_annex_s.scn",
	"ustc_west_annex_m": "res://assets/models/ustc_ext/ustc_west_annex_m.scn",
	"ustc_motor_pool": "res://assets/models/ustc_ext/ustc_motor_pool.scn",
	"ustc_west_annex_n": "res://assets/models/ustc_ext/ustc_west_annex_n.scn",
	"ustc_hitech_n1": "res://assets/models/ustc_ext/ustc_hitech_n1.scn",
	"ustc_hitech_n2": "res://assets/models/ustc_ext/ustc_hitech_n2.scn",
	"ustc_zhou_works": "res://assets/models/ustc_ext/ustc_zhou_works.scn",
	"ustc_dorm_320": "res://assets/models/ustc_ext/ustc_dorm_320.scn",
	"ustc_dorm_321": "res://assets/models/ustc_ext/ustc_dorm_321.scn",
	"ustc_athletic_field": "res://assets/models/ustc_ext/ustc_athletic_field.scn",
	"ustc_expert_bldg": "res://assets/models/ustc_ext/ustc_expert_bldg.scn",
	"ustc_expert_apt1": "res://assets/models/ustc_ext/ustc_expert_apt1.scn",
	"ustc_expert_apt2": "res://assets/models/ustc_ext/ustc_expert_apt2.scn",
	"ustc_glasses_lake": "res://assets/models/ustc_ext/ustc_glasses_lake.scn",
	"ustc_teaching_admin": "res://assets/models/ustc_ext/ustc_teaching_admin.scn",
	"ustc_east_canteen": "res://assets/models/ustc_ext/ustc_east_canteen.scn",
	"ustc_retiree_center": "res://assets/models/ustc_ext/ustc_retiree_center.scn",
	"ustc_faculty_12": "res://assets/models/ustc_ext/ustc_faculty_12.scn",
	"ustc_faculty_13": "res://assets/models/ustc_ext/ustc_faculty_13.scn",
	"ustc_faculty_14": "res://assets/models/ustc_ext/ustc_faculty_14.scn",
	"ustc_faculty_42": "res://assets/models/ustc_ext/ustc_faculty_42.scn",
	"ustc_faculty_43": "res://assets/models/ustc_ext/ustc_faculty_43.scn",
	"ustc_admin_bldg": "res://assets/models/ustc_ext/ustc_admin_bldg.scn",
	"ustc_history_museum": "res://assets/models/ustc_ext/ustc_history_museum.scn",
	# Authentic USTC East Campus Nature Pack (11 species tree prototypes + aligned understory & hedges)
	"ustc_tree_00": "res://assets/models/ustc_ext/nature/ustc_tree_00.scn",
	"ustc_tree_01": "res://assets/models/ustc_ext/nature/ustc_tree_01.scn",
	"ustc_tree_02": "res://assets/models/ustc_ext/nature/ustc_tree_02.scn",
	"ustc_tree_03": "res://assets/models/ustc_ext/nature/ustc_tree_03.scn",
	"ustc_tree_04": "res://assets/models/ustc_ext/nature/ustc_tree_04.scn",
	"ustc_tree_05": "res://assets/models/ustc_ext/nature/ustc_tree_05.scn",
	"ustc_tree_06": "res://assets/models/ustc_ext/nature/ustc_tree_06.scn",
	"ustc_tree_07": "res://assets/models/ustc_ext/nature/ustc_tree_07.scn",
	"ustc_tree_08": "res://assets/models/ustc_ext/nature/ustc_tree_08.scn",
	"ustc_tree_09": "res://assets/models/ustc_ext/nature/ustc_tree_09.scn",
	"ustc_tree_10": "res://assets/models/ustc_ext/nature/ustc_tree_10.scn",
	"ustc_understory_inner": "res://assets/models/ustc_full/environment/ustc_env_understory_inner.scn",
	"ustc_understory_outer": "res://assets/models/ustc_full/environment/ustc_env_understory_outer.scn",
	"ustc_understory_far": "res://assets/models/ustc_full/environment/ustc_env_understory_far.scn",
	"ustc_hedges_campus": "res://assets/models/ustc_full/environment/ustc_env_hedges_all.scn",
	# Full 100% USTC East Campus Environment Layers (razor-clipped outside playable DestructibleGround rect)
	"ustc_env_ground_roads": "res://assets/models/ustc_full/environment/ustc_env_ground_roads.scn",
	"ustc_env_glasses_lake": "res://assets/models/ustc_full/environment/ustc_env_glasses_lake.scn",
	"ustc_env_streetscape_near": "res://assets/models/ustc_full/environment/ustc_env_streetscape_near.scn",
	"ustc_env_streetscape_far": "res://assets/models/ustc_full/environment/ustc_env_streetscape_far.scn",
	"ustc_env_hedges_all": "res://assets/models/ustc_full/environment/ustc_env_hedges_all.scn",
	"ustc_env_understory_inner": "res://assets/models/ustc_full/environment/ustc_env_understory_inner.scn",
	"ustc_env_understory_outer": "res://assets/models/ustc_full/environment/ustc_env_understory_outer.scn",
	"ustc_env_understory_far": "res://assets/models/ustc_full/environment/ustc_env_understory_far.scn",
}

const USTC_NATURE_MANIFEST_PATH: String = "res://assets/models/ustc_ext/ustc_nature_manifest.json"
const USTC_FULL_MANIFEST_PATH: String = "res://assets/models/ustc_full/full_campus_manifest.json"

# AmbientCG Photographic PBR Texture Sets
const PBR_SPECS: Dictionary = {
	"red_brick": {
		"folder": "Bricks059",
		"albedo": Color(0.88, 0.67, 0.58, 1.0),
		"roughness": 0.88,
		"metallic": 0.0,
		"normal_scale": 1.40,
		"ao_light_affect": 0.62,
		"uv_scale": 0.42,
		"triplanar": true,
	},
	"red_brick_alt": {
		"folder": "Bricks075A",
		"albedo": Color(0.85, 0.62, 0.52, 1.0),
		"roughness": 0.86,
		"metallic": 0.0,
		"normal_scale": 1.35,
		"ao_light_affect": 0.60,
		"uv_scale": 0.45,
		"triplanar": true,
	},
	"plaster_cream": {
		"folder": "Plaster001",
		"albedo": Color(0.95, 0.94, 0.90, 1.0),
		"roughness": 0.82,
		"metallic": 0.0,
		"normal_scale": 0.55,
		"uv_scale": 0.35,
		"triplanar": true,
	},
	"plaster_sage": {
		"folder": "Plaster001",
		"albedo": Color(0.76, 0.84, 0.76, 1.0),
		"roughness": 0.78,
		"metallic": 0.0,
		"normal_scale": 0.45,
		"uv_scale": 0.35,
		"triplanar": true,
	},
	"concrete": {
		"folder": "Concrete034",
		"albedo": Color(0.84, 0.85, 0.86, 1.0),
		"roughness": 0.85,
		"metallic": 0.0,
		"normal_scale": 0.85,
		"uv_scale": 0.32,
		"triplanar": true,
	},
	"concrete_dark": {
		"folder": "Concrete034",
		"albedo": Color(0.28, 0.31, 0.30, 1.0),
		"roughness": 0.76,
		"metallic": 0.05,
		"normal_scale": 0.8,
		"uv_scale": 0.38,
		"triplanar": true,
	},
	"granite_plaza": {
		"folder": "PavingStones138",
		"albedo": Color(0.88, 0.86, 0.82, 1.0),
		"roughness": 0.74,
		"metallic": 0.0,
		"normal_scale": 0.75,
		"uv_scale": 0.25,
		"triplanar": true,
	},
	"granite_maroon": {
		"folder": "Marble012",
		"albedo": Color(0.50, 0.23, 0.21, 1.0),
		"roughness": 0.36,
		"metallic": 0.06,
		"normal_scale": 0.45,
		"uv_scale": 0.35,
		"triplanar": true,
	},
	"asphalt": {
		"folder": "Asphalt031",
		"albedo": Color(0.62, 0.64, 0.66, 1.0),
		"roughness": 0.88,
		"metallic": 0.0,
		"normal_scale": 0.9,
		"uv_scale": 0.20,
		"triplanar": true,
	},
	"roof_tiles": {
		"folder": "RoofingTiles010",
		"albedo": Color(0.86, 0.72, 0.64, 1.0),
		"roughness": 0.80,
		"metallic": 0.0,
		"normal_scale": 1.1,
		"uv_scale": 0.36,
		"triplanar": true,
	},
	"terrazzo": {
		"folder": "Terrazzo013",
		"albedo": Color(0.86, 0.86, 0.84, 1.0),
		"roughness": 0.42,
		"metallic": 0.04,
		"normal_scale": 0.35,
		"uv_scale": 0.48,
		"triplanar": true,
	},
	"grass": {
		"folder": "Grass004",
		"albedo": Color(0.56, 0.72, 0.42, 1.0),
		"roughness": 0.90,
		"metallic": 0.0,
		"normal_scale": 1.05,
		"uv_scale": 0.24,
		"triplanar": true,
	},
	"wood": {
		"folder": "Wood096",
		"albedo": Color(0.82, 0.68, 0.56, 1.0),
		"roughness": 0.58,
		"metallic": 0.0,
		"normal_scale": 0.7,
		"uv_scale": 0.45,
		"triplanar": true,
	},
	"h2o_slats": {
		"folder": "Wood096",
		"albedo": Color(0.56, 0.34, 0.24, 1.0),
		"roughness": 0.66,
		"metallic": 0.04,
		"normal_scale": 0.9,
		"uv_scale": 0.42,
		"triplanar": true,
	},
	"marble_white": {
		"folder": "Marble012",
		"albedo": Color(0.93, 0.92, 0.88, 1.0),
		"roughness": 0.32,
		"metallic": 0.04,
		"normal_scale": 0.35,
		"uv_scale": 0.35,
		"triplanar": true,
	},
	"bark": {
		"folder": "Bark014",
		"albedo": Color(0.74, 0.66, 0.58, 1.0),
		"roughness": 0.93,
		"metallic": 0.0,
		"normal_scale": 1.45,
		"uv_scale": 0.65,
		"triplanar": true,
	},
	"bark_whitewash": {
		"folder": "Bark014",
		"albedo": Color(0.88, 0.89, 0.86, 1.0),
		"skip_color_tex": true,
		"roughness": 0.90,
		"metallic": 0.0,
		"normal_scale": 1.25,
		"uv_scale": 0.65,
		"triplanar": true,
	},
}

const SUMMER_FOLIAGE_SHADER_PATH: String = "res://assets/shaders/summer_foliage.gdshader"
const SUMMER_TEXTURE_PATHS: Dictionary = {
	"platanus": "res://assets/textures/summer_ustc/summer_platanus_foliage.png",
	"camphor": "res://assets/textures/summer_ustc/summer_platanus_foliage.png",
	"cherry_summer": "res://assets/textures/summer_ustc/summer_platanus_foliage.png",
	"cedar": "res://assets/textures/summer_ustc/summer_cedar_bough.png",
	"boxwood": "res://assets/textures/summer_ustc/summer_boxwood_foliage.png",
	"loropetalum": "res://assets/textures/summer_ustc/summer_loropetalum_foliage.png",
	"wisteria": "res://assets/textures/summer_ustc/summer_wisteria_willow.png",
	"willow": "res://assets/textures/summer_ustc/summer_wisteria_willow.png",
	"skyline": "res://assets/textures/summer_ustc/ustc_summer_skyline.png",
}

var _material_cache: Dictionary = {}
var _summer_foliage_mat_cache: Dictionary = {}
var _summer_mesh_cache: Dictionary = {}
var _summer_shader_cache: Shader = null
var _scene_cache: Dictionary = {}
var _texture_cache: Dictionary = {}
var _nature_manifest_cache: Dictionary = {}
var _full_manifest_cache: Dictionary = {}
var _cjk_font: SystemFont = null
var _hdri_tex: Texture2D = null


func load_ustc_full_manifest() -> Dictionary:
	if not _full_manifest_cache.is_empty():
		return _full_manifest_cache
	if not FileAccess.file_exists(USTC_FULL_MANIFEST_PATH):
		push_warning("AssetLibrary: USTC full campus manifest missing at %s" % USTC_FULL_MANIFEST_PATH)
		return {}
	var txt := FileAccess.get_file_as_string(USTC_FULL_MANIFEST_PATH)
	var parsed: Variant = JSON.parse_string(txt)
	if parsed is Dictionary:
		_full_manifest_cache = parsed as Dictionary
	return _full_manifest_cache


func load_ustc_full_scene(path_or_key: String) -> PackedScene:
	var resolved: String = path_or_key
	if SCENE_PATHS.has(path_or_key):
		resolved = str(SCENE_PATHS[path_or_key])
	elif not path_or_key.begins_with("res://"):
		if path_or_key.ends_with(".scn"):
			resolved = "res://assets/models/ustc_full/" + path_or_key
		elif path_or_key.begins_with("ustc_env_"):
			resolved = "res://assets/models/ustc_full/environment/%s.scn" % path_or_key
		else:
			resolved = "res://assets/models/ustc_full/buildings/%s.scn" % path_or_key
	return load_scene(resolved)


func instantiate_ustc_full_scene(path_or_key: String) -> Node3D:
	var packed := load_ustc_full_scene(path_or_key)
	if packed == null:
		return null
	var inst := packed.instantiate()
	if inst is Node3D:
		return inst as Node3D
	var wrapper := Node3D.new()
	wrapper.add_child(inst)
	return wrapper


func load_ustc_nature_manifest() -> Dictionary:
	if not _nature_manifest_cache.is_empty():
		return _nature_manifest_cache
	if not FileAccess.file_exists(USTC_NATURE_MANIFEST_PATH):
		push_warning("AssetLibrary: USTC nature manifest missing at %s" % USTC_NATURE_MANIFEST_PATH)
		return {}
	var txt := FileAccess.get_file_as_string(USTC_NATURE_MANIFEST_PATH)
	var parsed: Variant = JSON.parse_string(txt)
	if parsed is Dictionary:
		_nature_manifest_cache = parsed as Dictionary
	return _nature_manifest_cache


func load_ustc_tree_mesh(proto_idx: int) -> Mesh:
	var clamped := clampi(proto_idx, 0, 10)
	var path := "res://assets/models/ustc_ext/nature/ustc_tree_%02d.res" % clamped
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Mesh


func _ready() -> void:
	_init_cjk_font()


func _init_cjk_font() -> void:
	if _cjk_font != null:
		return
	_cjk_font = SystemFont.new()
	_cjk_font.font_names = PackedStringArray([
		"Microsoft YaHei UI",
		"Microsoft YaHei",
		"SimHei",
		"DengXian",
		"SimSun",
		"Noto Sans CJK SC",
		"Arial",
	])
	_cjk_font.font_weight = 600
	_cjk_font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO


func get_cjk_font() -> Font:
	if _cjk_font == null:
		_init_cjk_font()
	return _cjk_font


func get_sky_hdri() -> Texture2D:
	if _hdri_tex == null and ResourceLoader.exists(HDRI_PATH):
		_hdri_tex = load(HDRI_PATH) as Texture2D
	return _hdri_tex


func create_campus_environment() -> Environment:
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := PanoramaSkyMaterial.new()
	var hdri := get_sky_hdri()
	if hdri != null:
		sky_mat.panorama = hdri
		sky_mat.energy_multiplier = 1.05
		sky.sky_material = sky_mat
	else:
		var proc := ProceduralSkyMaterial.new()
		proc.sky_top_color = Color(0.24, 0.50, 0.85)
		proc.sky_horizon_color = Color(0.76, 0.85, 0.94)
		sky.sky_material = proc

	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.72
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.05
	env.tonemap_white = 6.0
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssao_intensity = 1.4
	env.ssil_enabled = true
	env.ssil_intensity = 0.55
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.glow_bloom = 0.12
	env.fog_enabled = true
	env.fog_light_color = Color(0.78, 0.84, 0.92)
	env.fog_density = 0.0016
	env.fog_aerial_perspective = 0.45
	return env


func load_scene(key: String) -> PackedScene:
	if _scene_cache.has(key):
		return _scene_cache[key] as PackedScene
	var path: String = SCENE_PATHS.get(key, key)
	if not ResourceLoader.exists(path):
		push_warning("AssetLibrary: Scene not found for key '%s' (%s)" % [key, path])
		return null
	var packed := load(path) as PackedScene
	if packed != null:
		_scene_cache[key] = packed
	return packed


func instantiate_scene(key: String) -> Node3D:
	var packed := load_scene(key)
	if packed == null:
		return null
	var inst := packed.instantiate()
	if inst is Node3D:
		return inst as Node3D
	var wrapper := Node3D.new()
	wrapper.add_child(inst)
	return wrapper


func _load_tex(path: String) -> Texture2D:
	if _texture_cache.has(path):
		return _texture_cache[path] as Texture2D
	if not ResourceLoader.exists(path):
		return null
	var tex := load(path) as Texture2D
	if tex != null:
		_texture_cache[path] = tex
	return tex


## Returns verified res:// texture map paths for an AmbientCG 1K PBR set (e.g. "Asphalt031", "PavingStones138",
## "Bricks059", "Concrete034", "Terrazzo013", "Grass004", "Marble012") or a PBR_SPECS material key ("asphalt", "red_brick", etc.).
func get_texture_paths(set_name: String) -> Dictionary:
	var folder: String = set_name
	if PBR_SPECS.has(set_name):
		folder = str((PBR_SPECS[set_name] as Dictionary).get("folder", set_name))
	var base := "res://assets/textures/%s/%s_1K-JPG" % [folder, folder]
	var candidates := {
		"color": base + "_Color.jpg",
		"normal": base + "_NormalGL.jpg",
		"roughness": base + "_Roughness.jpg",
		"ao": base + "_AmbientOcclusion.jpg",
	}
	var out: Dictionary = {}
	for k in candidates.keys():
		var p: String = str(candidates[k])
		if ResourceLoader.exists(p):
			out[k] = p
	return out


## Loads and caches a specific PBR texture map ("color"|"albedo", "normal", "roughness", "ao") for any AmbientCG set or PBR_SPECS key.
func load_pbr_texture(set_name: String, map_type: String = "color") -> Texture2D:
	var key := map_type.to_lower()
	if key == "albedo" or key == "diffuse":
		key = "color"
	elif key == "normalgl" or key == "normal_gl":
		key = "normal"
	elif key == "ambientocclusion" or key == "ambient_occlusion":
		key = "ao"
	var paths := get_texture_paths(set_name)
	if not paths.has(key):
		return null
	return _load_tex(str(paths[key]))


func get_material(key: String, uv_scale_override: float = -1.0) -> StandardMaterial3D:
	var cache_key := key if uv_scale_override <= 0.0 else "%s@%.3f" % [key, uv_scale_override]
	if _material_cache.has(cache_key):
		return _material_cache[cache_key] as StandardMaterial3D

	var mat: StandardMaterial3D
	if PBR_SPECS.has(key):
		mat = _build_pbr_material(PBR_SPECS[key], uv_scale_override)
	else:
		mat = _build_special_material(key)

	_material_cache[cache_key] = mat
	return mat


func _build_pbr_material(spec: Dictionary, uv_scale_override: float) -> StandardMaterial3D:
	var folder: String = spec["folder"]
	var base := "res://assets/textures/%s/%s_1K-JPG" % [folder, folder]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = spec.get("albedo", Color.WHITE)
	mat.roughness = float(spec.get("roughness", 0.8))
	mat.metallic = float(spec.get("metallic", 0.0))

	if not bool(spec.get("skip_color_tex", false)):
		var color_tex := _load_tex(base + "_Color.jpg")
		if color_tex != null:
			mat.albedo_texture = color_tex

	var normal_tex := _load_tex(base + "_NormalGL.jpg")
	if normal_tex != null:
		mat.normal_enabled = true
		mat.normal_texture = normal_tex
		mat.normal_scale = float(spec.get("normal_scale", 1.0))

	var rough_tex := _load_tex(base + "_Roughness.jpg")
	if rough_tex != null:
		mat.roughness_texture = rough_tex

	var ao_tex := _load_tex(base + "_AmbientOcclusion.jpg")
	if ao_tex != null:
		mat.ao_enabled = true
		mat.ao_texture = ao_tex
		mat.ao_light_affect = float(spec.get("ao_light_affect", 0.45))

	var scale_val: float = uv_scale_override if uv_scale_override > 0.0 else float(spec.get("uv_scale", 0.4))
	if bool(spec.get("triplanar", true)):
		mat.uv1_triplanar = true
		mat.uv1_world_triplanar = true
		mat.uv1_scale = Vector3(scale_val, scale_val, scale_val)
	else:
		mat.uv1_scale = Vector3(scale_val, scale_val, 1.0)
	return mat


func _build_special_material(key: String) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	match key:
		"glass_window":
			mat.albedo_color = Color(0.09, 0.16, 0.24, 0.66)
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.roughness = 0.05
			mat.metallic = 0.32
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		"glass_clear":
			mat.albedo_color = Color(0.68, 0.80, 0.88, 0.34)
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.roughness = 0.05
			mat.metallic = 0.12
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		"bronze_statue":
			mat.albedo_color = Color(0.24, 0.20, 0.16, 1.0)
			mat.metallic = 0.86
			mat.roughness = 0.30
		"steel_silver":
			mat.albedo_color = Color(0.84, 0.86, 0.88, 1.0)
			mat.metallic = 0.90
			mat.roughness = 0.22
		"mullion_white":
			mat.albedo_color = Color(0.91, 0.91, 0.89, 1.0)
			mat.roughness = 0.45
			mat.metallic = 0.08
		"mullion_black":
			mat.albedo_color = Color(0.12, 0.13, 0.15, 1.0)
			mat.roughness = 0.38
			mat.metallic = 0.45
		"chalkboard_green":
			mat.albedo_color = Color(0.12, 0.26, 0.19, 1.0)
			mat.roughness = 0.82
		"water_pool":
			mat.albedo_color = Color(0.09, 0.26, 0.30, 0.84)
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.roughness = 0.06
			mat.metallic = 0.18
		"sakura_blossom":
			mat.albedo_color = Color(0.96, 0.74, 0.83, 1.0)
			mat.roughness = 0.65
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		"gold_calligraphy":
			mat.albedo_color = Color(0.90, 0.74, 0.30, 1.0)
			mat.metallic = 0.85
			mat.roughness = 0.24
		"street_sign_green":
			mat.albedo_color = Color(0.11, 0.42, 0.26, 1.0)
			mat.roughness = 0.35
			mat.metallic = 0.18
		"street_sign_blue":
			mat.albedo_color = Color(0.10, 0.36, 0.71, 1.0)
			mat.roughness = 0.35
			mat.metallic = 0.18
		"terracotta_tower":
			mat.albedo_color = Color(0.77, 0.33, 0.22, 1.0)
			mat.roughness = 0.76
		"weathered_stone":
			mat.albedo_color = Color(0.72, 0.70, 0.65, 1.0)
			mat.roughness = 0.86
			mat.metallic = 0.02
		"weathered_bronze":
			mat.albedo_color = Color(0.32, 0.25, 0.16, 1.0)
			mat.metallic = 0.78
			mat.roughness = 0.38
		_:
			mat.albedo_color = Color(0.75, 0.75, 0.75, 1.0)
			mat.roughness = 0.75
	return mat


## Builds a framed 3D USTC plaque / street sign node with crisp CJK Label3D typography.
## Measures exact font glyph bounds so title & subtitle NEVER overflow the board edges.
func create_sign_node(
	title_text: String,
	subtitle_text: String = "",
	size_meters: Vector2 = Vector2(2.6, 0.85),
	bg_color: Color = Color(0.14, 0.15, 0.17, 1.0),
	fg_color: Color = Color(0.94, 0.82, 0.44, 1.0),
	border_color: Color = Color(0.78, 0.68, 0.40, 1.0),
	double_sided: bool = false
) -> Node3D:
	var root := Node3D.new()
	root.name = "USTCSign"

	var thickness: float = 0.06
	var board_mesh := BoxMesh.new()
	board_mesh.size = Vector3(size_meters.x, size_meters.y, thickness)
	var board_mat := StandardMaterial3D.new()
	board_mat.albedo_color = bg_color
	board_mat.roughness = 0.36
	board_mat.metallic = 0.15
	var board := MeshInstance3D.new()
	board.mesh = board_mesh
	board.material_override = board_mat
	root.add_child(board)

	# Subtle metallic trim frame
	var frame_mesh := BoxMesh.new()
	frame_mesh.size = Vector3(size_meters.x + 0.07, size_meters.y + 0.07, thickness * 0.72)
	var frame_mat := StandardMaterial3D.new()
	frame_mat.albedo_color = border_color
	frame_mat.metallic = 0.62
	frame_mat.roughness = 0.32
	var frame := MeshInstance3D.new()
	frame.mesh = frame_mesh
	frame.material_override = frame_mat
	frame.position.z = 0.0 if double_sided else -0.006
	root.add_child(frame)

	var cjk_font: Font = get_cjk_font()
	var has_sub: bool = subtitle_text.strip_edges() != ""
	var max_text_w: float = size_meters.x * 0.86

	var sides: Array[float] = [1.0]
	if double_sided:
		sides.append(-1.0)
	for dir in sides:
		var z_off: float = dir * (thickness * 0.5 + 0.008)
		var rot_y: float = PI if dir < 0.0 else 0.0

		var title_max_h: float = size_meters.y * (0.44 if has_sub else 0.62)
		var title_y: float = size_meters.y * (0.16 if has_sub else 0.0)
		var title_lbl := _create_fitted_label3d(
			title_text,
			cjk_font,
			96,
			6,
			fg_color,
			max_text_w,
			title_max_h
		)
		title_lbl.position = Vector3(0.0, title_y, z_off)
		title_lbl.rotation.y = rot_y
		root.add_child(title_lbl)

		if has_sub:
			var sub_max_h: float = size_meters.y * 0.24
			var sub_y: float = -size_meters.y * 0.25
			var sub_color: Color = fg_color.lerp(Color.WHITE, 0.14)
			sub_color.a = 0.94
			var sub_lbl := _create_fitted_label3d(
				subtitle_text,
				cjk_font,
				56,
				4,
				sub_color,
				max_text_w,
				sub_max_h
			)
			sub_lbl.position = Vector3(0.0, sub_y, z_off)
			sub_lbl.rotation.y = rot_y
			root.add_child(sub_lbl)

	return root


func _create_fitted_label3d(
	text: String,
	font: Font,
	font_size: int,
	outline_size: int,
	color: Color,
	max_width_m: float,
	max_height_m: float
) -> Label3D:
	var lbl := Label3D.new()
	lbl.font = font
	lbl.text = text
	lbl.modulate = color
	lbl.outline_modulate = Color(0.05, 0.05, 0.06, 0.86)
	lbl.outline_size = outline_size
	lbl.font_size = font_size
	lbl.double_sided = false
	lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	var text_px: Vector2 = _measure_sign_text_px(font, text, font_size)
	var eff_w: float = maxf(text_px.x + float(outline_size) * 2.5, 1.0)
	var eff_h: float = maxf(text_px.y + float(outline_size) * 2.5, float(font_size))
	var px_by_w: float = max_width_m / eff_w
	var px_by_h: float = max_height_m / eff_h
	lbl.pixel_size = clampf(minf(px_by_w, px_by_h), 0.0004, 0.025)

	# Secondary exact AABB clamp (handles any kerning/font-metric edge cases on Windows CJK fonts)
	var aabb: AABB = lbl.get_aabb()
	if aabb.size.x > max_width_m and aabb.size.x > 0.001:
		lbl.pixel_size *= (max_width_m / aabb.size.x)
		aabb = lbl.get_aabb()
	if aabb.size.y > max_height_m and aabb.size.y > 0.001:
		lbl.pixel_size *= (max_height_m / aabb.size.y)
	return lbl


func _measure_sign_text_px(font: Font, text: String, font_size: int) -> Vector2:
	var measured := Vector2.ZERO
	if font != null:
		measured = font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1.0, font_size)

	# Conservative visual-width floor in case headless font metrics under-report CJK width
	var lines := text.split("\n")
	var est_max_w: float = 0.0
	for line in lines:
		var lw: float = 0.0
		for i in range(line.length()):
			var code: int = line.unicode_at(i)
			if code > 0x2E80:
				lw += float(font_size) * 1.04
			elif code == 32:
				lw += float(font_size) * 0.34
			elif code >= 65 and code <= 90:
				lw += float(font_size) * 0.72
			else:
				lw += float(font_size) * 0.58
		est_max_w = maxf(est_max_w, lw)
	var est_h: float = float(maxi(lines.size(), 1)) * float(font_size) * 1.24
	return Vector2(maxf(measured.x, est_max_w), maxf(measured.y, est_h))


## Creates a solid-bordered plaque background ImageTexture for 2D/UI or custom ShaderMaterial usage.
func create_sign_texture(
	bg_color: Color = Color(0.14, 0.15, 0.17, 1.0),
	border_color: Color = Color(0.84, 0.74, 0.42, 1.0),
	width: int = 256,
	height: int = 96,
	border_px: int = 6
) -> ImageTexture:
	var img := Image.create(width, height, false, Image.FORMAT_RGBA8)
	img.fill(bg_color)
	for x in range(width):
		for b in range(border_px):
			img.set_pixel(x, b, border_color)
			img.set_pixel(x, height - 1 - b, border_color)
	for y in range(height):
		for b in range(border_px):
			img.set_pixel(b, y, border_color)
			img.set_pixel(width - 1 - b, y, border_color)
	return ImageTexture.create_from_image(img)


# ===========================================================================
# Photorealistic July/August Summer USTC Botanical Materials & 3D Mesh Builders
# ===========================================================================
func _get_summer_foliage_shader() -> Shader:
	if _summer_shader_cache == null and ResourceLoader.exists(SUMMER_FOLIAGE_SHADER_PATH):
		_summer_shader_cache = load(SUMMER_FOLIAGE_SHADER_PATH) as Shader
	return _summer_shader_cache


## Returns cached ShaderMaterial using assets/shaders/summer_foliage.gdshader & edge-dilated RGBA summer textures.
## Supported kinds: "platanus", "camphor", "cherry_summer", "cedar", "boxwood", "loropetalum", "wisteria", "willow", "skyline".
func get_summer_foliage_material(kind: String) -> ShaderMaterial:
	var key := kind.strip_edges().to_lower()
	if not SUMMER_TEXTURE_PATHS.has(key):
		key = "platanus"
	if _summer_foliage_mat_cache.has(key):
		return _summer_foliage_mat_cache[key] as ShaderMaterial

	var mat := ShaderMaterial.new()
	var sh := _get_summer_foliage_shader()
	if sh != null:
		mat.shader = sh
	var tex := _load_tex(str(SUMMER_TEXTURE_PATHS[key]))
	if tex != null:
		mat.set_shader_parameter("albedo_tex", tex)

	match key:
		"platanus":
			mat.set_shader_parameter("alpha_scissor_threshold", 0.42)
			mat.set_shader_parameter("tint_color", Color(0.86, 0.94, 0.80, 1.0))
			mat.set_shader_parameter("backlight_color", Color(0.42, 0.62, 0.14, 1.0))
			mat.set_shader_parameter("backlight_strength", 0.46)
			mat.set_shader_parameter("wind_strength", 0.080)
			mat.set_shader_parameter("wind_speed", 1.65)
			mat.set_shader_parameter("roughness_val", 0.72)
			mat.set_shader_parameter("ao_core_strength", 0.40)
		"camphor":
			mat.set_shader_parameter("alpha_scissor_threshold", 0.42)
			mat.set_shader_parameter("tint_color", Color(0.68, 0.84, 0.64, 1.0))
			mat.set_shader_parameter("backlight_color", Color(0.32, 0.52, 0.12, 1.0))
			mat.set_shader_parameter("backlight_strength", 0.36)
			mat.set_shader_parameter("wind_strength", 0.062)
			mat.set_shader_parameter("wind_speed", 1.50)
			mat.set_shader_parameter("roughness_val", 0.66)
			mat.set_shader_parameter("ao_core_strength", 0.44)
		"cherry_summer":
			mat.set_shader_parameter("alpha_scissor_threshold", 0.42)
			mat.set_shader_parameter("tint_color", Color(0.76, 0.90, 0.68, 1.0))
			mat.set_shader_parameter("backlight_color", Color(0.44, 0.64, 0.16, 1.0))
			mat.set_shader_parameter("backlight_strength", 0.48)
			mat.set_shader_parameter("wind_strength", 0.085)
			mat.set_shader_parameter("wind_speed", 1.75)
			mat.set_shader_parameter("roughness_val", 0.70)
			mat.set_shader_parameter("ao_core_strength", 0.38)
		"cedar":
			mat.set_shader_parameter("alpha_scissor_threshold", 0.36)
			mat.set_shader_parameter("tint_color", Color(0.84, 0.94, 0.88, 1.0))
			mat.set_shader_parameter("backlight_color", Color(0.28, 0.48, 0.22, 1.0))
			mat.set_shader_parameter("backlight_strength", 0.32)
			mat.set_shader_parameter("wind_strength", 0.050)
			mat.set_shader_parameter("wind_speed", 1.35)
			mat.set_shader_parameter("roughness_val", 0.76)
			mat.set_shader_parameter("ao_core_strength", 0.44)
		"boxwood":
			mat.set_shader_parameter("alpha_scissor_threshold", 0.42)
			mat.set_shader_parameter("tint_color", Color(0.88, 0.94, 0.84, 1.0))
			mat.set_shader_parameter("backlight_color", Color(0.40, 0.58, 0.14, 1.0))
			mat.set_shader_parameter("backlight_strength", 0.36)
			mat.set_shader_parameter("wind_strength", 0.022)
			mat.set_shader_parameter("wind_speed", 1.40)
			mat.set_shader_parameter("roughness_val", 0.68)
			mat.set_shader_parameter("ao_core_strength", 0.40)
		"loropetalum":
			mat.set_shader_parameter("alpha_scissor_threshold", 0.42)
			mat.set_shader_parameter("tint_color", Color(0.95, 0.88, 0.90, 1.0))
			mat.set_shader_parameter("backlight_color", Color(0.54, 0.20, 0.30, 1.0))
			mat.set_shader_parameter("backlight_strength", 0.34)
			mat.set_shader_parameter("wind_strength", 0.022)
			mat.set_shader_parameter("wind_speed", 1.40)
			mat.set_shader_parameter("roughness_val", 0.70)
			mat.set_shader_parameter("ao_core_strength", 0.38)
		"wisteria", "willow":
			mat.set_shader_parameter("alpha_scissor_threshold", 0.38)
			mat.set_shader_parameter("tint_color", Color(0.86, 0.95, 0.80, 1.0))
			mat.set_shader_parameter("backlight_color", Color(0.46, 0.64, 0.16, 1.0))
			mat.set_shader_parameter("backlight_strength", 0.50)
			mat.set_shader_parameter("wind_strength", 0.100)
			mat.set_shader_parameter("wind_speed", 1.85)
			mat.set_shader_parameter("roughness_val", 0.68)
			mat.set_shader_parameter("ao_core_strength", 0.30)
		"skyline":
			mat.set_shader_parameter("alpha_scissor_threshold", 0.44)
			mat.set_shader_parameter("tint_color", Color(0.96, 0.98, 1.0, 1.0))
			mat.set_shader_parameter("backlight_color", Color(0.25, 0.32, 0.40, 1.0))
			mat.set_shader_parameter("backlight_strength", 0.0)
			mat.set_shader_parameter("wind_strength", 0.0)
			mat.set_shader_parameter("wind_speed", 0.0)
			mat.set_shader_parameter("roughness_val", 0.92)
			mat.set_shader_parameter("ao_core_strength", 0.0)
			mat.set_shader_parameter("uv_scale", 1.0)
			mat.set_shader_parameter("uv_scale_y", 1.0)

	_summer_foliage_mat_cache[key] = mat
	return mat


## Returns cached multi-surface photorealistic summer tree ArrayMesh (compatible with MeshInstance3D & MultiMeshInstance3D).
## Supported species: "platanus", "camphor", "cedar", "cherry_summer", "willow".
func get_summer_tree_mesh(species: String) -> ArrayMesh:
	var key := species.strip_edges().to_lower()
	if key != "platanus" and key != "camphor" and key != "cedar" and key != "cherry_summer" and key != "willow":
		key = "platanus"
	var cache_key := "tree::" + key
	if _summer_mesh_cache.has(cache_key):
		return _summer_mesh_cache[cache_key] as ArrayMesh

	var mesh: ArrayMesh
	match key:
		"cedar":
			mesh = _build_summer_cedar_tree_mesh()
		"willow":
			mesh = _build_summer_willow_tree_mesh()
		"camphor":
			mesh = _build_broadleaf_summer_tree_mesh("camphor", 195802, 9.6, 2.45, 0.34, 4.35, 44, true)
		"cherry_summer":
			mesh = _build_broadleaf_summer_tree_mesh("cherry_summer", 195803, 7.8, 1.95, 0.26, 3.85, 38, true)
		_:
			mesh = _build_broadleaf_summer_tree_mesh("platanus", 195801, 11.6, 3.35, 0.39, 4.85, 48, true)

	_summer_mesh_cache[cache_key] = mesh
	return mesh


## Returns cached photorealistic sculpted summer shrub / hedge / pergola vine curtain ArrayMesh.
## Supported kinds: "boxwood_sphere", "boxwood_hedge", "loropetalum_hedge", "wisteria_curtain".
func get_summer_shrub_mesh(kind: String) -> ArrayMesh:
	var key := kind.strip_edges().to_lower()
	if key != "boxwood_sphere" and key != "boxwood_hedge" and key != "loropetalum_hedge" and key != "wisteria_curtain":
		key = "boxwood_sphere"
	var cache_key := "shrub::" + key
	if _summer_mesh_cache.has(cache_key):
		return _summer_mesh_cache[cache_key] as ArrayMesh

	var mesh: ArrayMesh
	match key:
		"boxwood_hedge":
			mesh = _build_summer_hedge_box_mesh("boxwood", Color(0.11, 0.22, 0.08, 1.0), 195811)
		"loropetalum_hedge":
			mesh = _build_summer_hedge_box_mesh("loropetalum", Color(0.24, 0.09, 0.14, 1.0), 195812)
		"wisteria_curtain":
			mesh = _build_summer_wisteria_curtain_mesh()
		_:
			mesh = _build_summer_boxwood_sphere_mesh(195810)

	_summer_mesh_cache[cache_key] = mesh
	return mesh


func _build_broadleaf_summer_tree_mesh(
	foliage_kind: String,
	seed_val: int,
	total_h: float,
	fork_y: float,
	trunk_r: float,
	crown_r: float,
	card_count: int,
	whitewash_base: bool
) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var mesh := ArrayMesh.new()

	var st_white := SurfaceTool.new()
	var st_bark := SurfaceTool.new()
	var st_leaf := SurfaceTool.new()
	st_white.begin(Mesh.PRIMITIVE_TRIANGLES)
	st_bark.begin(Mesh.PRIMITIVE_TRIANGLES)
	st_leaf.begin(Mesh.PRIMITIVE_TRIANGLES)

	var white_h: float = minf(1.22, fork_y * 0.60)
	var p_root := Vector3(0.0, -0.10, 0.0)
	var p_mid1 := Vector3(rng.randf_range(-0.08, 0.08), white_h, rng.randf_range(-0.08, 0.08))
	var p_fork := Vector3(rng.randf_range(-0.14, 0.14), fork_y, rng.randf_range(-0.14, 0.14))

	if whitewash_base:
		_st_add_branch(st_white, p_root, p_mid1, trunk_r * 1.18, trunk_r * 0.90, 8, 0.0, 1.2)
		_st_add_branch(st_bark, p_mid1, p_fork, trunk_r * 0.90, trunk_r * 0.72, 8, 1.2, fork_y)
	else:
		_st_add_branch(st_bark, p_root, p_mid1, trunk_r * 1.18, trunk_r * 0.90, 8, 0.0, 1.2)
		_st_add_branch(st_bark, p_mid1, p_fork, trunk_r * 0.90, trunk_r * 0.72, 8, 1.2, fork_y)

	# Upper leader trunk reaching into crown heart
	var crown_center := Vector3(p_fork.x, fork_y + (total_h - fork_y) * 0.52, p_fork.z)
	var p_leader := crown_center + Vector3(rng.randf_range(-0.25, 0.25), (total_h - fork_y) * 0.16, rng.randf_range(-0.25, 0.25))
	_st_add_branch(st_bark, p_fork, p_leader, trunk_r * 0.68, trunk_r * 0.30, 6, 0.0, 2.5)

	# 6 spreading scaffold limbs + forked secondary branches
	var limb_tips: Array[Vector3] = [p_leader]
	var num_limbs: int = 6
	for i in range(num_limbs):
		var az: float = (TAU * float(i) / float(num_limbs)) + rng.randf_range(-0.24, 0.24)
		var reach: float = crown_r * rng.randf_range(0.56, 0.78)
		var rise: float = (total_h - fork_y) * rng.randf_range(0.42, 0.74)
		var start_p: Vector3 = p_fork.lerp(p_leader, rng.randf_range(0.05, 0.55))
		var mid_p: Vector3 = start_p + Vector3(cos(az) * reach * 0.55, rise * 0.56, sin(az) * reach * 0.55)
		var end_p: Vector3 = start_p + Vector3(cos(az) * reach, rise, sin(az) * reach)
		_st_add_branch(st_bark, start_p, mid_p, trunk_r * 0.42, trunk_r * 0.24, 6, 0.0, 2.0)
		_st_add_branch(st_bark, mid_p, end_p, trunk_r * 0.24, trunk_r * 0.11, 5, 0.0, 1.8)
		limb_tips.append(mid_p)
		limb_tips.append(end_p)

		# Secondary side twig off limb midpoint
		var sub_az: float = az + (0.62 if i % 2 == 0 else -0.62)
		var sub_end: Vector3 = mid_p + Vector3(cos(sub_az) * reach * 0.46, rise * 0.34, sin(sub_az) * reach * 0.46)
		_st_add_branch(st_bark, mid_p, sub_end, trunk_r * 0.18, trunk_r * 0.08, 5, 0.0, 1.4)
		limb_tips.append(sub_end)

	# 38-48 overlapping domed 3D leaf-card rosettes arranged in lush inner-core + outer-dome volumetric layers!
	# Uses Fibonacci sphere distribution + crossed rosette pairs so crowns look FULL & SHADY from ground AND air!
	var crown_h: float = total_h - fork_y
	for ci in range(card_count):
		var cpos: Vector3
		var card_w: float
		var card_h: float
		if ci < limb_tips.size():
			var tip: Vector3 = limb_tips[ci]
			cpos = tip + Vector3(rng.randf_range(-0.55, 0.55), rng.randf_range(0.05, 0.85), rng.randf_range(-0.55, 0.55))
			card_w = crown_r * rng.randf_range(0.68, 0.88)
			card_h = card_w * rng.randf_range(0.90, 1.08)
		else:
			var rem_i: int = ci - limb_tips.size()
			var rem_n: int = maxi(card_count - limb_tips.size(), 1)
			var frac: float = (float(rem_i) + 0.5) / float(rem_n)
			var az: float = float(rem_i) * 2.3999632 + rng.randf_range(-0.22, 0.22)
			# Mix dense lush inner shade layer (even) and billowing outer sunlit dome layer (odd)
			var is_inner: bool = (rem_i % 3 == 0)
			var y_n: float = lerpf(-0.58, 0.96, frac)
			var ring_r: float = sqrt(maxf(0.08, 1.0 - y_n * y_n * 0.82))
			var rad: float = crown_r * ring_r * (rng.randf_range(0.32, 0.58) if is_inner else rng.randf_range(0.68, 0.96))
			var y_pos: float = crown_center.y + y_n * (crown_h * 0.48)
			cpos = Vector3(crown_center.x + cos(az) * rad, maxf(fork_y + 0.55, y_pos), crown_center.z + sin(az) * rad)
			card_w = crown_r * (rng.randf_range(0.66, 0.84) if is_inner else rng.randf_range(0.60, 0.80))
			card_h = card_w * rng.randf_range(0.88, 1.08)

		var out_dir: Vector3 = (cpos - crown_center).normalized()
		if out_dir.length_squared() < 0.01:
			out_dir = Vector3.UP
		# Alternate outward-facing volumetric rosettes & slightly upturned sky-canopy cards for zero thin gaps!
		var basis: Basis
		if ci % 2 == 0:
			basis = _basis_from_normal((out_dir + Vector3(0.0, 0.28, 0.0)).normalized(), rng.randf_range(0.0, TAU))
		else:
			var yaw: float = atan2(out_dir.x, out_dir.z) + rng.randf_range(-0.65, 0.65)
			var pitch: float = rng.randf_range(-0.68, 0.24)
			var roll: float = rng.randf_range(-0.55, 0.55)
			basis = Basis.from_euler(Vector3(pitch, yaw, roll))
		_st_add_domed_card(st_leaf, cpos, basis, card_w, card_h, card_w * 0.16, crown_center, Rect2(0.01, 0.01, 0.98, 0.98))

	if whitewash_base:
		st_white.commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, get_material("bark_whitewash"))
	st_bark.commit(mesh)
	mesh.surface_set_material(mesh.get_surface_count() - 1, get_material("bark"))
	st_leaf.commit(mesh)
	mesh.surface_set_material(mesh.get_surface_count() - 1, get_summer_foliage_material(foliage_kind))
	return mesh


## Returns a cached realistic multi-tube diamond-frame campus bicycle ArrayMesh (origin at frame center y=0.68 above ground).
## Surface 0: painted cobalt-blue tubular diamond frame + fork; Surface 1: dark rubber/leather saddle & crankset accents.
func get_bicycle_frame_mesh() -> ArrayMesh:
	var cache_key := "prop::bicycle_frame"
	if _summer_mesh_cache.has(cache_key):
		return _summer_mesh_cache[cache_key] as ArrayMesh

	var mesh := ArrayMesh.new()
	var st_frame := SurfaceTool.new()
	var st_trim := SurfaceTool.new()
	st_frame.begin(Mesh.PRIMITIVE_TRIANGLES)
	st_trim.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Local coordinates relative to bike frame origin (0, 0.68, 0) where front wheel is at (0, -0.34, -0.52) and rear wheel is at (0, -0.34, +0.52)
	var p_rear := Vector3(0.0, -0.34, 0.52)
	var p_front := Vector3(0.0, -0.34, -0.52)
	var p_bb := Vector3(0.0, -0.34, 0.08)       # Bottom bracket crank center
	var p_seat_top := Vector3(0.0, 0.14, 0.22)  # Seat tube junction
	var p_head_top := Vector3(0.0, 0.16, -0.36) # Head tube top
	var p_head_bot := Vector3(0.0, -0.02, -0.41)# Head tube bottom
	var p_saddle := Vector3(0.0, 0.26, 0.25)    # Saddle post top

	# Main diamond triangle tubes
	_st_add_branch(st_frame, p_bb, p_seat_top, 0.022, 0.020, 6, 0.0, 1.0)
	_st_add_branch(st_frame, p_seat_top, p_head_top, 0.019, 0.019, 6, 0.0, 1.0)
	_st_add_branch(st_frame, p_bb, p_head_bot, 0.024, 0.022, 6, 0.0, 1.0)
	_st_add_branch(st_frame, p_head_bot, p_head_top, 0.025, 0.025, 6, 0.0, 1.0)

	# Rear triangle (chainstays + seatstays flanking rear hub +/-0.05m)
	for side in [-1.0, 1.0]:
		var rear_hub := p_rear + Vector3(side * 0.045, 0.0, 0.0)
		var bb_side := p_bb + Vector3(side * 0.032, 0.0, 0.0)
		var st_side := p_seat_top + Vector3(side * 0.024, -0.03, 0.0)
		_st_add_branch(st_frame, bb_side, rear_hub, 0.014, 0.011, 5, 0.0, 1.0)
		_st_add_branch(st_frame, st_side, rear_hub, 0.013, 0.010, 5, 0.0, 1.0)
		# Front fork blades flanking front hub
		var front_hub := p_front + Vector3(side * 0.045, 0.0, 0.0)
		var fork_crown := p_head_bot + Vector3(side * 0.036, -0.02, 0.0)
		_st_add_branch(st_frame, p_head_bot, fork_crown, 0.016, 0.015, 5, 0.0, 1.0)
		_st_add_branch(st_frame, fork_crown, front_hub, 0.015, 0.011, 5, 0.0, 1.0)

	# Dark chrome/leather saddle post, contoured saddle, stem & handlebars, and pedal crank hub
	_st_add_branch(st_trim, p_seat_top, p_saddle, 0.014, 0.014, 6, 0.0, 1.0)
	_st_add_branch(st_trim, p_saddle + Vector3(0.0, 0.015, 0.08), p_saddle + Vector3(0.0, 0.022, -0.10), 0.068, 0.034, 6, 0.0, 1.0)
	_st_add_branch(st_trim, p_head_top, p_head_top + Vector3(0.0, 0.14, -0.03), 0.015, 0.015, 6, 0.0, 1.0)
	_st_add_branch(st_trim, p_head_top + Vector3(-0.22, 0.15, -0.01), p_head_top + Vector3(0.22, 0.15, -0.01), 0.013, 0.013, 6, 0.0, 1.0)
	_st_add_branch(st_trim, p_bb + Vector3(-0.07, 0.0, 0.0), p_bb + Vector3(0.07, 0.0, 0.0), 0.055, 0.055, 8, 0.0, 1.0)

	var frame_mat := StandardMaterial3D.new()
	frame_mat.albedo_color = Color(0.14, 0.48, 0.78, 1.0)
	frame_mat.metallic = 0.48
	frame_mat.roughness = 0.34
	var trim_mat := StandardMaterial3D.new()
	trim_mat.albedo_color = Color(0.14, 0.15, 0.17, 1.0)
	trim_mat.metallic = 0.25
	trim_mat.roughness = 0.56

	st_frame.commit(mesh)
	mesh.surface_set_material(0, frame_mat)
	st_trim.commit(mesh)
	mesh.surface_set_material(1, trim_mat)

	_summer_mesh_cache[cache_key] = mesh
	return mesh


func _build_summer_cedar_tree_mesh() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 195804
	var mesh := ArrayMesh.new()

	var st_bark := SurfaceTool.new()
	var st_bough := SurfaceTool.new()
	st_bark.begin(Mesh.PRIMITIVE_TRIANGLES)
	st_bough.begin(Mesh.PRIMITIVE_TRIANGLES)

	const H: float = 13.0
	var crown_center := Vector3(0.0, 6.2, 0.0)
	# Straight stately Himalayan Cedar trunk (root flare -> tapering spire)
	_st_add_branch(st_bark, Vector3(0.0, -0.10, 0.0), Vector3(0.0, 3.2, 0.0), 0.42, 0.29, 8, 0.0, 3.3)
	_st_add_branch(st_bark, Vector3(0.0, 3.2, 0.0), Vector3(0.0, 7.8, 0.0), 0.29, 0.16, 7, 3.3, 7.8)
	_st_add_branch(st_bark, Vector3(0.0, 7.8, 0.0), Vector3(0.0, 12.2, 0.0), 0.16, 0.04, 6, 7.8, 12.2)

	# 10 lush overlapping pyramidal tiers of outward-draping Himalayan Cedar boughs + pitched side-fan cards!
	# Dense vertical spacing (0.95–1.05m) & rolled/pitched fans eliminate flat pancake look from ground level!
	var tiers: Array[Dictionary] = [
		{"y": 1.85, "count": 7, "len": 4.05, "w": 3.10, "droop": 0.44},
		{"y": 2.85, "count": 7, "len": 3.85, "w": 2.95, "droop": 0.42},
		{"y": 3.90, "count": 7, "len": 3.55, "w": 2.75, "droop": 0.39},
		{"y": 4.95, "count": 6, "len": 3.20, "w": 2.50, "droop": 0.36},
		{"y": 6.00, "count": 6, "len": 2.85, "w": 2.28, "droop": 0.32},
		{"y": 7.05, "count": 6, "len": 2.48, "w": 2.02, "droop": 0.28},
		{"y": 8.10, "count": 5, "len": 2.12, "w": 1.78, "droop": 0.24},
		{"y": 9.15, "count": 5, "len": 1.78, "w": 1.54, "droop": 0.18},
		{"y": 10.20,"count": 4, "len": 1.44, "w": 1.32, "droop": 0.10},
		{"y": 11.20,"count": 4, "len": 1.12, "w": 1.10, "droop": 0.02},
	]
	for ti in range(tiers.size()):
		var t: Dictionary = tiers[ti]
		var ty: float = float(t["y"])
		var cnt: int = int(t["count"])
		var blen: float = float(t["len"])
		var bw: float = float(t["w"])
		var droop: float = float(t["droop"])
		var phase: float = float(ti) * 0.48
		for bi in range(cnt):
			var az: float = phase + (TAU * float(bi) / float(cnt)) + rng.randf_range(-0.14, 0.14)
			var y_jit: float = ty + rng.randf_range(-0.24, 0.24)
			var dir_xz := Vector3(cos(az), 0.0, sin(az))
			# Supporting interior dark-bark limb stub on lower half
			if ti <= 4 and bi % 2 == 0:
				var br_end := Vector3(0.0, y_jit - blen * droop * 0.48, 0.0) + dir_xz * (blen * 0.56)
				_st_add_branch(st_bark, Vector3(0.0, y_jit, 0.0), br_end, 0.085, 0.03, 5, 0.0, 1.5)
			# Rolled/pitched sweeping cedar bough card (alternating ±26° banking so ground cameras see lush needle faces!)
			var bank: float = (0.44 if (bi + ti) % 2 == 0 else -0.44) + rng.randf_range(-0.10, 0.10)
			_st_add_cedar_bough_card(st_bough, Vector3(0.0, y_jit, 0.0), dir_xz, blen, bw, droop + rng.randf_range(-0.04, 0.05), bank, crown_center)

	# Crossed apical spire boughs crowning Y = 11.4 .. 13.5m
	for s_yaw in [0.0, PI * 0.33, PI * 0.67]:
		var sp_basis := Basis(Vector3.UP, s_yaw)
		_st_add_domed_card(st_bough, Vector3(0.0, 12.25, 0.0), sp_basis, 1.85, 2.55, 0.16, crown_center, Rect2(0.02, 0.02, 0.96, 0.96))

	st_bark.commit(mesh)
	mesh.surface_set_material(mesh.get_surface_count() - 1, get_material("bark"))
	st_bough.commit(mesh)
	mesh.surface_set_material(mesh.get_surface_count() - 1, get_summer_foliage_material("cedar"))
	return mesh


func _build_summer_willow_tree_mesh() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 195805
	var mesh := ArrayMesh.new()

	var st_bark := SurfaceTool.new()
	var st_crown := SurfaceTool.new()
	var st_drape := SurfaceTool.new()
	st_bark.begin(Mesh.PRIMITIVE_TRIANGLES)
	st_crown.begin(Mesh.PRIMITIVE_TRIANGLES)
	st_drape.begin(Mesh.PRIMITIVE_TRIANGLES)

	var p0 := Vector3(0.0, -0.10, 0.0)
	var p1 := Vector3(0.18, 1.55, 0.08)
	var p2 := Vector3(0.32, 3.05, 0.10)
	_st_add_branch(st_bark, p0, p1, 0.34, 0.25, 8, 0.0, 1.6)
	_st_add_branch(st_bark, p1, p2, 0.25, 0.19, 7, 1.6, 3.1)

	var crown_center := Vector3(0.25, 5.4, 0.08)
	# 5 wide arching willow boughs + upper crown leaf cards + 20 hanging willow vine curtains!
	for i in range(5):
		var az: float = (TAU * float(i) / 5.0) + rng.randf_range(-0.22, 0.22)
		var arch_mid := p2 + Vector3(cos(az) * 1.9, 2.15, sin(az) * 1.9)
		var arch_tip := p2 + Vector3(cos(az) * 3.5, 2.55, sin(az) * 3.5)
		_st_add_branch(st_bark, p2, arch_mid, 0.15, 0.09, 6, 0.0, 2.2)
		_st_add_branch(st_bark, arch_mid, arch_tip, 0.09, 0.04, 5, 0.0, 1.8)

		# Upper soft crown leaf clusters
		for pt in [arch_mid, arch_tip]:
			var out_d: Vector3 = (pt - crown_center).normalized()
			var b := Basis.from_euler(Vector3(-0.62, atan2(out_d.x, out_d.z), rng.randf_range(-0.4, 0.4)))
			_st_add_domed_card(st_crown, pt + Vector3(0.0, 0.55, 0.0), b, 2.6, 2.4, 0.35, crown_center, Rect2(0.02, 0.02, 0.96, 0.96))

	# Additional lush arched crown apex fill (non-flat normals -> zero pale sky glare!)
	for cap_i in range(6):
		var az: float = float(cap_i) * (TAU / 6.0) + 0.25
		var cpos := crown_center + Vector3(cos(az) * 1.45, 1.55, sin(az) * 1.45)
		var out_d: Vector3 = (cpos - crown_center).normalized()
		var cb := _basis_from_normal((out_d + Vector3(0.0, 0.35, 0.0)).normalized(), rng.randf_range(0.0, TAU))
		_st_add_domed_card(st_crown, cpos, cb, 2.75, 2.55, 0.42, crown_center, Rect2(0.02, 0.02, 0.96, 0.96))

	# 20 cascading weeping-willow frond curtains around outer perimeter draping toward ground/water!
	for wi in range(20):
		var az: float = (TAU * float(wi) / 20.0) + rng.randf_range(-0.12, 0.12)
		var ring_r: float = rng.randf_range(2.2, 3.85)
		var top_y: float = rng.randf_range(5.2, 6.7)
		var drape_h: float = rng.randf_range(3.2, 4.5)
		var drape_w: float = rng.randf_range(1.65, 2.25)
		var top_pos := Vector3(0.25 + cos(az) * ring_r, top_y, 0.08 + sin(az) * ring_r)
		var tang_yaw: float = az + PI * 0.5 + rng.randf_range(-0.32, 0.32)
		_st_add_hanging_curtain_sheet(st_drape, top_pos, tang_yaw, drape_w, drape_h, 0.22, crown_center)

	st_bark.commit(mesh)
	mesh.surface_set_material(mesh.get_surface_count() - 1, get_material("bark"))
	st_crown.commit(mesh)
	mesh.surface_set_material(mesh.get_surface_count() - 1, get_summer_foliage_material("cherry_summer"))
	st_drape.commit(mesh)
	mesh.surface_set_material(mesh.get_surface_count() - 1, get_summer_foliage_material("wisteria"))
	return mesh


func _build_summer_boxwood_sphere_mesh(seed_val: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var mesh := ArrayMesh.new()
	var center := Vector3(0.0, 0.56, 0.0)

	# Surface 0: Shaded dark-emerald solid interior volume core (prevents any hollow see-through angles!)
	var core_sm := SphereMesh.new()
	core_sm.radius = 0.42
	core_sm.height = 0.78
	core_sm.radial_segments = 12
	core_sm.rings = 6
	var st_core := SurfaceTool.new()
	st_core.create_from(core_sm, 0)
	var core_arr: Array = st_core.commit_to_arrays()
	var verts: PackedVector3Array = core_arr[Mesh.ARRAY_VERTEX]
	for i in range(verts.size()):
		verts[i] += center
	core_arr[Mesh.ARRAY_VERTEX] = verts
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, core_arr)
	var core_mat := StandardMaterial3D.new()
	core_mat.albedo_color = Color(0.08, 0.17, 0.05, 1.0)
	core_mat.roughness = 0.94
	mesh.surface_set_material(0, core_mat)

	# Surface 1: 16 intersecting outward-domed photorealistic boxwood foliage cards!
	var st_leaf := SurfaceTool.new()
	st_leaf.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(16):
		var y_n: float = 1.0 - (float(i) + 0.5) * (1.65 / 16.0)
		var r_n: float = sqrt(maxf(0.0, 1.0 - y_n * y_n))
		var theta: float = float(i) * 2.3999632
		var dir := Vector3(cos(theta) * r_n, y_n, sin(theta) * r_n).normalized()
		var cpos: Vector3 = center + dir * 0.36
		var basis := _basis_from_normal(dir, rng.randf_range(0.0, TAU))
		var sz: float = rng.randf_range(0.76, 0.94)
		_st_add_domed_card(st_leaf, cpos, basis, sz, sz, 0.12, center, Rect2(0.02, 0.02, 0.96, 0.96))

	st_leaf.commit(mesh)
	mesh.surface_set_material(1, get_summer_foliage_material("boxwood"))
	return mesh


func _build_summer_hedge_box_mesh(foliage_kind: String, core_col: Color, seed_val: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var mesh := ArrayMesh.new()
	const W: float = 2.0
	const H: float = 0.86
	const D: float = 0.96
	var center := Vector3(0.0, H * 0.5, 0.0)

	# Surface 0: Dense shaded interior foliage core (zero hollow gaps from ground OR aerial panorama!)
	var core_bm := BoxMesh.new()
	core_bm.size = Vector3(W - 0.18, H - 0.16, D - 0.20)
	var st_core := SurfaceTool.new()
	st_core.create_from(core_bm, 0)
	var core_arr: Array = st_core.commit_to_arrays()
	var verts: PackedVector3Array = core_arr[Mesh.ARRAY_VERTEX]
	for i in range(verts.size()):
		verts[i] += Vector3(0.0, (H - 0.16) * 0.5 + 0.02, 0.0)
	core_arr[Mesh.ARRAY_VERTEX] = verts
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, core_arr)
	var core_mat := StandardMaterial3D.new()
	core_mat.albedo_color = core_col
	core_mat.roughness = 0.95
	mesh.surface_set_material(0, core_mat)

	# Surface 1: 20 lush overlapping arched photographic foliage clusters wrapping top, front, back & ends!
	var st_leaf := SurfaceTool.new()
	st_leaf.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Top manicured canopy (6 overlapping horizontal/angled cards)
	for xi in range(3):
		var x: float = -0.62 + float(xi) * 0.62
		for zi in [-0.18, 0.18]:
			var nrm := Vector3(rng.randf_range(-0.18, 0.18), 1.0, zi * 0.7).normalized()
			var b := _basis_from_normal(nrm, rng.randf_range(0.0, TAU))
			_st_add_domed_card(st_leaf, Vector3(x, H - 0.06, zi), b, 0.96, 0.90, 0.12, center, Rect2(0.02, 0.02, 0.96, 0.96))

	# Front & Back lush manicured flanks (5 each = 10 cards)
	for side in [-1.0, 1.0]:
		for xi in range(5):
			var x: float = -0.82 + float(xi) * 0.41
			var y: float = rng.randf_range(0.36, 0.56)
			var nrm := Vector3(rng.randf_range(-0.16, 0.16), rng.randf_range(0.10, 0.34), side).normalized()
			var b := _basis_from_normal(nrm, rng.randf_range(-0.5, 0.5))
			_st_add_domed_card(st_leaf, Vector3(x, y, side * (D * 0.42)), b, 0.92, 0.88, 0.13, center, Rect2(0.02, 0.02, 0.96, 0.96))

	# Left & Right end caps (2 each = 4 cards)
	for eside in [-1.0, 1.0]:
		for zi in [-0.20, 0.20]:
			var nrm := Vector3(eside, 0.22, zi * 0.5).normalized()
			var b := _basis_from_normal(nrm, rng.randf_range(-0.4, 0.4))
			_st_add_domed_card(st_leaf, Vector3(eside * (W * 0.44), 0.46, zi), b, 0.88, 0.86, 0.12, center, Rect2(0.02, 0.02, 0.96, 0.96))

	st_leaf.commit(mesh)
	mesh.surface_set_material(1, get_summer_foliage_material(foliage_kind))
	return mesh


func _build_summer_wisteria_curtain_mesh() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ref_center := Vector3(0.0, -0.5, 0.0)
	# Dual gently undulating parallax vine curtains hanging from y = 0.0 down to y = -1.85m
	_st_add_hanging_curtain_sheet(st, Vector3(0.0, 0.0, 0.11), 0.0, 2.65, 1.85, 0.14, ref_center)
	_st_add_hanging_curtain_sheet(st, Vector3(0.0, 0.0, -0.11), PI, 2.55, 1.72, 0.14, ref_center)
	st.commit(mesh)
	mesh.surface_set_material(0, get_summer_foliage_material("wisteria"))
	return mesh


func _basis_from_normal(nrm: Vector3, spin_rad: float) -> Basis:
	var z_ax := nrm.normalized()
	var ref := Vector3.UP if absf(z_ax.dot(Vector3.UP)) < 0.92 else Vector3.RIGHT
	var x_ax := ref.cross(z_ax).normalized()
	var y_ax := z_ax.cross(x_ax).normalized()
	return Basis(x_ax, y_ax, z_ax) * Basis(Vector3.BACK, spin_rad)


func _st_add_branch(
	st: SurfaceTool,
	p0: Vector3,
	p1: Vector3,
	r0: float,
	r1: float,
	sides: int,
	v0: float,
	v1: float
) -> void:
	var axis: Vector3 = p1 - p0
	var seg_len: float = axis.length()
	if seg_len < 0.001:
		return
	var dir: Vector3 = axis / seg_len
	var ref := Vector3.RIGHT if absf(dir.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
	var u_ax := dir.cross(ref).normalized()
	var w_ax := dir.cross(u_ax).normalized()

	for i in range(sides):
		var a0: float = TAU * float(i) / float(sides)
		var a1: float = TAU * float(i + 1) / float(sides)
		var n0: Vector3 = (u_ax * cos(a0) + w_ax * sin(a0)).normalized()
		var n1: Vector3 = (u_ax * cos(a1) + w_ax * sin(a1)).normalized()
		var u0: float = float(i) / float(sides)
		var u1: float = float(i + 1) / float(sides)

		var q00 := p0 + n0 * r0
		var q10 := p0 + n1 * r0
		var q01 := p1 + n0 * r1
		var q11 := p1 + n1 * r1

		st.set_color(Color.WHITE)
		st.set_normal(n0); st.set_uv(Vector2(u0, v0)); st.add_vertex(q00)
		st.set_normal(n1); st.set_uv(Vector2(u1, v0)); st.add_vertex(q10)
		st.set_normal(n1); st.set_uv(Vector2(u1, v1)); st.add_vertex(q11)

		st.set_normal(n0); st.set_uv(Vector2(u0, v0)); st.add_vertex(q00)
		st.set_normal(n1); st.set_uv(Vector2(u1, v1)); st.add_vertex(q11)
		st.set_normal(n0); st.set_uv(Vector2(u0, v1)); st.add_vertex(q01)


func _st_add_domed_card(
	st: SurfaceTool,
	center: Vector3,
	basis: Basis,
	width: float,
	height: float,
	dome_depth: float,
	crown_center: Vector3,
	uv_rect: Rect2
) -> void:
	# 3x3 arched botanical patch (8 tris) with volumetric crown-projected normals!
	var grid_p: Array[Vector3] = []
	var grid_n: Array[Vector3] = []
	var grid_uv: Array[Vector2] = []
	var card_nrm: Vector3 = basis.z.normalized()
	for gy in range(3):
		var fy: float = float(gy) * 0.5
		var ly: float = (0.5 - fy) * height
		for gx in range(3):
			var fx: float = float(gx) * 0.5
			var lx: float = (fx - 0.5) * width
			var edge_r2: float = pow((fx - 0.5) * 2.0, 2.0) + pow((fy - 0.5) * 2.0, 2.0)
			var lz: float = dome_depth * maxf(0.0, 1.0 - edge_r2 * 0.65)
			var wp: Vector3 = center + basis * Vector3(lx, ly, lz)
			var radial: Vector3 = (wp - crown_center).normalized()
			if radial.length_squared() < 0.01:
				radial = card_nrm
			var wn: Vector3 = card_nrm.lerp(radial, 0.78).normalized()
			grid_p.append(wp)
			grid_n.append(wn)
			grid_uv.append(Vector2(uv_rect.position.x + fx * uv_rect.size.x, uv_rect.position.y + fy * uv_rect.size.y))

	for cy in range(2):
		for cx in range(2):
			var i00: int = cy * 3 + cx
			var i10: int = i00 + 1
			var i01: int = i00 + 3
			var i11: int = i01 + 1
			st.set_color(Color.WHITE)
			st.set_normal(grid_n[i00]); st.set_uv(grid_uv[i00]); st.add_vertex(grid_p[i00])
			st.set_normal(grid_n[i10]); st.set_uv(grid_uv[i10]); st.add_vertex(grid_p[i10])
			st.set_normal(grid_n[i11]); st.set_uv(grid_uv[i11]); st.add_vertex(grid_p[i11])

			st.set_normal(grid_n[i00]); st.set_uv(grid_uv[i00]); st.add_vertex(grid_p[i00])
			st.set_normal(grid_n[i11]); st.set_uv(grid_uv[i11]); st.add_vertex(grid_p[i11])
			st.set_normal(grid_n[i01]); st.set_uv(grid_uv[i01]); st.add_vertex(grid_p[i01])


func _st_add_cedar_bough_card(
	st: SurfaceTool,
	trunk_pt: Vector3,
	out_dir_xz: Vector3,
	bough_len: float,
	bough_w: float,
	droop_slope: float,
	bank_rad: float,
	crown_center: Vector3
) -> void:
	# Radial arched & banked Himalayan Cedar bough: V=1.0 anchored at trunk, V=0.0 fanning outward!
	var fwd: Vector3 = out_dir_xz.normalized()
	var base_right: Vector3 = Vector3.UP.cross(fwd).normalized()
	var right: Vector3 = (base_right * cos(bank_rad) + Vector3.UP * sin(bank_rad)).normalized()
	var up_local: Vector3 = fwd.cross(right).normalized()
	var grid_p: Array[Vector3] = []
	var grid_n: Array[Vector3] = []
	var grid_uv: Array[Vector2] = []

	for row in range(3):
		var along: float = float(row) * 0.5 # 0 = trunk base, 1 = outer tip
		var dist: float = 0.08 + along * bough_len
		# Graceful Himalayan Cedar sweeping droop with feathery uplifted outer tip!
		var y_curve: float = -dist * droop_slope + sin(along * PI) * 0.16 + (0.14 if row == 2 else 0.0)
		var v_uv: float = 0.98 - along * 0.96
		for col in range(3):
			var lat: float = (float(col) - 1.0) * (bough_w * 0.5)
			var arch_h: float = (0.24 if col == 1 else -0.08) * (0.45 + along * 0.55)
			var wp: Vector3 = trunk_pt + fwd * dist + right * lat + Vector3(0.0, y_curve, 0.0) + up_local * arch_h
			var radial: Vector3 = (wp - crown_center).normalized()
			var wn: Vector3 = Vector3.UP.lerp(radial, 0.68).normalized()
			grid_p.append(wp)
			grid_n.append(wn)
			grid_uv.append(Vector2(0.02 + float(col) * 0.48, v_uv))

	for ry in range(2):
		for cx in range(2):
			var i00: int = ry * 3 + cx
			var i10: int = i00 + 1
			var i01: int = i00 + 3
			var i11: int = i01 + 1
			st.set_color(Color.WHITE)
			st.set_normal(grid_n[i00]); st.set_uv(grid_uv[i00]); st.add_vertex(grid_p[i00])
			st.set_normal(grid_n[i10]); st.set_uv(grid_uv[i10]); st.add_vertex(grid_p[i10])
			st.set_normal(grid_n[i11]); st.set_uv(grid_uv[i11]); st.add_vertex(grid_p[i11])

			st.set_normal(grid_n[i00]); st.set_uv(grid_uv[i00]); st.add_vertex(grid_p[i00])
			st.set_normal(grid_n[i11]); st.set_uv(grid_uv[i11]); st.add_vertex(grid_p[i11])
			st.set_normal(grid_n[i01]); st.set_uv(grid_uv[i01]); st.add_vertex(grid_p[i01])


func _st_add_hanging_curtain_sheet(
	st: SurfaceTool,
	top_center: Vector3,
	yaw_rad: float,
	width: float,
	drop_h: float,
	wave_amp: float,
	crown_center: Vector3
) -> void:
	# Multi-segment gently S-undulating hanging vine curtain: V=0.0 at top anchor, V=1.0 at trailing tips!
	var b := Basis(Vector3.UP, yaw_rad)
	var grid_p: Array[Vector3] = []
	var grid_n: Array[Vector3] = []
	var grid_uv: Array[Vector2] = []
	for ry in range(4):
		var fy: float = float(ry) / 3.0
		var ly: float = -fy * drop_h
		var bulge_z: float = sin(fy * PI) * wave_amp
		for cx in range(3):
			var fx: float = float(cx) * 0.5
			var lx: float = (fx - 0.5) * width
			var ripple_z: float = cos(fx * PI * 2.0) * (wave_amp * 0.45)
			var wp: Vector3 = top_center + b * Vector3(lx, ly, bulge_z + ripple_z)
			var radial: Vector3 = (wp - crown_center).normalized()
			var wn: Vector3 = (b.z).lerp(radial, 0.55).normalized()
			grid_p.append(wp)
			grid_n.append(wn)
			grid_uv.append(Vector2(0.01 + fx * 0.98, 0.01 + fy * 0.98))

	for ry in range(3):
		for cx in range(2):
			var i00: int = ry * 3 + cx
			var i10: int = i00 + 1
			var i01: int = i00 + 3
			var i11: int = i01 + 1
			st.set_color(Color.WHITE)
			st.set_normal(grid_n[i00]); st.set_uv(grid_uv[i00]); st.add_vertex(grid_p[i00])
			st.set_normal(grid_n[i10]); st.set_uv(grid_uv[i10]); st.add_vertex(grid_p[i10])
			st.set_normal(grid_n[i11]); st.set_uv(grid_uv[i11]); st.add_vertex(grid_p[i11])

			st.set_normal(grid_n[i00]); st.set_uv(grid_uv[i00]); st.add_vertex(grid_p[i00])
			st.set_normal(grid_n[i11]); st.set_uv(grid_uv[i11]); st.add_vertex(grid_p[i11])
			st.set_normal(grid_n[i01]); st.set_uv(grid_uv[i01]); st.add_vertex(grid_p[i01])


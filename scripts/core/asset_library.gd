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
		"albedo": Color(0.92, 0.72, 0.64, 1.0),
		"roughness": 0.88,
		"metallic": 0.0,
		"normal_scale": 1.15,
		"uv_scale": 0.42,
		"triplanar": true,
	},
	"red_brick_alt": {
		"folder": "Bricks075A",
		"albedo": Color(0.88, 0.66, 0.56, 1.0),
		"roughness": 0.86,
		"metallic": 0.0,
		"normal_scale": 1.1,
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
		"albedo": Color(0.76, 0.86, 0.64, 1.0),
		"roughness": 0.92,
		"metallic": 0.0,
		"normal_scale": 0.85,
		"uv_scale": 0.22,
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
		"albedo": Color(0.82, 0.76, 0.70, 1.0),
		"roughness": 0.92,
		"metallic": 0.0,
		"normal_scale": 1.25,
		"uv_scale": 0.55,
		"triplanar": true,
	},
	"bark_whitewash": {
		"folder": "Bark014",
		"albedo": Color(0.93, 0.93, 0.91, 1.0),
		"roughness": 0.90,
		"metallic": 0.0,
		"normal_scale": 0.85,
		"uv_scale": 0.55,
		"triplanar": true,
	},
}

var _material_cache: Dictionary = {}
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
		mat.ao_light_affect = 0.45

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
			mat.albedo_color = Color(0.11, 0.17, 0.24, 0.62)
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.roughness = 0.08
			mat.metallic = 0.22
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		"glass_clear":
			mat.albedo_color = Color(0.68, 0.80, 0.88, 0.34)
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.roughness = 0.05
			mat.metallic = 0.12
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		"bronze_statue":
			mat.albedo_color = Color(0.26, 0.22, 0.18, 1.0)
			mat.metallic = 0.84
			mat.roughness = 0.34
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

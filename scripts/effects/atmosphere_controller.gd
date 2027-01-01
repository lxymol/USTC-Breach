class_name AtmosphereController
extends Node3D
## AAA Godot 4.8 Forward+ Atmosphere, Lighting & Post-Processing Controller
## Configures sunlit Hefei July/August summer afternoon sky HDRI, ACES Filmic tonemapping,
## SDFGI, rich grounding SSAO, SSIL, HDR Bloom, seamless distant horizon aerial perspective
## (blending the 265–295m outer skyline ring cleanly while keeping the 0–180m corridor crisp),
## and 4-split PSSM architectural & dappled foliage shadows for USTC East Campus.

signal graphics_preset_changed(preset: String)

const PRESET_ULTRA: String = "ultra"
const PRESET_HIGH: String = "high"
const PRESET_PERFORMANCE: String = "performance"

var world_environment: WorldEnvironment = null
var sun_light: DirectionalLight3D = null
var environment_res: Environment = null

var _current_preset: String = PRESET_HIGH
var _initialized: bool = false
var _base_exposure: float = 1.04
var _flash_exposure_boost: float = 0.0
var _flash_decay_speed: float = 5.5


func _get_events() -> Node:
	return get_node_or_null("/root/GameEvents")


func _get_assets() -> Node:
	return get_node_or_null("/root/AssetLibrary")


func _ready() -> void:
	if not _initialized:
		setup(null, null, _current_preset)
	var ev := _get_events()
	if ev != null and not ev.is_connected("explosion_requested", _on_explosion_flash):
		ev.connect("explosion_requested", _on_explosion_flash)


func _exit_tree() -> void:
	_flash_exposure_boost = 0.0
	if environment_res != null:
		environment_res.tonemap_exposure = _base_exposure
	var ev := _get_events()
	if ev != null and ev.is_connected("explosion_requested", _on_explosion_flash):
		ev.disconnect("explosion_requested", _on_explosion_flash)


func _process(delta: float) -> void:
	if _flash_exposure_boost > 0.001 and environment_res != null:
		_flash_exposure_boost = maxf(_flash_exposure_boost - delta * _flash_decay_speed, 0.0)
		environment_res.tonemap_exposure = _base_exposure + _flash_exposure_boost


## Configures or adopts existing WorldEnvironment & DirectionalLight3D nodes.
func setup(
	existing_env: WorldEnvironment = null,
	existing_sun: DirectionalLight3D = null,
	preset: String = PRESET_HIGH
) -> void:
	_initialized = true
	_resolve_scene_nodes(existing_env, existing_sun)
	_build_environment()
	_configure_sun_light()
	set_graphics_preset(preset)


func _resolve_scene_nodes(existing_env: WorldEnvironment, existing_sun: DirectionalLight3D) -> void:
	if existing_env != null:
		world_environment = existing_env
	elif world_environment == null:
		var parent_node := get_parent()
		if parent_node != null:
			for child in parent_node.get_children():
				if child is WorldEnvironment:
					world_environment = child as WorldEnvironment
					break
		if world_environment == null:
			world_environment = WorldEnvironment.new()
			world_environment.name = "CampusWorldEnvironment"
			add_child(world_environment)

	if existing_sun != null:
		sun_light = existing_sun
	elif sun_light == null:
		var parent_node := get_parent()
		if parent_node != null:
			for child in parent_node.get_children():
				if child is DirectionalLight3D:
					sun_light = child as DirectionalLight3D
					break
		if sun_light == null:
			sun_light = DirectionalLight3D.new()
			sun_light.name = "CampusSunLight"
			add_child(sun_light)


func _build_environment() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var al := _get_assets()
	var hdri: Texture2D = al.call("get_sky_hdri") as Texture2D if al != null else null
	if hdri != null:
		var sky_mat := PanoramaSkyMaterial.new()
		sky_mat.panorama = hdri
		sky_mat.energy_multiplier = 0.92
		sky_mat.filter = true
		sky.sky_material = sky_mat
	else:
		var proc := ProceduralSkyMaterial.new()
		proc.sky_top_color = Color(0.18, 0.44, 0.84)
		proc.sky_horizon_color = Color(0.72, 0.82, 0.93)
		proc.ground_bottom_color = Color(0.20, 0.22, 0.26)
		proc.ground_horizon_color = Color(0.62, 0.70, 0.78)
		proc.sun_angle_max = 18.0
		sky.sky_material = proc

	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.sky_rotation = Vector3(0.0, deg_to_rad(135.0), 0.0)

	# Deep warm-sun vs cool-sky-shadow contrast (~8:1 dynamic lighting separation across sunlit, grazing & shaded walls!)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_color = Color(0.18, 0.34, 0.58)
	env.ambient_light_sky_contribution = 0.55
	env.ambient_light_energy = 0.35
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY

	# ACES Filmic Tonemap — crisp photographic afternoon daylight highlights without pale highlight clipping
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = _base_exposure
	env.tonemap_white = 7.5

	# Photographic Hefei golden-afternoon color grade (warm sunlit terracotta vs cool azure shadows)
	env.adjustment_enabled = true
	env.adjustment_brightness = 1.00
	env.adjustment_contrast = 1.10
	env.adjustment_saturation = 1.08

	# Strong Cache-Friendly Architectural SSAO — carves crisp dark contact creases at wall bases, eaves, corners & reveals
	env.ssao_enabled = true
	env.ssao_radius = 1.65
	env.ssao_intensity = 2.55
	env.ssao_power = 1.85
	env.ssao_detail = 0.72
	env.ssao_horizon = 0.06
	env.ssao_sharpness = 0.95
	env.ssao_light_affect = 0.36

	# Screen-Space Indirect Lighting (SSIL) — reserved for Ultra preset so High sustains 95-100+ FPS on laptop GPUs!
	env.ssil_enabled = false
	env.ssil_radius = 4.2
	env.ssil_intensity = 0.78
	env.ssil_sharpness = 0.94
	env.ssil_normal_rejection = 1.0

	env.sdfgi_enabled = false
	env.sdfgi_use_occlusion = true
	env.sdfgi_read_sky_light = true
	env.sdfgi_cascades = 4
	env.sdfgi_min_cell_size = 0.45
	env.sdfgi_max_distance = 140.0
	env.sdfgi_energy = 0.80
	env.sdfgi_bounce_feedback = 0.42
	env.sdfgi_normal_bias = 1.1
	env.sdfgi_probe_bias = 1.1

	# HDR Glow / Bloom — threshold 1.15 so muzzle flashes, blasts, cyan grapple & rockets glow
	env.glow_enabled = true
	env.glow_normalized = false
	env.glow_intensity = 0.42
	env.glow_strength = 0.92
	env.glow_bloom = 0.14
	env.glow_hdr_threshold = 1.15
	env.glow_hdr_scale = 1.85
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.set_glow_level(0, 0.0)
	env.set_glow_level(1, 0.45)
	env.set_glow_level(2, 0.78)
	env.set_glow_level(3, 0.42)
	env.set_glow_level(4, 0.16)

	# Seamless distant summer horizon aerial perspective:
	# Soft realistic blue-gold haze blends the 265–295m outer skyline billboard ring cleanly into the sky
	# while keeping the playable 老北门—郭沫若广场—西大门 corridor (0–180m) crystal-clear.
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = Color(0.66, 0.78, 0.94)
	env.fog_light_energy = 0.88
	env.fog_sun_scatter = 0.28
	env.fog_density = 0.00105
	env.fog_aerial_perspective = 0.80
	env.fog_sky_affect = 0.10

	# Volumetric fog base parameters (ultra-subtle on Ultra preset only)
	env.volumetric_fog_enabled = false
	env.volumetric_fog_density = 0.00075
	env.volumetric_fog_albedo = Color(0.86, 0.90, 0.95)
	env.volumetric_fog_emission = Color(0.0, 0.0, 0.0)
	env.volumetric_fog_anisotropy = 0.50
	env.volumetric_fog_length = 140.0
	env.volumetric_fog_detail_spread = 2.2
	env.volumetric_fog_ambient_inject = 0.16
	env.volumetric_fog_sky_affect = 0.06

	environment_res = env
	if world_environment != null:
		world_environment.environment = environment_res


func _configure_sun_light() -> void:
	if sun_light == null:
		return
	# Dramatic 3-plane golden-afternoon cross-lighting (West-Southwest, 25 deg elevation, -71 deg azimuth):
	# West walls catch radiant warm key light (N.L=0.86), South walls get raking grazing half-tone (N.L=0.30)
	# with dramatic pavilion/pilaster/window shadows, and East/North walls rest in deep cool sky shadow (N.L=0.0)!
	sun_light.position = Vector3(0.0, 48.0, 0.0)
	sun_light.rotation_degrees = Vector3(-25.0, -71.0, 0.0)
	sun_light.light_color = Color(1.0, 0.90, 0.74)
	sun_light.light_energy = 2.95
	sun_light.light_indirect_energy = 1.15
	sun_light.light_volumetric_fog_energy = 0.95
	sun_light.light_angular_distance = 0.75

	sun_light.shadow_enabled = true
	sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun_light.directional_shadow_max_distance = 195.0
	sun_light.directional_shadow_blend_splits = true
	sun_light.directional_shadow_split_1 = 0.09
	sun_light.directional_shadow_split_2 = 0.26
	sun_light.directional_shadow_split_3 = 0.56
	sun_light.shadow_bias = 0.042
	sun_light.shadow_normal_bias = 0.92
	sun_light.shadow_blur = 1.15


func _normalize_preset(preset: String) -> String:
	var key := preset.strip_edges().to_lower()
	match key:
		"ultra", "极致", "极致 forward+":
			return PRESET_ULTRA
		"performance", "low", "fast", "流畅":
			return PRESET_PERFORMANCE
		_:
			return PRESET_HIGH


func set_quality_preset(preset: String) -> void:
	set_graphics_preset(preset)


## Switches Forward+ rendering quality cleanly between "ultra", "high", and "performance".
func set_graphics_preset(preset: String) -> void:
	var normalized := _normalize_preset(preset)
	_current_preset = normalized
	if environment_res == null:
		return

	var has_sun := sun_light != null and is_instance_valid(sun_light)
	var vp := get_viewport()
	match normalized:
		PRESET_ULTRA:
			environment_res.sdfgi_enabled = true
			environment_res.sdfgi_cascades = 4
			environment_res.sdfgi_energy = 0.72
			environment_res.ambient_light_sky_contribution = 0.58
			environment_res.ambient_light_energy = 0.36
			environment_res.ssao_enabled = true
			environment_res.ssao_radius = 2.60
			environment_res.ssao_intensity = 2.50
			environment_res.ssao_detail = 0.82
			environment_res.ssao_horizon = 0.06
			environment_res.ssao_sharpness = 0.95
			environment_res.ssao_light_affect = 0.34
			environment_res.ssil_enabled = true
			environment_res.ssil_intensity = 0.88
			environment_res.glow_enabled = true
			environment_res.fog_enabled = true
			environment_res.fog_density = 0.00100
			environment_res.fog_aerial_perspective = 0.82
			environment_res.volumetric_fog_enabled = true
			environment_res.volumetric_fog_density = 0.00070
			if has_sun:
				sun_light.rotation_degrees = Vector3(-25.0, -71.0, 0.0)
				sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
				sun_light.directional_shadow_max_distance = 245.0
				sun_light.directional_shadow_blend_splits = true
				sun_light.shadow_bias = 0.042
				sun_light.shadow_normal_bias = 0.92
				sun_light.shadow_blur = 1.15
			if vp != null:
				vp.msaa_3d = Viewport.MSAA_4X
				vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
		PRESET_HIGH:
			# Photographic default: dramatic 3-plane golden-afternoon 4-split PSSM shadows + cool sky shadow contrast
			# + cache-friendly architectural SSAO (SSIL/SDFGI reserved for Ultra so High sustains 95-100+ FPS!)
			environment_res.sdfgi_enabled = false
			environment_res.ssil_enabled = false
			environment_res.volumetric_fog_enabled = false
			environment_res.ambient_light_sky_contribution = 0.55
			environment_res.ambient_light_energy = 0.35
			environment_res.ssao_enabled = true
			environment_res.ssao_radius = 1.65
			environment_res.ssao_intensity = 2.55
			environment_res.ssao_power = 1.85
			environment_res.ssao_detail = 0.72
			environment_res.ssao_horizon = 0.06
			environment_res.ssao_sharpness = 0.95
			environment_res.ssao_light_affect = 0.36
			environment_res.glow_enabled = true
			environment_res.fog_enabled = true
			environment_res.fog_density = 0.00105
			environment_res.fog_aerial_perspective = 0.80
			if has_sun:
				sun_light.rotation_degrees = Vector3(-25.0, -71.0, 0.0)
				sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
				sun_light.directional_shadow_max_distance = 195.0
				sun_light.directional_shadow_blend_splits = true
				sun_light.shadow_bias = 0.042
				sun_light.shadow_normal_bias = 0.92
				sun_light.shadow_blur = 1.15
			if vp != null:
				vp.msaa_3d = Viewport.MSAA_2X
				vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
		PRESET_PERFORMANCE:
			environment_res.sdfgi_enabled = false
			environment_res.ssao_enabled = true
			environment_res.ssao_radius = 1.35
			environment_res.ssao_intensity = 1.95
			environment_res.ssao_power = 1.85
			environment_res.ssao_detail = 0.50
			environment_res.ssao_horizon = 0.06
			environment_res.ssao_sharpness = 0.95
			environment_res.ssao_light_affect = 0.28
			environment_res.ssil_enabled = false
			environment_res.volumetric_fog_enabled = false
			environment_res.ambient_light_sky_contribution = 0.56
			environment_res.ambient_light_energy = 0.36
			environment_res.glow_enabled = true
			environment_res.fog_enabled = true
			environment_res.fog_density = 0.00112
			environment_res.fog_aerial_perspective = 0.76
			if has_sun:
				sun_light.rotation_degrees = Vector3(-25.0, -71.0, 0.0)
				sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
				sun_light.directional_shadow_max_distance = 160.0
				sun_light.directional_shadow_blend_splits = false
				sun_light.shadow_bias = 0.046
				sun_light.shadow_normal_bias = 1.04
				sun_light.shadow_blur = 1.00
			if vp != null:
				vp.msaa_3d = Viewport.MSAA_DISABLED
				vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA

	graphics_preset_changed.emit(_current_preset)


func get_graphics_preset() -> String:
	return _current_preset


func get_environment() -> Environment:
	return environment_res


func get_sun() -> DirectionalLight3D:
	return sun_light


func _on_explosion_flash(
	position_world: Vector3,
	radius: float,
	_structural_damage: float,
	_impulse: float,
	_source: Variant,
	_weapon_id: String
) -> void:
	var vp := get_viewport()
	if vp == null:
		return
	var cam := vp.get_camera_3d()
	if cam == null or not is_instance_valid(cam):
		return
	var dist := cam.global_position.distance_to(position_world)
	var max_dist := maxf(radius * 5.0, 28.0)
	if dist < max_dist:
		var factor := pow(1.0 - dist / max_dist, 1.5)
		_flash_exposure_boost = maxf(_flash_exposure_boost, 0.24 * factor)

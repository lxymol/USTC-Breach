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
var _base_exposure: float = 1.00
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
		sky_mat.energy_multiplier = 1.00
		sky_mat.filter = true
		sky.sky_material = sky_mat
	else:
		var proc := ProceduralSkyMaterial.new()
		proc.sky_top_color = Color(0.22, 0.48, 0.86)
		proc.sky_horizon_color = Color(0.76, 0.85, 0.94)
		proc.ground_bottom_color = Color(0.24, 0.26, 0.28)
		proc.ground_horizon_color = Color(0.68, 0.74, 0.80)
		proc.sun_angle_max = 18.0
		sky.sky_material = proc

	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.sky_rotation = Vector3(0.0, deg_to_rad(145.0), 0.0)

	# Ambient & IBL reflections from HDRI (balanced July daylight shadow depth without flat fill)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.76
	env.ambient_light_energy = 0.92
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY

	# ACES Filmic Tonemap — crisp photographic summer daylight clarity with zero pale washout
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = _base_exposure
	env.tonemap_white = 6.2

	# Rich photographic Hefei July/August summer afternoon color grade
	env.adjustment_enabled = true
	env.adjustment_brightness = 0.99
	env.adjustment_contrast = 1.09
	env.adjustment_saturation = 1.10

	# Strengthened SSAO — grounds manicured boxwood hedges, granite curbs, benches, tree roots & red-brick foundations
	env.ssao_enabled = true
	env.ssao_radius = 1.45
	env.ssao_intensity = 1.50
	env.ssao_power = 1.60
	env.ssao_detail = 0.68
	env.ssao_horizon = 0.06
	env.ssao_sharpness = 0.96
	env.ssao_light_affect = 0.24

	# SSIL & SDFGI — disabled by default on High/Performance for rock-solid Vulkan stability & FPS
	# (enabled only when user explicitly selects Ultra!)
	env.ssil_enabled = false
	env.ssil_radius = 4.0
	env.ssil_intensity = 0.55
	env.ssil_sharpness = 0.92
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
	env.fog_light_color = Color(0.68, 0.80, 0.94)
	env.fog_light_energy = 0.92
	env.fog_sun_scatter = 0.18
	env.fog_density = 0.00115
	env.fog_aerial_perspective = 0.78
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
	# Warm golden-white July/August Hefei afternoon sun (South-Southwest, 46 deg elevation):
	# Casts rich dappled plane-tree & cedar shadows across Guo Moruo Square & roads while
	# lighting 一教 red brick, 老图书馆 arches, and 水上报告厅 with crisp architectural relief.
	sun_light.position = Vector3(0.0, 48.0, 0.0)
	sun_light.rotation_degrees = Vector3(-46.0, -34.0, 0.0)
	sun_light.light_color = Color(1.0, 0.96, 0.89)
	sun_light.light_energy = 1.82
	sun_light.light_indirect_energy = 1.02
	sun_light.light_volumetric_fog_energy = 0.90
	sun_light.light_angular_distance = 0.58

	sun_light.shadow_enabled = true
	sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun_light.directional_shadow_max_distance = 195.0
	sun_light.directional_shadow_blend_splits = true
	sun_light.directional_shadow_split_1 = 0.08
	sun_light.directional_shadow_split_2 = 0.24
	sun_light.directional_shadow_split_3 = 0.52
	sun_light.shadow_bias = 0.025
	sun_light.shadow_normal_bias = 1.05
	sun_light.shadow_blur = 0.95


func _normalize_preset(preset: String) -> String:
	var key := preset.strip_edges().to_lower()
	match key:
		"ultra", "极致", "极致 forward+":
			return PRESET_ULTRA
		"performance", "low", "fast", "流畅":
			return PRESET_PERFORMANCE
		_:
			return PRESET_HIGH


## Switches Forward+ rendering quality cleanly between "ultra", "high", and "performance".
func set_graphics_preset(preset: String) -> void:
	var normalized := _normalize_preset(preset)
	_current_preset = normalized
	if environment_res == null:
		return

	var vp := get_viewport()
	match normalized:
		PRESET_ULTRA:
			environment_res.sdfgi_enabled = true
			environment_res.sdfgi_cascades = 4
			environment_res.sdfgi_energy = 0.78
			environment_res.ambient_light_sky_contribution = 0.70
			environment_res.ambient_light_energy = 0.84
			environment_res.ssao_enabled = true
			environment_res.ssao_radius = 1.45
			environment_res.ssao_intensity = 1.58
			environment_res.ssao_detail = 0.72
			environment_res.ssil_enabled = true
			environment_res.ssil_intensity = 0.52
			environment_res.glow_enabled = true
			environment_res.fog_enabled = true
			environment_res.fog_density = 0.00105
			environment_res.fog_aerial_perspective = 0.80
			environment_res.volumetric_fog_enabled = true
			environment_res.volumetric_fog_density = 0.00075
			if sun_light != null:
				sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
				sun_light.directional_shadow_max_distance = 225.0
				sun_light.directional_shadow_blend_splits = true
			if vp != null:
				vp.msaa_3d = Viewport.MSAA_4X
				vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
		PRESET_HIGH:
			# Rock-solid high-FPS default: crisp July HDRI sky IBL + rich grounding SSAO + 4-split 195m shadows
			# (SDFGI, SSIL & Volumetric Fog OFF to avoid dynamic-destruction GPU TDR spikes!)
			environment_res.sdfgi_enabled = false
			environment_res.ssil_enabled = false
			environment_res.volumetric_fog_enabled = false
			environment_res.ambient_light_sky_contribution = 0.76
			environment_res.ambient_light_energy = 0.92
			environment_res.ssao_enabled = true
			environment_res.ssao_radius = 1.45
			environment_res.ssao_intensity = 1.50
			environment_res.ssao_detail = 0.68
			environment_res.glow_enabled = true
			environment_res.fog_enabled = true
			environment_res.fog_density = 0.00115
			environment_res.fog_aerial_perspective = 0.78
			if sun_light != null:
				sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
				sun_light.directional_shadow_max_distance = 195.0
				sun_light.directional_shadow_blend_splits = true
			if vp != null:
				vp.msaa_3d = Viewport.MSAA_2X
				vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
		PRESET_PERFORMANCE:
			environment_res.sdfgi_enabled = false
			environment_res.ssao_enabled = false
			environment_res.ssil_enabled = false
			environment_res.volumetric_fog_enabled = false
			environment_res.ambient_light_sky_contribution = 0.80
			environment_res.ambient_light_energy = 0.96
			environment_res.glow_enabled = true
			environment_res.fog_enabled = true
			environment_res.fog_density = 0.00120
			environment_res.fog_aerial_perspective = 0.74
			if sun_light != null:
				sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
				sun_light.directional_shadow_max_distance = 135.0
				sun_light.directional_shadow_blend_splits = false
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

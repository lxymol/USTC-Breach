class_name VFXManager
extends Node3D
## AAA Realistic High-Impact Explosion, Fine-Grained Destruction & Weapon VFX Manager
## Uses BlastMesh.glb, SparkParticle.glb, GPU particle bursts, pooled ground/wall Decals,
## volumetric muzzle flashes, bullet tracers, sakura petal showers, and trauma camera shake.

const MAX_SCORCH_DECALS: int = 64
const MAX_BULLET_DECALS: int = 64
const MAX_ACTIVE_TEMP_NODES: int = 96

## Adapted from vendor_ref/tps_demo/camera_noise_shake_effect.gd
## Supports delta-safe attachment to active FPS/TPS Camera3D without fighting mouse-look!
class CameraShakeHelper extends RefCounted:
	const SPEED: float = 1.15
	const DEFAULT_DECAY_RATE: float = 1.55
	const MAX_YAW: float = 0.048
	const MAX_PITCH: float = 0.052
	const MAX_ROLL: float = 0.095
	const MAX_POS_OFFSET: float = 0.14
	const MAX_TRAUMA: float = 1.25

	var trauma: float = 0.0
	var decay_rate: float = DEFAULT_DECAY_RATE
	var time: float = 0.0
	var noise: FastNoiseLite = FastNoiseLite.new()
	var noise_seed: int = 1337

	var current_rotation_offset: Vector3 = Vector3.ZERO
	var current_position_offset: Vector3 = Vector3.ZERO

	var _attached_camera: Camera3D = null
	var _last_applied_rot: Vector3 = Vector3.ZERO
	var _last_applied_h: float = 0.0
	var _last_applied_v: float = 0.0

	func _init() -> void:
		noise_seed = randi()
		noise.seed = noise_seed
		noise.noise_type = FastNoiseLite.TYPE_PERLIN
		noise.fractal_octaves = 2
		noise.fractal_lacunarity = 2.0

	func attach_camera(cam: Camera3D) -> void:
		if _attached_camera != null and is_instance_valid(_attached_camera):
			_clear_applied_from_camera()
		_attached_camera = cam
		_last_applied_rot = Vector3.ZERO
		_last_applied_h = 0.0
		_last_applied_v = 0.0

	func add_trauma(amount: float, duration: float = 0.55) -> void:
		trauma = minf(trauma + clampf(amount, 0.0, 1.0), MAX_TRAUMA)
		if duration > 0.05:
			var target_decay := clampf(trauma / duration, 0.65, 3.8)
			decay_rate = lerpf(decay_rate, target_decay, 0.6)

	func update(delta: float) -> void:
		if _attached_camera != null and not is_instance_valid(_attached_camera):
			_attached_camera = null
		if _attached_camera != null:
			_clear_applied_from_camera()

		if trauma > 0.0005:
			trauma = maxf(trauma - decay_rate * delta, 0.0)
			time += delta * SPEED * 420.0
			var shake := trauma * trauma
			var yaw := MAX_YAW * shake * _get_noise_value(noise_seed, time)
			var pitch := MAX_PITCH * shake * _get_noise_value(noise_seed + 17, time)
			var roll := MAX_ROLL * shake * _get_noise_value(noise_seed + 41, time)
			var off_x := MAX_POS_OFFSET * shake * _get_noise_value(noise_seed + 73, time * 1.1)
			var off_y := MAX_POS_OFFSET * shake * _get_noise_value(noise_seed + 97, time * 1.1)
			current_rotation_offset = Vector3(pitch, yaw, roll)
			current_position_offset = Vector3(off_x, off_y, 0.0)
		else:
			trauma = 0.0
			decay_rate = DEFAULT_DECAY_RATE
			current_rotation_offset = Vector3.ZERO
			current_position_offset = Vector3.ZERO

		if _attached_camera != null and (current_rotation_offset != Vector3.ZERO or current_position_offset != Vector3.ZERO):
			_attached_camera.rotation += current_rotation_offset
			_attached_camera.h_offset += current_position_offset.x
			_attached_camera.v_offset += current_position_offset.y
			_last_applied_rot = current_rotation_offset
			_last_applied_h = current_position_offset.x
			_last_applied_v = current_position_offset.y

	func reset() -> void:
		if _attached_camera != null and is_instance_valid(_attached_camera):
			_clear_applied_from_camera()
		trauma = 0.0
		current_rotation_offset = Vector3.ZERO
		current_position_offset = Vector3.ZERO

	func _clear_applied_from_camera() -> void:
		if _attached_camera == null:
			return
		_attached_camera.rotation -= _last_applied_rot
		_attached_camera.h_offset -= _last_applied_h
		_attached_camera.v_offset -= _last_applied_v
		_last_applied_rot = Vector3.ZERO
		_last_applied_h = 0.0
		_last_applied_v = 0.0

	func _get_noise_value(seed_val: int, pos: float) -> float:
		noise.seed = seed_val
		return noise.get_noise_1d(pos)


var camera_shake: CameraShakeHelper = CameraShakeHelper.new()
var _quality_scale: float = 1.0

# Cached meshes & procedural textures
var _blast_dome_mesh: Mesh = null
var _spark_particle_mesh: Mesh = null
var _smoke_quad_mesh: QuadMesh = null
var _fire_quad_mesh: QuadMesh = null
var _chip_box_mesh: BoxMesh = null
var _glass_shard_mesh: PrismMesh = null
var _splinter_mesh: BoxMesh = null
var _petal_mesh: QuadMesh = null
var _ring_torus_mesh: TorusMesh = null
var _tracer_mesh: CylinderMesh = null
var _muzzle_quad_mesh: QuadMesh = null

var _soft_smoke_tex: ImageTexture = null
var _soft_fire_tex: ImageTexture = null
var _soft_flash_tex: ImageTexture = null
var _scorch_decal_tex: ImageTexture = null
var _bullet_hole_tex: ImageTexture = null

# Ring-buffered decal pools
var _scorch_pool: Array[Decal] = []
var _scorch_cursor: int = 0
var _bullet_pool: Array[Decal] = []
var _bullet_cursor: int = 0

# Lightweight animated transient effects updated in _process
var _animated_effects: Array[Dictionary] = []
var _temp_nodes: Array[Node] = []

# Spatial-temporal deduplication against paired signals
var _recent_explosions: Array[Dictionary] = []
var _recent_impacts: Array[Dictionary] = []


func _ready() -> void:
	_init_shared_meshes_and_textures()
	_init_decal_pools()
	_connect_events()


func _exit_tree() -> void:
	_disconnect_events()
	camera_shake.reset()


func _process(delta: float) -> void:
	_update_camera_shake(delta)
	_update_animated_effects(delta)
	_prune_dedup_caches()


func _update_camera_shake(delta: float) -> void:
	var vp := get_viewport()
	if vp != null:
		var active_cam := vp.get_camera_3d()
		if active_cam != null and camera_shake._attached_camera != active_cam:
			camera_shake.attach_camera(active_cam)
	camera_shake.update(delta)


func _get_events() -> Node:
	return get_node_or_null("/root/GameEvents")


func _get_assets() -> Node:
	return get_node_or_null("/root/AssetLibrary")


func _connect_events() -> void:
	var ev := _get_events()
	if ev == null:
		return
	var pairs := [
		["explosion_requested", _on_explosion_requested],
		["bomb_detonated", _on_bomb_detonated],
		["impact_vfx_requested", _on_impact_vfx_requested],
		["blocks_destroyed", _on_blocks_destroyed],
		["structural_collapse_triggered", _on_structural_collapse],
		["tree_felled", _on_tree_felled],
		["weapon_fired", _on_weapon_fired],
		["bomb_launched", _on_bomb_launched],
		["debris_crush_impact", _on_debris_crush_impact],
		["camera_shake_requested", _on_camera_shake_requested],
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
		["impact_vfx_requested", _on_impact_vfx_requested],
		["blocks_destroyed", _on_blocks_destroyed],
		["structural_collapse_triggered", _on_structural_collapse],
		["tree_felled", _on_tree_felled],
		["weapon_fired", _on_weapon_fired],
		["bomb_launched", _on_bomb_launched],
		["debris_crush_impact", _on_debris_crush_impact],
		["camera_shake_requested", _on_camera_shake_requested],
	]
	for pair: Array in pairs:
		var sig_name: String = pair[0]
		var cb: Callable = pair[1]
		if ev.has_signal(sig_name) and ev.is_connected(sig_name, cb):
			ev.disconnect(sig_name, cb)


func set_graphics_preset(preset: String) -> void:
	match preset.to_lower():
		"ultra":
			_quality_scale = 1.2
		"performance":
			_quality_scale = 0.6
		_:
			_quality_scale = 1.0


func get_camera_shake_helper() -> CameraShakeHelper:
	return camera_shake


func attach_shake_camera(cam: Camera3D) -> void:
	camera_shake.attach_camera(cam)


func clear_decals() -> void:
	for d in _scorch_pool:
		d.visible = false
	for d in _bullet_pool:
		d.visible = false
	_scorch_cursor = 0
	_bullet_cursor = 0


# ---------------------------------------------------------------------------
# Shared Mesh & Procedural Texture Initialization
# ---------------------------------------------------------------------------
func _init_shared_meshes_and_textures() -> void:
	_blast_dome_mesh = _extract_first_mesh("vfx_blast")
	if _blast_dome_mesh == null:
		var fallback_dome := SphereMesh.new()
		fallback_dome.radius = 1.0
		fallback_dome.height = 1.4
		fallback_dome.radial_segments = 20
		fallback_dome.rings = 10
		_blast_dome_mesh = fallback_dome

	_spark_particle_mesh = _extract_first_mesh("vfx_spark")
	if _spark_particle_mesh == null:
		var fallback_spark := BoxMesh.new()
		fallback_spark.size = Vector3(0.08, 0.08, 0.42)
		_spark_particle_mesh = fallback_spark

	_smoke_quad_mesh = QuadMesh.new()
	_smoke_quad_mesh.size = Vector2(1.45, 1.45)

	_fire_quad_mesh = QuadMesh.new()
	_fire_quad_mesh.size = Vector2(1.25, 1.25)

	_chip_box_mesh = BoxMesh.new()
	_chip_box_mesh.size = Vector3(0.11, 0.08, 0.09)

	_glass_shard_mesh = PrismMesh.new()
	_glass_shard_mesh.size = Vector3(0.16, 0.20, 0.025)

	_splinter_mesh = BoxMesh.new()
	_splinter_mesh.size = Vector3(0.045, 0.045, 0.34)

	_petal_mesh = QuadMesh.new()
	_petal_mesh.size = Vector2(0.14, 0.10)

	_ring_torus_mesh = TorusMesh.new()
	_ring_torus_mesh.inner_radius = 0.88
	_ring_torus_mesh.outer_radius = 1.0
	_ring_torus_mesh.rings = 28
	_ring_torus_mesh.ring_segments = 8

	_tracer_mesh = CylinderMesh.new()
	_tracer_mesh.top_radius = 0.016
	_tracer_mesh.bottom_radius = 0.022
	_tracer_mesh.height = 1.0
	_tracer_mesh.radial_segments = 6

	_muzzle_quad_mesh = QuadMesh.new()
	_muzzle_quad_mesh.size = Vector2(0.46, 0.46)

	_soft_smoke_tex = _build_soft_cloud_texture(96, false)
	_soft_fire_tex = _build_soft_cloud_texture(96, true)
	_soft_flash_tex = _build_soft_flash_texture(96)
	_scorch_decal_tex = _build_scorch_texture(128)
	_bullet_hole_tex = _build_bullet_hole_texture(64)


func _extract_first_mesh(asset_key: String) -> Mesh:
	var al := _get_assets()
	if al == null:
		return null
	var inst: Node3D = al.call("instantiate_scene", asset_key) as Node3D
	if inst == null:
		return null
	var found: Mesh = _find_mesh_recursive(inst)
	inst.free()
	return found


func _find_mesh_recursive(node: Node) -> Mesh:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			return mi.mesh
	for child in node.get_children():
		var m := _find_mesh_recursive(child)
		if m != null:
			return m
	return null


func _build_soft_cloud_texture(size: int, is_fire: bool) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var half := float(size) * 0.5
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.seed = 4099 if is_fire else 2027
	n.frequency = 0.055 if is_fire else 0.042
	n.fractal_octaves = 3
	n.fractal_lacunarity = 2.1
	n.fractal_gain = 0.52

	for y in range(size):
		for x in range(size):
			var dx := (float(x) - half + 0.5) / half
			var dy := (float(y) - half + 0.5) / half
			var r := sqrt(dx * dx + dy * dy)
			if r >= 0.98:
				img.set_pixel(x, y, Color(1.0, 1.0, 1.0, 0.0))
				continue
			var fbm := n.get_noise_2d(float(x), float(y)) * 0.5 + 0.5 # 0..1
			# Organic billowing contour that feathers strictly to 0.0 before quad edge
			var warp_r := r / (0.76 + fbm * 0.28)
			var base_falloff := clampf(1.0 - smoothstep(0.12, 0.94, warp_r), 0.0, 1.0)
			var outer_guard := clampf(1.0 - smoothstep(0.76, 0.96, r), 0.0, 1.0)
			var density := pow(base_falloff, 1.55 if is_fire else 1.75) * outer_guard
			var alpha := clampf(density * (0.92 if is_fire else 0.82), 0.0, 1.0)
			# Subtle 3D puff self-shadowing (top-left warm light, lower-right shadow)
			var shade := clampf(0.74 + fbm * 0.26 - dy * 0.12 - dx * 0.06, 0.52, 1.0)
			if is_fire:
				var core := clampf(1.0 - r * 1.15, 0.0, 1.0)
				shade = clampf(0.72 + core * 0.28 + fbm * 0.18, 0.65, 1.0)
			img.set_pixel(x, y, Color(shade, shade, shade, alpha))
	return ImageTexture.create_from_image(img)


func _build_soft_flash_texture(size: int) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var half := float(size) * 0.5
	for y in range(size):
		for x in range(size):
			var dx := (float(x) - half + 0.5) / half
			var dy := (float(y) - half + 0.5) / half
			var r := sqrt(dx * dx + dy * dy)
			var ang := atan2(dy, dx)
			var star := pow(absf(cos(ang * 3.0)), 3.0) * 0.45 + 0.55
			var core := exp(-r * r * 9.0)
			var rays := clampf(1.0 - r / star, 0.0, 1.0)
			var alpha := clampf((core * 0.85 + pow(rays, 2.2) * 0.55) * (1.0 - smoothstep(0.78, 0.96, r)), 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 0.96, 0.88, alpha))
	return ImageTexture.create_from_image(img)


func _make_soft_billboard_material(tex: Texture2D, additive: bool = false, unshaded: bool = false) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = tex
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	mat.roughness = 1.0
	if additive:
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	if unshaded or additive:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	else:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	return mat


func _build_scorch_texture(size: int) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var half := float(size) * 0.5
	for y in range(size):
		for x in range(size):
			var dx := (float(x) - half + 0.5) / half
			var dy := (float(y) - half + 0.5) / half
			var r := sqrt(dx * dx + dy * dy)
			var angle := atan2(dy, dx)
			var rays := 0.14 * sin(angle * 7.0) + 0.09 * cos(angle * 13.0 + 1.4) + 0.06 * sin(angle * 19.0)
			var effective_r := r / maxf(0.45, 1.0 + rays)
			var alpha := clampf(1.0 - smoothstep(0.18, 0.96, effective_r), 0.0, 1.0)
			alpha = pow(alpha, 1.35)
			var soot := lerpf(0.03, 0.14, clampf(effective_r, 0.0, 1.0))
			var warm_edge := clampf(1.0 - absf(effective_r - 0.55) * 3.0, 0.0, 1.0) * 0.05
			img.set_pixel(x, y, Color(soot + warm_edge, soot + warm_edge * 0.5, soot * 0.85, alpha * 0.92))
	return ImageTexture.create_from_image(img)


func _build_bullet_hole_texture(size: int) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var half := float(size) * 0.5
	for y in range(size):
		for x in range(size):
			var dx := (float(x) - half + 0.5) / half
			var dy := (float(y) - half + 0.5) / half
			var r := sqrt(dx * dx + dy * dy)
			var angle := atan2(dy, dx)
			var crack := 0.18 * sin(angle * 6.0 + 0.3) + 0.10 * cos(angle * 11.0)
			var alpha := 0.0
			var shade := 0.04
			if r < 0.34:
				alpha = 0.95
				shade = 0.03
			elif r < 0.85 + crack * 0.3:
				alpha = clampf(1.0 - (r - 0.34) / 0.55, 0.0, 1.0) * 0.65
				shade = 0.24
			img.set_pixel(x, y, Color(shade, shade * 0.96, shade * 0.92, alpha))
	return ImageTexture.create_from_image(img)


func _init_decal_pools() -> void:
	for i in range(MAX_SCORCH_DECALS):
		var d := Decal.new()
		d.name = "ScorchDecal_%d" % i
		d.texture_albedo = _scorch_decal_tex
		d.albedo_mix = 0.92
		d.upper_fade = 0.35
		d.lower_fade = 0.35
		d.distance_fade_enabled = true
		d.distance_fade_begin = 95.0
		d.distance_fade_length = 25.0
		d.visible = false
		add_child(d)
		_scorch_pool.append(d)

	for i in range(MAX_BULLET_DECALS):
		var bd := Decal.new()
		bd.name = "BulletDecal_%d" % i
		bd.texture_albedo = _bullet_hole_tex
		bd.albedo_mix = 0.90
		bd.upper_fade = 0.25
		bd.lower_fade = 0.25
		bd.distance_fade_enabled = true
		bd.distance_fade_begin = 55.0
		bd.distance_fade_length = 15.0
		bd.visible = false
		add_child(bd)
		_bullet_pool.append(bd)


# ---------------------------------------------------------------------------
# Event Handlers
# ---------------------------------------------------------------------------
func _on_explosion_requested(
	pos: Vector3,
	radius: float,
	_structural_damage: float,
	_impulse: float,
	_source: Node3D,
	_weapon_id: String
) -> void:
	spawn_explosion(pos, Vector3.UP, radius)


func _on_bomb_detonated(pos: Vector3, normal: Vector3, radius: float, _shooter: Node3D) -> void:
	var n := normal.normalized() if normal.length_squared() > 0.001 else Vector3.UP
	spawn_explosion(pos, n, radius)


func _on_impact_vfx_requested(pos: Vector3, normal: Vector3, surface_type: String, scale_val: float) -> void:
	var n := normal.normalized() if normal.length_squared() > 0.001 else Vector3.UP
	spawn_impact(pos, n, surface_type, scale_val)


func _on_blocks_destroyed(_building_id: String, count: int, center: Vector3, material_type: String) -> void:
	spawn_breach_dust(center, count, material_type)


func _on_structural_collapse(_building_id: String, collapsed_count: int, center: Vector3) -> void:
	spawn_collapse_plume(center, collapsed_count)
	_trigger_distance_shake(center, clampf(0.28 + float(collapsed_count) * 0.012, 0.3, 0.72), 0.85, 55.0)


func _on_tree_felled(tree_id: String, base_pos: Vector3, fall_dir: Vector3, _attacker: Node3D) -> void:
	spawn_tree_felled_vfx(tree_id, base_pos, fall_dir)


func _on_weapon_fired(
	_shooter: Node3D,
	weapon_id: String,
	muzzle_pos: Vector3,
	hit_pos: Vector3,
	hit_normal: Vector3,
	hit_surface: String
) -> void:
	spawn_muzzle_and_tracer(weapon_id, muzzle_pos, hit_pos)
	if hit_surface != "" and hit_pos != Vector3.ZERO and hit_pos.distance_squared_to(muzzle_pos) > 0.04:
		var n := hit_normal.normalized() if hit_normal.length_squared() > 0.001 else Vector3.UP
		spawn_impact(hit_pos, n, hit_surface, 0.85 if weapon_id == "shotgun" else 1.0)


func _on_bomb_launched(origin: Vector3, direction: Vector3, _shooter: Node3D) -> void:
	var dir := direction.normalized() if direction.length_squared() > 0.001 else Vector3.FORWARD
	spawn_muzzle_flash(origin, dir, 1.55, Color(1.0, 0.72, 0.25))
	# Backblast smoke puff
	_spawn_smoke_burst(origin - dir * 0.45, -dir, 14, 0.45, 1.35, 1.15, Color(0.58, 0.55, 0.52, 0.65))


func _on_debris_crush_impact(
	_victim: Node3D,
	_debris: RigidBody3D,
	damage: float,
	impact_pos: Vector3,
	_attacker: Node3D
) -> void:
	spawn_breach_dust(impact_pos, 10, "concrete")
	_trigger_distance_shake(impact_pos, clampf(0.25 + damage * 0.006, 0.3, 0.78), 0.55, 32.0)


func _on_camera_shake_requested(intensity: float, duration: float, origin: Vector3) -> void:
	if origin == Vector3.ZERO:
		camera_shake.add_trauma(intensity, duration)
	else:
		_trigger_distance_shake(origin, intensity, duration, 48.0)


# ---------------------------------------------------------------------------
# 1. Realistic High-Impact Explosion VFX
# ---------------------------------------------------------------------------
func spawn_explosion(pos: Vector3, normal: Vector3 = Vector3.UP, radius: float = 7.2) -> void:
	if _is_duplicate_event(_recent_explosions, pos, 1.0, 0.12):
		return
	var r := clampf(radius, 2.0, 18.0)
	var scale_ratio := r / 7.2
	var n := normal.normalized() if normal.length_squared() > 0.001 else Vector3.UP

	# A. Brief warm-white -> molten orange OmniLight3D flash (fast decay so smoke stays charcoal!)
	var flash_light := OmniLight3D.new()
	flash_light.position = pos + n * 0.6
	flash_light.light_color = Color(1.0, 0.92, 0.72)
	flash_light.light_energy = 16.0 * scale_ratio
	flash_light.omni_range = r * 3.0
	flash_light.omni_attenuation = 1.65
	flash_light.shadow_enabled = false
	add_child(flash_light)
	_track_animated({
		"type": "light",
		"node": flash_light,
		"elapsed": 0.0,
		"duration": 0.30,
		"start_energy": 16.0 * scale_ratio,
		"start_color": Color(1.0, 0.92, 0.72),
		"end_color": Color(1.0, 0.34, 0.06),
	})

	# B. Subtle, short-lived 3D BlastMesh.glb shockwave dome (keeps jagged brick crater clearly visible!)
	var dome := MeshInstance3D.new()
	dome.mesh = _blast_dome_mesh
	var dome_mat := StandardMaterial3D.new()
	dome_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dome_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	dome_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	dome_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dome_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	dome_mat.albedo_color = Color(1.0, 0.62, 0.22, 0.28)
	dome_mat.emission_enabled = true
	dome_mat.emission = Color(1.0, 0.52, 0.14)
	dome_mat.emission_energy_multiplier = 1.65
	dome.material_override = dome_mat
	dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(dome)
	dome.global_position = pos + n * 0.08
	dome.basis = _basis_z_aligned(n)
	dome.scale = Vector3.ONE * 0.26
	_track_animated({
		"type": "dome",
		"node": dome,
		"material": dome_mat,
		"elapsed": 0.0,
		"duration": 0.16,
		"start_scale": 0.26,
		"end_scale": r * 0.56,
		"start_alpha": 0.28,
		"start_energy": 1.65,
	})

	# C. Compact translucent shockwave heat-ring (duration=0.16s, alpha<=0.24, end_scale<=0.62*r)
	var ring := MeshInstance3D.new()
	ring.mesh = _ring_torus_mesh
	var ring_mat := StandardMaterial3D.new()
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	ring_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	ring_mat.albedo_color = Color(1.0, 0.78, 0.45, 0.24)
	ring_mat.emission_enabled = true
	ring_mat.emission = Color(1.0, 0.68, 0.30)
	ring_mat.emission_energy_multiplier = 1.35
	ring.material_override = ring_mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)
	ring.global_position = pos + n * 0.22
	ring.basis = _basis_y_aligned(n)
	ring.scale = Vector3(0.32, 0.18, 0.32)
	_track_animated({
		"type": "ring",
		"node": ring,
		"material": ring_mat,
		"elapsed": 0.0,
		"duration": 0.16,
		"start_scale": 0.32,
		"end_scale": r * 0.62,
		"start_alpha": 0.24,
		"start_energy": 1.35,
	})

	# D. Layer 1: Incandescent Fireball Core GPUParticles3D
	_spawn_fireball_particles(pos + n * 0.35, scale_ratio)

	# E. Layer 2: Billowing Dark Charcoal/Grey Smoke Plumes rising 12m+ with turbulence
	_spawn_explosion_smoke(pos + n * 0.4, scale_ratio)

	# F. Layer 3: 68+ Bright Glowing SparkParticle.glb embers arcing with gravity & bounce
	_spawn_explosion_sparks(pos + n * 0.35, n, scale_ratio)

	# G. Layer 4: Radial concrete/brick dust shockwave cloud
	_spawn_radial_dust_wave(pos + n * 0.18, n, scale_ratio)

	# H. Persistent Blast Scorch Decal (ring-buffered pool of 64)
	_place_scorch_decal(pos, n, r * 1.15)

	# I. Seismic rotational camera shake
	_trigger_distance_shake(pos, clampf(0.55 * scale_ratio, 0.35, 1.0), 0.72, maxf(r * 6.5, 42.0))


func _spawn_fireball_particles(pos: Vector3, scale_ratio: float) -> void:
	var count := maxi(16, int(round(28.0 * _quality_scale)))
	var p := GPUParticles3D.new()
	p.position = pos
	p.one_shot = true
	p.explosiveness = 0.92
	p.amount = count
	p.lifetime = 0.55
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.55 * scale_ratio
	pm.direction = Vector3(0.0, 1.0, 0.0)
	pm.spread = 115.0
	pm.initial_velocity_min = 3.2 * scale_ratio
	pm.initial_velocity_max = 9.2 * scale_ratio
	pm.gravity = Vector3(0.0, 5.5, 0.0)
	pm.damping_min = 4.8
	pm.damping_max = 8.0
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.angular_velocity_min = -40.0
	pm.angular_velocity_max = 40.0
	pm.scale_min = 0.95 * scale_ratio
	pm.scale_max = 2.25 * scale_ratio
	pm.scale_curve = _make_curve([Vector2(0.0, 0.42), Vector2(0.28, 1.18), Vector2(1.0, 0.35)])
	pm.color_ramp = _make_gradient([
		[0.0, Color(1.0, 0.92, 0.68, 0.85)],
		[0.26, Color(1.0, 0.52, 0.10, 0.72)],
		[0.62, Color(0.80, 0.18, 0.03, 0.40)],
		[1.0, Color(0.18, 0.06, 0.02, 0.0)],
	])
	p.process_material = pm

	var mat := _make_soft_billboard_material(_soft_fire_tex, true, true)
	mat.albedo_color = Color(2.1, 1.45, 0.85, 1.0)
	p.draw_pass_1 = _fire_quad_mesh
	p.material_override = mat
	_spawn_oneshot_particles(p, 0.95)


func _spawn_explosion_smoke(pos: Vector3, scale_ratio: float) -> void:
	var count := maxi(22, int(round(48.0 * _quality_scale)))
	var p := GPUParticles3D.new()
	p.position = pos
	p.one_shot = true
	p.explosiveness = 0.84
	p.amount = count
	p.lifetime = 3.2
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 1.15 * scale_ratio
	pm.direction = Vector3(0.0, 1.0, 0.0)
	pm.spread = 62.0
	pm.initial_velocity_min = 3.8 * scale_ratio
	pm.initial_velocity_max = 8.8 * scale_ratio
	pm.gravity = Vector3(0.75, 3.4, 0.35) # Rising 12m+ with gentle campus breeze
	pm.damping_min = 1.5
	pm.damping_max = 2.8
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 1.55
	pm.turbulence_noise_scale = 2.2
	pm.turbulence_noise_speed_random = 0.4
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.angular_velocity_min = -28.0
	pm.angular_velocity_max = 28.0
	pm.scale_min = 1.45 * scale_ratio
	pm.scale_max = 3.25 * scale_ratio
	pm.scale_curve = _make_curve([Vector2(0.0, 0.42), Vector2(0.35, 1.10), Vector2(1.0, 1.80)])
	pm.color_ramp = _make_gradient([
		[0.0, Color(0.26, 0.21, 0.18, 0.62)],
		[0.28, Color(0.14, 0.14, 0.15, 0.56)],
		[0.68, Color(0.19, 0.19, 0.20, 0.30)],
		[1.0, Color(0.24, 0.24, 0.25, 0.0)],
	])
	p.process_material = pm

	# Unshaded dark charcoal soot cloud so explosion flash never blows puffs into white snowballs!
	var mat := _make_soft_billboard_material(_soft_smoke_tex, false, true)
	p.draw_pass_1 = _smoke_quad_mesh
	p.material_override = mat
	_spawn_oneshot_particles(p, 3.9)


func _spawn_explosion_sparks(pos: Vector3, normal: Vector3, scale_ratio: float) -> void:
	# 68+ bright glowing SparkParticle.glb embers arcing with gravity & bounce
	var count := maxi(36, int(round(72.0 * _quality_scale)))
	var p := GPUParticles3D.new()
	p.position = pos
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = count
	p.lifetime = 1.55
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.45 * scale_ratio
	pm.direction = (normal + Vector3(0.0, 0.55, 0.0)).normalized()
	pm.spread = 88.0
	pm.initial_velocity_min = 10.5 * scale_ratio
	pm.initial_velocity_max = 24.5 * scale_ratio
	pm.gravity = Vector3(0.0, -15.5, 0.0)
	pm.damping_min = 0.4
	pm.damping_max = 1.2
	pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
	pm.collision_bounce = 0.52
	pm.collision_friction = 0.25
	pm.particle_flag_align_y = true
	# SparkParticle.glb raw AABB is ~2.2m, so scale 0.035..0.085 yields crisp 8..18cm glowing embers!
	pm.scale_min = 0.038 * scale_ratio
	pm.scale_max = 0.088 * scale_ratio
	pm.scale_curve = _make_curve([Vector2(0.0, 1.0), Vector2(0.7, 0.72), Vector2(1.0, 0.12)])
	pm.color_ramp = _make_gradient([
		[0.0, Color(1.0, 0.98, 0.80, 1.0)],
		[0.40, Color(1.0, 0.65, 0.16, 1.0)],
		[0.85, Color(0.95, 0.26, 0.04, 0.75)],
		[1.0, Color(0.40, 0.08, 0.02, 0.0)],
	])
	p.process_material = pm

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.68, 0.20)
	mat.emission_energy_multiplier = 6.2
	p.draw_pass_1 = _spark_particle_mesh
	p.material_override = mat
	_spawn_oneshot_particles(p, 2.0)


func _spawn_radial_dust_wave(pos: Vector3, normal: Vector3, scale_ratio: float) -> void:
	var count := maxi(16, int(round(36.0 * _quality_scale)))
	var p := GPUParticles3D.new()
	p.position = pos
	p.one_shot = true
	p.explosiveness = 0.92
	p.amount = count
	p.lifetime = 2.0
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_radius = 1.4 * scale_ratio
	pm.emission_ring_inner_radius = 0.4 * scale_ratio
	pm.emission_ring_height = 0.35
	pm.emission_ring_axis = normal
	pm.radial_velocity_min = 6.5 * scale_ratio
	pm.radial_velocity_max = 13.5 * scale_ratio
	pm.direction = normal
	pm.spread = 75.0
	pm.initial_velocity_min = 1.2
	pm.initial_velocity_max = 3.2
	pm.gravity = Vector3(0.0, 0.55, 0.0)
	pm.damping_min = 4.2
	pm.damping_max = 6.5
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.angular_velocity_min = -24.0
	pm.angular_velocity_max = 24.0
	pm.scale_min = 1.15 * scale_ratio
	pm.scale_max = 2.35 * scale_ratio
	pm.scale_curve = _make_curve([Vector2(0.0, 0.45), Vector2(0.45, 1.25), Vector2(1.0, 1.75)])
	pm.color_ramp = _make_gradient([
		[0.0, Color(0.56, 0.38, 0.30, 0.54)],
		[0.55, Color(0.50, 0.44, 0.38, 0.32)],
		[1.0, Color(0.48, 0.44, 0.40, 0.0)],
	])
	p.process_material = pm

	var mat := _make_soft_billboard_material(_soft_smoke_tex, false, true)
	p.draw_pass_1 = _smoke_quad_mesh
	p.material_override = mat
	_spawn_oneshot_particles(p, 2.5)


func _place_scorch_decal(pos: Vector3, normal: Vector3, diameter: float) -> void:
	if _scorch_pool.is_empty():
		return
	var decal := _scorch_pool[_scorch_cursor]
	_scorch_cursor = (_scorch_cursor + 1) % _scorch_pool.size()
	decal.global_position = pos + normal * 0.05
	decal.basis = _basis_y_aligned(normal)
	decal.rotate_object_local(Vector3.UP, randf_range(0.0, TAU))
	decal.size = Vector3(diameter, 2.2, diameter)
	decal.visible = true


func _place_bullet_decal(pos: Vector3, normal: Vector3, diameter: float = 0.24) -> void:
	if _bullet_pool.is_empty():
		return
	var decal := _bullet_pool[_bullet_cursor]
	_bullet_cursor = (_bullet_cursor + 1) % _bullet_pool.size()
	decal.global_position = pos + normal * 0.02
	decal.basis = _basis_y_aligned(normal)
	decal.rotate_object_local(Vector3.UP, randf_range(0.0, TAU))
	decal.size = Vector3(diameter, 0.45, diameter)
	decal.visible = true


# ---------------------------------------------------------------------------
# 2. Material-Specific Impact VFX
# ---------------------------------------------------------------------------
func spawn_impact(pos: Vector3, normal: Vector3, surface_type: String, scale_val: float = 1.0) -> void:
	if _is_duplicate_event(_recent_impacts, pos, 0.28, 0.05):
		return
	var s := clampf(scale_val, 0.4, 2.5)
	var surf := surface_type.strip_edges().to_lower()
	var n := normal.normalized() if normal.length_squared() > 0.001 else Vector3.UP

	if surf.contains("glass") or surf.contains("window"):
		_spawn_glass_shatter_burst(pos, n, maxi(26, int(round(30.0 * s * _quality_scale))), s)
	elif surf.contains("metal") or surf.contains("steel") or surf.contains("bronze"):
		_spawn_metal_sparks(pos, n, maxi(14, int(round(20.0 * s * _quality_scale))), s)
		_place_bullet_decal(pos, n, 0.16 * s)
	elif surf.contains("wood") or surf.contains("bark") or surf.contains("tree"):
		_spawn_wood_splinters(pos, n, maxi(12, int(round(16.0 * s * _quality_scale))), s)
		_place_bullet_decal(pos, n, 0.20 * s)
	elif surf.contains("flesh") or surf.contains("armor") or surf.contains("bot") or surf.contains("player") or surf.contains("head"):
		_spawn_tactical_hit_sparks(pos, n, surf.contains("head"), s)
	elif surf.contains("water") or surf.contains("pond"):
		_spawn_water_splash(pos, s)
	else:
		# Brick / Concrete / Plaster / Stone / Asphalt / Dirt
		var is_brick := surf.contains("brick") or surf.contains("terracotta")
		var dust_col := Color(0.74, 0.43, 0.33, 0.80) if is_brick else (
			Color(0.86, 0.84, 0.78, 0.76) if surf.contains("plaster") else Color(0.68, 0.68, 0.66, 0.78)
		)
		var chip_col := Color(0.64, 0.30, 0.22, 1.0) if is_brick else Color(0.55, 0.56, 0.57, 1.0)
		_spawn_smoke_burst(pos + n * 0.06, n, maxi(6, int(round(9.0 * s))), 0.16 * s, 0.48 * s, 0.72, dust_col)
		_spawn_stone_chips(pos + n * 0.04, n, maxi(8, int(round(12.0 * s * _quality_scale))), chip_col, s)
		if not surf.contains("grass"):
			_place_bullet_decal(pos, n, 0.24 * s)


func _spawn_glass_shatter_burst(pos: Vector3, normal: Vector3, count: int, scale_val: float) -> void:
	var p := GPUParticles3D.new()
	p.position = pos
	p.one_shot = true
	p.explosiveness = 0.96
	p.amount = count
	p.lifetime = 1.25
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var pm := ParticleProcessMaterial.new()
	pm.direction = normal
	pm.spread = 82.0
	pm.initial_velocity_min = 3.2 * scale_val
	pm.initial_velocity_max = 9.5 * scale_val
	pm.gravity = Vector3(0.0, -14.0, 0.0)
	pm.angular_velocity_min = -360.0
	pm.angular_velocity_max = 360.0
	pm.scale_min = 0.55 * scale_val
	pm.scale_max = 1.35 * scale_val
	pm.scale_curve = _make_curve([Vector2(0.0, 1.0), Vector2(0.8, 0.85), Vector2(1.0, 0.0)])
	pm.color_ramp = _make_gradient([
		[0.0, Color(0.76, 0.92, 1.0, 0.92)],
		[0.6, Color(0.55, 0.82, 0.98, 0.72)],
		[1.0, Color(0.45, 0.74, 0.95, 0.0)],
	])
	p.process_material = pm

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.06
	mat.metallic = 0.35
	mat.emission_enabled = true
	mat.emission = Color(0.52, 0.82, 1.0)
	mat.emission_energy_multiplier = 1.35
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	p.draw_pass_1 = _glass_shard_mesh
	p.material_override = mat
	_spawn_oneshot_particles(p, 1.65)


func _spawn_metal_sparks(pos: Vector3, normal: Vector3, count: int, scale_val: float) -> void:
	var p := GPUParticles3D.new()
	p.position = pos + normal * 0.03
	p.one_shot = true
	p.explosiveness = 0.96
	p.amount = count
	p.lifetime = 0.45
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var pm := ParticleProcessMaterial.new()
	pm.direction = normal
	pm.spread = 55.0
	pm.initial_velocity_min = 6.5 * scale_val
	pm.initial_velocity_max = 15.5 * scale_val
	pm.gravity = Vector3(0.0, -13.0, 0.0)
	pm.particle_flag_align_y = true
	pm.scale_min = 0.022 * scale_val
	pm.scale_max = 0.048 * scale_val
	pm.color_ramp = _make_gradient([
		[0.0, Color(1.0, 0.98, 0.75, 1.0)],
		[0.6, Color(1.0, 0.72, 0.20, 0.92)],
		[1.0, Color(0.95, 0.32, 0.05, 0.0)],
	])
	p.process_material = pm

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.80, 0.28)
	mat.emission_energy_multiplier = 5.4
	p.draw_pass_1 = _spark_particle_mesh
	p.material_override = mat
	_spawn_oneshot_particles(p, 0.85)


func _spawn_wood_splinters(pos: Vector3, normal: Vector3, count: int, scale_val: float) -> void:
	var p := GPUParticles3D.new()
	p.position = pos + normal * 0.04
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = count
	p.lifetime = 0.95
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var pm := ParticleProcessMaterial.new()
	pm.direction = normal
	pm.spread = 68.0
	pm.initial_velocity_min = 3.0 * scale_val
	pm.initial_velocity_max = 8.5 * scale_val
	pm.gravity = Vector3(0.0, -15.0, 0.0)
	pm.angular_velocity_min = -320.0
	pm.angular_velocity_max = 320.0
	pm.scale_min = 0.65 * scale_val
	pm.scale_max = 1.35 * scale_val
	pm.color_ramp = _make_gradient([
		[0.0, Color(0.62, 0.44, 0.26, 1.0)],
		[0.8, Color(0.50, 0.34, 0.20, 0.9)],
		[1.0, Color(0.45, 0.30, 0.18, 0.0)],
	])
	p.process_material = pm

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.85
	p.draw_pass_1 = _splinter_mesh
	p.material_override = mat
	_spawn_oneshot_particles(p, 1.3)


func _spawn_stone_chips(pos: Vector3, normal: Vector3, count: int, color: Color, scale_val: float) -> void:
	var p := GPUParticles3D.new()
	p.position = pos
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = count
	p.lifetime = 0.85
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var pm := ParticleProcessMaterial.new()
	pm.direction = normal
	pm.spread = 65.0
	pm.initial_velocity_min = 2.8 * scale_val
	pm.initial_velocity_max = 7.8 * scale_val
	pm.gravity = Vector3(0.0, -16.0, 0.0)
	pm.angular_velocity_min = -280.0
	pm.angular_velocity_max = 280.0
	pm.scale_min = 0.45 * scale_val
	pm.scale_max = 1.15 * scale_val
	pm.color_ramp = _make_gradient([
		[0.0, color],
		[0.82, color],
		[1.0, Color(color.r, color.g, color.b, 0.0)],
	])
	p.process_material = pm

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.90
	p.draw_pass_1 = _chip_box_mesh
	p.material_override = mat
	_spawn_oneshot_particles(p, 1.15)


func _spawn_tactical_hit_sparks(pos: Vector3, normal: Vector3, is_headshot: bool, scale_val: float) -> void:
	var count := 16 if is_headshot else 10
	var p := GPUParticles3D.new()
	p.position = pos
	p.one_shot = true
	p.explosiveness = 0.96
	p.amount = count
	p.lifetime = 0.34
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var pm := ParticleProcessMaterial.new()
	pm.direction = normal
	pm.spread = 70.0
	pm.initial_velocity_min = 3.8 * scale_val
	pm.initial_velocity_max = 9.5 * scale_val
	pm.gravity = Vector3(0.0, -10.0, 0.0)
	pm.particle_flag_align_y = true
	pm.scale_min = 0.025
	pm.scale_max = 0.055 if is_headshot else 0.042
	var c0 := Color(1.0, 0.94, 0.45, 1.0) if is_headshot else Color(1.0, 0.56, 0.24, 1.0)
	var c1 := Color(1.0, 0.35, 0.12, 0.0)
	pm.color_ramp = _make_gradient([[0.0, c0], [1.0, c1]])
	p.process_material = pm

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.85, 0.25) if is_headshot else Color(1.0, 0.42, 0.18)
	mat.emission_energy_multiplier = 4.5 if is_headshot else 3.0
	p.draw_pass_1 = _spark_particle_mesh
	p.material_override = mat
	_spawn_oneshot_particles(p, 0.65)


func _spawn_water_splash(pos: Vector3, scale_val: float) -> void:
	var p := GPUParticles3D.new()
	p.position = pos + Vector3(0.0, 0.05, 0.0)
	p.one_shot = true
	p.explosiveness = 0.92
	p.amount = maxi(14, int(round(20.0 * scale_val)))
	p.lifetime = 0.78
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3.UP
	pm.spread = 32.0
	pm.initial_velocity_min = 3.5 * scale_val
	pm.initial_velocity_max = 8.2 * scale_val
	pm.gravity = Vector3(0.0, -15.0, 0.0)
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.scale_min = 0.25 * scale_val
	pm.scale_max = 0.55 * scale_val
	pm.color_ramp = _make_gradient([
		[0.0, Color(0.84, 0.95, 0.98, 0.65)],
		[1.0, Color(0.65, 0.88, 0.94, 0.0)],
	])
	p.process_material = pm

	var mat := _make_soft_billboard_material(_soft_smoke_tex, false, true)
	p.draw_pass_1 = _smoke_quad_mesh
	p.material_override = mat
	_spawn_oneshot_particles(p, 1.1)


# ---------------------------------------------------------------------------
# 3. Fine-Grained Building Breach Dust & Collapse Plumes
# ---------------------------------------------------------------------------
func spawn_breach_dust(center: Vector3, count: int, material_type: String) -> void:
	var mat_key := material_type.strip_edges().to_lower()
	if mat_key.contains("glass"):
		_spawn_glass_shatter_burst(center, Vector3.UP, clampi(count * 5, 24, 52), 1.2)
		return

	var dust_col := Color(0.58, 0.34, 0.26, 0.56) # USTC red brick terracotta dust
	var chip_col := Color(0.62, 0.28, 0.20, 1.0)
	if mat_key.contains("plaster") or mat_key.contains("cream"):
		dust_col = Color(0.76, 0.74, 0.68, 0.52)
		chip_col = Color(0.82, 0.80, 0.75, 1.0)
	elif mat_key.contains("concrete") or mat_key.contains("granite") or mat_key.contains("stone"):
		dust_col = Color(0.56, 0.57, 0.58, 0.54)
		chip_col = Color(0.56, 0.58, 0.60, 1.0)
	elif mat_key.contains("wood"):
		_spawn_wood_splinters(center, Vector3.UP, clampi(count * 3, 14, 34), 1.25)
		dust_col = Color(0.58, 0.46, 0.34, 0.48)

	var intensity := clampf(0.65 + float(count) * 0.08, 0.7, 2.2)
	var smoke_amount := clampi(int(round((10.0 + float(count) * 1.4) * _quality_scale)), 10, 38)
	_spawn_smoke_burst(center, Vector3.UP, smoke_amount, 0.55 * intensity, 1.45 * intensity, 1.9, dust_col)
	if not mat_key.contains("wood"):
		_spawn_stone_chips(center, Vector3.UP, clampi(int(round(12.0 * intensity)), 10, 28), chip_col, intensity * 0.9)


func spawn_collapse_plume(center: Vector3, collapsed_count: int) -> void:
	var scale_f := clampf(1.0 + float(collapsed_count) * 0.035, 1.1, 2.4)
	var dust_col := Color(0.54, 0.42, 0.36, 0.58)
	_spawn_smoke_burst(center, Vector3.UP, clampi(int(round(32.0 * _quality_scale)), 16, 44), 1.2 * scale_f, 2.8 * scale_f, 2.7, dust_col)
	_spawn_stone_chips(center + Vector3(0.0, 1.0, 0.0), Vector3.UP, clampi(int(round(26.0 * _quality_scale)), 14, 36), Color(0.62, 0.36, 0.28, 1.0), scale_f)


func _spawn_smoke_burst(
	pos: Vector3,
	dir: Vector3,
	amount: int,
	min_scale: float,
	max_scale: float,
	lifetime_sec: float,
	color: Color
) -> void:
	var p := GPUParticles3D.new()
	p.position = pos
	p.one_shot = true
	p.explosiveness = 0.88
	p.amount = maxi(4, amount)
	p.lifetime = lifetime_sec
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = maxf(0.2, min_scale * 0.6)
	pm.direction = dir.normalized() if dir.length_squared() > 0.001 else Vector3.UP
	pm.spread = 88.0
	pm.initial_velocity_min = 1.4
	pm.initial_velocity_max = 4.6
	pm.gravity = Vector3(0.3, 0.85, 0.15)
	pm.damping_min = 1.8
	pm.damping_max = 3.2
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.angular_velocity_min = -25.0
	pm.angular_velocity_max = 25.0
	pm.scale_min = min_scale * 1.25
	pm.scale_max = max_scale * 1.25
	pm.scale_curve = _make_curve([Vector2(0.0, 0.48), Vector2(0.45, 1.12), Vector2(1.0, 1.55)])
	var soft_a := minf(color.a, 0.58)
	pm.color_ramp = _make_gradient([
		[0.0, Color(color.r, color.g, color.b, soft_a)],
		[0.55, Color(color.r, color.g, color.b, soft_a * 0.55)],
		[1.0, Color(color.r, color.g, color.b, 0.0)],
	])
	p.process_material = pm

	var mat := _make_soft_billboard_material(_soft_smoke_tex, false, true)
	p.draw_pass_1 = _smoke_quad_mesh
	p.material_override = mat
	_spawn_oneshot_particles(p, lifetime_sec + 0.5)


# ---------------------------------------------------------------------------
# 4. Tree Felled VFX — Wood Splinters + 70+ Fluttering Sakura Petals / Leaves
# ---------------------------------------------------------------------------
func spawn_tree_felled_vfx(tree_id: String, base_pos: Vector3, fall_dir: Vector3) -> void:
	var dir := fall_dir.normalized() if fall_dir.length_squared() > 0.001 else Vector3(1.0, 0.0, 0.0)
	# Trunk snap wood splinters right at the cut base
	_spawn_wood_splinters(base_pos + Vector3(0.0, 1.1, 0.0), Vector3.UP, maxi(18, int(round(26.0 * _quality_scale))), 1.45)

	var id_low := tree_id.to_lower()
	var is_sakura := (
		id_low.contains("sakura")
		or id_low.contains("cherry")
		or id_low.contains("jacaranda")
		or id_low.contains("樱")
		or (base_pos.z < -20.0 and absf(base_pos.x) < 42.0)
	)

	# 75+ fluttering pink Sakura Cherry Blossom petals (or sunlit green leaves for Plane/Cedar)
	var petal_count := maxi(50, int(round(82.0 * _quality_scale)))
	var canopy_pos := base_pos + Vector3(0.0, 4.8, 0.0) + dir * 1.4
	var p := GPUParticles3D.new()
	p.position = canopy_pos
	p.one_shot = true
	p.explosiveness = 0.78
	p.amount = petal_count
	p.lifetime = 4.6
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 2.8
	pm.direction = (dir * 0.65 + Vector3(0.0, 0.75, 0.0)).normalized()
	pm.spread = 80.0
	pm.initial_velocity_min = 1.8
	pm.initial_velocity_max = 5.4
	pm.gravity = Vector3(1.15, -0.95, 0.45) # Gentle Hefei spring wind drift!
	pm.damping_min = 0.85
	pm.damping_max = 1.55
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 1.45
	pm.turbulence_noise_scale = 1.8
	pm.angular_velocity_min = -220.0
	pm.angular_velocity_max = 220.0
	pm.scale_min = 0.75
	pm.scale_max = 1.55
	if is_sakura:
		pm.color_ramp = _make_gradient([
			[0.0, Color(1.0, 0.80, 0.89, 1.0)],
			[0.55, Color(0.96, 0.66, 0.80, 0.94)],
			[0.85, Color(0.94, 0.72, 0.84, 0.65)],
			[1.0, Color(0.94, 0.76, 0.86, 0.0)],
		])
	else:
		pm.color_ramp = _make_gradient([
			[0.0, Color(0.32, 0.62, 0.28, 1.0)],
			[0.60, Color(0.24, 0.50, 0.22, 0.92)],
			[1.0, Color(0.22, 0.44, 0.18, 0.0)],
		])
	p.process_material = pm

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 0.55
	if is_sakura:
		mat.emission_enabled = true
		mat.emission = Color(0.98, 0.68, 0.82)
		mat.emission_energy_multiplier = 0.25
	p.draw_pass_1 = _petal_mesh
	p.material_override = mat
	_spawn_oneshot_particles(p, 5.2)


# ---------------------------------------------------------------------------
# 5. Weapon Muzzle Flash & Crisp Luminous Bullet Tracer Beam
# ---------------------------------------------------------------------------
func spawn_muzzle_and_tracer(weapon_id: String, muzzle_pos: Vector3, hit_pos: Vector3) -> void:
	if muzzle_pos == Vector3.ZERO:
		return
	var dir := (hit_pos - muzzle_pos).normalized() if hit_pos != Vector3.ZERO and hit_pos.distance_squared_to(muzzle_pos) > 0.04 else Vector3.FORWARD
	var is_shotgun := weapon_id.to_lower().contains("shotgun")
	var flash_scale := 1.45 if is_shotgun else 0.95
	var flash_col := Color(1.0, 0.76, 0.34) if is_shotgun else Color(1.0, 0.86, 0.48)
	spawn_muzzle_flash(muzzle_pos, dir, flash_scale, flash_col)

	if hit_pos != Vector3.ZERO and hit_pos.distance_to(muzzle_pos) > 0.5:
		spawn_bullet_tracer(muzzle_pos, hit_pos, is_shotgun)


func spawn_muzzle_flash(muzzle_pos: Vector3, forward_dir: Vector3, scale_val: float = 1.0, tint: Color = Color(1.0, 0.84, 0.42)) -> void:
	# Crossed volumetric glowing star flash
	var root := Node3D.new()
	root.position = muzzle_pos + forward_dir * 0.08
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_texture = _soft_flash_tex
	mat.albedo_color = Color(tint.r, tint.g, tint.b, 0.90)
	mat.emission_enabled = true
	mat.emission = tint
	mat.emission_energy_multiplier = 4.2

	for idx in range(3):
		var q := MeshInstance3D.new()
		q.mesh = _muzzle_quad_mesh
		q.material_override = mat
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		q.rotation = Vector3(0.0, float(idx) * PI / 3.0, randf_range(0.0, PI))
		root.add_child(q)

	root.scale = Vector3.ONE * (0.42 * scale_val)
	add_child(root)
	_track_animated({
		"type": "muzzle",
		"node": root,
		"material": mat,
		"elapsed": 0.0,
		"duration": 0.055,
		"start_scale": 0.42 * scale_val,
		"end_scale": 0.95 * scale_val,
	})

	# Brief crisp muzzle OmniLight3D
	var light := OmniLight3D.new()
	light.position = muzzle_pos + forward_dir * 0.25
	light.light_color = tint
	light.light_energy = 5.2 * scale_val
	light.omni_range = 6.5 * scale_val
	light.shadow_enabled = false
	add_child(light)
	_track_animated({
		"type": "light",
		"node": light,
		"elapsed": 0.0,
		"duration": 0.06,
		"start_energy": 5.2 * scale_val,
		"start_color": tint,
		"end_color": Color(1.0, 0.45, 0.12),
	})


func spawn_bullet_tracer(start_pos: Vector3, end_pos: Vector3, is_shotgun: bool = false) -> void:
	var diff := end_pos - start_pos
	var total_len := diff.length()
	if total_len < 0.4:
		return
	var dir := diff / total_len
	var beam_len := clampf(total_len * 0.35, 1.2, 6.5)

	var mi := MeshInstance3D.new()
	mi.mesh = _tracer_mesh
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var col := Color(1.0, 0.68, 0.26, 0.92) if is_shotgun else Color(1.0, 0.92, 0.56, 0.90)
	mat.albedo_color = col
	mat.emission_enabled = true
	mat.emission = Color(col.r, col.g, col.b)
	mat.emission_energy_multiplier = 4.6
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

	mi.basis = _basis_y_aligned(dir)
	mi.scale = Vector3(1.15 if is_shotgun else 0.85, beam_len, 1.15 if is_shotgun else 0.85)
	mi.global_position = start_pos + dir * (beam_len * 0.5)

	var travel_dur := clampf(total_len / 240.0, 0.045, 0.12)
	_track_animated({
		"type": "tracer",
		"node": mi,
		"material": mat,
		"elapsed": 0.0,
		"duration": travel_dur,
		"start_pos": start_pos + dir * (beam_len * 0.5),
		"end_pos": end_pos - dir * minf(beam_len * 0.35, total_len * 0.45),
	})


# ---------------------------------------------------------------------------
# Internal Animation, Pooling & Math Helpers
# ---------------------------------------------------------------------------
func _spawn_oneshot_particles(p: GPUParticles3D, cleanup_sec: float) -> void:
	add_child(p)
	p.emitting = true
	_temp_nodes.append(p)
	while _temp_nodes.size() > MAX_ACTIVE_TEMP_NODES:
		var oldest: Node = _temp_nodes.pop_front() as Node
		if oldest != null and is_instance_valid(oldest):
			oldest.queue_free()
	_track_animated({
		"type": "oneshot",
		"node": p,
		"elapsed": 0.0,
		"duration": cleanup_sec,
	})


func _track_animated(entry: Dictionary) -> void:
	_animated_effects.append(entry)


func _update_animated_effects(delta: float) -> void:
	var i := _animated_effects.size() - 1
	while i >= 0:
		var fx: Dictionary = _animated_effects[i]
		var node := fx.get("node") as Node
		if node == null or not is_instance_valid(node):
			_animated_effects.remove_at(i)
			i -= 1
			continue

		fx["elapsed"] = float(fx["elapsed"]) + delta
		var dur: float = maxf(0.001, float(fx["duration"]))
		var t := clampf(float(fx["elapsed"]) / dur, 0.0, 1.0)
		var fx_type: String = fx["type"]

		match fx_type:
			"light":
				var l := node as OmniLight3D
				var ease_out := pow(1.0 - t, 2.2)
				l.light_energy = float(fx["start_energy"]) * ease_out
				l.light_color = (fx["start_color"] as Color).lerp(fx["end_color"] as Color, minf(t * 1.6, 1.0))
			"dome":
				var d := node as Node3D
				var mat := fx["material"] as StandardMaterial3D
				var s_ease := 1.0 - pow(1.0 - t, 3.0)
				var sc := lerpf(float(fx["start_scale"]), float(fx["end_scale"]), s_ease)
				d.scale = Vector3(sc, sc, sc * 0.85)
				mat.albedo_color.a = clampf(pow(1.0 - t, 1.8) * float(fx.get("start_alpha", 0.28)), 0.0, 0.30)
				mat.emission_energy_multiplier = float(fx["start_energy"]) * pow(1.0 - t, 2.0)
			"ring":
				var r_node := node as Node3D
				var r_mat := fx["material"] as StandardMaterial3D
				var r_ease := 1.0 - pow(1.0 - t, 2.6)
				var r_sc := lerpf(float(fx["start_scale"]), float(fx["end_scale"]), r_ease)
				r_node.scale = Vector3(r_sc, 0.16 * (1.0 - t * 0.6), r_sc)
				r_mat.albedo_color.a = clampf(pow(1.0 - t, 1.8) * float(fx.get("start_alpha", 0.24)), 0.0, 0.30)
				r_mat.emission_energy_multiplier = float(fx.get("start_energy", 1.35)) * pow(1.0 - t, 2.0)
			"muzzle":
				var m_node := node as Node3D
				var m_mat := fx["material"] as StandardMaterial3D
				var m_sc := lerpf(float(fx["start_scale"]), float(fx["end_scale"]), t)
				m_node.scale = Vector3.ONE * m_sc
				m_mat.albedo_color.a = 1.0 - t
			"tracer":
				var tr := node as Node3D
				var tr_mat := fx["material"] as StandardMaterial3D
				tr.global_position = (fx["start_pos"] as Vector3).lerp(fx["end_pos"] as Vector3, t)
				tr_mat.albedo_color.a = clampf(1.0 - pow(t, 2.0), 0.0, 1.0)
			"oneshot":
				pass

		if t >= 1.0:
			node.queue_free()
			_animated_effects.remove_at(i)
		i -= 1


func _trigger_distance_shake(origin: Vector3, max_intensity: float, duration: float, max_range: float) -> void:
	var vp := get_viewport()
	if vp == null:
		return
	var cam := vp.get_camera_3d()
	if cam == null:
		return
	var dist := cam.global_position.distance_to(origin)
	if dist < max_range:
		var atten := pow(1.0 - dist / max_range, 1.35)
		camera_shake.add_trauma(max_intensity * atten, duration)


func _is_duplicate_event(cache: Array[Dictionary], pos: Vector3, dist_thresh: float, time_thresh: float) -> bool:
	var now := Time.get_ticks_msec() * 0.001
	var sq := dist_thresh * dist_thresh
	for entry in cache:
		if now - float(entry["t"]) <= time_thresh and (entry["p"] as Vector3).distance_squared_to(pos) <= sq:
			return true
	cache.append({"p": pos, "t": now})
	return false


func _prune_dedup_caches() -> void:
	var now := Time.get_ticks_msec() * 0.001
	while not _recent_explosions.is_empty() and now - float(_recent_explosions[0]["t"]) > 0.35:
		_recent_explosions.pop_front()
	while not _recent_impacts.is_empty() and now - float(_recent_impacts[0]["t"]) > 0.25:
		_recent_impacts.pop_front()


func _basis_y_aligned(up_dir: Vector3) -> Basis:
	var y_axis := up_dir.normalized()
	var ref := Vector3.RIGHT if absf(y_axis.dot(Vector3.RIGHT)) < 0.92 else Vector3.FORWARD
	var x_axis := y_axis.cross(ref).normalized()
	var z_axis := x_axis.cross(y_axis).normalized()
	return Basis(x_axis, y_axis, z_axis).orthonormalized()


func _basis_z_aligned(z_dir: Vector3) -> Basis:
	var z_axis := z_dir.normalized()
	var ref := Vector3.UP if absf(z_axis.dot(Vector3.UP)) < 0.92 else Vector3.RIGHT
	var x_axis := ref.cross(z_axis).normalized()
	var y_axis := z_axis.cross(x_axis).normalized()
	return Basis(x_axis, y_axis, z_axis).orthonormalized()


func _make_curve(points: Array[Vector2]) -> CurveTexture:
	var curve := Curve.new()
	for pt in points:
		curve.add_point(pt)
	var tex := CurveTexture.new()
	tex.curve = curve
	return tex


func _make_gradient(stops: Array) -> GradientTexture1D:
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array()
	grad.colors = PackedColorArray()
	for s in stops:
		grad.add_point(float(s[0]), s[1] as Color)
	var tex := GradientTexture1D.new()
	tex.gradient = grad
	return tex

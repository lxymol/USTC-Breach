class_name VFXManager
extends Node3D
## Zero-Allocation Pooled Realistic Explosion, Destruction & Weapon VFX Manager
## Pre-allocates fixed-size reusable GPU particle, mesh, dynamic OmniLight3D, and Decal pools
## once at startup to eliminate Vulkan VRAM/pipeline/node churn during intense 7-bot combat.

const MAX_EXPLOSION_SLOTS: int = 4
const MAX_IMPACT_MASONRY_SLOTS: int = 6
const MAX_IMPACT_GLASS_SLOTS: int = 2
const MAX_IMPACT_METAL_SLOTS: int = 2
const MAX_IMPACT_WOOD_SLOTS: int = 2
const MAX_IMPACT_FLESH_SLOTS: int = 3
const MAX_IMPACT_WATER_SLOTS: int = 2
const MAX_BREACH_SLOTS: int = 6
const MAX_COLLAPSE_SLOTS: int = 2
const MAX_CRATER_SLOTS: int = 4
const MAX_GRAPPLE_VFX_SLOTS: int = 2
const MAX_WALL_DEPLOY_SLOTS: int = 2
const MAX_TREE_SLOTS: int = 3
const MAX_TRACER_SLOTS: int = 16
const MAX_MUZZLE_SLOTS: int = 6
const MAX_SLIDE_DUST_SLOTS: int = 4
const MAX_UPDRAFT_BURST_SLOTS: int = 4
const MAX_SUPPLY_IMPACT_SLOTS: int = 2
const MAX_CANISTER_SPARK_SLOTS: int = 6
const MAX_OMNI_LIGHTS: int = 4
const MAX_SCORCH_DECALS: int = 48
const MAX_BULLET_DECALS: int = 48

const MAX_IMPACTS_PER_SEC: int = 20
const MAX_BREACH_PER_SEC: int = 10


## Adapted from vendor_ref/tps_demo/camera_noise_shake_effect.gd
## Delta-tracked rotational/positional shake safe to attach directly to FPS/TPS Camera3D.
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

	func attach_camera(cam: Variant) -> void:
		if _attached_camera != null and is_instance_valid(_attached_camera):
			_clear_applied_from_camera()
		if is_instance_valid(cam) and cam is Camera3D:
			_attached_camera = cam as Camera3D
		else:
			_attached_camera = null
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
		if _attached_camera == null or not is_instance_valid(_attached_camera):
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
var _quality_preset: String = "high"
var _active_scorch_budget: int = MAX_SCORCH_DECALS
var _active_bullet_budget: int = MAX_BULLET_DECALS
var _allow_secondary_lights: bool = true
var _max_active_lights: int = MAX_OMNI_LIGHTS

# Shared meshes & procedural textures (built ONCE in _ready)
var _blast_dome_mesh: Mesh = null
var _spark_particle_mesh: Mesh = null
var _smoke_quad_mesh: QuadMesh = null
var _fire_quad_mesh: QuadMesh = null
var _chip_box_mesh: BoxMesh = null
var _glass_shard_mesh: PrismMesh = null
var _splinter_mesh: BoxMesh = null
var _petal_mesh: QuadMesh = null
var _ring_torus_mesh: TorusMesh = null
var _rune_quad_mesh: QuadMesh = null
var _wall_flash_box_mesh: BoxMesh = null
var _tracer_mesh: CylinderMesh = null
var _muzzle_quad_mesh: QuadMesh = null
var _supply_beam_mesh: CylinderMesh = null

var _soft_smoke_tex: ImageTexture = null
var _soft_fire_tex: ImageTexture = null
var _soft_flash_tex: ImageTexture = null
var _arcane_ring_tex: ImageTexture = null
var _scorch_decal_tex: ImageTexture = null
var _bullet_hole_tex: ImageTexture = null

# Shared cached materials & ParticleProcessMaterials (ZERO runtime allocation!)
var _mat_fireball: StandardMaterial3D = null
var _mat_smoke: StandardMaterial3D = null
var _mat_sparks: StandardMaterial3D = null
var _mat_metal_sparks: StandardMaterial3D = null
var _mat_hit_sparks: StandardMaterial3D = null
var _mat_hit_head_sparks: StandardMaterial3D = null
var _mat_glass_glint_sparks: StandardMaterial3D = null
var _mat_glass: StandardMaterial3D = null
var _mat_wood: StandardMaterial3D = null
var _mat_chip_brick: StandardMaterial3D = null
var _mat_chip_concrete: StandardMaterial3D = null
var _mat_chip_plaster: StandardMaterial3D = null
var _mat_clod_asphalt: StandardMaterial3D = null
var _mat_clod_granite: StandardMaterial3D = null
var _mat_clod_dirt: StandardMaterial3D = null
var _mat_clod_grass: StandardMaterial3D = null
var _mat_dust_brick: StandardMaterial3D = null
var _mat_dust_concrete: StandardMaterial3D = null
var _mat_dust_plaster: StandardMaterial3D = null
var _mat_dust_dirt: StandardMaterial3D = null
var _mat_dust_grass: StandardMaterial3D = null
var _mat_dust_asphalt: StandardMaterial3D = null
var _mat_co2_puff: StandardMaterial3D = null
var _mat_piton_sparks: StandardMaterial3D = null
var _mat_arcane_motes: StandardMaterial3D = null
var _mat_wall_shards: StandardMaterial3D = null
var _mat_water: StandardMaterial3D = null
var _mat_sakura_petal: StandardMaterial3D = null
var _mat_green_leaf: StandardMaterial3D = null
var _mat_updraft_mist: StandardMaterial3D = null

var _pm_fireball: ParticleProcessMaterial = null
var _pm_explosion_smoke: ParticleProcessMaterial = null
var _pm_explosion_sparks: ParticleProcessMaterial = null
var _pm_arcane_motes: ParticleProcessMaterial = null
var _pm_radial_dust: ParticleProcessMaterial = null
var _pm_impact_dust: ParticleProcessMaterial = null
var _pm_impact_chips: ParticleProcessMaterial = null
var _pm_glass: ParticleProcessMaterial = null
var _pm_metal: ParticleProcessMaterial = null
var _pm_wood: ParticleProcessMaterial = null
var _pm_hit_sparks: ParticleProcessMaterial = null
var _pm_water: ParticleProcessMaterial = null
var _pm_breach_dust: ParticleProcessMaterial = null
var _pm_breach_chips: ParticleProcessMaterial = null
var _pm_collapse_storm: ParticleProcessMaterial = null
var _pm_collapse_surge: ParticleProcessMaterial = null
var _pm_collapse_sweep: ParticleProcessMaterial = null
var _pm_collapse_rubble: ParticleProcessMaterial = null
var _pm_crater_clods: ParticleProcessMaterial = null
var _pm_crater_dust: ParticleProcessMaterial = null
var _pm_grapple_co2: ParticleProcessMaterial = null
var _pm_grapple_anchor_sparks: ParticleProcessMaterial = null
var _pm_grapple_anchor_dust: ParticleProcessMaterial = null
var _pm_wall_deploy_shards: ParticleProcessMaterial = null
var _pm_tree_petals: ParticleProcessMaterial = null
var _pm_tree_splinters: ParticleProcessMaterial = null
var _pm_slide_dust: ParticleProcessMaterial = null
var _pm_updraft_burst: ParticleProcessMaterial = null
var _pm_updraft_motes: ParticleProcessMaterial = null
var _pm_supply_impact_sparks: ParticleProcessMaterial = null
var _pm_canister_sparks: ParticleProcessMaterial = null
var _pm_canister_hiss: ParticleProcessMaterial = null

# Fixed-size reusable pools (all pre-warmed children of VFXManager)
var _explosion_pool: Array[Dictionary] = []
var _explosion_cursor: int = 0

var _impact_masonry_pool: Array[Dictionary] = []
var _impact_masonry_cursor: int = 0
var _impact_glass_pool: Array[GPUParticles3D] = []
var _impact_glass_cursor: int = 0
var _impact_metal_pool: Array[GPUParticles3D] = []
var _impact_metal_cursor: int = 0
var _impact_wood_pool: Array[GPUParticles3D] = []
var _impact_wood_cursor: int = 0
var _impact_flesh_pool: Array[GPUParticles3D] = []
var _impact_flesh_cursor: int = 0
var _impact_water_pool: Array[GPUParticles3D] = []
var _impact_water_cursor: int = 0

var _breach_pool: Array[Dictionary] = []
var _breach_cursor: int = 0

var _collapse_pool: Array[Dictionary] = []
var _collapse_cursor: int = 0

var _crater_pool: Array[Dictionary] = []
var _crater_cursor: int = 0

var _grapple_pool: Array[Dictionary] = []
var _grapple_cursor: int = 0

var _wall_deploy_pool: Array[Dictionary] = []
var _wall_deploy_cursor: int = 0
var _recent_wall_deploys: Array[Dictionary] = []

var _tree_pool: Array[Dictionary] = []
var _tree_cursor: int = 0

var _tracer_pool: Array[Dictionary] = []
var _tracer_cursor: int = 0

var _muzzle_pool: Array[Dictionary] = []
var _muzzle_cursor: int = 0

var _slide_dust_pool: Array[GPUParticles3D] = []
var _slide_dust_cursor: int = 0

var _updraft_pool: Array[Dictionary] = []
var _updraft_cursor: int = 0

var _supply_impact_pool: Array[Dictionary] = []
var _supply_impact_cursor: int = 0

var _canister_spark_pool: Array[Dictionary] = []
var _canister_spark_cursor: int = 0

var _light_pool: Array[Dictionary] = []
var _light_cursor: int = 0

var _scorch_pool: Array[Decal] = []
var _scorch_cursor: int = 0
var _bullet_pool: Array[Decal] = []
var _bullet_cursor: int = 0

# Spatial-temporal deduplication & rate-limit token timestamps
var _recent_explosions: Array[Dictionary] = []
var _recent_collapses: Array[Dictionary] = []
var _recent_impacts: Array[Dictionary] = []
var _impact_timestamps: Array[float] = []
var _breach_timestamps: Array[float] = []


func _ready() -> void:
	_init_shared_meshes_and_textures()
	_init_shared_materials()
	_init_shared_process_materials()
	_init_all_pools()
	_connect_events()


func _exit_tree() -> void:
	_disconnect_events()
	camera_shake.reset()
	_stop_all_pooled_effects()
	_recent_explosions.clear()
	_recent_collapses.clear()
	_recent_impacts.clear()
	_recent_wall_deploys.clear()
	_impact_timestamps.clear()
	_breach_timestamps.clear()


func _process(delta: float) -> void:
	_update_camera_shake(delta)
	_update_pooled_animations(delta)
	_prune_dedup_caches()


func _update_camera_shake(delta: float) -> void:
	var vp := get_viewport()
	if vp != null:
		var active_cam := vp.get_camera_3d()
		if active_cam != null and is_instance_valid(active_cam) and camera_shake._attached_camera != active_cam:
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
		["building_collapsed", _on_building_collapsed],
		["building_collapsed_directional", _on_building_collapsed_directional],
		["ground_crater_requested", _on_ground_crater_requested],
		["tree_felled", _on_tree_felled],
		["weapon_fired", _on_weapon_fired],
		["bomb_launched", _on_bomb_launched],
		["grapple_fired", _on_grapple_fired],
		["grapple_released", _on_grapple_released],
		["barrier_wall_vfx_requested", _on_barrier_wall_vfx_requested],
		["barrier_wall_deployed", _on_barrier_wall_deployed],
		["debris_crush_impact", _on_debris_crush_impact],
		["camera_shake_requested", _on_camera_shake_requested],
		["vfx_requested", _on_vfx_requested],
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
		["building_collapsed", _on_building_collapsed],
		["building_collapsed_directional", _on_building_collapsed_directional],
		["ground_crater_requested", _on_ground_crater_requested],
		["tree_felled", _on_tree_felled],
		["weapon_fired", _on_weapon_fired],
		["bomb_launched", _on_bomb_launched],
		["grapple_fired", _on_grapple_fired],
		["grapple_released", _on_grapple_released],
		["barrier_wall_vfx_requested", _on_barrier_wall_vfx_requested],
		["barrier_wall_deployed", _on_barrier_wall_deployed],
		["debris_crush_impact", _on_debris_crush_impact],
		["camera_shake_requested", _on_camera_shake_requested],
		["vfx_requested", _on_vfx_requested],
	]
	for pair: Array in pairs:
		var sig_name: String = pair[0]
		var cb: Callable = pair[1]
		if ev.has_signal(sig_name) and ev.is_connected(sig_name, cb):
			ev.disconnect(sig_name, cb)


func _on_vfx_requested(vfx_id: String, pos: Vector3, dir_or_normal: Vector3 = Vector3.UP, _scale_val: float = 1.0) -> void:
	match vfx_id.strip_edges().to_lower():
		"slide_dust":
			spawn_slide_dust(pos, dir_or_normal)
		"updraft_burst":
			spawn_updraft_burst(pos)
		"supply_beam_impact":
			spawn_supply_beam_impact(pos)
		"canister_spark":
			spawn_canister_spark(pos)


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------
func set_quality_preset(preset: String) -> void:
	match preset.strip_edges().to_lower():
		"ultra", "极致", "极致 forward+":
			_quality_preset = "ultra"
			_quality_scale = 1.0
			_active_scorch_budget = MAX_SCORCH_DECALS
			_active_bullet_budget = MAX_BULLET_DECALS
			_allow_secondary_lights = true
			_max_active_lights = MAX_OMNI_LIGHTS
		"performance", "low", "fast", "流畅":
			_quality_preset = "performance"
			_quality_scale = 0.50
			_active_scorch_budget = 16
			_active_bullet_budget = 16
			_allow_secondary_lights = false
			_max_active_lights = 2
		_:
			_quality_preset = "high"
			_quality_scale = 0.85
			_active_scorch_budget = 32
			_active_bullet_budget = 32
			_allow_secondary_lights = true
			_max_active_lights = 3
	_apply_quality_to_pools()


func set_graphics_preset(preset: String) -> void:
	set_quality_preset(preset)


func _apply_quality_to_pools() -> void:
	var ratio := clampf(_quality_scale, 0.45, 1.0)
	var sec_ratio := clampf(_quality_scale * 0.92, 0.42, 1.0)
	for slot in _explosion_pool:
		(slot["fireball"] as GPUParticles3D).amount_ratio = ratio
		(slot["smoke"] as GPUParticles3D).amount_ratio = ratio
		(slot["sparks"] as GPUParticles3D).amount_ratio = ratio
		(slot["arcane_motes"] as GPUParticles3D).amount_ratio = ratio
		(slot["dust"] as GPUParticles3D).amount_ratio = ratio
	for slot in _impact_masonry_pool:
		(slot["dust"] as GPUParticles3D).amount_ratio = sec_ratio
		(slot["chips"] as GPUParticles3D).amount_ratio = sec_ratio
	for gp in _impact_glass_pool:
		gp.amount_ratio = ratio
	for mp in _impact_metal_pool:
		mp.amount_ratio = sec_ratio
	for wp in _impact_wood_pool:
		wp.amount_ratio = sec_ratio
	for fp in _impact_flesh_pool:
		fp.amount_ratio = ratio
	for wtp in _impact_water_pool:
		wtp.amount_ratio = sec_ratio
	for slot in _breach_pool:
		(slot["dust"] as GPUParticles3D).amount_ratio = ratio
		(slot["chips"] as GPUParticles3D).amount_ratio = ratio
	for slot in _collapse_pool:
		(slot["storm"] as GPUParticles3D).amount_ratio = ratio
		(slot["surge"] as GPUParticles3D).amount_ratio = ratio
		(slot["sweep"] as GPUParticles3D).amount_ratio = ratio
		(slot["rubble"] as GPUParticles3D).amount_ratio = ratio
	for slot in _crater_pool:
		(slot["clods"] as GPUParticles3D).amount_ratio = ratio
		(slot["dust"] as GPUParticles3D).amount_ratio = ratio
	for slot in _grapple_pool:
		(slot["co2"] as GPUParticles3D).amount_ratio = sec_ratio
		(slot["anchor_sparks"] as GPUParticles3D).amount_ratio = ratio
		(slot["anchor_dust"] as GPUParticles3D).amount_ratio = sec_ratio
	for slot in _wall_deploy_pool:
		(slot["shards"] as GPUParticles3D).amount_ratio = ratio
	for slot in _tree_pool:
		(slot["splinters"] as GPUParticles3D).amount_ratio = ratio
		(slot["petals"] as GPUParticles3D).amount_ratio = ratio
	for sdp in _slide_dust_pool:
		sdp.amount_ratio = sec_ratio
	for slot in _updraft_pool:
		(slot["burst"] as GPUParticles3D).amount_ratio = ratio
		(slot["motes"] as GPUParticles3D).amount_ratio = sec_ratio
	for slot in _supply_impact_pool:
		(slot["sparks"] as GPUParticles3D).amount_ratio = ratio
		(slot["dust"] as GPUParticles3D).amount_ratio = ratio
	for slot in _canister_spark_pool:
		(slot["sparks"] as GPUParticles3D).amount_ratio = ratio
		(slot["hiss"] as GPUParticles3D).amount_ratio = sec_ratio
	_enforce_decal_and_light_budgets()


func _enforce_decal_and_light_budgets() -> void:
	for i in range(_active_scorch_budget, _scorch_pool.size()):
		var sd := _scorch_pool[i]
		if is_instance_valid(sd):
			sd.visible = false
	if _active_scorch_budget > 0:
		_scorch_cursor = _scorch_cursor % _active_scorch_budget
	for i in range(_active_bullet_budget, _bullet_pool.size()):
		var bd := _bullet_pool[i]
		if is_instance_valid(bd):
			bd.visible = false
	if _active_bullet_budget > 0:
		_bullet_cursor = _bullet_cursor % _active_bullet_budget
	for i in range(_light_pool.size()):
		var slot: Dictionary = _light_pool[i]
		if not bool(slot["active"]):
			continue
		var over_budget := i >= _max_active_lights
		var blocked_secondary := (not _allow_secondary_lights) and int(slot["priority"]) <= 1
		if over_budget or blocked_secondary:
			slot["active"] = false
			slot["priority"] = 0
			var l := slot["node"] as OmniLight3D
			if is_instance_valid(l):
				l.light_energy = 0.0
				l.visible = false


func get_camera_shake_helper() -> CameraShakeHelper:
	return camera_shake


func attach_shake_camera(cam: Variant) -> void:
	camera_shake.attach_camera(cam)


func clear_decals() -> void:
	for d in _scorch_pool:
		if is_instance_valid(d):
			d.visible = false
	for d in _bullet_pool:
		if is_instance_valid(d):
			d.visible = false
	_scorch_cursor = 0
	_bullet_cursor = 0
	_stop_all_pooled_effects()


func get_pool_stats() -> Dictionary:
	return {
		"explosion_slots": _explosion_pool.size(),
		"impact_slots": _impact_masonry_pool.size() + _impact_glass_pool.size() + _impact_metal_pool.size() + _impact_wood_pool.size() + _impact_flesh_pool.size() + _impact_water_pool.size(),
		"breach_slots": _breach_pool.size(),
		"collapse_slots": _collapse_pool.size(),
		"crater_slots": _crater_pool.size(),
		"tracer_slots": _tracer_pool.size(),
		"muzzle_slots": _muzzle_pool.size(),
		"slide_dust_slots": _slide_dust_pool.size(),
		"updraft_slots": _updraft_pool.size(),
		"supply_impact_slots": _supply_impact_pool.size(),
		"canister_spark_slots": _canister_spark_pool.size(),
		"omni_lights": _light_pool.size(),
		"scorch_decals": _scorch_pool.size(),
		"bullet_decals": _bullet_pool.size(),
		"child_nodes": get_child_count(),
	}


# ---------------------------------------------------------------------------
# Shared Meshes, Procedural Textures & Reusable Materials (Built ONCE)
# ---------------------------------------------------------------------------
func _init_shared_meshes_and_textures() -> void:
	_blast_dome_mesh = _extract_first_mesh("vfx_blast")
	if _blast_dome_mesh == null:
		var fallback_dome := SphereMesh.new()
		fallback_dome.radius = 1.0
		fallback_dome.height = 1.4
		fallback_dome.radial_segments = 16
		fallback_dome.rings = 8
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
	_ring_torus_mesh.rings = 24
	_ring_torus_mesh.ring_segments = 8

	_rune_quad_mesh = QuadMesh.new()
	_rune_quad_mesh.size = Vector2(2.0, 2.0)

	_wall_flash_box_mesh = BoxMesh.new()
	_wall_flash_box_mesh.size = Vector3(3.86, 2.80, 0.44)

	_tracer_mesh = CylinderMesh.new()
	_tracer_mesh.top_radius = 0.016
	_tracer_mesh.bottom_radius = 0.022
	_tracer_mesh.height = 1.0
	_tracer_mesh.radial_segments = 6

	_muzzle_quad_mesh = QuadMesh.new()
	_muzzle_quad_mesh.size = Vector2(0.46, 0.46)

	_supply_beam_mesh = CylinderMesh.new()
	_supply_beam_mesh.top_radius = 0.42
	_supply_beam_mesh.bottom_radius = 0.68
	_supply_beam_mesh.height = 14.0
	_supply_beam_mesh.radial_segments = 16

	_soft_smoke_tex = _build_soft_cloud_texture(96, false)
	_soft_fire_tex = _build_soft_cloud_texture(96, true)
	_soft_flash_tex = _build_soft_flash_texture(96)
	_arcane_ring_tex = _build_arcane_ring_texture(128)
	_scorch_decal_tex = _build_scorch_texture(128)
	_bullet_hole_tex = _build_bullet_hole_texture(64)


func _init_shared_materials() -> void:
	_mat_fireball = _make_soft_billboard_material(_soft_fire_tex, true, true)
	_mat_fireball.albedo_color = Color(2.1, 1.45, 0.85, 1.0)

	_mat_smoke = _make_soft_billboard_material(_soft_smoke_tex, false, true)

	_mat_dust_brick = _make_soft_billboard_material(_soft_smoke_tex, false, true)
	_mat_dust_brick.albedo_color = Color(0.70, 0.34, 0.24, 0.92)

	_mat_dust_concrete = _make_soft_billboard_material(_soft_smoke_tex, false, true)
	_mat_dust_concrete.albedo_color = Color(0.66, 0.68, 0.70, 0.88)

	_mat_dust_plaster = _make_soft_billboard_material(_soft_smoke_tex, false, true)
	_mat_dust_plaster.albedo_color = Color(0.78, 0.76, 0.71, 0.86)

	_mat_dust_dirt = _make_soft_billboard_material(_soft_smoke_tex, false, true)
	_mat_dust_dirt.albedo_color = Color(0.42, 0.34, 0.24, 0.88)

	_mat_dust_grass = _make_soft_billboard_material(_soft_smoke_tex, false, true)
	_mat_dust_grass.albedo_color = Color(0.22, 0.48, 0.14, 0.88)

	_mat_dust_asphalt = _make_soft_billboard_material(_soft_smoke_tex, false, true)
	_mat_dust_asphalt.albedo_color = Color(0.28, 0.29, 0.31, 0.90)

	_mat_co2_puff = _make_soft_billboard_material(_soft_smoke_tex, false, true)
	_mat_co2_puff.albedo_color = Color(0.88, 0.93, 0.97, 0.72)

	_mat_piton_sparks = StandardMaterial3D.new()
	_mat_piton_sparks.vertex_color_use_as_albedo = true
	_mat_piton_sparks.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_piton_sparks.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_piton_sparks.emission_enabled = true
	_mat_piton_sparks.emission = Color(1.0, 0.78, 0.34)
	_mat_piton_sparks.emission_energy_multiplier = 6.2

	_mat_arcane_motes = _make_soft_billboard_material(_soft_flash_tex, true, true)
	_mat_arcane_motes.albedo_color = Color(2.8, 2.5, 3.2, 1.0)

	_mat_wall_shards = StandardMaterial3D.new()
	_mat_wall_shards.vertex_color_use_as_albedo = true
	_mat_wall_shards.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_wall_shards.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_mat_wall_shards.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_wall_shards.emission_enabled = true
	_mat_wall_shards.emission = Color(0.32, 0.90, 1.0)
	_mat_wall_shards.emission_energy_multiplier = 4.2
	_mat_wall_shards.cull_mode = BaseMaterial3D.CULL_DISABLED

	_mat_water = _make_soft_billboard_material(_soft_smoke_tex, false, true)
	_mat_water.albedo_color = Color(0.76, 0.92, 0.96, 0.85)

	_mat_sparks = StandardMaterial3D.new()
	_mat_sparks.vertex_color_use_as_albedo = true
	_mat_sparks.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_sparks.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_sparks.emission_enabled = true
	_mat_sparks.emission = Color(1.0, 0.68, 0.20)
	_mat_sparks.emission_energy_multiplier = 5.6

	_mat_metal_sparks = StandardMaterial3D.new()
	_mat_metal_sparks.vertex_color_use_as_albedo = true
	_mat_metal_sparks.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_metal_sparks.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_metal_sparks.emission_enabled = true
	_mat_metal_sparks.emission = Color(1.0, 0.82, 0.28)
	_mat_metal_sparks.emission_energy_multiplier = 5.0

	_mat_hit_sparks = StandardMaterial3D.new()
	_mat_hit_sparks.vertex_color_use_as_albedo = true
	_mat_hit_sparks.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_hit_sparks.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_hit_sparks.emission_enabled = true
	_mat_hit_sparks.emission = Color(1.0, 0.44, 0.18)
	_mat_hit_sparks.emission_energy_multiplier = 3.2

	_mat_hit_head_sparks = StandardMaterial3D.new()
	_mat_hit_head_sparks.vertex_color_use_as_albedo = true
	_mat_hit_head_sparks.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_hit_head_sparks.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_hit_head_sparks.emission_enabled = true
	_mat_hit_head_sparks.emission = Color(1.0, 0.90, 0.30)
	_mat_hit_head_sparks.emission_energy_multiplier = 5.4

	_mat_glass_glint_sparks = StandardMaterial3D.new()
	_mat_glass_glint_sparks.vertex_color_use_as_albedo = true
	_mat_glass_glint_sparks.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_glass_glint_sparks.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_glass_glint_sparks.emission_enabled = true
	_mat_glass_glint_sparks.emission = Color(0.84, 0.96, 1.0)
	_mat_glass_glint_sparks.emission_energy_multiplier = 4.8

	_mat_glass = StandardMaterial3D.new()
	_mat_glass.vertex_color_use_as_albedo = true
	_mat_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_glass.roughness = 0.08
	_mat_glass.metallic = 0.35
	_mat_glass.emission_enabled = true
	_mat_glass.emission = Color(0.52, 0.82, 1.0)
	_mat_glass.emission_energy_multiplier = 1.25
	_mat_glass.cull_mode = BaseMaterial3D.CULL_DISABLED

	_mat_wood = StandardMaterial3D.new()
	_mat_wood.vertex_color_use_as_albedo = true
	_mat_wood.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_wood.roughness = 0.85

	_mat_chip_brick = StandardMaterial3D.new()
	_mat_chip_brick.albedo_color = Color(0.64, 0.30, 0.22, 1.0)
	_mat_chip_brick.vertex_color_use_as_albedo = true
	_mat_chip_brick.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_chip_brick.roughness = 0.90

	_mat_chip_concrete = StandardMaterial3D.new()
	_mat_chip_concrete.albedo_color = Color(0.56, 0.57, 0.58, 1.0)
	_mat_chip_concrete.vertex_color_use_as_albedo = true
	_mat_chip_concrete.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_chip_concrete.roughness = 0.90

	_mat_chip_plaster = StandardMaterial3D.new()
	_mat_chip_plaster.albedo_color = Color(0.84, 0.82, 0.77, 1.0)
	_mat_chip_plaster.vertex_color_use_as_albedo = true
	_mat_chip_plaster.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_chip_plaster.roughness = 0.88

	_mat_clod_asphalt = StandardMaterial3D.new()
	_mat_clod_asphalt.albedo_color = Color(0.20, 0.21, 0.23, 1.0)
	_mat_clod_asphalt.vertex_color_use_as_albedo = true
	_mat_clod_asphalt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_clod_asphalt.roughness = 0.94

	_mat_clod_granite = StandardMaterial3D.new()
	_mat_clod_granite.albedo_color = Color(0.66, 0.64, 0.59, 1.0)
	_mat_clod_granite.vertex_color_use_as_albedo = true
	_mat_clod_granite.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_clod_granite.roughness = 0.82

	_mat_clod_dirt = StandardMaterial3D.new()
	_mat_clod_dirt.albedo_color = Color(0.36, 0.28, 0.18, 1.0)
	_mat_clod_dirt.vertex_color_use_as_albedo = true
	_mat_clod_dirt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_clod_dirt.roughness = 0.95

	_mat_clod_grass = StandardMaterial3D.new()
	_mat_clod_grass.albedo_color = Color(0.18, 0.44, 0.11, 1.0)
	_mat_clod_grass.vertex_color_use_as_albedo = true
	_mat_clod_grass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_clod_grass.roughness = 0.92

	_mat_sakura_petal = StandardMaterial3D.new()
	_mat_sakura_petal.albedo_color = Color(0.98, 0.72, 0.84, 1.0)
	_mat_sakura_petal.vertex_color_use_as_albedo = true
	_mat_sakura_petal.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_sakura_petal.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat_sakura_petal.roughness = 0.55
	_mat_sakura_petal.emission_enabled = true
	_mat_sakura_petal.emission = Color(0.98, 0.68, 0.82)
	_mat_sakura_petal.emission_energy_multiplier = 0.22

	_mat_green_leaf = StandardMaterial3D.new()
	_mat_green_leaf.albedo_color = Color(0.28, 0.56, 0.24, 1.0)
	_mat_green_leaf.vertex_color_use_as_albedo = true
	_mat_green_leaf.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_green_leaf.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat_green_leaf.roughness = 0.60

	_mat_updraft_mist = _make_soft_billboard_material(_soft_smoke_tex, true, true)
	_mat_updraft_mist.albedo_color = Color(0.56, 0.94, 1.0, 0.85)


func _init_shared_process_materials() -> void:
	# 1. Surgical 3.8m Arcane-Kinetic Fireball Core
	_pm_fireball = ParticleProcessMaterial.new()
	_pm_fireball.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	_pm_fireball.emission_sphere_radius = 0.38
	_pm_fireball.direction = Vector3.UP
	_pm_fireball.spread = 115.0
	_pm_fireball.initial_velocity_min = 2.4
	_pm_fireball.initial_velocity_max = 6.4
	_pm_fireball.gravity = Vector3(0.0, 4.2, 0.0)
	_pm_fireball.damping_min = 5.2
	_pm_fireball.damping_max = 8.4
	_pm_fireball.angle_min = -180.0
	_pm_fireball.angle_max = 180.0
	_pm_fireball.angular_velocity_min = -45.0
	_pm_fireball.angular_velocity_max = 45.0
	_pm_fireball.scale_min = 0.60
	_pm_fireball.scale_max = 1.42
	_pm_fireball.scale_curve = _make_curve([Vector2(0.0, 0.40), Vector2(0.26, 1.15), Vector2(1.0, 0.25)])
	_pm_fireball.color_ramp = _make_gradient([
		[0.0, Color(0.88, 0.98, 1.0, 0.88)],
		[0.24, Color(1.0, 0.72, 0.24, 0.78)],
		[0.58, Color(0.82, 0.32, 0.75, 0.44)],
		[1.0, Color(0.18, 0.12, 0.32, 0.0)],
	])

	# 2. Surgical dark charcoal/masonry smoke plume (cleanly scaled to 3.8m breach)
	_pm_explosion_smoke = ParticleProcessMaterial.new()
	_pm_explosion_smoke.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	_pm_explosion_smoke.emission_sphere_radius = 0.75
	_pm_explosion_smoke.direction = Vector3.UP
	_pm_explosion_smoke.spread = 60.0
	_pm_explosion_smoke.initial_velocity_min = 2.8
	_pm_explosion_smoke.initial_velocity_max = 6.2
	_pm_explosion_smoke.gravity = Vector3(0.55, 2.6, 0.25)
	_pm_explosion_smoke.damping_min = 1.8
	_pm_explosion_smoke.damping_max = 3.2
	_pm_explosion_smoke.turbulence_enabled = true
	_pm_explosion_smoke.turbulence_noise_strength = 1.30
	_pm_explosion_smoke.turbulence_noise_scale = 2.2
	_pm_explosion_smoke.turbulence_noise_speed_random = 0.35
	_pm_explosion_smoke.angle_min = -180.0
	_pm_explosion_smoke.angle_max = 180.0
	_pm_explosion_smoke.angular_velocity_min = -28.0
	_pm_explosion_smoke.angular_velocity_max = 28.0
	_pm_explosion_smoke.scale_min = 0.95
	_pm_explosion_smoke.scale_max = 2.05
	_pm_explosion_smoke.scale_curve = _make_curve([Vector2(0.0, 0.42), Vector2(0.35, 1.05), Vector2(1.0, 1.65)])
	_pm_explosion_smoke.color_ramp = _make_gradient([
		[0.0, Color(0.28, 0.23, 0.20, 0.56)],
		[0.30, Color(0.16, 0.16, 0.17, 0.48)],
		[0.70, Color(0.21, 0.21, 0.22, 0.24)],
		[1.0, Color(0.24, 0.24, 0.25, 0.0)],
	])

	# 3. Explosion glowing SparkParticle.glb embers
	_pm_explosion_sparks = ParticleProcessMaterial.new()
	_pm_explosion_sparks.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	_pm_explosion_sparks.emission_sphere_radius = 0.35
	_pm_explosion_sparks.direction = Vector3.UP
	_pm_explosion_sparks.spread = 88.0
	_pm_explosion_sparks.initial_velocity_min = 7.5
	_pm_explosion_sparks.initial_velocity_max = 17.5
	_pm_explosion_sparks.gravity = Vector3(0.0, -15.0, 0.0)
	_pm_explosion_sparks.damping_min = 0.5
	_pm_explosion_sparks.damping_max = 1.4
	_pm_explosion_sparks.particle_flag_align_y = true
	_pm_explosion_sparks.scale_min = 0.032
	_pm_explosion_sparks.scale_max = 0.072
	_pm_explosion_sparks.scale_curve = _make_curve([Vector2(0.0, 1.0), Vector2(0.7, 0.72), Vector2(1.0, 0.12)])
	_pm_explosion_sparks.color_ramp = _make_gradient([
		[0.0, Color(1.0, 0.98, 0.80, 1.0)],
		[0.40, Color(1.0, 0.65, 0.16, 1.0)],
		[0.85, Color(0.95, 0.26, 0.04, 0.75)],
		[1.0, Color(0.40, 0.08, 0.02, 0.0)],
	])

	# 3b. Floating Arcane Cyan/Gold/Violet Energy Motes drifting after magic blast
	_pm_arcane_motes = ParticleProcessMaterial.new()
	_pm_arcane_motes.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	_pm_arcane_motes.emission_sphere_radius = 1.35
	_pm_arcane_motes.direction = Vector3.UP
	_pm_arcane_motes.spread = 110.0
	_pm_arcane_motes.initial_velocity_min = 1.8
	_pm_arcane_motes.initial_velocity_max = 5.8
	_pm_arcane_motes.gravity = Vector3(0.0, 1.6, 0.0)
	_pm_arcane_motes.damping_min = 2.6
	_pm_arcane_motes.damping_max = 4.5
	_pm_arcane_motes.turbulence_enabled = true
	_pm_arcane_motes.turbulence_noise_strength = 1.65
	_pm_arcane_motes.turbulence_noise_scale = 2.4
	_pm_arcane_motes.scale_min = 0.14
	_pm_arcane_motes.scale_max = 0.34
	_pm_arcane_motes.scale_curve = _make_curve([Vector2(0.0, 0.4), Vector2(0.3, 1.1), Vector2(1.0, 0.0)])
	_pm_arcane_motes.color_ramp = _make_gradient([
		[0.0, Color(0.38, 0.94, 1.0, 0.95)],
		[0.45, Color(1.0, 0.76, 0.26, 0.85)],
		[0.80, Color(0.66, 0.46, 1.0, 0.50)],
		[1.0, Color(0.45, 0.30, 0.95, 0.0)],
	])

	# 4. Compact radial dust shockwave
	_pm_radial_dust = ParticleProcessMaterial.new()
	_pm_radial_dust.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	_pm_radial_dust.emission_ring_radius = 0.85
	_pm_radial_dust.emission_ring_inner_radius = 0.25
	_pm_radial_dust.emission_ring_height = 0.28
	_pm_radial_dust.emission_ring_axis = Vector3.UP
	_pm_radial_dust.radial_velocity_min = 4.6
	_pm_radial_dust.radial_velocity_max = 9.4
	_pm_radial_dust.direction = Vector3.UP
	_pm_radial_dust.spread = 70.0
	_pm_radial_dust.initial_velocity_min = 0.9
	_pm_radial_dust.initial_velocity_max = 2.4
	_pm_radial_dust.gravity = Vector3(0.0, 0.55, 0.0)
	_pm_radial_dust.damping_min = 4.5
	_pm_radial_dust.damping_max = 6.8
	_pm_radial_dust.angle_min = -180.0
	_pm_radial_dust.angle_max = 180.0
	_pm_radial_dust.angular_velocity_min = -24.0
	_pm_radial_dust.angular_velocity_max = 24.0
	_pm_radial_dust.scale_min = 0.75
	_pm_radial_dust.scale_max = 1.55
	_pm_radial_dust.scale_curve = _make_curve([Vector2(0.0, 0.45), Vector2(0.45, 1.20), Vector2(1.0, 1.65)])
	_pm_radial_dust.color_ramp = _make_gradient([
		[0.0, Color(0.56, 0.38, 0.30, 0.50)],
		[0.55, Color(0.50, 0.44, 0.38, 0.28)],
		[1.0, Color(0.48, 0.44, 0.40, 0.0)],
	])

	# 5. Bullet impact dust & chips (direction = local +Y, aligned to impact normal!)
	_pm_impact_dust = ParticleProcessMaterial.new()
	_pm_impact_dust.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	_pm_impact_dust.emission_sphere_radius = 0.14
	_pm_impact_dust.direction = Vector3.UP
	_pm_impact_dust.spread = 68.0
	_pm_impact_dust.initial_velocity_min = 1.2
	_pm_impact_dust.initial_velocity_max = 3.8
	_pm_impact_dust.gravity = Vector3(0.2, 0.7, 0.1)
	_pm_impact_dust.damping_min = 2.4
	_pm_impact_dust.damping_max = 4.2
	_pm_impact_dust.angle_min = -180.0
	_pm_impact_dust.angle_max = 180.0
	_pm_impact_dust.angular_velocity_min = -30.0
	_pm_impact_dust.angular_velocity_max = 30.0
	_pm_impact_dust.scale_min = 0.28
	_pm_impact_dust.scale_max = 0.62
	_pm_impact_dust.scale_curve = _make_curve([Vector2(0.0, 0.45), Vector2(0.45, 1.1), Vector2(1.0, 1.5)])
	_pm_impact_dust.color_ramp = _make_gradient([
		[0.0, Color(1.0, 1.0, 1.0, 0.56)],
		[0.6, Color(1.0, 1.0, 1.0, 0.28)],
		[1.0, Color(1.0, 1.0, 1.0, 0.0)],
	])

	_pm_impact_chips = ParticleProcessMaterial.new()
	_pm_impact_chips.direction = Vector3.UP
	_pm_impact_chips.spread = 62.0
	_pm_impact_chips.initial_velocity_min = 2.6
	_pm_impact_chips.initial_velocity_max = 7.4
	_pm_impact_chips.gravity = Vector3(0.0, -16.0, 0.0)
	_pm_impact_chips.angular_velocity_min = -280.0
	_pm_impact_chips.angular_velocity_max = 280.0
	_pm_impact_chips.scale_min = 0.45
	_pm_impact_chips.scale_max = 1.05
	_pm_impact_chips.color_ramp = _make_gradient([
		[0.0, Color(1.0, 1.0, 1.0, 1.0)],
		[0.82, Color(1.0, 1.0, 1.0, 0.92)],
		[1.0, Color(1.0, 1.0, 1.0, 0.0)],
	])

	# 6. Glass shards
	_pm_glass = ParticleProcessMaterial.new()
	_pm_glass.direction = Vector3.UP
	_pm_glass.spread = 80.0
	_pm_glass.initial_velocity_min = 3.2
	_pm_glass.initial_velocity_max = 9.2
	_pm_glass.gravity = Vector3(0.0, -14.0, 0.0)
	_pm_glass.angular_velocity_min = -360.0
	_pm_glass.angular_velocity_max = 360.0
	_pm_glass.scale_min = 0.55
	_pm_glass.scale_max = 1.30
	_pm_glass.scale_curve = _make_curve([Vector2(0.0, 1.0), Vector2(0.8, 0.85), Vector2(1.0, 0.0)])
	_pm_glass.color_ramp = _make_gradient([
		[0.0, Color(0.76, 0.92, 1.0, 0.92)],
		[0.6, Color(0.55, 0.82, 0.98, 0.72)],
		[1.0, Color(0.45, 0.74, 0.95, 0.0)],
	])

	# 7. Metal sparks
	_pm_metal = ParticleProcessMaterial.new()
	_pm_metal.direction = Vector3.UP
	_pm_metal.spread = 55.0
	_pm_metal.initial_velocity_min = 6.5
	_pm_metal.initial_velocity_max = 15.0
	_pm_metal.gravity = Vector3(0.0, -13.0, 0.0)
	_pm_metal.particle_flag_align_y = true
	_pm_metal.scale_min = 0.022
	_pm_metal.scale_max = 0.048
	_pm_metal.color_ramp = _make_gradient([
		[0.0, Color(1.0, 0.98, 0.75, 1.0)],
		[0.6, Color(1.0, 0.72, 0.20, 0.92)],
		[1.0, Color(0.95, 0.32, 0.05, 0.0)],
	])

	# 8. Wood splinters
	_pm_wood = ParticleProcessMaterial.new()
	_pm_wood.direction = Vector3.UP
	_pm_wood.spread = 68.0
	_pm_wood.initial_velocity_min = 3.0
	_pm_wood.initial_velocity_max = 8.4
	_pm_wood.gravity = Vector3(0.0, -15.0, 0.0)
	_pm_wood.angular_velocity_min = -320.0
	_pm_wood.angular_velocity_max = 320.0
	_pm_wood.scale_min = 0.65
	_pm_wood.scale_max = 1.35
	_pm_wood.color_ramp = _make_gradient([
		[0.0, Color(0.62, 0.44, 0.26, 1.0)],
		[0.8, Color(0.50, 0.34, 0.20, 0.9)],
		[1.0, Color(0.45, 0.30, 0.18, 0.0)],
	])

	# 9. Tactical flesh/armor hit sparks
	_pm_hit_sparks = ParticleProcessMaterial.new()
	_pm_hit_sparks.direction = Vector3.UP
	_pm_hit_sparks.spread = 70.0
	_pm_hit_sparks.initial_velocity_min = 3.8
	_pm_hit_sparks.initial_velocity_max = 9.2
	_pm_hit_sparks.gravity = Vector3(0.0, -10.0, 0.0)
	_pm_hit_sparks.particle_flag_align_y = true
	_pm_hit_sparks.scale_min = 0.025
	_pm_hit_sparks.scale_max = 0.048
	_pm_hit_sparks.color_ramp = _make_gradient([
		[0.0, Color(1.0, 0.92, 0.55, 1.0)],
		[1.0, Color(1.0, 0.35, 0.12, 0.0)],
	])

	# 10. Water splash
	_pm_water = ParticleProcessMaterial.new()
	_pm_water.direction = Vector3.UP
	_pm_water.spread = 32.0
	_pm_water.initial_velocity_min = 3.5
	_pm_water.initial_velocity_max = 8.0
	_pm_water.gravity = Vector3(0.0, -15.0, 0.0)
	_pm_water.angle_min = -180.0
	_pm_water.angle_max = 180.0
	_pm_water.scale_min = 0.26
	_pm_water.scale_max = 0.55
	_pm_water.color_ramp = _make_gradient([
		[0.0, Color(0.84, 0.95, 0.98, 0.65)],
		[1.0, Color(0.65, 0.88, 0.94, 0.0)],
	])

	# 11. Breach dust & collapse chips
	_pm_breach_dust = ParticleProcessMaterial.new()
	_pm_breach_dust.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	_pm_breach_dust.emission_sphere_radius = 0.65
	_pm_breach_dust.direction = Vector3.UP
	_pm_breach_dust.spread = 88.0
	_pm_breach_dust.initial_velocity_min = 1.6
	_pm_breach_dust.initial_velocity_max = 4.8
	_pm_breach_dust.gravity = Vector3(0.3, 0.9, 0.15)
	_pm_breach_dust.damping_min = 1.8
	_pm_breach_dust.damping_max = 3.2
	_pm_breach_dust.angle_min = -180.0
	_pm_breach_dust.angle_max = 180.0
	_pm_breach_dust.angular_velocity_min = -25.0
	_pm_breach_dust.angular_velocity_max = 25.0
	_pm_breach_dust.scale_min = 0.95
	_pm_breach_dust.scale_max = 2.15
	_pm_breach_dust.scale_curve = _make_curve([Vector2(0.0, 0.48), Vector2(0.45, 1.12), Vector2(1.0, 1.55)])
	_pm_breach_dust.color_ramp = _make_gradient([
		[0.0, Color(1.0, 1.0, 1.0, 0.56)],
		[0.55, Color(1.0, 1.0, 1.0, 0.30)],
		[1.0, Color(1.0, 1.0, 1.0, 0.0)],
	])

	_pm_breach_chips = ParticleProcessMaterial.new()
	_pm_breach_chips.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	_pm_breach_chips.emission_sphere_radius = 0.55
	_pm_breach_chips.direction = Vector3.UP
	_pm_breach_chips.spread = 78.0
	_pm_breach_chips.initial_velocity_min = 2.5
	_pm_breach_chips.initial_velocity_max = 7.8
	_pm_breach_chips.gravity = Vector3(0.0, -16.0, 0.0)
	_pm_breach_chips.angular_velocity_min = -280.0
	_pm_breach_chips.angular_velocity_max = 280.0
	_pm_breach_chips.scale_min = 0.65
	_pm_breach_chips.scale_max = 1.45
	_pm_breach_chips.color_ramp = _make_gradient([
		[0.0, Color(1.0, 1.0, 1.0, 1.0)],
		[0.85, Color(1.0, 1.0, 1.0, 0.9)],
		[1.0, Color(1.0, 1.0, 1.0, 0.0)],
	])

	# 12. Tree felled sakura petals / leaves + trunk splinters
	_pm_tree_petals = ParticleProcessMaterial.new()
	_pm_tree_petals.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	_pm_tree_petals.emission_sphere_radius = 2.8
	_pm_tree_petals.direction = Vector3(0.35, 0.85, 0.15).normalized()
	_pm_tree_petals.spread = 80.0
	_pm_tree_petals.initial_velocity_min = 1.8
	_pm_tree_petals.initial_velocity_max = 5.2
	_pm_tree_petals.gravity = Vector3(1.1, -0.95, 0.45)
	_pm_tree_petals.damping_min = 0.85
	_pm_tree_petals.damping_max = 1.55
	_pm_tree_petals.turbulence_enabled = true
	_pm_tree_petals.turbulence_noise_strength = 1.40
	_pm_tree_petals.turbulence_noise_scale = 1.8
	_pm_tree_petals.angular_velocity_min = -220.0
	_pm_tree_petals.angular_velocity_max = 220.0
	_pm_tree_petals.scale_min = 0.75
	_pm_tree_petals.scale_max = 1.55
	_pm_tree_petals.color_ramp = _make_gradient([
		[0.0, Color(1.0, 1.0, 1.0, 1.0)],
		[0.75, Color(1.0, 1.0, 1.0, 0.85)],
		[1.0, Color(1.0, 1.0, 1.0, 0.0)],
	])

	_pm_tree_splinters = _pm_wood.duplicate() as ParticleProcessMaterial
	_pm_tree_splinters.scale_min = 0.95
	_pm_tree_splinters.scale_max = 1.85

	# 13. Massive Building Collapse Rolling Dust Storm, Base Surge & Heavy Rubble
	_pm_collapse_storm = ParticleProcessMaterial.new()
	_pm_collapse_storm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_pm_collapse_storm.emission_box_extents = Vector3(5.5, 2.0, 5.5)
	_pm_collapse_storm.direction = Vector3.UP
	_pm_collapse_storm.spread = 82.0
	_pm_collapse_storm.initial_velocity_min = 3.2
	_pm_collapse_storm.initial_velocity_max = 9.5
	_pm_collapse_storm.gravity = Vector3(0.6, 2.4, 0.3)
	_pm_collapse_storm.damping_min = 1.2
	_pm_collapse_storm.damping_max = 2.4
	_pm_collapse_storm.turbulence_enabled = true
	_pm_collapse_storm.turbulence_noise_strength = 1.85
	_pm_collapse_storm.turbulence_noise_scale = 2.6
	_pm_collapse_storm.angle_min = -180.0
	_pm_collapse_storm.angle_max = 180.0
	_pm_collapse_storm.angular_velocity_min = -22.0
	_pm_collapse_storm.angular_velocity_max = 22.0
	_pm_collapse_storm.scale_min = 2.4
	_pm_collapse_storm.scale_max = 5.2
	_pm_collapse_storm.scale_curve = _make_curve([Vector2(0.0, 0.45), Vector2(0.32, 1.15), Vector2(1.0, 2.10)])
	_pm_collapse_storm.color_ramp = _make_gradient([
		[0.0, Color(0.54, 0.46, 0.40, 0.62)],
		[0.45, Color(0.46, 0.42, 0.39, 0.48)],
		[0.80, Color(0.42, 0.40, 0.38, 0.24)],
		[1.0, Color(0.40, 0.39, 0.38, 0.0)],
	])

	_pm_collapse_surge = ParticleProcessMaterial.new()
	_pm_collapse_surge.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	_pm_collapse_surge.emission_ring_radius = 4.2
	_pm_collapse_surge.emission_ring_inner_radius = 1.2
	_pm_collapse_surge.emission_ring_height = 1.4
	_pm_collapse_surge.emission_ring_axis = Vector3.UP
	_pm_collapse_surge.radial_velocity_min = 8.5
	_pm_collapse_surge.radial_velocity_max = 16.5
	_pm_collapse_surge.direction = Vector3.UP
	_pm_collapse_surge.spread = 45.0
	_pm_collapse_surge.initial_velocity_min = 1.2
	_pm_collapse_surge.initial_velocity_max = 3.5
	_pm_collapse_surge.gravity = Vector3(0.0, 0.75, 0.0)
	_pm_collapse_surge.damping_min = 2.8
	_pm_collapse_surge.damping_max = 4.6
	_pm_collapse_surge.angle_min = -180.0
	_pm_collapse_surge.angle_max = 180.0
	_pm_collapse_surge.angular_velocity_min = -32.0
	_pm_collapse_surge.angular_velocity_max = 32.0
	_pm_collapse_surge.scale_min = 2.0
	_pm_collapse_surge.scale_max = 4.2
	_pm_collapse_surge.scale_curve = _make_curve([Vector2(0.0, 0.40), Vector2(0.40, 1.25), Vector2(1.0, 2.0)])
	_pm_collapse_surge.color_ramp = _make_gradient([
		[0.0, Color(0.58, 0.44, 0.36, 0.58)],
		[0.55, Color(0.50, 0.46, 0.42, 0.34)],
		[1.0, Color(0.46, 0.44, 0.42, 0.0)],
	])

	# Directional sweeping dust wave (local +Y oriented along collapse_dir!)
	_pm_collapse_sweep = ParticleProcessMaterial.new()
	_pm_collapse_sweep.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_pm_collapse_sweep.emission_box_extents = Vector3(3.8, 1.2, 3.8)
	_pm_collapse_sweep.direction = Vector3.UP
	_pm_collapse_sweep.spread = 32.0
	_pm_collapse_sweep.initial_velocity_min = 10.0
	_pm_collapse_sweep.initial_velocity_max = 21.5
	_pm_collapse_sweep.gravity = Vector3(0.0, 1.2, 0.0)
	_pm_collapse_sweep.damping_min = 2.2
	_pm_collapse_sweep.damping_max = 3.8
	_pm_collapse_sweep.turbulence_enabled = true
	_pm_collapse_sweep.turbulence_noise_strength = 1.65
	_pm_collapse_sweep.turbulence_noise_scale = 2.4
	_pm_collapse_sweep.angle_min = -180.0
	_pm_collapse_sweep.angle_max = 180.0
	_pm_collapse_sweep.angular_velocity_min = -30.0
	_pm_collapse_sweep.angular_velocity_max = 30.0
	_pm_collapse_sweep.scale_min = 2.2
	_pm_collapse_sweep.scale_max = 4.6
	_pm_collapse_sweep.scale_curve = _make_curve([Vector2(0.0, 0.42), Vector2(0.35, 1.25), Vector2(1.0, 2.05)])
	_pm_collapse_sweep.color_ramp = _make_gradient([
		[0.0, Color(0.60, 0.45, 0.36, 0.62)],
		[0.50, Color(0.50, 0.46, 0.42, 0.40)],
		[1.0, Color(0.45, 0.43, 0.41, 0.0)],
	])

	_pm_collapse_rubble = ParticleProcessMaterial.new()
	_pm_collapse_rubble.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_pm_collapse_rubble.emission_box_extents = Vector3(4.5, 2.5, 4.5)
	_pm_collapse_rubble.direction = Vector3.UP
	_pm_collapse_rubble.spread = 80.0
	_pm_collapse_rubble.initial_velocity_min = 3.0
	_pm_collapse_rubble.initial_velocity_max = 10.5
	_pm_collapse_rubble.gravity = Vector3(0.0, -16.5, 0.0)
	_pm_collapse_rubble.angular_velocity_min = -320.0
	_pm_collapse_rubble.angular_velocity_max = 320.0
	_pm_collapse_rubble.scale_min = 1.15
	_pm_collapse_rubble.scale_max = 2.45
	_pm_collapse_rubble.color_ramp = _make_gradient([
		[0.0, Color(1.0, 1.0, 1.0, 1.0)],
		[0.85, Color(1.0, 1.0, 1.0, 0.92)],
		[1.0, Color(1.0, 1.0, 1.0, 0.0)],
	])

	# 14. Ground Crater Upward Clod Fountain & Ejecta Dust
	_pm_crater_clods = ParticleProcessMaterial.new()
	_pm_crater_clods.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	_pm_crater_clods.emission_ring_radius = 1.4
	_pm_crater_clods.emission_ring_inner_radius = 0.2
	_pm_crater_clods.emission_ring_height = 0.25
	_pm_crater_clods.emission_ring_axis = Vector3.UP
	_pm_crater_clods.direction = Vector3.UP
	_pm_crater_clods.spread = 36.0
	_pm_crater_clods.initial_velocity_min = 7.2
	_pm_crater_clods.initial_velocity_max = 16.5
	_pm_crater_clods.gravity = Vector3(0.0, -17.5, 0.0)
	_pm_crater_clods.angular_velocity_min = -380.0
	_pm_crater_clods.angular_velocity_max = 380.0
	_pm_crater_clods.scale_min = 0.85
	_pm_crater_clods.scale_max = 2.15
	_pm_crater_clods.color_ramp = _make_gradient([
		[0.0, Color(1.0, 1.0, 1.0, 1.0)],
		[0.82, Color(1.0, 1.0, 1.0, 0.95)],
		[1.0, Color(1.0, 1.0, 1.0, 0.0)],
	])

	_pm_crater_dust = ParticleProcessMaterial.new()
	_pm_crater_dust.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	_pm_crater_dust.emission_ring_radius = 1.6
	_pm_crater_dust.emission_ring_inner_radius = 0.3
	_pm_crater_dust.emission_ring_height = 0.3
	_pm_crater_dust.emission_ring_axis = Vector3.UP
	_pm_crater_dust.direction = Vector3.UP
	_pm_crater_dust.spread = 48.0
	_pm_crater_dust.initial_velocity_min = 4.2
	_pm_crater_dust.initial_velocity_max = 10.5
	_pm_crater_dust.gravity = Vector3(0.2, 1.2, 0.1)
	_pm_crater_dust.damping_min = 2.4
	_pm_crater_dust.damping_max = 4.2
	_pm_crater_dust.angle_min = -180.0
	_pm_crater_dust.angle_max = 180.0
	_pm_crater_dust.angular_velocity_min = -28.0
	_pm_crater_dust.angular_velocity_max = 28.0
	_pm_crater_dust.scale_min = 1.1
	_pm_crater_dust.scale_max = 2.4
	_pm_crater_dust.scale_curve = _make_curve([Vector2(0.0, 0.40), Vector2(0.35, 1.15), Vector2(1.0, 1.85)])
	_pm_crater_dust.color_ramp = _make_gradient([
		[0.0, Color(1.0, 1.0, 1.0, 0.58)],
		[0.55, Color(1.0, 1.0, 1.0, 0.32)],
		[1.0, Color(1.0, 1.0, 1.0, 0.0)],
	])

	# 15. Visceral Grapple Wrist CO2 Puff + Heavy Anchor Tungsten Sparks & Masonry Dust
	_pm_grapple_co2 = ParticleProcessMaterial.new()
	_pm_grapple_co2.direction = Vector3.UP
	_pm_grapple_co2.spread = 34.0
	_pm_grapple_co2.initial_velocity_min = 2.8
	_pm_grapple_co2.initial_velocity_max = 6.8
	_pm_grapple_co2.damping_min = 5.5
	_pm_grapple_co2.damping_max = 8.5
	_pm_grapple_co2.gravity = Vector3(0.0, 0.6, 0.0)
	_pm_grapple_co2.angle_min = -180.0
	_pm_grapple_co2.angle_max = 180.0
	_pm_grapple_co2.scale_min = 0.22
	_pm_grapple_co2.scale_max = 0.52
	_pm_grapple_co2.scale_curve = _make_curve([Vector2(0.0, 0.35), Vector2(0.35, 1.0), Vector2(1.0, 1.65)])
	_pm_grapple_co2.color_ramp = _make_gradient([
		[0.0, Color(0.95, 0.98, 1.0, 0.56)],
		[0.55, Color(0.86, 0.92, 0.96, 0.26)],
		[1.0, Color(0.82, 0.88, 0.94, 0.0)],
	])

	_pm_grapple_anchor_sparks = ParticleProcessMaterial.new()
	_pm_grapple_anchor_sparks.direction = Vector3.UP
	_pm_grapple_anchor_sparks.spread = 76.0
	_pm_grapple_anchor_sparks.initial_velocity_min = 7.0
	_pm_grapple_anchor_sparks.initial_velocity_max = 17.5
	_pm_grapple_anchor_sparks.gravity = Vector3(0.0, -14.5, 0.0)
	_pm_grapple_anchor_sparks.damping_min = 0.6
	_pm_grapple_anchor_sparks.damping_max = 1.4
	_pm_grapple_anchor_sparks.particle_flag_align_y = true
	_pm_grapple_anchor_sparks.scale_min = 0.026
	_pm_grapple_anchor_sparks.scale_max = 0.056
	_pm_grapple_anchor_sparks.color_ramp = _make_gradient([
		[0.0, Color(1.0, 0.98, 0.88, 1.0)],
		[0.45, Color(1.0, 0.72, 0.24, 0.98)],
		[0.85, Color(0.95, 0.36, 0.06, 0.72)],
		[1.0, Color(0.45, 0.12, 0.02, 0.0)],
	])

	_pm_grapple_anchor_dust = ParticleProcessMaterial.new()
	_pm_grapple_anchor_dust.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	_pm_grapple_anchor_dust.emission_sphere_radius = 0.24
	_pm_grapple_anchor_dust.direction = Vector3.UP
	_pm_grapple_anchor_dust.spread = 82.0
	_pm_grapple_anchor_dust.initial_velocity_min = 1.8
	_pm_grapple_anchor_dust.initial_velocity_max = 5.4
	_pm_grapple_anchor_dust.gravity = Vector3(0.15, 0.6, 0.15)
	_pm_grapple_anchor_dust.damping_min = 2.6
	_pm_grapple_anchor_dust.damping_max = 4.4
	_pm_grapple_anchor_dust.angle_min = -180.0
	_pm_grapple_anchor_dust.angle_max = 180.0
	_pm_grapple_anchor_dust.angular_velocity_min = -40.0
	_pm_grapple_anchor_dust.angular_velocity_max = 40.0
	_pm_grapple_anchor_dust.scale_min = 0.55
	_pm_grapple_anchor_dust.scale_max = 1.25
	_pm_grapple_anchor_dust.scale_curve = _make_curve([Vector2(0.0, 0.4), Vector2(0.4, 1.15), Vector2(1.0, 1.65)])
	_pm_grapple_anchor_dust.color_ramp = _make_gradient([
		[0.0, Color(0.68, 0.56, 0.48, 0.56)],
		[0.55, Color(0.62, 0.54, 0.48, 0.30)],
		[1.0, Color(0.58, 0.54, 0.50, 0.0)],
	])

	# 16. Barrier Wall Crystallization Shards (erupting cleanly along deployed wall surface)
	_pm_wall_deploy_shards = ParticleProcessMaterial.new()
	_pm_wall_deploy_shards.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_pm_wall_deploy_shards.emission_box_extents = Vector3(1.85, 1.32, 0.22)
	_pm_wall_deploy_shards.direction = Vector3.UP
	_pm_wall_deploy_shards.spread = 88.0
	_pm_wall_deploy_shards.initial_velocity_min = 2.4
	_pm_wall_deploy_shards.initial_velocity_max = 6.8
	_pm_wall_deploy_shards.gravity = Vector3(0.0, 2.8, 0.0)
	_pm_wall_deploy_shards.damping_min = 3.2
	_pm_wall_deploy_shards.damping_max = 5.4
	_pm_wall_deploy_shards.angular_velocity_min = -260.0
	_pm_wall_deploy_shards.angular_velocity_max = 260.0
	_pm_wall_deploy_shards.scale_min = 0.48
	_pm_wall_deploy_shards.scale_max = 1.25
	_pm_wall_deploy_shards.scale_curve = _make_curve([Vector2(0.0, 0.35), Vector2(0.25, 1.25), Vector2(1.0, 0.0)])
	_pm_wall_deploy_shards.color_ramp = _make_gradient([
		[0.0, Color(0.85, 0.98, 1.0, 1.0)],
		[0.40, Color(0.28, 0.88, 1.0, 0.92)],
		[0.82, Color(0.22, 0.62, 1.0, 0.48)],
		[1.0, Color(0.16, 0.40, 0.95, 0.0)],
	])

	# 17. Tactical Crouch-Slide Ground Dust Trail (local +Y aligned opposite slide velocity)
	_pm_slide_dust = ParticleProcessMaterial.new()
	_pm_slide_dust.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	_pm_slide_dust.emission_ring_radius = 0.36
	_pm_slide_dust.emission_ring_inner_radius = 0.08
	_pm_slide_dust.emission_ring_height = 0.14
	_pm_slide_dust.emission_ring_axis = Vector3.UP
	_pm_slide_dust.direction = Vector3.UP
	_pm_slide_dust.spread = 46.0
	_pm_slide_dust.initial_velocity_min = 2.0
	_pm_slide_dust.initial_velocity_max = 5.4
	_pm_slide_dust.gravity = Vector3(0.0, 0.8, 0.0)
	_pm_slide_dust.damping_min = 3.2
	_pm_slide_dust.damping_max = 5.2
	_pm_slide_dust.angle_min = -180.0
	_pm_slide_dust.angle_max = 180.0
	_pm_slide_dust.angular_velocity_min = -35.0
	_pm_slide_dust.angular_velocity_max = 35.0
	_pm_slide_dust.scale_min = 0.45
	_pm_slide_dust.scale_max = 1.05
	_pm_slide_dust.scale_curve = _make_curve([Vector2(0.0, 0.38), Vector2(0.35, 1.1), Vector2(1.0, 1.65)])
	_pm_slide_dust.color_ramp = _make_gradient([
		[0.0, Color(0.84, 0.81, 0.76, 0.56)],
		[0.55, Color(0.76, 0.74, 0.70, 0.28)],
		[1.0, Color(0.72, 0.70, 0.68, 0.0)],
	])

	# 18. Rooftop Updraft Vent Rising Air Burst & Cyan Energy Motes
	_pm_updraft_burst = ParticleProcessMaterial.new()
	_pm_updraft_burst.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	_pm_updraft_burst.emission_ring_radius = 1.05
	_pm_updraft_burst.emission_ring_inner_radius = 0.35
	_pm_updraft_burst.emission_ring_height = 0.35
	_pm_updraft_burst.emission_ring_axis = Vector3.UP
	_pm_updraft_burst.direction = Vector3.UP
	_pm_updraft_burst.spread = 18.0
	_pm_updraft_burst.initial_velocity_min = 7.8
	_pm_updraft_burst.initial_velocity_max = 15.2
	_pm_updraft_burst.gravity = Vector3(0.0, 2.2, 0.0)
	_pm_updraft_burst.damping_min = 2.0
	_pm_updraft_burst.damping_max = 3.6
	_pm_updraft_burst.angle_min = -180.0
	_pm_updraft_burst.angle_max = 180.0
	_pm_updraft_burst.scale_min = 0.48
	_pm_updraft_burst.scale_max = 1.15
	_pm_updraft_burst.scale_curve = _make_curve([Vector2(0.0, 0.45), Vector2(0.35, 1.15), Vector2(1.0, 1.55)])
	_pm_updraft_burst.color_ramp = _make_gradient([
		[0.0, Color(0.55, 0.96, 1.0, 0.72)],
		[0.55, Color(0.42, 0.88, 1.0, 0.38)],
		[1.0, Color(0.32, 0.80, 1.0, 0.0)],
	])

	_pm_updraft_motes = ParticleProcessMaterial.new()
	_pm_updraft_motes.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	_pm_updraft_motes.emission_ring_radius = 0.95
	_pm_updraft_motes.emission_ring_inner_radius = 0.20
	_pm_updraft_motes.emission_ring_height = 0.40
	_pm_updraft_motes.emission_ring_axis = Vector3.UP
	_pm_updraft_motes.direction = Vector3.UP
	_pm_updraft_motes.spread = 22.0
	_pm_updraft_motes.initial_velocity_min = 9.5
	_pm_updraft_motes.initial_velocity_max = 18.0
	_pm_updraft_motes.gravity = Vector3(0.0, 1.2, 0.0)
	_pm_updraft_motes.damping_min = 1.5
	_pm_updraft_motes.damping_max = 2.8
	_pm_updraft_motes.scale_min = 0.14
	_pm_updraft_motes.scale_max = 0.32
	_pm_updraft_motes.scale_curve = _make_curve([Vector2(0.0, 0.4), Vector2(0.3, 1.1), Vector2(1.0, 0.0)])
	_pm_updraft_motes.color_ramp = _make_gradient([
		[0.0, Color(0.75, 0.98, 1.0, 0.95)],
		[0.6, Color(0.38, 0.92, 1.0, 0.72)],
		[1.0, Color(0.24, 0.78, 1.0, 0.0)],
	])

	# 19. Quantum Supply Pod Touchdown Golden-Cyan Sparks
	_pm_supply_impact_sparks = ParticleProcessMaterial.new()
	_pm_supply_impact_sparks.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	_pm_supply_impact_sparks.emission_ring_radius = 0.85
	_pm_supply_impact_sparks.emission_ring_inner_radius = 0.25
	_pm_supply_impact_sparks.emission_ring_height = 0.25
	_pm_supply_impact_sparks.emission_ring_axis = Vector3.UP
	_pm_supply_impact_sparks.direction = Vector3.UP
	_pm_supply_impact_sparks.spread = 76.0
	_pm_supply_impact_sparks.initial_velocity_min = 6.2
	_pm_supply_impact_sparks.initial_velocity_max = 14.8
	_pm_supply_impact_sparks.gravity = Vector3(0.0, -13.0, 0.0)
	_pm_supply_impact_sparks.particle_flag_align_y = true
	_pm_supply_impact_sparks.scale_min = 0.028
	_pm_supply_impact_sparks.scale_max = 0.062
	_pm_supply_impact_sparks.color_ramp = _make_gradient([
		[0.0, Color(1.0, 0.96, 0.72, 1.0)],
		[0.45, Color(0.42, 0.96, 1.0, 0.95)],
		[1.0, Color(1.0, 0.76, 0.22, 0.0)],
	])

	# 20. Pressurized Energy Canister Fuse Sparks & Hiss Jet
	_pm_canister_sparks = ParticleProcessMaterial.new()
	_pm_canister_sparks.direction = Vector3.UP
	_pm_canister_sparks.spread = 52.0
	_pm_canister_sparks.initial_velocity_min = 5.0
	_pm_canister_sparks.initial_velocity_max = 12.2
	_pm_canister_sparks.gravity = Vector3(0.0, -14.0, 0.0)
	_pm_canister_sparks.particle_flag_align_y = true
	_pm_canister_sparks.scale_min = 0.024
	_pm_canister_sparks.scale_max = 0.052
	_pm_canister_sparks.color_ramp = _make_gradient([
		[0.0, Color(1.0, 0.96, 0.76, 1.0)],
		[0.5, Color(1.0, 0.56, 0.14, 0.96)],
		[1.0, Color(0.95, 0.22, 0.04, 0.0)],
	])

	_pm_canister_hiss = ParticleProcessMaterial.new()
	_pm_canister_hiss.direction = Vector3.UP
	_pm_canister_hiss.spread = 28.0
	_pm_canister_hiss.initial_velocity_min = 4.2
	_pm_canister_hiss.initial_velocity_max = 8.4
	_pm_canister_hiss.gravity = Vector3(0.0, 2.4, 0.0)
	_pm_canister_hiss.damping_min = 4.0
	_pm_canister_hiss.damping_max = 6.5
	_pm_canister_hiss.scale_min = 0.22
	_pm_canister_hiss.scale_max = 0.54
	_pm_canister_hiss.scale_curve = _make_curve([Vector2(0.0, 0.35), Vector2(0.35, 1.05), Vector2(1.0, 1.55)])
	_pm_canister_hiss.color_ramp = _make_gradient([
		[0.0, Color(1.0, 0.88, 0.72, 0.65)],
		[0.6, Color(0.96, 0.66, 0.42, 0.32)],
		[1.0, Color(0.90, 0.50, 0.30, 0.0)],
	])


# ---------------------------------------------------------------------------
# Pre-Allocated Fixed Pools Initialization (ZERO Runtime Allocations!)
# ---------------------------------------------------------------------------
func _init_all_pools() -> void:
	# 1. Explosion Slots (max 4 concurrent)
	for i in range(MAX_EXPLOSION_SLOTS):
		var dome := MeshInstance3D.new()
		dome.name = "PoolExpDome_%d" % i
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
		dome.visible = false
		add_child(dome)

		var ring := MeshInstance3D.new()
		ring.name = "PoolExpRing_%d" % i
		ring.mesh = _ring_torus_mesh
		var ring_mat := StandardMaterial3D.new()
		ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		ring_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		ring_mat.albedo_color = Color(0.42, 0.92, 1.0, 0.46)
		ring_mat.emission_enabled = true
		ring_mat.emission = Color(0.45, 0.90, 1.0)
		ring_mat.emission_energy_multiplier = 3.4
		ring.material_override = ring_mat
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ring.visible = false
		add_child(ring)

		var ring2 := MeshInstance3D.new()
		ring2.name = "PoolExpRingCross_%d" % i
		ring2.mesh = _ring_torus_mesh
		var ring2_mat := StandardMaterial3D.new()
		ring2_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		ring2_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		ring2_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		ring2_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ring2_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		ring2_mat.albedo_color = Color(1.0, 0.78, 0.30, 0.42)
		ring2_mat.emission_enabled = true
		ring2_mat.emission = Color(1.0, 0.76, 0.26)
		ring2_mat.emission_energy_multiplier = 3.2
		ring2.material_override = ring2_mat
		ring2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ring2.visible = false
		add_child(ring2)

		var rune := MeshInstance3D.new()
		rune.name = "PoolExpRune_%d" % i
		rune.mesh = _rune_quad_mesh
		var rune_mat := StandardMaterial3D.new()
		rune_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		rune_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		rune_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		rune_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		rune_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		rune_mat.albedo_texture = _arcane_ring_tex
		rune_mat.albedo_color = Color(0.95, 0.92, 1.0, 0.86)
		rune_mat.emission_enabled = true
		rune_mat.emission = Color(0.55, 0.92, 1.0)
		rune_mat.emission_energy_multiplier = 4.2
		rune.material_override = rune_mat
		rune.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		rune.visible = false
		add_child(rune)

		var p_fire := _create_pooled_particles("PoolExpFire_%d" % i, 34, 0.50, 0.92, _pm_fireball, _fire_quad_mesh, _mat_fireball)
		var p_smoke := _create_pooled_particles("PoolExpSmoke_%d" % i, 40, 2.5, 0.84, _pm_explosion_smoke, _smoke_quad_mesh, _mat_smoke)
		var p_sparks := _create_pooled_particles("PoolExpSparks_%d" % i, 84, 1.45, 0.95, _pm_explosion_sparks, _spark_particle_mesh, _mat_sparks)
		var p_motes := _create_pooled_particles("PoolExpArcaneMotes_%d" % i, 46, 1.50, 0.86, _pm_arcane_motes, _fire_quad_mesh, _mat_arcane_motes)
		var p_dust := _create_pooled_particles("PoolExpDust_%d" % i, 30, 1.85, 0.92, _pm_radial_dust, _smoke_quad_mesh, _mat_smoke)

		_explosion_pool.append({
			"dome": dome,
			"dome_mat": dome_mat,
			"ring": ring,
			"ring_mat": ring_mat,
			"ring2": ring2,
			"ring2_mat": ring2_mat,
			"rune": rune,
			"rune_mat": rune_mat,
			"fireball": p_fire,
			"smoke": p_smoke,
			"sparks": p_sparks,
			"arcane_motes": p_motes,
			"dust": p_dust,
			"active": false,
			"elapsed": 0.0,
			"duration": 0.34,
			"dome_start_scale": 0.24,
			"dome_end_scale": 2.8,
			"ring_start_scale": 0.30,
			"ring_end_scale": 3.5,
			"rune_end_scale": 4.8,
		})

	# 2. Impact Pools (strictly bounded, zero allocation)
	for i in range(MAX_IMPACT_MASONRY_SLOTS):
		_impact_masonry_pool.append({
			"dust": _create_pooled_particles("PoolImpDust_%d" % i, 8, 0.68, 0.90, _pm_impact_dust, _smoke_quad_mesh, _mat_dust_brick),
			"chips": _create_pooled_particles("PoolImpChip_%d" % i, 10, 0.80, 0.95, _pm_impact_chips, _chip_box_mesh, _mat_chip_brick),
		})
	for i in range(MAX_IMPACT_GLASS_SLOTS):
		_impact_glass_pool.append(_create_pooled_particles("PoolImpGlass_%d" % i, 28, 1.20, 0.96, _pm_glass, _glass_shard_mesh, _mat_glass))
	for i in range(MAX_IMPACT_METAL_SLOTS):
		_impact_metal_pool.append(_create_pooled_particles("PoolImpMetal_%d" % i, 16, 0.42, 0.96, _pm_metal, _spark_particle_mesh, _mat_metal_sparks))
	for i in range(MAX_IMPACT_WOOD_SLOTS):
		_impact_wood_pool.append(_create_pooled_particles("PoolImpWood_%d" % i, 14, 0.90, 0.95, _pm_wood, _splinter_mesh, _mat_wood))
	for i in range(MAX_IMPACT_FLESH_SLOTS):
		_impact_flesh_pool.append(_create_pooled_particles("PoolImpFlesh_%d" % i, 12, 0.32, 0.96, _pm_hit_sparks, _spark_particle_mesh, _mat_hit_sparks))
	for i in range(MAX_IMPACT_WATER_SLOTS):
		_impact_water_pool.append(_create_pooled_particles("PoolImpWater_%d" % i, 16, 0.75, 0.92, _pm_water, _smoke_quad_mesh, _mat_water))

	# 3. Breach Dust / Collapse Pool (max 6)
	for i in range(MAX_BREACH_SLOTS):
		_breach_pool.append({
			"dust": _create_pooled_particles("PoolBreachDust_%d" % i, 22, 1.85, 0.88, _pm_breach_dust, _smoke_quad_mesh, _mat_dust_brick),
			"chips": _create_pooled_particles("PoolBreachChips_%d" % i, 16, 0.95, 0.94, _pm_breach_chips, _chip_box_mesh, _mat_chip_brick),
		})

	# 3b. Massive Building Collapse Storm + Directional Sweep Pool (max 2)
	for i in range(MAX_COLLAPSE_SLOTS):
		_collapse_pool.append({
			"storm": _create_pooled_particles("PoolCollapseStorm_%d" % i, 52, 4.6, 0.72, _pm_collapse_storm, _smoke_quad_mesh, _mat_smoke),
			"surge": _create_pooled_particles("PoolCollapseSurge_%d" % i, 36, 3.2, 0.90, _pm_collapse_surge, _smoke_quad_mesh, _mat_smoke),
			"sweep": _create_pooled_particles("PoolCollapseSweep_%d" % i, 44, 3.8, 0.86, _pm_collapse_sweep, _smoke_quad_mesh, _mat_smoke),
			"rubble": _create_pooled_particles("PoolCollapseRubble_%d" % i, 40, 1.9, 0.85, _pm_collapse_rubble, _chip_box_mesh, _mat_chip_brick),
		})

	# 3c. Ground Crater Upward Clod Fountain Pool (max 4)
	for i in range(MAX_CRATER_SLOTS):
		_crater_pool.append({
			"clods": _create_pooled_particles("PoolCraterClods_%d" % i, 36, 1.55, 0.94, _pm_crater_clods, _chip_box_mesh, _mat_clod_granite),
			"dust": _create_pooled_particles("PoolCraterDust_%d" % i, 24, 2.1, 0.88, _pm_crater_dust, _smoke_quad_mesh, _mat_dust_concrete),
		})

	# 3d. Visceral Grapple Wrist CO2 & Piton Anchor Bite Pool (max 2)
	for i in range(MAX_GRAPPLE_VFX_SLOTS):
		_grapple_pool.append({
			"co2": _create_pooled_particles("PoolGrappleCO2_%d" % i, 16, 0.42, 0.94, _pm_grapple_co2, _smoke_quad_mesh, _mat_co2_puff),
			"anchor_sparks": _create_pooled_particles("PoolGrappleSparks_%d" % i, 36, 0.72, 0.96, _pm_grapple_anchor_sparks, _spark_particle_mesh, _mat_piton_sparks),
			"anchor_dust": _create_pooled_particles("PoolGrappleDust_%d" % i, 18, 1.15, 0.90, _pm_grapple_anchor_dust, _smoke_quad_mesh, _mat_dust_brick),
		})

	# 3e. Barrier Wall Crystallization Flash + Ring + Cyan Shards Pool (max 2)
	var wall_shell_shader := Shader.new()
	wall_shell_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

uniform vec3 glow_col : source_color = vec3(0.32, 0.94, 1.0);
uniform float fade_alpha : hint_range(0.0, 1.0) = 0.85;
uniform float progress : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 g = fract(UV * vec2(10.0, 8.0));
	float grid = clamp(step(g.x, 0.055) + step(0.945, g.x) + step(g.y, 0.055) + step(0.945, g.y), 0.0, 1.0);
	float edge = clamp(step(UV.x, 0.04) + step(0.96, UV.x) + step(UV.y, 0.05) + step(0.95, UV.y), 0.0, 1.0);
	float wave = 1.0 - smoothstep(0.0, 0.18, abs(UV.y - progress));
	float mask = clamp(edge * 0.95 + grid * 0.38 + wave * 0.85 + 0.08, 0.0, 1.0);
	ALBEDO = glow_col * (2.6 + wave * 2.2 + edge * 1.4);
	ALPHA = mask * fade_alpha * 0.65;
}
"""
	for i in range(MAX_WALL_DEPLOY_SLOTS):
		var shell := MeshInstance3D.new()
		shell.name = "PoolWallShell_%d" % i
		shell.mesh = _wall_flash_box_mesh
		var shell_mat := ShaderMaterial.new()
		shell_mat.shader = wall_shell_shader
		shell_mat.set_shader_parameter("fade_alpha", 0.9)
		shell_mat.set_shader_parameter("progress", 0.0)
		shell.material_override = shell_mat
		shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shell.visible = false
		add_child(shell)

		var w_ring := MeshInstance3D.new()
		w_ring.name = "PoolWallRing_%d" % i
		w_ring.mesh = _ring_torus_mesh
		var w_ring_mat := StandardMaterial3D.new()
		w_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		w_ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		w_ring_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		w_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		w_ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		w_ring_mat.albedo_color = Color(0.45, 0.95, 1.0, 0.52)
		w_ring_mat.emission_enabled = true
		w_ring_mat.emission = Color(0.42, 0.94, 1.0)
		w_ring_mat.emission_energy_multiplier = 3.6
		w_ring.material_override = w_ring_mat
		w_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		w_ring.visible = false
		add_child(w_ring)

		var w_shards := _create_pooled_particles("PoolWallShards_%d" % i, 44, 0.85, 0.94, _pm_wall_deploy_shards, _glass_shard_mesh, _mat_wall_shards)
		_wall_deploy_pool.append({
			"shell": shell,
			"shell_mat": shell_mat,
			"ring": w_ring,
			"ring_mat": w_ring_mat,
			"shards": w_shards,
			"active": false,
			"elapsed": 0.0,
			"duration": 0.42,
		})

	# 4. Tree Felled Pool (max 3)
	for i in range(MAX_TREE_SLOTS):
		_tree_pool.append({
			"splinters": _create_pooled_particles("PoolTreeSplint_%d" % i, 22, 1.05, 0.95, _pm_tree_splinters, _splinter_mesh, _mat_wood),
			"petals": _create_pooled_particles("PoolTreePetals_%d" % i, 76, 4.4, 0.78, _pm_tree_petals, _petal_mesh, _mat_sakura_petal),
		})

	# 5. Tracer Pool (max 16)
	for i in range(MAX_TRACER_SLOTS):
		var tr := MeshInstance3D.new()
		tr.name = "PoolTracer_%d" % i
		tr.mesh = _tracer_mesh
		var tr_mat := StandardMaterial3D.new()
		tr_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		tr_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		tr_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		tr_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		tr_mat.albedo_color = Color(1.0, 0.92, 0.56, 0.90)
		tr_mat.emission_enabled = true
		tr_mat.emission = Color(1.0, 0.92, 0.56)
		tr_mat.emission_energy_multiplier = 4.4
		tr.material_override = tr_mat
		tr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		tr.visible = false
		add_child(tr)
		_tracer_pool.append({
			"node": tr,
			"mat": tr_mat,
			"active": false,
			"elapsed": 0.0,
			"duration": 0.08,
			"start_pos": Vector3.ZERO,
			"end_pos": Vector3.ZERO,
		})

	# 6. Muzzle Flash Pool (max 6)
	for i in range(MAX_MUZZLE_SLOTS):
		var root := Node3D.new()
		root.name = "PoolMuzzle_%d" % i
		var m_mat := StandardMaterial3D.new()
		m_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		m_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		m_mat.albedo_texture = _soft_flash_tex
		m_mat.albedo_color = Color(1.0, 0.86, 0.48, 0.90)
		m_mat.emission_enabled = true
		m_mat.emission = Color(1.0, 0.86, 0.48)
		m_mat.emission_energy_multiplier = 4.0
		for idx in range(3):
			var q := MeshInstance3D.new()
			q.mesh = _muzzle_quad_mesh
			q.material_override = m_mat
			q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			q.rotation = Vector3(0.0, float(idx) * PI / 3.0, float(idx) * 0.7)
			root.add_child(q)
		root.visible = false
		add_child(root)
		_muzzle_pool.append({
			"node": root,
			"mat": m_mat,
			"active": false,
			"elapsed": 0.0,
			"duration": 0.055,
			"start_scale": 0.4,
			"end_scale": 0.9,
		})

	# 6b. Tactical Crouch-Slide Dust Trail Pool (max 4)
	for i in range(MAX_SLIDE_DUST_SLOTS):
		_slide_dust_pool.append(_create_pooled_particles("PoolSlideDust_%d" % i, 16, 0.68, 0.90, _pm_slide_dust, _smoke_quad_mesh, _mat_dust_concrete))

	# 6c. Rooftop Updraft Vent Rising Air Burst Pool (max 4)
	for i in range(MAX_UPDRAFT_BURST_SLOTS):
		var u_ring := MeshInstance3D.new()
		u_ring.name = "PoolUpdraftRing_%d" % i
		u_ring.mesh = _ring_torus_mesh
		var u_mat := StandardMaterial3D.new()
		u_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		u_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		u_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		u_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		u_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		u_mat.albedo_color = Color(0.45, 0.95, 1.0, 0.64)
		u_mat.emission_enabled = true
		u_mat.emission = Color(0.38, 0.92, 1.0)
		u_mat.emission_energy_multiplier = 3.2
		u_ring.material_override = u_mat
		u_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		u_ring.visible = false
		add_child(u_ring)

		var u_burst := _create_pooled_particles("PoolUpdraftBurst_%d" % i, 22, 0.72, 0.92, _pm_updraft_burst, _smoke_quad_mesh, _mat_updraft_mist)
		var u_motes := _create_pooled_particles("PoolUpdraftMotes_%d" % i, 20, 0.78, 0.88, _pm_updraft_motes, _fire_quad_mesh, _mat_arcane_motes)
		_updraft_pool.append({
			"ring": u_ring,
			"ring_mat": u_mat,
			"burst": u_burst,
			"motes": u_motes,
			"active": false,
			"elapsed": 0.0,
			"duration": 0.45,
			"base_pos": Vector3.ZERO,
		})

	# 6d. Quantum Supply Pod Beam Impact Pool (max 2)
	for i in range(MAX_SUPPLY_IMPACT_SLOTS):
		var s_ring := MeshInstance3D.new()
		s_ring.name = "PoolSupplyImpactRing_%d" % i
		s_ring.mesh = _ring_torus_mesh
		var s_ring_mat := StandardMaterial3D.new()
		s_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		s_ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		s_ring_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		s_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		s_ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		s_ring_mat.albedo_color = Color(1.0, 0.84, 0.36, 0.65)
		s_ring_mat.emission_enabled = true
		s_ring_mat.emission = Color(1.0, 0.82, 0.32)
		s_ring_mat.emission_energy_multiplier = 3.6
		s_ring.material_override = s_ring_mat
		s_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		s_ring.visible = false
		add_child(s_ring)

		var s_col := MeshInstance3D.new()
		s_col.name = "PoolSupplyImpactBeam_%d" % i
		s_col.mesh = _supply_beam_mesh
		var s_col_mat := StandardMaterial3D.new()
		s_col_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		s_col_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		s_col_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		s_col_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		s_col_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		s_col_mat.albedo_color = Color(0.45, 0.94, 1.0, 0.42)
		s_col_mat.emission_enabled = true
		s_col_mat.emission = Color(0.48, 0.92, 1.0)
		s_col_mat.emission_energy_multiplier = 2.8
		s_col.material_override = s_col_mat
		s_col.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		s_col.visible = false
		add_child(s_col)

		var s_sparks := _create_pooled_particles("PoolSupplySparks_%d" % i, 34, 0.95, 0.95, _pm_supply_impact_sparks, _spark_particle_mesh, _mat_metal_sparks)
		var s_dust := _create_pooled_particles("PoolSupplyDust_%d" % i, 24, 1.45, 0.92, _pm_radial_dust, _smoke_quad_mesh, _mat_dust_concrete)
		_supply_impact_pool.append({
			"ring": s_ring,
			"ring_mat": s_ring_mat,
			"column": s_col,
			"col_mat": s_col_mat,
			"sparks": s_sparks,
			"dust": s_dust,
			"active": false,
			"elapsed": 0.0,
			"duration": 0.48,
		})

	# 6e. Energy Canister Fuse Spark Pool (max 6)
	for i in range(MAX_CANISTER_SPARK_SLOTS):
		_canister_spark_pool.append({
			"sparks": _create_pooled_particles("PoolCanisterSparks_%d" % i, 20, 0.45, 0.94, _pm_canister_sparks, _spark_particle_mesh, _mat_sparks),
			"hiss": _create_pooled_particles("PoolCanisterHiss_%d" % i, 12, 0.40, 0.88, _pm_canister_hiss, _smoke_quad_mesh, _mat_co2_puff),
		})

	# 7. Dynamic OmniLight3D Pool (max 4 TOTAL across entire scene!)
	for i in range(MAX_OMNI_LIGHTS):
		var l := OmniLight3D.new()
		l.name = "PoolOmniLight_%d" % i
		l.shadow_enabled = false
		l.visible = false
		l.light_energy = 0.0
		add_child(l)
		_light_pool.append({
			"node": l,
			"active": false,
			"priority": 0,
			"elapsed": 0.0,
			"duration": 0.1,
			"start_energy": 5.0,
			"start_color": Color.WHITE,
			"end_color": Color(1.0, 0.4, 0.1),
		})

	# 8. Ring-Buffered Decal Pools (48 scorch + 48 bullet holes)
	for i in range(MAX_SCORCH_DECALS):
		var d := Decal.new()
		d.name = "ScorchDecal_%d" % i
		d.texture_albedo = _scorch_decal_tex
		d.albedo_mix = 0.90
		d.upper_fade = 0.35
		d.lower_fade = 0.35
		d.distance_fade_enabled = true
		d.distance_fade_begin = 85.0
		d.distance_fade_length = 22.0
		d.visible = false
		add_child(d)
		_scorch_pool.append(d)

	for i in range(MAX_BULLET_DECALS):
		var bd := Decal.new()
		bd.name = "BulletDecal_%d" % i
		bd.texture_albedo = _bullet_hole_tex
		bd.albedo_mix = 0.88
		bd.upper_fade = 0.25
		bd.lower_fade = 0.25
		bd.distance_fade_enabled = true
		bd.distance_fade_begin = 48.0
		bd.distance_fade_length = 14.0
		bd.visible = false
		add_child(bd)
		_bullet_pool.append(bd)


func _create_pooled_particles(
	node_name: String,
	amount_val: int,
	life_val: float,
	explosiveness_val: float,
	proc_mat: ParticleProcessMaterial,
	draw_mesh: Mesh,
	override_mat: Material
) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = node_name
	p.one_shot = true
	p.emitting = false
	p.amount = amount_val
	p.lifetime = life_val
	p.explosiveness = explosiveness_val
	p.process_material = proc_mat
	p.draw_pass_1 = draw_mesh
	p.material_override = override_mat
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-18.0, -10.0, -18.0), Vector3(36.0, 32.0, 36.0))
	add_child(p)
	return p


func _fire_gpu_particles(
	p: GPUParticles3D,
	world_pos: Vector3,
	basis_rot: Basis = Basis.IDENTITY,
	scale_vec: Vector3 = Vector3.ONE,
	mat_override: Material = null
) -> void:
	if p == null or not is_instance_valid(p):
		return
	if mat_override != null and p.material_override != mat_override:
		p.material_override = mat_override
	p.global_position = world_pos
	p.basis = basis_rot
	p.scale = scale_vec
	p.emitting = false
	p.restart()
	p.emitting = true


func _stop_all_pooled_effects() -> void:
	for slot in _explosion_pool:
		slot["active"] = false
		(slot["dome"] as Node3D).visible = false
		(slot["ring"] as Node3D).visible = false
		if slot.has("ring2"):
			(slot["ring2"] as Node3D).visible = false
		(slot["rune"] as Node3D).visible = false
		(slot["fireball"] as GPUParticles3D).emitting = false
		(slot["smoke"] as GPUParticles3D).emitting = false
		(slot["sparks"] as GPUParticles3D).emitting = false
		(slot["arcane_motes"] as GPUParticles3D).emitting = false
		(slot["dust"] as GPUParticles3D).emitting = false
	for slot in _wall_deploy_pool:
		slot["active"] = false
		(slot["shell"] as Node3D).visible = false
		(slot["ring"] as Node3D).visible = false
		(slot["shards"] as GPUParticles3D).emitting = false
	for slot in _collapse_pool:
		(slot["storm"] as GPUParticles3D).emitting = false
		(slot["surge"] as GPUParticles3D).emitting = false
		(slot["sweep"] as GPUParticles3D).emitting = false
		(slot["rubble"] as GPUParticles3D).emitting = false
	for slot in _crater_pool:
		(slot["clods"] as GPUParticles3D).emitting = false
		(slot["dust"] as GPUParticles3D).emitting = false
	for slot in _grapple_pool:
		(slot["co2"] as GPUParticles3D).emitting = false
		(slot["anchor_sparks"] as GPUParticles3D).emitting = false
		(slot["anchor_dust"] as GPUParticles3D).emitting = false
	for slot in _tracer_pool:
		slot["active"] = false
		(slot["node"] as Node3D).visible = false
	for slot in _muzzle_pool:
		slot["active"] = false
		(slot["node"] as Node3D).visible = false
	for sdp in _slide_dust_pool:
		sdp.emitting = false
	for slot in _updraft_pool:
		slot["active"] = false
		(slot["ring"] as Node3D).visible = false
		(slot["burst"] as GPUParticles3D).emitting = false
		(slot["motes"] as GPUParticles3D).emitting = false
	for slot in _supply_impact_pool:
		slot["active"] = false
		(slot["ring"] as Node3D).visible = false
		(slot["column"] as Node3D).visible = false
		(slot["sparks"] as GPUParticles3D).emitting = false
		(slot["dust"] as GPUParticles3D).emitting = false
	for slot in _canister_spark_pool:
		(slot["sparks"] as GPUParticles3D).emitting = false
		(slot["hiss"] as GPUParticles3D).emitting = false
	for slot in _light_pool:
		slot["active"] = false
		var l := slot["node"] as OmniLight3D
		l.visible = false
		l.light_energy = 0.0


# ---------------------------------------------------------------------------
# Event Handlers
# ---------------------------------------------------------------------------
func _on_explosion_requested(
	pos: Vector3,
	radius: float,
	_structural_damage: float,
	_impulse: float,
	_source: Variant,
	_weapon_id: String
) -> void:
	spawn_explosion(pos, Vector3.UP, radius)


func _on_bomb_detonated(pos: Vector3, normal: Vector3, radius: float, _shooter: Variant) -> void:
	var n := normal.normalized() if normal.length_squared() > 0.001 else Vector3.UP
	spawn_explosion(pos, n, radius)


func _on_impact_vfx_requested(pos: Vector3, normal: Vector3, surface_type: String, scale_val: float) -> void:
	var n := normal.normalized() if normal.length_squared() > 0.001 else Vector3.UP
	var surf_low := surface_type.strip_edges().to_lower()
	var is_hs_hint := surf_low.contains("head") or surf_low.contains("crit") or (surf_low == "flesh" and scale_val >= 0.88)
	spawn_impact(pos, n, surface_type, scale_val, false, is_hs_hint)


func _on_blocks_destroyed(_building_id: String, count: int, center: Vector3, material_type: String) -> void:
	spawn_breach_dust(center, count, material_type)


func _on_structural_collapse(_building_id: String, collapsed_count: int, center: Vector3) -> void:
	spawn_collapse_plume(center, collapsed_count)
	_trigger_distance_shake(center, clampf(0.28 + float(collapsed_count) * 0.012, 0.3, 0.72), 0.85, 55.0)


func _on_building_collapsed(_building_id: String, _wing_id: String, center: Vector3, intensity: float) -> void:
	spawn_building_collapse_vfx(center, intensity)


func _on_building_collapsed_directional(
	_building_id: String,
	_wing_id: String,
	center: Vector3,
	collapse_dir: Vector3,
	intensity: float
) -> void:
	spawn_directional_building_collapse_vfx(center, collapse_dir, intensity)


func _on_ground_crater_requested(center: Vector3, radius: float, depth: float, surface_type: String) -> void:
	spawn_ground_crater_vfx(center, radius, depth, surface_type)


func _on_tree_felled(tree_id: String, base_pos: Vector3, fall_dir: Vector3, _attacker: Variant) -> void:
	spawn_tree_felled_vfx(tree_id, base_pos, fall_dir)


func _on_weapon_fired(
	shooter: Variant,
	weapon_id: String,
	muzzle_pos: Vector3,
	hit_pos: Vector3,
	hit_normal: Vector3,
	hit_surface: String
) -> void:
	var is_player_shot := is_instance_valid(shooter) and shooter is Node and (shooter as Node).is_in_group("player")
	spawn_muzzle_and_tracer(weapon_id, muzzle_pos, hit_pos, is_player_shot)
	if hit_surface != "" and hit_pos != Vector3.ZERO and hit_pos.distance_squared_to(muzzle_pos) > 0.04:
		var n := hit_normal.normalized() if hit_normal.length_squared() > 0.001 else Vector3.UP
		spawn_impact(hit_pos, n, hit_surface, 1.28 if weapon_id == "sniper" else 1.0, is_player_shot)


func _on_bomb_launched(origin: Vector3, direction: Vector3, _shooter: Variant) -> void:
	var dir := direction.normalized() if direction.length_squared() > 0.001 else Vector3.FORWARD
	spawn_muzzle_flash(origin, dir, 1.15, Color(0.42, 0.90, 1.0), true)


func _on_grapple_fired(origin: Vector3, target: Vector3, attached: bool) -> void:
	var dir := (target - origin).normalized() if target.distance_squared_to(origin) > 0.01 else Vector3.FORWARD
	spawn_grapple_launch_vfx(origin, dir)
	if attached and target != Vector3.ZERO:
		# Surface normal points generally back toward launcher so sparks spray cleanly outward!
		spawn_grapple_anchor_vfx(target, -dir)


func _on_grapple_released() -> void:
	pass


func _on_barrier_wall_vfx_requested(center: Vector3, yaw: float, pitch: float) -> void:
	spawn_wall_deploy_vfx(center, yaw, pitch)


func _on_barrier_wall_deployed(_actor_id: String, _wall_id: String, center: Vector3, _grounded: bool) -> void:
	spawn_wall_deploy_vfx(center, 0.0, 0.0)


func _on_debris_crush_impact(
	_victim: Variant,
	_debris: Variant,
	damage: float,
	impact_pos: Vector3,
	_attacker: Variant
) -> void:
	spawn_breach_dust(impact_pos, 6, "concrete")
	_trigger_distance_shake(impact_pos, clampf(0.25 + damage * 0.006, 0.3, 0.78), 0.55, 32.0)


func _on_camera_shake_requested(intensity: float, duration: float, origin: Vector3) -> void:
	if origin == Vector3.ZERO:
		camera_shake.add_trauma(intensity, duration)
	else:
		_trigger_distance_shake(origin, intensity, duration, 48.0)


# ---------------------------------------------------------------------------
# 1. Pooled Surgical 3.8m Arcane-Kinetic Explosion VFX (MAX 4 Concurrent Slots)
# ---------------------------------------------------------------------------
func spawn_explosion(pos: Vector3, normal: Vector3 = Vector3.UP, radius: float = 3.8) -> void:
	if _explosion_pool.is_empty():
		return
	if _is_duplicate_event(_recent_explosions, pos, 1.0, 0.12):
		return

	var r := clampf(radius, 1.8, 16.0)
	var scale_ratio := clampf(r / 4.2, 0.55, 1.65)
	var n := normal.normalized() if normal.length_squared() > 0.001 else Vector3.UP
	var y_basis := _basis_y_aligned(n)
	var z_basis := _basis_z_aligned(n)

	var slot: Dictionary = _explosion_pool[_explosion_cursor]
	_explosion_cursor = (_explosion_cursor + 1) % _explosion_pool.size()

	# A. Pooled OmniLight3D flash (vivid arcane cyan-gold flash decaying cleanly over 0.32s)
	_trigger_pooled_light(
		pos + n * 0.5,
		20.0 * scale_ratio,
		r * 4.2,
		0.32,
		Color(0.84, 0.98, 1.0),
		Color(1.0, 0.54, 0.16),
		2
	)

	# B. Intense plasma dome + dual crossed arcane shock rings + expanding geometric rune sigil
	var dome := slot["dome"] as MeshInstance3D
	var dome_mat := slot["dome_mat"] as StandardMaterial3D
	dome.global_position = pos + n * 0.08
	dome.basis = z_basis
	dome.scale = Vector3.ONE * 0.24
	dome_mat.albedo_color = Color(1.0, 0.78, 0.32, 0.42)
	dome_mat.emission_energy_multiplier = 3.2
	dome.visible = true

	var ring := slot["ring"] as MeshInstance3D
	var ring_mat := slot["ring_mat"] as StandardMaterial3D
	ring.global_position = pos + n * 0.18
	ring.basis = y_basis
	ring.scale = Vector3(0.32, 0.20, 0.32)
	ring_mat.albedo_color = Color(0.42, 0.94, 1.0, 0.48)
	ring_mat.emission_energy_multiplier = 3.6
	ring.visible = true

	var ring2 := slot["ring2"] as MeshInstance3D
	var ring2_mat := slot["ring2_mat"] as StandardMaterial3D
	ring2.global_position = pos + n * 0.18
	ring2.basis = y_basis * Basis(Vector3.RIGHT, deg_to_rad(58.0)) * Basis(Vector3.UP, randf_range(0.0, TAU))
	ring2.scale = Vector3(0.28, 0.18, 0.28)
	ring2_mat.albedo_color = Color(1.0, 0.80, 0.32, 0.44)
	ring2_mat.emission_energy_multiplier = 3.4
	ring2.visible = true

	var rune := slot["rune"] as MeshInstance3D
	var rune_mat := slot["rune_mat"] as StandardMaterial3D
	rune.global_position = pos + n * 0.14
	rune.basis = z_basis
	rune.scale = Vector3.ONE * 0.42
	rune_mat.albedo_color = Color(0.95, 0.92, 1.0, 0.88)
	rune_mat.emission_energy_multiplier = 4.4
	rune.visible = true

	slot["active"] = true
	slot["elapsed"] = 0.0
	slot["duration"] = 0.36
	slot["dome_start_scale"] = 0.24
	slot["dome_end_scale"] = r * 0.72
	slot["ring_start_scale"] = 0.32
	slot["ring_end_scale"] = r * 0.98
	slot["rune_end_scale"] = r * 1.28

	# C. 5 Reusable GPUParticles3D layers (fireball, charcoal smoke, embers, arcane motes, radial dust)
	var sv := Vector3.ONE * scale_ratio
	_fire_gpu_particles(slot["fireball"] as GPUParticles3D, pos + n * 0.28, Basis.IDENTITY, sv)
	_fire_gpu_particles(slot["smoke"] as GPUParticles3D, pos + n * 0.32, Basis.IDENTITY, sv)
	_fire_gpu_particles(slot["sparks"] as GPUParticles3D, pos + n * 0.28, y_basis, sv)
	_fire_gpu_particles(slot["arcane_motes"] as GPUParticles3D, pos + n * 0.30, Basis.IDENTITY, sv)
	_fire_gpu_particles(slot["dust"] as GPUParticles3D, pos + n * 0.16, y_basis, sv)

	# D. Ring-buffered scorch decal matched cleanly to surgical 3.8m breach
	_place_scorch_decal(pos, n, r * 1.05)

	# E. Crisp tactical camera shake scaled for 3.8m radius
	_trigger_distance_shake(pos, clampf(0.42 * scale_ratio, 0.26, 0.82), 0.52, maxf(r * 7.5, 34.0))


# ---------------------------------------------------------------------------
# 2. Pooled Material-Specific Impact VFX (Rate-Limited <= 20/sec)
# ---------------------------------------------------------------------------
func spawn_impact(
	pos: Vector3,
	normal: Vector3,
	surface_type: String,
	scale_val: float = 1.0,
	high_priority: bool = false,
	is_headshot_hint: bool = false
) -> void:
	if _is_duplicate_event(_recent_impacts, pos, 0.28, 0.05):
		return
	if not high_priority and not _allow_rate_limited(_impact_timestamps, MAX_IMPACTS_PER_SEC):
		return

	var s := clampf(scale_val, 0.45, 2.0)
	var surf := surface_type.strip_edges().to_lower()
	var n := normal.normalized() if normal.length_squared() > 0.001 else Vector3.UP
	var y_basis := _basis_y_aligned(n)
	var sv := Vector3.ONE * s

	if surf.contains("glass") or surf.contains("window"):
		var gp := _impact_glass_pool[_impact_glass_cursor]
		_impact_glass_cursor = (_impact_glass_cursor + 1) % _impact_glass_pool.size()
		_fire_gpu_particles(gp, pos, y_basis, sv)
		if not _impact_flesh_pool.is_empty():
			var glp := _impact_flesh_pool[_impact_flesh_cursor]
			_impact_flesh_cursor = (_impact_flesh_cursor + 1) % _impact_flesh_pool.size()
			_fire_gpu_particles(glp, pos, y_basis, sv * 0.62, _mat_glass_glint_sparks)
	elif surf.contains("metal") or surf.contains("steel") or surf.contains("bronze"):
		var mp := _impact_metal_pool[_impact_metal_cursor]
		_impact_metal_cursor = (_impact_metal_cursor + 1) % _impact_metal_pool.size()
		_fire_gpu_particles(mp, pos + n * 0.03, y_basis, sv)
		_place_bullet_decal(pos, n, 0.16 * s)
	elif surf.contains("wood") or surf.contains("bark") or surf.contains("tree"):
		var wp := _impact_wood_pool[_impact_wood_cursor]
		_impact_wood_cursor = (_impact_wood_cursor + 1) % _impact_wood_pool.size()
		_fire_gpu_particles(wp, pos + n * 0.04, y_basis, sv)
		_place_bullet_decal(pos, n, 0.20 * s)
	elif surf.contains("flesh") or surf.contains("armor") or surf.contains("bot") or surf.contains("player") or surf.contains("head") or surf.contains("crit"):
		var is_headshot := is_headshot_hint or surf.contains("head") or surf.contains("crit")
		var fp := _impact_flesh_pool[_impact_flesh_cursor]
		_impact_flesh_cursor = (_impact_flesh_cursor + 1) % _impact_flesh_pool.size()
		var hit_mat := _mat_hit_head_sparks if is_headshot else _mat_hit_sparks
		_fire_gpu_particles(fp, pos, y_basis, sv, hit_mat)
		if is_headshot and not _impact_metal_pool.is_empty():
			var hsp := _impact_metal_pool[_impact_metal_cursor]
			_impact_metal_cursor = (_impact_metal_cursor + 1) % _impact_metal_pool.size()
			_fire_gpu_particles(hsp, pos, y_basis, sv * 0.56)
	elif surf.contains("water") or surf.contains("pond"):
		var wtp := _impact_water_pool[_impact_water_cursor]
		_impact_water_cursor = (_impact_water_cursor + 1) % _impact_water_pool.size()
		_fire_gpu_particles(wtp, pos + Vector3(0.0, 0.05, 0.0), Basis.IDENTITY, sv)
	else:
		var is_brick := surf.contains("brick") or surf.contains("terracotta")
		var is_plaster := surf.contains("plaster") or surf.contains("cream")
		var is_grass := surf.contains("grass") or surf.contains("lawn") or surf.contains("turf") or surf.contains("clod")
		var is_dirt := surf.contains("dirt") or surf.contains("soil")
		var is_asphalt := surf.contains("asphalt") or surf.contains("road")
		var d_mat := _mat_dust_brick if is_brick else (
			_mat_dust_plaster if is_plaster else (
				_mat_dust_grass if is_grass else (
					_mat_dust_dirt if is_dirt else (
						_mat_dust_asphalt if is_asphalt else _mat_dust_concrete
					)
				)
			)
		)
		var c_mat := _mat_chip_brick if is_brick else (
			_mat_chip_plaster if is_plaster else (
				_mat_clod_grass if is_grass else (
					_mat_clod_dirt if is_dirt else (
						_mat_clod_asphalt if is_asphalt else _mat_chip_concrete
					)
				)
			)
		)
		var slot: Dictionary = _impact_masonry_pool[_impact_masonry_cursor]
		_impact_masonry_cursor = (_impact_masonry_cursor + 1) % _impact_masonry_pool.size()
		_fire_gpu_particles(slot["dust"] as GPUParticles3D, pos + n * 0.06, y_basis, sv, d_mat)
		_fire_gpu_particles(slot["chips"] as GPUParticles3D, pos + n * 0.04, y_basis, sv, c_mat)
		if not is_dirt and not is_grass:
			_place_bullet_decal(pos, n, 0.24 * s)


# ---------------------------------------------------------------------------
# 3. Pooled Building Breach Dust & Collapse Plumes (MAX 6 Concurrent Slots)
# ---------------------------------------------------------------------------
func spawn_breach_dust(center: Vector3, count: int, material_type: String) -> void:
	if not _allow_rate_limited(_breach_timestamps, MAX_BREACH_PER_SEC):
		return
	var mat_key := material_type.strip_edges().to_lower()
	if mat_key.contains("glass"):
		var gp := _impact_glass_pool[_impact_glass_cursor]
		_impact_glass_cursor = (_impact_glass_cursor + 1) % _impact_glass_pool.size()
		_fire_gpu_particles(gp, center, Basis.IDENTITY, Vector3.ONE * 1.15)
		if not _impact_flesh_pool.is_empty():
			var glp := _impact_flesh_pool[_impact_flesh_cursor]
			_impact_flesh_cursor = (_impact_flesh_cursor + 1) % _impact_flesh_pool.size()
			_fire_gpu_particles(glp, center, Basis.IDENTITY, Vector3.ONE * 0.65, _mat_glass_glint_sparks)
		return

	var d_mat := _mat_dust_brick
	var c_mat := _mat_chip_brick
	if mat_key.contains("grass") or mat_key.contains("lawn") or mat_key.contains("turf") or mat_key.contains("clod"):
		d_mat = _mat_dust_grass
		c_mat = _mat_clod_grass
	elif mat_key.contains("asphalt") or mat_key.contains("road"):
		d_mat = _mat_dust_asphalt
		c_mat = _mat_clod_asphalt
	elif mat_key.contains("dirt") or mat_key.contains("soil"):
		d_mat = _mat_dust_dirt
		c_mat = _mat_clod_dirt
	elif mat_key.contains("plaster") or mat_key.contains("cream"):
		d_mat = _mat_dust_plaster
		c_mat = _mat_chip_plaster
	elif mat_key.contains("concrete") or mat_key.contains("granite") or mat_key.contains("stone") or mat_key.contains("terrazzo"):
		d_mat = _mat_dust_concrete
		c_mat = _mat_chip_concrete
	elif mat_key.contains("wood"):
		var wp := _impact_wood_pool[_impact_wood_cursor]
		_impact_wood_cursor = (_impact_wood_cursor + 1) % _impact_wood_pool.size()
		_fire_gpu_particles(wp, center, Basis.IDENTITY, Vector3.ONE * 1.25)
		d_mat = _mat_dust_brick

	var intensity := clampf(0.70 + float(count) * 0.06, 0.70, 1.75)
	var slot: Dictionary = _breach_pool[_breach_cursor]
	_breach_cursor = (_breach_cursor + 1) % _breach_pool.size()
	_fire_gpu_particles(slot["dust"] as GPUParticles3D, center, Basis.IDENTITY, Vector3.ONE * intensity, d_mat)
	if not mat_key.contains("wood"):
		_fire_gpu_particles(slot["chips"] as GPUParticles3D, center, Basis.IDENTITY, Vector3.ONE * (intensity * 0.9), c_mat)


## Pre-collapse structural stress dust plume & masonry grit shedding from elevated wing eaves (reuses _breach_pool!)
func spawn_wing_stress_plume(center: Vector3, footprint_y: float = 10.0) -> void:
	if _breach_pool.is_empty():
		return
	var eave_y := maxf(center.y + 1.5, footprint_y * 0.65)
	var eave_pos := Vector3(center.x, eave_y, center.z)
	var slot_a: Dictionary = _breach_pool[_breach_cursor]
	_breach_cursor = (_breach_cursor + 1) % _breach_pool.size()
	_fire_gpu_particles(slot_a["dust"] as GPUParticles3D, eave_pos, Basis.IDENTITY, Vector3.ONE * 1.45, _mat_dust_concrete)
	_fire_gpu_particles(slot_a["chips"] as GPUParticles3D, eave_pos + Vector3(0.0, 0.6, 0.0), Basis.IDENTITY, Vector3.ONE * 1.30, _mat_chip_brick)

	var slot_b: Dictionary = _breach_pool[_breach_cursor]
	_breach_cursor = (_breach_cursor + 1) % _breach_pool.size()
	var lower_pos := center + Vector3(0.0, 1.5, 0.0)
	_fire_gpu_particles(slot_b["dust"] as GPUParticles3D, lower_pos, Basis.IDENTITY, Vector3.ONE * 1.25, _mat_dust_brick)
	_fire_gpu_particles(slot_b["chips"] as GPUParticles3D, lower_pos, Basis.IDENTITY, Vector3.ONE * 1.15, _mat_chip_concrete)
	_trigger_distance_shake(center, 0.24, 0.55, 58.0)


func spawn_collapse_plume(center: Vector3, collapsed_count: int) -> void:
	var scale_f := clampf(1.0 + float(collapsed_count) * 0.03, 1.1, 2.0)
	var slot: Dictionary = _breach_pool[_breach_cursor]
	_breach_cursor = (_breach_cursor + 1) % _breach_pool.size()
	_fire_gpu_particles(slot["dust"] as GPUParticles3D, center, Basis.IDENTITY, Vector3.ONE * scale_f, _mat_dust_concrete)
	_fire_gpu_particles(slot["chips"] as GPUParticles3D, center + Vector3(0.0, 1.0, 0.0), Basis.IDENTITY, Vector3.ONE * scale_f, _mat_chip_brick)


## Massive whole-wing / building collapse rolling demolition dust storm + seismic shake (ZERO allocations!)
func spawn_building_collapse_vfx(center: Vector3, intensity: float = 1.0) -> void:
	if _collapse_pool.is_empty():
		return
	if _is_duplicate_event(_recent_collapses, center, 3.0, 0.18):
		return
	var s := clampf(intensity, 0.65, 2.0)
	var sv := Vector3.ONE * s
	var slot: Dictionary = _collapse_pool[_collapse_cursor]
	_collapse_cursor = (_collapse_cursor + 1) % _collapse_pool.size()
	var ground_center := Vector3(center.x, maxf(0.4, center.y * 0.35), center.z)
	_fire_gpu_particles(slot["storm"] as GPUParticles3D, center, Basis.IDENTITY, sv)
	_fire_gpu_particles(slot["surge"] as GPUParticles3D, ground_center, Basis.IDENTITY, sv)
	_fire_gpu_particles(slot["rubble"] as GPUParticles3D, center + Vector3(0.0, 1.5, 0.0), Basis.IDENTITY, sv, _mat_chip_brick)
	_place_scorch_decal(Vector3(center.x, 0.05, center.z), Vector3.UP, clampf(9.5 * s, 7.0, 18.0))
	_trigger_distance_shake(center, clampf(0.68 * s, 0.45, 1.0), 1.45, 90.0)


## Directional building collapse: sweeps massive rolling dust curtain & rubble ALONG collapse_dir!
func spawn_directional_building_collapse_vfx(
	center: Vector3,
	collapse_dir: Vector3,
	intensity: float = 1.0
) -> void:
	if _collapse_pool.is_empty():
		return
	if _is_duplicate_event(_recent_collapses, center, 3.0, 0.18):
		return
	var flat_dir := Vector3(collapse_dir.x, 0.0, collapse_dir.z)
	var dir := flat_dir.normalized() if flat_dir.length_squared() > 0.001 else Vector3.FORWARD
	var sweep_dir := (dir + Vector3(0.0, 0.18, 0.0)).normalized()
	var s := clampf(intensity, 0.65, 2.0)
	var sv := Vector3.ONE * s
	var slot: Dictionary = _collapse_pool[_collapse_cursor]
	_collapse_cursor = (_collapse_cursor + 1) % _collapse_pool.size()
	var shifted := center + dir * (2.6 * s)
	var ground_center := Vector3(shifted.x, maxf(0.45, center.y * 0.28), shifted.z)
	_fire_gpu_particles(slot["storm"] as GPUParticles3D, shifted, Basis.IDENTITY, sv)
	_fire_gpu_particles(slot["surge"] as GPUParticles3D, ground_center, Basis.IDENTITY, sv)
	_fire_gpu_particles(slot["sweep"] as GPUParticles3D, ground_center, _basis_y_aligned(sweep_dir), sv)
	_fire_gpu_particles(slot["rubble"] as GPUParticles3D, shifted + Vector3(0.0, 1.8, 0.0), _basis_y_aligned((dir + Vector3.UP * 0.5).normalized()), sv, _mat_chip_brick)
	_place_scorch_decal(Vector3(center.x + dir.x * 3.5, 0.05, center.z + dir.z * 3.5), Vector3.UP, clampf(10.5 * s, 7.5, 19.0))
	_trigger_distance_shake(center, clampf(0.72 * s, 0.48, 1.0), 1.55, 95.0)


## Ground crater upward asphalt/granite/dirt clod fountain + ejecta dust + crater scorch decal (ZERO allocations!)
func spawn_ground_crater_vfx(
	center: Vector3,
	radius: float = 4.0,
	depth: float = 0.8,
	surface_type: String = "granite"
) -> void:
	if _crater_pool.is_empty():
		return
	var surf := surface_type.strip_edges().to_lower()
	var c_mat := _mat_clod_granite
	var d_mat := _mat_dust_concrete
	var is_grass := surf.contains("grass") or surf.contains("lawn") or surf.contains("turf") or surf.contains("clod")
	if surf.contains("asphalt") or surf.contains("road"):
		c_mat = _mat_clod_asphalt
		d_mat = _mat_dust_asphalt
	elif is_grass:
		c_mat = _mat_clod_grass
		d_mat = _mat_dust_grass
	elif surf.contains("dirt") or surf.contains("soil"):
		c_mat = _mat_clod_dirt
		d_mat = _mat_dust_dirt

	var s := clampf(radius / 4.2 + depth * 0.15, 0.65, 1.85)
	var sv := Vector3.ONE * s
	var slot: Dictionary = _crater_pool[_crater_cursor]
	_crater_cursor = (_crater_cursor + 1) % _crater_pool.size()
	_fire_gpu_particles(slot["clods"] as GPUParticles3D, center + Vector3(0.0, 0.15, 0.0), Basis.IDENTITY, sv, c_mat)
	_fire_gpu_particles(slot["dust"] as GPUParticles3D, center + Vector3(0.0, 0.20, 0.0), Basis.IDENTITY, sv, d_mat)
	if not is_grass:
		_place_scorch_decal(center, Vector3.UP, clampf(radius * 1.45, 3.2, 12.0))
	_trigger_distance_shake(center, clampf(0.32 * s, 0.22, 0.68), 0.50, 38.0)


## Wrist CO2 compressed-air puff + subtle launch spark when firing grapple piton
func spawn_grapple_launch_vfx(origin: Vector3, forward_dir: Vector3) -> void:
	if _grapple_pool.is_empty():
		return
	var dir := forward_dir.normalized() if forward_dir.length_squared() > 0.001 else Vector3.FORWARD
	var slot: Dictionary = _grapple_pool[_grapple_cursor]
	_fire_gpu_particles(slot["co2"] as GPUParticles3D, origin + dir * 0.12, _basis_y_aligned(dir), Vector3.ONE)
	if not _impact_metal_pool.is_empty():
		var mp := _impact_metal_pool[_impact_metal_cursor]
		_impact_metal_cursor = (_impact_metal_cursor + 1) % _impact_metal_pool.size()
		_fire_gpu_particles(mp, origin + dir * 0.10, _basis_y_aligned(dir), Vector3.ONE * 0.55)


## Dense tungsten/steel spark shower + swirling masonry dust + piton-bite chip decal at grapple anchor
func spawn_grapple_anchor_vfx(anchor_pos: Vector3, normal: Vector3 = Vector3.UP) -> void:
	if _grapple_pool.is_empty():
		return
	var n := normal.normalized() if normal.length_squared() > 0.001 else Vector3.UP
	var y_basis := _basis_y_aligned(n)
	var slot: Dictionary = _grapple_pool[_grapple_cursor]
	_grapple_cursor = (_grapple_cursor + 1) % _grapple_pool.size()
	_fire_gpu_particles(slot["anchor_sparks"] as GPUParticles3D, anchor_pos + n * 0.05, y_basis, Vector3.ONE)
	_fire_gpu_particles(slot["anchor_dust"] as GPUParticles3D, anchor_pos + n * 0.08, y_basis, Vector3.ONE)
	_place_bullet_decal(anchor_pos, n, 0.44)
	_trigger_distance_shake(anchor_pos, 0.16, 0.22, 48.0)


## Pooled Barrier Wall Crystallization Surge (holo shell flash + expanding cyan ring + shards + OmniLight!)
func spawn_wall_deploy_vfx(center: Vector3, yaw: float = 0.0, pitch: float = 0.0) -> void:
	if _wall_deploy_pool.is_empty():
		return
	if _is_duplicate_event(_recent_wall_deploys, center, 0.8, 0.14):
		return
	var wall_basis := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	var slot: Dictionary = _wall_deploy_pool[_wall_deploy_cursor]
	_wall_deploy_cursor = (_wall_deploy_cursor + 1) % _wall_deploy_pool.size()

	var shell := slot["shell"] as MeshInstance3D
	var shell_mat := slot["shell_mat"] as ShaderMaterial
	shell.global_position = center
	shell.basis = wall_basis
	shell.scale = Vector3(0.88, 0.88, 0.88)
	shell_mat.set_shader_parameter("fade_alpha", 0.95)
	shell_mat.set_shader_parameter("progress", 0.0)
	shell.visible = true

	var w_ring := slot["ring"] as MeshInstance3D
	var w_ring_mat := slot["ring_mat"] as StandardMaterial3D
	w_ring.global_position = center
	w_ring.basis = wall_basis * Basis(Vector3.RIGHT, PI * 0.5)
	w_ring.scale = Vector3(0.45, 0.24, 0.45)
	w_ring_mat.albedo_color = Color(0.45, 0.96, 1.0, 0.56)
	w_ring_mat.emission_energy_multiplier = 3.8
	w_ring.visible = true

	slot["active"] = true
	slot["elapsed"] = 0.0
	slot["duration"] = 0.42

	_fire_gpu_particles(slot["shards"] as GPUParticles3D, center, wall_basis, Vector3.ONE)
	_trigger_pooled_light(
		center,
		11.5,
		10.0,
		0.28,
		Color(0.42, 0.96, 1.0),
		Color(0.18, 0.52, 1.0),
		2
	)


# ---------------------------------------------------------------------------
# 4. Pooled Tree Felled VFX (Wood Splinters + Sakura Petals / Green Leaves)
# ---------------------------------------------------------------------------
func spawn_tree_felled_vfx(tree_id: String, base_pos: Vector3, fall_dir: Vector3) -> void:
	if _tree_pool.is_empty():
		return
	var dir := fall_dir.normalized() if fall_dir.length_squared() > 0.001 else Vector3(1.0, 0.0, 0.0)
	var id_low := tree_id.to_lower()
	var is_sakura := (
		id_low.contains("sakura")
		or id_low.contains("cherry")
		or id_low.contains("jacaranda")
		or id_low.contains("樱")
		or (base_pos.z < -20.0 and absf(base_pos.x) < 42.0)
	)
	var slot: Dictionary = _tree_pool[_tree_cursor]
	_tree_cursor = (_tree_cursor + 1) % _tree_pool.size()
	_fire_gpu_particles(slot["splinters"] as GPUParticles3D, base_pos + Vector3(0.0, 1.1, 0.0), Basis.IDENTITY, Vector3.ONE)
	var petal_mat := _mat_sakura_petal if is_sakura else _mat_green_leaf
	_fire_gpu_particles(slot["petals"] as GPUParticles3D, base_pos + Vector3(0.0, 4.8, 0.0) + dir * 1.4, Basis.IDENTITY, Vector3.ONE, petal_mat)


# ---------------------------------------------------------------------------
# 5. Pooled Weapon Muzzle Flash & Bullet Tracer Beam (ZERO Allocations!)
# ---------------------------------------------------------------------------
func spawn_muzzle_and_tracer(
	weapon_id: String,
	muzzle_pos: Vector3,
	hit_pos: Vector3,
	is_player_shot: bool = false
) -> void:
	if muzzle_pos == Vector3.ZERO:
		return
	var dir := (hit_pos - muzzle_pos).normalized() if hit_pos != Vector3.ZERO and hit_pos.distance_squared_to(muzzle_pos) > 0.04 else Vector3.FORWARD
	var w_low := weapon_id.to_lower()
	var is_heavy := w_low.contains("sniper") or w_low.contains("shotgun")
	var flash_scale := 1.48 if is_heavy else 0.92
	var flash_col := Color(1.0, 0.92, 0.58) if w_low.contains("sniper") else Color(1.0, 0.86, 0.48)
	spawn_muzzle_flash(muzzle_pos, dir, flash_scale, flash_col, is_player_shot)
	if hit_pos != Vector3.ZERO and hit_pos.distance_to(muzzle_pos) > 0.5:
		spawn_bullet_tracer(muzzle_pos, hit_pos, is_heavy)


func spawn_muzzle_flash(
	muzzle_pos: Vector3,
	forward_dir: Vector3,
	scale_val: float = 1.0,
	tint: Color = Color(1.0, 0.84, 0.42),
	spawn_light: bool = true
) -> void:
	if _muzzle_pool.is_empty():
		return
	var slot: Dictionary = _muzzle_pool[_muzzle_cursor]
	_muzzle_cursor = (_muzzle_cursor + 1) % _muzzle_pool.size()
	var root := slot["node"] as Node3D
	var mat := slot["mat"] as StandardMaterial3D
	root.global_position = muzzle_pos + forward_dir * 0.08
	root.rotation = Vector3(0.0, randf_range(0.0, TAU), 0.0)
	root.scale = Vector3.ONE * (0.42 * scale_val)
	mat.albedo_color = Color(tint.r, tint.g, tint.b, 0.90)
	mat.emission = tint
	root.visible = true
	slot["active"] = true
	slot["elapsed"] = 0.0
	slot["duration"] = 0.055
	slot["start_scale"] = 0.42 * scale_val
	slot["end_scale"] = 0.92 * scale_val

	if spawn_light:
		_trigger_pooled_light(
			muzzle_pos + forward_dir * 0.25,
			4.6 * scale_val,
			6.0 * scale_val,
			0.055,
			tint,
			Color(1.0, 0.45, 0.12),
			1
		)


func spawn_bullet_tracer(start_pos: Vector3, end_pos: Vector3, is_heavy: bool = false) -> void:
	if _tracer_pool.is_empty():
		return
	var diff := end_pos - start_pos
	var total_len := diff.length()
	if total_len < 0.4:
		return
	var dir := diff / total_len
	var beam_len := clampf(total_len * (0.54 if is_heavy else 0.35), 2.2 if is_heavy else 1.2, 13.5 if is_heavy else 6.5)

	var slot: Dictionary = _tracer_pool[_tracer_cursor]
	_tracer_cursor = (_tracer_cursor + 1) % _tracer_pool.size()
	var mi := slot["node"] as MeshInstance3D
	var mat := slot["mat"] as StandardMaterial3D
	# Sniper supersonic vapor trail: crisp icy cyan-white core; tactical rifle: warm brass tracer
	var col := Color(0.76, 0.94, 1.0, 0.94) if is_heavy else Color(1.0, 0.90, 0.54, 0.88)
	mat.albedo_color = col
	mat.emission = Color(0.68, 0.92, 1.0) if is_heavy else Color(1.0, 0.90, 0.54)
	mat.emission_energy_multiplier = 5.2 if is_heavy else 4.2
	mi.basis = _basis_y_aligned(dir)
	mi.scale = Vector3(1.38 if is_heavy else 0.85, beam_len, 1.38 if is_heavy else 0.85)
	var sp := start_pos + dir * (beam_len * 0.5)
	mi.global_position = sp
	mi.visible = true

	slot["active"] = true
	slot["elapsed"] = 0.0
	slot["duration"] = clampf(total_len / (220.0 if is_heavy else 240.0), 0.085 if is_heavy else 0.045, 0.22 if is_heavy else 0.11)
	slot["start_pos"] = sp
	slot["end_pos"] = end_pos - dir * minf(beam_len * 0.35, total_len * 0.45)


# ---------------------------------------------------------------------------
# 6. Plan 2 Tactical Slide, Updraft Vent, Supply Pod & Canister Pooled VFX
# ---------------------------------------------------------------------------
func spawn_slide_dust(pos: Vector3, dir: Vector3) -> void:
	if _slide_dust_pool.is_empty():
		return
	var flat := Vector3(dir.x, 0.0, dir.z)
	var back_dir := (-flat.normalized() + Vector3(0.0, 0.45, 0.0)).normalized() if flat.length_squared() > 0.001 else Vector3.UP
	var sdp := _slide_dust_pool[_slide_dust_cursor]
	_slide_dust_cursor = (_slide_dust_cursor + 1) % _slide_dust_pool.size()
	_fire_gpu_particles(sdp, pos + Vector3(0.0, 0.12, 0.0), _basis_y_aligned(back_dir), Vector3.ONE)


func spawn_updraft_burst(pos: Vector3) -> void:
	if _updraft_pool.is_empty():
		return
	var slot: Dictionary = _updraft_pool[_updraft_cursor]
	_updraft_cursor = (_updraft_cursor + 1) % _updraft_pool.size()

	var u_ring := slot["ring"] as MeshInstance3D
	var u_mat := slot["ring_mat"] as StandardMaterial3D
	u_ring.global_position = pos + Vector3(0.0, 0.25, 0.0)
	u_ring.basis = Basis.IDENTITY
	u_ring.scale = Vector3(0.55, 0.22, 0.55)
	u_mat.albedo_color = Color(0.45, 0.95, 1.0, 0.64)
	u_mat.emission_energy_multiplier = 3.2
	u_ring.visible = true

	slot["active"] = true
	slot["elapsed"] = 0.0
	slot["duration"] = 0.45
	slot["base_pos"] = pos

	_fire_gpu_particles(slot["burst"] as GPUParticles3D, pos + Vector3(0.0, 0.20, 0.0), Basis.IDENTITY, Vector3.ONE)
	_fire_gpu_particles(slot["motes"] as GPUParticles3D, pos + Vector3(0.0, 0.30, 0.0), Basis.IDENTITY, Vector3.ONE)
	_trigger_pooled_light(
		pos + Vector3(0.0, 1.2, 0.0),
		7.5,
		9.5,
		0.32,
		Color(0.42, 0.95, 1.0),
		Color(0.18, 0.62, 1.0),
		1
	)


func spawn_supply_beam_impact(pos: Vector3) -> void:
	if _supply_impact_pool.is_empty():
		return
	var slot: Dictionary = _supply_impact_pool[_supply_impact_cursor]
	_supply_impact_cursor = (_supply_impact_cursor + 1) % _supply_impact_pool.size()

	var s_ring := slot["ring"] as MeshInstance3D
	var s_ring_mat := slot["ring_mat"] as StandardMaterial3D
	s_ring.global_position = pos + Vector3(0.0, 0.16, 0.0)
	s_ring.basis = Basis.IDENTITY
	s_ring.scale = Vector3(0.45, 0.22, 0.45)
	s_ring_mat.albedo_color = Color(1.0, 0.84, 0.36, 0.65)
	s_ring_mat.emission_energy_multiplier = 3.6
	s_ring.visible = true

	var s_col := slot["column"] as MeshInstance3D
	var s_col_mat := slot["col_mat"] as StandardMaterial3D
	s_col.global_position = pos + Vector3(0.0, 7.0, 0.0)
	s_col.basis = Basis.IDENTITY
	s_col.scale = Vector3(1.15, 1.0, 1.15)
	s_col_mat.albedo_color = Color(0.45, 0.94, 1.0, 0.44)
	s_col_mat.emission_energy_multiplier = 2.8
	s_col.visible = true

	slot["active"] = true
	slot["elapsed"] = 0.0
	slot["duration"] = 0.48

	_fire_gpu_particles(slot["sparks"] as GPUParticles3D, pos + Vector3(0.0, 0.32, 0.0), Basis.IDENTITY, Vector3.ONE)
	_fire_gpu_particles(slot["dust"] as GPUParticles3D, pos + Vector3(0.0, 0.16, 0.0), Basis.IDENTITY, Vector3.ONE)
	_trigger_pooled_light(
		pos + Vector3(0.0, 1.4, 0.0),
		14.0,
		15.0,
		0.40,
		Color(1.0, 0.86, 0.42),
		Color(0.38, 0.90, 1.0),
		2
	)
	_trigger_distance_shake(pos, 0.22, 0.28, 36.0)


func spawn_canister_spark(pos: Vector3) -> void:
	if _canister_spark_pool.is_empty():
		return
	var slot: Dictionary = _canister_spark_pool[_canister_spark_cursor]
	_canister_spark_cursor = (_canister_spark_cursor + 1) % _canister_spark_pool.size()
	var jet_dir := Vector3(randf_range(-0.28, 0.28), 1.0, randf_range(-0.28, 0.28)).normalized()
	var y_basis := _basis_y_aligned(jet_dir)
	_fire_gpu_particles(slot["sparks"] as GPUParticles3D, pos, y_basis, Vector3.ONE)
	_fire_gpu_particles(slot["hiss"] as GPUParticles3D, pos, y_basis, Vector3.ONE)
	_trigger_pooled_light(
		pos + Vector3(0.0, 0.25, 0.0),
		4.2,
		5.5,
		0.18,
		Color(1.0, 0.72, 0.26),
		Color(1.0, 0.28, 0.06),
		1
	)


# ---------------------------------------------------------------------------
# Pooled OmniLight3D, Decals & Per-Frame Pool Animation Updater
# ---------------------------------------------------------------------------
func _trigger_pooled_light(
	pos: Vector3,
	energy: float,
	omni_r: float,
	dur: float,
	start_col: Color,
	end_col: Color,
	priority: int
) -> void:
	if _light_pool.is_empty():
		return
	if priority <= 1 and not _allow_secondary_lights:
		return
	var light_cap := mini(_max_active_lights, _light_pool.size())
	if light_cap <= 0:
		return
	var chosen_idx := -1
	# Prefer inactive slot first
	for i in range(light_cap):
		if not bool(_light_pool[i]["active"]):
			chosen_idx = i
			break
	# Otherwise steal lowest-priority or round-robin slot (never let muzzle steal explosion!)
	if chosen_idx == -1:
		for i in range(light_cap):
			var idx := (_light_cursor + i) % light_cap
			if int(_light_pool[idx]["priority"]) <= priority:
				chosen_idx = idx
				break
	if chosen_idx == -1:
		return
	_light_cursor = (chosen_idx + 1) % light_cap
	var slot: Dictionary = _light_pool[chosen_idx]
	var l := slot["node"] as OmniLight3D
	l.global_position = pos
	l.light_color = start_col
	l.light_energy = energy
	l.omni_range = omni_r
	l.omni_attenuation = 1.6
	l.visible = true
	slot["active"] = true
	slot["priority"] = priority
	slot["elapsed"] = 0.0
	slot["duration"] = maxf(0.02, dur)
	slot["start_energy"] = energy
	slot["start_color"] = start_col
	slot["end_color"] = end_col


func _place_scorch_decal(pos: Vector3, normal: Vector3, diameter: float) -> void:
	var budget := mini(_active_scorch_budget, _scorch_pool.size())
	if budget <= 0:
		return
	var idx := _scorch_cursor % budget
	_scorch_cursor = (idx + 1) % budget
	var decal := _scorch_pool[idx]
	decal.global_position = pos + normal * 0.05
	decal.basis = _basis_y_aligned(normal)
	decal.rotate_object_local(Vector3.UP, randf_range(0.0, TAU))
	decal.size = Vector3(diameter, 2.2, diameter)
	decal.visible = true


func _place_bullet_decal(pos: Vector3, normal: Vector3, diameter: float = 0.24) -> void:
	var budget := mini(_active_bullet_budget, _bullet_pool.size())
	if budget <= 0:
		return
	var idx := _bullet_cursor % budget
	_bullet_cursor = (idx + 1) % budget
	var decal := _bullet_pool[idx]
	decal.global_position = pos + normal * 0.02
	decal.basis = _basis_y_aligned(normal)
	decal.rotate_object_local(Vector3.UP, randf_range(0.0, TAU))
	decal.size = Vector3(diameter, 0.45, diameter)
	decal.visible = true


func _update_pooled_animations(delta: float) -> void:
	# 1. Explosion domes, arcane shock rings & expanding rune sigils
	for slot in _explosion_pool:
		if not bool(slot["active"]):
			continue
		slot["elapsed"] = float(slot["elapsed"]) + delta
		var t := clampf(float(slot["elapsed"]) / float(slot["duration"]), 0.0, 1.0)
		var dome := slot["dome"] as Node3D
		var dome_mat := slot["dome_mat"] as StandardMaterial3D
		var ring := slot["ring"] as Node3D
		var ring_mat := slot["ring_mat"] as StandardMaterial3D
		var ring2 := slot["ring2"] as Node3D
		var ring2_mat := slot["ring2_mat"] as StandardMaterial3D
		var rune := slot["rune"] as Node3D
		var rune_mat := slot["rune_mat"] as StandardMaterial3D
		if t >= 1.0:
			slot["active"] = false
			dome.visible = false
			ring.visible = false
			ring2.visible = false
			rune.visible = false
		else:
			var t_fast := clampf(t / 0.65, 0.0, 1.0)
			if t_fast >= 1.0:
				dome.visible = false
			else:
				var s_ease := 1.0 - pow(1.0 - t_fast, 3.0)
				var sc := lerpf(float(slot["dome_start_scale"]), float(slot["dome_end_scale"]), s_ease)
				dome.scale = Vector3(sc, sc, sc * 0.85)
				dome_mat.albedo_color.a = clampf(pow(1.0 - t_fast, 1.65) * 0.42, 0.0, 0.45)
				dome_mat.emission_energy_multiplier = 3.2 * pow(1.0 - t_fast, 1.85)

			var r_ease := 1.0 - pow(1.0 - t, 2.5)
			var r_sc := lerpf(float(slot["ring_start_scale"]), float(slot["ring_end_scale"]), r_ease)
			ring.scale = Vector3(r_sc, 0.18 * (1.0 - t * 0.55), r_sc)
			ring_mat.albedo_color.a = clampf(pow(1.0 - t, 1.55) * 0.48, 0.0, 0.50)
			ring_mat.emission_energy_multiplier = 3.6 * pow(1.0 - t, 1.65)

			var r2_sc := lerpf(float(slot["ring_start_scale"]) * 0.85, float(slot["ring_end_scale"]) * 1.12, r_ease)
			ring2.scale = Vector3(r2_sc, 0.16 * (1.0 - t * 0.55), r2_sc)
			ring2_mat.albedo_color.a = clampf(pow(1.0 - t, 1.6) * 0.44, 0.0, 0.46)
			ring2_mat.emission_energy_multiplier = 3.4 * pow(1.0 - t, 1.7)

			var rune_sc := lerpf(0.42, float(slot.get("rune_end_scale", 4.6)), 1.0 - pow(1.0 - t, 2.3))
			rune.scale = Vector3.ONE * rune_sc
			rune.rotate_object_local(Vector3.BACK, delta * 3.4)
			rune_mat.albedo_color.a = clampf(pow(1.0 - t, 1.35) * 0.88, 0.0, 0.90)
			rune_mat.emission_energy_multiplier = 4.4 * pow(1.0 - t, 1.5)

	# 1b. Barrier wall crystallization surges
	for slot in _wall_deploy_pool:
		if not bool(slot["active"]):
			continue
		slot["elapsed"] = float(slot["elapsed"]) + delta
		var t := clampf(float(slot["elapsed"]) / float(slot["duration"]), 0.0, 1.0)
		var shell := slot["shell"] as Node3D
		var shell_mat := slot["shell_mat"] as ShaderMaterial
		var w_ring := slot["ring"] as Node3D
		var w_ring_mat := slot["ring_mat"] as StandardMaterial3D
		if t >= 1.0:
			slot["active"] = false
			shell.visible = false
			w_ring.visible = false
		else:
			var ease_out := 1.0 - pow(1.0 - t, 2.6)
			var s_sc := lerpf(0.88, 1.08, ease_out)
			shell.scale = Vector3(s_sc, s_sc, lerpf(0.90, 1.18, ease_out))
			shell_mat.set_shader_parameter("fade_alpha", clampf(pow(1.0 - t, 1.45), 0.0, 1.0))
			shell_mat.set_shader_parameter("progress", ease_out)

			var wr_sc := lerpf(0.45, 3.25, ease_out)
			w_ring.scale = Vector3(wr_sc, 0.22 * (1.0 - t * 0.5), wr_sc)
			w_ring_mat.albedo_color.a = clampf(pow(1.0 - t, 1.5) * 0.56, 0.0, 0.58)
			w_ring_mat.emission_energy_multiplier = 3.8 * pow(1.0 - t, 1.65)

	# 2. Dynamic OmniLight3Ds
	for slot in _light_pool:
		if not bool(slot["active"]):
			continue
		slot["elapsed"] = float(slot["elapsed"]) + delta
		var t := clampf(float(slot["elapsed"]) / float(slot["duration"]), 0.0, 1.0)
		var l := slot["node"] as OmniLight3D
		if t >= 1.0:
			slot["active"] = false
			slot["priority"] = 0
			l.light_energy = 0.0
			l.visible = false
		else:
			l.light_energy = float(slot["start_energy"]) * pow(1.0 - t, 2.2)
			l.light_color = (slot["start_color"] as Color).lerp(slot["end_color"] as Color, minf(t * 1.6, 1.0))

	# 3. Muzzle flashes
	for slot in _muzzle_pool:
		if not bool(slot["active"]):
			continue
		slot["elapsed"] = float(slot["elapsed"]) + delta
		var t := clampf(float(slot["elapsed"]) / float(slot["duration"]), 0.0, 1.0)
		var m_node := slot["node"] as Node3D
		var m_mat := slot["mat"] as StandardMaterial3D
		if t >= 1.0:
			slot["active"] = false
			m_node.visible = false
		else:
			var sc := lerpf(float(slot["start_scale"]), float(slot["end_scale"]), t)
			m_node.scale = Vector3.ONE * sc
			m_mat.albedo_color.a = (1.0 - t) * 0.90

	# 4. Bullet tracers
	for slot in _tracer_pool:
		if not bool(slot["active"]):
			continue
		slot["elapsed"] = float(slot["elapsed"]) + delta
		var t := clampf(float(slot["elapsed"]) / float(slot["duration"]), 0.0, 1.0)
		var tr := slot["node"] as Node3D
		var tr_mat := slot["mat"] as StandardMaterial3D
		if t >= 1.0:
			slot["active"] = false
			tr.visible = false
		else:
			tr.global_position = (slot["start_pos"] as Vector3).lerp(slot["end_pos"] as Vector3, t)
			tr_mat.albedo_color.a = clampf(1.0 - pow(t, 2.0), 0.0, 1.0)

	# 5. Updraft burst rising cyan air rings
	for slot in _updraft_pool:
		if not bool(slot["active"]):
			continue
		slot["elapsed"] = float(slot["elapsed"]) + delta
		var t := clampf(float(slot["elapsed"]) / float(slot["duration"]), 0.0, 1.0)
		var u_ring := slot["ring"] as Node3D
		var u_mat := slot["ring_mat"] as StandardMaterial3D
		if t >= 1.0:
			slot["active"] = false
			u_ring.visible = false
		else:
			var ease_u := 1.0 - pow(1.0 - t, 2.2)
			var base_p: Vector3 = slot["base_pos"] as Vector3
			u_ring.global_position = base_p + Vector3(0.0, lerpf(0.25, 4.4, ease_u), 0.0)
			var sc := lerpf(0.55, 2.15, ease_u)
			u_ring.scale = Vector3(sc, 0.22 * (1.0 - t * 0.5), sc)
			u_mat.albedo_color.a = clampf(pow(1.0 - t, 1.35) * 0.64, 0.0, 0.68)
			u_mat.emission_energy_multiplier = 3.2 * pow(1.0 - t, 1.45)

	# 6. Supply beam impact shock ring & orbital column flash
	for slot in _supply_impact_pool:
		if not bool(slot["active"]):
			continue
		slot["elapsed"] = float(slot["elapsed"]) + delta
		var t := clampf(float(slot["elapsed"]) / float(slot["duration"]), 0.0, 1.0)
		var s_ring := slot["ring"] as Node3D
		var s_ring_mat := slot["ring_mat"] as StandardMaterial3D
		var s_col := slot["column"] as Node3D
		var s_col_mat := slot["col_mat"] as StandardMaterial3D
		if t >= 1.0:
			slot["active"] = false
			s_ring.visible = false
			s_col.visible = false
		else:
			var ease_s := 1.0 - pow(1.0 - t, 2.4)
			var r_sc := lerpf(0.45, 4.6, ease_s)
			s_ring.scale = Vector3(r_sc, 0.22 * (1.0 - t * 0.55), r_sc)
			s_ring_mat.albedo_color.a = clampf(pow(1.0 - t, 1.45) * 0.65, 0.0, 0.68)
			s_ring_mat.emission_energy_multiplier = 3.6 * pow(1.0 - t, 1.55)
			var col_w := lerpf(1.15, 0.12, ease_s)
			s_col.scale = Vector3(col_w, 1.0, col_w)
			s_col_mat.albedo_color.a = clampf(pow(1.0 - t, 1.65) * 0.44, 0.0, 0.48)
			s_col_mat.emission_energy_multiplier = 2.8 * pow(1.0 - t, 1.75)


# ---------------------------------------------------------------------------
# Procedural Soft Textures, Rate Limiting & Math Helpers
# ---------------------------------------------------------------------------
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
			var fbm := n.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			var warp_r := r / (0.76 + fbm * 0.28)
			var base_falloff := clampf(1.0 - smoothstep(0.12, 0.94, warp_r), 0.0, 1.0)
			var outer_guard := clampf(1.0 - smoothstep(0.76, 0.96, r), 0.0, 1.0)
			var density := pow(base_falloff, 1.55 if is_fire else 1.75) * outer_guard
			var alpha := clampf(density * (0.92 if is_fire else 0.82), 0.0, 1.0)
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


func _build_arcane_ring_texture(size: int) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var half := float(size) * 0.5
	for y in range(size):
		for x in range(size):
			var dx := (float(x) - half + 0.5) / half
			var dy := (float(y) - half + 0.5) / half
			var r := sqrt(dx * dx + dy * dy)
			if r >= 0.96:
				img.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
				continue
			var ang := atan2(dy, dx)
			var ring_outer := exp(-pow((r - 0.82) / 0.036, 2.0))
			var ring_inner := exp(-pow((r - 0.58) / 0.028, 2.0))
			# Inscribed geometric octagram (two rotated diamonds)
			var d1 := absf(dx) + absf(dy)
			var rx := (dx - dy) * 0.70710678
			var ry := (dx + dy) * 0.70710678
			var d2 := absf(rx) + absf(ry)
			var geom := maxf(exp(-pow((d1 - 0.80) / 0.032, 2.0)), exp(-pow((d2 - 0.80) / 0.032, 2.0)))
			# Subtle radial rune ticks between rings
			var ticks := 0.0
			if r > 0.60 and r < 0.80:
				ticks = pow(maxf(0.0, cos(ang * 12.0)), 14.0) * 0.75
			var intensity := clampf(ring_outer * 1.0 + ring_inner * 0.78 + geom * 0.68 + ticks, 0.0, 1.0)
			var guard := clampf(1.0 - smoothstep(0.86, 0.96, r), 0.0, 1.0)
			var a := clampf(intensity * guard, 0.0, 1.0)
			# Golden inner core -> arcane cyan outer ring -> violet geometric highlights
			var c_col := Color(0.32, 0.90, 1.0).lerp(Color(1.0, 0.78, 0.28), clampf(ring_inner + geom * 0.5, 0.0, 1.0))
			c_col = c_col.lerp(Color(0.72, 0.50, 1.0), ticks * 0.6)
			img.set_pixel(x, y, Color(c_col.r, c_col.g, c_col.b, a))
	return ImageTexture.create_from_image(img)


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


func _trigger_distance_shake(origin: Vector3, max_intensity: float, duration: float, max_range: float) -> void:
	var vp := get_viewport()
	if vp == null:
		return
	var cam := vp.get_camera_3d()
	if cam == null or not is_instance_valid(cam):
		return
	var dist := cam.global_position.distance_to(origin)
	if dist < max_range:
		var atten := pow(1.0 - dist / max_range, 1.35)
		camera_shake.add_trauma(max_intensity * atten, duration)


func _allow_rate_limited(bucket: Array[float], max_per_sec: int) -> bool:
	var now := Time.get_ticks_msec() * 0.001
	while not bucket.is_empty() and now - bucket[0] > 1.0:
		bucket.pop_front()
	if bucket.size() >= max_per_sec:
		return false
	bucket.append(now)
	return true


func _is_duplicate_event(cache: Array[Dictionary], pos: Vector3, dist_thresh: float, time_thresh: float) -> bool:
	var now := Time.get_ticks_msec() * 0.001
	var sq := dist_thresh * dist_thresh
	for entry in cache:
		if now - float(entry["t"]) <= time_thresh and (entry["p"] as Vector3).distance_squared_to(pos) <= sq:
			return true
	cache.append({"p": pos, "t": now})
	if cache.size() > 32:
		cache.pop_front()
	return false


func _prune_dedup_caches() -> void:
	var now := Time.get_ticks_msec() * 0.001
	while not _recent_explosions.is_empty() and now - float(_recent_explosions[0]["t"]) > 0.35:
		_recent_explosions.pop_front()
	while not _recent_collapses.is_empty() and now - float(_recent_collapses[0]["t"]) > 0.45:
		_recent_collapses.pop_front()
	while not _recent_impacts.is_empty() and now - float(_recent_impacts[0]["t"]) > 0.25:
		_recent_impacts.pop_front()
	while not _recent_wall_deploys.is_empty() and now - float(_recent_wall_deploys[0]["t"]) > 0.30:
		_recent_wall_deploys.pop_front()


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
	for s: Array in stops:
		grad.add_point(float(s[0]), s[1] as Color)
	var tex := GradientTexture1D.new()
	tex.gradient = grad
	return tex

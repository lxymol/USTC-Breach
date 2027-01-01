class_name RemotePlayer
extends CharacterBody3D
## High-Craft Remote Human Player Rig & Network Interpolator for Listen-Server Multiplayer.
## Reuses real rigged Soldier.glb with shared team PBR materials, real PBR Rifle / Semi-Shotgun
## + 2-Bone Arm IK, 3rd-Person Arcane Magic Aura (Q skill state), 3D Braided Steel Grapple Cable,
## floating CJK Nickname + 3D HP Bar, and Jolt Body (LAYER_BOT) + Headshot (LAYER_BOT_HEAD) hitboxes.
## Host remains 100% authoritative for HP/kills: take_damage() forwards cleanly to NetworkManager.request_damage().

const _GameConfig := preload("res://scripts/core/game_config.gd")
const _WeaponMeshFactory := preload("res://scripts/player/weapon_mesh_factory.gd")
const _AssetLibraryScript := preload("res://scripts/core/asset_library.gd")
const _PlayerProfileScript := preload("res://scripts/core/player_profile.gd")

# Shared Network State Flag Bitmask (synced 30Hz by PlayerController.send_local_player_state)
const FLAG_GROUNDED: int = 1
const FLAG_SPRINTING: int = 2
const FLAG_CROUCHING: int = 4
const FLAG_ADS: int = 8
const FLAG_SKILL_ACTIVE: int = 16
const FLAG_ALIVE: int = 32
const FLAG_FIRING: int = 64

const SOLDIER_SCALE: float = 0.96
const STAND_HEIGHT: float = 1.75
const CROUCH_HEIGHT: float = 1.15
const SNAP_DISTANCE: float = 8.0
const SNAP_DISTANCE_SQ: float = SNAP_DISTANCE * SNAP_DISTANCE
const MAX_SNAPSHOT_BUFFER: int = 4
const RENDER_DELAY_MIN_MS: float = 45.0
const RENDER_DELAY_RELAY_MIN_MS: float = 68.0
const RENDER_DELAY_MAX_MS: float = 85.0
const RELAY_INTERVAL_THRESHOLD_MS: float = 50.0
const MAX_EXTRAPOLATION_MS: float = 140.0
const MAX_EXTRAP_SPEED: float = 16.0
const MAX_EXTRAP_GRAPPLE_SPEED: float = 30.0
const INTERP_POS_SPEED: float = 22.0
const INTERP_ROT_SPEED: float = 20.0
const BLEND_TIME: float = 0.15
const OVERHEAD_VISIBLE_DIST: float = 42.0
const OVERHEAD_DAMAGED_DIST: float = 70.0
const IK_MAX_DIST_SQ: float = 65.0 * 65.0
const IK_HALF_RATE_DIST_SQ: float = 22.0 * 22.0

# Static shared caches across all RemotePlayer instances (zero per-player VRAM/shader churn!)
static var _shared_team_mats: Dictionary = {}
static var _shared_loop_lib: AnimationLibrary = null
static var _shared_hit_overlay_mat: ShaderMaterial = null
static var _shared_flash_mesh: SphereMesh = null
static var _shared_flash_mat: StandardMaterial3D = null
static var _shared_cable_mesh: CylinderMesh = null
static var _shared_cable_mat: ShaderMaterial = null
static var _shared_piton_mesh: CylinderMesh = null
static var _shared_piton_mat: StandardMaterial3D = null
static var _shared_magic_orb_mesh: SphereMesh = null
static var _shared_magic_orb_mat: StandardMaterial3D = null
static var _shared_magic_ring_quad: QuadMesh = null
static var _shared_magic_ring_mat_a: ShaderMaterial = null
static var _shared_magic_ring_mat_b: ShaderMaterial = null
static var _shared_hp_bg_mesh: QuadMesh = null
static var _shared_hp_bg_mat: StandardMaterial3D = null
static var _shared_hp_fill_mesh: QuadMesh = null

# Public Combatant Contract (identical properties/methods to PlayerController & BotAgent!)
var peer_id: int = 0
var actor_id: String = "peer_0"
var actor_name: String = "远程战士"
var team: String = "red"
var team_id: int = _GameConfig.TEAM_RAIDERS
var hp: float = _GameConfig.PLAYER_MAX_HP
var max_hp: float = _GameConfig.PLAYER_MAX_HP
var alive: bool = true

# Latest network snapshot targets & adaptive jitter buffer
var _has_received_state: bool = false
var _snapshot_buffer: Array[Dictionary] = []
var _render_delay_ms: float = RENDER_DELAY_MIN_MS
var _avg_interval_ms: float = 33.3
var _has_interval_sample: bool = false
var _last_accepted_recv_msec: int = 0
var _has_accepted_recv_msec: bool = false
var _interp_clock_ms: float = 0.0
var _target_pos: Vector3 = Vector3.ZERO
var _target_yaw: float = 0.0
var _target_pitch: float = 0.0
var _target_vel: Vector3 = Vector3.ZERO
var _net_flags: int = FLAG_GROUNDED | FLAG_ALIVE
var _weapon_idx: int = 0 # 0 = rifle, 1 = sniper
var _grapple_active: bool = false
var _grapple_target: Vector3 = Vector3.ZERO
var _grapple_target_smoothed: Vector3 = Vector3.ZERO
var _was_grapple_active: bool = false
var _current_pitch: float = 0.0
var _current_height: float = STAND_HEIGHT
var _overhead_y: float = STAND_HEIGHT + 0.35
var _skill_visual_blend: float = 0.0
var _weapon_swap_dip: float = 0.0
var _last_visual_weapon_idx: int = 0

# Visual & Animation Timers
var _current_anim: String = ""
var _flinch_timer: float = 0.0
var _hit_flash_timer: float = 0.0
var _hit_overlay_active: bool = false
var _muzzle_flash_timer: float = 0.0
var _damage_visible_timer: float = 0.0
var _death_progress: float = 0.0
var _death_fall_dir: float = 1.0
var _death_fall_side: float = 0.30
var _magic_time: float = 0.0
var _ik_active: bool = false
var _ik_tick_counter: int = 0
var _cached_cam_dist_sq: float = 100.0
var _lod_check_timer: float = 0.0

# Physics Hitboxes
var _body_col_shape: CollisionShape3D = null
var _body_capsule: CapsuleShape3D = null
var _head_hitbox: StaticBody3D = null
var _head_col_shape: CollisionShape3D = null

# Scene Rig Hierarchy
var _rig_pivot: Node3D = null
var _model_root: Node3D = null
var _skeleton: Skeleton3D = null
var _anim_player: AnimationPlayer = null
# Untyped Array prevents Release-mode Object::is_class() on freed nodes!
var _body_meshes: Array = []

# Soldier Bone Indices
var _head_bone_idx: int = -1
var _spine_bone_idx: int = -1
var _r_arm_idx: int = -1
var _r_forearm_idx: int = -1
var _r_hand_idx: int = -1
var _l_arm_idx: int = -1
var _l_forearm_idx: int = -1
var _l_hand_idx: int = -1
var _spine_rest_local: Vector3 = Vector3(0.0, 1.26, 0.0)

# Weapons, Magic Aura & Grapple Visuals
var _weapon_mount: Node3D = null
var _rifle_prop: Node3D = null
var _shotgun_prop: Node3D = null
var _muzzle_marker: Marker3D = null
var _muzzle_flash_mesh: MeshInstance3D = null
var _magic_aura_root: Node3D = null
var _magic_ring_a: MeshInstance3D = null
var _magic_ring_b: MeshInstance3D = null
var _grapple_cable: MeshInstance3D = null
var _grapple_piton: MeshInstance3D = null

# Overhead CJK Nickname + 3D HP Bar
var _overhead_root: Node3D = null
var _name_label: Label3D = null
var _hp_bg_mesh: MeshInstance3D = null
var _hp_fill_mesh: MeshInstance3D = null
var _hp_fill_mat: StandardMaterial3D = null
var _hp_ratio: float = 1.0
var _bar_width: float = 0.82


func _net() -> Node:
	return get_node_or_null("/root/NetworkManager")


func _assets() -> Node:
	return get_node_or_null("/root/AssetLibrary")


func setup(
	p_peer_id: int,
	p_name: String,
	p_team: String = "red",
	spawn_pos: Vector3 = Vector3.ZERO,
	spawn_yaw: float = 0.0
) -> void:
	peer_id = p_peer_id
	actor_id = "peer_%d" % p_peer_id
	actor_name = p_name.strip_edges() if p_name.strip_edges() != "" else ("玩家%d" % p_peer_id)
	team = p_team.to_lower() if p_team != "" else "red"
	team_id = _GameConfig.TEAM_DEFENDERS if team == "blue" else _GameConfig.TEAM_RAIDERS
	name = "RemotePlayer_%d" % p_peer_id

	_target_pos = spawn_pos
	_target_yaw = spawn_yaw
	_target_pitch = 0.0
	_target_vel = Vector3.ZERO
	_current_pitch = 0.0
	_current_height = STAND_HEIGHT
	_overhead_y = STAND_HEIGHT + 0.35
	_grapple_active = false
	_grapple_target = Vector3.ZERO
	_grapple_target_smoothed = Vector3.ZERO
	_was_grapple_active = false
	_skill_visual_blend = 0.0
	_weapon_swap_dip = 0.0
	_last_visual_weapon_idx = _weapon_idx
	reset_interpolation_buffer()

	if is_inside_tree():
		global_position = spawn_pos
		rotation = Vector3(0.0, spawn_yaw, 0.0)
		_apply_team_materials(team)
		_update_overhead_identity()
	else:
		position = spawn_pos
		rotation = Vector3(0.0, spawn_yaw, 0.0)


func _ready() -> void:
	add_to_group("combatants")
	add_to_group("remote_players")

	# Jolt Body Hitbox on LAYER_BOT; mask = 0 so network interpolation never fights local geometry
	collision_layer = _GameConfig.LAYER_BOT
	collision_mask = 0
	_ik_tick_counter = randi() % 2
	_lod_check_timer = randf_range(0.0, 0.14)

	_build_hitboxes()
	_build_visual_rig()
	_apply_team_materials(team)
	_update_overhead_identity()
	_update_health_bar_visual(1.0, false)
	_apply_weapon_and_skill_visibility()


func _exit_tree() -> void:
	if is_instance_valid(_skeleton):
		_skeleton.clear_bones_global_pose_override()
	_body_meshes.clear()
	_snapshot_buffer.clear()


func _build_hitboxes() -> void:
	_body_col_shape = CollisionShape3D.new()
	_body_col_shape.name = "BodyCollisionShape"
	_body_capsule = CapsuleShape3D.new()
	_body_capsule.radius = _GameConfig.PLAYER_RADIUS
	_body_capsule.height = STAND_HEIGHT
	_body_col_shape.shape = _body_capsule
	_body_col_shape.position = Vector3(0.0, STAND_HEIGHT * 0.5, 0.0)
	add_child(_body_col_shape)

	# Dedicated Headshot Hitbox on LAYER_BOT_HEAD (auto-resolved by WeaponManager._resolve_victim!)
	_head_hitbox = StaticBody3D.new()
	_head_hitbox.name = "HeadHitbox"
	_head_hitbox.collision_layer = _GameConfig.LAYER_BOT_HEAD
	_head_hitbox.collision_mask = 0
	_head_hitbox.set_meta("bot_owner", self)
	_head_hitbox.set_meta("is_head", true)
	_head_hitbox.position = Vector3(0.0, 1.58, 0.0)
	add_child(_head_hitbox)

	_head_col_shape = CollisionShape3D.new()
	_head_col_shape.name = "HeadSphereShape"
	var sphere := SphereShape3D.new()
	sphere.radius = 0.21
	_head_col_shape.shape = sphere
	_head_hitbox.add_child(_head_col_shape)


func _build_visual_rig() -> void:
	_rig_pivot = Node3D.new()
	_rig_pivot.name = "RigPivot"
	add_child(_rig_pivot)

	var soldier: Node3D = _instantiate_asset_scene("soldier")
	if soldier != null:
		_model_root = soldier
		_model_root.name = "SoldierModel"
		# Verified Soldier.glb dimensions: 1.83m height facing -Z -> scale 0.96 = 1.75m, rot_y = 0.0!
		_model_root.scale = Vector3.ONE * SOLDIER_SCALE
		_model_root.rotation.y = 0.0
		_rig_pivot.add_child(_model_root)

		_skeleton = _find_node_by_type(_model_root, "Skeleton3D") as Skeleton3D
		_anim_player = _find_node_by_type(_model_root, "AnimationPlayer") as AnimationPlayer
		_ensure_looping_clips()
		_cache_bones()
		_play_anim("Idle", 0.0, 1.0)

	_build_weapon_mount()
	_build_magic_aura()
	_build_grapple_visual()
	_build_overhead_hud()


func _ensure_looping_clips() -> void:
	if not is_instance_valid(_anim_player):
		return
	if not _anim_player.has_animation_library(""):
		return
	var orig_lib := _anim_player.get_animation_library("")
	if orig_lib == null:
		return
	if _shared_loop_lib == null:
		_shared_loop_lib = orig_lib.duplicate(true) as AnimationLibrary
		if _shared_loop_lib != null:
			for clip_name in ["Idle", "Walk", "Run"]:
				if _shared_loop_lib.has_animation(clip_name):
					var anim := _shared_loop_lib.get_animation(clip_name)
					if anim != null:
						anim.loop_mode = Animation.LOOP_LINEAR
	if _shared_loop_lib != null:
		_anim_player.remove_animation_library("")
		_anim_player.add_animation_library("", _shared_loop_lib)


func _cache_bones() -> void:
	if not is_instance_valid(_skeleton):
		return
	_head_bone_idx = _skeleton.find_bone("mixamorig_Head")
	_spine_bone_idx = _skeleton.find_bone("mixamorig_Spine2")
	_r_arm_idx = _skeleton.find_bone("mixamorig_RightArm")
	_r_forearm_idx = _skeleton.find_bone("mixamorig_RightForeArm")
	_r_hand_idx = _skeleton.find_bone("mixamorig_RightHand")
	_l_arm_idx = _skeleton.find_bone("mixamorig_LeftArm")
	_l_forearm_idx = _skeleton.find_bone("mixamorig_LeftForeArm")
	_l_hand_idx = _skeleton.find_bone("mixamorig_LeftHand")


func _apply_team_materials(p_team: String) -> void:
	if not is_instance_valid(_model_root):
		return
	_body_meshes.clear()
	_hit_overlay_active = false

	var is_blue: bool = (p_team.to_lower() == "blue")
	var team_key: String = "blue" if is_blue else "red"
	var trim_color: Color = Color(0.0, 0.298, 0.592, 1.0) if is_blue else Color(0.46, 0.12, 0.12, 1.0)
	var textured_tint: Color = Color(0.36, 0.56, 0.92, 1.0) if is_blue else Color(0.54, 0.24, 0.23, 1.0)
	var visor_albedo: Color = Color(0.08, 0.62, 0.88, 1.0) if is_blue else Color(0.84, 0.34, 0.10, 1.0)
	var visor_emissive: Color = Color(0.08, 0.78, 0.98, 1.0) if is_blue else Color(0.95, 0.44, 0.10, 1.0)

	var meshes: Array = []
	_collect_meshes(_model_root, meshes)
	for raw_mi in meshes:
		if not is_instance_valid(raw_mi) or not (raw_mi is MeshInstance3D):
			continue
		var mi := raw_mi as MeshInstance3D
		if mi.mesh == null:
			continue
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		var is_body_mesh := false
		for s in range(mi.mesh.get_surface_count()):
			var orig_mat := mi.get_active_material(s)
			var surf_name: String = (mi.mesh as ArrayMesh).surface_get_name(s).to_lower() if mi.mesh is ArrayMesh else ""
			var orig_mat_name: String = orig_mat.resource_name.to_lower() if orig_mat != null else ""
			var mesh_name: String = mi.name.to_lower()
			var is_visor: bool = (
				surf_name.contains("emitter") or surf_name.contains("visor")
				or orig_mat_name.contains("emitter") or orig_mat_name.contains("visor")
				or mesh_name.contains("visor")
			)
			var cache_key := "rp::%s::%s::%s" % [team_key, "visor" if is_visor else "body", orig_mat_name]
			var raw_mat: Variant = _shared_team_mats.get(cache_key, null)
			var mat: StandardMaterial3D = (raw_mat as StandardMaterial3D) if (is_instance_valid(raw_mat) and raw_mat is StandardMaterial3D) else null
			if mat == null:
				if orig_mat is StandardMaterial3D:
					mat = (orig_mat as StandardMaterial3D).duplicate() as StandardMaterial3D
				else:
					mat = StandardMaterial3D.new()
				if is_visor:
					mat.albedo_texture = null
					mat.albedo_color = visor_albedo
					mat.emission_enabled = true
					mat.emission = visor_emissive
					mat.emission_energy_multiplier = 1.65
					mat.roughness = 0.14
					mat.metallic = 0.38
				else:
					mat.emission_enabled = false
					if mat.albedo_texture != null:
						mat.albedo_color = textured_tint
						mat.roughness = 0.54
						mat.metallic = 0.30
					else:
						mat.albedo_color = trim_color.lerp(Color(0.18, 0.20, 0.24, 1.0), 0.28)
						mat.metallic = maxf(mat.metallic, 0.36)
						mat.roughness = clampf(mat.roughness, 0.38, 0.56)
				_shared_team_mats[cache_key] = mat

			if not is_visor:
				is_body_mesh = true
			mi.set_surface_override_material(s, mat)
		if is_body_mesh:
			_body_meshes.append(mi)

	_get_or_create_hit_overlay_mat()


static func _get_or_create_hit_overlay_mat() -> ShaderMaterial:
	if _shared_hit_overlay_mat == null:
		var sh := Shader.new()
		sh.code = """
shader_type spatial;
render_mode unshaded, cull_back, blend_add, depth_draw_never;

void fragment() {
	float fres = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.6);
	ALBEDO = vec3(1.0, 0.72, 0.22) * fres * 2.4;
	ALPHA = clamp(fres * 0.88, 0.0, 0.90);
}
"""
		_shared_hit_overlay_mat = ShaderMaterial.new()
		_shared_hit_overlay_mat.shader = sh
	return _shared_hit_overlay_mat


func get_hit_overlay_material() -> Material:
	return _get_or_create_hit_overlay_mat()


func trigger_hit_flash(duration: float = 0.11) -> void:
	_hit_flash_timer = maxf(0.01, duration)
	_damage_visible_timer = maxf(_damage_visible_timer, 4.0)


func _build_weapon_mount() -> void:
	_weapon_mount = Node3D.new()
	_weapon_mount.name = "WeaponMount"
	_weapon_mount.position = Vector3(0.18, 1.24, -0.34)
	_rig_pivot.add_child(_weapon_mount)

	var rifle: Node3D = _WeaponMeshFactory.build_tactical_rifle(true)
	if rifle != null:
		_rifle_prop = Node3D.new()
		_rifle_prop.name = "RifleProp"
		rifle.scale = Vector3.ONE * 0.94
		rifle.position = Vector3(0.0, -0.14, -0.08)
		_rifle_prop.add_child(rifle)
		_weapon_mount.add_child(_rifle_prop)

	var sniper: Node3D = _WeaponMeshFactory.build_precision_sniper(true)
	if sniper != null:
		_shotgun_prop = Node3D.new()
		_shotgun_prop.name = "SniperProp"
		_shotgun_prop.visible = false
		sniper.scale = Vector3.ONE * 0.98
		sniper.position = Vector3(0.0, -0.14, -0.10)
		_shotgun_prop.add_child(sniper)
		_weapon_mount.add_child(_shotgun_prop)

	_muzzle_marker = Marker3D.new()
	_muzzle_marker.name = "MuzzlePoint"
	_muzzle_marker.position = Vector3(0.0, 0.07, -0.54)
	_weapon_mount.add_child(_muzzle_marker)

	if _shared_flash_mesh == null:
		_shared_flash_mesh = SphereMesh.new()
		_shared_flash_mesh.radius = 0.085
		_shared_flash_mesh.height = 0.22
		_shared_flash_mesh.radial_segments = 8
		_shared_flash_mesh.rings = 4
	if _shared_flash_mat == null:
		_shared_flash_mat = StandardMaterial3D.new()
		_shared_flash_mat.albedo_color = Color(1.0, 0.86, 0.45, 0.92)
		_shared_flash_mat.emission_enabled = true
		_shared_flash_mat.emission = Color(1.0, 0.78, 0.28, 1.0)
		_shared_flash_mat.emission_energy_multiplier = 4.6
		_shared_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_shared_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_muzzle_flash_mesh = MeshInstance3D.new()
	_muzzle_flash_mesh.name = "MuzzleFlash"
	_muzzle_flash_mesh.mesh = _shared_flash_mesh
	_muzzle_flash_mesh.material_override = _shared_flash_mat
	_muzzle_flash_mesh.rotation.x = PI * 0.5
	_muzzle_flash_mesh.visible = false
	_muzzle_flash_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_muzzle_marker.add_child(_muzzle_flash_mesh)


func _build_magic_aura() -> void:
	if _shared_magic_orb_mesh == null:
		_shared_magic_orb_mesh = SphereMesh.new()
		_shared_magic_orb_mesh.radius = 0.085
		_shared_magic_orb_mesh.height = 0.17
		_shared_magic_orb_mesh.radial_segments = 12
		_shared_magic_orb_mesh.rings = 8
	if _shared_magic_orb_mat == null:
		_shared_magic_orb_mat = StandardMaterial3D.new()
		_shared_magic_orb_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_shared_magic_orb_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_shared_magic_orb_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_shared_magic_orb_mat.albedo_color = Color(0.42, 0.92, 1.0, 0.88)
		_shared_magic_orb_mat.emission_enabled = true
		_shared_magic_orb_mat.emission = Color(0.32, 0.88, 1.0)
		_shared_magic_orb_mat.emission_energy_multiplier = 3.5
	if _shared_magic_ring_quad == null:
		_shared_magic_ring_quad = QuadMesh.new()
		_shared_magic_ring_quad.size = Vector2(0.46, 0.46)
	if _shared_magic_ring_mat_a == null:
		var ring_shader := Shader.new()
		ring_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;
uniform vec3 col : source_color = vec3(0.30, 0.90, 1.0);
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float ang = atan(p.y, p.x) + TIME * 3.0;
	float ring = (1.0 - smoothstep(0.01, 0.04, abs(r - 0.84))) + step(0.5, sin(ang * 12.0)) * (1.0 - smoothstep(0.01, 0.06, abs(r - 0.68)));
	ALBEDO = col * 2.5;
	ALPHA = clamp(ring, 0.0, 1.0) * 0.88 * (1.0 - smoothstep(0.92, 1.0, r));
}
"""
		_shared_magic_ring_mat_a = ShaderMaterial.new()
		_shared_magic_ring_mat_a.shader = ring_shader
		_shared_magic_ring_mat_a.set_shader_parameter("col", Vector3(0.28, 0.92, 1.0))

		_shared_magic_ring_mat_b = ShaderMaterial.new()
		_shared_magic_ring_mat_b.shader = ring_shader
		_shared_magic_ring_mat_b.set_shader_parameter("col", Vector3(1.0, 0.80, 0.34))

	_magic_aura_root = Node3D.new()
	_magic_aura_root.name = "RemoteMagicAura"
	_magic_aura_root.position = Vector3(0.0, 1.30, -0.44)
	_magic_aura_root.visible = false
	_rig_pivot.add_child(_magic_aura_root)

	var orb_mi := MeshInstance3D.new()
	orb_mi.mesh = _shared_magic_orb_mesh
	orb_mi.material_override = _shared_magic_orb_mat
	orb_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_magic_aura_root.add_child(orb_mi)

	_magic_ring_a = MeshInstance3D.new()
	_magic_ring_a.mesh = _shared_magic_ring_quad
	_magic_ring_a.material_override = _shared_magic_ring_mat_a
	_magic_ring_a.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_magic_aura_root.add_child(_magic_ring_a)

	_magic_ring_b = MeshInstance3D.new()
	_magic_ring_b.mesh = _shared_magic_ring_quad
	_magic_ring_b.scale = Vector3.ONE * 0.74
	_magic_ring_b.rotation = Vector3(deg_to_rad(58.0), deg_to_rad(25.0), 0.0)
	_magic_ring_b.material_override = _shared_magic_ring_mat_b
	_magic_ring_b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_magic_aura_root.add_child(_magic_ring_b)

	var aura_light := OmniLight3D.new()
	aura_light.light_color = Color(0.35, 0.88, 1.0)
	aura_light.light_energy = 1.9
	aura_light.omni_range = 3.0
	aura_light.shadow_enabled = false
	_magic_aura_root.add_child(aura_light)


func _build_grapple_visual() -> void:
	if _shared_cable_mesh == null:
		_shared_cable_mesh = CylinderMesh.new()
		_shared_cable_mesh.top_radius = 0.017
		_shared_cable_mesh.bottom_radius = 0.017
		_shared_cable_mesh.height = 1.0
		_shared_cable_mesh.radial_segments = 10
		_shared_cable_mesh.rings = 8
	if _shared_cable_mat == null:
		var steel_shader := Shader.new()
		steel_shader.code = """
shader_type spatial;
render_mode cull_disabled;

uniform vec3 steel_dark : source_color = vec3(0.11, 0.13, 0.16);
uniform vec3 steel_ridge : source_color = vec3(0.56, 0.62, 0.70);
uniform vec3 tension_glint : source_color = vec3(0.78, 0.85, 0.94);

void fragment() {
	float helix_a = sin(UV.y * 140.0 + UV.x * 18.8495) * 0.5 + 0.5;
	float helix_b = sin(UV.y * 140.0 - UV.x * 18.8495) * 0.5 + 0.5;
	float ridge = smoothstep(0.32, 0.88, max(helix_a, helix_b * 0.85));
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.4);
	vec3 col = mix(steel_dark, steel_ridge, ridge);
	col = mix(col, tension_glint, fres * 0.38);
	ALBEDO = col;
	METALLIC = 0.88;
	ROUGHNESS = mix(0.42, 0.22, ridge);
	EMISSION = tension_glint * (0.06 + fres * 0.16);
}
"""
		_shared_cable_mat = ShaderMaterial.new()
		_shared_cable_mat.shader = steel_shader
	if _shared_piton_mesh == null:
		_shared_piton_mesh = CylinderMesh.new()
		_shared_piton_mesh.top_radius = 0.045
		_shared_piton_mesh.bottom_radius = 0.065
		_shared_piton_mesh.height = 0.22
	if _shared_piton_mat == null:
		_shared_piton_mat = StandardMaterial3D.new()
		_shared_piton_mat.albedo_color = Color(0.52, 0.56, 0.62)
		_shared_piton_mat.metallic = 0.90
		_shared_piton_mat.roughness = 0.26

	_grapple_cable = MeshInstance3D.new()
	_grapple_cable.name = "RemoteSteelGrappleCable"
	_grapple_cable.mesh = _shared_cable_mesh
	_grapple_cable.material_override = _shared_cable_mat
	_grapple_cable.top_level = true
	_grapple_cable.visible = false
	_grapple_cable.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_grapple_cable)

	_grapple_piton = MeshInstance3D.new()
	_grapple_piton.name = "RemoteGrapplePiton"
	_grapple_piton.mesh = _shared_piton_mesh
	_grapple_piton.material_override = _shared_piton_mat
	_grapple_piton.top_level = true
	_grapple_piton.visible = false
	_grapple_piton.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_grapple_piton)


func _build_overhead_hud() -> void:
	_overhead_root = Node3D.new()
	_overhead_root.name = "OverheadHUD"
	_overhead_root.position = Vector3(0.0, 2.10, 0.0)
	add_child(_overhead_root)

	_name_label = Label3D.new()
	_name_label.name = "NicknameLabel"
	_name_label.font = _get_cjk_font()
	_name_label.text = actor_name
	_name_label.font_size = 46
	_name_label.pixel_size = 0.0042
	_name_label.outline_modulate = Color(0.04, 0.05, 0.08, 0.94)
	_name_label.outline_size = 8
	_name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_name_label.position = Vector3(0.0, 0.145, 0.0)
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_overhead_root.add_child(_name_label)

	if _shared_hp_bg_mesh == null:
		_shared_hp_bg_mesh = QuadMesh.new()
		_shared_hp_bg_mesh.size = Vector2(_bar_width + 0.04, 0.090)
	if _shared_hp_bg_mat == null:
		_shared_hp_bg_mat = StandardMaterial3D.new()
		_shared_hp_bg_mat.albedo_color = Color(0.05, 0.06, 0.09, 0.84)
		_shared_hp_bg_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_shared_hp_bg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_shared_hp_bg_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if _shared_hp_fill_mesh == null:
		_shared_hp_fill_mesh = QuadMesh.new()
		_shared_hp_fill_mesh.size = Vector2(_bar_width, 0.060)

	_hp_bg_mesh = MeshInstance3D.new()
	_hp_bg_mesh.name = "HPBarBG"
	_hp_bg_mesh.mesh = _shared_hp_bg_mesh
	_hp_bg_mesh.material_override = _shared_hp_bg_mat
	_hp_bg_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_overhead_root.add_child(_hp_bg_mesh)

	_hp_fill_mat = StandardMaterial3D.new()
	_hp_fill_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_hp_fill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_hp_fill_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_hp_fill_mat.emission_enabled = true
	_hp_fill_mat.emission_energy_multiplier = 0.7

	_hp_fill_mesh = MeshInstance3D.new()
	_hp_fill_mesh.name = "HPBarFill"
	_hp_fill_mesh.mesh = _shared_hp_fill_mesh
	_hp_fill_mesh.material_override = _hp_fill_mat
	_hp_fill_mesh.position = Vector3(0.0, 0.0, 0.004)
	_hp_fill_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_hp_bg_mesh.add_child(_hp_fill_mesh)


func _update_overhead_identity() -> void:
	var is_blue: bool = (team.to_lower() == "blue")
	if is_instance_valid(_name_label):
		_name_label.text = actor_name
		_name_label.modulate = Color(0.55, 0.88, 1.0, 1.0) if is_blue else Color(1.0, 0.46, 0.42, 1.0)
	_update_health_bar_visual(_hp_ratio, false)


func _physics_process(delta: float) -> void:
	_magic_time += delta

	if _muzzle_flash_timer > 0.0:
		_muzzle_flash_timer -= delta
		if _muzzle_flash_timer <= 0.0 and is_instance_valid(_muzzle_flash_mesh):
			_muzzle_flash_mesh.visible = false

	if _hit_flash_timer > 0.0:
		_hit_flash_timer = maxf(0.0, _hit_flash_timer - delta)
		if not _hit_overlay_active:
			_set_hit_overlay(true)
		if _hit_flash_timer <= 0.0:
			_set_hit_overlay(false)

	if _damage_visible_timer > 0.0:
		_damage_visible_timer = maxf(0.0, _damage_visible_timer - delta)

	if not alive:
		_update_death_collapse(delta)
		_clear_grapple_visual()
		return

	# Advance timestamped jitter-buffer interpolation & velocity-clamped dead-reckoning
	step_network_interpolation(delta)

	var is_grounded: bool = (_net_flags & FLAG_GROUNDED) != 0
	var is_sprinting: bool = (_net_flags & FLAG_SPRINTING) != 0
	var is_crouching: bool = (_net_flags & FLAG_CROUCHING) != 0
	var is_ads: bool = (_net_flags & FLAG_ADS) != 0
	var is_skill: bool = (_net_flags & FLAG_SKILL_ACTIVE) != 0

	# Crouch hitbox & rig scale polish
	if is_instance_valid(_body_capsule) and is_instance_valid(_body_col_shape):
		_body_capsule.height = _current_height
		_body_col_shape.position.y = _current_height * 0.5
	if is_instance_valid(_overhead_root):
		_overhead_root.position.y = _overhead_y
	if is_instance_valid(_rig_pivot):
		_rig_pivot.scale.y = lerpf(_rig_pivot.scale.y, 0.78 if is_crouching else 1.0, clampf(12.0 * delta, 0.0, 1.0))
		if _flinch_timer > 0.0:
			_flinch_timer = maxf(0.0, _flinch_timer - delta)
			var flinch_pitch: float = sin((_flinch_timer / 0.22) * PI) * 0.18
			_rig_pivot.rotation.x = lerpf(_rig_pivot.rotation.x, flinch_pitch, clampf(18.0 * delta, 0.0, 1.0))
		else:
			_rig_pivot.rotation.x = lerpf(_rig_pivot.rotation.x, 0.0, clampf(12.0 * delta, 0.0, 1.0))
		_rig_pivot.rotation.z = lerpf(_rig_pivot.rotation.z, 0.0, clampf(12.0 * delta, 0.0, 1.0))
		_rig_pivot.position.y = lerpf(_rig_pivot.position.y, 0.0, clampf(12.0 * delta, 0.0, 1.0))

	# Drive Soldier.glb looped Idle / Walk / Run clips cleanly
	var local_vel: Vector3 = global_transform.basis.inverse() * velocity
	var horiz_speed: float = Vector2(local_vel.x, local_vel.z).length()
	var desired_anim: String = "Idle"
	var speed_scale: float = 1.0
	if _grapple_active or not is_grounded:
		desired_anim = "Run"
		speed_scale = 0.65
	elif horiz_speed > 0.35:
		var back_sign: float = -1.0 if local_vel.z > 0.7 else 1.0
		if is_sprinting or horiz_speed >= 5.8:
			desired_anim = "Run"
			speed_scale = back_sign * clampf(horiz_speed / 6.8, 0.80, 1.45)
		else:
			desired_anim = "Walk"
			speed_scale = back_sign * clampf(horiz_speed / 3.4, 0.70, 1.40)
	_play_anim(desired_anim, BLEND_TIME, speed_scale)

	# Sync weapon mount, magic aura & 2-Bone IK arms (with distance LOD!)
	_sync_weapon_and_magic_visuals(delta, is_ads, is_skill)

	_lod_check_timer -= delta
	if _lod_check_timer <= 0.0:
		_lod_check_timer = 0.14
		_refresh_camera_lod()

	if _cached_cam_dist_sq > IK_MAX_DIST_SQ:
		if _ik_active and is_instance_valid(_skeleton):
			_skeleton.clear_bones_global_pose_override()
			_ik_active = false
	else:
		_ik_tick_counter += 1
		if _cached_cam_dist_sq <= IK_HALF_RATE_DIST_SQ or (_ik_tick_counter & 1) == 0:
			_pose_soldier_arms_ik(is_skill)
			_ik_active = true

	# Sync head hitbox to animated mixamorig_Head bone world position
	if is_instance_valid(_head_hitbox):
		var head_world: Vector3 = get_head_world_pos()
		_head_hitbox.global_position = head_world

	# Update 3D Braided Steel Grapple Cable smoothly
	if _grapple_active and _grapple_target != Vector3.ZERO:
		if not _was_grapple_active or _grapple_target_smoothed == Vector3.ZERO:
			_grapple_target_smoothed = _grapple_target
		else:
			_grapple_target_smoothed = _grapple_target_smoothed.lerp(_grapple_target, clampf(delta * 20.0, 0.0, 1.0))
		_was_grapple_active = true
		_update_grapple_visual(_get_left_hand_world_pos(), _grapple_target_smoothed)
	else:
		_was_grapple_active = false
		_grapple_target_smoothed = Vector3.ZERO
		_clear_grapple_visual()

	if is_instance_valid(_overhead_root) and _overhead_root.visible:
		_orient_hp_bar_to_camera()


func _sync_weapon_and_magic_visuals(delta: float, is_ads: bool, is_skill: bool) -> void:
	var clamped_pitch: float = clampf(_current_pitch, -0.65, 0.65)
	_skill_visual_blend = lerpf(_skill_visual_blend, 1.0 if (alive and is_skill) else 0.0, clampf(delta * 14.0, 0.0, 1.0))
	if _weapon_idx != _last_visual_weapon_idx:
		_last_visual_weapon_idx = _weapon_idx
		_weapon_swap_dip = 1.0
		_apply_weapon_and_skill_visibility()
	if _weapon_swap_dip > 0.0:
		_weapon_swap_dip = maxf(0.0, _weapon_swap_dip - delta * 6.5)

	if is_instance_valid(_weapon_mount):
		_weapon_mount.visible = alive and _skill_visual_blend < 0.55
		var bob := Vector3.ZERO
		if is_instance_valid(_skeleton) and _spine_bone_idx >= 0 and _skeleton.is_inside_tree():
			var sp_world: Vector3 = (_skeleton.global_transform * _skeleton.get_bone_global_pose(_spine_bone_idx)).origin
			var sp_local: Vector3 = _rig_pivot.to_local(sp_world)
			if sp_local.y > 0.8 and sp_local.y < 1.65:
				bob = (sp_local - _spine_rest_local).clamp(Vector3(-0.08, -0.12, -0.08), Vector3(0.08, 0.12, 0.08))
		var base_pos: Vector3 = Vector3(0.18, 1.29, -0.35) if is_ads else Vector3(0.19, 1.22, -0.32)
		if _weapon_swap_dip > 0.0:
			base_pos.y -= sin(_weapon_swap_dip * PI) * 0.07
		var base_yaw: float = 0.04 if is_ads else 0.16
		_weapon_mount.position = _weapon_mount.position.lerp(base_pos + bob, clampf(delta * 16.0, 0.0, 1.0))
		_weapon_mount.rotation.x = lerpf(_weapon_mount.rotation.x, clamped_pitch, clampf(delta * 15.0, 0.0, 1.0))
		_weapon_mount.rotation.y = lerpf(_weapon_mount.rotation.y, base_yaw, clampf(delta * 12.0, 0.0, 1.0))

	if is_instance_valid(_magic_aura_root):
		_magic_aura_root.visible = alive and _skill_visual_blend > 0.04
		if _magic_aura_root.visible:
			_magic_aura_root.scale = Vector3.ONE * clampf(_skill_visual_blend, 0.05, 1.0)
			_magic_aura_root.position.y = 1.30 + sin(_magic_time * 5.0) * 0.04
			if is_instance_valid(_magic_ring_a):
				_magic_ring_a.rotation.z += delta * 2.8
			if is_instance_valid(_magic_ring_b):
				_magic_ring_b.rotation.z -= delta * 3.6
				_magic_ring_b.rotation.y += delta * 1.8


func _pose_soldier_arms_ik(is_skill: bool) -> void:
	if not is_instance_valid(_skeleton) or not is_inside_tree() or not _skeleton.is_inside_tree():
		return
	if _r_arm_idx < 0 or _r_forearm_idx < 0 or _r_hand_idx < 0:
		return
	if _l_arm_idx < 0 or _l_forearm_idx < 0 or _l_hand_idx < 0:
		return

	_skeleton.clear_bones_global_pose_override()
	var sk_inv: Transform3D = _skeleton.global_transform.affine_inverse()

	var right_grip_world: Vector3
	var left_grip_world: Vector3
	if is_skill and is_instance_valid(_magic_aura_root):
		# Open arcane channeling pose cradling the glowing floating orb!
		right_grip_world = _magic_aura_root.to_global(Vector3(0.22, -0.04, 0.14))
		left_grip_world = _magic_aura_root.to_global(Vector3(-0.22, -0.02, 0.12))
	elif is_instance_valid(_weapon_mount):
		right_grip_world = _weapon_mount.to_global(Vector3(0.02, -0.075, 0.05))
		left_grip_world = _weapon_mount.to_global(Vector3(-0.02, -0.02, -0.29))
	else:
		return

	var right_pole_world: Vector3 = _rig_pivot.to_global(Vector3(0.42, 0.84, 0.10))
	var left_pole_world: Vector3 = _rig_pivot.to_global(Vector3(-0.34, 0.80, -0.16))

	_solve_soldier_arm_ik(_r_arm_idx, _r_forearm_idx, _r_hand_idx, sk_inv * right_grip_world, sk_inv * right_pole_world)
	_solve_soldier_arm_ik(_l_arm_idx, _l_forearm_idx, _l_hand_idx, sk_inv * left_grip_world, sk_inv * left_pole_world)


func _solve_soldier_arm_ik(
	upper_idx: int,
	lower_idx: int,
	hand_idx: int,
	target_sk: Vector3,
	pole_sk: Vector3
) -> void:
	var upper_pose: Transform3D = _skeleton.get_bone_global_pose(upper_idx)
	var lower_pose: Transform3D = _skeleton.get_bone_global_pose(lower_idx)
	var hand_pose: Transform3D = _skeleton.get_bone_global_pose(hand_idx)

	var p_sh: Vector3 = upper_pose.origin
	var p_el: Vector3 = lower_pose.origin
	var p_ha: Vector3 = hand_pose.origin

	var len1: float = p_sh.distance_to(p_el)
	var len2: float = p_el.distance_to(p_ha)
	if len1 < 0.001 or len2 < 0.001:
		return

	var to_target: Vector3 = target_sk - p_sh
	var dist: float = clampf(to_target.length(), absf(len1 - len2) + 0.002, (len1 + len2) * 0.995)
	if dist < 0.001:
		return
	var dir_t: Vector3 = to_target.normalized()

	var pole_vec: Vector3 = pole_sk - p_sh
	var bend_dir: Vector3 = pole_vec - dir_t * pole_vec.dot(dir_t)
	if bend_dir.length_squared() < 0.0001:
		bend_dir = Vector3(0.0, 0.0, -1.0)
	else:
		bend_dir = bend_dir.normalized()

	var cos_a: float = clampf((len1 * len1 + dist * dist - len2 * len2) / (2.0 * len1 * dist), -1.0, 1.0)
	var sin_a: float = sqrt(maxf(0.0, 1.0 - cos_a * cos_a))
	var new_el: Vector3 = p_sh + dir_t * (len1 * cos_a) + bend_dir * (len1 * sin_a)
	var new_ha: Vector3 = p_sh + dir_t * dist

	var orig_u_dir: Vector3 = (p_el - p_sh).normalized()
	var new_u_dir: Vector3 = (new_el - p_sh).normalized()
	var q_upper: Quaternion = Quaternion(orig_u_dir, new_u_dir)
	var new_upper_basis: Basis = Basis(q_upper) * upper_pose.basis

	var orig_l_dir: Vector3 = (p_ha - p_el).normalized()
	var rot_l_dir: Vector3 = (q_upper * orig_l_dir).normalized()
	var new_l_dir: Vector3 = (new_ha - new_el).normalized()
	var q_lower: Quaternion = Quaternion(rot_l_dir, new_l_dir)
	var new_lower_basis: Basis = Basis(q_lower) * Basis(q_upper) * lower_pose.basis
	var new_hand_basis: Basis = Basis(q_lower) * Basis(q_upper) * hand_pose.basis

	_skeleton.set_bone_global_pose_override(upper_idx, Transform3D(new_upper_basis, p_sh), 0.92, true)
	_skeleton.set_bone_global_pose_override(lower_idx, Transform3D(new_lower_basis, new_el), 0.92, true)
	_skeleton.set_bone_global_pose_override(hand_idx, Transform3D(new_hand_basis, new_ha), 0.92, true)


func _update_grapple_visual(from_world: Vector3, to_world: Vector3) -> void:
	if not is_instance_valid(_grapple_cable) or not is_instance_valid(_grapple_piton):
		return
	var diff: Vector3 = to_world - from_world
	var dist: float = diff.length()
	if dist < 0.2:
		_clear_grapple_visual()
		return
	_grapple_cable.visible = true
	_grapple_piton.visible = true

	var mid: Vector3 = (from_world + to_world) * 0.5
	var dir: Vector3 = diff / dist
	var up_ref := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.97 else Vector3.RIGHT
	var x_axis := up_ref.cross(dir).normalized()
	var z_axis := dir.cross(x_axis).normalized()
	var cable_basis := Basis(x_axis, dir * dist, z_axis)
	_grapple_cable.global_transform = Transform3D(cable_basis, mid)
	_grapple_piton.global_transform = Transform3D(Basis(x_axis, dir, z_axis), to_world)


func _clear_grapple_visual() -> void:
	if is_instance_valid(_grapple_cable):
		_grapple_cable.visible = false
	if is_instance_valid(_grapple_piton):
		_grapple_piton.visible = false


func _apply_weapon_and_skill_visibility() -> void:
	var is_skill: bool = (_net_flags & FLAG_SKILL_ACTIVE) != 0
	if is_instance_valid(_weapon_mount):
		_weapon_mount.visible = alive and not is_skill
	if is_instance_valid(_rifle_prop):
		_rifle_prop.visible = (_weapon_idx == 0)
	if is_instance_valid(_shotgun_prop):
		_shotgun_prop.visible = (_weapon_idx == 1)
	if is_instance_valid(_magic_aura_root):
		_magic_aura_root.visible = alive and is_skill
		if not _magic_aura_root.visible:
			_magic_aura_root.scale = Vector3.ONE * 0.05


func _set_hit_overlay(active: bool) -> void:
	_hit_overlay_active = active
	var ov: Material = _get_or_create_hit_overlay_mat() if active else null
	for raw_mi in _body_meshes:
		if is_instance_valid(raw_mi) and raw_mi is MeshInstance3D:
			(raw_mi as MeshInstance3D).material_overlay = ov


func _refresh_camera_lod() -> void:
	var vp := get_viewport()
	var cam: Camera3D = vp.get_camera_3d() if vp != null else null
	if not is_instance_valid(cam):
		_cached_cam_dist_sq = 100.0
		if is_instance_valid(_overhead_root):
			_overhead_root.visible = alive
		return
	_cached_cam_dist_sq = global_position.distance_squared_to(cam.global_position)
	if is_instance_valid(_overhead_root):
		var recently_damaged: bool = (_damage_visible_timer > 0.0) or (_hp_ratio < 0.995)
		var max_dist: float = OVERHEAD_DAMAGED_DIST if recently_damaged else OVERHEAD_VISIBLE_DIST
		_overhead_root.visible = alive and (_cached_cam_dist_sq <= max_dist * max_dist and _cached_cam_dist_sq >= 1.2)


func _orient_hp_bar_to_camera() -> void:
	if not is_instance_valid(_hp_bg_mesh):
		return
	var vp := get_viewport()
	var cam: Camera3D = vp.get_camera_3d() if vp != null else null
	if is_instance_valid(cam):
		_hp_bg_mesh.global_transform.basis = cam.global_transform.basis.orthonormalized()


func _update_health_bar_visual(ratio: float, mark_damaged: bool) -> void:
	_hp_ratio = clampf(ratio, 0.0, 1.0)
	if mark_damaged:
		_damage_visible_timer = 6.0
		_hit_flash_timer = 0.11
	if is_instance_valid(_hp_fill_mesh):
		var clamped := maxf(_hp_ratio, 0.001)
		_hp_fill_mesh.scale.x = clamped
		_hp_fill_mesh.position.x = -_bar_width * 0.5 * (1.0 - clamped)
	if is_instance_valid(_hp_fill_mat):
		var is_blue: bool = (team.to_lower() == "blue")
		var col: Color
		if _hp_ratio > 0.55:
			col = Color(0.18, 0.72, 1.0, 0.95) if is_blue else Color(0.95, 0.24, 0.22, 0.95)
		elif _hp_ratio > 0.28:
			col = Color(1.0, 0.72, 0.18, 0.95)
		else:
			col = Color(1.0, 0.16, 0.16, 0.98)
		_hp_fill_mat.albedo_color = col
		_hp_fill_mat.emission = col


func _enter_dead_state() -> void:
	alive = false
	_death_progress = 0.0
	_death_fall_dir = 1.0 if randf() < 0.7 else -1.0
	_death_fall_side = randf_range(-0.36, 0.36)
	_hit_flash_timer = 0.0
	_muzzle_flash_timer = 0.0
	if is_instance_valid(_muzzle_flash_mesh):
		_muzzle_flash_mesh.visible = false
	if _hit_overlay_active:
		_set_hit_overlay(false)
	_net_flags &= ~(FLAG_ALIVE | FLAG_FIRING | FLAG_SKILL_ACTIVE)
	_grapple_active = false
	_grapple_target = Vector3.ZERO
	_grapple_target_smoothed = Vector3.ZERO
	_was_grapple_active = false
	_skill_visual_blend = 0.0
	_snapshot_buffer.clear()
	_clear_grapple_visual()
	if is_instance_valid(_skeleton):
		_skeleton.clear_bones_global_pose_override()
		_ik_active = false
	if is_instance_valid(_overhead_root):
		_overhead_root.visible = false
	if is_instance_valid(_weapon_mount):
		_weapon_mount.visible = false
	if is_instance_valid(_magic_aura_root):
		_magic_aura_root.visible = false
	if is_instance_valid(_anim_player):
		_anim_player.pause()
	_set_hitboxes_enabled(false)


func _update_death_collapse(delta: float) -> void:
	if not is_instance_valid(_rig_pivot) or _death_progress >= 1.0:
		return
	_death_progress = minf(1.0, _death_progress + delta * 2.5)
	var eased: float = 1.0 - pow(1.0 - _death_progress, 2.5)
	_rig_pivot.rotation.x = eased * (PI * 0.47 * _death_fall_dir)
	_rig_pivot.rotation.z = eased * _death_fall_side
	_rig_pivot.position.y = lerpf(0.0, 0.16, eased)


func _set_hitboxes_enabled(enabled: bool) -> void:
	collision_layer = _GameConfig.LAYER_BOT if enabled else 0
	if is_instance_valid(_body_col_shape):
		_body_col_shape.set_deferred("disabled", not enabled)
	if is_instance_valid(_head_hitbox):
		_head_hitbox.collision_layer = _GameConfig.LAYER_BOT_HEAD if enabled else 0
	if is_instance_valid(_head_col_shape):
		_head_col_shape.set_deferred("disabled", not enabled)


func _play_anim(anim_name: String, blend: float, speed_scale: float) -> void:
	if not is_instance_valid(_anim_player) or anim_name == "":
		return
	if not _anim_player.has_animation(anim_name):
		return
	if _current_anim == anim_name and _anim_player.is_playing():
		_anim_player.speed_scale = speed_scale
		return
	_current_anim = anim_name
	_anim_player.play(anim_name, blend, speed_scale)


# ---------------------------------------------------------------------------
# Public Network Sync, Snapshot Buffer & Combatant API (called by main.gd & QA!)
# ---------------------------------------------------------------------------
func _get_interp_pos() -> Vector3:
	return global_position if is_inside_tree() else position


func _set_interp_pos(pos: Vector3) -> void:
	if is_inside_tree():
		global_position = pos
	else:
		position = pos


func get_smoothed_position() -> Vector3:
	return _get_interp_pos()


func get_render_delay_ms() -> float:
	return _render_delay_ms


func get_snapshot_buffer_size() -> int:
	return _snapshot_buffer.size()


func get_observed_interval_ms() -> float:
	return _avg_interval_ms


func reset_interpolation_buffer() -> void:
	_snapshot_buffer.clear()
	_has_received_state = false
	_render_delay_ms = RENDER_DELAY_MIN_MS
	_avg_interval_ms = 33.3
	_has_interval_sample = false
	_last_accepted_recv_msec = 0
	_has_accepted_recv_msec = false
	_interp_clock_ms = 0.0


func apply_network_state(state: Dictionary) -> void:
	var raw_pos: Variant = state.get("pos", _target_pos)
	var raw_vel: Variant = state.get("vel", Vector3.ZERO)
	var raw_g_tgt: Variant = state.get("grapple_target", state.get("grapple_anchor", Vector3.ZERO))
	if not (raw_pos is Vector3) or not (raw_vel is Vector3) or not (raw_g_tgt is Vector3):
		return
	var pos: Vector3 = raw_pos as Vector3
	var vel: Vector3 = raw_vel as Vector3
	var g_tgt: Vector3 = raw_g_tgt as Vector3
	var yaw: float = float(state.get("yaw", _target_yaw))
	var pitch: float = float(state.get("pitch", _target_pitch))
	if not pos.is_finite() or not vel.is_finite() or not g_tgt.is_finite() or not is_finite(yaw) or not is_finite(pitch):
		return

	var recv_msec: int = int(state.get("recv_msec", Time.get_ticks_msec()))
	if not _snapshot_buffer.is_empty():
		var prev_buf_msec: int = int(_snapshot_buffer[_snapshot_buffer.size() - 1]["recv_msec"])
		if recv_msec < prev_buf_msec:
			return
	elif _has_accepted_recv_msec and recv_msec < _last_accepted_recv_msec:
		return

	var flags: int = int(state.get("flags", _net_flags))
	if state.has("crouch"):
		if bool(state.get("crouch", false)):
			flags |= FLAG_CROUCHING
		else:
			flags &= ~FLAG_CROUCHING
	if state.has("alive"):
		if bool(state.get("alive", true)):
			flags |= FLAG_ALIVE
		else:
			flags &= ~FLAG_ALIVE
	var w_idx: int = clampi(int(state.get("weapon_idx", state.get("weapon", _weapon_idx))), 0, 1)
	var g_act: bool = bool(state.get("grapple_active", false))

	var net_alive: bool = (flags & FLAG_ALIVE) != 0
	if alive and not net_alive:
		_last_accepted_recv_msec = recv_msec
		_has_accepted_recv_msec = true
		_target_pos = pos
		_target_yaw = yaw
		_target_pitch = pitch
		_target_vel = Vector3.ZERO
		_net_flags = flags
		_weapon_idx = w_idx
		_enter_dead_state()
		_apply_weapon_and_skill_visibility()
		return
	elif not alive and net_alive:
		respawn_at(pos, yaw)

	_last_accepted_recv_msec = recv_msec
	_has_accepted_recv_msec = true

	var is_snap: bool = (not _has_received_state) or (pos.distance_squared_to(_target_pos) > SNAP_DISTANCE_SQ)

	_target_pos = pos
	_target_yaw = yaw
	_target_pitch = pitch
	_target_vel = vel
	_net_flags = flags
	_weapon_idx = w_idx
	_grapple_active = g_act
	_grapple_target = g_tgt

	if alive and (flags & FLAG_FIRING) != 0 and (flags & FLAG_SKILL_ACTIVE) == 0:
		trigger_muzzle_flash()

	if not alive:
		_apply_weapon_and_skill_visibility()
		return

	var snap_entry := {
		"recv_msec": recv_msec,
		"pos": pos,
		"vel": vel,
		"yaw": yaw,
		"pitch": pitch,
		"flags": flags,
		"weapon_idx": w_idx,
		"grapple_active": g_act,
		"grapple_target": g_tgt,
	}

	if is_snap:
		_snapshot_buffer.clear()
		_snapshot_buffer.append(snap_entry)
		_has_received_state = true
		_set_interp_pos(pos)
		rotation.y = yaw
		_current_pitch = pitch
		velocity = vel
		_interp_clock_ms = float(recv_msec) - _render_delay_ms
		_grapple_target_smoothed = g_tgt if g_act else Vector3.ZERO
		_was_grapple_active = g_act
		_apply_weapon_and_skill_visibility()
		return

	if not _snapshot_buffer.is_empty():
		var last_entry: Dictionary = _snapshot_buffer[_snapshot_buffer.size() - 1]
		var prev_msec: int = int(last_entry["recv_msec"])
		if recv_msec == prev_msec:
			_snapshot_buffer[_snapshot_buffer.size() - 1] = snap_entry
			_apply_weapon_and_skill_visibility()
			return
		var raw_dt_ms: float = float(recv_msec - prev_msec)
		if raw_dt_ms <= 500.0:
			var clamped_dt_ms: float = clampf(raw_dt_ms, 5.0, 220.0)
			if not _has_interval_sample:
				_avg_interval_ms = clamped_dt_ms
				_has_interval_sample = true
			else:
				_avg_interval_ms = lerpf(_avg_interval_ms, clamped_dt_ms, 0.25)
			var target_delay_ms: float = RENDER_DELAY_MIN_MS
			if _avg_interval_ms >= RELAY_INTERVAL_THRESHOLD_MS:
				var relay_t: float = clampf((_avg_interval_ms - RELAY_INTERVAL_THRESHOLD_MS) / 30.0, 0.0, 1.0)
				target_delay_ms = lerpf(RENDER_DELAY_RELAY_MIN_MS, RENDER_DELAY_MAX_MS, relay_t)
			var adapt_rate: float = 0.35 if target_delay_ms >= _render_delay_ms else 0.15
			_render_delay_ms = lerpf(_render_delay_ms, target_delay_ms, adapt_rate)

	_snapshot_buffer.append(snap_entry)
	while _snapshot_buffer.size() > MAX_SNAPSHOT_BUFFER:
		_snapshot_buffer.remove_at(0)

	if _snapshot_buffer.size() >= 2:
		var first_msec: float = float(_snapshot_buffer[0]["recv_msec"])
		var desired_ms: float = float(recv_msec) - _render_delay_ms
		if _interp_clock_ms < first_msec and desired_ms >= first_msec:
			_interp_clock_ms = desired_ms

	_apply_weapon_and_skill_visibility()


func step_network_interpolation(delta: float) -> Vector3:
	if not alive or not _has_received_state or _snapshot_buffer.is_empty():
		return _get_interp_pos()

	var dt: float = maxf(0.0, delta)
	var newest: Dictionary = _snapshot_buffer[_snapshot_buffer.size() - 1]
	var newest_msec: float = float(newest["recv_msec"])
	var desired_clock: float = newest_msec - _render_delay_ms
	var drift: float = desired_clock - _interp_clock_ms
	if drift > 280.0:
		_interp_clock_ms = desired_clock
	else:
		var rate: float = clampf(1.0 + drift / 140.0, 0.70, 1.35)
		_interp_clock_ms += dt * 1000.0 * rate

	var sampled: Dictionary = _sample_snapshot_buffer(_interp_clock_ms)
	var s_pos: Vector3 = sampled["pos"]
	var s_vel: Vector3 = sampled["vel"]
	var s_yaw: float = float(sampled["yaw"])
	var s_pitch: float = float(sampled["pitch"])
	var s_flags: int = int(sampled["flags"])
	var cur_pos: Vector3 = _get_interp_pos()

	if bool(sampled.get("snap", false)) or cur_pos.distance_squared_to(s_pos) > SNAP_DISTANCE_SQ:
		_set_interp_pos(s_pos)
		rotation.y = s_yaw
		_current_pitch = s_pitch
		velocity = s_vel
	else:
		var pos_t: float = clampf(INTERP_POS_SPEED * dt, 0.0, 1.0)
		var rot_t: float = clampf(INTERP_ROT_SPEED * dt, 0.0, 1.0)
		_set_interp_pos(cur_pos.lerp(s_pos, pos_t))
		rotation.y = lerp_angle(rotation.y, s_yaw, rot_t)
		_current_pitch = lerpf(_current_pitch, s_pitch, clampf(16.0 * dt, 0.0, 1.0))
		velocity = velocity.lerp(s_vel, clampf(14.0 * dt, 0.0, 1.0))

	var is_crouching: bool = (s_flags & FLAG_CROUCHING) != 0
	var target_h: float = CROUCH_HEIGHT if is_crouching else STAND_HEIGHT
	_current_height = lerpf(_current_height, target_h, clampf(14.0 * dt, 0.0, 1.0))
	_overhead_y = lerpf(_overhead_y, _current_height + 0.35, clampf(14.0 * dt, 0.0, 1.0))

	return _get_interp_pos()


func _sample_snapshot_buffer(render_ms: float) -> Dictionary:
	var count: int = _snapshot_buffer.size()
	if count == 0:
		return {
			"pos": _target_pos,
			"vel": _target_vel,
			"yaw": _target_yaw,
			"pitch": _target_pitch,
			"flags": _net_flags,
			"snap": false,
		}

	var first: Dictionary = _snapshot_buffer[0]
	if render_ms <= float(first["recv_msec"]):
		return {
			"pos": first["pos"],
			"vel": first["vel"],
			"yaw": first["yaw"],
			"pitch": first["pitch"],
			"flags": first["flags"],
			"snap": false,
		}

	for i in range(count - 1):
		var s0: Dictionary = _snapshot_buffer[i]
		var s1: Dictionary = _snapshot_buffer[i + 1]
		var t0: float = float(s0["recv_msec"])
		var t1: float = float(s1["recv_msec"])
		if render_ms <= t1:
			var p0: Vector3 = s0["pos"]
			var p1: Vector3 = s1["pos"]
			if p0.distance_squared_to(p1) > SNAP_DISTANCE_SQ:
				return {
					"pos": p1,
					"vel": s1["vel"],
					"yaw": s1["yaw"],
					"pitch": s1["pitch"],
					"flags": s1["flags"],
					"snap": true,
				}
			var span: float = maxf(1.0, t1 - t0)
			var alpha: float = clampf((render_ms - t0) / span, 0.0, 1.0)
			var v0: Vector3 = s0["vel"]
			var v1: Vector3 = s1["vel"]
			return {
				"pos": p0.lerp(p1, alpha),
				"vel": v0.lerp(v1, alpha),
				"yaw": lerp_angle(float(s0["yaw"]), float(s1["yaw"]), alpha),
				"pitch": lerpf(float(s0["pitch"]), float(s1["pitch"]), alpha),
				"flags": int(s1["flags"]) if alpha >= 0.5 else int(s0["flags"]),
				"snap": false,
			}

	var newest: Dictionary = _snapshot_buffer[count - 1]
	var newest_ms: float = float(newest["recv_msec"])
	var extrap_ms: float = clampf(render_ms - newest_ms, 0.0, MAX_EXTRAPOLATION_MS)
	var extrap_sec: float = extrap_ms * 0.001
	var max_spd: float = MAX_EXTRAP_GRAPPLE_SPEED if bool(newest["grapple_active"]) else MAX_EXTRAP_SPEED
	var clamped_vel: Vector3 = (newest["vel"] as Vector3).limit_length(max_spd)
	var decay: float = 1.0 - 0.30 * (extrap_ms / MAX_EXTRAPOLATION_MS)
	var n_pos: Vector3 = newest["pos"]
	return {
		"pos": n_pos + clamped_vel * extrap_sec * decay,
		"vel": clamped_vel * decay,
		"yaw": newest["yaw"],
		"pitch": newest["pitch"],
		"flags": newest["flags"],
		"snap": false,
	}


func set_network_health(new_hp: float, is_alive_now: bool = true, new_max_hp: float = -1.0) -> void:
	if new_max_hp > 0.0:
		max_hp = new_max_hp
	var prev_hp: float = hp
	hp = clampf(new_hp, 0.0, max_hp)
	var damaged: bool = hp < prev_hp - 0.01
	if damaged and alive:
		_flinch_timer = 0.22
	_update_health_bar_visual(hp / maxf(1.0, max_hp), damaged)

	var should_be_alive: bool = is_alive_now and hp > 0.0
	if alive and not should_be_alive:
		_enter_dead_state()
	elif not alive and should_be_alive:
		respawn_at(global_position if is_inside_tree() else position, rotation.y)


func apply_network_damage(
	amount: float,
	new_hp: float,
	new_max_hp: float = -1.0,
	_hit_pos: Vector3 = Vector3.ZERO,
	_is_headshot: bool = false
) -> void:
	set_network_health(new_hp, new_hp > 0.0, new_max_hp)
	if amount > 0.0 and alive:
		trigger_hit_flash(0.11)


func respawn_at(pos: Vector3, yaw: float = 0.0) -> void:
	alive = true
	hp = max_hp
	_death_progress = 0.0
	_flinch_timer = 0.0
	_hit_flash_timer = 0.0
	if _hit_overlay_active:
		_set_hit_overlay(false)
	_net_flags = FLAG_GROUNDED | FLAG_ALIVE
	_grapple_active = false
	_grapple_target = Vector3.ZERO
	_grapple_target_smoothed = Vector3.ZERO
	_was_grapple_active = false
	_skill_visual_blend = 0.0
	_weapon_swap_dip = 0.0
	_target_pos = pos
	_target_yaw = yaw
	_target_pitch = 0.0
	_target_vel = Vector3.ZERO
	_current_pitch = 0.0
	_current_height = STAND_HEIGHT
	_overhead_y = STAND_HEIGHT + 0.35
	velocity = Vector3.ZERO
	_snapshot_buffer.clear()
	_has_received_state = false
	_last_accepted_recv_msec = 0
	_has_accepted_recv_msec = false
	_interp_clock_ms = 0.0
	_muzzle_flash_timer = 0.0
	if is_instance_valid(_muzzle_flash_mesh):
		_muzzle_flash_mesh.visible = false

	if is_inside_tree():
		global_position = pos
		rotation = Vector3(0.0, yaw, 0.0)
	else:
		position = pos
		rotation = Vector3(0.0, yaw, 0.0)

	if is_instance_valid(_rig_pivot):
		_rig_pivot.position = Vector3.ZERO
		_rig_pivot.rotation = Vector3.ZERO
		_rig_pivot.scale = Vector3.ONE
	if is_instance_valid(_body_capsule) and is_instance_valid(_body_col_shape):
		_body_capsule.height = STAND_HEIGHT
		_body_col_shape.position.y = STAND_HEIGHT * 0.5
	if is_instance_valid(_skeleton):
		_skeleton.clear_bones_global_pose_override()
		_ik_active = false
	_clear_grapple_visual()
	_set_hitboxes_enabled(true)
	_current_anim = ""
	_play_anim("Idle", 0.05, 1.0)
	_update_health_bar_visual(1.0, false)
	_apply_weapon_and_skill_visibility()
	if is_instance_valid(_overhead_root):
		_overhead_root.position.y = _overhead_y
		_overhead_root.visible = true


func set_team(new_team: String) -> void:
	team = new_team.to_lower() if new_team != "" else "red"
	team_id = _GameConfig.TEAM_DEFENDERS if team == "blue" else _GameConfig.TEAM_RAIDERS
	_apply_team_materials(team)
	_update_overhead_identity()


func set_nickname(new_name: String) -> void:
	var clean := _PlayerProfileScript.sanitize_nickname(new_name)
	actor_name = clean
	_update_overhead_identity()


func trigger_muzzle_flash() -> void:
	if not is_instance_valid(_muzzle_flash_mesh):
		return
	_muzzle_flash_mesh.visible = true
	_muzzle_flash_mesh.scale = Vector3.ONE * randf_range(0.85, 1.30)
	_muzzle_flash_mesh.rotation.z = randf_range(0.0, TAU)
	_muzzle_flash_timer = 0.055


func is_alive() -> bool:
	return alive and hp > 0.0


func get_eye_position() -> Vector3:
	var base: Vector3 = global_position if is_inside_tree() else position
	return base + Vector3(0.0, _current_height - 0.14, 0.0)


func get_head_world_pos() -> Vector3:
	var base: Vector3 = _get_interp_pos()
	if is_inside_tree() and is_instance_valid(_skeleton) and _head_bone_idx >= 0 and _skeleton.is_inside_tree():
		var pose: Transform3D = _skeleton.global_transform * _skeleton.get_bone_global_pose(_head_bone_idx)
		var world_head: Vector3 = pose.origin + Vector3(0.0, 0.12, 0.0)
		var rel: Vector3 = world_head - base
		if rel.y >= 0.45 and rel.y <= 2.15 and rel.length() <= 2.4:
			return world_head
	return base + Vector3(0.0, clampf(_current_height - 0.17, 0.90, 1.65), 0.0)


func get_muzzle_world_pos() -> Vector3:
	if is_instance_valid(_muzzle_marker) and _muzzle_marker.is_inside_tree():
		return _muzzle_marker.global_position
	var fwd: Vector3 = -global_transform.basis.z.normalized() if is_inside_tree() else Vector3.FORWARD
	var base: Vector3 = global_position if is_inside_tree() else position
	return base + Vector3(0.0, 1.30, 0.0) + fwd * 0.65


func _get_left_hand_world_pos() -> Vector3:
	var base: Vector3 = global_position if is_inside_tree() else position
	if is_inside_tree() and is_instance_valid(_skeleton) and _l_hand_idx >= 0 and _skeleton.is_inside_tree():
		return (_skeleton.global_transform * _skeleton.get_bone_global_pose(_l_hand_idx)).origin
	return base + Vector3(0.0, 1.30, 0.0) - global_basis.x * 0.30 - global_basis.z * 0.20


## Combatant damage entry point:
## In multiplayer, ALWAYS forwards to Host via NetworkManager.request_damage() — NEVER deducts HP locally!
func take_damage(
	amount: float,
	source: String = "bullet",
	_attacker_id: String = "",
	_attacker_name: String = "",
	hit_pos: Vector3 = Vector3.ZERO,
	impulse: Vector3 = Vector3.ZERO,
	is_headshot: bool = false
) -> void:
	if not is_alive() or amount <= 0.0 or source == "fall":
		return
	var net := _net()
	if is_instance_valid(net) and bool(net.call("is_multiplayer")):
		net.call("request_damage", actor_id, amount, source, hit_pos, impulse, is_headshot)
		# Crisp immediate local hit-flash without mutating authoritative HP!
		_hit_flash_timer = 0.11
		_damage_visible_timer = 4.0
		return

	# Offline fallback only (for isolated unit testing when NetworkManager is offline)
	set_network_health(maxf(0.0, hp - amount), (hp - amount) > 0.0)


# ---------------------------------------------------------------------------
# Internal Helpers
# ---------------------------------------------------------------------------
func _find_node_by_type(node: Node, class_str: String) -> Node:
	if node.get_class() == class_str:
		return node
	for child in node.get_children():
		var found := _find_node_by_type(child, class_str)
		if found != null:
			return found
	return null


func _collect_meshes(node: Node, out: Array) -> void:
	if not is_instance_valid(node):
		return
	if node is MeshInstance3D:
		out.append(node)
	for child in node.get_children():
		_collect_meshes(child, out)


func _instantiate_asset_scene(key: String) -> Node3D:
	var al := _assets()
	if is_instance_valid(al) and al.has_method("instantiate_scene"):
		var inst: Variant = al.call("instantiate_scene", key)
		if is_instance_valid(inst) and inst is Node3D:
			return inst as Node3D
	var path: String = _AssetLibraryScript.SCENE_PATHS.get(key, key)
	if ResourceLoader.exists(path):
		var packed := load(path) as PackedScene
		if packed != null:
			var raw: Variant = packed.instantiate()
			if is_instance_valid(raw) and raw is Node3D:
				return raw as Node3D
	return null


func _get_cjk_font() -> Font:
	var al := _assets()
	if is_instance_valid(al) and al.has_method("get_cjk_font"):
		var f: Variant = al.call("get_cjk_font")
		if is_instance_valid(f) and f is Font:
			return f as Font
	var fallback := SystemFont.new()
	fallback.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "SimHei", "Arial"])
	return fallback

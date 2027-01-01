class_name BotRig
extends Node3D
## AAA Rigged Animated Tactical Humanoid Rig for USTC Campus Combat AI Bots.
## Uses real skeletal GLBs from AssetLibrary ("tps_hero" player.glb with 56 clips,
## optional "soldier" Soldier.glb variant + attached real PBR assault rifle).
## Zero blocky programmer art: smooth 0.16s AnimationPlayer crossfades, team PBR
## visor/trim accents preserving detail maps, live Skeleton3D head/muzzle tracking,
## 3D glowing grapple cable, and crisp floating CJK callsign + HP bar.

const _AssetLibraryScript := preload("res://scripts/core/asset_library.gd")
const _WeaponMeshFactory := preload("res://scripts/player/weapon_mesh_factory.gd")

const BLEND_TIME: float = 0.16
const FLINCH_BLEND_TIME: float = 0.08
const TPS_HERO_SCALE: float = 1.12
const SOLDIER_SCALE: float = 0.96
const OVERHEAD_VISIBLE_DIST: float = 35.0
const OVERHEAD_DAMAGED_DIST: float = 65.0
const IK_MAX_DIST_SQ: float = 65.0 * 65.0
const IK_HALF_RATE_DIST_SQ: float = 22.0 * 22.0

# Shared caches across all BotRig instances (eliminates per-bot material/mesh/AnimationLibrary churn!)
static var _shared_team_mats: Dictionary = {}
static var _shared_loop_libs: Dictionary = {}
static var _shared_hit_overlay_mat: ShaderMaterial = null
static var _shared_flash_mesh: SphereMesh = null
static var _shared_flash_mat: StandardMaterial3D = null
static var _shared_cable_mesh: CylinderMesh = null
static var _shared_cable_shader: Shader = null
static var _shared_claw_body_mesh: CylinderMesh = null
static var _shared_claw_spike_mesh: CylinderMesh = null
static var _shared_claw_arm_mesh: BoxMesh = null
static var _shared_claw_gunmetal_mat: StandardMaterial3D = null
static var _shared_claw_titanium_mat: StandardMaterial3D = null
static var _shared_hp_bg_mesh: QuadMesh = null
static var _shared_hp_bg_mat: StandardMaterial3D = null
static var _shared_hp_fill_mesh: QuadMesh = null

var variant: String = "soldier"
var team: String = "red"
var callsign: String = "AI"

var _rig_pivot: Node3D = null
var _model_root: Node3D = null
var _skeleton: Skeleton3D = null
var _anim_player: AnimationPlayer = null
var _weapon_mount: Node3D = null
var _rifle_mesh_node: Node3D = null
var _sniper_mesh_node: Node3D = null
var _weapon_idx: int = 0
var _muzzle_marker: Marker3D = null
var _muzzle_flash_mesh: MeshInstance3D = null
var _muzzle_flash_timer: float = 0.0

var _head_bone_idx: int = -1
var _hand_bone_idx: int = -1
var _spine_bone_idx: int = -1
var _r_arm_idx: int = -1
var _r_forearm_idx: int = -1
var _r_hand_idx: int = -1
var _l_arm_idx: int = -1
var _l_forearm_idx: int = -1
var _l_hand_idx: int = -1
var _head_offset_y: float = 0.0
var _spine_rest_local: Vector3 = Vector3(0.0, 1.26, 0.0)
var _current_anim: String = ""
var _flinch_timer: float = 0.0
var _landing_timer: float = 0.0
var _hit_flash_timer: float = 0.0
var _hit_overlay_active: bool = false
var _aim_weight: float = 1.0
var _crouch_blend: float = 0.0

var _is_dead: bool = false
var _death_progress: float = 0.0
var _death_fall_dir: float = 1.0
var _death_fall_side: float = 0.35

# Untyped Array prevents Release-mode Object::is_class on any freed mesh reference
var _body_meshes: Array = []
var _ik_active: bool = false
var _ik_tick_counter: int = 0
var _cached_cam_dist_sq: float = 100.0
var _lod_check_timer: float = 0.0
var _hp_orient_timer: float = 0.0

# Grapple cable visual (world-space top_level so coordinates never double-transform)
var _grapple_cable: MeshInstance3D = null
var _grapple_cable_mat: ShaderMaterial = null
var _grapple_anchor_claw: Node3D = null
var _grapple_active: bool = false

# Overhead callsign + 3D HP bar
var _overhead_root: Node3D = null
var _callsign_label: Label3D = null
var _hp_bg_mesh: MeshInstance3D = null
var _hp_fill_mesh: MeshInstance3D = null
var _hp_fill_mat: StandardMaterial3D = null
var _hp_ratio: float = 1.0
var _damage_visible_timer: float = 0.0
var _bar_width: float = 0.78


func setup(p_variant: String, p_team: String, p_callsign: String) -> void:
	variant = p_variant if p_variant in ["soldier", "tps_hero"] else "soldier"
	team = p_team
	callsign = p_callsign
	if is_inside_tree():
		_build_rig()


func _ready() -> void:
	_ik_tick_counter = randi() % 2
	_lod_check_timer = randf_range(0.0, 0.14)
	if _rig_pivot == null:
		_build_rig()


func _exit_tree() -> void:
	if is_instance_valid(_skeleton):
		_skeleton.clear_bones_global_pose_override()
	_body_meshes.clear()


func _build_rig() -> void:
	# Clean rebuild if called more than once
	for child in get_children():
		child.queue_free()

	_body_meshes.clear()
	_hit_overlay_active = false
	_ik_active = false
	_skeleton = null
	_anim_player = null
	_head_bone_idx = -1
	_hand_bone_idx = -1
	_spine_bone_idx = -1
	_r_arm_idx = -1
	_r_forearm_idx = -1
	_r_hand_idx = -1
	_l_arm_idx = -1
	_l_forearm_idx = -1
	_l_hand_idx = -1
	_current_anim = ""
	_is_dead = false
	_death_progress = 0.0

	_rig_pivot = Node3D.new()
	_rig_pivot.name = "RigPivot"
	add_child(_rig_pivot)

	# Instantiate verified rigged skeletal GLB from AssetLibrary (default: tactical Soldier.glb)
	var inst: Node3D = _instantiate_asset_scene(variant)
	if inst == null and variant != "soldier":
		variant = "soldier"
		inst = _instantiate_asset_scene("soldier")
	if inst == null:
		variant = "tps_hero"
		inst = _instantiate_asset_scene("tps_hero")

	if inst != null:
		_model_root = inst
		_model_root.name = "CharacterModel"
		if variant == "tps_hero":
			# Verified via bone geometry: player.glb faces +Z, height 1.56m -> scale 1.12 = 1.75m, rot PI faces -Z
			_model_root.scale = Vector3.ONE * TPS_HERO_SCALE
			_model_root.rotation.y = PI
			_head_offset_y = 0.0
		else:
			# Verified via bone geometry: Soldier.glb faces -Z, height 1.83m -> scale 0.96 = 1.75m
			_model_root.scale = Vector3.ONE * SOLDIER_SCALE
			_model_root.rotation.y = 0.0
			_head_offset_y = 0.12
		_rig_pivot.add_child(_model_root)
		_skeleton = _find_node_by_type(_model_root, "Skeleton3D") as Skeleton3D
		_anim_player = _find_node_by_type(_model_root, "AnimationPlayer") as AnimationPlayer
		_ensure_looping_clips()
		_cache_bones()
		_apply_team_materials(team)

	_build_weapon_mount()
	_build_grapple_visual()
	_build_overhead_hud()

	# Start in clean combat idle pose
	_play_anim(_get_idle_anim(), 0.0, 1.0)


func _ensure_looping_clips() -> void:
	if _anim_player == null:
		return
	var loop_names: Array[String] = [
		"Idle", "Idlecombat", "Idlecombatrest",
		"walking_gun", "walking_nogun", "running_gun", "running_nogun", "running_aiming",
		"strafe_front", "strafe_back", "strafe_left", "strafe_right",
		"jump_2_upwards", "jump_3_midair", "jump_4_falling",
		"Walk", "Run",
	]
	for lib_name in _anim_player.get_animation_library_list():
		var orig_lib := _anim_player.get_animation_library(lib_name)
		if orig_lib == null:
			continue
		var needs_clone := false
		for anim_name in loop_names:
			if orig_lib.has_animation(anim_name):
				var a := orig_lib.get_animation(anim_name)
				if a != null and a.loop_mode == Animation.LOOP_NONE:
					needs_clone = true
					break
		if not needs_clone:
			continue
		# Cache one cloned looping AnimationLibrary per (variant, lib_name) across ALL bots!
		var cache_key := "%s::%s" % [variant, str(lib_name)]
		var shared_lib: AnimationLibrary = _shared_loop_libs.get(cache_key, null) as AnimationLibrary
		if shared_lib == null:
			shared_lib = orig_lib.duplicate(true) as AnimationLibrary
			for anim_name in loop_names:
				if shared_lib.has_animation(anim_name):
					var anim := shared_lib.get_animation(anim_name)
					if anim != null and anim.loop_mode == Animation.LOOP_NONE:
						anim.loop_mode = Animation.LOOP_LINEAR
			_shared_loop_libs[cache_key] = shared_lib
		_anim_player.remove_animation_library(lib_name)
		_anim_player.add_animation_library(lib_name, shared_lib)


func _cache_bones() -> void:
	if _skeleton == null:
		return
	var head_candidates: Array[String] = ["mixamorig_Head", "headcore", "head.001", "Head", "head"]
	for bn in head_candidates:
		var idx := _skeleton.find_bone(bn)
		if idx >= 0:
			_head_bone_idx = idx
			break
	var hand_candidates: Array[String] = ["mixamorig_RightHand", "hand.R", "RightHand", "hand_r"]
	for bn in hand_candidates:
		var idx := _skeleton.find_bone(bn)
		if idx >= 0:
			_hand_bone_idx = idx
			break
	var spine_candidates: Array[String] = ["mixamorig_Spine2", "chest", "spine2"]
	for bn in spine_candidates:
		var idx := _skeleton.find_bone(bn)
		if idx >= 0:
			_spine_bone_idx = idx
			break
	_r_arm_idx = _skeleton.find_bone("mixamorig_RightArm")
	_r_forearm_idx = _skeleton.find_bone("mixamorig_RightForeArm")
	_r_hand_idx = _skeleton.find_bone("mixamorig_RightHand")
	_l_arm_idx = _skeleton.find_bone("mixamorig_LeftArm")
	_l_forearm_idx = _skeleton.find_bone("mixamorig_LeftForeArm")
	_l_hand_idx = _skeleton.find_bone("mixamorig_LeftHand")


func _apply_team_materials(p_team: String) -> void:
	if _model_root == null:
		return
	var is_blue := (p_team == "blue")
	var team_key := "blue" if is_blue else "red"
	# Realistic tactical PBR team palettes (shared across all bots of the same team — zero per-bot duplication!):
	# - "blue" allies: USTC Navy Blue / tactical steel tint + crisp cyan visor
	# - "red"/"ffa" enemies: dark tactical Crimson/Charcoal combat gear (NO neon flat red!) + amber visor
	var trim_color: Color = Color(0.0, 0.298, 0.592, 1.0) if is_blue else Color(0.46, 0.12, 0.12, 1.0)
	var textured_tint: Color = Color(0.36, 0.56, 0.92, 1.0) if is_blue else Color(0.54, 0.24, 0.23, 1.0)
	var visor_albedo: Color = Color(0.08, 0.62, 0.88, 1.0) if is_blue else Color(0.84, 0.34, 0.10, 1.0)
	var visor_emissive: Color = Color(0.08, 0.78, 0.98, 1.0) if is_blue else Color(0.95, 0.44, 0.10, 1.0)

	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(_model_root, meshes)
	for mi in meshes:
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

			var cache_key := "%s::%s::%s::%s" % [variant, team_key, "visor" if is_visor else "body", orig_mat_name]
			var mat: StandardMaterial3D = _shared_team_mats.get(cache_key, null) as StandardMaterial3D
			if mat == null:
				if orig_mat is StandardMaterial3D:
					mat = (orig_mat as StandardMaterial3D).duplicate() as StandardMaterial3D
				else:
					mat = StandardMaterial3D.new()
				if is_visor:
					# Clear diffuse texture on visor so dark cracked-glass UV patch doesn't dull team visor glow
					mat.albedo_texture = null
					mat.albedo_color = visor_albedo
					mat.emission_enabled = true
					mat.emission = visor_emissive
					mat.emission_energy_multiplier = 1.48
					mat.roughness = 0.14
					mat.metallic = 0.38
				else:
					# Preserve existing photographic diffuse & normal maps cleanly!
					mat.emission_enabled = false
					if mat.albedo_texture != null:
						mat.albedo_color = textured_tint
						mat.roughness = 0.54
						mat.metallic = 0.30
					else:
						var armored_col := trim_color.lerp(Color(0.18, 0.20, 0.24, 1.0), 0.28)
						mat.albedo_color = armored_col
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


func _build_weapon_mount() -> void:
	_weapon_mount = Node3D.new()
	_weapon_mount.name = "WeaponMount"
	# Tactical shoulder-fired rifle anchor facing -Z (buttstock seated at right shoulder)
	_weapon_mount.position = Vector3(0.18, 1.24, -0.34)
	_rig_pivot.add_child(_weapon_mount)

	# Attach hard-surface CNC-machined QBZ-191 Tactical Rifle & CS/LR4 Precision Sniper (1:1 parity with player viewmodel)
	_rifle_mesh_node = _WeaponMeshFactory.build_tactical_rifle(false)
	if _rifle_mesh_node != null:
		_rifle_mesh_node.name = "QBZ191Rifle"
		_rifle_mesh_node.scale = Vector3.ONE * 0.92
		_rifle_mesh_node.position = Vector3(0.0, -0.17, -0.08)
		_weapon_mount.add_child(_rifle_mesh_node)
	else:
		var fallback_rifle: Node3D = _instantiate_asset_scene("weapon_rifle")
		if fallback_rifle != null:
			fallback_rifle.name = "TacticalRifleFallback"
			fallback_rifle.rotation.y = PI
			fallback_rifle.scale = Vector3.ONE * 0.85
			fallback_rifle.position = Vector3(0.0, -0.14, -0.10)
			_rifle_mesh_node = fallback_rifle
			_weapon_mount.add_child(_rifle_mesh_node)

	_sniper_mesh_node = _WeaponMeshFactory.build_precision_sniper(false)
	if _sniper_mesh_node != null:
		_sniper_mesh_node.name = "CSLR4Sniper"
		_sniper_mesh_node.scale = Vector3.ONE * 0.92
		_sniper_mesh_node.position = Vector3(0.0, -0.17, -0.06)
		_sniper_mesh_node.visible = false
		_weapon_mount.add_child(_sniper_mesh_node)

	_muzzle_marker = Marker3D.new()
	_muzzle_marker.name = "MuzzlePoint"
	_muzzle_marker.position = Vector3(0.0, 0.017, -0.652)
	_weapon_mount.add_child(_muzzle_marker)

	# Shared luminous muzzle flash mesh/material across all bots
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
		_shared_flash_mat.emission_energy_multiplier = 4.5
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
	set_weapon_idx(_weapon_idx)


func set_weapon_idx(idx: int) -> void:
	_weapon_idx = 1 if idx == 1 else 0
	var use_sniper := (_weapon_idx == 1 and is_instance_valid(_sniper_mesh_node))
	if is_instance_valid(_rifle_mesh_node):
		_rifle_mesh_node.visible = not use_sniper
	if is_instance_valid(_sniper_mesh_node):
		_sniper_mesh_node.visible = use_sniper
	if is_instance_valid(_muzzle_marker):
		_muzzle_marker.position = Vector3(0.0, 0.018, -0.764) if use_sniper else Vector3(0.0, 0.017, -0.652)


func get_weapon_idx() -> int:
	return _weapon_idx


func _build_grapple_visual() -> void:
	if _shared_cable_mesh == null:
		_shared_cable_mesh = CylinderMesh.new()
		_shared_cable_mesh.top_radius = 0.017
		_shared_cable_mesh.bottom_radius = 0.017
		_shared_cable_mesh.height = 1.0
		_shared_cable_mesh.radial_segments = 10
		_shared_cable_mesh.rings = 16

	if _shared_cable_shader == null:
		_shared_cable_shader = Shader.new()
		_shared_cable_shader.code = """
shader_type spatial;
render_mode cull_disabled;

uniform float cable_length = 12.0;
uniform vec3 steel_dark : source_color = vec3(0.11, 0.13, 0.16);
uniform vec3 steel_ridge : source_color = vec3(0.56, 0.62, 0.70);
uniform vec3 tension_glint : source_color = vec3(0.78, 0.85, 0.94);

void vertex() {
	float t = clamp(UV.y, 0.0, 1.0);
	float env = sin(t * 3.14159265);
	float taut_vib = env * 0.012 * sin(t * 42.0 + TIME * 85.0);
	VERTEX.x += taut_vib;
}

void fragment() {
	float meters = UV.y * max(cable_length, 1.0);
	float helix_a = sin(meters * 48.0 + UV.x * 18.8495) * 0.5 + 0.5;
	float helix_b = sin(meters * 48.0 - UV.x * 18.8495) * 0.5 + 0.5;
	float strand_ridge = smoothstep(0.32, 0.88, max(helix_a, helix_b * 0.85));
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.4);
	vec3 col = mix(steel_dark, steel_ridge, strand_ridge);
	col = mix(col, tension_glint, fresnel * 0.36);
	ALBEDO = col;
	METALLIC = 0.88;
	ROUGHNESS = mix(0.42, 0.22, strand_ridge);
	SPECULAR = 0.72;
	EMISSION = tension_glint * (0.06 + fresnel * 0.14);
}
"""

	_grapple_cable_mat = ShaderMaterial.new()
	_grapple_cable_mat.shader = _shared_cable_shader

	_grapple_cable = MeshInstance3D.new()
	_grapple_cable.name = "GrappleSteelCable"
	_grapple_cable.mesh = _shared_cable_mesh
	_grapple_cable.material_override = _grapple_cable_mat
	_grapple_cable.top_level = true
	_grapple_cable.visible = false
	_grapple_cable.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_grapple_cable)

	# Compact 3-prong titanium piton claw head (matches player GrappleController)
	if _shared_claw_body_mesh == null:
		_shared_claw_body_mesh = CylinderMesh.new()
		_shared_claw_body_mesh.top_radius = 0.036
		_shared_claw_body_mesh.bottom_radius = 0.048
		_shared_claw_body_mesh.height = 0.14
		_shared_claw_body_mesh.radial_segments = 10
	if _shared_claw_spike_mesh == null:
		_shared_claw_spike_mesh = CylinderMesh.new()
		_shared_claw_spike_mesh.top_radius = 0.005
		_shared_claw_spike_mesh.bottom_radius = 0.032
		_shared_claw_spike_mesh.height = 0.11
		_shared_claw_spike_mesh.radial_segments = 8
	if _shared_claw_arm_mesh == null:
		_shared_claw_arm_mesh = BoxMesh.new()
		_shared_claw_arm_mesh.size = Vector3(0.022, 0.024, 0.14)
	if _shared_claw_gunmetal_mat == null:
		_shared_claw_gunmetal_mat = StandardMaterial3D.new()
		_shared_claw_gunmetal_mat.albedo_color = Color(0.18, 0.20, 0.24)
		_shared_claw_gunmetal_mat.metallic = 0.88
		_shared_claw_gunmetal_mat.roughness = 0.30
	if _shared_claw_titanium_mat == null:
		_shared_claw_titanium_mat = StandardMaterial3D.new()
		_shared_claw_titanium_mat.albedo_color = Color(0.62, 0.66, 0.72)
		_shared_claw_titanium_mat.metallic = 0.92
		_shared_claw_titanium_mat.roughness = 0.22

	_grapple_anchor_claw = Node3D.new()
	_grapple_anchor_claw.name = "GrapplePitonClaw"
	_grapple_anchor_claw.top_level = true
	_grapple_anchor_claw.visible = false
	add_child(_grapple_anchor_claw)

	var c_body := MeshInstance3D.new()
	c_body.mesh = _shared_claw_body_mesh
	c_body.rotation.x = PI * 0.5
	c_body.material_override = _shared_claw_gunmetal_mat
	c_body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_grapple_anchor_claw.add_child(c_body)

	var c_spike := MeshInstance3D.new()
	c_spike.mesh = _shared_claw_spike_mesh
	c_spike.rotation.x = -PI * 0.5
	c_spike.position.z = -0.11
	c_spike.material_override = _shared_claw_titanium_mat
	c_spike.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_grapple_anchor_claw.add_child(c_spike)

	for i in range(3):
		var mount := Node3D.new()
		mount.rotation.z = float(i) * TAU / 3.0
		_grapple_anchor_claw.add_child(mount)
		var arm := MeshInstance3D.new()
		arm.mesh = _shared_claw_arm_mesh
		arm.position = Vector3(0.0, 0.055, -0.055)
		arm.rotation.x = deg_to_rad(28.0)
		arm.material_override = _shared_claw_titanium_mat
		arm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mount.add_child(arm)


func _build_overhead_hud() -> void:
	_overhead_root = Node3D.new()
	_overhead_root.name = "OverheadHUD"
	_overhead_root.position = Vector3(0.0, 2.08, 0.0)
	add_child(_overhead_root)

	var is_blue := (team == "blue")
	var name_col := Color(0.55, 0.86, 1.0, 1.0) if is_blue else Color(1.0, 0.44, 0.40, 1.0)

	_callsign_label = Label3D.new()
	_callsign_label.name = "CallsignLabel"
	_callsign_label.font = _get_cjk_font()
	_callsign_label.text = callsign
	_callsign_label.font_size = 44
	_callsign_label.pixel_size = 0.0042
	_callsign_label.modulate = name_col
	_callsign_label.outline_modulate = Color(0.04, 0.05, 0.08, 0.92)
	_callsign_label.outline_size = 8
	_callsign_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_callsign_label.position = Vector3(0.0, 0.14, 0.0)
	_callsign_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_callsign_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_overhead_root.add_child(_callsign_label)

	# Shared QuadMesh & BG material across all bots
	if _shared_hp_bg_mesh == null:
		_shared_hp_bg_mesh = QuadMesh.new()
		_shared_hp_bg_mesh.size = Vector2(_bar_width + 0.04, 0.088)
	if _shared_hp_bg_mat == null:
		_shared_hp_bg_mat = StandardMaterial3D.new()
		_shared_hp_bg_mat.albedo_color = Color(0.05, 0.06, 0.09, 0.82)
		_shared_hp_bg_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_shared_hp_bg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_shared_hp_bg_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if _shared_hp_fill_mesh == null:
		_shared_hp_fill_mesh = QuadMesh.new()
		_shared_hp_fill_mesh.size = Vector2(_bar_width, 0.058)

	_hp_bg_mesh = MeshInstance3D.new()
	_hp_bg_mesh.name = "HPBarBG"
	_hp_bg_mesh.mesh = _shared_hp_bg_mesh
	_hp_bg_mesh.material_override = _shared_hp_bg_mat
	_hp_bg_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_overhead_root.add_child(_hp_bg_mesh)

	_hp_fill_mat = StandardMaterial3D.new()
	_hp_fill_mat.albedo_color = Color(0.18, 0.72, 1.0, 0.95) if is_blue else Color(0.95, 0.24, 0.22, 0.95)
	_hp_fill_mat.emission_enabled = true
	_hp_fill_mat.emission = _hp_fill_mat.albedo_color
	_hp_fill_mat.emission_energy_multiplier = 0.65
	_hp_fill_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_hp_fill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_hp_fill_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_hp_fill_mesh = MeshInstance3D.new()
	_hp_fill_mesh.name = "HPBarFill"
	_hp_fill_mesh.mesh = _shared_hp_fill_mesh
	_hp_fill_mesh.material_override = _hp_fill_mat
	_hp_fill_mesh.position = Vector3(0.0, 0.0, 0.004)
	_hp_fill_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_hp_bg_mesh.add_child(_hp_fill_mesh)


func _process(delta: float) -> void:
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

	if _is_dead:
		return

	_lod_check_timer -= delta
	if _lod_check_timer <= 0.0:
		_lod_check_timer = 0.14
		_refresh_camera_lod()
	if is_instance_valid(_overhead_root) and _overhead_root.visible:
		_hp_orient_timer -= delta
		if _hp_orient_timer <= 0.0:
			_hp_orient_timer = 0.033
			_orient_hp_bar_to_camera()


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
			_overhead_root.visible = not _is_dead
		return
	_cached_cam_dist_sq = global_position.distance_squared_to(cam.global_position)
	if is_instance_valid(_overhead_root):
		var recently_damaged := (_damage_visible_timer > 0.0) or (_hp_ratio < 0.995)
		var max_dist := OVERHEAD_DAMAGED_DIST if recently_damaged else OVERHEAD_VISIBLE_DIST
		_overhead_root.visible = (_cached_cam_dist_sq <= max_dist * max_dist and _cached_cam_dist_sq >= 1.44)


func _orient_hp_bar_to_camera() -> void:
	if not is_instance_valid(_hp_bg_mesh):
		return
	var vp := get_viewport()
	var cam: Camera3D = vp.get_camera_3d() if vp != null else null
	if is_instance_valid(cam):
		_hp_bg_mesh.global_transform.basis = cam.global_transform.basis.orthonormalized()


func update_health_bar(hp_ratio: float, mark_damaged: bool = false) -> void:
	_hp_ratio = clampf(hp_ratio, 0.0, 1.0)
	if mark_damaged:
		_damage_visible_timer = 6.0
		_hit_flash_timer = 0.11
	if _hp_fill_mesh != null:
		var clamped := maxf(_hp_ratio, 0.001)
		_hp_fill_mesh.scale.x = clamped
		_hp_fill_mesh.position.x = -_bar_width * 0.5 * (1.0 - clamped)
	if _hp_fill_mat != null:
		var is_blue := (team == "blue")
		var col: Color
		if _hp_ratio > 0.55:
			col = Color(0.18, 0.72, 1.0, 0.95) if is_blue else Color(0.95, 0.24, 0.22, 0.95)
		elif _hp_ratio > 0.28:
			col = Color(1.0, 0.72, 0.18, 0.95)
		else:
			col = Color(1.0, 0.16, 0.16, 0.98)
		_hp_fill_mat.albedo_color = col
		_hp_fill_mat.emission = col


func update_animation(
	delta: float,
	local_vel: Vector3,
	is_on_floor: bool,
	is_aiming: bool,
	is_grappling: bool,
	is_dead: bool,
	aim_pitch: float = 0.0,
	is_crouching: bool = false
) -> void:
	if is_dead:
		_update_death_collapse(delta)
		return

	if _flinch_timer > 0.0:
		_flinch_timer = maxf(0.0, _flinch_timer - delta)
	if _landing_timer > 0.0:
		_landing_timer = maxf(0.0, _landing_timer - delta)

	_crouch_blend = lerpf(_crouch_blend, 1.0 if (is_crouching and is_on_floor and not is_grappling) else 0.0, clampf(delta * 14.0, 0.0, 1.0))

	# Keep rig pivot upright smoothly (also recovers procedural Soldier flinch kick & applies crouch drop)
	if _rig_pivot != null:
		_rig_pivot.rotation.x = lerpf(_rig_pivot.rotation.x, -0.08 * _crouch_blend, clampf(delta * 12.0, 0.0, 1.0))
		_rig_pivot.rotation.z = lerpf(_rig_pivot.rotation.z, 0.0, clampf(delta * 12.0, 0.0, 1.0))
		_rig_pivot.position.y = lerpf(_rig_pivot.position.y, -0.32 * _crouch_blend, clampf(delta * 14.0, 0.0, 1.0))
		_rig_pivot.scale.y = lerpf(_rig_pivot.scale.y, 1.0 - 0.14 * _crouch_blend, clampf(delta * 14.0, 0.0, 1.0))
	if is_instance_valid(_overhead_root):
		_overhead_root.position.y = lerpf(2.08, 1.72, _crouch_blend)

	# Choose skeletal clip cleanly with 0.16s crossfade
	if _flinch_timer <= 0.0 and _landing_timer <= 0.0:
		var target_anim := _select_locomotion_clip(local_vel, is_on_floor, is_aiming, is_grappling)
		var speed_scale := _compute_anim_speed_scale(local_vel, is_on_floor, target_anim)
		_play_anim(target_anim, BLEND_TIME, speed_scale)

	_sync_weapon_mount(aim_pitch, delta, is_aiming)
	if variant == "soldier":
		# LOD: skip expensive 2-bone arm IK for distant bots (>65m), half-rate for mid-range (>22m)
		if _cached_cam_dist_sq > IK_MAX_DIST_SQ:
			if _ik_active and is_instance_valid(_skeleton):
				_skeleton.clear_bones_global_pose_override()
				_ik_active = false
		else:
			_ik_tick_counter += 1
			if _cached_cam_dist_sq <= IK_HALF_RATE_DIST_SQ or (_ik_tick_counter & 1) == 0:
				_pose_soldier_arms_for_rifle()
				_ik_active = true


func _select_locomotion_clip(
	local_vel: Vector3,
	is_on_floor: bool,
	is_aiming: bool,
	is_grappling: bool
) -> String:
	var horiz_speed := Vector2(local_vel.x, local_vel.z).length()

	if variant == "soldier":
		if not is_on_floor or is_grappling:
			return "Run"
		if horiz_speed < 0.35:
			return "Idle"
		if horiz_speed >= 4.2:
			return "Run"
		return "Walk"

	# Flagship tps_hero (player.glb, 56 real combat clips!)
	if is_grappling or (not is_on_floor and local_vel.y > 0.85):
		return "jump_2_upwards"
	if not is_on_floor:
		return "jump_4_falling"

	if horiz_speed < 0.35:
		return "Idlecombat"

	# Combat strafing when engaging / moving sideways or backward
	if is_aiming and absf(local_vel.x) > absf(local_vel.z) * 0.72:
		return "strafe_right" if local_vel.x > 0.0 else "strafe_left"
	if local_vel.z > 0.65:
		return "strafe_back"

	if horiz_speed >= 4.35:
		return "running_aiming" if is_aiming else "running_gun"
	return "walking_gun"


func _compute_anim_speed_scale(local_vel: Vector3, is_on_floor: bool, anim_name: String) -> float:
	if not is_on_floor:
		return 0.75 if variant == "soldier" else 1.0
	var horiz_speed := Vector2(local_vel.x, local_vel.z).length()
	if anim_name in ["Idle", "Idlecombat", "Idlecombatrest"]:
		return 1.0
	if variant == "soldier":
		var sign_mult := -1.0 if local_vel.z > 0.7 else 1.0
		if anim_name == "Run":
			return sign_mult * clampf(horiz_speed / 5.2, 0.75, 1.45)
		return sign_mult * clampf(horiz_speed / 2.8, 0.70, 1.45)
	if anim_name in ["running_gun", "running_aiming"]:
		return clampf(horiz_speed / 5.4, 0.82, 1.48)
	if anim_name in ["strafe_left", "strafe_right", "strafe_back"]:
		return clampf(horiz_speed / 3.8, 0.75, 1.45)
	return clampf(horiz_speed / 2.9, 0.75, 1.45)


func _sync_weapon_mount(aim_pitch: float, delta: float, is_aiming: bool = true) -> void:
	if _weapon_mount == null:
		return
	var clamped_pitch := clampf(aim_pitch, -0.65, 0.65)
	if variant == "soldier":
		# Anchor rifle cleanly to upper chest / right shoulder height tracking animated Spine2 bob
		var bob := Vector3.ZERO
		if _skeleton != null and _spine_bone_idx >= 0 and is_inside_tree() and _skeleton.is_inside_tree():
			var sp_world := (_skeleton.global_transform * _skeleton.get_bone_global_pose(_spine_bone_idx)).origin
			var sp_local := _rig_pivot.to_local(sp_world)
			if sp_local.y > 0.8 and sp_local.y < 1.65:
				bob = (sp_local - _spine_rest_local).clamp(Vector3(-0.08, -0.12, -0.08), Vector3(0.08, 0.12, 0.08))
		# Aimed stance raises rifle cleanly to eye/shoulder line; patrol keeps ready low-chest stance
		var base_pos := Vector3(0.18, 1.29, -0.35) if is_aiming else Vector3(0.19, 1.22, -0.32)
		var base_yaw := 0.04 if is_aiming else 0.22
		var base_pitch := clamped_pitch if is_aiming else (clamped_pitch * 0.4 - 0.10)
		_weapon_mount.position = _weapon_mount.position.lerp(base_pos + bob, clampf(delta * 16.0, 0.0, 1.0))
		_weapon_mount.rotation.x = lerpf(_weapon_mount.rotation.x, base_pitch, clampf(delta * 14.0, 0.0, 1.0))
		_weapon_mount.rotation.y = lerpf(_weapon_mount.rotation.y, base_yaw, clampf(delta * 10.0, 0.0, 1.0))
		return

	var target_pos := Vector3(0.24, 1.24, -0.34)
	if _skeleton != null and _hand_bone_idx >= 0 and is_inside_tree() and _skeleton.is_inside_tree():
		var hand_world := (_skeleton.global_transform * _skeleton.get_bone_global_pose(_hand_bone_idx)).origin
		var hand_local := _rig_pivot.to_local(hand_world)
		if hand_local.y > 0.55 and hand_local.y < 1.65 and hand_local.length() < 2.2:
			target_pos = hand_local + Vector3(0.03, 0.04, -0.06)
	_weapon_mount.position = _weapon_mount.position.lerp(target_pos, clampf(delta * 18.0, 0.0, 1.0))
	_weapon_mount.rotation.x = lerpf(_weapon_mount.rotation.x, clamped_pitch, clampf(delta * 14.0, 0.0, 1.0))


func _pose_soldier_arms_for_rifle() -> void:
	if _skeleton == null or _weapon_mount == null or not is_inside_tree() or not _skeleton.is_inside_tree():
		return
	if _r_arm_idx < 0 or _r_forearm_idx < 0 or _r_hand_idx < 0:
		return
	if _l_arm_idx < 0 or _l_forearm_idx < 0 or _l_hand_idx < 0:
		return

	# Clear previous overrides to read clean animated shoulder roots
	_skeleton.clear_bones_global_pose_override()
	var sk_xform: Transform3D = _skeleton.global_transform
	var sk_inv: Transform3D = sk_xform.affine_inverse()

	# Rifle grip targets in world space -> right hand on pistol grip, left hand cradling forward wooden handguard
	var right_grip_world: Vector3 = _weapon_mount.to_global(Vector3(0.02, -0.075, 0.05))
	var left_grip_world: Vector3 = _weapon_mount.to_global(Vector3(-0.02, -0.02, -0.29))
	# Natural tucked-down military shooting elbow poles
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

	# Rotate upper bone from original (p_el - p_sh) to (new_el - p_sh) preserving rest twist cleanly
	var orig_u_dir: Vector3 = (p_el - p_sh).normalized()
	var new_u_dir: Vector3 = (new_el - p_sh).normalized()
	var q_upper: Quaternion = Quaternion(orig_u_dir, new_u_dir)
	var new_upper_basis: Basis = Basis(q_upper) * upper_pose.basis

	# Rotate lower bone from rotated-original forearm vector to (new_ha - new_el)
	var orig_l_dir: Vector3 = (p_ha - p_el).normalized()
	var rot_l_dir: Vector3 = (q_upper * orig_l_dir).normalized()
	var new_l_dir: Vector3 = (new_ha - new_el).normalized()
	var q_lower: Quaternion = Quaternion(rot_l_dir, new_l_dir)
	var new_lower_basis: Basis = Basis(q_lower) * Basis(q_upper) * lower_pose.basis

	# Align hand smoothly with lower arm rotation (no wrist twisting!)
	var new_hand_basis: Basis = Basis(q_lower) * Basis(q_upper) * hand_pose.basis

	_skeleton.set_bone_global_pose_override(upper_idx, Transform3D(new_upper_basis, p_sh), 0.92, true)
	_skeleton.set_bone_global_pose_override(lower_idx, Transform3D(new_lower_basis, new_el), 0.92, true)
	_skeleton.set_bone_global_pose_override(hand_idx, Transform3D(new_hand_basis, new_ha), 0.92, true)


func play_flinch(heavy: bool = false) -> void:
	if _is_dead:
		return
	_damage_visible_timer = 6.0
	_hit_flash_timer = 0.11
	if variant == "tps_hero" and _anim_player != null:
		var clip := "flinch_heavy" if heavy else ("flinch1" if randf() < 0.55 else "flinch2")
		if _anim_player.has_animation(clip):
			_flinch_timer = 0.34 if heavy else 0.26
			_current_anim = ""
			_play_anim(clip, FLINCH_BLEND_TIME, 1.05)
			return
	# Crisp procedural torso kick fallback for Soldier variant
	if _rig_pivot != null:
		_rig_pivot.rotation.x = 0.22 if heavy else 0.13
		_rig_pivot.rotation.z = randf_range(-0.14, 0.14)


func notify_landed(impact_speed: float) -> void:
	if _is_dead or impact_speed < 5.2:
		return
	if variant == "tps_hero" and _anim_player != null and _anim_player.has_animation("jump_5_hardlanding"):
		_landing_timer = 0.32
		_current_anim = ""
		_play_anim("jump_5_hardlanding", 0.10, 1.1)


func set_dead(dead: bool) -> void:
	_is_dead = dead
	if dead:
		_death_progress = 0.0
		_death_fall_dir = 1.0 if randf() < 0.7 else -1.0
		_death_fall_side = randf_range(-0.38, 0.38)
		_hit_flash_timer = 0.0
		if _hit_overlay_active:
			_set_hit_overlay(false)
		clear_grapple_line()
		if is_instance_valid(_skeleton):
			_skeleton.clear_bones_global_pose_override()
			_ik_active = false
		if is_instance_valid(_overhead_root):
			_overhead_root.visible = false
		if is_instance_valid(_anim_player):
			if variant == "tps_hero" and _anim_player.has_animation("flinch_heavy"):
				_anim_player.play("flinch_heavy", 0.08, 0.65)
			else:
				_anim_player.pause()
	else:
		reset_pose()


func _update_death_collapse(delta: float) -> void:
	if _rig_pivot == null or _death_progress >= 1.0:
		return
	_death_progress = minf(1.0, _death_progress + delta * 2.45)
	# Smooth ease-out quadratic fall onto ground
	var eased := 1.0 - pow(1.0 - _death_progress, 2.6)
	_rig_pivot.rotation.x = eased * (PI * 0.47 * _death_fall_dir)
	_rig_pivot.rotation.z = eased * _death_fall_side
	_rig_pivot.position.y = lerpf(0.0, 0.16, eased)


func reset_pose() -> void:
	_is_dead = false
	_death_progress = 0.0
	_flinch_timer = 0.0
	_landing_timer = 0.0
	_hit_flash_timer = 0.0
	_crouch_blend = 0.0
	if _hit_overlay_active:
		_set_hit_overlay(false)
	_current_anim = ""
	if is_instance_valid(_rig_pivot):
		_rig_pivot.position = Vector3.ZERO
		_rig_pivot.rotation = Vector3.ZERO
		_rig_pivot.scale = Vector3.ONE
	if is_instance_valid(_overhead_root):
		_overhead_root.position = Vector3(0.0, 2.08, 0.0)
	update_health_bar(1.0, false)
	clear_grapple_line()
	_play_anim(_get_idle_anim(), 0.05, 1.0)


func trigger_muzzle_flash() -> void:
	if _muzzle_flash_mesh == null:
		return
	_muzzle_flash_mesh.visible = true
	_muzzle_flash_mesh.scale = Vector3.ONE * randf_range(0.85, 1.30)
	_muzzle_flash_mesh.rotation.z = randf_range(0.0, TAU)
	_muzzle_flash_timer = 0.055


func get_head_world_pos() -> Vector3:
	if not is_inside_tree():
		return position + Vector3(0.0, 1.56, 0.0)
	if _skeleton != null and _head_bone_idx >= 0 and _skeleton.is_inside_tree():
		var pose := _skeleton.global_transform * _skeleton.get_bone_global_pose(_head_bone_idx)
		var world_head := pose.origin + Vector3(0.0, _head_offset_y, 0.0)
		# Sanity bound relative to root so head hitbox never detaches on an uninitialized frame
		var rel := world_head - global_position
		if rel.y >= 0.45 and rel.y <= 2.15 and rel.length() <= 2.4:
			return world_head
	return global_position + Vector3(0.0, 1.56, 0.0)


func get_muzzle_world_pos() -> Vector3:
	if _muzzle_marker != null and _muzzle_marker.is_inside_tree():
		return _muzzle_marker.global_position
	var fwd := -global_transform.basis.z.normalized() if is_inside_tree() else Vector3.FORWARD
	var base := global_position if is_inside_tree() else position
	return base + Vector3(0.0, 1.32, 0.0) + fwd * 0.65


func set_grapple_line(from_world: Vector3, to_world: Vector3) -> void:
	if _grapple_cable == null or _grapple_anchor_claw == null:
		return
	var diff := to_world - from_world
	var dist := diff.length()
	if dist < 0.15:
		clear_grapple_line()
		return
	_grapple_active = true
	_grapple_cable.visible = true
	_grapple_anchor_claw.visible = true

	var mid := (from_world + to_world) * 0.5
	var dir := diff / dist
	var up_ref := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.97 else Vector3.RIGHT
	var x_axis := up_ref.cross(dir).normalized()
	var z_axis := dir.cross(x_axis).normalized()
	# CylinderMesh height axis is local +Y -> map Y axis along cable direction
	var basis := Basis(x_axis, dir, z_axis).scaled(Vector3(1.0, dist, 1.0))
	_grapple_cable.global_transform = Transform3D(basis, mid)
	if _grapple_cable_mat != null:
		_grapple_cable_mat.set_shader_parameter("cable_length", dist)
	# Orient titanium piton claw so spike (-Z) embeds into anchor along cable direction
	var claw_basis := Basis(x_axis, z_axis, -dir).orthonormalized()
	_grapple_anchor_claw.global_transform = Transform3D(claw_basis, to_world)


func clear_grapple_line() -> void:
	_grapple_active = false
	if _grapple_cable != null:
		_grapple_cable.visible = false
	if _grapple_anchor_claw != null:
		_grapple_anchor_claw.visible = false


func _get_idle_anim() -> String:
	return "Idle" if variant == "soldier" else "Idlecombat"


func _play_anim(anim_name: String, blend: float, speed_scale: float) -> void:
	if _anim_player == null or anim_name == "":
		return
	if not _anim_player.has_animation(anim_name):
		return
	if _current_anim == anim_name and _anim_player.is_playing():
		_anim_player.speed_scale = speed_scale
		return
	_current_anim = anim_name
	_anim_player.play(anim_name, blend, speed_scale)


func _find_node_by_type(node: Node, class_str: String) -> Node:
	if node.get_class() == class_str:
		return node
	for child in node.get_children():
		var found := _find_node_by_type(child, class_str)
		if found != null:
			return found
	return null


func _collect_meshes(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		out.append(node as MeshInstance3D)
	for child in node.get_children():
		_collect_meshes(child, out)


func _get_asset_library() -> _AssetLibraryScript:
	if is_inside_tree():
		return get_node_or_null("/root/AssetLibrary") as _AssetLibraryScript
	return null


func _instantiate_asset_scene(key: String) -> Node3D:
	var al := _get_asset_library()
	if al != null:
		return al.instantiate_scene(key)
	var path: String = _AssetLibraryScript.SCENE_PATHS.get(key, key)
	if ResourceLoader.exists(path):
		var packed := load(path) as PackedScene
		if packed != null:
			var inst := packed.instantiate()
			if inst is Node3D:
				return inst as Node3D
	return null


func _get_cjk_font() -> Font:
	var al := _get_asset_library()
	if al != null:
		return al.get_cjk_font()
	var fallback := SystemFont.new()
	fallback.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "SimHei", "Arial"])
	return fallback

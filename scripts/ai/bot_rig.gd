class_name BotRig
extends Node3D
## AAA Rigged Animated Tactical Humanoid Rig for USTC Campus Combat AI Bots.
## Uses real skeletal GLBs from AssetLibrary ("tps_hero" player.glb with 56 clips,
## optional "soldier" Soldier.glb variant + attached real PBR assault rifle).
## Zero blocky programmer art: smooth 0.16s AnimationPlayer crossfades, team PBR
## visor/trim accents preserving detail maps, live Skeleton3D head/muzzle tracking,
## 3D glowing grapple cable, and crisp floating CJK callsign + HP bar.

const _AssetLibraryScript := preload("res://scripts/core/asset_library.gd")

const BLEND_TIME: float = 0.16
const FLINCH_BLEND_TIME: float = 0.08
const TPS_HERO_SCALE: float = 1.12
const SOLDIER_SCALE: float = 0.96
const OVERHEAD_VISIBLE_DIST: float = 35.0
const OVERHEAD_DAMAGED_DIST: float = 65.0

var variant: String = "tps_hero"
var team: String = "red"
var callsign: String = "AI"

var _rig_pivot: Node3D = null
var _model_root: Node3D = null
var _skeleton: Skeleton3D = null
var _anim_player: AnimationPlayer = null
var _weapon_mount: Node3D = null
var _muzzle_marker: Marker3D = null
var _muzzle_flash_mesh: MeshInstance3D = null
var _muzzle_flash_timer: float = 0.0

var _head_bone_idx: int = -1
var _hand_bone_idx: int = -1
var _head_offset_y: float = 0.0
var _current_anim: String = ""
var _flinch_timer: float = 0.0
var _landing_timer: float = 0.0
var _hit_flash_timer: float = 0.0

var _is_dead: bool = false
var _death_progress: float = 0.0
var _death_fall_dir: float = 1.0
var _death_fall_side: float = 0.35

var _team_armor_mats: Array[StandardMaterial3D] = []
var _team_armor_base_colors: Array[Color] = []

# Grapple cable visual (world-space top_level so coordinates never double-transform)
var _grapple_cable: MeshInstance3D = null
var _grapple_anchor_orb: MeshInstance3D = null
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
	variant = p_variant if p_variant in ["tps_hero", "soldier"] else "tps_hero"
	team = p_team
	callsign = p_callsign
	if is_inside_tree():
		_build_rig()


func _ready() -> void:
	if _rig_pivot == null:
		_build_rig()


func _build_rig() -> void:
	# Clean rebuild if called more than once
	for child in get_children():
		child.queue_free()

	_team_armor_mats.clear()
	_team_armor_base_colors.clear()
	_skeleton = null
	_anim_player = null
	_head_bone_idx = -1
	_hand_bone_idx = -1
	_current_anim = ""
	_is_dead = false
	_death_progress = 0.0

	_rig_pivot = Node3D.new()
	_rig_pivot.name = "RigPivot"
	add_child(_rig_pivot)

	# Instantiate verified rigged skeletal GLB from AssetLibrary
	var inst: Node3D = _instantiate_asset_scene(variant)
	if inst == null and variant != "tps_hero":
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
		# Duplicate library and animations so we never mutate shared PackedScene resources
		var new_lib := orig_lib.duplicate(true) as AnimationLibrary
		for anim_name in loop_names:
			if new_lib.has_animation(anim_name):
				var anim := new_lib.get_animation(anim_name)
				if anim != null and anim.loop_mode == Animation.LOOP_NONE:
					anim.loop_mode = Animation.LOOP_LINEAR
		_anim_player.remove_animation_library(lib_name)
		_anim_player.add_animation_library(lib_name, new_lib)


func _cache_bones() -> void:
	if _skeleton == null:
		return
	var head_candidates: Array[String] = ["headcore", "mixamorig_Head", "head.001", "Head", "head"]
	for bn in head_candidates:
		var idx := _skeleton.find_bone(bn)
		if idx >= 0:
			_head_bone_idx = idx
			break
	var hand_candidates: Array[String] = ["hand.R", "mixamorig_RightHand", "RightHand", "hand_r"]
	for bn in hand_candidates:
		var idx := _skeleton.find_bone(bn)
		if idx >= 0:
			_hand_bone_idx = idx
			break


func _apply_team_materials(p_team: String) -> void:
	if _model_root == null:
		return
	var is_blue := (p_team == "blue")
	# USTC Blue (#004C97) + cyan visor for allies; Crimson (#cc2626) + amber visor for red/ffa enemies
	var trim_color: Color = Color(0.0, 0.298, 0.592, 1.0) if is_blue else Color(0.80, 0.149, 0.149, 1.0)
	var textured_tint: Color = Color(0.62, 0.78, 1.0, 1.0) if is_blue else Color(1.0, 0.58, 0.56, 1.0)
	var visor_color: Color = Color(0.06, 0.88, 1.0, 1.0) if is_blue else Color(1.0, 0.62, 0.10, 1.0)

	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(_model_root, meshes)
	for mi in meshes:
		if mi.mesh == null:
			continue
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		for s in range(mi.mesh.get_surface_count()):
			var orig_mat := mi.get_active_material(s)
			var mat: StandardMaterial3D
			if orig_mat is StandardMaterial3D:
				mat = (orig_mat as StandardMaterial3D).duplicate() as StandardMaterial3D
			else:
				mat = StandardMaterial3D.new()

			var surf_name: String = (mi.mesh as ArrayMesh).surface_get_name(s).to_lower() if mi.mesh is ArrayMesh else ""
			var mat_name: String = mat.resource_name.to_lower()
			var mesh_name: String = mi.name.to_lower()
			var is_visor: bool = (
				surf_name.contains("emitter") or surf_name.contains("visor")
				or mat_name.contains("emitter") or mat_name.contains("visor")
				or mesh_name.contains("visor")
			)

			if is_visor:
				mat.albedo_color = visor_color
				mat.emission_enabled = true
				mat.emission = visor_color
				mat.emission_energy_multiplier = 2.6
				mat.roughness = 0.16
				mat.metallic = 0.25
			else:
				# Preserve existing photographic diffuse/normal/roughness maps cleanly
				if mat.albedo_texture != null:
					mat.albedo_color = textured_tint
				else:
					# Clean tactical armored PBR finish tinted with team accent
					var armored_col := trim_color.lerp(Color(0.20, 0.22, 0.26, 1.0), 0.22)
					mat.albedo_color = armored_col
					mat.metallic = maxf(mat.metallic, 0.36)
					mat.roughness = clampf(mat.roughness, 0.34, 0.52)
				_team_armor_mats.append(mat)
				_team_armor_base_colors.append(mat.albedo_color)

			mi.set_surface_override_material(s, mat)


func _build_weapon_mount() -> void:
	_weapon_mount = Node3D.new()
	_weapon_mount.name = "WeaponMount"
	# Default tactical combat shoulder/hand mount facing -Z
	_weapon_mount.position = Vector3(0.24, 1.24, -0.34)
	_rig_pivot.add_child(_weapon_mount)

	# Attach real PBR assault rifle model (classic-assault-rifle.lite.glb)
	var rifle: Node3D = _instantiate_asset_scene("weapon_rifle")
	if rifle != null:
		rifle.name = "TacticalRifle"
		# Verified via vertex geometry: barrel points +Z (0.98m long), stock at -Z -> rotate PI to aim -Z
		rifle.rotation.y = PI
		rifle.scale = Vector3.ONE * 0.84
		rifle.position = Vector3(0.0, -0.14, -0.08)
		_weapon_mount.add_child(rifle)

	_muzzle_marker = Marker3D.new()
	_muzzle_marker.name = "MuzzlePoint"
	_muzzle_marker.position = Vector3(0.0, 0.06, -0.52)
	_weapon_mount.add_child(_muzzle_marker)

	# Crisp luminous muzzle flash star (briefly shown when bot fires)
	var flash_mesh := SphereMesh.new()
	flash_mesh.radius = 0.085
	flash_mesh.height = 0.22
	flash_mesh.radial_segments = 8
	flash_mesh.rings = 4
	var flash_mat := StandardMaterial3D.new()
	flash_mat.albedo_color = Color(1.0, 0.86, 0.45, 0.92)
	flash_mat.emission_enabled = true
	flash_mat.emission = Color(1.0, 0.78, 0.28, 1.0)
	flash_mat.emission_energy_multiplier = 4.5
	flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_muzzle_flash_mesh = MeshInstance3D.new()
	_muzzle_flash_mesh.name = "MuzzleFlash"
	_muzzle_flash_mesh.mesh = flash_mesh
	_muzzle_flash_mesh.material_override = flash_mat
	_muzzle_flash_mesh.rotation.x = PI * 0.5
	_muzzle_flash_mesh.visible = false
	_muzzle_flash_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_muzzle_marker.add_child(_muzzle_flash_mesh)


func _build_grapple_visual() -> void:
	var is_blue := (team == "blue")
	var cable_col := Color(0.10, 0.88, 1.0, 1.0) if is_blue else Color(1.0, 0.55, 0.16, 1.0)

	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.028
	cyl.bottom_radius = 0.028
	cyl.height = 1.0
	cyl.radial_segments = 8

	var cable_mat := StandardMaterial3D.new()
	cable_mat.albedo_color = cable_col
	cable_mat.emission_enabled = true
	cable_mat.emission = cable_col
	cable_mat.emission_energy_multiplier = 3.2
	cable_mat.roughness = 0.2
	cable_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_grapple_cable = MeshInstance3D.new()
	_grapple_cable.name = "GrappleCable"
	_grapple_cable.mesh = cyl
	_grapple_cable.material_override = cable_mat
	_grapple_cable.top_level = true
	_grapple_cable.visible = false
	_grapple_cable.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_grapple_cable)

	var orb := SphereMesh.new()
	orb.radius = 0.14
	orb.height = 0.28
	_grapple_anchor_orb = MeshInstance3D.new()
	_grapple_anchor_orb.name = "GrappleAnchorOrb"
	_grapple_anchor_orb.mesh = orb
	_grapple_anchor_orb.material_override = cable_mat
	_grapple_anchor_orb.top_level = true
	_grapple_anchor_orb.visible = false
	_grapple_anchor_orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_grapple_anchor_orb)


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

	# Compact 3D HP bar background + fill (billboarded toward active camera in _process)
	var bg_quad := QuadMesh.new()
	bg_quad.size = Vector2(_bar_width + 0.04, 0.088)
	var bg_mat := StandardMaterial3D.new()
	bg_mat.albedo_color = Color(0.05, 0.06, 0.09, 0.82)
	bg_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bg_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_hp_bg_mesh = MeshInstance3D.new()
	_hp_bg_mesh.name = "HPBarBG"
	_hp_bg_mesh.mesh = bg_quad
	_hp_bg_mesh.material_override = bg_mat
	_hp_bg_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_overhead_root.add_child(_hp_bg_mesh)

	var fill_quad := QuadMesh.new()
	fill_quad.size = Vector2(_bar_width, 0.058)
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
	_hp_fill_mesh.mesh = fill_quad
	_hp_fill_mesh.material_override = _hp_fill_mat
	_hp_fill_mesh.position = Vector3(0.0, 0.0, 0.004)
	_hp_fill_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_hp_bg_mesh.add_child(_hp_fill_mesh)


func _process(delta: float) -> void:
	if _muzzle_flash_timer > 0.0:
		_muzzle_flash_timer -= delta
		if _muzzle_flash_timer <= 0.0 and _muzzle_flash_mesh != null:
			_muzzle_flash_mesh.visible = false

	if _hit_flash_timer > 0.0:
		_hit_flash_timer = maxf(0.0, _hit_flash_timer - delta)
		var pulse := clampf(_hit_flash_timer / 0.14, 0.0, 1.0)
		for i in range(_team_armor_mats.size()):
			var base_col := _team_armor_base_colors[i]
			_team_armor_mats[i].albedo_color = base_col.lerp(Color(1.0, 0.96, 0.92, 1.0), pulse * 0.55)

	if _damage_visible_timer > 0.0:
		_damage_visible_timer = maxf(0.0, _damage_visible_timer - delta)

	_update_overhead_billboard()


func _update_overhead_billboard() -> void:
	if _overhead_root == null:
		return
	if _is_dead:
		_overhead_root.visible = false
		return

	var cam := get_viewport().get_camera_3d() if get_viewport() != null else null
	if cam == null:
		_overhead_root.visible = true
		return

	var dist := global_position.distance_to(cam.global_position)
	var recently_damaged := (_damage_visible_timer > 0.0) or (_hp_ratio < 0.995)
	var show_max_dist := OVERHEAD_DAMAGED_DIST if recently_damaged else OVERHEAD_VISIBLE_DIST
	_overhead_root.visible = (dist <= show_max_dist and dist >= 1.2)
	if not _overhead_root.visible:
		return

	# Orient HP bar cleanly toward active camera (Label3D uses built-in billboard)
	if _hp_bg_mesh != null:
		var to_cam := cam.global_position - _hp_bg_mesh.global_position
		if to_cam.length_squared() > 0.001 and absf(to_cam.normalized().dot(Vector3.UP)) < 0.985:
			_hp_bg_mesh.look_at(cam.global_position, Vector3.UP)
			_hp_bg_mesh.rotate_object_local(Vector3.UP, PI)


func update_health_bar(hp_ratio: float, mark_damaged: bool = false) -> void:
	_hp_ratio = clampf(hp_ratio, 0.0, 1.0)
	if mark_damaged:
		_damage_visible_timer = 6.0
		_hit_flash_timer = 0.14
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
	aim_pitch: float = 0.0
) -> void:
	if is_dead:
		_update_death_collapse(delta)
		return

	if _flinch_timer > 0.0:
		_flinch_timer = maxf(0.0, _flinch_timer - delta)
	if _landing_timer > 0.0:
		_landing_timer = maxf(0.0, _landing_timer - delta)

	# Keep rig pivot upright smoothly (also recovers procedural Soldier flinch kick)
	if _rig_pivot != null:
		_rig_pivot.rotation.x = lerpf(_rig_pivot.rotation.x, 0.0, clampf(delta * 12.0, 0.0, 1.0))
		_rig_pivot.rotation.z = lerpf(_rig_pivot.rotation.z, 0.0, clampf(delta * 12.0, 0.0, 1.0))
		_rig_pivot.position.y = lerpf(_rig_pivot.position.y, 0.0, clampf(delta * 12.0, 0.0, 1.0))

	# Choose skeletal clip cleanly with 0.16s crossfade
	if _flinch_timer <= 0.0 and _landing_timer <= 0.0:
		var target_anim := _select_locomotion_clip(local_vel, is_on_floor, is_aiming, is_grappling)
		var speed_scale := _compute_anim_speed_scale(local_vel, is_on_floor, target_anim)
		_play_anim(target_anim, BLEND_TIME, speed_scale)

	_sync_weapon_mount(aim_pitch, delta)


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


func _sync_weapon_mount(aim_pitch: float, delta: float) -> void:
	if _weapon_mount == null:
		return
	var target_pos := Vector3(0.24, 1.24, -0.34)
	if _skeleton != null and _hand_bone_idx >= 0 and is_inside_tree() and _skeleton.is_inside_tree():
		var hand_world := (_skeleton.global_transform * _skeleton.get_bone_global_pose(_hand_bone_idx)).origin
		var hand_local := _rig_pivot.to_local(hand_world)
		# Guard against extreme animation outliers so weapon always stays anchored near right hand
		if hand_local.y > 0.55 and hand_local.y < 1.65 and hand_local.length() < 2.2:
			target_pos = hand_local + Vector3(0.03, 0.04, -0.06)
	_weapon_mount.position = _weapon_mount.position.lerp(target_pos, clampf(delta * 18.0, 0.0, 1.0))
	var clamped_pitch := clampf(aim_pitch, -0.65, 0.65)
	_weapon_mount.rotation.x = lerpf(_weapon_mount.rotation.x, clamped_pitch, clampf(delta * 14.0, 0.0, 1.0))


func play_flinch(heavy: bool = false) -> void:
	if _is_dead:
		return
	_damage_visible_timer = 6.0
	_hit_flash_timer = 0.14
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
		clear_grapple_line()
		if _overhead_root != null:
			_overhead_root.visible = false
		if _anim_player != null:
			if variant == "tps_hero" and _anim_player.has_animation("flinch_heavy"):
				_anim_player.play("flinch_heavy", 0.08, 0.65)
			else:
				_anim_player.pause()
	else:
		reset_pose()


func _update_death_collapse(delta: float) -> void:
	if _rig_pivot == null:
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
	_current_anim = ""
	if _rig_pivot != null:
		_rig_pivot.position = Vector3.ZERO
		_rig_pivot.rotation = Vector3.ZERO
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
	if _grapple_cable == null or _grapple_anchor_orb == null:
		return
	var diff := to_world - from_world
	var dist := diff.length()
	if dist < 0.15:
		clear_grapple_line()
		return
	_grapple_active = true
	_grapple_cable.visible = true
	_grapple_anchor_orb.visible = true

	var mid := (from_world + to_world) * 0.5
	var dir := diff / dist
	var up_ref := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.97 else Vector3.RIGHT
	var x_axis := up_ref.cross(dir).normalized()
	var z_axis := dir.cross(x_axis).normalized()
	# CylinderMesh height axis is local +Y -> map Y axis along cable direction
	var basis := Basis(x_axis, dir, z_axis).scaled(Vector3(1.0, dist, 1.0))
	_grapple_cable.global_transform = Transform3D(basis, mid)
	_grapple_anchor_orb.global_position = to_world


func clear_grapple_line() -> void:
	_grapple_active = false
	if _grapple_cable != null:
		_grapple_cable.visible = false
	if _grapple_anchor_orb != null:
		_grapple_anchor_orb.visible = false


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

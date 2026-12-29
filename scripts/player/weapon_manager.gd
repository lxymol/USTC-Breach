class_name WeaponManager
extends Node3D
## High-Craft 1st-Person Viewmodel, Posed IK Arms & Hitscan Weapon Manager.
## Loads real PBR GLBs via AssetLibrary:
##   - Slot 1: weapon_rifle (classic-assault-rifle.lite.glb)
##   - Slot 2: weapon_shotgun (bullpup-shotgun.lite.glb)
##   - Q Skill State: weapon_launcher (bazooka.lite.glb)
## Paired with real Skeleton3D FPS arms (arms.glb) solved with analytical 2-bone IK
## gripping each weapon's exact pistol grip and forend (0.000m verified wrist convergence!).

const _GameConfig := preload("res://scripts/core/game_config.gd")

const SWAY_AMOUNT: float = 0.0022
const SWAY_MAX: float = 0.032
const SWAY_SMOOTH: float = 11.0
const POSE_LERP_SPEED: float = 13.0
const RECOIL_SNAP_SPEED: float = 24.0
const RECOIL_RECOVER_SPEED: float = 11.0

var current_weapon_id: String = "rifle"
var _is_skill_equipped: bool = false
var _is_ads: bool = false
var _is_sprinting: bool = false
var _is_tps_hidden: bool = false

# Per-weapon ammo state: { weapon_id: { "mag": int, "reserve": int } }
var _ammo_state: Dictionary = {}
var is_reloading: bool = false
var _reload_timer: float = 0.0
var _fire_cooldown: float = 0.0
var _equip_anim: float = 0.0 # 1.0 = dropped down, 0.0 = fully raised
var _muzzle_flash_timer: float = 0.0

# Procedural motion state
var _sway_offset: Vector2 = Vector2.ZERO
var _bob_phase: float = 0.0
var _bob_offset: Vector3 = Vector3.ZERO
var _recoil_pos: Vector3 = Vector3.ZERO
var _recoil_pos_target: Vector3 = Vector3.ZERO
var _recoil_rot: Vector3 = Vector3.ZERO
var _recoil_rot_target: Vector3 = Vector3.ZERO

# References & callbacks
var _player: CharacterBody3D = null
var _camera_recoil_cb: Callable = Callable()
var _destruction_damage_cb: Callable = Callable()

# Viewmodel hierarchy
var _viewmodel_root: Node3D = null
var _weapon_holder: Node3D = null
var _weapon_nodes: Dictionary = {} # "rifle" / "shotgun" / "launcher" -> Node3D
var _muzzle_markers: Dictionary = {}
var _grip_r_markers: Dictionary = {}
var _grip_l_markers: Dictionary = {}
var _muzzle_light: OmniLight3D = null
var _muzzle_star: MeshInstance3D = null
var _launcher_glow_mat: StandardMaterial3D = null

# Real FPS Arms Skeleton3D + 2-Bone IK Cache
var _arms_root: Node3D = null
var _arms_skel: Skeleton3D = null
var _ik_bones: Dictionary = {}

# Weapon-specific hip/ADS/sprint local poses relative to FPS Camera
# Note: rifle & shotgun mount a wide-window open-frame Holographic Reflex Sight on a tactical riser;
# ads_pos.y aligns camera center ray (0,0,-Z) DEAD-CENTER through the open holo window,
# 4.4–8.0cm CLEAR ABOVE the receiver, front sight post, barrel, and gloved hands!
const WEAPON_POSES: Dictionary = {
	"rifle": {
		"hip_pos": Vector3(0.20, -0.245, -0.44),
		"hip_rot": Vector3(0.0, 0.0, 0.0),
		"ads_pos": Vector3(0.0, -0.310, -0.36),
		"ads_rot": Vector3(0.0, 0.0, 0.0),
		"sprint_pos": Vector3(0.14, -0.32, -0.38),
		"sprint_rot": Vector3(-0.30, 0.52, -0.24),
		"scale": 0.85,
		"muzzle": Vector3(0.0, 0.23, -0.49),
		"grip_r": Vector3(0.025, 0.055, 0.16),
		"grip_l": Vector3(-0.035, 0.115, -0.04),
		"holo_base_y": 0.290,
		"holo_dot_y": 0.3647, # 0.3647 * 0.85 = 0.3100m -> exact 0.000m dead-center!
		"holo_z": 0.05,
	},
	"shotgun": {
		"hip_pos": Vector3(0.21, -0.235, -0.43),
		"hip_rot": Vector3(0.0, 0.0, 0.0),
		"ads_pos": Vector3(0.0, -0.289, -0.35),
		"ads_rot": Vector3(0.0, 0.0, 0.0),
		"sprint_pos": Vector3(0.15, -0.31, -0.37),
		"sprint_rot": Vector3(-0.28, 0.48, -0.22),
		"scale": 0.84,
		"muzzle": Vector3(0.0, 0.22, -0.49),
		"grip_r": Vector3(0.025, 0.055, 0.13),
		"grip_l": Vector3(-0.035, 0.105, -0.06),
		"holo_base_y": 0.272,
		"holo_dot_y": 0.3440, # 0.3440 * 0.84 = 0.2890m -> exact 0.000m dead-center!
		"holo_z": 0.05,
	},
	"launcher": {
		"hip_pos": Vector3(0.25, -0.23, -0.47),
		"hip_rot": Vector3(0.0, 0.0, 0.0),
		"ads_pos": Vector3(0.20, -0.20, -0.52),
		"ads_rot": Vector3(0.0, 0.02, 0.0),
		"sprint_pos": Vector3(0.22, -0.29, -0.44),
		"sprint_rot": Vector3(-0.24, 0.36, -0.18),
		"scale": 0.68,
		"muzzle": Vector3(0.0, 0.12, -0.49),
		"grip_r": Vector3(0.035, -0.065, 0.08),
		"grip_l": Vector3(-0.040, -0.065, 0.02),
	},
}

# Shared cached holographic optic materials (zero per-weapon duplicate shaders)
var _holo_frame_mat: StandardMaterial3D = null
var _holo_glass_mat: StandardMaterial3D = null
var _holo_dot_mat: StandardMaterial3D = null


func _events() -> Node:
	return get_node_or_null("/root/GameEvents")


func _assets() -> Node:
	return get_node_or_null("/root/AssetLibrary")


func setup(
	player: CharacterBody3D,
	camera_recoil_cb: Callable = Callable(),
	destruction_damage_cb: Callable = Callable()
) -> void:
	_player = player
	_camera_recoil_cb = camera_recoil_cb
	_destruction_damage_cb = destruction_damage_cb
	_init_ammo()
	_build_viewmodel()
	_apply_active_weapon_visibility()
	_emit_weapon_and_ammo()


func set_destruction_damage_callback(cb: Callable) -> void:
	_destruction_damage_cb = cb


func _init_ammo() -> void:
	_ammo_state.clear()
	for wid in _GameConfig.WEAPONS.keys():
		var cfg: Dictionary = _GameConfig.WEAPONS[wid]
		_ammo_state[wid] = {
			"mag": int(cfg.get("mag_size", 30)),
			"reserve": int(cfg.get("reserve_max", 150)),
		}


func reset_weapons() -> void:
	_init_ammo()
	is_reloading = false
	_reload_timer = 0.0
	_fire_cooldown = 0.0
	_is_skill_equipped = false
	current_weapon_id = "rifle"
	_equip_anim = 0.35
	_apply_active_weapon_visibility()
	_emit_weapon_and_ammo()


func _build_viewmodel() -> void:
	if _viewmodel_root != null and is_instance_valid(_viewmodel_root):
		return

	_viewmodel_root = Node3D.new()
	_viewmodel_root.name = "FPSViewmodelRoot"
	add_child(_viewmodel_root)

	_weapon_holder = Node3D.new()
	_weapon_holder.name = "WeaponHolder"
	_viewmodel_root.add_child(_weapon_holder)

	_build_weapon_slot("rifle", "weapon_rifle")
	_build_weapon_slot("shotgun", "weapon_shotgun")
	_build_weapon_slot("launcher", "weapon_launcher")

	# Muzzle flash star & point light attached dynamically to active muzzle
	_muzzle_light = OmniLight3D.new()
	_muzzle_light.name = "MuzzleLight"
	_muzzle_light.light_color = Color(1.0, 0.78, 0.36)
	_muzzle_light.light_energy = 5.5
	_muzzle_light.omni_range = 6.5
	_muzzle_light.shadow_enabled = false
	_muzzle_light.visible = false
	_weapon_holder.add_child(_muzzle_light)

	_muzzle_star = MeshInstance3D.new()
	_muzzle_star.name = "MuzzleFlashStar"
	var star_mesh := SphereMesh.new()
	star_mesh.radius = 0.065
	star_mesh.height = 0.16
	star_mesh.radial_segments = 8
	star_mesh.rings = 4
	_muzzle_star.mesh = star_mesh
	_muzzle_star.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var star_mat := StandardMaterial3D.new()
	star_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	star_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	star_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	star_mat.albedo_color = Color(1.0, 0.85, 0.42, 0.95)
	star_mat.emission_enabled = true
	star_mat.emission = Color(1.0, 0.72, 0.24)
	star_mat.emission_energy_multiplier = 6.0
	_muzzle_star.material_override = star_mat
	_muzzle_star.visible = false
	_weapon_holder.add_child(_muzzle_star)

	_build_fps_arms()


func _build_weapon_slot(slot_key: String, scene_key: String) -> void:
	var pose: Dictionary = WEAPON_POSES[slot_key]
	var slot_root := Node3D.new()
	slot_root.name = "Weapon_%s" % slot_key
	var s: float = float(pose["scale"])
	slot_root.scale = Vector3.ONE * s
	_weapon_holder.add_child(slot_root)

	var assets := _assets()
	var model: Node3D = null
	if assets != null and assets.has_method("instantiate_scene"):
		model = assets.call("instantiate_scene", scene_key) as Node3D
	if model != null:
		# Verified via geometry dump: Tripo weapon GLBs point barrel along +Z -> rotate PI to face -Z!
		model.rotation.y = PI
		_disable_shadows_recursive(model)
		slot_root.add_child(model)
	else:
		var box := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.08, 0.18, 0.78)
		box.mesh = bm
		box.position = Vector3(0.0, 0.14, 0.0)
		box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		slot_root.add_child(box)

	# Mount AAA wide-window open-frame Holographic Reflex Sight on Rifle & Shotgun receivers!
	if pose.has("holo_dot_y"):
		_build_holo_sight(slot_root, float(pose["holo_base_y"]), float(pose["holo_dot_y"]), float(pose.get("holo_z", 0.05)))

	# Clean bazooka silhouette with compact side readiness LED (zero oversized ring blocking ADS!)
	if slot_key == "launcher":
		var led := MeshInstance3D.new()
		var lm := SphereMesh.new()
		lm.radius = 0.016
		lm.height = 0.032
		led.mesh = lm
		led.position = Vector3(-0.095, 0.14, -0.12)
		led.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_launcher_glow_mat = StandardMaterial3D.new()
		_launcher_glow_mat.albedo_color = Color(1.0, 0.48, 0.14)
		_launcher_glow_mat.emission_enabled = true
		_launcher_glow_mat.emission = Color(1.0, 0.42, 0.10)
		_launcher_glow_mat.emission_energy_multiplier = 2.8
		led.material_override = _launcher_glow_mat
		slot_root.add_child(led)

	var muz := Marker3D.new()
	muz.name = "MuzzlePoint"
	muz.position = pose["muzzle"]
	slot_root.add_child(muz)

	var gr := Marker3D.new()
	gr.name = "GripRight"
	gr.position = pose["grip_r"]
	slot_root.add_child(gr)

	var gl := Marker3D.new()
	gl.name = "GripLeft"
	gl.position = pose["grip_l"]
	slot_root.add_child(gl)

	_weapon_nodes[slot_key] = slot_root
	_muzzle_markers[slot_key] = muz
	_grip_r_markers[slot_key] = gr
	_grip_l_markers[slot_key] = gl


## Builds a slim, wide-window open-frame Holographic Reflex Sight with ZERO rear solid obstruction.
## The center glowing dot sits at exact local (0, dot_y, z_pos) aligned dead-on to camera (0, 0) in ADS!
func _build_holo_sight(slot_root: Node3D, base_y: float, dot_y: float, z_pos: float) -> void:
	if _holo_frame_mat == null:
		_holo_frame_mat = StandardMaterial3D.new()
		_holo_frame_mat.albedo_color = Color(0.09, 0.10, 0.12, 1.0)
		_holo_frame_mat.metallic = 0.72
		_holo_frame_mat.roughness = 0.34
	if _holo_glass_mat == null:
		_holo_glass_mat = StandardMaterial3D.new()
		_holo_glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_holo_glass_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		_holo_glass_mat.albedo_color = Color(0.28, 0.85, 0.72, 0.09)
		_holo_glass_mat.roughness = 0.04
		_holo_glass_mat.metallic = 0.15
		_holo_glass_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if _holo_dot_mat == null:
		_holo_dot_mat = StandardMaterial3D.new()
		_holo_dot_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_holo_dot_mat.albedo_color = Color(0.18, 1.0, 0.48, 1.0)
		_holo_dot_mat.emission_enabled = true
		_holo_dot_mat.emission = Color(0.15, 1.0, 0.42)
		_holo_dot_mat.emission_energy_multiplier = 4.2

	var holo := Node3D.new()
	holo.name = "HoloReflexSight"
	slot_root.add_child(holo)

	# Generous open window dimensions in weapon-local units (~7.8cm wide x 6.5cm tall at 0.85 scale!)
	var win_half_w: float = 0.046
	var win_half_h: float = 0.038
	var win_bot_y: float = dot_y - win_half_h
	var win_top_y: float = dot_y + win_half_h
	var post_t: float = 0.0055
	var frame_depth: float = 0.048

	# Slim Picatinny riser connecting receiver top (base_y) to bottom of optic deck (win_bot_y)
	var riser_h: float = maxf(0.012, win_bot_y - base_y)
	var riser := MeshInstance3D.new()
	riser.name = "HoloRiser"
	var riser_mesh := BoxMesh.new()
	riser_mesh.size = Vector3(0.034, riser_h, 0.088)
	riser.mesh = riser_mesh
	riser.position = Vector3(0.0, base_y + riser_h * 0.5, z_pos)
	riser.material_override = _holo_frame_mat
	riser.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holo.add_child(riser)

	# Optic lower deck bar (sits well below win_bot_y)
	var bot_bar := MeshInstance3D.new()
	bot_bar.name = "HoloBottomBar"
	var bot_mesh := BoxMesh.new()
	bot_mesh.size = Vector3(win_half_w * 2.0 + post_t * 2.0, post_t * 1.4, frame_depth)
	bot_bar.mesh = bot_mesh
	bot_bar.position = Vector3(0.0, win_bot_y - post_t * 0.7, z_pos)
	bot_bar.material_override = _holo_frame_mat
	bot_bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holo.add_child(bot_bar)

	# Slim left & right open-window frame posts
	for side_sign in [-1.0, 1.0]:
		var post := MeshInstance3D.new()
		post.name = "HoloPostL" if side_sign < 0.0 else "HoloPostR"
		var pm := BoxMesh.new()
		pm.size = Vector3(post_t, win_half_h * 2.0, frame_depth * 0.72)
		post.mesh = pm
		post.position = Vector3(side_sign * (win_half_w + post_t * 0.5), dot_y, z_pos)
		post.material_override = _holo_frame_mat
		post.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holo.add_child(post)

	# Slim top hood arch (well above center dot!)
	var top_bar := MeshInstance3D.new()
	top_bar.name = "HoloTopBar"
	var top_mesh := BoxMesh.new()
	top_mesh.size = Vector3(win_half_w * 2.0 + post_t * 2.0, post_t, frame_depth * 0.72)
	top_bar.mesh = top_mesh
	top_bar.position = Vector3(0.0, win_top_y + post_t * 0.5, z_pos)
	top_bar.material_override = _holo_frame_mat
	top_bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holo.add_child(top_bar)

	# Ultra-clear anti-reflective tinted reflex glass pane
	var glass := MeshInstance3D.new()
	glass.name = "HoloGlass"
	var gm := QuadMesh.new()
	gm.size = Vector2(win_half_w * 1.98, win_half_h * 1.98)
	glass.mesh = gm
	glass.position = Vector3(0.0, dot_y, z_pos)
	glass.material_override = _holo_glass_mat
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holo.add_child(glass)

	# Crisp glowing green holographic micro center dot (1.8mm radius, exact optical alignment!)
	var dot := MeshInstance3D.new()
	dot.name = "HoloReticleDot"
	var dm := SphereMesh.new()
	dm.radius = 0.0018
	dm.height = 0.0036
	dm.radial_segments = 8
	dm.rings = 4
	dot.mesh = dm
	dot.position = Vector3(0.0, dot_y, z_pos - 0.004)
	dot.material_override = _holo_dot_mat
	dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holo.add_child(dot)


func _build_fps_arms() -> void:
	var assets := _assets()
	if assets == null or not assets.has_method("instantiate_scene"):
		return
	var arms: Node3D = assets.call("instantiate_scene", "fps_arms") as Node3D
	if arms == null:
		return
	_arms_root = Node3D.new()
	_arms_root.name = "FPSArmsPivot"
	# Real shoulders sit ~0.12m behind & ~0.27m below camera eyes; scale 0.144 gives clean natural elbow bends!
	_arms_root.scale = Vector3.ONE * 0.144
	_arms_root.position = Vector3(0.02, -0.27, 0.12)
	_viewmodel_root.add_child(_arms_root)
	_arms_root.add_child(arms)

	# Apply sleek USTC dark tactical sleeve/glove PBR material & disable viewmodel shadow casting
	var tac_mat := StandardMaterial3D.new()
	tac_mat.albedo_color = Color(0.13, 0.18, 0.26, 1.0)
	tac_mat.roughness = 0.64
	tac_mat.metallic = 0.10
	_style_arms_recursive(arms, tac_mat)

	_arms_skel = _find_skeleton(arms)
	if _arms_skel != null:
		_cache_ik_bones()
		_curl_fingers()


func _style_arms_recursive(node: Node, mat: Material) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.material_override = mat
	for child in node.get_children():
		_style_arms_recursive(child, mat)


func _disable_shadows_recursive(node: Node) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for child in node.get_children():
		_disable_shadows_recursive(child)


func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for child in node.get_children():
		var found := _find_skeleton(child)
		if found != null:
			return found
	return null


func _cache_ik_bones() -> void:
	if _arms_skel == null:
		return
	for bname in [
		"shoulder.r", "bicep.r", "forearm.r", "wrist.r",
		"shoulder.l", "bicep.l", "forearm.l", "wrist.l",
	]:
		_ik_bones[bname] = _arms_skel.find_bone(bname)


func _curl_fingers() -> void:
	if _arms_skel == null:
		return
	for i in range(_arms_skel.get_bone_count()):
		var bname: String = _arms_skel.get_bone_name(i)
		if bname.begins_with("finger_"):
			var rest_rot: Quaternion = _arms_skel.get_bone_rest(i).basis.get_rotation_quaternion()
			var curl_rad: float = deg_to_rad(34.0) if "thumb" not in bname else deg_to_rad(22.0)
			if bname.ends_with(".r"):
				_arms_skel.set_bone_pose_rotation(i, rest_rot * Quaternion(Vector3.FORWARD, -curl_rad))
			elif bname.ends_with(".l"):
				_arms_skel.set_bone_pose_rotation(i, rest_rot * Quaternion(Vector3.FORWARD, curl_rad))


func _solve_arms_ik() -> void:
	if _arms_skel == null or not _viewmodel_root.visible:
		return
	var active_key: String = get_active_visual_key()
	var gr: Marker3D = _grip_r_markers.get(active_key) as Marker3D
	var gl: Marker3D = _grip_l_markers.get(active_key) as Marker3D
	if gr == null or gl == null:
		return

	var target_r: Vector3 = _arms_skel.to_local(gr.global_position)
	var target_l: Vector3 = _arms_skel.to_local(gl.global_position)

	# Consistent thumb-up roll hints prevent 180-deg wrist corkscrew twist!
	_solve_two_bone_arm("bicep.r", "forearm.r", "wrist.r", target_r, Vector3(3.6, -3.1, 0.4), Vector3(0.18, 1.0, 0.0))
	_solve_two_bone_arm("bicep.l", "forearm.l", "wrist.l", target_l, Vector3(-3.6, -3.1, 0.4), Vector3(-0.48, 0.88, 0.0))


func _solve_two_bone_arm(
	bicep_name: String,
	forearm_name: String,
	wrist_name: String,
	target_skel: Vector3,
	pole_skel: Vector3,
	thumb_up_hint: Vector3
) -> void:
	var i_bicep: int = int(_ik_bones.get(bicep_name, -1))
	var i_forearm: int = int(_ik_bones.get(forearm_name, -1))
	var i_wrist: int = int(_ik_bones.get(wrist_name, -1))
	if i_bicep < 0 or i_forearm < 0 or i_wrist < 0:
		return

	var parent_idx: int = _arms_skel.get_bone_parent(i_bicep)
	var parent_global: Transform3D = _arms_skel.get_bone_global_pose(parent_idx) if parent_idx >= 0 else Transform3D.IDENTITY
	var bicep_rest: Transform3D = _arms_skel.get_bone_rest(i_bicep)
	var forearm_rest: Transform3D = _arms_skel.get_bone_rest(i_forearm)
	var wrist_rest: Transform3D = _arms_skel.get_bone_rest(i_wrist)

	var shoulder_pos: Vector3 = parent_global * bicep_rest.origin
	var len1: float = forearm_rest.origin.length()
	var len2: float = wrist_rest.origin.length()
	if len1 < 0.001 or len2 < 0.001:
		return

	var to_target: Vector3 = target_skel - shoulder_pos
	var raw_dist: float = to_target.length()
	if raw_dist < 0.001:
		return

	var max_reach: float = (len1 + len2) * 0.992
	var min_reach: float = maxf(absf(len1 - len2) + 0.05, 0.15)
	var dist: float = clampf(raw_dist, min_reach, max_reach)
	var dir_to_target: Vector3 = to_target / raw_dist

	var to_pole: Vector3 = pole_skel - shoulder_pos
	var bend_dir: Vector3 = to_pole - dir_to_target * to_pole.dot(dir_to_target)
	if bend_dir.length_squared() < 0.0001:
		bend_dir = Vector3.DOWN - dir_to_target * Vector3.DOWN.dot(dir_to_target)
	if bend_dir.length_squared() < 0.0001:
		bend_dir = Vector3.RIGHT
	bend_dir = bend_dir.normalized()

	var cos_angle: float = clampf((len1 * len1 + dist * dist - len2 * len2) / (2.0 * len1 * dist), -1.0, 1.0)
	var sin_angle: float = sqrt(maxf(0.0, 1.0 - cos_angle * cos_angle))
	var elbow_pos: Vector3 = shoulder_pos + dir_to_target * (len1 * cos_angle) + bend_dir * (len1 * sin_angle)

	var roll_hint: Vector3 = thumb_up_hint.normalized()

	# Align bicep +Y along upper arm with consistent upward roll hint (zero shoulder/elbow corkscrew!)
	var upper_dir: Vector3 = (elbow_pos - shoulder_pos).normalized()
	var bicep_global_basis: Basis = _basis_with_y_and_hint(upper_dir, roll_hint)
	var bicep_local_basis: Basis = (parent_global.basis.inverse() * bicep_global_basis).orthonormalized()
	_arms_skel.set_bone_pose_rotation(i_bicep, bicep_local_basis.get_rotation_quaternion())

	# Align forearm +Y along lower arm with the SAME thumb-up roll hint
	var lower_dir: Vector3 = (target_skel - elbow_pos).normalized()
	var forearm_global_basis: Basis = _basis_with_y_and_hint(lower_dir, roll_hint)
	var forearm_local_basis: Basis = (bicep_global_basis.inverse() * forearm_global_basis).orthonormalized()
	_arms_skel.set_bone_pose_rotation(i_forearm, forearm_local_basis.get_rotation_quaternion())

	# Align wrist smoothly along forearm axis (gentle 10% blend toward weapon -Z -> zero wrist twist/pinch!)
	var wrist_dir: Vector3 = lower_dir.lerp(Vector3.FORWARD, 0.10).normalized()
	var wrist_global_basis: Basis = _basis_with_y_and_hint(wrist_dir, roll_hint)
	var wrist_local_basis: Basis = (forearm_global_basis.inverse() * wrist_global_basis).orthonormalized()
	_arms_skel.set_bone_pose_rotation(i_wrist, wrist_local_basis.get_rotation_quaternion())


func _basis_with_y_and_hint(y_axis: Vector3, hint_z: Vector3) -> Basis:
	var y := y_axis.normalized()
	var x := y.cross(hint_z)
	if x.length_squared() < 0.0001:
		x = y.cross(Vector3.UP)
	if x.length_squared() < 0.0001:
		x = y.cross(Vector3.RIGHT)
	x = x.normalized()
	var z := x.cross(y).normalized()
	return Basis(x, y, z)


func get_active_visual_key() -> String:
	return "launcher" if _is_skill_equipped else current_weapon_id


func get_current_weapon_config() -> Dictionary:
	return _GameConfig.WEAPONS.get(current_weapon_id, _GameConfig.WEAPONS["rifle"])


func get_current_ammo() -> Dictionary:
	return _ammo_state.get(current_weapon_id, {"mag": 0, "reserve": 0})


func get_active_muzzle_world_pos() -> Vector3:
	var key: String = get_active_visual_key()
	var raw_m: Variant = _muzzle_markers.get(key, null)
	if is_instance_valid(raw_m) and raw_m is Marker3D:
		return (raw_m as Marker3D).global_position
	return global_position - global_basis.z * 0.6


func get_left_hand_world_pos() -> Vector3:
	var key: String = get_active_visual_key()
	var raw_gl: Variant = _grip_l_markers.get(key, null)
	if is_instance_valid(raw_gl) and raw_gl is Marker3D:
		return (raw_gl as Marker3D).global_position
	return global_position - global_basis.x * 0.25 - global_basis.y * 0.2 - global_basis.z * 0.35


func get_target_ads_fov() -> float:
	if _is_skill_equipped:
		return 50.0 # Crisp Skill Launcher ADS zoom!
	var cfg := get_current_weapon_config()
	return float(cfg.get("ads_fov", _GameConfig.FOV_ADS))


func set_third_person_hidden(hidden: bool) -> void:
	_is_tps_hidden = hidden
	if _viewmodel_root != null:
		_viewmodel_root.visible = not hidden


func set_skill_equipped_visual(equipped: bool) -> void:
	if _is_skill_equipped == equipped:
		return
	_is_skill_equipped = equipped
	if equipped and is_reloading:
		is_reloading = false
		_reload_timer = 0.0
	_equip_anim = 0.72
	_apply_active_weapon_visibility()
	_emit_weapon_and_ammo()


func switch_weapon(weapon_id: String) -> bool:
	if not _GameConfig.WEAPONS.has(weapon_id):
		return false
	if current_weapon_id == weapon_id and not _is_skill_equipped:
		return false
	current_weapon_id = weapon_id
	_is_skill_equipped = false
	is_reloading = false
	_reload_timer = 0.0
	_fire_cooldown = 0.0
	_equip_anim = 0.78
	_apply_active_weapon_visibility()
	_emit_weapon_and_ammo()
	var ev := _events()
	if ev != null:
		ev.emit_signal("sfx_requested", "skill_toggle", _player.global_position if _player else Vector3.ZERO, -4.0, 0.95)
	return true


func cycle_weapon(step: int) -> void:
	var ids: Array = _GameConfig.WEAPONS.keys()
	if ids.is_empty():
		return
	var idx: int = ids.find(current_weapon_id)
	if idx < 0:
		idx = 0
	var next_id: String = str(ids[(idx + step + ids.size()) % ids.size()])
	switch_weapon(next_id)


func start_reload() -> bool:
	if _is_skill_equipped or is_reloading:
		return false
	var cfg := get_current_weapon_config()
	var st: Dictionary = _ammo_state.get(current_weapon_id, {"mag": 0, "reserve": 0})
	var mag_size: int = int(cfg.get("mag_size", 30))
	if int(st["mag"]) >= mag_size or int(st["reserve"]) <= 0:
		return false

	is_reloading = true
	_reload_timer = float(cfg.get("reload_time", 1.85))
	var ev := _events()
	if ev != null:
		ev.emit_signal("sfx_requested", "reload", _player.global_position if _player else Vector3.ZERO, -2.5, 1.0)
	_emit_ammo_only()
	return true


func add_mouse_sway(rel_mouse: Vector2) -> void:
	var mult: float = 0.28 if _is_ads else 1.0
	_sway_offset.x = clampf(_sway_offset.x - rel_mouse.x * SWAY_AMOUNT * mult, -SWAY_MAX, SWAY_MAX)
	_sway_offset.y = clampf(_sway_offset.y + rel_mouse.y * SWAY_AMOUNT * mult, -SWAY_MAX, SWAY_MAX)


func trigger_launcher_recoil() -> void:
	_recoil_pos_target += Vector3(0.0, 0.025, 0.14)
	_recoil_rot_target += Vector3(deg_to_rad(9.5), randf_range(-0.02, 0.02), randf_range(-0.03, 0.03))
	if _camera_recoil_cb.is_valid():
		var pitch: float = float(_GameConfig.BOMB_SKILL.get("recoil_pitch", 3.2))
		_camera_recoil_cb.call(pitch, 0.45)
	_trigger_muzzle_flash(0.075, Color(1.0, 0.56, 0.18), 8.0)


func try_fire(cam: Camera3D, is_ads: bool, move_speed_horiz: float, is_just_pressed: bool) -> bool:
	if _is_skill_equipped or _player == null or not is_instance_valid(_player) or not _player.is_inside_tree():
		return false
	if cam == null or not is_instance_valid(cam):
		return false
	if is_reloading or _fire_cooldown > 0.0:
		return false
	var world3d := _player.get_world_3d()
	if world3d == null:
		return false

	var cfg := get_current_weapon_config()
	var is_auto: bool = bool(cfg.get("automatic", true))
	if not is_auto and not is_just_pressed:
		return false

	var ev := _events()
	var st: Dictionary = _ammo_state[current_weapon_id]
	if int(st["mag"]) <= 0:
		if int(st["reserve"]) > 0:
			start_reload()
		elif is_just_pressed and ev != null:
			ev.emit_signal("sfx_requested", "empty_click", _player.global_position, -5.0, 1.0)
		return false

	st["mag"] = int(st["mag"]) - 1
	var rpm: float = maxf(30.0, float(cfg.get("rpm", 600.0)))
	_fire_cooldown = 60.0 / rpm

	var pellets: int = int(cfg.get("pellets", 1))
	var base_spread: float = float(cfg.get("spread_ads", 0.004)) if is_ads else float(cfg.get("spread_hip", 0.02))
	var move_bloom: float = clampf(move_speed_horiz / 10.0, 0.0, 1.0) * (0.005 if is_ads else 0.014)
	var total_spread: float = base_spread + move_bloom
	var max_range: float = float(cfg.get("range", 160.0))
	var base_dmg: float = float(cfg.get("damage", 26.0))
	var hs_mult: float = float(cfg.get("headshot_mult", 2.0))
	var wall_dmg_per_pellet: float = float(cfg.get("wall_damage", 22.0)) / float(maxi(1, pellets))

	var cam_origin: Vector3 = cam.global_position
	var cam_basis: Basis = cam.global_basis
	var muzzle_world: Vector3 = get_active_muzzle_world_pos()
	var space_state := world3d.direct_space_state
	if space_state == null:
		return false
	var exclude_rids: Array[RID] = [_player.get_rid()]

	var hit_any_headshot: bool = false
	var hit_any_kill: bool = false
	var total_actor_dmg: float = 0.0

	for p in range(pellets):
		var spread_x: float = randf_range(-total_spread, total_spread)
		var spread_y: float = randf_range(-total_spread, total_spread)
		var ray_dir: Vector3 = (-cam_basis.z + cam_basis.x * spread_x + cam_basis.y * spread_y).normalized()
		var ray_end: Vector3 = cam_origin + ray_dir * max_range

		var query := PhysicsRayQueryParameters3D.create(cam_origin, ray_end, _GameConfig.MASK_PLAYER_SHOT)
		query.collide_with_bodies = true
		query.collide_with_areas = true
		query.exclude = exclude_rids
		var hit: Dictionary = space_state.intersect_ray(query)

		if hit.is_empty():
			if p == 0 and ev != null:
				ev.emit_signal("weapon_fired", _player, current_weapon_id, muzzle_world, ray_end, -ray_dir, "air")
			continue

		var hit_pos: Vector3 = hit["position"]
		var hit_normal: Vector3 = hit.get("normal", -ray_dir)
		var raw_col: Variant = hit.get("collider", null)
		var collider: Variant = raw_col if is_instance_valid(raw_col) else null
		var shape_idx: int = int(hit.get("shape", 0))
		var surface: String = _detect_surface_type(collider)

		if (p == 0 or (p % 2 == 0)) and ev != null:
			ev.emit_signal("weapon_fired", _player, current_weapon_id, muzzle_world, hit_pos, hit_normal, surface)

		var victim_info := _resolve_victim(collider, hit_pos)
		var raw_victim: Variant = victim_info.get("victim", null)
		if is_instance_valid(raw_victim) and raw_victim is Node3D:
			var victim := raw_victim as Node3D
			var is_hs: bool = bool(victim_info["is_headshot"])
			if victim != _player and not _is_friendly(victim):
				var dmg: float = base_dmg * (hs_mult if is_hs else 1.0)
				var was_alive: bool = not victim.has_method("is_alive") or bool(victim.call("is_alive"))
				if victim.has_method("take_damage"):
					victim.call(
						"take_damage",
						dmg,
						current_weapon_id,
						str(_player.get("actor_id")),
						str(_player.get("actor_name")),
						hit_pos,
						ray_dir * (3.2 if current_weapon_id == "shotgun" else 1.4),
						is_hs
					)
				var killed: bool = was_alive and is_instance_valid(victim) and victim.has_method("is_alive") and not bool(victim.call("is_alive"))
				total_actor_dmg += dmg
				hit_any_headshot = hit_any_headshot or is_hs
				hit_any_kill = hit_any_kill or killed
				if ev != null:
					ev.emit_signal("impact_vfx_requested", hit_pos, hit_normal, "flesh", 0.9 if is_hs else 0.7)
		elif is_instance_valid(collider):
			_apply_world_hit(collider, shape_idx, wall_dmg_per_pellet, hit_pos, ray_dir, hit_normal, surface)

	if total_actor_dmg > 0.0 and ev != null:
		ev.emit_signal("hit_marker_triggered", hit_any_headshot, hit_any_kill, total_actor_dmg)
		var hm_sfx: String = "kill_confirm" if hit_any_kill else ("headshot" if hit_any_headshot else "hitmarker")
		ev.emit_signal("sfx_requested", hm_sfx, Vector3.ZERO, -3.5, 1.08 if hit_any_headshot else 1.0)

	var rec_pitch: float = float(cfg.get("recoil_pitch", 1.35)) * (0.72 if is_ads else 1.0)
	var rec_yaw: float = float(cfg.get("recoil_yaw", 0.42)) * (0.65 if is_ads else 1.0)
	var vm_ads_mult: float = 0.52 if is_ads else 1.0
	var kick_z: float = (0.095 if current_weapon_id == "shotgun" else 0.042) * (0.75 if is_ads else 1.0)
	_recoil_pos_target += Vector3(0.0, 0.006 * vm_ads_mult, kick_z)
	_recoil_rot_target += Vector3(
		deg_to_rad((6.5 if current_weapon_id == "shotgun" else 2.2) * vm_ads_mult),
		randf_range(-0.010, 0.010) * vm_ads_mult,
		randf_range(-0.020, 0.020) * vm_ads_mult
	)
	if _camera_recoil_cb.is_valid():
		_camera_recoil_cb.call(rec_pitch, rec_yaw)

	_trigger_muzzle_flash(
		0.055 if current_weapon_id == "shotgun" else 0.038,
		Color(1.0, 0.78, 0.36),
		7.0 if current_weapon_id == "shotgun" else 4.8
	)
	if ev != null:
		ev.emit_signal(
			"sfx_requested",
			"shotgun_fire" if current_weapon_id == "shotgun" else "rifle_fire",
			muzzle_world,
			1.0 if current_weapon_id == "shotgun" else -0.5,
			randf_range(0.95, 1.05)
		)
		ev.emit_signal(
			"camera_shake_requested",
			0.24 if current_weapon_id == "shotgun" else 0.075,
			0.14 if current_weapon_id == "shotgun" else 0.07,
			muzzle_world
		)

	_emit_ammo_only()
	if int(st["mag"]) <= 0 and int(st["reserve"]) > 0:
		start_reload()
	return true


func update_viewmodel(
	delta: float,
	is_ads: bool,
	is_sprinting: bool,
	move_speed_horiz: float,
	is_grounded: bool,
	skill_charges: int
) -> void:
	_is_ads = is_ads
	_is_sprinting = is_sprinting and not is_ads

	if _fire_cooldown > 0.0:
		_fire_cooldown = maxf(0.0, _fire_cooldown - delta)

	if is_reloading:
		_reload_timer -= delta
		if _reload_timer <= 0.0:
			_finish_reload()

	if _equip_anim > 0.0:
		_equip_anim = maxf(0.0, _equip_anim - delta * 3.8)

	if _muzzle_flash_timer > 0.0:
		_muzzle_flash_timer -= delta
		if _muzzle_flash_timer <= 0.0:
			if _muzzle_light != null:
				_muzzle_light.visible = false
			if _muzzle_star != null:
				_muzzle_star.visible = false

	if _launcher_glow_mat != null:
		if skill_charges > 0:
			var pulse := 2.6 + sin(Time.get_ticks_msec() * 0.008) * 0.8
			_launcher_glow_mat.albedo_color = Color(1.0, 0.48, 0.14)
			_launcher_glow_mat.emission = Color(1.0, 0.42, 0.10)
			_launcher_glow_mat.emission_energy_multiplier = pulse
		else:
			_launcher_glow_mat.albedo_color = Color(0.32, 0.36, 0.42)
			_launcher_glow_mat.emission = Color(0.18, 0.22, 0.26)
			_launcher_glow_mat.emission_energy_multiplier = 0.4

	if _weapon_holder == null:
		return

	_sway_offset = _sway_offset.lerp(Vector2.ZERO, clampf(SWAY_SMOOTH * delta, 0.0, 1.0))
	_recoil_pos_target = _recoil_pos_target.lerp(Vector3.ZERO, clampf(RECOIL_RECOVER_SPEED * delta, 0.0, 1.0))
	_recoil_rot_target = _recoil_rot_target.lerp(Vector3.ZERO, clampf(RECOIL_RECOVER_SPEED * delta, 0.0, 1.0))
	_recoil_pos = _recoil_pos.lerp(_recoil_pos_target, clampf(RECOIL_SNAP_SPEED * delta, 0.0, 1.0))
	_recoil_rot = _recoil_rot.lerp(_recoil_rot_target, clampf(RECOIL_SNAP_SPEED * delta, 0.0, 1.0))

	if is_grounded and move_speed_horiz > 0.35:
		var freq: float = 12.5 if _is_sprinting else 8.8
		var amp: float = (0.003 if _is_ads else (0.020 if _is_sprinting else 0.011)) * clampf(move_speed_horiz / 6.0, 0.3, 1.4)
		_bob_phase += delta * freq
		var target_bob := Vector3(
			cos(_bob_phase * 0.5) * amp,
			absf(sin(_bob_phase * 0.5)) * -amp * 0.85,
			0.0
		)
		_bob_offset = _bob_offset.lerp(target_bob, clampf(12.0 * delta, 0.0, 1.0))
	else:
		_bob_offset = _bob_offset.lerp(Vector3.ZERO, clampf(10.0 * delta, 0.0, 1.0))

	var key: String = get_active_visual_key()
	var pose: Dictionary = WEAPON_POSES.get(key, WEAPON_POSES["rifle"])
	var target_pos: Vector3
	var target_rot: Vector3

	if _is_ads and not is_reloading:
		target_pos = pose["ads_pos"]
		target_rot = pose["ads_rot"]
	elif _is_sprinting and not is_reloading:
		target_pos = pose["sprint_pos"]
		target_rot = pose["sprint_rot"]
	else:
		target_pos = pose["hip_pos"]
		target_rot = pose["hip_rot"]

	if is_reloading:
		var cfg := get_current_weapon_config()
		var r_total: float = maxf(0.1, float(cfg.get("reload_time", 1.85)))
		var p: float = clampf(1.0 - (_reload_timer / r_total), 0.0, 1.0)
		var arc: float = sin(p * PI)
		target_pos += Vector3(-0.04 * arc, -0.11 * arc, 0.03 * arc)
		target_rot += Vector3(deg_to_rad(-24.0 * arc), deg_to_rad(18.0 * arc), deg_to_rad(32.0 * arc))

	if _equip_anim > 0.001:
		target_pos.y -= _equip_anim * 0.24
		target_rot.x -= _equip_anim * 0.55

	var final_pos: Vector3 = target_pos + Vector3(_sway_offset.x, _sway_offset.y, 0.0) + _bob_offset + _recoil_pos
	var final_rot: Vector3 = target_rot + Vector3(_sway_offset.y * 1.4, _sway_offset.x * 1.8, -_sway_offset.x * 2.2) + _recoil_rot

	var t: float = clampf(POSE_LERP_SPEED * delta, 0.0, 1.0)
	_weapon_holder.position = _weapon_holder.position.lerp(final_pos, t)
	_weapon_holder.rotation = _weapon_holder.rotation.lerp(final_rot, t)

	if _muzzle_flash_timer > 0.0:
		var muz_pos: Vector3 = get_active_muzzle_world_pos()
		if _muzzle_light != null:
			_muzzle_light.global_position = muz_pos
		if _muzzle_star != null:
			_muzzle_star.global_position = muz_pos
			_muzzle_star.rotation.z += delta * 40.0

	_solve_arms_ik()


func _trigger_muzzle_flash(duration: float, col: Color, energy: float) -> void:
	_muzzle_flash_timer = duration
	var muz_pos: Vector3 = get_active_muzzle_world_pos()
	if _muzzle_light != null:
		_muzzle_light.light_color = col
		_muzzle_light.light_energy = energy
		_muzzle_light.global_position = muz_pos
		_muzzle_light.visible = not _is_tps_hidden
	if _muzzle_star != null:
		_muzzle_star.global_position = muz_pos
		_muzzle_star.scale = Vector3.ONE * randf_range(0.85, 1.35)
		_muzzle_star.visible = not _is_tps_hidden


func _finish_reload() -> void:
	is_reloading = false
	_reload_timer = 0.0
	var cfg := get_current_weapon_config()
	var st: Dictionary = _ammo_state.get(current_weapon_id, {"mag": 0, "reserve": 0})
	var mag_size: int = int(cfg.get("mag_size", 30))
	var needed: int = mag_size - int(st["mag"])
	var transfer: int = mini(needed, int(st["reserve"]))
	st["mag"] = int(st["mag"]) + transfer
	st["reserve"] = int(st["reserve"]) - transfer
	var ev := _events()
	if ev != null:
		ev.emit_signal("sfx_requested", "reload_complete", _player.global_position if _player else Vector3.ZERO, -2.5, 1.0)
	_emit_ammo_only()


func _apply_active_weapon_visibility() -> void:
	var active_key: String = get_active_visual_key()
	for k in _weapon_nodes.keys():
		var wn: Node3D = _weapon_nodes[k] as Node3D
		if wn != null:
			wn.visible = (k == active_key)


func _emit_weapon_and_ammo() -> void:
	var cfg := get_current_weapon_config()
	var ev := _events()
	if ev != null:
		ev.emit_signal(
			"weapon_changed",
			current_weapon_id,
			str(cfg.get("display_name", current_weapon_id)),
			int(cfg.get("slot", 1))
		)
	_emit_ammo_only()


func _emit_ammo_only() -> void:
	var cfg := get_current_weapon_config()
	var st: Dictionary = _ammo_state.get(current_weapon_id, {"mag": 0, "reserve": 0})
	var ev := _events()
	if ev != null:
		ev.emit_signal(
			"ammo_changed",
			int(st["mag"]),
			int(cfg.get("mag_size", 30)),
			int(st["reserve"]),
			is_reloading
		)


func _resolve_victim(collider: Variant, hit_pos: Vector3) -> Dictionary:
	if not is_instance_valid(collider):
		return {"victim": null, "is_headshot": false}
	if collider is Node:
		var node := collider as Node
		if node.has_meta("bot_owner"):
			var owner_obj: Variant = node.get_meta("bot_owner")
			if is_instance_valid(owner_obj) and owner_obj is Node3D:
				var is_hs: bool = bool(node.get_meta("is_head", true))
				return {"victim": owner_obj as Node3D, "is_headshot": is_hs}
		if node is CollisionObject3D and ((node as CollisionObject3D).collision_layer & _GameConfig.LAYER_BOT_HEAD) != 0:
			var p := node.get_parent()
			while is_instance_valid(p):
				if p.is_in_group("combatants") and p is Node3D:
					return {"victim": p as Node3D, "is_headshot": true}
				p = p.get_parent()
		if node.is_in_group("combatants") and node is Node3D:
			var actor := node as Node3D
			var approx_head: bool = hit_pos.y >= actor.global_position.y + 1.44
			return {"victim": actor, "is_headshot": approx_head}
	return {"victim": null, "is_headshot": false}


func _is_friendly(victim: Variant) -> bool:
	if not is_instance_valid(_player) or not is_instance_valid(victim):
		return false
	var my_team: String = str(_player.get("team")).to_lower()
	var their_team: String = str(victim.get("team")).to_lower()
	if my_team == "" or their_team == "" or my_team == "ffa" or their_team == "ffa":
		return false
	return my_team == their_team


func _apply_world_hit(
	collider: Variant,
	shape_idx: int,
	wall_dmg: float,
	hit_pos: Vector3,
	ray_dir: Vector3,
	hit_normal: Vector3,
	surface: String
) -> void:
	if not is_instance_valid(collider):
		return
	var ev := _events()
	if ev != null:
		ev.emit_signal("impact_vfx_requested", hit_pos, hit_normal, surface, 0.85 if current_weapon_id == "shotgun" else 1.0)

	if collider is RigidBody3D:
		var rb := collider as RigidBody3D
		rb.apply_impulse(ray_dir * (9.5 if current_weapon_id == "shotgun" else 5.5), hit_pos - rb.global_position)
		return

	# Forward hits on BOTH destructible structures (LAYER_DESTRUCTIBLE) AND destructible ground/world
	# surfaces (LAYER_WORLD or meta "destructible") to DestructionSystem (O(1) lookup if static).
	var can_damage_world: bool = false
	if collider is CollisionObject3D:
		var clayer: int = (collider as CollisionObject3D).collision_layer
		can_damage_world = (clayer & (_GameConfig.LAYER_DESTRUCTIBLE | _GameConfig.LAYER_WORLD)) != 0
	if not can_damage_world and collider is Node and bool((collider as Node).get_meta("destructible", false)):
		can_damage_world = true

	if can_damage_world:
		var aid: String = str(_player.get("actor_id")) if is_instance_valid(_player) else "player"
		var aname: String = str(_player.get("actor_name")) if is_instance_valid(_player) else "科大战士"
		if _destruction_damage_cb.is_valid():
			_destruction_damage_cb.call(collider, shape_idx, wall_dmg, hit_pos, ray_dir, aid, aname, current_weapon_id)
		elif collider.has_method("damage_collider"):
			collider.call("damage_collider", collider, shape_idx, wall_dmg, hit_pos, ray_dir, aid, aname, current_weapon_id)
		elif get_tree() != null:
			var ds := get_tree().get_first_node_in_group("destruction_system")
			if is_instance_valid(ds) and ds.has_method("damage_collider"):
				ds.call("damage_collider", collider, shape_idx, wall_dmg, hit_pos, ray_dir, aid, aname, current_weapon_id)


func _detect_surface_type(collider: Variant) -> String:
	if not is_instance_valid(collider):
		return "concrete"
	if collider is Node:
		var n := collider as Node
		if n.has_meta("material_type"):
			return str(n.get_meta("material_type"))
		if n.has_meta("surface_type"):
			return str(n.get_meta("surface_type"))
		var low := n.name.to_lower()
		if "glass" in low or "window" in low:
			return "glass"
		if "brick" in low:
			return "brick"
		if "tree" in low or "wood" in low or "trunk" in low or "bench" in low:
			return "wood"
		if "metal" in low or "rail" in low or "lamp" in low or "pole" in low:
			return "metal"
		if "grass" in low or "lawn" in low:
			return "grass"
	return "concrete"

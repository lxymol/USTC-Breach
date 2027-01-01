class_name WeaponManager
extends Node3D
## High-Craft 1st-Person Viewmodel, Posed 2-Bone IK Arms, Tactical Rifle & Precision Sniper,
## and Distinct Per-Skill Hand Gestures:
##   - Slot 1: QBZ-191 Tactical Rifle (tactical-carbine.lite.glb + suppressor, foregrip, PEQ laser, curved-arch reflex)
##   - Slot 2: CS/LR4 Precision Sniper Rifle (marksman-rifle.lite.glb + fluted barrel, muzzle brake, 34mm scope, bipod)
##   - Q Arcane Blast: Symmetric cupped arcane palms cradling glowing plasma orb cleanly BETWEEN both hands + twin-palm force-push cast
##   - F Barrier Wall: Flat architectural blade palms (Vertical) <-> 90° downward levitation palms (Horizontal) + cyan holo frame

const _GameConfig := preload("res://scripts/core/game_config.gd")
const _WeaponMeshFactory := preload("res://scripts/player/weapon_mesh_factory.gd")
const _TuningLoader := preload("res://scripts/player/tuning_loader.gd")

const SWAY_AMOUNT: float = 0.0022
const SWAY_MAX: float = 0.032
const SWAY_SMOOTH: float = 11.0
const POSE_LERP_SPEED: float = 13.0
const RECOIL_SNAP_SPEED: float = 24.0
const RECOIL_RECOVER_SPEED: float = 11.0
const MAX_CASING_POOL: int = 16
const RIFLE_BOLT_DURATION: float = 0.085

static var _arm_ripstop_normal_tex: ImageTexture = null
static var _arm_ripstop_rough_tex: ImageTexture = null

var current_weapon_id: String = "rifle"
var _is_skill_equipped: bool = false
var _is_wall_preview: bool = false
var _is_wall_horizontal: bool = false
var _wall_horiz_blend: float = 0.0
var _sniper_scope_blend: float = 0.0
var _is_ads: bool = false
var _is_sprinting: bool = false
var _is_tps_hidden: bool = false

# Per-weapon ammo state: { weapon_id: { "mag": int, "reserve": int } }
var _ammo_state: Dictionary = {}
var is_reloading: bool = false
var _reload_timer: float = 0.0
var _reload_speed_scale: float = 1.0
var _fire_cooldown: float = 0.0
var _equip_anim: float = 0.0
var _muzzle_flash_timer: float = 0.0
var _cast_thrust_anim: float = 0.0 # Forward palm-thrust impulse on LMB Skill Cast!
var _bolt_cycle_timer: float = 0.0
var _bolt_cycle_duration: float = 0.68
var _breath_phase: float = 0.0
var _tuning_cache: Dictionary = {}
var _weapon_configs_cache: Dictionary = {}
var _glass_penetration_mult: float = 0.88
var _sniper_sway_amp: float = 0.0012
var _rifle_recoil_recovery_rate: float = 8.5
var _last_glass_hit_victim_id: String = ""
var _last_glass_hit_time_msec: int = 0
var _finger_curls_r: Dictionary = {"thumb": 1.0, "index": 1.0, "middle": 1.0, "ring": 1.0, "pinky": 1.0}
var _finger_curls_l: Dictionary = {"thumb": 1.0, "index": 1.0, "middle": 1.0, "ring": 1.0, "pinky": 1.0}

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
var _weapon_nodes: Dictionary = {} # "rifle" / "sniper" / "magic" -> Node3D
var _muzzle_markers: Dictionary = {}
var _grip_r_markers: Dictionary = {}
var _grip_l_markers: Dictionary = {}
var _muzzle_light: OmniLight3D = null
var _muzzle_star: MeshInstance3D = null
var _sniper_bolt_group: Node3D = null
var _sniper_bolt_rest_pos: Vector3 = Vector3(0.010, 0.206, 0.045)
var _sniper_casing_ejected: bool = false
var _rifle_bolt_node: MeshInstance3D = null
var _rifle_bolt_rest_pos: Vector3 = Vector3(0.021, 0.206, 0.012)
var _rifle_bolt_timer: float = 0.0
var _barrel_heat_mats: Dictionary = {}
var _barrel_heat_level: Dictionary = {}
var _ammo_strip_mats: Dictionary = {}
var _ammo_strip_bars: Dictionary = {}
var _ammo_strip_rest_z: Dictionary = {}
var _ammo_strip_lens: Dictionary = {}
var _current_ammo_strip_color: Color = Color(0.18, 0.92, 1.0)
var _casing_pool_root: Node3D = null
var _casing_pool: Array[Dictionary] = []
var _casing_pool_cursor: int = 0
var _forearm_cuff_nodes: Array[Node3D] = []
var _wrist_telemetry_node: Node3D = null
var _q_conduit_nodes: Array[Node3D] = []
var _q_conduit_mat: StandardMaterial3D = null

# Arcane / Quantum Floating Magic Orb Rig (active ONLY in Q Magic State!)
var _magic_orb_pivot: Node3D = null
var _magic_core_mesh: MeshInstance3D = null
var _magic_aura_mesh: MeshInstance3D = null
var _magic_ring_outer: MeshInstance3D = null
var _magic_ring_inner: MeshInstance3D = null
var _magic_motes: Array[MeshInstance3D] = []
var _magic_finger_light: OmniLight3D = null
var _magic_core_mat: ShaderMaterial = null
var _magic_aura_mat: StandardMaterial3D = null
var _magic_ring_outer_mat: ShaderMaterial = null
var _magic_ring_inner_mat: ShaderMaterial = null
var _magic_time: float = 0.0

# Cyan Holographic Architectural Framing Rig (active ONLY in F Barrier Wall Mode!)
var _wall_holo_pivot: Node3D = null
var _wall_holo_mat: StandardMaterial3D = null
var _wall_holo_sheet_mat: ShaderMaterial = null
var _wall_holo_light: OmniLight3D = null

# Real FPS Arms Skeleton3D + 2-Bone IK Cache
var _arms_root: Node3D = null
var _arms_skel: Skeleton3D = null
var _ik_bones: Dictionary = {}
var _finger_bones: Array[Dictionary] = []

# Weapon-specific hip/ADS/sprint local poses relative to FPS Camera.
const WEAPON_POSES: Dictionary = {
	"rifle": {
		"hip_pos": Vector3(0.245, -0.355, -0.45), # AAA tactical lower-right framing (VALORANT/CS2 — optic below horizon!)
		"hip_rot": Vector3(-0.026, 0.038, -0.020),
		"ads_pos": Vector3(0.0, -0.2622, -0.34), # 0.285 * 0.92 = 0.2622m -> razor-clear unobstructed reflex window!
		"ads_rot": Vector3(0.0, 0.0, 0.0),
		"sprint_pos": Vector3(0.18, -0.40, -0.41),
		"sprint_rot": Vector3(-0.28, 0.50, -0.22),
		"scale": 0.92,
		"muzzle": Vector3(0.0, 0.203, -0.63),
		"grip_r": Vector3(0.019, 0.082, 0.142), # Seated flush on right outside face of pistol grip (zero receiver/trigger-guard clip!)
		"grip_l": Vector3(-0.018, 0.158, -0.222), # Cradles left-bottom edge of handguard & angled foregrip cleanly outside rail!
		"optic_base_y": 0.240,
		"optic_dot_y": 0.285,
		"optic_z": 0.02,
	},
	"sniper": {
		"hip_pos": Vector3(0.260, -0.365, -0.47), # AAA tactical lower-right framing (scope cleanly below center line!)
		"hip_rot": Vector3(-0.026, 0.042, -0.020),
		"ads_pos": Vector3(0.0, -0.2650, -0.24), # 0.288 * 0.92 = 0.26496m -> aligned straight into CNC 34mm scope!
		"ads_rot": Vector3(0.0, 0.0, 0.0),
		"sprint_pos": Vector3(0.19, -0.405, -0.42),
		"sprint_rot": Vector3(-0.25, 0.48, -0.20),
		"scale": 0.92,
		"muzzle": Vector3(0.0, 0.204, -0.77),
		"grip_r": Vector3(0.019, 0.084, 0.148), # Seated flush on right outside face of sniper pistol grip (zero receiver clip!)
		"grip_l": Vector3(-0.019, 0.142, -0.220), # Cradles left-bottom edge of OD sniper chassis forend cleanly!
	},
	# Q Magic / F Barrier State: AAA lower-framing (Q orb floats centered BETWEEN both cupped hands; center 70%+ wide open!)
	"magic": {
		"hip_pos": Vector3(0.0, 0.0, 0.0),
		"hip_rot": Vector3(0.0, 0.0, 0.0),
		"ads_pos": Vector3(0.0, 0.0, 0.0),
		"ads_rot": Vector3(0.0, 0.0, 0.0),
		"sprint_pos": Vector3(0.0, -0.04, 0.02),
		"sprint_rot": Vector3(-0.05, 0.0, 0.0),
		"scale": 1.0,
		"muzzle": Vector3(0.0, -0.220, -0.52),
		"grip_r": Vector3(0.225, -0.295, -0.415),
		"grip_l": Vector3(-0.225, -0.295, -0.415),
	},
}

# Shared cached sleek reflex optic materials
var _optic_body_mat: StandardMaterial3D = null
var _optic_glass_mat: StandardMaterial3D = null
var _optic_dot_mat: StandardMaterial3D = null


func _events() -> Node:
	return get_node_or_null("/root/GameEvents")


func _assets() -> Node:
	return get_node_or_null("/root/AssetLibrary")


func _net() -> Node:
	return get_node_or_null("/root/NetworkManager")


func setup(
	player: CharacterBody3D,
	camera_recoil_cb: Callable = Callable(),
	destruction_damage_cb: Callable = Callable()
) -> void:
	_player = player
	_camera_recoil_cb = camera_recoil_cb
	_destruction_damage_cb = destruction_damage_cb
	_refresh_tuning()
	_init_ammo()
	_build_viewmodel()
	_apply_active_weapon_visibility()
	_emit_weapon_and_ammo()


func _refresh_tuning() -> void:
	_tuning_cache = _TuningLoader.load_tuning()
	var combat_cfg: Dictionary = _TuningLoader.get_combat(_tuning_cache)
	_glass_penetration_mult = clampf(float(combat_cfg.get("glass_penetration_mult", 0.88)), 0.1, 1.0)
	_sniper_sway_amp = clampf(float(combat_cfg.get("sniper_sway_amp", 0.0012)), 0.0, 0.02)
	_rifle_recoil_recovery_rate = clampf(float(combat_cfg.get("rifle_recoil_recovery_rate", 8.5)), 2.0, 30.0)
	_weapon_configs_cache.clear()
	for wid in _GameConfig.WEAPONS.keys():
		_weapon_configs_cache[wid] = _TuningLoader.get_weapon(str(wid), _tuning_cache)


func set_destruction_damage_callback(cb: Callable) -> void:
	_destruction_damage_cb = cb


func _init_ammo() -> void:
	_ammo_state.clear()
	for wid in _GameConfig.WEAPONS.keys():
		var cfg: Dictionary = _weapon_configs_cache.get(wid, _GameConfig.WEAPONS[wid])
		_ammo_state[wid] = {
			"mag": int(cfg.get("mag_size", 30)),
			"reserve": int(cfg.get("reserve_max", 150)),
		}


func reset_weapons() -> void:
	_refresh_tuning()
	_init_ammo()
	is_reloading = false
	_reload_timer = 0.0
	_reload_speed_scale = 1.0
	_last_glass_hit_victim_id = ""
	_last_glass_hit_time_msec = 0
	_fire_cooldown = 0.0
	_bolt_cycle_timer = 0.0
	_sniper_casing_ejected = false
	_rifle_bolt_timer = 0.0
	_cast_thrust_anim = 0.0
	_barrel_heat_level.clear()
	_is_skill_equipped = false
	_is_wall_preview = false
	_is_wall_horizontal = false
	_wall_horiz_blend = 0.0
	_sniper_scope_blend = 0.0
	current_weapon_id = "rifle"
	_equip_anim = 0.35
	_reset_sniper_bolt_pose()
	_reset_rifle_bolt_pose()
	_reset_casing_pool()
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

	_build_weapon_slot("rifle", "weapon_tactical_carbine")
	_build_weapon_slot("sniper", "weapon_marksman_rifle")
	_build_magic_slot()
	_build_casing_pool()

	# Muzzle flash star & point light attached dynamically to active firearm muzzle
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


func _build_weapon_slot(slot_key: String, _scene_key: String) -> void:
	var pose: Dictionary = WEAPON_POSES[slot_key]
	var slot_root := Node3D.new()
	slot_root.name = "Weapon_%s" % slot_key
	var s: float = float(pose["scale"])
	slot_root.scale = Vector3.ONE * s
	_weapon_holder.add_child(slot_root)

	# Build crisp hard-surface CNC-machined 3D firearm geometry with 1P diegetic details!
	var model: Node3D = null
	if slot_key == "sniper":
		model = _WeaponMeshFactory.build_precision_sniper(false, true)
	else:
		model = _WeaponMeshFactory.build_tactical_rifle(false, true)
	if model != null:
		slot_root.add_child(model)
		var raw_heat_mat: Variant = model.get_meta("barrel_heat_mat", null)
		if is_instance_valid(raw_heat_mat) and raw_heat_mat is StandardMaterial3D:
			_barrel_heat_mats[slot_key] = raw_heat_mat
		var raw_strip_mat: Variant = model.get_meta("ammo_strip_mat", null)
		var raw_strip_bar: Variant = model.get_meta("ammo_strip_bar", null)
		if is_instance_valid(raw_strip_mat) and raw_strip_mat is Material and is_instance_valid(raw_strip_bar) and raw_strip_bar is MeshInstance3D:
			_ammo_strip_mats[slot_key] = raw_strip_mat
			_ammo_strip_bars[slot_key] = raw_strip_bar
			_ammo_strip_rest_z[slot_key] = float(model.get_meta("ammo_strip_rest_z", 0.04))
			_ammo_strip_lens[slot_key] = float(model.get_meta("ammo_strip_len", 0.092))
		if slot_key == "sniper":
			var raw_bolt: Variant = model.get_meta("bolt_group", null)
			if is_instance_valid(raw_bolt) and raw_bolt is Node3D:
				_sniper_bolt_group = raw_bolt as Node3D
				_sniper_bolt_rest_pos = _sniper_bolt_group.position
		elif slot_key == "rifle":
			var raw_rbolt: Variant = model.get_meta("rifle_bolt_node", null)
			if is_instance_valid(raw_rbolt) and raw_rbolt is MeshInstance3D:
				_rifle_bolt_node = raw_rbolt as MeshInstance3D
				_rifle_bolt_rest_pos = model.get_meta("rifle_bolt_rest", _rifle_bolt_node.position) as Vector3

	# Mount sleek, low-profile contoured curved-arch reflex optic on flat-top Picatinny rail
	if pose.has("optic_dot_y"):
		_build_sleek_reflex_sight(
			slot_root,
			float(pose["optic_base_y"]),
			float(pose["optic_dot_y"]),
			float(pose.get("optic_z", 0.02))
		)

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


## Builds a sleek, realistic low-profile contoured open reflex sight (Trijicon RMR / Holosun / C-MORE style):
## slim anodized gunmetal Picatinny rail clamp + thin curved parabolic arch bezel (only ~3.2mm thick!),
## subtle curved clear AR glass lens, and crisp glowing green 1.5mm holographic micro center dot.
func _build_sleek_reflex_sight(slot_root: Node3D, base_y: float, dot_y: float, z_pos: float) -> void:
	if _optic_body_mat == null:
		_optic_body_mat = StandardMaterial3D.new()
		_optic_body_mat.albedo_color = Color(0.11, 0.12, 0.14, 1.0)
		_optic_body_mat.metallic = 0.78
		_optic_body_mat.roughness = 0.28
	if _optic_glass_mat == null:
		_optic_glass_mat = StandardMaterial3D.new()
		_optic_glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_optic_glass_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		_optic_glass_mat.albedo_color = Color(0.32, 0.88, 0.82, 0.075)
		_optic_glass_mat.roughness = 0.04
		_optic_glass_mat.metallic = 0.18
		_optic_glass_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if _optic_dot_mat == null:
		_optic_dot_mat = StandardMaterial3D.new()
		_optic_dot_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_optic_dot_mat.albedo_color = Color(0.18, 1.0, 0.46, 1.0)
		_optic_dot_mat.emission_enabled = true
		_optic_dot_mat.emission = Color(0.14, 1.0, 0.42)
		_optic_dot_mat.emission_energy_multiplier = 4.4

	var optic := Node3D.new()
	optic.name = "HoloReflexSight"
	slot_root.add_child(optic)

	# Low-profile panoramic arched window geometry
	var arch_rx: float = 0.038 # Horizontal half-radius (~6.5cm wide panoramic open lens!)
	var arch_ry: float = 0.030 # Vertical arch height above optical center
	var deck_y: float = dot_y - 0.025 # Slim lens deck sits well below dot_y and closely hugs receiver!
	var rim_thick: float = 0.0036
	var rim_depth: float = 0.024

	# 1. Ultra-low-profile Picatinny rail clamp strictly BELOW deck_y (NEVER projects into ADS sight picture!)
	var base_h: float = clampf(deck_y - base_y, 0.008, 0.026)
	var base_mi := MeshInstance3D.new()
	base_mi.name = "OpticRailBase"
	var base_mesh := BoxMesh.new()
	base_mesh.size = Vector3(0.030, base_h, 0.052)
	base_mi.mesh = base_mesh
	base_mi.position = Vector3(0.0, deck_y - 0.0055 - base_h * 0.5, z_pos)
	base_mi.material_override = _optic_body_mat
	base_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	optic.add_child(base_mi)

	# Sleek curved cradle deck beneath the lens (flush with zero rearward obstruction!)
	var deck := MeshInstance3D.new()
	deck.name = "OpticDeck"
	var deck_mesh := BoxMesh.new()
	deck_mesh.size = Vector3(arch_rx * 2.0 + rim_thick * 2.0, 0.0055, rim_depth * 1.35)
	deck.mesh = deck_mesh
	deck.position = Vector3(0.0, deck_y - 0.0025, z_pos)
	deck.material_override = _optic_body_mat
	deck.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	optic.add_child(deck)

	# 2. Ultra-slim curved contoured arch bezel (12 smooth segments hugging an open reflex arch!)
	var arch_mesh := _build_curved_arch_mesh(arch_rx, arch_ry, deck_y - dot_y, rim_thick, rim_depth, 14)
	var arch_mi := MeshInstance3D.new()
	arch_mi.name = "OpticCurvedArch"
	arch_mi.mesh = arch_mesh
	arch_mi.position = Vector3(0.0, dot_y, z_pos)
	arch_mi.material_override = _optic_body_mat
	arch_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	optic.add_child(arch_mi)

	# 3. Contoured anti-reflective curved clear glass lens (matches arch outline cleanly!)
	var glass_mesh := _build_arch_lens_mesh(arch_rx - 0.0005, arch_ry - 0.0005, deck_y - dot_y, 14)
	var glass := MeshInstance3D.new()
	glass.name = "HoloGlass"
	glass.mesh = glass_mesh
	glass.position = Vector3(0.0, dot_y, z_pos)
	glass.material_override = _optic_glass_mat
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	optic.add_child(glass)

	# 4. Crisp glowing emerald micro reflex center dot (1.5mm radius, exact optical alignment!)
	var dot := MeshInstance3D.new()
	dot.name = "HoloReticleDot"
	var dm := SphereMesh.new()
	dm.radius = 0.0015
	dm.height = 0.0030
	dm.radial_segments = 8
	dm.rings = 4
	dot.mesh = dm
	dot.position = Vector3(0.0, dot_y, z_pos - 0.002)
	dot.material_override = _optic_dot_mat
	dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	optic.add_child(dot)

	# Subtle holographic flanking micro-ticks for fast ADS target framing without obstructing window
	for sx: float in [-1.0, 1.0]:
		var tick := MeshInstance3D.new()
		tick.name = "HoloReticleTick"
		var tm := BoxMesh.new()
		tm.size = Vector3(0.0042, 0.0009, 0.0008)
		tick.mesh = tm
		tick.position = Vector3(sx * 0.0068, dot_y, z_pos - 0.002)
		tick.material_override = _optic_dot_mat
		tick.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		optic.add_child(tick)


## Procedurally generates a smooth thin contoured curved-arch bezel ArrayMesh (no blocky square corners!).
func _build_curved_arch_mesh(rx: float, ry: float, bot_off_y: float, thick: float, depth: float, segs: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hz: float = depth * 0.5
	# Build profile points along inner & outer arch from right base -> top curve -> left base
	var inner_pts: Array[Vector2] = []
	var outer_pts: Array[Vector2] = []
	inner_pts.append(Vector2(rx, bot_off_y))
	outer_pts.append(Vector2(rx + thick, bot_off_y))
	for i in range(segs + 1):
		var a: float = float(i) / float(segs) * PI
		var ca: float = cos(a)
		var sa: float = sin(a)
		inner_pts.append(Vector2(ca * rx, sa * ry))
		outer_pts.append(Vector2(ca * (rx + thick), sa * (ry + thick)))
	inner_pts.append(Vector2(-rx, bot_off_y))
	outer_pts.append(Vector2(-(rx + thick), bot_off_y))

	for i in range(inner_pts.size() - 1):
		var i0 := inner_pts[i]
		var i1 := inner_pts[i + 1]
		var o0 := outer_pts[i]
		var o1 := outer_pts[i + 1]
		# Front face (+Z)
		_add_quad(st, Vector3(i0.x, i0.y, hz), Vector3(o0.x, o0.y, hz), Vector3(o1.x, o1.y, hz), Vector3(i1.x, i1.y, hz))
		# Back face (-Z)
		_add_quad(st, Vector3(o0.x, o0.y, -hz), Vector3(i0.x, i0.y, -hz), Vector3(i1.x, i1.y, -hz), Vector3(o1.x, o1.y, -hz))
		# Outer rim
		_add_quad(st, Vector3(o0.x, o0.y, hz), Vector3(o0.x, o0.y, -hz), Vector3(o1.x, o1.y, -hz), Vector3(o1.x, o1.y, hz))
		# Inner rim
		_add_quad(st, Vector3(i0.x, i0.y, -hz), Vector3(i0.x, i0.y, hz), Vector3(i1.x, i1.y, hz), Vector3(i1.x, i1.y, -hz))
	st.generate_normals()
	return st.commit()


func _build_arch_lens_mesh(rx: float, ry: float, bot_off_y: float, segs: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var center := Vector3(0.0, bot_off_y * 0.4, 0.0)
	var rim: Array[Vector3] = []
	rim.append(Vector3(rx, bot_off_y, 0.0))
	for i in range(segs + 1):
		var a: float = float(i) / float(segs) * PI
		rim.append(Vector3(cos(a) * rx, sin(a) * ry, 0.0))
	rim.append(Vector3(-rx, bot_off_y, 0.0))
	for i in range(rim.size() - 1):
		st.add_vertex(center)
		st.add_vertex(rim[i])
		st.add_vertex(rim[i + 1])
	st.generate_normals()
	return st.commit()


func _add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)
	st.add_vertex(a)
	st.add_vertex(c)
	st.add_vertex(d)


## Builds the Q Arcane/Quantum Magic Channeling Rig: Floating Swirling Plasma Core +
## Dual Counter-Rotating Translucent Arcane Rune Rings + Orbiting Energy Motes + Warm Finger Light!
## ZERO bazooka or metal weapon geometry!
func _build_magic_slot() -> void:
	var slot_root := Node3D.new()
	slot_root.name = "Weapon_magic"
	_weapon_holder.add_child(slot_root)

	_magic_orb_pivot = Node3D.new()
	_magic_orb_pivot.name = "ArcaneHandOrbPivot"
	_magic_orb_pivot.position = Vector3(0.245, -0.165, -0.50)
	slot_root.add_child(_magic_orb_pivot)

	# 1. Translucent Layered Quantum Plasma Core (deep azure-cyan vortex + warm golden Fresnel rim; center stays clear!)
	var core_shader := Shader.new()
	core_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

uniform vec3 color_deep : source_color = vec3(0.06, 0.34, 0.68);
uniform vec3 color_cyan : source_color = vec3(0.16, 0.78, 0.96);
uniform vec3 color_gold : source_color = vec3(1.0, 0.78, 0.28);
uniform float power : hint_range(0.0, 2.5) = 1.15;

void fragment() {
	vec3 n = normalize(NORMAL);
	vec3 v = normalize(VIEW);
	float ndv = clamp(dot(n, v), 0.0, 1.0);
	float fres = pow(1.0 - ndv, 2.4);
	float swirl_a = sin(UV.x * 20.0 + TIME * 5.8 + sin(UV.y * 14.0 - TIME * 4.4) * 1.9) * 0.5 + 0.5;
	float swirl_b = cos(UV.y * 24.0 - TIME * 6.2 + UV.x * 12.0) * 0.5 + 0.5;
	float filament = smoothstep(0.55, 0.94, swirl_a * 0.62 + swirl_b * 0.38);
	vec3 col = mix(color_deep, color_cyan, smoothstep(0.18, 0.85, filament * 0.75 + fres * 0.45));
	col = mix(col, color_gold, clamp(fres * 0.82 + filament * fres * 0.35, 0.0, 1.0));
	ALBEDO = clamp(col * (0.92 + 0.38 * power), vec3(0.0), vec3(1.38));
	float center_alpha = mix(0.38, 0.55, filament);
	ALPHA = clamp(mix(center_alpha, 0.78, fres) * clamp(power, 0.28, 1.15), 0.0, 0.82);
}
"""
	_magic_core_mat = ShaderMaterial.new()
	_magic_core_mat.shader = core_shader

	_magic_core_mesh = MeshInstance3D.new()
	_magic_core_mesh.name = "HoloGlass" # Marked translucent so ADS opaque-obstruction check ignores it!
	var cm := SphereMesh.new()
	cm.radius = 0.050
	cm.height = 0.100
	cm.radial_segments = 18
	cm.rings = 10
	_magic_core_mesh.mesh = cm
	_magic_core_mesh.material_override = _magic_core_mat
	_magic_core_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_magic_orb_pivot.add_child(_magic_core_mesh)

	# 1b. Soft glowing plasma corona halo shell around the core (controlled alpha & emission!)
	_magic_aura_mat = StandardMaterial3D.new()
	_magic_aura_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_magic_aura_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_magic_aura_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_magic_aura_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_magic_aura_mat.albedo_color = Color(0.16, 0.72, 0.96, 0.14)
	_magic_aura_mat.emission_enabled = true
	_magic_aura_mat.emission = Color(0.18, 0.76, 0.98)
	_magic_aura_mat.emission_energy_multiplier = 1.8
	_magic_aura_mesh = MeshInstance3D.new()
	_magic_aura_mesh.name = "HoloGlass"
	var am := SphereMesh.new()
	am.radius = 0.076
	am.height = 0.152
	am.radial_segments = 14
	am.rings = 8
	_magic_aura_mesh.mesh = am
	_magic_aura_mesh.material_override = _magic_aura_mat
	_magic_aura_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_magic_orb_pivot.add_child(_magic_aura_mesh)

	# 2. Dual Counter-Rotating Translucent Geometric Arcane Rune Rings (Apple Metal safe smoothstep!)
	var rune_shader := Shader.new()
	rune_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

uniform vec3 rune_color : source_color = vec3(0.28, 0.92, 1.0);
uniform float spin_speed = 2.8;
uniform float alpha_mult = 0.72;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float ang = atan(p.y, p.x) + TIME * spin_speed;
	float r_out = 1.0 - smoothstep(0.008, 0.036, abs(r - 0.88));
	float r_in = 1.0 - smoothstep(0.007, 0.028, abs(r - 0.64));
	float ticks = step(0.42, sin(ang * 16.0)) * (1.0 - smoothstep(0.012, 0.072, abs(r - 0.76)));
	float star = 1.0 - smoothstep(0.006, 0.024, abs(r * cos(mod(ang, 1.0471975) - 0.5235987) - 0.55));
	float mask = clamp(r_out + r_in * 0.85 + ticks * 0.95 + star * 0.68, 0.0, 1.0);
	mask *= (1.0 - smoothstep(0.92, 1.0, r));
	ALBEDO = rune_color * 1.85;
	ALPHA = mask * clamp(alpha_mult, 0.0, 0.78);
}
"""
	_magic_ring_outer_mat = ShaderMaterial.new()
	_magic_ring_outer_mat.shader = rune_shader
	_magic_ring_outer_mat.set_shader_parameter("rune_color", Vector3(0.26, 0.92, 1.0))
	_magic_ring_outer_mat.set_shader_parameter("spin_speed", 2.8)

	_magic_ring_inner_mat = ShaderMaterial.new()
	_magic_ring_inner_mat.shader = rune_shader
	_magic_ring_inner_mat.set_shader_parameter("rune_color", Vector3(1.0, 0.82, 0.34))
	_magic_ring_inner_mat.set_shader_parameter("spin_speed", -4.2)

	var ring_q1 := QuadMesh.new()
	ring_q1.size = Vector2(0.240, 0.240)
	_magic_ring_outer = MeshInstance3D.new()
	_magic_ring_outer.name = "HoloGlass"
	_magic_ring_outer.mesh = ring_q1
	_magic_ring_outer.material_override = _magic_ring_outer_mat
	_magic_ring_outer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_magic_orb_pivot.add_child(_magic_ring_outer)

	var ring_q2 := QuadMesh.new()
	ring_q2.size = Vector2(0.176, 0.176)
	_magic_ring_inner = MeshInstance3D.new()
	_magic_ring_inner.name = "HoloGlass"
	_magic_ring_inner.mesh = ring_q2
	_magic_ring_inner.rotation = Vector3(deg_to_rad(56.0), deg_to_rad(28.0), 0.0)
	_magic_ring_inner.material_override = _magic_ring_inner_mat
	_magic_ring_inner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_magic_orb_pivot.add_child(_magic_ring_inner)

	# 3. 8 Orbiting High-Luminance Arcane Energy Motes (zero runtime allocations!)
	_magic_motes.clear()
	var mote_mesh := SphereMesh.new()
	mote_mesh.radius = 0.0082
	mote_mesh.height = 0.0164
	mote_mesh.radial_segments = 6
	mote_mesh.rings = 4
	var mote_mat_cyan := StandardMaterial3D.new()
	mote_mat_cyan.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mote_mat_cyan.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mote_mat_cyan.albedo_color = Color(0.50, 0.96, 1.0)
	mote_mat_cyan.emission_enabled = true
	mote_mat_cyan.emission = Color(0.32, 0.92, 1.0)
	mote_mat_cyan.emission_energy_multiplier = 5.2
	var mote_mat_gold := StandardMaterial3D.new()
	mote_mat_gold.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mote_mat_gold.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mote_mat_gold.albedo_color = Color(1.0, 0.88, 0.42)
	mote_mat_gold.emission_enabled = true
	mote_mat_gold.emission = Color(1.0, 0.78, 0.26)
	mote_mat_gold.emission_energy_multiplier = 5.2

	for i in range(8):
		var mote := MeshInstance3D.new()
		mote.name = "HoloGlass"
		mote.mesh = mote_mesh
		mote.material_override = mote_mat_cyan if (i % 2 == 0) else mote_mat_gold
		mote.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_magic_orb_pivot.add_child(mote)
		_magic_motes.append(mote)

	# 4. Warm cyan-gold dynamic glow light illuminating the gloved casting hand & nearby walls
	_magic_finger_light = OmniLight3D.new()
	_magic_finger_light.name = "MagicFingerGlow"
	_magic_finger_light.light_color = Color(0.45, 0.88, 1.0)
	_magic_finger_light.light_energy = 2.6
	_magic_finger_light.omni_range = 2.2
	_magic_finger_light.shadow_enabled = false
	_magic_orb_pivot.add_child(_magic_finger_light)

	var muz := Marker3D.new()
	muz.name = "MuzzlePoint"
	muz.position = Vector3.ZERO
	_magic_orb_pivot.add_child(muz)

	var gr := Marker3D.new()
	gr.name = "GripRight"
	gr.position = WEAPON_POSES["magic"]["grip_r"]
	slot_root.add_child(gr)

	var gl := Marker3D.new()
	gl.name = "GripLeft"
	gl.position = WEAPON_POSES["magic"]["grip_l"]
	slot_root.add_child(gl)

	# 5. Cyan Holographic Architectural Emitter Rig (compact & tucked low-center, clear of BOTH palms!)
	_wall_holo_pivot = Node3D.new()
	_wall_holo_pivot.name = "BarrierHandHoloPivot"
	_wall_holo_pivot.position = Vector3(0.0, -0.235, -0.51)
	_wall_holo_pivot.visible = false
	slot_root.add_child(_wall_holo_pivot)

	_wall_holo_mat = StandardMaterial3D.new()
	_wall_holo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_wall_holo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_wall_holo_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_wall_holo_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_wall_holo_mat.albedo_color = Color(0.36, 0.92, 1.0, 0.84)
	_wall_holo_mat.emission_enabled = true
	_wall_holo_mat.emission = Color(0.30, 0.90, 1.0)
	_wall_holo_mat.emission_energy_multiplier = 3.2

	var fw: float = 0.128
	var fh: float = 0.084
	var bar_t: float = 0.0038
	var seg_l: float = 0.032
	# 4 crisp architectural corner brackets + glowing holo corner nodes
	var node_sphere := SphereMesh.new()
	node_sphere.radius = 0.0052
	node_sphere.height = 0.0104
	node_sphere.radial_segments = 6
	node_sphere.rings = 4
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			var hb := MeshInstance3D.new()
			hb.name = "HoloGlass"
			var hbm := BoxMesh.new()
			hbm.size = Vector3(seg_l, bar_t, bar_t)
			hb.mesh = hbm
			hb.position = Vector3(sx * (fw * 0.5 - seg_l * 0.5), sy * (fh * 0.5), 0.0)
			hb.material_override = _wall_holo_mat
			hb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_wall_holo_pivot.add_child(hb)

			var vb := MeshInstance3D.new()
			vb.name = "HoloGlass"
			var vbm := BoxMesh.new()
			vbm.size = Vector3(bar_t, seg_l, bar_t)
			vb.mesh = vbm
			vb.position = Vector3(sx * (fw * 0.5), sy * (fh * 0.5 - seg_l * 0.5), 0.0)
			vb.material_override = _wall_holo_mat
			vb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_wall_holo_pivot.add_child(vb)

			var cn := MeshInstance3D.new()
			cn.name = "HoloGlass"
			cn.mesh = node_sphere
			cn.position = Vector3(sx * (fw * 0.5), sy * (fh * 0.5), 0.0)
			cn.material_override = _wall_holo_mat
			cn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_wall_holo_pivot.add_child(cn)

	# Translucent animated scanline lattice sheet inside the miniature holo-emitter
	var sheet_shader := Shader.new()
	sheet_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

uniform vec3 holo_col : source_color = vec3(0.32, 0.90, 1.0);
uniform float power = 1.0;

void fragment() {
	vec2 g = fract(UV * vec2(6.0, 4.0));
	float grid = clamp(step(g.x, 0.06) + step(0.94, g.x) + step(g.y, 0.07) + step(0.93, g.y), 0.0, 1.0);
	float scan = 1.0 - smoothstep(0.0, 0.08, abs(fract(UV.y - TIME * 1.35) - 0.5));
	ALBEDO = holo_col * (2.2 + scan * 1.8) * power;
	ALPHA = clamp((0.10 + grid * 0.28 + scan * 0.34) * power, 0.0, 0.65);
}
"""
	_wall_holo_sheet_mat = ShaderMaterial.new()
	_wall_holo_sheet_mat.shader = sheet_shader
	var sheet_mi := MeshInstance3D.new()
	sheet_mi.name = "HoloGlass"
	var sm := QuadMesh.new()
	sm.size = Vector2(fw * 0.92, fh * 0.90)
	sheet_mi.mesh = sm
	sheet_mi.material_override = _wall_holo_sheet_mat
	sheet_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_wall_holo_pivot.add_child(sheet_mi)

	_wall_holo_light = OmniLight3D.new()
	_wall_holo_light.light_color = Color(0.32, 0.90, 1.0)
	_wall_holo_light.light_energy = 1.8
	_wall_holo_light.omni_range = 1.8
	_wall_holo_light.shadow_enabled = false
	_wall_holo_pivot.add_child(_wall_holo_light)

	_weapon_nodes["magic"] = slot_root
	_muzzle_markers["magic"] = muz
	_grip_r_markers["magic"] = gr
	_grip_l_markers["magic"] = gl


func _build_casing_pool() -> void:
	if _casing_pool_root != null and is_instance_valid(_casing_pool_root):
		return
	_casing_pool_root = Node3D.new()
	_casing_pool_root.name = "CasingPoolRoot"
	_viewmodel_root.add_child(_casing_pool_root)
	_casing_pool.clear()
	_casing_pool_cursor = 0

	var casing_mesh := CylinderMesh.new()
	casing_mesh.top_radius = 0.0055
	casing_mesh.bottom_radius = 0.0055
	casing_mesh.height = 0.026
	casing_mesh.radial_segments = 8
	casing_mesh.rings = 1

	var brass_mat := StandardMaterial3D.new()
	brass_mat.albedo_color = Color(0.84, 0.66, 0.26, 1.0)
	brass_mat.metallic = 0.94
	brass_mat.roughness = 0.24

	for i in range(MAX_CASING_POOL):
		var mi := MeshInstance3D.new()
		mi.name = "BrassCasing_%d" % i
		mi.mesh = casing_mesh
		mi.material_override = brass_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		_casing_pool_root.add_child(mi)
		_casing_pool.append({
			"mesh": mi,
			"active": false,
			"pos": Vector3.ZERO,
			"vel": Vector3.ZERO,
			"ang_vel": Vector3.ZERO,
			"age": 0.0,
			"lifetime": 0.55,
		})


static func _ensure_ripstop_textures() -> void:
	if _arm_ripstop_normal_tex != null and _arm_ripstop_rough_tex != null:
		return
	var sz: int = 128
	var heights := PackedFloat32Array()
	heights.resize(sz * sz)
	for y in range(sz):
		for x in range(sz):
			var wx: float = sin(float(x) * PI * 0.5) * 0.26
			var wy: float = cos(float(y) * PI * 0.5) * 0.26
			var rip_x: float = 0.40 if (x % 8) == 0 else 0.0
			var rip_y: float = 0.40 if (y % 8) == 0 else 0.0
			var n_hash: float = float(((x * 73856093 ^ y * 19349663) & 0xff)) / 255.0 * 0.14
			heights[y * sz + x] = clampf(0.42 + wx + wy + maxf(rip_x, rip_y) + n_hash, 0.0, 1.0)
	var img_norm := Image.create(sz, sz, false, Image.FORMAT_RGB8)
	var img_rough := Image.create(sz, sz, false, Image.FORMAT_RGB8)
	for y in range(sz):
		var ym: int = (y - 1 + sz) % sz
		var yp: int = (y + 1) % sz
		for x in range(sz):
			var xm: int = (x - 1 + sz) % sz
			var xp: int = (x + 1) % sz
			var h_c: float = heights[y * sz + x]
			var dx: float = (heights[y * sz + xp] - heights[y * sz + xm]) * 1.35
			var dy: float = (heights[yp * sz + x] - heights[ym * sz + x]) * 1.35
			var n := Vector3(-dx, -dy, 1.0).normalized()
			img_norm.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5))
			var rv: float = lerpf(0.76, 1.0, h_c)
			img_rough.set_pixel(x, y, Color(rv, rv, rv))
	_arm_ripstop_normal_tex = ImageTexture.create_from_image(img_norm)
	_arm_ripstop_rough_tex = ImageTexture.create_from_image(img_rough)


func _build_fps_arms() -> void:
	var assets := _assets()
	if assets == null or not assets.has_method("instantiate_scene"):
		return
	var arms: Node3D = assets.call("instantiate_scene", "fps_arms") as Node3D
	if arms == null:
		return
	_arms_root = Node3D.new()
	_arms_root.name = "FPSArmsPivot"
	_arms_root.scale = Vector3.ONE * 0.144
	_arms_root.position = Vector3(0.02, -0.27, 0.12)
	_viewmodel_root.add_child(_arms_root)
	_arms_root.add_child(arms)

	_ensure_ripstop_textures()
	var tac_mat := StandardMaterial3D.new()
	tac_mat.albedo_color = Color(0.10, 0.125, 0.175, 1.0)
	tac_mat.roughness = 0.62
	tac_mat.metallic = 0.14
	tac_mat.normal_enabled = true
	tac_mat.normal_texture = _arm_ripstop_normal_tex
	tac_mat.normal_scale = 0.35
	tac_mat.roughness_texture = _arm_ripstop_rough_tex
	tac_mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	tac_mat.uv1_triplanar = true
	tac_mat.uv1_scale = Vector3(14.0, 14.0, 14.0)
	_style_arms_recursive(arms, tac_mat)

	_arms_skel = _find_skeleton(arms)
	if _arms_skel != null:
		_cache_ik_bones()
		_cache_finger_bones()
		_apply_per_finger_pose()
		_build_arms_tactical_attachments()


func _build_arms_tactical_attachments() -> void:
	_forearm_cuff_nodes.clear()
	_q_conduit_nodes.clear()
	_wrist_telemetry_node = null
	if _arms_skel == null:
		return

	var i_wrist_l: int = int(_ik_bones.get("wrist.l", -1))
	var len2: float = 2.5185
	if i_wrist_l >= 0:
		var measured: float = _arms_skel.get_bone_rest(i_wrist_l).origin.length()
		if measured > 0.25:
			len2 = measured

	var cuff_mat := StandardMaterial3D.new()
	cuff_mat.albedo_color = Color(0.13, 0.145, 0.17, 1.0)
	cuff_mat.metallic = 0.68
	cuff_mat.roughness = 0.38

	var strap_mat := StandardMaterial3D.new()
	strap_mat.albedo_color = Color(0.07, 0.08, 0.10, 1.0)
	strap_mat.metallic = 0.12
	strap_mat.roughness = 0.72

	var sleeve_mesh := CylinderMesh.new()
	sleeve_mesh.top_radius = 0.285
	sleeve_mesh.bottom_radius = 0.355
	sleeve_mesh.height = 0.33 * len2
	sleeve_mesh.radial_segments = 14
	sleeve_mesh.rings = 1

	var band_mesh := CylinderMesh.new()
	band_mesh.top_radius = 0.315
	band_mesh.bottom_radius = 0.335
	band_mesh.height = 0.036 * len2
	band_mesh.radial_segments = 14
	band_mesh.rings = 1

	var plate_mesh := BoxMesh.new()
	plate_mesh.size = Vector3(0.085, 0.27 * len2, 0.30)

	for side: String in ["l", "r"]:
		var bname: String = "forearm.%s" % side
		if int(_ik_bones.get(bname, -1)) < 0:
			continue
		var ba := BoneAttachment3D.new()
		ba.name = "ForearmCuff_%s" % side
		ba.bone_name = bname
		_arms_skel.add_child(ba)

		var sleeve := MeshInstance3D.new()
		sleeve.name = "CuffSleeve_%s" % side
		sleeve.mesh = sleeve_mesh
		sleeve.position = Vector3(0.0, 0.725 * len2, 0.0)
		sleeve.material_override = strap_mat
		sleeve.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ba.add_child(sleeve)

		var side_sign: float = -1.0 if side == "l" else 1.0
		var armor_plate := MeshInstance3D.new()
		armor_plate.name = "CuffArmorPlate_%s" % side
		armor_plate.mesh = plate_mesh
		armor_plate.position = Vector3(side_sign * 0.295, 0.72 * len2, 0.0)
		armor_plate.material_override = cuff_mat
		armor_plate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ba.add_child(armor_plate)

		for by: float in [0.58 * len2, 0.86 * len2]:
			var band := MeshInstance3D.new()
			band.name = "CuffStrap"
			band.mesh = band_mesh
			band.position = Vector3(0.0, by, 0.0)
			band.material_override = cuff_mat
			band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ba.add_child(band)

		_forearm_cuff_nodes.append(ba)

	# Slim wrist telemetry band on left forearm (strictly outside sightline!)
	if int(_ik_bones.get("forearm.l", -1)) >= 0:
		var tele_ba := BoneAttachment3D.new()
		tele_ba.name = "WristTelemetryBand"
		tele_ba.bone_name = "forearm.l"
		_arms_skel.add_child(tele_ba)
		_wrist_telemetry_node = tele_ba

		var bezel := MeshInstance3D.new()
		bezel.name = "TelemetryBezel"
		var bm := BoxMesh.new()
		bm.size = Vector3(0.056, 0.095 * len2, 0.25)
		bezel.mesh = bm
		bezel.position = Vector3(-0.275, 0.835 * len2, 0.115)
		bezel.rotation = Vector3(0.0, deg_to_rad(22.0), 0.0)
		bezel.material_override = cuff_mat
		bezel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		tele_ba.add_child(bezel)

		var disp_mat := StandardMaterial3D.new()
		disp_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		disp_mat.albedo_color = Color(0.18, 0.88, 1.0, 1.0)
		disp_mat.emission_enabled = true
		disp_mat.emission = Color(0.18, 0.88, 1.0)
		disp_mat.emission_energy_multiplier = 2.2

		var disp := MeshInstance3D.new()
		disp.name = "TelemetryDisplay"
		var dm := BoxMesh.new()
		dm.size = Vector3(0.022, 0.072 * len2, 0.20)
		disp.mesh = dm
		disp.position = Vector3(-0.300, 0.835 * len2, 0.125)
		disp.rotation = Vector3(0.0, deg_to_rad(22.0), 0.0)
		disp.material_override = disp_mat
		disp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		tele_ba.add_child(disp)

	# Q-mode armored glove knuckle/palm conduits (strictly hidden outside Q Arcane mode!)
	_q_conduit_mat = StandardMaterial3D.new()
	_q_conduit_mat.albedo_color = Color(0.20, 0.88, 1.0, 1.0)
	_q_conduit_mat.metallic = 0.45
	_q_conduit_mat.roughness = 0.28
	_q_conduit_mat.emission_enabled = true
	_q_conduit_mat.emission = Color(0.20, 0.88, 1.0)
	_q_conduit_mat.emission_energy_multiplier = 0.0

	var knuckle_mesh := BoxMesh.new()
	knuckle_mesh.size = Vector3(0.032, 0.088, 0.44)
	var rail_mesh := BoxMesh.new()
	rail_mesh.size = Vector3(0.022, 0.34, 0.040)

	for side: String in ["l", "r"]:
		var wname: String = "wrist.%s" % side
		if int(_ik_bones.get(wname, -1)) < 0:
			continue
		var q_ba := BoneAttachment3D.new()
		q_ba.name = "QKnuckleConduit_%s" % side
		q_ba.bone_name = wname
		q_ba.visible = false
		_arms_skel.add_child(q_ba)

		var dorsal_sign: float = -1.0 if side == "l" else 1.0
		var knuckle := MeshInstance3D.new()
		knuckle.name = "HoloGlass"
		knuckle.mesh = knuckle_mesh
		knuckle.position = Vector3(dorsal_sign * 0.145, 0.64, 0.02)
		knuckle.material_override = _q_conduit_mat
		knuckle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		q_ba.add_child(knuckle)

		for rz: float in [-0.11, 0.11]:
			var dorsal_rail := MeshInstance3D.new()
			dorsal_rail.name = "HoloGlass"
			dorsal_rail.mesh = rail_mesh
			dorsal_rail.position = Vector3(dorsal_sign * 0.135, 0.38, rz)
			dorsal_rail.material_override = _q_conduit_mat
			dorsal_rail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			q_ba.add_child(dorsal_rail)

		var palm_rail := MeshInstance3D.new()
		palm_rail.name = "HoloGlass"
		palm_rail.mesh = rail_mesh
		palm_rail.position = Vector3(-dorsal_sign * 0.265, 0.42, 0.03)
		palm_rail.material_override = _q_conduit_mat
		palm_rail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		q_ba.add_child(palm_rail)

		_q_conduit_nodes.append(q_ba)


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


func _cache_finger_bones() -> void:
	_finger_bones.clear()
	if _arms_skel == null:
		return
	for i in range(_arms_skel.get_bone_count()):
		var bname: String = _arms_skel.get_bone_name(i)
		if bname.begins_with("finger_"):
			var rest_rot: Quaternion = _arms_skel.get_bone_rest(i).basis.get_rotation_quaternion()
			var kind: String = "index"
			if "thumb" in bname:
				kind = "thumb"
			elif "middle" in bname:
				kind = "middle"
			elif "ring" in bname:
				kind = "ring"
			elif "pinky" in bname:
				kind = "pinky"
			var is_right: bool = bname.ends_with(".r")
			var is_thumb: bool = (kind == "thumb")
			var is_prox: bool = ("1." in bname)
			# Verified arms.glb local rotation axes:
			#   - Fingers (index/middle/ring/pinky): local -Z (+ang on .l, -ang on .r) curls smoothly around grip;
			#     rest pose is already ~35° curved, so +24°/+34°/+28° wraps naturally around a 3.5-4.2cm grip without fist-clipping!
			#   - Thumbs (BOTH .l and .r!): local -X (Vector3.LEFT, +ang!) folds thumb INWARD from z=+0.55 to z=+0.05 flush against the gun!
			var max_curl: float
			var curl_axis: Vector3
			var sign_dir: float
			if is_thumb:
				max_curl = deg_to_rad(50.0) if is_prox else deg_to_rad(24.0)
				curl_axis = Vector3.LEFT
				sign_dir = 1.0
			else:
				max_curl = deg_to_rad(26.0) if is_prox else (deg_to_rad(34.0) if "2." in bname else deg_to_rad(28.0))
				curl_axis = Vector3.FORWARD
				sign_dir = -1.0 if is_right else 1.0
			_finger_bones.append({
				"idx": i,
				"rest": rest_rot,
				"max_curl": max_curl,
				"axis": curl_axis,
				"sign": sign_dir,
				"kind": kind,
				"side": "r" if is_right else "l",
			})


func _apply_per_finger_pose() -> void:
	if _arms_skel == null:
		return
	for fb in _finger_bones:
		var idx: int = int(fb["idx"])
		var rest_rot: Quaternion = fb["rest"]
		var kind: String = str(fb["kind"])
		var is_right: bool = str(fb["side"]) == "r"
		var c: float = clampf(float((_finger_curls_r if is_right else _finger_curls_l).get(kind, 1.0)), -0.6, 1.15)
		var ang: float = float(fb["max_curl"]) * c * float(fb["sign"])
		var axis: Vector3 = fb.get("axis", Vector3.FORWARD) as Vector3
		_arms_skel.set_bone_pose_rotation(idx, rest_rot * Quaternion(axis, ang))


func _solve_arms_ik() -> void:
	if _arms_skel == null or not _viewmodel_root.visible:
		return
	var active_key: String = get_active_visual_key()
	var raw_gr: Variant = _grip_r_markers.get(active_key, null)
	var raw_gl: Variant = _grip_l_markers.get(active_key, null)
	if not (is_instance_valid(raw_gr) and raw_gr is Marker3D and is_instance_valid(raw_gl) and raw_gl is Marker3D):
		return

	var target_r: Vector3 = _arms_skel.to_local((raw_gr as Marker3D).global_position)
	var target_l: Vector3 = _arms_skel.to_local((raw_gl as Marker3D).global_position)

	if _is_skill_equipped and _is_wall_preview:
		# Distinct Barrier Wall Gesture:
		# Vertical (_wall_horiz_blend = 0): vertical flat blade palms facing inward!
		# Horizontal (_wall_horiz_blend = 1): palms rotate 90° to flat horizontal levitation facing downward!
		var hb: float = clampf(_wall_horiz_blend, 0.0, 1.0)
		var roll_r: Vector3 = Vector3(0.08, 0.99, 0.0).lerp(Vector3(0.96, 0.22, 0.0), hb).normalized()
		var roll_l: Vector3 = Vector3(-0.08, 0.99, 0.0).lerp(Vector3(-0.96, 0.22, 0.0), hb).normalized()
		var pole_r: Vector3 = Vector3(4.6, -2.6, 0.2).lerp(Vector3(5.2, -1.5, 0.1), hb)
		var pole_l: Vector3 = Vector3(-4.6, -2.6, 0.2).lerp(Vector3(-5.2, -1.5, 0.1), hb)
		_solve_two_bone_arm("bicep.r", "forearm.r", "wrist.r", target_r, pole_r, roll_r)
		_solve_two_bone_arm("bicep.l", "forearm.l", "wrist.l", target_l, pole_l, roll_l)
	elif _is_skill_equipped:
		# Distinct Arcane Blast Gesture:
		# BOTH gloved palms cupped symmetrically inward/upward cradling the glowing plasma orb cleanly BETWEEN them!
		_solve_two_bone_arm("bicep.r", "forearm.r", "wrist.r", target_r, Vector3(4.2, -3.0, 0.28), Vector3(0.58, 0.81, 0.08))
		_solve_two_bone_arm("bicep.l", "forearm.l", "wrist.l", target_l, Vector3(-4.2, -3.0, 0.28), Vector3(-0.58, 0.81, 0.08))
	else:
		# Firearm Hold: align BOTH hand palm grasp centers (socket.r / socket.l) directly onto the weapon's
		# pistol grip and foregrip/handguard in weapon-local space so hands physically lock & wrap tightly!
		var raw_wn: Variant = _weapon_nodes.get(active_key, null)
		var w_to_skel: Basis = Basis.IDENTITY
		if is_instance_valid(raw_wn) and raw_wn is Node3D:
			var skel_g: Basis = _arms_skel.global_basis.orthonormalized()
			var weap_g: Basis = (raw_wn as Node3D).global_basis.orthonormalized()
			w_to_skel = (skel_g.inverse() * weap_g).orthonormalized()

		# Right hand: palm (-X) seats flush against RIGHT outside face of pistol grip (ZERO receiver/grip penetration!),
		# middle/ring/pinky wrap cleanly around front of grip, index rests cleanly ON trigger, thumb folds neatly below tang!
		var r_dir_skel: Vector3 = (w_to_skel * Vector3(-0.16, -0.02, -0.98).normalized()).normalized()
		var r_hint_skel: Vector3 = (w_to_skel * Vector3(0.02, 0.96, -0.26).normalized()).normalized()
		var r_wrist_basis: Basis = _basis_with_y_and_hint(r_dir_skel, r_hint_skel)
		var r_wrist_target: Vector3 = target_r - r_wrist_basis * Vector3(-0.34, 0.66, 0.02)

		# Left hand: palm (+X) faces 45° INWARD-RIGHT & UP hugging left-bottom edge of handguard/foregrip!
		# 4 fingers wrap snugly around bottom & right rail; thumb (folded inward along local -X!) lies flush along left side panel!
		var l_dir_skel: Vector3 = (w_to_skel * Vector3(0.42, 0.08, -0.90).normalized()).normalized()
		var l_hint_skel: Vector3 = (w_to_skel * Vector3(-0.64, 0.68, -0.36).normalized()).normalized()
		var l_wrist_basis: Basis = _basis_with_y_and_hint(l_dir_skel, l_hint_skel)
		var l_wrist_target: Vector3 = target_l - l_wrist_basis * Vector3(0.32, 0.68, 0.00)

		var l_forearm_hint: Vector3 = l_hint_skel.lerp(Vector3(-0.52, 0.84, -0.10), 0.35).normalized()
		_solve_two_bone_arm("bicep.r", "forearm.r", "wrist.r", r_wrist_target, Vector3(3.8, -3.5, 1.4), r_hint_skel, r_wrist_basis)
		_solve_two_bone_arm("bicep.l", "forearm.l", "wrist.l", l_wrist_target, Vector3(-3.8, -3.6, 0.4), l_forearm_hint, l_wrist_basis)


func _solve_two_bone_arm(
	bicep_name: String,
	forearm_name: String,
	wrist_name: String,
	target_skel: Vector3,
	pole_skel: Vector3,
	thumb_up_hint: Vector3,
	explicit_wrist_basis: Variant = null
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

	var upper_dir: Vector3 = (elbow_pos - shoulder_pos).normalized()
	var bicep_global_basis: Basis = _basis_with_y_and_hint(upper_dir, roll_hint)
	var bicep_local_basis: Basis = (parent_global.basis.inverse() * bicep_global_basis).orthonormalized()
	_arms_skel.set_bone_pose_rotation(i_bicep, bicep_local_basis.get_rotation_quaternion())

	var lower_dir: Vector3 = (target_skel - elbow_pos).normalized()
	var forearm_global_basis: Basis = _basis_with_y_and_hint(lower_dir, roll_hint)
	var forearm_local_basis: Basis = (bicep_global_basis.inverse() * forearm_global_basis).orthonormalized()
	_arms_skel.set_bone_pose_rotation(i_forearm, forearm_local_basis.get_rotation_quaternion())

	var wrist_global_basis: Basis
	if explicit_wrist_basis is Basis:
		wrist_global_basis = explicit_wrist_basis as Basis
	else:
		var wrist_dir: Vector3 = lower_dir.lerp(Vector3.FORWARD, 0.10).normalized()
		wrist_global_basis = _basis_with_y_and_hint(wrist_dir, roll_hint)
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
	return "magic" if _is_skill_equipped else current_weapon_id


func get_weapon_index() -> int:
	return 1 if current_weapon_id == "sniper" else 0


func get_sniper_scope_blend() -> float:
	return _sniper_scope_blend


func is_sniper_scoped() -> bool:
	return _sniper_scope_blend > 0.62


func get_current_weapon_config() -> Dictionary:
	if _weapon_configs_cache.has(current_weapon_id):
		return _weapon_configs_cache[current_weapon_id]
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
	if _is_wall_preview:
		return _GameConfig.FOV_DEFAULT # RMB in Wall Preview adjusts distance without jarring FOV zoom
	if _is_skill_equipped:
		return 52.0 # Magic Focus Aim zoom (75° -> 52°)!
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
	if not equipped:
		_is_wall_preview = false
	if equipped and is_reloading:
		is_reloading = false
		_reload_timer = 0.0
	if equipped and _bolt_cycle_timer > 0.0:
		_bolt_cycle_timer = 0.0
		_sniper_casing_ejected = false
		_reset_sniper_bolt_pose()
	if equipped and _rifle_bolt_timer > 0.0:
		_rifle_bolt_timer = 0.0
		_reset_rifle_bolt_pose()
	_equip_anim = 0.52
	_snap_holder_for_clean_draw()
	_apply_active_weapon_visibility()
	_emit_weapon_and_ammo()


func set_wall_preview_visual(active: bool) -> void:
	if _is_wall_preview == active:
		return
	_is_wall_preview = active
	if is_instance_valid(_magic_orb_pivot):
		_magic_orb_pivot.visible = (_is_skill_equipped and not _is_wall_preview)
	if is_instance_valid(_wall_holo_pivot):
		_wall_holo_pivot.visible = (_is_skill_equipped and _is_wall_preview)
	_sync_q_conduit_visibility()


func _snap_holder_for_clean_draw() -> void:
	# Prevent diagonal sweep clipping between firearm hip_pos and magic (0,0,0) when toggling skills!
	if _weapon_holder == null:
		return
	var key: String = get_active_visual_key()
	var pose: Dictionary = WEAPON_POSES.get(key, WEAPON_POSES["rifle"])
	var base_p: Vector3 = pose["hip_pos"]
	_weapon_holder.position = base_p + Vector3(0.0, -0.14 if _is_skill_equipped else -0.20, 0.0)
	_weapon_holder.rotation = pose["hip_rot"] + Vector3(-0.18 if _is_skill_equipped else -0.40, 0.0, 0.0)


func set_wall_horizontal_visual(horizontal: bool) -> void:
	_is_wall_horizontal = horizontal


func switch_weapon(weapon_id: String) -> bool:
	var canonical_id: String = "sniper" if weapon_id == "shotgun" else weapon_id
	if not _GameConfig.WEAPONS.has(canonical_id):
		return false
	if current_weapon_id == canonical_id and not _is_skill_equipped:
		return false
	current_weapon_id = canonical_id
	_is_skill_equipped = false
	_is_wall_preview = false
	_sniper_scope_blend = 0.0
	is_reloading = false
	_reload_timer = 0.0
	_fire_cooldown = 0.0
	_bolt_cycle_timer = 0.0
	_sniper_casing_ejected = false
	_rifle_bolt_timer = 0.0
	_reset_sniper_bolt_pose()
	_reset_rifle_bolt_pose()
	_equip_anim = 0.68
	_snap_holder_for_clean_draw()
	_apply_active_weapon_visibility()
	_emit_weapon_and_ammo()
	var ev := _events()
	if ev != null:
		ev.emit_signal("sfx_requested", "skill_toggle", _player.global_position if is_instance_valid(_player) else Vector3.ZERO, -4.0, 0.95)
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
	var is_infinite: bool = bool(cfg.get("infinite_ammo", false)) or int(st["reserve"]) < 0
	if int(st["mag"]) >= mag_size:
		return false
	if not is_infinite and int(st["reserve"]) <= 0:
		return false

	is_reloading = true
	_bolt_cycle_timer = 0.0
	_reset_sniper_bolt_pose()
	_reload_timer = float(cfg.get("reload_time", 1.85))
	var ev := _events()
	if ev != null:
		ev.emit_signal("sfx_requested", "reload", _player.global_position if is_instance_valid(_player) else Vector3.ZERO, -2.5, 1.0)
	_emit_ammo_only()
	return true


func add_mouse_sway(rel_mouse: Vector2) -> void:
	var mult: float = 0.28 if _is_ads else 1.0
	_sway_offset.x = clampf(_sway_offset.x - rel_mouse.x * SWAY_AMOUNT * mult, -SWAY_MAX, SWAY_MAX)
	_sway_offset.y = clampf(_sway_offset.y + rel_mouse.y * SWAY_AMOUNT * mult, -SWAY_MAX, SWAY_MAX)


## Crisp forward palm-thrust animation & arcane flash pulse when casting Magic Orb (LMB)!
func trigger_magic_cast_thrust() -> void:
	_cast_thrust_anim = 1.0
	_recoil_pos_target += Vector3(0.0, 0.012, 0.04)
	_recoil_rot_target += Vector3(deg_to_rad(3.2), randf_range(-0.01, 0.01), 0.0)
	if _camera_recoil_cb.is_valid():
		_camera_recoil_cb.call(1.4, 0.22)
	if _magic_finger_light != null and is_instance_valid(_magic_finger_light):
		_magic_finger_light.light_energy = 6.5


func trigger_launcher_recoil() -> void:
	trigger_magic_cast_thrust()


func try_fire(cam: Camera3D, is_ads: bool, move_speed_horiz: float, is_just_pressed: bool) -> bool:
	if _is_skill_equipped or not is_instance_valid(_player) or not _player.is_inside_tree():
		return false
	if not is_instance_valid(cam):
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
	var is_infinite: bool = bool(cfg.get("infinite_ammo", false)) or int(st["reserve"]) < 0
	var is_sniper: bool = (current_weapon_id == "sniper")
	if int(st["mag"]) <= 0:
		if is_infinite or int(st["reserve"]) > 0:
			start_reload()
		elif is_just_pressed and ev != null:
			ev.emit_signal("sfx_requested", "empty_click", _player.global_position, -5.0, 1.0)
		return false
	st["mag"] = maxi(0, int(st["mag"]) - 1)
	if is_infinite:
		st["reserve"] = -1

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
	var net := _net()
	var is_mp: bool = is_instance_valid(net) and bool(net.call("is_multiplayer"))
	var shooter_id: String = str(_player.get("actor_id"))
	if _player.has_method("notify_local_fired"):
		_player.call("notify_local_fired")

	for p in range(pellets):
		var spread_x: float = randf_range(-total_spread, total_spread)
		var spread_y: float = randf_range(-total_spread, total_spread)
		var ray_dir: Vector3 = (-cam_basis.z + cam_basis.x * spread_x + cam_basis.y * spread_y).normalized()
		var seg_origin: Vector3 = cam_origin
		var remaining_range: float = max_range
		var dmg_mult: float = 1.0
		var glass_penetrations: int = 0
		var final_end: Vector3 = cam_origin + ray_dir * max_range
		var final_normal: Vector3 = -ray_dir
		var final_surface: String = "air"

		while remaining_range > 0.2:
			var seg_end: Vector3 = seg_origin + ray_dir * remaining_range
			var query := PhysicsRayQueryParameters3D.create(seg_origin, seg_end, _GameConfig.MASK_PLAYER_SHOT)
			query.collide_with_bodies = true
			query.collide_with_areas = true
			query.exclude = exclude_rids
			var hit: Dictionary = space_state.intersect_ray(query)

			if hit.is_empty():
				final_end = seg_end
				final_normal = -ray_dir
				final_surface = "air"
				break

			var hit_pos: Vector3 = hit["position"]
			var hit_normal: Vector3 = hit.get("normal", -ray_dir)
			var raw_col: Variant = hit.get("collider", null)
			var collider: Variant = raw_col if is_instance_valid(raw_col) else null
			var shape_idx: int = int(hit.get("shape", 0))
			var surface: String = _detect_surface_type(collider, hit_pos)

			final_end = hit_pos
			final_normal = hit_normal
			final_surface = surface

			var victim_info := _resolve_victim(collider, hit_pos)
			var raw_victim: Variant = victim_info.get("victim", null)
			if is_instance_valid(raw_victim) and raw_victim is Node3D:
				var victim := raw_victim as Node3D
				var is_hs: bool = bool(victim_info["is_headshot"])
				if victim != _player and not _is_friendly(victim):
					var dmg: float = base_dmg * dmg_mult * (hs_mult if is_hs else 1.0)
					var impulse_vec: Vector3 = ray_dir * (3.6 if is_sniper else 1.4) * dmg_mult
					var was_alive: bool = not victim.has_method("is_alive") or bool(victim.call("is_alive"))
					var victim_actor_id: String = str(victim.get("actor_id"))
					if glass_penetrations > 0 and victim_actor_id != "":
						_last_glass_hit_victim_id = victim_actor_id
						_last_glass_hit_time_msec = Time.get_ticks_msec()
					var hit_weapon_id: String = ("%s+glass" % current_weapon_id) if glass_penetrations > 0 else current_weapon_id
					if is_mp:
						# Multiplayer: Host is authoritative for HP/kills; route via NetworkManager.request_damage!
						net.call("request_damage", victim_actor_id, dmg, hit_weapon_id, hit_pos, impulse_vec, is_hs)
					elif victim.has_method("take_damage"):
						victim.call(
							"take_damage",
							dmg,
							hit_weapon_id,
							shooter_id,
							str(_player.get("actor_name")),
							hit_pos,
							impulse_vec,
							is_hs
						)
					var killed: bool = was_alive and is_instance_valid(victim) and victim.has_method("is_alive") and not bool(victim.call("is_alive"))
					total_actor_dmg += dmg
					hit_any_headshot = hit_any_headshot or is_hs
					hit_any_kill = hit_any_kill or killed
					if ev != null:
						ev.emit_signal("impact_vfx_requested", hit_pos, hit_normal, "flesh", 0.9 if is_hs else 0.7)
				break
			elif is_instance_valid(collider):
				var prop_dmg: float = (base_dmg * dmg_mult) / float(maxi(1, pellets))
				var world_res: Dictionary = _apply_world_hit(collider, shape_idx, wall_dmg_per_pellet * dmg_mult, hit_pos, ray_dir, hit_normal, surface, prop_dmg)
				var eff_surface: String = str(world_res.get("surface", surface))
				if eff_surface == "glass" and int(world_res.get("destroyed", 0)) > 0 and glass_penetrations < 2:
					# Never add GlassBatchCollider to exclude_rids: advance past shattered pane & continue!
					var traveled: float = seg_origin.distance_to(hit_pos) + 0.14
					remaining_range -= traveled
					seg_origin = hit_pos + ray_dir * 0.14
					dmg_mult *= _glass_penetration_mult
					glass_penetrations += 1
					continue
			break

		if p == 0 or (p % 2 == 0):
			if ev != null:
				ev.emit_signal("weapon_fired", _player, current_weapon_id, muzzle_world, final_end, final_normal, final_surface)
			if is_mp:
				net.call("broadcast_bullet_vfx", shooter_id, muzzle_world, final_end, final_normal, final_surface, current_weapon_id)

	if total_actor_dmg > 0.0 and ev != null:
		ev.emit_signal("hit_marker_triggered", hit_any_headshot, hit_any_kill, total_actor_dmg)
		var hm_sfx: String = "kill_confirm" if hit_any_kill else ("headshot" if hit_any_headshot else "hitmarker")
		ev.emit_signal("sfx_requested", hm_sfx, Vector3.ZERO, -3.5, 1.08 if hit_any_headshot else 1.0)

	var rec_pitch: float = float(cfg.get("recoil_pitch", 1.35)) * (0.72 if is_ads else 1.0)
	var rec_yaw: float = float(cfg.get("recoil_yaw", 0.42)) * (0.65 if is_ads else 1.0)
	var vm_ads_mult: float = 0.52 if is_ads else 1.0
	var kick_z: float = (0.105 if is_sniper else 0.042) * (0.75 if is_ads else 1.0)
	_recoil_pos_target += Vector3(0.0, 0.006 * vm_ads_mult, kick_z)
	_recoil_rot_target += Vector3(
		deg_to_rad((6.8 if is_sniper else 2.2) * vm_ads_mult),
		randf_range(-0.010, 0.010) * vm_ads_mult,
		randf_range(-0.020, 0.020) * vm_ads_mult
	)
	if _camera_recoil_cb.is_valid():
		_camera_recoil_cb.call(rec_pitch, rec_yaw)

	_trigger_muzzle_flash(
		0.055 if is_sniper else 0.038,
		Color(1.0, 0.90, 0.54) if is_sniper else Color(1.0, 0.78, 0.36),
		7.2 if is_sniper else 4.8
	)
	_barrel_heat_level[current_weapon_id] = clampf(
		float(_barrel_heat_level.get(current_weapon_id, 0.0)) + (0.42 if is_sniper else 0.14),
		0.0,
		1.0
	)
	if is_sniper:
		_bolt_cycle_timer = _bolt_cycle_duration
		_sniper_casing_ejected = false
	else:
		_rifle_bolt_timer = RIFLE_BOLT_DURATION
		_eject_brass_casing(false)
	if ev != null:
		ev.emit_signal(
			"sfx_requested",
			"sniper_fire" if is_sniper else "rifle_fire",
			muzzle_world,
			1.5 if is_sniper else -0.5,
			randf_range(0.96, 1.04)
		)
		ev.emit_signal(
			"camera_shake_requested",
			0.26 if is_sniper else 0.075,
			0.16 if is_sniper else 0.07,
			muzzle_world
		)

	_emit_ammo_only()
	if int(st["mag"]) <= 0 and (is_infinite or int(st["reserve"]) > 0):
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
	_magic_time += delta

	if _fire_cooldown > 0.0:
		_fire_cooldown = maxf(0.0, _fire_cooldown - delta)

	if is_reloading:
		_reload_timer -= delta * _reload_speed_scale
		if _reload_timer <= 0.0:
			_finish_reload()

	if _equip_anim > 0.0:
		_equip_anim = maxf(0.0, _equip_anim - delta * 3.8)

	if _cast_thrust_anim > 0.0:
		_cast_thrust_anim = maxf(0.0, _cast_thrust_anim - delta * 4.2)

	if _bolt_cycle_timer > 0.0:
		_bolt_cycle_timer = maxf(0.0, _bolt_cycle_timer - delta)
		_update_sniper_bolt_anim()

	if _rifle_bolt_timer > 0.0:
		_rifle_bolt_timer = maxf(0.0, _rifle_bolt_timer - delta)
		_update_rifle_bolt_anim()

	_update_casing_pool(delta)
	_update_ammo_strip()
	_sync_q_conduit_visibility()

	for wid_k in _barrel_heat_mats.keys():
		var h_val: float = maxf(0.0, float(_barrel_heat_level.get(wid_k, 0.0)) - delta * 0.34)
		_barrel_heat_level[wid_k] = h_val
		var raw_hm: Variant = _barrel_heat_mats[wid_k]
		if is_instance_valid(raw_hm) and raw_hm is StandardMaterial3D:
			(raw_hm as StandardMaterial3D).emission_energy_multiplier = h_val * h_val * 2.2

	if _muzzle_flash_timer > 0.0:
		_muzzle_flash_timer -= delta
		if _muzzle_flash_timer <= 0.0:
			if _muzzle_light != null:
				_muzzle_light.visible = false
			if _muzzle_star != null:
				_muzzle_star.visible = false

	# Smooth sniper scope transition & hide 3D viewmodel when looking straight through high-mag Mil-Dot scope!
	var wants_scope: bool = (not _is_skill_equipped) and (not _is_wall_preview) and (not is_reloading) and (current_weapon_id == "sniper") and _is_ads and (not _is_tps_hidden)
	var scope_target: float = 1.0 if wants_scope else 0.0
	_sniper_scope_blend = lerpf(_sniper_scope_blend, scope_target, clampf((14.0 if wants_scope else 18.0) * delta, 0.0, 1.0))
	if absf(_sniper_scope_blend - scope_target) < 0.004:
		_sniper_scope_blend = scope_target
	var hide_for_scope: bool = (_sniper_scope_blend > 0.62)
	if _weapon_holder != null:
		_weapon_holder.visible = not hide_for_scope
	if _arms_root != null:
		_arms_root.visible = not hide_for_scope

	# Smooth vertical <-> horizontal gesture blend for Barrier Wall
	var h_tgt: float = 1.0 if (_is_wall_preview and _is_wall_horizontal) else 0.0
	_wall_horiz_blend = lerpf(_wall_horiz_blend, h_tgt, clampf(15.0 * delta, 0.0, 1.0))

	# Distinct per-finger gesture pose targets for Firearm Grip / Q Arcane Blast / F Barrier Wall!
	# Note: arms.glb rest pose (0.0) is already gently curved; negative values flatten fingers straight open!
	var tgt_r: Dictionary
	var tgt_l: Dictionary
	if not _is_skill_equipped:
		# Natural 1:1 anatomical firearm hold:
		#   - Right hand: thumb folded snugly below grip tang (0.50), index curved cleanly onto trigger (0.58), 3 fingers wrap front of grip!
		#   - Left hand: thumb folded FLUSH forward along left handguard panel (0.95!), 4 fingers hug bottom & right rail (0.76..0.90)!
		tgt_r = {"thumb": 0.50, "index": 0.58, "middle": 0.86, "ring": 0.92, "pinky": 0.96}
		tgt_l = {"thumb": 0.95, "index": 0.76, "middle": 0.82, "ring": 0.86, "pinky": 0.90}
	elif _is_wall_preview:
		# Barrier Wall: Flat straight architectural blade hands (both palms crisp & rigid, natural straight thumbs!)
		tgt_r = {"thumb": 0.12, "index": -0.35, "middle": -0.35, "ring": -0.35, "pinky": -0.30}
		tgt_l = {"thumb": 0.12, "index": -0.35, "middle": -0.35, "ring": -0.35, "pinky": -0.30}
	elif _cast_thrust_anim > 0.18:
		# Arcane Cast LMB Thrust: BOTH palms snap wide open in twin-hand energy release!
		tgt_r = {"thumb": 0.0, "index": -0.45, "middle": -0.45, "ring": -0.45, "pinky": -0.40}
		tgt_l = {"thumb": 0.0, "index": -0.45, "middle": -0.45, "ring": -0.45, "pinky": -0.40}
	else:
		# Q Arcane Blast Channeling: BOTH hands symmetrically cupped cradling the larger floating plasma orb!
		tgt_r = {"thumb": 0.08, "index": 0.06, "middle": 0.12, "ring": 0.18, "pinky": 0.24}
		tgt_l = {"thumb": 0.08, "index": 0.06, "middle": 0.12, "ring": 0.18, "pinky": 0.24}

	var f_lerp: float = clampf(16.0 * delta, 0.0, 1.0)
	var finger_dirty: bool = false
	for fk in ["thumb", "index", "middle", "ring", "pinky"]:
		var nr: float = lerpf(float(_finger_curls_r[fk]), float(tgt_r[fk]), f_lerp)
		var nl: float = lerpf(float(_finger_curls_l[fk]), float(tgt_l[fk]), f_lerp)
		if absf(nr - float(_finger_curls_r[fk])) > 0.002 or absf(nl - float(_finger_curls_l[fk])) > 0.002:
			finger_dirty = true
		_finger_curls_r[fk] = nr
		_finger_curls_l[fk] = nl
	if finger_dirty:
		_apply_per_finger_pose()

	if _weapon_holder == null:
		return

	_sway_offset = _sway_offset.lerp(Vector2.ZERO, clampf(SWAY_SMOOTH * delta, 0.0, 1.0))
	var recover_rate: float = _rifle_recoil_recovery_rate if current_weapon_id == "rifle" else RECOIL_RECOVER_SPEED
	_recoil_pos_target = _recoil_pos_target.lerp(Vector3.ZERO, clampf(recover_rate * delta, 0.0, 1.0))
	_recoil_rot_target = _recoil_rot_target.lerp(Vector3.ZERO, clampf(recover_rate * delta, 0.0, 1.0))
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

	if is_reloading and not _is_skill_equipped:
		var cfg := get_current_weapon_config()
		var r_total: float = maxf(0.1, float(cfg.get("reload_time", 1.85)))
		var p: float = clampf(1.0 - (_reload_timer / r_total), 0.0, 1.0)
		var arc: float = sin(p * PI)
		target_pos += Vector3(-0.04 * arc, -0.11 * arc, 0.03 * arc)
		target_rot += Vector3(deg_to_rad(-24.0 * arc), deg_to_rad(18.0 * arc), deg_to_rad(32.0 * arc))

	if _equip_anim > 0.001:
		target_pos.y -= _equip_anim * (0.14 if _is_skill_equipped else 0.24)
		target_rot.x -= _equip_anim * (0.20 if _is_skill_equipped else 0.55)

	# Crisp sniper bolt-cycle body cant & subtle ADS breathing sway
	var breath_pos := Vector3.ZERO
	if not _is_skill_equipped and current_weapon_id == "sniper" and not is_reloading:
		if _bolt_cycle_timer > 0.0:
			var bolt_env: float = _get_sniper_bolt_envelope()
			target_pos += Vector3(-0.012 * bolt_env, 0.006 * bolt_env, 0.015 * bolt_env)
			target_rot += Vector3(deg_to_rad(2.2 * bolt_env), deg_to_rad(-2.8 * bolt_env), deg_to_rad(5.8 * bolt_env))
		if _is_ads:
			_breath_phase += delta * 1.65
			breath_pos = Vector3(
				sin(_breath_phase) * _sniper_sway_amp,
				cos(_breath_phase * 1.45) * _sniper_sway_amp * 0.72,
				0.0
			)

	var final_pos: Vector3 = target_pos + Vector3(_sway_offset.x, _sway_offset.y, 0.0) + breath_pos + _bob_offset + _recoil_pos
	var final_rot: Vector3 = target_rot + Vector3(_sway_offset.y * 1.4, _sway_offset.x * 1.8, -_sway_offset.x * 2.2) + _recoil_rot

	var t: float = clampf(POSE_LERP_SPEED * delta, 0.0, 1.0)
	_weapon_holder.position = _weapon_holder.position.lerp(final_pos, t)
	_weapon_holder.rotation = _weapon_holder.rotation.lerp(final_rot, t)

	# Keep realistic 1:1 human gloved hand proportions (scale 0.120) while positioning shoulders cleanly for effortless reach!
	if _arms_root != null:
		var gun_arm_pos: Vector3 = Vector3(0.01, -0.295, -0.07) if _is_ads else Vector3(0.05, -0.355, -0.13)
		var gun_arm_sc: float = 0.118 if _is_ads else 0.120
		var arm_tgt_pos: Vector3 = Vector3(0.0, -0.390, 0.17) if _is_skill_equipped else gun_arm_pos
		var arm_tgt_sc: Vector3 = Vector3.ONE * (0.118 if _is_skill_equipped else gun_arm_sc)
		var arm_t: float = clampf(14.0 * delta, 0.0, 1.0)
		_arms_root.position = _arms_root.position.lerp(arm_tgt_pos, arm_t)
		_arms_root.scale = _arms_root.scale.lerp(arm_tgt_sc, arm_t)

	if _is_skill_equipped:
		_update_magic_stance_and_orb(delta, skill_charges)

	if _muzzle_flash_timer > 0.0:
		var muz_pos: Vector3 = get_active_muzzle_world_pos()
		if _muzzle_light != null:
			_muzzle_light.global_position = muz_pos
		if _muzzle_star != null:
			_muzzle_star.global_position = muz_pos
			_muzzle_star.rotation.z += delta * 40.0

	_solve_arms_ik()


## Animates the floating Arcane Plasma Orb / Cyan Architectural Holo-Frame & AAA peripheral hand gestures!
func _update_magic_stance_and_orb(delta: float, skill_charges: int) -> void:
	var has_charge: bool = skill_charges > 0
	var hover: float = sin(_magic_time * 3.0) * 0.008
	var thrust: float = sin(clampf(_cast_thrust_anim, 0.0, 1.0) * PI)
	var hb: float = clampf(_wall_horiz_blend, 0.0, 1.0)

	# Dynamically position left & right IK hand anchors in clean lower peripheral corners (ZERO center obstruction!)
	var gr_raw: Variant = _grip_r_markers.get("magic", null)
	var gl_raw: Variant = _grip_l_markers.get("magic", null)
	if is_instance_valid(gr_raw) and gr_raw is Marker3D and is_instance_valid(gl_raw) and gl_raw is Marker3D:
		var gr := gr_raw as Marker3D
		var gl := gl_raw as Marker3D
		var tgt_r: Vector3
		var tgt_l: Vector3
		if _is_wall_preview:
			# F Barrier Wall Gesture (VALORANT Sage / Overwatch Mei lower-corner framing):
			# Vertical: crisp blade hands framed wide at bottom-left / bottom-right (clear of center holo-emitter!)
			# Horizontal: palms rotate 90° downward-facing in lower corners!
			var vert_r := Vector3(0.325, -0.265 + hover * 0.35, -0.375)
			var vert_l := Vector3(-0.325, -0.265 - hover * 0.35, -0.375)
			var horiz_r := Vector3(0.310, -0.300 + hover * 0.45, -0.395)
			var horiz_l := Vector3(-0.310, -0.300 + hover * 0.45, -0.395)
			tgt_r = vert_r.lerp(horiz_r, hb)
			tgt_l = vert_l.lerp(horiz_l, hb)
			# Crisp symmetric outward push on LMB Wall Deploy
			tgt_r += Vector3(0.05 * thrust, 0.03 * thrust, -0.11 * thrust)
			tgt_l += Vector3(-0.05 * thrust, 0.03 * thrust, -0.11 * thrust)
		elif _is_ads:
			# Q Arcane Focus Aim: lift cleanly for 52° narrow FOV so larger orb & rune rings sit well ABOVE Q/F HUD dock!
			tgt_r = Vector3(0.248, -0.180 + hover * 0.4, -0.45)
			tgt_l = Vector3(-0.248, -0.180 - hover * 0.4, -0.45)
			tgt_r += Vector3(-0.04 * thrust, 0.05 * thrust, -0.14 * thrust)
			tgt_l += Vector3(0.04 * thrust, 0.05 * thrust, -0.14 * thrust)
		else:
			# Q Arcane Blast Symmetric Spellcaster Stance:
			# Both gloved palms cupped symmetrically around the larger floating plasma orb centered between them!
			tgt_r = Vector3(0.262, -0.296 + hover * 0.5, -0.425)
			tgt_l = Vector3(-0.262, -0.296 - hover * 0.5, -0.425)
			tgt_r += Vector3(-0.05 * thrust, 0.055 * thrust, -0.14 * thrust)
			tgt_l += Vector3(0.05 * thrust, 0.055 * thrust, -0.14 * thrust)
		var lerp_t: float = clampf(16.0 * delta, 0.0, 1.0)
		gr.position = gr.position.lerp(tgt_r, lerp_t)
		gl.position = gl.position.lerp(tgt_l, lerp_t)

	# Update Cyan Architectural Holo-Emitter when F Barrier Wall Preview is active (tucked cleanly low-center!)
	if is_instance_valid(_wall_holo_pivot):
		_wall_holo_pivot.visible = _is_wall_preview
		if _is_wall_preview:
			var holo_pos: Vector3 = Vector3(0.0, -0.235 + hover * 0.4, -0.51).lerp(Vector3(0.0, -0.252 + hover * 0.4, -0.53), hb)
			holo_pos.z -= 0.08 * thrust
			_wall_holo_pivot.position = _wall_holo_pivot.position.lerp(holo_pos, clampf(15.0 * delta, 0.0, 1.0))
			var target_holo_rot := Vector3(deg_to_rad(76.0) * hb, sin(_magic_time * 1.6) * 0.05, 0.0)
			_wall_holo_pivot.rotation = _wall_holo_pivot.rotation.lerp(target_holo_rot, clampf(16.0 * delta, 0.0, 1.0))
			var h_sc: float = (0.96 if has_charge else 0.56) * (1.0 + thrust * 0.28)
			_wall_holo_pivot.scale = _wall_holo_pivot.scale.lerp(Vector3.ONE * h_sc, clampf(14.0 * delta, 0.0, 1.0))
			if _wall_holo_mat != null:
				var c_col: Color = Color(0.36, 0.92, 1.0, 0.84) if has_charge else Color(0.95, 0.30, 0.30, 0.55)
				_wall_holo_mat.albedo_color = c_col
				_wall_holo_mat.emission = Color(c_col.r, c_col.g, c_col.b)
			if _wall_holo_sheet_mat != null:
				_wall_holo_sheet_mat.set_shader_parameter("holo_col", Vector3(0.32, 0.90, 1.0) if has_charge else Vector3(0.95, 0.30, 0.30))
				_wall_holo_sheet_mat.set_shader_parameter("power", (1.15 if has_charge else 0.35) + thrust * 0.9)
			if is_instance_valid(_wall_holo_light):
				_wall_holo_light.light_energy = (1.85 if has_charge else 0.40) + thrust * 3.8

	if _magic_orb_pivot == null or not is_instance_valid(_magic_orb_pivot):
		return
	if _is_wall_preview:
		_magic_orb_pivot.visible = false
		return
	_magic_orb_pivot.visible = true

	# Float larger orb cleanly CENTERED BETWEEN BOTH cupped hands in lower-center (above Q/F HUD dock in both hip & 52° aim!)
	var orb_target: Vector3 = Vector3(0.0, -0.105 + hover * 0.4, -0.55) if _is_ads else Vector3(0.0, -0.205 + hover, -0.53)
	orb_target.z -= 0.14 * thrust
	_magic_orb_pivot.position = _magic_orb_pivot.position.lerp(orb_target, clampf(14.0 * delta, 0.0, 1.0))

	var base_scale: float = (0.82 if _is_ads else 1.0) if has_charge else 0.44
	var pulse_scale: float = base_scale * (1.0 + sin(_magic_time * 5.8) * 0.07 + thrust * 0.32)
	_magic_orb_pivot.scale = _magic_orb_pivot.scale.lerp(Vector3.ONE * pulse_scale, clampf(15.0 * delta, 0.0, 1.0))

	# Dual counter-rotating translucent arcane rune rings with crisp 3D precession
	var spin_mult: float = 2.1 if _is_ads else 1.15
	if _magic_ring_outer != null:
		_magic_ring_outer.rotation.z += delta * 2.6 * spin_mult
		_magic_ring_outer.rotation.x = sin(_magic_time * 2.1) * 0.26
	if _magic_ring_inner != null:
		_magic_ring_inner.rotation.z -= delta * 3.6 * spin_mult
		_magic_ring_inner.rotation.y += delta * 1.9 * spin_mult

	# 8 Orbiting Energy Motes on 3 tilted orbital rings (sized for larger plasma orb, zero hand clip!)
	var m_cnt: int = maxi(1, _magic_motes.size())
	for i in range(_magic_motes.size()):
		var raw_m: Variant = _magic_motes[i]
		if not is_instance_valid(raw_m) or not (raw_m is MeshInstance3D):
			continue
		var m := raw_m as MeshInstance3D
		m.visible = has_charge
		if has_charge:
			var ang: float = _magic_time * (3.2 + float(i % 3) * 0.72) * spin_mult + float(i) * (TAU / float(m_cnt))
			var rad: float = 0.092 + float(i % 2) * 0.022
			var tilt: float = float(i % 3 - 1) * 0.58
			m.position = Vector3(
				cos(ang) * rad,
				sin(ang) * rad * cos(tilt),
				sin(ang) * rad * sin(tilt)
			)

	var power_val: float = (1.12 if _is_ads else 0.96) if has_charge else 0.30
	if _magic_core_mat != null:
		_magic_core_mat.set_shader_parameter("power", clampf(power_val + thrust * 0.25, 0.28, 1.15))
	if _magic_aura_mat != null:
		_magic_aura_mat.albedo_color = Color(0.16, 0.72, 0.96, (0.17 if _is_ads else 0.14) if has_charge else 0.06)
		_magic_aura_mat.emission_energy_multiplier = clampf((1.95 if _is_ads else 1.65) + thrust * 0.50, 0.6, 2.2)
	if _magic_ring_outer_mat != null:
		_magic_ring_outer_mat.set_shader_parameter("alpha_mult", (0.76 if _is_ads else 0.68) if has_charge else 0.22)
	if _magic_ring_inner_mat != null:
		_magic_ring_inner_mat.set_shader_parameter("alpha_mult", (0.74 if _is_ads else 0.66) if has_charge else 0.18)
	if _magic_finger_light != null:
		var target_energy: float = ((2.6 if _is_ads else 1.9) if has_charge else 0.35) + thrust * 3.8
		_magic_finger_light.light_energy = lerpf(_magic_finger_light.light_energy, target_energy, clampf(14.0 * delta, 0.0, 1.0))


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
	var is_infinite: bool = bool(cfg.get("infinite_ammo", false)) or int(st["reserve"]) < 0
	if is_infinite:
		st["mag"] = mag_size
		st["reserve"] = -1
	else:
		var needed: int = mag_size - int(st["mag"])
		var transfer: int = mini(needed, int(st["reserve"]))
		st["mag"] = int(st["mag"]) + transfer
		st["reserve"] = int(st["reserve"]) - transfer
	var ev := _events()
	if ev != null:
		ev.emit_signal("sfx_requested", "reload_complete", _player.global_position if is_instance_valid(_player) else Vector3.ZERO, -2.5, 1.0)
	_emit_ammo_only()


func _apply_active_weapon_visibility() -> void:
	var active_key: String = get_active_visual_key()
	for k in _weapon_nodes.keys():
		var raw_wn: Variant = _weapon_nodes[k]
		if is_instance_valid(raw_wn) and raw_wn is Node3D:
			(raw_wn as Node3D).visible = (k == active_key)
	if is_instance_valid(_magic_orb_pivot):
		_magic_orb_pivot.visible = (_is_skill_equipped and not _is_wall_preview)
	if is_instance_valid(_wall_holo_pivot):
		_wall_holo_pivot.visible = (_is_skill_equipped and _is_wall_preview)
	_sync_q_conduit_visibility()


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
	_update_ammo_strip()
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


func set_reload_speed_scale(scale: float) -> void:
	_reload_speed_scale = maxf(0.1, scale)


func did_recently_pierce_glass_on(victim_id: String, window_sec: float = 2.0) -> bool:
	if victim_id == "" or _last_glass_hit_victim_id == "" or _last_glass_hit_time_msec <= 0:
		return false
	if _last_glass_hit_victim_id != victim_id:
		return false
	var elapsed_msec: int = Time.get_ticks_msec() - _last_glass_hit_time_msec
	return elapsed_msec >= 0 and elapsed_msec <= int(round(maxf(0.0, window_sec) * 1000.0))


func _apply_world_hit(
	collider: Variant,
	shape_idx: int,
	wall_dmg: float,
	hit_pos: Vector3,
	ray_dir: Vector3,
	hit_normal: Vector3,
	surface: String,
	prop_dmg: float = -1.0
) -> Dictionary:
	var result: Dictionary = {"hit": false, "destroyed": 0, "surface": surface}
	if not is_instance_valid(collider):
		return result
	var ev := _events()
	if ev != null:
		ev.emit_signal("impact_vfx_requested", hit_pos, hit_normal, surface, 1.25 if current_weapon_id == "sniper" else 1.0)

	if collider is StaticBody3D:
		var sb := collider as StaticBody3D
		var aid_prop: String = str(_player.get("actor_id")) if is_instance_valid(_player) else "player"
		var aname_prop: String = str(_player.get("actor_name")) if is_instance_valid(_player) else "科大战士"
		var eff_prop_dmg: float = prop_dmg if prop_dmg >= 0.0 else wall_dmg
		if sb.has_meta("energy_canister_id"):
			if sb.has_method("apply_damage"):
				sb.call("apply_damage", eff_prop_dmg, aid_prop, aname_prop)
			result["hit"] = true
			result["surface"] = "metal"
			return result
		if sb.has_meta("supply_drop_pod"):
			var net_pod := _net()
			if is_instance_valid(net_pod) and bool(net_pod.call("is_client")):
				net_pod.call("request_damage", "__supply_drop__", eff_prop_dmg, current_weapon_id, hit_pos, Vector3.ZERO, false)
				if ev != null:
					if surface != "metal":
						ev.emit_signal("impact_vfx_requested", hit_pos, hit_normal, "metal", 0.9)
					ev.emit_signal("sfx_requested", "impact_metal", hit_pos, -2.5, randf_range(0.95, 1.12))
			elif sb.has_method("apply_damage"):
				var tid_prop: int = int(_player.get("team_id")) if is_instance_valid(_player) else -1
				sb.call("apply_damage", eff_prop_dmg, aid_prop, tid_prop)
			result["hit"] = true
			result["surface"] = "metal"
			return result

	if collider is RigidBody3D:
		var rb := collider as RigidBody3D
		rb.apply_impulse(ray_dir * (11.5 if current_weapon_id == "sniper" else 5.5), hit_pos - rb.global_position)
		result["hit"] = true
		return result

	var can_damage_world: bool = false
	if collider is CollisionObject3D:
		var clayer: int = (collider as CollisionObject3D).collision_layer
		can_damage_world = (clayer & (_GameConfig.LAYER_DESTRUCTIBLE | _GameConfig.LAYER_WORLD)) != 0
	if not can_damage_world and collider is Node and bool((collider as Node).get_meta("destructible", false)):
		can_damage_world = true

	if can_damage_world:
		var aid: String = str(_player.get("actor_id")) if is_instance_valid(_player) else "player"
		var aname: String = str(_player.get("actor_name")) if is_instance_valid(_player) else "科大战士"
		var dmg_res: Variant = null
		if _destruction_damage_cb.is_valid():
			dmg_res = _destruction_damage_cb.call(collider, shape_idx, wall_dmg, hit_pos, ray_dir, aid, aname, current_weapon_id)
		elif collider.has_method("damage_collider"):
			dmg_res = collider.call("damage_collider", collider, shape_idx, wall_dmg, hit_pos, ray_dir, aid, aname, current_weapon_id)
		elif get_tree() != null:
			var ds := get_tree().get_first_node_in_group("destruction_system")
			if is_instance_valid(ds) and ds.has_method("damage_collider"):
				dmg_res = ds.call("damage_collider", collider, shape_idx, wall_dmg, hit_pos, ray_dir, aid, aname, current_weapon_id)
		if dmg_res is Dictionary:
			var d := dmg_res as Dictionary
			result["hit"] = bool(d.get("hit", true))
			result["destroyed"] = int(d.get("destroyed", 0))
			var res_surf: String = str(d.get("surface", ""))
			if res_surf != "":
				result["surface"] = res_surf
		else:
			result["hit"] = true
	return result


func _get_sniper_bolt_envelope() -> float:
	if _bolt_cycle_timer <= 0.0 or _bolt_cycle_duration <= 0.001:
		return 0.0
	var elapsed: float = _bolt_cycle_duration - _bolt_cycle_timer
	var u: float = clampf((elapsed - 0.10) / maxf(0.10, _bolt_cycle_duration - 0.10), 0.0, 1.0)
	return sin(u * PI)


func _reset_sniper_bolt_pose() -> void:
	if is_instance_valid(_sniper_bolt_group):
		_sniper_bolt_group.position = _sniper_bolt_rest_pos
		_sniper_bolt_group.rotation = Vector3.ZERO


func _update_sniper_bolt_anim() -> void:
	if not is_instance_valid(_sniper_bolt_group):
		return
	if _bolt_cycle_timer <= 0.0:
		_reset_sniper_bolt_pose()
		return
	var elapsed: float = _bolt_cycle_duration - _bolt_cycle_timer
	var u: float = clampf((elapsed - 0.10) / maxf(0.10, _bolt_cycle_duration - 0.10), 0.0, 1.0)
	if u <= 0.0 or u >= 1.0:
		_reset_sniper_bolt_pose()
		return
	if not _sniper_casing_ejected and u >= 0.35:
		_sniper_casing_ejected = true
		_eject_brass_casing(true)
	# Crisp 3-phase bolt cycle: lift handle (0..0.22) -> pull back & push forward (0.22..0.78) -> lock down (0.78..1.0)
	var lift: float = clampf(sin(clampf(u / 0.28, 0.0, 1.0) * PI * 0.5), 0.0, 1.0)
	if u > 0.72:
		lift = clampf((1.0 - u) / 0.28, 0.0, 1.0)
	var pull: float = 0.0
	if u > 0.20 and u < 0.80:
		pull = sin(((u - 0.20) / 0.60) * PI)
	_sniper_bolt_group.position = _sniper_bolt_rest_pos + Vector3(0.0, 0.0, 0.058 * pull)
	_sniper_bolt_group.rotation = Vector3(0.0, 0.0, deg_to_rad(52.0 * lift))


func _reset_rifle_bolt_pose() -> void:
	if is_instance_valid(_rifle_bolt_node):
		_rifle_bolt_node.position = _rifle_bolt_rest_pos


func _update_rifle_bolt_anim() -> void:
	if not is_instance_valid(_rifle_bolt_node):
		return
	if _rifle_bolt_timer <= 0.0:
		_reset_rifle_bolt_pose()
		return
	var p: float = clampf(1.0 - (_rifle_bolt_timer / RIFLE_BOLT_DURATION), 0.0, 1.0)
	var kick: float = (p / 0.25) if p < 0.25 else clampf(1.0 - ((p - 0.25) / 0.75), 0.0, 1.0)
	_rifle_bolt_node.position = _rifle_bolt_rest_pos + Vector3(0.0, 0.0, 0.048 * kick)


func _reset_casing_pool() -> void:
	for slot in _casing_pool:
		slot["active"] = false
		slot["age"] = 0.0
		var raw_m: Variant = slot.get("mesh", null)
		if is_instance_valid(raw_m) and raw_m is MeshInstance3D:
			(raw_m as MeshInstance3D).visible = false


func _eject_brass_casing(is_sniper: bool) -> void:
	if _casing_pool.is_empty():
		return
	var slot: Dictionary = _casing_pool[_casing_pool_cursor]
	_casing_pool_cursor = (_casing_pool_cursor + 1) % _casing_pool.size()
	var raw_m: Variant = slot.get("mesh", null)
	if not is_instance_valid(raw_m) or not (raw_m is MeshInstance3D):
		return
	var mi := raw_m as MeshInstance3D

	var slot_key: String = "sniper" if is_sniper else "rifle"
	var port_model := Vector3(0.026, 0.206, 0.040 if is_sniper else 0.012)
	var port_local := port_model
	var raw_wn: Variant = _weapon_nodes.get(slot_key, null)
	if is_instance_valid(raw_wn) and raw_wn is Node3D and is_instance_valid(_weapon_holder):
		port_local = _weapon_holder.transform * ((raw_wn as Node3D).transform * port_model)

	slot["active"] = true
	slot["age"] = 0.0
	slot["lifetime"] = 0.55
	slot["pos"] = port_local
	slot["vel"] = Vector3(
		randf_range(1.6, 2.4),
		randf_range(1.1, 1.7),
		randf_range(0.3, 0.8)
	)
	slot["ang_vel"] = Vector3(
		randf_range(-32.0, 32.0),
		randf_range(18.0, 32.0),
		randf_range(-28.0, 28.0)
	)
	mi.scale = Vector3.ONE * (1.35 if is_sniper else 1.0)
	mi.position = port_local
	mi.rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
	mi.visible = (not _is_tps_hidden) and (_sniper_scope_blend <= 0.62)


func _update_casing_pool(delta: float) -> void:
	if _casing_pool.is_empty():
		return
	var show_casings: bool = (not _is_tps_hidden) and (_sniper_scope_blend <= 0.62)
	for slot in _casing_pool:
		if not bool(slot.get("active", false)):
			continue
		var age: float = float(slot.get("age", 0.0)) + delta
		var life: float = float(slot.get("lifetime", 0.55))
		var raw_m: Variant = slot.get("mesh", null)
		if age >= life or not is_instance_valid(raw_m) or not (raw_m is MeshInstance3D):
			slot["active"] = false
			if is_instance_valid(raw_m) and raw_m is MeshInstance3D:
				(raw_m as MeshInstance3D).visible = false
			continue
		var vel: Vector3 = (slot.get("vel", Vector3.ZERO) as Vector3) + Vector3(0.0, -9.8 * delta, 0.0)
		var pos: Vector3 = (slot.get("pos", Vector3.ZERO) as Vector3) + vel * delta
		var ang_vel: Vector3 = slot.get("ang_vel", Vector3.ZERO) as Vector3
		var mi := raw_m as MeshInstance3D
		slot["age"] = age
		slot["vel"] = vel
		slot["pos"] = pos
		mi.position = pos
		mi.rotation += ang_vel * delta
		mi.visible = show_casings


func _update_ammo_strip() -> void:
	if current_weapon_id != "rifle" and current_weapon_id != "sniper":
		return
	var raw_mat: Variant = _ammo_strip_mats.get(current_weapon_id, null)
	var raw_bar: Variant = _ammo_strip_bars.get(current_weapon_id, null)
	if not (is_instance_valid(raw_mat) and raw_mat is StandardMaterial3D and is_instance_valid(raw_bar) and raw_bar is MeshInstance3D):
		return
	var mat := raw_mat as StandardMaterial3D
	var bar := raw_bar as MeshInstance3D
	var cfg := get_current_weapon_config()
	var st: Dictionary = _ammo_state.get(current_weapon_id, {"mag": 0, "reserve": 0})
	var mag_size: int = maxi(1, int(cfg.get("mag_size", 30)))
	var mag: int = int(st.get("mag", mag_size))
	var ratio: float = clampf(float(mag) / float(mag_size), 0.0, 1.0)

	var col: Color
	if ratio > 0.50:
		col = Color(0.18, 0.92, 1.0)
	elif ratio > 0.25:
		col = Color(1.0, 0.68, 0.14)
	else:
		col = Color(1.0, 0.18, 0.16)

	var eff_ratio: float = ratio
	var energy: float = 2.4
	if is_reloading:
		var r_total: float = maxf(0.1, float(cfg.get("reload_time", 1.85)))
		var r_prog: float = clampf(1.0 - (_reload_timer / r_total), 0.0, 1.0)
		eff_ratio = lerpf(ratio, 1.0, r_prog)
		var pulse: float = 0.55 + 0.45 * sin(_magic_time * 10.0)
		energy = 1.1 + 1.4 * pulse
		col = col.lerp(Color(0.18, 0.92, 1.0), r_prog * 0.65)

	_current_ammo_strip_color = col
	mat.albedo_color = col
	mat.emission = col
	mat.emission_energy_multiplier = energy

	var bar_scale_z: float = maxf(0.02, eff_ratio)
	bar.visible = (eff_ratio > 0.001) or is_reloading
	bar.scale = Vector3(1.0, 1.0, bar_scale_z)
	var rest_z: float = float(_ammo_strip_rest_z.get(current_weapon_id, 0.04))
	var len_z: float = float(_ammo_strip_lens.get(current_weapon_id, 0.092))
	# Anchor toward front (-Z) so strip drains cleanly from rear toward muzzle
	bar.position.z = rest_z - len_z * 0.5 * (1.0 - bar_scale_z)


func _sync_q_conduit_visibility() -> void:
	var q_active: bool = _is_skill_equipped and not _is_wall_preview
	for raw_n in _q_conduit_nodes:
		if is_instance_valid(raw_n) and raw_n is Node3D:
			(raw_n as Node3D).visible = q_active
	if is_instance_valid(_q_conduit_mat):
		if q_active:
			var thrust: float = clampf(_cast_thrust_anim, 0.0, 1.0)
			_q_conduit_mat.emission_energy_multiplier = 1.65 + 0.45 * sin(_magic_time * 5.0) + thrust * 1.4
		else:
			_q_conduit_mat.emission_energy_multiplier = 0.0


func get_viewmodel_qa_metrics() -> Dictionary:
	var active_casings: int = 0
	for slot in _casing_pool:
		if bool(slot.get("active", false)):
			active_casings += 1
	var strip_key: String = current_weapon_id if (current_weapon_id == "rifle" or current_weapon_id == "sniper") else "rifle"
	var has_strip: bool = (
		_ammo_strip_bars.has(strip_key)
		and is_instance_valid(_ammo_strip_bars[strip_key])
		and _ammo_strip_mats.has(strip_key)
		and is_instance_valid(_ammo_strip_mats[strip_key])
	)
	var cuffs_ok: bool = _forearm_cuff_nodes.size() >= 2 and is_instance_valid(_wrist_telemetry_node)
	for raw_c in _forearm_cuff_nodes:
		if not is_instance_valid(raw_c):
			cuffs_ok = false
			break
	var q_orb_ok: bool = (
		is_instance_valid(_magic_core_mat)
		and is_instance_valid(_magic_core_mat.shader)
		and is_instance_valid(_magic_ring_outer_mat)
		and is_instance_valid(_magic_ring_outer_mat.shader)
	)
	var pbr_ok: bool = (
		_WeaponMeshFactory.has_pbr_textures()
		and is_instance_valid(_arm_ripstop_normal_tex)
		and is_instance_valid(_arm_ripstop_rough_tex)
	)
	return {
		"has_pbr_textures": pbr_ok,
		"casing_pool_size": _casing_pool.size(),
		"active_casings": active_casings,
		"has_ammo_strip": has_strip,
		"ammo_strip_color": _current_ammo_strip_color,
		"has_forearm_cuffs": cuffs_ok,
		"q_orb_shader_active": q_orb_ok,
	}


func _detect_surface_type(collider: Variant, hit_pos: Vector3 = Vector3.ZERO) -> String:
	if not is_instance_valid(collider):
		return "concrete"
	if collider is Node:
		var n := collider as Node
		var mk: String = str(n.get_meta("material_key", "")).to_lower()
		if mk != "":
			if "glass" in mk:
				return "glass"
			if "brick" in mk or "terracotta" in mk:
				return "brick"
			if "wood" in mk or "slat" in mk or "tree" in mk:
				return "wood"
			if "grass" in mk or "lawn" in mk:
				return "grass"
			if "metal" in mk or "steel" in mk or "mullion" in mk:
				return "metal"
			if "plaster" in mk:
				return "plaster"
			if "concrete" in mk or "granite" in mk or "terrazzo" in mk:
				return "concrete"
			return mk
		if n.has_meta("material_type"):
			return str(n.get_meta("material_type"))
		if n.has_meta("surface_type"):
			return str(n.get_meta("surface_type"))
		if n.has_meta("destructible_ground"):
			var p := n.get_parent()
			if is_instance_valid(p) and p.has_method("get_surface_type_at"):
				return str(p.call("get_surface_type_at", hit_pos.x, hit_pos.z))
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

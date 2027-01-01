class_name PlayerController
extends CharacterBody3D
## Native Godot 4.8 Forward+ Player Movement, Weapons, Grapple & Skill-State Controller.
## All inputs go strictly through Godot InputMap actions (100% compatible with custom keybinds!):
##   - move_* (WASD)  : Crisp state-machine walk (5.6 m/s) & crouch (3.0 m/s)
##   - sprint (Shift) : Sprint / 疾跑 (9.4 m/s), +6° FOV boost, low-ready pose — NEVER triggers grapple!
##   - grapple (E)    : Grappling Hook ONLY (46m lock-on, cooldown starts immediately on fire!)
##   - skill_toggle (Q): Toggle Quantum Arcane Magic State ON/OFF (NEVER instant fire!)
##                       * Holsters firearm & raises BOTH 2-Bone IK hands around floating Magic Orb & Rune Rings!
##                       * LMB (fire) palm-thrust casts STRAIGHT-LINE ZERO-DROP Arcane Energy Orb (40 m/s, gravity = 0)
##                       * RMB (aim) enters Magic Focus Zoom (FOV 75° -> 52°) + shimmering Arcane Targeting Sigil!
##   - skill_wall (F)  : Deploy Destructible Physical Concrete Wall ahead (works on ground AND mid-air!)
##   - jump (Space)   : Jump (coyote 0.12s, buffer 0.12s), smooth 0.42m stair step-up, mid-grapple vault boost!
##   - crouch (C/Ctrl): Smooth crouch (1.75m -> 1.15m) with ceiling clearance check
##   - camera_toggle (V): Smooth toggle 1st-Person View <-> 3rd-Person View (real rigged Soldier.glb!)

const _WeaponMeshFactory := preload("res://scripts/player/weapon_mesh_factory.gd")
const _GameConfig := preload("res://scripts/core/game_config.gd")
const WeaponManagerScript := preload("res://scripts/player/weapon_manager.gd")
const GrappleControllerScript := preload("res://scripts/player/grapple_controller.gd")
const SkillManagerScript := preload("res://scripts/player/skill_manager.gd")

const WALK_SPEED: float = 5.6
const SPRINT_SPEED: float = 9.4
const CROUCH_SPEED: float = 3.1
const ADS_SPEED_MULT: float = 0.58
const GROUND_ACCEL: float = 34.0
const GROUND_DECEL: float = 30.0
const AIR_ACCEL: float = 15.0
const JUMP_VELOCITY: float = 7.2
const COYOTE_TIME: float = 0.12
const JUMP_BUFFER_TIME: float = 0.12
const STAIR_MAX_STEP: float = 0.42
const GRAPPLE_STEP_MAX: float = 0.85

const STAND_HEIGHT: float = 1.75
const CROUCH_HEIGHT: float = 1.15
const STAND_EYE: float = 1.62
const CROUCH_EYE: float = 1.00

const FOV_NORMAL: float = 75.0
const FOV_SPRINT: float = 81.0 # +6° crisp sprint FOV widen
const TPS_SPRING_NORMAL: float = 3.45
const TPS_SPRING_ADS: float = 1.85

# Out-of-Combat Auto Health Regeneration (5.0s delay -> 12.0 HP/sec)
const HEALTH_REGEN_DELAY: float = 5.0
const HEALTH_REGEN_RATE: float = 12.0

# Multiplayer 30Hz state bitmask (matches RemotePlayer.FLAG_*)
const NET_FLAG_GROUNDED: int = 1
const NET_FLAG_SPRINTING: int = 2
const NET_FLAG_CROUCHING: int = 4
const NET_FLAG_ADS: int = 8
const NET_FLAG_SKILL_ACTIVE: int = 16
const NET_FLAG_ALIVE: int = 32
const NET_FLAG_FIRING: int = 64
const NET_STATE_SEND_INTERVAL: float = 1.0 / 30.0

# Combatant Contract
var peer_id: int = 1
var actor_id: String = "player"
var actor_name: String = "科大战士"
var team: String = "blue"
var team_id: int = _GameConfig.TEAM_DEFENDERS
var hp: float = _GameConfig.PLAYER_MAX_HP
var max_hp: float = _GameConfig.PLAYER_MAX_HP
var input_enabled: bool = true

# Multiplayer state sync accumulators (inactive when NetworkManager.is_offline())
var _net_send_accum: float = 0.0
var _net_firing_timer: float = 0.0

# Locomotion & View State
var is_third_person: bool = false
var is_sprinting: bool = false
var is_crouching: bool = false
var is_ads: bool = false
var movement_state: String = "IDLE"

# Subsystems
var weapon_manager: Node3D = null
var grapple_controller: Node3D = null
var skill_manager: Node3D = null

# Internal Physics & Feel Timers
var _coyote_timer: float = 0.0
var _jump_buffer_timer: float = 0.0
var _spawn_invuln_timer: float = 0.0
var _time_since_last_damage: float = 0.0
var _is_health_regenerating: bool = false
var _death_emitted_this_life: bool = false
var _walk_speed: float = WALK_SPEED
var _sprint_speed: float = SPRINT_SPEED
var _crouch_speed: float = CROUCH_SPEED
var _jump_velocity: float = JUMP_VELOCITY
var _fov_sprint: float = FOV_SPRINT
var _health_regen_delay: float = HEALTH_REGEN_DELAY
var _health_regen_rate: float = HEALTH_REGEN_RATE
var _fall_peak_vy: float = 0.0
var _was_on_floor: bool = true
var _footstep_timer: float = 0.0
var _current_height: float = STAND_HEIGHT
var _current_eye_y: float = STAND_EYE
var _step_cam_offset: float = 0.0
var _headbob_phase: float = 0.0
var _headbob_y: float = 0.0
var _strafe_roll_deg: float = 0.0
var _pitch_rad: float = 0.0
var _parapet_wall_slide_timer: float = 0.0
var _parapet_mantle_dir: Vector3 = Vector3.ZERO

# Tactical Crouch-Slide, Supply Buff & Grapple-Kill Window State
var _slide_duration: float = 0.65
var _slide_initial_speed: float = 12.2
var _slide_end_speed: float = 3.1
var _slide_min_sprint_speed: float = 7.2
var _slide_cooldown: float = 1.1
var _slide_camera_roll_deg: float = 7.0
var _slide_capsule_height: float = 1.02
var _slide_eye_height: float = 0.80
var _is_sliding: bool = false
var _slide_timer: float = 0.0
var _slide_cooldown_timer: float = 0.0
var _slide_dir: Vector3 = Vector3.FORWARD
var _slide_roll_sign: float = 1.0
var _slide_dust_timer: float = 0.0
var _buff_sprint_scale: float = 1.0
var _supply_shield: float = 0.0
var _active_supply_buff: String = ""
var _supply_buff_timer: float = 0.0
var _was_grappling_prev: bool = false
var _post_grapple_air_timer: float = 0.0

# Camera Recoil & Trauma Shake (adapted from Jeheno & Godot TPS Demo)
var _recoil_target: Vector3 = Vector3.ZERO
var _recoil_current: Vector3 = Vector3.ZERO
var _shake_trauma: float = 0.0
var _shake_time: float = 0.0
var _shake_noise: FastNoiseLite = FastNoiseLite.new()

# Pre-allocated stair step collision scratch objects (zero per-frame heap allocations!)
var _stair_col_hit: KinematicCollision3D = KinematicCollision3D.new()
var _stair_col_up: KinematicCollision3D = KinematicCollision3D.new()
var _stair_col_down: KinematicCollision3D = KinematicCollision3D.new()

# QA Overrides
var _qa_sprint_override: bool = false
var _qa_ads_override: bool = false

# Scene Hierarchy
var _collision_shape: CollisionShape3D = null
var _capsule_shape: CapsuleShape3D = null
var _head_pivot: Node3D = null
var _recoil_shake_pivot: Node3D = null
var _fps_camera: Camera3D = null
var _tps_spring_arm: SpringArm3D = null
var _tps_camera: Camera3D = null

# Real Rigged 3rd-Person Tactical Humanoid Character (soldier / Soldier.glb)
var _tps_rig_root: Node3D = null
var _tps_skeleton: Skeleton3D = null
var _tps_hand_r_idx: int = -1
var _tps_hand_l_idx: int = -1
var _tps_anim_player: AnimationPlayer = null
var _tps_meshes: Array = []
var _tps_soldier_mats: Array = [] # Array of { "mat": StandardMaterial3D, "is_visor": bool }
var _tps_weapon_mount: Node3D = null
var _tps_rifle_prop: Node3D = null
var _tps_sniper_prop: Node3D = null
var _tps_magic_aura: Node3D = null
var _tps_magic_ring_a: MeshInstance3D = null
var _tps_magic_ring_b: MeshInstance3D = null
var _tps_wall_aura: Node3D = null
var _tps_current_anim: String = ""
var _tps_flinch_timer: float = 0.0


func _events() -> Node:
	return get_node_or_null("/root/GameEvents")


func _config_node() -> Node:
	return get_node_or_null("/root/GameConfig")


func _assets() -> Node:
	return get_node_or_null("/root/AssetLibrary")


func _net() -> Node:
	return get_node_or_null("/root/NetworkManager")


func _is_mp() -> bool:
	var net := _net()
	return is_instance_valid(net) and bool(net.call("is_multiplayer"))


func _is_mp_client() -> bool:
	var net := _net()
	return is_instance_valid(net) and bool(net.call("is_client"))


func _ready() -> void:
	add_to_group("combatants")
	add_to_group("player")

	collision_layer = _GameConfig.LAYER_PLAYER
	collision_mask = _GameConfig.MASK_PLAYER_COLLISION
	floor_max_angle = deg_to_rad(50.0)
	floor_snap_length = 0.25
	wall_min_slide_angle = deg_to_rad(15.0)

	_shake_noise.seed = 1958
	_shake_noise.frequency = 0.025
	_shake_noise.fractal_octaves = 2

	_death_emitted_this_life = false
	apply_gameplay_tuning()
	_build_player_rig()
	_connect_events()

	var ev := _events()
	if ev != null:
		ev.emit_signal("player_spawned", self)
		ev.emit_signal("player_health_changed", hp, max_hp)
		ev.emit_signal("camera_mode_changed", is_third_person)
		ev.emit_signal("sprint_state_changed", false)


func apply_gameplay_tuning() -> void:
	var mv: Dictionary = _load_tuning_section("movement")
	_walk_speed = maxf(1.0, float(mv.get("walk_speed", WALK_SPEED)))
	_sprint_speed = maxf(_walk_speed, float(mv.get("sprint_speed", SPRINT_SPEED)))
	_crouch_speed = maxf(1.0, float(mv.get("crouch_speed", CROUCH_SPEED)))
	_jump_velocity = maxf(1.0, float(mv.get("jump_velocity", JUMP_VELOCITY)))
	_fov_sprint = clampf(float(mv.get("fov_sprint", FOV_SPRINT)), FOV_NORMAL, 110.0)

	var cb: Dictionary = _load_tuning_section("combat")
	_health_regen_delay = maxf(0.5, float(cb.get("regen_delay_sec", HEALTH_REGEN_DELAY)))
	_health_regen_rate = maxf(0.5, float(cb.get("regen_rate_hp_s", HEALTH_REGEN_RATE)))

	var sl: Dictionary = _load_tuning_section("slide")
	if not sl.is_empty():
		_slide_duration = maxf(0.15, float(sl.get("slide_duration", 0.65)))
		_slide_initial_speed = maxf(4.0, float(sl.get("slide_initial_speed", 12.2)))
		_slide_end_speed = maxf(1.5, float(sl.get("slide_end_speed", 3.1)))
		_slide_min_sprint_speed = maxf(2.0, float(sl.get("slide_min_sprint_speed", 7.2)))
		_slide_cooldown = maxf(0.1, float(sl.get("slide_cooldown", 1.1)))
		_slide_camera_roll_deg = clampf(float(sl.get("slide_camera_roll_deg", 7.0)), 0.0, 20.0)
		_slide_capsule_height = clampf(float(sl.get("slide_capsule_height", 1.02)), 0.6, STAND_HEIGHT)
		_slide_eye_height = clampf(float(sl.get("slide_eye_height", 0.80)), 0.4, STAND_EYE)

	if is_instance_valid(grapple_controller) and grapple_controller.has_method("apply_gameplay_tuning"):
		grapple_controller.call("apply_gameplay_tuning")


func _load_tuning_section(section_key: String) -> Dictionary:
	const LOADER_PATH := "res://scripts/player/tuning_loader.gd"
	if ResourceLoader.exists(LOADER_PATH):
		var res: Variant = load(LOADER_PATH)
		if is_instance_valid(res) and res is GDScript:
			var sc := res as GDScript
			if section_key == "movement" and sc.has_method("get_movement"):
				var got_mv: Variant = sc.call("get_movement")
				if got_mv is Dictionary:
					return got_mv as Dictionary
			elif section_key == "slide" and sc.has_method("get_slide_tuning"):
				var got_sl: Variant = sc.call("get_slide_tuning")
				if got_sl is Dictionary:
					return got_sl as Dictionary
			elif section_key == "combat" and sc.has_method("get_combat"):
				var got_cb: Variant = sc.call("get_combat")
				if got_cb is Dictionary:
					return got_cb as Dictionary
			elif sc.has_method("load_tuning"):
				var full: Variant = sc.call("load_tuning")
				if full is Dictionary and (full as Dictionary).get(section_key) is Dictionary:
					return (full as Dictionary)[section_key] as Dictionary
	if FileAccess.file_exists(_GameConfig.TUNING_JSON_PATH):
		var raw: String = FileAccess.get_file_as_string(_GameConfig.TUNING_JSON_PATH)
		var parsed: Variant = JSON.parse_string(raw)
		if parsed is Dictionary:
			var pd := parsed as Dictionary
			if section_key == "slide" and pd.get("movement") is Dictionary:
				return pd["movement"] as Dictionary
			if pd.get(section_key) is Dictionary:
				return pd[section_key] as Dictionary
	return {}


func _connect_events() -> void:
	var ev := _events()
	if ev != null and ev.has_signal("camera_shake_requested"):
		if not ev.is_connected("camera_shake_requested", Callable(self, "_on_camera_shake_requested")):
			ev.connect("camera_shake_requested", Callable(self, "_on_camera_shake_requested"))


func _exit_tree() -> void:
	_tps_meshes.clear()
	_tps_soldier_mats.clear()
	var ev := _events()
	if ev != null and ev.has_signal("camera_shake_requested"):
		if ev.is_connected("camera_shake_requested", Callable(self, "_on_camera_shake_requested")):
			ev.disconnect("camera_shake_requested", Callable(self, "_on_camera_shake_requested"))


func _build_player_rig() -> void:
	# 1. Capsule CollisionShape3D (1.75m human scale, radius 0.36m)
	_collision_shape = get_node_or_null("CollisionShape3D") as CollisionShape3D
	if _collision_shape == null:
		_collision_shape = CollisionShape3D.new()
		_collision_shape.name = "CollisionShape3D"
		add_child(_collision_shape)
	_capsule_shape = CapsuleShape3D.new()
	_capsule_shape.radius = _GameConfig.PLAYER_RADIUS
	_capsule_shape.height = STAND_HEIGHT
	_collision_shape.shape = _capsule_shape
	_collision_shape.position = Vector3(0.0, STAND_HEIGHT * 0.5, 0.0)

	# 2. Head & Camera Hierarchy
	_head_pivot = Node3D.new()
	_head_pivot.name = "HeadPivot"
	_head_pivot.position = Vector3(0.0, STAND_EYE, 0.0)
	add_child(_head_pivot)

	_recoil_shake_pivot = Node3D.new()
	_recoil_shake_pivot.name = "RecoilShakePivot"
	_head_pivot.add_child(_recoil_shake_pivot)

	_fps_camera = Camera3D.new()
	_fps_camera.name = "FPSCamera"
	_fps_camera.fov = FOV_NORMAL
	_fps_camera.near = 0.05
	_fps_camera.far = 620.0
	_fps_camera.current = not is_third_person
	_recoil_shake_pivot.add_child(_fps_camera)

	# SpringArm3D prevents 3rd-person camera from ever clipping inside building walls!
	_tps_spring_arm = SpringArm3D.new()
	_tps_spring_arm.name = "ThirdPersonSpringArm"
	_tps_spring_arm.collision_mask = _GameConfig.MASK_SOLID_WORLD
	_tps_spring_arm.spring_length = TPS_SPRING_NORMAL
	_tps_spring_arm.margin = 0.24
	_tps_spring_arm.position = Vector3(0.56, 0.20, 0.0)
	_tps_spring_arm.add_excluded_object(get_rid())
	_recoil_shake_pivot.add_child(_tps_spring_arm)

	_tps_camera = Camera3D.new()
	_tps_camera.name = "TPSCamera"
	_tps_camera.fov = FOV_NORMAL
	_tps_camera.near = 0.08
	_tps_camera.far = 620.0
	_tps_camera.current = is_third_person
	_tps_spring_arm.add_child(_tps_camera)

	# 3. FPS Viewmodel & Weapons (mounted under FPSCamera)
	weapon_manager = WeaponManagerScript.new()
	weapon_manager.name = "WeaponManager"
	_fps_camera.add_child(weapon_manager)
	weapon_manager.call("setup", self, Callable(self, "_add_camera_recoil"))

	# 4. Grappling Hook Controller (E ONLY)
	grapple_controller = GrappleControllerScript.new()
	grapple_controller.name = "GrappleController"
	add_child(grapple_controller)
	grapple_controller.call("setup", self)

	# 5. Demolition Bomb Skill Manager (Q Toggle -> LMB Launch / RMB Aim)
	skill_manager = SkillManagerScript.new()
	skill_manager.name = "SkillManager"
	add_child(skill_manager)
	skill_manager.call("setup", self, weapon_manager)

	# 6. Real Rigged 3rd-Person Tactical Humanoid Character (soldier / Soldier.glb)
	_build_tps_hero_rig()
	_apply_camera_mode_visuals()


func _build_tps_hero_rig() -> void:
	_tps_rig_root = Node3D.new()
	_tps_rig_root.name = "TPSHeroRoot"
	add_child(_tps_rig_root)

	var assets := _assets()
	if assets == null or not assets.has_method("instantiate_scene"):
		return
	var hero: Node3D = assets.call("instantiate_scene", "soldier") as Node3D
	if hero == null:
		return
	# Verified from Soldier.glb dump: height is 1.83m and visor/toes ALREADY face -Z -> scale 0.96, rotation.y = 0.0!
	hero.scale = Vector3.ONE * 0.96
	hero.rotation.y = 0.0
	_tps_rig_root.add_child(hero)

	_tps_meshes.clear()
	_tps_soldier_mats.clear()
	_collect_and_tint_tps_meshes(hero)
	_apply_tps_team_tint()

	_tps_skeleton = _find_skeleton(hero)
	if _tps_skeleton != null:
		_tps_hand_r_idx = _tps_skeleton.find_bone("mixamorig_RightHand")
		_tps_hand_l_idx = _tps_skeleton.find_bone("mixamorig_LeftHand")

	_tps_anim_player = _find_animation_player(hero)
	if _tps_anim_player != null:
		# Clone default AnimationLibrary and force smooth looping on Idle / Walk / Run!
		if _tps_anim_player.has_animation_library(""):
			var cloned_lib := _tps_anim_player.get_animation_library("").duplicate(true) as AnimationLibrary
			if cloned_lib != null:
				for clip_name in ["Idle", "Walk", "Run"]:
					if cloned_lib.has_animation(clip_name):
						var anim := cloned_lib.get_animation(clip_name)
						if anim != null:
							anim.loop_mode = Animation.LOOP_LINEAR
				_tps_anim_player.remove_animation_library("")
				_tps_anim_player.add_animation_library("", cloned_lib)
		_play_tps_anim("Idle", 0.0)

	# Attached PBR Weapons synced cleanly to Soldier's right hand & aiming forward along -Z!
	_tps_weapon_mount = Node3D.new()
	_tps_weapon_mount.name = "TPSWeaponMount"
	_tps_weapon_mount.position = Vector3(0.24, 1.16, -0.26)
	_tps_rig_root.add_child(_tps_weapon_mount)

	var tps_rifle: Node3D = _WeaponMeshFactory.build_tactical_rifle(true)
	if tps_rifle != null:
		_tps_rifle_prop = Node3D.new()
		_tps_rifle_prop.name = "TPSRifleProp"
		tps_rifle.scale = Vector3.ONE * 0.94
		tps_rifle.position = Vector3(0.0, -0.14, -0.14)
		_tps_rifle_prop.add_child(tps_rifle)
		_tps_weapon_mount.add_child(_tps_rifle_prop)
		_collect_geometry_nodes(_tps_rifle_prop, _tps_meshes)

	var tps_sniper: Node3D = _WeaponMeshFactory.build_precision_sniper(true)
	if tps_sniper != null:
		_tps_sniper_prop = Node3D.new()
		_tps_sniper_prop.name = "TPSSniperProp"
		_tps_sniper_prop.visible = false
		tps_sniper.scale = Vector3.ONE * 0.98
		tps_sniper.position = Vector3(0.0, -0.14, -0.16)
		_tps_sniper_prop.add_child(tps_sniper)
		_tps_weapon_mount.add_child(_tps_sniper_prop)
		_collect_geometry_nodes(_tps_sniper_prop, _tps_meshes)

	# 3rd-Person Arcane Magic Aura (Q) & Architectural Barrier Frame Aura (F)
	_build_tps_magic_aura()


func _build_tps_magic_aura() -> void:
	_tps_magic_aura = Node3D.new()
	_tps_magic_aura.name = "TPSMagicAura"
	_tps_magic_aura.position = Vector3(0.0, 1.30, -0.44)
	_tps_magic_aura.visible = false
	_tps_rig_root.add_child(_tps_magic_aura)

	var orb_mi := MeshInstance3D.new()
	var orb_m := SphereMesh.new()
	orb_m.radius = 0.085
	orb_m.height = 0.17
	orb_m.radial_segments = 12
	orb_m.rings = 8
	orb_mi.mesh = orb_m
	orb_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var orb_mat := StandardMaterial3D.new()
	orb_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	orb_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	orb_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	orb_mat.albedo_color = Color(0.42, 0.92, 1.0, 0.88)
	orb_mat.emission_enabled = true
	orb_mat.emission = Color(0.32, 0.88, 1.0)
	orb_mat.emission_energy_multiplier = 3.5
	orb_mi.material_override = orb_mat
	_tps_magic_aura.add_child(orb_mi)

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
	var q_mesh := QuadMesh.new()
	q_mesh.size = Vector2(0.46, 0.46)
	var mat_a := ShaderMaterial.new()
	mat_a.shader = ring_shader
	mat_a.set_shader_parameter("col", Vector3(0.28, 0.92, 1.0))
	var mat_b := ShaderMaterial.new()
	mat_b.shader = ring_shader
	mat_b.set_shader_parameter("col", Vector3(1.0, 0.80, 0.34))

	_tps_magic_ring_a = MeshInstance3D.new()
	_tps_magic_ring_a.mesh = q_mesh
	_tps_magic_ring_a.material_override = mat_a
	_tps_magic_ring_a.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_tps_magic_aura.add_child(_tps_magic_ring_a)

	_tps_magic_ring_b = MeshInstance3D.new()
	_tps_magic_ring_b.mesh = q_mesh
	_tps_magic_ring_b.scale = Vector3.ONE * 0.74
	_tps_magic_ring_b.rotation = Vector3(deg_to_rad(58.0), deg_to_rad(25.0), 0.0)
	_tps_magic_ring_b.material_override = mat_b
	_tps_magic_ring_b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_tps_magic_aura.add_child(_tps_magic_ring_b)

	var aura_light := OmniLight3D.new()
	aura_light.light_color = Color(0.35, 0.88, 1.0)
	aura_light.light_energy = 2.2
	aura_light.omni_range = 3.2
	aura_light.shadow_enabled = false
	_tps_magic_aura.add_child(aura_light)

	# 3rd-Person Cyan Holographic Architectural Frame (visible in F Barrier Wall mode!)
	_tps_wall_aura = Node3D.new()
	_tps_wall_aura.name = "TPSWallAura"
	_tps_wall_aura.position = Vector3(0.0, 1.26, -0.52)
	_tps_wall_aura.visible = false
	_tps_rig_root.add_child(_tps_wall_aura)
	var w_mat := StandardMaterial3D.new()
	w_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	w_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	w_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	w_mat.albedo_color = Color(0.34, 0.88, 1.0, 0.72)
	w_mat.emission_enabled = true
	w_mat.emission = Color(0.30, 0.86, 1.0)
	w_mat.emission_energy_multiplier = 2.5
	for b_def: Array in [
		[Vector3(0.68, 0.024, 0.024), Vector3(0.0, 0.24, 0.0)],
		[Vector3(0.68, 0.024, 0.024), Vector3(0.0, -0.24, 0.0)],
		[Vector3(0.024, 0.48, 0.024), Vector3(-0.34, 0.0, 0.0)],
		[Vector3(0.024, 0.48, 0.024), Vector3(0.34, 0.0, 0.0)],
	]:
		var bi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = b_def[0]
		bi.mesh = bm
		bi.position = b_def[1]
		bi.material_override = w_mat
		bi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_tps_wall_aura.add_child(bi)


func _collect_and_tint_tps_meshes(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		_tps_meshes.append(mi)
		var is_visor_mesh: bool = "visor" in mi.name.to_lower()
		if mi.mesh != null:
			var sc: int = mi.mesh.get_surface_count()
			for s in range(sc):
				var base_mat := mi.get_active_material(s)
				if base_mat is StandardMaterial3D:
					var dup := (base_mat as StandardMaterial3D).duplicate() as StandardMaterial3D
					var mname := dup.resource_name.to_lower()
					var is_visor: bool = is_visor_mesh or "visor" in mname or "eye" in mname
					_tps_soldier_mats.append({
						"mat": dup,
						"is_visor": is_visor,
						"base_albedo": dup.albedo_color,
					})
					mi.set_surface_override_material(s, dup)
	for child in node.get_children():
		_collect_and_tint_tps_meshes(child)


func _apply_tps_team_tint() -> void:
	var is_red: bool = (team.to_lower() == "red")
	for entry in _tps_soldier_mats:
		var raw_mat: Variant = entry.get("mat", null)
		if not is_instance_valid(raw_mat) or not (raw_mat is StandardMaterial3D):
			continue
		var mat := raw_mat as StandardMaterial3D
		if bool(entry.get("is_visor", false)):
			mat.albedo_texture = null
			mat.metallic = 0.85
			mat.roughness = 0.14
			mat.emission_enabled = true
			mat.emission_energy_multiplier = 2.2
			if is_red:
				mat.albedo_color = Color(0.92, 0.36, 0.10)
				mat.emission = Color(1.0, 0.44, 0.12)
			else:
				mat.albedo_color = Color(0.14, 0.74, 1.0)
				mat.emission = Color(0.10, 0.78, 1.0)
		else:
			var base_col: Color = entry.get("base_albedo", Color.WHITE)
			var accent: Color = Color(0.56, 0.22, 0.22) if is_red else Color(0.22, 0.48, 0.86)
			mat.albedo_color = base_col.lerp(accent, 0.38)


func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for child in node.get_children():
		var found := _find_skeleton(child)
		if found != null:
			return found
	return null


func _collect_geometry_nodes(node: Node, out: Array) -> void:
	if node is GeometryInstance3D:
		out.append(node)
	for child in node.get_children():
		_collect_geometry_nodes(child, out)


func _find_animation_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for child in node.get_children():
		var found := _find_animation_player(child)
		if found != null:
			return found
	return null


func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled or not is_alive():
		return

	if event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		var motion := event as InputEventMouseMotion
		var base_sens: float = _GameConfig.MOUSE_SENSITIVITY_DEFAULT
		var cfg_node := _config_node()
		if cfg_node != null:
			var ms: Variant = cfg_node.get("match_settings")
			if ms is Dictionary:
				base_sens = float((ms as Dictionary).get("mouse_sensitivity", base_sens))
		var ads_mult: float = _GameConfig.ADS_SENSITIVITY_MULT
		if is_ads:
			var cur_cam := get_active_camera()
			if cur_cam != null:
				ads_mult = minf(ads_mult, clampf(cur_cam.fov / FOV_NORMAL, 0.20, 0.85))
		var sens: float = base_sens * (ads_mult if is_ads else 1.0)
		rotate_y(-motion.relative.x * sens)
		_pitch_rad = clampf(_pitch_rad - motion.relative.y * sens, deg_to_rad(-86.0), deg_to_rad(86.0))
		if _head_pivot != null:
			_head_pivot.rotation.x = _pitch_rad
		if weapon_manager != null:
			weapon_manager.call("add_mouse_sway", motion.relative)
		return

	if event is InputEventMouseButton and event.pressed and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_exit_skill_and_cycle_weapon(-1)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_exit_skill_and_cycle_weapon(1)


func _physics_process(delta: float) -> void:
	if _spawn_invuln_timer > 0.0:
		_spawn_invuln_timer = maxf(0.0, _spawn_invuln_timer - delta)
	if _net_firing_timer > 0.0:
		_net_firing_timer = maxf(0.0, _net_firing_timer - delta)
	if _slide_cooldown_timer > 0.0:
		_slide_cooldown_timer = maxf(0.0, _slide_cooldown_timer - delta)
	if _supply_buff_timer > 0.0:
		_supply_buff_timer -= delta
		if _supply_buff_timer <= 0.0:
			clear_supply_buff()

	var active_cam: Camera3D = get_active_camera()

	if grapple_controller != null:
		grapple_controller.call("update_targeting", active_cam, delta)

	if not is_alive():
		_update_camera_effects(delta, Vector2.ZERO, 0.0)
		if skill_manager != null:
			skill_manager.call("update_skill", delta, active_cam, false, false)
		_tick_network_state_sync(delta)
		return

	var move_input := Vector2.ZERO
	var grapple_just_launched := false
	if input_enabled:
		var was_grappling_pre: bool = grapple_controller != null and bool(grapple_controller.get("is_grappling"))
		_handle_combat_inputs(active_cam)
		var is_grappling_now: bool = grapple_controller != null and bool(grapple_controller.get("is_grappling"))
		grapple_just_launched = (not was_grappling_pre) and is_grappling_now
		move_input = _read_move_input()
		var jump_pressed_now: bool = Input.is_action_just_pressed("jump")
		if grapple_just_launched:
			if _is_sliding:
				_is_sliding = false
				_slide_timer = 0.0
				_slide_dust_timer = 0.0
				_slide_cooldown_timer = _slide_cooldown
				if _has_standing_headroom():
					is_crouching = false
			# Jumping immediately before or on the exact same tick as E grapple MUST NOT auto-cancel the grapple!
			# If Space was also pressed while grounded/coyote, grant crisp jump lift and clear jump buffer.
			if (jump_pressed_now or _jump_buffer_timer > 0.0) and _coyote_timer > 0.0:
				velocity.y = maxf(velocity.y, _jump_velocity)
			_jump_buffer_timer = 0.0
			_coyote_timer = 0.0
			_parapet_wall_slide_timer = 0.0
			_parapet_mantle_dir = Vector3.ZERO
		elif jump_pressed_now:
			var allow_jump_buf := true
			if is_grappling_now and grapple_controller.has_method("get_grapple_elapsed"):
				if float(grapple_controller.call("get_grapple_elapsed")) < 0.20:
					allow_jump_buf = false
			if allow_jump_buf:
				_jump_buffer_timer = JUMP_BUFFER_TIME
	else:
		_update_ads_state(_qa_ads_override)

	# Trigger Tactical Crouch-Slide if sprinting/fast on ground and crouch just pressed
	if (
		input_enabled
		and not grapple_just_launched
		and is_on_floor()
		and Vector2(velocity.x, velocity.z).length() >= _slide_min_sprint_speed
		and not _is_sliding
		and not (grapple_controller != null and bool(grapple_controller.get("is_grappling")))
		and _slide_cooldown_timer <= 0.0
		and Input.is_action_just_pressed("crouch")
	):
		_start_slide(move_input)

	# Update locomotion state & velocity
	_process_crouch(delta)
	_process_movement(delta, move_input, active_cam)
	# Drive smooth 0.14s whip-recoil cable retract when detached
	if grapple_controller != null and not bool(grapple_controller.get("is_grappling")):
		grapple_controller.call("update_visual_retract", _get_grapple_source_pos(), delta)
	_move_with_stair_step(delta)
	_process_landing_and_footsteps(delta)

	var is_grapple_after: bool = grapple_controller != null and bool(grapple_controller.get("is_grappling"))
	if is_grapple_after:
		_was_grappling_prev = true
		_post_grapple_air_timer = 1.8
	elif _was_grappling_prev:
		_was_grappling_prev = false
		_post_grapple_air_timer = 1.8
	elif _post_grapple_air_timer > 0.0:
		if is_on_floor():
			_post_grapple_air_timer = 0.0
		else:
			_post_grapple_air_timer = maxf(0.0, _post_grapple_air_timer - delta)

	if skill_manager != null:
		skill_manager.call("update_skill", delta, active_cam, is_ads, is_alive())
		if weapon_manager != null:
			var bomb_eq: bool = bool(skill_manager.get("is_skill_equipped"))
			var wall_eq: bool = bool(skill_manager.get("is_wall_equipped"))
			weapon_manager.call("set_skill_equipped_visual", bomb_eq or wall_eq)
			if weapon_manager.has_method("set_wall_preview_visual"):
				weapon_manager.call("set_wall_preview_visual", wall_eq)
			if weapon_manager.has_method("set_wall_horizontal_visual"):
				weapon_manager.call("set_wall_horizontal_visual", bool(skill_manager.get("wall_is_horizontal")))

	var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
	if weapon_manager != null:
		var wall_eq_vm: bool = skill_manager != null and bool(skill_manager.get("is_wall_equipped"))
		var charges_now: int = int(skill_manager.get("barrier_charges")) if wall_eq_vm else (int(skill_manager.get("charges")) if skill_manager != null else 0)
		weapon_manager.call("update_viewmodel", delta, is_ads, is_sprinting, horiz_speed, is_on_floor(), charges_now)

	_update_camera_effects(delta, move_input, horiz_speed)
	_update_tps_character(delta, horiz_speed)
	_process_health_regen(delta)
	_tick_network_state_sync(delta)


func _process_health_regen(delta: float) -> void:
	if not is_alive() or _is_mp_client():
		_is_health_regenerating = false
		return
	if hp >= max_hp:
		_is_health_regenerating = false
		return
	_time_since_last_damage += delta
	if _time_since_last_damage >= _health_regen_delay:
		_is_health_regenerating = true
		hp = minf(max_hp, hp + _health_regen_rate * delta)
		if hp >= max_hp:
			hp = max_hp
			_is_health_regenerating = false
		var ev := _events()
		if ev != null:
			ev.emit_signal("player_health_changed", hp, max_hp)
	else:
		_is_health_regenerating = false


func _read_move_input() -> Vector2:
	var x: float = Input.get_action_strength("move_right") - Input.get_action_strength("move_left")
	var y: float = Input.get_action_strength("move_forward") - Input.get_action_strength("move_back")
	var vec := Vector2(x, y)
	if vec.length() > 1.0:
		vec = vec.normalized()
	return vec


func _handle_combat_inputs(active_cam: Camera3D) -> void:
	# V -> Toggle 1st-Person <-> 3rd-Person View
	if Input.is_action_just_pressed("camera_toggle"):
		set_camera_mode("fps" if is_third_person else "tps")

	# E -> GRAPPLING HOOK ONLY! (NEVER bound to F!)
	if Input.is_action_just_pressed("grapple"):
		if grapple_controller != null:
			grapple_controller.call("try_toggle_grapple", active_cam)

	# Q -> TOGGLE ARCANE BOMB READY STATE ONLY! (NEVER instant-fires!)
	if Input.is_action_just_pressed("skill_toggle"):
		if skill_manager != null:
			var now_equipped: bool = bool(skill_manager.call("toggle_skill_equip"))
			if weapon_manager != null:
				weapon_manager.call("set_skill_equipped_visual", now_equipped or bool(skill_manager.get("is_wall_equipped")))
				if weapon_manager.has_method("set_wall_preview_visual"):
					weapon_manager.call("set_wall_preview_visual", bool(skill_manager.get("is_wall_equipped")))

	# F -> TOGGLE BARRIER WALL READY / PREVIEW STATE ONLY! (Always defaults Vertical; RMB switches Horizontal; LMB deploys!)
	if Input.is_action_just_pressed("skill_wall"):
		if skill_manager != null and skill_manager.has_method("toggle_wall_equip"):
			var wall_now: bool = bool(skill_manager.call("toggle_wall_equip"))
			if weapon_manager != null:
				weapon_manager.call("set_skill_equipped_visual", wall_now or bool(skill_manager.get("is_skill_equipped")))
				if weapon_manager.has_method("set_wall_preview_visual"):
					weapon_manager.call("set_wall_preview_visual", wall_now)
				if weapon_manager.has_method("set_wall_horizontal_visual"):
					weapon_manager.call("set_wall_horizontal_visual", bool(skill_manager.get("wall_is_horizontal")))

	# 1 / 2 -> Weapon slots (also cleanly exit Q & F Skill Ready States!)
	if Input.is_action_just_pressed("weapon_1"):
		_exit_skill_and_switch_weapon("rifle")
	elif Input.is_action_just_pressed("weapon_2"):
		_exit_skill_and_switch_weapon("sniper")

	# R -> Reload active firearm
	if Input.is_action_just_pressed("reload"):
		if weapon_manager != null and (skill_manager == null or not bool(skill_manager.call("is_any_skill_equipped"))):
			weapon_manager.call("start_reload")

	# RMB (aim) -> In Wall Preview Mode: toggles Vertical <-> Horizontal (NO ADS zoom!);
	#              In Rifle/Shotgun/Bomb Mode: normal ADS aim!
	var wall_eq_now: bool = skill_manager != null and bool(skill_manager.get("is_wall_equipped"))
	var wants_ads: bool = false
	if wall_eq_now:
		if Input.is_action_just_pressed("aim") and skill_manager.has_method("toggle_wall_orientation"):
			skill_manager.call("toggle_wall_orientation")
	else:
		wants_ads = Input.is_action_pressed("aim") or _qa_ads_override
	_update_ads_state(wants_ads)

	# LMB (fire) -> If Q Bomb Ready: launch orb! If F Wall Preview: deploy wall! Else: fire gun!
	var fire_just: bool = Input.is_action_just_pressed("fire")
	var fire_held: bool = Input.is_action_pressed("fire")
	if fire_just or fire_held:
		if skill_manager != null and bool(skill_manager.get("is_skill_equipped")):
			if fire_just:
				var muzzle_pos: Vector3 = _get_skill_muzzle_pos(active_cam)
				skill_manager.call("try_launch_bomb", active_cam, muzzle_pos)
		elif wall_eq_now:
			if fire_just:
				skill_manager.call("try_deploy_wall", active_cam, false)
		elif weapon_manager != null:
			var horiz_spd: float = Vector2(velocity.x, velocity.z).length()
			weapon_manager.call("try_fire", active_cam, is_ads, horiz_spd, fire_just)


func _exit_skill_and_switch_weapon(weapon_id: String) -> void:
	if skill_manager != null and bool(skill_manager.call("is_any_skill_equipped")):
		skill_manager.call("force_unequip")
	if weapon_manager != null:
		weapon_manager.call("switch_weapon", weapon_id)


func _exit_skill_and_cycle_weapon(step: int) -> void:
	if skill_manager != null and bool(skill_manager.call("is_any_skill_equipped")):
		skill_manager.call("force_unequip")
	if weapon_manager != null:
		weapon_manager.call("cycle_weapon", step)


func _update_ads_state(wants_ads: bool) -> void:
	var reloading_gun: bool = (
		weapon_manager != null
		and bool(weapon_manager.get("is_reloading"))
		and (skill_manager == null or not bool(skill_manager.call("is_any_skill_equipped")))
	)
	var next_ads: bool = wants_ads and not reloading_gun
	if next_ads != is_ads:
		is_ads = next_ads
		var target_fov: float = _compute_target_fov()
		var ev := _events()
		if ev != null:
			ev.emit_signal("ads_changed", is_ads, target_fov)


func _start_slide(move_input: Vector2) -> void:
	_is_sliding = true
	_slide_timer = _slide_duration
	_slide_dust_timer = 0.16
	is_crouching = true
	_set_sprinting(false)
	var horiz_vel := Vector3(velocity.x, 0.0, velocity.z)
	if horiz_vel.length_squared() > 0.001:
		_slide_dir = horiz_vel.normalized()
	else:
		var fwd := Vector3(-global_basis.z.x, 0.0, -global_basis.z.z)
		_slide_dir = fwd.normalized() if fwd.length_squared() > 0.001 else Vector3.FORWARD
	_slide_roll_sign = -1.0 if move_input.x > 0.15 else 1.0
	_emit_slide_dust_vfx()
	var ev := _events()
	if ev != null:
		ev.emit_signal("sfx_requested", "slide_scrape", global_position, -1.0, randf_range(0.96, 1.06))


func _find_vfx_manager() -> Node:
	var p: Node = get_parent()
	if is_instance_valid(p):
		var vm: Variant = p.get("vfx_manager")
		if is_instance_valid(vm) and vm is Node:
			return vm as Node
	if is_inside_tree() and get_tree() != null and is_instance_valid(get_tree().current_scene):
		var cvm: Variant = get_tree().current_scene.get("vfx_manager")
		if is_instance_valid(cvm) and cvm is Node:
			return cvm as Node
	return null


func _emit_slide_dust_vfx() -> void:
	var vm := _find_vfx_manager()
	if is_instance_valid(vm) and vm.has_method("spawn_slide_dust"):
		vm.call("spawn_slide_dust", global_position, _slide_dir)
		return
	var ev := _events()
	if ev != null:
		ev.emit_signal("impact_vfx_requested", global_position + Vector3(0.0, 0.08, 0.0), Vector3.UP, "concrete", 0.55)


func _process_crouch(delta: float) -> void:
	if _is_sliding:
		is_crouching = true
		_current_height = lerpf(_current_height, _slide_capsule_height, clampf(18.0 * delta, 0.0, 1.0))
		_current_eye_y = lerpf(_current_eye_y, _slide_eye_height, clampf(18.0 * delta, 0.0, 1.0))
		if _capsule_shape != null and _collision_shape != null:
			_capsule_shape.height = _current_height
			_collision_shape.position.y = _current_height * 0.5
		return

	var wants_crouch: bool = input_enabled and Input.is_action_pressed("crouch")
	if grapple_controller != null and bool(grapple_controller.get("is_grappling")):
		wants_crouch = false

	if wants_crouch:
		is_crouching = true
	elif is_crouching:
		if _has_standing_headroom():
			is_crouching = false

	var target_h: float = CROUCH_HEIGHT if is_crouching else STAND_HEIGHT
	var target_eye: float = CROUCH_EYE if is_crouching else STAND_EYE
	_current_height = lerpf(_current_height, target_h, clampf(14.0 * delta, 0.0, 1.0))
	_current_eye_y = lerpf(_current_eye_y, target_eye, clampf(14.0 * delta, 0.0, 1.0))

	if _capsule_shape != null and _collision_shape != null:
		_capsule_shape.height = _current_height
		_collision_shape.position.y = _current_height * 0.5


func _has_standing_headroom() -> bool:
	if not is_inside_tree():
		return true
	var world3d := get_world_3d()
	if world3d == null or world3d.direct_space_state == null:
		return true
	var from: Vector3 = global_position + Vector3(0.0, CROUCH_HEIGHT - 0.05, 0.0)
	var to: Vector3 = global_position + Vector3(0.0, STAND_HEIGHT + 0.06, 0.0)
	var q := PhysicsRayQueryParameters3D.create(from, to, _GameConfig.MASK_SOLID_WORLD)
	q.exclude = [get_rid()]
	return world3d.direct_space_state.intersect_ray(q).is_empty()


func _process_movement(delta: float, move_input: Vector2, active_cam: Camera3D) -> void:
	if is_on_floor():
		_coyote_timer = COYOTE_TIME
	else:
		_coyote_timer = maxf(0.0, _coyote_timer - delta)
	if _jump_buffer_timer > 0.0:
		_jump_buffer_timer = maxf(0.0, _jump_buffer_timer - delta)

	# 1. Active Grappling Hook Mode (E)
	if grapple_controller != null and bool(grapple_controller.get("is_grappling")):
		if _is_sliding:
			_is_sliding = false
			_slide_timer = 0.0
			_slide_dust_timer = 0.0
			_slide_cooldown_timer = _slide_cooldown
			is_crouching = false
		movement_state = "GRAPPLE"
		_parapet_wall_slide_timer = 0.0
		_parapet_mantle_dir = Vector3.ZERO
		_set_sprinting(false)
		var g_elapsed: float = float(grapple_controller.call("get_grapple_elapsed")) if grapple_controller.has_method("get_grapple_elapsed") else 1.0
		if _jump_buffer_timer > 0.0:
			_jump_buffer_timer = 0.0
			_coyote_timer = 0.0
			if g_elapsed >= 0.20:
				grapple_controller.call("release_with_vault_boost")
				return

		var hand_pos: Vector3 = _get_grapple_source_pos()
		var cam_basis: Basis = active_cam.global_basis if active_cam != null else global_basis
		grapple_controller.call("apply_grapple_physics", move_input, cam_basis, hand_pos, delta)
		return

	# 1b. Active Tactical Crouch-Slide
	if _is_sliding:
		_set_sprinting(false)
		if _jump_buffer_timer > 0.0 and _coyote_timer > 0.0:
			_is_sliding = false
			_slide_timer = 0.0
			_slide_dust_timer = 0.0
			_slide_cooldown_timer = _slide_cooldown
			velocity.x *= 0.92
			velocity.z *= 0.92
			velocity.y = _jump_velocity
			_jump_buffer_timer = 0.0
			_coyote_timer = 0.0
			if not (input_enabled and Input.is_action_pressed("crouch")) and _has_standing_headroom():
				is_crouching = false
			movement_state = "AIR"
			var ev_hop := _events()
			if ev_hop != null:
				ev_hop.emit_signal("sfx_requested", "footstep", global_position, -3.5, randf_range(1.14, 1.26))
			return

		_slide_timer -= delta
		_slide_dust_timer -= delta
		if _slide_dust_timer <= 0.0:
			_slide_dust_timer = 0.16
			_emit_slide_dust_vfx()

		var wish_slide: Vector3 = (global_basis.x * move_input.x - global_basis.z * move_input.y)
		wish_slide.y = 0.0
		if wish_slide.length_squared() > 0.001:
			wish_slide = wish_slide.normalized()
			var side_steer := wish_slide - _slide_dir * wish_slide.dot(_slide_dir)
			_slide_dir = (_slide_dir + side_steer * (0.22 * 4.0 * delta)).normalized()

		var t_frac: float = clampf(1.0 - (_slide_timer / maxf(0.01, _slide_duration)), 0.0, 1.0)
		var ease_out: float = 1.0 - pow(1.0 - t_frac, 2.0)
		var slide_spd: float = lerpf(_slide_initial_speed, _slide_end_speed, ease_out)
		if is_on_floor():
			var fn: Vector3 = get_floor_normal()
			var slope_h := Vector3(fn.x, 0.0, fn.z)
			var slope_dot: float = slope_h.dot(_slide_dir)
			if slope_dot > 0.08:
				slide_spd += clampf((slope_dot - 0.08) / 0.35, 0.0, 1.0) * 1.8
		else:
			velocity.y -= _GameConfig.GRAVITY * delta

		velocity.x = _slide_dir.x * slide_spd
		velocity.z = _slide_dir.z * slide_spd
		movement_state = "SLIDE"

		if _slide_timer <= 0.0:
			_is_sliding = false
			_slide_timer = 0.0
			_slide_dust_timer = 0.0
			_slide_cooldown_timer = _slide_cooldown
			is_crouching = (input_enabled and Input.is_action_pressed("crouch")) or (not _has_standing_headroom())
		return

	# 2. Sprint State (InputMap "sprint" — default Shift, dynamically rebindable!)
	var sprint_key: bool = (input_enabled and Input.is_action_pressed("sprint")) or _qa_sprint_override
	var moving_fwd_or_diag: bool = (move_input.y > 0.15) or _qa_sprint_override
	var next_sprint: bool = sprint_key and moving_fwd_or_diag and not is_crouching and not is_ads
	_set_sprinting(next_sprint)

	# 3. Desired horizontal direction & speed
	var wish_dir: Vector3 = (global_basis.x * move_input.x - global_basis.z * move_input.y)
	wish_dir.y = 0.0
	if wish_dir.length_squared() > 0.0001:
		wish_dir = wish_dir.normalized()

	var target_speed: float = _walk_speed
	if is_crouching:
		target_speed = _crouch_speed
	elif is_sprinting:
		target_speed = _sprint_speed * _buff_sprint_scale
	if is_ads:
		target_speed *= ADS_SPEED_MULT

	var horiz_vel := Vector3(velocity.x, 0.0, velocity.z)
	var has_grapple_inertia: bool = (
		grapple_controller != null
		and grapple_controller.has_method("has_post_grapple_inertia")
		and bool(grapple_controller.call("has_post_grapple_inertia"))
	)
	if is_on_floor():
		if wish_dir.length_squared() > 0.001:
			horiz_vel = horiz_vel.move_toward(wish_dir * target_speed, GROUND_ACCEL * delta)
		else:
			horiz_vel = horiz_vel.move_toward(Vector3.ZERO, GROUND_DECEL * delta)
	else:
		if wish_dir.length_squared() > 0.001:
			var cur_spd: float = horiz_vel.length()
			var air_cap: float = maxf(target_speed, cur_spd)
			if has_grapple_inertia and cur_spd > target_speed:
				# Preserve high post-grapple slingshot speed while allowing smooth lateral/forward air steering!
				var steer_accel: float = AIR_ACCEL * 0.85
				var desired_air: Vector3 = horiz_vel + wish_dir * (steer_accel * delta)
				var desired_len: float = desired_air.length()
				if desired_len > air_cap:
					desired_air = desired_air * (air_cap / desired_len)
				elif desired_len > 0.01 and wish_dir.dot(horiz_vel / cur_spd) > -0.35:
					# Prevent diagonal steering from scrubbing launch inertia!
					desired_air = desired_air * (cur_spd / desired_len)
				horiz_vel = desired_air
			else:
				var desired_air: Vector3 = horiz_vel + wish_dir * (AIR_ACCEL * delta)
				if desired_air.length() > air_cap:
					desired_air = desired_air.normalized() * air_cap
				horiz_vel = desired_air
		velocity.y -= _GameConfig.GRAVITY * delta

	velocity.x = horiz_vel.x
	velocity.z = horiz_vel.z

	# 4. Crisp Jump (with coyote time + jump buffer)
	if _jump_buffer_timer > 0.0 and _coyote_timer > 0.0:
		velocity.y = _jump_velocity
		_jump_buffer_timer = 0.0
		_coyote_timer = 0.0
		var ev := _events()
		if ev != null:
			ev.emit_signal("sfx_requested", "footstep", global_position, -4.0, randf_range(1.12, 1.24))

	# 5. State machine label
	if not is_on_floor():
		movement_state = "AIR"
	elif is_crouching:
		movement_state = "CROUCH"
	elif is_sprinting and horiz_vel.length() > 1.2:
		movement_state = "SPRINT"
	elif horiz_vel.length() > 0.35:
		movement_state = "WALK"
	else:
		movement_state = "IDLE"


func _set_sprinting(val: bool) -> void:
	if is_sprinting != val:
		is_sprinting = val
		var ev := _events()
		if ev != null:
			ev.emit_signal("sprint_state_changed", is_sprinting)


## Smooth stair step-up helper (0.42m walking, 0.85m obstacle/parapet step-over while grappling or cresting!)
## so stairs, 0.55m plaza borders, crater rims, and rooftop parapet cornices NEVER snag the player!
func _move_with_stair_step(delta: float) -> void:
	var horiz := Vector3(velocity.x, 0.0, velocity.z)
	var pre_y: float = global_position.y
	var grappling_now: bool = grapple_controller != null and bool(grapple_controller.get("is_grappling"))
	var has_grapple_inertia: bool = (
		not grappling_now
		and grapple_controller != null
		and grapple_controller.has_method("has_post_grapple_inertia")
		and bool(grapple_controller.call("has_post_grapple_inertia"))
	)
	var max_step: float = GRAPPLE_STEP_MAX if (grappling_now or has_grapple_inertia) else STAIR_MAX_STEP
	var can_try_step: bool = (
		horiz.length() > 0.35
		and (
			grappling_now
			or (has_grapple_inertia and velocity.y > -3.5)
			or (is_on_floor() and velocity.y <= 0.6)
		)
	)

	if can_try_step:
		var step_motion: Vector3 = horiz * delta
		var probe_len: float = maxf(step_motion.length(), 0.28 if (grappling_now or has_grapple_inertia) else 0.14)
		var probe_vec: Vector3 = horiz.normalized() * probe_len
		if test_move(global_transform, probe_vec, _stair_col_hit):
			var nrm: Vector3 = _stair_col_hit.get_normal()
			if absf(nrm.y) < 0.42:
				var lift := Vector3(0.0, max_step + 0.04, 0.0)
				if not test_move(global_transform, lift, _stair_col_up):
					var raised_xform: Transform3D = global_transform.translated(lift)
					if not test_move(raised_xform, probe_vec):
						var moved_xform: Transform3D = raised_xform.translated(probe_vec)
						if test_move(moved_xform, -lift, _stair_col_down):
							var step_normal: Vector3 = _stair_col_down.get_normal()
							var step_rise: float = (max_step + 0.04) - _stair_col_down.get_travel().length()
							if step_normal.y >= 0.68 and step_rise > 0.02 and step_rise <= max_step + 0.02:
								global_position.y += step_rise + 0.02
								if not grappling_now and not has_grapple_inertia:
									_step_cam_offset -= step_rise

	move_and_slide()

	if has_grapple_inertia and not is_on_floor():
		_apply_post_grapple_parapet_mantle(delta)
	elif is_on_floor():
		_parapet_wall_slide_timer = 0.0
		_parapet_mantle_dir = Vector3.ZERO

	var actual_dy: float = global_position.y - pre_y
	if not grappling_now and not has_grapple_inertia and actual_dy > 0.05 and actual_dy <= STAIR_MAX_STEP + 0.06 and is_on_floor():
		_step_cam_offset = clampf(_step_cam_offset, -STAIR_MAX_STEP, STAIR_MAX_STEP)


## Automatic Roof-Lip / Parapet Mantle Assist (active during 0.70s post-grapple inertia window):
## 1) When contacting a building facade/parapet wall while open roof sky lies 1.35m–1.85m above feet,
##    smoothly clears projecting cornices & boosts upward over the lip.
## 2) The instant feet crest above the parapet (even if wall-sliding scrubbed inward velocity to 0!),
##    restores clean forward roof-landing carry so the player lands ON TOP of the roof deck!
func _apply_post_grapple_parapet_mantle(delta: float) -> void:
	if not is_inside_tree():
		return
	var world3d := get_world_3d()
	if world3d == null or world3d.direct_space_state == null:
		return
	var space := world3d.direct_space_state

	var mantle_dir: Vector3 = Vector3.ZERO
	var is_rooftop_grapple: bool = false
	if grapple_controller != null:
		if grapple_controller.has_method("get_post_grapple_dir"):
			mantle_dir = grapple_controller.call("get_post_grapple_dir") as Vector3
		if grapple_controller.has_method("is_post_grapple_rooftop"):
			is_rooftop_grapple = bool(grapple_controller.call("is_post_grapple_rooftop"))
	if mantle_dir.length_squared() < 0.01:
		var hv := Vector3(velocity.x, 0.0, velocity.z)
		mantle_dir = hv.normalized() if hv.length_squared() > 0.04 else Vector3(-global_basis.z.x, 0.0, -global_basis.z.z).normalized()
	mantle_dir.y = 0.0
	if mantle_dir.length_squared() < 0.001:
		return
	mantle_dir = mantle_dir.normalized()

	var exclude_arr: Array[RID] = [get_rid()]
	if is_on_wall():
		var wn := get_wall_normal()
		var into_wall := Vector3(-wn.x, 0.0, -wn.z)
		if into_wall.length_squared() > 0.01 and mantle_dir.dot(into_wall.normalized()) > 0.12:
			# Remember that wall-sliding scrubbed our inward horizontal inertia!
			_parapet_wall_slide_timer = 0.55
			_parapet_mantle_dir = mantle_dir

			# Check if open sky exists above the parapet lip (probe from 0.35m back to avoid cornice self-clip)
			var back_base: Vector3 = global_position - mantle_dir * 0.35
			var open_above: bool = false
			for probe_h in [1.35, 1.85]:
				var sky_from: Vector3 = back_base + Vector3(0.0, probe_h, 0.0)
				var sky_q := PhysicsRayQueryParameters3D.create(sky_from, sky_from + mantle_dir * 1.75, _GameConfig.MASK_SOLID_WORLD)
				sky_q.exclude = exclude_arr
				if space.intersect_ray(sky_q).is_empty():
					open_above = true
					break

			if open_above:
				# Check headroom directly above head vs 0.40m back (detects narrow projecting roof cornice overhang!)
				var head_from: Vector3 = global_position + Vector3(0.0, _current_height - 0.12, 0.0)
				var head_q := PhysicsRayQueryParameters3D.create(head_from, head_from + Vector3(0.0, 0.70, 0.0), _GameConfig.MASK_SOLID_WORLD)
				head_q.exclude = exclude_arr
				var straight_head_clear: bool = space.intersect_ray(head_q).is_empty()

				if straight_head_clear:
					velocity.y = maxf(velocity.y, 7.8)
					var horiz_now := Vector3(velocity.x, 0.0, velocity.z)
					var fwd_dot: float = horiz_now.dot(mantle_dir)
					if fwd_dot < 6.8:
						horiz_now += mantle_dir * (6.8 - fwd_dot)
						velocity.x = horiz_now.x
						velocity.z = horiz_now.z
				else:
					# Narrow projecting cornice right above head: check if 0.45m back has open sky, and slip cleanly around it!
					var back_head: Vector3 = head_from - mantle_dir * 0.45
					var back_q := PhysicsRayQueryParameters3D.create(back_head, back_head + Vector3(0.0, 1.10, 0.0), _GameConfig.MASK_SOLID_WORLD)
					back_q.exclude = exclude_arr
					if space.intersect_ray(back_q).is_empty():
						velocity.y = maxf(velocity.y, 8.6)
						velocity.x = -mantle_dir.x * 2.8
						velocity.z = -mantle_dir.z * 2.8
		return

	# Right after cresting a parapet/cornice (or whenever rooftop inward velocity was scrubbed by wall contact):
	# restore clean forward carry once BOTH feet (+0.22m) and upper body (+1.45m) have open path onto the roof!
	if _parapet_wall_slide_timer > 0.0 or is_rooftop_grapple:
		var carry_dir: Vector3 = _parapet_mantle_dir if (_parapet_wall_slide_timer > 0.0 and _parapet_mantle_dir.length_squared() > 0.01) else mantle_dir
		if _parapet_wall_slide_timer > 0.0:
			_parapet_wall_slide_timer = maxf(0.0, _parapet_wall_slide_timer - delta)
			if _parapet_wall_slide_timer <= 0.0:
				_parapet_mantle_dir = Vector3.ZERO
		var horiz_now := Vector3(velocity.x, 0.0, velocity.z)
		if horiz_now.dot(carry_dir) < 7.2:
			var feet_from: Vector3 = global_position + Vector3(0.0, 0.22, 0.0)
			var body_from: Vector3 = global_position + Vector3(0.0, 1.45, 0.0)
			var feet_q := PhysicsRayQueryParameters3D.create(feet_from, feet_from + carry_dir * 1.45, _GameConfig.MASK_SOLID_WORLD)
			feet_q.exclude = exclude_arr
			var body_q := PhysicsRayQueryParameters3D.create(body_from, body_from + carry_dir * 1.45, _GameConfig.MASK_SOLID_WORLD)
			body_q.exclude = exclude_arr
			if space.intersect_ray(feet_q).is_empty() and space.intersect_ray(body_q).is_empty():
				var boost_spd: float = maxf(horiz_now.length(), 8.8)
				velocity.x = carry_dir.x * boost_spd
				velocity.z = carry_dir.z * boost_spd
				_parapet_wall_slide_timer = 0.0
				_parapet_mantle_dir = Vector3.ZERO


func _process_landing_and_footsteps(delta: float) -> void:
	var ev := _events()
	var on_floor_now: bool = is_on_floor()
	if not on_floor_now:
		_fall_peak_vy = minf(_fall_peak_vy, velocity.y)
	elif not _was_on_floor:
		if grapple_controller != null and grapple_controller.has_method("clear_post_grapple_inertia"):
			grapple_controller.call("clear_post_grapple_inertia")
		_parapet_wall_slide_timer = 0.0
		_parapet_mantle_dir = Vector3.ZERO
		var impact_speed: float = -_fall_peak_vy
		_fall_peak_vy = 0.0
		if impact_speed > 7.5:
			_trigger_tps_override("jump_5_hardlanding", 0.30)
			# Subtle tactile camera landing dip (fall damage disabled per user request!)
			_step_cam_offset = maxf(_step_cam_offset - clampf(impact_speed * 0.012, 0.06, 0.18), -0.22)
			if ev != null:
				ev.emit_signal("sfx_requested", "land", global_position, -2.0, 0.92)
				ev.emit_signal("camera_shake_requested", clampf(impact_speed * 0.022, 0.10, 0.36), 0.16, global_position)
		elif impact_speed > 3.0 and ev != null:
			ev.emit_signal("sfx_requested", "land", global_position, -6.5, 1.04)

		# Fall damage is completely disabled (landing from any rooftop/collapse height deals 0 HP loss).

	_was_on_floor = on_floor_now

	var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
	if on_floor_now and horiz_speed > 0.85:
		_footstep_timer -= delta
		if _footstep_timer <= 0.0:
			_footstep_timer = 0.30 if is_sprinting else (0.60 if is_crouching else 0.44)
			if ev != null:
				ev.emit_signal(
					"sfx_requested",
					"footstep",
					global_position,
					-8.5 if is_crouching else (-4.5 if is_sprinting else -6.5),
					randf_range(0.90, 1.12)
				)
	else:
		_footstep_timer = minf(_footstep_timer, 0.12)


func _compute_target_fov() -> float:
	if is_ads:
		if weapon_manager != null:
			return float(weapon_manager.call("get_target_ads_fov"))
		return _GameConfig.FOV_ADS
	if grapple_controller != null and bool(grapple_controller.get("is_grappling")):
		var p_spd: float = float(grapple_controller.call("get_pull_speed"))
		var ref_spd: float = maxf(10.0, float(grapple_controller.call("get_pull_speed_max")) if grapple_controller.has_method("get_pull_speed_max") else 27.0)
		var speed_frac: float = clampf(p_spd / ref_spd, 0.35, 1.0)
		return FOV_NORMAL + 9.0 * speed_frac # Exhilarating +9° grapple high-speed FOV boost!
	if is_sprinting:
		return _fov_sprint
	return FOV_NORMAL


func _update_camera_effects(delta: float, move_input: Vector2, horiz_speed: float) -> void:
	_step_cam_offset = lerpf(_step_cam_offset, 0.0, clampf(16.0 * delta, 0.0, 1.0))

	if is_on_floor() and horiz_speed > 0.6 and not is_ads and is_alive():
		var freq: float = 12.2 if is_sprinting else 8.8
		var amp: float = (0.042 if is_sprinting else 0.024) * clampf(horiz_speed / 6.0, 0.3, 1.35)
		_headbob_phase += delta * freq
		_headbob_y = lerpf(_headbob_y, sin(_headbob_phase) * amp, clampf(14.0 * delta, 0.0, 1.0))
	else:
		_headbob_y = lerpf(_headbob_y, 0.0, clampf(10.0 * delta, 0.0, 1.0))

	if _head_pivot != null:
		_head_pivot.position.y = _current_eye_y + _step_cam_offset + _headbob_y

	var target_roll: float = -move_input.x * (0.45 if is_ads else (2.0 if is_sprinting else 1.4))
	if _is_sliding:
		target_roll = _slide_roll_sign * _slide_camera_roll_deg * (0.15 if is_ads else 1.0)
	_strafe_roll_deg = lerpf(_strafe_roll_deg, target_roll, clampf(12.0 * delta if _is_sliding else 10.0 * delta, 0.0, 1.0))

	_recoil_target = _recoil_target.lerp(Vector3.ZERO, clampf(9.0 * delta, 0.0, 1.0))
	_recoil_current = _recoil_current.lerp(_recoil_target, clampf(22.0 * delta, 0.0, 1.0))

	var shake_rot := Vector3.ZERO
	if _shake_trauma > 0.0:
		_shake_trauma = maxf(0.0, _shake_trauma - 1.75 * delta)
		_shake_time += delta * 2600.0
		var s: float = _shake_trauma * _shake_trauma
		shake_rot.x = 0.048 * s * _shake_noise.get_noise_1d(_shake_time)
		shake_rot.y = 0.042 * s * _shake_noise.get_noise_1d(_shake_time + 137.0)
		shake_rot.z = 0.085 * s * _shake_noise.get_noise_1d(_shake_time + 291.0)

	if _recoil_shake_pivot != null:
		_recoil_shake_pivot.rotation = Vector3(
			_recoil_current.x + shake_rot.x,
			_recoil_current.y + shake_rot.y,
			deg_to_rad(_strafe_roll_deg) + _recoil_current.z + shake_rot.z
		)

	var desired_fov: float = _compute_target_fov()
	var fov_t: float = clampf(11.0 * delta, 0.0, 1.0)
	if _fps_camera != null:
		_fps_camera.fov = lerpf(_fps_camera.fov, desired_fov, fov_t)
	if _tps_camera != null:
		_tps_camera.fov = lerpf(_tps_camera.fov, desired_fov, fov_t)
	if _tps_spring_arm != null:
		var target_len: float = TPS_SPRING_ADS if is_ads else TPS_SPRING_NORMAL
		_tps_spring_arm.spring_length = lerpf(_tps_spring_arm.spring_length, target_len, fov_t)
		var target_off_x: float = 0.44 if is_ads else 0.56
		_tps_spring_arm.position.x = lerpf(_tps_spring_arm.position.x, target_off_x, fov_t)


func _add_camera_recoil(pitch_deg: float, yaw_deg: float) -> void:
	_recoil_target.x += deg_to_rad(pitch_deg)
	_recoil_target.y += deg_to_rad(randf_range(-yaw_deg, yaw_deg))
	_recoil_target.z += deg_to_rad(randf_range(-yaw_deg * 0.4, yaw_deg * 0.4))
	_pitch_rad = clampf(_pitch_rad + deg_to_rad(pitch_deg * 0.24), deg_to_rad(-86.0), deg_to_rad(86.0))
	if _head_pivot != null:
		_head_pivot.rotation.x = _pitch_rad


func _on_camera_shake_requested(intensity: float, _duration: float, origin: Vector3) -> void:
	if not is_inside_tree():
		return
	var atten: float = 1.0
	if origin != Vector3.ZERO:
		var dist: float = global_position.distance_to(origin)
		atten = clampf(1.0 - (dist / 42.0), 0.0, 1.0)
	var add_amount: float = clampf(intensity * atten, 0.0, 1.1)
	if add_amount > 0.01:
		_shake_trauma = minf(_shake_trauma + add_amount, 1.15)


func _update_tps_character(delta: float, horiz_speed: float) -> void:
	var bomb_on: bool = skill_manager != null and bool(skill_manager.get("is_skill_equipped"))
	var wall_on: bool = skill_manager != null and bool(skill_manager.get("is_wall_equipped"))
	var skill_on: bool = bomb_on or wall_on
	var active_wid: String = str(weapon_manager.get("current_weapon_id")) if weapon_manager != null else "rifle"

	# Sync attached PBR rifle / sniper to Soldier right hand bone and keep muzzle aimed forward!
	if _tps_weapon_mount != null:
		_tps_weapon_mount.visible = is_third_person and not skill_on
		if _tps_rifle_prop != null:
			_tps_rifle_prop.visible = (active_wid == "rifle")
		if _tps_sniper_prop != null:
			_tps_sniper_prop.visible = (active_wid == "sniper")
		if _tps_skeleton != null and _tps_hand_r_idx >= 0:
			var hand_world: Vector3 = _tps_skeleton.to_global(_tps_skeleton.get_bone_global_pose(_tps_hand_r_idx).origin)
			var hand_local: Vector3 = _tps_rig_root.to_local(hand_world)
			# Blend slightly toward combat chest-carry height so rifle sits cleanly gripped in hand
			_tps_weapon_mount.position = _tps_weapon_mount.position.lerp(
				Vector3(clampf(hand_local.x, 0.12, 0.36), clampf(hand_local.y + 0.06, 0.95, 1.38), clampf(hand_local.z - 0.08, -0.38, -0.08)),
				clampf(18.0 * delta, 0.0, 1.0)
			)
		_tps_weapon_mount.rotation.x = clampf(_pitch_rad * 0.72, -0.65, 0.65)

	if _tps_magic_aura != null:
		_tps_magic_aura.visible = is_third_person and bomb_on
		if _tps_magic_aura.visible:
			_tps_magic_aura.position.y = 1.30 + sin(Time.get_ticks_msec() * 0.005) * 0.04
			if _tps_magic_ring_a != null:
				_tps_magic_ring_a.rotation.z += delta * 2.8
			if _tps_magic_ring_b != null:
				_tps_magic_ring_b.rotation.z -= delta * 3.6
				_tps_magic_ring_b.rotation.y += delta * 1.8

	if _tps_wall_aura != null:
		_tps_wall_aura.visible = is_third_person and wall_on
		if _tps_wall_aura.visible:
			var is_h: bool = bool(skill_manager.get("wall_is_horizontal")) if skill_manager != null else false
			var tgt_rx: float = deg_to_rad(82.0) if is_h else 0.0
			_tps_wall_aura.rotation.x = lerpf(_tps_wall_aura.rotation.x, tgt_rx, clampf(14.0 * delta, 0.0, 1.0))

	# Subtle tactical flinch/crouch torso visual polish on Soldier root
	if _tps_flinch_timer > 0.0:
		_tps_flinch_timer = maxf(0.0, _tps_flinch_timer - delta)
	if _tps_rig_root != null:
		var target_scale_y: float = 0.72 if _is_sliding else (0.78 if is_crouching else 1.0)
		_tps_rig_root.scale.y = lerpf(_tps_rig_root.scale.y, target_scale_y, clampf(12.0 * delta, 0.0, 1.0))
		var flinch_pitch: float = sin((_tps_flinch_timer / 0.25) * PI) * 0.16 if _tps_flinch_timer > 0.0 else 0.0
		_tps_rig_root.rotation.x = lerpf(_tps_rig_root.rotation.x, flinch_pitch, clampf(16.0 * delta, 0.0, 1.0))

	if _tps_anim_player == null:
		return

	# Drive Soldier.glb's looped Idle / Walk / Run skeletal animations smoothly!
	var desired_anim: String = "Idle"
	var speed_scale: float = 1.0
	if grapple_controller != null and bool(grapple_controller.get("is_grappling")):
		desired_anim = "Run"
		speed_scale = 0.55
	elif not is_on_floor():
		desired_anim = "Run"
		speed_scale = 0.45
	elif horiz_speed > 0.45:
		if is_sprinting or horiz_speed >= 6.4:
			desired_anim = "Run"
			speed_scale = clampf(horiz_speed / 8.2, 0.85, 1.35)
		else:
			desired_anim = "Walk"
			speed_scale = clampf(horiz_speed / 4.8, 0.65, 1.30)
	else:
		desired_anim = "Idle"
		speed_scale = 1.0

	_tps_anim_player.speed_scale = speed_scale
	_play_tps_anim(desired_anim, 0.16)


func _trigger_tps_override(_anim_name: String, duration: float) -> void:
	_tps_flinch_timer = maxf(_tps_flinch_timer, minf(duration, 0.25))


func _play_tps_anim(anim_name: String, blend_sec: float = 0.16) -> void:
	if _tps_anim_player == null or anim_name == _tps_current_anim:
		return
	if not _tps_anim_player.has_animation(anim_name):
		return
	_tps_current_anim = anim_name
	_tps_anim_player.play(anim_name, blend_sec)


func _apply_camera_mode_visuals() -> void:
	if _fps_camera != null:
		_fps_camera.current = not is_third_person
	if _tps_camera != null:
		_tps_camera.current = is_third_person
	if weapon_manager != null:
		weapon_manager.call("set_third_person_hidden", is_third_person)

	for raw_gi in _tps_meshes:
		if is_instance_valid(raw_gi) and raw_gi is GeometryInstance3D:
			(raw_gi as GeometryInstance3D).cast_shadow = (
				GeometryInstance3D.SHADOW_CASTING_SETTING_ON
				if is_third_person
				else GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			)


func _get_grapple_source_pos() -> Vector3:
	# Anchor cleanly on the LEFT side of FPS camera so cyan cable never cuts across the right forearm!
	if not is_third_person and _fps_camera != null:
		return (
			_fps_camera.global_position
			- _fps_camera.global_basis.x * 0.28
			- _fps_camera.global_basis.y * 0.16
			- _fps_camera.global_basis.z * 0.42
		)
	if _tps_skeleton != null and _tps_hand_l_idx >= 0:
		return _tps_skeleton.to_global(_tps_skeleton.get_bone_global_pose(_tps_hand_l_idx).origin)
	return global_position + Vector3(0.0, 1.32, 0.0) - global_basis.x * 0.34 - global_basis.z * 0.25


func _get_skill_muzzle_pos(active_cam: Camera3D) -> Vector3:
	if not is_third_person and weapon_manager != null:
		return weapon_manager.call("get_active_muzzle_world_pos") as Vector3
	if _tps_magic_aura != null and _tps_magic_aura.visible:
		return _tps_magic_aura.global_position
	if active_cam != null:
		return active_cam.global_position - active_cam.global_basis.z * 0.8 + active_cam.global_basis.x * 0.12
	return get_eye_position() - global_basis.z * 0.7


# ---------------------------------------------------------------------------
# Public Combatant Contract & Match Wiring
# ---------------------------------------------------------------------------
func is_alive() -> bool:
	return hp > 0.0


func get_eye_position() -> Vector3:
	return global_position + Vector3(0.0, _current_eye_y, 0.0)


func get_active_camera() -> Camera3D:
	return _tps_camera if is_third_person else _fps_camera


func set_input_enabled(enabled: bool) -> void:
	input_enabled = enabled
	if not enabled:
		_set_sprinting(false)
		if not _qa_ads_override:
			_update_ads_state(false)


func set_destruction_damage_callback(cb: Callable) -> void:
	if weapon_manager != null:
		weapon_manager.call("set_destruction_damage_callback", cb)


func set_team(new_team: String) -> void:
	team = new_team
	var low := new_team.to_lower()
	if low == "red":
		team_id = _GameConfig.TEAM_RAIDERS
	elif low == "ffa":
		team_id = -1
	else:
		team_id = _GameConfig.TEAM_DEFENDERS
	_apply_tps_team_tint()


func configure_network_identity(p_peer_id: int, nickname: String = "", p_team: String = "") -> void:
	peer_id = p_peer_id
	actor_id = ("peer_%d" % p_peer_id) if p_peer_id > 0 else "player"
	if nickname.strip_edges() != "":
		actor_name = nickname.strip_edges()
	if p_team != "":
		set_team(p_team)


func notify_local_fired() -> void:
	_net_firing_timer = 0.12


func build_network_flags() -> int:
	var flags: int = 0
	if is_on_floor():
		flags |= NET_FLAG_GROUNDED
	if is_sprinting:
		flags |= NET_FLAG_SPRINTING
	if is_crouching or _is_sliding:
		flags |= NET_FLAG_CROUCHING
	if is_ads:
		flags |= NET_FLAG_ADS
	if skill_manager != null and bool(skill_manager.get("is_skill_equipped")):
		flags |= NET_FLAG_SKILL_ACTIVE
	if is_alive():
		flags |= NET_FLAG_ALIVE
	if _net_firing_timer > 0.0:
		flags |= NET_FLAG_FIRING
	return flags


func _tick_network_state_sync(delta: float) -> void:
	var net := _net()
	if not is_instance_valid(net) or not bool(net.call("is_multiplayer")):
		return
	var sync_intv: float = (1.0 / 18.0) if (net.has_method("is_relay_mode") and bool(net.call("is_relay_mode"))) else NET_STATE_SEND_INTERVAL
	_net_send_accum += delta
	if _net_send_accum < sync_intv:
		return
	_net_send_accum = fmod(_net_send_accum, sync_intv)

	var weapon_idx: int = int(weapon_manager.call("get_weapon_index")) if (weapon_manager != null and weapon_manager.has_method("get_weapon_index")) else 0
	var grapple_active: bool = grapple_controller != null and bool(grapple_controller.get("is_grappling"))
	var grapple_target: Vector3 = Vector3.ZERO
	if grapple_active and grapple_controller.has_method("get_anchor_point"):
		grapple_target = grapple_controller.call("get_anchor_point") as Vector3
	net.call(
		"send_local_player_state",
		global_position,
		rotation.y,
		_pitch_rad,
		velocity,
		build_network_flags(),
		weapon_idx,
		grapple_active,
		grapple_target
	)


func take_damage(
	amount: float,
	source: String = "bullet",
	attacker_id: String = "",
	attacker_name: String = "",
	hit_pos: Vector3 = Vector3.ZERO,
	impulse: Vector3 = Vector3.ZERO,
	is_headshot: bool = false
) -> void:
	if not is_alive() or amount <= 0.0 or source == "fall":
		return
	# In multiplayer Client mode, Host is strictly authoritative for local HP & death!
	# (main.gd calls apply_authoritative_damage / set_authoritative_health upon Host RPC.)
	if _is_mp_client():
		return
	if _spawn_invuln_timer > 0.0:
		return

	var orig_amount: float = amount
	if _supply_shield > 0.0:
		var absorbed: float = minf(_supply_shield, amount)
		_supply_shield = maxf(0.0, _supply_shield - absorbed)
		amount = maxf(0.0, amount - absorbed)

	hp = maxf(0.0, hp - amount)
	_time_since_last_damage = 0.0
	_is_health_regenerating = false

	if impulse.length_squared() > 0.001:
		var clamped_imp: Vector3 = impulse.limit_length(16.0)
		velocity += clamped_imp

	_trigger_tps_override("flinch1", 0.28)

	var dmg_origin: Vector3 = hit_pos if hit_pos != Vector3.ZERO else global_position
	var ev := _events()
	if ev != null:
		ev.emit_signal("player_health_changed", hp, max_hp)
		ev.emit_signal("damage_indicator_triggered", dmg_origin, orig_amount)
		ev.emit_signal("actor_damaged", self, orig_amount, dmg_origin, null, source, is_headshot)
		ev.emit_signal("camera_shake_requested", clampf(orig_amount * 0.016, 0.14, 0.65), 0.22, Vector3.ZERO)
		ev.emit_signal("sfx_requested", "debris_crush" if source == "debris" else "impact_flesh", Vector3.ZERO, -2.0, 0.92)

	if hp <= 0.0:
		_on_death(source, attacker_id, attacker_name, is_headshot)


## Called by main.gd when Host confirms authoritative damage to the local player (Client OR Host).
func apply_authoritative_damage(
	amount: float,
	new_hp: float,
	new_max_hp: float = -1.0,
	source: String = "bullet",
	attacker_id: String = "",
	attacker_name: String = "",
	hit_pos: Vector3 = Vector3.ZERO,
	impulse: Vector3 = Vector3.ZERO,
	is_headshot: bool = false
) -> void:
	if new_max_hp > 0.0:
		max_hp = new_max_hp
	var was_alive: bool = is_alive()
	hp = clampf(new_hp, 0.0, max_hp)

	if impulse.length_squared() > 0.001:
		velocity += impulse.limit_length(16.0)

	if amount > 0.0:
		_time_since_last_damage = 0.0
		_is_health_regenerating = false
		_trigger_tps_override("flinch1", 0.28)
		var dmg_origin: Vector3 = hit_pos if hit_pos != Vector3.ZERO else global_position
		var ev := _events()
		if ev != null:
			ev.emit_signal("player_health_changed", hp, max_hp)
			ev.emit_signal("damage_indicator_triggered", dmg_origin, amount)
			ev.emit_signal("camera_shake_requested", clampf(amount * 0.016, 0.14, 0.65), 0.22, Vector3.ZERO)
			ev.emit_signal("sfx_requested", "debris_crush" if source == "debris" else "impact_flesh", Vector3.ZERO, -2.0, 0.92)
	else:
		var ev2 := _events()
		if ev2 != null:
			ev2.emit_signal("player_health_changed", hp, max_hp)

	if was_alive and hp <= 0.0:
		_on_death(source, attacker_id, attacker_name, is_headshot)


## Quiet authoritative health sync from Host (Client health reconciliation without duplicate hit SFX).
func set_authoritative_health(new_hp: float, new_max_hp: float = -1.0) -> void:
	if new_max_hp > 0.0:
		max_hp = new_max_hp
	var was_alive: bool = is_alive()
	var prev_hp: float = hp
	hp = clampf(new_hp, 0.0, max_hp)
	if hp < prev_hp - 0.01:
		_time_since_last_damage = 0.0
		_is_health_regenerating = false
	elif hp > prev_hp + 0.001 and hp < max_hp:
		_is_health_regenerating = true
	elif hp >= max_hp or hp <= 0.0:
		_is_health_regenerating = false
	var ev := _events()
	if ev != null:
		ev.emit_signal("player_health_changed", hp, max_hp)
	if was_alive and hp <= 0.0:
		_on_death("bullet", "", "", false)


func apply_updraft_launch(vertical_speed: float = 13.5) -> void:
	if _is_sliding:
		_is_sliding = false
		_slide_timer = 0.0
		_slide_dust_timer = 0.0
		if _has_standing_headroom():
			is_crouching = false
	if grapple_controller != null and grapple_controller.has_method("cancel_grapple"):
		grapple_controller.call("cancel_grapple")
	velocity.y = maxf(velocity.y, vertical_speed)
	var vm := _find_vfx_manager()
	if is_instance_valid(vm) and vm.has_method("spawn_updraft_trail"):
		vm.call("spawn_updraft_trail", global_position)
	var ev := _events()
	if ev != null:
		ev.emit_signal("sfx_requested", "updraft_whoosh", global_position, 0.0, randf_range(0.96, 1.06))
		if not (is_instance_valid(vm) and vm.has_method("spawn_updraft_trail")):
			ev.emit_signal("impact_vfx_requested", global_position + Vector3(0.0, 0.35, 0.0), Vector3.UP, "water", 1.1)


func set_sandbox_mode(enabled: bool) -> void:
	if skill_manager != null and skill_manager.has_method("set_sandbox_mode"):
		skill_manager.call("set_sandbox_mode", enabled)


func get_supply_shield() -> float:
	return _supply_shield


func set_supply_shield(val: float) -> void:
	_supply_shield = maxf(0.0, val)


func apply_supply_buff(buff_id: String, duration: float = 20.0) -> void:
	clear_supply_buff()
	_active_supply_buff = buff_id
	_supply_buff_timer = maxf(0.0, duration)
	match buff_id:
		"overclock":
			if skill_manager != null and skill_manager.has_method("apply_overclock_buff"):
				skill_manager.call("apply_overclock_buff", true)
		"shield":
			_buff_sprint_scale = 1.15
			_supply_shield = 50.0
		"grapple":
			if grapple_controller != null and grapple_controller.has_method("set_overdrive_cooldown"):
				grapple_controller.call("set_overdrive_cooldown", 0.75)
			if weapon_manager != null and weapon_manager.has_method("set_reload_speed_scale"):
				weapon_manager.call("set_reload_speed_scale", 1.35)


func clear_supply_buff() -> void:
	_active_supply_buff = ""
	_supply_buff_timer = 0.0
	_buff_sprint_scale = 1.0
	_supply_shield = 0.0
	if skill_manager != null and skill_manager.has_method("apply_overclock_buff"):
		skill_manager.call("apply_overclock_buff", false)
	if grapple_controller != null and grapple_controller.has_method("set_overdrive_cooldown"):
		grapple_controller.call("set_overdrive_cooldown", -1.0)
	if weapon_manager != null and weapon_manager.has_method("set_reload_speed_scale"):
		weapon_manager.call("set_reload_speed_scale", 1.0)


func is_grapple_airborne_kill_eligible() -> bool:
	if grapple_controller != null and bool(grapple_controller.get("is_grappling")):
		return true
	return (not is_on_floor()) and _post_grapple_air_timer > 0.0


func _reset_slide_and_height_state() -> void:
	_is_sliding = false
	_slide_timer = 0.0
	_slide_cooldown_timer = 0.0
	_slide_dust_timer = 0.0
	_was_grappling_prev = false
	_post_grapple_air_timer = 0.0
	_strafe_roll_deg = 0.0
	is_crouching = false
	_current_height = STAND_HEIGHT
	_current_eye_y = STAND_EYE
	if _capsule_shape != null and _collision_shape != null:
		_capsule_shape.height = STAND_HEIGHT
		_collision_shape.position.y = STAND_HEIGHT * 0.5
	if _head_pivot != null:
		_head_pivot.position.y = STAND_EYE
	if _recoil_shake_pivot != null:
		_recoil_shake_pivot.rotation = Vector3.ZERO


func _on_death(source: String, attacker_id: String, attacker_name: String, is_headshot: bool) -> void:
	if _death_emitted_this_life:
		return
	_death_emitted_this_life = true
	_set_sprinting(false)
	_update_ads_state(false)
	_time_since_last_damage = 0.0
	_is_health_regenerating = false
	velocity = Vector3.ZERO
	_reset_slide_and_height_state()
	clear_supply_buff()
	# Stop incoming bullets/debris from colliding with corpse until instant/auto respawn restores layer
	collision_layer = 0
	if grapple_controller != null:
		grapple_controller.call("release_grapple", false)
	if skill_manager != null:
		skill_manager.call("force_unequip")
	_net_firing_timer = 0.0
	_net_send_accum = NET_STATE_SEND_INTERVAL

	var is_ffa_mode: bool = (team.to_lower() == "ffa" or team_id == -1)
	if not is_ffa_mode:
		var cfg_node := _config_node()
		if cfg_node != null:
			var ms: Variant = cfg_node.get("match_settings")
			if ms is Dictionary and str((ms as Dictionary).get("mode", "")).to_lower() == "ffa":
				is_ffa_mode = true

	var victim_tid: int = -1 if is_ffa_mode else team_id
	var killer_label: String = attacker_name if attacker_name != "" else (attacker_id if attacker_id != "" else "未知目标")
	var killer_team_id: int = -1
	if not is_ffa_mode:
		killer_team_id = _GameConfig.TEAM_RAIDERS if victim_tid == _GameConfig.TEAM_DEFENDERS else _GameConfig.TEAM_DEFENDERS
		if attacker_id == actor_id:
			killer_team_id = victim_tid
		elif attacker_id != "":
			var net := _net()
			if is_instance_valid(net) and net.has_method("get_peer_by_actor_id"):
				var pinfo: Variant = net.call("get_peer_by_actor_id", attacker_id)
				if pinfo is Dictionary and not (pinfo as Dictionary).is_empty():
					var pteam := str((pinfo as Dictionary).get("team", "")).to_lower()
					if pteam == "blue":
						killer_team_id = _GameConfig.TEAM_DEFENDERS
					elif pteam == "red":
						killer_team_id = _GameConfig.TEAM_RAIDERS
	var is_crush: bool = (source == "debris")

	var ev := _events()
	if ev != null:
		ev.emit_signal("player_died", killer_label, source)
		ev.emit_signal("actor_killed", actor_name, victim_tid, killer_label, killer_team_id, source, is_headshot, is_crush)
		ev.emit_signal("qa_event_logged", "player_died", {
			"killer": killer_label,
			"source": source,
			"pos": global_position,
		})


func respawn(spawn_pos: Vector3, spawn_yaw: float = 0.0) -> void:
	hp = max_hp
	_death_emitted_this_life = false
	velocity = Vector3.ZERO
	collision_layer = _GameConfig.LAYER_PLAYER
	collision_mask = _GameConfig.MASK_PLAYER_COLLISION
	_fall_peak_vy = 0.0
	_was_on_floor = true
	_spawn_invuln_timer = 1.0
	_time_since_last_damage = 0.0
	_is_health_regenerating = false
	_coyote_timer = 0.0
	_jump_buffer_timer = 0.0
	_step_cam_offset = 0.0
	_headbob_phase = 0.0
	_headbob_y = 0.0
	_strafe_roll_deg = 0.0
	_recoil_target = Vector3.ZERO
	_recoil_current = Vector3.ZERO
	_shake_trauma = 0.0
	_tps_flinch_timer = 0.0
	_parapet_wall_slide_timer = 0.0
	_parapet_mantle_dir = Vector3.ZERO
	_net_firing_timer = 0.0
	_net_send_accum = NET_STATE_SEND_INTERVAL
	movement_state = "IDLE"

	_reset_slide_and_height_state()
	clear_supply_buff()

	_qa_sprint_override = false
	_qa_ads_override = false
	_set_sprinting(false)
	_update_ads_state(false)

	global_position = spawn_pos
	rotation = Vector3(0.0, spawn_yaw, 0.0)
	_pitch_rad = 0.0
	if _head_pivot != null:
		_head_pivot.position.y = STAND_EYE
		_head_pivot.rotation = Vector3.ZERO
	if _recoil_shake_pivot != null:
		_recoil_shake_pivot.rotation = Vector3.ZERO
	if _fps_camera != null:
		_fps_camera.fov = FOV_NORMAL
	if _tps_camera != null:
		_tps_camera.fov = FOV_NORMAL
	if _tps_rig_root != null:
		_tps_rig_root.scale = Vector3.ONE
		_tps_rig_root.rotation = Vector3.ZERO
	_tps_current_anim = ""
	_play_tps_anim("Idle", 0.0)

	if grapple_controller != null:
		grapple_controller.call("force_reset")
	if skill_manager != null:
		skill_manager.call("reset_charges")
	if weapon_manager != null:
		weapon_manager.call("reset_weapons")
	_apply_camera_mode_visuals()

	var ev := _events()
	if ev != null:
		ev.emit_signal("player_health_changed", hp, max_hp)
		ev.emit_signal("player_respawned", self)
		ev.emit_signal("qa_event_logged", "player_respawned", {
			"pos": spawn_pos,
			"yaw": spawn_yaw,
		})


# ---------------------------------------------------------------------------
# Automated QA Hooks (Verified in Headless & Live Vulkan Verification Suites!)
# ---------------------------------------------------------------------------
func set_camera_mode(mode: String) -> void:
	var want_tps: bool = (mode.to_lower() == "tps" or mode.to_lower() == "third_person")
	if is_third_person != want_tps:
		is_third_person = want_tps
		_apply_camera_mode_visuals()
		var ev := _events()
		if ev != null:
			ev.emit_signal("camera_mode_changed", is_third_person)
			ev.emit_signal("qa_event_logged", "camera_mode_changed", {"mode": "tps" if is_third_person else "fps"})


func teleport_to(pos: Vector3, yaw: float = 0.0, pitch: float = 0.0) -> void:
	if is_instance_valid(grapple_controller):
		if bool(grapple_controller.get("is_grappling")) and grapple_controller.has_method("release_grapple"):
			grapple_controller.call("release_grapple", false)
		if grapple_controller.has_method("clear_post_grapple_inertia"):
			grapple_controller.call("clear_post_grapple_inertia")
	global_position = pos
	velocity = Vector3.ZERO
	_parapet_wall_slide_timer = 0.0
	_parapet_mantle_dir = Vector3.ZERO
	_jump_buffer_timer = 0.0
	_coyote_timer = 0.0
	_reset_slide_and_height_state()
	clear_supply_buff()
	rotation = Vector3(0.0, yaw, 0.0)
	_pitch_rad = clampf(pitch, deg_to_rad(-86.0), deg_to_rad(86.0))
	if _head_pivot != null:
		_head_pivot.rotation.x = _pitch_rad


func qa_set_skill_equipped(equipped: bool) -> void:
	if skill_manager != null:
		skill_manager.call("set_skill_equipped", equipped)
	if weapon_manager != null:
		weapon_manager.call("set_skill_equipped_visual", equipped)
		if weapon_manager.has_method("set_wall_preview_visual"):
			weapon_manager.call("set_wall_preview_visual", false)


func qa_set_wall_equipped(equipped: bool) -> void:
	if skill_manager != null and skill_manager.has_method("set_wall_equipped"):
		skill_manager.call("set_wall_equipped", equipped)
	if weapon_manager != null:
		weapon_manager.call("set_skill_equipped_visual", equipped)
		if weapon_manager.has_method("set_wall_preview_visual"):
			weapon_manager.call("set_wall_preview_visual", equipped)


func qa_set_ads(ads: bool) -> void:
	_qa_ads_override = ads
	_update_ads_state(ads)


func qa_set_sprint(sprinting: bool) -> void:
	_qa_sprint_override = sprinting
	_set_sprinting(sprinting and not is_ads and not is_crouching)


func qa_fire_once() -> bool:
	var active_cam := get_active_camera()
	if skill_manager != null and bool(skill_manager.get("is_skill_equipped")):
		return bool(skill_manager.call("try_launch_bomb", active_cam, _get_skill_muzzle_pos(active_cam)))
	if skill_manager != null and bool(skill_manager.get("is_wall_equipped")):
		var wres: Variant = skill_manager.call("try_deploy_wall", active_cam, is_ads)
		return wres is Dictionary and bool((wres as Dictionary).get("deployed", false))
	if weapon_manager != null:
		return bool(weapon_manager.call("try_fire", active_cam, is_ads, Vector2(velocity.x, velocity.z).length(), true))
	return false


func qa_trigger_grapple() -> bool:
	if grapple_controller != null:
		var was_grappling: bool = bool(grapple_controller.get("is_grappling"))
		var ok: bool = bool(grapple_controller.call("try_toggle_grapple", get_active_camera()))
		if ok and not was_grappling and bool(grapple_controller.get("is_grappling")):
			_jump_buffer_timer = 0.0
			_coyote_timer = 0.0
			_parapet_wall_slide_timer = 0.0
			_parapet_mantle_dir = Vector3.ZERO
		return ok
	return false


func qa_toggle_wall_orientation() -> bool:
	if skill_manager != null and skill_manager.has_method("toggle_wall_orientation"):
		return bool(skill_manager.call("toggle_wall_orientation"))
	return false


func qa_trigger_slide() -> bool:
	if (
		not is_alive()
		or not is_on_floor()
		or _is_sliding
		or _slide_cooldown_timer > 0.0
		or (grapple_controller != null and bool(grapple_controller.get("is_grappling")))
		or Vector2(velocity.x, velocity.z).length() < _slide_min_sprint_speed
	):
		return false
	_start_slide(Vector2(0.0, 1.0))
	return true


func qa_trigger_barrier_wall() -> Dictionary:
	if skill_manager != null and skill_manager.has_method("try_deploy_wall"):
		var res: Variant = skill_manager.call("try_deploy_wall", get_active_camera(), false)
		if res is Dictionary:
			return res as Dictionary
	return {"deployed": false, "reason": "no_skill_manager"}


func get_qa_state() -> Dictionary:
	var ammo: Dictionary = weapon_manager.call("get_current_ammo") if weapon_manager != null else {"mag": 0, "reserve": 0}
	var cam := get_active_camera()
	return {
		"actor_id": actor_id,
		"actor_name": actor_name,
		"team": team,
		"pos": global_position,
		"vel": velocity,
		"yaw": rotation.y,
		"pitch": _pitch_rad,
		"hp": hp,
		"max_hp": max_hp,
		"alive": is_alive(),
		"time_since_damage": _time_since_last_damage,
		"is_regenerating": _is_health_regenerating,
		"grounded": is_on_floor(),
		"movement_state": movement_state,
		"camera_mode": "tps" if is_third_person else "fps",
		"is_sprinting": is_sprinting,
		"is_crouching": is_crouching,
		"is_sliding": _is_sliding,
		"slide_cooldown": _slide_cooldown_timer,
		"buff_id": _active_supply_buff,
		"buff_sprint_scale": _buff_sprint_scale,
		"supply_shield": _supply_shield,
		"is_ads": is_ads,
		"fov": cam.fov if cam != null else FOV_NORMAL,
		"weapon_id": str(weapon_manager.get("current_weapon_id")) if weapon_manager != null else "rifle",
		"sniper_scope_blend": float(weapon_manager.call("get_sniper_scope_blend")) if (weapon_manager != null and weapon_manager.has_method("get_sniper_scope_blend")) else 0.0,
		"mag": int(ammo.get("mag", 0)),
		"reserve": int(ammo.get("reserve", 0)),
		"is_reloading": bool(weapon_manager.get("is_reloading")) if weapon_manager != null else false,
		"is_skill_equipped": bool(skill_manager.get("is_skill_equipped")) if skill_manager != null else false,
		"is_wall_equipped": bool(skill_manager.get("is_wall_equipped")) if skill_manager != null else false,
		"wall_is_horizontal": bool(skill_manager.get("wall_is_horizontal")) if skill_manager != null else false,
		"skill_charges": int(skill_manager.get("charges")) if skill_manager != null else 0,
		"skill_max_charges": int(skill_manager.get("max_charges")) if skill_manager != null else 2,
		"skill_aim_distance": float(skill_manager.call("get_last_aim_distance")) if skill_manager != null else 0.0,
		"barrier_charges": int(skill_manager.get("barrier_charges")) if skill_manager != null else 0,
		"barrier_max_charges": int(skill_manager.get("barrier_max_charges")) if skill_manager != null else 2,
		"is_grappling": bool(grapple_controller.get("is_grappling")) if grapple_controller != null else false,
		"grapple_can_attach": bool(grapple_controller.get("can_attach")) if grapple_controller != null else false,
		"grapple_target_dist": float(grapple_controller.get("target_distance")) if grapple_controller != null else 0.0,
		"grapple_cooldown": float(grapple_controller.call("get_cooldown_remaining")) if grapple_controller != null else 0.0,
		"grapple_cooldown_ratio": float(grapple_controller.call("get_cooldown_ratio")) if grapple_controller != null else 0.0,
		"grapple_pull_speed": float(grapple_controller.call("get_pull_speed")) if grapple_controller != null else 0.0,
		"tps_anim": _tps_current_anim,
	}

class_name GrappleController
extends Node3D
## High-mobility Tactical Grappling Hook Controller adapted from DestroHook (MIT).
## Exclusively bound to Input action "grapple" (default E, dynamically rebindable via InputBindings).
## Features:
##   - Cooldown starts IMMEDIATELY on fire/attach and ticks continuously even during active pull/swing!
##   - Realistic braided high-tensile gunmetal steel cable shader (launch whip -> taut tension vibration -> whip retract)
##   - Articulated mechanical 3-prong titanium piton claw (folded in flight -> snaps/flares open on wall bite!)
##   - Multi-stage SFX & VFX hooks: grapple_fire + wrist puff -> grapple_attach + 2x metal/masonry sparks ->
##     grapple_zip motorized winch + dynamic speed rumble -> grapple_detach / grapple_vault pneumatic burst!
##   - 46m lock-on targeting, winch/spring pull, A/D swing, Space rooftop vault slingshot, auto-mantle, 2.5s fall immunity.

const _GameConfig := preload("res://scripts/core/game_config.gd")

const MAX_RANGE: float = 46.0
const PULL_SPEED: float = 27.0
const PULL_ACCEL: float = 66.0
const SWING_ACCEL: float = 15.5
const SPRING_STIFFNESS: float = 11.5
const SPRING_DAMPING: float = 1.15
const COOLDOWN_TIME: float = 1.6
const DETACH_DISTANCE: float = 2.05
const POST_INERTIA_DURATION: float = 0.70
const MAX_GRAPPLE_DURATION: float = 3.2
const FALL_PROTECTION_DURATION: float = 2.5
const EXTEND_SPEED: float = 195.0
const RETRACT_DURATION: float = 0.14
const LAUNCH_GROUND_LIFT: float = 4.5
const OBSTACLE_LIFT_VY: float = 7.2
const STALL_RATE_THRESHOLD: float = 2.2
const STALL_TRIGGER_TIME: float = 0.14
const STUCK_WINDOW_TIME: float = 0.55
const STUCK_MIN_NET_PROGRESS: float = 0.35

const PHASE_IDLE: int = 0
const PHASE_EXTENDING: int = 1
const PHASE_PULLING: int = 2
const PHASE_RETRACTING: int = 3

# Live targeting telemetry (readable by HUD & QA)
var can_attach: bool = false
var target_point: Vector3 = Vector3.ZERO
var target_normal: Vector3 = Vector3.UP
var target_distance: float = 0.0
var target_collider: Variant = null

# Active grapple state
var is_grappling: bool = false
var anchor_point: Vector3 = Vector3.ZERO
var anchor_normal: Vector3 = Vector3.UP
var anchor_surface: String = "concrete"
var _cooldown_remaining: float = 0.0
var cooldown_timer: float:
	get:
		return _cooldown_remaining
	set(v):
		_cooldown_remaining = maxf(0.0, v)
var fall_protection_timer: float = 0.0
var pull_speed: float = 0.0
var post_grapple_inertia_timer: float = 0.0
var _post_grapple_dir: Vector3 = Vector3.ZERO
var _post_grapple_is_rooftop: bool = false
var _post_grapple_target_y: float = 0.0

var _player: CharacterBody3D = null
var _anchor_collider_ref: WeakRef = null
var _grapple_elapsed: float = 0.0
var _max_range: float = MAX_RANGE
var _pull_speed: float = PULL_SPEED
var _base_cooldown_time: float = COOLDOWN_TIME
var _overdrive_cooldown: float = -1.0
var _cooldown_time: float = COOLDOWN_TIME
var _rest_length: float = 2.0
var _phase: int = PHASE_IDLE
var _extend_timer: float = 0.0
var _extend_duration: float = 0.08
var _retract_timer: float = 0.0
var _retract_start_pos: Vector3 = Vector3.ZERO
var _last_emitted_state: String = ""
var _last_emit_time: float = 0.0
var _rumble_accum: float = 0.0
# Anti-snag obstacle clearance & hard anti-stuck failsafe telemetry
var _prev_anchor_dist: float = 0.0
var _stall_timer: float = 0.0
var _stuck_window_timer: float = 0.0
var _stuck_window_start_dist: float = 0.0

# Realistic Gunmetal Steel Cable & Articulated 3-Prong Titanium Piton Rig
var _visual_root: Node3D = null
var _rope_pivot: Node3D = null
var _rope_mesh_inst: MeshInstance3D = null
var _rope_cyl: CylinderMesh = null
var _rope_shader_mat: ShaderMaterial = null
var _claw_root: Node3D = null
var _claw_prong_pivots: Array[Node3D] = []
var _claw_flare: float = 0.0 # 0.0 = folded streamlined in flight, 1.0 = flared open biting anchor!
var _bite_spark_light: OmniLight3D = null
var _bite_spark_timer: float = 0.0


func _events() -> Node:
	return get_node_or_null("/root/GameEvents")


func setup(player: CharacterBody3D) -> void:
	_player = player
	apply_gameplay_tuning()
	_build_visual_rig()


func apply_gameplay_tuning() -> void:
	var mv: Dictionary = _load_movement_tuning()
	_max_range = maxf(5.0, float(mv.get("grapple_max_range", MAX_RANGE)))
	_pull_speed = maxf(5.0, float(mv.get("grapple_pull_speed", PULL_SPEED)))
	_base_cooldown_time = maxf(0.1, float(mv.get("grapple_cooldown", COOLDOWN_TIME)))
	_cooldown_time = _overdrive_cooldown if _overdrive_cooldown > 0.0 else _base_cooldown_time


func set_overdrive_cooldown(cd: float) -> void:
	if cd > 0.0:
		_overdrive_cooldown = cd
		_cooldown_time = cd
		if _cooldown_remaining > _cooldown_time:
			_cooldown_remaining = _cooldown_time
	else:
		_overdrive_cooldown = -1.0
		_cooldown_time = _base_cooldown_time
	_emit_state_if_needed(true)


func cancel_grapple() -> void:
	if is_grappling:
		release_grapple(false)
	clear_post_grapple_inertia()


func _load_movement_tuning() -> Dictionary:
	const LOADER_PATH := "res://scripts/player/tuning_loader.gd"
	if ResourceLoader.exists(LOADER_PATH):
		var res: Variant = load(LOADER_PATH)
		if is_instance_valid(res) and res is GDScript:
			var sc := res as GDScript
			if sc.has_method("get_movement"):
				var got: Variant = sc.call("get_movement")
				if got is Dictionary:
					return got as Dictionary
			elif sc.has_method("load_tuning"):
				var full: Variant = sc.call("load_tuning")
				if full is Dictionary and (full as Dictionary).get("movement") is Dictionary:
					return (full as Dictionary)["movement"] as Dictionary
	if FileAccess.file_exists(_GameConfig.TUNING_JSON_PATH):
		var raw: String = FileAccess.get_file_as_string(_GameConfig.TUNING_JSON_PATH)
		var parsed: Variant = JSON.parse_string(raw)
		if parsed is Dictionary and (parsed as Dictionary).get("movement") is Dictionary:
			return (parsed as Dictionary)["movement"] as Dictionary
	return {}


func _exit_tree() -> void:
	_anchor_collider_ref = null


func _build_visual_rig() -> void:
	if _visual_root != null and is_instance_valid(_visual_root):
		return

	_visual_root = Node3D.new()
	_visual_root.name = "GrappleVisualRig"
	_visual_root.top_level = true
	_visual_root.visible = false
	add_child(_visual_root)

	# Rope pivot looks from wrist launcher -> piton head
	_rope_pivot = Node3D.new()
	_rope_pivot.name = "RopePivot"
	_visual_root.add_child(_rope_pivot)

	_rope_mesh_inst = MeshInstance3D.new()
	_rope_mesh_inst.name = "SteelBraidedCable"
	_rope_cyl = CylinderMesh.new()
	_rope_cyl.top_radius = 0.017
	_rope_cyl.bottom_radius = 0.017
	_rope_cyl.height = 1.0
	_rope_cyl.radial_segments = 12
	_rope_cyl.rings = 32
	_rope_mesh_inst.mesh = _rope_cyl
	_rope_mesh_inst.rotation.x = PI * 0.5
	_rope_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Realistic Braided High-Tensile Gunmetal Steel Cable Shader:
	# - Multi-strand helical steel weave + brushed metallic specular sheen (ZERO neon cyan glow!)
	# - Launch whip S-wave (EXTENDING), high-frequency taut tension micro-vibration (PULLING),
	#   and snappy whip-recoil curl (RETRACTING)!
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode cull_disabled;

uniform float cable_length = 12.0;
uniform float whip_strength : hint_range(0.0, 1.0) = 0.0;
uniform float tension_vib : hint_range(0.0, 1.0) = 0.0;
uniform float retract_whip : hint_range(0.0, 1.0) = 0.0;
uniform vec3 steel_dark : source_color = vec3(0.11, 0.13, 0.16);
uniform vec3 steel_ridge : source_color = vec3(0.56, 0.62, 0.70);
uniform vec3 tension_glint : source_color = vec3(0.78, 0.85, 0.94);

void vertex() {
	float t = clamp(UV.y, 0.0, 1.0);
	float env = sin(t * 3.14159265);
	// 1. Launch S-curve whip wave during harpoon extension
	float launch_wave = env * whip_strength * 0.24 * sin(t * 14.0 - TIME * 34.0);
	// 2. High-frequency taut steel guitar-string micro-vibration under heavy winch load
	float taut_vib = env * tension_vib * 0.014 * sin(t * 46.0 + TIME * 95.0);
	// 3. Snappy recoil curl on detach/retract
	float recoil_wave = env * retract_whip * 0.28 * sin(t * 18.0 + TIME * 42.0);
	VERTEX.x += launch_wave + taut_vib + recoil_wave;
	VERTEX.z += (launch_wave * 0.55) - (recoil_wave * 0.45);
}

void fragment() {
	float meters = UV.y * max(cable_length, 1.0);
	// Interleaved 6-strand helical steel wire rope pattern
	float helix_a = sin(meters * 48.0 + UV.x * 18.8495) * 0.5 + 0.5;
	float helix_b = sin(meters * 48.0 - UV.x * 18.8495) * 0.5 + 0.5;
	float strand_ridge = smoothstep(0.32, 0.88, max(helix_a, helix_b * 0.85));
	// Subtle anisotropic Fresnel steel sheen so cable reads cleanly against sky & dark brick
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.4);
	vec3 col = mix(steel_dark, steel_ridge, strand_ridge);
	col = mix(col, tension_glint, fresnel * (0.28 + 0.22 * tension_vib));
	ALBEDO = col;
	METALLIC = 0.88;
	ROUGHNESS = mix(0.42, 0.22, strand_ridge);
	SPECULAR = 0.72;
	// Subtle metallic edge sheen (never a neon tube!)
	EMISSION = tension_glint * (0.06 + fresnel * 0.16 + tension_vib * 0.08);
}
"""
	_rope_shader_mat = ShaderMaterial.new()
	_rope_shader_mat.shader = shader
	_rope_mesh_inst.material_override = _rope_shader_mat
	_rope_pivot.add_child(_rope_mesh_inst)

	# Detailed Mechanical 3-Prong Titanium Piton Claw
	_claw_root = Node3D.new()
	_claw_root.name = "TitaniumPitonClaw"
	_visual_root.add_child(_claw_root)

	var gunmetal_mat := StandardMaterial3D.new()
	gunmetal_mat.albedo_color = Color(0.18, 0.20, 0.24)
	gunmetal_mat.metallic = 0.88
	gunmetal_mat.roughness = 0.30

	var titanium_mat := StandardMaterial3D.new()
	titanium_mat.albedo_color = Color(0.62, 0.66, 0.72)
	titanium_mat.metallic = 0.92
	titanium_mat.roughness = 0.22

	var caution_band_mat := StandardMaterial3D.new()
	caution_band_mat.albedo_color = Color(0.76, 0.42, 0.12)
	caution_band_mat.metallic = 0.45
	caution_band_mat.roughness = 0.38

	# Central machined piton body + tapered hardened steel anchor spike
	var body := MeshInstance3D.new()
	var body_mesh := CylinderMesh.new()
	body_mesh.top_radius = 0.042
	body_mesh.bottom_radius = 0.056
	body_mesh.height = 0.18
	body.mesh = body_mesh
	body.rotation.x = PI * 0.5
	body.material_override = gunmetal_mat
	_claw_root.add_child(body)

	var spike := MeshInstance3D.new()
	var spike_mesh := CylinderMesh.new()
	spike_mesh.top_radius = 0.005
	spike_mesh.bottom_radius = 0.036
	spike_mesh.height = 0.14
	spike.mesh = spike_mesh
	spike.rotation.x = -PI * 0.5
	spike.position.z = -0.14
	spike.material_override = titanium_mat
	_claw_root.add_child(spike)

	# Tactile anodized collar band (matte industrial amber-bronze, realistic military hardware!)
	var collar := MeshInstance3D.new()
	var collar_mesh := CylinderMesh.new()
	collar_mesh.top_radius = 0.058
	collar_mesh.bottom_radius = 0.058
	collar_mesh.height = 0.028
	collar.mesh = collar_mesh
	collar.rotation.x = PI * 0.5
	collar.position.z = 0.02
	collar.material_override = caution_band_mat
	_claw_root.add_child(collar)

	# 3 Articulated Mechanical Titanium Prongs (hinged at collar: folded -> snap/flare open on bite!)
	_claw_prong_pivots.clear()
	for i in range(3):
		var angle := float(i) * TAU / 3.0
		var radial_mount := Node3D.new()
		radial_mount.rotation.z = angle
		_claw_root.add_child(radial_mount)

		var hinge := Node3D.new()
		hinge.position = Vector3(0.0, 0.046, 0.01)
		radial_mount.add_child(hinge)
		_claw_prong_pivots.append(hinge)

		var arm := MeshInstance3D.new()
		var arm_mesh := BoxMesh.new()
		arm_mesh.size = Vector3(0.024, 0.028, 0.18)
		arm.mesh = arm_mesh
		arm.position = Vector3(0.0, 0.012, -0.085)
		arm.material_override = gunmetal_mat
		hinge.add_child(arm)

		var barb := MeshInstance3D.new()
		var barb_mesh := BoxMesh.new()
		barb_mesh.size = Vector3(0.020, 0.068, 0.026)
		barb.mesh = barb_mesh
		barb.position = Vector3(0.0, -0.016, -0.175)
		barb.rotation.x = deg_to_rad(-28.0)
		barb.material_override = titanium_mat
		hinge.add_child(barb)

	# Brief tungsten spark flash light ONLY on exact anchor impact (0.12s decay, OFF otherwise!)
	_bite_spark_light = OmniLight3D.new()
	_bite_spark_light.light_color = Color(1.0, 0.74, 0.36)
	_bite_spark_light.light_energy = 0.0
	_bite_spark_light.omni_range = 4.2
	_bite_spark_light.shadow_enabled = false
	_bite_spark_light.visible = false
	_claw_root.add_child(_bite_spark_light)


func is_active() -> bool:
	return is_grappling


func get_grapple_elapsed() -> float:
	return _grapple_elapsed


func get_anchor_point() -> Vector3:
	return anchor_point if is_grappling else Vector3.ZERO


func has_post_grapple_inertia() -> bool:
	return not is_grappling and post_grapple_inertia_timer > 0.0


func get_post_grapple_dir() -> Vector3:
	return _post_grapple_dir


func is_post_grapple_rooftop() -> bool:
	return _post_grapple_is_rooftop


func get_post_grapple_target_y() -> float:
	return _post_grapple_target_y


func clear_post_grapple_inertia() -> void:
	post_grapple_inertia_timer = 0.0
	_post_grapple_is_rooftop = false


func get_cooldown_remaining() -> float:
	return _cooldown_remaining


func get_pull_speed() -> float:
	return pull_speed if is_grappling else 0.0


func get_pull_speed_max() -> float:
	return _pull_speed


func get_cooldown_ratio() -> float:
	if _cooldown_remaining <= 0.0:
		return 0.0
	var cd_total: float = maxf(0.1, _cooldown_time)
	return clampf(_cooldown_remaining / cd_total, 0.0, 1.0)


func has_fall_protection() -> bool:
	return is_grappling or fall_protection_timer > 0.0


func update_targeting(cam: Camera3D, delta: float) -> void:
	# Cooldown ticks continuously EVERY frame — INCLUDING while actively pulling/swinging!
	var prev_cd: float = _cooldown_remaining
	if _cooldown_remaining > 0.0:
		_cooldown_remaining = maxf(0.0, _cooldown_remaining - delta)
	var cd_just_finished: bool = (prev_cd > 0.0 and _cooldown_remaining <= 0.0)

	if fall_protection_timer > 0.0 and not is_grappling:
		fall_protection_timer = maxf(0.0, fall_protection_timer - delta)
	if post_grapple_inertia_timer > 0.0 and not is_grappling:
		post_grapple_inertia_timer = maxf(0.0, post_grapple_inertia_timer - delta)

	if _bite_spark_timer > 0.0:
		_bite_spark_timer = maxf(0.0, _bite_spark_timer - delta)
		if _bite_spark_light != null:
			var frac: float = clampf(_bite_spark_timer / 0.12, 0.0, 1.0)
			_bite_spark_light.light_energy = frac * 5.2
			_bite_spark_light.visible = frac > 0.02

	can_attach = false
	target_collider = null
	target_distance = 0.0

	if cam != null and is_instance_valid(cam) and _player != null and is_instance_valid(_player) and _player.is_inside_tree():
		var world3d := _player.get_world_3d()
		if world3d != null and world3d.direct_space_state != null:
			var origin: Vector3 = cam.global_position
			var forward: Vector3 = -cam.global_basis.z
			var query := PhysicsRayQueryParameters3D.create(
				origin,
				origin + forward * _max_range,
				_GameConfig.MASK_GRAPPLE
			)
			query.collide_with_bodies = true
			query.collide_with_areas = false
			query.exclude = [_player.get_rid()]
			var hit: Dictionary = world3d.direct_space_state.intersect_ray(query)
			if not hit.is_empty():
				var pt: Vector3 = hit["position"]
				var dist: float = origin.distance_to(pt)
				var raw_col: Variant = hit.get("collider", null)
				if is_instance_valid(raw_col) and dist >= float(_GameConfig.GRAPPLE.get("min_distance", 2.2)) and dist <= _max_range:
					can_attach = true
					target_point = pt
					target_normal = hit.get("normal", Vector3.UP)
					target_distance = dist
					target_collider = raw_col

	_emit_state_if_needed(cd_just_finished)


func try_toggle_grapple(cam: Camera3D) -> bool:
	if is_active():
		release_grapple(true)
		return true
	return try_fire_grapple(cam)


func try_fire_grapple(cam: Camera3D) -> bool:
	if _player == null or not is_instance_valid(_player) or cam == null or not is_instance_valid(cam):
		return false
	if is_active() or _cooldown_remaining > 0.0:
		return false

	# Refresh targeting right at trigger moment (critical for QA hooks & flick shots!)
	update_targeting(cam, 0.0)
	var ev := _events()
	if not can_attach:
		if ev != null:
			ev.emit_signal("grapple_fired", cam.global_position, cam.global_position - cam.global_basis.z * _max_range, false)
			ev.emit_signal("sfx_requested", "empty_click", _player.global_position, -6.0, 0.9)
		return false

	is_grappling = true
	# Start cooldown IMMEDIATELY on launch/attach (ticks continuously even during active pull/swing!)
	_cooldown_remaining = _cooldown_time
	anchor_point = target_point
	anchor_normal = target_normal
	anchor_surface = _detect_anchor_surface(target_collider)
	# Store WeakRef instead of mutating StaticBody3D children during Jolt physics stepping!
	_anchor_collider_ref = weakref(target_collider) if is_instance_valid(target_collider) else null

	_grapple_elapsed = 0.0
	_rumble_accum = 0.0
	fall_protection_timer = FALL_PROTECTION_DURATION
	post_grapple_inertia_timer = 0.0
	_post_grapple_is_rooftop = false

	var initial_dist: float = _player.global_position.distance_to(anchor_point)
	_rest_length = maxf(DETACH_DISTANCE, initial_dist * 0.22)
	_extend_duration = clampf(initial_dist / EXTEND_SPEED, 0.045, 0.13)
	_extend_timer = 0.0
	_phase = PHASE_EXTENDING
	_claw_flare = 0.0
	_set_prongs_flare(0.0)
	_prev_anchor_dist = initial_dist
	_stall_timer = 0.0
	_stuck_window_timer = 0.0
	_stuck_window_start_dist = initial_dist

	# (a) Immediate gentle ground-clearance pop so feet lift cleanly off curbs/steps/crater rims!
	if _player.is_on_floor():
		_player.velocity.y = maxf(_player.velocity.y, LAUNCH_GROUND_LIFT)

	if _visual_root != null:
		_visual_root.visible = true

	var muzzle_pos: Vector3 = _player.global_position + Vector3(0.0, 1.32, 0.0) - cam.global_basis.x * 0.26 - cam.global_basis.z * 0.35
	var launch_dir: Vector3 = (anchor_point - muzzle_pos).normalized()
	if ev != null:
		ev.emit_signal("grapple_fired", muzzle_pos, anchor_point, true)
		ev.emit_signal("sfx_requested", "grapple_fire", muzzle_pos, 0.8, randf_range(0.96, 1.06))
		# Compressed-air & steel-wire wrist launch spark puff!
		ev.emit_signal("impact_vfx_requested", muzzle_pos, launch_dir, "metal", 0.55)
		ev.emit_signal("camera_shake_requested", 0.10, 0.10, _player.global_position)
		ev.emit_signal("qa_event_logged", "grapple_attached", {
			"anchor": anchor_point,
			"distance": initial_dist,
		})
	_emit_state_if_needed(true)
	return true


func _on_anchor_bite() -> void:
	_phase = PHASE_PULLING
	_claw_flare = 1.0
	_set_prongs_flare(1.0)
	_bite_spark_timer = 0.12
	if _bite_spark_light != null:
		_bite_spark_light.visible = true
		_bite_spark_light.light_energy = 5.2

	# Reset anti-snag trackers cleanly at exact start of PULLING + lift feet off floor if grounded!
	if is_instance_valid(_player):
		var start_dist: float = (_player.global_position + Vector3(0.0, 0.95, 0.0)).distance_to(anchor_point)
		_prev_anchor_dist = start_dist
		_stall_timer = 0.0
		_stuck_window_timer = 0.0
		_stuck_window_start_dist = start_dist
		if _player.is_on_floor():
			_player.velocity.y = maxf(_player.velocity.y, LAUNCH_GROUND_LIFT)

	var ev := _events()
	if ev != null:
		# Hardened steel piton CLANG + 3-prong mechanical CLICK-CLACK + winch reel start!
		ev.emit_signal("sfx_requested", "grapple_attach", anchor_point, 1.2, randf_range(0.96, 1.05))
		ev.emit_signal("sfx_requested", "grapple_zip", _player.global_position if is_instance_valid(_player) else anchor_point, -0.5, 1.0)
		# 2x impact burst at anchor point: bright tungsten metal sparks + masonry/wood chips!
		ev.emit_signal("impact_vfx_requested", anchor_point, anchor_normal, "metal", 1.15)
		ev.emit_signal("impact_vfx_requested", anchor_point, anchor_normal, anchor_surface, 0.95)
		# Crisp tactile piton bite camera jolt!
		ev.emit_signal("camera_shake_requested", 0.18, 0.14, _player.global_position if is_instance_valid(_player) else anchor_point)


func apply_grapple_physics(
	move_input: Vector2,
	cam_basis: Basis,
	hand_source_world_pos: Vector3,
	delta: float
) -> void:
	if not is_grappling or _player == null or not is_instance_valid(_player):
		return

	_grapple_elapsed += delta
	fall_protection_timer = FALL_PROTECTION_DURATION

	# Release gracefully if destructible wall anchor was freed mid-flight (WeakRef = zero dangling ptrs!)
	if _anchor_collider_ref != null and _anchor_collider_ref.get_ref() == null:
		release_grapple(true)
		return

	# Phase 1: Harpoon piton extending at 195 m/s with dramatic steel cable whip!
	if _phase == PHASE_EXTENDING:
		_extend_timer += delta
		var frac: float = clampf(_extend_timer / maxf(0.01, _extend_duration), 0.0, 1.0)
		var current_tip: Vector3 = hand_source_world_pos.lerp(anchor_point, frac)
		_update_visual_cable(hand_source_world_pos, current_tip, (anchor_point - hand_source_world_pos).normalized(), 1.0 - frac * 0.65, 0.0, 0.0)
		if frac >= 1.0:
			_on_anchor_bite()
		else:
			# Slight pre-tension lift while harpoon flies so movement feels instant & crisp
			_player.velocity.y -= (_GameConfig.GRAVITY * 0.35) * delta
			pull_speed = _player.velocity.length()
			_emit_state_if_needed()
			return

	var player_center: Vector3 = _player.global_position + Vector3(0.0, 0.95, 0.0)
	var to_anchor: Vector3 = anchor_point - player_center
	var dist: float = to_anchor.length()

	# Calibrated Rooftop-Capable Arrival Inertia (smooth arc onto roofs — NO sudden brake & NO 23 m/s moon-rocket!)
	if dist <= DETACH_DISTANCE or _grapple_elapsed >= MAX_GRAPPLE_DURATION:
		var carry_speed: float = maxf(pull_speed, _player.velocity.length())
		var mantle_dir := Vector3(to_anchor.x, 0.0, to_anchor.z)
		if mantle_dir.length_squared() > 0.01:
			mantle_dir = mantle_dir.normalized()
		else:
			var vel_h := Vector3(_player.velocity.x, 0.0, _player.velocity.z)
			if vel_h.length_squared() > 0.04:
				mantle_dir = vel_h.normalized()
			else:
				mantle_dir = Vector3(-_player.global_basis.z.x, 0.0, -_player.global_basis.z.z).normalized()

		var is_rooftop: bool = _is_rooftop_or_ledge_arrival(mantle_dir)
		if is_rooftop:
			# Strong forward roof-deck carry + height-aware upward cresting arc:
			# Effortlessly clears 1.25m parapets & cornices while landing squarely ON TOP of roofs (never overshooting!).
			var target_horiz_spd: float = clampf(carry_speed * 0.56, 9.5, 13.2)
			var blended_h := Vector2(
				lerpf(_player.velocity.x, mantle_dir.x * target_horiz_spd, 0.78),
				lerpf(_player.velocity.z, mantle_dir.z * target_horiz_spd, 0.78)
			)
			if blended_h.length() > 13.5:
				blended_h = blended_h.normalized() * 13.5
			_player.velocity.x = blended_h.x
			_player.velocity.z = blended_h.y
			var vertical_gap: float = anchor_point.y - _player.global_position.y
			var arrival_lift: float
			if vertical_gap >= 1.35 or _player.velocity.y >= 10.0:
				arrival_lift = clampf(maxf(_player.velocity.y * 0.88, carry_speed * 0.44), 9.8, 12.8)
			else:
				# Compact / low-rise roof (e.g. 1958 Café): crisp hop over parapet without overshooting roof width!
				arrival_lift = clampf(maxf(_player.velocity.y * 0.88, carry_speed * 0.36), 9.6, 10.4)
			_player.velocity.y = arrival_lift
		else:
			# Crisp horizontal/low-angle glide preserving exhilarating traversal momentum!
			var target_horiz_spd: float = clampf(carry_speed * 0.76, 9.5, 17.5)
			var blended_h := Vector2(
				lerpf(_player.velocity.x, mantle_dir.x * target_horiz_spd, 0.68),
				lerpf(_player.velocity.z, mantle_dir.z * target_horiz_spd, 0.68)
			)
			if blended_h.length() > 17.5:
				blended_h = blended_h.normalized() * 17.5
			_player.velocity.x = blended_h.x
			_player.velocity.z = blended_h.y
			_player.velocity.y = clampf(maxf(_player.velocity.y * 0.78, 5.6), 5.6, 9.2)

		post_grapple_inertia_timer = POST_INERTIA_DURATION
		_post_grapple_dir = mantle_dir
		_post_grapple_is_rooftop = is_rooftop
		_post_grapple_target_y = anchor_point.y
		release_grapple(false)
		return

	# (b) Active Obstacle Step-Over Assist & (c) Hard Anti-Stuck Auto-Release Failsafe
	var progress_rate: float = (_prev_anchor_dist - dist) / maxf(delta, 0.001)
	_prev_anchor_dist = dist
	if progress_rate < STALL_RATE_THRESHOLD:
		_stall_timer += delta
	else:
		_stall_timer = maxf(0.0, _stall_timer - delta * 2.5)

	# Continuous rolling stuck detector: if net progress stays < 0.35m over 0.55s (< 0.64 m/s), auto-release!
	if progress_rate < (STUCK_MIN_NET_PROGRESS / STUCK_WINDOW_TIME):
		if _stuck_window_timer <= 0.0001:
			_stuck_window_start_dist = dist
		_stuck_window_timer += delta
		if _stuck_window_timer >= STUCK_WINDOW_TIME:
			if (_stuck_window_start_dist - dist) < STUCK_MIN_NET_PROGRESS:
				release_grapple(false)
				return
			_stuck_window_timer = 0.0
			_stuck_window_start_dist = dist
	elif progress_rate >= 1.6:
		_stuck_window_timer = 0.0
		_stuck_window_start_dist = dist

	var pull_dir: Vector3 = to_anchor / dist

	# Tighten rest length smoothly (motorized winch reel-in)
	_rest_length = maxf(1.5, _rest_length - 19.0 * delta)

	# Spring + high-torque winch acceleration toward anchor
	var stretch: float = maxf(0.0, dist - _rest_length)
	var spring_pull: float = minf(SPRING_STIFFNESS * stretch, 36.0)
	var radial_vel: float = _player.velocity.dot(pull_dir)
	var damping_term: float = -SPRING_DAMPING * radial_vel if radial_vel < 0.0 else 0.0

	var desired_vel: Vector3 = pull_dir * _pull_speed
	if anchor_point.y > player_center.y + 0.4:
		desired_vel.y += 1.6
	elif _player.is_on_floor():
		# Keep light ground-skimming lift on low-angle pulls over curbs, borders & crater rims
		desired_vel.y = maxf(desired_vel.y, 2.4)

	_player.velocity = _player.velocity.move_toward(desired_vel, (PULL_ACCEL + spring_pull + damping_term) * delta)

	# Responsive A/D lateral swing arc around campus landmarks
	var cam_right := Vector3(cam_basis.x.x, 0.0, cam_basis.x.z).normalized()
	var cam_fwd := Vector3(-cam_basis.z.x, 0.0, -cam_basis.z.z).normalized()
	var steer_vec: Vector3 = (cam_right * move_input.x + cam_fwd * move_input.y * 0.45)
	if steer_vec.length_squared() > 0.001:
		var tangent := steer_vec - pull_dir * steer_vec.dot(pull_dir)
		_player.velocity += tangent * SWING_ACCEL * delta

	_player.velocity.y -= (_GameConfig.GRAVITY * 0.24) * delta

	# Active vertical obstacle clearance boost when touching a curb/wall or stalled!
	if _player.is_on_wall() or _stall_timer >= STALL_TRIGGER_TIME:
		_player.velocity.y = maxf(_player.velocity.y, OBSTACLE_LIFT_VY)

	pull_speed = _player.velocity.length()
	var speed_ratio: float = clampf(pull_speed / maxf(_pull_speed, 1.0), 0.2, 1.0)

	# Subtle high-speed winch micro camera rumble
	_rumble_accum += delta
	if _rumble_accum >= 0.085 and speed_ratio > 0.45:
		_rumble_accum = 0.0
		var ev := _events()
		if ev != null:
			ev.emit_signal("camera_shake_requested", 0.045 * speed_ratio, 0.09, _player.global_position)

	# Snap steel cable TAUT with high-frequency tension vibration!
	_update_visual_cable(hand_source_world_pos, anchor_point, anchor_normal, 0.0, speed_ratio, 0.0)
	_emit_state_if_needed()


## Called every physics tick while NOT grappling so whip-recoil cable retract plays smoothly!
func update_visual_retract(hand_source_world_pos: Vector3, delta: float) -> void:
	if _phase != PHASE_RETRACTING:
		return
	_retract_timer += delta
	var frac: float = clampf(_retract_timer / RETRACT_DURATION, 0.0, 1.0)
	if frac >= 1.0:
		_phase = PHASE_IDLE
		if _visual_root != null and is_instance_valid(_visual_root):
			_visual_root.visible = false
		return

	# Prongs swiftly fold streamlined while steel cable whips back into the wrist launcher
	_set_prongs_flare(maxf(0.0, 1.0 - frac * 2.2))
	var tip_pos: Vector3 = _retract_start_pos.lerp(hand_source_world_pos, frac * frac)
	var dir: Vector3 = (tip_pos - hand_source_world_pos).normalized() if tip_pos.distance_to(hand_source_world_pos) > 0.05 else Vector3.FORWARD
	_update_visual_cable(hand_source_world_pos, tip_pos, dir, 0.0, 0.0, 1.0 - frac)


## Smart rooftop / ledge detector on arrival:
## Returns true when grappling upward toward a higher anchor OR when open roof sky exists 1.35m above anchor.
func _is_rooftop_or_ledge_arrival(mantle_dir: Vector3) -> bool:
	if _player == null or not is_instance_valid(_player):
		return false
	if anchor_point.y > _player.global_position.y + 0.55:
		return true
	if anchor_normal.y > 0.55:
		return true
	if not _player.is_inside_tree():
		return false
	var world3d := _player.get_world_3d()
	if world3d == null or world3d.direct_space_state == null:
		return false
	var dir_h := Vector3(mantle_dir.x, 0.0, mantle_dir.z)
	if dir_h.length_squared() < 0.001:
		return false
	dir_h = dir_h.normalized()
	var probe_from: Vector3 = anchor_point + Vector3(0.0, 1.35, 0.0) - dir_h * 0.40
	var probe_to: Vector3 = anchor_point + Vector3(0.0, 1.35, 0.0) + dir_h * 1.85
	var q := PhysicsRayQueryParameters3D.create(probe_from, probe_to, _GameConfig.MASK_SOLID_WORLD)
	q.collide_with_bodies = true
	q.collide_with_areas = false
	q.exclude = [_player.get_rid()]
	return world3d.direct_space_state.intersect_ray(q).is_empty()


## Space pressed mid-grapple -> Crisp momentum-preserving rooftop slingshot detach!
## Preserves 100% of current horizontal speed (floor 9.5 m/s) + calibrated upward arc [7.6, 11.8].
func release_with_vault_boost() -> void:
	if not is_grappling or _player == null or not is_instance_valid(_player):
		return
	var cur_horiz := Vector3(_player.velocity.x, 0.0, _player.velocity.z)
	var cur_horiz_spd: float = cur_horiz.length()
	var to_anchor_h := Vector3(anchor_point.x - _player.global_position.x, 0.0, anchor_point.z - _player.global_position.z)
	var slingshot_dir: Vector3 = Vector3.ZERO
	if cur_horiz_spd > 0.6:
		slingshot_dir = cur_horiz / cur_horiz_spd
	elif to_anchor_h.length_squared() > 0.01:
		slingshot_dir = to_anchor_h.normalized()
	else:
		slingshot_dir = Vector3(-_player.global_basis.z.x, 0.0, -_player.global_basis.z.z).normalized()

	var keep_horiz_spd: float = maxf(cur_horiz_spd, 9.5)
	_player.velocity.x = slingshot_dir.x * keep_horiz_spd
	_player.velocity.z = slingshot_dir.z * keep_horiz_spd
	_player.velocity.y = clampf(maxf(_player.velocity.y * 0.88, 7.6), 7.6, 11.8)

	post_grapple_inertia_timer = POST_INERTIA_DURATION
	_post_grapple_dir = slingshot_dir
	_post_grapple_is_rooftop = _is_rooftop_or_ledge_arrival(slingshot_dir)
	_post_grapple_target_y = anchor_point.y

	var ev := _events()
	if ev != null:
		ev.emit_signal("sfx_requested", "grapple_detach", _player.global_position, 0.2, 1.06)
		ev.emit_signal("camera_shake_requested", 0.08, 0.10, _player.global_position)
		ev.emit_signal("qa_event_logged", "grapple_space_detach", {
			"velocity": _player.velocity,
			"pos": _player.global_position,
		})
	release_grapple(false)


func release_grapple(apply_small_boost: bool = true) -> void:
	if not is_grappling:
		return
	is_grappling = false
	pull_speed = 0.0
	_stall_timer = 0.0
	_stuck_window_timer = 0.0
	# Do NOT reset _cooldown_remaining here — cooldown started immediately on fire and already ticked!
	fall_protection_timer = FALL_PROTECTION_DURATION

	if apply_small_boost and _player != null and is_instance_valid(_player):
		# Preserve horizontal momentum on manual E release + clean arc
		var cur_h := Vector3(_player.velocity.x, 0.0, _player.velocity.z)
		if cur_h.length_squared() > 0.25:
			_post_grapple_dir = cur_h.normalized()
		else:
			_post_grapple_dir = Vector3(-_player.global_basis.z.x, 0.0, -_player.global_basis.z.z).normalized()
		_post_grapple_is_rooftop = anchor_point.y > (_player.global_position.y + 0.55)
		_post_grapple_target_y = anchor_point.y
		post_grapple_inertia_timer = 0.50
		_player.velocity.y = clampf(maxf(_player.velocity.y * 0.85, 4.4), 4.4, 9.2)

	_anchor_collider_ref = null

	# Begin snappy 0.14s whip-recoil cable retract animation
	if _visual_root != null and is_instance_valid(_visual_root) and _visual_root.visible:
		_phase = PHASE_RETRACTING
		_retract_timer = 0.0
		_retract_start_pos = _claw_root.global_position if is_instance_valid(_claw_root) else anchor_point
	else:
		_phase = PHASE_IDLE

	var ev := _events()
	if ev != null:
		ev.emit_signal("grapple_released")
		ev.emit_signal("sfx_requested", "grapple_detach", _player.global_position if is_instance_valid(_player) else Vector3.ZERO, -0.5, randf_range(0.95, 1.06))
	_emit_state_if_needed(true)


func force_reset() -> void:
	if is_grappling:
		release_grapple(false)
	_phase = PHASE_IDLE
	_cooldown_remaining = 0.0
	fall_protection_timer = 0.0
	post_grapple_inertia_timer = 0.0
	_post_grapple_is_rooftop = false
	pull_speed = 0.0
	_bite_spark_timer = 0.0
	if _visual_root != null and is_instance_valid(_visual_root):
		_visual_root.visible = false
	_emit_state_if_needed(true)


func _set_prongs_flare(flare_01: float) -> void:
	# 0.0 -> folded streamlined (+8°), 1.0 -> flared wide gripping wall (+58°)!
	var angle_rad: float = deg_to_rad(lerpf(8.0, 58.0, clampf(flare_01, 0.0, 1.0)))
	for p in _claw_prong_pivots:
		if is_instance_valid(p):
			p.rotation.x = angle_rad


func _update_visual_cable(
	source_pos: Vector3,
	tip_pos: Vector3,
	claw_orient_dir: Vector3,
	whip: float,
	tension: float,
	retract: float
) -> void:
	if _visual_root == null or not is_instance_valid(_visual_root):
		return
	_visual_root.visible = true

	_claw_root.global_position = tip_pos
	_align_claw_to_dir(claw_orient_dir)

	var seg_len: float = source_pos.distance_to(tip_pos)
	_rope_pivot.global_position = source_pos
	if seg_len > 0.04:
		var look_dir: Vector3 = (tip_pos - source_pos) / seg_len
		var up_ref := Vector3.UP if absf(look_dir.dot(Vector3.UP)) < 0.98 else Vector3.RIGHT
		_rope_pivot.look_at(tip_pos, up_ref)

	var clamped_len: float = maxf(0.04, seg_len)
	_rope_cyl.height = clamped_len
	_rope_mesh_inst.position = Vector3(0.0, 0.0, -clamped_len * 0.5)

	if _rope_shader_mat != null:
		_rope_shader_mat.set_shader_parameter("cable_length", clamped_len)
		_rope_shader_mat.set_shader_parameter("whip_strength", whip)
		_rope_shader_mat.set_shader_parameter("tension_vib", tension)
		_rope_shader_mat.set_shader_parameter("retract_whip", retract)


func _align_claw_to_dir(dir_vec: Vector3) -> void:
	var n := dir_vec.normalized() if dir_vec.length_squared() > 0.001 else Vector3.UP
	var up_ref := Vector3.UP if absf(n.dot(Vector3.UP)) < 0.96 else Vector3.RIGHT
	# Point hardened piton spike (-Z) INTO the wall (-nrm) when biting, or along flight dir!
	var look_target: Vector3 = _claw_root.global_position + (-n if _phase == PHASE_PULLING else n)
	_claw_root.look_at(look_target, up_ref)


func _detect_anchor_surface(collider: Variant) -> String:
	if not is_instance_valid(collider):
		return "concrete"
	if collider is Node:
		var n := collider as Node
		if n.has_meta("material_type"):
			return str(n.get_meta("material_type"))
		if n.has_meta("surface_type"):
			return str(n.get_meta("surface_type"))
		var low := n.name.to_lower()
		if "brick" in low:
			return "brick"
		if "wood" in low or "tree" in low:
			return "wood"
		if "glass" in low:
			return "glass"
		if "metal" in low or "rail" in low:
			return "metal"
	return "concrete"


func _emit_state_if_needed(force: bool = false) -> void:
	var state_str: String = "idle"
	var report_pos: Vector3 = Vector3.ZERO
	if is_grappling:
		state_str = "pulling"
		report_pos = anchor_point
	elif _cooldown_remaining > 0.0:
		state_str = "cooldown"
		report_pos = target_point if can_attach else Vector3.ZERO
	elif can_attach:
		state_str = "locked"
		report_pos = target_point

	var now: float = Time.get_ticks_msec() * 0.001
	var tick_interval: float = 0.035 if (is_grappling or _cooldown_remaining > 0.0) else 0.05
	if force or state_str != _last_emitted_state or (now - _last_emit_time) >= tick_interval:
		_last_emitted_state = state_str
		_last_emit_time = now
		var ev := _events()
		if ev != null:
			ev.emit_signal("grapple_state_changed", state_str, report_pos, get_cooldown_ratio())

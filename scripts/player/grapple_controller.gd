class_name GrappleController
extends Node3D
## High-mobility Grappling Hook Controller adapted from DestroHook (MIT).
## Exclusively bound to Input action "grapple" (E) — NEVER triggered by F (sprint).
## Features 46m live lock-on targeting, luminous cyan braided 3D cable + 3-prong claw,
## winch/spring pull, A/D swing control, Space rooftop vault slingshot boost,
## auto-mantle hop on arrival, and 2.5s fall-damage protection.

const _GameConfig := preload("res://scripts/core/game_config.gd")

const MAX_RANGE: float = 46.0
const PULL_SPEED: float = 26.5
const PULL_ACCEL: float = 64.0
const SWING_ACCEL: float = 15.0
const SPRING_STIFFNESS: float = 11.0
const SPRING_DAMPING: float = 1.15
const COOLDOWN_TIME: float = 1.6
const DETACH_DISTANCE: float = 2.5
const MAX_GRAPPLE_DURATION: float = 3.2
const FALL_PROTECTION_DURATION: float = 2.5

# Live targeting telemetry (readable by HUD & QA)
var can_attach: bool = false
var target_point: Vector3 = Vector3.ZERO
var target_normal: Vector3 = Vector3.UP
var target_distance: float = 0.0
var target_collider: Object = null

# Active grapple state
var is_grappling: bool = false
var anchor_point: Vector3 = Vector3.ZERO
var anchor_normal: Vector3 = Vector3.UP
var cooldown_timer: float = 0.0
var fall_protection_timer: float = 0.0

var _player: CharacterBody3D = null
var _anchor_marker: Marker3D = null
var _anchor_collider: Object = null
var _grapple_elapsed: float = 0.0
var _rest_length: float = 2.0
var _last_emitted_state: String = ""
var _last_emit_time: float = 0.0

# 3D Rope & Claw Visual Rig
var _visual_root: Node3D = null
var _rope_pivot: Node3D = null
var _rope_mesh_inst: MeshInstance3D = null
var _rope_cyl: CylinderMesh = null
var _rope_shader_mat: ShaderMaterial = null
var _claw_root: Node3D = null
var _claw_light: OmniLight3D = null
var _rope_visual_length: float = 0.0
var _rope_whip_timer: float = 0.0


func _events() -> Node:
	return get_node_or_null("/root/GameEvents")


func setup(player: CharacterBody3D) -> void:
	_player = player
	_build_visual_rig()


func _exit_tree() -> void:
	_cleanup_anchor_marker()
	if _visual_root != null and is_instance_valid(_visual_root):
		_visual_root.queue_free()


func _build_visual_rig() -> void:
	if _visual_root != null and is_instance_valid(_visual_root):
		return

	_visual_root = Node3D.new()
	_visual_root.name = "GrappleVisualRig"
	_visual_root.top_level = true
	_visual_root.visible = false
	add_child(_visual_root)

	# Rope pivot looks from hand mount -> anchor point
	_rope_pivot = Node3D.new()
	_rope_pivot.name = "RopePivot"
	_visual_root.add_child(_rope_pivot)

	_rope_mesh_inst = MeshInstance3D.new()
	_rope_mesh_inst.name = "RopeCable"
	_rope_cyl = CylinderMesh.new()
	_rope_cyl.top_radius = 0.022
	_rope_cyl.bottom_radius = 0.022
	_rope_cyl.height = 1.0
	_rope_cyl.radial_segments = 10
	_rope_cyl.rings = 24
	_rope_mesh_inst.mesh = _rope_cyl
	_rope_mesh_inst.rotation.x = PI * 0.5
	_rope_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Braided metallic + luminous cyan filament cable with DestroHook whip wiggle shader
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode cull_disabled;

uniform float frequency = 12.0;
uniform float max_amplitude = 0.20;
uniform float speed = 26.0;
uniform float whip_strength : hint_range(0.0, 1.0) = 0.0;
uniform vec3 base_color : source_color = vec3(0.16, 0.22, 0.28);
uniform vec3 glow_color : source_color = vec3(0.10, 0.86, 1.0);

void vertex() {
	float t = clamp(UV.y, 0.0, 1.0);
	float env = sin(t * 3.14159265) * whip_strength;
	float wave = env * max_amplitude * sin(t * frequency - TIME * speed);
	VERTEX.x += wave;
	VERTEX.z += wave * 0.55;
}

void fragment() {
	float braid = sin(UV.y * 90.0 + UV.x * 18.0) * 0.5 + 0.5;
	float pulse = sin(UV.y * 28.0 - TIME * 14.0) * 0.5 + 0.5;
	float core_glow = smoothstep(0.55, 0.95, braid) * (0.65 + 0.35 * pulse);
	ALBEDO = mix(base_color, glow_color, core_glow * 0.7);
	METALLIC = 0.72;
	ROUGHNESS = 0.28;
	EMISSION = glow_color * (0.6 + core_glow * 2.2);
}
"""
	_rope_shader_mat = ShaderMaterial.new()
	_rope_shader_mat.shader = shader
	_rope_mesh_inst.material_override = _rope_shader_mat
	_rope_pivot.add_child(_rope_mesh_inst)

	# Sleek 3-prong metallic grapple claw at anchor point
	_claw_root = Node3D.new()
	_claw_root.name = "GrappleClaw"
	_visual_root.add_child(_claw_root)

	var metal_mat := StandardMaterial3D.new()
	metal_mat.albedo_color = Color(0.24, 0.28, 0.34)
	metal_mat.metallic = 0.88
	metal_mat.roughness = 0.24

	var cyan_mat := StandardMaterial3D.new()
	cyan_mat.albedo_color = Color(0.15, 0.90, 1.0)
	cyan_mat.emission_enabled = true
	cyan_mat.emission = Color(0.12, 0.88, 1.0)
	cyan_mat.emission_energy_multiplier = 3.2

	var hub := MeshInstance3D.new()
	var hub_mesh := CylinderMesh.new()
	hub_mesh.top_radius = 0.055
	hub_mesh.bottom_radius = 0.075
	hub_mesh.height = 0.16
	hub.mesh = hub_mesh
	hub.rotation.x = PI * 0.5
	hub.material_override = metal_mat
	_claw_root.add_child(hub)

	var glow_ring := MeshInstance3D.new()
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.06
	ring_mesh.outer_radius = 0.095
	glow_ring.mesh = ring_mesh
	glow_ring.rotation.x = PI * 0.5
	glow_ring.position.z = -0.02
	glow_ring.material_override = cyan_mat
	_claw_root.add_child(glow_ring)

	for i in range(3):
		var angle := float(i) * TAU / 3.0
		var prong_pivot := Node3D.new()
		prong_pivot.rotation.z = angle
		_claw_root.add_child(prong_pivot)

		var prong := MeshInstance3D.new()
		var prong_mesh := BoxMesh.new()
		prong_mesh.size = Vector3(0.032, 0.18, 0.032)
		prong.mesh = prong_mesh
		prong.position = Vector3(0.0, 0.10, -0.04)
		prong.rotation.x = deg_to_rad(32.0)
		prong.material_override = metal_mat
		prong_pivot.add_child(prong)

	_claw_light = OmniLight3D.new()
	_claw_light.light_color = Color(0.15, 0.88, 1.0)
	_claw_light.light_energy = 2.4
	_claw_light.omni_range = 4.5
	_claw_light.shadow_enabled = false
	_claw_root.add_child(_claw_light)


func get_cooldown_ratio() -> float:
	if cooldown_timer <= 0.0:
		return 0.0
	return clampf(cooldown_timer / COOLDOWN_TIME, 0.0, 1.0)


func has_fall_protection() -> bool:
	return is_grappling or fall_protection_timer > 0.0


func update_targeting(cam: Camera3D, delta: float) -> void:
	if cooldown_timer > 0.0:
		cooldown_timer = maxf(0.0, cooldown_timer - delta)
	if fall_protection_timer > 0.0 and not is_grappling:
		fall_protection_timer = maxf(0.0, fall_protection_timer - delta)

	can_attach = false
	target_collider = null
	target_distance = 0.0

	if cam != null and _player != null:
		var origin: Vector3 = cam.global_position
		var forward: Vector3 = -cam.global_basis.z
		var query := PhysicsRayQueryParameters3D.create(
			origin,
			origin + forward * MAX_RANGE,
			_GameConfig.MASK_GRAPPLE
		)
		query.collide_with_bodies = true
		query.collide_with_areas = false
		query.exclude = [_player.get_rid()]
		var hit: Dictionary = _player.get_world_3d().direct_space_state.intersect_ray(query)
		if not hit.is_empty():
			var pt: Vector3 = hit["position"]
			var dist: float = origin.distance_to(pt)
			if dist >= float(_GameConfig.GRAPPLE.get("min_distance", 2.2)) and dist <= MAX_RANGE:
				can_attach = true
				target_point = pt
				target_normal = hit.get("normal", Vector3.UP)
				target_distance = dist
				target_collider = hit.get("collider")

	_emit_state_if_needed()


func try_toggle_grapple(cam: Camera3D) -> bool:
	if is_grappling:
		release_grapple(true)
		return true
	return try_fire_grapple(cam)


func try_fire_grapple(cam: Camera3D) -> bool:
	if _player == null or cam == null:
		return false
	if is_grappling or cooldown_timer > 0.0:
		return false

	# Refresh targeting right at trigger moment (critical for QA hooks & flick shots!)
	update_targeting(cam, 0.0)
	var ev := _events()
	if not can_attach:
		if ev != null:
			ev.emit_signal("grapple_fired", cam.global_position, cam.global_position - cam.global_basis.z * MAX_RANGE, false)
			ev.emit_signal("sfx_requested", "empty_click", _player.global_position, -6.0, 0.9)
		return false

	is_grappling = true
	anchor_point = target_point
	anchor_normal = target_normal
	_anchor_collider = target_collider
	_grapple_elapsed = 0.0
	_rope_visual_length = 0.25
	_rope_whip_timer = 0.22
	fall_protection_timer = FALL_PROTECTION_DURATION

	# Attach marker to hit collider if it's a Node3D so moving/destructible structures track cleanly
	_cleanup_anchor_marker()
	if _anchor_collider is Node3D and is_instance_valid(_anchor_collider):
		_anchor_marker = Marker3D.new()
		_anchor_marker.name = "GrappleAnchorMarker"
		(_anchor_collider as Node3D).add_child(_anchor_marker)
		_anchor_marker.global_position = anchor_point

	var initial_dist: float = _player.global_position.distance_to(anchor_point)
	_rest_length = maxf(DETACH_DISTANCE, initial_dist * 0.22)

	# Crisp takeoff pop so floor friction never snags launch
	if _player.is_on_floor():
		_player.velocity.y = maxf(_player.velocity.y, 4.4)

	if _visual_root != null:
		_visual_root.visible = true

	if ev != null:
		ev.emit_signal("grapple_fired", _player.global_position + Vector3(0.0, 1.35, 0.0), anchor_point, true)
		ev.emit_signal("sfx_requested", "grapple_fire", _player.global_position, 0.5, randf_range(0.96, 1.06))
		ev.emit_signal("sfx_requested", "grapple_attach", anchor_point, 0.0, 1.0)
		ev.emit_signal("camera_shake_requested", 0.18, 0.14, _player.global_position)
		ev.emit_signal("qa_event_logged", "grapple_attached", {
			"anchor": anchor_point,
			"distance": initial_dist,
		})
	_emit_state_if_needed(true)
	return true


func apply_grapple_physics(
	move_input: Vector2,
	cam_basis: Basis,
	hand_source_world_pos: Vector3,
	delta: float
) -> void:
	if not is_grappling or _player == null:
		return

	_grapple_elapsed += delta
	fall_protection_timer = FALL_PROTECTION_DURATION

	# Release gracefully if destructible wall anchor was destroyed mid-flight
	if _anchor_collider != null and not is_instance_valid(_anchor_collider):
		release_grapple(true)
		return

	if _anchor_marker != null and is_instance_valid(_anchor_marker):
		anchor_point = _anchor_marker.global_position

	var player_center: Vector3 = _player.global_position + Vector3(0.0, 0.95, 0.0)
	var to_anchor: Vector3 = anchor_point - player_center
	var dist: float = to_anchor.length()

	# Arrival auto-mantle hop onto rooftops/ledges
	if dist <= DETACH_DISTANCE or _grapple_elapsed >= MAX_GRAPPLE_DURATION:
		var mantle_dir := Vector3(to_anchor.x, 0.0, to_anchor.z)
		if mantle_dir.length_squared() > 0.01:
			mantle_dir = mantle_dir.normalized()
			_player.velocity.x = lerpf(_player.velocity.x, mantle_dir.x * 6.5, 0.45)
			_player.velocity.z = lerpf(_player.velocity.z, mantle_dir.z * 6.5, 0.45)
		_player.velocity.y = maxf(_player.velocity.y, 7.2)
		release_grapple(false)
		return

	var pull_dir: Vector3 = to_anchor / dist

	# Tighten rest length smoothly (winch reel-in)
	_rest_length = maxf(1.5, _rest_length - 18.0 * delta)

	# Spring + winch acceleration toward anchor
	var stretch: float = maxf(0.0, dist - _rest_length)
	var spring_pull: float = minf(SPRING_STIFFNESS * stretch, 36.0)
	var radial_vel: float = _player.velocity.dot(pull_dir)
	var damping_term: float = -SPRING_DAMPING * radial_vel if radial_vel < 0.0 else 0.0

	var desired_vel: Vector3 = pull_dir * PULL_SPEED
	# Upward ledge-clearance assist when pulling up toward a roof
	if anchor_point.y > player_center.y + 0.4:
		desired_vel.y += 2.6

	_player.velocity = _player.velocity.move_toward(desired_vel, (PULL_ACCEL + spring_pull + damping_term) * delta)

	# Responsive A/D lateral swing arc around campus landmarks
	var cam_right := Vector3(cam_basis.x.x, 0.0, cam_basis.x.z).normalized()
	var cam_fwd := Vector3(-cam_basis.z.x, 0.0, -cam_basis.z.z).normalized()
	var steer_vec: Vector3 = (cam_right * move_input.x + cam_fwd * move_input.y * 0.45)
	if steer_vec.length_squared() > 0.001:
		var tangent := steer_vec - pull_dir * steer_vec.dot(pull_dir)
		_player.velocity += tangent * SWING_ACCEL * delta

	# Gentle reduced gravity during active reel so flight trajectory feels crisp & athletic
	_player.velocity.y -= (_GameConfig.GRAVITY * 0.24) * delta

	_update_visual_rig(hand_source_world_pos, delta)
	_emit_state_if_needed()


## Space pressed mid-grapple -> Rooftop Vault Slingshot Boost!
func release_with_vault_boost() -> void:
	if not is_grappling or _player == null:
		return
	var horiz := Vector3(_player.velocity.x, 0.0, _player.velocity.z)
	if horiz.length() > 1.0:
		horiz += horiz.normalized() * 2.2
	_player.velocity.x = horiz.x
	_player.velocity.z = horiz.z
	# Exact requirement: vy = max(vy + 8.5, 11.5) preserving horizontal momentum!
	_player.velocity.y = maxf(_player.velocity.y + 8.5, 11.5)
	var ev := _events()
	if ev != null:
		ev.emit_signal("sfx_requested", "grapple_zip", _player.global_position, 0.5, 1.15)
		ev.emit_signal("camera_shake_requested", 0.20, 0.16, _player.global_position)
		ev.emit_signal("qa_event_logged", "grapple_vault_boost", {
			"velocity": _player.velocity,
			"pos": _player.global_position,
		})
	release_grapple(false)


func release_grapple(apply_small_boost: bool = true) -> void:
	if not is_grappling:
		return
	is_grappling = false
	cooldown_timer = COOLDOWN_TIME
	fall_protection_timer = FALL_PROTECTION_DURATION

	if apply_small_boost and _player != null:
		var release_boost: float = float(_GameConfig.GRAPPLE.get("release_boost", 4.8))
		_player.velocity.y = maxf(_player.velocity.y, release_boost)

	_cleanup_anchor_marker()
	_anchor_collider = null
	if _visual_root != null:
		_visual_root.visible = false

	var ev := _events()
	if ev != null:
		ev.emit_signal("grapple_released")
		ev.emit_signal("sfx_requested", "grapple_zip", _player.global_position if _player else Vector3.ZERO, -4.0, 0.9)
	_emit_state_if_needed(true)


func force_reset() -> void:
	if is_grappling:
		release_grapple(false)
	cooldown_timer = 0.0
	fall_protection_timer = 0.0
	_emit_state_if_needed(true)


func _update_visual_rig(source_pos: Vector3, delta: float) -> void:
	if _visual_root == null or not _visual_root.visible:
		return

	_claw_root.global_position = anchor_point
	_align_claw_to_normal(anchor_normal)

	var full_dist: float = source_pos.distance_to(anchor_point)
	_rope_visual_length = lerpf(_rope_visual_length, full_dist, clampf(delta * 26.0, 0.0, 1.0))

	_rope_pivot.global_position = source_pos
	if full_dist > 0.05:
		var look_dir: Vector3 = (anchor_point - source_pos) / full_dist
		var up_ref := Vector3.UP if absf(look_dir.dot(Vector3.UP)) < 0.98 else Vector3.RIGHT
		_rope_pivot.look_at(anchor_point, up_ref)

	_rope_cyl.height = maxf(0.05, _rope_visual_length)
	_rope_mesh_inst.position = Vector3(0.0, 0.0, -_rope_visual_length * 0.5)

	if _rope_whip_timer > 0.0:
		_rope_whip_timer = maxf(0.0, _rope_whip_timer - delta)
	var whip: float = clampf(_rope_whip_timer / 0.22, 0.0, 1.0)
	if _rope_shader_mat != null:
		_rope_shader_mat.set_shader_parameter("whip_strength", whip)


func _align_claw_to_normal(nrm: Vector3) -> void:
	var n := nrm.normalized() if nrm.length_squared() > 0.001 else Vector3.UP
	var up_ref := Vector3.UP if absf(n.dot(Vector3.UP)) < 0.96 else Vector3.RIGHT
	_claw_root.look_at(_claw_root.global_position + n, up_ref)


func _cleanup_anchor_marker() -> void:
	if _anchor_marker != null and is_instance_valid(_anchor_marker):
		_anchor_marker.queue_free()
	_anchor_marker = null


func _emit_state_if_needed(force: bool = false) -> void:
	var state_str: String = "idle"
	var report_pos: Vector3 = Vector3.ZERO
	if is_grappling:
		state_str = "pulling"
		report_pos = anchor_point
	elif cooldown_timer > 0.0:
		state_str = "cooldown"
		report_pos = target_point if can_attach else Vector3.ZERO
	elif can_attach:
		state_str = "locked"
		report_pos = target_point

	var now: float = Time.get_ticks_msec() * 0.001
	if force or state_str != _last_emitted_state or (now - _last_emit_time) >= 0.05:
		_last_emitted_state = state_str
		_last_emit_time = now
		var ev := _events()
		if ev != null:
			ev.emit_signal("grapple_state_changed", state_str, report_pos, get_cooldown_ratio())

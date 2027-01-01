class_name CampusAmbience
extends Node3D
## Living Summer Campus Atmosphere:
##   1. Quality-scaled camera-following outdoor summer pollen & drifting leaf GPUParticles3D
##      (ultra=100%, high=65%, performance=25%).
##   2. Indoor sunlit chalk dust GPUParticles3D smoothly cross-fading with outdoor ambience.
##   3. Single-draw-call MultiMeshInstance3D flock of campus swallows gliding high above
##      Guo Moruo Plaza & Glasses Lake (Y = 24.0..36.0m, 14 birds ultra/high, 6 performance).

const MAX_SWALLOWS: int = 14
const PERF_SWALLOWS: int = 6

const OUTDOOR_POLLEN_MAX_AMOUNT: int = 140
const OUTDOOR_LEAF_MAX_AMOUNT: int = 36
const INDOOR_CHALK_MAX_AMOUNT: int = 72

var _campus_world: Node3D = null
var _quality_preset: String = "high"
var _quality_scale: float = 0.65
var _indoors_blend: float = 0.0
var _time_accum: float = 0.0
var _swallow_accum: float = 0.034
var _signals_bound: bool = false
var _initialized: bool = false

var _pollen_particles: GPUParticles3D = null
var _leaf_particles: GPUParticles3D = null
var _chalk_particles: GPUParticles3D = null
var _swallow_multimesh_inst: MultiMeshInstance3D = null
var _swallow_multimesh: MultiMesh = null

var _pollen_tex: ImageTexture = null
var _leaf_tex: ImageTexture = null
var _swallow_mesh: ArrayMesh = null
var _swallow_mat: StandardMaterial3D = null
var _swallow_specs: Array[Dictionary] = []


func _ready() -> void:
	name = "CampusAmbience"
	_bind_events()
	_ensure_built()
	set_quality(_quality_preset)


func _exit_tree() -> void:
	_unbind_events()
	_free_owned_nodes()


func setup(p_campus_world: Node3D) -> void:
	_campus_world = p_campus_world
	_bind_events()
	_ensure_built()
	set_quality(_quality_preset)


func set_quality(preset: String) -> void:
	var norm := preset.strip_edges().to_lower()
	if norm == "ultra":
		_quality_preset = "ultra"
		_quality_scale = 1.0
	elif norm == "performance" or norm == "low":
		_quality_preset = "performance"
		_quality_scale = 0.25
	else:
		_quality_preset = "high"
		_quality_scale = 0.65

	if is_instance_valid(_swallow_multimesh):
		_swallow_multimesh.visible_instance_count = PERF_SWALLOWS if _quality_preset == "performance" else MAX_SWALLOWS

	_apply_particle_ratios()


func update_ambience(camera_pos: Vector3, player_pos: Vector3, delta: float) -> void:
	if not _initialized:
		_ensure_built()
		set_quality(_quality_preset)
	if delta <= 0.0:
		return

	_time_accum += delta

	var is_indoors: bool = false
	if is_instance_valid(_campus_world) and _campus_world.has_method("is_point_indoors"):
		is_indoors = bool(_campus_world.call("is_point_indoors", player_pos))

	var target_blend: float = 1.0 if is_indoors else 0.0
	_indoors_blend = lerpf(_indoors_blend, target_blend, clampf(delta * 4.5, 0.0, 1.0))
	_apply_particle_ratios()

	var follow_pos := camera_pos + Vector3(0.0, 2.2, 0.0)
	if is_inside_tree():
		if is_instance_valid(_pollen_particles):
			_pollen_particles.global_position = follow_pos
		if is_instance_valid(_leaf_particles):
			_leaf_particles.global_position = follow_pos + Vector3(0.0, 2.5, 0.0)
		if is_instance_valid(_chalk_particles):
			_chalk_particles.global_position = camera_pos + Vector3(0.0, 0.6, 0.0)
	else:
		if is_instance_valid(_pollen_particles):
			_pollen_particles.position = follow_pos
		if is_instance_valid(_leaf_particles):
			_leaf_particles.position = follow_pos + Vector3(0.0, 2.5, 0.0)
		if is_instance_valid(_chalk_particles):
			_chalk_particles.position = camera_pos + Vector3(0.0, 0.6, 0.0)

	_swallow_accum += delta
	if _swallow_accum >= 0.0333:
		_swallow_accum = 0.0
		_update_swallows()


func cleanup() -> void:
	_unbind_events()
	_free_owned_nodes()
	_campus_world = null
	_swallow_specs.clear()
	_pollen_tex = null
	_leaf_tex = null
	_swallow_mesh = null
	_swallow_mat = null
	_initialized = false


func _bind_events() -> void:
	if _signals_bound or not is_inside_tree():
		return
	var ev := get_node_or_null("/root/GameEvents")
	if is_instance_valid(ev) and ev.has_signal("graphics_preset_changed"):
		if not ev.is_connected("graphics_preset_changed", _on_graphics_preset_changed):
			ev.connect("graphics_preset_changed", _on_graphics_preset_changed)
		_signals_bound = true


func _unbind_events() -> void:
	if not _signals_bound:
		return
	_signals_bound = false
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return
	var ev := tree.root.get_node_or_null("GameEvents")
	if is_instance_valid(ev) and ev.has_signal("graphics_preset_changed"):
		if ev.is_connected("graphics_preset_changed", _on_graphics_preset_changed):
			ev.disconnect("graphics_preset_changed", _on_graphics_preset_changed)


func _on_graphics_preset_changed(preset: String) -> void:
	set_quality(preset)


func _ensure_built() -> void:
	if _initialized:
		return
	_initialized = true
	_build_textures()
	_build_particle_systems()
	_build_swallow_flock()


func _free_owned_nodes() -> void:
	for node_ref in [_pollen_particles, _leaf_particles, _chalk_particles, _swallow_multimesh_inst]:
		if is_instance_valid(node_ref):
			var n := node_ref as Node
			if n.get_parent() == self:
				remove_child(n)
			n.free()
	_pollen_particles = null
	_leaf_particles = null
	_chalk_particles = null
	_swallow_multimesh_inst = null
	_swallow_multimesh = null


func _apply_particle_ratios() -> void:
	var outdoor_ratio: float = clampf(_quality_scale * (1.0 - _indoors_blend), 0.0, 1.0)
	var indoor_ratio: float = clampf(_quality_scale * _indoors_blend, 0.0, 1.0)

	if is_instance_valid(_pollen_particles):
		_pollen_particles.amount_ratio = outdoor_ratio
		_pollen_particles.emitting = outdoor_ratio > 0.02
	if is_instance_valid(_leaf_particles):
		_leaf_particles.amount_ratio = outdoor_ratio
		_leaf_particles.emitting = outdoor_ratio > 0.02
	if is_instance_valid(_chalk_particles):
		_chalk_particles.amount_ratio = indoor_ratio
		_chalk_particles.emitting = indoor_ratio > 0.02


func _build_textures() -> void:
	if _pollen_tex == null:
		var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
		for y in range(32):
			for x in range(32):
				var dx: float = (float(x) - 15.5) / 15.5
				var dy: float = (float(y) - 15.5) / 15.5
				var d: float = sqrt(dx * dx + dy * dy)
				var a: float = clampf(1.0 - d, 0.0, 1.0)
				a = a * a * a
				img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
		_pollen_tex = ImageTexture.create_from_image(img)

	if _leaf_tex == null:
		var limg := Image.create(32, 32, false, Image.FORMAT_RGBA8)
		for y in range(32):
			for x in range(32):
				var nx: float = (float(x) - 15.5) / 13.0
				var ny: float = (float(y) - 15.5) / 7.5
				var taper: float = clampf(1.0 - absf(nx) * 0.65, 0.25, 1.0)
				var d: float = sqrt(nx * nx + (ny / taper) * (ny / taper))
				var a: float = clampf((1.0 - d) * 2.2, 0.0, 1.0)
				limg.set_pixel(x, y, Color(0.95, 0.98, 0.88, a))
		_leaf_tex = ImageTexture.create_from_image(limg)


func _build_particle_systems() -> void:
	# 1. Outdoor golden summer pollen / sunlit motes
	var pollen_mat := ParticleProcessMaterial.new()
	pollen_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pollen_mat.emission_box_extents = Vector3(18.0, 7.5, 18.0)
	pollen_mat.direction = Vector3(0.85, -0.18, 0.35)
	pollen_mat.spread = 38.0
	pollen_mat.initial_velocity_min = 0.45
	pollen_mat.initial_velocity_max = 1.25
	pollen_mat.gravity = Vector3(0.18, -0.12, 0.08)
	pollen_mat.turbulence_enabled = true
	pollen_mat.turbulence_noise_strength = 0.65
	pollen_mat.turbulence_noise_scale = 2.8
	pollen_mat.scale_min = 0.55
	pollen_mat.scale_max = 1.25
	pollen_mat.color = Color(1.0, 0.92, 0.68, 0.44)

	var pollen_draw_mat := StandardMaterial3D.new()
	pollen_draw_mat.albedo_texture = _pollen_tex
	pollen_draw_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pollen_draw_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pollen_draw_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	pollen_draw_mat.vertex_color_use_as_albedo = true
	pollen_draw_mat.no_depth_test = false
	pollen_draw_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED

	var pollen_quad := QuadMesh.new()
	pollen_quad.size = Vector2(0.085, 0.085)
	pollen_quad.material = pollen_draw_mat

	_pollen_particles = GPUParticles3D.new()
	_pollen_particles.name = "SummerPollenParticles"
	_pollen_particles.amount = OUTDOOR_POLLEN_MAX_AMOUNT
	_pollen_particles.lifetime = 5.5
	_pollen_particles.preprocess = 1.5
	_pollen_particles.visibility_aabb = AABB(Vector3(-28.0, -14.0, -28.0), Vector3(56.0, 28.0, 56.0))
	_pollen_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_pollen_particles.process_material = pollen_mat
	_pollen_particles.draw_pass_1 = pollen_quad
	add_child(_pollen_particles)

	# 2. Outdoor gentle drifting summer leaves
	var leaf_mat := ParticleProcessMaterial.new()
	leaf_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	leaf_mat.emission_box_extents = Vector3(20.0, 6.0, 20.0)
	leaf_mat.direction = Vector3(0.9, -0.45, 0.4)
	leaf_mat.spread = 32.0
	leaf_mat.initial_velocity_min = 0.7
	leaf_mat.initial_velocity_max = 1.65
	leaf_mat.gravity = Vector3(0.22, -0.55, 0.12)
	leaf_mat.angular_velocity_min = -45.0
	leaf_mat.angular_velocity_max = 45.0
	leaf_mat.turbulence_enabled = true
	leaf_mat.turbulence_noise_strength = 0.9
	leaf_mat.turbulence_noise_scale = 3.2
	leaf_mat.scale_min = 0.7
	leaf_mat.scale_max = 1.3
	leaf_mat.color = Color(0.56, 0.76, 0.42, 0.82)

	var leaf_draw_mat := StandardMaterial3D.new()
	leaf_draw_mat.albedo_texture = _leaf_tex
	leaf_draw_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	leaf_draw_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	leaf_draw_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	leaf_draw_mat.vertex_color_use_as_albedo = true
	leaf_draw_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED

	var leaf_quad := QuadMesh.new()
	leaf_quad.size = Vector2(0.16, 0.16)
	leaf_quad.material = leaf_draw_mat

	_leaf_particles = GPUParticles3D.new()
	_leaf_particles.name = "DriftingLeavesParticles"
	_leaf_particles.amount = OUTDOOR_LEAF_MAX_AMOUNT
	_leaf_particles.lifetime = 6.5
	_leaf_particles.preprocess = 1.2
	_leaf_particles.visibility_aabb = AABB(Vector3(-30.0, -16.0, -30.0), Vector3(60.0, 32.0, 60.0))
	_leaf_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_leaf_particles.process_material = leaf_mat
	_leaf_particles.draw_pass_1 = leaf_quad
	add_child(_leaf_particles)

	# 3. Indoor sunlit chalk dust motes
	var chalk_mat := ParticleProcessMaterial.new()
	chalk_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	chalk_mat.emission_box_extents = Vector3(8.5, 3.2, 8.5)
	chalk_mat.direction = Vector3(0.0, -0.2, 0.0)
	chalk_mat.spread = 180.0
	chalk_mat.initial_velocity_min = 0.08
	chalk_mat.initial_velocity_max = 0.28
	chalk_mat.gravity = Vector3(0.0, -0.04, 0.0)
	chalk_mat.turbulence_enabled = true
	chalk_mat.turbulence_noise_strength = 0.25
	chalk_mat.turbulence_noise_scale = 2.0
	chalk_mat.scale_min = 0.45
	chalk_mat.scale_max = 1.0
	chalk_mat.color = Color(0.98, 0.96, 0.90, 0.34)

	var chalk_draw_mat := StandardMaterial3D.new()
	chalk_draw_mat.albedo_texture = _pollen_tex
	chalk_draw_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	chalk_draw_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	chalk_draw_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	chalk_draw_mat.vertex_color_use_as_albedo = true
	chalk_draw_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED

	var chalk_quad := QuadMesh.new()
	chalk_quad.size = Vector2(0.065, 0.065)
	chalk_quad.material = chalk_draw_mat

	_chalk_particles = GPUParticles3D.new()
	_chalk_particles.name = "IndoorChalkDustParticles"
	_chalk_particles.amount = INDOOR_CHALK_MAX_AMOUNT
	_chalk_particles.lifetime = 5.0
	_chalk_particles.preprocess = 1.0
	_chalk_particles.visibility_aabb = AABB(Vector3(-14.0, -8.0, -14.0), Vector3(28.0, 16.0, 28.0))
	_chalk_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_chalk_particles.process_material = chalk_mat
	_chalk_particles.draw_pass_1 = chalk_quad
	_chalk_particles.emitting = false
	_chalk_particles.amount_ratio = 0.0
	add_child(_chalk_particles)


func _build_swallow_flock() -> void:
	_swallow_mesh = _create_swallow_mesh()
	_swallow_mat = StandardMaterial3D.new()
	_swallow_mat.vertex_color_use_as_albedo = true
	_swallow_mat.roughness = 0.55
	_swallow_mat.metallic = 0.08
	_swallow_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	_swallow_multimesh = MultiMesh.new()
	_swallow_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_swallow_multimesh.use_colors = false
	_swallow_multimesh.mesh = _swallow_mesh
	_swallow_multimesh.instance_count = MAX_SWALLOWS
	_swallow_multimesh.visible_instance_count = PERF_SWALLOWS if _quality_preset == "performance" else MAX_SWALLOWS

	_swallow_multimesh_inst = MultiMeshInstance3D.new()
	_swallow_multimesh_inst.name = "CampusSwallowFlock"
	_swallow_multimesh_inst.multimesh = _swallow_multimesh
	_swallow_multimesh_inst.material_override = _swallow_mat
	_swallow_multimesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_swallow_multimesh_inst)

	_swallow_specs.clear()
	# 8 swallows gliding over Guo Moruo Plaza (center ~(0, 34)) + 6 over Glasses Lake (center ~(0, -148))
	for i in range(MAX_SWALLOWS):
		var over_lake: bool = (i >= 8)
		var local_idx: int = i - 8 if over_lake else i
		var center := Vector3(0.0, 29.0, -148.0) if over_lake else Vector3(0.0, 28.5, 34.0)
		var rx: float = (18.0 + float(local_idx % 3) * 7.5) if over_lake else (22.0 + float(local_idx % 4) * 6.5)
		var rz: float = (22.0 + float(local_idx % 2) * 10.0) if over_lake else (26.0 + float(local_idx % 3) * 8.0)
		var base_y: float = 24.5 + float(i % 5) * 2.4
		var speed: float = 0.24 + float(i % 4) * 0.05
		var dir_sign: float = 1.0 if (i % 2 == 0) else -1.0
		var phase: float = float(i) * 1.37
		var scale_f: float = 0.92 + float(i % 3) * 0.14
		_swallow_specs.append({
			"center": Vector3(center.x, base_y, center.z),
			"rx": rx,
			"rz": rz,
			"speed": speed * dir_sign,
			"phase": phase,
			"bob_amp": 1.1 + float(i % 3) * 0.45,
			"scale": scale_f,
		})

	_update_swallows()


func _create_swallow_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var body_col := Color(0.11, 0.16, 0.24, 1.0)
	var wing_col := Color(0.14, 0.20, 0.30, 1.0)
	var belly_col := Color(0.86, 0.84, 0.78, 1.0)

	# Forward is -Z, wings span along X
	var nose := Vector3(0.0, 0.02, -0.30)
	var mid_top := Vector3(0.0, 0.06, 0.0)
	var mid_bot := Vector3(0.0, -0.05, 0.0)
	var tail_root := Vector3(0.0, 0.01, 0.22)
	var tail_l := Vector3(-0.13, 0.02, 0.44)
	var tail_r := Vector3(0.13, 0.02, 0.44)

	var w_l_root_f := Vector3(-0.05, 0.03, -0.08)
	var w_l_root_b := Vector3(-0.04, 0.02, 0.10)
	var w_l_elbow := Vector3(-0.28, 0.08, -0.04)
	var w_l_tip := Vector3(-0.58, 0.05, 0.16)

	var w_r_root_f := Vector3(0.05, 0.03, -0.08)
	var w_r_root_b := Vector3(0.04, 0.02, 0.10)
	var w_r_elbow := Vector3(0.28, 0.08, -0.04)
	var w_r_tip := Vector3(0.58, 0.05, 0.16)

	# Fuselage
	_push_tri(st, nose, mid_top, w_l_root_f, body_col)
	_push_tri(st, nose, w_r_root_f, mid_top, body_col)
	_push_tri(st, nose, w_l_root_f, mid_bot, belly_col)
	_push_tri(st, nose, mid_bot, w_r_root_f, belly_col)
	_push_tri(st, mid_top, tail_root, w_l_root_b, body_col)
	_push_tri(st, mid_top, w_r_root_b, tail_root, body_col)
	_push_tri(st, mid_bot, w_l_root_b, tail_root, belly_col)
	_push_tri(st, mid_bot, tail_root, w_r_root_b, belly_col)

	# Forked swallow tail
	_push_tri(st, tail_root, tail_l, Vector3(0.0, 0.015, 0.30), body_col)
	_push_tri(st, tail_root, Vector3(0.0, 0.015, 0.30), tail_r, body_col)

	# Swept crescent left wing
	_push_tri(st, w_l_root_f, w_l_elbow, w_l_root_b, wing_col)
	_push_tri(st, w_l_elbow, w_l_tip, w_l_root_b, wing_col)

	# Swept crescent right wing
	_push_tri(st, w_r_root_f, w_r_root_b, w_r_elbow, wing_col)
	_push_tri(st, w_r_elbow, w_r_root_b, w_r_tip, wing_col)

	st.generate_normals()
	return st.commit()


func _push_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	st.set_color(col)
	st.add_vertex(a)
	st.set_color(col)
	st.add_vertex(b)
	st.set_color(col)
	st.add_vertex(c)


func _update_swallows() -> void:
	if not is_instance_valid(_swallow_multimesh):
		return
	var count: int = mini(_swallow_multimesh.visible_instance_count, _swallow_specs.size())
	for i in range(count):
		var sp := _swallow_specs[i]
		var center: Vector3 = sp["center"] as Vector3
		var rx: float = float(sp["rx"])
		var rz: float = float(sp["rz"])
		var speed: float = float(sp["speed"])
		var phase: float = float(sp["phase"])
		var bob_amp: float = float(sp["bob_amp"])
		var sc: float = float(sp["scale"])

		var ang: float = phase + _time_accum * speed
		# Subtle figure-8 / thermal glide modulation
		var x: float = center.x + cos(ang) * rx + sin(ang * 2.0) * 2.5
		var z: float = center.z + sin(ang) * rz
		var y: float = clampf(center.y + sin(_time_accum * 0.65 + phase) * bob_amp, 24.0, 36.0)
		var pos := Vector3(x, y, z)

		var dx: float = -sin(ang) * rx * speed + 2.0 * cos(ang * 2.0) * 2.5 * speed
		var dz: float = cos(ang) * rz * speed
		var dy: float = cos(_time_accum * 0.65 + phase) * bob_amp * 0.65
		var vel := Vector3(dx, dy, dz)
		if vel.length_squared() < 0.001:
			vel = Vector3(0.0, 0.0, -1.0)
		var fwd: Vector3 = vel.normalized()

		# Bank inward into turn
		var bank_sign: float = -1.0 if speed >= 0.0 else 1.0
		var wing_flap: float = sin(_time_accum * 5.2 + phase * 2.0) * 0.08
		var up_vec: Vector3 = (Vector3.UP + fwd.cross(Vector3.UP).normalized() * (0.28 * bank_sign + wing_flap)).normalized()
		var right_vec: Vector3 = fwd.cross(up_vec).normalized()
		var ortho_up: Vector3 = right_vec.cross(fwd).normalized()

		var basis := Basis(right_vec, ortho_up, -fwd).scaled(Vector3.ONE * sc)
		_swallow_multimesh.set_instance_transform(i, Transform3D(basis, pos))

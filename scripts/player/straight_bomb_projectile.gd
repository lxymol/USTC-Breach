class_name StraightBombProjectile
extends Node3D
## Zero-drop straight-line Demolition Bomb warhead shared by Player (Q Skill) and AI Bots.
## Uses swept PhysicsRayQueryParameters3D every physics tick so it never tunnels through thin masonry.

const _GameConfig := preload("res://scripts/core/game_config.gd")

var speed: float = float(_GameConfig.BOMB_SKILL.get("speed", 38.0))
var gravity: float = float(_GameConfig.BOMB_SKILL.get("gravity", 0.0)) # Strictly 0.0 = straight line!
var max_lifetime: float = 3.0
var blast_radius: float = float(_GameConfig.BOMB_SKILL.get("blast_radius", 7.2))
var structural_damage: float = float(_GameConfig.BOMB_SKILL.get("structural_damage", 260.0))
var player_damage_max: float = float(_GameConfig.BOMB_SKILL.get("player_damage_max", 135.0))
var impulse_strength: float = float(_GameConfig.BOMB_SKILL.get("impulse_strength", 24.0))
var self_damage_mult: float = float(_GameConfig.BOMB_SKILL.get("self_damage_mult", 0.45))

var direction: Vector3 = Vector3.FORWARD
var velocity: Vector3 = Vector3.ZERO
var owner_id: String = "player"
var owner_name: String = "科大战士"
var team: String = "blue"
var owner_node: Node3D = null
var exclude_rids: Array[RID] = []

var _elapsed: float = 0.0
var _detonated: bool = false
var _warhead_pivot: Node3D = null
var _thruster_light: OmniLight3D = null
var _trail_particles: GPUParticles3D = null


## Public static spawner usable by BOTH Player SkillManager and AI BotManager/BotAgent.
static func spawn_straight_bomb(
	world_parent: Node,
	origin: Vector3,
	dir: Vector3,
	p_owner_id: String,
	p_owner_name: String,
	p_team: String = "blue",
	p_exclude_rids: Array = [],
	p_owner_node: Node3D = null
) -> Node3D:
	if world_parent == null:
		return null
	var proj_script := load("res://scripts/player/straight_bomb_projectile.gd") as GDScript
	if proj_script == null:
		return null
	var proj: Node3D = proj_script.new() as Node3D
	proj.name = "StraightBomb_%s_%d" % [p_owner_id, Time.get_ticks_msec()]
	proj.set("owner_id", p_owner_id)
	proj.set("owner_name", p_owner_name)
	proj.set("team", p_team)
	proj.set("owner_node", p_owner_node)
	var clean_dir: Vector3 = dir.normalized() if dir.length_squared() > 0.0001 else Vector3.FORWARD
	proj.set("direction", clean_dir)
	var rids: Array[RID] = []
	for r in p_exclude_rids:
		if r is RID:
			rids.append(r)
	proj.set("exclude_rids", rids)

	world_parent.add_child(proj)
	proj.global_position = origin
	proj.call("_orient_along", clean_dir)
	proj.set("velocity", clean_dir * float(proj.get("speed")))
	return proj


func _events() -> Node:
	return get_node_or_null("/root/GameEvents")


func _assets() -> Node:
	return get_node_or_null("/root/AssetLibrary")


func _ready() -> void:
	if owner_node == null and get_tree() != null:
		for actor in get_tree().get_nodes_in_group("combatants"):
			if actor is Node3D and str(actor.get("actor_id")) == owner_id:
				owner_node = actor as Node3D
				break
	if velocity.length_squared() < 0.001:
		velocity = direction.normalized() * speed
	_build_visuals()


func _build_visuals() -> void:
	_warhead_pivot = Node3D.new()
	_warhead_pivot.name = "WarheadPivot"
	add_child(_warhead_pivot)

	# Real 3D demolition charge warhead GLB scaled cleanly & nose-aligned along -Z
	var assets := _assets()
	var warhead: Node3D = null
	if assets != null and assets.has_method("instantiate_scene"):
		warhead = assets.call(
			"instantiate_scene",
			str(_GameConfig.BOMB_SKILL.get("projectile_scene_key", "weapon_bomb"))
		) as Node3D
	if warhead != null:
		warhead.scale = Vector3.ONE * 0.28
		warhead.rotation.y = PI
		warhead.position = Vector3(0.0, -0.09, 0.0)
		_warhead_pivot.add_child(warhead)
	else:
		var fallback := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.045
		cyl.bottom_radius = 0.085
		cyl.height = 0.34
		fallback.mesh = cyl
		fallback.rotation.x = PI * 0.5
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.24, 0.26, 0.29)
		mat.metallic = 0.7
		mat.roughness = 0.35
		fallback.material_override = mat
		_warhead_pivot.add_child(fallback)

	# Glowing amber/red rocket thruster cone at tail (+Z in local -Z forward frame)
	var cone_mi := MeshInstance3D.new()
	var cone_mesh := CylinderMesh.new()
	cone_mesh.top_radius = 0.075
	cone_mesh.bottom_radius = 0.012
	cone_mesh.height = 0.42
	cone_mesh.radial_segments = 12
	cone_mi.mesh = cone_mesh
	cone_mi.rotation.x = -PI * 0.5
	cone_mi.position = Vector3(0.0, 0.0, 0.34)
	cone_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var cone_mat := StandardMaterial3D.new()
	cone_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cone_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cone_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	cone_mat.albedo_color = Color(1.0, 0.58, 0.18, 0.92)
	cone_mat.emission_enabled = true
	cone_mat.emission = Color(1.0, 0.42, 0.10)
	cone_mat.emission_energy_multiplier = 4.2
	cone_mi.material_override = cone_mat
	add_child(cone_mi)

	# Dynamic warm OmniLight3D illuminating walls/corridors as the straight-line bomb streaks past
	_thruster_light = OmniLight3D.new()
	_thruster_light.light_color = Color(1.0, 0.55, 0.18)
	_thruster_light.light_energy = 4.2
	_thruster_light.omni_range = 8.5
	_thruster_light.shadow_enabled = false
	_thruster_light.position = Vector3(0.0, 0.0, 0.24)
	add_child(_thruster_light)

	# High-speed amber spark & smoke trail
	_trail_particles = GPUParticles3D.new()
	_trail_particles.amount = 36
	_trail_particles.lifetime = 0.32
	_trail_particles.local_coords = false
	_trail_particles.position = Vector3(0.0, 0.0, 0.26)
	var pmat := ParticleProcessMaterial.new()
	pmat.direction = Vector3(0.0, 0.0, 1.0)
	pmat.spread = 18.0
	pmat.initial_velocity_min = 3.0
	pmat.initial_velocity_max = 7.5
	pmat.gravity = Vector3(0.0, -3.5, 0.0)
	pmat.scale_min = 0.035
	pmat.scale_max = 0.095
	pmat.color = Color(1.0, 0.62, 0.22, 0.95)
	_trail_particles.process_material = pmat

	var spark_sphere := SphereMesh.new()
	spark_sphere.radius = 0.5
	spark_sphere.height = 1.0
	spark_sphere.radial_segments = 6
	spark_sphere.rings = 4
	var spark_mat := StandardMaterial3D.new()
	spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spark_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	spark_mat.albedo_color = Color(1.0, 0.7, 0.25)
	spark_mat.emission_enabled = true
	spark_mat.emission = Color(1.0, 0.5, 0.14)
	spark_mat.emission_energy_multiplier = 3.5
	spark_sphere.material = spark_mat
	_trail_particles.draw_pass_1 = spark_sphere
	add_child(_trail_particles)


func _orient_along(dir: Vector3) -> void:
	if dir.length_squared() < 0.0001:
		return
	var up_ref := Vector3.UP
	if absf(dir.normalized().dot(Vector3.UP)) > 0.98:
		up_ref = Vector3.RIGHT
	look_at(global_position + dir.normalized(), up_ref)


func _physics_process(delta: float) -> void:
	if _detonated:
		return

	_elapsed += delta
	if _warhead_pivot != null:
		_warhead_pivot.rotation.z += delta * 10.5
	if _thruster_light != null:
		_thruster_light.light_energy = 3.8 + sin(_elapsed * 48.0) * 0.75

	# Pure straight-line flight: gravity stays 0.0!
	if absf(gravity) > 0.0001:
		velocity.y -= gravity * delta

	var step: Vector3 = velocity * delta
	var cur_pos: Vector3 = global_position
	var next_pos: Vector3 = cur_pos + step

	# Swept collision raycast prevents tunneling through thin destructible bricks/glass
	var space_state := get_world_3d().direct_space_state
	var hit_mask: int = (
		_GameConfig.LAYER_WORLD
		| _GameConfig.LAYER_DESTRUCTIBLE
		| _GameConfig.LAYER_DEBRIS
		| _GameConfig.LAYER_PLAYER
		| _GameConfig.LAYER_BOT
		| _GameConfig.LAYER_BOT_HEAD
	)
	var query := PhysicsRayQueryParameters3D.create(cur_pos, next_pos, hit_mask)
	query.collide_with_bodies = true
	query.collide_with_areas = true
	if not exclude_rids.is_empty():
		query.exclude = exclude_rids

	var hit: Dictionary = space_state.intersect_ray(query)
	if not hit.is_empty():
		var hit_pos: Vector3 = hit.get("position", next_pos)
		var hit_normal: Vector3 = hit.get("normal", -direction)
		global_position = hit_pos + hit_normal * 0.06
		detonate(hit_pos, hit_normal)
		return

	global_position = next_pos

	if _elapsed >= max_lifetime:
		detonate(global_position, Vector3.UP)


func detonate(det_pos: Vector3, det_normal: Vector3 = Vector3.UP) -> void:
	if _detonated:
		return
	_detonated = true

	var nrm: Vector3 = det_normal.normalized() if det_normal.length_squared() > 0.001 else Vector3.UP

	# Emit global signals for VFXManager, DestructionSystem, AudioManager & CameraShake
	var ev := _events()
	if ev != null:
		ev.emit_signal("bomb_detonated", det_pos, nrm, blast_radius, owner_node)
		ev.emit_signal(
			"explosion_requested",
			det_pos,
			blast_radius,
			structural_damage,
			impulse_strength,
			owner_node,
			"demolition_bomb"
		)
		ev.emit_signal("camera_shake_requested", 1.0, 0.52, det_pos)
		ev.emit_signal("sfx_requested", "explosion", det_pos, 4.0, randf_range(0.92, 1.06))
		ev.emit_signal("qa_event_logged", "bomb_detonated", {
			"pos": det_pos,
			"owner_id": owner_id,
			"radius": blast_radius,
		})

	_apply_entity_blast_damage(det_pos)

	# Hide warhead immediately and allow spark trail to fade cleanly
	if _warhead_pivot != null:
		_warhead_pivot.visible = false
	if _thruster_light != null:
		_thruster_light.visible = false
	for child in get_children():
		if child is MeshInstance3D:
			(child as MeshInstance3D).visible = false
	if _trail_particles != null:
		_trail_particles.emitting = false
		var timer := get_tree().create_timer(0.36)
		timer.timeout.connect(queue_free)
	else:
		queue_free()


func _apply_entity_blast_damage(det_pos: Vector3) -> void:
	if get_tree() == null:
		return
	var ev := _events()
	var space_state := get_world_3d().direct_space_state
	var combatants := get_tree().get_nodes_in_group("combatants")
	for node in combatants:
		if not (node is Node3D):
			continue
		var actor := node as Node3D
		if actor.has_method("is_alive") and not bool(actor.call("is_alive")):
			continue
		if not actor.has_method("take_damage"):
			continue

		var target_center: Vector3 = actor.global_position + Vector3(0.0, 0.92, 0.0)
		var to_target: Vector3 = target_center - det_pos
		var dist: float = to_target.length()
		if dist > blast_radius:
			continue

		var target_id: String = str(actor.get("actor_id"))
		var target_team: String = str(actor.get("team"))
		var is_self: bool = (target_id == owner_id)

		# Skip friendly fire in team modes (allow self-damage with cap; allow all in FFA)
		if not is_self and _is_friendly_team(team, target_team):
			continue

		var falloff: float = clampf(1.0 - (dist / blast_radius) * 0.80, 0.20, 1.0)

		# Light cover attenuation if solid world slab completely blocks direct line
		if dist > 1.2 and space_state != null:
			var cover_q := PhysicsRayQueryParameters3D.create(
				det_pos + Vector3(0.0, 0.15, 0.0),
				target_center,
				_GameConfig.LAYER_WORLD
			)
			var cover_hit := space_state.intersect_ray(cover_q)
			if not cover_hit.is_empty():
				falloff *= 0.55

		var final_dmg: float = player_damage_max * falloff
		if is_self:
			final_dmg = minf(final_dmg * self_damage_mult, 48.0)

		var knock_dir: Vector3 = (to_target.normalized() if dist > 0.05 else Vector3.UP)
		knock_dir = (knock_dir + Vector3(0.0, 0.42, 0.0)).normalized()
		var knock_impulse: Vector3 = knock_dir * (11.5 * falloff)

		var was_alive: bool = true
		if actor.has_method("is_alive"):
			was_alive = bool(actor.call("is_alive"))

		actor.call(
			"take_damage",
			final_dmg,
			"demolition_bomb",
			owner_id,
			owner_name,
			target_center,
			knock_impulse,
			false
		)

		if owner_id == "player" and not is_self and ev != null:
			var killed: bool = was_alive and actor.has_method("is_alive") and not bool(actor.call("is_alive"))
			ev.emit_signal("hit_marker_triggered", false, killed, final_dmg)
			ev.emit_signal("sfx_requested", "kill_confirm" if killed else "hitmarker", Vector3.ZERO, -3.5, 1.0)


func _is_friendly_team(team_a: String, team_b: String) -> bool:
	var a := team_a.to_lower()
	var b := team_b.to_lower()
	if a == "" or b == "" or a == "ffa" or b == "ffa":
		return false
	return a == b

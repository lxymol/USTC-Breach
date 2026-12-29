class_name StraightBombProjectile
extends Node3D
## Zero-drop straight-line Demolition Bomb warhead shared by Player (Q Skill) and AI Bots.
## Uses swept PhysicsRayQueryParameters3D every physics tick so it never tunnels through thin masonry.
## Hardened for 60s+ intense combat stability: shared cached GPU materials/meshes, strict concurrent
## cap (MAX_CONCURRENT_BOMBS = 10), zero SceneTreeTimer closures, and full is_instance_valid guards.

const _GameConfig := preload("res://scripts/core/game_config.gd")
const MAX_CONCURRENT_BOMBS: int = 10

# Shared cached visual resources (eliminates Vulkan shader/material/mesh churn during 7-bot combat!)
static var _active_bombs: Array = []
static var _shared_cone_mesh: CylinderMesh = null
static var _shared_cone_mat: StandardMaterial3D = null
static var _shared_fallback_mesh: CylinderMesh = null
static var _shared_fallback_mat: StandardMaterial3D = null
static var _shared_trail_pmat: ParticleProcessMaterial = null
static var _shared_spark_mesh: SphereMesh = null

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
var _post_detonate_timer: float = -1.0
var _warhead_pivot: Node3D = null
var _thruster_cone: MeshInstance3D = null
var _thruster_light: OmniLight3D = null
var _trail_particles: GPUParticles3D = null


static func _prune_active_bombs() -> void:
	var kept: Array = []
	for b in _active_bombs:
		if is_instance_valid(b) and b is Node and not (b as Node).is_queued_for_deletion():
			kept.append(b)
	_active_bombs = kept


static func _ensure_shared_visuals() -> void:
	if _shared_cone_mesh == null:
		_shared_cone_mesh = CylinderMesh.new()
		_shared_cone_mesh.top_radius = 0.075
		_shared_cone_mesh.bottom_radius = 0.012
		_shared_cone_mesh.height = 0.42
		_shared_cone_mesh.radial_segments = 10
	if _shared_cone_mat == null:
		_shared_cone_mat = StandardMaterial3D.new()
		_shared_cone_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_shared_cone_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_shared_cone_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_shared_cone_mat.albedo_color = Color(1.0, 0.58, 0.18, 0.92)
		_shared_cone_mat.emission_enabled = true
		_shared_cone_mat.emission = Color(1.0, 0.42, 0.10)
		_shared_cone_mat.emission_energy_multiplier = 4.2
	if _shared_fallback_mesh == null:
		_shared_fallback_mesh = CylinderMesh.new()
		_shared_fallback_mesh.top_radius = 0.045
		_shared_fallback_mesh.bottom_radius = 0.085
		_shared_fallback_mesh.height = 0.34
	if _shared_fallback_mat == null:
		_shared_fallback_mat = StandardMaterial3D.new()
		_shared_fallback_mat.albedo_color = Color(0.24, 0.26, 0.29)
		_shared_fallback_mat.metallic = 0.7
		_shared_fallback_mat.roughness = 0.35
	if _shared_trail_pmat == null:
		_shared_trail_pmat = ParticleProcessMaterial.new()
		_shared_trail_pmat.direction = Vector3(0.0, 0.0, 1.0)
		_shared_trail_pmat.spread = 18.0
		_shared_trail_pmat.initial_velocity_min = 3.0
		_shared_trail_pmat.initial_velocity_max = 7.5
		_shared_trail_pmat.gravity = Vector3(0.0, -3.5, 0.0)
		_shared_trail_pmat.scale_min = 0.035
		_shared_trail_pmat.scale_max = 0.090
		_shared_trail_pmat.color = Color(1.0, 0.62, 0.22, 0.95)
	if _shared_spark_mesh == null:
		_shared_spark_mesh = SphereMesh.new()
		_shared_spark_mesh.radius = 0.5
		_shared_spark_mesh.height = 1.0
		_shared_spark_mesh.radial_segments = 6
		_shared_spark_mesh.rings = 4
		var spark_mat := StandardMaterial3D.new()
		spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		spark_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		spark_mat.albedo_color = Color(1.0, 0.7, 0.25)
		spark_mat.emission_enabled = true
		spark_mat.emission = Color(1.0, 0.5, 0.14)
		spark_mat.emission_energy_multiplier = 3.5
		_shared_spark_mesh.material = spark_mat


## Public static spawner usable by BOTH Player SkillManager and AI BotManager/BotAgent.
static func spawn_straight_bomb(
	world_parent: Variant,
	origin: Vector3,
	dir: Vector3,
	p_owner_id: String,
	p_owner_name: String,
	p_team: String = "blue",
	p_exclude_rids: Array = [],
	p_owner_node: Variant = null
) -> Node3D:
	if not is_instance_valid(world_parent) or not (world_parent is Node):
		return null
	var parent_node := world_parent as Node

	_prune_active_bombs()
	while _active_bombs.size() >= MAX_CONCURRENT_BOMBS:
		var raw_oldest: Variant = _active_bombs.pop_front()
		if is_instance_valid(raw_oldest) and raw_oldest is Node:
			var oldest := raw_oldest as Node
			if not oldest.is_queued_for_deletion():
				oldest.queue_free()

	var proj_script := load("res://scripts/player/straight_bomb_projectile.gd") as GDScript
	if proj_script == null:
		return null
	var proj: Node3D = proj_script.new() as Node3D
	proj.name = "StraightBomb_%s_%d" % [p_owner_id, Time.get_ticks_msec()]
	proj.set("owner_id", p_owner_id)
	proj.set("owner_name", p_owner_name)
	proj.set("team", p_team)
	var valid_owner: Node3D = (p_owner_node as Node3D) if (is_instance_valid(p_owner_node) and p_owner_node is Node3D) else null
	proj.set("owner_node", valid_owner)
	var clean_dir: Vector3 = dir.normalized() if dir.length_squared() > 0.0001 else Vector3.FORWARD
	proj.set("direction", clean_dir)
	var rids: Array[RID] = []
	for r in p_exclude_rids:
		if r is RID and (r as RID).is_valid():
			rids.append(r)
	proj.set("exclude_rids", rids)

	parent_node.add_child(proj)
	proj.global_position = origin
	proj.call("_orient_along", clean_dir)
	proj.set("velocity", clean_dir * float(proj.get("speed")))
	_active_bombs.append(proj)
	return proj


func _events() -> Node:
	return get_node_or_null("/root/GameEvents")


func _assets() -> Node:
	return get_node_or_null("/root/AssetLibrary")


func _ready() -> void:
	if (not is_instance_valid(owner_node)) and get_tree() != null:
		owner_node = null
		for actor in get_tree().get_nodes_in_group("combatants"):
			if is_instance_valid(actor) and actor is Node3D and str(actor.get("actor_id")) == owner_id:
				owner_node = actor as Node3D
				break
	if velocity.length_squared() < 0.001:
		velocity = direction.normalized() * speed
	_build_visuals()


func _exit_tree() -> void:
	_active_bombs.erase(self)


func _build_visuals() -> void:
	_ensure_shared_visuals()

	_warhead_pivot = Node3D.new()
	_warhead_pivot.name = "WarheadPivot"
	add_child(_warhead_pivot)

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
		fallback.mesh = _shared_fallback_mesh
		fallback.rotation.x = PI * 0.5
		fallback.material_override = _shared_fallback_mat
		_warhead_pivot.add_child(fallback)

	_thruster_cone = MeshInstance3D.new()
	_thruster_cone.mesh = _shared_cone_mesh
	_thruster_cone.rotation.x = -PI * 0.5
	_thruster_cone.position = Vector3(0.0, 0.0, 0.34)
	_thruster_cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_thruster_cone.material_override = _shared_cone_mat
	add_child(_thruster_cone)

	# Keep dynamic lights bounded: only player rockets or first 3 concurrent rockets spawn an OmniLight3D!
	if owner_id == "player" or _active_bombs.size() <= 3:
		_thruster_light = OmniLight3D.new()
		_thruster_light.light_color = Color(1.0, 0.55, 0.18)
		_thruster_light.light_energy = 4.0
		_thruster_light.omni_range = 8.0
		_thruster_light.shadow_enabled = false
		_thruster_light.position = Vector3(0.0, 0.0, 0.24)
		add_child(_thruster_light)

	_trail_particles = GPUParticles3D.new()
	_trail_particles.amount = 24
	_trail_particles.lifetime = 0.26
	_trail_particles.local_coords = false
	_trail_particles.position = Vector3(0.0, 0.0, 0.26)
	_trail_particles.process_material = _shared_trail_pmat
	_trail_particles.draw_pass_1 = _shared_spark_mesh
	add_child(_trail_particles)


func _orient_along(dir: Vector3) -> void:
	if dir.length_squared() < 0.0001 or not is_inside_tree():
		return
	var up_ref := Vector3.UP
	if absf(dir.normalized().dot(Vector3.UP)) > 0.98:
		up_ref = Vector3.RIGHT
	look_at(global_position + dir.normalized(), up_ref)


func _physics_process(delta: float) -> void:
	if not is_inside_tree():
		return

	# Clean post-detonation trail fade without SceneTreeTimer closure leaks!
	if _detonated:
		if _post_detonate_timer > 0.0:
			_post_detonate_timer -= delta
			if _post_detonate_timer <= 0.0:
				queue_free()
		return

	_elapsed += delta
	if _warhead_pivot != null and is_instance_valid(_warhead_pivot):
		_warhead_pivot.rotation.z += delta * 10.5
	if _thruster_light != null and is_instance_valid(_thruster_light):
		_thruster_light.light_energy = 3.6 + sin(_elapsed * 48.0) * 0.65

	# Pure straight-line flight: gravity stays 0.0!
	if absf(gravity) > 0.0001:
		velocity.y -= gravity * delta

	var step: Vector3 = velocity * delta
	var cur_pos: Vector3 = global_position
	var next_pos: Vector3 = cur_pos + step

	var world3d := get_world_3d()
	if world3d == null or world3d.direct_space_state == null:
		global_position = next_pos
		if _elapsed >= max_lifetime:
			queue_free()
		return

	var space_state := world3d.direct_space_state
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
	var safe_owner: Node3D = owner_node if is_instance_valid(owner_node) else null

	var ev := _events()
	if ev != null:
		ev.emit_signal("bomb_detonated", det_pos, nrm, blast_radius, safe_owner)
		ev.emit_signal(
			"explosion_requested",
			det_pos,
			blast_radius,
			structural_damage,
			impulse_strength,
			safe_owner,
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

	# Immediately free heavy warhead mesh & OmniLight3D so lights never linger!
	if _warhead_pivot != null and is_instance_valid(_warhead_pivot):
		_warhead_pivot.queue_free()
		_warhead_pivot = null
	if _thruster_cone != null and is_instance_valid(_thruster_cone):
		_thruster_cone.queue_free()
		_thruster_cone = null
	if _thruster_light != null and is_instance_valid(_thruster_light):
		_thruster_light.queue_free()
		_thruster_light = null

	if _trail_particles != null and is_instance_valid(_trail_particles):
		_trail_particles.emitting = false
		_post_detonate_timer = 0.28
	else:
		queue_free()


func _apply_entity_blast_damage(det_pos: Vector3) -> void:
	if get_tree() == null or not is_inside_tree():
		return
	var ev := _events()
	var world3d := get_world_3d()
	var space_state: PhysicsDirectSpaceState3D = world3d.direct_space_state if world3d != null else null
	var combatants := get_tree().get_nodes_in_group("combatants")
	for node in combatants:
		if not is_instance_valid(node) or not (node is Node3D):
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

		if not is_self and _is_friendly_team(team, target_team):
			continue

		var falloff: float = clampf(1.0 - (dist / blast_radius) * 0.80, 0.20, 1.0)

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

		if owner_id == "player" and not is_self and ev != null and is_instance_valid(actor):
			var killed: bool = was_alive and actor.has_method("is_alive") and not bool(actor.call("is_alive"))
			ev.emit_signal("hit_marker_triggered", false, killed, final_dmg)
			ev.emit_signal("sfx_requested", "kill_confirm" if killed else "hitmarker", Vector3.ZERO, -3.5, 1.0)


func _is_friendly_team(team_a: String, team_b: String) -> bool:
	var a := team_a.to_lower()
	var b := team_b.to_lower()
	if a == "" or b == "" or a == "ffa" or b == "ffa":
		return false
	return a == b

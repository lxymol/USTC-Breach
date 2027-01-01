class_name StraightBombProjectile
extends Node3D
## Zero-drop straight-line Arcane Energy Orb shared by Player (Q Magic Skill) and AI Bots.
## Pure straight-line flight (40 m/s, gravity = 0.0) with swept anti-tunneling raycast collision.
## Visuals: Glowing quantum-cyan / golden-amber swirling plasma core, dual counter-rotating
## translucent arcane rune rings, and shimmering magic spark trail — ZERO metal bomb or bazooka!
## Hardened for 60s+ Release stability: shared cached GPU materials/meshes, MAX_CONCURRENT_BOMBS = 10,
## zero SceneTreeTimer closures, and full Release-safe is_instance_valid-before-is guards.

const _GameConfig := preload("res://scripts/core/game_config.gd")
const MAX_CONCURRENT_BOMBS: int = 10

# Shared cached arcane visual resources (zero per-cast shader/material/mesh churn!)
static var _active_bombs: Array = []
static var _shared_core_mesh: SphereMesh = null
static var _shared_core_mat: ShaderMaterial = null
static var _shared_halo_mesh: SphereMesh = null
static var _shared_halo_mat: StandardMaterial3D = null
static var _shared_rune_quad: QuadMesh = null
static var _shared_rune_mat_outer: ShaderMaterial = null
static var _shared_rune_mat_inner: ShaderMaterial = null
static var _shared_wake_mesh: CylinderMesh = null
static var _shared_wake_mat: ShaderMaterial = null
static var _shared_trail_pmat: ParticleProcessMaterial = null
static var _shared_spark_mesh: SphereMesh = null

var speed: float = 40.0
var gravity: float = 0.0 # Strictly 0.0 = straight-line arcane energy orb!
var max_lifetime: float = 3.0
var blast_radius: float = 3.8 # Toned-down surgical breach radius (read dynamically from GameConfig!)
var structural_damage: float = 135.0
var player_damage_max: float = 85.0
var impulse_strength: float = 16.0
var self_damage_mult: float = 0.45

var direction: Vector3 = Vector3.FORWARD
var velocity: Vector3 = Vector3.ZERO
var owner_id: String = "player"
var owner_name: String = "科大战士"
var team: String = "blue"
var owner_node: Node3D = null
var exclude_rids: Array[RID] = []
var orb_seed: int = 0
var is_cosmetic_only: bool = false

var _elapsed: float = 0.0
var _detonated: bool = false
var _post_detonate_timer: float = -1.0
var _orb_pivot: Node3D = null
var _ring_outer: MeshInstance3D = null
var _ring_inner: MeshInstance3D = null
var _orb_light: OmniLight3D = null
var _trail_particles: GPUParticles3D = null


static func _prune_active_bombs() -> void:
	var kept: Array = []
	for b in _active_bombs:
		if is_instance_valid(b) and b is Node and not (b as Node).is_queued_for_deletion():
			kept.append(b)
	_active_bombs = kept


static func _ensure_shared_visuals() -> void:
	if _shared_core_mesh == null:
		_shared_core_mesh = SphereMesh.new()
		_shared_core_mesh.radius = 0.175
		_shared_core_mesh.height = 0.35
		_shared_core_mesh.radial_segments = 16
		_shared_core_mesh.rings = 10

	if _shared_core_mat == null:
		var core_shader := Shader.new()
		core_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled;

uniform vec3 color_core : source_color = vec3(1.0, 0.96, 0.78);
uniform vec3 color_plasma : source_color = vec3(0.22, 0.92, 1.0);
uniform vec3 color_violet : source_color = vec3(0.62, 0.36, 1.0);

void fragment() {
	vec3 n = normalize(NORMAL);
	vec3 v = normalize(VIEW);
	float fres = pow(1.0 - clamp(dot(n, v), 0.0, 1.0), 1.85);
	float swirl = sin(UV.x * 25.1327 + TIME * 9.5 + sin(UV.y * 15.708 - TIME * 6.5) * 1.6) * 0.5 + 0.5;
	float pulse = 0.90 + 0.16 * sin(TIME * 22.0);
	vec3 col = mix(color_core, color_plasma, smoothstep(0.14, 0.68, fres + swirl * 0.36));
	col = mix(col, color_violet, fres * 0.58);
	ALBEDO = col * (3.9 * pulse);
}
"""
		_shared_core_mat = ShaderMaterial.new()
		_shared_core_mat.shader = core_shader

	if _shared_halo_mesh == null:
		_shared_halo_mesh = SphereMesh.new()
		_shared_halo_mesh.radius = 0.29
		_shared_halo_mesh.height = 0.58
		_shared_halo_mesh.radial_segments = 12
		_shared_halo_mesh.rings = 8

	if _shared_halo_mat == null:
		_shared_halo_mat = StandardMaterial3D.new()
		_shared_halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_shared_halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_shared_halo_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_shared_halo_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		_shared_halo_mat.albedo_color = Color(0.32, 0.88, 1.0, 0.38)
		_shared_halo_mat.emission_enabled = true
		_shared_halo_mat.emission = Color(0.42, 0.88, 1.0)
		_shared_halo_mat.emission_energy_multiplier = 3.8

	if _shared_rune_quad == null:
		_shared_rune_quad = QuadMesh.new()
		_shared_rune_quad.size = Vector2(0.98, 0.98)

	if _shared_rune_mat_outer == null:
		var rune_shader := Shader.new()
		rune_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

uniform vec3 rune_color : source_color = vec3(0.30, 0.92, 1.0);
uniform float spin_speed = 4.4;
uniform float alpha_mult = 0.95;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float ang = atan(p.y, p.x) + TIME * spin_speed;
	float ring1 = smoothstep(0.042, 0.010, abs(r - 0.84));
	float ring2 = smoothstep(0.030, 0.008, abs(r - 0.62));
	float ticks = step(0.50, sin(ang * 12.0)) * smoothstep(0.08, 0.012, abs(r - 0.73));
	float hex = smoothstep(0.026, 0.006, abs(r * cos(mod(ang, 1.0471975) - 0.5235987) - 0.54));
	float mask = clamp(ring1 + ring2 * 0.88 + ticks * 0.92 + hex * 0.68, 0.0, 1.0);
	mask *= smoothstep(1.0, 0.90, r);
	ALBEDO = rune_color * 3.8;
	ALPHA = mask * alpha_mult;
}
"""
		_shared_rune_mat_outer = ShaderMaterial.new()
		_shared_rune_mat_outer.shader = rune_shader
		_shared_rune_mat_outer.set_shader_parameter("rune_color", Vector3(0.28, 0.92, 1.0))
		_shared_rune_mat_outer.set_shader_parameter("spin_speed", 4.8)

		_shared_rune_mat_inner = ShaderMaterial.new()
		_shared_rune_mat_inner.shader = rune_shader
		_shared_rune_mat_inner.set_shader_parameter("rune_color", Vector3(1.0, 0.80, 0.30))
		_shared_rune_mat_inner.set_shader_parameter("spin_speed", -6.4)

	if _shared_wake_mesh == null:
		_shared_wake_mesh = CylinderMesh.new()
		_shared_wake_mesh.top_radius = 0.015
		_shared_wake_mesh.bottom_radius = 0.165
		_shared_wake_mesh.height = 1.35
		_shared_wake_mesh.radial_segments = 12
		_shared_wake_mesh.rings = 1

	if _shared_wake_mat == null:
		var wake_shader := Shader.new()
		wake_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

uniform vec3 wake_cyan : source_color = vec3(0.24, 0.90, 1.0);
uniform vec3 wake_gold : source_color = vec3(1.0, 0.78, 0.30);

void fragment() {
	float along = UV.y;
	float streak = sin(UV.x * 18.8495 - TIME * 18.0) * 0.35 + 0.65;
	float fade = pow(clamp(along, 0.0, 1.0), 1.65) * smoothstep(1.0, 0.82, along);
	vec3 col = mix(wake_cyan, wake_gold, along * 0.48);
	ALBEDO = col * (3.2 * streak);
	ALPHA = fade * 0.52 * streak;
}
"""
		_shared_wake_mat = ShaderMaterial.new()
		_shared_wake_mat.shader = wake_shader

	if _shared_trail_pmat == null:
		_shared_trail_pmat = ParticleProcessMaterial.new()
		_shared_trail_pmat.direction = Vector3(0.0, 0.0, 1.0)
		_shared_trail_pmat.spread = 26.0
		_shared_trail_pmat.initial_velocity_min = 3.2
		_shared_trail_pmat.initial_velocity_max = 8.5
		_shared_trail_pmat.gravity = Vector3(0.0, 0.5, 0.0)
		_shared_trail_pmat.scale_min = 0.036
		_shared_trail_pmat.scale_max = 0.095
		_shared_trail_pmat.color = Color(0.50, 0.94, 1.0, 0.98)

	if _shared_spark_mesh == null:
		_shared_spark_mesh = SphereMesh.new()
		_shared_spark_mesh.radius = 0.5
		_shared_spark_mesh.height = 1.0
		_shared_spark_mesh.radial_segments = 6
		_shared_spark_mesh.rings = 4
		var spark_mat := StandardMaterial3D.new()
		spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		spark_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		spark_mat.albedo_color = Color(0.75, 0.96, 1.0)
		spark_mat.emission_enabled = true
		spark_mat.emission = Color(0.38, 0.90, 1.0)
		spark_mat.emission_energy_multiplier = 5.2
		_shared_spark_mesh.material = spark_mat


## Public static spawner usable by BOTH Player SkillManager, AI BotManager/BotAgent, and Multiplayer main.gd.
static func spawn_straight_bomb(
	world_parent: Variant,
	origin: Vector3,
	dir: Vector3,
	p_owner_id: String,
	p_owner_name: String,
	p_team: String = "blue",
	p_exclude_rids: Array = [],
	p_owner_node: Variant = null,
	p_orb_seed: int = 0,
	p_is_cosmetic_only: bool = false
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
	proj.set("orb_seed", p_orb_seed)
	proj.set("is_cosmetic_only", p_is_cosmetic_only)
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


func _net() -> Node:
	return get_node_or_null("/root/NetworkManager")


func _local_actor_id() -> String:
	var net := _net()
	if is_instance_valid(net) and net.has_method("get_local_actor_id"):
		return str(net.call("get_local_actor_id"))
	return "player"


func _find_network_explosion_target() -> Variant:
	if get_tree() == null:
		return null
	var ds: Variant = get_tree().get_first_node_in_group("destruction_system")
	if is_instance_valid(ds) and ds.has_method("apply_network_explosion"):
		return ds
	var cur: Node = get_tree().current_scene
	if is_instance_valid(cur):
		var cw: Variant = cur.get("campus_world")
		if is_instance_valid(cw) and cw.has_method("apply_network_explosion"):
			return cw
		var child_ds: Variant = cur.find_child("DestructionSystem", true, false)
		if is_instance_valid(child_ds) and child_ds.has_method("apply_network_explosion"):
			return child_ds
	return null


func _sync_config_tuning() -> void:
	# Read live high-impact tactical breach parameters from GameConfig!
	var skill_cfg: Dictionary = _GameConfig.BOMB_SKILL
	var cfg_node := get_node_or_null("/root/GameConfig")
	if is_instance_valid(cfg_node):
		var live_cfg: Variant = cfg_node.get("BOMB_SKILL")
		if live_cfg is Dictionary:
			skill_cfg = live_cfg as Dictionary
	speed = maxf(38.0, float(skill_cfg.get("speed", 42.0)))
	gravity = float(skill_cfg.get("gravity", 0.0))
	blast_radius = clampf(float(skill_cfg.get("blast_radius", 4.4)), 3.0, 6.5)
	structural_damage = clampf(float(skill_cfg.get("structural_damage", 175.0)), 80.0, 260.0)
	player_damage_max = clampf(float(skill_cfg.get("player_damage_max", skill_cfg.get("entity_damage", 100.0))), 50.0, 140.0)
	impulse_strength = clampf(float(skill_cfg.get("impulse_strength", 20.5)), 10.0, 30.0)
	self_damage_mult = float(skill_cfg.get("self_damage_mult", 0.30))


func _ready() -> void:
	_sync_config_tuning()
	if (not is_instance_valid(owner_node)) and get_tree() != null:
		owner_node = null
		for actor in get_tree().get_nodes_in_group("combatants"):
			if is_instance_valid(actor) and actor is Node3D and str(actor.get("actor_id")) == owner_id:
				owner_node = actor as Node3D
				break
	velocity = direction.normalized() * speed
	_build_visuals()


func _exit_tree() -> void:
	_active_bombs.erase(self)


func _build_visuals() -> void:
	_ensure_shared_visuals()

	_orb_pivot = Node3D.new()
	_orb_pivot.name = "ArcaneOrbPivot"
	add_child(_orb_pivot)

	# Swirling quantum-cyan / gold plasma sphere core (NO metal bomb!)
	var core := MeshInstance3D.new()
	core.name = "ArcanePlasmaCore"
	core.mesh = _shared_core_mesh
	core.material_override = _shared_core_mat
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_orb_pivot.add_child(core)

	# Soft translucent energy aura halo
	var halo := MeshInstance3D.new()
	halo.name = "ArcaneHalo"
	halo.mesh = _shared_halo_mesh
	halo.material_override = _shared_halo_mat
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_orb_pivot.add_child(halo)

	# Dual counter-rotating translucent arcane rune rings spiraling around flight axis
	_ring_outer = MeshInstance3D.new()
	_ring_outer.name = "ArcaneRingOuter"
	_ring_outer.mesh = _shared_rune_quad
	_ring_outer.material_override = _shared_rune_mat_outer
	_ring_outer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_orb_pivot.add_child(_ring_outer)

	_ring_inner = MeshInstance3D.new()
	_ring_inner.name = "ArcaneRingInner"
	_ring_inner.mesh = _shared_rune_quad
	_ring_inner.scale = Vector3.ONE * 0.72
	_ring_inner.rotation = Vector3(deg_to_rad(58.0), deg_to_rad(32.0), 0.0)
	_ring_inner.material_override = _shared_rune_mat_inner
	_ring_inner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_orb_pivot.add_child(_ring_inner)

	# Tapered luminous arcane energy wake cone trailing behind the orb
	var wake := MeshInstance3D.new()
	wake.name = "ArcaneCometWake"
	wake.mesh = _shared_wake_mesh
	wake.material_override = _shared_wake_mat
	wake.rotation = Vector3(-PI * 0.5, 0.0, 0.0)
	wake.position = Vector3(0.0, 0.0, 0.72)
	wake.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_orb_pivot.add_child(wake)

	# Bounded dynamic arcane glow light
	if owner_id == "player" or owner_id == _local_actor_id() or _active_bombs.size() <= 3:
		_orb_light = OmniLight3D.new()
		_orb_light.light_color = Color(0.38, 0.90, 1.0)
		_orb_light.light_energy = 5.4
		_orb_light.omni_range = 10.5
		_orb_light.shadow_enabled = false
		add_child(_orb_light)

	# Dense shimmering arcane spark trail
	_trail_particles = GPUParticles3D.new()
	_trail_particles.amount = 42
	_trail_particles.lifetime = 0.36
	_trail_particles.local_coords = false
	_trail_particles.position = Vector3(0.0, 0.0, 0.16)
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

	if _detonated:
		if _post_detonate_timer > 0.0:
			_post_detonate_timer -= delta
			if _post_detonate_timer <= 0.0:
				queue_free()
		return

	_elapsed += delta
	if _ring_outer != null and is_instance_valid(_ring_outer):
		_ring_outer.rotation.z += delta * 6.5
		_ring_outer.rotation.x = sin(_elapsed * 4.5) * 0.32
	if _ring_inner != null and is_instance_valid(_ring_inner):
		_ring_inner.rotation.z -= delta * 8.2
		_ring_inner.rotation.y += delta * 4.6
	if _orb_light != null and is_instance_valid(_orb_light):
		_orb_light.light_energy = 5.2 + sin(_elapsed * 32.0) * 0.95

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
	var net := _net()
	var is_mp: bool = is_instance_valid(net) and bool(net.call("is_multiplayer"))

	if is_mp:
		if is_cosmetic_only:
			# Remote peer's cosmetic visual orb: NEVER broadcasts explosion or deals duplicate damage!
			if ev != null:
				ev.emit_signal("bomb_detonated", det_pos, nrm, blast_radius, safe_owner)
				ev.emit_signal("camera_shake_requested", 0.52, 0.30, det_pos)
				ev.emit_signal("sfx_requested", "explosion", det_pos, 1.5, randf_range(0.95, 1.08))
		else:
			# Owner/Host authoritative orb: broadcast deterministic seeded explosion + apply locally ONCE!
			var eff_seed: int = orb_seed if orb_seed != 0 else int((Time.get_ticks_usec() ^ randi()) & 0x7FFFFFFF)
			if eff_seed == 0:
				eff_seed = 1958
			net.call("broadcast_explosion", det_pos, blast_radius, structural_damage, owner_id, owner_name, eff_seed)

			var local_target: Variant = _find_network_explosion_target()
			if is_instance_valid(local_target) and local_target.has_method("apply_network_explosion"):
				local_target.call("apply_network_explosion", det_pos, blast_radius, structural_damage, owner_id, owner_name, eff_seed, false)

			if ev != null:
				ev.emit_signal("bomb_detonated", det_pos, nrm, blast_radius, safe_owner)
				# Safe to emit in MP: DestructionSystem & DestructibleGround skip _on_explosion_requested
				# when is_multiplayer(), while VFXManager uses it for explosion visuals & scorch decals!
				ev.emit_signal(
					"explosion_requested",
					det_pos,
					blast_radius,
					structural_damage,
					impulse_strength,
					safe_owner,
					"demolition_bomb"
				)
				ev.emit_signal("camera_shake_requested", 0.85, 0.44, det_pos)
				ev.emit_signal("sfx_requested", "explosion", det_pos, 3.5, randf_range(0.92, 1.04))
				ev.emit_signal("qa_event_logged", "bomb_detonated", {
					"pos": det_pos,
					"owner_id": owner_id,
					"radius": blast_radius,
					"orb_seed": eff_seed,
				})
			_apply_entity_blast_damage(det_pos)
	else:
		# OFFLINE single-player: 100% original direct explosion & damage pipeline!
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
			ev.emit_signal("camera_shake_requested", 0.85, 0.44, det_pos)
			ev.emit_signal("sfx_requested", "explosion", det_pos, 3.5, randf_range(0.92, 1.04))
			ev.emit_signal("qa_event_logged", "bomb_detonated", {
				"pos": det_pos,
				"owner_id": owner_id,
				"radius": blast_radius,
			})
		_apply_entity_blast_damage(det_pos)

	if _orb_pivot != null and is_instance_valid(_orb_pivot):
		_orb_pivot.queue_free()
		_orb_pivot = null
	if _orb_light != null and is_instance_valid(_orb_light):
		_orb_light.queue_free()
		_orb_light = null

	if _trail_particles != null and is_instance_valid(_trail_particles):
		_trail_particles.emitting = false
		_post_detonate_timer = 0.28
	else:
		queue_free()


func _apply_entity_blast_damage(det_pos: Vector3) -> void:
	if get_tree() == null or not is_inside_tree():
		return
	var ev := _events()
	var net := _net()
	var is_mp: bool = is_instance_valid(net) and bool(net.call("is_multiplayer"))
	var local_id: String = _local_actor_id()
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
			final_dmg = minf(final_dmg * self_damage_mult, 42.0)

		var knock_dir: Vector3 = (to_target.normalized() if dist > 0.05 else Vector3.UP)
		knock_dir = (knock_dir + Vector3(0.0, 0.45, 0.0)).normalized()
		var knock_impulse: Vector3 = knock_dir * (11.5 * falloff)

		var was_alive: bool = true
		if actor.has_method("is_alive"):
			was_alive = bool(actor.call("is_alive"))

		if is_mp:
			if owner_id == local_id:
				net.call("request_damage", target_id, final_dmg, "demolition_bomb", target_center, knock_impulse, false)
				if not is_self and ev != null and is_instance_valid(actor):
					var mp_killed: bool = was_alive and actor.has_method("is_alive") and not bool(actor.call("is_alive"))
					ev.emit_signal("hit_marker_triggered", false, mp_killed, final_dmg)
					ev.emit_signal("sfx_requested", "kill_confirm" if mp_killed else "hitmarker", Vector3.ZERO, -3.5, 1.0)
			elif bool(net.call("is_host")):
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
		else:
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

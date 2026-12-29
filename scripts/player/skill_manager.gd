class_name SkillManager
extends Node3D
## Demolition Bomb Skill State Controller (Input: Q toggles Skill Equip State ONLY).
## CRITICAL USER CONTRACT:
##   - Pressing Q toggles is_skill_equipped ON/OFF — NEVER launches a bomb immediately!
##   - When is_skill_equipped == true:
##       * LMB (fire) launches a STRAIGHT-LINE ZERO-DROP Demolition Bomb (38 m/s, gravity = 0.0)
##       * RMB (aim) ALSO enters ADS zoom + activates 3D precision laser sight & impact marker!
##       * Pressing Q again, 1/2, or Mouse Wheel exits Skill Equip State cleanly.

const _GameConfig := preload("res://scripts/core/game_config.gd")
const StraightBombScript := preload("res://scripts/player/straight_bomb_projectile.gd")

const LASER_MAX_RANGE: float = 160.0
const AUTO_UNEQUIP_DELAY: float = 0.28
const SHOT_INTERVAL: float = 0.42

var is_skill_equipped: bool = false
var max_charges: int = int(_GameConfig.BOMB_SKILL.get("max_charges", 2))
var charges: int = int(_GameConfig.BOMB_SKILL.get("max_charges", 2))
var cooldown_duration: float = float(_GameConfig.BOMB_SKILL.get("cooldown", 7.0))
var recharge_timer: float = 0.0

var _player: CharacterBody3D = null
var _weapon_manager: Node3D = null
var _fire_cooldown: float = 0.0
var _auto_unequip_timer: float = -1.0
var _last_charge_emit_ratio: float = -1.0

# 3D Precision Laser Sight & Target Impact Marker (active in Skill State, vivid during Skill ADS!)
var _laser_root: Node3D = null
var _laser_beam: MeshInstance3D = null
var _laser_beam_cyl: CylinderMesh = null
var _laser_beam_mat: StandardMaterial3D = null
var _impact_dot: MeshInstance3D = null
var _impact_ring: MeshInstance3D = null
var _impact_light: OmniLight3D = null
var _last_aim_point: Vector3 = Vector3.ZERO
var _last_aim_distance: float = 0.0


func _events() -> Node:
	return get_node_or_null("/root/GameEvents")


func setup(player: CharacterBody3D, weapon_manager: Node3D) -> void:
	_player = player
	_weapon_manager = weapon_manager
	_build_laser_sight()
	_emit_charges_update(true)


func _exit_tree() -> void:
	pass


func _build_laser_sight() -> void:
	if _laser_root != null and is_instance_valid(_laser_root):
		return

	_laser_root = Node3D.new()
	_laser_root.name = "SkillLaserSightRig"
	_laser_root.top_level = true
	_laser_root.visible = false
	add_child(_laser_root)

	_laser_beam = MeshInstance3D.new()
	_laser_beam.name = "LaserBeam"
	_laser_beam_cyl = CylinderMesh.new()
	_laser_beam_cyl.top_radius = 0.008
	_laser_beam_cyl.bottom_radius = 0.008
	_laser_beam_cyl.height = 1.0
	_laser_beam_cyl.radial_segments = 8
	_laser_beam.mesh = _laser_beam_cyl
	_laser_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_laser_beam_mat = StandardMaterial3D.new()
	_laser_beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_laser_beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_laser_beam_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_laser_beam_mat.albedo_color = Color(1.0, 0.36, 0.12, 0.85)
	_laser_beam_mat.emission_enabled = true
	_laser_beam_mat.emission = Color(1.0, 0.32, 0.08)
	_laser_beam_mat.emission_energy_multiplier = 4.0
	_laser_beam.material_override = _laser_beam_mat
	_laser_root.add_child(_laser_beam)

	# Impact target dot + glowing ring marker on exact straight-line hit surface
	_impact_dot = MeshInstance3D.new()
	var dot_mesh := SphereMesh.new()
	dot_mesh.radius = 0.09
	dot_mesh.height = 0.18
	_impact_dot.mesh = dot_mesh
	_impact_dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var dot_mat := StandardMaterial3D.new()
	dot_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dot_mat.albedo_color = Color(1.0, 0.45, 0.15)
	dot_mat.emission_enabled = true
	dot_mat.emission = Color(1.0, 0.40, 0.12)
	dot_mat.emission_energy_multiplier = 5.0
	_impact_dot.material_override = dot_mat
	_laser_root.add_child(_impact_dot)

	_impact_ring = MeshInstance3D.new()
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.22
	ring_mesh.outer_radius = 0.28
	_impact_ring.mesh = ring_mesh
	_impact_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	ring_mat.albedo_color = Color(1.0, 0.56, 0.18, 0.85)
	ring_mat.emission_enabled = true
	ring_mat.emission = Color(1.0, 0.48, 0.14)
	ring_mat.emission_energy_multiplier = 3.5
	_impact_ring.material_override = ring_mat
	_laser_root.add_child(_impact_ring)

	_impact_light = OmniLight3D.new()
	_impact_light.light_color = Color(1.0, 0.42, 0.12)
	_impact_light.light_energy = 1.8
	_impact_light.omni_range = 3.2
	_impact_light.shadow_enabled = false
	_impact_dot.add_child(_impact_light)


func get_recharge_ratio() -> float:
	if charges >= max_charges:
		return 1.0
	if cooldown_duration <= 0.001:
		return 1.0
	return clampf(recharge_timer / cooldown_duration, 0.0, 1.0)


func get_last_aim_distance() -> float:
	return _last_aim_distance


func update_skill(delta: float, cam: Camera3D, is_ads: bool, is_alive: bool) -> void:
	if _fire_cooldown > 0.0:
		_fire_cooldown = maxf(0.0, _fire_cooldown - delta)

	# Recharge Demolition Bomb charges continuously up to max_charges
	if charges < max_charges:
		recharge_timer += delta
		if recharge_timer >= cooldown_duration:
			recharge_timer -= cooldown_duration
			charges = mini(charges + 1, max_charges)
			if charges >= max_charges:
				recharge_timer = 0.0
			var ev := _events()
			if ev != null:
				ev.emit_signal("sfx_requested", "skill_toggle", _player.global_position if _player else Vector3.ZERO, -5.0, 1.15)
			_emit_charges_update(true)
		else:
			_emit_charges_update(false)

	# Smooth auto-return to primary weapon after spending the last charge
	if _auto_unequip_timer > 0.0:
		_auto_unequip_timer -= delta
		if _auto_unequip_timer <= 0.0:
			_auto_unequip_timer = -1.0
			if is_skill_equipped and charges <= 0:
				set_skill_equipped(false)

	_update_laser_sight(cam, is_ads, is_alive)


## Exact Q key action: toggles Skill Equip State ON/OFF — NEVER fires immediately!
func toggle_skill_equip() -> bool:
	return set_skill_equipped(not is_skill_equipped)


func set_skill_equipped(equipped: bool) -> bool:
	if is_skill_equipped == equipped:
		return is_skill_equipped
	is_skill_equipped = equipped
	_auto_unequip_timer = -1.0

	if not is_skill_equipped and _laser_root != null:
		_laser_root.visible = false

	var ev := _events()
	if ev != null:
		ev.emit_signal("skill_equip_toggled", is_skill_equipped)
	_emit_charges_update(true)
	if ev != null:
		ev.emit_signal(
			"sfx_requested",
			"skill_toggle",
			_player.global_position if _player else Vector3.ZERO,
			-3.0,
			1.05 if is_skill_equipped else 0.88
		)
		ev.emit_signal("qa_event_logged", "skill_equip_toggled", {
			"equipped": is_skill_equipped,
			"charges": charges,
			"max_charges": max_charges,
		})
	return is_skill_equipped


func force_unequip() -> void:
	if is_skill_equipped:
		set_skill_equipped(false)


## Exact LMB action while Skill State is active: fires Straight-Line Zero-Drop Bomb!
func try_launch_bomb(cam: Camera3D, muzzle_world_pos: Vector3) -> bool:
	if not is_skill_equipped or _player == null or cam == null:
		return false
	if _fire_cooldown > 0.0:
		return false
	var ev := _events()
	if charges <= 0:
		if ev != null:
			ev.emit_signal("sfx_requested", "empty_click", _player.global_position, -4.0, 0.85)
		return false

	# Crosshair convergence raycast so straight-line bomb hits dead-on to reticle!
	var cam_origin: Vector3 = cam.global_position
	var cam_fwd: Vector3 = -cam.global_basis.z
	var hit_info := _raycast_aim_point(cam_origin, cam_fwd)
	var target_pos: Vector3 = hit_info["position"]

	# Prevent muzzle clipping behind close walls (point-blank wall breach safety!)
	var spawn_origin: Vector3 = muzzle_world_pos
	if hit_info["hit"] and cam_origin.distance_to(target_pos) < 1.8:
		spawn_origin = cam_origin + cam_fwd * 0.42
	elif spawn_origin.distance_to(cam_origin) > 1.8:
		spawn_origin = cam_origin + cam_fwd * 0.72 + cam.global_basis.x * 0.14 - cam.global_basis.y * 0.08

	var straight_dir: Vector3 = (target_pos - spawn_origin).normalized()
	if straight_dir.dot(cam_fwd) < 0.25:
		straight_dir = cam_fwd

	var world_parent: Node = _player.get_parent()
	if world_parent == null:
		world_parent = get_tree().current_scene

	var actor_id: String = str(_player.get("actor_id"))
	var actor_name: String = str(_player.get("actor_name"))
	var team_str: String = str(_player.get("team"))
	var exclude_list: Array = [_player.get_rid()]

	var bomb: Node3D = StraightBombScript.spawn_straight_bomb(
		world_parent,
		spawn_origin,
		straight_dir,
		actor_id,
		actor_name,
		team_str,
		exclude_list,
		_player
	)
	if bomb == null:
		return false

	charges = maxi(0, charges - 1)
	_fire_cooldown = SHOT_INTERVAL

	if ev != null:
		ev.emit_signal("bomb_launched", spawn_origin, straight_dir, _player)
	_emit_charges_update(true)
	if ev != null:
		ev.emit_signal("camera_shake_requested", 0.32, 0.20, spawn_origin)
		ev.emit_signal("sfx_requested", "bomb_launch", spawn_origin, 1.5, randf_range(0.95, 1.05))
		ev.emit_signal("qa_event_logged", "bomb_launched", {
			"origin": spawn_origin,
			"dir": straight_dir,
			"target": target_pos,
			"remaining_charges": charges,
		})

	if _weapon_manager != null and _weapon_manager.has_method("trigger_launcher_recoil"):
		_weapon_manager.call("trigger_launcher_recoil")

	# Auto-return to primary weapon smoothly if 0 charges remain; stay equipped if 2nd charge ready!
	if charges <= 0:
		_auto_unequip_timer = AUTO_UNEQUIP_DELAY

	return true


## Public helper callable by AI BotManager/BotAgent via launch_bomb_cb!
func spawn_straight_bomb(
	world_parent: Variant,
	origin: Vector3,
	dir: Vector3,
	owner_id: String,
	owner_name: String,
	team: String = "red",
	exclude_rids: Array = [],
	owner_node: Variant = null
) -> Node3D:
	var target_parent: Variant = world_parent if is_instance_valid(world_parent) else null
	if target_parent == null and is_instance_valid(_player):
		target_parent = _player.get_parent()
	if target_parent == null and get_tree() != null:
		target_parent = get_tree().current_scene
	var safe_owner: Variant = owner_node if is_instance_valid(owner_node) else null
	return StraightBombScript.spawn_straight_bomb(
		target_parent, origin, dir, owner_id, owner_name, team, exclude_rids, safe_owner
	)


func reset_charges() -> void:
	charges = max_charges
	recharge_timer = 0.0
	_fire_cooldown = 0.0
	_auto_unequip_timer = -1.0
	if is_skill_equipped:
		set_skill_equipped(false)
	_emit_charges_update(true)


func _raycast_aim_point(origin: Vector3, dir: Vector3) -> Dictionary:
	var end_pos: Vector3 = origin + dir * LASER_MAX_RANGE
	if _player == null or not is_instance_valid(_player) or not _player.is_inside_tree():
		return {"hit": false, "position": end_pos, "normal": -dir, "distance": LASER_MAX_RANGE}
	var world3d := _player.get_world_3d()
	if world3d == null or world3d.direct_space_state == null:
		return {"hit": false, "position": end_pos, "normal": -dir, "distance": LASER_MAX_RANGE}
	var query := PhysicsRayQueryParameters3D.create(origin, end_pos, _GameConfig.MASK_BOMB_HIT)
	query.collide_with_bodies = true
	query.collide_with_areas = true
	query.exclude = [_player.get_rid()]
	var hit: Dictionary = world3d.direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		var pos: Vector3 = hit["position"]
		return {
			"hit": true,
			"position": pos,
			"normal": hit.get("normal", -dir),
			"distance": origin.distance_to(pos),
		}
	return {"hit": false, "position": end_pos, "normal": -dir, "distance": LASER_MAX_RANGE}


func _update_laser_sight(cam: Camera3D, is_ads: bool, is_alive: bool) -> void:
	if _laser_root == null:
		return
	# Show full high-contrast 3D laser beam + impact marker in Skill ADS, and subtle laser in Skill hipfire!
	if not is_skill_equipped or not is_alive or cam == null:
		_laser_root.visible = false
		return

	var cam_origin: Vector3 = cam.global_position
	var cam_fwd: Vector3 = -cam.global_basis.z
	var hit_info := _raycast_aim_point(cam_origin, cam_fwd)
	_last_aim_point = hit_info["position"]
	_last_aim_distance = float(hit_info["distance"])

	var beam_start: Vector3 = cam_origin + cam_fwd * 0.55 + cam.global_basis.x * 0.14 - cam.global_basis.y * 0.12
	if _weapon_manager != null and _weapon_manager.has_method("get_active_muzzle_world_pos"):
		var muz: Vector3 = _weapon_manager.call("get_active_muzzle_world_pos")
		if muz.distance_to(cam_origin) < 2.2:
			beam_start = muz

	_laser_root.visible = true
	var to_hit: Vector3 = _last_aim_point - beam_start
	var beam_len: float = to_hit.length()

	if beam_len > 0.08:
		var mid: Vector3 = beam_start + to_hit * 0.5
		_laser_beam.global_position = mid
		var dir: Vector3 = to_hit / beam_len
		var up_ref := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.98 else Vector3.RIGHT
		_laser_beam.look_at(_last_aim_point, up_ref)
		_laser_beam.rotate_object_local(Vector3.RIGHT, PI * 0.5)
		_laser_beam_cyl.height = beam_len
		var radius: float = 0.011 if is_ads else 0.0055
		_laser_beam_cyl.top_radius = radius
		_laser_beam_cyl.bottom_radius = radius

	if _laser_beam_mat != null:
		_laser_beam_mat.albedo_color = Color(1.0, 0.36, 0.12, 0.92 if is_ads else 0.36)
		_laser_beam_mat.emission_energy_multiplier = 4.6 if is_ads else 1.8

	var show_impact: bool = bool(hit_info["hit"])
	_impact_dot.visible = show_impact
	_impact_ring.visible = show_impact and is_ads
	if show_impact:
		var nrm: Vector3 = hit_info["normal"]
		var impact_pos: Vector3 = _last_aim_point + nrm * 0.04
		_impact_dot.global_position = impact_pos
		var pulse: float = 1.0 + sin(Time.get_ticks_msec() * 0.012) * 0.18
		_impact_dot.scale = Vector3.ONE * (1.15 * pulse if is_ads else 0.65)
		if is_ads:
			_impact_ring.global_position = impact_pos
			var up_r := Vector3.UP if absf(nrm.dot(Vector3.UP)) < 0.96 else Vector3.RIGHT
			_impact_ring.look_at(impact_pos + nrm, up_r)
			_impact_ring.rotate_object_local(Vector3.RIGHT, PI * 0.5)
			_impact_ring.scale = Vector3.ONE * pulse


func _emit_charges_update(force: bool) -> void:
	var ratio: float = get_recharge_ratio()
	if force or absf(ratio - _last_charge_emit_ratio) >= 0.025:
		_last_charge_emit_ratio = ratio
		var ev := _events()
		if ev != null:
			ev.emit_signal("skill_charges_changed", charges, max_charges, ratio)

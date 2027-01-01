extends Node
## Frozen Phase 1 Typed Signal Bus for USTC Campus Combat
## All subsystems (Campus, Destruction, Combat, AI, VFX/Audio, HUD) communicate cleanly via GameEvents.

# ---------------------------------------------------------------------------
# Match Lifecycle & Objectives
# ---------------------------------------------------------------------------
signal match_start_requested(settings: Dictionary)
signal match_started(settings: Dictionary)
signal match_paused(is_paused: bool)
signal match_ended(winner_team: int, summary: Dictionary)
signal score_updated(team_scores: Dictionary, leaderboard: Array)
signal domination_point_updated(point_id: String, owner_team: int, progress: float)

# ---------------------------------------------------------------------------
# Player State & HUD Updates
# (Object params use Variant to avoid Release-build Object::is_class() AV on freed nodes)
# ---------------------------------------------------------------------------
signal player_spawned(player: Variant)
signal player_health_changed(current_hp: float, max_hp: float)
signal player_died(killer_name: String, weapon_id: String)
signal player_respawned(player: Variant)
signal player_instant_respawn_requested()
signal player_nickname_changed(new_name: String)
signal keybindings_changed()
signal weapon_changed(weapon_id: String, weapon_name: String, slot: int)
signal ammo_changed(mag: int, mag_max: int, reserve: int, is_reloading: bool)
signal ads_changed(is_ads: bool, target_fov: float)
signal camera_mode_changed(is_third_person: bool)
signal sprint_state_changed(is_sprinting: bool)
signal hit_marker_triggered(is_headshot: bool, is_kill: bool, damage: float)
signal damage_indicator_triggered(source_world_pos: Vector3, amount: float)

# ---------------------------------------------------------------------------
# Grappling Hook (Input: E ONLY)
# ---------------------------------------------------------------------------
signal grapple_state_changed(state: String, anchor_pos: Vector3, cooldown_ratio: float)
signal grapple_fired(origin: Vector3, target: Vector3, attached: bool)
signal grapple_released()

# ---------------------------------------------------------------------------
# Straight-Line Demolition Bomb Skill (Q Equip Toggle -> LMB Launch / RMB ADS)
# ---------------------------------------------------------------------------
signal skill_equip_toggled(is_equipped: bool)
signal magic_channel_changed(active: bool, aiming: bool)
signal skill_charges_changed(charges: int, max_charges: int, recharge_ratio: float)
signal bomb_launched(origin: Vector3, direction: Vector3, shooter: Variant)
signal bomb_detonated(position: Vector3, normal: Vector3, radius: float, shooter: Variant)

# ---------------------------------------------------------------------------
# Deployable Physical Barrier Wall Skill (F Toggle Preview -> LMB Deploy, Ground & Mid-Air)
# ---------------------------------------------------------------------------
signal barrier_equip_toggled(is_equipped: bool)
signal barrier_preview_updated(active: bool, mode_label: String, pitch_deg: float, distance: float)
signal barrier_wall_deployed(actor_id: String, wall_id: String, center: Vector3, grounded: bool)
signal barrier_wall_vfx_requested(center: Vector3, yaw: float, pitch: float)
signal barrier_charges_changed(charges: int, max_charges: int, cooldown_remaining: float)

# ---------------------------------------------------------------------------
# Combat, Damage & Killfeed
# ---------------------------------------------------------------------------
signal weapon_fired(shooter: Variant, weapon_id: String, muzzle_pos: Vector3, hit_pos: Vector3, hit_normal: Vector3, hit_surface: String)
signal actor_damaged(victim: Variant, amount: float, hit_pos: Vector3, source: Variant, weapon_id: String, is_headshot: bool)
signal actor_killed(victim_name: String, victim_team: int, killer_name: String, killer_team: int, weapon_id: String, is_headshot: bool, is_debris_crush: bool)
signal killfeed_entry(killer_name: String, victim_name: String, weapon_label: String, is_headshot: bool, is_crush: bool)

# ---------------------------------------------------------------------------
# Fine-Grained Destruction, Structural Collapse, Debris Crush & Trees
# ---------------------------------------------------------------------------
signal explosion_requested(position: Vector3, radius: float, structural_damage: float, impulse: float, source: Variant, weapon_id: String)
signal block_damaged(building_id: String, world_pos: Vector3, damage: float, material_type: String)
signal blocks_destroyed(building_id: String, count: int, center: Vector3, material_type: String)
signal structural_collapse_triggered(building_id: String, collapsed_count: int, center: Vector3)
signal building_collapsed(building_id: String, wing_id: String, center: Vector3, intensity: float)
signal building_collapsed_directional(building_id: String, wing_id: String, center: Vector3, collapse_dir: Vector3, intensity: float)
signal ground_crater_requested(center: Vector3, radius: float, depth: float, surface_type: String)
signal debris_crush_impact(victim: Variant, debris: Variant, damage: float, impact_pos: Vector3, attacker: Variant)
signal tree_felled(tree_id: String, base_pos: Vector3, fall_dir: Vector3, attacker: Variant)

# ---------------------------------------------------------------------------
# VFX, Graphics Preset, Camera Feedback & Audio
# ---------------------------------------------------------------------------
signal graphics_preset_changed(preset: String)
signal camera_shake_requested(intensity: float, duration: float, origin: Vector3)
signal impact_vfx_requested(position: Vector3, normal: Vector3, surface_type: String, scale: float)
signal sfx_requested(sfx_id: String, world_pos: Vector3, volume_db: float, pitch_scale: float)

# ---------------------------------------------------------------------------
# QA, Telemetry & Multiplayer Status Hooks
# ---------------------------------------------------------------------------
signal qa_event_logged(tag: String, payload: Dictionary)
signal network_status_changed(role_name: String, peer_count: int)

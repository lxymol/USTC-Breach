class_name AudioManager
extends Node
## Punchy 3D Spatial Native Godot PCM Audio Synthesizer & Pooled Playback Engine
## Pre-generates crisp 16-bit signed PCM AudioStreamWAV assets once at startup
## (zero external WAV files needed, zero runtime hitch!) and plays them via pooled
## AudioStreamPlayer3D (spatialized) & AudioStreamPlayer (2D UI/HUD feedback).

const MIX_RATE: int = 22050
const POOL_3D_SIZE: int = 24
const POOL_2D_SIZE: int = 10
const GLASSES_LAKE_POS: Vector3 = Vector3(-55.0, 0.0, 50.0)
const H2O_POND_POS: Vector3 = Vector3(75.3, 0.0, 22.0)

var _samples: Dictionary = {}
var _pool_3d: Array[AudioStreamPlayer3D] = []
var _pool_2d: Array[AudioStreamPlayer] = []
var _grapple_winch_player: AudioStreamPlayer = null
var _grapple_winch_active: bool = false
var _grapple_winch_speed: float = 0.0
var _grapple_winch_elapsed: float = 0.0
var _magic_channel_player: AudioStreamPlayer = null
var _magic_channel_active: bool = false
var _magic_channel_aiming: bool = false
var _ambient_breeze_player: AudioStreamPlayer = null
var _ambient_cicada_player: AudioStreamPlayer = null
var _ambient_water_player: AudioStreamPlayer = null
var _ambient_breeze_stream: AudioStreamWAV = null
var _ambient_cicada_stream: AudioStreamWAV = null
var _ambient_water_stream: AudioStreamWAV = null
var _ambience_indoors: float = 0.0
var _ambience_water_prox: float = 0.0
var _ambience_active: bool = false
var _match_paused: bool = false
var _cursor_3d: int = 0
var _cursor_2d: int = 0

var _master_volume_linear: float = 0.85
var _muted: bool = false
var _last_play_msec: Dictionary = {}
var _pending_sniper_bolt_timer: float = -1.0
var _last_player_hp: float = -1.0
var _regen_chime_played: bool = false
var _regen_suppress_until_msec: int = 0
var _last_shot_msec: int = -1000
var _last_shot_weapon_id: String = ""

# Flexible alias table so all subsystems map seamlessly to synthesized samples
const ALIASES: Dictionary = {
	"rifle": "rifle_fire",
	"fire_rifle": "rifle_fire",
	"assault_rifle": "rifle_fire",
	"gunshot": "rifle_fire",
	"shot": "rifle_fire",
	"shotgun": "sniper_fire",
	"fire_shotgun": "sniper_fire",
	"sniper": "sniper_fire",
	"fire_sniper": "sniper_fire",
	"sniper_rifle": "sniper_fire",
	"bolt_cycle": "sniper_bolt",
	"sniper_chamber": "sniper_bolt",
	"reload_start": "reload",
	"reload_end": "reload_complete",
	"reload_done": "reload_complete",
	"weapon_switch": "skill_toggle",
	"dry_fire": "empty_click",
	"grapple_launch": "grapple_fire",
	"grapple_shoot": "grapple_fire",
	"grapple_hit": "grapple_attach",
	"grapple_anchor": "grapple_attach",
	"grapple_clang": "grapple_attach",
	"grapple_pull": "grapple_zip",
	"grapple_release": "grapple_detach",
	"grapple_retract": "grapple_detach",
	"grapple_boost": "grapple_vault",
	"rooftop_vault": "grapple_vault",
	"rocket_launch": "magic_cast",
	"launcher_fire": "magic_cast",
	"skill_fire": "magic_cast",
	"demolition_launch": "magic_cast",
	"bomb_launch": "magic_cast",
	"arcane_cast": "magic_cast",
	"spell_cast": "magic_cast",
	"magic_orb": "magic_cast",
	"arcane_equip": "magic_equip",
	"skill_magic_on": "magic_equip",
	"magic_hum": "magic_channel_loop",
	"barrier_equip": "wall_equip",
	"barrier_deploy": "wall_deploy",
	"wall_spawn": "wall_deploy",
	"bomb_explode": "explosion",
	"blast": "explosion",
	"detonate": "explosion",
	"explosion_big": "explosion",
	"block_break": "brick_crumble",
	"masonry_break": "brick_crumble",
	"wall_collapse": "brick_crumble",
	"collapse": "brick_crumble",
	"debris_fall": "brick_crumble",
	"massive_collapse": "building_collapse",
	"structural_groan": "building_collapse",
	"tower_collapse": "building_collapse",
	"wing_stress": "building_stress_creak",
	"structural_creak": "building_stress_creak",
	"crater": "ground_crater",
	"ground_blast": "ground_crater",
	"earth_shatter": "ground_crater",
	"impact_earth": "ground_crater",
	"glass_break": "glass_shatter",
	"impact_glass": "glass_shatter",
	"glass_pierce": "glass_penetration",
	"tree_fall": "wood_snap",
	"tree_felled": "wood_snap",
	"wood_break": "wood_snap",
	"impact_wood": "wood_snap",
	"impact_foliage": "wood_snap",
	"crush": "debris_crush",
	"crush_impact": "debris_crush",
	"heavy_slam": "debris_crush",
	"crush_headshot": "headshot_crush",
	"bot_death": "actor_death",
	"player_death": "actor_death",
	"death": "actor_death",
	"actor_eliminated": "actor_death",
	"impact_concrete": "impact_brick",
	"impact_stone": "impact_brick",
	"impact_plaster": "impact_brick",
	"impact_masonry": "impact_brick",
	"ricochet": "impact_metal",
	"metal_hit": "impact_metal",
	"barrier_hit": "impact_metal",
	"impact_barrier": "impact_metal",
	"player_hit": "impact_flesh",
	"damage_taken": "impact_flesh",
	"step": "footstep",
	"footstep_stone": "footstep",
	"footstep_grass": "footstep",
	"impact_grass": "footstep",
	"jump": "footstep",
	"hit": "hitmarker",
	"hit_body": "hitmarker",
	"hit_head": "headshot",
	"hitmarker_headshot": "headshot",
	"kill": "kill_confirm",
	"elimination": "kill_confirm",
	"regen_tick": "armor_regen_tick",
	"regen_start": "armor_regen_tick",
	"health_regen": "armor_regen_tick",
	"skill_equip": "skill_toggle",
	"ui_click": "skill_toggle",
	"slide": "slide_scrape",
	"crouch_slide": "slide_scrape",
	"tactical_slide": "slide_scrape",
	"updraft": "updraft_whoosh",
	"vent_launch": "updraft_whoosh",
	"supply_drop_inbound": "supply_inbound",
	"supply_alert": "supply_inbound",
	"supply_drop_land": "supply_landed",
	"supply_land": "supply_landed",
	"supply_drop_open": "supply_pickup",
	"supply_open": "supply_pickup",
	"overdrive_buff": "supply_pickup",
	"canister_hiss": "canister_fuse",
	"fuse_hiss": "canister_fuse",
	"capture_confirm": "point_capture",
	"zone_captured": "point_capture",
	"accolade": "medal",
	"style_medal": "medal",
}

const FORCE_2D_IDS: Dictionary = {
	"hitmarker": true,
	"headshot": true,
	"kill_confirm": true,
	"armor_regen_tick": true,
	"skill_toggle": true,
	"magic_equip": true,
	"wall_equip": true,
	"empty_click": true,
	"supply_inbound": true,
	"point_capture": true,
	"multi_kill": true,
	"killstreak": true,
	"medal": true,
}


func _ready() -> void:
	_build_all_samples()
	_build_player_pools()
	set_master_volume(_master_volume_linear)
	_connect_events()


func _exit_tree() -> void:
	_disconnect_events()
	_pending_sniper_bolt_timer = -1.0
	_last_play_msec.clear()
	stop_grapple_winch()
	stop_magic_channel()
	_cleanup_ambience_players()
	if is_instance_valid(_grapple_winch_player):
		_grapple_winch_player.stream = null
	if is_instance_valid(_magic_channel_player):
		_magic_channel_player.stream = null
	for p3 in _pool_3d:
		if is_instance_valid(p3):
			p3.stop()
			p3.stream = null
	for p2 in _pool_2d:
		if is_instance_valid(p2):
			p2.stop()
			p2.stream = null
	_samples.clear()


func _process(delta: float) -> void:
	if _pending_sniper_bolt_timer > 0.0:
		_pending_sniper_bolt_timer -= delta
		if _pending_sniper_bolt_timer <= 0.0:
			_pending_sniper_bolt_timer = -1.0
			play_sfx("sniper_bolt", Vector3.ZERO, -2.5, randf_range(0.97, 1.03), true)

	if _grapple_winch_active and is_instance_valid(_grapple_winch_player):
		if _muted or _master_volume_linear <= 0.001:
			_grapple_winch_player.volume_db = -80.0
		else:
			_grapple_winch_elapsed += delta
			var norm_speed := clampf(_grapple_winch_speed / 28.0, 0.0, 1.25) if _grapple_winch_speed > 0.5 else clampf(0.45 + _grapple_winch_elapsed * 0.55, 0.45, 1.15)
			var target_pitch := clampf(0.86 + norm_speed * 0.58, 0.80, 1.60)
			var target_db := clampf(-10.0 + norm_speed * 8.5, -12.0, 1.0)
			_grapple_winch_player.pitch_scale = lerpf(_grapple_winch_player.pitch_scale, target_pitch, clampf(delta * 9.0, 0.0, 1.0))
			_grapple_winch_player.volume_db = lerpf(_grapple_winch_player.volume_db, target_db, clampf(delta * 10.0, 0.0, 1.0))
			if _grapple_winch_elapsed > 4.2:
				stop_grapple_winch()

	if _magic_channel_active and is_instance_valid(_magic_channel_player):
		if _muted or _master_volume_linear <= 0.001:
			_magic_channel_player.volume_db = -80.0
		else:
			var m_pitch := 1.24 if _magic_channel_aiming else 1.0
			var m_db := -2.5 if _magic_channel_aiming else -6.0
			_magic_channel_player.pitch_scale = lerpf(_magic_channel_player.pitch_scale, m_pitch, clampf(delta * 8.0, 0.0, 1.0))
			_magic_channel_player.volume_db = lerpf(_magic_channel_player.volume_db, m_db, clampf(delta * 8.0, 0.0, 1.0))


func _get_events() -> Node:
	return get_node_or_null("/root/GameEvents")


func _event_pairs() -> Array:
	return [
		["sfx_requested", _on_sfx_requested],
		["weapon_fired", _on_weapon_fired],
		["weapon_changed", _on_weapon_changed],
		["ammo_changed", _on_ammo_changed],
		["player_spawned", _on_player_spawned_or_respawned],
		["player_respawned", _on_player_spawned_or_respawned],
		["player_health_changed", _on_player_health_changed],
		["explosion_requested", _on_explosion_requested],
		["bomb_detonated", _on_bomb_detonated],
		["bomb_launched", _on_bomb_launched],
		["blocks_destroyed", _on_blocks_destroyed],
		["structural_collapse_triggered", _on_structural_collapse],
		["building_collapsed", _on_building_collapsed],
		["building_collapsed_directional", _on_building_collapsed_directional],
		["ground_crater_requested", _on_ground_crater_requested],
		["tree_felled", _on_tree_felled],
		["debris_crush_impact", _on_debris_crush_impact],
		["hit_marker_triggered", _on_hit_marker],
		["skill_equip_toggled", _on_skill_toggled],
		["barrier_equip_toggled", _on_barrier_equip_toggled],
		["magic_channel_changed", _on_magic_channel_changed],
		["ads_changed", _on_ads_changed],
		["player_died", _on_player_died_stop_loops],
		["grapple_fired", _on_grapple_fired],
		["grapple_state_changed", _on_grapple_state_changed],
		["grapple_released", _on_grapple_released],
		["impact_vfx_requested", _on_impact_sfx],
		["match_paused", _on_match_paused],
	]


func _connect_events() -> void:
	var ev := _get_events()
	if ev == null:
		return
	for pair: Array in _event_pairs():
		var sig_name: String = pair[0]
		var cb: Callable = pair[1]
		if ev.has_signal(sig_name) and not ev.is_connected(sig_name, cb):
			ev.connect(sig_name, cb)


func _disconnect_events() -> void:
	var ev := _get_events()
	if ev == null:
		return
	for pair: Array in _event_pairs():
		var sig_name: String = pair[0]
		var cb: Callable = pair[1]
		if ev.has_signal(sig_name) and ev.is_connected(sig_name, cb):
			ev.disconnect(sig_name, cb)


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------
func set_master_volume(linear: float) -> void:
	_master_volume_linear = clampf(linear, 0.0, 1.0)
	var bus_idx := AudioServer.get_bus_index("Master")
	if bus_idx >= 0:
		if _master_volume_linear <= 0.001:
			AudioServer.set_bus_volume_db(bus_idx, -80.0)
		else:
			AudioServer.set_bus_volume_db(bus_idx, linear_to_db(_master_volume_linear))
	_sync_ambience_player_levels()


func get_master_volume() -> float:
	return _master_volume_linear


func set_muted(muted: bool) -> void:
	_muted = muted
	var bus_idx := AudioServer.get_bus_index("Master")
	if bus_idx >= 0:
		AudioServer.set_bus_mute(bus_idx, _muted)
	_sync_ambience_player_levels()


func is_muted() -> bool:
	return _muted


func get_available_sfx_ids() -> PackedStringArray:
	var keys := PackedStringArray()
	for k in _samples.keys():
		keys.append(str(k))
	return keys


func has_sfx_mapping(raw_id: String) -> bool:
	var key := raw_id.strip_edges().to_lower()
	return _samples.has(key) or ALIASES.has(key)


func set_grapple_reel_speed(speed_mps: float) -> void:
	_grapple_winch_speed = maxf(0.0, speed_mps)


func start_grapple_winch(initial_speed: float = 14.0) -> void:
	if _muted or _master_volume_linear <= 0.001:
		return
	if not is_instance_valid(_grapple_winch_player):
		return
	_grapple_winch_speed = maxf(0.0, initial_speed)
	_grapple_winch_elapsed = 0.0
	if not _grapple_winch_active:
		_grapple_winch_active = true
		_grapple_winch_player.pitch_scale = 0.92
		_grapple_winch_player.volume_db = -6.5
		_grapple_winch_player.play()


func stop_grapple_winch() -> void:
	_grapple_winch_active = false
	_grapple_winch_speed = 0.0
	_grapple_winch_elapsed = 0.0
	if is_instance_valid(_grapple_winch_player) and _grapple_winch_player.playing:
		_grapple_winch_player.stop()


func start_magic_channel(aiming: bool = false) -> void:
	if _muted or _master_volume_linear <= 0.001:
		return
	if not is_instance_valid(_magic_channel_player):
		return
	_magic_channel_aiming = aiming
	if not _magic_channel_active:
		_magic_channel_active = true
		_magic_channel_player.pitch_scale = 1.20 if aiming else 1.0
		_magic_channel_player.volume_db = -2.5 if aiming else -6.0
		_magic_channel_player.play()


func stop_magic_channel() -> void:
	_magic_channel_active = false
	_magic_channel_aiming = false
	if is_instance_valid(_magic_channel_player) and _magic_channel_player.playing:
		_magic_channel_player.stop()


func play_slide_scrape(world_pos: Vector3 = Vector3.ZERO) -> void:
	play_sfx("slide_scrape", world_pos, -1.5, randf_range(0.95, 1.06), world_pos == Vector3.ZERO)


func play_updraft_whoosh(world_pos: Vector3 = Vector3.ZERO) -> void:
	play_sfx("updraft_whoosh", world_pos, 0.0, randf_range(0.96, 1.06), world_pos == Vector3.ZERO)


func play_supply_inbound(world_pos: Vector3 = Vector3.ZERO) -> void:
	play_sfx("supply_inbound", world_pos, -1.5, 1.0, true)


func play_supply_landed(world_pos: Vector3 = Vector3.ZERO) -> void:
	play_sfx("supply_landed", world_pos, 1.0, 1.0, world_pos == Vector3.ZERO)


func play_supply_pickup(world_pos: Vector3 = Vector3.ZERO) -> void:
	play_sfx("supply_pickup", world_pos, 0.5, 1.0, world_pos == Vector3.ZERO)


func play_canister_fuse(world_pos: Vector3 = Vector3.ZERO) -> void:
	play_sfx("canister_fuse", world_pos, 0.0, randf_range(0.96, 1.06), world_pos == Vector3.ZERO)


func play_point_capture(world_pos: Vector3 = Vector3.ZERO) -> void:
	play_sfx("point_capture", world_pos, 0.0, 1.0, true)


func play_accolade_sting(kind: String = "medal") -> void:
	var k := kind.strip_edges().to_lower()
	if k == "multi_kill" or k == "killstreak" or k == "medal":
		play_sfx(k, Vector3.ZERO, -0.5, 1.0, true)
	else:
		play_sfx("medal", Vector3.ZERO, -0.5, 1.0, true)


func update_ambience(player_pos: Vector3, indoors_factor: float, delta: float) -> void:
	_ambience_active = true
	var step := clampf(delta, 0.0, 0.25)
	var target_in := clampf(indoors_factor, 0.0, 1.0)
	if step > 0.0:
		_ambience_indoors = lerpf(_ambience_indoors, target_in, clampf(step * 4.5, 0.0, 1.0))
	else:
		_ambience_indoors = target_in

	var d_lake := Vector2(player_pos.x - GLASSES_LAKE_POS.x, player_pos.z - GLASSES_LAKE_POS.z).length()
	var d_pond := Vector2(player_pos.x - H2O_POND_POS.x, player_pos.z - H2O_POND_POS.z).length()
	var d_water := minf(d_lake, d_pond)
	var target_water := clampf(1.0 - (d_water - 12.0) / 36.0, 0.0, 1.0)
	if step > 0.0:
		_ambience_water_prox = lerpf(_ambience_water_prox, target_water, clampf(step * 3.5, 0.0, 1.0))
	else:
		_ambience_water_prox = target_water

	_sync_ambience_player_levels()


func stop_ambience() -> void:
	_ambience_active = false
	for p in [_ambient_breeze_player, _ambient_cicada_player, _ambient_water_player]:
		if is_instance_valid(p):
			p.volume_db = -80.0
			if p.playing:
				p.stop()


func get_ambience_state() -> Dictionary:
	var paused := _is_ambience_paused_or_muted()
	return {
		"active": _ambience_active,
		"paused_or_muted": paused,
		"indoors_factor": _ambience_indoors,
		"water_proximity": _ambience_water_prox,
		"breeze_db": _ambient_breeze_player.volume_db if is_instance_valid(_ambient_breeze_player) else -80.0,
		"cicada_db": _ambient_cicada_player.volume_db if is_instance_valid(_ambient_cicada_player) else -80.0,
		"water_db": _ambient_water_player.volume_db if is_instance_valid(_ambient_water_player) else -80.0,
	}


func _is_ambience_paused_or_muted() -> bool:
	if _muted or _master_volume_linear <= 0.001 or _match_paused:
		return true
	if is_inside_tree() and get_tree() != null and get_tree().paused:
		return true
	return false


func _sync_ambience_player_levels() -> void:
	var silent := _is_ambience_paused_or_muted() or (not _ambience_active)
	if silent:
		for p in [_ambient_breeze_player, _ambient_cicada_player, _ambient_water_player]:
			if is_instance_valid(p):
				p.volume_db = -80.0
				if _is_ambience_paused_or_muted() and p.playing:
					p.stream_paused = true
		return

	var outdoor_gain := lerpf(1.0, 0.28, _ambience_indoors)
	var cicada_gain := lerpf(1.0, 0.28, _ambience_indoors)
	var breeze_db := linear_to_db(maxf(0.0001, 0.135 * outdoor_gain))
	var cicada_db := linear_to_db(maxf(0.0001, 0.072 * cicada_gain))
	var water_linear := 0.155 * _ambience_water_prox * outdoor_gain
	var water_db := -80.0 if water_linear <= 0.001 else linear_to_db(water_linear)

	if is_instance_valid(_ambient_breeze_player):
		_ambient_breeze_player.stream_paused = false
		_ambient_breeze_player.volume_db = clampf(breeze_db, -80.0, 0.0)
		_ambient_breeze_player.pitch_scale = lerpf(1.0, 0.84, _ambience_indoors)
		if not _ambient_breeze_player.playing:
			_ambient_breeze_player.play()

	if is_instance_valid(_ambient_cicada_player):
		_ambient_cicada_player.stream_paused = false
		_ambient_cicada_player.volume_db = clampf(cicada_db, -80.0, 0.0)
		_ambient_cicada_player.pitch_scale = lerpf(1.0, 0.94, _ambience_indoors)
		if not _ambient_cicada_player.playing:
			_ambient_cicada_player.play()

	if is_instance_valid(_ambient_water_player):
		_ambient_water_player.stream_paused = false
		_ambient_water_player.volume_db = clampf(water_db, -80.0, 0.0)
		_ambient_water_player.pitch_scale = lerpf(1.0, 0.88, _ambience_indoors)
		if not _ambient_water_player.playing:
			_ambient_water_player.play()


func _cleanup_ambience_players() -> void:
	_ambience_active = false
	var list := [_ambient_breeze_player, _ambient_cicada_player, _ambient_water_player]
	_ambient_breeze_player = null
	_ambient_cicada_player = null
	_ambient_water_player = null
	for p in list:
		if is_instance_valid(p):
			p.stop()
			p.stream = null
			p.queue_free()
	_ambient_breeze_stream = null
	_ambient_cicada_stream = null
	_ambient_water_stream = null


func play_sfx(
	sfx_id: String,
	world_pos: Vector3 = Vector3.ZERO,
	volume_db: float = 0.0,
	pitch_scale: float = 1.0,
	force_2d: bool = false
) -> void:
	if _muted or _master_volume_linear <= 0.001:
		return
	var canonical := _resolve_id(sfx_id)
	if canonical == "grapple_zip":
		start_grapple_winch(16.0 * clampf(pitch_scale, 0.7, 1.8))
		return
	if canonical == "magic_channel_loop":
		start_magic_channel(pitch_scale > 1.08)
		return
	var raw_stream: Variant = _samples.get(canonical, null)
	if not is_instance_valid(raw_stream) or not (raw_stream is AudioStreamWAV):
		return
	var stream := raw_stream as AudioStreamWAV

	# Tiny dedup window prevents double-fire when both gameplay event + explicit sfx_requested fire
	var now_ms := Time.get_ticks_msec()
	if _last_play_msec.size() > 64:
		var stale_keys: Array = []
		for k in _last_play_msec.keys():
			if now_ms - int(_last_play_msec[k]) > 1500:
				stale_keys.append(k)
		for k in stale_keys:
			_last_play_msec.erase(k)
	var dedup_key := "%s_%d_%d" % [canonical, int(round(world_pos.x * 0.5)), int(round(world_pos.z * 0.5))]
	var min_gap_ms := 45 if canonical in ["rifle_fire", "hitmarker", "footstep"] else 85
	if _last_play_msec.has(dedup_key) and (now_ms - int(_last_play_msec[dedup_key])) < min_gap_ms:
		return
	_last_play_msec[dedup_key] = now_ms

	var jitter_pitch := clampf(pitch_scale * randf_range(0.95, 1.05), 0.5, 2.0)
	var use_2d := force_2d or world_pos == Vector3.ZERO or FORCE_2D_IDS.has(canonical)

	if use_2d:
		var p2d := _acquire_2d_player()
		p2d.stream = stream
		p2d.volume_db = clampf(volume_db, -40.0, 12.0)
		p2d.pitch_scale = jitter_pitch
		p2d.play()
	else:
		var p3d := _acquire_3d_player()
		p3d.global_position = world_pos
		p3d.stream = stream
		p3d.volume_db = clampf(volume_db, -40.0, 14.0)
		p3d.pitch_scale = jitter_pitch
		_configure_3d_spatial_profile(p3d, canonical)
		p3d.play()


func _configure_3d_spatial_profile(p3d: AudioStreamPlayer3D, canonical: String) -> void:
	match canonical:
		"building_collapse":
			p3d.unit_size = 34.0
			p3d.max_distance = 260.0
			p3d.attenuation_filter_cutoff_hz = 3400.0
			p3d.attenuation_filter_db = -18.0
			p3d.max_db = 8.0
		"building_stress_creak":
			p3d.unit_size = 28.0
			p3d.max_distance = 220.0
			p3d.attenuation_filter_cutoff_hz = 4000.0
			p3d.attenuation_filter_db = -18.0
			p3d.max_db = 7.0
		"explosion", "debris_crush", "headshot_crush", "ground_crater", "supply_landed":
			p3d.unit_size = 22.0
			p3d.max_distance = 210.0
			p3d.attenuation_filter_cutoff_hz = 4600.0
			p3d.attenuation_filter_db = -18.0
			p3d.max_db = 6.0
		"sniper_fire":
			p3d.unit_size = 18.0
			p3d.max_distance = 220.0
			p3d.attenuation_filter_cutoff_hz = 6800.0
			p3d.attenuation_filter_db = -16.0
			p3d.max_db = 6.0
		"rifle_fire", "shotgun_fire", "magic_cast", "wall_deploy", "glass_penetration", "supply_pickup", "updraft_whoosh":
			p3d.unit_size = 13.0
			p3d.max_distance = 155.0
			p3d.attenuation_filter_cutoff_hz = 5400.0
			p3d.attenuation_filter_db = -20.0
			p3d.max_db = 4.5
		"brick_crumble", "glass_shatter", "wood_snap", "actor_death", "canister_fuse":
			p3d.unit_size = 9.5
			p3d.max_distance = 90.0
			p3d.attenuation_filter_cutoff_hz = 4800.0
			p3d.attenuation_filter_db = -22.0
			p3d.max_db = 3.0
		"footstep", "land", "slide_scrape", "reload", "reload_complete", "sniper_bolt", "grapple_fire", "grapple_attach", "grapple_detach", "grapple_vault":
			p3d.unit_size = 6.5
			p3d.max_distance = 48.0
			p3d.attenuation_filter_cutoff_hz = 6200.0
			p3d.attenuation_filter_db = -24.0
			p3d.max_db = 2.0
		_:
			p3d.unit_size = 7.5
			p3d.max_distance = 60.0
			p3d.attenuation_filter_cutoff_hz = 4800.0
			p3d.attenuation_filter_db = -24.0
			p3d.max_db = 2.5


func _resolve_id(raw_id: String) -> String:
	var key := raw_id.strip_edges().to_lower()
	if _samples.has(key):
		return key
	if ALIASES.has(key):
		return str(ALIASES[key])
	return "impact_brick"


# ---------------------------------------------------------------------------
# Event Callbacks
# ---------------------------------------------------------------------------
func _on_sfx_requested(sfx_id: String, world_pos: Vector3, volume_db: float, pitch_scale: float) -> void:
	play_sfx(sfx_id, world_pos, volume_db, pitch_scale)


func _on_weapon_fired(
	shooter: Variant,
	weapon_id: String,
	_muzzle_pos: Vector3,
	hit_pos: Vector3,
	_hit_normal: Vector3,
	hit_surface: String
) -> void:
	_last_shot_msec = Time.get_ticks_msec()
	_last_shot_weapon_id = weapon_id.to_lower()
	var is_local_player := is_instance_valid(shooter) and shooter is Node and (shooter as Node).is_in_group("player")
	if is_local_player and _last_shot_weapon_id == "sniper":
		_pending_sniper_bolt_timer = 0.28
	if hit_surface.to_lower().contains("glass") and hit_pos != Vector3.ZERO:
		play_sfx("glass_penetration", hit_pos, -1.5, randf_range(0.95, 1.08))


func _on_weapon_changed(_weapon_id: String, _weapon_name: String, _slot: int) -> void:
	_pending_sniper_bolt_timer = -1.0


func _on_ammo_changed(_mag: int, _mag_max: int, _reserve: int, is_reloading: bool) -> void:
	if is_reloading:
		_pending_sniper_bolt_timer = -1.0


func _on_player_spawned_or_respawned(_player: Variant) -> void:
	_last_player_hp = -1.0
	_regen_chime_played = false
	_regen_suppress_until_msec = Time.get_ticks_msec() + 300
	_pending_sniper_bolt_timer = -1.0


func _on_player_health_changed(current_hp: float, max_hp: float) -> void:
	if _last_player_hp < 0.0:
		_last_player_hp = current_hp
		return
	var now_ms := Time.get_ticks_msec()
	if current_hp < _last_player_hp - 0.05:
		_regen_chime_played = false
	elif (
		now_ms > _regen_suppress_until_msec
		and current_hp > _last_player_hp + 0.001
		and current_hp < max_hp
		and (current_hp - _last_player_hp) < 15.0
		and not _regen_chime_played
	):
		play_sfx("armor_regen_tick", Vector3.ZERO, -5.5, 1.0, true)
		_regen_chime_played = true
	if current_hp >= max_hp - 0.01 or current_hp <= 0.0:
		_regen_chime_played = false
	_last_player_hp = current_hp


func _on_explosion_requested(pos: Vector3, _r: float, _sd: float, _imp: float, _src: Variant, _w: String) -> void:
	play_sfx("explosion", pos, 4.0, randf_range(0.92, 1.06))


func _on_bomb_detonated(pos: Vector3, _normal: Vector3, _radius: float, _shooter: Variant) -> void:
	play_sfx("explosion", pos, 4.0, randf_range(0.92, 1.06))


func _on_bomb_launched(origin: Vector3, _direction: Vector3, _shooter: Variant) -> void:
	play_sfx("magic_cast", origin, 3.0, 1.0)


func _on_blocks_destroyed(_bid: String, count: int, center: Vector3, material_type: String) -> void:
	var m := material_type.to_lower()
	if m.contains("glass"):
		var recent_sniper := (_last_shot_weapon_id == "sniper") and ((Time.get_ticks_msec() - _last_shot_msec) <= 60)
		if recent_sniper:
			play_sfx("glass_penetration", center, 0.5, randf_range(0.96, 1.08))
		else:
			play_sfx("glass_shatter", center, 0.5, randf_range(0.94, 1.12))
	elif m.contains("wood"):
		play_sfx("wood_snap", center, 0.0, randf_range(0.95, 1.08))
	else:
		var boost := clampf(float(count) * 0.25, 0.0, 3.5)
		play_sfx("brick_crumble", center, -1.5 + boost, randf_range(0.90, 1.08))


func _on_structural_collapse(_bid: String, _count: int, center: Vector3) -> void:
	play_sfx("brick_crumble", center, 3.0, 0.80)


func _on_building_collapsed(_bid: String, _wing_id: String, center: Vector3, intensity: float) -> void:
	var boost := clampf((intensity - 1.0) * 3.0, -1.5, 4.0)
	play_sfx("building_collapse", center, 5.5 + boost, randf_range(0.90, 1.02))


func _on_building_collapsed_directional(_bid: String, _wing_id: String, center: Vector3, _collapse_dir: Vector3, intensity: float) -> void:
	var boost := clampf((intensity - 1.0) * 3.0, -1.5, 4.0)
	play_sfx("building_collapse", center, 5.5 + boost, randf_range(0.90, 1.02))


func _on_ground_crater_requested(center: Vector3, _radius: float, _depth: float, _surface_type: String) -> void:
	play_sfx("ground_crater", center, 3.0, randf_range(0.92, 1.08))


func _on_tree_felled(_tid: String, base_pos: Vector3, _dir: Vector3, _attacker: Variant) -> void:
	play_sfx("wood_snap", base_pos, 2.5, 0.88)


func _on_debris_crush_impact(_v: Variant, _d: Variant, dmg: float, impact_pos: Vector3, _att: Variant) -> void:
	play_sfx("debris_crush", impact_pos, 4.5, randf_range(0.92, 1.04))
	if dmg >= 70.0:
		play_sfx("headshot_crush", impact_pos, -2.5, randf_range(0.94, 1.04))


func _on_hit_marker(is_headshot: bool, is_kill: bool, _damage: float) -> void:
	if is_kill and is_headshot:
		play_sfx("headshot_crush", Vector3.ZERO, -1.0, 1.02, true)
		play_sfx("kill_confirm", Vector3.ZERO, -2.0, 1.0, true)
	elif is_kill:
		play_sfx("kill_confirm", Vector3.ZERO, -1.0, 1.0, true)
	elif is_headshot:
		play_sfx("headshot", Vector3.ZERO, -0.5, 1.0, true)
	else:
		play_sfx("hitmarker", Vector3.ZERO, -2.5, 1.0, true)


func _on_skill_toggled(is_equipped: bool) -> void:
	if is_equipped:
		_pending_sniper_bolt_timer = -1.0
		play_sfx("magic_equip", Vector3.ZERO, 3.5, 1.0, true)
		start_magic_channel(false)
	else:
		stop_magic_channel()
		play_sfx("skill_toggle", Vector3.ZERO, -3.5, 0.88, true)


func _on_barrier_equip_toggled(is_equipped: bool) -> void:
	if is_equipped:
		_pending_sniper_bolt_timer = -1.0


func _on_magic_channel_changed(active: bool, aiming: bool) -> void:
	if active:
		start_magic_channel(aiming)
	else:
		stop_magic_channel()


func _on_ads_changed(is_ads: bool, _target_fov: float) -> void:
	if _magic_channel_active:
		_magic_channel_aiming = is_ads


func _on_player_died_stop_loops(_killer: String, _weapon: String) -> void:
	_pending_sniper_bolt_timer = -1.0
	_last_player_hp = -1.0
	_regen_chime_played = false
	stop_grapple_winch()
	stop_magic_channel()


func _on_grapple_fired(origin: Vector3, target: Vector3, attached: bool) -> void:
	play_sfx("grapple_fire", origin, 0.5, 1.0)
	if attached:
		play_sfx("grapple_attach", target, 2.0, 1.0)
		start_grapple_winch(16.0)


func _on_grapple_state_changed(state: String, _anchor_pos: Vector3, _cooldown_ratio: float) -> void:
	var s := state.to_lower()
	if s in ["pulling", "active", "swinging", "reeling"]:
		if not _grapple_winch_active:
			start_grapple_winch(18.0)
	elif _grapple_winch_active:
		stop_grapple_winch()


func _on_grapple_released() -> void:
	stop_grapple_winch()
	play_sfx("grapple_detach", Vector3.ZERO, -1.5, 1.0, true)


func _on_match_paused(is_paused: bool) -> void:
	_match_paused = is_paused
	_sync_ambience_player_levels()


func _on_impact_sfx(pos: Vector3, _normal: Vector3, surface_type: String, _scale: float) -> void:
	var s := surface_type.to_lower()
	if s.contains("glass"):
		play_sfx("glass_shatter", pos, -2.0, randf_range(0.95, 1.15))
	elif s.contains("metal") or s.contains("steel"):
		play_sfx("impact_metal", pos, -4.0, randf_range(0.92, 1.18))
	elif s.contains("wood"):
		play_sfx("wood_snap", pos, -6.0, randf_range(1.1, 1.3))
	elif s.contains("flesh") or s.contains("armor") or s.contains("bot") or s.contains("player"):
		play_sfx("impact_flesh", pos, -4.0, 1.0)
	else:
		play_sfx("impact_brick", pos, -6.5, randf_range(0.88, 1.14))


# ---------------------------------------------------------------------------
# Pooled Player Setup
# ---------------------------------------------------------------------------
func _build_player_pools() -> void:
	for i in range(POOL_3D_SIZE):
		var p3 := AudioStreamPlayer3D.new()
		p3.name = "SpatialAudio3D_%d" % i
		p3.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p3.unit_size = 12.0
		p3.max_distance = 140.0
		p3.max_db = 8.0
		p3.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		add_child(p3)
		_pool_3d.append(p3)

	for i in range(POOL_2D_SIZE):
		var p2 := AudioStreamPlayer.new()
		p2.name = "LocalAudio2D_%d" % i
		add_child(p2)
		_pool_2d.append(p2)

	# Dedicated controllable looping player for motorized high-torque grapple winch
	_grapple_winch_player = AudioStreamPlayer.new()
	_grapple_winch_player.name = "GrappleWinchLoop"
	var raw_winch: Variant = _samples.get("grapple_zip", null)
	if is_instance_valid(raw_winch) and raw_winch is AudioStreamWAV:
		_grapple_winch_player.stream = raw_winch as AudioStreamWAV
	_grapple_winch_player.volume_db = -6.0
	add_child(_grapple_winch_player)

	# Dedicated controllable looping player for ambient quantum-arcane channeling hum
	_magic_channel_player = AudioStreamPlayer.new()
	_magic_channel_player.name = "MagicChannelLoop"
	var raw_magic: Variant = _samples.get("magic_channel_loop", null)
	if is_instance_valid(raw_magic) and raw_magic is AudioStreamWAV:
		_magic_channel_player.stream = raw_magic as AudioStreamWAV
	_magic_channel_player.volume_db = -6.0
	add_child(_magic_channel_player)

	# Pre-allocated stereo summer ambient soundscape loop players
	_ambient_breeze_player = AudioStreamPlayer.new()
	_ambient_breeze_player.name = "AmbientSummerBreeze"
	_ambient_breeze_player.stream = _ambient_breeze_stream
	_ambient_breeze_player.volume_db = -80.0
	add_child(_ambient_breeze_player)

	_ambient_cicada_player = AudioStreamPlayer.new()
	_ambient_cicada_player.name = "AmbientSummerCicadas"
	_ambient_cicada_player.stream = _ambient_cicada_stream
	_ambient_cicada_player.volume_db = -80.0
	add_child(_ambient_cicada_player)

	_ambient_water_player = AudioStreamPlayer.new()
	_ambient_water_player.name = "AmbientWaterShimmer"
	_ambient_water_player.stream = _ambient_water_stream
	_ambient_water_player.volume_db = -80.0
	add_child(_ambient_water_player)


func _acquire_3d_player() -> AudioStreamPlayer3D:
	for i in range(POOL_3D_SIZE):
		var idx := (_cursor_3d + i) % POOL_3D_SIZE
		if not _pool_3d[idx].playing:
			_cursor_3d = (idx + 1) % POOL_3D_SIZE
			return _pool_3d[idx]
	var stolen := _pool_3d[_cursor_3d]
	_cursor_3d = (_cursor_3d + 1) % POOL_3D_SIZE
	return stolen


func _acquire_2d_player() -> AudioStreamPlayer:
	for i in range(POOL_2D_SIZE):
		var idx := (_cursor_2d + i) % POOL_2D_SIZE
		if not _pool_2d[idx].playing:
			_cursor_2d = (idx + 1) % POOL_2D_SIZE
			return _pool_2d[idx]
	var stolen := _pool_2d[_cursor_2d]
	_cursor_2d = (_cursor_2d + 1) % POOL_2D_SIZE
	return stolen


# ---------------------------------------------------------------------------
# Procedural 16-Bit PCM Synthesizer (Fast Startup, Zero External Assets)
# ---------------------------------------------------------------------------
func _build_all_samples() -> void:
	_samples["rifle_fire"] = _synth_rifle()
	_samples["shotgun_fire"] = _synth_shotgun()
	_samples["sniper_fire"] = _synth_sniper()
	_samples["sniper_bolt"] = _synth_sniper_bolt()
	_samples["reload"] = _synth_reload(false)
	_samples["reload_complete"] = _synth_reload(true)
	_samples["empty_click"] = _synth_click(0.055, 1950.0)
	_samples["grapple_fire"] = _synth_grapple_fire()
	_samples["grapple_attach"] = _synth_grapple_attach()
	_samples["grapple_zip"] = _synth_grapple_winch_loop()
	_samples["grapple_detach"] = _synth_grapple_detach()
	_samples["grapple_vault"] = _synth_grapple_vault()
	_samples["magic_equip"] = _synth_magic_equip()
	_samples["magic_channel_loop"] = _synth_magic_channel_loop()
	_samples["magic_cast"] = _synth_magic_cast()
	_samples["wall_equip"] = _synth_wall_equip()
	_samples["wall_deploy"] = _synth_wall_deploy()
	_samples["explosion"] = _synth_explosion()
	_samples["brick_crumble"] = _synth_brick_crumble()
	_samples["building_collapse"] = _synth_building_collapse()
	_samples["building_stress_creak"] = _synth_building_stress_creak()
	_samples["ground_crater"] = _synth_ground_crater()
	_samples["glass_shatter"] = _synth_glass_shatter()
	_samples["glass_penetration"] = _synth_glass_penetration()
	_samples["wood_snap"] = _synth_wood_snap()
	_samples["debris_crush"] = _synth_debris_crush()
	_samples["headshot_crush"] = _synth_headshot_crush()
	_samples["actor_death"] = _synth_actor_death()
	_samples["impact_brick"] = _synth_impact_brick()
	_samples["impact_metal"] = _synth_impact_metal()
	_samples["impact_flesh"] = _synth_impact_flesh()
	_samples["footstep"] = _synth_footstep(false)
	_samples["land"] = _synth_footstep(true)
	_samples["hitmarker"] = _synth_hitmarker()
	_samples["headshot"] = _synth_headshot()
	_samples["kill_confirm"] = _synth_kill_confirm()
	_samples["armor_regen_tick"] = _synth_armor_regen_tick()
	_samples["skill_toggle"] = _synth_skill_toggle()
	_samples["slide_scrape"] = _synth_slide_scrape()
	_samples["updraft_whoosh"] = _synth_updraft_whoosh()
	_samples["supply_inbound"] = _synth_supply_inbound()
	_samples["supply_landed"] = _synth_supply_landed()
	_samples["supply_pickup"] = _synth_supply_pickup()
	_samples["canister_fuse"] = _synth_canister_fuse()
	_samples["point_capture"] = _synth_point_capture()
	_samples["multi_kill"] = _synth_accolade_sting("multi_kill")
	_samples["killstreak"] = _synth_accolade_sting("killstreak")
	_samples["medal"] = _synth_accolade_sting("medal")

	_ambient_breeze_stream = _synth_ambient_breeze_stereo()
	_ambient_cicada_stream = _synth_ambient_cicada_stereo()
	_ambient_water_stream = _synth_ambient_water_stereo()


func _apply_fade_envelope(buf: PackedFloat32Array, fade_in_ms: float = 1.5, fade_out_ms: float = 10.0) -> void:
	var n := buf.size()
	if n <= 2:
		return
	var fi := mini(int(round(fade_in_ms * 0.001 * float(MIX_RATE))), n / 3)
	var fo := mini(int(round(fade_out_ms * 0.001 * float(MIX_RATE))), n / 2)
	for i in range(fi):
		var w := 0.5 - 0.5 * cos(PI * float(i) / float(maxi(fi, 1)))
		buf[i] *= w
	for i in range(fo):
		var w := 0.5 - 0.5 * cos(PI * float(i) / float(maxi(fo, 1)))
		buf[n - 1 - i] *= w


func _pack_pcm16(buf: PackedFloat32Array, is_loop: bool = false, fade_in_ms: float = 1.5, fade_out_ms: float = 10.0) -> AudioStreamWAV:
	if not is_loop:
		_apply_fade_envelope(buf, fade_in_ms, fade_out_ms)
	var n := buf.size()
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in range(n):
		var s := clampi(int(round(clampf(buf[i], -1.0, 1.0) * 32767.0)), -32768, 32767)
		bytes[i * 2] = s & 0xFF
		bytes[i * 2 + 1] = (s >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.data = bytes
	return wav


func _pack_pcm16_stereo(left: PackedFloat32Array, right: PackedFloat32Array, loop_seamless: bool = true) -> AudioStreamWAV:
	var n := mini(left.size(), right.size())
	var bytes := PackedByteArray()
	bytes.resize(n * 4)
	for i in range(n):
		var sl := clampi(int(round(clampf(left[i], -1.0, 1.0) * 32767.0)), -32768, 32767)
		var sr := clampi(int(round(clampf(right[i], -1.0, 1.0) * 32767.0)), -32768, 32767)
		var off := i * 4
		bytes[off] = sl & 0xFF
		bytes[off + 1] = (sl >> 8) & 0xFF
		bytes[off + 2] = sr & 0xFF
		bytes[off + 3] = (sr >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = true
	wav.data = bytes
	if loop_seamless:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = n
	return wav


func _rng_noise(rng: RandomNumberGenerator) -> float:
	return rng.randf_range(-1.0, 1.0)


func _synth_rifle() -> AudioStreamWAV:
	var dur := 0.24
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 101
	var lp := 0.0
	var phase := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.28)
		var hp := wn - lp
		var crack := hp * exp(-t * 48.0) * 0.95
		var freq := lerpf(260.0, 62.0, minf(t * 14.0, 1.0))
		phase += TAU * freq / float(MIX_RATE)
		var body := sin(phase) * exp(-t * 24.0) * 0.72
		var tail := lp * exp(-t * 12.5) * 0.42
		var slap := lp * exp(-absf(t - 0.085) * 55.0) * 0.16
		buf[i] = tanh((crack + body + tail + slap) * 1.65) * 0.88
	return _pack_pcm16(buf)


func _synth_shotgun() -> AudioStreamWAV:
	var dur := 0.46
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 202
	var lp := 0.0
	var lp2 := 0.0
	var phase := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.22)
		lp2 = lerpf(lp2, lp, 0.12)
		var freq := lerpf(155.0, 34.0, minf(t * 9.0, 1.0))
		phase += TAU * freq / float(MIX_RATE)
		var boom := sin(phase) * exp(-t * 11.0) * 1.05
		var blast := (wn * 0.55 + lp * 0.85 + lp2 * 0.6) * exp(-t * 10.5)
		# Crisp mechanical pump-rack sound around t=0.25..0.38s
		var pump := 0.0
		if t > 0.23:
			var pt := t - 0.23
			pump = (wn - lp) * (exp(-absf(pt - 0.025) * 140.0) + exp(-absf(pt - 0.11) * 140.0)) * 0.34
		buf[i] = tanh((boom + blast + pump) * 1.55) * 0.94
	return _pack_pcm16(buf)


## High-powered 7.62/.338 supersonic sniper rifle crack + deep chest punch + plaza tail echo
func _synth_sniper() -> AudioStreamWAV:
	var dur := 0.48
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 209
	var lp := 0.0
	var lp2 := 0.0
	var phase := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.24)
		lp2 = lerpf(lp2, lp, 0.10)
		var hp := wn - lp
		var crack := hp * exp(-t * 36.0) * 1.15
		var freq := lerpf(195.0, 38.0, minf(t * 11.0, 1.0))
		phase += TAU * freq / float(MIX_RATE)
		var punch := sin(phase) * exp(-t * 13.5) * 1.12
		var echo := (lp * 0.65 + lp2 * 0.72) * exp(-t * 6.8) * 0.68
		buf[i] = tanh((crack + punch + echo) * 1.60) * 0.94
	return _pack_pcm16(buf, false, 0.6, 16.0)


## Crisp mechanical bolt-action lift-pull-lock cycling click/latch for CS/LR4
func _synth_sniper_bolt() -> AudioStreamWAV:
	var dur := 0.28
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 211
	var lp := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.22)
		var hp := wn - lp
		var lift := (sin(TAU * 1860.0 * t) * 0.52 + sin(TAU * 3120.0 * t) * 0.32 + hp * 0.48) * exp(-absf(t - 0.025) * 155.0) * 0.64
		var slide := (sin(TAU * 1280.0 * t) * 0.40 + hp * 0.56) * exp(-absf(t - 0.115) * 110.0) * 0.48
		var lock := (sin(TAU * 2280.0 * t) * 0.55 + sin(TAU * 3540.0 * t) * 0.30 + hp * 0.42) * exp(-absf(t - 0.210) * 165.0) * 0.70
		buf[i] = tanh((lift + slide + lock) * 1.35) * 0.86
	return _pack_pcm16(buf, false, 1.0, 12.0)


func _synth_reload(is_complete: bool) -> AudioStreamWAV:
	var dur := 0.28
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 303 if is_complete else 304
	var t1 := 0.03
	var t2 := 0.14 if is_complete else 0.12
	var f1 := 1450.0 if is_complete else 980.0
	var f2 := 2250.0 if is_complete else 1380.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var c1 := (sin(TAU * f1 * t) * 0.5 + _rng_noise(rng) * 0.5) * exp(-absf(t - t1) * 140.0)
		var c2 := (sin(TAU * f2 * t) * 0.55 + _rng_noise(rng) * 0.45) * exp(-absf(t - t2) * 115.0)
		buf[i] = clampf((c1 + c2) * 0.72, -1.0, 1.0)
	return _pack_pcm16(buf)


func _synth_click(dur: float, freq: float) -> AudioStreamWAV:
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 355
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		buf[i] = (sin(TAU * freq * t) * 0.6 + _rng_noise(rng) * 0.4) * exp(-t * 95.0) * 0.55
	return _pack_pcm16(buf)


## Punchy compressed-CO2 pneumatic launch thump + spring latch clank + steel wire unspooling whizz
func _synth_grapple_fire() -> AudioStreamWAV:
	var dur := 0.42
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 404
	var phase_thump := 0.0
	var phase_wire := 0.0
	var lp := 0.0
	var lp2 := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.28)
		lp2 = lerpf(lp2, lp, 0.12)
		# 1. Compressed CO2 chamber kick + tight pneumatic air jet
		var f_thump := lerpf(165.0, 44.0, minf(t * 11.0, 1.0))
		phase_thump += TAU * f_thump / float(MIX_RATE)
		var co2_kick := sin(phase_thump) * exp(-t * 24.0) * 0.85
		var co2_hiss := (wn - lp2) * exp(-t * 16.0) * 0.62
		# 2. Crisp steel spring-latch release clank at t=0.014s
		var latch := (sin(TAU * 1420.0 * t) * 0.55 + sin(TAU * 2540.0 * t) * 0.40) * exp(-absf(t - 0.014) * 140.0) * 0.65
		# 3. High-speed braided steel wire unspooling whizz (AM gear tooth ripple)
		var f_wire := lerpf(820.0, 2450.0, minf(t * 2.8, 1.0))
		phase_wire += TAU * f_wire / float(MIX_RATE)
		var spool_env := clampf((t - 0.015) / 0.025, 0.0, 1.0) * exp(-maxf(t - 0.04, 0.0) * 6.4)
		var whizz := (sin(phase_wire) * 0.35 + (wn - lp) * 0.45) * (0.55 + 0.45 * sin(TAU * 68.0 * t)) * spool_env * 0.58
		buf[i] = tanh((co2_kick + co2_hiss + latch + whizz) * 1.45) * 0.90
	return _pack_pcm16(buf)


## Hardened-steel piton biting masonry CLANG + concrete crack + sharp 3-prong lock CLICK-CLACK
func _synth_grapple_attach() -> AudioStreamWAV:
	var dur := 0.38
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 405
	var lp := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.24)
		# 1. Heavy steel-on-masonry impact CLANG (rich inharmonic metallic partials)
		var clang := (
			sin(TAU * 790.0 * t) * 0.48
			+ sin(TAU * 1315.0 * t) * 0.40
			+ sin(TAU * 2120.0 * t) * 0.32
			+ sin(TAU * 3290.0 * t) * 0.20
		) * exp(-t * 15.5)
		# 2. Masonry piton bite crunch
		var bite := (wn * 0.6 + lp * 0.7) * exp(-t * 48.0) * 0.85
		# 3. Sharp 3-prong mechanical lock CLICK (0.062s) - CLACK (0.112s)
		var click1 := (sin(TAU * 1950.0 * t) * 0.55 + sin(TAU * 3420.0 * t) * 0.35 + (wn - lp) * 0.45) * exp(-absf(t - 0.062) * 150.0) * 0.62
		var click2 := (sin(TAU * 1620.0 * t) * 0.55 + sin(TAU * 2890.0 * t) * 0.35 + (wn - lp) * 0.45) * exp(-absf(t - 0.112) * 130.0) * 0.72
		buf[i] = tanh((clang + bite + click1 + click2) * 1.50) * 0.92
	return _pack_pcm16(buf)


## Seamless loopable motorized high-torque winch reel-in (gear whine + steel tension creak + wind rush)
func _synth_grapple_winch_loop() -> AudioStreamWAV:
	var dur := 0.80
	var n := int(dur * MIX_RATE)
	var xf := mini(440, n / 8)
	var raw := PackedFloat32Array()
	raw.resize(n + xf)
	var rng := RandomNumberGenerator.new()
	rng.seed = 406
	var lp := 0.0
	var lp2 := 0.0
	# Exact integer cycles across dur=0.80s with zero-slope cos phase at loop seam
	var f_motor := 240.0 # 192 cycles in 0.8s
	var f_gear := 35.0   # 28 cycles in 0.8s
	var f_cable := 880.0 # 704 cycles in 0.8s
	for i in range(n + xf):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.08)
		lp2 = lerpf(lp2, lp, 0.04)
		var tooth_mod := 0.72 + 0.28 * cos(TAU * f_gear * t)
		var motor := (
			cos(TAU * f_motor * t) * 0.34
			+ cos(TAU * f_motor * 2.0 * t) * 0.22
			+ cos(TAU * f_motor * 3.0 * t) * 0.12
		) * tooth_mod
		var tension := cos(TAU * f_cable * t) * (0.12 + 0.08 * cos(TAU * 5.0 * t))
		var wind := lp2 * 0.90 * (0.85 + 0.15 * cos(TAU * 2.5 * t))
		raw[i] = tanh((motor + tension + wind) * 1.25) * 0.72
	# True overlap crossfade: buf[0] = raw[n] directly follows buf[n-1] = raw[n-1]
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		buf[i] = raw[i]
	for k in range(xf):
		var w := 0.5 - 0.5 * cos(PI * float(k) / float(xf))
		buf[k] = lerpf(raw[n + k], raw[k], w)
	var wav := _pack_pcm16(buf, true)
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = n
	return wav


## Crisp mechanical clutch release CHK-TSSH + quick braided cable retract
func _synth_grapple_detach() -> AudioStreamWAV:
	var dur := 0.26
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 407
	var lp := 0.0
	var phase := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.25)
		var chk := (sin(TAU * 1720.0 * t) * 0.5 + sin(TAU * 3100.0 * t) * 0.35 + wn * 0.4) * exp(-absf(t - 0.015) * 160.0) * 0.72
		var tssh := (wn - lp) * clampf((t - 0.02) / 0.02, 0.0, 1.0) * exp(-maxf(t - 0.04, 0.0) * 15.0) * 0.62
		var f_ret := lerpf(1650.0, 520.0, clampf(t / dur, 0.0, 1.0))
		phase += TAU * f_ret / float(MIX_RATE)
		var retract := sin(phase) * exp(-t * 14.0) * 0.22
		buf[i] = tanh((chk + tssh + retract) * 1.4) * 0.82
	return _pack_pcm16(buf)


## Punchy pneumatic rooftop vault air-burst when slingshotting with Space
func _synth_grapple_vault() -> AudioStreamWAV:
	var dur := 0.38
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 408
	var lp := 0.0
	var phase_sub := 0.0
	var phase_up := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.20)
		var f_sub := lerpf(130.0, 36.0, minf(t * 9.0, 1.0))
		phase_sub += TAU * f_sub / float(MIX_RATE)
		var kick := sin(phase_sub) * exp(-t * 15.0) * 0.92
		var f_up := lerpf(340.0, 1280.0, clampf(t / 0.28, 0.0, 1.0))
		phase_up += TAU * f_up / float(MIX_RATE)
		var boost := sin(phase_up) * exp(-t * 8.5) * 0.36
		var air := (wn * 0.45 + lp * 0.75) * clampf(t / 0.02, 0.0, 1.0) * exp(-t * 7.8) * 0.85
		buf[i] = tanh((kick + boost + air) * 1.45) * 0.90
	return _pack_pcm16(buf)


## Bold, resonant arcane charge-up surge + rich harmonic chord + plasma crackle when entering Q Bomb Ready State
func _synth_magic_equip() -> AudioStreamWAV:
	var dur := 0.54
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 511
	var lp := 0.0
	var sweep_phase := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.24)
		var f_sweep := lerpf(92.0, 210.0, clampf(t / 0.26, 0.0, 1.0))
		sweep_phase += TAU * f_sweep / float(MIX_RATE)
		var swell := clampf(t / 0.032, 0.0, 1.0) * exp(-t * 4.0)
		var bass_charge := (sin(sweep_phase) * 0.62 + sin(sweep_phase * 2.0) * 0.36) * swell
		var chime := (
			sin(TAU * 587.33 * t) * 0.44 * exp(-t * 6.2)
			+ sin(TAU * 880.0 * t) * 0.40 * exp(-maxf(t - 0.022, 0.0) * 6.8) * (1.0 if t >= 0.022 else 0.0)
			+ sin(TAU * 1174.66 * t) * 0.34 * exp(-maxf(t - 0.050, 0.0) * 7.5) * (1.0 if t >= 0.050 else 0.0)
			+ sin(TAU * 1760.0 * t) * 0.24 * exp(-maxf(t - 0.075, 0.0) * 9.0) * (1.0 if t >= 0.075 else 0.0)
		)
		var plasma_hiss := (wn - lp) * clampf(t / 0.04, 0.0, 1.0) * exp(-t * 7.5) * 0.38
		buf[i] = tanh((bass_charge + chime + plasma_hiss) * 1.48) * 0.94
	return _pack_pcm16(buf)


## Full-bodied click-free seamless ambient quantum-arcane channeling hum (1.20s periodic loop)
func _synth_magic_channel_loop() -> AudioStreamWAV:
	var dur := 1.20
	var n := int(dur * MIX_RATE)
	var xf := mini(480, n / 8)
	var raw := PackedFloat32Array()
	raw.resize(n + xf)
	var rng := RandomNumberGenerator.new()
	rng.seed = 512
	var lp := 0.0
	var lp2 := 0.0
	# Exact integer cycles across dur=1.20s with zero-slope cos phase at loop seam
	var f_base := 110.0  # 132 cycles
	var f_fifth := 165.0 # 198 cycles
	var f_shimmer := 660.0 # 792 cycles
	var f_lfo := 2.5     # 3 cycles
	for i in range(n + xf):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.14)
		lp2 = lerpf(lp2, lp, 0.06)
		var pulse := 0.76 + 0.24 * cos(TAU * f_lfo * t)
		var pad := (
			cos(TAU * f_base * t) * 0.46
			+ cos(TAU * f_fifth * t) * 0.32
			+ cos(TAU * f_base * 2.0 * t) * 0.26
			+ cos(TAU * f_base * 3.0 * t) * 0.14
		) * pulse
		var crystal := (cos(TAU * f_shimmer * t) * 0.18 + cos(TAU * 990.0 * t) * 0.12) * (0.62 + 0.38 * cos(TAU * 5.0 * t))
		var air := (lp - lp2) * 0.34 * pulse
		raw[i] = tanh((pad + crystal + air) * 1.15) * 0.88
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		buf[i] = raw[i]
	for k in range(xf):
		var w := 0.5 - 0.5 * cos(PI * float(k) / float(xf))
		buf[k] = lerpf(raw[n + k], raw[k], w)
	var wav := _pack_pcm16(buf, true)
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = n
	return wav


## Crisp crystalline holo-prism lock chime when activating F Barrier Wall Preview
func _synth_wall_equip() -> AudioStreamWAV:
	var dur := 0.34
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var n1 := (sin(TAU * 523.25 * t) * 0.45 + sin(TAU * 1046.5 * t) * 0.30) * exp(-t * 11.0)
		var n2 := (sin(TAU * 783.99 * t) * 0.42 + sin(TAU * 1567.98 * t) * 0.28) * exp(-maxf(t - 0.045, 0.0) * 10.5) * (1.0 if t >= 0.045 else 0.0)
		var base := sin(TAU * 196.0 * t) * clampf(t / 0.025, 0.0, 1.0) * exp(-t * 9.0) * 0.38
		buf[i] = tanh((n1 + n2 + base) * 1.35) * 0.86
	return _pack_pcm16(buf)


## Solid tectonic crystallization slam + crystalline reinforcement ring when deploying Barrier Wall
func _synth_wall_deploy() -> AudioStreamWAV:
	var dur := 0.56
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 519
	var lp := 0.0
	var phase := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.18)
		var freq := lerpf(135.0, 38.0, clampf(t / 0.22, 0.0, 1.0))
		phase += TAU * freq / float(MIX_RATE)
		var thud := sin(phase) * exp(-t * 7.8) * 1.05
		var stone := (lp * 0.85 + wn * 0.45) * exp(-t * 12.0) * 0.72
		var crystal := (
			sin(TAU * 740.0 * t) * 0.36
			+ sin(TAU * 1110.0 * t) * 0.30
			+ sin(TAU * 1480.0 * t) * 0.22
		) * clampf(t / 0.015, 0.0, 1.0) * exp(-t * 6.4)
		buf[i] = tanh((thud + stone + crystal) * 1.48) * 0.92
	return _pack_pcm16(buf)


## Punchy arcane energy pulse + crystalline plasma discharge + airy sonic whip on LMB cast
func _synth_magic_cast() -> AudioStreamWAV:
	var dur := 0.44
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 505
	var lp := 0.0
	var phase_sub := 0.0
	var phase_arc := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.22)
		var f_sub := lerpf(210.0, 48.0, minf(t * 9.5, 1.0))
		phase_sub += TAU * f_sub / float(MIX_RATE)
		var pulse_kick := sin(phase_sub) * exp(-t * 16.0) * 0.88
		var f_arc := lerpf(1680.0, 440.0, minf(t * 4.2, 1.0))
		phase_arc += TAU * f_arc / float(MIX_RATE)
		var arc_zap := (sin(phase_arc) * 0.45 + sin(phase_arc * 1.5) * 0.25) * exp(-t * 12.5)
		var whip_env := clampf(t / 0.025, 0.0, 1.0) * exp(-t * 7.2)
		var whip := ((wn - lp) * 0.65 + lp * 0.55) * whip_env * 0.78
		buf[i] = tanh((pulse_kick + arc_zap + whip) * 1.42) * 0.90
	return _pack_pcm16(buf)


## Tight, punchy arcane-kinetic demolition crack + bass thump tailored to 3.8m surgical blast
func _synth_explosion() -> AudioStreamWAV:
	var dur := 1.05
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 606
	var lp1 := 0.0
	var lp2 := 0.0
	var phase := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp1 = lerpf(lp1, wn, 0.16)
		lp2 = lerpf(lp2, lp1, 0.065)
		var freq := lerpf(112.0, 26.0, minf(t * 4.6, 1.0))
		phase += TAU * freq / float(MIX_RATE)
		var sub := sin(phase) * exp(-t * 5.2) * 1.10
		var arcane_snap := (sin(TAU * 1840.0 * t) * 0.35 + sin(TAU * 2760.0 * t) * 0.25) * exp(-t * 48.0)
		var crack := wn * exp(-t * 34.0) * 0.95
		var body := (lp1 * 0.68 + lp2 * 1.02) * exp(-t * 4.2)
		var crackle := 0.0
		if t > 0.16 and rng.randf() > 0.972:
			crackle = _rng_noise(rng) * exp(-(t - 0.16) * 3.4) * 0.36
		buf[i] = tanh((sub + arcane_snap + crack + body + crackle) * 1.50) * 0.94
	return _pack_pcm16(buf)


func _synth_brick_crumble() -> AudioStreamWAV:
	var dur := 0.72
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 707
	var lp := 0.0
	var grain_env := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.18)
		if rng.randf() > 0.992:
			grain_env = rng.randf_range(0.55, 1.0)
		grain_env *= 0.988
		var env := exp(-t * 3.4)
		var clatter := (wn * 0.55 + lp * 0.45) * grain_env * env
		var rumble := lp * exp(-t * 4.5) * 0.52
		buf[i] = tanh((clatter + rumble) * 1.55) * 0.85
	return _pack_pcm16(buf)


func _synth_glass_shatter() -> AudioStreamWAV:
	var dur := 0.52
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 808
	var partials: Array[Vector3] = []
	for k in range(11):
		partials.append(Vector3(
			rng.randf_range(2600.0, 7400.0),
			rng.randf_range(0.0, 0.16),
			rng.randf_range(12.0, 28.0)
		))
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var acc := _rng_noise(rng) * exp(-t * 45.0) * 0.45
		for p in partials:
			if t >= p.y:
				var dt := t - p.y
				acc += sin(TAU * p.x * dt) * exp(-dt * p.z) * 0.16
		buf[i] = tanh(acc * 1.3) * 0.82
	return _pack_pcm16(buf, false, 0.8, 14.0)


## Supersonic projectile glass-piercing whistle + crisp high-frequency pane shatter
func _synth_glass_penetration() -> AudioStreamWAV:
	var dur := 0.48
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 812
	var partials: Array[Vector3] = []
	for k in range(10):
		partials.append(Vector3(
			rng.randf_range(3100.0, 7800.0),
			rng.randf_range(0.01, 0.14),
			rng.randf_range(14.0, 30.0)
		))
	var whistle_phase := 0.0
	var lp := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.30)
		var f_zip := lerpf(3900.0, 1850.0, clampf(t / 0.10, 0.0, 1.0))
		whistle_phase += TAU * f_zip / float(MIX_RATE)
		var whistle := sin(whistle_phase) * exp(-t * 28.0) * 0.48
		var crack := (wn - lp) * exp(-t * 44.0) * 0.62
		var shards := 0.0
		for p in partials:
			if t >= p.y:
				var dt := t - p.y
				shards += sin(TAU * p.x * dt) * exp(-dt * p.z) * 0.15
		buf[i] = tanh((whistle + crack + shards) * 1.38) * 0.86
	return _pack_pcm16(buf, false, 0.8, 14.0)


func _synth_wood_snap() -> AudioStreamWAV:
	var dur := 0.62
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 909
	var lp := 0.0
	var phase := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.25)
		var snap1 := (wn - lp * 0.4) * exp(-absf(t - 0.02) * 95.0) * 0.95
		var snap2 := (wn - lp * 0.3) * exp(-absf(t - 0.095) * 75.0) * 0.72
		var freq := lerpf(190.0, 52.0, minf(t * 4.0, 1.0))
		phase += TAU * freq / float(MIX_RATE)
		var thud := sin(phase) * exp(-absf(t - 0.32) * 14.0) * 0.65
		buf[i] = tanh((snap1 + snap2 + thud + lp * exp(-t * 6.0) * 0.3) * 1.45) * 0.86
	return _pack_pcm16(buf)


func _synth_debris_crush() -> AudioStreamWAV:
	var dur := 0.68
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1010
	var lp := 0.0
	var phase := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.12)
		var freq := lerpf(88.0, 24.0, minf(t * 5.2, 1.0))
		phase += TAU * freq / float(MIX_RATE)
		var slam := sin(phase) * exp(-t * 6.8) * 1.25
		var crunch := (wn * 0.65 + lp * 0.95) * exp(-t * 11.5) * 0.95
		buf[i] = tanh((slam + crunch) * 1.75) * 0.96
	return _pack_pcm16(buf, false, 1.0, 14.0)


## Metallic helmet crack + heavy visceral crunch for lethal headshot / crush layering
func _synth_headshot_crush() -> AudioStreamWAV:
	var dur := 0.24
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1014
	var lp := 0.0
	var phase := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.16)
		var crack := (sin(TAU * 2650.0 * t) * 0.46 + sin(TAU * 4120.0 * t) * 0.34) * exp(-t * 28.0)
		var f_sub := lerpf(115.0, 28.0, clampf(t / 0.14, 0.0, 1.0))
		phase += TAU * f_sub / float(MIX_RATE)
		var sub := sin(phase) * exp(-t * 13.0) * 0.92
		var crunch := (wn * 0.48 + lp * 0.72) * exp(-t * 20.0) * 0.75
		buf[i] = tanh((crack + sub + crunch) * 1.55) * 0.92
	return _pack_pcm16(buf, false, 0.6, 12.0)


## Tactical gear/vest thud + plate clack + body drop for defeated bots/players
func _synth_actor_death() -> AudioStreamWAV:
	var dur := 0.42
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1088
	var lp := 0.0
	var phase_hit := 0.0
	var phase_drop := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.18)
		var f_hit := lerpf(145.0, 42.0, minf(t * 9.0, 1.0))
		phase_hit += TAU * f_hit / float(MIX_RATE)
		var vest_thud := sin(phase_hit) * exp(-t * 18.0) * 0.85
		var gear1 := (sin(TAU * 920.0 * t) * 0.38 + sin(TAU * 1680.0 * t) * 0.26 + (wn - lp) * 0.40) * exp(-absf(t - 0.065) * 95.0) * 0.48
		var gear2 := (sin(TAU * 740.0 * t) * 0.35 + (wn - lp) * 0.35) * exp(-absf(t - 0.135) * 80.0) * 0.38
		var f_drop := lerpf(72.0, 28.0, clampf((t - 0.14) / 0.22, 0.0, 1.0))
		phase_drop += TAU * f_drop / float(MIX_RATE)
		var drop_env := clampf((t - 0.14) / 0.025, 0.0, 1.0) * exp(-maxf(t - 0.16, 0.0) * 11.0)
		var body_drop := (sin(phase_drop) * 0.72 + lp * 0.65) * drop_env * 0.82
		buf[i] = tanh((vest_thud + gear1 + gear2 + body_drop) * 1.42) * 0.88
	return _pack_pcm16(buf, false, 1.0, 16.0)


func _synth_impact_brick() -> AudioStreamWAV:
	var dur := 0.14
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1111
	var lp := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.32)
		buf[i] = tanh((wn * 0.55 + lp * 0.75) * exp(-t * 36.0) * 1.4) * 0.72
	return _pack_pcm16(buf)


func _synth_impact_metal() -> AudioStreamWAV:
	var dur := 0.22
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1212
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var ring := (sin(TAU * 2380.0 * t) * 0.5 + sin(TAU * 3640.0 * t) * 0.35) * exp(-t * 20.0)
		var ping := _rng_noise(rng) * exp(-t * 95.0) * 0.45
		buf[i] = clampf((ring + ping) * 0.72, -1.0, 1.0)
	return _pack_pcm16(buf)


func _synth_impact_flesh() -> AudioStreamWAV:
	var dur := 0.13
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1313
	var lp := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.15)
		var thud := sin(TAU * lerpf(160.0, 58.0, t / dur) * t) * exp(-t * 32.0) * 0.75
		buf[i] = tanh((thud + lp * exp(-t * 42.0) * 0.65) * 1.4) * 0.76
	return _pack_pcm16(buf)


func _synth_footstep(is_land: bool) -> AudioStreamWAV:
	var dur := 0.16 if is_land else 0.095
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1414 if is_land else 1415
	var lp := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.18)
		var env := exp(-t * (24.0 if is_land else 42.0))
		var thud := sin(TAU * (85.0 if is_land else 125.0) * t) * env * (0.72 if is_land else 0.42)
		buf[i] = clampf((thud + lp * env * 0.48) * 0.75, -1.0, 1.0)
	return _pack_pcm16(buf)


func _synth_hitmarker() -> AudioStreamWAV:
	var dur := 0.055
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var tick := (sin(TAU * 1850.0 * t) * 0.65 + sin(TAU * 3100.0 * t) * 0.35) * exp(-t * 78.0)
		buf[i] = clampf(tick * 0.72, -1.0, 1.0)
	return _pack_pcm16(buf)


func _synth_headshot() -> AudioStreamWAV:
	var dur := 0.16
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var dink1 := sin(TAU * 2450.0 * t) * exp(-t * 34.0) * 0.55
		var dink2 := sin(TAU * 3680.0 * t) * exp(-absf(t - 0.025) * 32.0) * 0.50
		buf[i] = clampf((dink1 + dink2) * 0.85, -1.0, 1.0)
	return _pack_pcm16(buf)


func _synth_kill_confirm() -> AudioStreamWAV:
	var dur := 0.24
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var n1 := sin(TAU * 660.0 * t) * exp(-t * 16.0) * 0.45
		var n2 := sin(TAU * 990.0 * t) * exp(-maxf(t - 0.045, 0.0) * 14.0) * (1.0 if t >= 0.045 else 0.0) * 0.48
		var n3 := sin(TAU * 1320.0 * t) * exp(-maxf(t - 0.075, 0.0) * 18.0) * (1.0 if t >= 0.075 else 0.0) * 0.30
		buf[i] = clampf((n1 + n2 + n3) * 0.85, -1.0, 1.0)
	return _pack_pcm16(buf, false, 0.6, 8.0)


## Subtle, clean high-tech harmonic chime when 5s out-of-combat health regen engages
func _synth_armor_regen_tick() -> AudioStreamWAV:
	var dur := 0.28
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var env1 := clampf(t / 0.008, 0.0, 1.0) * exp(-t * 14.0)
		var tone1 := (sin(TAU * 880.0 * t) * 0.48 + sin(TAU * 1760.0 * t) * 0.18) * env1
		var dt2 := maxf(t - 0.065, 0.0)
		var env2 := (clampf(dt2 / 0.008, 0.0, 1.0) * exp(-dt2 * 12.5)) if t >= 0.065 else 0.0
		var tone2 := (sin(TAU * 1318.5 * t) * 0.46 + sin(TAU * 2637.0 * t) * 0.16) * env2
		buf[i] = tanh((tone1 + tone2) * 1.10) * 0.70
	return _pack_pcm16(buf, false, 2.0, 16.0)


func _synth_skill_toggle() -> AudioStreamWAV:
	var dur := 0.11
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var freq := lerpf(780.0, 1340.0, clampf(t / dur, 0.0, 1.0))
		buf[i] = sin(TAU * freq * t) * exp(-t * 36.0) * 0.48
	return _pack_pcm16(buf)


## Deep haunting structural concrete/rebar groan building into cataclysmic building collapse thunder
func _synth_building_collapse() -> AudioStreamWAV:
	var dur := 2.20
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1958
	var lp1 := 0.0
	var lp2 := 0.0
	var sub_phase := 0.0
	var groan_phase := 0.0
	var grain := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp1 = lerpf(lp1, wn, 0.12)
		lp2 = lerpf(lp2, lp1, 0.042)
		# Phase 1 (0.0..0.55s): Rebar & concrete structural groan/shear
		var groan_freq := lerpf(118.0, 44.0, clampf(t / 0.85, 0.0, 1.0))
		groan_phase += TAU * groan_freq / float(MIX_RATE)
		var groan_env := clampf(t / 0.08, 0.0, 1.0) * exp(-maxf(t - 0.15, 0.0) * 2.8)
		var groan := (sin(groan_phase) * 0.55 + sin(groan_phase * 2.38) * 0.30) * groan_env
		# Phase 2 (0.18..2.2s): Massive seismic sub-bass avalanche & cascading masonry thunder
		var sub_freq := lerpf(64.0, 19.0, clampf(t / dur, 0.0, 1.0))
		sub_phase += TAU * sub_freq / float(MIX_RATE)
		var main_env := clampf(t / 0.18, 0.0, 1.0) * exp(-maxf(t - 0.35, 0.0) * 1.45)
		var sub := sin(sub_phase) * main_env * 1.15
		if rng.randf() > 0.986:
			grain = rng.randf_range(0.45, 1.0)
		grain *= 0.992
		var avalanche := (lp2 * 1.25 + lp1 * 0.65 + wn * grain * 0.55) * main_env
		buf[i] = tanh((groan + sub + avalanche) * 1.55) * 0.96
	return _pack_pcm16(buf)


## Structural instability warning (~1.35s): tense steel rebar groan + descending creak + trickling masonry grit
func _synth_building_stress_creak() -> AudioStreamWAV:
	var dur := 1.35
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1962
	var lp1 := 0.0
	var lp2 := 0.0
	var groan_phase := 0.0
	var creak_phase := 0.0
	var grit_env := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var u := clampf(t / dur, 0.0, 1.0)
		var wn := _rng_noise(rng)
		lp1 = lerpf(lp1, wn, 0.14)
		lp2 = lerpf(lp2, lp1, 0.045)

		# Low-frequency concrete/rebar structural groan
		var groan_f := lerpf(92.0, 48.0, pow(u, 0.75)) + sin(TAU * 4.5 * t) * 4.0
		groan_phase += TAU * groan_f / float(MIX_RATE)
		var groan_env := clampf(t / 0.10, 0.0, 1.0) * exp(-maxf(t - 0.25, 0.0) * 1.85)
		var groan := (sin(groan_phase) * 0.62 + sin(groan_phase * 2.02) * 0.34) * groan_env

		# Metallic rebar tension creak (descending saw/stick-slip resonance)
		var creak_f := lerpf(365.0, 165.0, pow(u, 0.90)) + sin(TAU * 13.0 * t) * 14.0
		creak_phase += TAU * creak_f / float(MIX_RATE)
		var pulse := 0.45 + 0.55 * maxf(0.0, sin(TAU * 6.5 * t + 0.4))
		var creak_env := clampf(t / 0.06, 0.0, 1.0) * exp(-maxf(t - 0.18, 0.0) * 2.3)
		var creak := (sin(creak_phase) * 0.42 + sin(creak_phase * 1.52) * 0.24) * pulse * creak_env

		# Trickling masonry grit
		if t > 0.20 and rng.randf() > 0.985:
			grit_env = rng.randf_range(0.45, 0.95)
		grit_env *= 0.988
		var grit := ((wn - lp1) * 0.52 + lp2 * 0.58) * grit_env * exp(-maxf(t - 0.20, 0.0) * 1.9)

		buf[i] = tanh((groan + creak + grit) * 1.48) * 0.92
	return _pack_pcm16(buf, false, 3.0, 24.0)


## Compressed ground blast thump + asphalt/granite fracture crack + falling clod rain
func _synth_ground_crater() -> AudioStreamWAV:
	var dur := 0.82
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2018
	var lp := 0.0
	var lp2 := 0.0
	var phase := 0.0
	var clod := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.18)
		lp2 = lerpf(lp2, lp, 0.07)
		var freq := lerpf(108.0, 26.0, minf(t * 4.5, 1.0))
		phase += TAU * freq / float(MIX_RATE)
		var thump := sin(phase) * exp(-t * 5.6) * 1.15
		var crack := (wn - lp) * exp(-t * 32.0) * 0.85
		if t > 0.16 and rng.randf() > 0.988:
			clod = rng.randf_range(0.4, 0.95)
		clod *= 0.986
		var ejecta := (lp2 * 0.85 + lp * clod * 0.65) * exp(-t * 3.2)
		buf[i] = tanh((thump + crack + ejecta) * 1.55) * 0.92
	return _pack_pcm16(buf)


## Tactical crouch-slide friction burst: cloth swoosh + granular granite/gravel scrape
func _synth_slide_scrape() -> AudioStreamWAV:
	var dur := 0.36
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2101
	var lp := 0.0
	var lp2 := 0.0
	var grit := 0.0
	var phase := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.24)
		lp2 = lerpf(lp2, lp, 0.08)
		var bp := lp - lp2
		if rng.randf() > 0.986:
			grit = rng.randf_range(0.55, 1.0)
		grit *= 0.984
		var env := clampf(t / 0.018, 0.0, 1.0) * exp(-t * 6.8)
		phase += TAU * lerpf(118.0, 48.0, minf(t * 7.5, 1.0)) / float(MIX_RATE)
		var knee_thump := sin(phase) * exp(-t * 24.0) * 0.65
		var cloth := bp * env * 1.05
		var gravel := (wn - lp) * grit * env * 0.68
		buf[i] = tanh((knee_thump + cloth + gravel) * 1.48) * 0.88
	return _pack_pcm16(buf, false, 2.0, 18.0)


## Rising filtered air-lift whoosh for Tactical Rooftop Updraft Vents
func _synth_updraft_whoosh() -> AudioStreamWAV:
	var dur := 0.48
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2102
	var lp := 0.0
	var lp2 := 0.0
	var phase := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var u := clampf(t / dur, 0.0, 1.0)
		var wn := _rng_noise(rng)
		var alpha := lerpf(0.08, 0.36, u)
		lp = lerpf(lp, wn, alpha)
		lp2 = lerpf(lp2, lp, alpha * 0.45)
		var air_band := (lp - lp2) * 1.45
		var f_lift := lerpf(140.0, 560.0, pow(u, 0.85))
		phase += TAU * f_lift / float(MIX_RATE)
		var lift_tone := (sin(phase) * 0.38 + sin(phase * 2.0) * 0.16) * exp(-t * 4.4)
		var env := clampf(t / 0.025, 0.0, 1.0) * exp(-maxf(t - 0.08, 0.0) * 4.6)
		buf[i] = tanh((air_band + lift_tone) * env * 1.55) * 0.88
	return _pack_pcm16(buf, false, 4.0, 26.0)


## Crisp orbital beacon alert chime for inbound Quantum Supply Drop
func _synth_supply_inbound() -> AudioStreamWAV:
	var dur := 0.52
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var e1 := clampf(t / 0.008, 0.0, 1.0) * exp(-t * 11.0)
		var n1 := (sin(TAU * 987.77 * t) * 0.48 + sin(TAU * 1975.53 * t) * 0.20) * e1
		var dt2 := maxf(t - 0.105, 0.0)
		var e2 := (clampf(dt2 / 0.008, 0.0, 1.0) * exp(-dt2 * 10.5)) if t >= 0.105 else 0.0
		var n2 := (sin(TAU * 1479.98 * t) * 0.50 + sin(TAU * 2959.96 * t) * 0.18) * e2
		var dt3 := maxf(t - 0.215, 0.0)
		var e3 := (clampf(dt3 / 0.010, 0.0, 1.0) * exp(-dt3 * 8.2)) if t >= 0.215 else 0.0
		var n3 := (sin(TAU * 1975.53 * t) * 0.45 + sin(TAU * 987.77 * t) * 0.22) * e3
		buf[i] = tanh((n1 + n2 + n3) * 1.28) * 0.82
	return _pack_pcm16(buf, false, 2.0, 18.0)


## Heavy metallic Quantum Pod touchdown thud + warm harmonic lock chime
func _synth_supply_landed() -> AudioStreamWAV:
	var dur := 0.64
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2104
	var lp := 0.0
	var phase := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.16)
		phase += TAU * lerpf(130.0, 28.0, minf(t * 7.0, 1.0)) / float(MIX_RATE)
		var thud := sin(phase) * exp(-t * 7.2) * 1.15
		var metal_clank := (sin(TAU * 485.0 * t) * 0.42 + sin(TAU * 824.0 * t) * 0.30 + sin(TAU * 1345.0 * t) * 0.20) * exp(-t * 14.0)
		var gravel := (lp * 0.8 + wn * 0.4) * exp(-t * 12.5) * 0.68
		var dt_c := maxf(t - 0.13, 0.0)
		var e_c := (clampf(dt_c / 0.012, 0.0, 1.0) * exp(-dt_c * 5.8)) if t >= 0.13 else 0.0
		var chime := (sin(TAU * 523.25 * t) * 0.36 + sin(TAU * 783.99 * t) * 0.28 + sin(TAU * 1046.5 * t) * 0.20) * e_c
		buf[i] = tanh((thud + metal_clank + gravel + chime) * 1.42) * 0.92
	return _pack_pcm16(buf, false, 1.0, 18.0)


## Radiant Overdrive buff activation chime (ascending crystalline arpeggio + sub-swell)
func _synth_supply_pickup() -> AudioStreamWAV:
	var dur := 0.54
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var notes := [523.25, 659.25, 783.99, 987.77, 1174.66]
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var swell := sin(TAU * 261.63 * t) * clampf(t / 0.03, 0.0, 1.0) * exp(-t * 4.8) * 0.42
		var arp := 0.0
		for k in range(notes.size()):
			var onset := float(k) * 0.052
			if t >= onset:
				var dt := t - onset
				var freq: float = float(notes[k])
				var env := clampf(dt / 0.008, 0.0, 1.0) * exp(-dt * 8.2)
				arp += (sin(TAU * freq * t) * 0.40 + sin(TAU * freq * 2.0 * t) * 0.14) * env
		buf[i] = tanh((swell + arp) * 1.25) * 0.86
	return _pack_pcm16(buf, false, 2.0, 20.0)


## Sharp 0.35s pressurized gas hiss + spark fuse for USTC Energy Canisters
func _synth_canister_fuse() -> AudioStreamWAV:
	var dur := 0.35
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2106
	var lp := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.30)
		var hiss_hp := (wn - lp) * (0.72 + 0.28 * sin(TAU * 24.0 * t)) * clampf(t / 0.014, 0.0, 1.0)
		var sparks := 0.0
		for st: float in [0.035, 0.145, 0.255]:
			var dt := absf(t - st)
			sparks += (sin(TAU * 2950.0 * t) * 0.42 + (wn - lp) * 0.65) * exp(-dt * 145.0)
		var pressure := sin(TAU * lerpf(620.0, 980.0, t / dur) * t) * 0.16 * clampf(t / 0.02, 0.0, 1.0)
		buf[i] = tanh((hiss_hp * 0.82 + sparks + pressure) * 1.38) * 0.86
	return _pack_pcm16(buf, false, 1.5, 12.0)


## Resonant USTC Domination zone capture confirmation chord
func _synth_point_capture() -> AudioStreamWAV:
	var dur := 0.68
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var e1 := clampf(t / 0.010, 0.0, 1.0) * exp(-t * 4.5)
		var t1 := (sin(TAU * 392.0 * t) * 0.44 + sin(TAU * 783.99 * t) * 0.24) * e1
		var dt2 := maxf(t - 0.075, 0.0)
		var e2 := (clampf(dt2 / 0.010, 0.0, 1.0) * exp(-dt2 * 4.2)) if t >= 0.075 else 0.0
		var t2 := (sin(TAU * 587.33 * t) * 0.42 + sin(TAU * 1174.66 * t) * 0.20) * e2
		var dt3 := maxf(t - 0.155, 0.0)
		var e3 := (clampf(dt3 / 0.012, 0.0, 1.0) * exp(-dt3 * 3.8)) if t >= 0.155 else 0.0
		var t3 := (sin(TAU * 783.99 * t) * 0.40 + sin(TAU * 987.77 * t) * 0.26 + sin(TAU * 1567.98 * t) * 0.16) * e3
		buf[i] = tanh((t1 + t2 + t3) * 1.24) * 0.88
	return _pack_pcm16(buf, false, 2.0, 24.0)


## Ascending obsidian-gold accolade stings ("multi_kill", "killstreak", "medal")
func _synth_accolade_sting(kind: String) -> AudioStreamWAV:
	var dur := 0.42 if kind == "multi_kill" else (0.56 if kind == "killstreak" else 0.48)
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var notes: Array[float] = [783.99, 1174.66]
	var step_sec := 0.075
	if kind == "killstreak":
		notes = [659.25, 987.77, 1318.51]
		step_sec = 0.085
	elif kind == "medal":
		notes = [880.0, 1108.73, 1318.51, 1760.0]
		step_sec = 0.058
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var acc := 0.0
		for k in range(notes.size()):
			var onset := float(k) * step_sec
			if t >= onset:
				var dt := t - onset
				var freq: float = notes[k]
				var env := clampf(dt / 0.006, 0.0, 1.0) * exp(-dt * 8.5)
				var shimmer := sin(TAU * freq * 2.0 * t) * 0.18 + sin(TAU * freq * 3.0 * t) * 0.07
				acc += (sin(TAU * freq * t) * 0.46 + shimmer) * env
		buf[i] = tanh(acc * 1.32) * 0.86
	return _pack_pcm16(buf, false, 1.5, 18.0)


## Seamless click-free stereo summer breeze through campus tree canopies (4.0s loop)
func _synth_ambient_breeze_stereo() -> AudioStreamWAV:
	var dur := 4.0
	var n := int(dur * MIX_RATE)
	var xf := mini(4410, n / 6)
	var raw_l := PackedFloat32Array()
	var raw_r := PackedFloat32Array()
	raw_l.resize(n + xf)
	raw_r.resize(n + xf)
	var rng_l := RandomNumberGenerator.new()
	rng_l.seed = 3101
	var rng_r := RandomNumberGenerator.new()
	rng_r.seed = 3102
	var lp_l := 0.0
	var lp2_l := 0.0
	var lp_r := 0.0
	var lp2_r := 0.0
	for i in range(n + xf):
		var t := float(i) / float(MIX_RATE)
		var w_l := _rng_noise(rng_l)
		var w_r := _rng_noise(rng_r)
		lp_l = lerpf(lp_l, w_l, 0.045)
		lp2_l = lerpf(lp2_l, lp_l, 0.015)
		lp_r = lerpf(lp_r, w_r, 0.045)
		lp2_r = lerpf(lp2_r, lp_r, 0.015)
		var swell_l := 0.68 + 0.22 * cos(TAU * 0.25 * t) + 0.10 * cos(TAU * 0.50 * t + 0.7)
		var swell_r := 0.68 + 0.22 * cos(TAU * 0.25 * t + 1.1) + 0.10 * cos(TAU * 0.50 * t + 2.0)
		var air_l := (lp_l * 0.55 + (lp_l - lp2_l) * 0.85) * swell_l
		var air_r := (lp_r * 0.55 + (lp_r - lp2_r) * 0.85) * swell_r
		raw_l[i] = tanh(air_l * 0.95) * 0.55
		raw_r[i] = tanh(air_r * 0.95) * 0.55
	var buf_l := PackedFloat32Array()
	var buf_r := PackedFloat32Array()
	buf_l.resize(n)
	buf_r.resize(n)
	for i in range(n):
		buf_l[i] = raw_l[i]
		buf_r[i] = raw_r[i]
	for k in range(xf):
		var w := 0.5 - 0.5 * cos(PI * float(k) / float(xf))
		buf_l[k] = lerpf(raw_l[n + k], raw_l[k], w)
		buf_r[k] = lerpf(raw_r[n + k], raw_r[k], w)
	return _pack_pcm16_stereo(buf_l, buf_r, true)


## Seamless click-free stereo subtle distant July/August Hefei cicada chorus (3.2s loop)
func _synth_ambient_cicada_stereo() -> AudioStreamWAV:
	var dur := 3.2
	var n := int(dur * MIX_RATE)
	var xf := mini(3528, n / 6)
	var raw_l := PackedFloat32Array()
	var raw_r := PackedFloat32Array()
	raw_l.resize(n + xf)
	raw_r.resize(n + xf)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3201
	var lp := 0.0
	var lp2 := 0.0
	for i in range(n + xf):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.36)
		lp2 = lerpf(lp2, lp, 0.16)
		var hf_tex := (lp - lp2) * 0.28
		# Integer cycles across 3.2s so phase is continuous across seam
		var pulse_a := 0.55 + 0.45 * cos(TAU * 12.5 * t)
		var pulse_b := 0.55 + 0.45 * cos(TAU * 15.0 * t + 0.9)
		var swell_l := 0.55 + 0.45 * cos(TAU * 0.625 * t)
		var swell_r := 0.55 + 0.45 * cos(TAU * 0.625 * t + 1.8)
		var c1 := (cos(TAU * 4250.0 * t) * 0.26 + cos(TAU * 4680.0 * t) * 0.22 + hf_tex) * pulse_a
		var c2 := (cos(TAU * 4410.0 * t) * 0.24 + cos(TAU * 5120.0 * t) * 0.18 + hf_tex) * pulse_b
		raw_l[i] = tanh((c1 * 0.68 + c2 * 0.32) * swell_l * 0.95) * 0.42
		raw_r[i] = tanh((c2 * 0.68 + c1 * 0.32) * swell_r * 0.95) * 0.42
	var buf_l := PackedFloat32Array()
	var buf_r := PackedFloat32Array()
	buf_l.resize(n)
	buf_r.resize(n)
	for i in range(n):
		buf_l[i] = raw_l[i]
		buf_r[i] = raw_r[i]
	for k in range(xf):
		var w := 0.5 - 0.5 * cos(PI * float(k) / float(xf))
		buf_l[k] = lerpf(raw_l[n + k], raw_l[k], w)
		buf_r[k] = lerpf(raw_r[n + k], raw_r[k], w)
	return _pack_pcm16_stereo(buf_l, buf_r, true)


## Seamless click-free stereo Glasses Lake & H2O Pond water shimmer proximity loop (3.2s loop)
func _synth_ambient_water_stereo() -> AudioStreamWAV:
	var dur := 3.2
	var n := int(dur * MIX_RATE)
	var xf := mini(3528, n / 6)
	var raw_l := PackedFloat32Array()
	var raw_r := PackedFloat32Array()
	raw_l.resize(n + xf)
	raw_r.resize(n + xf)
	var rng_l := RandomNumberGenerator.new()
	rng_l.seed = 3301
	var rng_r := RandomNumberGenerator.new()
	rng_r.seed = 3302
	var lp_l := 0.0
	var lp2_l := 0.0
	var lp_r := 0.0
	var lp2_r := 0.0
	for i in range(n + xf):
		var t := float(i) / float(MIX_RATE)
		var w_l := _rng_noise(rng_l)
		var w_r := _rng_noise(rng_r)
		lp_l = lerpf(lp_l, w_l, 0.14)
		lp2_l = lerpf(lp2_l, lp_l, 0.03)
		lp_r = lerpf(lp_r, w_r, 0.14)
		lp2_r = lerpf(lp2_r, lp_r, 0.03)
		var lap_l := 0.65 + 0.35 * cos(TAU * 0.9375 * t)
		var lap_r := 0.65 + 0.35 * cos(TAU * 0.9375 * t + 1.4)
		var shimmer_l := cos(TAU * 720.0 * t) * 0.05 * (0.5 + 0.5 * cos(TAU * 3.125 * t))
		var shimmer_r := cos(TAU * 810.0 * t) * 0.05 * (0.5 + 0.5 * cos(TAU * 3.4375 * t))
		raw_l[i] = tanh(((lp_l - lp2_l) * 1.15 * lap_l + lp2_l * 0.45 + shimmer_l) * 1.1) * 0.56
		raw_r[i] = tanh(((lp_r - lp2_r) * 1.15 * lap_r + lp2_r * 0.45 + shimmer_r) * 1.1) * 0.56
	var buf_l := PackedFloat32Array()
	var buf_r := PackedFloat32Array()
	buf_l.resize(n)
	buf_r.resize(n)
	for i in range(n):
		buf_l[i] = raw_l[i]
		buf_r[i] = raw_r[i]
	for k in range(xf):
		var w := 0.5 - 0.5 * cos(PI * float(k) / float(xf))
		buf_l[k] = lerpf(raw_l[n + k], raw_l[k], w)
		buf_r[k] = lerpf(raw_r[n + k], raw_r[k], w)
	return _pack_pcm16_stereo(buf_l, buf_r, true)

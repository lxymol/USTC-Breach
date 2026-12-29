class_name AudioManager
extends Node
## Punchy 3D Spatial Native Godot PCM Audio Synthesizer & Pooled Playback Engine
## Pre-generates crisp 16-bit signed PCM AudioStreamWAV assets once at startup
## (zero external WAV files needed, zero runtime hitch!) and plays them via pooled
## AudioStreamPlayer3D (spatialized) & AudioStreamPlayer (2D UI/HUD feedback).

const MIX_RATE: int = 22050
const POOL_3D_SIZE: int = 24
const POOL_2D_SIZE: int = 10

var _samples: Dictionary = {}
var _pool_3d: Array[AudioStreamPlayer3D] = []
var _pool_2d: Array[AudioStreamPlayer] = []
var _cursor_3d: int = 0
var _cursor_2d: int = 0

var _master_volume_linear: float = 0.85
var _muted: bool = false
var _last_play_msec: Dictionary = {}

# Flexible alias table so all subsystems map seamlessly to synthesized samples
const ALIASES: Dictionary = {
	"rifle": "rifle_fire",
	"fire_rifle": "rifle_fire",
	"assault_rifle": "rifle_fire",
	"gunshot": "rifle_fire",
	"shot": "rifle_fire",
	"shotgun": "shotgun_fire",
	"fire_shotgun": "shotgun_fire",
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
	"grapple_release": "grapple_zip",
	"rocket_launch": "bomb_launch",
	"launcher_fire": "bomb_launch",
	"skill_fire": "bomb_launch",
	"demolition_launch": "bomb_launch",
	"bomb_explode": "explosion",
	"blast": "explosion",
	"detonate": "explosion",
	"explosion_big": "explosion",
	"block_break": "brick_crumble",
	"masonry_break": "brick_crumble",
	"wall_collapse": "brick_crumble",
	"collapse": "brick_crumble",
	"debris_fall": "brick_crumble",
	"glass_break": "glass_shatter",
	"impact_glass": "glass_shatter",
	"tree_fall": "wood_snap",
	"tree_felled": "wood_snap",
	"wood_break": "wood_snap",
	"impact_wood": "wood_snap",
	"crush": "debris_crush",
	"crush_impact": "debris_crush",
	"heavy_slam": "debris_crush",
	"impact_concrete": "impact_brick",
	"impact_stone": "impact_brick",
	"impact_plaster": "impact_brick",
	"ricochet": "impact_metal",
	"metal_hit": "impact_metal",
	"player_hit": "impact_flesh",
	"damage_taken": "impact_flesh",
	"step": "footstep",
	"footstep_stone": "footstep",
	"footstep_grass": "footstep",
	"jump": "footstep",
	"hit": "hitmarker",
	"hit_body": "hitmarker",
	"hit_head": "headshot",
	"hitmarker_headshot": "headshot",
	"kill": "kill_confirm",
	"elimination": "kill_confirm",
	"skill_equip": "skill_toggle",
	"ui_click": "skill_toggle",
}

const FORCE_2D_IDS: Dictionary = {
	"hitmarker": true,
	"headshot": true,
	"kill_confirm": true,
	"skill_toggle": true,
	"empty_click": true,
}


func _ready() -> void:
	_build_all_samples()
	_build_player_pools()
	set_master_volume(_master_volume_linear)
	_connect_events()


func _exit_tree() -> void:
	_disconnect_events()
	for p3 in _pool_3d:
		if is_instance_valid(p3):
			p3.stop()
			p3.stream = null
	for p2 in _pool_2d:
		if is_instance_valid(p2):
			p2.stop()
			p2.stream = null
	_samples.clear()


func _get_events() -> Node:
	return get_node_or_null("/root/GameEvents")


func _connect_events() -> void:
	var ev := _get_events()
	if ev == null:
		return
	var pairs := [
		["sfx_requested", _on_sfx_requested],
		["explosion_requested", _on_explosion_requested],
		["bomb_detonated", _on_bomb_detonated],
		["bomb_launched", _on_bomb_launched],
		["blocks_destroyed", _on_blocks_destroyed],
		["structural_collapse_triggered", _on_structural_collapse],
		["tree_felled", _on_tree_felled],
		["debris_crush_impact", _on_debris_crush_impact],
		["hit_marker_triggered", _on_hit_marker],
		["skill_equip_toggled", _on_skill_toggled],
		["grapple_fired", _on_grapple_fired],
		["impact_vfx_requested", _on_impact_sfx],
	]
	for pair: Array in pairs:
		var sig_name: String = pair[0]
		var cb: Callable = pair[1]
		if ev.has_signal(sig_name) and not ev.is_connected(sig_name, cb):
			ev.connect(sig_name, cb)


func _disconnect_events() -> void:
	var ev := _get_events()
	if ev == null:
		return
	var pairs := [
		["sfx_requested", _on_sfx_requested],
		["explosion_requested", _on_explosion_requested],
		["bomb_detonated", _on_bomb_detonated],
		["bomb_launched", _on_bomb_launched],
		["blocks_destroyed", _on_blocks_destroyed],
		["structural_collapse_triggered", _on_structural_collapse],
		["tree_felled", _on_tree_felled],
		["debris_crush_impact", _on_debris_crush_impact],
		["hit_marker_triggered", _on_hit_marker],
		["skill_equip_toggled", _on_skill_toggled],
		["grapple_fired", _on_grapple_fired],
		["impact_vfx_requested", _on_impact_sfx],
	]
	for pair: Array in pairs:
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


func get_master_volume() -> float:
	return _master_volume_linear


func set_muted(muted: bool) -> void:
	_muted = muted
	var bus_idx := AudioServer.get_bus_index("Master")
	if bus_idx >= 0:
		AudioServer.set_bus_mute(bus_idx, _muted)


func is_muted() -> bool:
	return _muted


func get_available_sfx_ids() -> PackedStringArray:
	var keys := PackedStringArray()
	for k in _samples.keys():
		keys.append(str(k))
	return keys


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
	var stream := _samples.get(canonical) as AudioStreamWAV
	if stream == null:
		return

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
		if canonical == "explosion" or canonical == "debris_crush":
			p3d.unit_size = 24.0
			p3d.max_distance = 190.0
		elif canonical == "rifle_fire" or canonical == "shotgun_fire" or canonical == "bomb_launch":
			p3d.unit_size = 15.0
			p3d.max_distance = 150.0
		else:
			p3d.unit_size = 9.0
			p3d.max_distance = 95.0
		p3d.play()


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


func _on_explosion_requested(pos: Vector3, _r: float, _sd: float, _imp: float, _src: Variant, _w: String) -> void:
	play_sfx("explosion", pos, 4.0, randf_range(0.92, 1.06))


func _on_bomb_detonated(pos: Vector3, _normal: Vector3, _radius: float, _shooter: Variant) -> void:
	play_sfx("explosion", pos, 4.0, randf_range(0.92, 1.06))


func _on_bomb_launched(origin: Vector3, _direction: Vector3, _shooter: Variant) -> void:
	play_sfx("bomb_launch", origin, 1.5, 1.0)


func _on_blocks_destroyed(_bid: String, count: int, center: Vector3, material_type: String) -> void:
	var m := material_type.to_lower()
	if m.contains("glass"):
		play_sfx("glass_shatter", center, 0.5, randf_range(0.94, 1.12))
	elif m.contains("wood"):
		play_sfx("wood_snap", center, 0.0, randf_range(0.95, 1.08))
	else:
		var boost := clampf(float(count) * 0.25, 0.0, 3.5)
		play_sfx("brick_crumble", center, -1.5 + boost, randf_range(0.90, 1.08))


func _on_structural_collapse(_bid: String, _count: int, center: Vector3) -> void:
	play_sfx("brick_crumble", center, 3.0, 0.80)


func _on_tree_felled(_tid: String, base_pos: Vector3, _dir: Vector3, _attacker: Variant) -> void:
	play_sfx("wood_snap", base_pos, 2.5, 0.88)


func _on_debris_crush_impact(_v: Variant, _d: Variant, _dmg: float, impact_pos: Vector3, _att: Variant) -> void:
	play_sfx("debris_crush", impact_pos, 4.5, randf_range(0.92, 1.04))


func _on_hit_marker(is_headshot: bool, is_kill: bool, _damage: float) -> void:
	if is_kill:
		play_sfx("kill_confirm", Vector3.ZERO, -1.0, 1.0, true)
	elif is_headshot:
		play_sfx("headshot", Vector3.ZERO, -0.5, 1.0, true)
	else:
		play_sfx("hitmarker", Vector3.ZERO, -2.5, 1.0, true)


func _on_skill_toggled(is_equipped: bool) -> void:
	play_sfx("skill_toggle", Vector3.ZERO, -3.5, 1.18 if is_equipped else 0.90, true)


func _on_grapple_fired(origin: Vector3, target: Vector3, attached: bool) -> void:
	play_sfx("grapple_fire", origin, -0.5, 1.0)
	if attached:
		play_sfx("grapple_attach", target, 0.5, 1.0)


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
	_samples["reload"] = _synth_reload(false)
	_samples["reload_complete"] = _synth_reload(true)
	_samples["empty_click"] = _synth_click(0.055, 1950.0)
	_samples["grapple_fire"] = _synth_grapple_fire()
	_samples["grapple_attach"] = _synth_grapple_attach()
	_samples["grapple_zip"] = _synth_grapple_zip()
	_samples["bomb_launch"] = _synth_bomb_launch()
	_samples["explosion"] = _synth_explosion()
	_samples["brick_crumble"] = _synth_brick_crumble()
	_samples["glass_shatter"] = _synth_glass_shatter()
	_samples["wood_snap"] = _synth_wood_snap()
	_samples["debris_crush"] = _synth_debris_crush()
	_samples["impact_brick"] = _synth_impact_brick()
	_samples["impact_metal"] = _synth_impact_metal()
	_samples["impact_flesh"] = _synth_impact_flesh()
	_samples["footstep"] = _synth_footstep(false)
	_samples["land"] = _synth_footstep(true)
	_samples["hitmarker"] = _synth_hitmarker()
	_samples["headshot"] = _synth_headshot()
	_samples["kill_confirm"] = _synth_kill_confirm()
	_samples["skill_toggle"] = _synth_skill_toggle()


func _pack_pcm16(buf: PackedFloat32Array) -> AudioStreamWAV:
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


func _synth_grapple_fire() -> AudioStreamWAV:
	var dur := 0.34
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 404
	var phase := 0.0
	var lp := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.35)
		var freq := lerpf(580.0, 1680.0, minf(t * 3.8, 1.0))
		phase += TAU * freq / float(MIX_RATE)
		var snap := (wn - lp) * exp(-t * 44.0) * 0.75
		var whirr := sin(phase) * (0.45 + 0.55 * sin(TAU * 48.0 * t)) * exp(-t * 7.2) * 0.45
		var air := lp * exp(-t * 9.0) * 0.35
		buf[i] = tanh((snap + whirr + air) * 1.35) * 0.80
	return _pack_pcm16(buf)


func _synth_grapple_attach() -> AudioStreamWAV:
	var dur := 0.24
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 405
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var clang := (
			sin(TAU * 920.0 * t) * 0.45
			+ sin(TAU * 1510.0 * t) * 0.35
			+ sin(TAU * 2460.0 * t) * 0.25
		) * exp(-t * 18.0)
		var hit := _rng_noise(rng) * exp(-t * 85.0) * 0.65
		buf[i] = tanh((clang + hit) * 1.4) * 0.82
	return _pack_pcm16(buf)


func _synth_grapple_zip() -> AudioStreamWAV:
	var dur := 0.36
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 406
	var phase := 0.0
	var lp := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.22)
		var freq := lerpf(320.0, 940.0, t / dur)
		phase += TAU * freq / float(MIX_RATE)
		var env := sin(PI * clampf(t / dur, 0.0, 1.0))
		buf[i] = (sin(phase) * 0.28 + (wn - lp) * 0.32 + lp * 0.38) * env * 0.68
	return _pack_pcm16(buf)


func _synth_bomb_launch() -> AudioStreamWAV:
	var dur := 0.48
	var n := int(dur * MIX_RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 505
	var lp := 0.0
	var phase := 0.0
	for i in range(n):
		var t := float(i) / float(MIX_RATE)
		var wn := _rng_noise(rng)
		lp = lerpf(lp, wn, 0.16)
		var freq := lerpf(135.0, 42.0, minf(t * 7.5, 1.0))
		phase += TAU * freq / float(MIX_RATE)
		var tube_thump := sin(phase) * exp(-t * 14.0) * 0.92
		var whoosh_env := clampf(t / 0.04, 0.0, 1.0) * exp(-t * 5.2)
		var whoosh := (lp * 0.85 + (wn - lp) * 0.35) * whoosh_env * 0.85
		buf[i] = tanh((tube_thump + whoosh) * 1.45) * 0.90
	return _pack_pcm16(buf)


func _synth_explosion() -> AudioStreamWAV:
	var dur := 1.45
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
		lp1 = lerpf(lp1, wn, 0.14)
		lp2 = lerpf(lp2, lp1, 0.055)
		var freq := lerpf(98.0, 21.0, minf(t * 3.2, 1.0))
		phase += TAU * freq / float(MIX_RATE)
		var sub := sin(phase) * exp(-t * 3.4) * 1.15
		var shock := wn * exp(-t * 28.0) * 0.95
		var roar := (lp1 * 0.72 + lp2 * 1.15) * exp(-t * 2.55)
		# Crackling masonry rubble tail between 0.25s..1.25s
		var crackle := 0.0
		if t > 0.22 and rng.randf() > 0.968:
			crackle = _rng_noise(rng) * exp(-(t - 0.22) * 2.2) * 0.42
		buf[i] = tanh((sub + shock + roar + crackle) * 1.55) * 0.96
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
	return _pack_pcm16(buf)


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
	return _pack_pcm16(buf)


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
	return _pack_pcm16(buf)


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

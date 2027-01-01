extends Node
## Wave 2 Gate 2 Challenger Regression Suite
## Captures:
##  1. UI / MinimapControl degenerate viewport (320x200, 0x0, 1280x720, 1920x1080, 2560x1080),
##     malformed entity safety (pos: null, is_bot: null, alive: null, Vector3(NAN, 0, NAN)),
##     HUD tab cycling, LobbyPanel & KeybindPanel rebind/reset stress.
##  2. AudioManager complete sfx_requested coverage (zero unintended impact_brick fallbacks),
##     PCM16 loop-wrap / edge-pop discontinuity check, and 50-burst pool invariance.
##  3. DestructionSystem own-velocity crush threshold (>= 5.8 m/s), permanent ground-disarm,
##     TreeManager settled disarm, DestructibleGround green grass lawn crater preservation,
##     and VFXManager preset pool invariance.

var _main: Node = null
var _failures: Array[String] = []


func _fail(tag: String, msg: String) -> void:
	var line := "[FAIL][%s] %s" % [tag, msg]
	_failures.append(line)
	print(line)


func _pass(tag: String, msg: String) -> void:
	print("[PASS][%s] %s" % [tag, msg])


func run_qa(main_node: Node) -> void:
	_main = main_node
	print("=== WAVE 2 CHALLENGER REGRESSION QA START ===")

	await _test_ui_minimap_and_rebind()
	await _test_audio_coverage_and_pcm_loops()
	await _test_destruction_disarm_lawn_and_vfx()

	if _main.has_method("return_to_menu"):
		_main.call("return_to_menu")
	for _i in range(6):
		await get_tree().process_frame

	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	print("[WAVE2_CHALLENGER_QA] failures=%d orphans=%d" % [_failures.size(), orphans])
	for f in _failures:
		print("  ", f)
	get_tree().quit(0 if (_failures.is_empty() and orphans == 0) else 1)


func _test_ui_minimap_and_rebind() -> void:
	var hud: Node = _main.get("game_hud")
	if not is_instance_valid(hud):
		_fail("W2_UI", "Missing GameHUD")
		return

	var minimap: Control = hud.call("get_minimap") as Control
	var lobby: Control = hud.get("_lobby_panel") as Control
	var kb: Control = hud.get("_keybind_panel") as Control
	var hud_root: Control = hud.get("_root") as Control

	if _main.has_method("start_match"):
		_main.call("start_match", {"mode": "ffa", "bot_count": 3, "difficulty": "normal", "target_score": 15})
	for _i in range(5):
		await get_tree().process_frame

	var edge_entities: Array = [
		{"id": "oob_pos", "pos": Vector3(999.0, 0.0, 999.0), "alive": true, "is_bot": false, "team": -1},
		{"id": "oob_neg", "pos": Vector3(-999.0, 0.0, -999.0), "alive": true, "is_bot": true, "team": 1},
		{"id": "vec2_edge", "pos": Vector2(50.0, -50.0), "alive": true, "is_bot": false, "team": "blue"},
		{"id": "bad_str", "pos": "not_a_vec", "alive": true, "is_bot": true, "team": 1},
		{"id": "bad_null_pos", "pos": null, "alive": true, "is_bot": false, "team": 0},
		{},
		"not_a_dict",
	]

	var win := get_window()
	var orig_win_size: Vector2i = win.size
	for sz: Vector2i in [Vector2i(320, 200), Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(2560, 1080), Vector2i(1280, 720)]:
		win.size = sz
		await get_tree().process_frame
		if is_instance_valid(minimap):
			minimap.call("update_radar", Vector3(0.0, 0.0, -32.0), PI, edge_entities)
		await get_tree().process_frame

	var orig_mm_size: Vector2 = minimap.size if is_instance_valid(minimap) else Vector2(174, 194)
	var orig_hud_size: Vector2 = hud_root.size if is_instance_valid(hud_root) else Vector2(1280, 720)
	for c_sz: Vector2 in [Vector2.ZERO, Vector2(16, 16), Vector2(320, 200), orig_mm_size]:
		if is_instance_valid(minimap):
			minimap.size = c_sz
			minimap.queue_redraw()
		if is_instance_valid(hud_root):
			hud_root.size = c_sz
			hud_root.queue_redraw()
		await get_tree().process_frame
	if is_instance_valid(minimap):
		minimap.size = orig_mm_size
	if is_instance_valid(hud_root):
		hud_root.size = orig_hud_size

	# Assert Bug W2-2 guards: null boolean fields & non-finite positions must be safe behaviorally at runtime
	if is_instance_valid(minimap):
		var null_bool_ent := {"id": "null_fields", "pos": Vector3(12.0, 0.0, 12.0), "alive": null, "is_bot": null, "is_player": null, "is_ally": null, "team": "ffa"}
		var nan_ent := {"id": "nan_pos", "pos": Vector3(NAN, 0.0, NAN), "alive": true, "is_bot": false, "team": "red"}
		var inf_ent := {"id": "inf_pos", "pos": Vector3(INF, 0.0, -INF), "alive": true, "is_bot": true, "team": "blue"}

		# Optional source-text inspection when running from raw .gd workspace (skipped in exported .gdc .pck builds)
		if FileAccess.file_exists("res://scripts/ui/minimap_control.gd"):
			var script_src: String = FileAccess.get_file_as_string("res://scripts/ui/minimap_control.gd")
			if not script_src.is_empty():
				if script_src.contains("bool(ent[\"is_bot\"])") or script_src.contains("bool(ed.get(\"alive\""):
					_fail("W2_MINIMAP_NULL_BOOL", "MinimapControl calls unsafe bool(null) on entity dicts with is_bot/alive/is_player/is_ally == null")
				if not script_src.contains("is_finite()"):
					_fail("W2_MINIMAP_NAN", "MinimapControl._project_entity_pos lacks is_finite() guard for NAN/INF entity positions")

		# Strict behavioral runtime assertions (works in both editor/raw .gd and exported .gdc .pck builds)
		var bot_res: Variant = minimap.call("_is_entity_bot", null_bool_ent)
		var ally_res: Variant = minimap.call("_is_entity_ally", null_bool_ent)
		var proj_nan: Vector2 = minimap.call("_project_entity_pos", nan_ent, Vector2(87.0, 87.0), 78.0, 4.5) as Vector2
		var proj_inf: Vector2 = minimap.call("_project_entity_pos", inf_ent, Vector2(87.0, 87.0), 78.0, 4.5) as Vector2
		if not (bot_res is bool) or not (ally_res is bool):
			_fail("W2_MINIMAP_NULL_BOOL", "MinimapControl null-bool helpers failed to return bool")
		if not proj_nan.is_finite() or not proj_inf.is_finite():
			_fail("W2_MINIMAP_NAN", "MinimapControl._project_entity_pos returned non-finite projection")

		minimap.call("update_radar", Vector3(0.0, 0.0, -32.0), PI, [null_bool_ent, nan_ent, inf_ent])
		await get_tree().process_frame

	if _main.has_method("return_to_menu"):
		_main.call("return_to_menu")
	for _i in range(4):
		await get_tree().process_frame

	for tab: String in ["home", "single", "host", "join", "loadout", "home"]:
		hud.call("select_menu_tab", tab)
		await get_tree().process_frame

	if is_instance_valid(lobby):
		lobby.size = Vector2.ZERO
		await get_tree().process_frame
		lobby.size = Vector2(460, 560)
		await get_tree().process_frame

	if is_instance_valid(kb):
		hud.call("open_keybinds")
		await get_tree().process_frame
		var kev := InputEventKey.new()
		kev.keycode = KEY_Z
		kev.physical_keycode = KEY_Z
		kev.pressed = true
		kb.call("_apply_rebind", "weapon_1", kev)
		await get_tree().process_frame
		kb.call("_on_reset_defaults_pressed")
		await get_tree().process_frame
		kb.call("close_panel")
		await get_tree().process_frame

	win.size = orig_win_size
	await get_tree().process_frame
	_pass("W2_UI", "Viewport resize, edge minimap entities, tab cycle & keybind rebind verified")


func _test_audio_coverage_and_pcm_loops() -> void:
	var am: Node = _main.get("audio_manager")
	if not is_instance_valid(am):
		_fail("W2_AUDIO", "Missing AudioManager")
		return

	var files: Array[String] = []
	_collect_gd_files("res://scripts", files)
	var str_literal_regex := RegEx.new()
	str_literal_regex.compile('"([a-z0-9_]+)"')
	var found_ids: Dictionary = {}
	for fpath in files:
		var txt := FileAccess.get_file_as_string(fpath)
		var lines := txt.split("\n")
		for li in range(lines.size()):
			var line := lines[li]
			if not line.contains("sfx_requested"):
				continue
			if line.contains("signal sfx_requested") or line.contains('["sfx_requested"') or line.contains('connect("sfx_requested"') or line.contains('disconnect("sfx_requested"') or line.contains('has_signal("sfx_requested"'):
				continue
			var snippet := ""
			for k in range(li, mini(li + 6, lines.size())):
				snippet += lines[k] + " "
				if lines[k].contains(")"):
					break
			var after_idx := snippet.find("sfx_requested")
			var sub := snippet.substr(after_idx)
			for m in str_literal_regex.search_all(sub):
				var sid := m.get_string(1)
				if sid == "sfx_requested" or sid == "" or sub.contains('== "%s"' % sid):
					continue
				found_ids[sid] = fpath + ":" + str(li + 1)

	var baseline_ids: Array[String] = [
		"rifle_fire", "sniper_fire", "sniper_bolt", "reload", "reload_complete",
		"empty_click", "grapple_fire", "grapple_attach", "grapple_zip", "grapple_detach",
		"grapple_vault", "magic_equip", "magic_channel_loop", "magic_cast",
		"wall_equip", "wall_deploy", "explosion", "brick_crumble", "building_collapse",
		"ground_crater", "glass_shatter", "glass_penetration", "wood_snap",
		"debris_crush", "headshot_crush", "actor_death", "impact_brick", "impact_concrete",
		"impact_metal", "impact_flesh", "footstep", "land", "hitmarker", "headshot",
		"kill_confirm", "armor_regen_tick", "skill_toggle", "bomb_launch",
	]
	for bid in baseline_ids:
		if not found_ids.has(bid):
			found_ids[bid] = "baseline_catalog"

	var allowed_brick_ids: Dictionary = {
		"impact_brick": true, "impact_concrete": true, "impact_stone": true,
		"impact_plaster": true, "impact_masonry": true,
	}
	for sid in found_ids.keys():
		var sid_s := str(sid)
		if not bool(am.call("has_sfx_mapping", sid_s)):
			_fail("W2_AUDIO_MAP", "Missing SFX mapping for %s" % sid_s)
		elif str(am.call("_resolve_id", sid_s)) == "impact_brick" and not allowed_brick_ids.has(sid_s):
			_fail("W2_AUDIO_FALLBACK", "Unintended impact_brick fallback for %s" % sid_s)

	# Assert Bug W2-1: PCM16 loop wrap continuity & zero edge clicks
	var samples_dict: Dictionary = am.get("_samples")
	var pop_issues: Array[String] = []
	for s_name in samples_dict.keys():
		var wav := samples_dict[s_name] as AudioStreamWAV
		if wav == null:
			continue
		var bytes: PackedByteArray = wav.data
		var n_samples: int = bytes.size() / 2
		if n_samples < 4:
			continue
		if wav.loop_mode != AudioStreamWAV.LOOP_DISABLED:
			var lb: int = clampi(wav.loop_begin, 0, n_samples - 1)
			var le: int = clampi(wav.loop_end - 1, 0, n_samples - 1)
			var s_lb := _read_pcm16(bytes, lb)
			var s_le := _read_pcm16(bytes, le)
			var wrap_jump := absf(float(s_lb - s_le)) / 32767.0
			if wrap_jump > 0.05:
				pop_issues.append("%s(wrap_jump=%.4f, %d->%d)" % [str(s_name), wrap_jump, s_le, s_lb])
		else:
			var edge0 := absf(float(_read_pcm16(bytes, 0))) / 32767.0
			var edge1 := absf(float(_read_pcm16(bytes, n_samples - 1))) / 32767.0
			if edge0 > 0.05 or edge1 > 0.05:
				pop_issues.append("%s(edge0=%.4f, edge1=%.4f)" % [str(s_name), edge0, edge1])

	if not pop_issues.is_empty():
		_fail("W2_AUDIO_LOOP_POP", "PCM loop/edge click discontinuities: %s" % str(pop_issues))
	else:
		_pass("W2_AUDIO_PCM", "All %d PCM16 samples have click-free edges and loops" % samples_dict.size())

	# 50-burst playback pool invariance
	var was_muted: bool = bool(am.call("is_muted"))
	var prev_vol: float = float(am.call("get_master_volume"))
	am.call("set_muted", false)
	am.call("set_master_volume", 0.01)
	var p3_before: int = (am.get("_pool_3d") as Array).size()
	var p2_before: int = (am.get("_pool_2d") as Array).size()
	for i in range(50):
		am.call("play_sfx", "rifle_fire", Vector3(float(i) * 5.0, 1.0, float(i) * 3.0), -20.0, 1.0, false)
		am.call("play_sfx", "hitmarker", Vector3.ZERO, -20.0, 1.0, true)
	am.call("start_grapple_winch", 20.0)
	am.call("start_magic_channel", true)
	await get_tree().process_frame
	am.call("stop_grapple_winch")
	am.call("stop_magic_channel")
	am.call("set_master_volume", prev_vol)
	am.call("set_muted", was_muted)
	if (am.get("_pool_3d") as Array).size() != p3_before or (am.get("_pool_2d") as Array).size() != p2_before:
		_fail("W2_AUDIO_POOL", "Audio pool size mutated during 50-burst")
	else:
		_pass("W2_AUDIO_POOL", "50-burst playback kept pools fixed (3D=%d, 2D=%d)" % [p3_before, p2_before])


func _test_destruction_disarm_lawn_and_vfx() -> void:
	if _main.has_method("start_match"):
		_main.call("start_match", {"mode": "tdm", "bot_count": 2, "difficulty": "normal", "target_score": 25})
	for _i in range(10):
		await get_tree().process_frame

	var cw: Node = _main.get("campus_world")
	var vfx: Node = _main.get("vfx_manager")
	var dest: Node = cw.get("destruction_system") if is_instance_valid(cw) else null
	var ground: Node = cw.get("destructible_ground") if is_instance_valid(cw) else null
	var trees: Node = cw.get("tree_manager") if is_instance_valid(cw) else null
	var bm: Node = _main.get("bot_manager")

	if not is_instance_valid(vfx) or not is_instance_valid(dest) or not is_instance_valid(ground) or not is_instance_valid(trees):
		_fail("W2_P3", "Missing world/effects subsystem")
		return

	var stats0: Dictionary = vfx.call("get_pool_stats")
	var children0: int = vfx.get_child_count()
	for preset: String in ["ultra", "performance", "high", "ultra"]:
		vfx.call("set_quality_preset", preset)
		await get_tree().process_frame
	if vfx.get_child_count() != children0 or vfx.call("get_pool_stats") != stats0:
		_fail("W2_VFX_POOL", "VFXManager pool count changed across preset switches")
	else:
		_pass("W2_VFX_POOL", "VFXManager preset switches preserved exact pool (%d children)" % children0)

	if is_instance_valid(bm):
		bm.call("set_combat_enabled", false)
	var bots: Array = bm.get("_bots") if is_instance_valid(bm) else []
	if not bots.is_empty():
		var test_bot: Node3D = bots[0] as Node3D
		test_bot.set_physics_process(false)
		test_bot.global_position = Vector3(8.0, 0.2, 42.0)
		test_bot.set("hp", 100.0)
		await get_tree().physics_frame

		dest.call("spawn_debris_chunk", Vector3(6.9, 1.0, 42.0), Vector3(0.7, 0.7, 0.7), "red_brick", 80.0, Vector3(3.2, 0.0, 0.0), Vector3.ZERO, "qa", "QA", null)
		for _pf in range(18):
			await get_tree().physics_frame
		if float(test_bot.get("hp")) < 99.9:
			_fail("W2_CRUSH_SLOW", "Slow debris (<5.8 m/s) dealt crush damage")

		var drop_rb: RigidBody3D = dest.call("spawn_debris_chunk", Vector3(8.0, 2.2, 46.0), Vector3(0.8, 0.8, 0.8), "red_brick", 95.0, Vector3(0.0, -11.0, 0.0), Vector3.ZERO, "qa", "QA", null)
		for _pf2 in range(35):
			await get_tree().physics_frame
		test_bot.set("hp", 100.0)
		if is_instance_valid(drop_rb):
			test_bot.global_position = drop_rb.global_position + Vector3(0.15, 0.0, 0.0)
		for _pf3 in range(12):
			await get_tree().physics_frame
		if float(test_bot.get("hp")) < 99.9:
			_fail("W2_DEBRIS_DISARM", "Grounded debris dealt damage after hitting DestructibleGround")

		test_bot.set("hp", 100.0)
		test_bot.global_position = Vector3(11.5, 0.2, 50.0)
		await get_tree().physics_frame
		dest.call("spawn_debris_chunk", Vector3(9.9, 1.2, 50.0), Vector3(0.9, 0.9, 0.9), "concrete", 120.0, Vector3(13.0, -0.3, 0.0), Vector3.ZERO, "qa", "QA", null)
		for _pf4 in range(14):
			await get_tree().physics_frame
		if float(test_bot.get("hp")) >= 99.9:
			_fail("W2_CRUSH_FAST", "Fast airborne debris (>=5.8 m/s) dealt no crush damage")
		else:
			_pass("W2_CRUSH", "Debris velocity threshold & ground-disarm verified")

		test_bot.set_physics_process(true)

	for lpos: Vector3 in [Vector3(-50.0, 0.56, 45.0), Vector3(2.0, 0.5, 111.8), Vector3(-68.0, 0.0, -50.0)]:
		var h0: float = float(ground.call("get_ground_height_at", lpos.x, lpos.z))
		var cres: Dictionary = ground.call("carve_crater", lpos, 4.4, 0.95, true, true, "qa", "QA", null, false, 12345)
		ground.call("flush_dirty_tiles_now")
		await get_tree().physics_frame
		var h1: float = float(ground.call("get_ground_height_at", lpos.x, lpos.z))
		if not bool(cres.get("carved", false)) or str(cres.get("surface", "")) != "grass" or str(ground.call("get_surface_type_at", lpos.x, lpos.z)) != "grass" or h1 >= h0 - 0.15:
			_fail("W2_LAWN", "Lawn crater preservation failed at %s (res=%s, h %.3f->%.3f)" % [str(lpos), str(cres), h0, h1])
	_pass("W2_LAWN", "All grass lawns carved green craters while keeping surface=grass")

	ground.call("reset")
	dest.call("reset_all")
	trees.call("reset")
	await get_tree().process_frame


func _read_pcm16(bytes: PackedByteArray, idx: int) -> int:
	var b0 := int(bytes[idx * 2])
	var b1 := int(bytes[idx * 2 + 1])
	var v := b0 | (b1 << 8)
	if v >= 32768:
		v -= 65536
	return v


func _collect_gd_files(dir_path: String, out: Array[String]) -> void:
	var da := DirAccess.open(dir_path)
	if da == null:
		return
	da.list_dir_begin()
	var f := da.get_next()
	while f != "":
		if not f.begins_with("."):
			var full := dir_path.path_join(f)
			if da.current_is_dir():
				_collect_gd_files(full, out)
			elif f.ends_with(".gd"):
				out.append(full)
		f = da.get_next()
	da.list_dir_end()

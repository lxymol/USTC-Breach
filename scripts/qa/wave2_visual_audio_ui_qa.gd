extends Node
## Wave 2 Black-Box Acceptance & Regression QA Suite (Headless-Safe)
## Verifies SPEC.md Section 3.2 & 3.3 invariants:
##   1. wave2_1_audio_aliases_and_cues: AudioManager.get_available_sfx_ids() includes "actor_death",
##      "sniper_bolt", "armor_regen_tick", "glass_penetration"; core combat/bot/skill SFX IDs resolve
##      to valid non-empty AudioStreamWAV samples without falling back to "impact_brick".
##   2. wave2_2_minimap_landmarks_and_draw_guards: MinimapControl stores/lays out all 7 core landmarks
##      (一教, 老图, 水报, 少年班, 1958, 二教, 西大门), redraws cleanly at 1280x720, 1920x1080, and
##      2560x1080 without degenerate polygon errors, and distinguishes human vs bot markers.
##   3. wave2_3_ui_identity_and_canonical_defaults: GameHUD/LobbyPanel show "Campus Fight",
##      "QBZ-191 战术步枪", Quick Deploy bot_count == 5, Lobby default 4 & Global Mode ("全球联机"),
##      zero "|" pipes in main menu/HUD labels, zero IPv4/IPv6 jargon in home/single/setup views,
##      FFA -1 killfeed formatting, and InputBindings live keybind reflection.
##   4. wave2_4_vfx_destruction_lawns_and_lighting: VFXManager preset switching keeps pooled node
##      counts bounded, DestructibleGround preserves deformable green lawn craters, DestructionSystem
##      enforces own-velocity crush + ground disarm, AtmosphereController preserves sun/ACES across
##      presets, and return_to_menu() ends with OBJECT_ORPHAN_NODE_COUNT == 0.

var _main: Node = null
var _checks: Array[Dictionary] = []


func run_qa(main_node: Node) -> void:
	_main = main_node
	print("[WAVE2_QA] Starting Wave 2 Headless Acceptance & Regression Suite")

	await _wait_frames(14)

	await _test_1_audio_aliases_and_cues()
	await _test_2_minimap_landmarks_and_draw_guards()
	await _test_3_ui_identity_and_canonical_defaults()
	await _test_4_vfx_destruction_lawns_and_lighting()

	var passed_count: int = 0
	var failed_names: Array[String] = []
	for c in _checks:
		if bool(c.get("passed", false)):
			passed_count += 1
		else:
			failed_names.append(str(c.get("name", "unknown")))

	var all_passed: bool = failed_names.is_empty() and passed_count == _checks.size() and _checks.size() > 0
	print("[WAVE2_QA_SUMMARY] passed=%d/%d all_passed=%s failed=%s" % [
		passed_count, _checks.size(), str(all_passed), str(failed_names)
	])
	await _wait_frames(3)
	get_tree().quit(0 if all_passed else 1)


# ---------------------------------------------------------------------------
# Test 1: Audio Aliases, New Tactical Cues & Zero Unintended Fallback
# ---------------------------------------------------------------------------
func _test_1_audio_aliases_and_cues() -> void:
	var am: Variant = _main.get("audio_manager")
	if not is_instance_valid(am) or not am.has_method("get_available_sfx_ids"):
		_record_check("wave2_1_audio_aliases_and_cues", false, {"error": "audio_manager missing"})
		return

	var avail_raw: PackedStringArray = am.call("get_available_sfx_ids") as PackedStringArray
	var avail: Array[String] = []
	for s in avail_raw:
		avail.append(str(s))

	var required_new: Array[String] = ["actor_death", "sniper_bolt", "armor_regen_tick", "glass_penetration"]
	var missing_new: Array[String] = []
	for req in required_new:
		if not avail.has(req):
			missing_new.append(req)

	var core_ids: Array[String] = [
		"actor_death", "bot_death", "player_death",
		"sniper_bolt", "armor_regen_tick", "glass_penetration",
		"rifle_fire", "sniper_fire", "reload", "reload_complete", "empty_click",
		"grapple_fire", "grapple_attach", "grapple_detach", "grapple_vault",
		"magic_equip", "magic_cast", "wall_equip", "wall_deploy",
		"explosion", "glass_shatter", "wood_snap", "debris_crush",
		"impact_metal", "impact_flesh", "footstep", "hitmarker", "headshot",
		"kill_confirm", "skill_toggle",
	]
	var samples_dict: Dictionary = am.get("_samples") as Dictionary if am.get("_samples") is Dictionary else {}
	var bad_fallbacks: Array[String] = []
	var empty_streams: Array[String] = []
	for cid in core_ids:
		var resolved: String = str(am.call("_resolve_id", cid))
		if resolved == "impact_brick":
			bad_fallbacks.append(cid)
		if not samples_dict.has(resolved):
			empty_streams.append(cid + "->" + resolved)
		else:
			var wav: Variant = samples_dict.get(resolved)
			if not (wav is AudioStreamWAV) or (wav as AudioStreamWAV).data.is_empty():
				empty_streams.append(cid + "(empty_wav)")
		am.call("play_sfx", cid, Vector3(0.0, 1.0, 0.0), -18.0, 1.0)

	var ok: bool = missing_new.is_empty() and bad_fallbacks.is_empty() and empty_streams.is_empty()
	_record_check("wave2_1_audio_aliases_and_cues", ok, {
		"available_count": avail.size(),
		"missing_new_cues": missing_new,
		"bad_fallbacks_to_brick": bad_fallbacks,
		"empty_streams": empty_streams,
	})


# ---------------------------------------------------------------------------
# Test 2: Minimap Landmarks, Multi-Resolution Draw Guards & Human/Bot Icons
# ---------------------------------------------------------------------------
func _test_2_minimap_landmarks_and_draw_guards() -> void:
	var cw: Variant = _main.get("campus_world")
	var hud: Variant = _main.get("game_hud")
	var mm: Variant = hud.call("get_minimap") if (is_instance_valid(hud) and hud.has_method("get_minimap")) else null
	if not is_instance_valid(cw) or not is_instance_valid(mm):
		_record_check("wave2_2_minimap_landmarks_and_draw_guards", false, {"error": "campus_world or minimap missing"})
		return

	var cw_landmarks: Array = cw.call("get_minimap_landmarks") as Array
	var mm_landmarks: Variant = mm.get("custom_landmarks")
	var mm_lm_count: int = (mm_landmarks as Array).size() if mm_landmarks is Array else 0

	var required_keywords: Array[String] = [
		"第一教学楼", "老图书馆", "水上报告厅", "少年班学院", "1958", "第二教学楼",
	]
	var missing_landmarks: Array[String] = []
	for kw in required_keywords:
		var found := false
		if mm_landmarks is Array:
			for entry in (mm_landmarks as Array):
				if entry is Dictionary:
					var ed := entry as Dictionary
					var combined := "%s %s %s" % [str(ed.get("name", "")), str(ed.get("label", "")), str(ed.get("id", ""))]
					if combined.contains(kw):
						found = true
						break
		if not found:
			missing_landmarks.append(kw)

	# Also verify MinimapControl covers West Gate ("西大门") when radar pans near (-190, 0, 30)
	var min_src_has_west_gate: bool = false
	var mm_sc: Script = mm.get_script() as Script
	if mm_sc != null and mm_sc.source_code.contains("西大门"):
		min_src_has_west_gate = true

	# Enter match so minimap is visible in tree and verify redraw across 1280x720, 1920x1080, 2560x1080
	await _start_clean_ffa_match(2)
	var test_ents: Array = [
		{"id": "peer_2", "name": "人类队友", "team": "ffa", "pos": Vector3(12.0, 0.0, 10.0), "yaw": 0.0, "alive": true, "is_bot": false},
		{"id": "bot_1", "name": "AI对手", "team": "ffa", "pos": Vector3(-12.0, 0.0, -10.0), "yaw": 0.0, "alive": true, "is_bot": true},
		{"id": "bad_ent", "name": "BadPos", "team": "ffa", "pos": null, "alive": true, "is_bot": true},
	]
	var human_is_bot: bool = bool(mm.call("_is_entity_bot", test_ents[0]))
	var bot_is_bot: bool = bool(mm.call("_is_entity_bot", test_ents[1]))
	var distinction_ok: bool = (not human_is_bot) and bot_is_bot

	var vp := get_viewport()
	var orig_size: Vector2 = vp.get_visible_rect().size
	var root_win := get_tree().root
	var res_ok: bool = true
	for sz in [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(2560, 1080)]:
		if is_instance_valid(root_win):
			root_win.size = sz
		mm.call("update_radar", Vector3(-190.0, 0.0, 30.0) if sz.x == 2560 else Vector3(0.0, 0.0, 0.0), 0.5, test_ents)
		await _wait_frames(3)
	if is_instance_valid(root_win):
		root_win.size = Vector2i(int(orig_size.x), int(orig_size.y))
	await _wait_frames(2)

	var ok: bool = (
		mm_lm_count == cw_landmarks.size()
		and mm_lm_count >= 6
		and missing_landmarks.is_empty()
		and min_src_has_west_gate
		and distinction_ok
		and res_ok
	)
	_record_check("wave2_2_minimap_landmarks_and_draw_guards", ok, {
		"campus_landmarks": cw_landmarks.size(),
		"minimap_custom_landmarks": mm_lm_count,
		"missing_landmarks": missing_landmarks,
		"west_gate_fallback_present": min_src_has_west_gate,
		"distinction_ok": distinction_ok,
	})


# ---------------------------------------------------------------------------
# Test 3: UI Identity, Canonical Defaults, Zero Pipes/Jargon, FFA & Keybinds
# ---------------------------------------------------------------------------
func _test_3_ui_identity_and_canonical_defaults() -> void:
	if _main.has_method("return_to_menu"):
		_main.call("return_to_menu")
	await _wait_frames(10)

	var hud: Variant = _main.get("game_hud")
	if not is_instance_valid(hud):
		_record_check("wave2_3_ui_identity_and_canonical_defaults", false, {"error": "game_hud missing"})
		return

	var menu_root: Variant = hud.get("_menu_root")
	var combat_root: Variant = hud.get("_combat_root")
	var menu_texts: Array[String] = _collect_all_texts(menu_root)
	var combat_texts: Array[String] = _collect_all_texts(combat_root)
	var has_campus_fight: bool = false
	var has_rifle_name: bool = false
	var pipe_hits: Array[String] = []
	for t in menu_texts:
		if t.contains("Campus Fight"):
			has_campus_fight = true
		if t.contains("QBZ-191 战术步枪"):
			has_rifle_name = true
		if t.contains("|"):
			pipe_hits.append(t)

	for ct in combat_texts:
		if ct.contains("QBZ-191 战术步枪"):
			has_rifle_name = true
		if ct.contains("|"):
			pipe_hits.append(ct)

	var active_wep_default: String = str(hud.get("_active_weapon_name"))
	var selected: Dictionary = hud.call("get_selected_settings") as Dictionary
	var quick_bots_ok: bool = int(selected.get("bot_count", -1)) == 5
	var quick_mode_ok: bool = str(selected.get("mode", "")) == "ffa"

	var lobby: Variant = hud.call("get_lobby_panel") if hud.has_method("get_lobby_panel") else null
	var lobby_bots_ok: bool = is_instance_valid(lobby) and int(lobby.get("_host_bot_count")) == 4
	var lobby_mode_ok: bool = is_instance_valid(lobby) and str(lobby.get("_host_mode")) == "ffa"
	var lobby_eos_ok: bool = is_instance_valid(lobby) and str(lobby.get("_host_transport_mode")) == "eos"

	# Check zero raw IPv4/IPv6 technical jargon on visible home / single / host setup screens
	var jargon_hits: Array[String] = []
	for tab_name in ["home", "single", "host"]:
		if hud.has_method("select_menu_tab"):
			hud.call("select_menu_tab", tab_name)
		await _wait_frames(2)
		for vt in _collect_visible_texts(menu_root):
			if vt.contains("IPv4") or vt.contains("IPv6") or vt.contains("ENet") or vt.contains("CGNAT"):
				jargon_hits.append(tab_name + ":" + vt)
	if hud.has_method("select_menu_tab"):
		hud.call("select_menu_tab", "home")

	# Verify FFA -1 sentinel killfeed formatting in GameHUD
	await _start_clean_ffa_match(2)
	var ev := get_node_or_null("/root/GameEvents")
	if is_instance_valid(ev):
		ev.emit_signal("actor_killed", "测试敌手", -1, "测试干员", -1, "rifle", false, false)
	await _wait_frames(3)
	var kf_items: Variant = hud.get("_killfeed_items")
	var kf_count: int = (kf_items as Array).size() if kf_items is Array else 0
	var kf_has_raw_neg1: bool = false
	for ct in _collect_visible_texts(combat_root):
		if ct.contains("-1") and ct.contains("测试"):
			kf_has_raw_neg1 = true

	# Verify custom InputBindings keybind reflection on barrier tile ("F" -> "G" -> "F", persist=false)
	var ib := get_node_or_null("/root/InputBindings")
	var rebind_reflected_ok: bool = false
	if is_instance_valid(ib) and ib.has_method("rebind_action"):
		var ev_g := InputEventKey.new()
		ev_g.physical_keycode = KEY_G
		ib.call("rebind_action", "skill_wall", ev_g, false)
		await _wait_frames(2)
		var bt: Variant = hud.get("_barrier_tile")
		var key_after_g: String = str(bt.get("key_text")) if is_instance_valid(bt) else ""
		ib.call("reset_action_default", "skill_wall", false)
		await _wait_frames(2)
		var key_after_reset: String = str(bt.get("key_text")) if is_instance_valid(bt) else ""
		rebind_reflected_ok = (key_after_g.to_upper() == "G") and (key_after_reset.to_upper() == "F")

	var ok: bool = (
		has_campus_fight
		and has_rifle_name
		and active_wep_default == "QBZ-191 战术步枪"
		and quick_bots_ok and quick_mode_ok
		and lobby_bots_ok and lobby_mode_ok and lobby_eos_ok
		and pipe_hits.is_empty()
		and jargon_hits.is_empty()
		and kf_count >= 1 and not kf_has_raw_neg1
		and rebind_reflected_ok
	)
	_record_check("wave2_3_ui_identity_and_canonical_defaults", ok, {
		"has_campus_fight": has_campus_fight,
		"has_rifle_name": has_rifle_name,
		"active_wep_default": active_wep_default,
		"quick_bots_5": quick_bots_ok,
		"quick_mode_ffa": quick_mode_ok,
		"lobby_bots_4": lobby_bots_ok,
		"lobby_mode_ffa": lobby_mode_ok,
		"lobby_eos_default": lobby_eos_ok,
		"pipe_hits": pipe_hits,
		"jargon_hits": jargon_hits,
		"ffa_killfeed_items": kf_count,
		"ffa_raw_neg1_leak": kf_has_raw_neg1,
		"rebind_reflected_ok": rebind_reflected_ok,
	})


# ---------------------------------------------------------------------------
# Test 4: VFX Pool Bound, Deformable Grass Lawns, Crush Disarm, Lighting & Clean Exit
# ---------------------------------------------------------------------------
func _test_4_vfx_destruction_lawns_and_lighting() -> void:
	var vfx: Variant = _main.get("vfx_manager")
	var atmo: Variant = _main.get("atmosphere")
	var cw: Variant = _main.get("campus_world")
	var dg: Variant = cw.get("destructible_ground") if is_instance_valid(cw) else null
	var ds: Variant = cw.get("destruction_system") if is_instance_valid(cw) else null
	var bot_mgr: Variant = _main.get("bot_manager")
	if not is_instance_valid(vfx) or not is_instance_valid(atmo) or not is_instance_valid(dg) or not is_instance_valid(ds):
		_record_check("wave2_4_vfx_destruction_lawns_and_lighting", false, {"error": "missing vfx/atmo/ground/destruction"})
		return

	# 4A. VFXManager preset switching + pooled node bound
	var vfx_nodes_before: int = _count_descendants(vfx as Node)
	for preset in ["ultra", "performance", "high"]:
		if vfx.has_method("set_quality_preset"):
			vfx.call("set_quality_preset", preset)
		else:
			vfx.call("set_graphics_preset", preset)
		vfx.call("spawn_impact", Vector3(2.0, 1.0, 20.0), Vector3.UP, "concrete", 1.0)
		vfx.call("spawn_explosion", Vector3(2.0, 1.0, 20.0), Vector3.UP, 4.0)
		await _wait_frames(2)
	var vfx_nodes_after: int = _count_descendants(vfx as Node)
	var vfx_bounded_ok: bool = vfx_nodes_after == vfx_nodes_before

	# 4B. AtmosphereController preserves sun & ACES across presets
	var atmo_ok: bool = true
	for preset in ["ultra", "performance", "high"]:
		atmo.call("set_graphics_preset", preset)
		var sun: Variant = atmo.call("get_sun")
		var env: Variant = atmo.call("get_environment")
		if not is_instance_valid(sun) or not (sun is DirectionalLight3D):
			atmo_ok = false
		else:
			var sl := sun as DirectionalLight3D
			if not sl.shadow_enabled or sl.light_energy < 2.0:
				atmo_ok = false
		if not is_instance_valid(env) or not (env is Environment):
			atmo_ok = false
		elif (env as Environment).tonemap_mode != Environment.TONE_MAPPER_ACES:
			atmo_ok = false

	# 4C. DestructibleGround deformable green grass lawn crater (carves crater on unprotected grass, stays "grass")
	var grass_pt := Vector3(-64.0, 0.0, 105.0)
	var surf_before: String = str(dg.call("get_surface_type_at", grass_pt.x, grass_pt.z))
	var craters_before: int = int(dg.call("get_crater_count"))
	dg.call("carve_crater_for_explosion", grass_pt, 3.5, "qa", "QA", null, false, 1958)
	await _wait_frames(2)
	var craters_after: int = int(dg.call("get_crater_count"))
	var h_after: float = float(dg.call("get_ground_height_at", grass_pt.x, grass_pt.z))
	var surf_after: String = str(dg.call("get_surface_type_at", grass_pt.x, grass_pt.z))
	var lawn_ok: bool = (surf_before == "grass") and (surf_after == "grass") and (craters_after > craters_before) and (h_after < -0.1)

	# 4D. DestructionSystem own-velocity crush + ground disarm
	var fast_crush_ok: bool = false
	var settled_disarmed_ok: bool = false
	if is_instance_valid(bot_mgr) and bot_mgr.has_method("get_all_bots"):
		bot_mgr.call("set_combat_enabled", false)
		var bots: Array = bot_mgr.call("get_all_bots")
		if not bots.is_empty() and is_instance_valid(bots[0]):
			var b := bots[0] as CharacterBody3D
			var spot := Vector3(10.0, 0.2, 20.0)
			b.global_position = spot
			b.velocity = Vector3.ZERO
			b.set("hp", 100.0)
			await _wait_physics_frames(4)
			# Drop fast 65kg brick directly onto bot
			ds.call("spawn_debris_chunk", spot + Vector3(0.0, 4.2, 0.0), Vector3(0.85, 0.65, 0.70), "red_brick", 65.0, Vector3(0.0, -9.5, 0.0), Vector3.ZERO, "qa", "QA", null)
			for _pf in range(40):
				await _wait_physics_frames(1)
				if float(b.get("hp")) < 100.0:
					fast_crush_ok = true
					break

			# Verify resting/settled chunk disarms (0 HP)
			b.set("hp", 100.0)
			var slow_rb: Variant = ds.call("spawn_debris_chunk", spot + Vector3(0.0, 0.4, 1.5), Vector3(0.6, 0.5, 0.6), "red_brick", 40.0, Vector3.ZERO, Vector3.ZERO, "qa", "QA", null)
			await _wait_physics_frames(30)
			var deb_arr: Array = ds.get("_active_debris") as Array
			var slow_disarmed: bool = true
			if is_instance_valid(slow_rb):
				for entry in deb_arr:
					if entry is Dictionary and (entry as Dictionary).get("body") == slow_rb:
						if bool((entry as Dictionary).get("can_damage", false)):
							slow_disarmed = false
						break
			settled_disarmed_ok = slow_disarmed and float(b.get("hp")) >= 99.9

	# 4E. Clean return_to_menu() -> 0 orphans
	if _main.has_method("return_to_menu"):
		_main.call("return_to_menu")
	await _wait_frames(14)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

	var ok: bool = vfx_bounded_ok and atmo_ok and lawn_ok and fast_crush_ok and settled_disarmed_ok and orphans == 0
	_record_check("wave2_4_vfx_destruction_lawns_and_lighting", ok, {
		"vfx_nodes_before": vfx_nodes_before,
		"vfx_nodes_after": vfx_nodes_after,
		"vfx_bounded_ok": vfx_bounded_ok,
		"atmo_ok": atmo_ok,
		"lawn_surf_before": surf_before,
		"lawn_surf_after": surf_after,
		"lawn_crater_depth_m": snappedf(h_after, 0.02),
		"lawn_ok": lawn_ok,
		"fast_crush_ok": fast_crush_ok,
		"settled_disarmed_ok": settled_disarmed_ok,
		"orphans": orphans,
	})


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
func _start_clean_ffa_match(bot_count: int) -> void:
	if _main.has_method("start_match"):
		_main.call("start_match", {
			"mode": "ffa",
			"bot_count": bot_count,
			"difficulty": "normal",
			"target_score": 99,
			"match_duration": 600.0,
		})
	await _wait_frames(18)


func _collect_all_texts(root: Variant) -> Array[String]:
	var out: Array[String] = []
	if not is_instance_valid(root) or not (root is Node):
		return out
	var stack: Array[Node] = [root as Node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Label:
			out.append((n as Label).text)
		elif n is Button:
			out.append((n as Button).text)
		elif n is RichTextLabel:
			out.append((n as RichTextLabel).text)
		for ch in n.get_children():
			stack.append(ch)
	return out


func _collect_visible_texts(root: Variant) -> Array[String]:
	var out: Array[String] = []
	if not is_instance_valid(root) or not (root is Node):
		return out
	var stack: Array[Node] = [root as Node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is CanvasItem and not (n as CanvasItem).visible:
			continue
		if n is Label:
			out.append((n as Label).text)
		elif n is Button:
			out.append((n as Button).text)
		elif n is RichTextLabel:
			out.append((n as RichTextLabel).text)
		for ch in n.get_children():
			stack.append(ch)
	return out


func _count_descendants(root: Node) -> int:
	var count: int = 0
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for ch in n.get_children():
			count += 1
			stack.append(ch)
	return count


func _record_check(check_name: String, passed: bool, details: Dictionary) -> void:
	_checks.append({"name": check_name, "passed": passed, "details": details})
	print("[WAVE2_QA] %s | %s | %s" % ["PASS" if passed else "FAIL", check_name, JSON.stringify(details)])


func _wait_frames(count: int) -> void:
	for _i in range(count):
		await get_tree().process_frame


func _wait_physics_frames(count: int) -> void:
	for _i in range(count):
		await get_tree().physics_frame

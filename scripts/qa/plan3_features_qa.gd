extends Node
## Plan 3 Black-Box Acceptance & Challenger QA Suite (Headless-Safe, v4.7.0 -> v5.0.0)
## Verifies SPEC.md Section 1 & Section 4 Milestones A, B, D via:
##   godot_console --headless --mute --path e:\ustcgame -- --qa-script res://scripts/qa/plan3_features_qa.gd
##
## Coverage:
##   1. Frozen Baseline & Hygiene (project.godot + 6 autoload SHA-256, EXPECTED_RPC_SHA256,
##      zero unicode escapes, zero forbidden macOS private font names, driver.windows="d3d12", no set_script/CACHE_MODE_IGNORE).
##   2. Pillar 1 (Weapons, Arms & Q Orb): WeaponMeshFactory PBR textures + uv1_triplanar/uv1_scale +
##      with_first_person_details 1P/3P gating; WeaponManager.get_viewmodel_qa_metrics();
##      left-rail diegetic ammo strip cyan -> amber -> crimson + ADS centerline clearance;
##      16-slot brass casing pool zero-leak; BoneAttachment3D forearm.l/forearm.r cuffs + wrist
##      telemetry; Q knuckle conduits hidden outside Q mode; Q quantum plasma orb translucency &
##      zero inverted smoothstep() calls in shaders.
##   3. Pillar 2 (Water, Wing Stress, Bot Hit-Flash, HUD): USTCH2OAuditorium water shader
##      (analytical normals, no TANGENT/BINORMAL/NORMAL_MAP, no inverted smoothstep, shared across
##      pond/basin/lake); DestructionSystem.wing_stress_warning on 2-col & 4-col wings < 0.38
##      strictly once per wing per match, suppressed on same-blast collapse / silent_replay /
##      force_collapse_wing_for_qa, reset on reset(); AudioManager "building_stress_creak";
##      VFXManager.spawn_wing_stress_plume; GameHUD._wing_stress_banner; BotRig & RemotePlayer
##      Fresnel rim ShaderMaterial 0.11s flash; TacticalReticleLayer speedlines inner_frac >= 0.66
##      on grapple > 14 m/s & tapered Crouch-Slide; low-HP vignette at HP == 30.0; dynamic
##      version.json title badge.
##   4. Clean teardown & OBJECT_ORPHAN_NODE_COUNT == 0.

const _WeaponMeshFactory := preload("res://scripts/player/weapon_mesh_factory.gd")
const _USTCH2OAuditoriumScript := preload("res://scripts/world/ustc_h2o_auditorium.gd")
const _BotRigScript := preload("res://scripts/ai/bot_rig.gd")
const _RemotePlayerScript := preload("res://scripts/player/remote_player.gd")

const EXPECTED_RPC_SHA256 := "57c9b652128158d90a2d0d8476648a62231ede181f85f3729f74efb3feefbd05"
const FROZEN_SHA256: Dictionary = {
	"res://project.godot": "37f6625396c6905e452b5be04c29bc210dd65407512e1d7f6cae405cf7efaa7b",
	"res://scripts/core/game_events.gd": "b353fa8674074d03a947a62ac4e732f889ef5b873baeb18a4ca527d87bb246d5",
	"res://scripts/core/game_config.gd": "02b476526a254021043d48b410a0ca854b8352547e0ece67664084e7eae69794",
	"res://scripts/core/asset_library.gd": "87de367e30af990ed72be02853b716eef9231df00cae63f29275c1d3020d100a",
	"res://scripts/core/input_bindings.gd": "782bda11d20d1901308f58f6eb92b580281c320e63ed8f0ed15ca1e86b90e6b4",
	"res://scripts/core/player_profile.gd": "d97ddbbde2b96b2d6a439a01fc0de4e3875c21827915370a9a44427b8dcccc91",
	"res://scripts/net/network_manager.gd": "ded7328f64ffbecd1c6433e140b3f4f5fb9c958168bf4b10daaff7f6ef42bb13",
}

var _main: Node = null
var _checks: Array[Dictionary] = []
var _stress_warnings: Array[Dictionary] = []
var _sfx_events: Array[Dictionary] = []


func run_qa(main_node: Node) -> void:
	_main = main_node
	print("[PLAN3_QA] Starting Plan 3 Headless Acceptance & Challenger Suite")
	await _wait_frames(12)

	_test_1_frozen_baseline_and_hygiene()
	await _test_2_pillar1_weapons_arms_q_orb()
	await _test_3_pillar2_water_stress_flash_hud()
	await _test_4_clean_exit_zero_orphans()

	var passed_count: int = 0
	var failed_names: Array[String] = []
	for c in _checks:
		if bool(c.get("passed", false)):
			passed_count += 1
		else:
			failed_names.append(str(c.get("name", "unknown")))

	var all_passed: bool = failed_names.is_empty() and passed_count == _checks.size() and _checks.size() > 0
	print("[PLAN3_QA_SUMMARY] passed=%d/%d all_passed=%s failed=%s" % [
		passed_count, _checks.size(), str(all_passed), str(failed_names)
	])
	await _wait_frames(3)
	get_tree().quit(0 if all_passed else 1)


# ---------------------------------------------------------------------------
# 1. Frozen Baseline & Hygiene Invariants
# ---------------------------------------------------------------------------
func _test_1_frozen_baseline_and_hygiene() -> void:
	var hash_mismatches: Array[String] = []
	for path in FROZEN_SHA256.keys():
		if not FileAccess.file_exists(path):
			hash_mismatches.append("%s(missing)" % path)
			continue
		var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
		var ctx := HashingContext.new()
		ctx.start(HashingContext.HASH_SHA256)
		ctx.update(bytes)
		var got := ctx.finish().hex_encode().to_lower()
		var exp := str(FROZEN_SHA256[path]).to_lower()
		if got != exp:
			hash_mismatches.append("%s(got=%s)" % [path, got.left(12)])

	var nm: Node = get_node_or_null("/root/NetworkManager")
	var rpc_fp: String = _compute_rpc_fingerprint(nm)
	var rpc_ok: bool = (rpc_fp == EXPECTED_RPC_SHA256)

	var driver_win: String = str(ProjectSettings.get_setting("rendering/rendering_device/driver.windows", ""))
	var driver_ok: bool = (driver_win == "d3d12")

	var gd_files: Array[String] = []
	_collect_gd_files("res://scripts", gd_files)
	_collect_gd_files("res://tools", gd_files)

	var u_escape_regex := RegEx.new()
	var pat_u := char(92) + char(92) + "u[0-9a-fA-F]{4}"
	u_escape_regex.compile(pat_u)
	var forbidden_font := "Ping" + "Fang SC"
	var u_hits: Array[String] = []
	var font_hits: Array[String] = []
	for fpath in gd_files:
		var src: String = FileAccess.get_file_as_string(fpath)
		if u_escape_regex.search(src) != null:
			u_hits.append(fpath)
		if src.contains(forbidden_font):
			font_hits.append(fpath)

	var main_src: String = FileAccess.get_file_as_string("res://scripts/main.gd")
	var main_forbidden: Array[String] = []
	if main_src.contains("set_scri" + "pt("):
		main_forbidden.append("set_script(")
	if main_src.contains("CACHE_MODE_" + "IGNORE"):
		main_forbidden.append("CACHE_MODE_IGNORE")

	# Repo-wide inverted smoothstep(edge0 >= edge1) audit across res://scripts and res://shaders (.gd + .gdshader)
	var shader_scan_files: Array[String] = []
	_collect_files_by_exts("res://scripts", [".gd", ".gdshader"], shader_scan_files)
	_collect_files_by_exts("res://shaders", [".gd", ".gdshader"], shader_scan_files)
	var repo_smoothstep_hits: Dictionary = {}
	for sf in shader_scan_files:
		var ssrc: String = _strip_shader_comments(FileAccess.get_file_as_string(sf))
		var inv := _find_inverted_smoothsteps(ssrc)
		if not inv.is_empty():
			repo_smoothstep_hits[sf] = inv

	var ok: bool = (
		hash_mismatches.is_empty()
		and rpc_ok
		and driver_ok
		and u_hits.is_empty()
		and font_hits.is_empty()
		and main_forbidden.is_empty()
		and repo_smoothstep_hits.is_empty()
	)
	_record_check("plan3_1_frozen_baseline_and_hygiene", ok, {
		"hash_mismatches": hash_mismatches,
		"rpc_sha256": rpc_fp,
		"rpc_ok": rpc_ok,
		"driver_windows": driver_win,
		"u_escape_hits": u_hits,
		"forbidden_font_hits": font_hits,
		"main_forbidden": main_forbidden,
		"repo_smoothstep_scanned": shader_scan_files.size(),
		"repo_smoothstep_hits": repo_smoothstep_hits,
	})


# ---------------------------------------------------------------------------
# 2. Pillar 1: 1P Weapons PBR, Ammo Strip, Brass Pool, Forearm Cuffs & Q Orb
# ---------------------------------------------------------------------------
func _test_2_pillar1_weapons_arms_q_orb() -> void:
	# 2a. Check zero inverted smoothstep() calls in weapon_manager.gd & weapon_mesh_factory.gd
	var wm_src: String = FileAccess.get_file_as_string("res://scripts/player/weapon_manager.gd")
	var wmf_src: String = FileAccess.get_file_as_string("res://scripts/player/weapon_mesh_factory.gd")
	var wm_inverted := _find_inverted_smoothsteps(wm_src)
	var wmf_inverted := _find_inverted_smoothsteps(wmf_src)
	var shader_smoothstep_ok: bool = wm_inverted.is_empty() and wmf_inverted.is_empty()

	# 2b. WeaponMeshFactory: 3P default (false) vs 1P (true), PBR textures + uv1_triplanar/uv1_scale
	var wmf_script: Script = _WeaponMeshFactory as Script
	var rifle_3p_v: Variant = wmf_script.call("build_tactical_rifle", false)
	var sniper_3p_v: Variant = wmf_script.call("build_precision_sniper", false)
	var rifle_3p: Node3D = rifle_3p_v as Node3D if (is_instance_valid(rifle_3p_v) and rifle_3p_v is Node3D) else null
	var sniper_3p: Node3D = sniper_3p_v as Node3D if (is_instance_valid(sniper_3p_v) and sniper_3p_v is Node3D) else null
	var gating_3p_ok: bool = (
		is_instance_valid(rifle_3p)
		and is_instance_valid(sniper_3p)
		and not rifle_3p.has_meta("ammo_strip_bar")
		and not sniper_3p.has_meta("ammo_strip_bar")
		and rifle_3p.find_child("DiegeticAmmoStrip", true, false) == null
		and sniper_3p.find_child("DiegeticAmmoStrip", true, false) == null
	)
	if is_instance_valid(rifle_3p):
		rifle_3p.free()
	if is_instance_valid(sniper_3p):
		sniper_3p.free()

	var rifle_1p_v: Variant = _try_build_weapon_1p("build_tactical_rifle")
	var sniper_1p_v: Variant = _try_build_weapon_1p("build_precision_sniper")
	var rifle_1p: Node3D = rifle_1p_v as Node3D if is_instance_valid(rifle_1p_v) and rifle_1p_v is Node3D else null
	var sniper_1p: Node3D = sniper_1p_v as Node3D if is_instance_valid(sniper_1p_v) and sniper_1p_v is Node3D else null

	var pbr_triplanar_ok: bool = false
	var strip_1p_ok: bool = false
	if is_instance_valid(rifle_1p) and is_instance_valid(sniper_1p):
		var pbr_r := _inspect_weapon_pbr_materials(rifle_1p)
		var pbr_s := _inspect_weapon_pbr_materials(sniper_1p)
		pbr_triplanar_ok = bool(pbr_r.get("ok", false)) and bool(pbr_s.get("ok", false))

		var r_bar: Variant = rifle_1p.get_meta("ammo_strip_bar", null)
		var s_bar: Variant = sniper_1p.get_meta("ammo_strip_bar", null)
		var r_mat: Variant = rifle_1p.get_meta("ammo_strip_mat", null)
		var s_mat: Variant = sniper_1p.get_meta("ammo_strip_mat", null)
		var r_bolt: Variant = rifle_1p.get_meta("rifle_bolt_node", null)
		var r_strip_clear: bool = is_instance_valid(r_bar) and r_bar is Node3D and (r_bar as Node3D).position.x < -0.01 and (r_bar as Node3D).position.y < 0.236
		var s_strip_clear: bool = is_instance_valid(s_bar) and s_bar is Node3D and (s_bar as Node3D).position.x < -0.01 and (s_bar as Node3D).position.y < 0.240
		strip_1p_ok = (
			r_strip_clear and s_strip_clear
			and is_instance_valid(r_mat) and is_instance_valid(s_mat)
			and is_instance_valid(r_bolt)
		)
	if is_instance_valid(rifle_1p):
		rifle_1p.free()
	if is_instance_valid(sniper_1p):
		sniper_1p.free()

	# 2c. Live WeaponManager metrics, diegetic ammo strip colors, 16-slot casing pool, cuffs & Q orb
	_main.call("start_match", {"mode": "sandbox", "bot_count": 0})
	await _wait_frames(14)

	var player: Node3D = _get_player()
	var wm: Node3D = player.get("weapon_manager") as Node3D if is_instance_valid(player) else null
	if not is_instance_valid(player) or not is_instance_valid(wm):
		_record_check("plan3_2_pillar1_weapons_arms_q_orb", false, {"error": "player or weapon_manager missing"})
		return

	player.call("set_input_enabled", false)
	player.call("set_camera_mode", "fps")
	player.call("qa_set_skill_equipped", false)
	player.call("qa_set_ads", false)
	wm.call("switch_weapon", "rifle")
	await _wait_frames(4)

	var metrics_ok: bool = false
	var metrics_init: Dictionary = {}
	if wm.has_method("get_viewmodel_qa_metrics"):
		metrics_init = wm.call("get_viewmodel_qa_metrics") as Dictionary
		metrics_ok = (
			bool(metrics_init.get("has_pbr_textures", false))
			and int(metrics_init.get("casing_pool_size", 0)) == 16
			and int(metrics_init.get("active_casings", -1)) == 0
			and bool(metrics_init.get("has_ammo_strip", false))
			and bool(metrics_init.get("has_forearm_cuffs", false))
			and bool(metrics_init.get("q_orb_shader_active", false))
		)

	# 2d. Diegetic ammo strip color progression: Cyan (>50%) -> Amber (25..50%) -> Crimson (<=25%)
	var ammo_strip_colors_ok: bool = false
	var col_full := Color.BLACK
	var col_mid := Color.BLACK
	var col_low := Color.BLACK
	if wm.has_method("get_viewmodel_qa_metrics"):
		wm.call("reset_weapons")
		await _wait_frames(2)
		col_full = (wm.call("get_viewmodel_qa_metrics") as Dictionary).get("ammo_strip_color", Color.BLACK) as Color

		var states: Variant = wm.get("_ammo_state")
		if states is Dictionary and (states as Dictionary).has("rifle"):
			((states as Dictionary)["rifle"] as Dictionary)["mag"] = 12 # 40% -> amber
		wm.call("_emit_ammo_only")
		await _wait_frames(2)
		col_mid = (wm.call("get_viewmodel_qa_metrics") as Dictionary).get("ammo_strip_color", Color.BLACK) as Color

		if states is Dictionary and (states as Dictionary).has("rifle"):
			((states as Dictionary)["rifle"] as Dictionary)["mag"] = 5 # 16.7% -> crimson
		wm.call("_emit_ammo_only")
		await _wait_frames(2)
		col_low = (wm.call("get_viewmodel_qa_metrics") as Dictionary).get("ammo_strip_color", Color.BLACK) as Color

		var is_cyan := col_full.b > col_full.r + 0.3 and col_full.g > 0.55
		var is_amber := col_mid.r > 0.75 and col_mid.g > 0.40 and col_mid.b < 0.45
		var is_crimson := col_low.r > 0.75 and col_low.g < 0.40 and col_low.b < 0.40
		ammo_strip_colors_ok = is_cyan and is_amber and is_crimson
		wm.call("reset_weapons")

	# 2e. Brass casing pool zero-leak: fire rifle, verify active_casings > 0, no node leak, settles to 0
	var nodes_before_fire: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var fired_ok: bool = bool(player.call("qa_fire_once"))
	await _wait_frames(2)
	var active_during_fire: int = int((wm.call("get_viewmodel_qa_metrics") as Dictionary).get("active_casings", 0)) if wm.has_method("get_viewmodel_qa_metrics") else -1
	var nodes_during_fire: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	# Advance viewmodel >= 0.65s so all casings expire back to pool
	for _cf in range(10):
		wm.call("update_viewmodel", 0.08, false, false, 0.0, true, 2)
	var active_after_expire: int = int((wm.call("get_viewmodel_qa_metrics") as Dictionary).get("active_casings", -1)) if wm.has_method("get_viewmodel_qa_metrics") else -1
	var nodes_after_expire: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var casing_pool_ok: bool = (
		fired_ok
		and active_during_fire >= 1
		and active_after_expire == 0
		and nodes_during_fire <= nodes_before_fire + 4 # allow muzzle/impact pooled or decal check, zero persistent casing alloc
		and nodes_after_expire == nodes_before_fire
	)

	# 2f. Forearm BoneAttachment3D cuffs on forearm.l / forearm.r + Q knuckle conduits gated strictly to Q mode
	var skel: Skeleton3D = wm.get("_arms_skel") as Skeleton3D
	var cuff_l := _find_bone_attachment_for(skel, "forearm.l")
	var cuff_r := _find_bone_attachment_for(skel, "forearm.r")
	var cuffs_ok: bool = is_instance_valid(cuff_l) and is_instance_valid(cuff_r) and cuff_l.get_child_count() > 0 and cuff_r.get_child_count() > 0

	var conduits_rifle_hidden: bool = not _any_conduit_visible(skel)
	player.call("qa_set_skill_equipped", true)
	await _wait_frames(2)
	var conduits_q_visible: bool = _any_conduit_visible(skel)
	player.call("qa_set_skill_equipped", false)
	player.call("qa_set_wall_equipped", true)
	await _wait_frames(2)
	var conduits_wall_hidden: bool = not _any_conduit_visible(skel)
	player.call("qa_set_wall_equipped", false)
	await _wait_frames(2)
	var conduits_gating_ok: bool = conduits_rifle_hidden and conduits_q_visible and conduits_wall_hidden

	# 2g. Q Quantum Plasma Orb: HoloGlass naming + translucent calibrated ShaderMaterial
	var magic_core: MeshInstance3D = wm.get("_magic_core_mesh") as MeshInstance3D
	var magic_core_mat: Variant = wm.get("_magic_core_mat")
	var q_orb_ok: bool = (
		is_instance_valid(magic_core)
		and magic_core.name == "HoloGlass"
		and is_instance_valid(magic_core_mat)
		and magic_core_mat is ShaderMaterial
	)
	if q_orb_ok:
		var sc_code: String = (magic_core_mat as ShaderMaterial).shader.code
		if not _find_inverted_smoothsteps(sc_code).is_empty():
			q_orb_ok = false

	var ok: bool = (
		shader_smoothstep_ok
		and gating_3p_ok
		and pbr_triplanar_ok
		and strip_1p_ok
		and metrics_ok
		and ammo_strip_colors_ok
		and casing_pool_ok
		and cuffs_ok
		and conduits_gating_ok
		and q_orb_ok
	)
	_record_check("plan3_2_pillar1_weapons_arms_q_orb", ok, {
		"shader_smoothstep_ok": shader_smoothstep_ok,
		"wm_inverted": wm_inverted,
		"wmf_inverted": wmf_inverted,
		"gating_3p_ok": gating_3p_ok,
		"pbr_triplanar_ok": pbr_triplanar_ok,
		"strip_1p_ok": strip_1p_ok,
		"metrics_ok": metrics_ok,
		"metrics": metrics_init,
		"ammo_strip_colors_ok": ammo_strip_colors_ok,
		"strip_cols": [str(col_full), str(col_mid), str(col_low)],
		"casing_pool_ok": casing_pool_ok,
		"active_during_fire": active_during_fire,
		"active_after_expire": active_after_expire,
		"nodes_delta": nodes_after_expire - nodes_before_fire,
		"cuffs_ok": cuffs_ok,
		"conduits_gating_ok": conduits_gating_ok,
		"q_orb_ok": q_orb_ok,
	})


# ---------------------------------------------------------------------------
# 3. Pillar 2: Water Shader, Wing Stress Warning, Bot Hit-Flash, Speedlines & HUD
# ---------------------------------------------------------------------------
func _test_3_pillar2_water_stress_flash_hud() -> void:
	# 3a. Water Shader Contract & Shared Usage across H2O Pond, Reflecting Basin, Glasses Lake
	var wmat: ShaderMaterial = _USTCH2OAuditoriumScript.create_animated_water_material(
		Color(0.06, 0.22, 0.26, 0.88),
		Color(0.16, 0.38, 0.42, 0.92)
	)
	var wcode: String = wmat.shader.code if (is_instance_valid(wmat) and wmat.shader != null) else ""
	var wcode_nocomments: String = _strip_shader_comments(wcode)
	var w_inverted := _find_inverted_smoothsteps(wcode_nocomments)
	var water_shader_ok: bool = (
		wcode_nocomments != ""
		and wcode_nocomments.contains("VIEW_MATRIX")
		and wcode_nocomments.contains("NORMAL")
		and not wcode_nocomments.contains("TANGENT")
		and not wcode_nocomments.contains("BINORMAL")
		and not wcode_nocomments.contains("NORMAL_MAP")
		and w_inverted.is_empty()
	)

	var cw: Node3D = _main.get("campus_world") as Node3D
	var water_shared_ok: bool = false
	var found_water_bodies: Array[String] = []
	if is_instance_valid(cw):
		for wname: String in ["H2OReflectingPond", "ReflectingBasinWater", "GuoMoruoReflectingBasin", "GlassesLakeAnimatedWater"]:
			var wn := cw.find_child(wname, true, false)
			if is_instance_valid(wn) and wn is MeshInstance3D:
				var wm_ov: Material = (wn as MeshInstance3D).material_override
				if wm_ov is ShaderMaterial:
					found_water_bodies.append(wname)
		# Expect H2OReflectingPond + GlassesLakeAnimatedWater (+ ReflectingBasin if named)
		water_shared_ok = found_water_bodies.has("H2OReflectingPond") and found_water_bodies.has("GlassesLakeAnimatedWater")

	# 3b. DestructionSystem Wing Structural Instability Warning (2-col & 4-col, once/match, suppressions, reset)
	var ds: Node3D = cw.get("destruction_system") as Node3D if is_instance_valid(cw) else null
	var hud: CanvasLayer = _main.get("game_hud") as CanvasLayer
	var am: Node = _main.get("audio_manager") as Node
	var vfx: Node = _main.get("vfx_manager") as Node
	var ev: Node = get_node_or_null("/root/GameEvents")

	var wing_stress_ok: bool = false
	var wing_stress_details: Dictionary = {}
	if is_instance_valid(ds) and ds.has_signal("wing_stress_warning") and ds.has_method("get_wing_structural_margin") and ds.has_method("has_wing_stress_warned"):
		_stress_warnings.clear()
		_sfx_events.clear()
		var cb_warn := Callable(self, "_on_wing_stress_warning")
		var cb_sfx := Callable(self, "_on_sfx_requested")
		if not ds.is_connected("wing_stress_warning", cb_warn):
			ds.connect("wing_stress_warning", cb_warn)
		if is_instance_valid(ev) and ev.has_signal("sfx_requested") and not ev.is_connected("sfx_requested", cb_sfx):
			ev.connect("sfx_requested", cb_sfx)

		ds.call("reset")
		await _wait_frames(3)

		# Test 2-column wing ("yj_west_pavilion"), 4-column wing ("yj_center_portico"),
		# AND 4-column 2x10 wing ("yj_east_wing": sever col 0 -> damage 1 cell of col 1 -> warns BEFORE col_sev==2!)
		var w2_ok := await _drive_wing_to_stress_warning(ds, "yj_west_pavilion")
		var w4_ok := await _drive_wing_to_stress_warning(ds, "yj_center_portico")
		var w4_east_ok := await _drive_yj_east_wing_partial_col2_stress(ds)

		# Same-blast instant collapse suppression on "cafe_1958"
		var warn_before_instant: int = _stress_warnings.size()
		var wings_dict: Dictionary = ds.get("_wings") as Dictionary
		if wings_dict.has("cafe_1958"):
			var c_center: Vector3 = (wings_dict["cafe_1958"] as Dictionary).get("center", Vector3.ZERO) as Vector3
			ds.call("apply_explosion", c_center, 22.0, 9999.0, "qa", "QA", null, false)
		await _wait_frames(2)
		var instant_collapse_suppressed: bool = (_stress_warnings.size() == warn_before_instant)

		# force_collapse_wing_for_qa suppression on "sgy_north_wing"
		var warn_before_force: int = _stress_warnings.size()
		ds.call("force_collapse_wing_for_qa", "sgy_north_wing", "qa", "QA")
		await _wait_frames(2)
		var force_collapse_suppressed: bool = (_stress_warnings.size() == warn_before_force)

		# silent_replay = true suppression on "lib_west_wing"
		var warn_before_silent: int = _stress_warnings.size()
		if wings_dict.has("lib_west_wing"):
			var lw: Dictionary = wings_dict["lib_west_wing"] as Dictionary
			var lcols: Array = lw.get("columns", []) as Array
			if not lcols.is_empty():
				var cpos: Vector3 = (lcols[0] as Dictionary).get("world_pos", Vector3.ZERO) as Vector3
				ds.call("apply_explosion", cpos, 5.5, 500.0, "qa", "QA", null, true)
		await _wait_frames(2)
		var silent_replay_suppressed: bool = (_stress_warnings.size() == warn_before_silent)

		# HUD banner & SFX verification
		var banner: Variant = hud.get("_wing_stress_banner") if is_instance_valid(hud) else null
		var debris_banner: Variant = hud.get("_debris_banner") if is_instance_valid(hud) else null
		var banner_ok: bool = (
			is_instance_valid(banner) and banner is CanvasItem
			and is_instance_valid(debris_banner)
			and banner != debris_banner
			and bool((banner as CanvasItem).visible)
		)
		var creak_sfx_emitted: bool = false
		for se in _sfx_events:
			if str(se.get("id", "")) == "building_stress_creak":
				creak_sfx_emitted = true
				break

		# Verify ds.reset() clears warned state and restores margin to 1.0
		ds.call("reset")
		await _wait_frames(2)
		var reset_ok: bool = (
			not bool(ds.call("has_wing_stress_warned", "yj_west_pavilion"))
			and not bool(ds.call("has_wing_stress_warned", "yj_center_portico"))
			and not bool(ds.call("has_wing_stress_warned", "yj_east_wing"))
			and absf(float(ds.call("get_wing_structural_margin", "yj_west_pavilion")) - 1.0) < 0.01
			and absf(float(ds.call("get_wing_structural_margin", "yj_center_portico")) - 1.0) < 0.01
			and absf(float(ds.call("get_wing_structural_margin", "yj_east_wing")) - 1.0) < 0.01
		)

		if ds.is_connected("wing_stress_warning", cb_warn):
			ds.disconnect("wing_stress_warning", cb_warn)
		if is_instance_valid(ev) and ev.has_signal("sfx_requested") and ev.is_connected("sfx_requested", cb_sfx):
			ev.disconnect("sfx_requested", cb_sfx)

		wing_stress_ok = w2_ok and w4_ok and w4_east_ok and instant_collapse_suppressed and force_collapse_suppressed and silent_replay_suppressed and banner_ok and creak_sfx_emitted and reset_ok
		wing_stress_details = {
			"w2_ok": w2_ok,
			"w4_ok": w4_ok,
			"w4_east_partial_col2_ok": w4_east_ok,
			"instant_collapse_suppressed": instant_collapse_suppressed,
			"force_collapse_suppressed": force_collapse_suppressed,
			"silent_replay_suppressed": silent_replay_suppressed,
			"banner_ok": banner_ok,
			"creak_sfx_emitted": creak_sfx_emitted,
			"reset_ok": reset_ok,
			"warnings_count": _stress_warnings.size(),
		}

	# 3c. AudioManager "building_stress_creak" & VFXManager.spawn_wing_stress_plume
	var audio_creak_ok: bool = false
	if is_instance_valid(am) and am.has_method("get_available_sfx_ids"):
		var avail: PackedStringArray = am.call("get_available_sfx_ids") as PackedStringArray
		var resolved_creak: String = str(am.call("_resolve_id", "building_stress_creak"))
		audio_creak_ok = Array(avail).has("building_stress_creak") and resolved_creak != "impact_brick"

	var vfx_plume_ok: bool = false
	if is_instance_valid(vfx) and vfx.has_method("spawn_wing_stress_plume"):
		var n_pre: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
		vfx.call("spawn_wing_stress_plume", Vector3(0.0, 2.0, -30.0), 8.0)
		await _wait_frames(2)
		var n_post: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
		vfx_plume_ok = (n_post <= n_pre + 2)

	# 3d. BotRig & RemotePlayer Fresnel rim ShaderMaterial (0.11s hit-flash)
	var bot_rig: Node3D = _BotRigScript.new() as Node3D
	bot_rig.call("setup", "soldier", "red", "QA_Bot")
	_main.add_child(bot_rig)
	await _wait_frames(2)
	var br_mat: Variant = bot_rig.call("get_hit_overlay_material") if bot_rig.has_method("get_hit_overlay_material") else bot_rig.get("_shared_hit_overlay_mat")
	bot_rig.call("update_health_bar", 0.75, true)
	var br_flash_t: float = float(bot_rig.get("_hit_flash_timer"))
	var br_ok: bool = is_instance_valid(br_mat) and br_mat is ShaderMaterial and br_flash_t > 0.09 and br_flash_t <= 0.12
	if br_ok and not _find_inverted_smoothsteps((br_mat as ShaderMaterial).shader.code).is_empty():
		br_ok = false
	_main.remove_child(bot_rig)
	bot_rig.free()

	var rp: CharacterBody3D = _RemotePlayerScript.new() as CharacterBody3D
	rp.call("setup", 88, "QA_Remote", "red", Vector3.ZERO, 0.0)
	_main.add_child(rp)
	await _wait_frames(2)
	var rp_mat: Variant = rp.call("get_hit_overlay_material") if rp.has_method("get_hit_overlay_material") else rp.get("_shared_hit_overlay_mat")
	if rp.has_method("trigger_hit_flash"):
		rp.call("trigger_hit_flash")
	else:
		rp.call("apply_network_damage", 80.0, 100.0, true, false)
	var rp_flash_t: float = float(rp.get("_hit_flash_timer"))
	var rp_ok: bool = is_instance_valid(rp_mat) and rp_mat is ShaderMaterial and rp_flash_t > 0.09 and rp_flash_t <= 0.12
	if rp_ok and not _find_inverted_smoothsteps((rp_mat as ShaderMaterial).shader.code).is_empty():
		rp_ok = false
	_main.remove_child(rp)
	rp.free()

	# 3e. Speedlines (grapple > 14 m/s & Crouch-Slide inner_frac >= 0.66), Low-HP Vignette at HP==30.0, Version Badge
	var player: Node3D = _get_player()
	var pstate: Dictionary = player.call("get_qa_state") as Dictionary if is_instance_valid(player) else {}
	var pstate_has_sliding: bool = pstate.has("is_sliding")

	var reticle: Control = hud.get("_reticle") as Control if is_instance_valid(hud) else null
	var speedlines_ok: bool = false
	if is_instance_valid(reticle):
		var hud_src: String = FileAccess.get_file_as_string("res://scripts/ui/game_hud.gd")
		var inner_frac_guarded: bool = not hud_src.contains("lerpf(0.62, 0.80") and (hud_src.contains("0.66") or hud_src.contains("0.68"))
		reticle.set("grapple_pulling", true)
		reticle.set("move_speed", 18.0)
		reticle.set("is_sliding", false)
		reticle.set("speedline_intensity", 0.0)
		reticle.call("_process", 0.25)
		var sl_grapple: float = float(reticle.get("speedline_intensity"))

		reticle.set("grapple_pulling", false)
		reticle.set("is_sliding", true)
		reticle.set("move_speed", 11.5)
		reticle.set("speedline_intensity", 0.0)
		reticle.call("_process", 0.25)
		var sl_slide_fast: float = float(reticle.get("speedline_intensity"))

		reticle.set("move_speed", 4.5)
		reticle.set("speedline_intensity", 0.0)
		reticle.call("_process", 0.25)
		var sl_slide_slow: float = float(reticle.get("speedline_intensity"))

		reticle.set("is_sliding", false)
		reticle.set("move_speed", 0.0)
		reticle.set("speedline_intensity", 0.0)
		speedlines_ok = inner_frac_guarded and sl_grapple > 0.25 and sl_slide_fast > 0.15 and sl_slide_fast > sl_slide_slow

	var reload_bar_raw: Variant = hud.get("_reload_bar") if is_instance_valid(hud) else null
	var reload_bar_ignore_ok: bool = (
		is_instance_valid(reload_bar_raw)
		and reload_bar_raw is Control
		and (reload_bar_raw as Control).mouse_filter == Control.MOUSE_FILTER_IGNORE
	)

	var vignette_30_ok: bool = false
	if is_instance_valid(hud):
		hud.set("_current_hp", 30.0)
		hud.set("_in_match", true)
		hud.set("_vignette_alpha", 0.0)
		hud.call("_process", 0.20)
		var vig: ColorRect = hud.get("_damage_vignette") as ColorRect
		var alpha_at_30: float = vig.color.a if is_instance_valid(vig) else 0.0
		hud.set("_current_hp", 35.0)
		hud.call("_process", 0.20)
		var alpha_at_35: float = vig.color.a if is_instance_valid(vig) else 1.0
		vignette_30_ok = alpha_at_30 > 0.008 and alpha_at_35 < 0.001

	# Version badge on title screen matches version.json
	if _main.has_method("return_to_menu"):
		_main.call("return_to_menu")
	await _wait_frames(4)
	var ver_json: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://version.json"))
	var expected_ver: String = "v" + str((ver_json as Dictionary).get("version", "")) if ver_json is Dictionary else ""
	var ver_lbl: Label = hud.get("_version_label") as Label if is_instance_valid(hud) else null
	var version_badge_ok: bool = is_instance_valid(ver_lbl) and expected_ver != "v" and ver_lbl.text == expected_ver

	var ok: bool = (
		water_shader_ok
		and water_shared_ok
		and wing_stress_ok
		and audio_creak_ok
		and vfx_plume_ok
		and br_ok
		and rp_ok
		and pstate_has_sliding
		and speedlines_ok
		and reload_bar_ignore_ok
		and vignette_30_ok
		and version_badge_ok
	)
	_record_check("plan3_3_pillar2_water_stress_flash_hud", ok, {
		"water_shader_ok": water_shader_ok,
		"water_shared_ok": water_shared_ok,
		"found_water_bodies": found_water_bodies,
		"wing_stress_ok": wing_stress_ok,
		"wing_stress_details": wing_stress_details,
		"audio_creak_ok": audio_creak_ok,
		"vfx_plume_ok": vfx_plume_ok,
		"bot_rig_fresnel_ok": br_ok,
		"remote_player_fresnel_ok": rp_ok,
		"pstate_has_sliding": pstate_has_sliding,
		"speedlines_ok": speedlines_ok,
		"reload_bar_ignore_ok": reload_bar_ignore_ok,
		"vignette_30_ok": vignette_30_ok,
		"version_badge_ok": version_badge_ok,
		"version_label": ver_lbl.text if is_instance_valid(ver_lbl) else "",
	})


func _drive_yj_east_wing_partial_col2_stress(ds: Node3D) -> bool:
	var wings_dict: Dictionary = ds.get("_wings") as Dictionary
	if not wings_dict.has("yj_east_wing"):
		return false
	var w: Dictionary = wings_dict["yj_east_wing"] as Dictionary
	var ground_cols: Array[Dictionary] = []
	for raw_c in (w.get("columns", []) as Array):
		if raw_c is Dictionary and bool((raw_c as Dictionary).get("is_ground", false)):
			ground_cols.append(raw_c as Dictionary)
	if ground_cols.size() != 4:
		return false

	var col0: Dictionary = ground_cols[0]
	var col1: Dictionary = ground_cols[1]
	var col0_pos: Vector3 = col0.get("world_pos", Vector3.ZERO) as Vector3
	var col1_pos: Vector3 = col1.get("world_pos", Vector3.ZERO) as Vector3
	var col1_pid: int = int(col1.get("panel_id", -1))
	var panels: Array = ds.get("_panels") as Array
	if col1_pid < 0 or col1_pid >= panels.size():
		return false
	var col1_body: Variant = (panels[col1_pid] as Dictionary).get("body", null)
	if not is_instance_valid(col1_body):
		return false

	var warnings_before: int = _stress_warnings.size()
	# 1. Sever 1st column cleanly using small radius so 2nd column remains intact
	for _s in range(4):
		if bool(col0.get("severed", false)):
			break
		ds.call("apply_explosion", col0_pos, 2.2, 160.0, "qa", "QA", null, false)
		await _wait_frames(1)

	var stats_after_col0: Dictionary = ds.call("get_wing_column_stats", "yj_east_wing") as Dictionary
	if int(stats_after_col0.get("severed", 0)) != 1 or bool(w.get("collapsed", false)):
		return false

	# 2. Damage strictly 1 cell of 2nd column (2x10 grid) -> must warn BEFORE col_sev==2 collapse!
	ds.call("damage_collider", col1_body, 0, 120.0, col1_pos, Vector3.FORWARD, "qa", "QA", "weapon", null)
	await _wait_frames(1)

	var stats_after_cell: Dictionary = ds.call("get_wing_column_stats", "yj_east_wing") as Dictionary
	var warned_now: bool = bool(ds.call("has_wing_stress_warned", "yj_east_wing"))
	var margin_now: float = float(ds.call("get_wing_structural_margin", "yj_east_wing"))
	var collapsed_now: bool = bool(w.get("collapsed", false))
	return (
		warned_now
		and not collapsed_now
		and int(stats_after_cell.get("severed", 0)) == 1
		and margin_now < 0.38
		and _stress_warnings.size() == warnings_before + 1
	)


func _drive_wing_to_stress_warning(ds: Node3D, wing_id: String) -> bool:
	var wings_dict: Dictionary = ds.get("_wings") as Dictionary
	if not wings_dict.has(wing_id):
		return false
	var w: Dictionary = wings_dict[wing_id] as Dictionary
	var cols: Array = w.get("columns", []) as Array
	var warnings_start: int = _stress_warnings.size()

	# Stepwise blast ground column(s) to push structural_margin < 0.38 without collapsing in a single shot
	for ci in range(cols.size()):
		var col_pos: Vector3 = (cols[ci] as Dictionary).get("world_pos", Vector3.ZERO) as Vector3
		for _step in range(3):
			ds.call("apply_explosion", col_pos, 3.6, 85.0, "qa", "QA", null, false)
			await _wait_frames(1)
			if bool(ds.call("has_wing_stress_warned", wing_id)):
				break
		if bool(ds.call("has_wing_stress_warned", wing_id)):
			break

	# Fallback support panel chip if column blasts didn't cross 0.38 yet
	if not bool(ds.call("has_wing_stress_warned", wing_id)):
		var center: Vector3 = w.get("center", Vector3.ZERO) as Vector3
		for _s2 in range(4):
			ds.call("apply_explosion", center + Vector3(0.0, 1.0, 0.0), 4.5, 90.0, "qa", "QA", null, false)
			await _wait_frames(1)
			if bool(ds.call("has_wing_stress_warned", wing_id)):
				break

	var warned_now: bool = bool(ds.call("has_wing_stress_warned", wing_id))
	var margin_now: float = float(ds.call("get_wing_structural_margin", wing_id))
	var collapsed_now: bool = bool(w.get("collapsed", false))

	# Damage slightly more (still pre-collapse) and assert strictly ONCE per wing per match
	var warnings_after_first: int = _stress_warnings.size()
	if not cols.is_empty():
		var col0: Vector3 = (cols[0] as Dictionary).get("world_pos", Vector3.ZERO) as Vector3
		ds.call("apply_explosion", col0, 2.2, 40.0, "qa", "QA", null, false)
		await _wait_frames(1)
	var warnings_after_extra: int = _stress_warnings.size()

	return (
		warned_now
		and not collapsed_now
		and margin_now < 0.38
		and warnings_after_first == warnings_start + 1
		and warnings_after_extra == warnings_after_first
	)


# ---------------------------------------------------------------------------
# 4. Clean Exit & Zero Orphan Nodes
# ---------------------------------------------------------------------------
func _test_4_clean_exit_zero_orphans() -> void:
	if _main.has_method("return_to_menu"):
		_main.call("return_to_menu")
	await _wait_frames(16)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_record_check("plan3_4_clean_exit_zero_orphans", orphans == 0, {"orphans": orphans})


# ---------------------------------------------------------------------------
# Callbacks & Helpers
# ---------------------------------------------------------------------------
func _on_wing_stress_warning(building_id: String, wing_id: String, center: Vector3, integrity: float) -> void:
	_stress_warnings.append({
		"building_id": building_id,
		"wing_id": wing_id,
		"center": center,
		"integrity": integrity,
	})


func _on_sfx_requested(sfx_id: String, pos: Vector3, max_dist: float, pitch: float) -> void:
	_sfx_events.append({"id": sfx_id, "pos": pos, "max_dist": max_dist, "pitch": pitch})


func _try_build_weapon_1p(fn_name: String) -> Variant:
	var wmf_script: Script = _WeaponMeshFactory as Script
	for m in wmf_script.get_script_method_list():
		if m is Dictionary and str((m as Dictionary).get("name", "")) == fn_name:
			var argc: int = ((m as Dictionary).get("args", []) as Array).size()
			if argc >= 2:
				return wmf_script.call(fn_name, false, true)
			return wmf_script.call(fn_name, false)
	return null


func _inspect_weapon_pbr_materials(root: Node3D) -> Dictionary:
	var found_pbr: bool = false
	var all_triplanar_ok: bool = true
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		for c in cur.get_children():
			stack.append(c)
		if cur is MeshInstance3D:
			var mat: Material = (cur as MeshInstance3D).material_override
			if mat is StandardMaterial3D:
				var sm := mat as StandardMaterial3D
				if sm.normal_texture != null and sm.roughness_texture != null:
					found_pbr = true
					if not sm.uv1_triplanar or sm.uv1_scale.distance_to(Vector3(16.0, 16.0, 16.0)) > 0.01:
						all_triplanar_ok = false
	return {"ok": found_pbr and all_triplanar_ok, "found_pbr": found_pbr, "triplanar_ok": all_triplanar_ok}


func _find_bone_attachment_for(skel: Skeleton3D, bone_name: String) -> BoneAttachment3D:
	if not is_instance_valid(skel):
		return null
	for c in skel.get_children():
		if c is BoneAttachment3D and (c as BoneAttachment3D).bone_name == bone_name:
			return c as BoneAttachment3D
	return null


func _any_conduit_visible(skel: Skeleton3D) -> bool:
	if not is_instance_valid(skel):
		return false
	for bname: String in ["wrist.l", "wrist.r"]:
		var ba := _find_bone_attachment_for(skel, bname)
		if is_instance_valid(ba) and ba.visible:
			for c in ba.get_children():
				if c is Node3D and (c as Node3D).visible:
					return true
	return false


func _strip_shader_comments(src: String) -> String:
	var lines := src.split("\n")
	var out: Array[String] = []
	for ln in lines:
		var idx := ln.find("//")
		out.append(ln.substr(0, idx) if idx >= 0 else ln)
	return "\n".join(out)


func _find_inverted_smoothsteps(src: String) -> Array[String]:
	var hits: Array[String] = []
	var rx := RegEx.new()
	rx.compile("smoothstep\\(\\s*([-+]?\\d+(?:\\.\\d+)?)\\s*,\\s*([-+]?\\d+(?:\\.\\d+)?)\\s*,")
	for m in rx.search_all(src):
		var e0: float = m.get_string(1).to_float()
		var e1: float = m.get_string(2).to_float()
		if e0 >= e1:
			hits.append("%s >= %s" % [m.get_string(1), m.get_string(2)])
	return hits


func _compute_rpc_fingerprint(nm: Node) -> String:
	if not is_instance_valid(nm):
		return ""
	var sc: Script = nm.get_script() as Script
	if sc == null:
		return ""
	var sigs: Array[String] = []
	for m in sc.get_script_method_list():
		if m is Dictionary:
			var md := m as Dictionary
			var mname := str(md.get("name", ""))
			if mname.begins_with("_rpc_") or mname.begins_with("rpc_"):
				var arg_count: int = (md.get("args", []) as Array).size()
				sigs.append("%s/%d" % [mname, arg_count])
	sigs.sort()
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update("\n".join(sigs).to_utf8_buffer())
	return ctx.finish().hex_encode().to_lower()


func _collect_gd_files(dir_path: String, out: Array[String]) -> void:
	_collect_files_by_exts(dir_path, [".gd"], out)


func _collect_files_by_exts(dir_path: String, exts: Array[String], out: Array[String]) -> void:
	var da := DirAccess.open(dir_path)
	if da == null:
		return
	da.list_dir_begin()
	var f := da.get_next()
	while f != "":
		if not f.begins_with("."):
			var full := dir_path.path_join(f)
			if da.current_is_dir():
				_collect_files_by_exts(full, exts, out)
			else:
				for ext in exts:
					if f.ends_with(ext):
						out.append(full)
						break
		f = da.get_next()
	da.list_dir_end()


func _get_player() -> Node3D:
	if not is_instance_valid(_main):
		return null
	var v: Variant = _main.get("player")
	if is_instance_valid(v) and v is Node3D:
		return v as Node3D
	return null


func _record_check(check_name: String, passed: bool, details: Dictionary) -> void:
	_checks.append({"name": check_name, "passed": passed, "details": details})
	print("[PLAN3_QA] %s | %s | %s" % ["PASS" if passed else "FAIL", check_name, JSON.stringify(details)])


func _wait_frames(count: int) -> void:
	for _i in range(count):
		await get_tree().process_frame

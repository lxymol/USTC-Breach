extends Node
## Cross-Platform Headless Smoke & Multiplayer Parity Test (Windows & macOS CI)
## Launched via: <binary> --headless --qa-script <path/to/crossplay_smoke_test.gd>
## Verifies:
##   1. All 5 modular packs/*.pck mounted (when standalone) & full campus world built.
##   2. EOS GDExtension loaded + credentials valid + live EOS Connect login + USTCE-... Room Code.
##   3. Dual-stack ENet LAN Host bind + USTC-... Room Code roundtrip.
##   4. Deterministic RPC protocol fingerprint matching across Windows and macOS.

const EXPECTED_RPC_SHA256 := "57c9b652128158d90a2d0d8476648a62231ede181f85f3729f74efb3feefbd05"
const UpdaterManagerScript := preload("res://scripts/core/updater_manager.gd")
const RemotePlayerScript := preload("res://scripts/player/remote_player.gd")

var _main: Node = null
var _checks: Array[Dictionary] = []


func run_qa(main_node: Node) -> void:
	_main = main_node
	print("[CROSSPLAY_SMOKE] Starting on OS=%s arch=%s exported=%s" % [
		OS.get_name(),
		Engine.get_architecture_name(),
		str(not OS.has_feature("editor")),
	])

	await _wait_frames(12)

	# 1. Modular Packs & World Integrity
	var is_standalone: bool = not OS.has_feature("editor")
	var mounted_packs: PackedStringArray = ProjectSettings.get_setting("campus_fight/mounted_packs", PackedStringArray())
	var cw: Node = _main.get("campus_world")
	var ds: Node = cw.get("destruction_system") if is_instance_valid(cw) else null
	var blocks: int = int(ds.call("get_total_block_count")) if is_instance_valid(ds) else 0
	var wings: int = (ds.call("get_wing_ids") as Array).size() if is_instance_valid(ds) and ds.has_method("get_wing_ids") else 0
	var stats: Dictionary = cw.call("get_world_stats") as Dictionary if is_instance_valid(cw) else {}
	var trees: int = int(stats.get("total_trees", 0))

	_check("modular_packs_and_world",
		((not is_standalone) or mounted_packs.size() == 5)
		and blocks >= 160000
		and wings == 12
		and trees >= 500,
		{
			"standalone": is_standalone,
			"mounted_packs": Array(mounted_packs),
			"blocks": blocks,
			"wings": wings,
			"trees": trees,
		}
	)

	# 2. Updater Version & Protocol Fingerprint (must match bit-for-bit across Windows & macOS!)
	var nm: Node = get_node_or_null("/root/NetworkManager")
	var updater: Node = _main.get("updater_manager")
	var cur_ver: String = str(updater.call("get_current_version")) if is_instance_valid(updater) else ""
	var rpc_fp: String = _compute_rpc_fingerprint(nm)
	_check("version_and_rpc_fingerprint",
		is_instance_valid(nm) and cur_ver != "" and rpc_fp == EXPECTED_RPC_SHA256,
		{
			"os": OS.get_name(),
			"version": cur_ver,
			"rpc_sha256": rpc_fp,
			"expected_rpc_sha256": EXPECTED_RPC_SHA256,
		}
	)

	# 3. EOS GDExtension + Live Global Room Creation & Room Code Parity
	var eos_ext: bool = bool(nm.call("is_eos_extension_loaded")) if is_instance_valid(nm) else false
	var eos_avail: bool = bool(nm.call("is_eos_available")) if is_instance_valid(nm) else false
	var eos_status_before: Dictionary = nm.call("get_eos_status") as Dictionary if is_instance_valid(nm) else {}

	var eos_host_ok: bool = false
	var eos_code: String = ""
	var eos_decoded: Dictionary = {}
	var eos_err_detail: String = ""

	if is_instance_valid(nm) and eos_ext and eos_avail:
		var host_err: int = int(nm.call("host_room", {
			"mode": "ffa",
			"use_eos": true,
			"room_name": "CrossPlaySmoke",
			"host_name": "SmokeHost",
			"bot_count": 0,
			"skip_nat_probe": true,
			"skip_signaling": true,
		}))
		if host_err == OK:
			var deadline: int = Time.get_ticks_msec() + 24000
			while Time.get_ticks_msec() < deadline:
				var pending: bool = bool(nm.call("is_eos_host_pending"))
				var in_eos: bool = bool(nm.call("is_eos_mode"))
				if not pending and in_eos:
					break
				var st_now: Dictionary = nm.call("get_eos_status") as Dictionary
				if str(st_now.get("status", "")) == "error":
					eos_err_detail = str(st_now.get("error", st_now.get("detail", "")))
					break
				await get_tree().process_frame
			eos_code = str(nm.call("get_room_code"))
			if eos_code != "":
				eos_decoded = nm.call("decode_room_code", eos_code) as Dictionary
				eos_host_ok = (
					bool(nm.call("is_eos_mode"))
					and eos_code.begins_with("USTCE-")
					and bool(eos_decoded.get("valid", false))
					and int(eos_decoded.get("version", 0)) == 4
					and str(eos_decoded.get("eos_puid", "")) != ""
					and str(eos_decoded.get("eos_socket", "")) != ""
				)
			if eos_err_detail == "":
				var st_end: Dictionary = nm.call("get_eos_status") as Dictionary
				eos_err_detail = str(st_end.get("error", st_end.get("detail", "")))
			nm.call("leave_room", false, "smoke_done")
		else:
			eos_err_detail = "host_room returned err=%d" % host_err
	else:
		eos_err_detail = str(eos_status_before.get("detail", "EOS unavailable"))

	_check("eos_global_multiplayer_ready",
		eos_ext and eos_avail and eos_host_ok,
		{
			"eos_ext": eos_ext,
			"eos_avail": eos_avail,
			"eos_host_ok": eos_host_ok,
			"code_prefix": eos_code.left(12),
			"decoded_ver": int(eos_decoded.get("version", 0)),
			"detail": eos_err_detail,
		}
	)

	# 4. Dual-Stack ENet LAN Host & Room Code Roundtrip
	var lan_err: int = -1
	var lan_code: String = ""
	var lan_decoded: Dictionary = {}
	if is_instance_valid(nm):
		lan_err = int(nm.call("host_room", {
			"mode": "ffa",
			"use_eos": false,
			"port": 17777,
			"room_name": "LANSmoke",
			"host_name": "SmokeLAN",
			"bot_count": 0,
			"skip_nat_probe": true,
			"skip_signaling": true,
		}))
		await _wait_frames(6)
		if lan_err == OK:
			lan_code = str(nm.call("get_room_code"))
			lan_decoded = nm.call("decode_room_code", lan_code) as Dictionary
		nm.call("leave_room", false, "smoke_done")

	_check("enet_lan_multiplayer_ready",
		lan_err == OK
		and lan_code != ""
		and bool(lan_decoded.get("valid", false))
		and int(lan_decoded.get("port", 0)) == 17777,
		{
			"lan_err": lan_err,
			"code_prefix": lan_code.left(12),
			"decoded_port": int(lan_decoded.get("port", 0)),
		}
	)

	# 5. Wave 3 EOS Resilience & Dynamic version.json Check
	_run_wave3_eos_resilience_check(nm)

	# 6. Wave 3 RemotePlayer 12Hz Jitter Interpolation & Teleport Snap Check
	await _run_wave3_remote_interpolation_check()

	# 7. Wave 3 UpdaterManager macOS vs Windows Routing & min_base_version Check
	_run_wave3_updater_routing_check()

	await _wait_frames(6)
	var final_orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_check("zero_orphan_nodes", final_orphans == 0, {"orphans": final_orphans})
	var passed: int = 0
	var failed_names: Array[String] = []
	for c in _checks:
		if bool(c["passed"]):
			passed += 1
		else:
			failed_names.append(str(c["name"]))
	var ok_all: bool = failed_names.is_empty()
	print("[CROSSPLAY_SMOKE_SUMMARY] os=%s passed=%d/%d all_passed=%s failed=%s rpc_sha256=%s" % [
		OS.get_name(), passed, _checks.size(), str(ok_all), str(failed_names), rpc_fp
	])
	await _wait_frames(3)
	get_tree().quit(0 if ok_all else 1)


func _run_wave3_eos_resilience_check(nm: Node) -> void:
	var main_sc: Script = _main.get_script() as Script if is_instance_valid(_main) else null
	var cmap: Dictionary = main_sc.get_script_constant_map() if main_sc != null else {}
	var cfg: Dictionary = {}
	if is_instance_valid(_main) and _main.has_method("get_eos_resilience_config"):
		var raw_cfg: Variant = _main.call("get_eos_resilience_config")
		if raw_cfg is Dictionary:
			cfg = raw_cfg as Dictionary

	var stage1_sec: float = float(cfg.get("stage1_sec", cmap.get("EOS_STAGE1_TIMEOUT_SEC", cmap.get("EOS_RETRY_STALL_SEC", 0.0))))
	var stage2_sec: float = float(cfg.get("stage2_sec", cmap.get("EOS_STAGE2_TIMEOUT_SEC", stage1_sec)))
	var stage3_sec: float = float(cfg.get("stage3_sec", cmap.get("EOS_STAGE3_TIMEOUT_SEC", 0.0)))
	var settle_sec: float = float(cfg.get("settle_sec", cmap.get("EOS_RETRY_COOLDOWN_SEC", 0.0)))
	var max_retries: int = int(cfg.get("max_retries", cmap.get("EOS_MAX_AUTO_RETRIES", 0)))
	var hysteresis_sec: float = float(cfg.get("host_allow_hold_sec", cmap.get("EOS_HOST_ALLOW_HOLD_SEC", 0.0)))
	if hysteresis_sec <= 0.0:
		for k in cmap.keys():
			var ks := str(k).to_lower()
			if (ks.contains("allow_relay") or ks.contains("allow_hold") or ks.contains("hysteresis") or ks.contains("relay_hold")) and (cmap[k] is float or cmap[k] is int):
				hysteresis_sec = maxf(hysteresis_sec, float(cmap[k]))

	# Check dynamic version.json product version lookup in EosTransport & Main
	var ver_json_raw: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://version.json")) if FileAccess.file_exists("res://version.json") else {}
	var expected_ver: String = str((ver_json_raw as Dictionary).get("version", "")) if ver_json_raw is Dictionary else ""
	var main_ver: String = str(cfg.get("product_version", ""))
	var et_raw: Variant = nm.get("_eos_transport") if is_instance_valid(nm) else null
	var et_obj: Object = (et_raw as Object) if (is_instance_valid(et_raw) and et_raw is Object) else null
	var et_ver: String = ""
	if et_obj != null:
		if et_obj.has_method("get_product_version"):
			et_ver = str(et_obj.call("get_product_version"))
		else:
			var creds_v: Variant = et_obj.get("_cached_creds")
			if creds_v is Dictionary:
				et_ver = str((creds_v as Dictionary).get("product_version", ""))

	var eos_script: Script = ResourceLoader.load("res://scripts/net/eos_transport.gd", "", ResourceLoader.CACHE_MODE_IGNORE) as Script
	var et_cmap: Dictionary = eos_script.get_script_constant_map() if eos_script != null else {}
	var resolved_ver: String = ""
	if eos_script != null:
		var temp_et_var: Variant = eos_script.new()
		if is_instance_valid(temp_et_var) and temp_et_var is Node:
			var temp_et: Node = temp_et_var as Node
			if temp_et.has_method("resolve_product_version"):
				resolved_ver = str(temp_et.call("resolve_product_version"))
			temp_et.free()
	var uses_version_json: bool = (
		eos_script != null
		and str(et_cmap.get("VERSION_JSON_PATH", "")) == "res://version.json"
		and resolved_ver != ""
		and resolved_ver == expected_ver
	)

	var ok := (
		stage1_sec >= 7.5 and stage1_sec <= 9.0
		and stage2_sec >= 7.5 and stage2_sec <= 9.0
		and stage3_sec >= 20.0
		and settle_sec >= 0.5 and settle_sec <= 1.0
		and max_retries >= 2
		and hysteresis_sec >= 10.0
		and expected_ver != ""
		and main_ver == expected_ver
		and et_ver == expected_ver
		and uses_version_json
	)
	_check("wave3_eos_resilience_config", ok, {
		"stage1_sec": stage1_sec,
		"stage2_sec": stage2_sec,
		"stage3_sec": stage3_sec,
		"settle_sec": settle_sec,
		"max_retries": max_retries,
		"hysteresis_sec": hysteresis_sec,
		"expected_ver": expected_ver,
		"main_product_ver": main_ver,
		"eos_product_ver": et_ver,
		"resolved_product_ver": resolved_ver,
		"uses_version_json": uses_version_json,
	})


func _run_wave3_remote_interpolation_check() -> void:
	var orphans_before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var rp: CharacterBody3D = RemotePlayerScript.new() as CharacterBody3D
	if not is_instance_valid(rp):
		_check("wave3_remote_interpolation_jitter", false, {"error": "failed_to_instantiate"})
		return
	rp.call("setup", 99, "SmokeRemote", "red", Vector3.ZERO, 0.0)
	_main.add_child(rp)
	await _wait_frames(2)

	# Simulate 12Hz jittered stream moving along +X at 4.0 m/s
	var base_msec: int = Time.get_ticks_msec()
	var jitter_intervals_ms: Array[int] = [65, 105, 72, 96, 80, 92, 68, 104, 84, 78]
	var t_accum_ms: int = 0
	var max_jump_step: float = 0.0
	var prev_pos: Vector3 = rp.global_position

	for idx in range(jitter_intervals_ms.size()):
		t_accum_ms += jitter_intervals_ms[idx]
		var target_x: float = float(t_accum_ms) * 0.001 * 4.0
		var st := {
			"peer_id": 99,
			"pos": Vector3(target_x, 0.0, 0.0),
			"yaw": 0.0,
			"pitch": 0.0,
			"vel": Vector3(4.0, 0.0, 0.0),
			"flags": RemotePlayerScript.FLAG_GROUNDED | RemotePlayerScript.FLAG_ALIVE,
			"weapon_idx": 0,
			"grapple_active": false,
			"grapple_target": Vector3.ZERO,
			"recv_msec": base_msec + t_accum_ms,
		}
		rp.call("apply_network_state", st)
		for _f in range(5):
			await get_tree().physics_frame
			var cur_p: Vector3 = rp.global_position
			max_jump_step = maxf(max_jump_step, cur_p.distance_to(prev_pos))
			prev_pos = cur_p

	var final_target_x: float = float(t_accum_ms) * 0.001 * 4.0
	var pos_after_stream: Vector3 = rp.global_position
	var err_after_stream: float = pos_after_stream.distance_to(Vector3(final_target_x, 0.0, 0.0))
	var render_delay_ms: float = float(rp.call("get_render_delay_ms")) if rp.has_method("get_render_delay_ms") else 0.0
	var observed_ms: float = float(rp.call("get_observed_interval_ms")) if rp.has_method("get_observed_interval_ms") else 0.0
	var buf_sz_stream: int = int(rp.call("get_snapshot_buffer_size")) if rp.has_method("get_snapshot_buffer_size") else 0

	# Verify teleport snap when dist_sq > 64.0
	var snap_target := Vector3(50.0, 0.0, 50.0)
	rp.call("apply_network_state", {
		"peer_id": 99,
		"pos": snap_target,
		"yaw": PI * 0.5,
		"pitch": 0.0,
		"vel": Vector3.ZERO,
		"flags": RemotePlayerScript.FLAG_GROUNDED | RemotePlayerScript.FLAG_ALIVE,
		"weapon_idx": 0,
		"grapple_active": false,
		"grapple_target": Vector3.ZERO,
		"recv_msec": base_msec + t_accum_ms + 83,
	})
	await _wait_frames(3)
	await get_tree().physics_frame
	var snap_err: float = rp.global_position.distance_to(snap_target)
	var buf_sz_after_snap: int = int(rp.call("get_snapshot_buffer_size")) if rp.has_method("get_snapshot_buffer_size") else 0

	_main.remove_child(rp)
	rp.free()
	await _wait_frames(2)
	var orphans_after: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

	var ok := (
		is_finite(pos_after_stream.x)
		and pos_after_stream.x > 1.0
		and err_after_stream <= 1.25
		and max_jump_step < 1.5
		and render_delay_ms > 50.0
		and observed_ms >= 60.0
		and buf_sz_stream >= 2
		and snap_err <= 1.0
		and buf_sz_after_snap == 1
		and orphans_after <= orphans_before
	)
	_check("wave3_remote_interpolation_jitter", ok, {
		"final_x": snappedf(pos_after_stream.x, 0.01),
		"target_x": snappedf(final_target_x, 0.01),
		"conv_err_m": snappedf(err_after_stream, 0.01),
		"max_step_m": snappedf(max_jump_step, 0.01),
		"render_delay_ms": snappedf(render_delay_ms, 0.1),
		"observed_ms": snappedf(observed_ms, 0.1),
		"buf_stream": buf_sz_stream,
		"buf_snap": buf_sz_after_snap,
		"snap_err_m": snappedf(snap_err, 0.01),
		"orphans_delta": orphans_after - orphans_before,
	})


func _run_wave3_updater_routing_check() -> void:
	var orphans_before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var um: Node = UpdaterManagerScript.new() as Node
	if not is_instance_valid(um):
		_check("wave3_updater_routing_check", false, {"error": "failed_to_instantiate"})
		return

	var manifest_url := "https://github.com/lxymol/USTC-Breach/releases/latest/download/update_manifest.json"
	var sample_manifest := {
		"version": "4.6.0",
		"version_code": 40600,
		"min_base_version": "4.4.2",
		"requires_full_exe": false,
		"autoload_changed": false,
		"patch_pck": {
			"filename": "patch_4.6.0.pck",
			"url": "https://github.com/lxymol/USTC-Breach/releases/download/v4.6.0/patch_4.6.0.pck",
			"sha256": "0".repeat(64),
			"size": 740000,
		},
		"full_exe": {
			"filename": "CampusFight_Win64.zip",
			"url": "https://github.com/lxymol/USTC-Breach/releases/download/v4.6.0/CampusFight_Win64.zip",
		},
		"full_macos": {
			"filename": "CampusFight_macOS.zip",
			"url": "https://github.com/lxymol/USTC-Breach/releases/download/v4.6.0/CampusFight_macOS.zip",
		},
	}

	var win_eval: Dictionary = um.call("evaluate_manifest", sample_manifest, manifest_url, "Windows", "4.5.3", 40503) as Dictionary
	var mac_eval: Dictionary = um.call("evaluate_manifest", sample_manifest, manifest_url, "macOS", "4.5.3", 40503) as Dictionary
	var old_base_eval: Dictionary = um.call("evaluate_manifest", sample_manifest, manifest_url, "Windows", "4.4.1", 40401) as Dictionary
	var min_base_eval: Dictionary = um.call("evaluate_manifest", sample_manifest, manifest_url, "macOS", "4.4.2", 40402) as Dictionary
	var mirrors: Array[String] = um.call("_build_github_mirror_candidates", manifest_url)

	# Verify SHA-256 staging helper & .tmp cleanup
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://updates"))
	var probe_tmp := "user://updates/smoke_probe.pck.tmp"
	var pf := FileAccess.open(probe_tmp, FileAccess.WRITE)
	if pf != null:
		pf.store_string("campus_fight_sha_probe")
		pf.close()
	var probe_sha: String = str(um.call("_compute_file_sha256", probe_tmp))
	um.set("_staged_tmp_path", probe_tmp)
	um.call("cancel_download")
	var tmp_cleaned: bool = not FileAccess.file_exists(probe_tmp)

	um.free()
	var orphans_after: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

	var win_url := str((win_eval.get("full_exe", {}) as Dictionary).get("url", ""))
	var mac_url := str((mac_eval.get("full_exe", {}) as Dictionary).get("url", ""))
	var ok := (
		bool(win_eval.get("has_update", false))
		and not bool(win_eval.get("requires_full_exe", true))
		and str(win_eval.get("selected_full_key", "")) == "full_exe"
		and win_url.ends_with("CampusFight_Win64.zip")
		and str(mac_eval.get("selected_full_key", "")) == "full_macos"
		and mac_url.ends_with("CampusFight_macOS.zip")
		and bool(old_base_eval.get("requires_full_exe", false))
		and not bool(min_base_eval.get("requires_full_exe", true))
		and mirrors.size() >= 3
		and mirrors[0].begins_with("https://gh-proxy.com/")
		and mirrors[1] == manifest_url
		and mirrors[2].begins_with("https://ghfast.top/")
		and probe_sha.length() == 64
		and tmp_cleaned
		and orphans_after <= orphans_before
	)
	_check("wave3_updater_routing_check", ok, {
		"win_key": str(win_eval.get("selected_full_key", "")),
		"mac_key": str(mac_eval.get("selected_full_key", "")),
		"old_base_full": bool(old_base_eval.get("requires_full_exe", false)),
		"min_base_full": bool(min_base_eval.get("requires_full_exe", true)),
		"mirror0": mirrors[0].left(22) if mirrors.size() > 0 else "",
		"sha_len": probe_sha.length(),
		"tmp_cleaned": tmp_cleaned,
		"orphans_delta": orphans_after - orphans_before,
	})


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


func _check(name_s: String, passed: bool, details: Dictionary) -> void:
	_checks.append({"name": name_s, "passed": passed, "details": details})
	print("[CROSSPLAY_SMOKE] %s | %s | %s" % ["PASS" if passed else "FAIL", name_s, JSON.stringify(details)])


func _wait_frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

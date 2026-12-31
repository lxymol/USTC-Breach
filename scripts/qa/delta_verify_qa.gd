extends Node
## Black-Box Acceptance Suite for R2: GitHub Release & Player Delta Update (`SPEC.md` Section 5)
## Roles (--du-role):
##   - stage  : Queries UpdaterManager.check_for_updates(manifest_url), downloads & stages
##              patch_<ver>.pck, verifies SHA-256 + user://updates/active_patch.json.
##   - verify : Runs in relaunched isolated .exe after boot.tscn mounts active_patch.json via
##              ProjectSettings.load_resource_pack(); verifies active version/patched resource,
##              stale patch cleanup, playable match launch, and 0 orphans.

const DEFAULT_OUT_DIR: String = "C:/Users/13043/.gemini/antigravity/brain/qa_r2_delta"

var _main: Node = null
var _role: String = "stage"
var _out_dir: String = DEFAULT_OUT_DIR
var _manifest_url: String = ""
var _expected_ver: String = ""
var _expected_marker: String = ""
var _checks: Array[Dictionary] = []
var _screenshots: Array[Dictionary] = []
var _log_lines: Array[String] = []

var _check_done: bool = false
var _has_update: bool = false
var _update_info: Dictionary = {}
var _dl_done: bool = false
var _dl_ready_ver: String = ""
var _dl_err: String = ""


func run_qa(main_node: Node) -> void:
	_main = main_node
	_role = _parse_arg("--du-role", "stage").to_lower()
	_out_dir = _parse_arg("--qa-out", DEFAULT_OUT_DIR).replace("\\", "/")
	_manifest_url = _parse_arg("--manifest-url", "")
	_expected_ver = _parse_arg("--expected-version", "")
	_expected_marker = _parse_arg("--expected-marker", "")
	DirAccess.make_dir_recursive_absolute(_out_dir)

	_log("=================================================================")
	_log("R2 Delta Update QA | role=%s | manifest_url=%s | expected_ver=%s" % [
		_role, _manifest_url, _expected_ver
	])
	_log("=================================================================")

	match _role:
		"stage":
			await _run_stage()
		"verify":
			await _run_verify()
		_:
			_record_check("unknown_du_role", false, {"role": _role})

	var passed_count: int = 0
	var failed_names: Array[String] = []
	for c in _checks:
		if bool(c.get("passed", false)):
			passed_count += 1
		else:
			failed_names.append(str(c.get("name", "unknown")))

	var all_passed: bool = failed_names.is_empty() and passed_count == _checks.size() and _checks.size() > 0
	var report := {
		"role": _role,
		"all_passed": all_passed,
		"passed_count": passed_count,
		"total_checks": _checks.size(),
		"failed_checks": failed_names,
		"checks": _checks,
		"screenshots": _screenshots,
	}
	_write_json_file("%s_report.json" % _role, report)
	_write_text_file("%s_log.txt" % _role, "\n".join(_log_lines))
	_log("[R2_QA_%s_RESULT] all_passed=%s (%d/%d) failed=%s" % [
		_role.to_upper(), str(all_passed), passed_count, _checks.size(), str(failed_names)
	])
	await _wait_frames(4)
	get_tree().quit(0 if all_passed else 1)


# ===========================================================================
# STAGE: Check manifest -> Download delta .pck -> Verify SHA-256 & active_patch.json
# ===========================================================================
func _run_stage() -> void:
	await _wait_frames(18)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var um := _get_updater_manager()
	if not is_instance_valid(um):
		_record_check("r2_stage_updater_manager_present", false, {"error": "UpdaterManager not mounted in main or /root"})
		return

	# Seed a dummy stale patch file to verify boot.tscn cleans inactive patches on relaunch!
	DirAccess.make_dir_recursive_absolute("user://updates")
	var stale_f := FileAccess.open("user://updates/patch_0.0.0_stale.pck", FileAccess.WRITE)
	if stale_f != null:
		stale_f.store_string("STALE")
		stale_f.close()

	_connect_updater_signals(um)

	_check_done = false
	um.call("check_for_updates", _manifest_url)
	var check_ok: bool = await _wait_for_condition(func() -> bool: return _check_done, 12.0)

	_record_check("r2_stage_1_check_for_updates", check_ok and _has_update and not _update_info.is_empty(), {
		"check_completed": check_ok,
		"has_update": _has_update,
		"update_info": _update_info,
		"err": _dl_err,
	})
	if not (check_ok and _has_update):
		_disconnect_updater_signals(um)
		return

	_dl_done = false
	um.call("download_and_stage_patch")
	var dl_ok: bool = await _wait_for_condition(func() -> bool: return _dl_done, 25.0)

	var active_json_path := "user://updates/active_patch.json"
	var active_exists := FileAccess.file_exists(active_json_path)
	var active_data: Dictionary = {}
	if active_exists:
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(active_json_path))
		if parsed is Dictionary:
			active_data = parsed as Dictionary

	var staged_filename: String = str(active_data.get("filename", ""))
	var staged_path: String = "user://updates/" + staged_filename
	var staged_exists: bool = staged_filename != "" and FileAccess.file_exists(staged_path)
	var computed_sha: String = _compute_file_sha256(staged_path) if staged_exists else ""
	var patch_meta: Variant = _update_info.get("patch_pck", {})
	var manifest_sha: String = str((patch_meta as Dictionary).get("sha256", "")) if patch_meta is Dictionary else ""
	if manifest_sha == "":
		manifest_sha = str(_update_info.get("sha256", ""))
	var expected_sha: String = (manifest_sha if manifest_sha != "" else str(active_data.get("sha256", ""))).to_lower()
	var sha_ok: bool = computed_sha != "" and expected_sha != "" and computed_sha.to_lower() == expected_sha

	var shot: String = await _capture_screenshot("01-r2-update-staged.png", "Delta update staged and verified")
	_disconnect_updater_signals(um)

	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_record_check("r2_stage_2_download_and_sha256", dl_ok and _dl_err == "" and active_exists and staged_exists and sha_ok and orphans == 0, {
		"dl_ok": dl_ok,
		"ready_version": _dl_ready_ver,
		"active_patch_json": active_data,
		"staged_exists": staged_exists,
		"computed_sha256": computed_sha,
		"expected_sha256": expected_sha,
		"sha_ok": sha_ok,
		"orphans": orphans,
		"screenshot": shot,
	})


# ===========================================================================
# VERIFY: Confirm boot.tscn mounted active_patch.json + patched version/assets active
# ===========================================================================
func _run_verify() -> void:
	await _wait_frames(18)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var um := _get_updater_manager()
	var cur_ver: String = str(um.call("get_current_version")) if (is_instance_valid(um) and um.has_method("get_current_version")) else ""
	var ver_ok: bool = cur_ver != "" and (_expected_ver == "" or cur_ver == _expected_ver)

	# Confirm boot_loader cleaned up stale inactive patch files before mounting!
	var stale_cleaned: bool = not FileAccess.file_exists("user://updates/patch_0.0.0_stale.pck")

	# Confirm patched resource marker if supplied
	var marker_ok: bool = true
	var marker_content: String = ""
	if _expected_marker != "":
		marker_ok = FileAccess.file_exists(_expected_marker) or ResourceLoader.exists(_expected_marker)
		if FileAccess.file_exists(_expected_marker):
			marker_content = FileAccess.get_file_as_string(_expected_marker).strip_edges()

	# Launch a quick match to prove patched .pck runs cleanly without runtime errors!
	if _main.has_method("start_match"):
		_main.call("start_match", {"mode": "tdm", "bot_count": 2, "difficulty": "normal", "target_score": 25})
	await _wait_frames(22)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	var in_match_ok: bool = bool(_main.get("in_match"))
	var shot: String = await _capture_screenshot("02-r2-patched-running.png", "Patched Release exe running in match after boot.tscn mount")

	# Negative check: UpdaterManager rejects requires_full_exe delta download cleanly via update_failed signal
	var neg_rejected_ok: bool = false
	if is_instance_valid(um):
		_dl_err = ""
		_connect_updater_signals(um)
		um.set("_latest_info", {"has_update": true, "requires_full_exe": true, "version": "9.9.9"})
		um.call("download_and_stage_patch")
		await _wait_frames(2)
		neg_rejected_ok = _dl_err != ""
		_disconnect_updater_signals(um)

	if _main.has_method("return_to_menu"):
		_main.call("return_to_menu")
	await _wait_frames(14)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

	_record_check("r2_verify_boot_mount_and_patched_run", ver_ok and stale_cleaned and marker_ok and in_match_ok and neg_rejected_ok and orphans == 0, {
		"current_version": cur_ver,
		"expected_version": _expected_ver,
		"stale_patch_cleaned": stale_cleaned,
		"marker_ok": marker_ok,
		"marker_content": marker_content,
		"in_match_ok": in_match_ok,
		"requires_full_exe_rejected": neg_rejected_ok,
		"orphans": orphans,
		"screenshot": shot,
	})


# ===========================================================================
# HELPERS
# ===========================================================================
func _get_updater_manager() -> Node:
	if is_instance_valid(_main):
		var child: Variant = _main.get("updater_manager")
		if is_instance_valid(child) and child is Node:
			return child as Node
		var by_name := _main.get_node_or_null("UpdaterManager")
		if is_instance_valid(by_name):
			return by_name
	return get_node_or_null("/root/UpdaterManager")


func _connect_updater_signals(um: Node) -> void:
	if um.has_signal("update_check_completed") and not um.is_connected("update_check_completed", _on_check_completed):
		um.connect("update_check_completed", _on_check_completed)
	if um.has_signal("update_ready") and not um.is_connected("update_ready", _on_update_ready):
		um.connect("update_ready", _on_update_ready)
	if um.has_signal("update_failed") and not um.is_connected("update_failed", _on_update_failed):
		um.connect("update_failed", _on_update_failed)


func _disconnect_updater_signals(um: Node) -> void:
	if not is_instance_valid(um):
		return
	if um.has_signal("update_check_completed") and um.is_connected("update_check_completed", _on_check_completed):
		um.disconnect("update_check_completed", _on_check_completed)
	if um.has_signal("update_ready") and um.is_connected("update_ready", _on_update_ready):
		um.disconnect("update_ready", _on_update_ready)
	if um.has_signal("update_failed") and um.is_connected("update_failed", _on_update_failed):
		um.disconnect("update_failed", _on_update_failed)


func _on_check_completed(has_upd: bool, info: Dictionary) -> void:
	_has_update = has_upd
	_update_info = info
	_check_done = true


func _on_update_ready(ver: String, _req_restart: bool) -> void:
	_dl_ready_ver = ver
	_dl_done = true


func _on_update_failed(reason: String) -> void:
	_dl_err = reason
	_check_done = true
	_dl_done = true


func _compute_file_sha256(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	while f.get_position() < f.get_length():
		var buf := f.get_buffer(65536)
		if buf.is_empty():
			break
		hc.update(buf)
	f.close()
	return hc.finish().hex_encode()


func _wait_for_condition(pred: Callable, timeout_sec: float) -> bool:
	var start_ms: int = Time.get_ticks_msec()
	var limit_ms: int = int(timeout_sec * 1000.0)
	while Time.get_ticks_msec() - start_ms < limit_ms:
		if bool(pred.call()):
			return true
		await get_tree().process_frame
	return bool(pred.call())


func _parse_arg(flag: String, default_val: String) -> String:
	var all_args: Array[String] = []
	for a in OS.get_cmdline_user_args():
		all_args.append(a)
	for a in OS.get_cmdline_args():
		all_args.append(a)
	for i in range(all_args.size()):
		if all_args[i] == flag and i + 1 < all_args.size():
			return all_args[i + 1].strip_edges()
	return default_val


func _wait_frames(count: int) -> void:
	for _i in range(count):
		await get_tree().process_frame


func _capture_screenshot(filename: String, description: String) -> String:
	await RenderingServer.frame_post_draw
	var vp := get_viewport()
	if not is_instance_valid(vp):
		return ""
	var img: Image = vp.get_texture().get_image()
	if img == null or img.is_empty():
		return ""
	var full_path: String = _out_dir.path_join(filename)
	var err: Error = img.save_png(full_path)
	if err != OK:
		return ""
	_screenshots.append({"path": full_path, "desc": description})
	return full_path


func _write_json_file(filename: String, data: Dictionary) -> void:
	var tmp_path: String = _out_dir.path_join(filename + ".tmp")
	var final_path: String = _out_dir.path_join(filename)
	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "\t"))
		f.close()
		DirAccess.rename_absolute(tmp_path, final_path)


func _write_text_file(filename: String, content: String) -> void:
	var f := FileAccess.open(_out_dir.path_join(filename), FileAccess.WRITE)
	if f != null:
		f.store_string(content)
		f.close()


func _record_check(check_name: String, passed: bool, details: Dictionary) -> void:
	_checks.append({"name": check_name, "passed": passed, "details": details})
	_log("[%s] %s | %s" % ["PASS" if passed else "FAIL", check_name, JSON.stringify(details)])


func _log(msg: String) -> void:
	_log_lines.append(msg)
	print("[R2_QA:%s] %s" % [_role.to_upper(), msg])

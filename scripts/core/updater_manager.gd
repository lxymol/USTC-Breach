class_name UpdaterManager
extends Node
## Delta Update & Version Manager for USTC: BREACH (Godot 4.8)
## Mounted as a child node of main.gd (NOT an [autoload]) so delta .pck updates
## can safely patch UpdaterManager and all gameplay/UI scripts via boot.tscn.

const _GameConfig := preload("res://scripts/core/game_config.gd")

signal update_check_completed(has_update: bool, info: Dictionary)
signal update_download_progress(received_bytes: int, total_bytes: int)
signal update_ready(version: String, requires_restart: bool)
signal update_failed(reason: String)

const DEFAULT_MANIFEST_URL := "https://github.com/lxymol/USTC-Breach/releases/latest/download/update_manifest.json"
const NETWORK_CFG_JSON_PATH := "res://data/network_config.json"
const DEFAULT_MIN_BASE_VERSION := "4.4.2"
const DEFAULT_MIRROR_PREFIXES: Array[String] = [
	"https://gh-proxy.com/",
	"",
	"https://ghfast.top/",
]
const UPDATER_CFG_PATH := "user://updater.cfg"
const UPDATES_DIR := "user://updates"
const ACTIVE_PATCH_META := "user://updates/active_patch.json"
const ACTIVE_PATCH_META_TMP := "user://updates/active_patch.json.tmp"
const VERSION_JSON_PATH := "res://version.json"
const HASH_CHUNK_BYTES := 65536
const REQUEST_TIMEOUT_SEC := 45.0

var _manifest_req: HTTPRequest = null
var _download_req: HTTPRequest = null
var _state: String = "idle" # "idle" | "checking" | "downloading" | "ready"
var _active_manifest_url: String = ""
var _manifest_candidates: Array[String] = []
var _manifest_candidate_idx: int = 0
var _silent_check: bool = false
var _patch_candidates: Array[String] = []
var _patch_candidate_idx: int = 0
var _latest_manifest: Dictionary = {}
var _latest_info: Dictionary = {}
var _staged_version: String = ""
var _staged_version_code: int = 0
var _staged_filename: String = ""
var _staged_sha256: String = ""
var _staged_tmp_path: String = ""
var _last_reported_bytes: int = -1
var _last_reported_total: int = -1


func _ready() -> void:
	set_process(false)


func _exit_tree() -> void:
	set_process(false)
	_cleanup_request(_manifest_req)
	_manifest_req = null
	_cleanup_request(_download_req)
	_download_req = null
	if _state == "downloading" and _staged_tmp_path != "":
		_remove_file_safe(_staged_tmp_path)
	_remove_file_safe(ACTIVE_PATCH_META_TMP)
	_state = "idle"


func _process(_delta: float) -> void:
	if _state != "downloading" or not is_instance_valid(_download_req):
		set_process(false)
		return
	var received: int = _download_req.get_downloaded_bytes()
	var total: int = _download_req.get_body_size()
	if total <= 0 and not _latest_info.is_empty():
		var patch_dict: Dictionary = _latest_info.get("patch_pck", {})
		total = int(patch_dict.get("size", 0))
	if received != _last_reported_bytes or total != _last_reported_total:
		_last_reported_bytes = received
		_last_reported_total = total
		update_download_progress.emit(received, total)


# ---------------------------------------------------------------------------
# Public Version & Configuration API
# ---------------------------------------------------------------------------
func get_current_version() -> String:
	var base_ver := _get_base_version()
	var base_code := _get_base_version_code()
	var active := _read_valid_active_patch()
	if not active.is_empty() and int(active.get("version_code", 0)) > base_code:
		return str(active.get("version", base_ver))
	return base_ver


func get_current_version_code() -> int:
	var base_code := _get_base_version_code()
	var active := _read_valid_active_patch()
	if not active.is_empty():
		return maxi(base_code, int(active.get("version_code", 0)))
	return base_code


func get_manifest_url() -> String:
	var cli_url := _get_cli_manifest_url()
	if cli_url != "":
		return cli_url
	var cfg := ConfigFile.new()
	if cfg.load(UPDATER_CFG_PATH) == OK:
		var saved := str(cfg.get_value("updater", "manifest_url", "")).strip_edges()
		if saved != "":
			return saved
	var ncfg := _read_network_config()
	var json_url := str(ncfg.get("manifest_url", "")).strip_edges()
	if json_url != "":
		return json_url
	return DEFAULT_MANIFEST_URL


func _read_network_config() -> Dictionary:
	if not FileAccess.file_exists(NETWORK_CFG_JSON_PATH):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(NETWORK_CFG_JSON_PATH))
	return (parsed as Dictionary) if parsed is Dictionary else {}


func _build_github_mirror_candidates(raw_url: String) -> Array[String]:
	var clean := raw_url.strip_edges()
	var out: Array[String] = []
	if clean == "":
		return out
	# Only apply China GitHub mirror fallbacks to github.com / raw.githubusercontent.com URLs
	# (never rewrite localhost / custom LAN test server URLs!).
	var is_gh: bool = clean.begins_with("https://github.com/") or clean.begins_with("https://raw.githubusercontent.com/")
	if not is_gh:
		out.append(clean)
		return out
	var prefixes: Array[String] = []
	var ncfg := _read_network_config()
	var raw_pref: Variant = ncfg.get("github_mirror_prefixes", [])
	if raw_pref is Array and not (raw_pref as Array).is_empty():
		for p in (raw_pref as Array):
			prefixes.append(str(p).strip_edges())
	else:
		prefixes = DEFAULT_MIRROR_PREFIXES.duplicate()
	for pref in prefixes:
		var cand: String = clean if pref == "" else (pref.rstrip("/") + "/" + clean)
		if not out.has(cand):
			out.append(cand)
	if not out.has(clean):
		out.append(clean)
	return out


func set_manifest_url(url: String, persist: bool = true) -> void:
	var cleaned := url.strip_edges()
	if not persist:
		return
	var cfg := ConfigFile.new()
	cfg.load(UPDATER_CFG_PATH)
	cfg.set_value("updater", "manifest_url", cleaned)
	cfg.save(UPDATER_CFG_PATH)


func get_latest_manifest() -> Dictionary:
	return _latest_manifest.duplicate(true)


func get_latest_update_info() -> Dictionary:
	return _latest_info.duplicate(true)


func is_busy() -> bool:
	return _state == "checking" or _state == "downloading"


func cancel_download() -> void:
	set_process(false)
	_cleanup_request(_manifest_req)
	_manifest_req = null
	_cleanup_request(_download_req)
	_download_req = null
	_remove_file_safe(_staged_tmp_path)
	_remove_file_safe(ACTIVE_PATCH_META_TMP)
	_staged_tmp_path = ""
	_state = "idle"


func evaluate_manifest(
	manifest: Dictionary,
	manifest_url: String = "",
	os_name_override: String = "",
	base_version_override: String = "",
	current_code_override: int = -1
) -> Dictionary:
	var remote_version := str(manifest.get("version", "")).strip_edges()
	var remote_code := int(manifest.get("version_code", 0))
	if remote_version == "" or remote_code <= 0:
		return {"ok": false}

	var base_ver := base_version_override.strip_edges() if base_version_override.strip_edges() != "" else _get_base_version()
	var current_ver := base_ver if base_version_override.strip_edges() != "" else get_current_version()
	var current_code := current_code_override if current_code_override >= 0 else get_current_version_code()
	var has_update := remote_code > current_code

	var autoload_changed := bool(manifest.get("autoload_changed", false))
	var requires_full_exe := bool(manifest.get("requires_full_exe", false)) or autoload_changed
	var min_base_ver := str(manifest.get("min_base_version", "")).strip_edges()
	if min_base_ver == "":
		min_base_ver = str(_read_version_json().get("min_base_version", DEFAULT_MIN_BASE_VERSION)).strip_edges()
	if min_base_ver == "":
		min_base_ver = DEFAULT_MIN_BASE_VERSION
	if _compare_semver(base_ver, min_base_ver) < 0:
		requires_full_exe = true

	var raw_patch: Variant = manifest.get("patch_pck", {})
	var patch_dict: Dictionary = (raw_patch as Dictionary).duplicate(true) if raw_patch is Dictionary else {}
	if patch_dict.has("url") and str(patch_dict.get("url", "")).strip_edges() != "":
		patch_dict["url"] = _resolve_url(manifest_url, str(patch_dict.get("url", "")))
	elif patch_dict.has("filename") and str(patch_dict.get("filename", "")).strip_edges() != "":
		patch_dict["url"] = _resolve_url(manifest_url, str(patch_dict.get("filename", "")))

	var os_name := os_name_override.strip_edges() if os_name_override.strip_edges() != "" else OS.get_name()
	var raw_exe: Variant = manifest.get("full_exe", {})
	var selected_full_key := "full_exe"
	if os_name == "macOS":
		var raw_mac: Variant = manifest.get("full_macos", {})
		if raw_mac is Dictionary:
			var mac_d := raw_mac as Dictionary
			if str(mac_d.get("url", "")).strip_edges() != "" or str(mac_d.get("filename", "")).strip_edges() != "":
				raw_exe = mac_d
				selected_full_key = "full_macos"
	var exe_dict: Dictionary = (raw_exe as Dictionary).duplicate(true) if raw_exe is Dictionary else {}
	if exe_dict.has("url") and str(exe_dict.get("url", "")).strip_edges() != "":
		exe_dict["url"] = _resolve_url(manifest_url, str(exe_dict.get("url", "")))
	elif exe_dict.has("filename") and str(exe_dict.get("filename", "")).strip_edges() != "":
		exe_dict["url"] = _resolve_url(manifest_url, str(exe_dict.get("filename", "")))

	if str(patch_dict.get("url", "")).strip_edges() == "":
		requires_full_exe = true

	var changed_files_raw: Variant = manifest.get("changed_files", [])
	var changed_files: Array = (changed_files_raw as Array).duplicate() if changed_files_raw is Array else []

	return {
		"ok": true,
		"has_update": has_update,
		"current_version": current_ver,
		"current_version_code": current_code,
		"base_version": base_ver,
		"version": remote_version,
		"version_code": remote_code,
		"min_base_version": min_base_ver,
		"requires_full_exe": requires_full_exe,
		"autoload_changed": autoload_changed,
		"selected_full_key": selected_full_key,
		"patch_pck": patch_dict,
		"full_exe": exe_dict,
		"changed_files": changed_files,
		"changelog": str(manifest.get("changelog", "")),
		"manifest_url": manifest_url,
	}


# ---------------------------------------------------------------------------
# Update Check Flow (with China Campus Mirror Automatic Failover)
# ---------------------------------------------------------------------------
func check_for_updates(manifest_url_override: String = "", silent: bool = false) -> void:
	if _state == "checking" or _state == "downloading":
		if not silent:
			update_failed.emit("正在检查或下载更新，请稍候")
		return

	var target_url := manifest_url_override.strip_edges()
	if target_url == "":
		target_url = get_manifest_url()
	if not _is_http_url(target_url):
		if not silent:
			update_failed.emit("无效的更新清单地址")
		return

	_silent_check = silent
	_manifest_candidates = _build_github_mirror_candidates(target_url)
	_manifest_candidate_idx = 0
	_state = "checking"
	_request_manifest_candidate(0)


func _request_manifest_candidate(idx: int) -> void:
	if idx < 0 or idx >= _manifest_candidates.size():
		_state = "idle"
		if not _silent_check:
			update_failed.emit("更新检查失败（请检查校园网连接或稍后重试）")
		return

	_manifest_candidate_idx = idx
	_active_manifest_url = _manifest_candidates[idx]

	_cleanup_request(_manifest_req)
	_manifest_req = HTTPRequest.new()
	_manifest_req.name = "ManifestRequest"
	_manifest_req.use_threads = true
	_manifest_req.timeout = 10.0 if _manifest_candidates.size() > 1 else 20.0
	add_child(_manifest_req)
	_manifest_req.request_completed.connect(_on_manifest_request_completed, CONNECT_ONE_SHOT)

	var headers := PackedStringArray(["Accept: application/json", "Cache-Control: no-cache"])
	var err := _manifest_req.request(_active_manifest_url, headers)
	if err != OK:
		_cleanup_request(_manifest_req)
		_manifest_req = null
		if idx + 1 < _manifest_candidates.size():
			_request_manifest_candidate(idx + 1)
		else:
			_state = "idle"
			if not _silent_check:
				update_failed.emit("无法发起更新检查请求 (错误码 %d)" % err)


func _on_manifest_request_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_cleanup_request(_manifest_req)
	_manifest_req = null

	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		if _manifest_candidate_idx + 1 < _manifest_candidates.size():
			_request_manifest_candidate(_manifest_candidate_idx + 1)
			return
		_state = "idle"
		if not _silent_check:
			update_failed.emit("更新检查失败 (网络=%d, HTTP=%d)" % [result, response_code])
		return

	var raw_json := body.get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(raw_json)
	if not (parsed is Dictionary):
		if _manifest_candidate_idx + 1 < _manifest_candidates.size():
			_request_manifest_candidate(_manifest_candidate_idx + 1)
			return
		_state = "idle"
		if not _silent_check:
			update_failed.emit("更新清单格式无效")
		return

	_state = "idle"
	var manifest: Dictionary = parsed
	var evaluated := evaluate_manifest(manifest, _active_manifest_url)
	if not bool(evaluated.get("ok", false)):
		if not _silent_check:
			update_failed.emit("更新清单缺少版本信息")
		return

	_latest_manifest = manifest.duplicate(true)
	evaluated.erase("ok")
	_latest_info = evaluated

	update_check_completed.emit(bool(_latest_info.get("has_update", false)), _latest_info.duplicate(true))


# ---------------------------------------------------------------------------
# Download & Stage Delta Patch
# ---------------------------------------------------------------------------
func download_and_stage_patch() -> void:
	if _state == "checking" or _state == "downloading":
		update_failed.emit("已有更新任务正在进行中")
		return
	if _latest_info.is_empty() or not bool(_latest_info.get("has_update", false)):
		update_failed.emit("当前暂无可下载的增量更新")
		return
	if bool(_latest_info.get("requires_full_exe", false)):
		update_failed.emit("此版本包含核心引擎或启动项变更，请下载最新完整安装包")
		return

	var patch_dict: Dictionary = _latest_info.get("patch_pck", {})
	var patch_url := str(patch_dict.get("url", "")).strip_edges()
	var expected_sha := str(patch_dict.get("sha256", "")).strip_edges().to_lower()
	var target_ver := _sanitize_version_token(str(_latest_info.get("version", "")))
	var target_code := int(_latest_info.get("version_code", 0))

	if not _is_http_url(patch_url) or target_ver == "" or target_code <= 0:
		update_failed.emit("增量补丁下载地址或版本信息无效")
		return
	if not _is_valid_sha256_hex(expected_sha):
		update_failed.emit("增量补丁缺少有效 SHA-256 校验值")
		return

	var global_dir := ProjectSettings.globalize_path(UPDATES_DIR)
	var mk_err := DirAccess.make_dir_recursive_absolute(global_dir)
	if mk_err != OK and not DirAccess.dir_exists_absolute(global_dir):
		update_failed.emit("无法创建更新缓存目录 (错误码 %d)" % mk_err)
		return

	var filename := "patch_%s.pck" % target_ver
	var tmp_user_path := "%s/%s.tmp" % [UPDATES_DIR, filename]
	_remove_file_safe(tmp_user_path)

	_staged_version = str(_latest_info.get("version", target_ver))
	_staged_version_code = target_code
	_staged_filename = filename
	_staged_sha256 = expected_sha
	_staged_tmp_path = tmp_user_path
	_last_reported_bytes = -1
	_last_reported_total = -1
	_patch_candidates = _build_github_mirror_candidates(patch_url)
	_patch_candidate_idx = 0
	_state = "downloading"
	_request_patch_candidate(0)


func _request_patch_candidate(idx: int) -> void:
	if idx < 0 or idx >= _patch_candidates.size():
		_state = "idle"
		set_process(false)
		_remove_file_safe(_staged_tmp_path)
		update_failed.emit("补丁下载失败（所有镜像源均未响应）")
		return

	_patch_candidate_idx = idx
	var dl_url: String = _patch_candidates[idx]
	_remove_file_safe(_staged_tmp_path)

	_cleanup_request(_download_req)
	_download_req = HTTPRequest.new()
	_download_req.name = "PatchDownloadRequest"
	_download_req.use_threads = true
	_download_req.timeout = REQUEST_TIMEOUT_SEC
	_download_req.download_file = _staged_tmp_path
	add_child(_download_req)
	_download_req.request_completed.connect(_on_patch_download_completed, CONNECT_ONE_SHOT)

	var err := _download_req.request(dl_url)
	if err != OK:
		_cleanup_request(_download_req)
		_download_req = null
		if idx + 1 < _patch_candidates.size():
			_request_patch_candidate(idx + 1)
		else:
			_state = "idle"
			set_process(false)
			_remove_file_safe(_staged_tmp_path)
			update_failed.emit("无法开始下载补丁 (错误码 %d)" % err)
		return

	set_process(true)


func _on_patch_download_completed(result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	set_process(false)
	_cleanup_request(_download_req)
	_download_req = null

	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		_remove_file_safe(_staged_tmp_path)
		if _patch_candidate_idx + 1 < _patch_candidates.size():
			_request_patch_candidate(_patch_candidate_idx + 1)
			return
		_state = "idle"
		update_failed.emit("补丁下载失败 (网络=%d, HTTP=%d)" % [result, response_code])
		return

	if not FileAccess.file_exists(_staged_tmp_path):
		if _patch_candidate_idx + 1 < _patch_candidates.size():
			_request_patch_candidate(_patch_candidate_idx + 1)
			return
		_state = "idle"
		update_failed.emit("补丁下载文件缺失")
		return

	var actual_sha := _compute_file_sha256(_staged_tmp_path)
	if actual_sha == "" or actual_sha != _staged_sha256:
		_remove_file_safe(_staged_tmp_path)
		if _patch_candidate_idx + 1 < _patch_candidates.size():
			_request_patch_candidate(_patch_candidate_idx + 1)
			return
		_state = "idle"
		update_failed.emit("补丁 SHA-256 校验失败，已自动清理")
		return

	var f_check := FileAccess.open(_staged_tmp_path, FileAccess.READ)
	var final_size := f_check.get_length() if f_check != null else 0
	if f_check != null:
		f_check.close()
	if final_size <= 0:
		_state = "idle"
		_remove_file_safe(_staged_tmp_path)
		update_failed.emit("补丁文件为空")
		return

	var final_user_path := "%s/%s" % [UPDATES_DIR, _staged_filename]
	var global_tmp := ProjectSettings.globalize_path(_staged_tmp_path)
	var global_final := ProjectSettings.globalize_path(final_user_path)

	# Remove pre-existing target if unused (note: if the same filename were locked,
	# versioned filenames patch_<ver>.pck ensure a fresh target path).
	if FileAccess.file_exists(final_user_path):
		DirAccess.remove_absolute(global_final)

	var rename_err := DirAccess.rename_absolute(global_tmp, global_final)
	if rename_err != OK:
		_state = "idle"
		_remove_file_safe(_staged_tmp_path)
		update_failed.emit("写入补丁文件失败 (错误码 %d)" % rename_err)
		return

	var meta := {
		"version": _staged_version,
		"version_code": _staged_version_code,
		"filename": _staged_filename,
		"sha256": actual_sha,
	}
	_remove_file_safe(ACTIVE_PATCH_META_TMP)
	var meta_file := FileAccess.open(ACTIVE_PATCH_META_TMP, FileAccess.WRITE)
	if meta_file == null:
		_state = "idle"
		_remove_file_safe(final_user_path)
		update_failed.emit("无法写入 active_patch.json")
		return
	var store_ok := meta_file.store_string(JSON.stringify(meta, "\t"))
	meta_file.close()
	if not store_ok:
		_state = "idle"
		_remove_file_safe(ACTIVE_PATCH_META_TMP)
		_remove_file_safe(final_user_path)
		update_failed.emit("写入 active_patch.json 失败")
		return

	var global_meta_tmp := ProjectSettings.globalize_path(ACTIVE_PATCH_META_TMP)
	var global_meta_final := ProjectSettings.globalize_path(ACTIVE_PATCH_META)
	if FileAccess.file_exists(ACTIVE_PATCH_META):
		DirAccess.remove_absolute(global_meta_final)
	var meta_rename_err := DirAccess.rename_absolute(global_meta_tmp, global_meta_final)
	if meta_rename_err != OK:
		_state = "idle"
		_remove_file_safe(ACTIVE_PATCH_META_TMP)
		_remove_file_safe(final_user_path)
		update_failed.emit("提交 active_patch.json 失败 (错误码 %d)" % meta_rename_err)
		return

	_state = "ready"
	update_download_progress.emit(final_size, final_size)
	update_ready.emit(_staged_version, true)


# ---------------------------------------------------------------------------
# Safe Relaunch
# ---------------------------------------------------------------------------
func apply_and_relaunch() -> void:
	var launch_args := PackedStringArray()
	if not OS.has_feature("editor"):
		launch_args.append_array(OS.get_cmdline_user_args())
	else:
		launch_args.append("--path")
		launch_args.append(ProjectSettings.globalize_path("res://"))
		var user_args := OS.get_cmdline_user_args()
		if not user_args.is_empty():
			launch_args.append("--")
			launch_args.append_array(user_args)

	var pid: int = OS.create_instance(launch_args)
	if pid > 0:
		get_tree().quit(0)
	else:
		update_failed.emit("自动重启失败，请手动重新启动游戏以应用补丁")


# ---------------------------------------------------------------------------
# Internal Helpers
# ---------------------------------------------------------------------------
func _cleanup_request(req: HTTPRequest) -> void:
	if is_instance_valid(req):
		req.cancel_request()
		if req.get_parent() == self:
			remove_child(req)
		req.queue_free()


func _read_version_json() -> Dictionary:
	if not FileAccess.file_exists(VERSION_JSON_PATH):
		return {}
	var raw := FileAccess.get_file_as_string(VERSION_JSON_PATH)
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		return {}
	return parsed as Dictionary


func _get_base_version() -> String:
	var vmeta := _read_version_json()
	var json_ver := str(vmeta.get("version", "")).strip_edges()
	if json_ver != "":
		return json_ver
	var cfg_script: GDScript = _GameConfig
	var cmap: Dictionary = cfg_script.get_script_constant_map()
	if cmap.has("APP_VERSION"):
		return str(cmap["APP_VERSION"])
	return "4.0.0"


func _get_base_version_code() -> int:
	var vmeta := _read_version_json()
	var json_code := int(vmeta.get("version_code", 0))
	if json_code > 0:
		return json_code
	var cfg_script: GDScript = _GameConfig
	var cmap: Dictionary = cfg_script.get_script_constant_map()
	if cmap.has("APP_VERSION_CODE"):
		return int(cmap["APP_VERSION_CODE"])
	return 40000


func _get_cli_manifest_url() -> String:
	var combined := PackedStringArray()
	combined.append_array(OS.get_cmdline_args())
	combined.append_array(OS.get_cmdline_user_args())
	var i := 0
	while i < combined.size():
		var arg := str(combined[i])
		if arg == "--manifest-url" and i + 1 < combined.size():
			return str(combined[i + 1]).strip_edges()
		elif arg.begins_with("--manifest-url="):
			return arg.substr("--manifest-url=".length()).strip_edges()
		i += 1
	return ""


func _read_valid_active_patch() -> Dictionary:
	if not FileAccess.file_exists(ACTIVE_PATCH_META):
		return {}
	var raw := FileAccess.get_file_as_string(ACTIVE_PATCH_META)
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		return {}
	var meta: Dictionary = parsed
	var fname := str(meta.get("filename", "")).strip_edges()
	var ver := str(meta.get("version", "")).strip_edges()
	var code := int(meta.get("version_code", 0))
	var sha := str(meta.get("sha256", "")).strip_edges().to_lower()
	if fname == "" or fname.contains("/") or fname.contains("\\") or fname.contains(".."):
		return {}
	if ver == "" or code <= 0 or not _is_valid_sha256_hex(sha):
		return {}
	if not FileAccess.file_exists("%s/%s" % [UPDATES_DIR, fname]):
		return {}
	return {
		"version": ver,
		"version_code": code,
		"filename": fname,
		"sha256": sha,
	}


func _compute_file_sha256(user_path: String) -> String:
	var f := FileAccess.open(user_path, FileAccess.READ)
	if f == null:
		return ""
	var ctx := HashingContext.new()
	if ctx.start(HashingContext.HASH_SHA256) != OK:
		f.close()
		return ""
	while not f.eof_reached():
		var chunk := f.get_buffer(HASH_CHUNK_BYTES)
		if chunk.is_empty():
			break
		if ctx.update(chunk) != OK:
			f.close()
			return ""
	f.close()
	var digest := ctx.finish()
	if digest.size() != 32:
		return ""
	return digest.hex_encode().to_lower()


func _resolve_url(base_manifest_url: String, maybe_relative: String) -> String:
	var trimmed := maybe_relative.strip_edges()
	if trimmed == "":
		return ""
	if _is_http_url(trimmed):
		return trimmed
	var slash_idx := base_manifest_url.rfind("/")
	if slash_idx < 0:
		return trimmed
	var base_dir := base_manifest_url.substr(0, slash_idx + 1)
	if trimmed.begins_with("/"):
		trimmed = trimmed.substr(1)
	return base_dir + trimmed


func _is_http_url(url: String) -> bool:
	return url.begins_with("http://") or url.begins_with("https://")


func _sanitize_version_token(ver: String) -> String:
	var out := ""
	for i in range(ver.length()):
		var ch := ver.unicode_at(i)
		var ok := (
			(ch >= 48 and ch <= 57) or
			(ch >= 65 and ch <= 90) or
			(ch >= 97 and ch <= 122) or
			ch == 46 or ch == 45 or ch == 95
		)
		if ok:
			out += ver.substr(i, 1)
	while out.contains(".."):
		out = out.replace("..", ".")
	while out.begins_with("."):
		out = out.substr(1)
	while out.ends_with("."):
		out = out.substr(0, out.length() - 1)
	if out.contains("..") or out == "":
		return ""
	return out


func _is_valid_sha256_hex(hex_str: String) -> bool:
	if hex_str.length() != 64:
		return false
	for i in range(64):
		var c := hex_str.unicode_at(i)
		var is_digit := (c >= 48 and c <= 57)
		var is_lower_hex := (c >= 97 and c <= 102)
		if not (is_digit or is_lower_hex):
			return false
	return true


func _compare_semver(a: String, b: String) -> int:
	var pa := a.strip_edges().trim_prefix("v").trim_prefix("V").split(".")
	var pb := b.strip_edges().trim_prefix("v").trim_prefix("V").split(".")
	for i in range(3):
		var va := pa[i].to_int() if i < pa.size() else 0
		var vb := pb[i].to_int() if i < pb.size() else 0
		if va < vb:
			return -1
		if va > vb:
			return 1
	return 0


func _remove_file_safe(user_path: String) -> void:
	if user_path != "" and FileAccess.file_exists(user_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(user_path))

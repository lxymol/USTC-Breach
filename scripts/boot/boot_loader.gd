extends Node
## Lightweight Boot Loader for USTC: BREACH (Godot 4.8)
## Runs BEFORE main.tscn loads any gameplay/UI resources so delta .pck patches
## can cleanly override scripts, scenes, and assets on Windows without file locks.
## 1. Cleans up stale/inactive user://updates/patch_*.pck files BEFORE mounting.
## 2. Verifies SHA-256 of active_patch.json's target .pck via HashingContext.
## 3. Mounts valid patch via ProjectSettings.load_resource_pack(..., true).
## 4. Transitions cleanly via deferred change_scene_to_file("res://scenes/main.tscn").

const UPDATES_DIR := "user://updates"
const ACTIVE_PATCH_META := "user://updates/active_patch.json"
const VERSION_JSON_PATH := "res://version.json"
const NEXT_SCENE := "res://scenes/main.tscn"
const HASH_CHUNK_BYTES := 65536


func _ready() -> void:
	_apply_active_delta_patch()
	get_tree().change_scene_to_file.call_deferred(NEXT_SCENE)


func _apply_active_delta_patch() -> void:
	var dir := DirAccess.open(UPDATES_DIR)
	if dir == null:
		return

	var patch_meta := _read_active_patch_meta()
	var active_filename := str(patch_meta.get("filename", ""))
	var expected_sha256 := str(patch_meta.get("sha256", "")).to_lower()
	var active_version := str(patch_meta.get("version", ""))
	var active_version_code := int(patch_meta.get("version_code", 0))

	# Step 1: Delete inactive stale patch_*.pck and leftover *.tmp files BEFORE mounting
	# so Windows file locks never accumulate across consecutive patch updates.
	_cleanup_stale_files(dir, active_filename)

	if active_filename == "":
		return

	# Guard against older patch overriding a newer full .exe installation
	var base_version_code := _get_base_version_code()
	if base_version_code > 0 and active_version_code > 0 and active_version_code <= base_version_code:
		print("[BootLoader] Base build (%d) >= staged patch (%d); retiring superseded patch %s" % [
			base_version_code, active_version_code, active_filename
		])
		_remove_file_safe(ACTIVE_PATCH_META)
		_remove_file_safe("%s/%s" % [UPDATES_DIR, active_filename])
		return

	var patch_user_path := "%s/%s" % [UPDATES_DIR, active_filename]
	if not FileAccess.file_exists(patch_user_path):
		print("[BootLoader] Active patch missing (%s); cleaning metadata" % active_filename)
		_remove_file_safe(ACTIVE_PATCH_META)
		return

	# Step 2: Verify SHA-256 integrity
	var actual_sha256 := _compute_file_sha256(patch_user_path)
	if actual_sha256 == "" or actual_sha256 != expected_sha256:
		print("[BootLoader] Patch SHA-256 mismatch for %s (got=%s expected=%s); discarding" % [
			active_filename, actual_sha256, expected_sha256
		])
		_remove_file_safe(patch_user_path)
		_remove_file_safe(ACTIVE_PATCH_META)
		return

	# Step 3: Mount verified delta pack before main.tscn loads
	var global_patch_path := ProjectSettings.globalize_path(patch_user_path)
	var mounted: bool = ProjectSettings.load_resource_pack(global_patch_path, true)
	if not mounted:
		print("[BootLoader] Failed to mount %s; cleaning metadata" % active_filename)
		_remove_file_safe(ACTIVE_PATCH_META)
		return

	print("[BootLoader] Mounted delta patch %s (v%s, code=%d)" % [
		active_filename, active_version, active_version_code
	])
	# Hot-reload delta-patchable JSON tuning & dynamic network modules into already-loaded autoloads!
	var gc := get_node_or_null("/root/GameConfig")
	if is_instance_valid(gc) and gc.has_method("reload_tuning_from_pack"):
		gc.call("reload_tuning_from_pack")
	var nm := get_node_or_null("/root/NetworkManager")
	if is_instance_valid(nm) and nm.has_method("reload_patchable_modules"):
		nm.call("reload_patchable_modules")


func _read_active_patch_meta() -> Dictionary:
	if not FileAccess.file_exists(ACTIVE_PATCH_META):
		return {}

	var raw_text := FileAccess.get_file_as_string(ACTIVE_PATCH_META)
	if raw_text.strip_edges() == "":
		_remove_file_safe(ACTIVE_PATCH_META)
		return {}

	var parsed: Variant = JSON.parse_string(raw_text)
	if not (parsed is Dictionary):
		_remove_file_safe(ACTIVE_PATCH_META)
		return {}

	var meta: Dictionary = parsed
	var filename := str(meta.get("filename", "")).strip_edges()
	var version := str(meta.get("version", "")).strip_edges()
	var version_code := int(meta.get("version_code", 0))
	var sha256 := str(meta.get("sha256", "")).strip_edges().to_lower()

	if not _is_safe_patch_filename(filename) or version == "" or version_code <= 0 or not _is_valid_sha256_hex(sha256):
		_remove_file_safe(ACTIVE_PATCH_META)
		return {}

	return {
		"version": version,
		"version_code": version_code,
		"filename": filename,
		"sha256": sha256,
	}


func _cleanup_stale_files(dir: DirAccess, keep_filename: String) -> void:
	dir.list_dir_begin()
	var entry := dir.get_next()
	var to_delete: Array[String] = []
	while entry != "":
		if not dir.current_is_dir():
			if entry.ends_with(".tmp"):
				to_delete.append(entry)
			elif entry.begins_with("patch_") and entry.ends_with(".pck") and entry != keep_filename:
				to_delete.append(entry)
		entry = dir.get_next()
	dir.list_dir_end()

	for fname in to_delete:
		var err := dir.remove(fname)
		if err == OK:
			print("[BootLoader] Removed stale patch artifact: %s" % fname)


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


func _get_base_version_code() -> int:
	if FileAccess.file_exists(VERSION_JSON_PATH):
		var raw := FileAccess.get_file_as_string(VERSION_JSON_PATH)
		var parsed: Variant = JSON.parse_string(raw)
		if parsed is Dictionary:
			var code := int((parsed as Dictionary).get("version_code", 0))
			if code > 0:
				return code
	var gc := get_node_or_null("/root/GameConfig")
	if is_instance_valid(gc) and gc.get_script() != null:
		var cmap: Dictionary = gc.get_script().get_script_constant_map()
		if cmap.has("APP_VERSION_CODE"):
			return int(cmap["APP_VERSION_CODE"])
	return 0


func _is_safe_patch_filename(fname: String) -> bool:
	if fname == "":
		return false
	if fname.contains("/") or fname.contains("\\") or fname.contains(".."):
		return false
	return fname.begins_with("patch_") and fname.ends_with(".pck")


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


func _remove_file_safe(user_path: String) -> void:
	if FileAccess.file_exists(user_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(user_path))

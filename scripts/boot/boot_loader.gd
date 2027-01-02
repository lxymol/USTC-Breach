extends Node
## Lightweight Modular Boot Loader for Campus Fight (Godot 4.8)
## Runs BEFORE main.tscn loads any gameplay/UI resources so:
## 1. Modular asset packs in <exe_dir>/packs/*.pck mount in sorted order (replace=false),
##    enabling small core updates and drop-in future expansion packs (maps, 4K textures, weapons).
## 2. Stale/inactive user://updates/patch_*.pck files are cleaned up BEFORE mounting.
## 3. Verified delta patch mounts via ProjectSettings.load_resource_pack(..., true) so patches
##    cleanly override scripts, scenes, configs, or assets across ANY pack without file locks.
## 4. Transitions cleanly via deferred change_scene_to_file("res://scenes/main.tscn").

const PACKS_SUBDIR := "packs"
const UPDATES_DIR := "user://updates"
const ACTIVE_PATCH_META := "user://updates/active_patch.json"
const VERSION_JSON_PATH := "res://version.json"
const NEXT_SCENE := "res://scenes/main.tscn"
const HASH_CHUNK_BYTES := 65536


func _ready() -> void:
	_mount_modular_packs()
	_apply_active_delta_patch()
	_apply_runtime_window_icon()
	get_tree().change_scene_to_file.call_deferred(NEXT_SCENE)


func _apply_runtime_window_icon() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var tex: Variant = ResourceLoader.load("res://assets/ui/ustc_emblem.png")
	if tex is Texture2D:
		var img: Image = (tex as Texture2D).get_image()
		if img != null and not img.is_empty():
			if img.is_compressed():
				img.decompress()
			if img.has_mipmaps():
				img.clear_mipmaps()
			if img.get_format() != Image.FORMAT_RGBA8:
				img.convert(Image.FORMAT_RGBA8)
			if img.get_width() > 256 or img.get_height() > 256:
				img.resize(128, 128, Image.INTERPOLATE_LANCZOS)
			DisplayServer.set_icon(img)


func _resolve_packs_dir() -> String:
	var exe_dir := OS.get_executable_path().get_base_dir()
	var candidates: Array[String] = [
		exe_dir.path_join(PACKS_SUBDIR),
		# macOS .app bundle: CampusFight.app/Contents/MacOS/../Resources/packs
		exe_dir.path_join("../Resources").path_join(PACKS_SUBDIR).simplify_path(),
		# macOS sibling fallback next to CampusFight.app
		exe_dir.path_join("../../..").path_join(PACKS_SUBDIR).simplify_path(),
	]
	for cand in candidates:
		if DirAccess.dir_exists_absolute(cand):
			return cand
	return ""


func _mount_modular_packs() -> void:
	# Editor / source runs read directly from res://; exported builds auto-mount packs/*.pck
	# from <exe_dir>/packs (Windows) or CampusFight.app/Contents/Resources/packs (macOS).
	if OS.has_feature("editor"):
		return
	var packs_dir := _resolve_packs_dir()
	if packs_dir == "":
		return
	var dir := DirAccess.open(packs_dir)
	if dir == null:
		return

	var pack_files: Array[String] = []
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if not dir.current_is_dir() and entry.to_lower().ends_with(".pck"):
			pack_files.append(entry)
		entry = dir.get_next()
	dir.list_dir_end()
	pack_files.sort()

	var mounted_names: PackedStringArray = PackedStringArray()
	var total_uids_registered := 0
	for fname in pack_files:
		var full_path := packs_dir.path_join(fname)
		# replace_files = false guarantees core CampusFight.pck metadata/scripts are never clobbered
		var ok := ProjectSettings.load_resource_pack(full_path, false)
		if ok:
			mounted_names.append(fname)
			var uid_cnt := _register_pck_uid_cache(full_path)
			total_uids_registered += uid_cnt
			print("[BootLoader] Mounted modular pack: %s (+%d UIDs)" % [fname, uid_cnt])
		else:
			push_warning("[BootLoader] Failed to mount modular pack: %s" % full_path)

	ProjectSettings.set_setting("campus_fight/mounted_packs", mounted_names)
	ProjectSettings.set_setting("campus_fight/mounted_pack_uids", total_uids_registered)


func _register_pck_uid_cache(pck_path: String) -> int:
	# Merge .godot/uid_cache.bin from a mounted modular .pck into Godot's ResourceUID table
	# so external UID references inside packs resolve in O(1) with ZERO "invalid UID" warnings.
	var f := FileAccess.open(pck_path, FileAccess.READ)
	if f == null:
		return 0
	if f.get_32() != 0x43504447: # "GDPC"
		f.close()
		return 0
	var fmt_ver := f.get_32()
	f.get_32() # major
	f.get_32() # minor
	f.get_32() # patch
	var flags := f.get_32()
	var file_base := f.get_64()
	var dir_offset := 0
	if fmt_ver >= 3:
		dir_offset = f.get_64()
	f.seek(f.get_position() + 64) # reserved 16 x uint32
	if fmt_ver >= 3 and (flags & 2) != 0 and dir_offset > 0:
		f.seek(dir_offset)

	var file_count := f.get_32()
	var uid_bin_ofs := -1
	var uid_bin_size := 0
	for _i in range(file_count):
		var path_len := f.get_32()
		if path_len <= 0 or path_len > 4096:
			break
		var raw_path := f.get_buffer(path_len)
		var end_idx := raw_path.size()
		while end_idx > 0 and raw_path[end_idx - 1] == 0:
			end_idx -= 1
		var entry_path := raw_path.slice(0, end_idx).get_string_from_utf8()
		var entry_ofs := f.get_64()
		var entry_size := f.get_64()
		f.seek(f.get_position() + 20) # 16-byte md5 + 4-byte flags
		if entry_path == ".godot/uid_cache.bin" or entry_path == "res://.godot/uid_cache.bin":
			uid_bin_ofs = file_base + entry_ofs
			uid_bin_size = entry_size
			break

	if uid_bin_ofs < 0 or uid_bin_size < 4:
		f.close()
		return 0

	f.seek(uid_bin_ofs)
	var uid_count := f.get_32()
	var added := 0
	for _j in range(uid_count):
		var uid_val := f.get_64()
		var plen := f.get_32()
		if plen <= 0 or plen > 4096:
			break
		var res_path := f.get_buffer(plen).get_string_from_utf8()
		if uid_val != ResourceUID.INVALID_ID and res_path != "" and not ResourceUID.has_id(uid_val):
			ResourceUID.add_id(uid_val, res_path)
			added += 1
	f.close()
	return added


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

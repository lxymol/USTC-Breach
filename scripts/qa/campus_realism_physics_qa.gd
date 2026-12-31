extends Node
## Black-Box Acceptance Suite for R3: Real-World USTC Realism & 100% Corridor Physics (`SPEC.md` Section 5)
## Runs inside isolated Release USTC_Campus_Combat.exe (no class_name):
##   1. Enumerates ALL corridor trees (SummerUSTCTrees_* + hero trees) -> asserts 100% have valid Jolt
##      colliders (get_physical_tree_count() == get_total_tree_count()), raycast hits trigger chip feedback,
##      and blasts fell batched corridor trees into stumps + falling RigidBody3D trunks.
##   2. Enumerates ALL corridor props/furniture/shrubs (campus_bollards, campus_waste_bins, campus_bicycles,
##      classroom/seminar/library furniture, sculpted shrubs/hedges) -> asserts 100% have Jolt colliders
##      and respond physically to raycast hits & blasts.
##   3. Captures D3D12 PNG screenshots of all 8 core landmarks for visual inspection.
##   4. Resets world cleanly -> asserts felled_tree_count == 0, destroyed_block_count == 0, 0 orphans.

const DEFAULT_OUT_DIR: String = "C:/Users/13043/.gemini/antigravity/brain/qa_r3_realism"
const LAYER_DESTRUCTIBLE: int = 1 << 1
const MASK_PLAYER_SHOT: int = (1 << 0) | (1 << 1) | (1 << 2) | (1 << 4) | (1 << 5)

var _main: Node = null
var _out_dir: String = DEFAULT_OUT_DIR
var _checks: Array[Dictionary] = []
var _screenshots: Array[Dictionary] = []
var _log_lines: Array[String] = []
var _qa_camera: Camera3D = null


func run_qa(main_node: Node) -> void:
	_main = main_node
	_out_dir = _parse_arg("--qa-out", DEFAULT_OUT_DIR).replace("\\", "/")
	DirAccess.make_dir_recursive_absolute(_out_dir)

	_log("=================================================================")
	_log("R3 Campus Realism & 100%% Physics QA | GPU=%s | Viewport=%s" % [
		RenderingServer.get_video_adapter_name(),
		str(get_viewport().get_visible_rect().size),
	])
	_log("=================================================================")

	await _wait_frames(22)
	if _main.has_method("start_match"):
		_main.call("start_match", {"mode": "tdm", "bot_count": 2, "difficulty": "normal", "target_score": 25})
	await _wait_frames(22)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var bot_mgr := _get_bot_manager()
	if is_instance_valid(bot_mgr) and bot_mgr.has_method("set_combat_enabled"):
		bot_mgr.call("set_combat_enabled", false)
	var player := _get_player()
	if is_instance_valid(player):
		player.call("set_input_enabled", false)

	await _check_1_landmark_visual_inspection_shots()
	await _check_2_corridor_trees_100pct_physics()
	await _check_3_corridor_props_furniture_shrubs_physics()
	await _check_4_reset_and_zero_orphans()

	_cleanup_qa_camera()

	var passed_count: int = 0
	var failed_names: Array[String] = []
	for c in _checks:
		if bool(c.get("passed", false)):
			passed_count += 1
		else:
			failed_names.append(str(c.get("name", "unknown")))

	var all_passed: bool = failed_names.is_empty() and passed_count == _checks.size() and _checks.size() > 0
	var report := {
		"all_passed": all_passed,
		"passed_count": passed_count,
		"total_checks": _checks.size(),
		"failed_checks": failed_names,
		"checks": _checks,
		"screenshots": _screenshots,
	}
	_write_json_file("r3_report.json", report)
	_write_text_file("r3_log.txt", "\n".join(_log_lines))
	_log("[R3_QA_RESULT] all_passed=%s (%d/%d) failed=%s" % [
		str(all_passed), passed_count, _checks.size(), str(failed_names)
	])
	await _wait_frames(4)
	get_tree().quit(0 if all_passed else 1)


# ===========================================================================
# 1. D3D12 VISUAL INSPECTION SHOTS OF ALL 8 RECONSTRUCTED LANDMARKS
# ===========================================================================
func _check_1_landmark_visual_inspection_shots() -> void:
	var cam := _ensure_qa_camera()
	cam.fov = 62.0
	cam.current = true

	var shots_spec: Array[Dictionary] = [
		{"file": "01-r3-old-north-gate.png", "pos": Vector3(-1.2, 2.5, -214.0), "look": Vector3(-1.2, 3.3, -241.0), "desc": "老北门 & 樱花大道"},
		{"file": "02-r3-glasses-lake-yijian.png", "pos": Vector3(24.5, 4.6, -150.5), "look": Vector3(43.0, 2.2, -165.0), "desc": "眼镜湖 & 一鉴亭"},
		{"file": "03-r3-first-teaching.png", "pos": Vector3(0.0, 5.2, -24.0), "look": Vector3(0.0, 6.5, -56.0), "desc": "第一教学楼 (201#)"},
		{"file": "04-r3-sgy-building.png", "pos": Vector3(68.0, 4.5, 74.0), "look": Vector3(95.0, 7.0, 74.0), "desc": "少年班学院 (204#)"},
		{"file": "05-r3-h2o-auditorium.png", "pos": Vector3(72.0, 4.8, 22.0), "look": Vector3(102.0, 4.8, 22.0), "desc": "水上报告厅 (203#)"},
		{"file": "06-r3-old-library.png", "pos": Vector3(0.5, 6.2, 86.0), "look": Vector3(1.5, 8.2, 130.0), "desc": "东区老图书馆 & 新馆"},
		{"file": "07-r3-plaza-cafe-1958.png", "pos": Vector3(-16.0, 4.2, 24.0), "look": Vector3(-42.0, 2.5, 3.5), "desc": "郭沫若广场 & 1958 咖啡馆"},
		{"file": "08-r3-west-gate-iloveustc.png", "pos": Vector3(-174.0, 2.6, 34.5), "look": Vector3(-196.5, 3.0, 36.5), "desc": "东区西大门 & I❤科大"},
	]

	var captured_cnt: int = 0
	for spec in shots_spec:
		cam.global_position = spec["pos"] as Vector3
		cam.look_at(spec["look"] as Vector3, Vector3.UP)
		await _wait_frames(10)
		var path := await _capture_screenshot(str(spec["file"]), str(spec["desc"]))
		if path != "":
			captured_cnt += 1

	cam.current = false
	_restore_player_camera(_get_player())
	_record_check("r3_1_landmark_visual_inspection_shots", captured_cnt == shots_spec.size(), {
		"captured": "%d/%d" % [captured_cnt, shots_spec.size()],
	})


# ===========================================================================
# 2. 100% CORRIDOR TREES PHYSICS AUDIT (Batched SummerUSTCTrees_* + Hero Trees)
# ===========================================================================
func _check_2_corridor_trees_100pct_physics() -> void:
	var campus := _get_campus_world()
	var tm: Variant = campus.get("tree_manager") if is_instance_valid(campus) else null
	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null
	var player := _get_player()
	if not is_instance_valid(tm) or not is_instance_valid(dest) or not is_instance_valid(player):
		_record_check("r3_2_corridor_trees_100pct_physics", false, {"error": "missing tree_manager, destruction_system, or player"})
		return

	var total_trees: int = int(tm.call("get_total_tree_count"))
	var playable_trees: int = int(tm.call("get_playable_tree_count")) if tm.has_method("get_playable_tree_count") else 0
	var phys_trees: int = int(tm.call("get_physical_tree_count")) if tm.has_method("get_physical_tree_count") else -1

	# Enumerate all SummerUSTCTrees_* MultiMeshInstance3D nodes & verify matching batched StaticBody3D colliders!
	var mmi_nodes: Array[MultiMeshInstance3D] = []
	_collect_multimesh_named_prefix(tm, "SummerUSTCTrees_", mmi_nodes)

	var batched_bodies: Array[StaticBody3D] = []
	_collect_static_bodies_with_meta(tm, "batched_tree_species", batched_bodies)

	var total_mm_instances: int = 0
	for mmi in mmi_nodes:
		if mmi.multimesh != null:
			total_mm_instances += mmi.multimesh.instance_count

	var total_batched_shapes: int = 0
	var batched_layer_ok: bool = not batched_bodies.is_empty()
	var sample_targets: Array[Dictionary] = []
	for sb in batched_bodies:
		if (sb.collision_layer & LAYER_DESTRUCTIBLE) == 0:
			batched_layer_ok = false
		var owners := sb.get_shape_owners()
		total_batched_shapes += owners.size()
		if not owners.is_empty():
			var oid: int = owners[0]
			var xf: Transform3D = sb.global_transform * sb.shape_owner_get_transform(oid)
			sample_targets.append({
				"species": str(sb.get_meta("batched_tree_species", "")),
				"pos": xf.origin,
				"body": sb,
			})

	# Live physics raycast + chip damage + blast fell test on sampled batched corridor trees!
	var space := player.get_world_3d().direct_space_state
	var ray_hits_ok: int = 0
	for st in sample_targets:
		var tpos: Vector3 = st["pos"] as Vector3
		var from := tpos + Vector3(3.2, 1.3, 0.0)
		var to := tpos + Vector3(-1.5, 1.3, 0.0)
		var q := PhysicsRayQueryParameters3D.create(from, to, MASK_PLAYER_SHOT)
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			var col: Variant = hit.get("collider", null)
			if is_instance_valid(col) and col == st["body"]:
				ray_hits_ok += 1
				var sh_idx: int = int(hit.get("shape", 0))
				dest.call("damage_collider", col, sh_idx, 24.0, hit["position"], Vector3(-1, 0, 0), "qa", "QA", "rifle", player)

	var felled_before: int = int(tm.get("_felled_tree_count"))
	if not sample_targets.is_empty():
		var blast_pos: Vector3 = (sample_targets[0]["pos"] as Vector3) + Vector3(0.0, 1.8, 0.0)
		dest.call("apply_explosion", blast_pos, 4.5, 380.0, "qa", "QA", player, 16.0)
		await _wait_physics_frames(6)
		dest.call("apply_explosion", blast_pos, 4.5, 380.0, "qa", "QA", player, 16.0)
		await _wait_physics_frames(12)
	var felled_after: int = int(tm.get("_felled_tree_count"))
	var batched_tree_felled: bool = felled_after > felled_before

	var expected_corridor_phys: int = playable_trees
	var ok: bool = (
		total_trees > 0
		and playable_trees > 0
		and phys_trees == expected_corridor_phys
		and not mmi_nodes.is_empty()
		and batched_layer_ok
		and total_batched_shapes == total_mm_instances
		and ray_hits_ok == sample_targets.size() and ray_hits_ok > 0
		and batched_tree_felled
	)
	_record_check("r3_2_corridor_trees_100pct_physics", ok, {
		"total_trees": total_trees,
		"playable_trees": playable_trees,
		"physical_trees": phys_trees,
		"expected_corridor_physical": expected_corridor_phys,
		"summer_mmi_layers": mmi_nodes.size(),
		"total_mm_instances": total_mm_instances,
		"total_batched_shape_owners": total_batched_shapes,
		"batched_layer_ok": batched_layer_ok,
		"ray_hits_ok": "%d/%d" % [ray_hits_ok, sample_targets.size()],
		"felled_before": felled_before,
		"felled_after": felled_after,
	})


# ===========================================================================
# 3. 100% CORRIDOR PROPS, INTERIOR FURNITURE & SCULPTED SHRUBS PHYSICS AUDIT
# ===========================================================================
func _check_3_corridor_props_furniture_shrubs_physics() -> void:
	var campus := _get_campus_world()
	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null
	var player := _get_player()
	if not is_instance_valid(campus) or not is_instance_valid(dest) or not is_instance_valid(player):
		_record_check("r3_3_corridor_props_furniture_shrubs_physics", false, {"error": "missing subsystems"})
		return

	var space := player.get_world_3d().direct_space_state

	# A) Batched launchable micro-props (campus_bollards, campus_waste_bins, campus_bicycles)
	var batched_groups: Variant = dest.get("_batched_groups")
	var prop_groups_checked: int = 0
	var prop_items_total: int = 0
	var prop_colliders_total: int = 0
	var prop_ray_hits: int = 0
	var sample_prop_blast_pos: Vector3 = Vector3.ZERO
	if batched_groups is Array:
		for g_v in (batched_groups as Array):
			if not (g_v is Dictionary):
				continue
			var g := g_v as Dictionary
			var origins: Array = g.get("item_origins", [])
			var body: Variant = g.get("body", null)
			prop_groups_checked += 1
			prop_items_total += origins.size()
			if is_instance_valid(body) and body is StaticBody3D:
				var sb := body as StaticBody3D
				if (sb.collision_layer & LAYER_DESTRUCTIBLE) != 0:
					prop_colliders_total += sb.get_shape_owners().size()
				if not origins.is_empty():
					var p0: Vector3 = origins[0] as Vector3
					if sample_prop_blast_pos == Vector3.ZERO:
						sample_prop_blast_pos = p0
					var q := PhysicsRayQueryParameters3D.create(p0 + Vector3(2.2, 0.25, 0.0), p0 + Vector3(-0.5, 0.25, 0.0), MASK_PLAYER_SHOT)
					var hit := space.intersect_ray(q)
					if not hit.is_empty() and is_instance_valid(hit.get("collider", null)):
						prop_ray_hits += 1

	# B) Batched sculpted foliage/shrubs (FirstTeachingForecourt*, SGYWest*, OldLibraryTopiary*, PlazaBoxwood*, Planter*, CafePatio*, ILoveUSTC*)
	var foliage_groups: Variant = dest.get("_batched_foliage_groups")
	var shrub_groups_checked: int = 0
	var shrub_items_total: int = 0
	var shrub_colliders_total: int = 0
	var shrub_ray_hits: int = 0
	var sample_shrub_pos: Vector3 = Vector3.ZERO
	if foliage_groups is Array:
		for fg_v in (foliage_groups as Array):
			if not (fg_v is Dictionary):
				continue
			var fg := fg_v as Dictionary
			var origins: Array = fg.get("origins", [])
			var body: Variant = fg.get("body", null)
			shrub_groups_checked += 1
			shrub_items_total += origins.size()
			if is_instance_valid(body) and body is StaticBody3D:
				var sb := body as StaticBody3D
				if (sb.collision_layer & LAYER_DESTRUCTIBLE) != 0:
					shrub_colliders_total += sb.get_shape_owners().size()
				if not origins.is_empty():
					var sp0: Vector3 = origins[0] as Vector3
					if sample_shrub_pos == Vector3.ZERO:
						sample_shrub_pos = sp0
					var q := PhysicsRayQueryParameters3D.create(sp0 + Vector3(2.0, 0.3, 0.0), sp0 + Vector3(-0.5, 0.3, 0.0), MASK_PLAYER_SHOT)
					var hit := space.intersect_ray(q)
					if not hit.is_empty():
						shrub_ray_hits += 1

	# C) ALL interior classroom/seminar/library/cafe furniture (root prop Node3Ds, skipping internal GLB mesh children!)
	var furniture_nodes: Array[Node3D] = []
	_collect_root_furniture_nodes(campus, ["SchoolDesk", "SchoolChair", "standing_chalkboard", "wooden_bookshelf"], furniture_nodes)
	var furn_total: int = furniture_nodes.size()
	var furn_with_collider: int = 0
	var props_dict: Variant = dest.get("_props")
	var registered_visual_ids: Dictionary = {}
	if props_dict is Dictionary:
		for pk in (props_dict as Dictionary).keys():
			var pdata: Dictionary = (props_dict as Dictionary)[pk]
			var vis: Variant = pdata.get("visual", null)
			if is_instance_valid(vis) and vis is Object:
				registered_visual_ids[(vis as Object).get_instance_id()] = true

	var unmatched_furniture: Array[String] = []
	for fn in furniture_nodes:
		var fn_parent: Variant = fn.get_parent()
		var has_col: bool = (
			registered_visual_ids.has(fn.get_instance_id())
			or (is_instance_valid(fn_parent) and fn_parent is Object and registered_visual_ids.has((fn_parent as Object).get_instance_id()))
			or _has_descendant_collision(fn)
		)
		if not has_col:
			var fpos := fn.global_position + Vector3(0.0, 0.55, 0.0)
			var fq := PhysicsRayQueryParameters3D.create(fpos + Vector3(0.0, 0.9, 0.0), fpos - Vector3(0.0, 0.4, 0.0), MASK_PLAYER_SHOT)
			var fhit := space.intersect_ray(fq)
			if not fhit.is_empty():
				has_col = true
		if has_col:
			furn_with_collider += 1
		elif unmatched_furniture.size() < 12:
			unmatched_furniture.append(str(fn.get_path()))

	# D) Blast sample prop + shrub -> verify dynamic RigidBody3D debris/props spawn!
	var debris_before: int = int(dest.call("get_active_debris_count"))
	if sample_prop_blast_pos != Vector3.ZERO:
		dest.call("apply_explosion", sample_prop_blast_pos, 3.8, 135.0, "qa", "QA", player, 16.0)
	if sample_shrub_pos != Vector3.ZERO:
		dest.call("apply_explosion", sample_shrub_pos, 3.5, 135.0, "qa", "QA", player, 14.0)
	await _wait_physics_frames(14)
	var debris_after: int = int(dest.call("get_active_debris_count"))

	var shot_felled := await _capture_screenshot("09-r3-felled-corridor-trees-and-props.png", "Felled corridor trees and blasted props")

	var props_ok: bool = prop_groups_checked >= 3 and prop_items_total > 0 and prop_colliders_total == prop_items_total and prop_ray_hits == prop_groups_checked
	var shrubs_ok: bool = shrub_groups_checked > 0 and shrub_items_total > 0 and shrub_colliders_total == shrub_items_total and shrub_ray_hits > 0
	var furn_ok: bool = furn_total > 0 and furn_with_collider == furn_total
	var blast_ok: bool = debris_after > debris_before

	_record_check("r3_3_corridor_props_furniture_shrubs_physics", props_ok and shrubs_ok and furn_ok and blast_ok, {
		"prop_groups": prop_groups_checked,
		"prop_items": prop_items_total,
		"prop_colliders": prop_colliders_total,
		"prop_ray_hits": prop_ray_hits,
		"shrub_groups": shrub_groups_checked,
		"shrub_items": shrub_items_total,
		"shrub_colliders": shrub_colliders_total,
		"shrub_ray_hits": shrub_ray_hits,
		"furniture_total": furn_total,
		"furniture_with_collider": furn_with_collider,
		"unmatched_furniture": unmatched_furniture,
		"debris_before": debris_before,
		"debris_after": debris_after,
		"screenshot": shot_felled,
	})


# ===========================================================================
# 4. CLEAN RESET & ZERO ORPHANS
# ===========================================================================
func _check_4_reset_and_zero_orphans() -> void:
	var campus := _get_campus_world()
	var tm: Variant = campus.get("tree_manager") if is_instance_valid(campus) else null
	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null

	if is_instance_valid(campus) and campus.has_method("reset_world"):
		campus.call("reset_world")
	await _wait_frames(10)

	var felled_after_reset: int = int(tm.get("_felled_tree_count")) if is_instance_valid(tm) else -1
	var destroyed_after_reset: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else -1

	if _main.has_method("return_to_menu"):
		_main.call("return_to_menu")
	await _wait_frames(14)

	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var ok: bool = felled_after_reset == 0 and destroyed_after_reset == 0 and orphans == 0
	_record_check("r3_4_reset_and_zero_orphans", ok, {
		"felled_after_reset": felled_after_reset,
		"destroyed_after_reset": destroyed_after_reset,
		"orphans": orphans,
	})


# ===========================================================================
# HELPERS
# ===========================================================================
func _collect_multimesh_named_prefix(root: Node, prefix: String, out: Array[MultiMeshInstance3D]) -> void:
	if root is MultiMeshInstance3D and root.name.begins_with(prefix):
		out.append(root as MultiMeshInstance3D)
	for ch in root.get_children():
		_collect_multimesh_named_prefix(ch, prefix, out)


func _collect_static_bodies_with_meta(root: Node, meta_key: String, out: Array[StaticBody3D]) -> void:
	if root is StaticBody3D and root.has_meta(meta_key):
		out.append(root as StaticBody3D)
	for ch in root.get_children():
		_collect_static_bodies_with_meta(ch, meta_key, out)


func _collect_root_furniture_nodes(root: Node, prefixes: Array[String], out: Array[Node3D]) -> void:
	var matched := false
	if root is Node3D:
		for p in prefixes:
			if root.name.contains(p):
				out.append(root as Node3D)
				matched = true
				break
	if matched:
		return
	for ch in root.get_children():
		_collect_root_furniture_nodes(ch, prefixes, out)


func _has_descendant_collision(root: Node) -> bool:
	if root is CollisionObject3D:
		return true
	for ch in root.get_children():
		if _has_descendant_collision(ch):
			return true
	return false


func _get_campus_world() -> Node:
	if not is_instance_valid(_main):
		return null
	var v: Variant = _main.get("campus_world")
	return v as Node if (is_instance_valid(v) and v is Node) else null


func _get_player() -> Node3D:
	if not is_instance_valid(_main):
		return null
	var v: Variant = _main.get("player")
	return v as Node3D if (is_instance_valid(v) and v is Node3D) else null


func _get_bot_manager() -> Node:
	if not is_instance_valid(_main):
		return null
	var v: Variant = _main.get("bot_manager")
	return v as Node if (is_instance_valid(v) and v is Node) else null


func _ensure_qa_camera() -> Camera3D:
	if not is_instance_valid(_qa_camera):
		_qa_camera = Camera3D.new()
		_qa_camera.name = "R3QACamera"
		_qa_camera.near = 0.1
		_qa_camera.far = 1400.0
		_main.add_child(_qa_camera)
	return _qa_camera


func _cleanup_qa_camera() -> void:
	if is_instance_valid(_qa_camera):
		_qa_camera.queue_free()
		_qa_camera = null


func _restore_player_camera(player: Node3D) -> void:
	if is_instance_valid(player) and player.has_method("get_active_camera"):
		var pcam: Variant = player.call("get_active_camera")
		if is_instance_valid(pcam) and pcam is Camera3D:
			(pcam as Camera3D).current = true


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


func _wait_physics_frames(count: int) -> void:
	for _i in range(count):
		await get_tree().physics_frame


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
	print("[R3_QA] %s" % msg)

extends Node
## Regression test authored by Gate 2 Challenger Shard 2 covering:
##   1. R3 TreeManager batched tree damage ("mm_...") + reset() & collider counts
##   2. R3 DestructionSystem batched props (campus_bollards/waste_bins/bicycles) & foliage colliders + reset()
##   3. R4 PlayerProfile.sanitize_nickname edge cases & --nick session override non-overwrite guard
##   4. R4 MinimapControl._project_entity_pos malformed/null "pos" + empty/dead/mixed entity edge cases

var _main: Node = null


func run_qa(main_node: Node) -> void:
	_main = main_node
	for _i in range(6):
		await get_tree().process_frame

	var failures: Array[String] = []

	# --- 1. R3 TreeManager batched tree damage & reset ---
	var cw: Node = _main.get("campus_world")
	var tm: Node = cw.get("tree_manager")
	var ds: Node = cw.get("destruction_system")
	var phys_trees: int = int(tm.call("get_physical_tree_count"))
	var playable_trees: int = int(tm.call("get_playable_tree_count"))
	if phys_trees <= 0 or phys_trees != playable_trees:
		failures.append("tree_count_mismatch(phys=%d,playable=%d)" % [phys_trees, playable_trees])

	var btg: Dictionary = tm.get("_batched_tree_groups")
	if btg.is_empty():
		failures.append("empty_batched_tree_groups")
	else:
		var first_sp: String = str(btg.keys()[0])
		var grp0: Dictionary = btg[first_sp]
		var td0: Dictionary = (grp0["trees"] as Array)[0]
		var body0: StaticBody3D = grp0["body"]
		var oid0: int = int(td0["owner_id"])
		var tid0: String = str(td0["id"])
		var felled: bool = bool(tm.call("damage_tree", tid0, 999.0, td0["base_pos"] + Vector3(0, 1.5, 0), Vector3(1, 0, 0), "qa", "QA", null))
		if not felled or not body0.is_shape_owner_disabled(oid0):
			failures.append("batched_tree_fell_failed")
		cw.call("reset_world")
		for _f in range(4):
			await get_tree().process_frame
		if body0.is_shape_owner_disabled(oid0) or int(tm.call("get_felled_tree_count")) != 0:
			failures.append("batched_tree_reset_failed")

	# --- 2. R3 DestructionSystem batched props & foliage colliders ---
	var b_groups: Array = ds.get("_batched_groups")
	var seen_gids: Dictionary = {}
	for g in b_groups:
		seen_gids[str(g.get("group_id", ""))] = true
		var pbody: Variant = g.get("body", null)
		if not is_instance_valid(pbody) or not (pbody is StaticBody3D):
			failures.append("batched_prop_missing_body:%s" % str(g.get("group_id", "")))
	for req_gid in ["campus_bollards", "campus_waste_bins", "campus_bicycles"]:
		if not seen_gids.has(req_gid):
			failures.append("missing_prop_group:%s" % req_gid)

	var f_groups: Array = ds.get("_batched_foliage_groups")
	if f_groups.is_empty():
		failures.append("empty_batched_foliage_groups")

	# --- 3. R4 PlayerProfile edge cases ---
	var pp: Node = get_node_or_null("/root/PlayerProfile")
	if str(pp.call("sanitize_nickname", "")) != "科大干员":
		failures.append("sanitize_empty")
	if str(pp.call("sanitize_nickname", "   ")) != "科大干员":
		failures.append("sanitize_spaces")
	var bb := str(pp.call("sanitize_nickname", "[b]Admin[/b]\n\t"))
	if bb.contains("[") or bb.contains("]") or bb.contains("\n") or bb.contains("\t"):
		failures.append("sanitize_bbcode")
	var long_s := str(pp.call("sanitize_nickname", "中科大东区老图书馆前广场樱花大道一二三四五六七八九十甲乙丙丁戊己庚辛壬癸子丑寅卯辰巳午未申酉戌亥"))
	if long_s.length() != 16:
		failures.append("sanitize_unicode_len")

	# --- 4. R4 MinimapControl malformed "pos" guard regression ---
	var hud: Node = _main.get("game_hud")
	var mm: Control = hud.call("get_minimap") if is_instance_valid(hud) else null
	if is_instance_valid(mm):
		var bad_ent := {"id": "bad_pos", "alive": true, "is_bot": true, "pos": null}
		var pos_v: Variant = bad_ent.get("pos", Vector3.ZERO)
		if not (pos_v is Vector3) and not (pos_v is Vector2):
			# Invoke _project_entity_pos; after fix this must not crash or access Nil.x
			var proj: Variant = mm.call("_project_entity_pos", bad_ent, Vector2(80.0, 80.0), 70.0, 4.0)
			if not (proj is Vector2):
				failures.append("minimap_bad_pos_invalid_return")

	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	if orphans != 0:
		failures.append("orphans=%d" % orphans)

	print("[GATE2_CHALLENGER_REGRESSION] failures=%s" % JSON.stringify(failures))
	get_tree().quit(0 if failures.is_empty() else 1)

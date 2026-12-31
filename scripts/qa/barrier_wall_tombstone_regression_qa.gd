extends Node
## Regression test for R5 Barrier Wall FIFO tombstone retirement while _pending_collapses
## still holds queued upper-row blocks for the retired panel_id.
## Reproduces `SCRIPT ERROR: Cannot call method 'set_instance_transform' on a null value`
## at DestructionSystem._destroy_panel_cell (destruction_system.gd:3067).

var _main: Node = null


func run_qa(main_node: Node) -> void:
	_main = main_node
	if _main.has_method("start_match"):
		_main.call("start_match", {"mode": "tdm", "bot_count": 0, "difficulty": "normal", "target_score": 25})
	for _i in range(10):
		await get_tree().process_frame

	var campus: Node = _main.get("campus_world")
	var dest: Node = campus.get("destruction_system") if is_instance_valid(campus) else null
	if not is_instance_valid(dest):
		push_error("[R5_TOMBSTONE_REG] Missing DestructionSystem")
		get_tree().quit(1)
		return

	var race_center := Vector3(0.0, 1.36, 55.0)
	var race_pid: int = int(dest.call("deploy_player_wall", "w_race_0", race_center, 0.0, "race_actor", "Race", true))
	var panels_arr: Array = dest.get("_panels")
	var panel: Dictionary = panels_arr[race_pid]
	var body: StaticBody3D = panel["body"]
	var cols: int = int(panel["cols"])
	var wpos_arr: Array[Vector3] = panel["cell_world_pos"]
	var grid_to_cell: PackedInt32Array = panel["grid_to_cell"]

	# Sever bottom 2 rows so upper rows queue staggered _pending_collapses entries
	for r in range(2):
		for c in range(cols):
			var cidx: int = grid_to_cell[r * cols + c]
			if cidx >= 0:
				dest.call("damage_collider", body, 0, 999.0, wpos_arr[cidx], Vector3(0, 0, -1), "race_actor", "Race", "weapon", null)

	var pending_collapses: Array = dest.get("_pending_collapses")
	var pending_for_race_before: int = 0
	for item in pending_collapses:
		if int((item as Dictionary).get("panel_id", -1)) == race_pid:
			pending_for_race_before += 1

	# Immediately retire w_race_0 by exceeding per-actor cap (3)
	for rk in range(1, 4):
		dest.call("deploy_player_wall", "w_race_%d" % rk, Vector3(float(rk) * 4.5, 1.36, 55.0), 0.0, "race_actor", "Race", true)

	var is_retired: bool = bool(panels_arr[race_pid].get("retired", false))
	var pending_for_retired_after_retire: int = 0
	for item in (dest.get("_pending_collapses") as Array):
		if int((item as Dictionary).get("panel_id", -1)) == race_pid:
			pending_for_retired_after_retire += 1

	# Drain physics frames so _process_pending_collapses runs
	for _pf in range(40):
		await get_tree().physics_frame

	var pending_after_drain: int = (dest.get("_pending_collapses") as Array).size()
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

	var passed: bool = (
		is_retired
		and pending_for_race_before > 0
		and pending_for_retired_after_retire == 0
		and pending_after_drain == 0
		and orphans == 0
	)
	print("[R5_TOMBSTONE_REGRESSION] passed=%s retired=%s pending_before=%d pending_on_retired=%d pending_after_drain=%d orphans=%d" % [
		str(passed), str(is_retired), pending_for_race_before, pending_for_retired_after_retire, pending_after_drain, orphans
	])
	get_tree().quit(0 if passed else 1)

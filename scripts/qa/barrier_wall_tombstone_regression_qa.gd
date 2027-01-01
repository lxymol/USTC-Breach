extends Node
## Regression test for uncapped Barrier Wall deployment + explicit panel retirement & reset_all()
## tombstone safety while _pending_collapses holds queued upper-row blocks for the retired panel_id.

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

	# Deploy 4 more walls (5 total >= 4 simultaneous walls) and assert uncapped deployment!
	var extra_pids: Array[int] = [race_pid]
	for rk in range(1, 5):
		var epid: int = int(dest.call("deploy_player_wall", "w_race_%d" % rk, Vector3(float(rk) * 4.5, 1.36, 55.0), 0.0, "race_actor", "Race", true))
		extra_pids.append(epid)

	var active_for_actor: int = 0
	var deployed_walls: Array = dest.get("_deployed_walls")
	for dw in deployed_walls:
		var dwd: Dictionary = dw as Dictionary
		if str(dwd.get("owner_id", "")) == "race_actor":
			var pid_i: int = int(dwd.get("panel_idx", -1))
			if pid_i >= 0 and pid_i < panels_arr.size() and not bool(panels_arr[pid_i].get("retired", false)):
				active_for_actor += 1

	var uncapped_ok: bool = (active_for_actor >= 4 and not bool(panels_arr[race_pid].get("retired", false)))

	# Now explicitly retire w_race_0 while _pending_collapses still holds queued upper-row blocks
	var retire_dep_idx: int = -1
	for di in range(deployed_walls.size()):
		if int((deployed_walls[di] as Dictionary).get("panel_idx", -1)) == race_pid:
			retire_dep_idx = di
			break
	if retire_dep_idx >= 0:
		dest.call("_retire_deployed_wall_at", retire_dep_idx)

	var is_retired: bool = bool(panels_arr[race_pid].get("retired", false))
	var pending_for_retired_after_retire: int = 0
	for item in (dest.get("_pending_collapses") as Array):
		if int((item as Dictionary).get("panel_id", -1)) == race_pid:
			pending_for_retired_after_retire += 1

	# Drain physics frames so _process_pending_collapses runs
	for _pf in range(40):
		await get_tree().physics_frame

	var pending_after_drain: int = (dest.get("_pending_collapses") as Array).size()

	# Also verify reset_all() tombstone safety while _pending_collapses holds queued blocks
	var reset_pid: int = int(dest.call("deploy_player_wall", "w_reset_0", Vector3(0.0, 1.36, 62.0), 0.0, "race_actor", "Race", true))
	var reset_panel: Dictionary = panels_arr[reset_pid]
	var reset_body: StaticBody3D = reset_panel["body"]
	var reset_cols: int = int(reset_panel["cols"])
	var reset_wpos: Array[Vector3] = reset_panel["cell_world_pos"]
	var reset_grid: PackedInt32Array = reset_panel["grid_to_cell"]
	for r in range(2):
		for c in range(reset_cols):
			var cidx2: int = reset_grid[r * reset_cols + c]
			if cidx2 >= 0:
				dest.call("damage_collider", reset_body, 0, 999.0, reset_wpos[cidx2], Vector3(0, 0, -1), "race_actor", "Race", "weapon", null)

	var pending_before_reset: int = (dest.get("_pending_collapses") as Array).size()
	dest.call("reset_all")
	var reset_retired: bool = bool(panels_arr[reset_pid].get("retired", false))
	for _pf2 in range(15):
		await get_tree().physics_frame

	var pending_after_reset: int = (dest.get("_pending_collapses") as Array).size()
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

	var passed: bool = (
		uncapped_ok
		and is_retired
		and pending_for_race_before > 0
		and pending_for_retired_after_retire == 0
		and pending_after_drain == 0
		and pending_before_reset > 0
		and reset_retired
		and pending_after_reset == 0
		and orphans == 0
	)
	print("[R5_TOMBSTONE_REGRESSION] passed=%s active_for_actor=%d uncapped=%s retired=%s pending_before=%d pending_on_retired=%d pending_after_drain=%d pending_before_reset=%d reset_retired=%s pending_after_reset=%d orphans=%d" % [
		str(passed), active_for_actor, str(uncapped_ok), str(is_retired), pending_for_race_before, pending_for_retired_after_retire, pending_after_drain, pending_before_reset, str(reset_retired), pending_after_reset, orphans
	])
	get_tree().quit(0 if passed else 1)

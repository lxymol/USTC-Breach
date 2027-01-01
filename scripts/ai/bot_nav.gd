class_name BotNav
extends RefCounted
## Multi-Story Campus 3D Binary-Heap A* Pathfinding over CampusWorld's NavGraph.
## Expects nodes formatted as:
##   {id, pos: Vector3, floor: int, building: String, kind: String, neighbors: Array, grapple_point: bool, wing?: String}
## Supports dynamic wing collapse node disabling & clean match reset.

const _CampusNav := preload("res://scripts/world/campus_nav.gd")
const WING_COLLAPSE_AABBS: Dictionary = _CampusNav.WING_COLLAPSE_AABBS

var _nodes_by_id: Dictionary = {}
var _node_list: Array[Dictionary] = []
var _high_ground_cache: Array[Dictionary] = []
var _grapple_cache: Array[Dictionary] = []
var _disabled_node_ids: Dictionary = {}


func set_nav_graph(nodes: Variant) -> void:
	_nodes_by_id.clear()
	_node_list.clear()
	_high_ground_cache.clear()
	_grapple_cache.clear()
	_disabled_node_ids.clear()

	var raw_list: Array = []
	if nodes is Array:
		raw_list = nodes
	elif nodes is Dictionary:
		if nodes.has("nodes") and nodes["nodes"] is Array:
			raw_list = nodes["nodes"]
		else:
			raw_list = nodes.values()

	for item in raw_list:
		if not (item is Dictionary):
			continue
		var d: Dictionary = item
		if not d.has("id") or not d.has("pos"):
			continue
		var pos_val: Variant = d["pos"]
		if not (pos_val is Vector3):
			continue
		var norm_neighbors: Array = []
		var raw_nb: Variant = d.get("neighbors", [])
		if raw_nb is Array:
			for nb in raw_nb:
				if nb is Dictionary and nb.has("id"):
					norm_neighbors.append(nb["id"])
				else:
					norm_neighbors.append(nb)
		var pos_v: Vector3 = pos_val as Vector3
		var wing_str: String = str(d.get("wing", ""))
		if wing_str == "" and pos_v.y > 2.0:
			wing_str = _CampusNav.resolve_elevated_wing_id(pos_v)
		var clean_node := {
			"id": d["id"],
			"pos": pos_v,
			"floor": int(d.get("floor", 1)),
			"building": str(d.get("building", "plaza")),
			"kind": str(d.get("kind", "plaza")),
			"neighbors": norm_neighbors,
			"grapple_point": bool(d.get("grapple_point", false)),
			"wing": wing_str,
		}
		_nodes_by_id[clean_node["id"]] = clean_node
		_node_list.append(clean_node)

		var kind_l: String = str(clean_node["kind"]).to_lower()
		var fl: int = int(clean_node["floor"])
		var is_grapple: bool = bool(clean_node["grapple_point"])
		if is_grapple:
			_grapple_cache.append(clean_node)
		if is_grapple or fl >= 2 or pos_v.y >= 3.2 or kind_l in ["roof", "rooftop", "balcony", "high_ground", "terrace"]:
			_high_ground_cache.append(clean_node)

	# Ensure bidirectional symmetry if any graph edge was accidentally one-way
	for node in _node_list:
		var nid: Variant = node["id"]
		var nbs: Array = node["neighbors"]
		for nb_id in nbs:
			if _nodes_by_id.has(nb_id):
				var other: Dictionary = _nodes_by_id[nb_id]
				var other_nbs: Array = other["neighbors"]
				if not other_nbs.has(nid):
					other_nbs.append(nid)


func is_empty() -> bool:
	return _node_list.is_empty()


func get_node_count() -> int:
	return _node_list.size()


func get_node(node_id: Variant) -> Dictionary:
	return _nodes_by_id.get(node_id, {})


func get_all_nodes() -> Array[Dictionary]:
	return _node_list


func is_node_disabled(node_id: Variant) -> bool:
	return _disabled_node_ids.has(node_id)


func set_node_disabled(node_id: Variant, disabled: bool = true) -> void:
	if disabled:
		if _nodes_by_id.has(node_id):
			_disabled_node_ids[node_id] = true
	else:
		_disabled_node_ids.erase(node_id)


func reset_disabled_nodes() -> void:
	_disabled_node_ids.clear()


func get_disabled_node_count() -> int:
	return _disabled_node_ids.size()


func disable_wing_nodes(wing_id: String, min_y: float = 2.0) -> int:
	if wing_id == "" or _node_list.is_empty():
		return 0
	var has_box: bool = WING_COLLAPSE_AABBS.has(wing_id)
	var box: AABB = (WING_COLLAPSE_AABBS[wing_id] as AABB) if has_box else AABB()
	var newly_disabled: int = 0
	for node in _node_list:
		var nid: Variant = node["id"]
		if _disabled_node_ids.has(nid):
			continue
		var npos: Vector3 = node["pos"]
		if npos.y <= min_y:
			continue
		var node_wing: String = str(node.get("wing", ""))
		if node_wing == wing_id or (has_box and box.has_point(npos)):
			_disabled_node_ids[nid] = true
			newly_disabled += 1
	return newly_disabled


func disable_nodes_in_aabb(aabb: AABB, min_y: float = 2.0) -> int:
	if _node_list.is_empty():
		return 0
	var newly_disabled: int = 0
	for node in _node_list:
		var nid: Variant = node["id"]
		if _disabled_node_ids.has(nid):
			continue
		var npos: Vector3 = node["pos"]
		if npos.y > min_y and aabb.has_point(npos):
			_disabled_node_ids[nid] = true
			newly_disabled += 1
	return newly_disabled


func find_nearest_node(pos: Vector3, max_vertical_diff: float = 999.0) -> Variant:
	if _node_list.is_empty():
		return null

	var best_id: Variant = null
	var best_score: float = INF
	var fallback_id: Variant = null
	var fallback_dist_sq: float = INF

	for node in _node_list:
		var nid: Variant = node["id"]
		if _disabled_node_ids.has(nid):
			continue
		var npos: Vector3 = node["pos"]
		var dy: float = absf(npos.y - pos.y)
		var d_sq: float = pos.distance_squared_to(npos)
		if d_sq < fallback_dist_sq:
			fallback_dist_sq = d_sq
			fallback_id = nid
		if dy <= max_vertical_diff:
			# Slight vertical weighting so bots prefer nodes on their current floor
			var score: float = d_sq + dy * dy * 2.2
			if score < best_score:
				best_score = score
				best_id = nid

	return best_id if best_id != null else fallback_id


func find_path(start_id: Variant, goal_id: Variant, max_expansions: int = 512) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if _node_list.is_empty():
		return result
	if not _nodes_by_id.has(start_id) or not _nodes_by_id.has(goal_id):
		return result
	if _disabled_node_ids.has(goal_id):
		return result
	if start_id == goal_id:
		if not _disabled_node_ids.has(start_id):
			result.append(_nodes_by_id[start_id])
		return result

	var goal_pos: Vector3 = _nodes_by_id[goal_id]["pos"]
	var start_pos: Vector3 = _nodes_by_id[start_id]["pos"]

	# Binary min-heap of [f_score: float, node_id: Variant]
	var open_heap: Array = []
	var g_score: Dictionary = {start_id: 0.0}
	var came_from: Dictionary = {}
	var closed: Dictionary = {}

	_heap_push(open_heap, [start_pos.distance_to(goal_pos), start_id])

	var expansions: int = 0
	var closest_id: Variant = start_id
	var closest_h: float = start_pos.distance_to(goal_pos)

	while not open_heap.is_empty() and expansions < max_expansions:
		var top: Array = _heap_pop(open_heap)
		var current_id: Variant = top[1]
		if closed.has(current_id):
			continue
		closed[current_id] = true
		expansions += 1

		if current_id == goal_id:
			return _reconstruct_path(came_from, current_id)

		var cur_node: Dictionary = _nodes_by_id[current_id]
		var cur_pos: Vector3 = cur_node["pos"]
		var cur_h: float = cur_pos.distance_to(goal_pos)
		if cur_h < closest_h:
			closest_h = cur_h
			closest_id = current_id

		var cur_g: float = float(g_score.get(current_id, INF))
		var neighbors: Array = cur_node["neighbors"]
		for nb_id in neighbors:
			if closed.has(nb_id) or _disabled_node_ids.has(nb_id) or not _nodes_by_id.has(nb_id):
				continue
			var nb_node: Dictionary = _nodes_by_id[nb_id]
			var nb_pos: Vector3 = nb_node["pos"]
			var step_cost: float = cur_pos.distance_to(nb_pos)
			var dy: float = nb_pos.y - cur_pos.y
			# Slight preference for stairs/walkways over huge vertical climbs
			if dy > 0.5:
				step_cost += dy * 0.35
			var tentative_g: float = cur_g + step_cost
			if tentative_g < float(g_score.get(nb_id, INF)):
				came_from[nb_id] = current_id
				g_score[nb_id] = tentative_g
				var f: float = tentative_g + nb_pos.distance_to(goal_pos)
				_heap_push(open_heap, [f, nb_id])

	# Disconnected graph fallback: walk as close as reachable toward goal
	if closest_id != start_id:
		return _reconstruct_path(came_from, closest_id)
	return result


func find_path_positions(start_pos: Vector3, goal_pos: Vector3) -> Array[Vector3]:
	var pts: Array[Vector3] = []
	if _node_list.is_empty():
		return pts
	var s_id: Variant = find_nearest_node(start_pos, 3.2)
	var g_id: Variant = find_nearest_node(goal_pos, 4.0)
	if s_id == null or g_id == null:
		return pts
	var path_nodes := find_path(s_id, g_id)
	for n in path_nodes:
		pts.append(n["pos"] as Vector3)
	return pts


func get_random_node(kind_filter: String = "") -> Dictionary:
	if _node_list.is_empty():
		return {}
	if kind_filter == "":
		var enabled: Array[Dictionary] = []
		for node in _node_list:
			if not _disabled_node_ids.has(node["id"]):
				enabled.append(node)
		if enabled.is_empty():
			return {}
		return enabled[randi() % enabled.size()]

	var needle := kind_filter.to_lower()
	var matching: Array[Dictionary] = []
	var enabled_all: Array[Dictionary] = []
	for node in _node_list:
		if _disabled_node_ids.has(node["id"]):
			continue
		enabled_all.append(node)
		var k := str(node["kind"]).to_lower()
		var b := str(node["building"]).to_lower()
		if k == needle or k.contains(needle) or b.contains(needle):
			matching.append(node)
	if not matching.is_empty():
		return matching[randi() % matching.size()]
	if not enabled_all.is_empty():
		return enabled_all[randi() % enabled_all.size()]
	return {}


func get_high_ground_nodes(min_y: float = 3.2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if min_y <= 3.25:
		for node in _high_ground_cache:
			if not _disabled_node_ids.has(node["id"]):
				out.append(node)
		return out
	for node in _node_list:
		if _disabled_node_ids.has(node["id"]):
			continue
		var p: Vector3 = node["pos"]
		if p.y >= min_y or bool(node["grapple_point"]):
			out.append(node)
	return out


func get_grapple_nodes() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not _grapple_cache.is_empty():
		for node in _grapple_cache:
			if not _disabled_node_ids.has(node["id"]):
				out.append(node)
		return out
	# Graceful fallback: treat high rooftop nodes as grapple anchors if explicit flag wasn't set
	for node in _high_ground_cache:
		if _disabled_node_ids.has(node["id"]):
			continue
		var p: Vector3 = node["pos"]
		var k := str(node["kind"]).to_lower()
		if p.y >= 7.5 or k.contains("roof"):
			out.append(node)
	return out


func find_retreat_node(pos: Vector3, threat_pos: Vector3, min_dist: float = 10.0, max_dist: float = 44.0) -> Dictionary:
	if _node_list.is_empty():
		return {}
	var away_dir := pos - threat_pos
	away_dir.y = 0.0
	if away_dir.length_squared() < 0.01:
		away_dir = Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0))
	away_dir = away_dir.normalized()

	var best_node: Dictionary = {}
	var best_score: float = -INF
	var cur_threat_dist := pos.distance_to(threat_pos)

	for node in _node_list:
		if _disabled_node_ids.has(node["id"]):
			continue
		var npos: Vector3 = node["pos"]
		var dist_from_me := pos.distance_to(npos)
		if dist_from_me < 4.5 or dist_from_me > max_dist:
			continue
		var dist_from_threat := npos.distance_to(threat_pos)
		var move_dir := npos - pos
		move_dir.y = 0.0
		var align := move_dir.normalized().dot(away_dir) if move_dir.length_squared() > 0.01 else 0.0

		var score: float = (dist_from_threat - cur_threat_dist) * 1.4 + align * 14.0 - dist_from_me * 0.25
		if dist_from_threat >= min_dist:
			score += 6.0
		# Prefer indoor halls, classrooms, stairs, or cover for breaking LOS
		var k := str(node["kind"]).to_lower()
		if k in ["corridor", "classroom", "hall", "stair", "stairs", "cover", "interior", "lobby"]:
			score += 8.5
		if absf(npos.y - pos.y) > 4.5:
			score -= 5.0
		if score > best_score:
			best_score = score
			best_node = node

	return best_node


func find_flank_node(pos: Vector3, target_pos: Vector3) -> Dictionary:
	if _node_list.is_empty():
		return {}
	var to_target := target_pos - pos
	to_target.y = 0.0
	var dist_to_target := to_target.length()
	var fwd := to_target.normalized() if dist_to_target > 0.1 else Vector3.FORWARD
	var side := Vector3(-fwd.z, 0.0, fwd.x) * (1.0 if randf() < 0.5 else -1.0)

	var best_node: Dictionary = {}
	var best_score: float = -INF
	for node in _node_list:
		if _disabled_node_ids.has(node["id"]):
			continue
		var npos: Vector3 = node["pos"]
		var d_target := npos.distance_to(target_pos)
		if d_target < 6.0 or d_target > 34.0:
			continue
		var d_me := pos.distance_to(npos)
		if d_me < 4.0 or d_me > 48.0:
			continue
		var rel := (npos - target_pos)
		rel.y = 0.0
		var flank_dot := absf(rel.normalized().dot(side)) if rel.length_squared() > 0.01 else 0.0
		var height_bonus := clampf((npos.y - target_pos.y) * 1.4, -2.0, 6.0)
		var score := flank_dot * 12.0 + height_bonus - absf(d_target - 18.0) * 0.45 - d_me * 0.18
		if score > best_score:
			best_score = score
			best_node = node
	return best_node


func _reconstruct_path(came_from: Dictionary, current_id: Variant) -> Array[Dictionary]:
	var rev: Array[Dictionary] = []
	var cur: Variant = current_id
	var guard: int = 0
	while cur != null and guard < 256:
		if _nodes_by_id.has(cur):
			rev.append(_nodes_by_id[cur])
		cur = came_from.get(cur, null)
		guard += 1
	rev.reverse()
	return rev


func _heap_push(heap: Array, item: Array) -> void:
	heap.append(item)
	var i: int = heap.size() - 1
	while i > 0:
		var parent: int = (i - 1) >> 1
		if float(heap[i][0]) < float(heap[parent][0]):
			var tmp: Array = heap[parent]
			heap[parent] = heap[i]
			heap[i] = tmp
			i = parent
		else:
			break


func _heap_pop(heap: Array) -> Array:
	var top: Array = heap[0]
	var last: Array = heap.pop_back()
	if not heap.is_empty():
		heap[0] = last
		var n: int = heap.size()
		var i: int = 0
		while true:
			var left: int = (i << 1) + 1
			var right: int = left + 1
			var smallest: int = i
			if left < n and float(heap[left][0]) < float(heap[smallest][0]):
				smallest = left
			if right < n and float(heap[right][0]) < float(heap[smallest][0]):
				smallest = right
			if smallest != i:
				var tmp: Array = heap[i]
				heap[i] = heap[smallest]
				heap[smallest] = tmp
				i = smallest
			else:
				break
	return top

class_name BotManager
extends Node3D
## USTC Campus Combat AI Squad Manager.
## Spawns rigged animated tactical bots with authentic USTC callsigns for FFA / TDM,
## injects CampusWorld NavGraph + Destruction/Bomb callbacks cleanly (zero hard cross-imports),
## tracks kills/deaths/minimap telemetry, and handles safe tactical respawning.

const BotNavClass := preload("res://scripts/ai/bot_nav.gd")
const BotAgentClass := preload("res://scripts/ai/bot_agent.gd")
const _GameConfig := preload("res://scripts/core/game_config.gd")
const _GameEvents := preload("res://scripts/core/game_events.gd")
const _NetworkManager := preload("res://scripts/net/network_manager.gd")

const USTC_CALLSIGNS: Array[String] = [
	"墨子号",
	"量子幽灵",
	"一教守卫",
	"老图哨兵",
	"樱花狙手",
	"郭老卫士",
	"东区突击",
	"超导先锋",
	"水报先锋",
	"瀚海哨兵",
	"红专铁卫",
	"科大猎鹰",
]

const GLOBAL_BOMB_COOLDOWN_SEC: float = 3.6

var _nav: BotNavClass = BotNavClass.new()
# Untyped Array prevents Release-mode Object::is_class on any freed element before is_instance_valid()!
var _bots: Array = []
var _bots_by_id: Dictionary = {}
var _spawn_points_blue: Array[Vector3] = []
var _spawn_points_red: Array[Vector3] = []
var _spawn_points_all: Array[Vector3] = []

var _destruction_damage_cb: Callable = Callable()
var _launch_bomb_cb: Callable = Callable()
var _deploy_wall_cb: Callable = Callable()
var _host_damage_cb: Callable = Callable()
var _current_config: Dictionary = {}
var _combat_enabled: bool = true
var _global_bomb_cooldown: float = 2.0

var _ctx_mode: String = "ffa"
var _ctx_dom_points: Array = []
var _ctx_active_drop: Dictionary = {}
var _ctx_updraft_positions: Array[Vector3] = []
var _cached_combatants: Array = []
var _combatants_cache_accum: float = 0.25


func _ready() -> void:
	if _spawn_points_all.is_empty():
		_load_default_spawn_points()
	var ev := _events()
	if ev != null:
		if not ev.actor_killed.is_connected(_on_global_actor_killed):
			ev.actor_killed.connect(_on_global_actor_killed)
		if ev.has_signal("building_collapsed") and not ev.building_collapsed.is_connected(_on_building_collapsed):
			ev.building_collapsed.connect(_on_building_collapsed)
		if ev.has_signal("building_collapsed_directional") and not ev.building_collapsed_directional.is_connected(_on_building_collapsed_directional):
			ev.building_collapsed_directional.connect(_on_building_collapsed_directional)
		if ev.has_signal("match_started") and not ev.match_started.is_connected(_on_match_started):
			ev.match_started.connect(_on_match_started)


func _exit_tree() -> void:
	var ev := _events()
	if ev != null:
		if ev.actor_killed.is_connected(_on_global_actor_killed):
			ev.actor_killed.disconnect(_on_global_actor_killed)
		if ev.has_signal("building_collapsed") and ev.building_collapsed.is_connected(_on_building_collapsed):
			ev.building_collapsed.disconnect(_on_building_collapsed)
		if ev.has_signal("building_collapsed_directional") and ev.building_collapsed_directional.is_connected(_on_building_collapsed_directional):
			ev.building_collapsed_directional.disconnect(_on_building_collapsed_directional)
		if ev.has_signal("match_started") and ev.match_started.is_connected(_on_match_started):
			ev.match_started.disconnect(_on_match_started)
	_destruction_damage_cb = Callable()
	_launch_bomb_cb = Callable()
	_deploy_wall_cb = Callable()
	_host_damage_cb = Callable()
	_bots_by_id.clear()


func _physics_process(delta: float) -> void:
	if _global_bomb_cooldown > 0.0:
		_global_bomb_cooldown = maxf(0.0, _global_bomb_cooldown - delta)
	_combatants_cache_accum += delta
	if _combatants_cache_accum >= 0.10:
		_combatants_cache_accum = 0.0
		var tree := get_tree()
		if tree != null:
			_cached_combatants = tree.get_nodes_in_group("combatants")


func get_cached_combatants() -> Array:
	if _cached_combatants.is_empty():
		var tree := get_tree()
		if tree != null:
			_cached_combatants = tree.get_nodes_in_group("combatants")
	return _cached_combatants


## Squad-wide bomb rate limiter so multiple bots never stack simultaneous demolition blasts.
func _try_consume_global_bomb_slot() -> bool:
	if _global_bomb_cooldown > 0.0:
		return false
	_global_bomb_cooldown = GLOBAL_BOMB_COOLDOWN_SEC
	return true


## Primary dependency injection entrypoint from main.gd (zero hard cross-module imports).
func setup(
	nav_graph: Variant,
	spawn_points: Variant = null,
	destruction_damage_cb: Callable = Callable(),
	launch_bomb_cb: Callable = Callable()
) -> void:
	set_nav_graph(nav_graph)
	if spawn_points != null:
		set_spawn_points(spawn_points)
	elif _spawn_points_all.is_empty():
		_load_default_spawn_points()
	_destruction_damage_cb = destruction_damage_cb
	_launch_bomb_cb = launch_bomb_cb
	var wall_cb := _resolve_deploy_wall_cb()

	# Propagate updated callbacks/nav to any already-spawned bots
	for raw_bot in _bots:
		if is_instance_valid(raw_bot) and raw_bot is BotAgentClass:
			var bot := raw_bot as BotAgentClass
			bot.configure({
				"nav": _nav,
				"destruction_damage_cb": _destruction_damage_cb,
				"launch_bomb_cb": _launch_bomb_cb,
				"deploy_wall_cb": wall_cb,
				"host_damage_cb": _host_damage_cb,
				"respawn_provider_cb": Callable(self, "pick_respawn_transform"),
				"can_launch_bomb_cb": Callable(self, "_try_consume_global_bomb_slot"),
			})


func set_nav_graph(nav_graph: Variant) -> void:
	_nav.set_nav_graph(nav_graph)


func get_nav() -> BotNavClass:
	return _nav


func set_spawn_points(spawn_points: Variant) -> void:
	_spawn_points_blue.clear()
	_spawn_points_red.clear()
	_spawn_points_all.clear()

	if spawn_points is Dictionary:
		var dict := spawn_points as Dictionary
		var blue_raw: Variant = dict.get("blue", dict.get("defenders", dict.get(0, [])))
		var red_raw: Variant = dict.get("red", dict.get("raiders", dict.get(1, [])))
		var ffa_raw: Variant = dict.get("ffa", dict.get("all", []))
		_append_spawn_vec3s(blue_raw, _spawn_points_blue)
		_append_spawn_vec3s(red_raw, _spawn_points_red)
		_append_spawn_vec3s(ffa_raw, _spawn_points_all)
		for p in _spawn_points_blue:
			if not _spawn_points_all.has(p):
				_spawn_points_all.append(p)
		for p in _spawn_points_red:
			if not _spawn_points_all.has(p):
				_spawn_points_all.append(p)
	elif spawn_points is Array:
		_append_spawn_vec3s(spawn_points, _spawn_points_all)

	if _spawn_points_all.is_empty():
		_load_default_spawn_points()
	else:
		if _spawn_points_blue.is_empty():
			_spawn_points_blue = _spawn_points_all.duplicate()
		if _spawn_points_red.is_empty():
			_spawn_points_red = _spawn_points_all.duplicate()


func set_destruction_damage_cb(cb: Callable) -> void:
	_destruction_damage_cb = cb


func set_launch_bomb_cb(cb: Callable) -> void:
	_launch_bomb_cb = cb


func set_deploy_wall_cb(cb: Callable) -> void:
	_deploy_wall_cb = cb
	for raw_bot in _bots:
		if is_instance_valid(raw_bot) and raw_bot is BotAgentClass:
			(raw_bot as BotAgentClass).configure({"deploy_wall_cb": _deploy_wall_cb})


func _resolve_deploy_wall_cb() -> Callable:
	if _deploy_wall_cb.is_valid():
		return _deploy_wall_cb
	var parent_node := get_parent()
	if is_instance_valid(parent_node):
		var cw := parent_node.get_node_or_null("CampusWorld")
		if is_instance_valid(cw):
			var ds: Variant = cw.get("destruction_system")
			if is_instance_valid(ds) and ds is Object and (ds as Object).has_method("deploy_player_wall"):
				_deploy_wall_cb = Callable(ds as Object, "deploy_player_wall")
				return _deploy_wall_cb
	return Callable()


func set_host_damage_cb(cb: Callable) -> void:
	_host_damage_cb = cb
	for raw_bot in _bots:
		if is_instance_valid(raw_bot) and raw_bot is BotAgentClass:
			(raw_bot as BotAgentClass).configure({"host_damage_cb": _host_damage_cb})


func set_combat_enabled(enabled: bool) -> void:
	_combat_enabled = enabled
	for raw_bot in _bots:
		if is_instance_valid(raw_bot) and raw_bot is BotAgentClass:
			(raw_bot as BotAgentClass).combat_enabled = enabled


func set_match_context(
	mode: String,
	dom_points_state: Array,
	active_drop_info: Dictionary,
	updraft_positions: Array = []
) -> void:
	_ctx_mode = mode.to_lower()
	_ctx_dom_points = dom_points_state
	_ctx_active_drop = active_drop_info
	if updraft_positions.is_empty():
		if not _ctx_updraft_positions.is_empty():
			_ctx_updraft_positions.clear()
	elif updraft_positions.size() != _ctx_updraft_positions.size():
		_ctx_updraft_positions.clear()
		for up_v in updraft_positions:
			if up_v is Vector3:
				_ctx_updraft_positions.append(up_v as Vector3)

	if _bots.is_empty():
		return
	for raw_bot in _bots:
		if is_instance_valid(raw_bot) and raw_bot is BotAgentClass:
			(raw_bot as BotAgentClass).set_match_context(
				_ctx_mode,
				_ctx_dom_points,
				_ctx_active_drop,
				_ctx_updraft_positions
			)


func spawn_bots(config: Dictionary = {}) -> void:
	clear_bots()
	_nav.reset_disabled_nodes()
	_current_config = config.duplicate(true)

	# In Client multiplayer mode, Host owns AI simulation & streams proxy snapshots via apply_network_snapshots()!
	var net := _net()
	if net != null and net.is_client():
		return

	var cfg_settings: Dictionary = _get_match_settings()
	var mode := str(config.get("mode", cfg_settings.get("mode", "tdm"))).to_lower()
	_ctx_mode = mode
	var bot_count := clampi(int(config.get("bot_count", cfg_settings.get("bot_count", 5))), 0, 16)
	var difficulty := str(config.get("difficulty", cfg_settings.get("difficulty", "normal"))).to_lower()

	if bot_count <= 0:
		return

	if _spawn_points_all.is_empty():
		_load_default_spawn_points()

	# Team balance:
	# - Offline TDM/Domination: player is on "blue", so assign floor(bot_count / 2) blue allies & ceil(bot_count / 2) red enemies.
	# - Host Multiplayer TDM/Domination: balance blue vs red bots accounting for connected human peers in NetworkManager.peers!
	var blue_ally_count: int = 0
	var is_team_mode: bool = (mode == "tdm" or mode == "domination")
	if is_team_mode:
		if net != null and net.is_host() and net.peers.size() > 1:
			var human_blue := 0
			var human_red := 0
			for pid in net.peers.keys():
				var pt := BotAgentClass.normalize_team((net.peers[pid] as Dictionary).get("team", "blue"))
				if pt == "red":
					human_red += 1
				else:
					human_blue += 1
			var total_blue_target := int((human_blue + human_red + bot_count) / 2)
			blue_ally_count = clampi(total_blue_target - human_blue, 0, bot_count)
		else:
			blue_ally_count = int(bot_count / 2)

	var used_spawns: Array[Vector3] = []
	for i in range(bot_count):
		var bot_team := "ffa"
		if is_team_mode:
			bot_team = "blue" if i < blue_ally_count else "red"

		var callsign := USTC_CALLSIGNS[i % USTC_CALLSIGNS.size()]
		if i >= USTC_CALLSIGNS.size():
			callsign = "%s-%d" % [callsign, (i / USTC_CALLSIGNS.size()) + 1]

		# Use realistic PBR tactical humanoid Soldier.glb for every AI combatant
		var rig_variant := "soldier"

		var bot := BotAgentClass.new()
		bot.configure({
			"actor_id": "bot_%d" % (i + 1),
			"actor_name": callsign,
			"team": bot_team,
			"rig_variant": rig_variant,
			"difficulty": difficulty,
			"max_hp": _GameConfig.BOT_MAX_HP,
			"is_network_proxy": false,
			"nav": _nav,
			"destruction_damage_cb": _destruction_damage_cb,
			"launch_bomb_cb": _launch_bomb_cb,
			"deploy_wall_cb": _resolve_deploy_wall_cb(),
			"host_damage_cb": _host_damage_cb,
			"respawn_provider_cb": Callable(self, "pick_respawn_transform"),
			"can_launch_bomb_cb": Callable(self, "_try_consume_global_bomb_slot"),
		})
		bot.combat_enabled = _combat_enabled
		bot.bot_died.connect(_on_bot_died)
		var spawn_info := _pick_initial_spawn(bot_team, used_spawns)
		var spawn_pos: Vector3 = spawn_info["pos"]
		var spawn_yaw: float = float(spawn_info["yaw"])
		used_spawns.append(spawn_pos)
		bot.position = spawn_pos
		bot.rotation = Vector3(0.0, spawn_yaw, 0.0)
		add_child(bot)
		if is_inside_tree():
			bot.global_position = spawn_pos
		bot.set_match_context(_ctx_mode, _ctx_dom_points, _ctx_active_drop, _ctx_updraft_positions)
		bot.set("_scan_timer", float(_bots.size() % 5) * 0.045)
		_bots.append(bot)
		_bots_by_id[bot.actor_id] = bot
	_combatants_cache_accum = 0.25


func reset_bots(config: Dictionary = {}) -> void:
	var cfg := config if not config.is_empty() else _current_config
	spawn_bots(cfg)


func clear_bots() -> void:
	for raw_bot in _bots:
		if is_instance_valid(raw_bot) and raw_bot is BotAgentClass:
			var bot := raw_bot as BotAgentClass
			if bot.bot_died.is_connected(_on_bot_died):
				bot.bot_died.disconnect(_on_bot_died)
			bot.set_physics_process(false)
			bot.set_process(false)
			bot.remove_from_group("combatants")
			bot.remove_from_group("bots")
			bot.queue_free()
	_bots.clear()
	_bots_by_id.clear()
	_cached_combatants.clear()
	_combatants_cache_accum = 0.25
	_global_bomb_cooldown = 2.0
	_nav.reset_disabled_nodes()


func _on_match_started(_settings: Dictionary) -> void:
	_nav.reset_disabled_nodes()


func _on_building_collapsed(_building_id: String, wing_id: String, _center: Vector3, _intensity: float) -> void:
	_handle_wing_collapsed(wing_id)


func _on_building_collapsed_directional(_building_id: String, wing_id: String, _center: Vector3, _collapse_dir: Vector3, _intensity: float) -> void:
	_handle_wing_collapsed(wing_id)


func _handle_wing_collapsed(wing_id: String) -> void:
	if wing_id == "" or _nav == null:
		return
	var disabled_cnt: int = _nav.disable_wing_nodes(wing_id, 2.0)
	var wing_box: AABB = BotNavClass.WING_COLLAPSE_AABBS.get(wing_id, AABB()) as AABB
	if disabled_cnt > 0 or BotNavClass.WING_COLLAPSE_AABBS.has(wing_id):
		for raw_bot in _bots:
			if is_instance_valid(raw_bot) and raw_bot is BotAgentClass:
				(raw_bot as BotAgentClass).on_wing_collapsed(wing_id, wing_box)


func find_bot_by_actor_id(actor_id: String) -> BotAgentClass:
	if actor_id == "":
		return null
	if _bots_by_id.has(actor_id):
		var cached: Variant = _bots_by_id[actor_id]
		if is_instance_valid(cached) and cached is BotAgentClass:
			return cached as BotAgentClass
		_bots_by_id.erase(actor_id)
	for raw_bot in _bots:
		if is_instance_valid(raw_bot) and raw_bot is BotAgentClass:
			var bot := raw_bot as BotAgentClass
			if bot.actor_id == actor_id:
				_bots_by_id[actor_id] = bot
				return bot
	return null


# ---------------------------------------------------------------------------
# Multiplayer Host Snapshot Broadcast & Client Proxy Synchronization
# ---------------------------------------------------------------------------
func get_network_snapshots() -> Array:
	var snaps: Array = []
	for raw_bot in _bots:
		if is_instance_valid(raw_bot) and raw_bot is BotAgentClass:
			snaps.append((raw_bot as BotAgentClass).get_network_snapshot())
	return snaps


func apply_network_snapshots(snapshots: Array) -> void:
	var seen_ids: Dictionary = {}
	for raw_snap in snapshots:
		if not (raw_snap is Dictionary):
			continue
		var snap := raw_snap as Dictionary
		var bid := str(snap.get("id", ""))
		if bid == "":
			continue
		seen_ids[bid] = true
		var snap_team := str(snap.get("team", "red"))
		var snap_name := str(snap.get("name", "AI"))
		var bot := find_bot_by_actor_id(bid)
		if bot != null and (bot.team != snap_team or bot.actor_name != snap_name):
			# Mode/team changed across match restart: cleanly recreate proxy with updated team PBR materials & callsign
			_bots_by_id.erase(bid)
			_bots.erase(bot)
			bot.set_physics_process(false)
			bot.set_process(false)
			bot.remove_from_group("combatants")
			bot.remove_from_group("bots")
			bot.queue_free()
			bot = null
		if bot == null:
			bot = _spawn_client_proxy_bot(snap)
		elif not bot.is_network_proxy:
			bot.is_network_proxy = true
		if is_instance_valid(bot):
			bot.apply_network_snapshot(snap)

	# Remove stale proxy bots that no longer exist on Host (e.g. Host restarted or lowered bot count)
	var kept: Array = []
	for raw_bot in _bots:
		if not is_instance_valid(raw_bot) or not (raw_bot is BotAgentClass):
			continue
		var bot := raw_bot as BotAgentClass
		if bot.is_network_proxy and not seen_ids.has(bot.actor_id):
			_bots_by_id.erase(bot.actor_id)
			bot.set_physics_process(false)
			bot.set_process(false)
			bot.remove_from_group("combatants")
			bot.remove_from_group("bots")
			bot.queue_free()
		else:
			kept.append(bot)
	_bots = kept


func _spawn_client_proxy_bot(snap: Dictionary) -> BotAgentClass:
	var bid := str(snap.get("id", "bot_proxy"))
	var bname := str(snap.get("name", "AI"))
	var bteam := str(snap.get("team", "red"))
	var bpos: Vector3 = snap.get("pos", Vector3.ZERO) as Vector3
	var byaw: float = float(snap.get("yaw", 0.0))
	var bmax_hp: float = maxf(1.0, float(snap.get("max_hp", _GameConfig.BOT_MAX_HP)))

	var proxy := BotAgentClass.new()
	proxy.configure({
		"actor_id": bid,
		"actor_name": bname,
		"team": bteam,
		"rig_variant": "soldier",
		"max_hp": bmax_hp,
		"is_network_proxy": true,
	})
	proxy.position = bpos
	proxy.rotation = Vector3(0.0, byaw, 0.0)
	add_child(proxy)
	if is_inside_tree():
		proxy.global_position = bpos
	_bots.append(proxy)
	_bots_by_id[bid] = proxy
	return proxy


func apply_network_bot_damage(
	victim_actor_id: String,
	amount: float,
	new_hp: float,
	max_hp: float,
	hit_pos: Vector3,
	attacker_id: String,
	attacker_name: String,
	weapon_id: String,
	is_headshot: bool
) -> bool:
	var bot := find_bot_by_actor_id(victim_actor_id)
	if not is_instance_valid(bot):
		return false
	bot.apply_network_damage(amount, new_hp, max_hp, hit_pos, attacker_id, attacker_name, weapon_id, is_headshot)
	return true


func apply_network_bot_kill(
	victim_actor_id: String,
	killer_id: String,
	killer_name: String,
	killer_team: int,
	weapon_id: String,
	is_headshot: bool,
	is_debris_crush: bool
) -> bool:
	var bot := find_bot_by_actor_id(victim_actor_id)
	if not is_instance_valid(bot):
		return false
	bot.apply_network_kill(killer_id, killer_name, killer_team, weapon_id, is_headshot, is_debris_crush)
	# Keep local scoreboard kill count aligned when another bot scores a kill
	if killer_id != "" and killer_id != victim_actor_id:
		var killer_bot := find_bot_by_actor_id(killer_id)
		if is_instance_valid(killer_bot):
			killer_bot.kills += 1
	return true


func get_all_bots() -> Array[BotAgentClass]:
	var alive_refs: Array[BotAgentClass] = []
	for raw_bot in _bots:
		if is_instance_valid(raw_bot) and raw_bot is BotAgentClass:
			alive_refs.append(raw_bot as BotAgentClass)
	return alive_refs


func get_alive_count(team_filter: String = "") -> int:
	var count := 0
	var norm_filter := BotAgentClass.normalize_team(team_filter) if team_filter != "" else ""
	for raw_bot in _bots:
		if not is_instance_valid(raw_bot) or not (raw_bot is BotAgentClass):
			continue
		var bot := raw_bot as BotAgentClass
		if not bot.is_alive():
			continue
		if norm_filter == "" or BotAgentClass.normalize_team(bot.team) == norm_filter:
			count += 1
	return count


func get_minimap_entities() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw_bot in _bots:
		if not is_instance_valid(raw_bot) or not (raw_bot is BotAgentClass):
			continue
		var bot := raw_bot as BotAgentClass
		out.append({
			"id": bot.actor_id,
			"name": bot.actor_name,
			"team": bot.team,
			"team_id": bot.team_id,
			"pos": bot.global_position,
			"yaw": bot.rotation.y,
			"alive": bot.is_alive(),
			"hp_ratio": bot.hp / maxf(bot.max_hp, 1.0),
			"state": bot.get_state_name(),
			"is_bot": true,
		})
	return out


func get_score_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for raw_bot in _bots:
		if not is_instance_valid(raw_bot) or not (raw_bot is BotAgentClass):
			continue
		var bot := raw_bot as BotAgentClass
		rows.append({
			"id": bot.actor_id,
			"name": bot.actor_name,
			"team": bot.team,
			"team_id": bot.team_id,
			"kills": bot.kills,
			"deaths": bot.deaths,
			"assists": bot.assists,
			"alive": bot.is_alive(),
			"is_bot": true,
		})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["kills"]) != int(b["kills"]):
			return int(a["kills"]) > int(b["kills"])
		return int(a["deaths"]) < int(b["deaths"])
	)
	return rows


func pick_respawn_transform(team: String, exclude_bot: Variant = null) -> Dictionary:
	var pool := _get_spawn_pool(team)
	if pool.is_empty():
		return {"pos": Vector3(0.0, 0.25, 24.0), "yaw": 0.0}

	var valid_exclude: Variant = exclude_bot if is_instance_valid(exclude_bot) else null
	var enemy_positions: Array[Vector3] = []
	var ally_positions: Array[Vector3] = []
	var my_team := BotAgentClass.normalize_team(team)
	var tree := get_tree()
	if tree != null:
		for node in tree.get_nodes_in_group("combatants"):
			if not is_instance_valid(node) or not (node is Node3D) or node == valid_exclude:
				continue
			var actor := node as Node3D
			if actor.has_method("is_alive") and not bool(actor.call("is_alive")):
				continue
			var other_team := BotAgentClass.normalize_team(actor.get("team"))
			if my_team == "ffa" or other_team == "ffa" or my_team != other_team:
				enemy_positions.append(actor.global_position)
			else:
				ally_positions.append(actor.global_position)

	var is_dom := (_ctx_mode == "domination")
	var core_center := Vector3(18.0, 0.0, 28.0)

	# Pick safe spawn near the active campus combat zone without funneling every respawn to far outer gates
	var best_pos: Vector3 = pool[0]
	var best_score: float = -INF
	for candidate in pool:
		var min_enemy_dist := 60.0
		for epos in enemy_positions:
			min_enemy_dist = minf(min_enemy_dist, candidate.distance_to(epos))
		# Once safely >= 42m from enemies, extra distance gives no bonus (prevents West Gate 176m monopoly!)
		var score := minf(min_enemy_dist, 42.0) + randf_range(0.0, 14.0)
		var dist_core := Vector2(candidate.x - core_center.x, candidate.z - core_center.z).length()
		if is_dom and dist_core > 92.0:
			score -= (dist_core - 92.0) * 0.45
		elif dist_core > 115.0:
			score -= (dist_core - 115.0) * 0.22
		for apos in ally_positions:
			if candidate.distance_to(apos) < 18.0:
				score -= 8.0
		if score > best_score:
			best_score = score
			best_pos = candidate

	# Face toward Guo Moruo Statue Plaza center (0, 0, 20)
	var to_center := Vector3(0.0, 0.0, 20.0) - best_pos
	var yaw := atan2(-to_center.x, -to_center.z) if to_center.length_squared() > 0.01 else 0.0
	return {"pos": best_pos + Vector3(randf_range(-1.2, 1.2), 0.15, randf_range(-1.2, 1.2)), "yaw": yaw}


func _pick_initial_spawn(team: String, used_spawns: Array[Vector3]) -> Dictionary:
	var pool := _get_spawn_pool(team)
	var best_pos := pool[0] if not pool.is_empty() else Vector3(0.0, 0.25, 40.0)
	var best_dist := -1.0

	for candidate in pool:
		var min_used := 100.0
		for u in used_spawns:
			min_used = minf(min_used, candidate.distance_to(u))
		var score := min_used + randf_range(0.0, 4.0)
		if score > best_dist:
			best_dist = score
			best_pos = candidate

	var to_center := Vector3(0.0, 0.0, 18.0) - best_pos
	var yaw := atan2(-to_center.x, -to_center.z) if to_center.length_squared() > 0.01 else 0.0
	return {"pos": best_pos + Vector3(0.0, 0.15, 0.0), "yaw": yaw}


func _get_spawn_pool(team: String) -> Array[Vector3]:
	var norm := BotAgentClass.normalize_team(team)
	if norm == "blue" and not _spawn_points_blue.is_empty():
		return _spawn_points_blue
	if norm == "red" and not _spawn_points_red.is_empty():
		return _spawn_points_red
	return _spawn_points_all


func _load_default_spawn_points() -> void:
	_spawn_points_blue.clear()
	_spawn_points_red.clear()
	_spawn_points_all.clear()
	# Skip index 0 of defenders (reserved for player hero start at 一教中庭) when other points exist
	for i in range(_GameConfig.SPAWN_POINTS_DEFENDERS.size()):
		var p: Vector3 = _GameConfig.SPAWN_POINTS_DEFENDERS[i]
		if i > 0:
			_spawn_points_blue.append(p)
		_spawn_points_all.append(p)
	for p in _GameConfig.SPAWN_POINTS_RAIDERS:
		_spawn_points_red.append(p)
		_spawn_points_all.append(p)


func _events() -> _GameEvents:
	if is_inside_tree():
		return get_node_or_null("/root/GameEvents") as _GameEvents
	return null


func _net() -> _NetworkManager:
	if is_inside_tree():
		return get_node_or_null("/root/NetworkManager") as _NetworkManager
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		var r := (ml as SceneTree).root
		if is_instance_valid(r):
			return r.get_node_or_null("NetworkManager") as _NetworkManager
	return null


func _get_match_settings() -> Dictionary:
	if is_inside_tree():
		var gc := get_node_or_null("/root/GameConfig") as _GameConfig
		if gc != null:
			return gc.match_settings
	return _GameConfig.DEFAULT_MATCH_SETTINGS


func _append_spawn_vec3s(raw: Variant, target: Array[Vector3]) -> void:
	if not (raw is Array):
		return
	for item in raw:
		if item is Vector3:
			target.append(item)
		elif item is Dictionary and item.has("pos") and item["pos"] is Vector3:
			target.append(item["pos"])


func _on_bot_died(
	victim: Variant,
	attacker_id: String,
	_attacker_name: String,
	_weapon_id: String,
	_is_headshot: bool,
	_is_debris_crush: bool
) -> void:
	var victim_id := str(victim.get("actor_id")) if is_instance_valid(victim) else ""
	if attacker_id == "" or attacker_id == victim_id:
		return
	for raw_bot in _bots:
		if is_instance_valid(raw_bot) and raw_bot is BotAgentClass:
			var bot := raw_bot as BotAgentClass
			if bot.actor_id == attacker_id:
				bot.kills += 1
				break


func _on_global_actor_killed(
	victim_name: String,
	_victim_team: int,
	killer_name: String,
	_killer_team: int,
	_weapon_id: String,
	_is_headshot: bool,
	_is_debris_crush: bool
) -> void:
	# Credit bot kills when a bot eliminates the human player (bot-vs-bot already credited in _on_bot_died)
	if killer_name == "" or killer_name == victim_name:
		return
	for raw_bot in _bots:
		if is_instance_valid(raw_bot) and raw_bot is BotAgentClass:
			if (raw_bot as BotAgentClass).actor_name == victim_name:
				return
	for raw_bot in _bots:
		if is_instance_valid(raw_bot) and raw_bot is BotAgentClass:
			var bot := raw_bot as BotAgentClass
			if bot.actor_name == killer_name:
				bot.kills += 1
				break

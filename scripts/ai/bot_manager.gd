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
var _spawn_points_blue: Array[Vector3] = []
var _spawn_points_red: Array[Vector3] = []
var _spawn_points_all: Array[Vector3] = []

var _destruction_damage_cb: Callable = Callable()
var _launch_bomb_cb: Callable = Callable()
var _current_config: Dictionary = {}
var _combat_enabled: bool = true
var _global_bomb_cooldown: float = 2.0


func _ready() -> void:
	if _spawn_points_all.is_empty():
		_load_default_spawn_points()
	var ev := _events()
	if ev != null and not ev.actor_killed.is_connected(_on_global_actor_killed):
		ev.actor_killed.connect(_on_global_actor_killed)


func _exit_tree() -> void:
	var ev := _events()
	if ev != null and ev.actor_killed.is_connected(_on_global_actor_killed):
		ev.actor_killed.disconnect(_on_global_actor_killed)
	_destruction_damage_cb = Callable()
	_launch_bomb_cb = Callable()


func _physics_process(delta: float) -> void:
	if _global_bomb_cooldown > 0.0:
		_global_bomb_cooldown = maxf(0.0, _global_bomb_cooldown - delta)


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

	# Propagate updated callbacks/nav to any already-spawned bots
	for raw_bot in _bots:
		if is_instance_valid(raw_bot) and raw_bot is BotAgentClass:
			var bot := raw_bot as BotAgentClass
			bot.configure({
				"nav": _nav,
				"destruction_damage_cb": _destruction_damage_cb,
				"launch_bomb_cb": _launch_bomb_cb,
				"respawn_provider_cb": Callable(self, "pick_respawn_transform"),
				"can_launch_bomb_cb": Callable(self, "_try_consume_global_bomb_slot"),
			})


func set_nav_graph(nav_graph: Variant) -> void:
	_nav.set_nav_graph(nav_graph)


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


func set_combat_enabled(enabled: bool) -> void:
	_combat_enabled = enabled
	for raw_bot in _bots:
		if is_instance_valid(raw_bot) and raw_bot is BotAgentClass:
			(raw_bot as BotAgentClass).combat_enabled = enabled


func spawn_bots(config: Dictionary = {}) -> void:
	clear_bots()
	_current_config = config.duplicate(true)

	var cfg_settings: Dictionary = _get_match_settings()
	var mode := str(config.get("mode", cfg_settings.get("mode", "tdm"))).to_lower()
	var bot_count := clampi(int(config.get("bot_count", cfg_settings.get("bot_count", 5))), 0, 16)
	var difficulty := str(config.get("difficulty", cfg_settings.get("difficulty", "normal"))).to_lower()

	if _spawn_points_all.is_empty():
		_load_default_spawn_points()

	# Team balance: in TDM/Domination player is on "blue", so assign floor(bot_count / 2) blue allies
	# and ceil(bot_count / 2) red enemies (e.g. 5 bots -> 2 Blue + 3 Red = balanced 3v3!).
	var blue_ally_count: int = 0
	if mode != "ffa":
		blue_ally_count = int(bot_count / 2)

	var used_spawns: Array[Vector3] = []
	for i in range(bot_count):
		var bot_team := "ffa"
		if mode != "ffa":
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
			"nav": _nav,
			"destruction_damage_cb": _destruction_damage_cb,
			"launch_bomb_cb": _launch_bomb_cb,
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
		_bots.append(bot)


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
	_global_bomb_cooldown = 2.0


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
	var tree := get_tree()
	if tree != null:
		for node in tree.get_nodes_in_group("combatants"):
			if not is_instance_valid(node) or not (node is Node3D) or node == valid_exclude:
				continue
			var actor := node as Node3D
			if actor.has_method("is_alive") and not bool(actor.call("is_alive")):
				continue
			var other_team := BotAgentClass.normalize_team(actor.get("team"))
			var my_team := BotAgentClass.normalize_team(team)
			if my_team == "ffa" or other_team == "ffa" or my_team != other_team:
				enemy_positions.append(actor.global_position)

	# Pick spawn maximizing nearest-enemy distance with slight randomization
	var best_pos: Vector3 = pool[0]
	var best_score: float = -INF
	for candidate in pool:
		var min_enemy_dist := 90.0
		for epos in enemy_positions:
			min_enemy_dist = minf(min_enemy_dist, candidate.distance_to(epos))
		var score := min_enemy_dist + randf_range(0.0, 12.0)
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

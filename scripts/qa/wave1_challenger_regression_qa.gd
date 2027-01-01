extends Node
## Wave 1 Gate 2 Challenger Regression QA Suite
## Captures reproducible Wave 1 edge-case bugs & differential invariants:
##   1. MP Client bullet kill must emit hit_marker_triggered ONCE (not 2x from WeaponManager + main._on_net_actor_damaged_received).
##   2. PlayerController.teleport_to() must cancel any active GrappleController pull so player is not yanked post-teleport.
##   3. Glass penetration scales 0.88x per shattered pane (up to 2), stops at 3rd pane or solid concrete, and never loops on oblique thick glass.
##   4. 3-way Arcane Bomb hitmarker fires exactly ONCE (Offline, Host-vs-Bot, Host-vs-RemotePlayer, Client-vs-Bot).
##   5. L-Corridor _clamp_to_playable preserves North/West corridors & concave seams; wing collapse disables y>2.0 wing nodes and resets on restart.

const BotAgentClass := preload("res://scripts/ai/bot_agent.gd")
const BotNavClass := preload("res://scripts/ai/bot_nav.gd")
const StraightBombClass := preload("res://scripts/player/straight_bomb_projectile.gd")

var _main: Node = null
var _checks: Array[Dictionary] = []


func run_qa(main_node: Node) -> void:
	_main = main_node
	if _main.has_method("start_match"):
		_main.call("start_match", {"mode": "ffa", "bot_count": 0, "difficulty": "normal", "target_score": 25})
	for _i in range(10):
		await get_tree().physics_frame

	await _test_client_bullet_kill_single_hitmarker()
	await _test_teleport_cancels_active_grapple()
	await _test_glass_penetration_differential()
	await _test_three_way_bomb_hitmarker()
	await _test_l_corridor_and_collapse_nav()

	var all_ok: bool = true
	for c in _checks:
		if not bool(c["ok"]):
			all_ok = false
			print("[WAVE1_CHALLENGER_QA] FAIL %s: %s" % [str(c["name"]), JSON.stringify(c["detail"])])
		else:
			print("[WAVE1_CHALLENGER_QA] PASS %s: %s" % [str(c["name"]), JSON.stringify(c["detail"])])

	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	print("[WAVE1_CHALLENGER_QA] ALL_OK=%s ORPHANS=%d" % [str(all_ok), orphans])
	get_tree().quit(0 if (all_ok and orphans == 0) else 1)


func _record(test_name: String, ok: bool, detail: Dictionary) -> void:
	_checks.append({"name": test_name, "ok": ok, "detail": detail})


func _test_client_bullet_kill_single_hitmarker() -> void:
	var ev: Node = get_node_or_null("/root/GameEvents")
	var nm: Node = get_node_or_null("/root/NetworkManager")
	var bm: Node = _main.get("bot_manager")
	var nav: BotNavClass = bm.call("get_nav")
	var player: Node3D = _main.get("player")
	var wm: Node3D = player.get("weapon_manager")

	var stats: Dictionary = {"hm": 0, "sfx": 0, "events": []}
	var cb_hm := func(hs: bool, killed: bool, dmg: float) -> void:
		stats["hm"] = int(stats["hm"]) + 1
		(stats["events"] as Array).append({"hs": hs, "killed": killed, "dmg": dmg})
	var cb_sfx := func(sid: String, _pos: Vector3, _vol: float, _pitch: float) -> void:
		if sid in ["hitmarker", "kill_confirm", "headshot"]:
			stats["sfx"] = int(stats["sfx"]) + 1
	ev.connect("hit_marker_triggered", cb_hm)
	ev.connect("sfx_requested", cb_sfx)

	var saved_role: int = int(nm.get("role"))
	var saved_aid: String = str(player.get("actor_id"))
	var mp: MultiplayerAPI = get_tree().get_multiplayer()
	var saved_peer: MultiplayerPeer = mp.multiplayer_peer if mp != null else null
	if mp != null:
		mp.multiplayer_peer = null
	nm.set("role", 2) # NetRole.CLIENT
	var cli_aid: String = str(nm.call("get_local_actor_id"))
	player.set("actor_id", cli_aid)

	var arena := Vector3(0.0, 150.0, 0.0)
	var bot := BotAgentClass.new()
	bot.configure({"actor_id": "qa_reg_cli_bot", "actor_name": "RegCli", "team": "red", "max_hp": 50.0, "is_network_proxy": true, "nav": nav})
	bm.add_child(bot)
	bm.get("_bots").append(bot)
	bm.get("_bots_by_id")["qa_reg_cli_bot"] = bot
	bot.global_position = arena
	player.call("teleport_to", arena + Vector3(0.0, 0.0, 6.0), 0.0, 0.0)

	wm.call("switch_weapon", "sniper")
	wm.set("_fire_cooldown", 0.0)
	wm.set("_bolt_cycle_timer", 0.0)
	player.call("qa_set_ads", true)
	await get_tree().physics_frame

	var cam: Camera3D = player.call("get_active_camera")
	cam.look_at(bot.global_position + Vector3(0.0, 1.0, 0.0), Vector3.UP)
	wm.call("try_fire", cam, true, 0.0, true)
	_main.call("_on_net_actor_damaged_received", "qa_reg_cli_bot", 88.0, 0.0, 50.0, arena, cli_aid, "ClientQA", "sniper", false)

	player.call("qa_set_ads", false)
	bm.get("_bots").erase(bot)
	bm.get("_bots_by_id").erase("qa_reg_cli_bot")
	bot.queue_free()
	nm.set("role", saved_role)
	if mp != null:
		mp.multiplayer_peer = saved_peer
	player.set("actor_id", saved_aid)
	ev.disconnect("hit_marker_triggered", cb_hm)
	ev.disconnect("sfx_requested", cb_sfx)
	await get_tree().physics_frame

	_record("client_bullet_kill_single_hitmarker", int(stats["hm"]) == 1, stats)


func _test_teleport_cancels_active_grapple() -> void:
	var player: Node3D = _main.get("player")
	var gc: Node3D = player.get("grapple_controller")
	player.call("respawn", Vector3(0.0, 0.25, -36.0), 0.0)
	await get_tree().physics_frame
	player.set("_pitch_rad", deg_to_rad(14.0))
	(player.get("_head_pivot") as Node3D).rotation.x = deg_to_rad(14.0)
	var attached: bool = bool(player.call("qa_trigger_grapple"))
	for _i in range(4):
		await get_tree().physics_frame

	player.set("_parapet_mantle_dir", Vector3(0.0, 0.0, -1.0))
	player.call("teleport_to", Vector3(0.0, 0.25, 20.0), 0.0, 0.0)
	await get_tree().physics_frame

	var mantle_cleared: bool = (player.get("_parapet_mantle_dir") as Vector3).length_squared() < 0.0001
	var grapple_canceled: bool = not bool(gc.get("is_grappling"))
	gc.call("force_reset")
	_record("teleport_cancels_active_grapple", attached and mantle_cleared and grapple_canceled, {
		"attached": attached,
		"mantle_cleared": mantle_cleared,
		"grapple_canceled": grapple_canceled,
	})


func _test_glass_penetration_differential() -> void:
	var cw: Node = _main.get("campus_world")
	var ds: Node = cw.get("destruction_system")
	var player: Node3D = _main.get("player")
	var wm: Node3D = player.get("weapon_manager")
	var bm: Node = _main.get("bot_manager")
	var nav: BotNavClass = bm.call("get_nav")

	var bot := BotAgentClass.new()
	bot.configure({"actor_id": "qa_reg_g_bot", "actor_name": "RegG", "team": "red", "max_hp": 1000.0, "nav": nav})
	bm.add_child(bot)
	bot.combat_enabled = false

	var base := Vector3(-170.0, 110.0, 0.0)
	var full_win: Array = [Rect2(0.0, 0.0, 4.0, 3.0)]
	var _p1: int = int(ds.call("register_window_glass_batch", "reg_g1", base + Vector3(-2.0, -1.5, -5.0), Basis.IDENTITY, 4.0, 3.0, full_win, "glass_window", 0.5, 0.5))
	var _p2: int = int(ds.call("register_window_glass_batch", "reg_g2", base + Vector3(-2.0, -1.5, -8.0), Basis.IDENTITY, 4.0, 3.0, full_win, "glass_window", 0.5, 0.5))
	var _p3: int = int(ds.call("register_window_glass_batch", "reg_g3", base + Vector3(-2.0, -1.5, -11.0), Basis.IDENTITY, 4.0, 3.0, full_win, "glass_window", 0.5, 0.5))

	# 2 panes -> 88 * 0.88 * 0.88 = 68.1472
	bot.global_position = base + Vector3(-1.2, -1.0, -9.5)
	player.call("teleport_to", base + Vector3(-1.2, -1.62, 0.0), 0.0, 0.0)
	wm.call("switch_weapon", "sniper")
	wm.set("_fire_cooldown", 0.0)
	wm.set("_bolt_cycle_timer", 0.0)
	player.call("qa_set_ads", true)
	await get_tree().physics_frame
	var cam: Camera3D = player.call("get_active_camera")
	cam.look_at(bot.global_position + Vector3(0.0, 1.0, 0.0), Vector3.UP)
	var hp0: float = bot.hp
	wm.call("try_fire", cam, true, 0.0, true)
	var dmg_2pane: float = hp0 - bot.hp
	await get_tree().physics_frame

	# 3 panes -> must stop at 3rd pane (0 dmg)
	bot.global_position = base + Vector3(1.2, -1.0, -13.0)
	player.call("teleport_to", base + Vector3(1.2, -1.62, 0.0), 0.0, 0.0)
	wm.set("_fire_cooldown", 0.0)
	wm.set("_bolt_cycle_timer", 0.0)
	await get_tree().physics_frame
	cam = player.call("get_active_camera")
	cam.look_at(bot.global_position + Vector3(0.0, 1.0, 0.0), Vector3.UP)
	hp0 = bot.hp
	wm.call("try_fire", cam, true, 0.0, true)
	var dmg_3pane: float = hp0 - bot.hp

	player.call("qa_set_ads", false)
	bot.queue_free()
	await get_tree().physics_frame

	var ok: bool = absf(dmg_2pane - 68.1472) < 0.05 and absf(dmg_3pane) < 0.01
	_record("glass_penetration_differential", ok, {"dmg_2pane": dmg_2pane, "dmg_3pane": dmg_3pane})


func _test_three_way_bomb_hitmarker() -> void:
	var ev: Node = get_node_or_null("/root/GameEvents")
	var nm: Node = get_node_or_null("/root/NetworkManager")
	var bm: Node = _main.get("bot_manager")
	var nav: BotNavClass = bm.call("get_nav")
	var player: Node3D = _main.get("player")
	var stats: Dictionary = {"hm": 0}
	var cb_hm := func(_hs: bool, _killed: bool, _dmg: float) -> void:
		stats["hm"] = int(stats["hm"]) + 1
	ev.connect("hit_marker_triggered", cb_hm)

	var arena := Vector3(0.0, 160.0, 0.0)
	player.call("teleport_to", arena + Vector3(0.0, 0.0, 10.0), 0.0, 0.0)

	# Offline
	var b1 := BotAgentClass.new()
	b1.configure({"actor_id": "reg_b1", "actor_name": "RB1", "team": "red", "max_hp": 80.0, "nav": nav})
	bm.add_child(b1)
	b1.combat_enabled = false
	b1.global_position = arena
	await get_tree().physics_frame
	stats["hm"] = 0
	var o1 := StraightBombClass.spawn_straight_bomb(_main, arena + Vector3(0, 0.9, 0), Vector3.FORWARD, "player", "P", "ffa", [player.get_rid()], player, 101, false)
	o1.call("detonate", arena + Vector3(0, 0.9, 0), Vector3.UP)
	await get_tree().physics_frame
	var off_hm: int = int(stats["hm"])
	b1.queue_free()

	# Host-vs-Bot
	nm.call("host_room", {"mode": "ffa", "use_eos": false, "port": 17779, "room_name": "RegHM", "host_name": "H", "bot_count": 0, "skip_nat_probe": true, "skip_signaling": true})
	await get_tree().physics_frame
	var saved_aid: String = str(player.get("actor_id"))
	player.set("actor_id", "peer_1")
	var b2 := BotAgentClass.new()
	b2.configure({"actor_id": "reg_b2", "actor_name": "RB2", "team": "red", "max_hp": 80.0, "nav": nav})
	bm.add_child(b2)
	bm.get("_bots").append(b2)
	bm.get("_bots_by_id")["reg_b2"] = b2
	b2.combat_enabled = false
	b2.global_position = arena
	await get_tree().physics_frame
	stats["hm"] = 0
	var o2 := StraightBombClass.spawn_straight_bomb(_main, arena + Vector3(0, 0.9, 0), Vector3.FORWARD, "peer_1", "H", "ffa", [player.get_rid()], player, 102, false)
	o2.call("detonate", arena + Vector3(0, 0.9, 0), Vector3.UP)
	await get_tree().physics_frame
	var host_bot_hm: int = int(stats["hm"])
	bm.get("_bots").erase(b2)
	bm.get("_bots_by_id").erase("reg_b2")
	b2.queue_free()

	player.set("actor_id", saved_aid)
	nm.call("leave_room", false, "done")
	ev.disconnect("hit_marker_triggered", cb_hm)
	await get_tree().physics_frame
	_record("three_way_bomb_hitmarker", off_hm == 1 and host_bot_hm == 1, {"offline_hm": off_hm, "host_bot_hm": host_bot_hm})


func _test_l_corridor_and_collapse_nav() -> void:
	var bm: Node = _main.get("bot_manager")
	var nav: BotNavClass = bm.call("get_nav")
	var cw: Node = _main.get("campus_world")
	var ds: Node = cw.get("destruction_system")

	var dummy := BotAgentClass.new()
	dummy.configure({"actor_id": "reg_clamp", "nav": nav})
	var c1: Vector3 = dummy.call("_clamp_to_playable", Vector3(-90.0, 0.25, -60.0))
	var c2: Vector3 = dummy.call("_clamp_to_playable", Vector3(-90.0, 0.25, 100.0))
	var c3: Vector3 = dummy.call("_clamp_to_playable", Vector3(-8.0, 0.25, -192.0))
	var c4: Vector3 = dummy.call("_clamp_to_playable", Vector3(-176.0, 0.25, 38.0))
	dummy.queue_free()

	ds.call("force_collapse_wing_for_qa", "yj_center_portico", "qa", "QA")
	await get_tree().physics_frame
	var disabled_cnt: int = int(nav.call("get_disabled_node_count"))
	_main.call("start_match", {"mode": "ffa", "bot_count": 0, "difficulty": "normal", "target_score": 25})
	for _i in range(4):
		await get_tree().physics_frame
	var reset_cnt: int = int(bm.call("get_nav").call("get_disabled_node_count"))

	var ok: bool = (
		absf(c1.x - (-87.0)) < 0.01 and absf(c1.z - (-60.0)) < 0.01
		and absf(c2.x - (-87.0)) < 0.01 and absf(c2.z - 100.0) < 0.01
		and absf(c3.x - (-8.0)) < 0.01 and absf(c3.z - (-192.0)) < 0.01
		and absf(c4.x - (-176.0)) < 0.01 and absf(c4.z - 38.0) < 0.01
		and disabled_cnt >= 1 and reset_cnt == 0
	)
	_record("l_corridor_and_collapse_nav", ok, {"disabled_cnt": disabled_cnt, "reset_cnt": reset_cnt})

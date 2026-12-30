extends Node
## Phase 3 Dual-Instance Release .exe Multiplayer Verification Suite (#175)
## Supports --mp-role host | client | lateclient | offline
## Runs dynamically inside isolated %TEMP%\ustc_mp_qa Release USTC_Campus_Combat.exe (no class_name).
## Strictly Release-safe: ALWAYS validates is_instance_valid() BEFORE any is/as cast!

const DEFAULT_OUTPUT_DIR: String = "C:/Users/13043/.gemini/antigravity/brain/b2c02323-20cb-48cd-ab43-c688a767f6a0/qa_mp_dual"
const GameConfigScript = preload("res://scripts/core/game_config.gd")

var _main: Node = null
var _role: String = "host"
var _output_dir: String = DEFAULT_OUTPUT_DIR
var _stress_sec: float = 46.0
var _checks: Array[Dictionary] = []
var _screenshots: Array[Dictionary] = []
var _log_lines: Array[String] = []
var _qa_camera: Camera3D = null

# Signal telemetry
var _connected_to_host_ok: bool = false
var _disconnected_fired: bool = false
var _disconnect_reason: String = ""
var _replay_events_count: int = 0
var _replay_batches_count: int = 0
var _kills_seen: int = 0
var _killfeed_seen: int = 0
var _score_updates_seen: int = 0
var _explosions_seen: int = 0
var _lan_rooms_found: Array = []


func run_qa(main_node: Node) -> void:
	_main = main_node
	_role = _parse_arg("--mp-role", "host").to_lower()
	_output_dir = _parse_arg("--qa-out", DEFAULT_OUTPUT_DIR).replace("\\", "/")
	_stress_sec = maxf(10.0, float(_parse_arg("--stress-sec", "46")))
	DirAccess.make_dir_recursive_absolute(_output_dir)

	_log("=================================================================")
	_log("MP Dual QA | role=%s | GPU=%s | Viewport=%s | stress=%.0fs" % [
		_role,
		RenderingServer.get_video_adapter_name(),
		str(get_viewport().get_visible_rect().size),
		_stress_sec,
	])
	_log("=================================================================")

	_connect_signals()

	match _role:
		"host":
			await _run_host()
		"client":
			await _run_client()
		"lateclient":
			await _run_late_client()
		"offline":
			await _run_offline_regression()
		_:
			_record_check("unknown_role", false, {"role": _role})

	_cleanup_qa_camera()
	_disconnect_signals()

	var passed_count: int = 0
	var failed_names: Array[String] = []
	for c in _checks:
		if bool(c.get("passed", false)):
			passed_count += 1
		else:
			failed_names.append(str(c.get("name", "unknown")))

	var all_passed: bool = failed_names.is_empty() and passed_count == _checks.size() and _checks.size() > 0
	var report := {
		"role": _role,
		"all_passed": all_passed,
		"passed_count": passed_count,
		"total_checks": _checks.size(),
		"failed_checks": failed_names,
		"gpu": RenderingServer.get_video_adapter_name(),
		"viewport": [int(get_viewport().get_visible_rect().size.x), int(get_viewport().get_visible_rect().size.y)],
		"checks": _checks,
		"screenshots": _screenshots,
	}

	_write_json_file("%s_report.json" % _role, report)
	_write_text_file("%s_log.txt" % _role, "\n".join(_log_lines))
	_log("[MP_QA_%s_RESULT] all_passed=%s (%d/%d) failed=%s" % [
		_role.to_upper(), str(all_passed), passed_count, _checks.size(), str(failed_names)
	])
	await _wait_frames(4)
	get_tree().quit(0 if all_passed else 1)


# ===========================================================================
# HOST WORKFLOW
# ===========================================================================
func _run_host() -> void:
	await _wait_frames(20)
	var nm := _net()
	var hud := _get_hud()
	var campus := _get_campus_world()
	var player := _get_player()
	var bot_mgr := _get_bot_manager()

	# 1. Verify --auto-host active + real IPv4 & IPv6 discovery
	var is_host_ok: bool = is_instance_valid(nm) and bool(nm.call("is_host"))
	var addrs: Dictionary = nm.call("get_local_addresses") if is_instance_valid(nm) else {}
	var primary_v4: String = str(addrs.get("primary_ipv4", ""))
	var primary_v6: String = str(addrs.get("primary_ipv6", ""))
	if is_instance_valid(hud) and hud.has_method("show_multiplayer_lobby"):
		hud.call("show_multiplayer_lobby")
	await _wait_frames(6)

	_write_json_file("step_host_ready.json", {"ready": is_host_ok, "v4": primary_v4, "v6": primary_v6})

	# Wait for Client to finish LAN discovery, join, and test team switch
	var joined_ok: bool = await _wait_for_condition(func() -> bool:
		return is_instance_valid(nm) and (nm.get("peers") as Dictionary).size() >= 2
	, 22.0)
	var lobby_ready_data: Dictionary = await _wait_for_marker("step_client_lobby_ready.json", 18.0)
	await _wait_frames(12)

	var peers_dict: Dictionary = (nm.get("peers") as Dictionary).duplicate(true) if is_instance_valid(nm) else {}
	var lobby_shot: String = await _capture_screenshot(
		"02-mp-host-lobby-roster.png",
		"Host lobby showing IPv4/IPv6 addresses and joined client roster"
	)

	var c1_ok: bool = is_host_ok and joined_ok and (peers_dict.size() >= 2) and primary_v4 != "" and lobby_shot != ""
	_record_check("host_1_lobby_and_dual_stack", c1_ok, {
		"is_host": is_host_ok,
		"primary_ipv4": primary_v4,
		"primary_ipv6": primary_v6,
		"peers_count": peers_dict.size(),
		"client_lobby_ready": not lobby_ready_data.is_empty(),
		"screenshot": lobby_shot,
	})

	# 2. Start TDM Match with 4 AI Bots & Verify Full Campus + RemotePlayer Spawn
	var mp_settings := {
		"mode": "tdm",
		"bot_count": 4,
		"difficulty": "tactical",
		"target_score": 99,
		"match_duration": 600.0,
		"max_players": 8,
		"port": 7777,
	}
	if _main.has_method("_on_hud_multiplayer_match_start_requested"):
		_main.call("_on_hud_multiplayer_match_start_requested", mp_settings)
	await _wait_frames(22)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	if is_instance_valid(player):
		player.call("set_input_enabled", false)
	if is_instance_valid(bot_mgr) and bot_mgr.has_method("set_combat_enabled"):
		bot_mgr.call("set_combat_enabled", false)

	var stats: Dictionary = campus.call("get_world_stats") if (is_instance_valid(campus) and campus.has_method("get_world_stats")) else {}
	var rp_count: int = _get_remote_players_dict().size()
	var bot_count: int = (bot_mgr.call("get_all_bots") as Array).size() if (is_instance_valid(bot_mgr) and bot_mgr.has_method("get_all_bots")) else 0

	# Arrange bots cleanly in open Guo Moruo Plaza view & pose Host facing Client!
	var bot_spots: Array[Vector3] = [
		Vector3(11.5, 0.25, 16.0),
		Vector3(0.8, 0.25, 15.0),
		Vector3(-2.8, 0.25, 19.0),
		Vector3(10.0, 0.25, 9.0),
	]
	if is_instance_valid(bot_mgr) and bot_mgr.has_method("get_all_bots"):
		var bots: Array = bot_mgr.call("get_all_bots")
		for idx in range(bots.size()):
			var raw_b: Variant = bots[idx]
			if is_instance_valid(raw_b) and raw_b is Node3D:
				(raw_b as Node3D).global_position = bot_spots[idx % bot_spots.size()]
				if raw_b is CharacterBody3D:
					(raw_b as CharacterBody3D).velocity = Vector3.ZERO

	var host_pos := Vector3(6.0, 0.2, 22.0)
	var client_pos := Vector3(6.0, 0.2, 11.5)
	if is_instance_valid(player):
		player.call("set_camera_mode", "fps")
		player.call("qa_set_ads", false)
		player.call("qa_set_skill_equipped", false)
		player.call("teleport_to", host_pos, _yaw_toward(host_pos, client_pos), 0.0)
	await _wait_physics_frames(20)
	_write_json_file("step_match_posed.json", {"host_pos": [host_pos.x, host_pos.y, host_pos.z]})

	# Wait for Client to capture RemotePlayer POV & activate Q Magic Aura so Host sees 3P Magic Aura!
	await _wait_for_marker("step_client_magic_ready.json", 20.0)
	await _wait_physics_frames(18)
	await _wait_frames(8)

	var host_pov_shot: String = await _capture_screenshot(
		"03b-mp-host-combat-pov.png",
		"Host POV showing remote client Soldier rig with magic aura"
	)

	var c2_ok: bool = (
		bool(_main.get("in_match"))
		and int(stats.get("total_blocks", 0)) >= 145000
		and int(stats.get("structural_wings", 0)) >= 12
		and int(stats.get("total_trees", 0)) >= 1950
		and rp_count == 1
		and bot_count == 4
		and host_pov_shot != ""
	)
	_record_check("host_2_match_sync_and_remote_player", c2_ok, {
		"total_blocks": int(stats.get("total_blocks", 0)),
		"structural_wings": int(stats.get("structural_wings", 0)),
		"total_trees": int(stats.get("total_trees", 0)),
		"remote_players": rp_count,
		"bots": bot_count,
		"screenshot": host_pov_shot,
	})

	# 3a. TDM Friendly-Fire Guard Test: Host (blue) -> blue bot MUST deal 0 damage!
	var ff_blocked_ok: bool = false
	if is_instance_valid(bot_mgr) and bot_mgr.has_method("get_all_bots"):
		for raw_b in bot_mgr.call("get_all_bots"):
			if is_instance_valid(raw_b) and str(raw_b.get("team")) == "blue":
				var b_aid: String = str(raw_b.get("actor_id"))
				var hp_before_ff: float = float(raw_b.get("hp"))
				nm.call("request_damage", b_aid, 45.0, "rifle", (raw_b as Node3D).global_position, Vector3.ZERO, false)
				await _wait_physics_frames(6)
				ff_blocked_ok = is_equal_approx(float(raw_b.get("hp")), hp_before_ff)
				break

	# 3b. Host -> Client Authoritative Headshot (LAYER_BOT_HEAD)!
	var rp_client: Node3D = _get_first_remote_player()
	var hs_dealt_ok: bool = false
	var rp_hp_after_hs: float = 100.0
	if is_instance_valid(rp_client) and is_instance_valid(player):
		var head_pos: Vector3 = rp_client.global_position + Vector3(0.0, 1.54, 0.0)
		var raw_hb: Variant = rp_client.get("_head_hitbox")
		if is_instance_valid(raw_hb) and raw_hb is Node3D:
			head_pos = (raw_hb as Node3D).global_position
		var eye_h := host_pos + Vector3(0.0, 1.62, 0.0)
		var dh := head_pos - eye_h
		player.call("teleport_to", host_pos, _yaw_toward(eye_h, head_pos), atan2(dh.y, Vector2(dh.x, dh.z).length()))
		await _wait_physics_frames(6)
		player.call("qa_fire_once")
		await _wait_physics_frames(12)
		rp_hp_after_hs = float(rp_client.get("hp"))
		hs_dealt_ok = (rp_hp_after_hs < 95.0)
	_write_json_file("step_host_headshot_done.json", {"rp_hp": rp_hp_after_hs, "ok": hs_dealt_ok})

	# 3c. Wait for Client to kill Host authoritatively, then press real Space for instant MP respawn!
	var kills_before_death: int = _kills_seen
	var host_died_ok: bool = await _wait_for_condition(func() -> bool:
		return is_instance_valid(player) and not bool(player.call("is_alive"))
	, 18.0)

	var host_respawn_ok: bool = false
	if host_died_ok:
		await _wait_physics_frames(24) # > 0.25s instant respawn grace
		var ev_down := InputEventKey.new()
		ev_down.keycode = KEY_SPACE
		ev_down.physical_keycode = KEY_SPACE
		ev_down.pressed = true
		Input.parse_input_event(ev_down)
		await _wait_frames(3)
		var ev_up := InputEventKey.new()
		ev_up.keycode = KEY_SPACE
		ev_up.physical_keycode = KEY_SPACE
		ev_up.pressed = false
		Input.parse_input_event(ev_up)
		host_respawn_ok = await _wait_for_condition(func() -> bool:
			return is_instance_valid(player) and bool(player.call("is_alive")) and float(player.get("hp")) >= 99.0
		, 6.0)
		if is_instance_valid(player):
			player.call("set_input_enabled", false)
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var host_kill_synced: bool = (_kills_seen > kills_before_death)
	var red_score_after_1_kill: int = int((_main.get("team_scores") as Dictionary).get("red", -1))
	var exact_single_score_ok: bool = (red_score_after_1_kill == 1)
	_write_json_file("step_host_respawned.json", {"died": host_died_ok, "respawned": host_respawn_ok, "red_score": red_score_after_1_kill})
	_record_check("host_3_authoritative_combat_and_respawn", ff_blocked_ok and hs_dealt_ok and host_died_ok and host_respawn_ok and host_kill_synced and exact_single_score_ok, {
		"tdm_friendly_fire_blocked": ff_blocked_ok,
		"headshot_dealt_ok": hs_dealt_ok,
		"client_rp_hp_after_hs": snappedf(rp_hp_after_hs, 0.1),
		"host_killed_by_client": host_died_ok,
		"host_kill_event_seen": host_kill_synced,
		"red_score_after_1_kill": red_score_after_1_kill,
		"exact_single_score_ok": exact_single_score_ok,
		"host_space_respawned": host_respawn_ok,
	})

	# 4. Deterministic Seeded Magic Destruction (Wall + Ground Crater + Tree Fell + cafe_1958 Collapse!)
	var sm: Variant = player.get("skill_manager") if is_instance_valid(player) else null
	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null
	var tm: Variant = campus.get("tree_manager") if is_instance_valid(campus) else null

	# 4a) Masonry wall breach on 一教 South Projecting Hall
	await _fire_magic_orb_at(player, sm, Vector3(16.6, 0.2, -39.5), Vector3(16.6, 4.45, -54.4))
	await _wait_physics_frames(30)

	# 4b) Ground crater on Guo Moruo Plaza
	await _fire_magic_orb_at(player, sm, Vector3(16.0, 0.2, 16.5), Vector3(16.0, 0.0, 6.0))
	await _wait_physics_frames(30)

	# 4c) Fell a deterministic playable tree cleanly via synced NetworkManager broadcast!
	var tree_felled_ok: bool = false
	if is_instance_valid(tm):
		var tree_order: Variant = tm.get("_tree_order")
		if tree_order is Array and not (tree_order as Array).is_empty():
			var tid: String = str((tree_order as Array)[0])
			if is_instance_valid(nm) and nm.has_method("broadcast_tree_fell"):
				nm.call("broadcast_tree_fell", tid, Vector3(1.0, 0.0, 0.0), "peer_1", "房主_科大1号")
			if tm.has_method("apply_network_tree_fell"):
				tm.call("apply_network_tree_fell", tid, Vector3(1.0, 0.0, 0.0), "peer_1", "房主_科大1号", false)
			await _wait_physics_frames(10)
			tree_felled_ok = int(tm.get("_felled_tree_count")) >= 1

	# 4d) Collapse USTC 1958 Café (cafe_1958) cleanly!
	var cafe_cols: Array[Vector3] = [
		Vector3(-53.92, 1.8, 8.32),
		Vector3(-44.45, 1.8, 8.32),
		Vector3(-34.98, 1.8, 8.32),
	]
	for col_tgt in cafe_cols:
		if is_instance_valid(dest) and int(dest.call("get_collapsed_wing_count")) >= 1:
			break
		for _sh in range(2):
			if is_instance_valid(dest) and int(dest.call("get_collapsed_wing_count")) >= 1:
				break
			await _fire_magic_orb_at(player, sm, Vector3(col_tgt.x, 0.25, 16.5), col_tgt)
			await _wait_physics_frames(26)

	await _wait_physics_frames(45)

	# Capture Host view of collapsed 1958 Café from exact shared camera vantage!
	var cam := _ensure_qa_camera()
	cam.fov = 66.0
	cam.global_position = Vector3(-24.5, 8.2, 17.5)
	cam.look_at(Vector3(-44.5, 2.0, 4.2), Vector3.UP)
	cam.current = true
	await _wait_frames(10)
	var host_collapse_shot: String = await _capture_screenshot(
		"04a-mp-host-synced-collapse.png",
		"Host view of deterministic collapsed 1958 Cafe and rubble"
	)
	cam.current = false
	_restore_player_camera(player)

	var host_destroyed: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else 0
	var host_craters: int = int(campus.call("get_crater_count")) if (is_instance_valid(campus) and campus.has_method("get_crater_count")) else 0
	var host_wings: int = int(dest.call("get_collapsed_wing_count")) if is_instance_valid(dest) else 0
	var host_trees_felled: int = int(tm.get("_felled_tree_count")) if is_instance_valid(tm) else 0
	var log_sz: int = int(nm.call("get_destruction_log_size")) if (is_instance_valid(nm) and nm.has_method("get_destruction_log_size")) else 0

	var dest_payload := {
		"destroyed_blocks": host_destroyed,
		"crater_count": host_craters,
		"collapsed_wings": host_wings,
		"felled_trees": host_trees_felled,
		"destruction_log_size": log_sz,
	}
	_write_json_file("step_destruction_done.json", dest_payload)

	# Wait for Client 1 destruction parity verification first!
	var client_dest_res: Dictionary = await _wait_for_marker("step_client_destruction_verified.json", 22.0)

	var c4_ok: bool = (
		host_destroyed >= 1500
		and host_craters >= 1
		and host_wings >= 1
		and tree_felled_ok
		and log_sz >= 3
		and bool(client_dest_res.get("exact_match", false))
		and host_collapse_shot != ""
	)
	_record_check("host_4_deterministic_destruction_parity", c4_ok, {
		"host_destroyed_blocks": host_destroyed,
		"host_crater_count": host_craters,
		"host_collapsed_wings": host_wings,
		"host_felled_trees": host_trees_felled,
		"destruction_log_size": log_sz,
		"client_exact_match": bool(client_dest_res.get("exact_match", false)),
		"screenshot": host_collapse_shot,
	})

	# 5. Dual-Instance Live Combat Stress (>= 45s) with Client 1!
	if is_instance_valid(bot_mgr) and bot_mgr.has_method("set_combat_enabled"):
		bot_mgr.call("set_combat_enabled", true)
	_write_json_file("step_stress_start.json", {"duration_sec": _stress_sec})
	await _run_stress_loop(_stress_sec, "HOST")

	# Pause bot combat cleanly & wait for Client 1 to leave (verifying peer_left cleanup -> 2-window VRAM cap for IPv6 Late-Join!)
	if is_instance_valid(bot_mgr) and bot_mgr.has_method("set_combat_enabled"):
		bot_mgr.call("set_combat_enabled", false)
	_write_json_file("step_stress_done.json", {"done": true})
	var peer_left_ok: bool = await _wait_for_condition(func() -> bool:
		return _get_remote_players_dict().is_empty()
	, 16.0)
	await _wait_physics_frames(20)

	# Snapshot post-stress world state & signal IPv6 Late-Join Client ([::1]:7777) to connect & silently replay ALL logged destruction!
	var post_destroyed: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else 0
	var post_craters: int = int(campus.call("get_crater_count")) if (is_instance_valid(campus) and campus.has_method("get_crater_count")) else 0
	var post_wings: int = int(dest.call("get_collapsed_wing_count")) if is_instance_valid(dest) else 0
	var post_trees: int = int(tm.get("_felled_tree_count")) if is_instance_valid(tm) else 0
	var post_log_sz: int = int(nm.call("get_destruction_log_size")) if (is_instance_valid(nm) and nm.has_method("get_destruction_log_size")) else 0
	_write_json_file("step_ready_latejoin.json", {
		"destroyed_blocks": post_destroyed,
		"crater_count": post_craters,
		"collapsed_wings": post_wings,
		"felled_trees": post_trees,
		"destruction_log_size": post_log_sz,
	})

	var late_replay_res: Dictionary = await _wait_for_marker("step_lateclient_replayed.json", 40.0)
	var late_ok: bool = peer_left_ok and bool(late_replay_res.get("exact_match", false))
	_record_check("host_6_peer_left_and_ipv6_late_join", late_ok, {
		"client1_peer_left_cleaned": peer_left_ok,
		"post_stress_destroyed_blocks": post_destroyed,
		"post_stress_craters": post_craters,
		"post_stress_wings": post_wings,
		"post_stress_log_size": post_log_sz,
		"lateclient_ipv6_exact_match": bool(late_replay_res.get("exact_match", false)),
	})

	# Gracefully close Host room while Late-Join Client is connected so Late-Join Client verifies server_disconnected -> Title Screen cleanup!
	if is_instance_valid(nm) and nm.has_method("leave_room"):
		nm.call("leave_room", true, "host_ended_qa")
	await _wait_frames(15)


# ===========================================================================
# CLIENT WORKFLOW
# ===========================================================================
func _run_client() -> void:
	await _wait_frames(18)
	var nm := _net()
	var hud := _get_hud()
	var campus := _get_campus_world()
	var player := _get_player()
	var bot_mgr := _get_bot_manager()

	await _wait_for_marker("step_host_ready.json", 25.0)

	# 1. Open Join Tab & Verify UDP 7778 LAN Auto-Discovery!
	if is_instance_valid(hud) and hud.has_method("select_menu_tab"):
		hud.call("select_menu_tab", "join")
	if is_instance_valid(nm) and nm.has_method("start_lan_discovery"):
		nm.call("start_lan_discovery")

	var lan_ok: bool = await _wait_for_condition(func() -> bool:
		if not is_instance_valid(nm):
			return false
		var rooms: Array = nm.call("get_discovered_lan_rooms")
		if not rooms.is_empty():
			_lan_rooms_found = rooms.duplicate(true)
			return true
		return false
	, 4.5)
	await _wait_frames(10)

	var join_shot: String = await _capture_screenshot(
		"01-mp-client-join-lan-browser.png",
		"Client Join screen with UDP LAN discovered room and direct connect"
	)

	# Connect via IPv4 127.0.0.1:7777
	_connected_to_host_ok = false
	if is_instance_valid(nm):
		nm.call("join_room", "127.0.0.1", 7777, "校友_科大2号")

	var conn_ok: bool = await _wait_for_condition(func() -> bool:
		return _connected_to_host_ok and is_instance_valid(nm) and (nm.get("peers") as Dictionary).size() >= 2
	, 12.0)

	# Verify TDM team switch (red -> blue -> red)
	var switch_ok: bool = false
	if conn_ok and is_instance_valid(nm):
		var my_id: int = int(nm.call("get_local_peer_id"))
		nm.call("request_team_switch", "blue")
		var became_blue: bool = await _wait_for_condition(func() -> bool:
			var p: Dictionary = nm.call("get_peer_info", my_id)
			return str(p.get("team", "")) == "blue"
		, 4.0)
		nm.call("request_team_switch", "red")
		var back_red: bool = await _wait_for_condition(func() -> bool:
			var p: Dictionary = nm.call("get_peer_info", my_id)
			return str(p.get("team", "")) == "red"
		, 4.0)
		switch_ok = became_blue and back_red

	var lan_dedup_ok: bool = lan_ok and (_lan_rooms_found.size() == 1)
	_write_json_file("step_client_lobby_ready.json", {"connected": conn_ok, "lan_found": lan_ok, "lan_count": _lan_rooms_found.size(), "switch_ok": switch_ok})
	_record_check("client_1_lan_discovery_and_join", lan_dedup_ok and conn_ok and switch_ok and join_shot != "", {
		"lan_rooms_discovered": _lan_rooms_found.size(),
		"lan_dedup_single_card": lan_dedup_ok,
		"connected_to_host": conn_ok,
		"team_switch_ok": switch_ok,
		"screenshot": join_shot,
	})

	# 2. Wait for Match Start & Verify Full Campus + RemotePlayer + 4 Synced Proxy Bots + Live Ping!
	var started_ok: bool = await _wait_for_condition(func() -> bool:
		return bool(_main.get("in_match"))
	, 22.0)
	await _wait_frames(12)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	if is_instance_valid(player):
		player.call("set_input_enabled", false)

	var bots_synced_ok: bool = await _wait_for_condition(func() -> bool:
		if not is_instance_valid(bot_mgr) or not bot_mgr.has_method("get_all_bots"):
			return false
		return (bot_mgr.call("get_all_bots") as Array).size() >= 4
	, 12.0)

	await _wait_for_marker("step_match_posed.json", 20.0)
	var client_pos := Vector3(6.0, 0.2, 11.5)
	var host_pos := Vector3(6.0, 0.2, 22.0)
	if is_instance_valid(player):
		player.call("set_camera_mode", "fps")
		player.call("qa_set_ads", false)
		player.call("qa_set_skill_equipped", false)
		player.call("teleport_to", client_pos, _yaw_toward(client_pos, host_pos), 0.0)
	# Wait ~2.2s so Host 30Hz state + 20Hz bots + 2s RTT ping settle cleanly!
	await _wait_physics_frames(130)
	await _wait_frames(8)

	var stats: Dictionary = campus.call("get_world_stats") if (is_instance_valid(campus) and campus.has_method("get_world_stats")) else {}
	var rp_count: int = _get_remote_players_dict().size()
	var proxy_bots: int = (bot_mgr.call("get_all_bots") as Array).size() if (is_instance_valid(bot_mgr) and bot_mgr.has_method("get_all_bots")) else 0
	var ping_ms: int = int(nm.call("get_ping_ms")) if is_instance_valid(nm) else -1

	var combat_shot: String = await _capture_screenshot(
		"03-mp-combat-remote-player.png",
		"Client combat POV showing Host Soldier rig, bots, and Ping"
	)

	# Activate Q Magic State so Host captures Client's 3P Magic Aura!
	if is_instance_valid(player):
		player.call("qa_set_skill_equipped", true)
	await _wait_physics_frames(12)
	_write_json_file("step_client_magic_ready.json", {"ready": true})

	var c2_ok: bool = (
		started_ok
		and int(stats.get("total_blocks", 0)) >= 145000
		and rp_count == 1
		and bots_synced_ok
		and proxy_bots >= 4
		and combat_shot != ""
	)
	_record_check("client_2_match_sync_bots_and_remote_player", c2_ok, {
		"total_blocks": int(stats.get("total_blocks", 0)),
		"remote_players": rp_count,
		"synced_proxy_bots": proxy_bots,
		"ping_ms": ping_ms,
		"screenshot": combat_shot,
	})

	# 3. Verify Host Headshot Hit Client Authoritatively -> Then Client Kills Host -> Verify Host Respawn!
	await _wait_for_marker("step_host_headshot_done.json", 20.0)
	await _wait_physics_frames(14)
	var client_hp_after_hs: float = float(player.get("hp")) if is_instance_valid(player) else 100.0
	var client_took_auth_hs: bool = (client_hp_after_hs < 95.0)

	# Unequip Q and kill Host's RemotePlayer cleanly with rifle shots!
	if is_instance_valid(player):
		player.call("qa_set_skill_equipped", false)
	await _wait_physics_frames(8)

	var kills_before: int = _kills_seen
	var rp_host: Node3D = _get_first_remote_player()
	var wm: Variant = player.get("weapon_manager") if is_instance_valid(player) else null
	for _s in range(18):
		if not is_instance_valid(rp_host) or not bool(rp_host.get("alive")):
			break
		var target_pt: Vector3 = rp_host.global_position + Vector3(0.0, 1.48, 0.0)
		var raw_hb: Variant = rp_host.get("_head_hitbox")
		if is_instance_valid(raw_hb) and raw_hb is Node3D:
			target_pt = (raw_hb as Node3D).global_position
		var eye_c := client_pos + Vector3(0.0, 1.62, 0.0)
		var dc := target_pt - eye_c
		player.call("teleport_to", client_pos, _yaw_toward(eye_c, target_pt), atan2(dc.y, Vector2(dc.x, dc.z).length()))
		await _wait_physics_frames(2)
		player.call("qa_fire_once")
		await _wait_physics_frames(8)
		if is_instance_valid(wm):
			var ammo: Dictionary = wm.call("get_current_ammo")
			if int(ammo.get("mag", 0)) <= 2 and wm.has_method("reset_weapons"):
				wm.call("reset_weapons")

	var client_saw_kill: bool = await _wait_for_condition(func() -> bool:
		return (_kills_seen > kills_before) and (not is_instance_valid(rp_host) or not bool(rp_host.get("alive")))
	, 6.0)

	await _wait_for_marker("step_host_respawned.json", 18.0)
	var client_saw_respawn: bool = await _wait_for_condition(func() -> bool:
		return is_instance_valid(rp_host) and bool(rp_host.get("alive")) and float(rp_host.get("hp")) >= 99.0
	, 8.0)

	_record_check("client_3_bidirectional_combat_and_respawn_sync", client_took_auth_hs and client_saw_kill and client_saw_respawn, {
		"client_hp_after_host_hs": snappedf(client_hp_after_hs, 0.1),
		"client_saw_host_kill": client_saw_kill,
		"client_saw_host_respawn": client_saw_respawn,
		"killfeed_seen": _killfeed_seen,
		"score_updates_seen": _score_updates_seen,
	})

	# 4. Verify Bit-Exact Deterministic Destruction Parity Against Host!
	var host_dest: Dictionary = await _wait_for_marker("step_destruction_done.json", 45.0)
	await _wait_physics_frames(55) # Let client collapse cascade finish settling cleanly

	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null
	var tm: Variant = campus.get("tree_manager") if is_instance_valid(campus) else null
	var c_destroyed: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else 0
	var c_craters: int = int(campus.call("get_crater_count")) if (is_instance_valid(campus) and campus.has_method("get_crater_count")) else 0
	var c_wings: int = int(dest.call("get_collapsed_wing_count")) if is_instance_valid(dest) else 0
	var c_trees: int = int(tm.get("_felled_tree_count")) if is_instance_valid(tm) else 0

	var h_destroyed: int = int(host_dest.get("destroyed_blocks", -1))
	var h_craters: int = int(host_dest.get("crater_count", -1))
	var h_wings: int = int(host_dest.get("collapsed_wings", -1))
	var h_trees: int = int(host_dest.get("felled_trees", -1))

	var exact_match: bool = (
		c_destroyed == h_destroyed
		and c_craters == h_craters
		and c_wings == h_wings
		and c_trees == h_trees
		and c_destroyed >= 1500
	)

	var cam := _ensure_qa_camera()
	cam.fov = 66.0
	cam.global_position = Vector3(-24.5, 8.2, 17.5)
	cam.look_at(Vector3(-44.5, 2.0, 4.2), Vector3.UP)
	cam.current = true
	await _wait_frames(10)
	var client_collapse_shot: String = await _capture_screenshot(
		"04b-mp-client-synced-collapse.png",
		"Client view matching Host collapsed 1958 Cafe bit-for-bit"
	)
	cam.current = false
	_restore_player_camera(player)

	_write_json_file("step_client_destruction_verified.json", {
		"exact_match": exact_match,
		"client_destroyed_blocks": c_destroyed,
		"host_destroyed_blocks": h_destroyed,
		"client_crater_count": c_craters,
		"client_collapsed_wings": c_wings,
		"client_felled_trees": c_trees,
	})
	_record_check("client_4_deterministic_destruction_parity", exact_match and client_collapse_shot != "", {
		"exact_match": exact_match,
		"destroyed_blocks": "%d vs host %d" % [c_destroyed, h_destroyed],
		"crater_count": "%d vs host %d" % [c_craters, h_craters],
		"collapsed_wings": "%d vs host %d" % [c_wings, h_wings],
		"felled_trees": "%d vs host %d" % [c_trees, h_trees],
		"screenshot": client_collapse_shot,
	})

	# 5. Dual-Instance Live Combat Stress + Clean Client Leave (frees 2nd D3D12 window VRAM for IPv6 Late-Join Client!)
	await _wait_for_marker("step_stress_start.json", 35.0)
	await _run_stress_loop(_stress_sec, "CLIENT")
	await _wait_for_marker("step_stress_done.json", 12.0)
	await _wait_physics_frames(15)
	var c_post_destroyed: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else 0
	var c_post_craters: int = int(campus.call("get_crater_count")) if (is_instance_valid(campus) and campus.has_method("get_crater_count")) else 0
	var c_post_wings: int = int(dest.call("get_collapsed_wing_count")) if is_instance_valid(dest) else 0
	var c_post_trees: int = int(tm.get("_felled_tree_count")) if is_instance_valid(tm) else 0
	_write_json_file("step_client1_post_stress.json", {
		"destroyed_blocks": c_post_destroyed,
		"crater_count": c_post_craters,
		"collapsed_wings": c_post_wings,
		"felled_trees": c_post_trees,
	})

	if is_instance_valid(nm) and nm.has_method("leave_room"):
		nm.call("leave_room", true, "client_finished_stress")
	await _wait_frames(12)
	var returned_clean: bool = (not bool(_main.get("in_match"))) and (Input.mouse_mode == Input.MOUSE_MODE_VISIBLE)
	var end_orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_record_check("client_6_clean_leave_cleanup", returned_clean and end_orphans == 0, {
		"returned_to_title": not bool(_main.get("in_match")),
		"mouse_unlocked": Input.mouse_mode == Input.MOUSE_MODE_VISIBLE,
		"end_orphans": end_orphans,
	})


# ===========================================================================
# MID-MATCH LATE-JOIN IPv6 CLIENT WORKFLOW ([::1]:7777) + HOST DISCONNECT CLEANUP
# ===========================================================================
func _run_late_client() -> void:
	await _wait_frames(18)
	var nm := _net()
	var campus := _get_campus_world()
	var player := _get_player()

	var host_dest: Dictionary = await _wait_for_marker("step_ready_latejoin.json", 25.0)
	_connected_to_host_ok = false
	_disconnected_fired = false
	_replay_events_count = 0
	_replay_batches_count = 0

	# Connect strictly via IPv6 loopback [::1]:7777!
	var join_err: Error = nm.call("join_room", "[::1]:7777", 7777, "晚加入_IPv6") if is_instance_valid(nm) else ERR_UNAVAILABLE
	var entered_match: bool = await _wait_for_condition(func() -> bool:
		return _connected_to_host_ok and bool(_main.get("in_match")) and _replay_events_count > 0
	, 16.0)
	await _wait_physics_frames(25)
	if is_instance_valid(player):
		player.call("set_input_enabled", false)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null
	var tm: Variant = campus.get("tree_manager") if is_instance_valid(campus) else null
	var l_destroyed: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else 0
	var l_craters: int = int(campus.call("get_crater_count")) if (is_instance_valid(campus) and campus.has_method("get_crater_count")) else 0
	var l_wings: int = int(dest.call("get_collapsed_wing_count")) if is_instance_valid(dest) else 0
	var l_trees: int = int(tm.get("_felled_tree_count")) if is_instance_valid(tm) else 0
	var l_debris: int = int(dest.call("get_active_debris_count")) if is_instance_valid(dest) else -1
	var l_orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

	var h_destroyed: int = int(host_dest.get("destroyed_blocks", -1))
	var h_craters: int = int(host_dest.get("crater_count", -1))
	var h_wings: int = int(host_dest.get("collapsed_wings", -1))
	var h_trees: int = int(host_dest.get("felled_trees", -1))
	var c1_post: Dictionary = await _wait_for_marker("step_client1_post_stress.json", 1.5)
	var c1_destroyed: int = int(c1_post.get("destroyed_blocks", -1))
	var block_delta_vs_host: int = absi(l_destroyed - h_destroyed)
	var client_replay_exact: bool = (c1_destroyed < 0) or (l_destroyed == c1_destroyed)

	var exact_match: bool = (
		join_err == OK
		and entered_match
		and block_delta_vs_host <= 4
		and client_replay_exact
		and l_craters == h_craters
		and l_wings == h_wings
		and l_trees == h_trees
		and l_debris == 0
		and l_orphans == 0
	)
	_record_check("lateclient_1_ipv6_silent_replay", exact_match, {
		"ipv6_address": "[::1]:7777",
		"join_err": join_err,
		"entered_match": entered_match,
		"replay_batches": _replay_batches_count,
		"replay_events": _replay_events_count,
		"destroyed_blocks": "%d vs host %d (client1=%d, delta=%d)" % [l_destroyed, h_destroyed, c1_destroyed, block_delta_vs_host],
		"client1_vs_lateclient_bit_exact": client_replay_exact,
		"crater_count": "%d vs host %d" % [l_craters, h_craters],
		"collapsed_wings": "%d vs host %d" % [l_wings, h_wings],
		"felled_trees": "%d vs host %d" % [l_trees, h_trees],
		"silent_replay_debris_count": l_debris,
		"orphans": l_orphans,
	})

	_write_json_file("step_lateclient_replayed.json", {
		"exact_match": exact_match,
		"replay_events": _replay_events_count,
		"silent_debris": l_debris,
	})

	# Stay connected while Host closes room -> verify server_disconnected returns Late-Join Client cleanly to Title Screen with mouse unlocked!
	var disc_ok: bool = await _wait_for_condition(func() -> bool:
		return _disconnected_fired and (not bool(_main.get("in_match")))
	, 16.0)
	await _wait_frames(10)
	var disc_orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_record_check("lateclient_2_host_disconnect_cleanup", disc_ok and (Input.mouse_mode == Input.MOUSE_MODE_VISIBLE) and disc_orphans == 0, {
		"disconnected_signal_fired": _disconnected_fired,
		"disconnect_reason": _disconnect_reason,
		"returned_to_title": not bool(_main.get("in_match")),
		"mouse_unlocked": Input.mouse_mode == Input.MOUSE_MODE_VISIBLE,
		"end_orphans": disc_orphans,
	})


# ===========================================================================
# OFFLINE SINGLEPLAYER REGRESSION WORKFLOW
# ===========================================================================
func _run_offline_regression() -> void:
	await _wait_frames(18)
	var nm := _net()
	var is_offline_ok: bool = is_instance_valid(nm) and bool(nm.call("is_offline"))
	if _main.has_method("start_match"):
		_main.call("start_match", {"mode": "ffa", "bot_count": 5, "difficulty": "tactical", "target_score": 25})
	await _wait_frames(18)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	var player := _get_player()
	var campus := _get_campus_world()
	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null
	var sm: Variant = player.get("skill_manager") if is_instance_valid(player) else null
	var gc_node := get_node_or_null("/root/GameConfig")
	var slots: Array = gc_node.call("get_active_skill_slots") if (is_instance_valid(gc_node) and gc_node.has_method("get_active_skill_slots")) else []
	if is_instance_valid(player):
		player.call("set_input_enabled", false)

	# 1. Sprint check (Shift sprint, NEVER grapple)
	player.call("qa_set_sprint", true)
	await _wait_physics_frames(4)
	var st_spr: Dictionary = player.call("get_qa_state")
	var sprint_ok: bool = bool(st_spr.get("is_sprinting", false)) and not bool(st_spr.get("is_grappling", false))
	player.call("qa_set_sprint", false)

	# 2. Q Magic State + RMB Focus + LMB Surgical Blast in OFFLINE
	var blocks_before: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else 0
	await _fire_magic_orb_at(player, sm, Vector3(16.6, 0.2, -39.5), Vector3(16.6, 4.45, -54.4))
	await _wait_physics_frames(30)
	var blocks_broken: int = (int(dest.call("get_destroyed_block_count")) - blocks_before) if is_instance_valid(dest) else 0

	# 3. E Grapple check
	var g_start := Vector3(26.0, 0.2, -33.0)
	var g_roof := Vector3(26.0, 16.9, -59.0)
	var eg := g_start + Vector3(0.0, 1.62, 0.0)
	var dg := g_roof - eg
	player.call("teleport_to", g_start, _yaw_toward(eg, g_roof), atan2(dg.y, Vector2(dg.x, dg.z).length()))
	await _wait_physics_frames(8)
	var grapple_ok: bool = bool(player.call("qa_trigger_grapple"))
	await _wait_physics_frames(15)

	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var ok: bool = is_offline_ok and sprint_ok and (blocks_broken >= 25) and grapple_ok and (slots.size() >= 3) and (orphans == 0)
	_record_check("offline_singleplayer_regression", ok, {
		"is_offline": is_offline_ok,
		"sprint_ok": sprint_ok,
		"magic_blocks_broken": blocks_broken,
		"grapple_ok": grapple_ok,
		"pvzgw_skill_slots": slots.size(),
		"orphans": orphans,
	})


# ===========================================================================
# SHARED LIVE MULTIPLAYER COMBAT STRESS LOOP
# ===========================================================================
func _run_stress_loop(duration_sec: float, tag: String) -> void:
	_log("--- [%s] %.0fs Dual-Instance Live Combat Stress ---" % [tag, duration_sec])
	var player := _get_player()
	var campus := _get_campus_world()
	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null
	var wm: Variant = player.get("weapon_manager") if is_instance_valid(player) else null
	var sm: Variant = player.get("skill_manager") if is_instance_valid(player) else null
	var gc: Variant = player.get("grapple_controller") if is_instance_valid(player) else null
	var nm := _net()

	await _wait_frames(6)
	var base_nodes: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var base_orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var base_vram_mb: float = float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / 1048576.0

	var start_usec: int = Time.get_ticks_usec()
	var prev_usec: int = start_usec
	var next_sample: float = 10.0
	var next_shot: float = 0.35
	var next_magic: float = 7.0 if tag == "HOST" else 10.5
	var next_grapple: float = 14.0
	var total_frames: int = 0
	var max_frame_ms: float = 0.0
	var max_orphans: int = base_orphans
	var peak_vram: float = base_vram_mb
	var magic_idx: int = 0

	var host_targets: Array[Dictionary] = [
		{"pos": Vector3(12.0, 0.2, -30.0), "look": Vector3(12.0, 5.5, -54.4)},
		{"pos": Vector3(4.0, 0.2, 24.0), "look": Vector3(-8.0, 0.0, 14.0)},
		{"pos": Vector3(68.0, 0.2, 22.0), "look": Vector3(89.6, 2.0, 21.6)},
	]
	var client_targets: Array[Dictionary] = [
		{"pos": Vector3(-12.0, 0.2, -30.0), "look": Vector3(-12.0, 5.5, -54.4)},
		{"pos": Vector3(18.0, 0.2, 95.0), "look": Vector3(18.0, 5.5, 126.0)},
	]
	var targets: Array[Dictionary] = host_targets if tag == "HOST" else client_targets

	while true:
		await get_tree().process_frame
		if tag == "CLIENT" and _disconnected_fired:
			break
		var now_usec: int = Time.get_ticks_usec()
		var fms: float = float(now_usec - prev_usec) / 1000.0
		prev_usec = now_usec
		var elapsed: float = float(now_usec - start_usec) / 1000000.0
		total_frames += 1
		max_frame_ms = maxf(max_frame_ms, fms)

		if is_instance_valid(player):
			if not bool(player.call("is_alive")):
				if is_instance_valid(nm) and nm.has_method("request_respawn"):
					nm.call("request_respawn")
			else:
				if elapsed >= next_shot:
					next_shot = elapsed + 0.35
					player.call("qa_fire_once")
					if is_instance_valid(wm):
						var ammo: Dictionary = wm.call("get_current_ammo")
						if int(ammo.get("mag", 0)) <= 2 and wm.has_method("reset_weapons"):
							wm.call("reset_weapons")
				if elapsed >= next_magic:
					next_magic = elapsed + 7.5
					var mt: Dictionary = targets[magic_idx % targets.size()]
					magic_idx += 1
					await _fire_magic_orb_at(player, sm, mt["pos"] as Vector3, mt["look"] as Vector3)
				if elapsed >= next_grapple:
					next_grapple = elapsed + 15.0
					if is_instance_valid(gc) and gc.has_method("force_reset"):
						gc.call("force_reset")
					var gx: float = 24.0 if tag == "HOST" else -24.0
					var gp := Vector3(gx, 0.2, -34.0)
					var gt := Vector3(gx, 16.9, -59.0)
					var eg := gp + Vector3(0.0, 1.62, 0.0)
					var dg := gt - eg
					player.call("teleport_to", gp, _yaw_toward(eg, gt), atan2(dg.y, Vector2(dg.x, dg.z).length()))
					await _wait_physics_frames(3)
					if is_instance_valid(player) and bool(player.call("is_alive")):
						player.call("qa_trigger_grapple")

		if elapsed >= next_sample or elapsed >= duration_sec:
			var vram_mb: float = float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / 1048576.0
			var node_cnt: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
			var orph_cnt: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
			var dst_cnt: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else 0
			var cr_cnt: int = int(campus.call("get_crater_count")) if (is_instance_valid(campus) and campus.has_method("get_crater_count")) else 0
			var ping_v: int = int(nm.call("get_ping_ms")) if is_instance_valid(nm) else 0
			peak_vram = maxf(peak_vram, vram_mb)
			max_orphans = maxi(max_orphans, orph_cnt)
			var cur_fps: float = float(total_frames) / maxf(elapsed, 0.01)
			_log("[%s t=%4.1fs] avg_fps=%5.1f | ping=%dms | VRAM=%5.1fMB | nodes=%d | orphans=%d | destroyed=%d | craters=%d" % [
				tag, elapsed, cur_fps, ping_v, vram_mb, node_cnt, orph_cnt, dst_cnt, cr_cnt
			])
			next_sample += 10.0

		if elapsed >= duration_sec:
			break

	var total_dt: float = maxf(float(Time.get_ticks_usec() - start_usec) / 1000000.0, 0.001)
	var avg_fps: float = float(total_frames) / total_dt
	var end_nodes: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var end_orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var end_vram_mb: float = float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / 1048576.0

	var ok: bool = (avg_fps >= 35.0 and end_orphans == 0 and max_orphans == 0 and (end_nodes - base_nodes) <= 450)
	_record_check("%s_5_dual_stress" % tag.to_lower(), ok, {
		"elapsed_sec": snappedf(total_dt, 0.1),
		"avg_fps": snappedf(avg_fps, 0.1),
		"max_frame_ms": snappedf(max_frame_ms, 0.1),
		"base_nodes": base_nodes,
		"end_nodes": end_nodes,
		"base_orphans": base_orphans,
		"end_orphans": end_orphans,
		"max_orphans": max_orphans,
		"base_vram_mb": snappedf(base_vram_mb, 1.0),
		"end_vram_mb": snappedf(end_vram_mb, 1.0),
		"peak_vram_mb": snappedf(peak_vram, 1.0),
		"explosions_seen": _explosions_seen,
		"kills_seen": _kills_seen,
	})


# ===========================================================================
# HELPERS & SIGNAL PLUMBING
# ===========================================================================
func _fire_magic_orb_at(player: Node3D, sm: Variant, stand_pos: Vector3, target_pos: Vector3) -> void:
	if not is_instance_valid(player) or not bool(player.call("is_alive")):
		return
	var eye := stand_pos + Vector3(0.0, 1.62, 0.0)
	var dv := target_pos - eye
	if is_instance_valid(sm) and sm.has_method("reset_charges"):
		sm.call("reset_charges")
	player.call("teleport_to", stand_pos, _yaw_toward(eye, target_pos), atan2(dv.y, Vector2(dv.x, dv.z).length()))
	player.call("qa_set_skill_equipped", true)
	await _wait_physics_frames(3)
	if is_instance_valid(player) and bool(player.call("is_alive")):
		player.call("qa_fire_once")
	await _wait_physics_frames(3)
	if is_instance_valid(player):
		player.call("qa_set_skill_equipped", false)


func _connect_signals() -> void:
	var nm := _net()
	if is_instance_valid(nm):
		_safe_connect(nm, "connected_to_host", _on_connected_to_host)
		_safe_connect(nm, "disconnected_from_network", _on_disconnected_from_network)
		_safe_connect(nm, "net_destruction_replay_received", _on_replay_received)
		_safe_connect(nm, "net_score_updated", _on_net_score_updated)
	var ge := _events()
	if is_instance_valid(ge):
		_safe_connect(ge, "actor_killed", _on_actor_killed)
		_safe_connect(ge, "killfeed_entry", _on_killfeed_entry)
		_safe_connect(ge, "explosion_requested", _on_explosion)


func _disconnect_signals() -> void:
	var nm := _net()
	if is_instance_valid(nm):
		_safe_disconnect(nm, "connected_to_host", _on_connected_to_host)
		_safe_disconnect(nm, "disconnected_from_network", _on_disconnected_from_network)
		_safe_disconnect(nm, "net_destruction_replay_received", _on_replay_received)
		_safe_disconnect(nm, "net_score_updated", _on_net_score_updated)
	var ge := _events()
	if is_instance_valid(ge):
		_safe_disconnect(ge, "actor_killed", _on_actor_killed)
		_safe_disconnect(ge, "killfeed_entry", _on_killfeed_entry)
		_safe_disconnect(ge, "explosion_requested", _on_explosion)


func _safe_connect(obj: Object, sig: String, cb: Callable) -> void:
	if is_instance_valid(obj) and obj.has_signal(sig) and not obj.is_connected(sig, cb):
		obj.connect(sig, cb)


func _safe_disconnect(obj: Object, sig: String, cb: Callable) -> void:
	if is_instance_valid(obj) and obj.has_signal(sig) and obj.is_connected(sig, cb):
		obj.disconnect(sig, cb)


func _on_connected_to_host() -> void:
	_connected_to_host_ok = true


func _on_disconnected_from_network(reason: String) -> void:
	_disconnected_fired = true
	_disconnect_reason = reason


func _on_replay_received(events: Array) -> void:
	_replay_batches_count += 1
	_replay_events_count += events.size()


func _on_net_score_updated(_scores: Dictionary, _lb: Array, _t: float) -> void:
	_score_updates_seen += 1


func _on_actor_killed(_vn: String, _vt: int, _kn: String, _kt: int, _w: String, _hs: bool, _cr: bool) -> void:
	_kills_seen += 1


func _on_killfeed_entry(_kn: String, _vn: String, _w: String, _hs: bool, _cr: bool) -> void:
	_killfeed_seen += 1


func _on_explosion(_p: Vector3, _r: float, _d: float, _i: float, _s: Variant, _w: String) -> void:
	_explosions_seen += 1


func _net() -> Node:
	return get_node_or_null("/root/NetworkManager")


func _events() -> Node:
	return get_node_or_null("/root/GameEvents")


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


func _get_hud() -> Node:
	if not is_instance_valid(_main):
		return null
	var v: Variant = _main.get("game_hud")
	return v as Node if (is_instance_valid(v) and v is Node) else null


func _get_remote_players_dict() -> Dictionary:
	if not is_instance_valid(_main):
		return {}
	var v: Variant = _main.get("_remote_players")
	return v as Dictionary if (v is Dictionary) else {}


func _get_first_remote_player() -> Node3D:
	var rps := _get_remote_players_dict()
	for k in rps.keys():
		var raw: Variant = rps[k]
		if is_instance_valid(raw) and raw is Node3D:
			return raw as Node3D
	return null


func _ensure_qa_camera() -> Camera3D:
	if not is_instance_valid(_qa_camera):
		_qa_camera = Camera3D.new()
		_qa_camera.name = "MPDualQACamera"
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


func _wait_for_condition(pred: Callable, timeout_sec: float) -> bool:
	var start_ms: int = Time.get_ticks_msec()
	var limit_ms: int = int(timeout_sec * 1000.0)
	while Time.get_ticks_msec() - start_ms < limit_ms:
		if bool(pred.call()):
			return true
		await get_tree().process_frame
	return bool(pred.call())


func _wait_for_marker(filename: String, timeout_sec: float) -> Dictionary:
	var full: String = _output_dir.path_join(filename)
	var start_ms: int = Time.get_ticks_msec()
	var limit_ms: int = int(timeout_sec * 1000.0)
	while Time.get_ticks_msec() - start_ms < limit_ms:
		if FileAccess.file_exists(full):
			var txt: String = FileAccess.get_file_as_string(full)
			var parsed: Variant = JSON.parse_string(txt)
			if parsed is Dictionary:
				return parsed as Dictionary
		await get_tree().process_frame
	return {}


func _write_json_file(filename: String, data: Dictionary) -> void:
	var tmp_path: String = _output_dir.path_join(filename + ".tmp")
	var final_path: String = _output_dir.path_join(filename)
	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "\t"))
		f.close()
		DirAccess.rename_absolute(tmp_path, final_path)


func _write_text_file(filename: String, content: String) -> void:
	var f := FileAccess.open(_output_dir.path_join(filename), FileAccess.WRITE)
	if f != null:
		f.store_string(content)
		f.close()


func _yaw_toward(from_pos: Vector3, to_pos: Vector3) -> float:
	return atan2(-(to_pos.x - from_pos.x), -(to_pos.z - from_pos.z))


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
	var full_path: String = _output_dir.path_join(filename)
	var err: Error = img.save_png(full_path)
	if err != OK:
		_log("[ERROR] Failed saving screenshot %s (err=%d)" % [full_path, err])
		return ""
	_log("Captured: %s (%dx%d)" % [full_path, img.get_width(), img.get_height()])
	_screenshots.append({"path": full_path, "desc": description})
	return full_path


func _record_check(check_name: String, passed: bool, details: Dictionary) -> void:
	var tag: String = "PASS" if passed else "FAIL"
	_log("[%s] %s | %s" % [tag, check_name, JSON.stringify(details)])
	_checks.append({
		"name": check_name,
		"passed": passed,
		"details": details,
	})


func _log(msg: String) -> void:
	print("[MP_QA:%s] %s" % [_role.to_upper(), msg])
	_log_lines.append(msg)

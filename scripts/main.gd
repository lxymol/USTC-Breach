extends Node3D
## Master Game Integration & Match Loop Orchestrator for USTC Campus Combat (Godot 4.8 Forward+ / Jolt)
## Supports BOTH 100%-identical OFFLINE singleplayer AND Listen-Server Multiplayer (Host / Client via ENet).
## Mounts AtmosphereController, CampusWorld, VFXManager, AudioManager, PlayerController, BotManager,
## RemotePlayers, and GameHUD. Handles CLI dual-window self-test flags and automated QA driver hooks.

const AtmosphereControllerScript := preload("res://scripts/effects/atmosphere_controller.gd")
const CampusWorldScript := preload("res://scripts/world/campus_world.gd")
const VFXManagerScript := preload("res://scripts/effects/vfx_manager.gd")
const AudioManagerScript := preload("res://scripts/effects/audio_manager.gd")
const BotManagerScript := preload("res://scripts/ai/bot_manager.gd")
const GameHUDScript := preload("res://scripts/ui/game_hud.gd")
const PlayerControllerScript := preload("res://scripts/player/player_controller.gd")
const RemotePlayerScript := preload("res://scripts/player/remote_player.gd")
const PlayerScene := preload("res://scenes/player/player.tscn")
const StraightBombScript := preload("res://scripts/player/straight_bomb_projectile.gd")
const _GameConfig := preload("res://scripts/core/game_config.gd")
const _PlayerProfileScript := preload("res://scripts/core/player_profile.gd")

# Public Subsystem References (accessible by qa_runner.gd and debugging tools)
var atmosphere: AtmosphereControllerScript = null
var campus_world: CampusWorldScript = null
var vfx_manager: VFXManagerScript = null
var audio_manager: AudioManagerScript = null
var player: PlayerControllerScript = null
var bot_manager: BotManagerScript = null
var game_hud: GameHUDScript = null
var updater_manager: Node = null
var menu_camera: Camera3D = null

# Match State
var in_match: bool = false
var is_match_paused: bool = false
var match_ended_flag: bool = false
var current_settings: Dictionary = {}
var match_time_remaining: float = 480.0

var player_kills: int = 0
var player_deaths: int = 0
var player_crush_kills: int = 0
var team_scores: Dictionary = {0: 0, 1: 0, "blue": 0, "red": 0, "player": 0}

# Multiplayer Orchestration State (untyped Dict values for Release-safe is_instance_valid checks!)
var _remote_players_root: Node3D = null
var _remote_players: Dictionary = {} # peer_id: int -> RemotePlayer
var _bot_sync_accum: float = 0.0
var _score_sync_accum: float = 0.0
var _health_sync_accum: float = 0.0
var _peer_last_damage_elapsed: Dictionary = {} # peer_id: int -> float
var _peer_last_synced_hp: Dictionary = {}      # peer_id: int -> float
var _host_last_synced_hp: float = 100.0
var _cli_opts: Dictionary = {}
var _auto_started_mp: bool = false
var _mp_orb_seq: int = 1
# 3-Stage Symmetric EOS Handshake Resilience (works on BOTH fresh installs & delta-patched installs!)
var _eos_join_target_code: String = ""
var _eos_join_stall_elapsed: float = 0.0
var _eos_join_retry_count: int = 0
var _eos_retry_wait_sec: float = 0.0
var _eos_retry_code: String = ""
var _eos_retry_nick: String = ""
var _eos_retry_use_allow_relays: bool = false
var _eos_client_needs_policy_restore: bool = false
var _eos_host_bound_peer_id: int = 0
var _eos_host_established_puids: Dictionary = {} # puid -> true
var _eos_host_unestablished_fails: Dictionary = {} # puid -> int
var _eos_stage1_sec: float = EOS_STAGE1_TIMEOUT_SEC
var _eos_stage2_sec: float = EOS_STAGE2_TIMEOUT_SEC
var _eos_stage3_sec: float = EOS_STAGE3_TIMEOUT_SEC
var _eos_settle_sec: float = EOS_RETRY_COOLDOWN_SEC
var _eos_host_allow_hold_sec: float = EOS_HOST_ALLOW_HOLD_SEC
var _eos_host_allow_relays_hold_remaining: float = 0.0
var _wave3_net_patched: bool = false

const EOS_STAGE1_TIMEOUT_SEC: float = 8.0
const EOS_STAGE2_TIMEOUT_SEC: float = 8.0
const EOS_STAGE3_TIMEOUT_SEC: float = 28.0
const EOS_RETRY_STALL_SEC: float = 8.0
const EOS_RETRY_COOLDOWN_SEC: float = 0.70
const EOS_HOST_ALLOW_HOLD_SEC: float = 12.0
const EOS_MAX_AUTO_RETRIES: int = 2

var _has_started_once: bool = false
var _player_dead: bool = false
var _death_elapsed: float = 0.0
var _player_respawn_timer: float = -1.0
var _last_killer_name: String = ""
var _last_kill_source: String = ""
var _menu_orbit_time: float = 0.0
var _scoreboard_refresh_accum: float = 0.0
var _qa_mode: bool = false

const INSTANT_RESPAWN_GRACE_SEC: float = 0.25
const BOT_SYNC_INTERVAL: float = 0.05   # 20Hz Host -> Client bot snapshot sync
const SCORE_SYNC_INTERVAL: float = 1.0  # 1Hz Host -> Client clock & scoreboard sync
const HEALTH_REGEN_DELAY: float = 5.0
const HEALTH_REGEN_RATE: float = 12.0
const HEALTH_SYNC_INTERVAL: float = 0.10 # ~10Hz Host -> Client regen health sync

var _health_regen_delay: float = HEALTH_REGEN_DELAY
var _health_regen_rate: float = HEALTH_REGEN_RATE


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_parse_cli_flags()
	_apply_window_cli_flags()

	menu_camera = get_node_or_null("MenuCamera") as Camera3D
	if menu_camera == null:
		menu_camera = Camera3D.new()
		menu_camera.name = "MenuCamera"
		menu_camera.fov = 62.0
		menu_camera.far = 1100.0
		add_child(menu_camera)

	_apply_wave3_runtime_net_patches()
	_bind_eos_force_relay_guard()
	_mount_subsystems()
	_connect_signals()
	_enter_title_menu_state(false)
	_apply_post_mount_cli_flags()

	print("[Campus Fight] Ready | Godot %s | Fine Blocks: %d | Wings: %d | Trees: %d" % [
		Engine.get_version_info().get("string", "4.8"),
		campus_world.destruction_system.get_total_block_count() if is_instance_valid(campus_world) and is_instance_valid(campus_world.destruction_system) else 0,
		campus_world.destruction_system.get_wing_ids().size() if is_instance_valid(campus_world) and is_instance_valid(campus_world.destruction_system) and campus_world.destruction_system.has_method("get_wing_ids") else 0,
		campus_world.get_world_stats().get("total_trees", 0) if is_instance_valid(campus_world) else 0,
	])

	_check_and_launch_qa_driver()


func _exit_tree() -> void:
	_unbind_eos_force_relay_guard()
	_on_eos_transport_tree_exiting()
	_disconnect_signals()
	_clear_remote_players()


func _resolve_dynamic_product_version() -> String:
	const VER_PATH := "res://version.json"
	if FileAccess.file_exists(VER_PATH):
		var raw := FileAccess.get_file_as_string(VER_PATH)
		while raw.length() > 0 and raw.unicode_at(0) == 0xFEFF:
			raw = raw.substr(1)
		var parsed: Variant = JSON.parse_string(raw)
		if parsed is Dictionary:
			var v := str((parsed as Dictionary).get("version", "")).strip_edges()
			if v != "":
				return v
	return "4.5.3"


func _load_network_config_dict() -> Dictionary:
	const NET_CFG_PATH := "res://data/network_config.json"
	if FileAccess.file_exists(NET_CFG_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(NET_CFG_PATH))
		if parsed is Dictionary:
			return (parsed as Dictionary).duplicate(true)
	return {}


func get_eos_resilience_config() -> Dictionary:
	return {
		"stage1_sec": _eos_stage1_sec,
		"stage2_sec": _eos_stage2_sec,
		"stage3_sec": _eos_stage3_sec,
		"settle_sec": _eos_settle_sec,
		"max_retries": EOS_MAX_AUTO_RETRIES,
		"host_allow_hold_sec": _eos_host_allow_hold_sec,
		"host_allow_hold_remaining": _eos_host_allow_relays_hold_remaining,
		"product_version": _resolve_dynamic_product_version(),
	}


func _log_eos_diag(line: String) -> void:
	var nm := _net()
	if is_instance_valid(nm):
		var et: Variant = nm.get("_eos_transport")
		if is_instance_valid(et) and et is Object:
			var et_obj := et as Object
			if et_obj.has_method("append_diag_log"):
				et_obj.call("append_diag_log", line)
				return
			if et_obj.has_method("_log_diag"):
				et_obj.call("_log_diag", line)
				return
	var stamp := Time.get_datetime_string_from_system()
	var prev := FileAccess.get_file_as_string("user://network_diag.log") if FileAccess.file_exists("user://network_diag.log") else ""
	var f := FileAccess.open("user://network_diag.log", FileAccess.WRITE)
	if f != null:
		f.store_string(prev + "[%s] %s\n" % [stamp, line])
		f.close()


func _apply_wave3_runtime_net_patches() -> void:
	var net_cfg: Dictionary = _load_network_config_dict()
	var prod_ver: String = _resolve_dynamic_product_version()
	_eos_stage1_sec = clampf(float(net_cfg.get("eos_stage1_sec", EOS_STAGE1_TIMEOUT_SEC)), 2.0, 20.0)
	_eos_stage2_sec = clampf(float(net_cfg.get("eos_stage2_sec", EOS_STAGE2_TIMEOUT_SEC)), 2.0, 20.0)
	_eos_stage3_sec = clampf(float(net_cfg.get("eos_stage3_sec", EOS_STAGE3_TIMEOUT_SEC)), 10.0, 60.0)
	_eos_settle_sec = clampf(float(net_cfg.get("eos_settle_sec", EOS_RETRY_COOLDOWN_SEC)), 0.2, 5.0)
	_eos_host_allow_hold_sec = clampf(float(net_cfg.get("eos_host_allow_hold_sec", EOS_HOST_ALLOW_HOLD_SEC)), 4.0, 45.0)

	var nm := _net()
	if not is_instance_valid(nm):
		return
	if int(nm.get("role")) != 0:
		return

	if nm.has_method("reload_patchable_modules"):
		nm.call("reload_patchable_modules")

	var et: Variant = nm.get_node_or_null("EosTransport")
	if not is_instance_valid(et):
		et = nm.get("_eos_transport")
	var sig: Variant = nm.get_node_or_null("ZeroCostSignaling")
	if not is_instance_valid(sig):
		sig = nm.get("_signaling")
	var nat: Variant = nm.get_node_or_null("NatTraversal")
	if not is_instance_valid(nat):
		nat = nm.get("_nat_traversal")

	# Keep NetworkManager's preloaded child instances intact (no runtime script replacement):
	# NetworkManager holds statically-typed preloaded script fields (_eos_transport, _signaling, _nat_traversal)
	# and swapping .gdc script instances at runtime triggers 0xC0000005 in exported delta builds.
	if is_instance_valid(et) and et is Object:
		var et_obj := et as Object
		_safe_connect(et_obj, "tree_exiting", _on_eos_transport_tree_exiting)
		if et_obj.has_method("apply_wave3_config"):
			if et_obj.has_method("set_product_version_override"):
				et_obj.call("set_product_version_override", prod_ver)
			net_cfg["product_version"] = prod_ver
			et_obj.call("apply_wave3_config", net_cfg)
			if et_obj.has_method("reload_credentials"):
				et_obj.call("reload_credentials")
		else:
			if et_obj.has_method("reload_credentials"):
				et_obj.call("reload_credentials")
			var raw_creds: Variant = et_obj.get("_cached_creds")
			if raw_creds is Dictionary:
				(raw_creds as Dictionary)["product_version"] = prod_ver

	if is_instance_valid(sig) and sig is Object:
		var sig_obj := sig as Object
		if sig_obj.has_method("apply_wave3_config"):
			sig_obj.call("apply_wave3_config", net_cfg)

	if is_instance_valid(nat) and nat is Object:
		var nat_obj := nat as Object
		if nat_obj.has_method("apply_wave3_config"):
			nat_obj.call("apply_wave3_config", net_cfg)

	_wave3_net_patched = true


func _on_eos_transport_tree_exiting() -> void:
	if not Engine.has_singleton("IEOS"):
		return
	if Engine.has_singleton("EOSGPacketPeerMediator"):
		var med: Variant = Engine.get_singleton("EOSGPacketPeerMediator")
		if is_instance_valid(med) and med is Object:
			var cb := Callable(med as Object, "_on_connect_login_status_changed")
			if IEOS.is_connected("connect_interface_login_status_changed", cb):
				IEOS.disconnect("connect_interface_login_status_changed", cb)
	if ClassDB.class_exists("EOSGMultiplayerPeer") and EOS.Platform.PlatformInterface.is_created():
		var nids: Dictionary = EOS.Platform.PlatformInterface.get_notification_ids()
		if nids.has("connect_interface_login_status_changed"):
			IEOS.connect_interface_remove_notify_login_status_changed(int(nids["connect_interface_login_status_changed"]))
		if nids.has("connect_interface_auth_expiration"):
			IEOS.connect_interface_remove_notify_auth_expiration(int(nids["connect_interface_auth_expiration"]))


func _bind_eos_force_relay_guard() -> void:
	# Ensures BOTH fresh v4.5.3 installs AND delta-patched v4.4.2-v4.5.2 installs
	# (where NetworkManager autoload preloaded an earlier EosTransport script)
	# symmetrically enforce EOS.P2P.RelayControl.ForceRelays BEFORE any EOS peer connects,
	# AND automatically recover from stalled TURN allocations or campus TURN blocks!
	_enforce_eos_relay_control(true)
	var nm := _net()
	if not is_instance_valid(nm):
		return
	_safe_connect(nm, "connected_to_host", _on_eos_resilience_connected)
	_safe_connect(nm, "connection_failed", _on_eos_resilience_failed)
	var et: Variant = nm.get("_eos_transport")
	if is_instance_valid(et) and et is Object:
		var et_obj := et as Object
		_safe_connect(et_obj, "eos_logged_in", _on_eos_logged_in_enforce_relay)
		_safe_connect(et_obj, "eos_status_changed", _on_eos_status_enforce_relay)


func _unbind_eos_force_relay_guard() -> void:
	_unbind_eos_host_peer_signals()
	var nm := _net()
	if not is_instance_valid(nm):
		return
	_safe_disconnect(nm, "connected_to_host", _on_eos_resilience_connected)
	_safe_disconnect(nm, "connection_failed", _on_eos_resilience_failed)
	var et: Variant = nm.get("_eos_transport")
	if is_instance_valid(et) and et is Object:
		var et_obj := et as Object
		_safe_disconnect(et_obj, "eos_logged_in", _on_eos_logged_in_enforce_relay)
		_safe_disconnect(et_obj, "eos_status_changed", _on_eos_status_enforce_relay)
		_safe_disconnect(et_obj, "tree_exiting", _on_eos_transport_tree_exiting)


func _on_eos_logged_in_enforce_relay(_puid: String) -> void:
	_enforce_eos_relay_control(not _eos_retry_use_allow_relays)


func _on_eos_status_enforce_relay(st: String, _detail: String) -> void:
	if st == "ready":
		_enforce_eos_relay_control(not _eos_retry_use_allow_relays)


func _enforce_eos_relay_control(force_relays: bool) -> void:
	if not Engine.has_singleton("IEOS"):
		return
	var target_rc: int = int(EOS.P2P.RelayControl.ForceRelays) if force_relays else int(EOS.P2P.RelayControl.AllowRelays)
	var nm := _net()
	if is_instance_valid(nm):
		var et: Variant = nm.get("_eos_transport")
		if is_instance_valid(et) and et is Object and (et as Object).has_method("set_relay_policy"):
			(et as Object).call("set_relay_policy", target_rc)
			return
	if not EOS.Platform.PlatformInterface.is_created():
		return
	var rc_opts := EOS.P2P.SetRelayControlOptions.new()
	rc_opts.relay_control = target_rc
	EOS.P2P.P2PInterface.set_relay_control(rc_opts)


func _reset_eos_client_resilience_state(restore_force_relays: bool = true) -> void:
	_eos_join_target_code = ""
	_eos_join_stall_elapsed = 0.0
	_eos_join_retry_count = 0
	_eos_retry_wait_sec = 0.0
	_eos_retry_code = ""
	_eos_retry_nick = ""
	_eos_retry_use_allow_relays = false
	_eos_client_needs_policy_restore = false
	if restore_force_relays:
		_enforce_eos_relay_control(true)


func _on_eos_resilience_connected() -> void:
	_eos_join_target_code = ""
	_eos_join_stall_elapsed = 0.0
	_eos_join_retry_count = 0
	_eos_retry_wait_sec = 0.0
	_eos_retry_code = ""
	_eos_retry_nick = ""
	if _eos_retry_use_allow_relays:
		_eos_client_needs_policy_restore = true
	_eos_retry_use_allow_relays = false


func _on_eos_resilience_failed(_reason: String) -> void:
	_reset_eos_client_resilience_state(true)


func _bind_eos_host_peer_signals(ep_obj: Object) -> void:
	_unbind_eos_host_peer_signals()
	_eos_host_bound_peer_id = ep_obj.get_instance_id()
	_eos_host_established_puids.clear()
	_eos_host_unestablished_fails.clear()
	_safe_connect(ep_obj, "peer_connection_established", _on_eos_host_peer_established)
	_safe_connect(ep_obj, "peer_connection_closed", _on_eos_host_peer_closed)


func _unbind_eos_host_peer_signals() -> void:
	if _eos_host_bound_peer_id != 0:
		var prev: Variant = instance_from_id(_eos_host_bound_peer_id)
		if is_instance_valid(prev) and prev is Object:
			var prev_obj := prev as Object
			_safe_disconnect(prev_obj, "peer_connection_established", _on_eos_host_peer_established)
			_safe_disconnect(prev_obj, "peer_connection_closed", _on_eos_host_peer_closed)
	_eos_host_bound_peer_id = 0
	_eos_host_established_puids.clear()
	_eos_host_unestablished_fails.clear()
	_eos_host_allow_relays_hold_remaining = 0.0


func _on_eos_host_peer_established(data: Variant) -> void:
	var ruid := ""
	if data is Dictionary:
		ruid = str((data as Dictionary).get("remote_user_id", "")).strip_edges()
		if ruid != "":
			_eos_host_established_puids[ruid] = true
			_eos_host_unestablished_fails.erase(ruid)
	# Hold AllowRelays throughout the 12s hysteresis window so staggered multi-client Attempt 3 peers aren't sabotaged!
	if _eos_host_allow_relays_hold_remaining > 0.0:
		_log_eos_diag("Host peer established (%s...) during AllowRelays hysteresis (%.1fs remaining); keeping AllowRelays" % [
			ruid.left(10), _eos_host_allow_relays_hold_remaining
		])
		return
	_enforce_eos_relay_control(true)
	_log_eos_diag("Host peer established (%s...) -> relay policy=ForceRelays" % ruid.left(10))


func _on_eos_host_peer_closed(data: Variant) -> void:
	if not (data is Dictionary):
		return
	var ruid := str((data as Dictionary).get("remote_user_id", "")).strip_edges()
	if ruid == "":
		return
	if _eos_host_established_puids.has(ruid):
		_eos_host_established_puids.erase(ruid)
		return
	# Peer disconnected BEFORE establishing (stalled ForceRelays TURN allocation):
	# After 2 failed attempts from this peer, symmetrically switch Host to AllowRelays
	# and hold for the configured hysteresis window!
	var fail_cnt: int = int(_eos_host_unestablished_fails.get(ruid, 0)) + 1
	_eos_host_unestablished_fails[ruid] = fail_cnt
	if fail_cnt >= 2:
		_eos_host_allow_relays_hold_remaining = _eos_host_allow_hold_sec
		var msg := "Host peer %s... failed %d ForceRelays handshakes -> escalating Host to AllowRelays (hold=%.1fs)" % [
			ruid.left(10), fail_cnt, _eos_host_allow_hold_sec
		]
		print("[Main][EOS] " + msg)
		_log_eos_diag(msg)
		_enforce_eos_relay_control(false)


func _tick_eos_handshake_resilience(delta: float) -> void:
	var nm := _net()
	if not is_instance_valid(nm):
		return

	# 1. Host side: attach peer_connection_established / closed listeners to active EOS Host peer & tick AllowRelays hysteresis
	if bool(nm.call("is_host")) and bool(nm.call("is_eos_mode")):
		var ep: Variant = nm.get("_eos_peer")
		if is_instance_valid(ep) and ep is Object:
			var ep_id := (ep as Object).get_instance_id()
			if ep_id != _eos_host_bound_peer_id:
				_bind_eos_host_peer_signals(ep as Object)
		if _eos_host_allow_relays_hold_remaining > 0.0:
			_eos_host_allow_relays_hold_remaining = maxf(0.0, _eos_host_allow_relays_hold_remaining - delta)
			if _eos_host_allow_relays_hold_remaining <= 0.0:
				_enforce_eos_relay_control(true)
				_log_eos_diag("Host AllowRelays hysteresis window expired -> restored ForceRelays")
	elif _eos_host_bound_peer_id != 0:
		_unbind_eos_host_peer_signals()
		if not _eos_retry_use_allow_relays:
			_enforce_eos_relay_control(true)

	# 2. Client side: execute scheduled cooldown retry cleanly
	if _eos_retry_wait_sec > 0.0:
		if in_match or not bool(nm.call("is_offline")):
			_eos_retry_wait_sec = 0.0
			_eos_retry_code = ""
			return
		_eos_retry_wait_sec -= delta
		if _eos_retry_wait_sec <= 0.0:
			var retry_code := _eos_retry_code
			var retry_nick := _eos_retry_nick
			_eos_retry_code = ""
			if retry_code != "":
				_enforce_eos_relay_control(not _eos_retry_use_allow_relays)
				var policy_name := "AllowRelays" if _eos_retry_use_allow_relays else "ForceRelays"
				var step_label := "正在切换智能直连/中继通道 (3/3)..." if _eos_retry_use_allow_relays else "全球中继握手较慢，正在自动重连 (2/3)..."
				var attempt_num := _eos_join_retry_count + 1
				var budget_sec := _eos_stage3_sec if _eos_retry_use_allow_relays else _eos_stage2_sec
				var retry_msg := "Client Attempt %d/%d | policy=%s | budget=%.1fs" % [
					attempt_num,
					EOS_MAX_AUTO_RETRIES + 1,
					policy_name,
					budget_sec,
				]
				print("[Main][EOS] " + retry_msg)
				_log_eos_diag(retry_msg)
				nm.call("join_room", retry_code, 7777, retry_nick)
				if _eos_retry_use_allow_relays:
					nm.set("_connect_timeout_sec", _eos_stage3_sec)
				if nm.has_signal("connection_progress"):
					nm.emit_signal("connection_progress", step_label)
		return

	# 3. Client side: monitor active EOS handshake stall
	if bool(nm.call("is_client")) and bool(nm.call("is_eos_mode")) and bool(nm.get("_connecting_active")):
		var cur_code := str(nm.call("get_room_code"))
		if cur_code != "" and cur_code != _eos_join_target_code:
			_eos_join_target_code = cur_code
			_eos_join_retry_count = 0
			_eos_join_stall_elapsed = 0.0
			_eos_retry_use_allow_relays = false
			_log_eos_diag("Client Attempt 1/%d | policy=ForceRelays | budget=%.1fs" % [EOS_MAX_AUTO_RETRIES + 1, _eos_stage1_sec])
		_eos_join_stall_elapsed += delta
		var stage_budget: float = _eos_stage1_sec if _eos_join_retry_count == 0 else _eos_stage2_sec
		if _eos_join_stall_elapsed >= stage_budget and _eos_join_retry_count < EOS_MAX_AUTO_RETRIES and cur_code != "":
			var finished_stage := _eos_join_retry_count + 1
			_eos_join_stall_elapsed = 0.0
			_eos_join_retry_count += 1
			_eos_retry_use_allow_relays = (_eos_join_retry_count >= EOS_MAX_AUTO_RETRIES)
			_eos_retry_code = cur_code
			_eos_retry_nick = str(nm.get("local_nickname"))
			_eos_retry_wait_sec = _eos_settle_sec
			var next_policy := "AllowRelays" if _eos_retry_use_allow_relays else "ForceRelays"
			_log_eos_diag("Client Stage %d stalled at %.1fs -> scheduling Stage %d (%s) after %.2fs settle" % [
				finished_stage, stage_budget, _eos_join_retry_count + 1, next_policy, _eos_settle_sec
			])
			var prep_msg := "正在切换智能直连/中继通道 (3/3)..." if _eos_retry_use_allow_relays else "全球中继握手较慢，正在自动重连 (2/3)..."
			if nm.has_signal("connection_progress"):
				nm.emit_signal("connection_progress", prep_msg)
			# Tear down stalled PeerConnection silently so Host immediately cleans up SessionGuid!
			nm.call("leave_room", false, "eos_auto_retry")
	else:
		_eos_join_stall_elapsed = 0.0
		if bool(nm.call("is_offline")) and _eos_retry_wait_sec <= 0.0:
			var had_stale: bool = (_eos_join_target_code != "" or _eos_join_retry_count > 0 or _eos_retry_use_allow_relays or _eos_client_needs_policy_restore)
			if had_stale:
				_reset_eos_client_resilience_state(true)


func _net() -> Node:
	return get_node_or_null("/root/NetworkManager")


func _get_profile() -> Node:
	return get_node_or_null("/root/PlayerProfile")


func _resolve_local_nickname() -> String:
	var prof := _get_profile()
	if prof != null and prof.has_method("get_nickname"):
		return str(prof.call("get_nickname"))
	var cli_nick := str(_cli_opts.get("nick", "")).strip_edges()
	if cli_nick != "":
		return _PlayerProfileScript.sanitize_nickname(cli_nick)
	var nm := _net()
	if nm != null:
		var ln := str(nm.get("local_nickname")).strip_edges()
		if ln != "":
			return _PlayerProfileScript.sanitize_nickname(ln)
	return _PlayerProfileScript.DEFAULT_NICKNAME


func _update_window_title_for_nick(nick_override: String = "") -> void:
	if DisplayServer.get_name() == "headless":
		return
	var active_nick := nick_override if nick_override != "" else _resolve_local_nickname()
	DisplayServer.window_set_title("Campus Fight — %s" % active_nick)


func _is_mp() -> bool:
	var nm := _net()
	return nm != null and bool(nm.call("is_multiplayer"))


func _is_host() -> bool:
	var nm := _net()
	return nm != null and bool(nm.call("is_host"))


func _is_client() -> bool:
	var nm := _net()
	return nm != null and bool(nm.call("is_client"))


func get_remote_players() -> Dictionary:
	return _remote_players


# ---------------------------------------------------------------------------
# Dual-Window Same-PC Testing CLI Flags
# Supports: --windowed, --win-rect x,y,w,h, --mute, --nick <name>, --port <p>,
#           --auto-host, --auto-join <addr[:port]>, --auto-start
# ---------------------------------------------------------------------------
func _parse_cli_flags() -> void:
	_cli_opts = {
		"windowed": false,
		"win_rect": [],
		"mute": false,
		"nick": "",
		"port": 7777,
		"auto_host": false,
		"auto_join": "",
		"auto_start": false,
	}
	var combined: PackedStringArray = PackedStringArray()
	combined.append_array(OS.get_cmdline_args())
	combined.append_array(OS.get_cmdline_user_args())

	var i := 0
	while i < combined.size():
		var a := str(combined[i])
		match a:
			"--windowed":
				_cli_opts["windowed"] = true
			"--mute":
				_cli_opts["mute"] = true
			"--auto-host":
				_cli_opts["auto_host"] = true
			"--auto-start":
				_cli_opts["auto_start"] = true
			"--win-rect":
				if i + 1 < combined.size():
					var parts := str(combined[i + 1]).split(",")
					if parts.size() == 4:
						_cli_opts["win_rect"] = [parts[0].to_int(), parts[1].to_int(), parts[2].to_int(), parts[3].to_int()]
						_cli_opts["windowed"] = true
					i += 1
			"--nick":
				if i + 1 < combined.size():
					_cli_opts["nick"] = str(combined[i + 1]).strip_edges()
					i += 1
			"--port":
				if i + 1 < combined.size():
					var p := str(combined[i + 1]).to_int()
					if p >= 1024 and p <= 65535:
						_cli_opts["port"] = p
					i += 1
			"--auto-join":
				if i + 1 < combined.size():
					_cli_opts["auto_join"] = str(combined[i + 1]).strip_edges()
					i += 1
		i += 1


func _apply_window_cli_flags() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var nick := str(_cli_opts.get("nick", ""))
	if nick != "":
		_update_window_title_for_nick(_PlayerProfileScript.sanitize_nickname(nick))
	else:
		_update_window_title_for_nick()
	if bool(_cli_opts.get("windowed", false)):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	var rect: Array = _cli_opts.get("win_rect", [])
	if rect.size() == 4:
		var rx := int(rect[0])
		var ry := int(rect[1])
		var rw := maxi(640, int(rect[2]))
		var rh := maxi(360, int(rect[3]))
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_size(Vector2i(rw, rh))
		DisplayServer.window_set_position(Vector2i(rx, ry))


func _apply_post_mount_cli_flags() -> void:
	var nick := str(_cli_opts.get("nick", ""))
	var prof := _get_profile()
	var nm := _net()
	if nick != "":
		if prof != null and prof.has_method("set_session_override"):
			prof.call("set_session_override", nick)
		elif nm != null:
			nm.set("local_nickname", _PlayerProfileScript.sanitize_nickname(nick))
		_update_window_title_for_nick(_resolve_local_nickname())
	elif nm != null:
		nm.set("local_nickname", _resolve_local_nickname())

	if bool(_cli_opts.get("mute", false)):
		if is_instance_valid(audio_manager):
			audio_manager.set_muted(true)
		if is_instance_valid(game_hud):
			game_hud.set("_is_muted_state", true)
			if game_hud.has_method("_refresh_quick_toggles"):
				game_hud.call("_refresh_quick_toggles")

	var port := int(_cli_opts.get("port", 7777))
	if bool(_cli_opts.get("auto_host", false)) and nm != null:
		var host_nick := nick if nick != "" else "房主_科大1号"
		if is_instance_valid(game_hud):
			game_hud.select_menu_tab("host")
		var err: Error = nm.call("host_room", {
			"host_name": host_nick,
			"room_name": "%s的房间" % host_nick,
			"port": port,
			"mode": "tdm",
			"max_players": 8,
			"bot_count": 4,
			"target_score": 25,
		})
		if err == OK and is_instance_valid(game_hud):
			game_hud.show_multiplayer_lobby()
	elif str(_cli_opts.get("auto_join", "")) != "" and nm != null:
		var target := str(_cli_opts.get("auto_join", ""))
		var join_nick := nick if nick != "" else "校友_科大2号"
		if is_instance_valid(game_hud):
			game_hud.select_menu_tab("join")
		nm.call("join_room", target, port, join_nick)


# ---------------------------------------------------------------------------
# Subsystem Mounting & Dependency Wiring
# ---------------------------------------------------------------------------
func _mount_subsystems() -> void:
	# 1. AAA Forward+ Atmosphere, Sky HDRI, SDFGI, SSAO, SSIL & Sun Shadows
	atmosphere = AtmosphereControllerScript.new()
	atmosphere.name = "AtmosphereController"
	atmosphere.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(atmosphere)
	atmosphere.setup(
		get_node_or_null("WorldEnvironment") as WorldEnvironment,
		get_node_or_null("SunLight") as DirectionalLight3D,
		"high"
	)

	# 2. Authentic 1:1 USTC East Campus World & Fine-Grained 2-Tier Destruction
	campus_world = CampusWorldScript.new()
	campus_world.name = "CampusWorld"
	campus_world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(campus_world)

	# 3. Realistic High-Impact Explosion, Debris & Weapon VFX Manager
	vfx_manager = VFXManagerScript.new()
	vfx_manager.name = "VFXManager"
	vfx_manager.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(vfx_manager)

	# 4. 3D Spatial Synthesized PCM Audio Manager
	audio_manager = AudioManagerScript.new()
	audio_manager.name = "AudioManager"
	audio_manager.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(audio_manager)

	# 5. Player Controller (1P 2-Bone IK Weapons/Arcane Magic + 3P Rigged Hero + E Grapple + Q Skill)
	player = PlayerScene.instantiate() as PlayerControllerScript
	player.name = "Player"
	player.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(player)
	player.set_destruction_damage_callback(campus_world.destruction_system.damage_collider)
	player.set_input_enabled(false)
	player.visible = false

	# 5b. Remote Multiplayer Players Container
	_remote_players_root = Node3D.new()
	_remote_players_root.name = "RemotePlayers"
	_remote_players_root.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_remote_players_root)

	# 6. Rigged Animated Tactical AI Squad Manager
	bot_manager = BotManagerScript.new()
	bot_manager.name = "BotManager"
	bot_manager.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(bot_manager)
	bot_manager.setup(
		campus_world.nav_graph,
		{
			"blue": campus_world.get_spawn_points("blue"),
			"red": campus_world.get_spawn_points("red"),
			"all": campus_world.get_spawn_points("all"),
		},
		campus_world.destruction_system.damage_collider,
		Callable(self, "_spawn_bot_straight_bomb")
	)
	bot_manager.set_host_damage_cb(Callable(self, "_on_host_bot_damaged_actor"))
	bot_manager.set_combat_enabled(false)

	# 7. Tactical CJK HUD, Multiplayer Lobby, Circular USTC Radar, Pause & Scoreboard
	game_hud = GameHUDScript.new()
	game_hud.name = "GameHUD"
	game_hud.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(game_hud)
	if game_hud.get_minimap() != null:
		game_hud.get_minimap().set_landmarks(campus_world.get_minimap_landmarks())

	# 8. Delta Patch Updater Manager (mounted as non-autoload child so delta patches can update it!)
	if ResourceLoader.exists("res://scripts/core/updater_manager.gd"):
		var up_res: Variant = load("res://scripts/core/updater_manager.gd")
		if up_res is GDScript:
			var up_inst: Variant = (up_res as GDScript).new()
			if up_inst is Node:
				updater_manager = up_inst as Node
				updater_manager.name = "UpdaterManager"
				updater_manager.process_mode = Node.PROCESS_MODE_ALWAYS
				add_child(updater_manager)
				if game_hud.has_method("bind_updater"):
					game_hud.call("bind_updater", updater_manager)
				# Silent background delta-update check on normal player launch (zero annoyance if offline!)
				if (not _qa_mode) and (not bool(_cli_opts.get("auto_host", false))) and str(_cli_opts.get("auto_join", "")) == "" and DisplayServer.get_name() != "headless":
					updater_manager.call_deferred("check_for_updates", "", true)

	# Sync VFX camera shake to active player camera
	vfx_manager.attach_shake_camera(player.get_active_camera())


func _spawn_bot_straight_bomb(
	origin: Vector3,
	dir: Vector3,
	owner_id: String,
	owner_name: String,
	team: String,
	exclude_rids: Array
) -> Node3D:
	if not is_instance_valid(self) or not is_inside_tree():
		return null
	var valid_rids: Array = []
	for r in exclude_rids:
		if r is RID and (r as RID).is_valid():
			valid_rids.append(r)

	var orb_seed := 0
	var nm := _net()
	if nm != null and bool(nm.call("is_host")):
		_mp_orb_seq += 1
		orb_seed = ((Time.get_ticks_msec() * 31) ^ (_mp_orb_seq * 7919)) & 0x7FFFFFFF
		if orb_seed == 0:
			orb_seed = 1958
		nm.call("broadcast_magic_orb", origin, dir, owner_id, owner_name, team, orb_seed)
	return StraightBombScript.spawn_straight_bomb(self, origin, dir, owner_id, owner_name, team, valid_rids, null, orb_seed, false)


func _connect_signals() -> void:
	if game_hud != null:
		game_hud.start_match_requested.connect(_on_hud_start_match_requested)
		game_hud.resume_requested.connect(_on_hud_resume_requested)
		game_hud.restart_match_requested.connect(_on_hud_restart_match_requested)
		game_hud.return_to_menu_requested.connect(_on_hud_return_to_menu_requested)
		game_hud.quit_requested.connect(_on_hud_quit_requested)
		game_hud.sensitivity_changed.connect(_on_hud_sensitivity_changed)
		game_hud.volume_changed.connect(_on_hud_volume_changed)
		game_hud.mute_toggled.connect(_on_hud_mute_toggled)
		game_hud.graphics_preset_changed.connect(_on_hud_graphics_preset_changed)
		if game_hud.has_signal("multiplayer_match_start_requested"):
			game_hud.connect("multiplayer_match_start_requested", _on_hud_multiplayer_match_start_requested)
		if game_hud.has_signal("multiplayer_leave_requested"):
			game_hud.connect("multiplayer_leave_requested", _on_hud_multiplayer_leave_requested)

	var ev := get_node_or_null("/root/GameEvents")
	if ev != null:
		if not ev.camera_mode_changed.is_connected(_on_camera_mode_changed):
			ev.camera_mode_changed.connect(_on_camera_mode_changed)
		if not ev.actor_killed.is_connected(_on_actor_killed):
			ev.actor_killed.connect(_on_actor_killed)
		if not ev.player_died.is_connected(_on_player_died):
			ev.player_died.connect(_on_player_died)
		if ev.has_signal("player_instant_respawn_requested") and not ev.player_instant_respawn_requested.is_connected(_on_player_instant_respawn_requested):
			ev.player_instant_respawn_requested.connect(_on_player_instant_respawn_requested)
		if ev.has_signal("player_nickname_changed") and not ev.is_connected("player_nickname_changed", _on_player_nickname_changed):
			ev.connect("player_nickname_changed", _on_player_nickname_changed)

	# Connect NetworkManager orchestration signals (CampusWorld owns the 5 destruction signals directly!)
	var nm := _net()
	if nm != null:
		nm.call("set_late_join_spawn_provider", Callable(self, "_provide_late_join_spawn"))
		_safe_connect(nm, "net_match_started", _on_net_match_started)
		_safe_connect(nm, "net_returned_to_lobby", _on_net_returned_to_lobby)
		_safe_connect(nm, "peer_joined", _on_net_peer_joined)
		_safe_connect(nm, "peer_left", _on_net_peer_left)
		_safe_connect(nm, "net_peer_renamed", _on_net_peer_renamed)
		_safe_connect(nm, "disconnected_from_network", _on_net_disconnected_from_network)
		_safe_connect(nm, "remote_player_state_received", _on_net_remote_player_state_received)
		_safe_connect(nm, "remote_bot_snapshots_received", _on_net_remote_bot_snapshots_received)
		_safe_connect(nm, "net_damage_requested", _on_net_damage_requested)
		_safe_connect(nm, "net_debris_crush_requested", _on_net_debris_crush_requested)
		_safe_connect(nm, "net_respawn_requested", _on_net_respawn_requested)
		_safe_connect(nm, "net_actor_damaged_received", _on_net_actor_damaged_received)
		_safe_connect(nm, "net_actor_health_received", _on_net_actor_health_received)
		_safe_connect(nm, "net_actor_killed_received", _on_net_actor_killed_received)
		_safe_connect(nm, "net_score_updated", _on_net_score_updated)
		_safe_connect(nm, "net_player_respawned", _on_net_player_respawned)
		_safe_connect(nm, "net_bullet_vfx_received", _on_net_bullet_vfx_received)
		_safe_connect(nm, "net_magic_orb_received", _on_net_magic_orb_received)
		_safe_connect(nm, "net_match_ended", _on_net_match_ended)


func _disconnect_signals() -> void:
	var ev := get_node_or_null("/root/GameEvents")
	if ev != null:
		if ev.camera_mode_changed.is_connected(_on_camera_mode_changed):
			ev.camera_mode_changed.disconnect(_on_camera_mode_changed)
		if ev.actor_killed.is_connected(_on_actor_killed):
			ev.actor_killed.disconnect(_on_actor_killed)
		if ev.player_died.is_connected(_on_player_died):
			ev.player_died.disconnect(_on_player_died)
		if ev.has_signal("player_instant_respawn_requested") and ev.player_instant_respawn_requested.is_connected(_on_player_instant_respawn_requested):
			ev.player_instant_respawn_requested.disconnect(_on_player_instant_respawn_requested)
		if ev.has_signal("player_nickname_changed") and ev.is_connected("player_nickname_changed", _on_player_nickname_changed):
			ev.disconnect("player_nickname_changed", _on_player_nickname_changed)

	var nm := _net()
	if nm != null:
		_safe_disconnect(nm, "net_match_started", _on_net_match_started)
		_safe_disconnect(nm, "net_returned_to_lobby", _on_net_returned_to_lobby)
		_safe_disconnect(nm, "peer_joined", _on_net_peer_joined)
		_safe_disconnect(nm, "peer_left", _on_net_peer_left)
		_safe_disconnect(nm, "net_peer_renamed", _on_net_peer_renamed)
		_safe_disconnect(nm, "disconnected_from_network", _on_net_disconnected_from_network)
		_safe_disconnect(nm, "remote_player_state_received", _on_net_remote_player_state_received)
		_safe_disconnect(nm, "remote_bot_snapshots_received", _on_net_remote_bot_snapshots_received)
		_safe_disconnect(nm, "net_damage_requested", _on_net_damage_requested)
		_safe_disconnect(nm, "net_debris_crush_requested", _on_net_debris_crush_requested)
		_safe_disconnect(nm, "net_respawn_requested", _on_net_respawn_requested)
		_safe_disconnect(nm, "net_actor_damaged_received", _on_net_actor_damaged_received)
		_safe_disconnect(nm, "net_actor_health_received", _on_net_actor_health_received)
		_safe_disconnect(nm, "net_actor_killed_received", _on_net_actor_killed_received)
		_safe_disconnect(nm, "net_score_updated", _on_net_score_updated)
		_safe_disconnect(nm, "net_player_respawned", _on_net_player_respawned)
		_safe_disconnect(nm, "net_bullet_vfx_received", _on_net_bullet_vfx_received)
		_safe_disconnect(nm, "net_magic_orb_received", _on_net_magic_orb_received)
		_safe_disconnect(nm, "net_match_ended", _on_net_match_ended)


func _safe_connect(obj: Object, sig: String, cb: Callable) -> void:
	if obj != null and obj.has_signal(sig) and not obj.is_connected(sig, cb):
		obj.connect(sig, cb)


func _safe_disconnect(obj: Object, sig: String, cb: Callable) -> void:
	if obj != null and obj.has_signal(sig) and obj.is_connected(sig, cb):
		obj.disconnect(sig, cb)


# ---------------------------------------------------------------------------
# Input & Frame Loop
# ---------------------------------------------------------------------------
func _unhandled_input(event: InputEvent) -> void:
	if in_match and not match_ended_flag and event.is_action_pressed("pause"):
		if is_instance_valid(game_hud) and game_hud.has_method("is_keybinds_open") and bool(game_hud.call("is_keybinds_open")):
			return
		set_match_paused(not is_match_paused)
		get_viewport().set_input_as_handled()
		return

	# Instant respawn on Space (or Jump action) while dead after short 0.25s grace delay
	if in_match and not is_match_paused and not match_ended_flag and _player_dead and _death_elapsed >= INSTANT_RESPAWN_GRACE_SEC:
		var is_space_press := (event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo and ((event as InputEventKey).physical_keycode == KEY_SPACE or (event as InputEventKey).keycode == KEY_SPACE))
		if is_space_press or event.is_action_pressed("jump"):
			get_viewport().set_input_as_handled()
			_request_or_perform_local_respawn()
			return


func _process(delta: float) -> void:
	_tick_eos_handshake_resilience(delta)
	if not in_match:
		_update_menu_panoramic_camera(delta)
		return

	var mp := _is_mp()
	# In OFFLINE mode pause freezes match logic; in MULTIPLAYER simulation & network sync continue!
	if (is_match_paused and not mp) or match_ended_flag:
		return

	# Match countdown timer (authoritative on Host/Offline; smooth client estimate synced every 1s)
	match_time_remaining = maxf(0.0, match_time_remaining - delta)
	if match_time_remaining <= 0.0 and not _is_client():
		_finish_match_by_score()
		return

	# Player death grace / instant-Space / auto-respawn countdown
	if _player_dead:
		_death_elapsed += delta
		if not is_match_paused and _death_elapsed >= INSTANT_RESPAWN_GRACE_SEC and Input.is_action_just_pressed("jump"):
			_request_or_perform_local_respawn()
		elif _player_respawn_timer > 0.0:
			_player_respawn_timer -= delta
			if _player_respawn_timer <= 0.0:
				_request_or_perform_local_respawn()

	# Host 20Hz Bot Snapshots + 10Hz Authoritative Health Regen Sync + 1Hz Score/Clock Sync
	if _is_host():
		var nm := _net()
		if nm != null:
			_host_process_mp_health_regen(delta)
			var bot_intv: float = (1.0 / 12.0) if (nm.has_method("is_relay_mode") and bool(nm.call("is_relay_mode"))) else BOT_SYNC_INTERVAL
			_bot_sync_accum += delta
			if _bot_sync_accum >= bot_intv:
				_bot_sync_accum = 0.0
				if is_instance_valid(bot_manager):
					nm.call("broadcast_bot_snapshots", bot_manager.get_network_snapshots())
			_score_sync_accum += delta
			if _score_sync_accum >= SCORE_SYNC_INTERVAL:
				_score_sync_accum = 0.0
				nm.call("broadcast_score_update", team_scores, _build_leaderboard_rows(), match_time_remaining)

	_push_live_hud_telemetry(delta)


func _update_menu_panoramic_camera(delta: float) -> void:
	if menu_camera == null:
		return
	_menu_orbit_time += delta
	var angle: float = 0.62 + _menu_orbit_time * 0.085
	var center := Vector3(4.0, 5.5, 16.0)
	var radius_x: float = 54.0
	var radius_z: float = 64.0
	var cam_pos := Vector3(
		center.x + sin(angle) * radius_x,
		23.5 + sin(_menu_orbit_time * 0.25) * 4.0,
		center.z + cos(angle) * radius_z
	)
	var look_target := Vector3(
		-10.0 + sin(angle + 1.4) * 14.0,
		5.5,
		-18.0 + cos(angle * 0.8) * 18.0
	)
	menu_camera.global_position = cam_pos
	menu_camera.look_at(look_target, Vector3.UP)


func _push_live_hud_telemetry(delta: float) -> void:
	if not is_instance_valid(player) or not is_instance_valid(game_hud):
		return
	var pstate: Dictionary = player.get_qa_state()
	var p_pos: Vector3 = pstate.get("pos", player.global_position)
	var p_yaw: float = float(pstate.get("yaw", player.rotation.y))
	var p_vel: Vector3 = pstate.get("vel", player.velocity)
	var move_spd: float = Vector2(p_vel.x, p_vel.z).length()

	var loc_name: String = campus_world.get_location_name(p_pos) if is_instance_valid(campus_world) else "郭沫若广场"
	var entities: Array = bot_manager.get_minimap_entities() if is_instance_valid(bot_manager) else []

	# Append remote human players onto the circular USTC radar!
	for pid in _remote_players.keys():
		var raw_rp: Variant = _remote_players[pid]
		if not is_instance_valid(raw_rp) or not (raw_rp is RemotePlayerScript):
			continue
		var rp := raw_rp as RemotePlayerScript
		entities.append({
			"id": rp.actor_id,
			"name": rp.actor_name,
			"team": rp.team,
			"team_id": rp.team_id,
			"pos": rp.global_position,
			"yaw": rp.rotation.y,
			"alive": rp.alive,
			"hp_ratio": rp.hp / maxf(rp.max_hp, 1.0),
			"state": "remote",
			"is_bot": false,
			"is_player": false,
		})

	var destroyed_cnt: int = campus_world.destruction_system.get_destroyed_block_count() if is_instance_valid(campus_world) and is_instance_valid(campus_world.destruction_system) else 0
	var crater_cnt: int = campus_world.get_crater_count() if is_instance_valid(campus_world) and campus_world.has_method("get_crater_count") else 0
	var collapsed_cnt: int = campus_world.destruction_system.get_collapsed_wing_count() if is_instance_valid(campus_world) and is_instance_valid(campus_world.destruction_system) and campus_world.destruction_system.has_method("get_collapsed_wing_count") else 0

	var pull_spd: float = float(pstate.get("grapple_pull_speed", 0.0))
	if is_instance_valid(player.grapple_controller) and player.grapple_controller.has_method("get_pull_speed"):
		pull_spd = maxf(pull_spd, float(player.grapple_controller.call("get_pull_speed")))
	if is_instance_valid(audio_manager) and audio_manager.has_method("set_grapple_reel_speed"):
		audio_manager.set_grapple_reel_speed(pull_spd)

	var nm := _net()
	var ping_ms: int = int(nm.call("get_ping_ms")) if nm != null else 0

	var payload: Dictionary = {
		"player_pos": p_pos,
		"player_yaw": p_yaw,
		"minimap_entities": entities,
		"location_name": loc_name,
		"time_remaining": match_time_remaining,
		"move_speed": move_spd,
		"weapon_id": str(pstate.get("weapon_id", "rifle")),
		"sniper_scope_blend": float(pstate.get("sniper_scope_blend", 0.0)),
		"skill_range": float(pstate.get("skill_aim_distance", -1.0)),
		"grapple_locked": bool(pstate.get("grapple_can_attach", false)),
		"grapple_pulling": bool(pstate.get("is_grappling", false)),
		"grapple_distance": float(pstate.get("grapple_target_dist", 0.0)),
		"grapple_pull_speed": pull_spd,
		"grapple_cooldown_ratio": float(pstate.get("grapple_cooldown_ratio", 0.0)),
		"blocks_destroyed": destroyed_cnt,
		"crater_count": crater_cnt,
		"collapsed_wings": collapsed_cnt,
		"ping_ms": ping_ms,
		"is_dead": _player_dead,
		"respawn_remaining": maxf(0.0, _player_respawn_timer) if _player_dead else 0.0,
		"respawn_can_instant": _player_dead and _death_elapsed >= INSTANT_RESPAWN_GRACE_SEC,
		"last_killer_name": _last_killer_name,
		"last_kill_source": _last_kill_source,
	}

	_scoreboard_refresh_accum += delta
	if _scoreboard_refresh_accum >= 0.35:
		_scoreboard_refresh_accum = 0.0
		payload["scoreboard_rows"] = _build_leaderboard_rows()

	game_hud.update_hud_telemetry(payload)


# ---------------------------------------------------------------------------
# Full Match Lifecycle API (OFFLINE Singleplayer 100% Preserved + Multiplayer!)
# ---------------------------------------------------------------------------
func start_match(settings: Dictionary = {}) -> void:
	# Starting a singleplayer match guarantees clean OFFLINE state
	var nm := _net()
	if nm != null and bool(nm.call("is_multiplayer")):
		nm.call("leave_room", false)

	_begin_match_internal(settings, {}, 0, false)


func _begin_match_internal(settings: Dictionary, spawn_map: Dictionary, _match_seed: int, is_net_match: bool) -> void:
	get_tree().paused = false
	is_match_paused = false
	match_ended_flag = false
	_player_dead = false
	_death_elapsed = 0.0
	_player_respawn_timer = -1.0
	_peer_last_damage_elapsed.clear()
	_peer_last_synced_hp.clear()
	_host_last_synced_hp = _GameConfig.PLAYER_MAX_HP
	_last_killer_name = ""
	_last_kill_source = ""
	_bot_sync_accum = 0.0
	_score_sync_accum = 0.0
	_health_sync_accum = 0.0
	_peer_last_damage_elapsed.clear()
	_peer_last_synced_hp.clear()
	_host_last_synced_hp = _GameConfig.PLAYER_MAX_HP

	_clear_remote_players()

	var merged: Dictionary = _GameConfig.DEFAULT_MATCH_SETTINGS.duplicate(true)
	if not is_net_match and game_hud != null:
		for k in game_hud.get_selected_settings().keys():
			merged[k] = game_hud.get_selected_settings()[k]
	for k in settings.keys():
		merged[k] = settings[k]
	if merged.has("target_kills") and not settings.has("target_score"):
		merged["target_score"] = int(merged["target_kills"])
	if merged.has("target_score") and not merged.has("target_kills"):
		merged["target_kills"] = int(merged["target_score"])
	current_settings = merged

	var cfg_node := get_node_or_null("/root/GameConfig")
	if cfg_node != null:
		var ms: Dictionary = cfg_node.get("match_settings")
		for k in current_settings.keys():
			ms[k] = current_settings[k]
		if cfg_node.has_method("reload_tuning_from_pack"):
			cfg_node.call("reload_tuning_from_pack")

	_refresh_wave1b_combat_tuning()
	if is_instance_valid(player) and player.has_method("apply_gameplay_tuning"):
		player.call("apply_gameplay_tuning")

	if current_settings.has("graphics_preset"):
		var preset := str(current_settings["graphics_preset"])
		if is_instance_valid(atmosphere):
			atmosphere.set_graphics_preset(preset)
		if is_instance_valid(vfx_manager):
			vfx_manager.set_graphics_preset(preset)
		var ge_preset := get_node_or_null("/root/GameEvents")
		if ge_preset != null and ge_preset.has_signal("graphics_preset_changed"):
			ge_preset.emit_signal("graphics_preset_changed", preset)

	# Reset destructible campus & VFX cleanly on restarts / subsequent matches
	if _has_started_once:
		if campus_world != null:
			campus_world.reset_world()
		if vfx_manager != null:
			vfx_manager.clear_decals()
		if game_hud != null and game_hud.get_minimap() != null:
			game_hud.get_minimap().clear_pings()
	_has_started_once = true

	# Reset match stats & scores
	player_kills = 0
	player_deaths = 0
	player_crush_kills = 0
	team_scores = {
		_GameConfig.TEAM_DEFENDERS: 0,
		_GameConfig.TEAM_RAIDERS: 0,
		"blue": 0,
		"red": 0,
		"player": 0,
	}
	match_time_remaining = float(current_settings.get("match_duration", 480.0))

	var mode_str := str(current_settings.get("mode", "tdm")).to_lower()
	var nm := _net()
	var spawn_pos: Vector3 = Vector3(0.0, 0.2, -32.0)
	var spawn_yaw: float = PI

	if is_net_match and nm != null:
		var my_id: int = int(nm.call("get_local_peer_id"))
		var my_info: Dictionary = nm.call("get_peer_info", my_id)
		var my_nick: String = str(my_info.get("name", nm.get("local_nickname")))
		var my_team: String = str(my_info.get("team", "ffa" if mode_str == "ffa" else "blue"))
		if spawn_map.has(my_id) and spawn_map[my_id] is Dictionary:
			var sp: Dictionary = spawn_map[my_id]
			spawn_pos = sp.get("pos", spawn_pos)
			spawn_yaw = float(sp.get("yaw", spawn_yaw))
		else:
			var fb := _pick_peer_spawn(my_team, [])
			spawn_pos = fb["pos"]
			spawn_yaw = float(fb["yaw"])

		player.configure_network_identity(my_id, my_nick, my_team)
		player.visible = true
		player.set_input_enabled(true)
		player.respawn(spawn_pos, spawn_yaw)

		# Spawn RemotePlayers for all other peers already in the room
		var peers_dict: Dictionary = nm.get("peers")
		for raw_pid in peers_dict.keys():
			var pid: int = int(raw_pid)
			if pid == my_id or pid <= 0:
				continue
			var pinfo: Dictionary = peers_dict[raw_pid]
			var r_pos := Vector3(0.0, 0.2, 104.0)
			var r_yaw := 0.0
			if spawn_map.has(pid) and spawn_map[pid] is Dictionary:
				r_pos = (spawn_map[pid] as Dictionary).get("pos", r_pos)
				r_yaw = float((spawn_map[pid] as Dictionary).get("yaw", r_yaw))
			_ensure_remote_player(pid, pinfo, r_pos, r_yaw)
	else:
		var blue_spawns: Array[Vector3] = campus_world.get_spawn_points("blue") if campus_world != null else _GameConfig.SPAWN_POINTS_DEFENDERS
		if not blue_spawns.is_empty():
			spawn_pos = blue_spawns[0]
		player.actor_id = "player"
		player.actor_name = _resolve_local_nickname()
		player.set_team("ffa" if mode_str == "ffa" else "blue")
		player.visible = true
		player.set_input_enabled(true)
		player.respawn(spawn_pos, spawn_yaw)

	# Activate player camera & attach VFX noise shake
	if menu_camera != null:
		menu_camera.current = false
	var active_cam: Camera3D = player.get_active_camera()
	if active_cam != null:
		active_cam.current = true
	if vfx_manager != null:
		vfx_manager.attach_shake_camera(active_cam)

	# Spawn AI bots (Offline or Host runs real AI; Client runs proxy mode driven by 20Hz snapshots!)
	if bot_manager != null:
		if is_net_match and _is_client():
			bot_manager.clear_bots()
			bot_manager.set_combat_enabled(false)
		else:
			bot_manager.set_combat_enabled(true)
			bot_manager.reset_bots(current_settings)

	in_match = true
	var ev := get_node_or_null("/root/GameEvents")
	if ev != null:
		ev.emit_signal("match_started", current_settings)
		ev.emit_signal("score_updated", team_scores, _build_leaderboard_rows())
	elif game_hud != null:
		game_hud.show_combat_hud()

	if not _qa_mode:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_push_live_hud_telemetry(0.0)


func set_match_paused(paused: bool) -> void:
	if not in_match or match_ended_flag:
		return
	is_match_paused = paused
	# Never freeze SceneTree in multiplayer so ENet keeps ticking & peers stay synced!
	get_tree().paused = paused and not _is_mp()
	if player != null:
		player.set_input_enabled(not paused)
	if game_hud != null:
		game_hud.set_paused(paused)
	var ev := get_node_or_null("/root/GameEvents")
	if ev != null:
		ev.emit_signal("match_paused", paused)


func restart_match() -> void:
	if _is_host():
		_on_hud_multiplayer_match_start_requested(current_settings)
	elif not _is_client():
		start_match(current_settings)


func return_to_menu() -> void:
	var nm := _net()
	if nm != null and bool(nm.call("is_host")):
		nm.call("host_return_to_lobby")
		return
	if nm != null and bool(nm.call("is_client")):
		nm.call("leave_room", false)
	_enter_title_menu_state(true)


func _enter_title_menu_state(reset_world_if_dirty: bool, show_lobby: bool = false) -> void:
	get_tree().paused = false
	in_match = false
	is_match_paused = false
	match_ended_flag = false
	_player_dead = false
	_death_elapsed = 0.0
	_player_respawn_timer = -1.0
	_peer_last_damage_elapsed.clear()
	_peer_last_synced_hp.clear()
	_host_last_synced_hp = _GameConfig.PLAYER_MAX_HP

	_clear_remote_players()

	if player != null:
		player.set_input_enabled(false)
		player.visible = false
		if player.get_active_camera() != null:
			player.get_active_camera().current = false

	if bot_manager != null:
		bot_manager.set_combat_enabled(false)
		bot_manager.clear_bots()

	if reset_world_if_dirty and _has_started_once:
		if campus_world != null:
			campus_world.reset_world()
		if vfx_manager != null:
			vfx_manager.clear_decals()
		_has_started_once = false

	_menu_orbit_time = 0.0
	if menu_camera != null:
		menu_camera.current = true
		_update_menu_panoramic_camera(0.0)

	if game_hud != null:
		if show_lobby and game_hud.has_method("show_multiplayer_lobby"):
			game_hud.show_multiplayer_lobby()
		else:
			game_hud.show_main_menu()
	var ev_menu := get_node_or_null("/root/GameEvents")
	if ev_menu != null:
		if ev_menu.has_signal("magic_channel_changed"):
			ev_menu.emit_signal("magic_channel_changed", false, false)
		if ev_menu.has_signal("skill_equip_toggled"):
			ev_menu.emit_signal("skill_equip_toggled", false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


# ---------------------------------------------------------------------------
# RemotePlayer Lifecycle & Spawn Helpers
# ---------------------------------------------------------------------------
func _clear_remote_players() -> void:
	for pid in _remote_players.keys():
		var raw_rp: Variant = _remote_players[pid]
		if is_instance_valid(raw_rp) and raw_rp is Node:
			(raw_rp as Node).queue_free()
	_remote_players.clear()


func _ensure_remote_player(peer_id: int, peer_info: Dictionary, spawn_pos: Vector3 = Vector3(0.0, 0.2, 40.0), spawn_yaw: float = 0.0) -> RemotePlayerScript:
	if peer_id <= 0:
		return null
	if _remote_players.has(peer_id):
		var existing: Variant = _remote_players[peer_id]
		if is_instance_valid(existing) and existing is RemotePlayerScript:
			return existing as RemotePlayerScript
		_remote_players.erase(peer_id)

	var rp := RemotePlayerScript.new()
	var nick := str(peer_info.get("name", "玩家_%d" % peer_id))
	var team := str(peer_info.get("team", "red"))
	rp.setup(peer_id, nick, team, spawn_pos, spawn_yaw)
	if is_instance_valid(_remote_players_root):
		_remote_players_root.add_child(rp)
	else:
		add_child(rp)
	_remote_players[peer_id] = rp
	return rp


func _pick_peer_spawn(team_str: String, used_positions: Array[Vector3]) -> Dictionary:
	var mode_str := str(current_settings.get("mode", "tdm")).to_lower()
	var team_key := "all" if mode_str == "ffa" else ("red" if team_str == "red" else "blue")
	var pool: Array[Vector3] = campus_world.get_spawn_points(team_key) if campus_world != null else (
		_GameConfig.SPAWN_POINTS_RAIDERS if team_key == "red" else _GameConfig.SPAWN_POINTS_DEFENDERS
	)
	if pool.is_empty():
		return {"pos": Vector3(0.0, 0.2, -32.0), "yaw": PI}

	var best_pos: Vector3 = pool[0]
	var best_dist: float = -1.0
	for candidate in pool:
		var nearest := 999.0
		for u in used_positions:
			nearest = minf(nearest, candidate.distance_to(u))
		if nearest > best_dist:
			best_dist = nearest
			best_pos = candidate

	var to_center := Vector3(0.0, best_pos.y, 12.0) - best_pos
	var yaw := atan2(-to_center.x, -to_center.z) if to_center.length_squared() > 1.0 else PI
	return {"pos": best_pos, "yaw": yaw}


func _pick_safe_respawn_for_team(team_str: String) -> Dictionary:
	var mode_str := str(current_settings.get("mode", "tdm")).to_lower()
	var pool_key := "all" if mode_str == "ffa" else ("red" if team_str == "red" else "blue")
	var pool: Array[Vector3] = campus_world.get_spawn_points(pool_key) if campus_world != null else _GameConfig.SPAWN_POINTS_DEFENDERS
	var best_pos: Vector3 = pool[0] if not pool.is_empty() else Vector3(0.0, 0.2, -32.0)
	var best_dist: float = -1.0

	var enemies: Array[Vector3] = []
	if bot_manager != null:
		for b in bot_manager.get_all_bots():
			if is_instance_valid(b) and b.is_alive():
				if mode_str == "ffa" or str(b.team) != team_str:
					enemies.append(b.global_position)
	for pid in _remote_players.keys():
		var raw_rp: Variant = _remote_players[pid]
		if is_instance_valid(raw_rp) and raw_rp is RemotePlayerScript:
			var rp := raw_rp as RemotePlayerScript
			if rp.alive and (mode_str == "ffa" or rp.team != team_str):
				enemies.append(rp.global_position)
	if is_instance_valid(player) and player.is_alive() and (mode_str == "ffa" or player.team != team_str):
		enemies.append(player.global_position)

	for candidate in pool:
		var nearest := 999.0
		for ep in enemies:
			nearest = minf(nearest, candidate.distance_to(ep))
		if nearest > best_dist:
			best_dist = nearest
			best_pos = candidate

	var to_center := Vector3(0.0, best_pos.y, 12.0) - best_pos
	var yaw := atan2(-to_center.x, -to_center.z) if to_center.length_squared() > 1.0 else PI
	return {"pos": best_pos, "yaw": yaw}


func _provide_late_join_spawn(_peer_id: int, team_str: String) -> Dictionary:
	return _pick_safe_respawn_for_team(team_str)


# ---------------------------------------------------------------------------
# Respawn Handling (Offline Direct vs Multiplayer Host-Authoritative)
# ---------------------------------------------------------------------------
func _request_or_perform_local_respawn() -> void:
	if not _player_dead and is_instance_valid(player) and player.is_alive():
		return
	var nm := _net()
	if nm != null and bool(nm.call("is_multiplayer")):
		_player_respawn_timer = -1.0 # Prevent repeated requests while waiting for Host RPC
		nm.call("request_respawn")
		return
	_respawn_player_now()


func _respawn_player_now() -> void:
	if not _player_dead and is_instance_valid(player) and player.is_alive():
		return
	_player_dead = false
	_death_elapsed = 0.0
	_player_respawn_timer = -1.0
	_peer_last_damage_elapsed.clear()
	_peer_last_synced_hp.clear()
	_host_last_synced_hp = _GameConfig.PLAYER_MAX_HP
	_respawn_player_safely()
	_push_live_hud_telemetry(0.0)


func _on_player_instant_respawn_requested() -> void:
	if in_match and not is_match_paused and not match_ended_flag and _player_dead:
		_request_or_perform_local_respawn()


func _respawn_player_safely() -> void:
	if not is_instance_valid(player) or not in_match or match_ended_flag:
		return
	_player_dead = false
	_death_elapsed = 0.0
	_player_respawn_timer = -1.0
	_peer_last_damage_elapsed.clear()
	_peer_last_synced_hp.clear()
	_host_last_synced_hp = _GameConfig.PLAYER_MAX_HP
	var sp := _pick_safe_respawn_for_team(player.team)
	player.respawn(sp["pos"], float(sp["yaw"]))


# ---------------------------------------------------------------------------
# Multiplayer NetworkManager Signal Handlers
# ---------------------------------------------------------------------------
func _on_hud_multiplayer_match_start_requested(settings: Dictionary) -> void:
	var nm := _net()
	if nm == null or not bool(nm.call("is_host")):
		return
	nm.call("update_room_settings", settings)
	var active_settings: Dictionary = (nm.get("room_settings") as Dictionary).duplicate(true)
	current_settings = active_settings

	# Build distinct spawn map for all connected human peers
	var spawn_map: Dictionary = {}
	var used_positions: Array[Vector3] = []
	var peers_dict: Dictionary = nm.get("peers")
	var sorted_ids: Array = peers_dict.keys()
	sorted_ids.sort()
	for raw_pid in sorted_ids:
		var pid: int = int(raw_pid)
		var pinfo: Dictionary = peers_dict[raw_pid]
		var sp := _pick_peer_spawn(str(pinfo.get("team", "blue")), used_positions)
		used_positions.append(sp["pos"])
		spawn_map[pid] = sp

	var seed_val: int = (int(Time.get_unix_time_from_system()) ^ int(Time.get_ticks_msec())) & 0x7FFFFFFF
	if seed_val == 0:
		seed_val = 19580922
	nm.call("host_start_match", spawn_map, seed_val)


func _on_hud_multiplayer_leave_requested() -> void:
	_reset_eos_client_resilience_state(true)
	var nm := _net()
	if nm != null:
		nm.call("leave_room", false)
	_enter_title_menu_state(true, false)


func _on_net_match_started(settings: Dictionary, spawn_map: Dictionary, match_seed: int) -> void:
	_begin_match_internal(settings, spawn_map, match_seed, true)
	var nm := _net()
	print("[Main] Multiplayer match started | role=%s | peer_id=%d | remote_players=%d | bots=%d | seed=%d" % [
		str(nm.call("get_role_name")) if nm != null else "?",
		int(nm.call("get_local_peer_id")) if nm != null else 0,
		_remote_players.size(),
		bot_manager.get_all_bots().size() if is_instance_valid(bot_manager) else 0,
		match_seed,
	])


func _on_net_returned_to_lobby() -> void:
	_enter_title_menu_state(true, true)


func _on_net_peer_joined(peer_id: int, peer_info: Dictionary) -> void:
	var nm := _net()
	if nm == null:
		return
	if peer_id == int(nm.call("get_local_peer_id")):
		return

	# Dual-window QA helper: --auto-start starts match automatically once first client joins!
	if _is_host() and not in_match and bool(_cli_opts.get("auto_start", false)) and not _auto_started_mp:
		_auto_started_mp = true
		call_deferred("_on_hud_multiplayer_match_start_requested", (nm.get("room_settings") as Dictionary).duplicate(true))
		return

	if in_match:
		_peer_last_damage_elapsed[peer_id] = 0.0
		_peer_last_synced_hp[peer_id] = _GameConfig.PLAYER_MAX_HP
		var sp := _pick_safe_respawn_for_team(str(peer_info.get("team", "red")))
		_ensure_remote_player(peer_id, peer_info, sp["pos"], float(sp["yaw"]))


func _on_net_peer_left(peer_id: int) -> void:
	_peer_last_damage_elapsed.erase(peer_id)
	_peer_last_synced_hp.erase(peer_id)
	if _remote_players.has(peer_id):
		var raw_rp: Variant = _remote_players[peer_id]
		if is_instance_valid(raw_rp) and raw_rp is Node:
			(raw_rp as Node).queue_free()
		_remote_players.erase(peer_id)


func _on_net_disconnected_from_network(reason: String) -> void:
	_auto_started_mp = false
	if reason != "eos_auto_retry":
		_reset_eos_client_resilience_state(true)
	if in_match:
		_enter_title_menu_state(true, false)


func _on_net_remote_player_state_received(peer_id: int, state: Dictionary) -> void:
	if not in_match:
		return
	var nm := _net()
	if nm != null and peer_id == int(nm.call("get_local_peer_id")):
		return
	var rp: RemotePlayerScript = null
	if _remote_players.has(peer_id) and is_instance_valid(_remote_players[peer_id]):
		rp = _remote_players[peer_id] as RemotePlayerScript
	else:
		var pinfo: Dictionary = nm.call("get_peer_info", peer_id) if nm != null else {}
		var pos: Vector3 = state.get("pos", Vector3(0.0, 0.2, 40.0))
		var yaw: float = float(state.get("yaw", 0.0))
		rp = _ensure_remote_player(peer_id, pinfo, pos, yaw)
	if is_instance_valid(rp):
		rp.apply_network_state(state)


func _on_net_remote_bot_snapshots_received(snapshots: Array) -> void:
	if not in_match or not _is_client():
		return
	if is_instance_valid(bot_manager):
		bot_manager.apply_network_snapshots(snapshots)


# ---------------------------------------------------------------------------
# Host-Authoritative Combat Arbitration
# ---------------------------------------------------------------------------
func _on_net_damage_requested(
	attacker_peer_id: int,
	victim_actor_id: String,
	amount: float,
	weapon_id: String,
	hit_pos: Vector3,
	impulse: Vector3,
	is_headshot: bool
) -> void:
	if not _is_host() or not in_match or match_ended_flag:
		return
	var nm := _net()
	if nm == null:
		return
	var a_info: Dictionary = nm.call("get_peer_info", attacker_peer_id)
	var attacker_id: String = "peer_%d" % attacker_peer_id
	var attacker_name: String = str(a_info.get("name", "玩家_%d" % attacker_peer_id))
	var attacker_team: String = str(a_info.get("team", "blue"))
	_host_apply_authoritative_damage(
		victim_actor_id, amount, weapon_id,
		attacker_id, attacker_name, attacker_team,
		hit_pos, impulse, is_headshot, false
	)


func _on_net_debris_crush_requested(
	_victim_peer_id: int,
	victim_actor_id: String,
	amount: float,
	attacker_id: String,
	attacker_name: String,
	hit_pos: Vector3,
	impulse: Vector3
) -> void:
	if not _is_host() or not in_match or match_ended_flag:
		return
	var attacker_team := _resolve_actor_team(attacker_id)
	_host_apply_authoritative_damage(
		victim_actor_id, amount, "debris",
		attacker_id, attacker_name if attacker_name != "" else "倒塌碎块", attacker_team,
		hit_pos, impulse, false, true
	)


func _on_host_bot_damaged_actor(
	victim_actor_id: String,
	amount: float,
	weapon_id: String,
	attacker_id: String,
	attacker_name: String,
	attacker_team: String,
	hit_pos: Vector3,
	impulse: Vector3,
	is_headshot: bool
) -> void:
	if not _is_host() or not in_match or match_ended_flag:
		return
	_host_apply_authoritative_damage(
		victim_actor_id, amount, weapon_id,
		attacker_id, attacker_name, attacker_team,
		hit_pos, impulse, is_headshot, weapon_id == "debris"
	)


func _resolve_actor_team(actor_id: String) -> String:
	if actor_id == "":
		return "ffa"
	var nm := _net()
	if nm != null:
		var pinfo: Dictionary = nm.call("get_peer_by_actor_id", actor_id)
		if not pinfo.is_empty():
			return str(pinfo.get("team", "blue"))
	if is_instance_valid(bot_manager):
		var b := bot_manager.find_bot_by_actor_id(actor_id)
		if is_instance_valid(b):
			return str(b.team)
	return "ffa"


func _is_friendly_fire_blocked(attacker_id: String, attacker_team: String, victim_id: String, victim_team: String, weapon_id: String) -> bool:
	if weapon_id == "debris" or weapon_id == "explosion" or weapon_id == "demolition_bomb":
		if attacker_id == victim_id:
			return false # Allow self blast damage
	if attacker_id == victim_id:
		return true
	var mode_str := str(current_settings.get("mode", "tdm")).to_lower()
	if mode_str == "ffa":
		return false
	if attacker_team == "" or victim_team == "" or attacker_team == "ffa" or victim_team == "ffa":
		return false
	return attacker_team == victim_team


func _load_tuning_block_main(section_key: String) -> Dictionary:
	const LOADER_PATH := "res://scripts/player/tuning_loader.gd"
	if ResourceLoader.exists(LOADER_PATH):
		var res: Variant = load(LOADER_PATH)
		if is_instance_valid(res) and res is GDScript:
			var sc := res as GDScript
			if section_key == "combat" and sc.has_method("get_combat"):
				var got_cb: Variant = sc.call("get_combat")
				if got_cb is Dictionary:
					return got_cb as Dictionary
			elif section_key == "movement" and sc.has_method("get_movement"):
				var got_mv: Variant = sc.call("get_movement")
				if got_mv is Dictionary:
					return got_mv as Dictionary
			elif sc.has_method("load_tuning"):
				var full: Variant = sc.call("load_tuning")
				if full is Dictionary and (full as Dictionary).get(section_key) is Dictionary:
					return (full as Dictionary)[section_key] as Dictionary
	if FileAccess.file_exists(_GameConfig.TUNING_JSON_PATH):
		var raw: String = FileAccess.get_file_as_string(_GameConfig.TUNING_JSON_PATH)
		var parsed: Variant = JSON.parse_string(raw)
		if parsed is Dictionary and (parsed as Dictionary).get(section_key) is Dictionary:
			return (parsed as Dictionary)[section_key] as Dictionary
	return {}


func _load_weapon_tuning_main(weapon_id: String) -> Dictionary:
	var key := "sniper" if weapon_id == "shotgun" else weapon_id
	const LOADER_PATH := "res://scripts/player/tuning_loader.gd"
	if ResourceLoader.exists(LOADER_PATH):
		var res: Variant = load(LOADER_PATH)
		if is_instance_valid(res) and res is GDScript:
			var sc := res as GDScript
			if sc.has_method("get_weapon"):
				var got_w: Variant = sc.call("get_weapon", key)
				if got_w is Dictionary and not (got_w as Dictionary).is_empty():
					return got_w as Dictionary
	var out: Dictionary = (_GameConfig.WEAPONS.get(key, {}) as Dictionary).duplicate(true)
	var weapons_blk: Dictionary = _load_tuning_block_main("weapons")
	if weapons_blk.get(key) is Dictionary:
		var src: Dictionary = weapons_blk[key] as Dictionary
		for k in src.keys():
			out[k] = src[k]
	return out


func _refresh_wave1b_combat_tuning() -> void:
	var cb: Dictionary = _load_tuning_block_main("combat")
	_health_regen_delay = maxf(0.5, float(cb.get("regen_delay_sec", HEALTH_REGEN_DELAY)))
	_health_regen_rate = maxf(0.5, float(cb.get("regen_rate_hp_s", HEALTH_REGEN_RATE)))


func _validate_and_clamp_damage(amount: float, weapon_id: String, _is_headshot: bool, is_crush: bool) -> float:
	if is_nan(amount) or is_inf(amount) or amount <= 0.0:
		return 0.0
	var wid := weapon_id.to_lower()
	if wid == "fall":
		return 0.0
	if is_crush or wid in ["debris", "crush", "falling_debris"]:
		var crush_cap: float = maxf(float(_GameConfig.DESTRUCTION.get("crush_max_damage", 120.0)), 120.0)
		return clampf(amount, 0.0, crush_cap * 1.05)
	if wid in ["demolition_bomb", "bomb", "explosion"]:
		var bomb_cfg: Dictionary = _load_tuning_block_main("bomb_skill")
		var b_max: float = maxf(
			float(bomb_cfg.get("player_damage_max", _GameConfig.BOMB_SKILL.get("player_damage_max", 100.0))),
			float(bomb_cfg.get("entity_damage", _GameConfig.BOMB_SKILL.get("entity_damage", 100.0)))
		)
		return clampf(amount, 0.0, maxf(b_max, 1.0) * 1.05)
	if wid in ["rifle", "sniper", "shotgun"]:
		var w_cfg: Dictionary = _load_weapon_tuning_main(wid)
		var base_dmg: float = float(w_cfg.get("damage", 88.0 if wid != "rifle" else 28.0))
		var pellets: int = maxi(1, int(w_cfg.get("pellets", 1)))
		var hs_mult: float = maxf(1.0, float(w_cfg.get("headshot_mult", 2.4 if wid != "rifle" else 2.1)))
		var max_allowed: float = base_dmg * float(pellets) * hs_mult * 1.05
		return clampf(amount, 0.0, maxf(max_allowed, 1.0))
	return clampf(amount, 0.0, 260.0)


func _team_str_to_int(team_str: String) -> int:
	var mode_str := str(current_settings.get("mode", "tdm")).to_lower()
	var low := team_str.to_lower()
	if mode_str == "ffa" or low == "ffa":
		return -1
	if low == "blue" or low == "0" or low == "defenders":
		return _GameConfig.TEAM_DEFENDERS
	if low == "red" or low == "1" or low == "raiders":
		return _GameConfig.TEAM_RAIDERS
	return -1


func _host_apply_authoritative_damage(
	victim_actor_id: String,
	amount: float,
	weapon_id: String,
	attacker_id: String,
	attacker_name: String,
	attacker_team: String,
	hit_pos: Vector3,
	impulse: Vector3,
	is_headshot: bool,
	is_crush: bool
) -> void:
	var applied_dmg: float = _validate_and_clamp_damage(amount, weapon_id, is_headshot, is_crush)
	if applied_dmg <= 0.0 or victim_actor_id == "":
		return
	var nm := _net()
	if nm == null:
		return
	var is_non_bullet_hit: bool = is_crush or weapon_id in ["debris", "crush", "falling_debris", "explosion", "demolition_bomb", "bomb"]

	# Case 1: Victim is Host local player ("peer_1" or "player")
	if is_instance_valid(player) and (victim_actor_id == player.actor_id or victim_actor_id == "peer_1"):
		if not player.is_alive():
			return
		if _is_friendly_fire_blocked(attacker_id, attacker_team, player.actor_id, player.team, weapon_id):
			return
		var new_hp := maxf(0.0, player.hp - applied_dmg)
		_peer_last_damage_elapsed[1] = 0.0
		_host_last_synced_hp = new_hp
		player.apply_authoritative_damage(applied_dmg, new_hp, player.max_hp, weapon_id, attacker_id, attacker_name, hit_pos, impulse, is_headshot)
		nm.call("broadcast_actor_damaged", player.actor_id, applied_dmg, new_hp, player.max_hp, hit_pos, attacker_id, attacker_name, weapon_id, is_headshot)
		if new_hp <= 0.0:
			_host_finalize_actor_kill(player.actor_id, player.actor_name, player.team, attacker_id, attacker_name, attacker_team, weapon_id, is_headshot, is_crush)
		return

	# Case 2: Victim is a Remote Human Client ("peer_<id>")
	var vpid := _peer_id_from_actor(victim_actor_id)
	if vpid > 1:
		var peers_dict: Dictionary = nm.get("peers")
		if not peers_dict.has(vpid):
			return
		var vp: Dictionary = peers_dict[vpid]
		if not bool(vp.get("alive", true)):
			return
		var v_team: String = str(vp.get("team", "red"))
		var v_name: String = str(vp.get("name", "玩家_%d" % vpid))
		if _is_friendly_fire_blocked(attacker_id, attacker_team, victim_actor_id, v_team, weapon_id):
			return

		var cur_hp := float(vp.get("hp", 100.0))
		var max_hp_v := float(vp.get("max_hp", 100.0))
		var new_hp := maxf(0.0, cur_hp - applied_dmg)
		vp["hp"] = new_hp
		vp["alive"] = new_hp > 0.0
		_peer_last_damage_elapsed[vpid] = 0.0
		_peer_last_synced_hp[vpid] = new_hp

		var rp_node: Node = null
		if _remote_players.has(vpid) and is_instance_valid(_remote_players[vpid]) and _remote_players[vpid] is RemotePlayerScript:
			var rp := _remote_players[vpid] as RemotePlayerScript
			rp.apply_network_damage(applied_dmg, new_hp, max_hp_v, hit_pos, is_headshot)
			rp_node = rp

		nm.call("broadcast_actor_damaged", victim_actor_id, applied_dmg, new_hp, max_hp_v, hit_pos, attacker_id, attacker_name, weapon_id, is_headshot)

		# Give Host floating damage number & hitmarker+SFX feedback once when Host scored the hit
		if attacker_id == "peer_1":
			var ev := get_node_or_null("/root/GameEvents")
			if ev != null:
				ev.emit_signal("actor_damaged", rp_node, applied_dmg, hit_pos, player, weapon_id, is_headshot)
				if is_non_bullet_hit:
					var victim_killed: bool = new_hp <= 0.0
					ev.emit_signal("hit_marker_triggered", is_headshot, victim_killed, applied_dmg)
					ev.emit_signal("sfx_requested", "kill_confirm" if victim_killed else "hitmarker", Vector3.ZERO, -3.5, 1.0)

		if new_hp <= 0.0:
			_host_finalize_actor_kill(victim_actor_id, v_name, v_team, attacker_id, attacker_name, attacker_team, weapon_id, is_headshot, is_crush)
		return

	# Case 3: Victim is a Host-Authoritative AI Bot
	if is_instance_valid(bot_manager):
		var bot := bot_manager.find_bot_by_actor_id(victim_actor_id)
		if is_instance_valid(bot) and bot.is_alive():
			if _is_friendly_fire_blocked(attacker_id, attacker_team, bot.actor_id, bot.team, weapon_id):
				return
			var victim_killed: bool = bool(bot.take_damage(applied_dmg, weapon_id, attacker_id, attacker_name, hit_pos, impulse, is_headshot))
			if attacker_id == "peer_1" and is_non_bullet_hit:
				var ev := get_node_or_null("/root/GameEvents")
				if ev != null:
					ev.emit_signal("hit_marker_triggered", is_headshot, victim_killed, applied_dmg)
					ev.emit_signal("sfx_requested", "kill_confirm" if victim_killed else "hitmarker", Vector3.ZERO, -3.5, 1.0)


func _host_finalize_actor_kill(
	victim_actor_id: String,
	victim_name: String,
	victim_team_str: String,
	killer_id: String,
	killer_name: String,
	killer_team_str: String,
	weapon_id: String,
	is_headshot: bool,
	is_crush: bool
) -> void:
	var nm := _net()
	if nm == null:
		return
	var v_tid: int = _team_str_to_int(victim_team_str)
	var k_tid: int = _team_str_to_int(killer_team_str)

	# Broadcast kill (also increments peer kills/deaths inside NetworkManager.peers!)
	nm.call("broadcast_actor_killed", victim_actor_id, victim_name, v_tid, killer_id, killer_name, k_tid, weapon_id, is_headshot, is_crush)

	var ev := get_node_or_null("/root/GameEvents")
	if ev != null:
		# When local Host player died, PlayerController._on_death() already emitted actor_killed & player_died!
		var is_local_host_victim := is_instance_valid(player) and (victim_actor_id == player.actor_id or victim_actor_id == "peer_1" or victim_actor_id == "player")
		if not is_local_host_victim:
			ev.emit_signal("actor_killed", victim_name, v_tid, killer_name, k_tid, weapon_id, is_headshot, is_crush)
			ev.emit_signal("killfeed_entry", killer_name, victim_name, weapon_id, is_headshot, is_crush)

	nm.call("broadcast_score_update", team_scores, _build_leaderboard_rows(), match_time_remaining)


func _on_net_actor_damaged_received(
	victim_actor_id: String,
	amount: float,
	new_hp: float,
	max_hp: float,
	hit_pos: Vector3,
	attacker_id: String,
	attacker_name: String,
	weapon_id: String,
	is_headshot: bool
) -> void:
	if not in_match or not _is_client():
		return
	var nm := _net()
	if nm == null:
		return
	var local_aid: String = str(nm.call("get_local_actor_id"))
	var victim_node: Variant = null

	if victim_actor_id == local_aid and is_instance_valid(player):
		player.apply_authoritative_damage(amount, new_hp, max_hp, weapon_id, attacker_id, attacker_name, hit_pos, Vector3.ZERO, is_headshot)
		victim_node = player
	else:
		var vpid := _peer_id_from_actor(victim_actor_id)
		if vpid > 0 and _remote_players.has(vpid) and is_instance_valid(_remote_players[vpid]) and _remote_players[vpid] is RemotePlayerScript:
			var rp := _remote_players[vpid] as RemotePlayerScript
			rp.apply_network_damage(amount, new_hp, max_hp, hit_pos, is_headshot)
			victim_node = rp
		elif is_instance_valid(bot_manager):
			bot_manager.apply_network_bot_damage(victim_actor_id, amount, new_hp, max_hp, hit_pos, attacker_id, attacker_name, weapon_id, is_headshot)
			victim_node = bot_manager.find_bot_by_actor_id(victim_actor_id)

	# Show floating damage numbers & authoritative hitmarker/SFX on Client when local Client dealt the damage!
	if attacker_id == local_aid and victim_actor_id != local_aid:
		var ev := get_node_or_null("/root/GameEvents")
		if ev != null:
			ev.emit_signal("actor_damaged", victim_node, amount, hit_pos, player, weapon_id, is_headshot)
			var is_killed: bool = new_hp <= 0.0
			var is_non_bullet_hit: bool = weapon_id in ["debris", "crush", "falling_debris", "explosion", "demolition_bomb", "bomb"]
			if is_non_bullet_hit:
				ev.emit_signal("hit_marker_triggered", is_headshot, is_killed, amount)
				ev.emit_signal("sfx_requested", "kill_confirm" if is_killed else "hitmarker", Vector3.ZERO, -3.5, 1.0)


func _host_process_mp_health_regen(delta: float) -> void:
	var nm := _net()
	if nm == null or not _is_host() or not in_match or match_ended_flag:
		return
	_health_sync_accum += delta
	var should_push: bool = (_health_sync_accum >= HEALTH_SYNC_INTERVAL)
	if should_push:
		_health_sync_accum = 0.0

	var peers_dict: Dictionary = nm.get("peers")

	# 1. Host local player (peer 1): PlayerController runs 5.0s -> 12 HP/s regen; sync increases to Clients!
	if is_instance_valid(player) and peers_dict.has(1):
		var hp_rec: Dictionary = peers_dict[1]
		hp_rec["hp"] = player.hp
		hp_rec["max_hp"] = player.max_hp
		hp_rec["alive"] = player.is_alive()
		if player.is_alive():
			if player.hp < _host_last_synced_hp - 0.05:
				_host_last_synced_hp = player.hp
			elif player.hp > _host_last_synced_hp + 0.05:
				var reached_full: bool = (player.hp >= player.max_hp - 0.01)
				if reached_full or should_push:
					_host_last_synced_hp = player.hp
					nm.call("broadcast_actor_health", "peer_1", player.hp, player.max_hp, reached_full)

	# 2. Remote Clients (peer_id > 1): Host-authoritative 5.0s delay -> 12.0 HP/s regeneration!
	for raw_pid in peers_dict.keys():
		var pid: int = int(raw_pid)
		if pid <= 1:
			continue
		var p: Dictionary = peers_dict[raw_pid]
		if not bool(p.get("alive", true)):
			_peer_last_damage_elapsed[pid] = 0.0
			continue
		var cur_hp: float = float(p.get("hp", 100.0))
		var max_hp_v: float = float(p.get("max_hp", 100.0))
		if cur_hp >= max_hp_v - 0.01:
			_peer_last_damage_elapsed[pid] = 0.0
			continue
		var elapsed: float = float(_peer_last_damage_elapsed.get(pid, 0.0)) + delta
		_peer_last_damage_elapsed[pid] = elapsed
		if elapsed < _health_regen_delay:
			continue
		var new_hp: float = minf(max_hp_v, cur_hp + _health_regen_rate * delta)
		p["hp"] = new_hp
		if _remote_players.has(pid) and is_instance_valid(_remote_players[pid]) and (_remote_players[pid] is RemotePlayerScript):
			(_remote_players[pid] as RemotePlayerScript).set_network_health(new_hp, true, max_hp_v)
		var reached_full: bool = (new_hp >= max_hp_v - 0.01)
		var last_pushed: float = float(_peer_last_synced_hp.get(pid, cur_hp))
		if reached_full or (should_push and new_hp > last_pushed + 0.05):
			_peer_last_synced_hp[pid] = new_hp
			nm.call("broadcast_actor_health", "peer_%d" % pid, new_hp, max_hp_v, reached_full)


func _on_net_actor_health_received(actor_id: String, new_hp: float, max_hp_v: float) -> void:
	if not in_match or not _is_client():
		return
	var nm := _net()
	if nm == null:
		return
	var local_aid: String = str(nm.call("get_local_actor_id"))
	if actor_id == local_aid and is_instance_valid(player):
		if player.has_method("set_authoritative_health"):
			player.call("set_authoritative_health", new_hp, max_hp_v)
	else:
		var pid := _peer_id_from_actor(actor_id)
		if pid > 0 and _remote_players.has(pid) and is_instance_valid(_remote_players[pid]) and (_remote_players[pid] is RemotePlayerScript):
			var rp := _remote_players[pid] as RemotePlayerScript
			rp.set_network_health(new_hp, rp.alive, max_hp_v)


func _on_net_actor_killed_received(
	victim_actor_id: String,
	victim_name: String,
	victim_team: int,
	killer_id: String,
	killer_name: String,
	killer_team: int,
	weapon_id: String,
	is_headshot: bool,
	is_debris_crush: bool
) -> void:
	if not in_match or not _is_client():
		return
	var nm := _net()
	if nm == null:
		return
	var local_aid: String = str(nm.call("get_local_actor_id"))

	if victim_actor_id == local_aid:
		if is_instance_valid(player) and player.is_alive():
			player.apply_authoritative_damage(player.hp, 0.0, player.max_hp, weapon_id, killer_id, killer_name, player.global_position, Vector3.ZERO, is_headshot)
		if not _player_dead:
			_on_player_died(killer_name, weapon_id)
	else:
		var vpid := _peer_id_from_actor(victim_actor_id)
		if vpid > 0 and _remote_players.has(vpid) and is_instance_valid(_remote_players[vpid]):
			(_remote_players[vpid] as RemotePlayerScript).set_network_health(0.0, false)
		elif is_instance_valid(bot_manager):
			bot_manager.apply_network_bot_kill(victim_actor_id, killer_id, killer_name, killer_team, weapon_id, is_headshot, is_debris_crush)

	var ev := get_node_or_null("/root/GameEvents")
	if ev != null:
		# When local Client player died, PlayerController._on_death() already emitted actor_killed & player_died!
		if victim_actor_id != local_aid:
			ev.emit_signal("actor_killed", victim_name, victim_team, killer_name, killer_team, weapon_id, is_headshot, is_debris_crush)
			ev.emit_signal("killfeed_entry", killer_name, victim_name, weapon_id, is_headshot, is_debris_crush)


func _on_net_score_updated(synced_scores: Dictionary, leaderboard: Array, time_rem: float) -> void:
	if not in_match or not _is_client():
		return
	team_scores = synced_scores.duplicate(true)
	match_time_remaining = time_rem
	var ev := get_node_or_null("/root/GameEvents")
	if ev != null:
		ev.emit_signal("score_updated", team_scores, leaderboard)


func _on_net_respawn_requested(peer_id: int) -> void:
	if not _is_host() or not in_match or match_ended_flag:
		return
	var nm := _net()
	if nm == null:
		return
	_peer_last_damage_elapsed[peer_id] = 0.0
	_peer_last_synced_hp[peer_id] = _GameConfig.PLAYER_MAX_HP
	if peer_id == 1:
		_host_last_synced_hp = _GameConfig.PLAYER_MAX_HP
	var pinfo: Dictionary = nm.call("get_peer_info", peer_id)
	var team_str := str(pinfo.get("team", "blue"))
	var sp := _pick_safe_respawn_for_team(team_str)
	nm.call("broadcast_player_respawn", peer_id, sp["pos"], float(sp["yaw"]))


func _on_net_player_respawned(peer_id: int, pos: Vector3, yaw: float) -> void:
	if not in_match:
		return
	var nm := _net()
	if nm == null:
		return
	_peer_last_damage_elapsed[peer_id] = 0.0
	_peer_last_synced_hp[peer_id] = _GameConfig.PLAYER_MAX_HP
	if peer_id == int(nm.call("get_local_peer_id")):
		if peer_id == 1:
			_host_last_synced_hp = _GameConfig.PLAYER_MAX_HP
		_player_dead = false
		_death_elapsed = 0.0
		_player_respawn_timer = -1.0
		if is_instance_valid(player):
			player.respawn(pos, yaw)
		_push_live_hud_telemetry(0.0)
	elif _remote_players.has(peer_id) and is_instance_valid(_remote_players[peer_id]):
		(_remote_players[peer_id] as RemotePlayerScript).respawn_at(pos, yaw)


func _on_net_bullet_vfx_received(
	shooter_id: String,
	muzzle: Vector3,
	hit_pos: Vector3,
	normal: Vector3,
	surface: String,
	weapon_id: String
) -> void:
	if not in_match:
		return
	if is_instance_valid(vfx_manager):
		vfx_manager.spawn_bullet_tracer(muzzle, hit_pos, weapon_id == "sniper" or weapon_id == "shotgun")
		if surface != "sky":
			vfx_manager.spawn_impact(hit_pos, normal, surface, 1.25 if weapon_id == "sniper" else 0.9, false)
	var ev := get_node_or_null("/root/GameEvents")
	if ev != null:
		var sfx_id := "sniper_fire" if (weapon_id == "sniper" or weapon_id == "shotgun") else "rifle_fire"
		ev.emit_signal("sfx_requested", sfx_id, muzzle, -5.0, randf_range(0.95, 1.06))

	var spid := _peer_id_from_actor(shooter_id)
	if spid > 0 and _remote_players.has(spid) and is_instance_valid(_remote_players[spid]):
		(_remote_players[spid] as RemotePlayerScript).trigger_muzzle_flash()
	elif is_instance_valid(bot_manager):
		var b := bot_manager.find_bot_by_actor_id(shooter_id)
		if is_instance_valid(b) and b.has_method("trigger_network_muzzle_flash"):
			b.call("trigger_network_muzzle_flash")


func _on_net_magic_orb_received(
	origin: Vector3,
	dir: Vector3,
	owner_id: String,
	owner_name: String,
	team: String,
	orb_seed: int
) -> void:
	if not in_match:
		return
	# Spawn purely cosmetic straight-line orb so remote peers see it without double-exploding!
	StraightBombScript.spawn_straight_bomb(self, origin, dir, owner_id, owner_name, team, [], null, orb_seed, true)
	var ev := get_node_or_null("/root/GameEvents")
	if ev != null:
		ev.emit_signal("sfx_requested", "magic_cast", origin, -4.0, 1.0)


func _on_net_match_ended(winner_team_str: String, summary: Dictionary) -> void:
	if not _is_client() or match_ended_flag:
		return
	var w_tid: int = _GameConfig.TEAM_DEFENDERS if winner_team_str == "blue" else _GameConfig.TEAM_RAIDERS
	var client_summary: Dictionary = summary.duplicate(true)
	var mode_str := str(client_summary.get("mode", current_settings.get("mode", "tdm"))).to_lower()
	if is_instance_valid(player):
		if mode_str == "tdm":
			var my_tid: int = _GameConfig.TEAM_DEFENDERS if player.team == "blue" else _GameConfig.TEAM_RAIDERS
			client_summary["player_won"] = (my_tid == w_tid)
		else:
			var lb: Array = client_summary.get("leaderboard", [])
			client_summary["player_won"] = (not lb.is_empty() and str((lb[0] as Dictionary).get("id", "")) == player.actor_id)
		var nm := _net()
		if nm != null:
			var my_info: Dictionary = nm.call("get_peer_info", int(nm.call("get_local_peer_id")))
			client_summary["player_kills"] = int(my_info.get("kills", player_kills))
			client_summary["player_deaths"] = int(my_info.get("deaths", player_deaths))
	_finalize_local_match_end(w_tid, client_summary)


static func _peer_id_from_actor(actor_id: String) -> int:
	if actor_id.begins_with("peer_"):
		var s := actor_id.substr(5)
		if s.is_valid_int():
			return s.to_int()
	return 0


# ---------------------------------------------------------------------------
# Leaderboard & Victory Conditions
# ---------------------------------------------------------------------------
func _build_leaderboard_rows() -> Array:
	var mode_str := str(current_settings.get("mode", "tdm")).to_lower()
	var rows: Array = []
	var nm := _net()

	if nm != null and bool(nm.call("is_multiplayer")):
		var my_id: int = int(nm.call("get_local_peer_id"))
		var peers_dict: Dictionary = nm.get("peers")
		for raw_pid in peers_dict.keys():
			var pid: int = int(raw_pid)
			var p: Dictionary = peers_dict[raw_pid]
			var p_team: String = str(p.get("team", "ffa" if mode_str == "ffa" else "blue"))
			var k_cnt: int = int(p.get("kills", 0))
			var d_cnt: int = int(p.get("deaths", 0))
			rows.append({
				"id": str(p.get("actor_id", "peer_%d" % pid)),
				"name": str(p.get("name", "玩家_%d" % pid)),
				"team": p_team,
				"team_id": _team_str_to_int(p_team),
				"kills": k_cnt,
				"deaths": d_cnt,
				"crush_kills": player_crush_kills if pid == my_id else 0,
				"ping_ms": int(p.get("ping_ms", 0)),
				"score": k_cnt * 100,
				"is_player": (pid == my_id),
			})
	else:
		rows.append({
			"id": "player",
			"name": player.actor_name if player != null else _resolve_local_nickname(),
			"team": "ffa" if mode_str == "ffa" else "blue",
			"team_id": -1 if mode_str == "ffa" else _GameConfig.TEAM_DEFENDERS,
			"kills": player_kills,
			"deaths": player_deaths,
			"crush_kills": player_crush_kills,
			"score": player_kills * 100 + player_crush_kills * 50,
			"is_player": true,
		})

	if bot_manager != null:
		for b_row in bot_manager.get_score_rows():
			var row_copy: Dictionary = (b_row as Dictionary).duplicate()
			row_copy["crush_kills"] = int(row_copy.get("crush_kills", 0))
			row_copy["score"] = int(row_copy.get("kills", 0)) * 100
			row_copy["is_player"] = false
			rows.append(row_copy)

	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a.get("kills", 0)) != int(b.get("kills", 0)):
			return int(a.get("kills", 0)) > int(b.get("kills", 0))
		return int(a.get("deaths", 0)) < int(b.get("deaths", 0))
	)
	return rows


func _check_victory_condition() -> void:
	if not in_match or match_ended_flag or _is_client():
		return
	var target: int = maxi(1, int(current_settings.get("target_score", current_settings.get("target_kills", 25))))
	var mode_str := str(current_settings.get("mode", "tdm")).to_lower()
	if mode_str == "tdm":
		var blue_score := int(team_scores.get(_GameConfig.TEAM_DEFENDERS, 0))
		var red_score := int(team_scores.get(_GameConfig.TEAM_RAIDERS, 0))
		if blue_score >= target:
			_end_match(_GameConfig.TEAM_DEFENDERS, true, "科大蓝队 %d : %d 突袭红队" % [blue_score, red_score])
		elif red_score >= target:
			_end_match(_GameConfig.TEAM_RAIDERS, false, "科大蓝队 %d : %d 突袭红队" % [blue_score, red_score])
	else:
		var rows := _build_leaderboard_rows()
		if not rows.is_empty() and int(rows[0].get("kills", 0)) >= target:
			var leader: Dictionary = rows[0]
			var p_won := bool(leader.get("is_player", false))
			_end_match(
				_GameConfig.TEAM_DEFENDERS if p_won else _GameConfig.TEAM_RAIDERS,
				p_won,
				"冠军: %s (%d 击杀)" % [str(leader.get("name", "")), int(leader.get("kills", 0))]
			)


func _finish_match_by_score() -> void:
	if _is_client():
		return
	var mode_str := str(current_settings.get("mode", "tdm")).to_lower()
	if mode_str == "tdm":
		var b := int(team_scores.get(_GameConfig.TEAM_DEFENDERS, 0))
		var r := int(team_scores.get(_GameConfig.TEAM_RAIDERS, 0))
		_end_match(
			_GameConfig.TEAM_DEFENDERS if b >= r else _GameConfig.TEAM_RAIDERS,
			b >= r,
			"时间到 · 蓝 %d : %d 红" % [b, r]
		)
	else:
		var rows := _build_leaderboard_rows()
		var p_won := (not rows.is_empty() and bool(rows[0].get("is_player", false)))
		_end_match(
			_GameConfig.TEAM_DEFENDERS if p_won else _GameConfig.TEAM_RAIDERS,
			p_won,
			"时间到 · 个人击杀 %d" % player_kills
		)


func _end_match(winner_team: int, player_won: bool, score_text: String) -> void:
	if match_ended_flag:
		return
	var destroyed_cnt: int = campus_world.destruction_system.get_destroyed_block_count() if campus_world != null and campus_world.destruction_system != null else 0
	var summary: Dictionary = {
		"mode": str(current_settings.get("mode", "tdm")),
		"player_won": player_won,
		"score_text": score_text,
		"player_kills": player_kills,
		"player_deaths": player_deaths,
		"player_crush_kills": player_crush_kills,
		"blocks_destroyed": destroyed_cnt,
		"leaderboard": _build_leaderboard_rows(),
	}
	var nm := _net()
	if nm != null and bool(nm.call("is_host")):
		var w_str := "blue" if winner_team == _GameConfig.TEAM_DEFENDERS else "red"
		nm.call("broadcast_match_ended", w_str, summary)
	_finalize_local_match_end(winner_team, summary)


func _finalize_local_match_end(winner_team: int, summary: Dictionary) -> void:
	if match_ended_flag:
		return
	match_ended_flag = true
	in_match = false
	is_match_paused = false
	get_tree().paused = false
	if player != null:
		player.set_input_enabled(false)
	if bot_manager != null:
		bot_manager.set_combat_enabled(false)

	var ev := get_node_or_null("/root/GameEvents")
	if ev != null:
		ev.emit_signal("match_ended", winner_team, summary)
	elif game_hud != null:
		game_hud.show_match_result(winner_team, summary)


# ---------------------------------------------------------------------------
# Signal Handlers
# ---------------------------------------------------------------------------
func _on_hud_start_match_requested(settings: Dictionary) -> void:
	start_match(settings)


func _on_hud_resume_requested() -> void:
	set_match_paused(false)


func _on_hud_restart_match_requested() -> void:
	restart_match()


func _on_hud_return_to_menu_requested() -> void:
	return_to_menu()


func _on_hud_quit_requested() -> void:
	var nm := _net()
	if nm != null:
		nm.call("leave_room", false)
	get_tree().quit(0)


func _on_hud_sensitivity_changed(val: float) -> void:
	var cfg_node := get_node_or_null("/root/GameConfig")
	if cfg_node != null:
		var ms: Dictionary = cfg_node.get("match_settings")
		ms["mouse_sensitivity"] = val


func _on_hud_volume_changed(linear: float) -> void:
	if audio_manager != null:
		audio_manager.set_master_volume(linear)


func _on_hud_mute_toggled(muted: bool) -> void:
	if audio_manager != null:
		audio_manager.set_muted(muted)


func _on_hud_graphics_preset_changed(preset: String) -> void:
	if is_instance_valid(atmosphere):
		atmosphere.set_graphics_preset(preset)
	if is_instance_valid(vfx_manager):
		vfx_manager.set_graphics_preset(preset)
	var ev := get_node_or_null("/root/GameEvents")
	if ev != null and ev.has_signal("graphics_preset_changed"):
		ev.emit_signal("graphics_preset_changed", preset)


func _on_camera_mode_changed(_is_third_person: bool) -> void:
	if is_instance_valid(vfx_manager) and is_instance_valid(player):
		vfx_manager.attach_shake_camera(player.get_active_camera())


func _on_player_died(killer_name: String, weapon_id: String) -> void:
	if not in_match or match_ended_flag:
		return
	_player_dead = true
	_death_elapsed = 0.0
	_player_respawn_timer = _GameConfig.RESPAWN_DELAY
	_last_killer_name = killer_name
	_last_kill_source = weapon_id
	var ev := get_node_or_null("/root/GameEvents")
	if ev != null:
		ev.emit_signal("killfeed_entry", killer_name, player.actor_name if is_instance_valid(player) else _resolve_local_nickname(), weapon_id, false, weapon_id == "debris")
	_push_live_hud_telemetry(0.0)


func _on_player_nickname_changed(new_name: String) -> void:
	var clean := _PlayerProfileScript.sanitize_nickname(new_name)
	_update_window_title_for_nick(clean)
	if is_instance_valid(player):
		player.actor_name = clean
	if in_match:
		var ev := get_node_or_null("/root/GameEvents")
		if ev != null:
			ev.emit_signal("score_updated", team_scores, _build_leaderboard_rows())


func _on_net_peer_renamed(peer_id: int, new_name: String) -> void:
	var clean := _PlayerProfileScript.sanitize_nickname(new_name)
	var nm := _net()
	var local_pid := int(nm.call("get_local_peer_id")) if nm != null else 1
	if peer_id == local_pid:
		_update_window_title_for_nick(clean)
		if is_instance_valid(player):
			player.actor_name = clean
	elif _remote_players.has(peer_id) and is_instance_valid(_remote_players[peer_id]) and (_remote_players[peer_id] is RemotePlayerScript):
		(_remote_players[peer_id] as RemotePlayerScript).set_nickname(clean)
	if in_match:
		var ev := get_node_or_null("/root/GameEvents")
		if ev != null:
			ev.emit_signal("score_updated", team_scores, _build_leaderboard_rows())


func _on_actor_killed(
	victim_name: String,
	_victim_team: int,
	killer_name: String,
	killer_team: int,
	_weapon_id: String,
	_is_headshot: bool,
	is_debris_crush: bool
) -> void:
	if not in_match or match_ended_flag:
		return

	var p_name: String = player.actor_name if player != null else _resolve_local_nickname()
	var mode_str := str(current_settings.get("mode", "tdm")).to_lower()

	if victim_name == p_name:
		player_deaths += 1
	if killer_name == p_name and victim_name != p_name:
		player_kills += 1
		if is_debris_crush:
			player_crush_kills += 1

	# Clients receive authoritative team_scores via _on_net_score_updated
	if not _is_client():
		if mode_str == "tdm":
			if killer_team == _GameConfig.TEAM_DEFENDERS:
				team_scores[_GameConfig.TEAM_DEFENDERS] = int(team_scores[_GameConfig.TEAM_DEFENDERS]) + 1
				team_scores["blue"] = team_scores[_GameConfig.TEAM_DEFENDERS]
			elif killer_team == _GameConfig.TEAM_RAIDERS:
				team_scores[_GameConfig.TEAM_RAIDERS] = int(team_scores[_GameConfig.TEAM_RAIDERS]) + 1
				team_scores["red"] = team_scores[_GameConfig.TEAM_RAIDERS]
		team_scores["player"] = player_kills

		var ev := get_node_or_null("/root/GameEvents")
		if ev != null:
			ev.emit_signal("score_updated", team_scores, _build_leaderboard_rows())
		if _is_host():
			var nm := _net()
			if nm != null:
				nm.call("broadcast_score_update", team_scores, _build_leaderboard_rows(), match_time_remaining)

		_check_victory_condition()


# ---------------------------------------------------------------------------
# Automated Native RTX 5060 Forward+ QA Driver Hook
# Supports: --qa-capture, --qa-stress, --qa-v2, --qa-v3, --qa-script <res:// or abs path>
# ---------------------------------------------------------------------------
func _check_and_launch_qa_driver() -> void:
	var combined_args: PackedStringArray = PackedStringArray()
	combined_args.append_array(OS.get_cmdline_user_args())
	combined_args.append_array(OS.get_cmdline_args())

	var qa_path := ""
	for i in range(combined_args.size()):
		var a := combined_args[i]
		if a == "--qa-script" and i + 1 < combined_args.size():
			qa_path = combined_args[i + 1]
			break
		elif a == "--qa-v3":
			qa_path = "res://scripts/qa/upgrade_v3_qa.gd"
			break
		elif a == "--qa-v2":
			qa_path = "res://scripts/qa/upgrade_v2_qa.gd" if ResourceLoader.exists("res://scripts/qa/upgrade_v2_qa.gd") else "res://scripts/qa/upgrade_qa.gd"
			break
		elif a == "--qa-stress":
			qa_path = "res://scripts/qa/stress_and_ads_qa.gd"
			break
		elif a == "--qa-capture":
			qa_path = "res://scripts/qa/qa_runner.gd"

	if qa_path == "":
		return

	_qa_mode = true
	if is_instance_valid(game_hud):
		game_hud.auto_quit_on_button = false

	var qa_script: GDScript = null
	if ResourceLoader.exists(qa_path):
		qa_script = load(qa_path) as GDScript
	elif FileAccess.file_exists(qa_path):
		var dyn := GDScript.new()
		dyn.source_code = FileAccess.get_file_as_string(qa_path)
		if dyn.reload() == OK:
			qa_script = dyn
	if qa_script == null:
		push_warning("[Main] QA flag requested, but %s could not be loaded." % qa_path)
		return
	var qa_node: Node = qa_script.new()
	qa_node.name = "QARunner"
	qa_node.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(qa_node)
	if qa_node.has_method("run_qa"):
		qa_node.call_deferred("run_qa", self)
	elif qa_node.has_method("run_stress_qa"):
		qa_node.call_deferred("run_stress_qa", self)

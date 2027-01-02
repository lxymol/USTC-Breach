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
const DominationManagerScript := preload("res://scripts/world/domination_manager.gd")
const SupplyDropManagerScript := preload("res://scripts/world/supply_drop_manager.gd")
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
var domination_manager: DominationManagerScript = null
var supply_drop_manager: SupplyDropManagerScript = null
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

# Plan 2: Domination, Supply Drops, Overdrive Buffs, Multi-Kill & Post-Match MVP Stats
var _actor_buffs: Dictionary = {} # actor_id: String -> { "id": String, "rem": float, "shield": float }
var _actor_stats: Dictionary = {} # actor_id: String -> per-actor match statistics
var _last_hit_pierced_glass: Dictionary = {} # victim_actor_id: String -> bool
var _last_drop_callout_seq: int = -1
var _last_drop_callout_state: String = ""
var _last_opened_drop_seq: int = -1
var _last_hud_buff_id: String = ""
var _last_hud_buff_shield: float = -1.0
var _client_active_buff_id: String = ""
var _supply_drop_initialized: bool = false
var _match_elapsed_sec: float = 0.0
var _bot_context_sync_accum: float = 0.0
var _updraft_minimap_pushed: bool = false
var _last_destruction_actor_id: String = ""
var _last_destruction_time: float = -10.0
var _method_arg_cache: Dictionary = {}
var _hud_slow_sync_accum: float = 0.05
var _cached_loc_name: String = "郭沫若广场"
var _cached_minimap_entities: Array = []
var _cached_destroyed_cnt: int = 0
var _cached_crater_cnt: int = 0
var _cached_collapsed_cnt: int = 0
var _cached_ping_ms: int = 0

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
	_teardown_domination_manager(true)
	if is_instance_valid(supply_drop_manager):
		if supply_drop_manager.has_method("cleanup"):
			supply_drop_manager.call("cleanup")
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


func _apply_runtime_window_icon() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var tex: Variant = ResourceLoader.load("res://assets/ui/ustc_emblem.png")
	if tex is Texture2D:
		var img: Image = (tex as Texture2D).get_image()
		if img != null and not img.is_empty():
			if img.is_compressed():
				img.decompress()
			if img.has_mipmaps():
				img.clear_mipmaps()
			if img.get_format() != Image.FORMAT_RGBA8:
				img.convert(Image.FORMAT_RGBA8)
			if img.get_width() > 256 or img.get_height() > 256:
				img.resize(128, 128, Image.INTERPOLATE_LANCZOS)
			DisplayServer.set_icon(img)


func _apply_window_cli_flags() -> void:
	if DisplayServer.get_name() == "headless":
		return
	_apply_runtime_window_icon()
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
	_sync_minimap_updraft_vents()

	# 7b. Dynamic Quantum Supply Drop Manager (Host-authoritative + Client idempotent sync)
	supply_drop_manager = SupplyDropManagerScript.new()
	supply_drop_manager.name = "SupplyDropManager"
	supply_drop_manager.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(supply_drop_manager)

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
		if game_hud.has_signal("sandbox_restore_requested") and not game_hud.is_connected("sandbox_restore_requested", sandbox_restore_campus):
			game_hud.connect("sandbox_restore_requested", sandbox_restore_campus)
		if game_hud.has_signal("sandbox_collapse_requested") and not game_hud.is_connected("sandbox_collapse_requested", sandbox_trigger_wing_collapse):
			game_hud.connect("sandbox_collapse_requested", sandbox_trigger_wing_collapse)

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
		if ev.has_signal("explosion_requested") and not ev.is_connected("explosion_requested", _on_game_explosion_requested):
			ev.connect("explosion_requested", _on_game_explosion_requested)
		if ev.has_signal("actor_damaged") and not ev.is_connected("actor_damaged", _on_game_actor_damaged):
			ev.connect("actor_damaged", _on_game_actor_damaged)
		if ev.has_signal("weapon_fired") and not ev.is_connected("weapon_fired", _on_game_weapon_fired):
			ev.connect("weapon_fired", _on_game_weapon_fired)
		if ev.has_signal("bomb_detonated") and not ev.is_connected("bomb_detonated", _on_game_bomb_detonated):
			ev.connect("bomb_detonated", _on_game_bomb_detonated)
		if ev.has_signal("blocks_destroyed") and not ev.is_connected("blocks_destroyed", _on_game_blocks_destroyed):
			ev.connect("blocks_destroyed", _on_game_blocks_destroyed)
		if ev.has_signal("building_collapsed") and not ev.is_connected("building_collapsed", _on_game_building_collapsed):
			ev.connect("building_collapsed", _on_game_building_collapsed)
		if ev.has_signal("building_collapsed_directional") and not ev.is_connected("building_collapsed_directional", _on_game_building_collapsed_directional):
			ev.connect("building_collapsed_directional", _on_game_building_collapsed_directional)

	if is_instance_valid(campus_world) and is_instance_valid(campus_world.destruction_system):
		var ds_c: Object = campus_world.destruction_system
		_safe_connect(ds_c, "wing_stress_warning", _on_wing_stress_warning)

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
		_safe_connect(nm, "net_explosion_received", _on_net_explosion_received_for_props)
		_safe_connect(nm, "net_match_ended", _on_net_match_ended)


func _disconnect_signals() -> void:
	if is_instance_valid(game_hud):
		if game_hud.has_signal("sandbox_restore_requested") and game_hud.is_connected("sandbox_restore_requested", sandbox_restore_campus):
			game_hud.disconnect("sandbox_restore_requested", sandbox_restore_campus)
		if game_hud.has_signal("sandbox_collapse_requested") and game_hud.is_connected("sandbox_collapse_requested", sandbox_trigger_wing_collapse):
			game_hud.disconnect("sandbox_collapse_requested", sandbox_trigger_wing_collapse)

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
		if ev.has_signal("explosion_requested") and ev.is_connected("explosion_requested", _on_game_explosion_requested):
			ev.disconnect("explosion_requested", _on_game_explosion_requested)
		if ev.has_signal("actor_damaged") and ev.is_connected("actor_damaged", _on_game_actor_damaged):
			ev.disconnect("actor_damaged", _on_game_actor_damaged)
		if ev.has_signal("weapon_fired") and ev.is_connected("weapon_fired", _on_game_weapon_fired):
			ev.disconnect("weapon_fired", _on_game_weapon_fired)
		if ev.has_signal("bomb_detonated") and ev.is_connected("bomb_detonated", _on_game_bomb_detonated):
			ev.disconnect("bomb_detonated", _on_game_bomb_detonated)
		if ev.has_signal("blocks_destroyed") and ev.is_connected("blocks_destroyed", _on_game_blocks_destroyed):
			ev.disconnect("blocks_destroyed", _on_game_blocks_destroyed)
		if ev.has_signal("building_collapsed") and ev.is_connected("building_collapsed", _on_game_building_collapsed):
			ev.disconnect("building_collapsed", _on_game_building_collapsed)
		if ev.has_signal("building_collapsed_directional") and ev.is_connected("building_collapsed_directional", _on_game_building_collapsed_directional):
			ev.disconnect("building_collapsed_directional", _on_game_building_collapsed_directional)

	if is_instance_valid(campus_world) and is_instance_valid(campus_world.destruction_system):
		var ds_d: Object = campus_world.destruction_system
		_safe_disconnect(ds_d, "wing_stress_warning", _on_wing_stress_warning)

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
		_safe_disconnect(nm, "net_explosion_received", _on_net_explosion_received_for_props)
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
	_update_campus_ambience_and_audio(delta)
	if not in_match:
		_update_menu_panoramic_camera(delta)
		return

	var mp := _is_mp()
	# In OFFLINE mode pause freezes match logic; in MULTIPLAYER simulation & network sync continue!
	if (is_match_paused and not mp) or match_ended_flag:
		return

	_match_elapsed_sec += delta

	# Match countdown timer (authoritative on Host/Offline; smooth client estimate synced every 1s)
	match_time_remaining = maxf(0.0, match_time_remaining - delta)
	if match_time_remaining <= 0.0 and not _is_client():
		_finish_match_by_score()
		return

	var actors: Array = _collect_active_actors()
	var mode_str := str(current_settings.get("mode", "tdm")).to_lower()

	# Interactive Campus Props (Energy Canister fuses & Updraft Vents)
	var ipm := _get_interactive_props_manager()
	if is_instance_valid(ipm) and ipm.has_method("tick"):
		ipm.call("tick", delta, actors)

	# Domination 3-Point Capture & Scoring (Host / Offline authoritative)
	if mode_str == "domination" and not _is_client() and is_instance_valid(domination_manager):
		var dom_res: Dictionary = domination_manager.tick(delta, actors)
		var blue_delta: int = int(dom_res.get("blue_delta", 0))
		var red_delta: int = int(dom_res.get("red_delta", 0))
		var captures: Array = dom_res.get("captures", [])
		var dom_changed: bool = false
		if blue_delta > 0:
			team_scores[_GameConfig.TEAM_DEFENDERS] = int(team_scores.get(_GameConfig.TEAM_DEFENDERS, 0)) + blue_delta
			team_scores["blue"] = team_scores[_GameConfig.TEAM_DEFENDERS]
			dom_changed = true
		if red_delta > 0:
			team_scores[_GameConfig.TEAM_RAIDERS] = int(team_scores.get(_GameConfig.TEAM_RAIDERS, 0)) + red_delta
			team_scores["red"] = team_scores[_GameConfig.TEAM_RAIDERS]
			dom_changed = true
		if not captures.is_empty():
			dom_changed = true
			for raw_cap in captures:
				if not (raw_cap is Dictionary):
					continue
				var cap := raw_cap as Dictionary
				var bonus: int = int(cap.get("bonus", 150))
				var pt_name: String = str(cap.get("point_name", cap.get("point_id", "")))
				var contribs: Array = cap.get("contributors", [])
				for raw_aid in contribs:
					var aid: String = str(raw_aid)
					if aid == "":
						continue
					var st: Dictionary = _ensure_actor_stats(aid)
					st["captures"] = int(st.get("captures", 0)) + 1
					st["objective_score"] = int(st.get("objective_score", 0)) + bonus
					if _is_local_player_actor_id(aid) and is_instance_valid(game_hud) and game_hud.has_method("show_accolade_banner"):
						game_hud.call("show_accolade_banner", "占领据点 %s" % pt_name, "+%d" % bonus)
		if dom_changed:
			_emit_local_score_updated()
			if _is_host():
				_broadcast_host_score_update()
			_check_victory_condition()
			if match_ended_flag:
				return

	# Quantum Supply Drops (Host / Offline authoritative; Client smooth visual descent)
	if is_instance_valid(supply_drop_manager):
		var drop_res: Dictionary = supply_drop_manager.tick(delta, actors, not _is_client())
		if not _is_client():
			_handle_supply_drop_event(drop_res)

	# Overdrive Buff Timers & Expiry
	_tick_actor_buffs(delta)

	# Propagate Domination & Supply Drop context to Bot AI Squad
	if not _is_client() and is_instance_valid(bot_manager) and bot_manager.has_method("set_match_context"):
		_bot_context_sync_accum += delta
		if _bot_context_sync_accum >= 0.20:
			_bot_context_sync_accum = 0.0
			_push_bot_match_context()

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
				_broadcast_host_score_update()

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

	_hud_slow_sync_accum += delta
	var refresh_slow: bool = (delta <= 0.0) or (_hud_slow_sync_accum >= 0.05)
	if refresh_slow:
		_hud_slow_sync_accum = 0.0
		_cached_loc_name = campus_world.get_location_name(p_pos) if is_instance_valid(campus_world) else "郭沫若广场"
		var entities: Array = bot_manager.get_minimap_entities() if is_instance_valid(bot_manager) else []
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
		_cached_minimap_entities = entities
		_cached_destroyed_cnt = campus_world.destruction_system.get_destroyed_block_count() if is_instance_valid(campus_world) and is_instance_valid(campus_world.destruction_system) else 0
		_cached_crater_cnt = campus_world.get_crater_count() if is_instance_valid(campus_world) and campus_world.has_method("get_crater_count") else 0
		_cached_collapsed_cnt = campus_world.destruction_system.get_collapsed_wing_count() if is_instance_valid(campus_world) and is_instance_valid(campus_world.destruction_system) and campus_world.destruction_system.has_method("get_collapsed_wing_count") else 0
		var nm := _net()
		_cached_ping_ms = int(nm.call("get_ping_ms")) if nm != null else 0

	var pull_spd: float = float(pstate.get("grapple_pull_speed", 0.0))
	if is_instance_valid(player.grapple_controller) and player.grapple_controller.has_method("get_pull_speed"):
		pull_spd = maxf(pull_spd, float(player.grapple_controller.call("get_pull_speed")))
	if is_instance_valid(audio_manager) and audio_manager.has_method("set_grapple_reel_speed"):
		audio_manager.set_grapple_reel_speed(pull_spd)

	var payload: Dictionary = {
		"player_pos": p_pos,
		"player_yaw": p_yaw,
		"minimap_entities": _cached_minimap_entities,
		"location_name": _cached_loc_name,
		"time_remaining": match_time_remaining,
		"move_speed": move_spd,
		"is_sliding": bool(pstate.get("is_sliding", false)),
		"weapon_id": str(pstate.get("weapon_id", "rifle")),
		"sniper_scope_blend": float(pstate.get("sniper_scope_blend", 0.0)),
		"skill_range": float(pstate.get("skill_aim_distance", -1.0)),
		"grapple_locked": bool(pstate.get("grapple_can_attach", false)),
		"grapple_pulling": bool(pstate.get("is_grappling", false)),
		"grapple_distance": float(pstate.get("grapple_target_dist", 0.0)),
		"grapple_pull_speed": pull_spd,
		"grapple_cooldown_ratio": float(pstate.get("grapple_cooldown_ratio", 0.0)),
		"blocks_destroyed": _cached_destroyed_cnt,
		"crater_count": _cached_crater_cnt,
		"collapsed_wings": _cached_collapsed_cnt,
		"ping_ms": _cached_ping_ms,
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

	if not _updraft_minimap_pushed:
		_sync_minimap_updraft_vents()

	if refresh_slow and str(current_settings.get("mode", "tdm")).to_lower() == "domination" and is_instance_valid(domination_manager):
		if game_hud.has_method("update_domination_status"):
			game_hud.call(
				"update_domination_status",
				domination_manager.get_points_state(),
				domination_manager.get_player_zone_status(p_pos)
			)

	_push_local_hud_buff_state()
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
	var mode_str := str(merged.get("mode", "tdm")).to_lower()
	if not settings.has("match_duration"):
		match mode_str:
			"sandbox":
				merged["match_duration"] = 1800.0
			"domination":
				merged["match_duration"] = 720.0
			_:
				merged["match_duration"] = 600.0
	if mode_str == "domination" and not settings.has("target_score") and not settings.has("target_kills"):
		merged["target_score"] = 500
		merged["target_kills"] = 500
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

	# Reset match stats, buffs & scores
	player_kills = 0
	player_deaths = 0
	player_crush_kills = 0
	_actor_buffs.clear()
	_actor_stats.clear()
	_last_hit_pierced_glass.clear()
	_last_drop_callout_seq = -1
	_last_drop_callout_state = ""
	_last_opened_drop_seq = -1
	_last_hud_buff_id = ""
	_last_hud_buff_shield = -1.0
	_client_active_buff_id = ""
	_match_elapsed_sec = 0.0
	_bot_context_sync_accum = 0.0
	_last_destruction_actor_id = ""
	_last_destruction_time = -10.0
	team_scores = {
		_GameConfig.TEAM_DEFENDERS: 0,
		_GameConfig.TEAM_RAIDERS: 0,
		"blue": 0,
		"red": 0,
		"player": 0,
	}
	match_time_remaining = float(current_settings.get("match_duration", 600.0))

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
			var pinfo: Dictionary = peers_dict[raw_pid]
			var p_aid: String = str(pinfo.get("actor_id", "peer_%d" % pid))
			var p_nick: String = str(pinfo.get("name", "玩家_%d" % pid))
			var p_team_int: int = _team_str_to_int(str(pinfo.get("team", "blue")))
			_ensure_actor_stats(p_aid, p_nick, p_team_int)
			if pid == my_id or pid <= 0:
				continue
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
		_ensure_actor_stats(player.actor_id, player.actor_name, -1 if mode_str == "ffa" else _GameConfig.TEAM_DEFENDERS)

	if is_instance_valid(player):
		if player.has_method("set_sandbox_mode"):
			player.call("set_sandbox_mode", mode_str == "sandbox")
		if player.has_method("clear_supply_buff"):
			player.call("clear_supply_buff")

	# Activate player camera & attach VFX noise shake
	if menu_camera != null:
		menu_camera.current = false
	var active_cam: Camera3D = player.get_active_camera()
	if active_cam != null:
		active_cam.current = true
	if vfx_manager != null:
		vfx_manager.attach_shake_camera(active_cam)

	# Mount or clean up DominationManager per active mode
	if mode_str == "domination":
		_ensure_domination_manager_ready()
	else:
		_teardown_domination_manager(false)

	# Setup / Reset SupplyDropManager deterministically
	var eff_drop_seed: int = _match_seed
	if eff_drop_seed == 0:
		eff_drop_seed = (int(Time.get_unix_time_from_system()) ^ int(Time.get_ticks_msec())) & 0x7FFFFFFF
		if eff_drop_seed == 0:
			eff_drop_seed = 19580922
	if is_instance_valid(supply_drop_manager):
		if not _supply_drop_initialized:
			supply_drop_manager.setup(eff_drop_seed, mode_str)
			_supply_drop_initialized = true
		else:
			supply_drop_manager.reset(eff_drop_seed, mode_str)
	_sync_minimap_supply_drop(false, Vector3.ZERO, "")
	_sync_minimap_updraft_vents()

	# Spawn AI bots (Offline or Host runs real AI; Client runs proxy mode driven by 20Hz snapshots!)
	if bot_manager != null:
		if is_net_match and _is_client():
			bot_manager.clear_bots()
			bot_manager.set_combat_enabled(false)
		else:
			bot_manager.set_combat_enabled(true)
			bot_manager.reset_bots(current_settings)
			for b in bot_manager.get_all_bots():
				if is_instance_valid(b):
					_ensure_actor_stats(str(b.actor_id), str(b.actor_name), _team_str_to_int(str(b.team)))
			_push_bot_match_context()

	in_match = true
	_sync_team_scores_metadata()
	if is_instance_valid(game_hud):
		if game_hud.has_method("set_sandbox_controls_visible"):
			game_hud.call("set_sandbox_controls_visible", mode_str == "sandbox" and not _is_client())
		_push_local_hud_buff_state(true)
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
	_actor_buffs.clear()
	_actor_stats.clear()
	_last_hit_pierced_glass.clear()
	_last_drop_callout_seq = -1
	_last_drop_callout_state = ""
	_last_opened_drop_seq = -1
	_last_hud_buff_id = ""
	_last_hud_buff_shield = -1.0
	_client_active_buff_id = ""

	_teardown_domination_manager(false)
	if is_instance_valid(supply_drop_manager):
		supply_drop_manager.cleanup()
	_sync_minimap_supply_drop(false, Vector3.ZERO, "")

	_clear_remote_players()

	if player != null:
		player.set_input_enabled(false)
		player.visible = false
		if player.has_method("set_sandbox_mode"):
			player.call("set_sandbox_mode", false)
		if player.has_method("clear_supply_buff"):
			player.call("clear_supply_buff")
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
		if game_hud.has_method("set_sandbox_controls_visible"):
			game_hud.call("set_sandbox_controls_visible", false)
		_push_local_hud_buff_state(true)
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
	_clear_actor_buff(player.actor_id)
	_last_hit_pierced_glass.erase(player.actor_id)
	var sp := _pick_safe_respawn_for_team(player.team)
	player.respawn(sp["pos"], float(sp["yaw"]))
	var mode_str := str(current_settings.get("mode", "tdm")).to_lower()
	if player.has_method("set_sandbox_mode"):
		player.call("set_sandbox_mode", mode_str == "sandbox")
	if player.has_method("clear_supply_buff"):
		player.call("clear_supply_buff")
	_push_local_hud_buff_state(true)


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
	var aid := "peer_%d" % peer_id
	_clear_actor_buff(aid)
	_last_hit_pierced_glass.erase(aid)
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
	if victim_actor_id == "__supply_drop__":
		if is_instance_valid(supply_drop_manager):
			var att_tid: int = _team_str_to_int(attacker_team)
			var open_res: Dictionary = supply_drop_manager.damage_pod(amount, attacker_id, att_tid)
			if bool(open_res.get("opened", false)):
				open_res["event"] = "opened"
				_handle_supply_drop_event(open_res)
				_broadcast_host_score_update()
			elif bool(open_res.get("hit", false)):
				_broadcast_host_score_update()
		return
	var clean_wid: String = _strip_glass_tag_for_victim(victim_actor_id, weapon_id)
	_host_apply_authoritative_damage(
		victim_actor_id, amount, clean_wid,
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
	_last_hit_pierced_glass.erase(victim_actor_id)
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
	var clean_wid: String = _strip_glass_tag_for_victim(victim_actor_id, weapon_id)
	_host_apply_authoritative_damage(
		victim_actor_id, amount, clean_wid,
		attacker_id, attacker_name, attacker_team,
		hit_pos, impulse, is_headshot, clean_wid == "debris"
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
	var clean_wid: String = weapon_id
	if clean_wid.ends_with("+glass"):
		clean_wid = clean_wid.left(clean_wid.length() - 6)
		_last_hit_pierced_glass[victim_actor_id] = true
	var applied_dmg: float = _validate_and_clamp_damage(amount, clean_wid, is_headshot, is_crush)
	if applied_dmg <= 0.0 or victim_actor_id == "":
		return
	var nm := _net()
	if nm == null:
		return
	var is_non_bullet_hit: bool = is_crush or clean_wid in ["debris", "crush", "falling_debris", "explosion", "demolition_bomb", "bomb", "energy_canister"]

	# Case 1: Victim is Host local player ("peer_1" or "player")
	if is_instance_valid(player) and (victim_actor_id == player.actor_id or victim_actor_id == "peer_1"):
		if not player.is_alive():
			return
		if _is_friendly_fire_blocked(attacker_id, attacker_team, player.actor_id, player.team, clean_wid):
			return
		if attacker_id != "" and attacker_id != player.actor_id:
			var a_st1 := _ensure_actor_stats(attacker_id, attacker_name, _team_str_to_int(attacker_team))
			a_st1["damage"] = int(a_st1.get("damage", 0)) + int(round(applied_dmg))
		var buff_key1: String = victim_actor_id if _actor_buffs.has(victim_actor_id) else player.actor_id
		var shield_before1: float = _get_actor_shield(buff_key1)
		var hp_dmg1: float = _absorb_shield_for_actor(buff_key1, applied_dmg)
		var shield_after1: float = _get_actor_shield(buff_key1)
		if shield_before1 > 0.0 and player.has_method("set_supply_shield"):
			player.call("set_supply_shield", shield_after1)
		var new_hp := maxf(0.0, player.hp - hp_dmg1)
		_peer_last_damage_elapsed[1] = 0.0
		_host_last_synced_hp = new_hp
		player.apply_authoritative_damage(hp_dmg1, new_hp, player.max_hp, clean_wid, attacker_id, attacker_name, hit_pos, impulse, is_headshot)
		nm.call("broadcast_actor_damaged", player.actor_id, hp_dmg1, new_hp, player.max_hp, hit_pos, attacker_id, attacker_name, clean_wid, is_headshot)
		if shield_before1 != shield_after1:
			_push_local_hud_buff_state(true)
			_broadcast_host_score_update()
		if new_hp <= 0.0:
			_host_finalize_actor_kill(player.actor_id, player.actor_name, player.team, attacker_id, attacker_name, attacker_team, clean_wid, is_headshot, is_crush)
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
		if _is_friendly_fire_blocked(attacker_id, attacker_team, victim_actor_id, v_team, clean_wid):
			return
		if attacker_id != "" and attacker_id != victim_actor_id:
			var a_st2 := _ensure_actor_stats(attacker_id, attacker_name, _team_str_to_int(attacker_team))
			a_st2["damage"] = int(a_st2.get("damage", 0)) + int(round(applied_dmg))

		var shield_before2: float = _get_actor_shield(victim_actor_id)
		var hp_dmg2: float = _absorb_shield_for_actor(victim_actor_id, applied_dmg)
		var shield_after2: float = _get_actor_shield(victim_actor_id)
		var cur_hp := float(vp.get("hp", 100.0))
		var max_hp_v := float(vp.get("max_hp", 100.0))
		var new_hp := maxf(0.0, cur_hp - hp_dmg2)
		vp["hp"] = new_hp
		vp["alive"] = new_hp > 0.0
		_peer_last_damage_elapsed[vpid] = 0.0
		_peer_last_synced_hp[vpid] = new_hp

		var rp_node: Node = null
		if _remote_players.has(vpid) and is_instance_valid(_remote_players[vpid]) and _remote_players[vpid] is RemotePlayerScript:
			var rp := _remote_players[vpid] as RemotePlayerScript
			rp.apply_network_damage(hp_dmg2, new_hp, max_hp_v, hit_pos, is_headshot)
			rp_node = rp

		nm.call("broadcast_actor_damaged", victim_actor_id, hp_dmg2, new_hp, max_hp_v, hit_pos, attacker_id, attacker_name, clean_wid, is_headshot)
		if shield_before2 != shield_after2:
			_broadcast_host_score_update()

		# Give Host floating damage number & hitmarker+SFX feedback once when Host scored the hit
		if attacker_id == "peer_1":
			var ev := get_node_or_null("/root/GameEvents")
			if ev != null:
				ev.emit_signal("actor_damaged", rp_node, applied_dmg, hit_pos, player, clean_wid, is_headshot)
				if is_non_bullet_hit:
					var victim_killed: bool = new_hp <= 0.0
					ev.emit_signal("hit_marker_triggered", is_headshot, victim_killed, applied_dmg)
					ev.emit_signal("sfx_requested", "kill_confirm" if victim_killed else "hitmarker", Vector3.ZERO, -3.5, 1.0)

		if new_hp <= 0.0:
			_host_finalize_actor_kill(victim_actor_id, v_name, v_team, attacker_id, attacker_name, attacker_team, clean_wid, is_headshot, is_crush)
		return

	# Case 3: Victim is a Host-Authoritative AI Bot
	if is_instance_valid(bot_manager):
		var bot := bot_manager.find_bot_by_actor_id(victim_actor_id)
		if is_instance_valid(bot) and bot.is_alive():
			if _is_friendly_fire_blocked(attacker_id, attacker_team, bot.actor_id, bot.team, clean_wid):
				return
			if attacker_id != "" and attacker_id != bot.actor_id:
				var a_st3 := _ensure_actor_stats(attacker_id, attacker_name, _team_str_to_int(attacker_team))
				a_st3["damage"] = int(a_st3.get("damage", 0)) + int(round(applied_dmg))
			var hp_dmg3: float = _absorb_shield_for_actor(bot.actor_id, applied_dmg)
			var victim_killed: bool = false
			if hp_dmg3 > 0.0:
				victim_killed = bool(bot.take_damage(hp_dmg3, clean_wid, attacker_id, attacker_name, hit_pos, impulse, is_headshot))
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
	var clean_wid: String = weapon_id
	if clean_wid.ends_with("+glass"):
		clean_wid = clean_wid.left(clean_wid.length() - 6)
		_last_hit_pierced_glass[victim_actor_id] = true
	_clear_actor_buff(victim_actor_id)
	nm.call("broadcast_actor_killed", victim_actor_id, victim_name, v_tid, killer_id, killer_name, k_tid, clean_wid, is_headshot, is_crush)

	var ev := get_node_or_null("/root/GameEvents")
	if ev != null:
		# When local Host player died, PlayerController._on_death() already emitted actor_killed & player_died!
		var is_local_host_victim := is_instance_valid(player) and (victim_actor_id == player.actor_id or victim_actor_id == "peer_1" or victim_actor_id == "player")
		if not is_local_host_victim:
			ev.emit_signal("actor_killed", victim_name, v_tid, killer_name, k_tid, clean_wid, is_headshot, is_crush)
			ev.emit_signal("killfeed_entry", killer_name, victim_name, clean_wid, is_headshot, is_crush)

	_broadcast_host_score_update()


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

	var mode_str := str(team_scores.get("_mode", current_settings.get("mode", "tdm"))).to_lower()
	if mode_str == "domination" and team_scores.has("_dom") and team_scores["_dom"] is Array:
		_ensure_domination_manager_ready()
		if is_instance_valid(domination_manager):
			domination_manager.apply_network_state(team_scores["_dom"] as Array)

	if team_scores.has("_drop") and team_scores["_drop"] is Dictionary and is_instance_valid(supply_drop_manager):
		supply_drop_manager.apply_network_state(team_scores["_drop"] as Dictionary)
		_sync_client_supply_drop_feedback()

	if team_scores.has("_buffs") and team_scores["_buffs"] is Dictionary:
		_apply_client_network_buffs(team_scores["_buffs"] as Dictionary)
	elif not _actor_buffs.is_empty():
		_apply_client_network_buffs({})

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
	var peer_aid := "peer_%d" % peer_id
	_clear_actor_buff(peer_aid)
	_last_hit_pierced_glass.erase(peer_aid)
	if peer_id == int(nm.call("get_local_peer_id")):
		if peer_id == 1:
			_host_last_synced_hp = _GameConfig.PLAYER_MAX_HP
		_player_dead = false
		_death_elapsed = 0.0
		_player_respawn_timer = -1.0
		if is_instance_valid(player):
			player.respawn(pos, yaw)
			var mode_str := str(current_settings.get("mode", "tdm")).to_lower()
			if player.has_method("set_sandbox_mode"):
				player.call("set_sandbox_mode", mode_str == "sandbox")
			if player.has_method("clear_supply_buff"):
				player.call("clear_supply_buff")
		_push_local_hud_buff_state(true)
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
		if mode_str in ["tdm", "domination"]:
			var my_tid: int = _GameConfig.TEAM_DEFENDERS if player.team == "blue" else _GameConfig.TEAM_RAIDERS
			client_summary["player_won"] = (my_tid == w_tid)
		elif mode_str == "sandbox":
			client_summary["player_won"] = true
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
			var aid: String = str(p.get("actor_id", "peer_%d" % pid))
			var p_team: String = str(p.get("team", "ffa" if mode_str == "ffa" else "blue"))
			var k_cnt: int = int(p.get("kills", 0))
			var d_cnt: int = int(p.get("deaths", 0))
			var st: Dictionary = _actor_stats.get(aid, {}) as Dictionary
			var obj_pts: int = int(st.get("objective_score", 0))
			var c_kills: int = int(st.get("crush_kills", player_crush_kills if pid == my_id else 0))
			rows.append({
				"id": aid,
				"name": str(p.get("name", "玩家_%d" % pid)),
				"team": p_team,
				"team_id": _team_str_to_int(p_team),
				"kills": k_cnt,
				"deaths": d_cnt,
				"crush_kills": c_kills,
				"captures": int(st.get("captures", 0)),
				"ping_ms": int(p.get("ping_ms", 0)),
				"score": k_cnt * 100 + c_kills * 50 + obj_pts,
				"is_player": (pid == my_id),
			})
	else:
		var p_st: Dictionary = _actor_stats.get("player", {}) as Dictionary
		var p_obj: int = int(p_st.get("objective_score", 0))
		rows.append({
			"id": "player",
			"name": player.actor_name if player != null else _resolve_local_nickname(),
			"team": "ffa" if mode_str == "ffa" else "blue",
			"team_id": -1 if mode_str == "ffa" else _GameConfig.TEAM_DEFENDERS,
			"kills": player_kills,
			"deaths": player_deaths,
			"crush_kills": player_crush_kills,
			"captures": int(p_st.get("captures", 0)),
			"score": player_kills * 100 + player_crush_kills * 50 + p_obj,
			"is_player": true,
		})

	if bot_manager != null:
		for b_row in bot_manager.get_score_rows():
			var row_copy: Dictionary = (b_row as Dictionary).duplicate()
			var bid: String = str(row_copy.get("id", ""))
			var b_st: Dictionary = _actor_stats.get(bid, {}) as Dictionary
			var b_obj: int = int(b_st.get("objective_score", 0))
			var b_crush: int = int(row_copy.get("crush_kills", b_st.get("crush_kills", 0)))
			row_copy["crush_kills"] = b_crush
			row_copy["captures"] = int(b_st.get("captures", 0))
			row_copy["score"] = int(row_copy.get("kills", 0)) * 100 + b_crush * 50 + b_obj
			row_copy["is_player"] = false
			rows.append(row_copy)

	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a.get("kills", 0)) != int(b.get("kills", 0)):
			return int(a.get("kills", 0)) > int(b.get("kills", 0))
		if int(a.get("score", 0)) != int(b.get("score", 0)):
			return int(a.get("score", 0)) > int(b.get("score", 0))
		return int(a.get("deaths", 0)) < int(b.get("deaths", 0))
	)
	return rows


func _check_victory_condition() -> void:
	if not in_match or match_ended_flag or _is_client():
		return
	var mode_str := str(current_settings.get("mode", "tdm")).to_lower()
	if mode_str == "sandbox":
		return
	var target: int = maxi(1, int(current_settings.get("target_score", current_settings.get("target_kills", 500 if mode_str == "domination" else 25))))
	if mode_str in ["tdm", "domination"]:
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
	if mode_str == "sandbox":
		_end_match(_GameConfig.TEAM_DEFENDERS, true, "自由沙盒结束")
		return
	if mode_str in ["tdm", "domination"]:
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
	var ds: Node = campus_world.destruction_system if (is_instance_valid(campus_world) and is_instance_valid(campus_world.destruction_system)) else null
	var destroyed_cnt: int = int(ds.call("get_destroyed_block_count")) if ds != null else 0
	var collapsed_cnt: int = int(ds.call("get_collapsed_wing_count")) if (ds != null and ds.has_method("get_collapsed_wing_count")) else 0
	var lb_rows: Array = _build_leaderboard_rows()
	var awards: Dictionary = _build_match_awards(lb_rows, destroyed_cnt, collapsed_cnt)
	var summary: Dictionary = {
		"mode": str(current_settings.get("mode", "tdm")),
		"player_won": player_won,
		"score_text": score_text,
		"player_kills": player_kills,
		"player_deaths": player_deaths,
		"player_crush_kills": player_crush_kills,
		"blocks_destroyed": destroyed_cnt,
		"wings_collapsed": collapsed_cnt,
		"leaderboard": lb_rows,
		"mvp": awards.get("mvp", {}),
		"actor_stats": awards.get("actor_stats", {}),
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
	if is_instance_valid(player):
		_clear_actor_buff(player.actor_id)
		_last_hit_pierced_glass.erase(player.actor_id)
		if player.has_method("clear_supply_buff"):
			player.call("clear_supply_buff")
	_push_local_hud_buff_state(true)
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
	victim_team: int,
	killer_name: String,
	killer_team: int,
	weapon_id: String,
	is_headshot: bool,
	is_debris_crush: bool
) -> void:
	if not in_match or match_ended_flag:
		return

	var p_name: String = player.actor_name if player != null else _resolve_local_nickname()
	var mode_str := str(current_settings.get("mode", "tdm")).to_lower()
	var has_glass_suffix: bool = weapon_id.ends_with("+glass")

	var victim_aid: String = _resolve_actor_id_by_name(victim_name)
	var killer_aid: String = _resolve_actor_id_by_name(killer_name)

	if victim_aid != "":
		_clear_actor_buff(victim_aid)

	if victim_name == p_name:
		player_deaths += 1
	if killer_name == p_name and victim_name != p_name:
		player_kills += 1
		if is_debris_crush:
			player_crush_kills += 1

	# Update per-actor stats, multi-kills, killstreaks & style accolades
	_record_kill_and_emit_accolades(
		victim_aid, victim_name, victim_team,
		killer_aid, killer_name, killer_team,
		weapon_id, is_headshot, is_debris_crush, has_glass_suffix
	)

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

		_emit_local_score_updated()
		if _is_host():
			_broadcast_host_score_update()

		_check_victory_condition()


# ---------------------------------------------------------------------------
# Plan 2: Domination, Sandbox, Supply Drops, Interactive Props, Ambience & MVP
# ---------------------------------------------------------------------------
func sandbox_restore_campus() -> void:
	if not is_instance_valid(campus_world):
		return
	# CampusWorld.reset_world() already resets destruction_system, destructible_ground,
	# tree_manager, and interactive_props_manager — DO NOT double-reset destruction_system!
	campus_world.reset_world()
	if is_instance_valid(vfx_manager):
		vfx_manager.clear_decals()
	if is_instance_valid(game_hud) and game_hud.get_minimap() != null:
		game_hud.get_minimap().clear_pings()


func sandbox_trigger_wing_collapse() -> void:
	if not is_instance_valid(campus_world) or not is_instance_valid(campus_world.destruction_system):
		return
	var ds := campus_world.destruction_system
	if not ds.has_method("get_wing_ids") or not ds.has_method("force_collapse_wing_for_qa"):
		return
	var wing_ids: Array[String] = ds.get_wing_ids()
	if wing_ids.is_empty():
		return
	var chosen_wing: String = ""
	for wid in wing_ids:
		if ds.get_wing_integrity(wid) > 0.001:
			chosen_wing = wid
			break
	if chosen_wing == "":
		sandbox_restore_campus()
		chosen_wing = wing_ids[0]
	ds.force_collapse_wing_for_qa(chosen_wing, "sandbox", "自由沙盒")


func _ensure_domination_manager_ready() -> void:
	if not is_instance_valid(domination_manager):
		domination_manager = DominationManagerScript.new()
		domination_manager.name = "DominationManager"
		domination_manager.process_mode = Node.PROCESS_MODE_PAUSABLE
		add_child(domination_manager)
		domination_manager.initialize()
	else:
		domination_manager.reset()


func _teardown_domination_manager(immediate_free: bool = false) -> void:
	if is_instance_valid(domination_manager):
		var dm := domination_manager
		domination_manager = null
		if dm.has_method("cleanup"):
			dm.call("cleanup")
		if immediate_free:
			if dm.get_parent() == self:
				remove_child(dm)
			if not dm.is_queued_for_deletion():
				dm.free()
		else:
			dm.queue_free()
	else:
		domination_manager = null


func _collect_active_actors() -> Array:
	var actors: Array = []
	if is_instance_valid(player):
		actors.append(player)
	for pid in _remote_players.keys():
		var raw_rp: Variant = _remote_players[pid]
		if is_instance_valid(raw_rp) and raw_rp is Node3D:
			actors.append(raw_rp)
	if is_instance_valid(bot_manager):
		for b in bot_manager.get_all_bots():
			if is_instance_valid(b) and b is Node3D:
				actors.append(b)
	return actors


func _get_interactive_props_manager() -> Node:
	if not is_instance_valid(campus_world):
		return null
	if campus_world.has_method("get_interactive_props_manager"):
		var m: Variant = campus_world.call("get_interactive_props_manager")
		if is_instance_valid(m) and m is Node:
			return m as Node
	var prop_v: Variant = campus_world.get("interactive_props_manager")
	if is_instance_valid(prop_v) and prop_v is Node:
		return prop_v as Node
	return campus_world.get_node_or_null("InteractivePropsManager")


func _get_campus_ambience() -> Node:
	if not is_instance_valid(campus_world):
		return null
	if campus_world.has_method("get_campus_ambience"):
		var a: Variant = campus_world.call("get_campus_ambience")
		if is_instance_valid(a) and a is Node:
			return a as Node
	var amb_v: Variant = campus_world.get("campus_ambience")
	if is_instance_valid(amb_v) and amb_v is Node:
		return amb_v as Node
	return campus_world.get_node_or_null("CampusAmbience")


func _update_campus_ambience_and_audio(delta: float) -> void:
	var mp := _is_mp()
	var amb_dt: float = 0.0 if (in_match and is_match_paused and not mp) else delta
	var cam_pos := Vector3.ZERO
	var p_pos := Vector3.ZERO
	var indoors := false

	if in_match and is_instance_valid(player):
		p_pos = player.global_position
		var active_cam := player.get_active_camera()
		cam_pos = active_cam.global_position if is_instance_valid(active_cam) else p_pos
		if is_instance_valid(campus_world) and campus_world.has_method("is_point_indoors"):
			indoors = bool(campus_world.call("is_point_indoors", p_pos))
	elif is_instance_valid(menu_camera):
		cam_pos = menu_camera.global_position
		p_pos = cam_pos

	var amb := _get_campus_ambience()
	if is_instance_valid(amb) and amb.has_method("update_ambience"):
		amb.call("update_ambience", cam_pos, p_pos, amb_dt)

	if is_instance_valid(audio_manager) and audio_manager.has_method("update_ambience"):
		audio_manager.call("update_ambience", p_pos, 1.0 if indoors else 0.0, amb_dt)


func _sync_minimap_updraft_vents() -> void:
	if not is_instance_valid(game_hud):
		return
	var mm := game_hud.get_minimap()
	if not is_instance_valid(mm) or not mm.has_method("set_updraft_vents"):
		return
	var ipm := _get_interactive_props_manager()
	if is_instance_valid(ipm) and ipm.has_method("get_updraft_positions"):
		mm.call("set_updraft_vents", ipm.call("get_updraft_positions"))
		_updraft_minimap_pushed = true


func _sync_minimap_supply_drop(active: bool, pos: Vector3, state: String) -> void:
	if not is_instance_valid(game_hud):
		return
	var mm := game_hud.get_minimap()
	if not is_instance_valid(mm) or not mm.has_method("set_supply_drop_marker"):
		return
	var arg_types := _get_cached_method_arg_types(mm, "set_supply_drop_marker")
	if arg_types.size() == 1 and int(arg_types[0]) == TYPE_DICTIONARY:
		mm.call("set_supply_drop_marker", {"active": active, "pos": pos, "state": state})
	elif arg_types.size() == 2:
		if int(arg_types[0]) == TYPE_VECTOR3:
			mm.call("set_supply_drop_marker", pos, active)
		else:
			mm.call("set_supply_drop_marker", active, pos)
	else:
		mm.call("set_supply_drop_marker", active, pos, state)


func _get_cached_method_arg_types(obj: Object, method_name: String) -> Array:
	var cache_key := "%s::%s" % [obj.get_class(), method_name]
	var sc: Variant = obj.get_script()
	if is_instance_valid(sc) and sc is Script:
		cache_key = "%d::%s" % [(sc as Script).get_instance_id(), method_name]
	if _method_arg_cache.has(cache_key):
		return _method_arg_cache[cache_key] as Array
	var out: Array = []
	for m in obj.get_method_list():
		if m is Dictionary and str((m as Dictionary).get("name", "")) == method_name:
			var args: Array = (m as Dictionary).get("args", [])
			for a in args:
				if a is Dictionary:
					out.append(int((a as Dictionary).get("type", TYPE_NIL)))
			break
	_method_arg_cache[cache_key] = out
	return out


func _push_bot_match_context() -> void:
	if not is_instance_valid(bot_manager) or not bot_manager.has_method("set_match_context"):
		return
	var mode_str := str(current_settings.get("mode", "tdm")).to_lower()
	var dom_pts: Array = domination_manager.get_points_state() if (mode_str == "domination" and is_instance_valid(domination_manager)) else []
	var drop_info: Dictionary = supply_drop_manager.get_active_drop_info() if is_instance_valid(supply_drop_manager) else {}
	var updraft_pts: Array = []
	var ipm := _get_interactive_props_manager()
	if is_instance_valid(ipm) and ipm.has_method("get_updraft_positions"):
		var raw_up: Variant = ipm.call("get_updraft_positions")
		if raw_up is Array:
			updraft_pts = raw_up as Array
	bot_manager.call("set_match_context", mode_str, dom_pts, drop_info, updraft_pts)


func _sync_team_scores_metadata() -> void:
	var mode_str := str(current_settings.get("mode", "tdm")).to_lower()
	team_scores["_mode"] = mode_str
	team_scores["_target"] = maxi(1, int(current_settings.get("target_score", current_settings.get("target_kills", 500 if mode_str == "domination" else 25))))
	if mode_str == "domination" and is_instance_valid(domination_manager):
		team_scores["_dom"] = domination_manager.get_network_state()
	else:
		team_scores.erase("_dom")
	if is_instance_valid(supply_drop_manager):
		team_scores["_drop"] = supply_drop_manager.get_network_state()
	else:
		team_scores.erase("_drop")
	if not _actor_buffs.is_empty():
		var buffs_out: Dictionary = {}
		for aid in _actor_buffs.keys():
			var b: Dictionary = _actor_buffs[aid] as Dictionary
			buffs_out[aid] = {
				"id": str(b.get("id", "")),
				"rem": snappedf(float(b.get("rem", 0.0)), 0.05),
				"shield": snappedf(float(b.get("shield", 0.0)), 0.5),
			}
		team_scores["_buffs"] = buffs_out
	else:
		team_scores.erase("_buffs")


func _emit_local_score_updated() -> void:
	_sync_team_scores_metadata()
	var ev := get_node_or_null("/root/GameEvents")
	if ev != null:
		ev.emit_signal("score_updated", team_scores, _build_leaderboard_rows())


func _broadcast_host_score_update() -> void:
	if not _is_host():
		return
	var nm := _net()
	if nm == null:
		return
	_sync_team_scores_metadata()
	nm.call("broadcast_score_update", team_scores, _build_leaderboard_rows(), match_time_remaining)


func _handle_supply_drop_event(drop_res: Dictionary) -> void:
	var ev_name: String = str(drop_res.get("event", "none"))
	if ev_name == "none":
		return
	var loc_name: String = str(drop_res.get("loc_name", ""))
	var pos: Vector3 = drop_res.get("pos", Vector3.ZERO) as Vector3
	var buff_id: String = str(drop_res.get("buff_id", ""))
	var claimer_id: String = str(drop_res.get("claimer_id", ""))

	if ev_name == "inbound" or ev_name == "landed":
		if is_instance_valid(game_hud) and game_hud.has_method("show_supply_drop_callout"):
			game_hud.call("show_supply_drop_callout", loc_name, ev_name)
		_sync_minimap_supply_drop(true, pos, ev_name)
		if _is_host():
			_broadcast_host_score_update()
	elif ev_name == "opened":
		var cur_seq: int = int(supply_drop_manager.get_active_drop_info().get("seq", 0)) if is_instance_valid(supply_drop_manager) else 0
		if cur_seq > 0 and cur_seq == _last_opened_drop_seq:
			return
		_last_opened_drop_seq = cur_seq
		_sync_minimap_supply_drop(false, Vector3.ZERO, "opened")
		if claimer_id != "" and buff_id != "":
			_grant_supply_buff_to_actor(claimer_id, buff_id)
			var st := _ensure_actor_stats(claimer_id)
			st["drops"] = int(st.get("drops", 0)) + 1
			st["objective_score"] = int(st.get("objective_score", 0)) + 75
			if _is_local_player_actor_id(claimer_id) and is_instance_valid(game_hud) and game_hud.has_method("show_accolade_banner"):
				game_hud.call("show_accolade_banner", SupplyDropManagerScript.get_buff_display_name(buff_id), "量子补给 · 20s")
		if _is_host():
			_broadcast_host_score_update()


func _sync_client_supply_drop_feedback() -> void:
	if not is_instance_valid(supply_drop_manager):
		return
	var info: Dictionary = supply_drop_manager.get_active_drop_info()
	var d_seq: int = int(info.get("seq", 0))
	var d_state: String = str(info.get("state", "idle"))
	var d_pos: Vector3 = info.get("pos", Vector3.ZERO) as Vector3
	var d_loc: String = str(info.get("loc_name", ""))
	if d_state == "inbound" or d_state == "landed":
		_sync_minimap_supply_drop(true, d_pos, d_state)
		if d_seq != _last_drop_callout_seq or d_state != _last_drop_callout_state:
			_last_drop_callout_seq = d_seq
			_last_drop_callout_state = d_state
			if is_instance_valid(game_hud) and game_hud.has_method("show_supply_drop_callout"):
				game_hud.call("show_supply_drop_callout", d_loc, d_state)
	else:
		_sync_minimap_supply_drop(false, Vector3.ZERO, d_state)
		if d_state == "opened" and (d_seq != _last_drop_callout_seq or d_state != _last_drop_callout_state):
			_last_drop_callout_seq = d_seq
			_last_drop_callout_state = d_state


func _grant_supply_buff_to_actor(actor_id: String, buff_id: String) -> void:
	if actor_id == "" or buff_id == "":
		return
	var duration: float = SupplyDropManagerScript.BUFF_DURATION
	var shield_val: float = 50.0 if buff_id == "shield" else 0.0
	_actor_buffs[actor_id] = {
		"id": buff_id,
		"rem": duration,
		"shield": shield_val,
	}
	var actor_node := _resolve_actor_node_by_id(actor_id)
	if is_instance_valid(actor_node) and actor_node.has_method("apply_supply_buff"):
		actor_node.call("apply_supply_buff", buff_id, duration)
	if _is_local_player_actor_id(actor_id):
		_push_local_hud_buff_state(true)


func _clear_actor_buff(actor_id: String) -> void:
	if actor_id == "":
		return
	var removed := _actor_buffs.erase(actor_id)
	var actor_node := _resolve_actor_node_by_id(actor_id)
	if removed and is_instance_valid(actor_node) and actor_node.has_method("clear_supply_buff"):
		actor_node.call("clear_supply_buff")
	if _is_local_player_actor_id(actor_id):
		_client_active_buff_id = ""
		_push_local_hud_buff_state(true)


func _tick_actor_buffs(delta: float) -> void:
	if _actor_buffs.is_empty():
		return
	var expired: Array[String] = []
	var shield_changed: bool = false
	for aid in _actor_buffs.keys():
		var b: Dictionary = _actor_buffs[aid] as Dictionary
		var rem: float = float(b.get("rem", 0.0)) - delta
		if rem <= 0.0:
			expired.append(str(aid))
		else:
			b["rem"] = rem
			if not _is_client() and _is_local_player_actor_id(str(aid)) and is_instance_valid(player) and player.has_method("get_supply_shield"):
				var prev_sh: float = float(b.get("shield", 0.0))
				var new_sh: float = maxf(0.0, float(player.call("get_supply_shield")))
				if absf(new_sh - prev_sh) > 0.05:
					b["shield"] = new_sh
					shield_changed = true
	for aid in expired:
		var b_exp: Dictionary = _actor_buffs.get(aid, {}) as Dictionary
		b_exp["shield"] = 0.0
		_clear_actor_buff(aid)
	if shield_changed:
		_push_local_hud_buff_state(true)
	if (not expired.is_empty() or shield_changed) and _is_host():
		_broadcast_host_score_update()


func _apply_client_network_buffs(remote_buffs: Dictionary) -> void:
	var nm := _net()
	var local_aid: String = str(nm.call("get_local_actor_id")) if nm != null else "player"
	_actor_buffs.clear()
	for aid in remote_buffs.keys():
		var raw_b: Variant = remote_buffs[aid]
		if raw_b is Dictionary:
			_actor_buffs[str(aid)] = (raw_b as Dictionary).duplicate(true)

	if _actor_buffs.has(local_aid):
		var lb: Dictionary = _actor_buffs[local_aid] as Dictionary
		var bid: String = str(lb.get("id", ""))
		var rem: float = float(lb.get("rem", 0.0))
		var sh: float = float(lb.get("shield", 0.0))
		if is_instance_valid(player):
			if bid != _client_active_buff_id:
				_client_active_buff_id = bid
				if player.has_method("apply_supply_buff"):
					player.call("apply_supply_buff", bid, rem)
			if player.has_method("set_supply_shield"):
				player.call("set_supply_shield", sh)
	else:
		if _client_active_buff_id != "":
			_client_active_buff_id = ""
			if is_instance_valid(player) and player.has_method("clear_supply_buff"):
				player.call("clear_supply_buff")
	_push_local_hud_buff_state(true)


func _get_actor_shield(actor_id: String) -> float:
	if not _actor_buffs.has(actor_id):
		return 0.0
	return maxf(0.0, float((_actor_buffs[actor_id] as Dictionary).get("shield", 0.0)))


func _absorb_shield_for_actor(actor_id: String, dmg: float) -> float:
	if dmg <= 0.0 or not _actor_buffs.has(actor_id):
		return dmg
	var b: Dictionary = _actor_buffs[actor_id] as Dictionary
	var sh: float = float(b.get("shield", 0.0))
	if sh <= 0.0:
		return dmg
	var absorbed: float = minf(sh, dmg)
	b["shield"] = maxf(0.0, sh - absorbed)
	return maxf(0.0, dmg - absorbed)


func _push_local_hud_buff_state(force: bool = false) -> void:
	if not is_instance_valid(game_hud):
		return
	var local_aid := _get_local_actor_id_safe()
	var bid: String = ""
	var rem: float = 0.0
	var shield: float = 0.0
	if _actor_buffs.has(local_aid):
		var b: Dictionary = _actor_buffs[local_aid] as Dictionary
		bid = str(b.get("id", ""))
		rem = maxf(0.0, float(b.get("rem", 0.0)))
		shield = maxf(0.0, float(b.get("shield", 0.0)))
	if not force and bid == "" and _last_hud_buff_id == "" and absf(shield - _last_hud_buff_shield) < 0.01:
		return
	_last_hud_buff_id = bid
	_last_hud_buff_shield = shield

	if game_hud.has_method("update_supply_buff"):
		var arg_types := _get_cached_method_arg_types(game_hud, "update_supply_buff")
		if arg_types.size() == 1 and int(arg_types[0]) == TYPE_DICTIONARY:
			game_hud.call("update_supply_buff", {"id": bid, "rem": rem, "shield": shield, "max_shield": 50.0})
		elif arg_types.size() == 2:
			game_hud.call("update_supply_buff", bid, rem)
		elif arg_types.size() == 3:
			game_hud.call("update_supply_buff", bid, rem, shield)
		else:
			game_hud.call("update_supply_buff", bid, rem, shield, 50.0)
	if game_hud.has_method("update_overshield"):
		var o_args := _get_cached_method_arg_types(game_hud, "update_overshield")
		if o_args.size() == 1:
			game_hud.call("update_overshield", shield)
		else:
			game_hud.call("update_overshield", shield, 50.0)


func _get_local_actor_id_safe() -> String:
	if is_instance_valid(player) and str(player.actor_id) != "":
		return str(player.actor_id)
	var nm := _net()
	if nm != null and nm.has_method("get_local_actor_id"):
		return str(nm.call("get_local_actor_id"))
	return "player"


func _is_local_player_actor_id(aid: String) -> bool:
	if aid == "":
		return false
	if is_instance_valid(player) and aid == str(player.actor_id):
		return true
	if _is_host() and aid == "peer_1":
		return true
	if not _is_mp() and aid == "player":
		return true
	return false


func _strip_glass_tag_for_victim(victim_actor_id: String, weapon_id: String) -> String:
	if weapon_id.ends_with("+glass"):
		_last_hit_pierced_glass[victim_actor_id] = true
		return weapon_id.left(weapon_id.length() - 6)
	_last_hit_pierced_glass.erase(victim_actor_id)
	return weapon_id


func _resolve_actor_id_by_name(actor_name_str: String) -> String:
	if actor_name_str == "":
		return ""
	if is_instance_valid(player) and (actor_name_str == player.actor_name or actor_name_str == player.actor_id):
		return str(player.actor_id)
	var nm := _net()
	if nm != null and bool(nm.call("is_multiplayer")):
		var peers_dict: Dictionary = nm.get("peers")
		for raw_pid in peers_dict.keys():
			var p: Dictionary = peers_dict[raw_pid]
			var aid: String = str(p.get("actor_id", "peer_%d" % int(raw_pid)))
			if str(p.get("name", "")) == actor_name_str or aid == actor_name_str:
				return aid
	if is_instance_valid(bot_manager):
		for b in bot_manager.get_all_bots():
			if is_instance_valid(b) and (str(b.actor_name) == actor_name_str or str(b.actor_id) == actor_name_str):
				return str(b.actor_id)
	return actor_name_str


func _resolve_actor_node_by_id(actor_id: String) -> Node3D:
	if actor_id == "":
		return null
	if is_instance_valid(player) and (actor_id == str(player.actor_id) or (_is_host() and actor_id == "peer_1") or (not _is_mp() and actor_id == "player")):
		return player
	var pid := _peer_id_from_actor(actor_id)
	if pid > 0 and _remote_players.has(pid) and is_instance_valid(_remote_players[pid]) and _remote_players[pid] is Node3D:
		return _remote_players[pid] as Node3D
	if is_instance_valid(bot_manager):
		var b := bot_manager.find_bot_by_actor_id(actor_id)
		if is_instance_valid(b):
			return b
	return null


func _ensure_actor_stats(actor_id: String, display_name: String = "", team_int: int = -99) -> Dictionary:
	if actor_id == "":
		return {}
	if _actor_stats.has(actor_id):
		var existing := _actor_stats[actor_id] as Dictionary
		if display_name != "":
			existing["name"] = display_name
		if team_int != -99:
			existing["team"] = team_int
		return existing
	var resolved_name := display_name
	var resolved_team := team_int
	var node := _resolve_actor_node_by_id(actor_id)
	if is_instance_valid(node):
		if resolved_name == "" and node.get("actor_name") != null:
			resolved_name = str(node.get("actor_name"))
		if resolved_team == -99 and node.get("team") != null:
			resolved_team = _team_str_to_int(str(node.get("team")))
	if resolved_name == "":
		resolved_name = actor_id
	if resolved_team == -99:
		resolved_team = -1
	var entry: Dictionary = {
		"actor_id": actor_id,
		"name": resolved_name,
		"team": resolved_team,
		"kills": 0,
		"deaths": 0,
		"headshots": 0,
		"longest_kill_m": 0.0,
		"streak": 0,
		"max_streak": 0,
		"last_kill_time": -100.0,
		"multi_kill_count": 0,
		"captures": 0,
		"drops": 0,
		"blocks_destroyed": 0,
		"wings_collapsed": 0,
		"crush_kills": 0,
		"grapple_kills": 0,
		"damage": 0,
		"objective_score": 0,
		"demolition_awarded": false,
		"badges": [],
	}
	_actor_stats[actor_id] = entry
	return entry


func _record_kill_and_emit_accolades(
	victim_aid: String,
	victim_name: String,
	victim_team: int,
	killer_aid: String,
	killer_name: String,
	killer_team: int,
	weapon_id: String,
	is_headshot: bool,
	is_debris_crush: bool,
	has_glass_suffix: bool
) -> void:
	if victim_aid != "":
		var vst := _ensure_actor_stats(victim_aid, victim_name, victim_team)
		vst["deaths"] = int(vst.get("deaths", 0)) + 1
		vst["streak"] = 0

	if killer_aid == "" or killer_aid == victim_aid:
		if victim_aid != "":
			_last_hit_pierced_glass.erase(victim_aid)
		return

	var kst := _ensure_actor_stats(killer_aid, killer_name, killer_team)
	kst["kills"] = int(kst.get("kills", 0)) + 1
	if is_headshot:
		kst["headshots"] = int(kst.get("headshots", 0)) + 1
	if is_debris_crush:
		kst["crush_kills"] = int(kst.get("crush_kills", 0)) + 1

	# Kill distance tracking
	var kill_dist_m: float = 0.0
	var k_node := _resolve_actor_node_by_id(killer_aid)
	var v_node := _resolve_actor_node_by_id(victim_aid)
	if is_instance_valid(k_node) and is_instance_valid(v_node):
		kill_dist_m = k_node.global_position.distance_to(v_node.global_position)
		if kill_dist_m > float(kst.get("longest_kill_m", 0.0)):
			kst["longest_kill_m"] = kill_dist_m

	# 5.0s Multi-kill window
	var last_kt: float = float(kst.get("last_kill_time", -100.0))
	var mk_cnt: int = (int(kst.get("multi_kill_count", 0)) + 1) if (_match_elapsed_sec - last_kt <= 5.0) else 1
	kst["multi_kill_count"] = mk_cnt
	kst["last_kill_time"] = _match_elapsed_sec

	# Streak tracking
	var new_streak: int = int(kst.get("streak", 0)) + 1
	kst["streak"] = new_streak
	if new_streak > int(kst.get("max_streak", 0)):
		kst["max_streak"] = new_streak

	# Style kill checks
	var pierced_glass: bool = has_glass_suffix or bool(_last_hit_pierced_glass.get(victim_aid, false))
	if not pierced_glass and is_instance_valid(v_node) and v_node.has_method("did_last_hit_pierce_glass"):
		pierced_glass = bool(v_node.call("did_last_hit_pierce_glass"))
	if not pierced_glass and _is_client() and _is_local_player_actor_id(killer_aid) and is_instance_valid(player) and is_instance_valid(player.weapon_manager) and player.weapon_manager.has_method("did_recently_pierce_glass_on"):
		pierced_glass = bool(player.weapon_manager.call("did_recently_pierce_glass_on", victim_aid))
	if victim_aid != "":
		_last_hit_pierced_glass.erase(victim_aid)

	var is_grapple_air_kill: bool = false
	if is_instance_valid(k_node) and k_node.has_method("is_grapple_airborne_kill_eligible"):
		is_grapple_air_kill = bool(k_node.call("is_grapple_airborne_kill_eligible"))
	elif is_instance_valid(k_node) and k_node is RemotePlayerScript:
		var rp := k_node as RemotePlayerScript
		is_grapple_air_kill = (not rp.is_on_floor()) and bool(rp.get("_grapple_active"))
	if is_grapple_air_kill:
		kst["grapple_kills"] = int(kst.get("grapple_kills", 0)) + 1

	var is_long_sniper: bool = kill_dist_m >= 65.0
	var is_window_hs: bool = is_headshot and pierced_glass
	var is_crush_style: bool = is_debris_crush or (weapon_id in ["debris", "crush", "falling_debris"])

	# Emit HUD accolade banners & ascending SFX for the local player!
	if _is_local_player_actor_id(killer_aid):
		var ev := get_node_or_null("/root/GameEvents")
		if is_grapple_air_kill:
			_emit_accolade_and_sfx("飞索空杀", victim_name, "medal", 1.0, ev)
		if is_long_sniper:
			_emit_accolade_and_sfx("百米狙神", "%.0fm" % kill_dist_m, "medal", 1.04, ev)
		if is_window_hs:
			_emit_accolade_and_sfx("穿窗爆头", victim_name, "medal", 1.08, ev)
		if is_crush_style:
			_emit_accolade_and_sfx("碎块砸杀", victim_name, "medal", 0.96, ev)

		var streak_title := ""
		if new_streak == 3:
			streak_title = "势不可挡 3连"
		elif new_streak == 5:
			streak_title = "主宰全场 5连"
		elif new_streak == 7:
			streak_title = "科大传奇 7连"
		elif new_streak > 7:
			streak_title = "科大传奇 7连"
		if streak_title != "":
			_emit_accolade_and_sfx(streak_title, "%d 连杀" % new_streak, "killstreak", 1.0, ev)

		var mk_title := ""
		if mk_cnt == 2:
			mk_title = "双杀"
		elif mk_cnt == 3:
			mk_title = "三杀"
		elif mk_cnt == 4:
			mk_title = "四杀"
		elif mk_cnt >= 5:
			mk_title = "超神"
		if mk_title != "":
			_emit_accolade_and_sfx(mk_title, "%d 连击" % mk_cnt, "multi_kill", 1.0 + clampf(float(mk_cnt - 2) * 0.08, 0.0, 0.25), ev)


func _emit_accolade_and_sfx(title: String, detail: String, sfx_id: String, pitch: float, ev: Node) -> void:
	if is_instance_valid(game_hud) and game_hud.has_method("show_accolade_banner"):
		game_hud.call("show_accolade_banner", title, detail)
	if ev != null and ev.has_signal("sfx_requested"):
		ev.emit_signal("sfx_requested", sfx_id, Vector3.ZERO, -1.0, pitch)


func _note_destruction_actor(aid: String, aname: String = "") -> void:
	if aid == "" or aid == "qa" or aid == "sandbox":
		return
	_last_destruction_actor_id = aid
	_last_destruction_time = _match_elapsed_sec
	_ensure_actor_stats(aid, aname)


func _on_game_explosion_requested(
	pos: Vector3,
	radius: float,
	_structural_dmg: float,
	_impulse: float,
	source: Variant,
	_weapon_id: String
) -> void:
	var att_id := ""
	var att_name := ""
	if is_instance_valid(source) and source is Node:
		var sn := source as Node
		if sn.get("actor_id") != null:
			att_id = str(sn.get("actor_id"))
		elif sn.name != "":
			att_id = str(sn.name)
		if sn.get("actor_name") != null:
			att_name = str(sn.get("actor_name"))
		else:
			att_name = att_id
	if att_id != "":
		_note_destruction_actor(att_id, att_name)
	var ipm := _get_interactive_props_manager()
	if is_instance_valid(ipm) and ipm.has_method("on_explosion_at"):
		ipm.call("on_explosion_at", pos, radius, att_id, att_name)


func _on_net_explosion_received_for_props(
	center: Vector3,
	radius: float,
	_structural_dmg: float,
	attacker_id: String,
	attacker_name: String,
	_rng_seed: int
) -> void:
	if attacker_id != "":
		_note_destruction_actor(attacker_id, attacker_name)
	var ipm := _get_interactive_props_manager()
	if is_instance_valid(ipm) and ipm.has_method("on_explosion_at"):
		ipm.call("on_explosion_at", center, radius, attacker_id, attacker_name)


func _on_game_weapon_fired(shooter: Variant, _wid: String, _m: Vector3, _h: Vector3, _n: Vector3, _s: String) -> void:
	if not in_match or match_ended_flag:
		return
	if is_instance_valid(shooter) and shooter is Node:
		var sn := shooter as Node
		var aid := str(sn.get("actor_id")) if sn.get("actor_id") != null else ""
		var aname := str(sn.get("actor_name")) if sn.get("actor_name") != null else ""
		if aid != "":
			_note_destruction_actor(aid, aname)


func _on_game_bomb_detonated(_pos: Vector3, _normal: Vector3, _radius: float, shooter: Variant) -> void:
	if not in_match or match_ended_flag:
		return
	if is_instance_valid(shooter) and shooter is Node:
		var sn := shooter as Node
		var aid := str(sn.get("actor_id")) if sn.get("actor_id") != null else ""
		var aname := str(sn.get("actor_name")) if sn.get("actor_name") != null else ""
		if aid != "":
			_note_destruction_actor(aid, aname)


func _on_game_actor_damaged(
	victim: Variant,
	amount: float,
	_hit_pos: Vector3,
	source: Variant,
	weapon_id: String,
	_is_headshot: bool
) -> void:
	if not in_match or match_ended_flag or amount <= 0.0:
		return
	var victim_aid := ""
	if is_instance_valid(victim) and victim is Node and (victim as Node).get("actor_id") != null:
		victim_aid = str((victim as Node).get("actor_id"))
	if not _is_mp():
		if victim_aid != "":
			var pierced_now: bool = weapon_id.ends_with("+glass")
			if not pierced_now and is_instance_valid(victim) and victim.has_method("did_last_hit_pierce_glass"):
				pierced_now = bool(victim.call("did_last_hit_pierce_glass"))
			if pierced_now:
				_last_hit_pierced_glass[victim_aid] = true
			else:
				_last_hit_pierced_glass.erase(victim_aid)
		var att_aid := ""
		var att_name := ""
		if is_instance_valid(source) and source is Node:
			var sn := source as Node
			att_aid = str(sn.get("actor_id")) if sn.get("actor_id") != null else ""
			att_name = str(sn.get("actor_name")) if sn.get("actor_name") != null else ""
		elif source is String:
			att_aid = _resolve_actor_id_by_name(str(source))
		if att_aid != "" and att_aid != victim_aid:
			var st := _ensure_actor_stats(att_aid, att_name)
			st["damage"] = int(st.get("damage", 0)) + int(round(amount))


func _on_game_blocks_destroyed(_building_id: String, count: int, _center: Vector3, _mat: String) -> void:
	if not in_match or match_ended_flag or count <= 0:
		return
	var aid := _last_destruction_actor_id if (_match_elapsed_sec - _last_destruction_time <= 2.5) else ""
	if aid == "" and not _is_mp() and is_instance_valid(player):
		aid = str(player.actor_id)
	if aid == "":
		return
	var st := _ensure_actor_stats(aid)
	var prev_b := int(st.get("blocks_destroyed", 0))
	var new_b := prev_b + count
	st["blocks_destroyed"] = new_b
	if prev_b < 250 and new_b >= 250 and not bool(st.get("demolition_awarded", false)):
		st["demolition_awarded"] = true
		if _is_local_player_actor_id(aid):
			_emit_accolade_and_sfx("拆迁大师", "%d 砖块" % new_b, "medal", 1.0, get_node_or_null("/root/GameEvents"))


func _on_game_building_collapsed(_bid: String, wing_id: String, _center: Vector3, _intensity: float) -> void:
	_record_wing_collapse_stat(wing_id)


func _on_game_building_collapsed_directional(_bid: String, wing_id: String, _center: Vector3, _dir: Vector3, _intensity: float) -> void:
	_record_wing_collapse_stat(wing_id)


func _on_wing_stress_warning(_building_id: String, wing_id: String, center: Vector3, _integrity: float) -> void:
	if is_instance_valid(vfx_manager) and vfx_manager.has_method("spawn_wing_stress_plume"):
		vfx_manager.call("spawn_wing_stress_plume", center)
	if in_match and is_instance_valid(game_hud) and game_hud.has_method("show_wing_stress_warning"):
		game_hud.call("show_wing_stress_warning", wing_id)


func _record_wing_collapse_stat(wing_id: String) -> void:
	if not in_match or match_ended_flag:
		return
	var aid := _last_destruction_actor_id if (_match_elapsed_sec - _last_destruction_time <= 4.0) else ""
	if aid == "" and not _is_mp() and is_instance_valid(player):
		aid = str(player.actor_id)
	if aid == "":
		return
	var st := _ensure_actor_stats(aid)
	st["wings_collapsed"] = int(st.get("wings_collapsed", 0)) + 1
	if not bool(st.get("demolition_awarded", false)):
		st["demolition_awarded"] = true
		if _is_local_player_actor_id(aid):
			_emit_accolade_and_sfx("拆迁大师", wing_id, "medal", 1.02, get_node_or_null("/root/GameEvents"))


func _compute_actor_badges(st: Dictionary) -> Array[String]:
	var badges: Array[String] = []
	if int(st.get("blocks_destroyed", 0)) >= 150 or int(st.get("wings_collapsed", 0)) >= 1 or int(st.get("crush_kills", 0)) >= 1:
		badges.append("爆破建筑师")
	if int(st.get("headshots", 0)) >= 3 or float(st.get("longest_kill_m", 0.0)) >= 65.0:
		badges.append("精准狙神")
	if int(st.get("grapple_kills", 0)) >= 1:
		badges.append("飞索幽灵")
	if int(st.get("captures", 0)) >= 1:
		badges.append("据点守护者")
	if int(st.get("max_streak", 0)) >= 3:
		badges.append("连杀战神")
	return badges


func _build_match_awards(lb_rows: Array, total_blocks: int, total_wings: int) -> Dictionary:
	# Ensure every leaderboard participant has an entry in _actor_stats
	for raw_r in lb_rows:
		if not (raw_r is Dictionary):
			continue
		var r := raw_r as Dictionary
		var aid := str(r.get("id", ""))
		if aid == "":
			continue
		var st := _ensure_actor_stats(aid, str(r.get("name", aid)), int(r.get("team_id", -1)))
		st["kills"] = maxi(int(st.get("kills", 0)), int(r.get("kills", 0)))
		st["deaths"] = maxi(int(st.get("deaths", 0)), int(r.get("deaths", 0)))
		st["crush_kills"] = maxi(int(st.get("crush_kills", 0)), int(r.get("crush_kills", 0)))

	# In singleplayer, ensure local player's destroyed blocks/wings reflect world stats if unattributed
	if not _is_mp() and _actor_stats.has("player"):
		var pst := _actor_stats["player"] as Dictionary
		if int(pst.get("blocks_destroyed", 0)) == 0 and total_blocks > 0:
			pst["blocks_destroyed"] = total_blocks
		if int(pst.get("wings_collapsed", 0)) == 0 and total_wings > 0:
			pst["wings_collapsed"] = total_wings

	var stats_out: Dictionary = {}
	var candidates: Array[Dictionary] = []
	for aid in _actor_stats.keys():
		var st := _actor_stats[aid] as Dictionary
		var badges: Array[String] = _compute_actor_badges(st)
		st["badges"] = badges
		var k_cnt: int = int(st.get("kills", 0))
		var d_cnt: int = int(st.get("deaths", 0))
		var hs_cnt: int = int(st.get("headshots", 0))
		var long_m: float = snappedf(float(st.get("longest_kill_m", 0.0)), 0.1)
		var max_strk: int = int(st.get("max_streak", 0))
		var cap_cnt: int = int(st.get("captures", 0))
		var drop_cnt: int = int(st.get("drops", 0))
		var blk_cnt: int = int(st.get("blocks_destroyed", 0))
		var wing_cnt: int = int(st.get("wings_collapsed", 0))
		var crush_cnt: int = int(st.get("crush_kills", 0))
		var dmg_cnt: int = int(st.get("damage", 0))
		var obj_score: int = int(st.get("objective_score", 0))
		var total_score: int = k_cnt * 100 + crush_cnt * 50 + wing_cnt * 200 + obj_score

		var packed_st: Dictionary = {
			"kills": k_cnt,
			"deaths": d_cnt,
			"headshots": hs_cnt,
			"longest_kill_m": long_m,
			"max_streak": max_strk,
			"captures": cap_cnt,
			"drops": drop_cnt,
			"blocks": blk_cnt,
			"wings": wing_cnt,
			"blocks_destroyed": blk_cnt,
			"wings_collapsed": wing_cnt,
			"crush_kills": crush_cnt,
			"badges": badges.duplicate(),
		}
		stats_out[aid] = packed_st
		candidates.append({
			"actor_id": aid,
			"name": str(st.get("name", aid)),
			"team": int(st.get("team", -1)),
			"kills": k_cnt,
			"deaths": d_cnt,
			"headshots": hs_cnt,
			"longest_kill_m": long_m,
			"max_streak": max_strk,
			"captures": cap_cnt,
			"damage": dmg_cnt,
			"score": total_score,
			"badges": badges.duplicate(),
		})

	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a.get("score", 0)) != int(b.get("score", 0)):
			return int(a.get("score", 0)) > int(b.get("score", 0))
		if int(a.get("kills", 0)) != int(b.get("kills", 0)):
			return int(a.get("kills", 0)) > int(b.get("kills", 0))
		return int(a.get("deaths", 0)) < int(b.get("deaths", 0))
	)
	var mvp_dict: Dictionary = candidates[0] if not candidates.is_empty() else {}
	return {
		"mvp": mvp_dict,
		"actor_stats": stats_out,
	}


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

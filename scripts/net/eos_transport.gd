class_name EosTransport
extends Node
## Lightweight, Self-Contained Epic Online Services (EOS) Transport Controller for Campus Fight.
## - Zero [autoload] bloat: mounted as a child node of NetworkManager.
## - Anonymous Device ID Login (EOS Connect): players NEVER see an Epic login screen or need an Epic account!
## - Always-Relay Epic Official Global Relay (ForceRelays) for Global Multiplayer, penetrating Chinese campus
##   AP Isolation, CERNET2 IPv6/CGNAT mismatch, Symmetric NAT, and cross-OS (Win <-> macOS) ICE edge cases
##   without requiring players to install VPNs or configure firewalls (LAN mode stays 0ms direct ENet).
## - Bulletproof credential sanitization: strips UTF-8 BOM (U+FEFF), zero-width chars, quotes, and whitespace.
## - Auto-recovers stale/corrupt local DeviceID credentials and writes concise diagnostics to user://network_diag.log.

signal eos_status_changed(status: String, detail: String)
signal eos_logged_in(product_user_id: String)
signal eos_failed(reason: String)

const CREDS_USER_PATH := "user://eos_credentials.json"
const CREDS_LOCAL_RES_PATH := "res://data/eos_credentials.local.json"
const CREDS_DEFAULT_RES_PATH := "res://data/eos_credentials.json"
const VERSION_JSON_PATH := "res://version.json"
const FALLBACK_PRODUCT_VERSION := "4.5.3"
const DIAG_LOG_PATH := "user://network_diag.log"
const PACKET_QUEUE_BYTES := 8 * 1024 * 1024 # 8 MiB send/recv queue for destruction bursts
const MAX_DIAG_LINES := 160

var _status: String = "idle" # "idle" | "unconfigured" | "initializing" | "ready" | "error"
var _status_detail: String = ""
var _last_error: String = ""
var _platform_ready: bool = false
var _logged_in: bool = false
var _init_in_progress: bool = false
var _local_puid: String = ""
var _last_login_opts: Object = null
var _cached_creds: Dictionary = {}
var _creds_loaded_once: bool = false
var _signals_bound: bool = false
var _tick_enabled: bool = false
var _relay_control_override: int = -1
var _product_version_override: String = ""
var _diag_lines: Array[String] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	reload_credentials()


func _exit_tree() -> void:
	shutdown()


func _process(_delta: float) -> void:
	if _tick_enabled and Engine.has_singleton("IEOS"):
		IEOS.tick()


static func sanitize_credential_token(raw_val: Variant) -> String:
	var s := str(raw_val)
	if s.is_empty():
		return ""
	# Strip UTF-8 BOM (U+FEFF), invisible Unicode marks, quotes, and whitespace; keep printable ASCII only!
	var out := ""
	for i in range(s.length()):
		var c := s.unicode_at(i)
		if c >= 0x21 and c <= 0x7E and c != 0x22 and c != 0x27:
			out += s.substr(i, 1)
	return out


static func sanitize_ascii_label(raw_val: Variant, fallback: String, max_bytes: int = 32) -> String:
	var s := str(raw_val).strip_edges()
	var out := ""
	for i in range(s.length()):
		var c := s.unicode_at(i)
		if (c >= 0x30 and c <= 0x39) or (c >= 0x41 and c <= 0x5A) or (c >= 0x61 and c <= 0x7A) or c == 0x20 or c == 0x2D or c == 0x5F or c == 0x2E:
			out += s.substr(i, 1)
	out = out.strip_edges()
	if out.is_empty():
		out = fallback
	if out.length() > max_bytes:
		out = out.left(max_bytes)
	return out


func is_extension_loaded() -> bool:
	return Engine.has_singleton("IEOS") and ClassDB.class_exists("EOSGMultiplayerPeer")


func has_credentials() -> bool:
	if not _creds_loaded_once and _cached_creds.is_empty():
		reload_credentials()
	return _validate_cached_credentials() == ""


func _validate_cached_credentials() -> String:
	var pid := sanitize_credential_token(_cached_creds.get("product_id", ""))
	var sid := sanitize_credential_token(_cached_creds.get("sandbox_id", ""))
	var did := sanitize_credential_token(_cached_creds.get("deployment_id", ""))
	var cid := sanitize_credential_token(_cached_creds.get("client_id", ""))
	var sec := sanitize_credential_token(_cached_creds.get("client_secret", ""))
	if pid == "" or sid == "" or did == "" or cid == "" or sec == "":
		return "缺少全球联机配置文件"
	if pid.length() < 16 or sid.length() < 16 or did.length() < 16 or cid.length() < 16 or sec.length() < 16:
		return "全球联机配置无效，请更新到最新版本"
	return ""


func is_available() -> bool:
	return is_extension_loaded() and has_credentials()


func get_unavailable_reason() -> String:
	if not is_extension_loaded():
		if OS.get_name() == "macOS":
			return "未加载全球联机组件（请先完整解压 CampusFight.app 并双击 Fix_macOS_Launch.command 后运行）"
		return "未加载全球联机组件（请先完整解压整个 ZIP 文件夹后再运行，切勿在压缩包内直接双击 exe）"
	var verr := _validate_cached_credentials()
	if verr != "":
		return verr
	return ""


func is_ready() -> bool:
	return _platform_ready and _logged_in and _local_puid != ""


func get_status() -> String:
	return _status


func get_status_detail() -> String:
	return _status_detail


func get_last_error() -> String:
	return _last_error


func get_local_product_user_id() -> String:
	if _local_puid != "":
		return _local_puid
	if is_extension_loaded() and _platform_ready:
		if IEOS.connect_interface_get_logged_in_users_count() > 0:
			_local_puid = str(IEOS.connect_interface_get_logged_in_user_by_index(0))
	return _local_puid


static func resolve_product_version() -> String:
	if FileAccess.file_exists(VERSION_JSON_PATH):
		var raw := FileAccess.get_file_as_string(VERSION_JSON_PATH)
		while raw.length() > 0 and raw.unicode_at(0) == 0xFEFF:
			raw = raw.substr(1)
		var parsed: Variant = JSON.parse_string(raw)
		if parsed is Dictionary:
			var v := sanitize_ascii_label((parsed as Dictionary).get("version", ""), "", 24)
			if v != "":
				return v
	return FALLBACK_PRODUCT_VERSION


func get_product_version() -> String:
	if _product_version_override != "":
		return _product_version_override
	var dyn := resolve_product_version()
	if dyn != "" and dyn != FALLBACK_PRODUCT_VERSION:
		return dyn
	if FileAccess.file_exists(VERSION_JSON_PATH):
		return dyn
	return sanitize_ascii_label(_cached_creds.get("product_version", FALLBACK_PRODUCT_VERSION), FALLBACK_PRODUCT_VERSION, 24)


func set_product_version_override(ver: String) -> void:
	var clean := sanitize_ascii_label(ver, "", 24)
	_product_version_override = clean
	if clean != "" and not _cached_creds.is_empty():
		_cached_creds["product_version"] = clean


func apply_wave3_config(cfg: Dictionary) -> void:
	var ver_str := str(cfg.get("product_version", "")).strip_edges()
	if ver_str != "":
		set_product_version_override(ver_str)
	else:
		set_product_version_override(resolve_product_version())


func append_diag_log(line: String) -> void:
	_log_diag(line)


func reload_credentials() -> void:
	_cached_creds.clear()
	_creds_loaded_once = true
	var dynamic_ver := resolve_product_version()
	for p in [CREDS_USER_PATH, CREDS_LOCAL_RES_PATH, CREDS_DEFAULT_RES_PATH]:
		if not FileAccess.file_exists(p):
			continue
		var raw_text := FileAccess.get_file_as_string(p)
		while raw_text.length() > 0 and raw_text.unicode_at(0) == 0xFEFF:
			raw_text = raw_text.substr(1)
		var parsed: Variant = JSON.parse_string(raw_text)
		if parsed is Dictionary:
			var d := parsed as Dictionary
			var resolved_ver := _product_version_override if _product_version_override != "" else (
				dynamic_ver if FileAccess.file_exists(VERSION_JSON_PATH) else sanitize_ascii_label(d.get("product_version", dynamic_ver), dynamic_ver, 24)
			)
			var clean_d := {
				"product_name": sanitize_ascii_label(d.get("product_name", "Campus Fight"), "Campus Fight", 48),
				"product_version": sanitize_ascii_label(resolved_ver, dynamic_ver, 24),
				"product_id": sanitize_credential_token(d.get("product_id", "")),
				"sandbox_id": sanitize_credential_token(d.get("sandbox_id", "")),
				"deployment_id": sanitize_credential_token(d.get("deployment_id", "")),
				"client_id": sanitize_credential_token(d.get("client_id", "")),
				"client_secret": sanitize_credential_token(d.get("client_secret", "")),
				"encryption_key": sanitize_credential_token(d.get("encryption_key", "")),
			}
			if str(clean_d["product_id"]) != "" and str(clean_d["client_id"]) != "" and str(clean_d["client_secret"]) != "":
				_cached_creds = clean_d
				break
	if not is_extension_loaded():
		_set_status("unconfigured", get_unavailable_reason())
	elif _validate_cached_credentials() != "":
		_set_status("unconfigured", get_unavailable_reason())
	elif _status == "unconfigured" or _status == "error":
		_set_status("idle", "全球联机节点就绪")


func save_user_credentials(creds: Dictionary) -> Error:
	var f := FileAccess.open(CREDS_USER_PATH, FileAccess.WRITE)
	if f == null:
		return ERR_CANT_OPEN
	f.store_string(JSON.stringify(creds, "\t") + "\n")
	f.close()
	reload_credentials()
	return OK


## Initializes EOS SDK + Platform (DisableOverlay for clean D3D12) + Anonymous Device ID login.
## Safe to call repeatedly; concurrent callers await the same initialization.
func ensure_ready_async(_display_name: String = "CF_Player") -> Dictionary:
	if is_ready():
		return {"ok": true, "puid": _local_puid, "error": ""}
	if not is_extension_loaded():
		var msg := get_unavailable_reason()
		_fail_init(msg)
		return {"ok": false, "puid": "", "error": msg}
	if not has_credentials():
		var msg := get_unavailable_reason()
		_set_status("unconfigured", msg)
		_last_error = msg
		_log_diag("Credentials unavailable: %s" % msg)
		return {"ok": false, "puid": "", "error": msg}

	if _init_in_progress:
		var deadline := Time.get_ticks_msec() + 26000
		while _init_in_progress and Time.get_ticks_msec() < deadline:
			if not is_inside_tree():
				return {"ok": false, "puid": "", "error": "已退出"}
			await get_tree().process_frame
		if is_ready():
			return {"ok": true, "puid": _local_puid, "error": ""}
		var wait_err := _last_error if _last_error != "" else (_status_detail if _status_detail != "" else "全球联机初始化超时，请重试")
		return {"ok": false, "puid": "", "error": wait_err}

	_init_in_progress = true
	_last_error = ""
	_set_status("initializing", "正在连接全球联机节点...")
	_log_diag("ensure_ready_async start | pid_len=%d sid_len=%d did_len=%d cid_len=%d sec_len=%d" % [
		str(_cached_creds.get("product_id", "")).length(),
		str(_cached_creds.get("sandbox_id", "")).length(),
		str(_cached_creds.get("deployment_id", "")).length(),
		str(_cached_creds.get("client_id", "")).length(),
		str(_cached_creds.get("client_secret", "")).length(),
	])

	# 1. Initialize EOS SDK
	if not EOS.Platform.PlatformInterface.is_initialized():
		var init_opts := EOS.Platform.InitializeOptions.new()
		init_opts.product_name = sanitize_ascii_label(_cached_creds.get("product_name", "Campus Fight"), "Campus Fight", 48)
		var prod_ver := get_product_version()
		init_opts.product_version = sanitize_ascii_label(prod_ver, resolve_product_version(), 24)
		var init_res: int = int(EOS.Platform.PlatformInterface.initialize(init_opts))
		if not (EOS.is_success(init_res) or init_res == EOS.Result.AlreadyConfigured):
			var msg := "全球联机引擎初始化失败 (%s)" % EOS.result_str(init_res)
			_fail_init(msg)
			return {"ok": false, "puid": "", "error": msg}

	# Bind SDK logging early so platform/login/P2P warnings are captured in user://network_diag.log
	_bind_eos_signals()
	EOS.Logging.LoggingInterface.set_log_level(EOS.Logging.LogCategory.AllCategories, EOS.Logging.LogLevel.Warning)

	# 2. Create EOS Platform (DisableOverlay -> zero D3D12 hook interference!)
	if not EOS.Platform.PlatformInterface.is_created():
		var cache_dir := ProjectSettings.globalize_path("user://eosg-cache")
		DirAccess.make_dir_recursive_absolute(cache_dir)
		var create_opts := EOS.Platform.CreateOptions.new()
		create_opts.product_id = sanitize_credential_token(_cached_creds.get("product_id", ""))
		create_opts.sandbox_id = sanitize_credential_token(_cached_creds.get("sandbox_id", ""))
		create_opts.deployment_id = sanitize_credential_token(_cached_creds.get("deployment_id", ""))
		create_opts.client_id = sanitize_credential_token(_cached_creds.get("client_id", ""))
		create_opts.client_secret = sanitize_credential_token(_cached_creds.get("client_secret", ""))
		var enc_key := sanitize_credential_token(_cached_creds.get("encryption_key", ""))
		if enc_key != "":
			create_opts.encryption_key = enc_key
		create_opts.cache_directory = cache_dir
		create_opts.flags = EOS.Platform.PlatformFlags.DisableOverlay
		create_opts.tick_budget_in_milliseconds = 4
		create_opts.task_network_timeout_seconds = 25.0

		var created: bool = EOS.Platform.PlatformInterface.create(create_opts)
		if not created:
			var msg := "全球联机平台启动失败（配置异常，请更新至最新版）"
			_fail_init(msg)
			return {"ok": false, "puid": "", "error": msg}

	_platform_ready = true
	_tick_enabled = true
	set_process(true)

	# 3. Configure P2P Relay Control: ALWAYS route Global Multiplayer over Epic Official Global Relays!
	# Proven across real USTC Campus Network (CERNET2 IPv6 + CGNAT) <-> Windows & macOS E2E:
	# AllowRelays can stall in IceConnectionFailed when direct ICE candidates mismatch across NAT/OS,
	# whereas ForceRelays connects reliably in ~1-2s on Win x64, macOS arm64 & Intel (LAN mode stays direct ENet).
	_apply_relay_policy()

	var q_opts := EOS.P2P.SetPacketQueueSizeOptions.new()
	q_opts.incoming_packet_queue_max_size_bytes = PACKET_QUEUE_BYTES
	q_opts.outgoing_packet_queue_max_size_bytes = PACKET_QUEUE_BYTES
	EOS.P2P.P2PInterface.set_packet_queue_size(q_opts)

	# 4. Anonymous Device ID Connect Login (ZERO Epic Account popup, strict pure-ASCII fields!)
	var login_attempt := await _login_anonymous_device_id(false)
	if not _platform_ready or not is_inside_tree():
		_init_in_progress = false
		return {"ok": false, "puid": "", "error": "已退出"}
	if not bool(login_attempt.get("ok", false)) and bool(login_attempt.get("retry_transient", false)):
		_log_diag("Transient EOS connect failure (%s); retrying once after 1.5s..." % str(login_attempt.get("code_str", "")))
		await get_tree().create_timer(1.5).timeout
		if not _platform_ready or not is_inside_tree():
			_init_in_progress = false
			return {"ok": false, "puid": "", "error": "已退出"}
		login_attempt = await _login_anonymous_device_id(true)
		if not _platform_ready or not is_inside_tree():
			_init_in_progress = false
			return {"ok": false, "puid": "", "error": "已退出"}
	if not bool(login_attempt.get("ok", false)) and bool(login_attempt.get("retry_with_fresh_device", false)):
		_log_diag("Stale/corrupt local DeviceID detected (%s); recreating cleanly..." % str(login_attempt.get("code_str", "")))
		await EOS.wait(EOS.Connect.ConnectInterface.delete_device_id(EOS.Connect.DeleteDeviceIdOptions.new()))
		if not _platform_ready or not is_inside_tree():
			_init_in_progress = false
			return {"ok": false, "puid": "", "error": "已退出"}
		login_attempt = await _login_anonymous_device_id(true)
		if not _platform_ready or not is_inside_tree():
			_init_in_progress = false
			return {"ok": false, "puid": "", "error": "已退出"}

	if not bool(login_attempt.get("ok", false)):
		var msg := str(login_attempt.get("error", "全球联机连接失败，请检查网络或切换局域网联机"))
		_fail_init(msg)
		return {"ok": false, "puid": "", "error": msg}

	var puid := str(login_attempt.get("puid", "")).strip_edges()
	if puid == "" and IEOS.connect_interface_get_logged_in_users_count() > 0:
		puid = str(IEOS.connect_interface_get_logged_in_user_by_index(0))

	if puid == "":
		var msg := "全球联机认证未返回有效 ID，请重试"
		_fail_init(msg)
		return {"ok": false, "puid": "", "error": msg}

	_local_puid = puid
	_logged_in = true
	_init_in_progress = false
	_last_error = ""
	_set_status("ready", "全球联机节点已连接")
	eos_logged_in.emit(_local_puid)
	_log_diag("Anonymous DeviceID ready | puid=%s... | Relay=ForceRelays" % _local_puid.substr(0, 10))
	print("[EosTransport] Anonymous DeviceID ready | puid=%s... | Relay=ForceRelays" % _local_puid.substr(0, 10))
	return {"ok": true, "puid": _local_puid, "error": ""}


func set_relay_policy(relay_control_val: int) -> void:
	_relay_control_override = relay_control_val
	_apply_relay_policy()


func reset_relay_policy_default() -> void:
	_relay_control_override = -1
	_apply_relay_policy()


func _apply_relay_policy() -> void:
	if not is_extension_loaded() or not EOS.Platform.PlatformInterface.is_created():
		return
	var target_rc: int = _relay_control_override if _relay_control_override >= 0 else int(EOS.P2P.RelayControl.ForceRelays)
	var rc_opts := EOS.P2P.SetRelayControlOptions.new()
	rc_opts.relay_control = target_rc
	var rc_res: int = int(EOS.P2P.P2PInterface.set_relay_control(rc_opts))
	if not EOS.is_success(rc_res):
		_log_diag("WARN: set_relay_control(%d) returned %s" % [target_rc, EOS.result_str(rc_res)])


func _login_anonymous_device_id(is_retry: bool) -> Dictionary:
	var dev_opts := EOS.Connect.CreateDeviceIdOptions.new()
	# Always use clean pure-ASCII device_model so localized OS OEM names never fail EOS_InvalidParameters
	dev_opts.device_model = "macOS Mac" if OS.get_name() == "macOS" else "Windows PC"
	var dev_ret: Dictionary = await EOS.wait(EOS.Connect.ConnectInterface.create_device_id(dev_opts))
	if not _platform_ready or not is_inside_tree():
		return {"ok": false, "puid": "", "code_str": "Shutdown", "retry_with_fresh_device": false, "error": "已退出"}
	var dev_res: int = int(dev_ret.get("result_code", -1))
	if not (EOS.is_success(dev_res) or dev_res == EOS.Result.DuplicateNotAllowed):
		var cstr := EOS.result_str(dev_res)
		_log_diag("create_device_id failed: %s (%d)" % [cstr, dev_res])
		var can_reset_create := (not is_retry) and (
			dev_res == EOS.Result.UnexpectedError
			or dev_res == EOS.Result.InvalidAuth
			or dev_res == EOS.Result.InvalidCredentials
		)
		return {
			"ok": false,
			"puid": "",
			"code_str": cstr,
			"retry_with_fresh_device": can_reset_create,
			"error": _friendly_eos_error("设备初始化失败", dev_res),
		}

	var login_opts := EOS.Connect.LoginOptions.new()
	login_opts.credentials = EOS.Connect.Credentials.new()
	login_opts.credentials.type = EOS.ExternalCredentialType.DeviceidAccessToken
	login_opts.credentials.token = null
	login_opts.user_login_info = EOS.Connect.UserLoginInfo.new()
	# Pure ASCII <= 32 UTF-8 bytes; real Chinese player nickname is synced over our own game RPC!
	login_opts.user_login_info.display_name = "CF_Player"
	_last_login_opts = login_opts

	var login_ret: Dictionary = await EOS.wait(EOS.Connect.ConnectInterface.login(login_opts))
	var login_res: int = int(login_ret.get("result_code", -1))
	var puid := str(login_ret.get("local_user_id", "")).strip_edges()

	if login_res == EOS.Result.InvalidUser and login_ret.get("continuance_token") != null:
		var cu_opts := EOS.Connect.CreateUserOptions.new()
		cu_opts.continuance_token = login_ret.get("continuance_token")
		var cu_ret: Dictionary = await EOS.wait(EOS.Connect.ConnectInterface.create_user(cu_opts))
		var cu_res: int = int(cu_ret.get("result_code", -1))
		if not EOS.is_success(cu_res):
			var cstr2 := EOS.result_str(cu_res)
			_log_diag("create_user failed: %s (%d)" % [cstr2, cu_res])
			return {
				"ok": false,
				"puid": "",
				"code_str": cstr2,
				"retry_with_fresh_device": false,
				"error": _friendly_eos_error("注册临时联机档案失败", cu_res),
			}
		puid = str(cu_ret.get("local_user_id", "")).strip_edges()
	elif not EOS.is_success(login_res):
		var cstr3 := EOS.result_str(login_res)
		_log_diag("connect_login failed: %s (%d)" % [cstr3, login_res])
		var can_reset_dev := (not is_retry) and (
			login_res == EOS.Result.InvalidAuth
			or login_res == EOS.Result.NotFound
			or login_res == EOS.Result.ConnectExternalTokenValidationFailed
			or login_res == EOS.Result.InvalidCredentials
			or login_res == EOS.Result.UnexpectedError
		)
		var can_retry_transient := (not is_retry) and (
			login_res == EOS.Result.NoConnection
			or login_res == EOS.Result.TimedOut
			or login_res == EOS.Result.NetworkDisconnected
		)
		return {
			"ok": false,
			"puid": "",
			"code_str": cstr3,
			"retry_with_fresh_device": can_reset_dev,
			"retry_transient": can_retry_transient,
			"error": _friendly_eos_error("连接全球节点失败", login_res),
		}

	return {"ok": true, "puid": puid, "code_str": "Success", "retry_with_fresh_device": false, "error": ""}


func _friendly_eos_error(prefix: String, code: int) -> String:
	var code_name := EOS.result_str(code)
	if code == EOS.Result.TimedOut or code == EOS.Result.NoConnection or code == EOS.Result.NetworkDisconnected:
		return "%s：网络连接超时，请检查网络或切换局域网联机" % prefix
	if code == EOS.Result.InvalidParameters:
		return "%s：参数异常 (%s)" % [prefix, code_name]
	if code == EOS.Result.InvalidAuth or code == EOS.Result.AccessDenied:
		return "%s：服务鉴权被拒绝 (%s)" % [prefix, code_name]
	return "%s (%s)" % [prefix, code_name]


func _fail_init(msg: String) -> void:
	_init_in_progress = false
	_last_error = msg
	_set_status("error", msg)
	_log_diag("ERROR: %s" % msg)
	push_warning("[EosTransport] " + msg)
	eos_failed.emit(msg)


func create_host_peer(socket_id: String) -> MultiplayerPeer:
	if not is_ready():
		return null
	_apply_relay_policy()
	var peer: MultiplayerPeer = ClassDB.instantiate("EOSGMultiplayerPeer") as MultiplayerPeer
	if peer == null:
		_last_error = "无法创建全球联机服务端实例"
		_log_diag("ERROR: instantiate EOSGMultiplayerPeer returned null")
		return null
	if peer.has_method("set_is_polling"):
		peer.call("set_is_polling", true)
	if peer.has_method("set_auto_accept_connection_requests"):
		peer.call("set_auto_accept_connection_requests", true)
	if peer.has_method("set_allow_delayed_delivery"):
		peer.call("set_allow_delayed_delivery", true)
	var err: int = int(peer.call("create_server", socket_id))
	if err != OK:
		_last_error = "创建全球房间服务失败 (err=%d)" % err
		_log_diag("ERROR: create_server(%s) failed err=%d" % [socket_id, err])
		peer.close()
		return null
	_log_diag("create_host_peer OK | socket=%s" % socket_id)
	return peer


func create_client_peer(socket_id: String, host_puid: String) -> MultiplayerPeer:
	if not is_ready():
		return null
	_apply_relay_policy()
	if host_puid == get_local_product_user_id():
		_last_error = "不能在同一台电脑上加入自己的全球房间（同机双开请改用局域网联机）"
		_log_diag("BLOCKED: client tried to join own PUID (%s...)" % host_puid.substr(0, 10))
		return null
	var peer: MultiplayerPeer = ClassDB.instantiate("EOSGMultiplayerPeer") as MultiplayerPeer
	if peer == null:
		_last_error = "无法创建全球联机客户端实例"
		_log_diag("ERROR: instantiate EOSGMultiplayerPeer returned null")
		return null
	if peer.has_method("set_is_polling"):
		peer.call("set_is_polling", true)
	if peer.has_method("set_auto_accept_connection_requests"):
		peer.call("set_auto_accept_connection_requests", true)
	if peer.has_method("set_allow_delayed_delivery"):
		peer.call("set_allow_delayed_delivery", true)
	var err: int = int(peer.call("create_client", socket_id, host_puid))
	if err != OK:
		_last_error = "发起全球联机握手失败 (err=%d)" % err
		_log_diag("ERROR: create_client(%s, %s...) failed err=%d" % [socket_id, host_puid.substr(0, 10), err])
		peer.close()
		return null
	_log_diag("create_client_peer OK | socket=%s host=%s..." % [socket_id, host_puid.substr(0, 10)])
	return peer


func shutdown() -> void:
	_init_in_progress = false
	_tick_enabled = false
	set_process(false)
	_unbind_eos_signals()
	_logged_in = false
	_local_puid = ""
	if _platform_ready and is_extension_loaded():
		_platform_ready = false
		_teardown_mediator_before_release()
		if EOS.Platform.PlatformInterface.is_created():
			EOS.Platform.PlatformInterface.release()
		if EOS.Platform.PlatformInterface.is_initialized():
			EOS.Platform.PlatformInterface.shutdown()


static func _teardown_mediator_before_release() -> void:
	if not Engine.has_singleton("IEOS"):
		return
	if Engine.has_singleton("EOSGPacketPeerMediator"):
		var med: Variant = Engine.get_singleton("EOSGPacketPeerMediator")
		if is_instance_valid(med) and med is Object:
			var cb := Callable(med as Object, "_on_connect_login_status_changed")
			if IEOS.is_connected("connect_interface_login_status_changed", cb):
				IEOS.disconnect("connect_interface_login_status_changed", cb)
	if EOS.Platform.PlatformInterface.is_created():
		var nids: Dictionary = EOS.Platform.PlatformInterface.get_notification_ids()
		if nids.has("connect_interface_login_status_changed"):
			IEOS.connect_interface_remove_notify_login_status_changed(int(nids["connect_interface_login_status_changed"]))
		if nids.has("connect_interface_auth_expiration"):
			IEOS.connect_interface_remove_notify_auth_expiration(int(nids["connect_interface_auth_expiration"]))


func _bind_eos_signals() -> void:
	if _signals_bound or not is_extension_loaded():
		return
	_signals_bound = true
	if IEOS.has_signal("connect_interface_auth_expiration") and not IEOS.connect_interface_auth_expiration.is_connected(_on_auth_expiring):
		IEOS.connect_interface_auth_expiration.connect(_on_auth_expiring)
	if IEOS.has_signal("connect_interface_login_status_changed") and not IEOS.connect_interface_login_status_changed.is_connected(_on_login_status_changed):
		IEOS.connect_interface_login_status_changed.connect(_on_login_status_changed)
	if IEOS.has_signal("logging_interface_log_message") and not IEOS.is_connected("logging_interface_log_message", _on_eos_sdk_log):
		IEOS.connect("logging_interface_log_message", _on_eos_sdk_log)


func _unbind_eos_signals() -> void:
	if not _signals_bound or not is_extension_loaded():
		_signals_bound = false
		return
	_signals_bound = false
	if IEOS.has_signal("connect_interface_auth_expiration") and IEOS.connect_interface_auth_expiration.is_connected(_on_auth_expiring):
		IEOS.connect_interface_auth_expiration.disconnect(_on_auth_expiring)
	if IEOS.has_signal("connect_interface_login_status_changed") and IEOS.connect_interface_login_status_changed.is_connected(_on_login_status_changed):
		IEOS.connect_interface_login_status_changed.disconnect(_on_login_status_changed)
	if IEOS.has_signal("logging_interface_log_message") and IEOS.is_connected("logging_interface_log_message", _on_eos_sdk_log):
		IEOS.disconnect("logging_interface_log_message", _on_eos_sdk_log)


func _on_eos_sdk_log(msg: Dictionary) -> void:
	var lvl := int(msg.get("level", 400))
	var cat := str(msg.get("category", ""))
	var txt := str(msg.get("message", ""))
	if lvl <= 300: # Fatal / Error / Warning
		_log_diag("[EOS_SDK lvl=%d %s] %s" % [lvl, cat, txt])


func _on_auth_expiring(_data: Dictionary) -> void:
	if _last_login_opts != null and _platform_ready and is_extension_loaded():
		EOS.Connect.ConnectInterface.login(_last_login_opts)


func _on_login_status_changed(data: Dictionary) -> void:
	if int(data.get("current_status", 0)) == EOS.LoginStatus.LoggedIn:
		var uid := str(data.get("local_user_id", "")).strip_edges()
		if uid != "":
			_local_puid = uid
			_logged_in = true
	elif str(data.get("local_user_id", "")) == _local_puid:
		_logged_in = false
		_local_puid = ""


func _set_status(st: String, detail: String) -> void:
	_status = st
	_status_detail = detail
	eos_status_changed.emit(_status, _status_detail)


func _log_diag(line: String) -> void:
	var stamp := Time.get_datetime_string_from_system()
	_diag_lines.append("[%s] %s" % [stamp, line])
	while _diag_lines.size() > MAX_DIAG_LINES:
		_diag_lines.pop_front()
	var f := FileAccess.open(DIAG_LOG_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(_diag_lines) + "\n")
		f.close()

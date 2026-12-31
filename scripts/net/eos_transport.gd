class_name EosTransport
extends Node
## Lightweight, Self-Contained Epic Online Services (EOS) Transport Controller for USTC: BREACH.
## - Zero [autoload] bloat: mounted as a child node of NetworkManager.
## - Anonymous Device ID Login (EOS Connect): players NEVER see an Epic login screen or need an Epic account!
## - Automatic P2P Direct -> Epic Official Global Relay fallback (AllowRelays), penetrating Chinese campus
##   AP Isolation & Symmetric NAT without requiring players to install VPNs or configure firewalls.
## - Safe for public GitHub repositories: reads credentials from gitignored `res://data/eos_credentials.local.json`
##   or `user://eos_credentials.json` (fallback `res://data/eos_credentials.json`).

signal eos_status_changed(status: String, detail: String)
signal eos_logged_in(product_user_id: String)
signal eos_failed(reason: String)

const CREDS_USER_PATH := "user://eos_credentials.json"
const CREDS_LOCAL_RES_PATH := "res://data/eos_credentials.local.json"
const CREDS_DEFAULT_RES_PATH := "res://data/eos_credentials.json"
const PACKET_QUEUE_BYTES := 8 * 1024 * 1024 # 8 MiB send/recv queue for destruction bursts

var _status: String = "idle" # "idle" | "unconfigured" | "initializing" | "ready" | "error"
var _status_detail: String = ""
var _platform_ready: bool = false
var _logged_in: bool = false
var _init_in_progress: bool = false
var _local_puid: String = ""
var _last_login_opts: Object = null
var _cached_creds: Dictionary = {}
var _signals_bound: bool = false
var _tick_enabled: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	reload_credentials()


func _exit_tree() -> void:
	shutdown()


func _process(_delta: float) -> void:
	if _tick_enabled and Engine.has_singleton("IEOS"):
		IEOS.tick()


func is_extension_loaded() -> bool:
	return Engine.has_singleton("IEOS") and ClassDB.class_exists("EOSGMultiplayerPeer")


func has_credentials() -> bool:
	if _cached_creds.is_empty():
		reload_credentials()
	return (
		str(_cached_creds.get("product_id", "")).strip_edges() != ""
		and str(_cached_creds.get("sandbox_id", "")).strip_edges() != ""
		and str(_cached_creds.get("deployment_id", "")).strip_edges() != ""
		and str(_cached_creds.get("client_id", "")).strip_edges() != ""
		and str(_cached_creds.get("client_secret", "")).strip_edges() != ""
	)


func is_available() -> bool:
	return is_extension_loaded() and has_credentials()


func is_ready() -> bool:
	return _platform_ready and _logged_in and _local_puid != ""


func get_status() -> String:
	return _status


func get_status_detail() -> String:
	return _status_detail


func get_local_product_user_id() -> String:
	if _local_puid != "":
		return _local_puid
	if is_extension_loaded() and _platform_ready:
		if IEOS.connect_interface_get_logged_in_users_count() > 0:
			_local_puid = str(IEOS.connect_interface_get_logged_in_user_by_index(0))
	return _local_puid


func reload_credentials() -> void:
	_cached_creds.clear()
	for p in [CREDS_USER_PATH, CREDS_LOCAL_RES_PATH, CREDS_DEFAULT_RES_PATH]:
		if not FileAccess.file_exists(p):
			continue
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
		if parsed is Dictionary:
			var d := parsed as Dictionary
			if str(d.get("product_id", "")).strip_edges() != "" and str(d.get("client_id", "")).strip_edges() != "":
				_cached_creds = d.duplicate(true)
				break
	if not is_extension_loaded():
		_set_status("unconfigured", "未加载 EOS 原生扩展")
	elif not has_credentials():
		_set_status("unconfigured", "待填入 Epic EOS 免费密钥")
	elif _status == "unconfigured":
		_set_status("idle", "Epic EOS 节点就绪（免账号匿名接入）")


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
func ensure_ready_async(display_name: String = "USTC_Operator") -> Dictionary:
	if is_ready():
		return {"ok": true, "puid": _local_puid, "error": ""}
	if not is_extension_loaded():
		var msg := "缺少 EOSG 动态库（请完整解压游戏文件夹运行）"
		_set_status("error", msg)
		return {"ok": false, "puid": "", "error": msg}
	if not has_credentials():
		var msg := "尚未配置 Epic EOS 开发者密钥（请将 5 串免费 ID 填入 eos_credentials.json）"
		_set_status("unconfigured", msg)
		return {"ok": false, "puid": "", "error": msg}

	if _init_in_progress:
		var deadline := Time.get_ticks_msec() + 18000
		while _init_in_progress and Time.get_ticks_msec() < deadline:
			if not is_inside_tree():
				return {"ok": false, "puid": "", "error": "已退出"}
			await get_tree().process_frame
		if is_ready():
			return {"ok": true, "puid": _local_puid, "error": ""}
		return {"ok": false, "puid": "", "error": _status_detail if _status_detail != "" else "EOS 初始化超时"}

	_init_in_progress = true
	_set_status("initializing", "正在连接 Epic EOS 全球节点（匿名免登）...")

	# 1. Initialize EOS SDK
	if not EOS.Platform.PlatformInterface.is_initialized():
		var init_opts := EOS.Platform.InitializeOptions.new()
		init_opts.product_name = str(_cached_creds.get("product_name", "USTC Breach")).strip_edges()
		if init_opts.product_name == "":
			init_opts.product_name = "USTC Breach"
		init_opts.product_version = str(_cached_creds.get("product_version", "4.2.0")).strip_edges()
		if init_opts.product_version == "":
			init_opts.product_version = "4.2.0"
		var init_res: int = int(EOS.Platform.PlatformInterface.initialize(init_opts))
		if not (EOS.is_success(init_res) or init_res == EOS.Result.AlreadyConfigured):
			_init_in_progress = false
			var msg := "EOS SDK 初始化失败 (%s)" % EOS.result_str(init_res)
			_set_status("error", msg)
			eos_failed.emit(msg)
			return {"ok": false, "puid": "", "error": msg}

	# 2. Create EOS Platform (DisableOverlay -> zero D3D12 hook interference!)
	if not EOS.Platform.PlatformInterface.is_created():
		var cache_dir := ProjectSettings.globalize_path("user://eosg-cache")
		DirAccess.make_dir_recursive_absolute(cache_dir)
		var create_opts := EOS.Platform.CreateOptions.new()
		create_opts.product_id = str(_cached_creds.get("product_id", "")).strip_edges()
		create_opts.sandbox_id = str(_cached_creds.get("sandbox_id", "")).strip_edges()
		create_opts.deployment_id = str(_cached_creds.get("deployment_id", "")).strip_edges()
		create_opts.client_id = str(_cached_creds.get("client_id", "")).strip_edges()
		create_opts.client_secret = str(_cached_creds.get("client_secret", "")).strip_edges()
		var enc_key := str(_cached_creds.get("encryption_key", "")).strip_edges()
		if enc_key != "":
			create_opts.encryption_key = enc_key
		create_opts.cache_directory = cache_dir
		create_opts.flags = EOS.Platform.PlatformFlags.DisableOverlay
		create_opts.tick_budget_in_milliseconds = 4
		create_opts.task_network_timeout_seconds = 15.0

		var created: bool = EOS.Platform.PlatformInterface.create(create_opts)
		if not created:
			_init_in_progress = false
			var msg := "EOS 平台创建失败（请核对 5 串 Epic 密钥是否匹配同一 Deployment）"
			_set_status("error", msg)
			eos_failed.emit(msg)
			return {"ok": false, "puid": "", "error": msg}

	_platform_ready = true
	_tick_enabled = true
	set_process(true)
	_bind_eos_signals()

	# Keep EOS SDK logging quiet in Release builds (errors/warnings only)
	EOS.Logging.LoggingInterface.set_log_level(EOS.Logging.LogCategory.AllCategories, EOS.Logging.LogLevel.Warning)

	# 3. Configure P2P Relay Control: direct P2P first -> automatic Epic Official Relay fallback!
	var rc_opts := EOS.P2P.SetRelayControlOptions.new()
	rc_opts.relay_control = EOS.P2P.RelayControl.AllowRelays
	EOS.P2P.P2PInterface.set_relay_control(rc_opts)

	var q_opts := EOS.P2P.SetPacketQueueSizeOptions.new()
	q_opts.incoming_packet_queue_max_size_bytes = PACKET_QUEUE_BYTES
	q_opts.outgoing_packet_queue_max_size_bytes = PACKET_QUEUE_BYTES
	EOS.P2P.P2PInterface.set_packet_queue_size(q_opts)

	# 4. Anonymous Device ID Connect Login (ZERO Epic Account popup!)
	var clean_name := display_name.strip_edges()
	if clean_name == "":
		clean_name = "USTC_Operator"
	if clean_name.length() > 32:
		clean_name = clean_name.substr(0, 32)

	var dev_opts := EOS.Connect.CreateDeviceIdOptions.new()
	dev_opts.device_model = "%s %s" % [OS.get_name(), OS.get_model_name()]
	var dev_ret: Dictionary = await EOS.Connect.ConnectInterface.create_device_id(dev_opts).completed
	var dev_res: int = int(dev_ret.get("result_code", -1))
	if not (EOS.is_success(dev_res) or dev_res == EOS.Result.DuplicateNotAllowed):
		_init_in_progress = false
		var msg := "EOS 匿名设备标识创建失败 (%s)" % EOS.result_str(dev_res)
		_set_status("error", msg)
		eos_failed.emit(msg)
		return {"ok": false, "puid": "", "error": msg}

	var login_opts := EOS.Connect.LoginOptions.new()
	login_opts.credentials = EOS.Connect.Credentials.new()
	login_opts.credentials.type = EOS.ExternalCredentialType.DeviceidAccessToken
	login_opts.credentials.token = null
	login_opts.user_login_info = EOS.Connect.UserLoginInfo.new()
	login_opts.user_login_info.display_name = clean_name
	_last_login_opts = login_opts

	var login_ret: Dictionary = await EOS.Connect.ConnectInterface.login(login_opts).completed
	var login_res: int = int(login_ret.get("result_code", -1))
	var puid := str(login_ret.get("local_user_id", "")).strip_edges()

	if login_res == EOS.Result.InvalidUser and login_ret.get("continuance_token") != null:
		var cu_opts := EOS.Connect.CreateUserOptions.new()
		cu_opts.continuance_token = login_ret.get("continuance_token")
		var cu_ret: Dictionary = await EOS.Connect.ConnectInterface.create_user(cu_opts).completed
		var cu_res: int = int(cu_ret.get("result_code", -1))
		if not EOS.is_success(cu_res):
			_init_in_progress = false
			var msg := "EOS 匿名档案注册失败 (%s)" % EOS.result_str(cu_res)
			_set_status("error", msg)
			eos_failed.emit(msg)
			return {"ok": false, "puid": "", "error": msg}
		puid = str(cu_ret.get("local_user_id", "")).strip_edges()
	elif not EOS.is_success(login_res):
		_init_in_progress = false
		var msg := "EOS 匿名接入失败 (%s，请检查 Client Policy 是否勾选 Connect + DeviceID)" % EOS.result_str(login_res)
		_set_status("error", msg)
		eos_failed.emit(msg)
		return {"ok": false, "puid": "", "error": msg}

	if puid == "" and IEOS.connect_interface_get_logged_in_users_count() > 0:
		puid = str(IEOS.connect_interface_get_logged_in_user_by_index(0))

	if puid == "":
		_init_in_progress = false
		var msg := "EOS 登录未返回有效用户 ID"
		_set_status("error", msg)
		eos_failed.emit(msg)
		return {"ok": false, "puid": "", "error": msg}

	_local_puid = puid
	_logged_in = true
	_init_in_progress = false
	_set_status("ready", "Epic EOS 全球中继就绪（匿名免登）")
	eos_logged_in.emit(_local_puid)
	print("[EosTransport] Anonymous DeviceID ready | puid=%s... | Relay=AllowRelays" % _local_puid.substr(0, 10))
	return {"ok": true, "puid": _local_puid, "error": ""}


func create_host_peer(socket_id: String) -> MultiplayerPeer:
	if not is_ready():
		return null
	var peer: MultiplayerPeer = ClassDB.instantiate("EOSGMultiplayerPeer") as MultiplayerPeer
	if peer == null:
		return null
	if peer.has_method("set_auto_accept_connection_requests"):
		peer.call("set_auto_accept_connection_requests", true)
	if peer.has_method("set_allow_delayed_delivery"):
		peer.call("set_allow_delayed_delivery", true)
	var err: int = int(peer.call("create_server", socket_id))
	if err != OK:
		peer.close()
		return null
	return peer


func create_client_peer(socket_id: String, host_puid: String) -> MultiplayerPeer:
	if not is_ready():
		return null
	var peer: MultiplayerPeer = ClassDB.instantiate("EOSGMultiplayerPeer") as MultiplayerPeer
	if peer == null:
		return null
	if peer.has_method("set_allow_delayed_delivery"):
		peer.call("set_allow_delayed_delivery", true)
	var err: int = int(peer.call("create_client", socket_id, host_puid))
	if err != OK:
		peer.close()
		return null
	return peer


func shutdown() -> void:
	_tick_enabled = false
	set_process(false)
	_unbind_eos_signals()
	_logged_in = false
	_local_puid = ""
	if _platform_ready and is_extension_loaded():
		_platform_ready = false
		if EOS.Platform.PlatformInterface.is_created():
			EOS.Platform.PlatformInterface.release()
		if EOS.Platform.PlatformInterface.is_initialized():
			EOS.Platform.PlatformInterface.shutdown()


func _bind_eos_signals() -> void:
	if _signals_bound or not is_extension_loaded():
		return
	_signals_bound = true
	if not IEOS.connect_interface_auth_expiration.is_connected(_on_auth_expiring):
		IEOS.connect_interface_auth_expiration.connect(_on_auth_expiring)
	if not IEOS.connect_interface_login_status_changed.is_connected(_on_login_status_changed):
		IEOS.connect_interface_login_status_changed.connect(_on_login_status_changed)


func _unbind_eos_signals() -> void:
	if not _signals_bound or not is_extension_loaded():
		_signals_bound = false
		return
	_signals_bound = false
	if IEOS.connect_interface_auth_expiration.is_connected(_on_auth_expiring):
		IEOS.connect_interface_auth_expiration.disconnect(_on_auth_expiring)
	if IEOS.connect_interface_login_status_changed.is_connected(_on_login_status_changed):
		IEOS.connect_interface_login_status_changed.disconnect(_on_login_status_changed)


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

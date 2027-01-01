extends Node
## Cross-Platform Headless Smoke & Multiplayer Parity Test (Windows & macOS CI)
## Launched via: <binary> --headless --qa-script <path/to/crossplay_smoke_test.gd>
## Verifies:
##   1. All 5 modular packs/*.pck mounted (when standalone) & full campus world built.
##   2. EOS GDExtension loaded + credentials valid + live EOS Connect login + USTCE-... Room Code.
##   3. Dual-stack ENet LAN Host bind + USTC-... Room Code roundtrip.
##   4. Deterministic RPC protocol fingerprint matching across Windows and macOS.

var _main: Node = null
var _checks: Array[Dictionary] = []


func run_qa(main_node: Node) -> void:
	_main = main_node
	print("[CROSSPLAY_SMOKE] Starting on OS=%s arch=%s exported=%s" % [
		OS.get_name(),
		Engine.get_architecture_name(),
		str(not OS.has_feature("editor")),
	])

	await _wait_frames(12)

	# 1. Modular Packs & World Integrity
	var is_standalone: bool = not OS.has_feature("editor")
	var mounted_packs: PackedStringArray = ProjectSettings.get_setting("campus_fight/mounted_packs", PackedStringArray())
	var cw: Node = _main.get("campus_world")
	var ds: Node = cw.get("destruction_system") if is_instance_valid(cw) else null
	var blocks: int = int(ds.call("get_total_block_count")) if is_instance_valid(ds) else 0
	var wings: int = (ds.call("get_wing_ids") as Array).size() if is_instance_valid(ds) and ds.has_method("get_wing_ids") else 0
	var stats: Dictionary = cw.call("get_world_stats") as Dictionary if is_instance_valid(cw) else {}
	var trees: int = int(stats.get("total_trees", 0))

	_check("modular_packs_and_world",
		((not is_standalone) or mounted_packs.size() == 5)
		and blocks >= 160000
		and wings == 12
		and trees >= 500,
		{
			"standalone": is_standalone,
			"mounted_packs": Array(mounted_packs),
			"blocks": blocks,
			"wings": wings,
			"trees": trees,
		}
	)

	# 2. Updater Version & Protocol Fingerprint (must match bit-for-bit across Windows & macOS!)
	var nm: Node = get_node_or_null("/root/NetworkManager")
	var updater: Node = _main.get("updater_manager")
	var cur_ver: String = str(updater.call("get_current_version")) if is_instance_valid(updater) else ""
	var rpc_fp: String = _compute_rpc_fingerprint(nm)
	_check("version_and_rpc_fingerprint",
		is_instance_valid(nm) and cur_ver != "" and rpc_fp.length() == 64,
		{
			"os": OS.get_name(),
			"version": cur_ver,
			"rpc_sha256": rpc_fp,
		}
	)

	# 3. EOS GDExtension + Live Global Room Creation & Room Code Parity
	var eos_ext: bool = bool(nm.call("is_eos_extension_loaded")) if is_instance_valid(nm) else false
	var eos_avail: bool = bool(nm.call("is_eos_available")) if is_instance_valid(nm) else false
	var eos_status_before: Dictionary = nm.call("get_eos_status") as Dictionary if is_instance_valid(nm) else {}

	var eos_host_ok: bool = false
	var eos_code: String = ""
	var eos_decoded: Dictionary = {}
	var eos_err_detail: String = ""

	if is_instance_valid(nm) and eos_ext and eos_avail:
		var host_err: int = int(nm.call("host_room", {
			"mode": "ffa",
			"use_eos": true,
			"room_name": "CrossPlaySmoke",
			"host_name": "SmokeHost",
			"bot_count": 0,
			"skip_nat_probe": true,
			"skip_signaling": true,
		}))
		if host_err == OK:
			var deadline: int = Time.get_ticks_msec() + 24000
			while Time.get_ticks_msec() < deadline:
				var pending: bool = bool(nm.call("is_eos_host_pending"))
				var in_eos: bool = bool(nm.call("is_eos_mode"))
				if not pending and in_eos:
					break
				var st_now: Dictionary = nm.call("get_eos_status") as Dictionary
				if str(st_now.get("status", "")) == "error":
					eos_err_detail = str(st_now.get("error", st_now.get("detail", "")))
					break
				await get_tree().process_frame
			eos_code = str(nm.call("get_room_code"))
			if eos_code != "":
				eos_decoded = nm.call("decode_room_code", eos_code) as Dictionary
				eos_host_ok = (
					bool(nm.call("is_eos_mode"))
					and eos_code.begins_with("USTCE-")
					and bool(eos_decoded.get("valid", false))
					and int(eos_decoded.get("version", 0)) == 4
					and str(eos_decoded.get("eos_puid", "")) != ""
					and str(eos_decoded.get("eos_socket", "")) != ""
				)
			if eos_err_detail == "":
				var st_end: Dictionary = nm.call("get_eos_status") as Dictionary
				eos_err_detail = str(st_end.get("error", st_end.get("detail", "")))
			nm.call("leave_room", false, "smoke_done")
		else:
			eos_err_detail = "host_room returned err=%d" % host_err
	else:
		eos_err_detail = str(eos_status_before.get("detail", "EOS unavailable"))

	_check("eos_global_multiplayer_ready",
		eos_ext and eos_avail and eos_host_ok,
		{
			"eos_ext": eos_ext,
			"eos_avail": eos_avail,
			"eos_host_ok": eos_host_ok,
			"code_prefix": eos_code.left(12),
			"decoded_ver": int(eos_decoded.get("version", 0)),
			"detail": eos_err_detail,
		}
	)

	# 4. Dual-Stack ENet LAN Host & Room Code Roundtrip
	var lan_err: int = -1
	var lan_code: String = ""
	var lan_decoded: Dictionary = {}
	if is_instance_valid(nm):
		lan_err = int(nm.call("host_room", {
			"mode": "ffa",
			"use_eos": false,
			"port": 17777,
			"room_name": "LANSmoke",
			"host_name": "SmokeLAN",
			"bot_count": 0,
			"skip_nat_probe": true,
			"skip_signaling": true,
		}))
		await _wait_frames(6)
		if lan_err == OK:
			lan_code = str(nm.call("get_room_code"))
			lan_decoded = nm.call("decode_room_code", lan_code) as Dictionary
		nm.call("leave_room", false, "smoke_done")

	_check("enet_lan_multiplayer_ready",
		lan_err == OK
		and lan_code != ""
		and bool(lan_decoded.get("valid", false))
		and int(lan_decoded.get("port", 0)) == 17777,
		{
			"lan_err": lan_err,
			"code_prefix": lan_code.left(12),
			"decoded_port": int(lan_decoded.get("port", 0)),
		}
	)

	await _wait_frames(6)
	var passed: int = 0
	var failed_names: Array[String] = []
	for c in _checks:
		if bool(c["passed"]):
			passed += 1
		else:
			failed_names.append(str(c["name"]))
	var ok_all: bool = failed_names.is_empty()
	print("[CROSSPLAY_SMOKE_SUMMARY] os=%s passed=%d/%d all_passed=%s failed=%s rpc_sha256=%s" % [
		OS.get_name(), passed, _checks.size(), str(ok_all), str(failed_names), rpc_fp
	])
	await _wait_frames(3)
	get_tree().quit(0 if ok_all else 1)


func _compute_rpc_fingerprint(nm: Node) -> String:
	if not is_instance_valid(nm):
		return ""
	var sc: Script = nm.get_script() as Script
	if sc == null:
		return ""
	var sigs: Array[String] = []
	for m in sc.get_script_method_list():
		if m is Dictionary:
			var md := m as Dictionary
			var mname := str(md.get("name", ""))
			if mname.begins_with("_rpc_") or mname.begins_with("rpc_"):
				var arg_count: int = (md.get("args", []) as Array).size()
				sigs.append("%s/%d" % [mname, arg_count])
	sigs.sort()
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update("\n".join(sigs).to_utf8_buffer())
	return ctx.finish().hex_encode().to_lower()


func _check(name_s: String, passed: bool, details: Dictionary) -> void:
	_checks.append({"name": name_s, "passed": passed, "details": details})
	print("[CROSSPLAY_SMOKE] %s | %s | %s" % ["PASS" if passed else "FAIL", name_s, JSON.stringify(details)])


func _wait_frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame

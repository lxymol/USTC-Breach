extends Node
## Plan 2 Empirical Challenger Regression & Boundary QA Suite (v4.6.0 -> v4.7.0)
## Probes:
##   1. Frozen Baseline SHA-256 (project.godot + 6 autoloads), NetworkManager RPC parity,
##      zero \uXXXX / PingFang-SC / set_script( / CACHE_MODE_IGNORE hygiene.
##   2. Geometry & Placement: 14 Energy Canisters + 4 Updraft Vents + 6 Supply Drop spots
##      (>= 4.0m clear of all spawns, clear of raised lawns/SGY stair/SGY mech-room, valid solid floor within 0.3m).
##   3. Crouch-Slide vs Low Ceiling (<1.81m), Teleport/Respawn/Death resets, Slide-Hop, Updraft Cancel.
##   4. Energy Canister Chain Recursion Safety & Mid-Fuse Match Reset/Teardown Cleanup.
##   5. Supply Drop Overshield (+50 absorb partial 30->20, overflow 70->0+hp, expiry, death/restart)
##      in BOTH Offline Singleplayer AND MP Host, plus Simultaneous Proximity+Bullet Open Idempotence.
##   6. Sandbox Zero-Bot Guard, Timer/Cooldown, & 12-Wing Collapse + Restore Cycle.
##   7. Domination Contested Freeze, Tie Finish, team_scores metadata isolation, Client Sync & WingedScoreboard.
##   8. MP & Offline "+glass" Tag Stripping, Damage Clamping, Killfeed Cleanliness & "穿窗爆头" Accolade.
##   9. Full Mode Cycle (ffa -> domination -> sandbox -> menu -> cleanup) Zero-Orphan Teardown.

const GameConfigScript := preload("res://scripts/core/game_config.gd")
const InteractivePropsScript := preload("res://scripts/world/interactive_props_manager.gd")
const SupplyDropScript := preload("res://scripts/world/supply_drop_manager.gd")
const BotAgentClass := preload("res://scripts/ai/bot_agent.gd")
const BotNavClass := preload("res://scripts/ai/bot_nav.gd")

const FROZEN_SHA256: Dictionary = {
	"res://project.godot": "37f6625396c6905e452b5be04c29bc210dd65407512e1d7f6cae405cf7efaa7b",
	"res://scripts/core/game_events.gd": "b353fa8674074d03a947a62ac4e732f889ef5b873baeb18a4ca527d87bb246d5",
	"res://scripts/core/game_config.gd": "02b476526a254021043d48b410a0ca854b8352547e0ece67664084e7eae69794",
	"res://scripts/core/asset_library.gd": "87de367e30af990ed72be02853b716eef9231df00cae63f29275c1d3020d100a",
	"res://scripts/core/input_bindings.gd": "782bda11d20d1901308f58f6eb92b580281c320e63ed8f0ed15ca1e86b90e6b4",
	"res://scripts/core/player_profile.gd": "d97ddbbde2b96b2d6a439a01fc0de4e3875c21827915370a9a44427b8dcccc91",
	"res://scripts/net/network_manager.gd": "ded7328f64ffbecd1c6433e140b3f4f5fb9c958168bf4b10daaff7f6ef42bb13",
}
const EXPECTED_RPC_SHA256 := "57c9b652128158d90a2d0d8476648a62231ede181f85f3729f74efb3feefbd05"

var _main: Node = null
var _checks: Array[Dictionary] = []


func run_qa(main_node: Node) -> void:
	_main = main_node
	print("=== PLAN 2 CHALLENGER REGRESSION QA START ===")
	await _wait_frames(8)

	_probe_frozen_baseline_and_hygiene()
	await _probe_geometry_and_placement()
	await _probe_crouch_slide_boundary_and_cancels()
	await _probe_canister_chain_and_midfuse_cleanup()
	await _probe_supply_drop_overshield_and_race()
	await _probe_sandbox_zero_bot_and_collapse()
	await _probe_domination_contested_sync_and_scoreboard()
	await _probe_glass_tag_stripping_and_accolade()
	await _probe_gate2_regression_repairs()
	await _probe_full_mode_cycle_teardown_orphans()

	var passed: int = 0
	var failed_names: Array[String] = []
	for c in _checks:
		if bool(c["ok"]):
			passed += 1
			print("[PLAN2_CHALLENGER_QA] PASS %s | %s" % [str(c["name"]), JSON.stringify(c["detail"])])
		else:
			failed_names.append(str(c["name"]))
			print("[PLAN2_CHALLENGER_QA] FAIL %s | %s" % [str(c["name"]), JSON.stringify(c["detail"])])

	var final_orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var ok_all: bool = failed_names.is_empty() and final_orphans == 0
	print("[PLAN2_CHALLENGER_QA_SUMMARY] passed=%d/%d all_ok=%s orphans=%d failed=%s" % [
		passed, _checks.size(), str(ok_all), final_orphans, str(failed_names)
	])
	await _wait_frames(3)
	get_tree().quit(0 if ok_all else 1)


func _record(name_s: String, ok: bool, detail: Dictionary) -> void:
	_checks.append({"name": name_s, "ok": ok, "detail": detail})


func _wait_frames(n: int) -> void:
	for _i in range(n):
		await get_tree().process_frame


func _wait_physics(n: int) -> void:
	for _i in range(n):
		await get_tree().physics_frame


# ---------------------------------------------------------------------------
# 1. Frozen Baseline & Hygiene Probe
# ---------------------------------------------------------------------------
func _probe_frozen_baseline_and_hygiene() -> void:
	var hash_mismatches: Array[String] = []
	for path in FROZEN_SHA256.keys():
		if not FileAccess.file_exists(path):
			hash_mismatches.append("%s(missing)" % path)
			continue
		var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
		var ctx := HashingContext.new()
		ctx.start(HashingContext.HASH_SHA256)
		ctx.update(bytes)
		var got := ctx.finish().hex_encode().to_lower()
		var exp := str(FROZEN_SHA256[path]).to_lower()
		if got != exp:
			hash_mismatches.append("%s(got=%s exp=%s)" % [path, got, exp])

	var nm: Node = get_node_or_null("/root/NetworkManager")
	var rpc_fp: String = _compute_rpc_fingerprint(nm)
	var rpc_ok: bool = (rpc_fp == EXPECTED_RPC_SHA256)

	var gd_files: Array[String] = []
	_collect_gd_files("res://scripts", gd_files)
	_collect_gd_files("res://tools", gd_files)

	var u_escape_regex := RegEx.new()
	var pat_u := char(92) + char(92) + "u[0-9a-fA-F]{4}"
	u_escape_regex.compile(pat_u)
	var forbidden_font := "Ping" + "Fang SC"
	var u_hits: Array[String] = []
	var font_hits: Array[String] = []
	for fpath in gd_files:
		var src: String = FileAccess.get_file_as_string(fpath)
		if u_escape_regex.search(src) != null:
			u_hits.append(fpath)
		if src.contains(forbidden_font):
			font_hits.append(fpath)

	var main_src: String = FileAccess.get_file_as_string("res://scripts/main.gd")
	var main_forbidden: Array[String] = []
	var pat_set_script := "set_scri" + "pt("
	var pat_cache_ign := "CACHE_MODE_" + "IGNORE"
	if main_src.contains(pat_set_script):
		main_forbidden.append("set_script(")
	if main_src.contains(pat_cache_ign):
		main_forbidden.append("CACHE_MODE_IGNORE")

	var ok: bool = (
		hash_mismatches.is_empty()
		and rpc_ok
		and u_hits.is_empty()
		and font_hits.is_empty()
		and main_forbidden.is_empty()
		and gd_files.size() >= 30
	)
	_record("frozen_baseline_and_hygiene", ok, {
		"hash_mismatches": hash_mismatches,
		"rpc_ok": rpc_ok,
		"rpc_fp": rpc_fp.left(12),
		"gd_scanned": gd_files.size(),
		"u_hits": u_hits,
		"font_hits": font_hits,
		"main_forbidden": main_forbidden,
	})


# ---------------------------------------------------------------------------
# 2. Geometry & Placement Probe (14 Canisters + 4 Vents + 6 Supply Drops)
# ---------------------------------------------------------------------------
func _probe_geometry_and_placement() -> void:
	if _main.has_method("start_match"):
		_main.call("start_match", {"mode": "sandbox", "bot_count": 0, "difficulty": "normal"})
	await _wait_physics(6)

	var cw: Node3D = _main.get("campus_world") as Node3D
	var ground: Node = cw.get("destructible_ground") if is_instance_valid(cw) else null
	var world3d: World3D = cw.get_world_3d() if is_instance_valid(cw) else null
	var space: PhysicsDirectSpaceState3D = world3d.direct_space_state if world3d != null else null

	var all_spawns: Array[Vector3] = []
	all_spawns.append_array(GameConfigScript.SPAWN_POINTS_DEFENDERS)
	all_spawns.append_array(GameConfigScript.SPAWN_POINTS_RAIDERS)
	if is_instance_valid(cw) and cw.has_method("get_spawn_points"):
		var cw_all: Variant = cw.call("get_spawn_points", "all")
		if cw_all is Array:
			for sp_v in (cw_all as Array):
				if sp_v is Vector3 and not all_spawns.has(sp_v as Vector3):
					all_spawns.append(sp_v as Vector3)

	var items: Array[Dictionary] = []
	for c in InteractivePropsScript.CANISTER_SPECS:
		items.append({"kind": "canister", "id": str(c["id"]), "pos": c["pos"]})
	for v in InteractivePropsScript.VENT_SPECS:
		items.append({"kind": "vent", "id": str(v["id"]), "pos": v["pos"]})
	for s in SupplyDropScript.DROP_LOCATIONS:
		items.append({"kind": "supply_drop", "id": str(s["id"]), "pos": s["pos"]})

	var spawn_violations: Array[String] = []
	var lawn_violations: Array[String] = []
	var sgy_violations: Array[String] = []
	var floor_violations: Array[String] = []

	for item in items:
		var kind: String = str(item["kind"])
		var iid: String = str(item["id"])
		var pos: Vector3 = item["pos"] as Vector3

		# 2a. Spawn clearance >= 4.0m
		var min_sp: float = 999.0
		for sp in all_spawns:
			var d3: float = pos.distance_to(sp)
			var dxz: float = Vector2(pos.x - sp.x, pos.z - sp.z).length()
			var eff_d: float = d3 if absf(pos.y - sp.y) > 3.0 else dxz
			min_sp = minf(min_sp, eff_d)
		if min_sp < 4.0:
			spawn_violations.append("%s(%.2fm)" % [iid, min_sp])

		# 2b. Clear of raised plaza lawns (Y=0.55m / raised lawn rects)
		if is_instance_valid(ground) and pos.y < 1.0:
			if ground.has_method("_is_point_on_raised_lawn") and bool(ground.call("_is_point_on_raised_lawn", pos.x, pos.z)):
				lawn_violations.append("%s(raised_lawn)" % iid)

		# 2c. Clear of SGY Grand Staircase (X[78.5..86.7], Z[69..77]) & SGY SE Mech-Room (X[96.5..103.1], Z[92.2..97.8], Y>15)
		if pos.x >= 78.5 and pos.x <= 86.7 and pos.z >= 69.0 and pos.z <= 77.0 and pos.y < 6.0:
			sgy_violations.append("%s(sgy_stair)" % iid)
		if pos.x >= 96.5 and pos.x <= 103.1 and pos.z >= 92.2 and pos.z <= 97.8 and pos.y > 15.0:
			sgy_violations.append("%s(sgy_mech_room)" % iid)

		# 2d. Raycast downwards hits solid floor within 0.30m (offset probes handle exact X=0.0 DestructibleGround tile seam)
		if space != null:
			var hits_floor := false
			var best_dy := 99.0
			for offset_xz: Vector2 in [Vector2.ZERO, Vector2(0.08, 0.08), Vector2(-0.08, -0.08)]:
				var probe_p := pos + Vector3(offset_xz.x, 0.0, offset_xz.y)
				var from_p: Vector3 = probe_p + Vector3(0.0, 0.35, 0.0)
				var to_p: Vector3 = probe_p - Vector3(0.0, 0.65, 0.0)
				var q := PhysicsRayQueryParameters3D.create(from_p, to_p, GameConfigScript.LAYER_WORLD | GameConfigScript.LAYER_DESTRUCTIBLE)
				q.collide_with_bodies = true
				q.collide_with_areas = false
				var excl: Array[RID] = []
				for _attempt in range(4):
					q.exclude = excl
					var hit := space.intersect_ray(q)
					if hit.is_empty():
						break
					var col: Variant = hit.get("collider", null)
					if is_instance_valid(col) and col is Node and (col as Node).has_meta("energy_canister_id"):
						if col is CollisionObject3D:
							excl.append((col as CollisionObject3D).get_rid())
							continue
					var hp: Vector3 = hit["position"] as Vector3
					var hn: Vector3 = hit.get("normal", Vector3.UP) as Vector3
					var dy: float = absf(hp.y - pos.y)
					if hn.y >= 0.70 and dy <= 0.30:
						hits_floor = true
						best_dy = dy
						break
					if col is CollisionObject3D:
						excl.append((col as CollisionObject3D).get_rid())
				if hits_floor:
					break
			if not hits_floor:
				floor_violations.append("%s(%s pos=%s dy=%.2f)" % [iid, kind, str(pos), best_dy])

	var counts_ok: bool = (
		InteractivePropsScript.CANISTER_SPECS.size() == 14
		and InteractivePropsScript.VENT_SPECS.size() == 4
		and SupplyDropScript.DROP_LOCATIONS.size() == 6
	)
	var ok: bool = counts_ok and spawn_violations.is_empty() and lawn_violations.is_empty() and sgy_violations.is_empty() and floor_violations.is_empty()
	_record("geometry_and_placement", ok, {
		"counts_ok": counts_ok,
		"total_checked": items.size(),
		"spawn_violations": spawn_violations,
		"lawn_violations": lawn_violations,
		"sgy_violations": sgy_violations,
		"floor_violations": floor_violations,
	})


# ---------------------------------------------------------------------------
# 3. Crouch-Slide vs Low Ceiling / Teleport / Respawn / Death / Jump / Grapple / Updraft
# ---------------------------------------------------------------------------
func _probe_crouch_slide_boundary_and_cancels() -> void:
	if _main.has_method("start_match"):
		_main.call("start_match", {"mode": "sandbox", "bot_count": 0, "difficulty": "normal"})
	await _wait_physics(6)

	var player: CharacterBody3D = _main.get("player") as CharacterBody3D
	var gc: Node3D = player.get("grapple_controller") as Node3D
	var cap: CapsuleShape3D = player.get("_capsule_shape") as CapsuleShape3D
	var rpivot: Node3D = player.get("_recoil_shake_pivot") as Node3D

	# 3a. Low Ceiling (< 1.81m): place a 1.55m ceiling slab over open granite plaza at (-12, 0, 56)
	var ceil_body := StaticBody3D.new()
	ceil_body.name = "QALowCeiling"
	ceil_body.collision_layer = GameConfigScript.LAYER_WORLD
	ceil_body.collision_mask = 0
	var ceil_cs := CollisionShape3D.new()
	var ceil_box := BoxShape3D.new()
	ceil_box.size = Vector3(12.0, 0.30, 20.0)
	ceil_cs.shape = ceil_box
	ceil_body.add_child(ceil_cs)
	_main.add_child(ceil_body)
	ceil_body.global_position = Vector3(-12.0, 1.70, 56.0) # Underside at Y = 1.55m (< 1.81m!)
	await _wait_physics(3)

	player.call("teleport_to", Vector3(-12.0, 0.05, 60.0), 0.0, 0.0)
	await _wait_physics(4)
	player.velocity = Vector3(0.0, 0.0, -9.4)
	var slid_ceil: bool = bool(player.call("qa_trigger_slide"))
	# Step 0.78s (> 0.65s slide_duration) under low ceiling
	await _wait_physics(48)

	var h_under_ceil: float = float(cap.height) if cap != null else 0.0
	var crouch_under_ceil: bool = bool(player.get("is_crouching"))
	var sliding_after_exp: bool = bool(player.get("_is_sliding"))

	# Remove ceiling and step frames -> should stand cleanly back to 1.75m
	_main.remove_child(ceil_body)
	ceil_body.free()
	await _wait_physics(25)
	var h_after_clear: float = float(cap.height) if cap != null else 0.0
	var crouch_after_clear: bool = bool(player.get("is_crouching"))

	var low_ceil_ok: bool = (
		slid_ceil
		and not sliding_after_exp
		and crouch_under_ceil
		and h_under_ceil <= 1.22
		and h_under_ceil >= 1.00
		and not crouch_after_clear
		and absf(h_after_clear - 1.75) < 0.04
	)

	# 3b. Teleport / Respawn / Death mid-slide resets capsule=1.75, z-roll=0.0, buffs cleared
	player.call("teleport_to", Vector3(-12.0, 0.05, 50.0), 0.0, 0.0)
	await _wait_physics(4)
	player.call("apply_supply_buff", "shield", 20.0)
	player.set("_slide_cooldown_timer", 0.0)
	player.velocity = Vector3(0.0, 0.0, -9.4)
	var s_tp: bool = bool(player.call("qa_trigger_slide"))
	await _wait_physics(6)
	player.call("teleport_to", Vector3(-12.0, 0.05, 30.0), 0.0, 0.0)
	var tp_ok: bool = (
		s_tp
		and not bool(player.get("_is_sliding"))
		and absf(float(cap.height) - 1.75) < 0.001
		and absf(rpivot.rotation.z) < 0.0001
		and str(player.get("_active_supply_buff")) == ""
	)

	await _wait_physics(4)
	player.call("apply_supply_buff", "overclock", 20.0)
	player.set("_slide_cooldown_timer", 0.0)
	player.velocity = Vector3(0.0, 0.0, -9.4)
	var s_rp: bool = bool(player.call("qa_trigger_slide"))
	await _wait_physics(6)
	player.call("respawn", Vector3(-12.0, 0.05, 30.0), 0.0)
	var rp_ok: bool = (
		s_rp
		and not bool(player.get("_is_sliding"))
		and absf(float(cap.height) - 1.75) < 0.001
		and absf(rpivot.rotation.z) < 0.0001
		and str(player.get("_active_supply_buff")) == ""
	)

	await _wait_physics(4)
	player.call("apply_supply_buff", "grapple", 20.0)
	player.set("_slide_cooldown_timer", 0.0)
	player.velocity = Vector3(0.0, 0.0, -9.4)
	var s_die: bool = bool(player.call("qa_trigger_slide"))
	await _wait_physics(6)
	player.set("_spawn_invuln_timer", 0.0)
	player.call("take_damage", 999.0, "sniper", "qa_bot", "QABot")
	var die_ok: bool = (
		s_die
		and not bool(player.call("is_alive"))
		and not bool(player.get("_is_sliding"))
		and absf(float(cap.height) - 1.75) < 0.001
		and absf(rpivot.rotation.z) < 0.0001
		and str(player.get("_active_supply_buff")) == ""
	)

	# 3c. Jump-cancel slide-hop
	player.call("respawn", Vector3(-12.0, 0.05, 45.0), 0.0)
	await _wait_physics(5)
	player.set("_slide_cooldown_timer", 0.0)
	player.velocity = Vector3(0.0, 0.0, -9.4)
	var s_hop: bool = bool(player.call("qa_trigger_slide"))
	await _wait_physics(3)
	player.set("_jump_buffer_timer", 0.12)
	await _wait_physics(2)
	var hop_hspd: float = Vector2(player.velocity.x, player.velocity.z).length()
	var hop_ok: bool = (
		s_hop
		and not bool(player.get("_is_sliding"))
		and player.velocity.y > 4.0
		and hop_hspd >= 8.0
	)

	# 3d. Updraft Vent cancels active slide AND active grapple cleanly
	player.call("respawn", Vector3(-12.0, 0.05, 40.0), 0.0)
	await _wait_physics(8)
	player.set("_slide_cooldown_timer", 0.0)
	player.velocity = Vector3(0.0, 0.0, -9.4)
	var s_up: bool = bool(player.call("qa_trigger_slide"))
	await _wait_physics(3)
	player.call("apply_updraft_launch", 13.5)
	var up_slide_ok: bool = s_up and not bool(player.get("_is_sliding")) and player.velocity.y >= 13.4

	# Attach grapple toward First Teaching Building facade from (0, 0.2, -36)
	player.call("respawn", Vector3(0.0, 0.25, -36.0), 0.0)
	await _wait_physics(4)
	player.set("_pitch_rad", deg_to_rad(14.0))
	(player.get("_head_pivot") as Node3D).rotation.x = deg_to_rad(14.0)
	var g_attached: bool = bool(player.call("qa_trigger_grapple"))
	await _wait_physics(3)
	player.call("apply_updraft_launch", 13.5)
	var up_grapple_ok: bool = g_attached and not bool(gc.get("is_grappling")) and player.velocity.y >= 13.4

	var ok: bool = low_ceil_ok and tp_ok and rp_ok and die_ok and hop_ok and up_slide_ok and up_grapple_ok
	_record("crouch_slide_boundary_and_cancels", ok, {
		"low_ceil_ok": low_ceil_ok,
		"h_under_ceil": snappedf(h_under_ceil, 0.01),
		"h_after_clear": snappedf(h_after_clear, 0.01),
		"tp_ok": tp_ok,
		"rp_ok": rp_ok,
		"die_ok": die_ok,
		"hop_ok": hop_ok,
		"hop_hspd": snappedf(hop_hspd, 0.01),
		"up_slide_ok": up_slide_ok,
		"up_grapple_ok": up_grapple_ok,
	})


# ---------------------------------------------------------------------------
# 4. Canister Chain Recursion & Safe Mid-Fuse Cleanup
# ---------------------------------------------------------------------------
func _probe_canister_chain_and_midfuse_cleanup() -> void:
	# 4a. Isolated chain recursion stress: 3 adjacent canisters within 2.0m (< 3.2m)
	var orphans_0: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var ipm := InteractivePropsScript.new()
	_main.add_child(ipm)
	await _wait_frames(2)

	var c_list: Array = ipm.get("_canisters")
	var c0: Dictionary = c_list[0]
	var c1: Dictionary = c_list[1]
	var c2: Dictionary = c_list[2]
	c0["pos"] = Vector3(-180.0, 0.05, 0.0)
	c1["pos"] = Vector3(-178.5, 0.05, 0.0)
	c2["pos"] = Vector3(-177.0, 0.05, 0.0)

	ipm.call("damage_canister", str(c0["id"]), 50.0, "qa", "QA")
	# Step 1.0s via _process -> c0 detonates at 0.35s, c1 at 0.50s, c2 at 0.65s without infinite loop!
	for _i in range(25):
		ipm.call("_process", 0.05)

	var chain_ok: bool = (
		str(c0["state"]) == "exploded"
		and str(c1["state"]) == "exploded"
		and str(c2["state"]) == "exploded"
	)

	# 4b. Mid-fuse cleanup: ignite another canister (0.35s fuse), immediately free/cleanup mid-fuse!
	var c3: Dictionary = c_list[3]
	ipm.call("damage_canister", str(c3["id"]), 50.0, "qa", "QA")
	var fusing_mid: bool = (str(c3["state"]) == "fusing")
	ipm.call("cleanup")
	_main.remove_child(ipm)
	ipm.free()
	await _wait_frames(4)
	var orphans_after_iso: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

	# 4c. Real match mid-fuse reset + return_to_menu check
	if _main.has_method("start_match"):
		_main.call("start_match", {"mode": "ffa", "bot_count": 0})
	await _wait_physics(4)
	var world_ipm: Node = _main.call("_get_interactive_props_manager")
	var world_fusing: bool = false
	if is_instance_valid(world_ipm):
		world_ipm.call("damage_canister", "can_yj_w_court", 50.0, "player", "QA")
		world_fusing = str(world_ipm.call("get_canister_state", "can_yj_w_court")) == "fusing"
	# Immediately restart mid-fuse!
	_main.call("start_match", {"mode": "ffa", "bot_count": 0})
	await _wait_physics(4)
	var state_after_restart: String = str(world_ipm.call("get_canister_state", "can_yj_w_court")) if is_instance_valid(world_ipm) else "missing"
	_main.call("return_to_menu")
	await _wait_frames(6)
	var orphans_after_menu: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

	var ok: bool = (
		chain_ok
		and fusing_mid
		and orphans_after_iso == orphans_0
		and world_fusing
		and state_after_restart == "intact"
		and orphans_after_menu == 0
	)
	_record("canister_chain_and_midfuse_cleanup", ok, {
		"chain_ok": chain_ok,
		"fusing_mid": fusing_mid,
		"orphans_delta_iso": orphans_after_iso - orphans_0,
		"world_fusing": world_fusing,
		"state_after_restart": state_after_restart,
		"orphans_after_menu": orphans_after_menu,
	})


# ---------------------------------------------------------------------------
# 5. Supply Drop Overshield & Simultaneous Open Race
# ---------------------------------------------------------------------------
func _probe_supply_drop_overshield_and_race() -> void:
	# 5a. Offline Singleplayer Overshield Absorption & Overflow
	if _main.has_method("start_match"):
		_main.call("start_match", {"mode": "ffa", "bot_count": 0, "difficulty": "normal"})
	await _wait_physics(6)

	var player: CharacterBody3D = _main.get("player") as CharacterBody3D
	player.set("_spawn_invuln_timer", 0.0)
	_main.call("_grant_supply_buff_to_actor", "player", "shield")
	await _wait_frames(2)

	var off_sh0: float = float(_main.call("_get_actor_shield", "player"))
	var off_hp0: float = float(player.get("hp"))
	player.call("take_damage", 30.0, "rifle", "qa_enemy", "Enemy")
	var off_psh_30: float = float(player.call("get_supply_shield"))
	await _wait_frames(1)
	var off_sh_after_30: float = float(_main.call("_get_actor_shield", "player"))
	var off_hp_after_30: float = float(player.get("hp"))

	# Reset to 50 shield & 100 hp and test 70 overflow dmg -> 0 shield, 20 hp lost (hp == 80)
	player.set("hp", 100.0)
	_main.call("_grant_supply_buff_to_actor", "player", "shield")
	player.call("take_damage", 70.0, "sniper", "qa_enemy", "Enemy")
	var off_psh_70: float = float(player.call("get_supply_shield"))
	await _wait_frames(1)
	var off_sh_after_70: float = float(_main.call("_get_actor_shield", "player"))
	var off_hp_after_70: float = float(player.get("hp"))

	var offline_shield_ok: bool = (
		absf(off_sh0 - 50.0) < 0.01
		and absf(off_psh_30 - 20.0) < 0.01
		and absf(off_sh_after_30 - 20.0) < 0.01
		and absf(off_hp_after_30 - off_hp0) < 0.01
		and absf(off_psh_70) < 0.01
		and absf(off_sh_after_70) < 0.01
		and absf(off_hp_after_70 - 80.0) < 0.01
	)

	# 5b. MP Host Authoritative Overshield Absorption, Overflow, Expiry & Death Reset
	var nm: Node = get_node_or_null("/root/NetworkManager")
	nm.call("host_room", {"mode": "ffa", "use_eos": false, "port": 17781, "room_name": "DropQA", "host_name": "DropHost", "bot_count": 0, "skip_nat_probe": true, "skip_signaling": true})
	await _wait_frames(3)
	_main.call("_begin_match_internal", {"mode": "ffa", "bot_count": 0}, {}, 1234, true)
	await _wait_physics(4)
	player.set("_spawn_invuln_timer", 0.0)

	var host_aid: String = str(player.get("actor_id"))
	_main.call("_grant_supply_buff_to_actor", host_aid, "shield")
	_main.call("_host_apply_authoritative_damage", host_aid, 30.0, "rifle", "qa_bot", "Bot", "red", Vector3.ZERO, Vector3.ZERO, false, false)
	var mp_sh_30: float = float(_main.call("_get_actor_shield", host_aid))
	var mp_hp_30: float = float(player.get("hp"))

	_main.call("_grant_supply_buff_to_actor", host_aid, "shield")
	player.set("hp", 100.0)
	_main.call("_host_apply_authoritative_damage", host_aid, 70.0, "sniper", "qa_bot", "Bot", "red", Vector3.ZERO, Vector3.ZERO, false, false)
	var mp_sh_70: float = float(_main.call("_get_actor_shield", host_aid))
	var mp_hp_70: float = float(player.get("hp"))

	# Expiry check (20.5s)
	_main.call("_grant_supply_buff_to_actor", host_aid, "shield")
	_main.call("_tick_actor_buffs", 20.5)
	var mp_sh_exp: float = float(_main.call("_get_actor_shield", host_aid))

	# Death reset check
	_main.call("_grant_supply_buff_to_actor", host_aid, "shield")
	player.set("hp", 100.0)
	_main.call("_host_apply_authoritative_damage", host_aid, 200.0, "sniper", "qa_bot", "Bot", "red", Vector3.ZERO, Vector3.ZERO, false, false)
	var mp_sh_dead: float = float(_main.call("_get_actor_shield", host_aid))

	nm.call("leave_room", false, "done")
	await _wait_frames(3)

	var mp_shield_ok: bool = (
		absf(mp_sh_30 - 20.0) < 0.01
		and absf(mp_hp_30 - 100.0) < 0.01
		and absf(mp_sh_70) < 0.01
		and absf(mp_hp_70 - 80.0) < 0.01
		and absf(mp_sh_exp) < 0.01
		and absf(mp_sh_dead) < 0.01
	)

	# 5c. Simultaneous Proximity + Bullet Open Race (must fire pod_opened ONCE & never double-grant!)
	var iso_sdm := SupplyDropScript.new()
	_main.add_child(iso_sdm)
	iso_sdm.call("setup", 9999, "ffa")
	var open_count := [0]
	var cb_open := func(_cid: String, _ct: int, _bid: String, _pos: Vector3, _ln: String) -> void:
		open_count[0] = int(open_count[0]) + 1
	iso_sdm.connect("pod_opened", cb_open)

	iso_sdm.call("trigger_manual_drop", 0, "overclock")
	iso_sdm.call("tick", 6.5, [], true) # Land at Guo Moruo Plaza
	var drop_pos: Vector3 = (iso_sdm.call("get_active_drop_info") as Dictionary).get("pos", Vector3.ZERO) as Vector3
	var prox_actor := {"id": "player", "team": 0, "pos": drop_pos, "alive": true}

	# Simultaneous bullet kill + proximity tick on same frame!
	var d_res: Dictionary = iso_sdm.call("damage_pod", 150.0, "player", 0)
	var t_res: Dictionary = iso_sdm.call("tick", 0.016, [prox_actor], true)
	var t_res2: Dictionary = iso_sdm.call("tick", 0.016, [prox_actor], true)
	var d_res2: Dictionary = iso_sdm.call("damage_pod", 150.0, "player", 0)
	iso_sdm.disconnect("pod_opened", cb_open)
	iso_sdm.call("cleanup")
	_main.remove_child(iso_sdm)
	iso_sdm.free()
	await _wait_frames(3)

	var race_ok: bool = (
		int(open_count[0]) == 1
		and bool(d_res.get("opened", false))
		and str(t_res.get("event", "")) == "opened"
		and str(t_res2.get("event", "")) == "none"
		and not bool(d_res2.get("opened", false))
	)

	var ok: bool = offline_shield_ok and mp_shield_ok and race_ok
	_record("supply_drop_overshield_and_race", ok, {
		"offline_shield_ok": offline_shield_ok,
		"off_30": [off_sh_after_30, off_hp_after_30],
		"off_70": [off_sh_after_70, off_hp_after_70],
		"mp_shield_ok": mp_shield_ok,
		"race_ok": race_ok,
		"open_count": int(open_count[0]),
	})


# ---------------------------------------------------------------------------
# 6. Sandbox Zero-Bot & 12-Wing Collapse + Restore Cycle
# ---------------------------------------------------------------------------
func _probe_sandbox_zero_bot_and_collapse() -> void:
	_main.call("start_match", {"mode": "sandbox", "bot_count": 0, "difficulty": "normal"})
	await _wait_physics(20)

	var bm: Node = _main.get("bot_manager")
	var cw: Node = _main.get("campus_world")
	var ds: Node = cw.get("destruction_system") if is_instance_valid(cw) else null
	var player: Node3D = _main.get("player") as Node3D
	var sm: Node = player.get("skill_manager") as Node

	var zero_bots_ok: bool = (
		(bm.call("get_all_bots") as Array).size() == 0
		and not bool(_main.get("match_ended_flag"))
		and bool(_main.get("in_match"))
		and absf(float(sm.get("cooldown_duration")) - 2.5) < 0.01
		and absf(float(sm.get("barrier_cooldown_duration")) - 2.5) < 0.01
	)

	# Collapse all 12 wings, then 13th collapse auto-restores & collapses 1 wing cleanly!
	for _i in range(12):
		_main.call("sandbox_trigger_wing_collapse")
		await _wait_frames(1)
	var collapsed_12: int = int(ds.call("get_collapsed_wing_count"))

	_main.call("sandbox_trigger_wing_collapse")
	await _wait_frames(2)
	var collapsed_after_13: int = int(ds.call("get_collapsed_wing_count"))

	_main.call("sandbox_restore_campus")
	await _wait_frames(2)
	var collapsed_after_restore: int = int(ds.call("get_collapsed_wing_count"))

	var ok: bool = zero_bots_ok and collapsed_12 == 12 and collapsed_after_13 == 1 and collapsed_after_restore == 0
	_record("sandbox_zero_bot_and_collapse", ok, {
		"zero_bots_ok": zero_bots_ok,
		"collapsed_12": collapsed_12,
		"collapsed_after_13": collapsed_after_13,
		"collapsed_after_restore": collapsed_after_restore,
	})


# ---------------------------------------------------------------------------
# 7. Domination Contested Freeze, Metadata Isolation, Client Sync & WingedScoreboard
# ---------------------------------------------------------------------------
func _probe_domination_contested_sync_and_scoreboard() -> void:
	_main.call("start_match", {"mode": "domination", "bot_count": 0})
	await _wait_physics(4)

	var dm: Node = _main.get("domination_manager") as Node
	var hud: Node = _main.get("game_hud") as Node
	var ws: Control = hud.get("_winged_scoreboard") as Control if is_instance_valid(hud) else null
	var p_dom: Node3D = _main.get("player") as Node3D
	if is_instance_valid(p_dom):
		p_dom.call("teleport_to", Vector3(-20.0, 0.1, 0.0), 0.0, 0.0)
	dm.call("reset")

	# Contested freeze test on Point A (0, 0, -40)
	var pt_a := Vector3(0.0, 0.0, -40.0)
	dm.call("tick", 2.0, [
		{"id": "b1", "team": 0, "pos": pt_a, "alive": true},
		{"id": "r1", "team": 1, "pos": pt_a, "alive": true},
	])
	var st_con: Dictionary = (dm.call("get_points_state") as Array)[0] as Dictionary
	var contested_ok: bool = bool(st_con.get("contested", false)) and absf(float(st_con.get("progress", 99.0))) < 0.001

	# Capture by Blue after 7.0s uncontested
	dm.call("tick", 7.0, [{"id": "b1", "team": 0, "pos": pt_a, "alive": true}])
	var st_cap: Dictionary = (dm.call("get_points_state") as Array)[0] as Dictionary
	var capture_ok: bool = int(st_cap.get("owner", -1)) == 0 and absf(float(st_cap.get("progress", 0.0)) - 1.0) < 0.01

	# Client late-join sync test
	var snap: Array = dm.call("get_network_state") as Array
	dm.call("reset")
	dm.call("apply_network_state", snap)
	var st_sync: Dictionary = (dm.call("get_points_state") as Array)[0] as Dictionary
	var sync_ok: bool = int(st_sync.get("owner", -1)) == 0 and absf(float(st_sync.get("progress", 0.0)) - 1.0) < 0.01

	# team_scores with _dom / _drop / _buffs metadata must not break numeric score readers
	var fake_scores: Dictionary = {
		0: 125, 1: 95, "blue": 125, "red": 95, "player": 4,
		"_mode": "domination", "_target": 500,
		"_dom": snap,
		"_drop": {"seq": 1, "state": "landed", "pos": [0.0, 0.05, 61.2], "buff": "shield"},
		"_buffs": {"player": {"id": "shield", "rem": 15.0, "shield": 50.0}},
	}
	hud.call("_on_score_updated", fake_scores, [])
	var ws_scores_ok: bool = (int(ws.get("left_score")) == 125 and int(ws.get("right_score")) == 95 and int(ws.get("target_score")) == 500)

	# WingedScoreboard degenerate + all 4 modes draw check
	var orig_sz: Vector2 = ws.size
	for m_str: String in ["ffa", "tdm", "domination", "sandbox"]:
		ws.set("mode_str", m_str)
		for sz: Vector2 in [Vector2.ZERO, Vector2(240, 28), Vector2(248, 32)]:
			ws.size = sz
			ws.queue_redraw()
			await _wait_frames(1)
	ws.size = orig_sz

	# Tie at timer expiry check
	_main.set("team_scores", {0: 250, 1: 250, "blue": 250, "red": 250, "player": 0})
	_main.call("_finish_match_by_score")
	var tie_ended_ok: bool = bool(_main.get("match_ended_flag"))

	var ok: bool = contested_ok and capture_ok and sync_ok and ws_scores_ok and tie_ended_ok
	_record("domination_contested_sync_and_scoreboard", ok, {
		"contested_ok": contested_ok,
		"capture_ok": capture_ok,
		"sync_ok": sync_ok,
		"ws_scores_ok": ws_scores_ok,
		"tie_ended_ok": tie_ended_ok,
	})


# ---------------------------------------------------------------------------
# 8. "+glass" Tag Stripping, Damage Clamping & "穿窗爆头" Accolade
# ---------------------------------------------------------------------------
func _probe_glass_tag_stripping_and_accolade() -> void:
	var hud: Node = _main.get("game_hud") as Node
	var ev: Node = get_node_or_null("/root/GameEvents")
	var nm: Node = get_node_or_null("/root/NetworkManager")
	var player: Node3D = _main.get("player") as Node3D

	# 8a. MP Host path: _on_net_damage_requested with "sniper+glass" headshot
	nm.call("host_room", {"mode": "ffa", "use_eos": false, "port": 17782, "room_name": "GlassQA", "host_name": "GlassHost", "bot_count": 0, "skip_nat_probe": true, "skip_signaling": true})
	await _wait_frames(3)
	_main.call("_begin_match_internal", {"mode": "ffa", "bot_count": 0}, {}, 2345, true)
	await _wait_physics(4)

	var bm: Node = _main.get("bot_manager")
	var nav: BotNavClass = bm.call("get_nav")
	var b_mp := BotAgentClass.new()
	b_mp.configure({"actor_id": "qa_glass_mp", "actor_name": "GlassMP", "team": "red", "max_hp": 100.0, "nav": nav})
	bm.add_child(b_mp)
	bm.get("_bots").append(b_mp)
	bm.get("_bots_by_id")["qa_glass_mp"] = b_mp
	b_mp.combat_enabled = false
	b_mp.global_position = player.global_position + Vector3(0.0, 0.0, -8.0)

	var seen_killed_wid := [""]
	var seen_kf_wid := [""]
	var cb_ak := func(_vn: String, _vt: int, _kn: String, _kt: int, wid: String, _hs: bool, _cr: bool) -> void:
		seen_killed_wid[0] = wid
	var cb_kf := func(_kn: String, _vn: String, wlbl: String, _hs: bool, _cr: bool) -> void:
		seen_kf_wid[0] = wlbl
	ev.connect("actor_killed", cb_ak)
	ev.connect("killfeed_entry", cb_kf)

	# 88 * 2.4 = 211.2 -> lethal headshot through glass
	_main.call("_on_net_damage_requested", 1, "qa_glass_mp", 211.2, "sniper+glass", b_mp.global_position, Vector3.ZERO, true)
	await _wait_frames(2)

	var mp_accolade_text: String = str((hud.get("_accolade_title_label") as Label).text) if is_instance_valid(hud.get("_accolade_title_label")) else ""
	var mp_glass_ok: bool = (
		not bool(b_mp.call("is_alive"))
		and not seen_killed_wid[0].contains("+glass")
		and not seen_kf_wid[0].contains("+glass")
		and mp_accolade_text == "穿窗爆头"
	)

	bm.get("_bots").erase(b_mp)
	bm.get("_bots_by_id").erase("qa_glass_mp")
	b_mp.queue_free()
	nm.call("leave_room", false, "done")
	await _wait_frames(3)

	# 8b. Offline Singleplayer BotAgent.take_damage("sniper+glass") headshot path
	_main.call("start_match", {"mode": "ffa", "bot_count": 0})
	await _wait_physics(4)
	bm = _main.get("bot_manager")
	nav = bm.call("get_nav")
	player = _main.get("player") as Node3D

	var b_off := BotAgentClass.new()
	b_off.configure({"actor_id": "qa_glass_off", "actor_name": "GlassOff", "team": "red", "max_hp": 100.0, "nav": nav})
	bm.add_child(b_off)
	bm.get("_bots").append(b_off)
	bm.get("_bots_by_id")["qa_glass_off"] = b_off
	b_off.combat_enabled = false
	b_off.global_position = player.global_position + Vector3(0.0, 0.0, -8.0)

	seen_killed_wid[0] = ""
	seen_kf_wid[0] = ""
	if is_instance_valid(hud.get("_accolade_title_label")):
		(hud.get("_accolade_title_label") as Label).text = ""

	b_off.call("take_damage", 211.2, "sniper+glass", "player", player.get("actor_name"), b_off.global_position, Vector3.ZERO, true)
	await _wait_frames(2)

	var off_accolade_text: String = str((hud.get("_accolade_title_label") as Label).text) if is_instance_valid(hud.get("_accolade_title_label")) else ""
	var off_glass_ok: bool = (
		not bool(b_off.call("is_alive"))
		and not seen_killed_wid[0].contains("+glass")
		and not seen_kf_wid[0].contains("+glass")
		and off_accolade_text == "穿窗爆头"
	)

	bm.get("_bots").erase(b_off)
	bm.get("_bots_by_id").erase("qa_glass_off")
	b_off.queue_free()
	ev.disconnect("actor_killed", cb_ak)
	ev.disconnect("killfeed_entry", cb_kf)
	await _wait_frames(2)

	var ok: bool = mp_glass_ok and off_glass_ok
	_record("glass_tag_stripping_and_accolade", ok, {
		"mp_glass_ok": mp_glass_ok,
		"mp_accolade": mp_accolade_text,
		"off_glass_ok": off_glass_ok,
		"off_accolade": off_accolade_text,
		"killed_wid": seen_killed_wid[0],
		"kf_wid": seen_kf_wid[0],
	})


# ---------------------------------------------------------------------------
# 9. Gate 2 Regression Repairs (Reload Scale, MP Client Pod Guard, Updraft Context)
# ---------------------------------------------------------------------------
func _probe_gate2_regression_repairs() -> void:
	# 9a. "grapple" (极速飞索) 1.35x reload speed persists after switch_weapon() [1] <-> [2]
	_main.call("start_match", {"mode": "ffa", "bot_count": 1})
	await _wait_physics(6)
	var player: Node3D = _main.get("player") as Node3D
	var wm: Node3D = player.get("weapon_manager") as Node3D
	player.call("apply_supply_buff", "grapple", 20.0)
	var scale_before: float = float(wm.get("_reload_speed_scale"))
	wm.call("switch_weapon", "sniper")
	var scale_sniper: float = float(wm.get("_reload_speed_scale"))
	wm.call("switch_weapon", "rifle")
	var scale_rifle: float = float(wm.get("_reload_speed_scale"))
	player.call("clear_supply_buff")
	var scale_cleared: float = float(wm.get("_reload_speed_scale"))
	var reload_persist_ok: bool = (
		absf(scale_before - 1.35) < 0.01
		and absf(scale_sniper - 1.35) < 0.01
		and absf(scale_rifle - 1.35) < 0.01
		and absf(scale_cleared - 1.0) < 0.01
	)

	# 9b. main._push_bot_match_context() forwards non-empty updraft_positions to BotManager & BotAgent
	_main.call("_push_bot_match_context")
	var bm: Node = _main.get("bot_manager") as Node
	var bm_updrafts: Array = bm.get("_ctx_updraft_positions") as Array
	var bots: Array = bm.call("get_all_bots") as Array
	var bot_updraft_cnt: int = 0
	if not bots.is_empty() and is_instance_valid(bots[0]):
		bot_updraft_cnt = ((bots[0] as Node).get("_updraft_positions") as Array).size()
	var updraft_ctx_ok: bool = (bm_updrafts.size() == 4 and bot_updraft_cnt == 4)

	# 9c. MP Client SupplyDropManager.damage_pod() does NOT mutate pod HP/state locally;
	#     Host _on_net_damage_requested("__supply_drop__", ...) opens the pod cleanly.
	var nm: Node = get_node_or_null("/root/NetworkManager")
	var mp: MultiplayerAPI = get_tree().get_multiplayer()
	var saved_role: int = int(nm.get("role"))
	var saved_peer: MultiplayerPeer = mp.multiplayer_peer if mp != null else null
	if mp != null:
		mp.multiplayer_peer = null
	nm.set("role", 2) # NetRole.CLIENT

	var sdm: Node = _main.get("supply_drop_manager") as Node
	sdm.call("setup", 4700, "ffa")
	sdm.call("trigger_manual_drop", 0, "shield")
	sdm.call("tick", 6.5, [], true)
	var pre_info: Dictionary = sdm.call("get_active_drop_info") as Dictionary
	var client_res: Dictionary = sdm.call("damage_pod", 120.0, "peer_2", 1)
	var post_info: Dictionary = sdm.call("get_active_drop_info") as Dictionary
	var client_non_mutating_ok: bool = (
		str(pre_info.get("state", "")) == "landed"
		and str(post_info.get("state", "")) == "landed"
		and absf(float(post_info.get("hp", 0.0)) - 100.0) < 0.01
		and not bool(client_res.get("opened", true))
	)

	nm.set("role", saved_role)
	if mp != null:
		mp.multiplayer_peer = saved_peer

	nm.call("host_room", {"mode": "ffa", "use_eos": false, "port": 17783, "room_name": "DropHostQA", "host_name": "DropH", "bot_count": 0, "skip_nat_probe": true, "skip_signaling": true})
	await _wait_frames(3)
	_main.call("_begin_match_internal", {"mode": "ffa", "bot_count": 0}, {}, 4701, true)
	await _wait_physics(3)
	sdm = _main.get("supply_drop_manager") as Node
	sdm.call("trigger_manual_drop", 0, "shield")
	sdm.call("tick", 6.5, [], true)
	_main.call("_on_net_damage_requested", 1, "__supply_drop__", 120.0, "rifle", Vector3.ZERO, Vector3.ZERO, false)
	var host_info: Dictionary = sdm.call("get_active_drop_info") as Dictionary
	var host_open_ok: bool = (str(host_info.get("state", "")) == "opened")
	nm.call("leave_room", false, "done")
	await _wait_frames(3)

	var ok: bool = reload_persist_ok and updraft_ctx_ok and client_non_mutating_ok and host_open_ok
	_record("gate2_regression_repairs", ok, {
		"reload_persist_ok": reload_persist_ok,
		"scales": [scale_before, scale_sniper, scale_rifle, scale_cleared],
		"updraft_ctx_ok": updraft_ctx_ok,
		"bm_updrafts": bm_updrafts.size(),
		"bot_updrafts": bot_updraft_cnt,
		"client_non_mutating_ok": client_non_mutating_ok,
		"host_open_ok": host_open_ok,
	})


# ---------------------------------------------------------------------------
# 10. Full Mode Cycle (ffa -> domination -> sandbox -> menu -> cleanup) Orphans
# ---------------------------------------------------------------------------
func _probe_full_mode_cycle_teardown_orphans() -> void:
	for mode_name: String in ["ffa", "domination", "sandbox"]:
		_main.call("start_match", {"mode": mode_name, "bot_count": 2 if mode_name != "sandbox" else 0})
		await _wait_physics(10)
	_main.call("return_to_menu")
	await _wait_frames(12)

	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_record("full_mode_cycle_teardown_orphans", orphans == 0, {"orphans": orphans})


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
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


func _collect_gd_files(dir_path: String, out: Array[String]) -> void:
	var da := DirAccess.open(dir_path)
	if da == null:
		return
	da.list_dir_begin()
	var f := da.get_next()
	while f != "":
		if not f.begins_with("."):
			var full := dir_path.path_join(f)
			if da.current_is_dir():
				_collect_gd_files(full, out)
			elif f.ends_with(".gd"):
				out.append(full)
		f = da.get_next()
	da.list_dir_end()

class_name StressAndAdsQA
extends Node
## ADS Crosshair Clarity Visual Verification + 75-Second Live RTX 5060 Combat Stress Suite
## Runs identically in Console Godot AND inside exported Release build/USTC_Campus_Combat.exe!
## Invoked via: -- --qa-capture <output_dir> --stress-ads [--duration 75]

const DEFAULT_OUTPUT_DIR: String = "C:/Users/13043/.gemini/antigravity/brain/b2c02323-20cb-48cd-ab43-c688a767f6a0/qa_stress_ads"

var _main: Node = null
var _output_dir: String = DEFAULT_OUTPUT_DIR
var _stress_duration_sec: float = 75.0
var _log_lines: Array[String] = []
var _screenshots: Array[Dictionary] = []
var _samples: Array[Dictionary] = []
var _explosions_seen: int = 0
var _bot_shots_seen: int = 0
var _kills_seen: int = 0
var _crush_seen: int = 0


func run_qa(main_node: Node) -> void:
	await run_stress_and_ads(main_node)


func run_stress_qa(main_node: Node) -> void:
	await run_stress_and_ads(main_node)


func run_stress_and_ads(main_node: Node, output_dir: String = "", duration_override: float = -1.0) -> void:
	_main = main_node
	_output_dir = output_dir if output_dir != "" else _parse_output_dir()
	_stress_duration_sec = duration_override if duration_override > 0.0 else _parse_duration_sec()
	DirAccess.make_dir_recursive_absolute(_output_dir)

	_log("=================================================================")
	_log("Starting ADS Visual Verification + %.0fs Live Combat Stress Test" % _stress_duration_sec)
	_log("Output Dir: %s" % _output_dir)
	_log("GPU: %s | Viewport: %s" % [
		RenderingServer.get_video_adapter_name(),
		str(get_viewport().get_visible_rect().size),
	])
	_log("=================================================================")

	_connect_signals()

	# Wait for title screen settle
	await _wait_frames(15)

	# Start live 7-bot FFA match with high target score so match runs full 75s continuously!
	var match_cfg: Dictionary = {
		"mode": "ffa",
		"bot_count": 7,
		"difficulty": "tactical",
		"target_score": 999,
		"match_duration": 600.0,
	}
	if _main.has_method("start_match"):
		_main.call("start_match", match_cfg)
	await _wait_frames(15)

	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

	# -----------------------------------------------------------------------
	# PART 1: Crisp 1280x720 ADS Visual Verification (Rifle, Shotgun, Launcher)
	# -----------------------------------------------------------------------
	var ads_results: Dictionary = await _run_ads_visual_checks()

	# -----------------------------------------------------------------------
	# PART 2: 75-Second Continuous Heavy Live Combat & Destruction Stress Test
	# -----------------------------------------------------------------------
	var stress_results: Dictionary = await _run_live_combat_stress(_stress_duration_sec)

	_disconnect_signals()

	var all_passed: bool = bool(ads_results.get("passed", false)) and bool(stress_results.get("passed", false))
	var final_report: Dictionary = {
		"all_passed": all_passed,
		"gpu": RenderingServer.get_video_adapter_name(),
		"duration_sec": _stress_duration_sec,
		"ads_results": ads_results,
		"stress_results": stress_results,
		"samples": _samples,
		"screenshots": _screenshots,
	}

	_write_report_files(final_report)
	_log("[STRESS_QA_RESULT] %s" % JSON.stringify(final_report))
	await _wait_frames(4)
	get_tree().quit(0 if all_passed else 1)


# ---------------------------------------------------------------------------
# Part 1: Capture Rifle ADS, Shotgun ADS & Launcher ADS Aiming at a Live Target
# ---------------------------------------------------------------------------
func _run_ads_visual_checks() -> Dictionary:
	_log("--- PART 1: ADS Crosshair Clarity Captures (Rifle / Shotgun / Launcher) ---")
	var player := _get_player()
	var bot_mgr := _get_bot_manager()
	if not is_instance_valid(player):
		return {"passed": false, "error": "player missing"}

	if is_instance_valid(bot_mgr) and bot_mgr.has_method("set_combat_enabled"):
		bot_mgr.call("set_combat_enabled", false)
	player.call("set_input_enabled", false)
	player.call("set_camera_mode", "fps")
	player.call("qa_set_sprint", false)

	# Position player on 一教 forecourt facing an enemy Soldier.glb bot at 16m against 一教 red-brick facade
	var shooter_pos := Vector3(11.55, 0.2, -33.5)
	var target_bot_pos := Vector3(11.55, 0.2, -49.5)
	var aim_yaw: float = _yaw_toward(shooter_pos, target_bot_pos)

	# Place bot 0 straight downrange at 16m so crosshair & holo sight aim directly at bot chest!
	if is_instance_valid(bot_mgr) and bot_mgr.has_method("get_all_bots"):
		var bots: Array = bot_mgr.call("get_all_bots")
		for idx in range(bots.size()):
			var raw_b: Variant = bots[idx]
			if not is_instance_valid(raw_b) or not (raw_b is Node3D):
				continue
			var b := raw_b as Node3D
			if idx == 0:
				b.global_position = target_bot_pos
				b.rotation.y = _yaw_toward(target_bot_pos, shooter_pos)
			else:
				b.global_position = Vector3(-42.0 + float(idx) * 4.0, 0.2, 42.0)
			if b is CharacterBody3D:
				(b as CharacterBody3D).velocity = Vector3.ZERO

	var wm: Variant = player.get("weapon_manager")

	# 1. Rifle ADS (RMB)
	player.call("qa_set_skill_equipped", false)
	if is_instance_valid(wm) and wm.has_method("switch_weapon"):
		wm.call("switch_weapon", "rifle")
	player.call("teleport_to", shooter_pos, aim_yaw, -0.025)
	player.call("qa_set_ads", true)
	await _wait_physics_frames(26)
	await _wait_frames(8)
	var st_rifle: Dictionary = player.call("get_qa_state")
	var rifle_shot: String = await _capture_screenshot(
		"ads-01-rifle-rmb.png",
		"Rifle RMB ADS holo sight cleanly aiming at enemy soldier"
	)

	# 2. Shotgun ADS (RMB)
	if is_instance_valid(wm) and wm.has_method("switch_weapon"):
		wm.call("switch_weapon", "shotgun")
	player.call("teleport_to", shooter_pos, aim_yaw, -0.025)
	player.call("qa_set_ads", true)
	await _wait_physics_frames(26)
	await _wait_frames(8)
	var st_shotgun: Dictionary = player.call("get_qa_state")
	var shotgun_shot: String = await _capture_screenshot(
		"ads-02-shotgun-rmb.png",
		"Shotgun RMB ADS holo sight cleanly aiming at enemy soldier"
	)

	# 3. Launcher ADS (Q + RMB) aiming slightly up at 一教 2F brick wall above target
	player.call("qa_set_skill_equipped", true)
	player.call("teleport_to", shooter_pos, aim_yaw, 0.16)
	player.call("qa_set_ads", true)
	await _wait_physics_frames(26)
	await _wait_frames(8)
	var st_launcher: Dictionary = player.call("get_qa_state")
	var launcher_shot: String = await _capture_screenshot(
		"ads-03-launcher-q-rmb.png",
		"Q skill launcher RMB ADS with laser sight on 一教"
	)

	# Clean exit from ADS & skill state
	player.call("qa_set_ads", false)
	player.call("qa_set_skill_equipped", false)
	if is_instance_valid(wm) and wm.has_method("switch_weapon"):
		wm.call("switch_weapon", "rifle")
	await _wait_physics_frames(8)

	var ok: bool = (
		bool(st_rifle.get("is_ads", false))
		and float(st_rifle.get("fov", 75.0)) <= 56.0
		and bool(st_shotgun.get("is_ads", false))
		and float(st_shotgun.get("fov", 75.0)) <= 62.0
		and bool(st_launcher.get("is_skill_equipped", false))
		and bool(st_launcher.get("is_ads", false))
		and float(st_launcher.get("fov", 75.0)) <= 56.0
		and rifle_shot != ""
		and shotgun_shot != ""
		and launcher_shot != ""
	)
	var info := {
		"passed": ok,
		"rifle_ads_fov": snappedf(float(st_rifle.get("fov", 0.0)), 0.1),
		"shotgun_ads_fov": snappedf(float(st_shotgun.get("fov", 0.0)), 0.1),
		"launcher_ads_fov": snappedf(float(st_launcher.get("fov", 0.0)), 0.1),
		"launcher_laser_dist_m": snappedf(float(st_launcher.get("skill_aim_distance", 0.0)), 0.1),
		"shots": [rifle_shot, shotgun_shot, launcher_shot],
	}
	_log("[ADS_QA] %s" % JSON.stringify(info))
	return info


# ---------------------------------------------------------------------------
# Part 2: 75-Second Heavy Live Combat & Destruction Stress Test
# ---------------------------------------------------------------------------
func _run_live_combat_stress(duration_sec: float) -> Dictionary:
	_log("--- PART 2: %.0fs Continuous Heavy Combat & Destruction Stress Test ---" % duration_sec)
	var player := _get_player()
	var bot_mgr := _get_bot_manager()
	var campus := _get_campus_world()
	var dest: Variant = campus.get("destruction_system") if is_instance_valid(campus) else null
	var vfx: Variant = _main.get("vfx_manager") if is_instance_valid(_main) else null
	var wm: Variant = player.get("weapon_manager") if is_instance_valid(player) else null
	var sm: Variant = player.get("skill_manager") if is_instance_valid(player) else null
	var gc: Variant = player.get("grapple_controller") if is_instance_valid(player) else null

	# Deploy all 7 bots actively around Guo Moruo Plaza & 一教 forecourt for non-stop action!
	var combat_spawns: Array[Vector3] = [
		Vector3(-14.0, 0.2, -24.0),
		Vector3(16.0, 0.2, -24.0),
		Vector3(-22.0, 0.2, 8.0),
		Vector3(24.0, 0.2, 12.0),
		Vector3(-12.0, 0.2, 34.0),
		Vector3(14.0, 0.2, 38.0),
		Vector3(0.0, 0.2, -38.0),
	]
	if is_instance_valid(bot_mgr) and bot_mgr.has_method("get_all_bots"):
		var bots: Array = bot_mgr.call("get_all_bots")
		for idx in range(bots.size()):
			var raw_b: Variant = bots[idx]
			if is_instance_valid(raw_b) and raw_b is Node3D:
				(raw_b as Node3D).global_position = combat_spawns[idx % combat_spawns.size()]
		if bot_mgr.has_method("set_combat_enabled"):
			bot_mgr.call("set_combat_enabled", true)

	# Player combat waypoints & destruction targets around the campus!
	var bomb_targets: Array[Dictionary] = [
		{"pos": Vector3(11.5, 0.2, -32.0), "look": Vector3(11.5, 6.2, -54.4)},   # 一教 Central East 2F
		{"pos": Vector3(-11.0, 0.2, -32.0), "look": Vector3(-11.0, 6.2, -54.4)}, # 一教 Central West 2F
		{"pos": Vector3(-26.0, 0.2, -34.0), "look": Vector3(-26.0, 6.5, -59.0)}, # 一教 Spine West 2F
		{"pos": Vector3(28.0, 0.2, -34.0), "look": Vector3(28.0, 6.5, -59.0)},   # 一教 Spine East 2F
		{"pos": Vector3(-32.0, 0.2, 22.0), "look": Vector3(-44.0, 2.5, 8.6)},    # USTC 1958 Café South
		{"pos": Vector3(14.0, 0.2, 95.0), "look": Vector3(14.0, 6.2, 126.0)},    # 老图书馆 North 2F
		{"pos": Vector3(-24.0, 0.2, 95.0), "look": Vector3(-24.0, 6.2, 119.5)},  # 老图书馆 West Wing 2F
		{"pos": Vector3(68.0, 0.2, 22.0), "look": Vector3(88.2, 6.5, 21.6)},     # 水上报告厅 Cantilever
	]
	var grapple_spots: Array[Dictionary] = [
		{"pos": Vector3(-28.0, 0.2, -35.0), "look": Vector3(-28.0, 16.9, -59.0)},
		{"pos": Vector3(28.0, 0.2, -35.0), "look": Vector3(28.0, 16.9, -59.0)},
		{"pos": Vector3(-24.0, 0.2, 96.0), "look": Vector3(-24.0, 12.2, 119.5)},
	]

	# Baseline sample at t = 0
	await _wait_frames(10)
	var base_nodes: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var base_orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var base_ram_mb: float = float(OS.get_static_memory_usage()) / 1048576.0
	var base_vram_mb: float = float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / 1048576.0
	_log("[STRESS t=0.0s] baseline nodes=%d orphans=%d RAM=%.1fMB VRAM=%.1fMB" % [
		base_nodes, base_orphans, base_ram_mb, base_vram_mb
	])

	var start_usec: int = Time.get_ticks_usec()
	var prev_frame_usec: int = start_usec
	var next_sample_sec: float = 5.0
	var next_bomb_sec: float = 2.0
	var next_grapple_sec: float = 7.5
	var next_weapon_cycle_sec: float = 3.2
	var next_shot_sec: float = 0.25
	var next_view_toggle_sec: float = 18.0
	var next_crush_drop_sec: float = 12.0

	var bomb_idx: int = 0
	var grapple_idx: int = 0
	var weapon_step: int = 0
	var win_frames: int = 0
	var win_start_usec: int = start_usec
	var win_max_frame_ms: float = 0.0
	var total_frames: int = 0
	var global_max_frame_ms: float = 0.0
	var peak_debris_seen: int = 0
	var peak_vram_mb: float = base_vram_mb
	var peak_ram_mb: float = base_ram_mb
	var max_orphans_seen: int = base_orphans
	var player_bombs_fired: int = 0
	var player_shots_fired: int = 0
	var grapples_triggered: int = 0
	var deaths_tested: int = 0

	player.call("set_camera_mode", "fps")
	player.call("teleport_to", Vector3(6.0, 0.2, -26.0), 0.0, 0.05)

	while true:
		await get_tree().process_frame
		var now_usec: int = Time.get_ticks_usec()
		var frame_ms: float = float(now_usec - prev_frame_usec) / 1000.0
		prev_frame_usec = now_usec
		var elapsed: float = float(now_usec - start_usec) / 1000000.0

		win_frames += 1
		total_frames += 1
		win_max_frame_ms = maxf(win_max_frame_ms, frame_ms)
		global_max_frame_ms = maxf(global_max_frame_ms, frame_ms)

		if is_instance_valid(dest):
			peak_debris_seen = maxi(peak_debris_seen, int(dest.call("get_active_debris_count")))

		# Keep player alive after testing 1 real player death+respawn cycle around t=35s
		if is_instance_valid(player):
			var p_alive: bool = bool(player.call("is_alive"))
			if p_alive:
				if elapsed >= 34.0 and elapsed <= 36.0 and deaths_tested == 0:
					deaths_tested = 1
					player.call("take_damage", 150.0, "debris", "stress_test", "压力碎块", player.global_position, Vector3.ZERO, false)
				elif float(player.get("hp")) < 35.0:
					player.set("hp", 100.0)

				# Periodic smooth sprint + camera sweep
				var sprinting_now: bool = (int(elapsed) % 6) < 2 and not bool(player.get("is_ads"))
				player.call("qa_set_sprint", sprinting_now)

				# Periodic weapon/ADS cycle (rifle hip -> rifle ADS -> shotgun ADS)
				if elapsed >= next_weapon_cycle_sec:
					next_weapon_cycle_sec = elapsed + 4.5
					weapon_step += 1
					player.call("qa_set_skill_equipped", false)
					if is_instance_valid(wm) and wm.has_method("switch_weapon"):
						wm.call("switch_weapon", "shotgun" if (weapon_step % 3 == 0) else "rifle")
					player.call("qa_set_ads", (weapon_step % 2) == 1)

				# Rapid weapon fire at bots / destructible walls
				if elapsed >= next_shot_sec:
					next_shot_sec = elapsed + 0.22
					if not bool(player.get("is_grappling")):
						# Aim toward nearest alive bot if within 45m
						var aim_bot := _find_nearest_alive_bot(bot_mgr, player.global_position)
						if is_instance_valid(aim_bot):
							var eye := player.global_position + Vector3(0.0, 1.55, 0.0)
							var tgt := aim_bot.global_position + Vector3(0.0, 1.15, 0.0)
							var d := tgt - eye
							var horiz := Vector2(d.x, d.z).length()
							if horiz > 0.5:
								player.call("teleport_to", player.global_position, _yaw_toward(eye, tgt), atan2(d.y, horiz))
						if bool(player.call("qa_fire_once")):
							player_shots_fired += 1
						# Keep ammo topped up so gunfire never stops
						if is_instance_valid(wm):
							var ammo: Dictionary = wm.call("get_current_ammo")
							if int(ammo.get("mag", 0)) <= 2 and wm.has_method("reset_weapons"):
								wm.call("reset_weapons")

				# Heavy Demolition Bomb blasts every ~4.0s across different USTC buildings!
				if elapsed >= next_bomb_sec:
					next_bomb_sec = elapsed + 4.0
					var bt: Dictionary = bomb_targets[bomb_idx % bomb_targets.size()]
					bomb_idx += 1
					var bp: Vector3 = bt["pos"]
					var bl: Vector3 = bt["look"]
					var eye_b := bp + Vector3(0.0, 1.62, 0.0)
					var db := bl - eye_b
					var hb := Vector2(db.x, db.z).length()
					if is_instance_valid(gc) and gc.has_method("force_reset"):
						gc.call("force_reset")
					if is_instance_valid(sm) and sm.has_method("reset_charges"):
						sm.call("reset_charges")
					player.call("qa_set_ads", false)
					player.call("teleport_to", bp, _yaw_toward(eye_b, bl), atan2(db.y, hb))
					player.call("qa_set_skill_equipped", true)
					await _wait_physics_frames(2)
					if is_instance_valid(player) and bool(player.call("is_alive")):
						if bool(player.call("qa_fire_once")):
							player_bombs_fired += 1
					await _wait_physics_frames(2)
					if is_instance_valid(player):
						player.call("qa_set_skill_equipped", false)

				# Rooftop Grappling Hook + Vault every ~9.5s!
				if elapsed >= next_grapple_sec:
					next_grapple_sec = elapsed + 9.5
					var gs: Dictionary = grapple_spots[grapple_idx % grapple_spots.size()]
					grapple_idx += 1
					var gp: Vector3 = gs["pos"]
					var gl: Vector3 = gs["look"]
					var eye_g := gp + Vector3(0.0, 1.62, 0.0)
					var dg := gl - eye_g
					var hg := Vector2(dg.x, dg.z).length()
					if is_instance_valid(gc) and gc.has_method("force_reset"):
						gc.call("force_reset")
					player.call("qa_set_skill_equipped", false)
					player.call("qa_set_ads", false)
					player.call("teleport_to", gp, _yaw_toward(eye_g, gl), atan2(dg.y, hg))
					await _wait_physics_frames(3)
					if is_instance_valid(player) and bool(player.call("is_alive")):
						if bool(player.call("qa_trigger_grapple")):
							grapples_triggered += 1

				# Toggle 1P/3P periodically to stress TPS soldier rig + camera shake re-attachment
				if elapsed >= next_view_toggle_sec:
					next_view_toggle_sec = elapsed + 18.0
					var mode_now: String = "tps" if not bool(player.get("is_third_person")) else "fps"
					player.call("set_camera_mode", mode_now)

				# Trigger live falling debris crush onto an active bot every 15s to stress deferred crush path!
				if elapsed >= next_crush_drop_sec and is_instance_valid(dest):
					next_crush_drop_sec = elapsed + 15.0
					var bot_victim := _find_nearest_alive_bot(bot_mgr, player.global_position)
					if is_instance_valid(bot_victim):
						dest.call(
							"spawn_debris_chunk",
							bot_victim.global_position + Vector3(0.0, 4.5, 0.0),
							Vector3(0.85, 0.65, 0.70),
							"red_brick",
							68.0,
							Vector3(0.0, -9.5, 0.0),
							Vector3(2.0, -1.5, 1.8),
							"player",
							"科大战士",
							player
						)

		# 5-second telemetry checkpoint
		if elapsed >= next_sample_sec or elapsed >= duration_sec:
			var win_dt: float = maxf(float(now_usec - win_start_usec) / 1000000.0, 0.001)
			var win_fps: float = float(win_frames) / win_dt
			var vram_mb: float = float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / 1048576.0
			var ram_mb: float = float(OS.get_static_memory_usage()) / 1048576.0
			var node_cnt: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
			var orphan_cnt: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
			var debris_cnt: int = int(dest.call("get_active_debris_count")) if is_instance_valid(dest) else 0
			var destroyed_cnt: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else 0
			var pool_stats: Dictionary = vfx.call("get_pool_stats") if (is_instance_valid(vfx) and vfx.has_method("get_pool_stats")) else {}

			peak_vram_mb = maxf(peak_vram_mb, vram_mb)
			peak_ram_mb = maxf(peak_ram_mb, ram_mb)
			max_orphans_seen = maxi(max_orphans_seen, orphan_cnt)

			var sample := {
				"t_sec": snappedf(elapsed, 0.1),
				"fps": snappedf(win_fps, 0.1),
				"frame_ms_max": snappedf(win_max_frame_ms, 0.1),
				"vram_mb": snappedf(vram_mb, 1.0),
				"ram_mb": snappedf(ram_mb, 1.0),
				"node_count": node_cnt,
				"orphan_nodes": orphan_cnt,
				"active_debris": debris_cnt,
				"destroyed_blocks": destroyed_cnt,
			}
			_samples.append(sample)
			_log("[STRESS t=%4.1fs] FPS=%5.1f | max_ms=%5.1f | VRAM=%5.1fMB | RAM=%5.1fMB | nodes=%d | orphans=%d | debris=%d | destroyed=%d | vfx=%s" % [
				elapsed, win_fps, win_max_frame_ms, vram_mb, ram_mb, node_cnt, orphan_cnt, debris_cnt, destroyed_cnt, JSON.stringify(pool_stats)
			])

			win_frames = 0
			win_start_usec = now_usec
			win_max_frame_ms = 0.0
			next_sample_sec += 5.0

		if elapsed >= duration_sec:
			break

	# Capture final battle-scarred campus frame at t = 75s!
	if is_instance_valid(player):
		player.call("set_camera_mode", "fps")
		player.call("qa_set_ads", false)
		player.call("qa_set_skill_equipped", false)
		player.call("teleport_to", Vector3(2.0, 0.2, -16.0), 0.0, 0.12)
	await _wait_frames(8)
	var end_shot: String = await _capture_screenshot(
		"stress-75s-end.png",
		"Battle-scarred USTC campus after 75s live combat stress"
	)

	var total_dt: float = maxf(float(Time.get_ticks_usec() - start_usec) / 1000000.0, 0.001)
	var overall_fps: float = float(total_frames) / total_dt
	var end_nodes: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var end_orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var end_ram_mb: float = float(OS.get_static_memory_usage()) / 1048576.0
	var end_vram_mb: float = float(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)) / 1048576.0
	var final_destroyed: int = int(dest.call("get_destroyed_block_count")) if is_instance_valid(dest) else 0

	var node_delta: int = end_nodes - base_nodes
	var orphan_delta: int = end_orphans - base_orphans
	var ram_delta_mb: float = end_ram_mb - base_ram_mb

	var stress_ok: bool = (
		overall_fps >= 60.0
		and orphan_delta <= 8
		and node_delta <= 250
		and ram_delta_mb <= 140.0
		and final_destroyed >= 350
		and player_bombs_fired >= 10
		and end_shot != ""
	)
	var summary := {
		"passed": stress_ok,
		"elapsed_sec": snappedf(total_dt, 0.1),
		"avg_fps": snappedf(overall_fps, 0.1),
		"global_max_frame_ms": snappedf(global_max_frame_ms, 0.1),
		"base_nodes": base_nodes,
		"end_nodes": end_nodes,
		"node_delta": node_delta,
		"base_orphans": base_orphans,
		"end_orphans": end_orphans,
		"max_orphans_seen": max_orphans_seen,
		"base_ram_mb": snappedf(base_ram_mb, 1.0),
		"end_ram_mb": snappedf(end_ram_mb, 1.0),
		"peak_ram_mb": snappedf(peak_ram_mb, 1.0),
		"ram_delta_mb": snappedf(ram_delta_mb, 1.0),
		"base_vram_mb": snappedf(base_vram_mb, 1.0),
		"end_vram_mb": snappedf(end_vram_mb, 1.0),
		"peak_vram_mb": snappedf(peak_vram_mb, 1.0),
		"peak_debris_seen": peak_debris_seen,
		"final_destroyed_blocks": final_destroyed,
		"player_bombs_fired": player_bombs_fired,
		"explosions_seen": _explosions_seen,
		"player_shots_fired": player_shots_fired,
		"bot_shots_seen": _bot_shots_seen,
		"grapples_triggered": grapples_triggered,
		"kills_seen": _kills_seen,
		"crush_seen": _crush_seen,
		"end_screenshot": end_shot,
	}
	_log("[STRESS_SUMMARY] %s" % JSON.stringify(summary))
	return summary


# ---------------------------------------------------------------------------
# Safe Helpers (ZERO Release-Mode Freed-Object Casts!)
# ---------------------------------------------------------------------------
func _connect_signals() -> void:
	var ge := _events()
	if not is_instance_valid(ge):
		return
	if ge.has_signal("explosion_requested") and not ge.explosion_requested.is_connected(_on_explosion):
		ge.explosion_requested.connect(_on_explosion)
	if ge.has_signal("weapon_fired") and not ge.weapon_fired.is_connected(_on_weapon_fired):
		ge.weapon_fired.connect(_on_weapon_fired)
	if ge.has_signal("actor_killed") and not ge.actor_killed.is_connected(_on_actor_killed):
		ge.actor_killed.connect(_on_actor_killed)
	if ge.has_signal("debris_crush_impact") and not ge.debris_crush_impact.is_connected(_on_debris_crush):
		ge.debris_crush_impact.connect(_on_debris_crush)


func _disconnect_signals() -> void:
	var ge := _events()
	if not is_instance_valid(ge):
		return
	if ge.has_signal("explosion_requested") and ge.explosion_requested.is_connected(_on_explosion):
		ge.explosion_requested.disconnect(_on_explosion)
	if ge.has_signal("weapon_fired") and ge.weapon_fired.is_connected(_on_weapon_fired):
		ge.weapon_fired.disconnect(_on_weapon_fired)
	if ge.has_signal("actor_killed") and ge.actor_killed.is_connected(_on_actor_killed):
		ge.actor_killed.disconnect(_on_actor_killed)
	if ge.has_signal("debris_crush_impact") and ge.debris_crush_impact.is_connected(_on_debris_crush):
		ge.debris_crush_impact.disconnect(_on_debris_crush)


func _on_explosion(_pos: Vector3, _rad: float, _dmg: float, _imp: float, _src: Variant, _wid: String) -> void:
	_explosions_seen += 1


func _on_weapon_fired(shooter: Variant, _wid: String, _m: Vector3, _h: Vector3, _n: Vector3, _s: String) -> void:
	if is_instance_valid(shooter) and shooter is Node and (shooter as Node).is_in_group("bots"):
		_bot_shots_seen += 1


func _on_actor_killed(_vn: String, _vt: int, _kn: String, _kt: int, _w: String, _hs: bool, _cr: bool) -> void:
	_kills_seen += 1


func _on_debris_crush(_v: Variant, _d: Variant, _dmg: float, _pos: Vector3, _att: Variant) -> void:
	_crush_seen += 1


func _events() -> Node:
	return get_node_or_null("/root/GameEvents")


func _get_campus_world() -> Node:
	if not is_instance_valid(_main):
		return null
	var v: Variant = _main.get("campus_world")
	if is_instance_valid(v) and v is Node:
		return v as Node
	return _main.get_node_or_null("CampusWorld")


func _get_player() -> Node3D:
	if not is_instance_valid(_main):
		return null
	var v: Variant = _main.get("player")
	if is_instance_valid(v) and v is Node3D:
		return v as Node3D
	return null


func _get_bot_manager() -> Node:
	if not is_instance_valid(_main):
		return null
	var v: Variant = _main.get("bot_manager")
	if is_instance_valid(v) and v is Node:
		return v as Node
	return null


func _find_nearest_alive_bot(bot_mgr: Node, from_pos: Vector3) -> Node3D:
	if not is_instance_valid(bot_mgr) or not bot_mgr.has_method("get_all_bots"):
		return null
	var bots: Array = bot_mgr.call("get_all_bots")
	var best: Node3D = null
	var best_d: float = 48.0
	for raw_b in bots:
		if not is_instance_valid(raw_b) or not (raw_b is Node3D):
			continue
		var b := raw_b as Node3D
		if b.has_method("is_alive") and bool(b.call("is_alive")):
			var d: float = from_pos.distance_to(b.global_position)
			if d < best_d:
				best_d = d
				best = b
	return best


func _yaw_toward(from_pos: Vector3, to_pos: Vector3) -> float:
	return atan2(-(to_pos.x - from_pos.x), -(to_pos.z - from_pos.z))


func _parse_output_dir() -> String:
	var all_args: Array[String] = []
	for a in OS.get_cmdline_user_args():
		all_args.append(a)
	for a in OS.get_cmdline_args():
		all_args.append(a)
	for i in range(all_args.size()):
		if (all_args[i] == "--qa-capture" or all_args[i] == "--qa-stress") and i + 1 < all_args.size():
			var raw: String = all_args[i + 1].strip_edges().replace("\\", "/")
			if raw != "" and not raw.begins_with("--"):
				return raw
	return DEFAULT_OUTPUT_DIR


func _parse_duration_sec() -> float:
	var uargs: PackedStringArray = OS.get_cmdline_user_args()
	for i in range(uargs.size()):
		if uargs[i] == "--duration" and i + 1 < uargs.size():
			var val: float = float(uargs[i + 1])
			if val >= 5.0:
				return val
	return 75.0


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


func _log(msg: String) -> void:
	print("[STRESS_QA] %s" % msg)
	_log_lines.append(msg)


func _write_report_files(report: Dictionary) -> void:
	var json_path: String = _output_dir.path_join("stress_report.json")
	var f := FileAccess.open(json_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(report, "\t"))
		f.close()
	var log_path: String = _output_dir.path_join("stress_log.txt")
	var lf := FileAccess.open(log_path, FileAccess.WRITE)
	if lf != null:
		lf.store_string("\n".join(_log_lines))
		lf.close()

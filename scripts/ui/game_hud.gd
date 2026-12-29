class_name GameHUD
extends CanvasLayer

const MinimapScript = preload("res://scripts/ui/minimap_control.gd")
const KeybindPanelScript = preload("res://scripts/ui/keybind_panel.gd")
const _GameConfig := preload("res://scripts/core/game_config.gd")
## Modern Native Godot 4 Tactical HUD & Menu System for USTC Campus Combat
## Features: CJK crisp typography via AssetLibrary.get_cjk_font(), frosted glass Title Menu
## showcasing the live sunlit USTC East Campus panorama, Dynamic Crosshair, Dedicated
## Skill-State Launcher Reticle & Banner, Grapple Lock-On Diamond, Sprint Badge,
## Debris Crush Alert Banner, Circular Minimap, Kill Feed, Tab Scoreboard, Esc Pause/Settings,
## and Victory/Defeat Match Summary.

signal start_match_requested(settings: Dictionary)
signal resume_requested()
signal restart_match_requested()
signal return_to_menu_requested()
signal quit_requested()
signal sensitivity_changed(value: float)
signal volume_changed(linear: float)
signal mute_toggled(muted: bool)
signal graphics_preset_changed(preset: String)

const COLOR_BG_GLASS := Color(0.04, 0.07, 0.11, 0.80)
const COLOR_BG_PANEL := Color(0.05, 0.09, 0.14, 0.74)
const COLOR_BORDER_SUBTLE := Color(0.26, 0.56, 0.78, 0.38)
const COLOR_USTC_BLUE := Color(0.04, 0.34, 0.68, 1.0)
const COLOR_CYAN := Color(0.22, 0.82, 0.98, 1.0)
const COLOR_AMBER := Color(0.98, 0.66, 0.16, 1.0)
const COLOR_CRIMSON := Color(0.94, 0.24, 0.24, 1.0)
const COLOR_GREEN := Color(0.24, 0.84, 0.50, 1.0)
const COLOR_TEXT := Color(0.95, 0.97, 0.99, 1.0)
const COLOR_TEXT_DIM := Color(0.68, 0.76, 0.84, 0.92)


## Inner custom-drawn center reticle: weapon crosshair, Q skill-state brackets + rangefinder,
## E grapple lock-on diamond, hitmarker X, and directional red damage arc.
class TacticalReticleLayer extends Control:
	var cjk_font: Font = null
	var spread_px: float = 0.0
	var is_ads: bool = false
	var is_skill_mode: bool = false
	var skill_range_m: float = -1.0
	var skill_charges: int = 2

	var grapple_locked: bool = false
	var grapple_pulling: bool = false
	var grapple_distance: float = 0.0
	var move_speed: float = 0.0
	var speedline_intensity: float = 0.0
	var speedline_time: float = 0.0

	var key_grapple: String = "E"
	var key_jump: String = "Space"

	var hitmarker_timer: float = 0.0
	var hitmarker_color: Color = Color.WHITE
	var hitmarker_scale: float = 1.0
	var hitmarker_label: String = ""

	var damage_arcs: Array[Dictionary] = []
	var player_pos: Vector3 = Vector3.ZERO
	var player_yaw: float = PI

	func _process(delta: float) -> void:
		if not is_visible_in_tree():
			return
		spread_px = lerpf(spread_px, 0.0, clampf(delta * 10.0, 0.0, 1.0))
		if hitmarker_timer > 0.0:
			hitmarker_timer = maxf(hitmarker_timer - delta, 0.0)
		var target_sl := 0.0
		if grapple_pulling:
			target_sl = clampf(0.55 + (move_speed - 8.0) / 22.0, 0.48, 1.0)
		elif move_speed > 13.5:
			target_sl = clampf((move_speed - 13.5) / 14.0, 0.0, 0.72)
		speedline_intensity = lerpf(speedline_intensity, target_sl, clampf(delta * (10.0 if target_sl > speedline_intensity else 5.5), 0.0, 1.0))
		if speedline_intensity > 0.01:
			speedline_time += delta * (14.0 + move_speed * 0.45)
		var i := damage_arcs.size() - 1
		while i >= 0:
			damage_arcs[i]["timer"] = float(damage_arcs[i]["timer"]) - delta
			if float(damage_arcs[i]["timer"]) <= 0.0:
				damage_arcs.remove_at(i)
			i -= 1
		queue_redraw()

	func _draw() -> void:
		var c := size * 0.5
		if speedline_intensity > 0.02:
			_draw_grapple_speedlines(c)
		_draw_damage_arcs(c)
		if is_skill_mode:
			_draw_skill_crosshair(c)
		else:
			_draw_weapon_crosshair(c)
		_draw_grapple_diamond(c)
		_draw_hitmarker(c)

	func _draw_grapple_speedlines(c: Vector2) -> void:
		var max_r := c.length()
		var edge_a := clampf(speedline_intensity * 0.22, 0.0, 0.24)
		# Subtle peripheral radial motion vignette at viewport edges
		var border_t := 28.0 + speedline_intensity * 26.0
		var vig_col := Color(0.55, 0.86, 1.0, edge_a * 0.55)
		draw_rect(Rect2(0.0, 0.0, size.x, border_t), vig_col, true)
		draw_rect(Rect2(0.0, size.y - border_t, size.x, border_t), vig_col, true)
		draw_rect(Rect2(0.0, border_t, border_t * 1.15, maxf(0.0, size.y - border_t * 2.0)), vig_col, true)
		draw_rect(Rect2(size.x - border_t * 1.15, border_t, border_t * 1.15, maxf(0.0, size.y - border_t * 2.0)), vig_col, true)

		# 28 crisp peripheral anime/tactical radial wind speed-lines (center 62% kept crystal clear!)
		var line_count := 28
		for idx in range(line_count):
			var base_ang := float(idx) * TAU / float(line_count)
			var jitter := sin(float(idx) * 19.7 + floor(speedline_time * 0.7)) * 0.032
			var ang := base_ang + jitter
			var dir := Vector2(cos(ang), sin(ang))
			var phase := fmod(speedline_time * 0.45 + float(idx) * 0.37, 1.0)
			var inner_frac := lerpf(0.60, 0.78, phase) - speedline_intensity * 0.07
			var outer_frac := clampf(inner_frac + 0.16 + speedline_intensity * 0.14, inner_frac + 0.08, 1.04)
			var p0 := c + dir * (max_r * inner_frac)
			var p1 := c + dir * (max_r * outer_frac)
			var alpha := speedline_intensity * (0.28 + 0.42 * (1.0 - phase))
			var line_col := Color(0.86, 0.96, 1.0, alpha) if idx % 3 != 0 else Color(0.42, 0.88, 1.0, alpha * 0.85)
			draw_line(p0, p1, line_col, 1.4 + speedline_intensity * 1.2, true)

	func _draw_weapon_crosshair(c: Vector2) -> void:
		if is_ads:
			# Collapse outer hip-fire arms cleanly; render razor-sharp pinpoint center ADS dot
			draw_circle(c, 3.6, Color(0.02, 0.04, 0.06, 0.90))
			draw_circle(c, 2.5, Color(0.22, 1.0, 0.48, 0.98))
			draw_circle(c, 1.3, Color(0.96, 1.0, 0.98, 1.0))
			for dir: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
				var p0 := c + dir * 9.0
				var p1 := c + dir * 13.0
				draw_line(p0, p1, Color(0.02, 0.04, 0.06, 0.45), 2.4, true)
				draw_line(p0, p1, Color(0.32, 1.0, 0.58, 0.48), 1.2, true)
			return

		var gap := 8.0 + spread_px
		var arm := 10.5
		var col := Color(1.0, 1.0, 1.0, 0.92)
		var outline := Color(0.02, 0.04, 0.06, 0.80)

		# Center dot
		draw_circle(c, 2.4, outline)
		draw_circle(c, 1.5, Color(0.32, 0.94, 1.0, 0.96))

		for dir: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
			var p0 := c + dir * gap
			var p1 := c + dir * (gap + arm)
			draw_line(p0, p1, outline, 3.6, true)
			draw_line(p0, p1, col, 1.8, true)

	func _draw_skill_crosshair(c: Vector2) -> void:
		# Crisp Amber/Cyan Tactical Straight-Line Rocket Launcher Brackets + Rangefinder
		var bw := 22.0 if is_ads else 34.0
		var bh := 16.0 if is_ads else 24.0
		var tick := 9.0 if is_ads else 12.0
		var primary := Color(0.98, 0.68, 0.16, 0.96) if skill_charges > 0 else Color(0.94, 0.32, 0.28, 0.85)
		var accent := Color(0.24, 0.88, 1.0, 0.92)
		var dark := Color(0.02, 0.04, 0.06, 0.72)

		# Outer tactical corner brackets [   ]
		for sx: float in [-1.0, 1.0]:
			var x := c.x + sx * bw
			var top_pt := Vector2(x, c.y - bh)
			var bot_pt := Vector2(x, c.y + bh)
			var top_in := Vector2(x - sx * tick, c.y - bh)
			var bot_in := Vector2(x - sx * tick, c.y + bh)
			var pts := PackedVector2Array([top_in, top_pt, bot_pt, bot_in])
			draw_polyline(pts, dark, 4.4, true)
			draw_polyline(pts, primary, 2.2, true)

		# Horizontal precision straight-line stadia ticks
		for dist_x: float in [10.0, 18.0]:
			for sx: float in [-1.0, 1.0]:
				var px := c.x + sx * dist_x
				draw_line(Vector2(px, c.y - 3.5), Vector2(px, c.y + 3.5), accent, 1.5, true)

		# Central straight-line laser aiming reticle
		draw_arc(c, 5.5 if is_ads else 7.0, 0.0, TAU, 24, dark, 3.0, true)
		draw_arc(c, 5.5 if is_ads else 7.0, 0.0, TAU, 24, accent, 1.6, true)
		draw_circle(c, 2.2, primary)

		# Rangefinder readout right below bracket
		if cjk_font != null:
			var range_txt := "%.0fm · 直线零下坠" % skill_range_m if skill_range_m > 0.5 else "直线爆破 · READY"
			if is_ads:
				range_txt = "瞄准锁定  " + ("%.0fm" % skill_range_m if skill_range_m > 0.5 else "--m")
			draw_string(cjk_font, c + Vector2(-72.0, bh + 18.0), range_txt, HORIZONTAL_ALIGNMENT_CENTER, 144.0, 12, primary)

	func _draw_grapple_diamond(c: Vector2) -> void:
		if is_skill_mode or (is_ads and not grapple_pulling):
			return
		if not grapple_locked and not grapple_pulling:
			return
		var col := Color(0.20, 0.94, 1.0, 0.95) if grapple_pulling else Color(0.28, 0.86, 1.0, 0.88)
		var r := 18.0 if grapple_pulling else 23.0
		var pts := PackedVector2Array([
			c + Vector2(0.0, -r),
			c + Vector2(r, 0.0),
			c + Vector2(0.0, r),
			c + Vector2(-r, 0.0),
			c + Vector2(0.0, -r),
		])
		draw_polyline(pts, Color(0.02, 0.05, 0.08, 0.65), 3.6, true)
		draw_polyline(pts, col, 1.8, true)
		if cjk_font != null:
			var txt := "牵引中 · %s 跃顶" % key_jump if grapple_pulling else "%.0fm [%s]" % [grapple_distance, key_grapple]
			draw_string(cjk_font, c + Vector2(-75.0, -r - 8.0), txt, HORIZONTAL_ALIGNMENT_CENTER, 150.0, 12, col)

	func _draw_hitmarker(c: Vector2) -> void:
		if hitmarker_timer <= 0.0:
			return
		var a := clampf(hitmarker_timer / 0.16, 0.0, 1.0)
		var col := Color(hitmarker_color.r, hitmarker_color.g, hitmarker_color.b, a)
		var inner := 5.5 * hitmarker_scale
		var outer := 14.5 * hitmarker_scale
		for sx: float in [-1.0, 1.0]:
			for sy: float in [-1.0, 1.0]:
				var d := Vector2(sx, sy).normalized()
				draw_line(c + d * inner, c + d * outer, Color(0.02, 0.03, 0.05, a * 0.85), 4.0, true)
				draw_line(c + d * inner, c + d * outer, col, 2.2, true)
		if hitmarker_label != "" and cjk_font != null:
			draw_string(cjk_font, c + Vector2(-60.0, -28.0), hitmarker_label, HORIZONTAL_ALIGNMENT_CENTER, 120.0, 13, col)

	func _draw_damage_arcs(c: Vector2) -> void:
		var arc_r := 82.0
		var fwd := Vector2(-sin(player_yaw), -cos(player_yaw)).normalized()
		var right := Vector2(-fwd.y, fwd.x)
		for entry in damage_arcs:
			var src_pos := entry["pos"] as Vector3
			var to_src := Vector2(src_pos.x - player_pos.x, src_pos.z - player_pos.z)
			if to_src.length_squared() < 0.01:
				continue
			to_src = to_src.normalized()
			# Screen angle: up (-PI/2) is player forward
			var local_x := to_src.dot(right)
			var local_y := -to_src.dot(fwd)
			var angle := atan2(local_y, local_x)
			var t := clampf(float(entry["timer"]) / float(entry["duration"]), 0.0, 1.0)
			var span := 0.38
			var col := Color(0.98, 0.16, 0.16, t * 0.88)
			draw_arc(c, arc_r, angle - span, angle + span, 20, col, 6.5, true)


@export var auto_quit_on_button: bool = true

var _cjk_font: Font = null
var _root: Control = null
var _theme: Theme = null

# Selected match config state (synced with Title Menu pills)
var _selected_mode: String = "tdm"
var _selected_bots: int = 5
var _selected_difficulty: String = "normal"
var _selected_target_kills: int = 25
var _selected_graphics: String = "high"

# Menu button groups for pill highlighting
var _mode_buttons: Dictionary = {}
var _bot_buttons: Dictionary = {}
var _diff_buttons: Dictionary = {}
var _kills_buttons: Dictionary = {}
var _gfx_buttons: Dictionary = {}
var _pause_gfx_buttons: Dictionary = {}

# Top-level UI layers
var _menu_root: Control = null
var _combat_root: Control = null
var _scoreboard_root: Control = null
var _pause_root: Control = null
var _result_root: Control = null
var _keybind_panel: KeybindPanelScript = null

# Active combat HUD widgets
var _reticle: TacticalReticleLayer = null
var _minimap: MinimapScript = null
var _damage_vignette: ColorRect = null
var _debris_banner: PanelContainer = null
var _debris_banner_label: Label = null
var _skill_banner: PanelContainer = null
var _skill_banner_label: Label = null
var _death_overlay: Control = null
var _death_killer_label: Label = null
var _death_prompt_label: Label = null
var _death_timer_label: Label = null
var _death_cd_bar: ProgressBar = null

var _menu_controls_label: Label = null
var _scoreboard_title_label: Label = null

var _score_label: Label = null
var _mode_badge_label: Label = null
var _timer_label: Label = null
var _fps_label: Label = null
var _killfeed_box: VBoxContainer = null

var _hp_bar: ProgressBar = null
var _hp_trail_bar: ProgressBar = null
var _hp_value_label: Label = null
var _location_label: Label = null
var _camera_badge_label: Label = null
var _sprint_badge: PanelContainer = null
var _sprint_label: Label = null

var _grapple_card: PanelContainer = null
var _grapple_head_label: Label = null
var _grapple_status_label: Label = null
var _grapple_cd_bar: ProgressBar = null
var _skill_card: PanelContainer = null
var _skill_head_label: Label = null
var _skill_status_label: Label = null
var _skill_pips_label: Label = null
var _skill_cd_bar: ProgressBar = null

var _weapon_name_label: Label = null
var _ammo_label: Label = null
var _slot_pills_label: Label = null
var _reload_bar: ProgressBar = null
var _reload_label: Label = null

var _scoreboard_rows_box: VBoxContainer = null
var _sens_slider: HSlider = null
var _sens_val_label: Label = null
var _vol_slider: HSlider = null
var _vol_val_label: Label = null
var _mute_check: CheckButton = null

var _result_title_label: Label = null
var _result_sub_label: Label = null
var _result_stats_label: Label = null
var _result_board_box: VBoxContainer = null

# Runtime HUD state
var _in_match: bool = false
var _is_paused: bool = false
var _current_hp: float = 100.0
var _max_hp: float = 100.0
var _hp_trail: float = 100.0
var _vignette_alpha: float = 0.0
var _debris_banner_timer: float = 0.0
var _is_player_dead: bool = false
var _respawn_timer: float = 0.0
var _death_elapsed: float = 0.0
var _last_killer_name: String = ""
var _last_kill_source: String = ""
var _last_grapple_state: String = "ready"
var _last_grapple_dist: float = 0.0
var _last_grapple_locked: bool = false
var _last_grapple_cd: float = 0.0
var _respawn_can_instant: bool = false
var _is_reloading: bool = false
var _reload_elapsed: float = 0.0
var _reload_duration: float = 1.85
var _active_weapon_id: String = "rifle"
var _active_weapon_name: String = "QBZ-191 突击步枪"
var _mag_ammo: int = 30
var _mag_max: int = 30
var _reserve_ammo: int = 150
var _is_skill_equipped: bool = false
var _skill_charges: int = 2
var _skill_max_charges: int = 2
var _skill_recharge: float = 1.0
var _is_third_person: bool = false
var _is_sprinting: bool = false
var _destroyed_blocks_total: int = 0
var _fps_accum_time: float = 0.0
var _killfeed_items: Array[Dictionary] = []
var _last_leaderboard: Array = []
var _scoreboard_dirty: bool = false


func _get_events() -> Node:
	return get_node_or_null("/root/GameEvents")


func _get_assets() -> Node:
	return get_node_or_null("/root/AssetLibrary")


func _get_config() -> Node:
	return get_node_or_null("/root/GameConfig")


func _get_input_bindings() -> Node:
	return get_node_or_null("/root/InputBindings")


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	var al := _get_assets()
	_cjk_font = al.call("get_cjk_font") as Font if al != null else ThemeDB.fallback_font
	_build_theme()
	_build_all_ui()
	_connect_events()
	_refresh_dynamic_key_labels()
	show_main_menu()


func _exit_tree() -> void:
	_disconnect_events()


func _process(delta: float) -> void:
	# Smooth HP damage trail & vignette decay
	_hp_trail = lerpf(_hp_trail, _current_hp, clampf(delta * 4.5, 0.0, 1.0))
	if _hp_trail_bar != null:
		_hp_trail_bar.value = _hp_trail

	var low_hp_pulse := 0.0
	if _in_match and _current_hp > 0.0 and _current_hp < 32.0:
		low_hp_pulse = (0.16 + 0.08 * sin(Time.get_ticks_msec() * 0.008)) * (1.0 - _current_hp / 32.0)
	_vignette_alpha = maxf(_vignette_alpha - delta * 1.4, 0.0)
	if _damage_vignette != null:
		_damage_vignette.color = Color(0.85, 0.06, 0.06, clampf(maxf(_vignette_alpha, low_hp_pulse), 0.0, 0.55))

	# Debris crush alert banner timer
	if _debris_banner_timer > 0.0:
		_debris_banner_timer = maxf(_debris_banner_timer - delta, 0.0)
		if _debris_banner != null:
			_debris_banner.visible = _debris_banner_timer > 0.0
			var pulse := 0.85 + 0.15 * sin(Time.get_ticks_msec() * 0.022)
			_debris_banner.modulate = Color(1.0, pulse, pulse, clampf(_debris_banner_timer * 2.0, 0.0, 1.0))

	# Reload progress bar animation
	if _is_reloading and _reload_bar != null:
		_reload_elapsed += delta
		_reload_bar.value = clampf(_reload_elapsed / maxf(0.1, _reload_duration), 0.0, 1.0) * 100.0

	# Death Screen Overlay with pulsing instant Space respawn prompt & countdown bar
	if _is_player_dead:
		_death_elapsed += delta
		_respawn_timer = maxf(_respawn_timer - delta, 0.0)
		_refresh_death_overlay()
	elif _death_overlay != null and _death_overlay.visible:
		_death_overlay.visible = false

	# Killfeed fade-out (validate Variant BEFORE casting to Control for Release safety!)
	var ki := _killfeed_items.size() - 1
	while ki >= 0:
		var item: Dictionary = _killfeed_items[ki]
		item["age"] = float(item["age"]) + delta
		var raw_node: Variant = item.get("node")
		var life := 6.0
		if is_instance_valid(raw_node) and raw_node is Control:
			var node := raw_node as Control
			if float(item["age"]) > life - 1.0:
				node.modulate.a = clampf(life - float(item["age"]), 0.0, 1.0)
			if float(item["age"]) >= life:
				node.queue_free()
				_killfeed_items.remove_at(ki)
		else:
			_killfeed_items.remove_at(ki)
		ki -= 1

	# Live FPS update (4 Hz)
	_fps_accum_time += delta
	if _fps_accum_time >= 0.25:
		_fps_accum_time = 0.0
		if _fps_label != null:
			_fps_label.text = "%d FPS" % Engine.get_frames_per_second()

	# Tab Scoreboard visibility while playing (only rebuilds rows while visible — zero idle churn!)
	if _scoreboard_root != null:
		var want_board := _in_match and not _is_paused and not _result_root.visible and Input.is_action_pressed("scoreboard")
		if want_board != _scoreboard_root.visible:
			_scoreboard_root.visible = want_board
			if want_board and _scoreboard_dirty:
				_populate_board_container(_scoreboard_rows_box, _last_leaderboard)
				_scoreboard_dirty = false
		elif want_board and _scoreboard_dirty:
			_populate_board_container(_scoreboard_rows_box, _last_leaderboard)
			_scoreboard_dirty = false


# ---------------------------------------------------------------------------
# Public API for main.gd & Automated QA
# ---------------------------------------------------------------------------
func show_main_menu() -> void:
	_in_match = false
	_is_paused = false
	_is_player_dead = false
	_menu_root.visible = true
	_combat_root.visible = false
	_scoreboard_root.visible = false
	_pause_root.visible = false
	_result_root.visible = false
	if _keybind_panel != null:
		_keybind_panel.close_panel()
	if _death_overlay != null:
		_death_overlay.visible = false
	_refresh_dynamic_key_labels()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func show_combat_hud() -> void:
	_in_match = true
	_is_paused = false
	_is_player_dead = false
	_menu_root.visible = false
	_combat_root.visible = true
	_scoreboard_root.visible = false
	_pause_root.visible = false
	_result_root.visible = false
	if _keybind_panel != null:
		_keybind_panel.close_panel()
	_respawn_timer = 0.0
	if _death_overlay != null:
		_death_overlay.visible = false
	_destroyed_blocks_total = 0
	_refresh_dynamic_key_labels()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func set_paused(paused: bool) -> void:
	if not _in_match:
		return
	_is_paused = paused
	_pause_root.visible = paused
	_scoreboard_root.visible = false
	if not paused and _keybind_panel != null:
		_keybind_panel.close_panel()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if paused else Input.MOUSE_MODE_CAPTURED


func open_keybinds() -> void:
	if _keybind_panel != null:
		_keybind_panel.open_panel()


func is_keybinds_open() -> bool:
	return _keybind_panel != null and _keybind_panel.visible


func is_capturing_keybind() -> bool:
	return _keybind_panel != null and _keybind_panel.is_capturing()


func show_match_result(winner_team: int, summary: Dictionary) -> void:
	_in_match = false
	_is_paused = false
	_menu_root.visible = false
	_combat_root.visible = false
	_scoreboard_root.visible = false
	_pause_root.visible = false
	_result_root.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	var player_won := bool(summary.get("player_won", winner_team == _GameConfig.TEAM_DEFENDERS))
	var mode_str := str(summary.get("mode", _selected_mode)).to_upper()
	if _result_title_label != null:
		_result_title_label.text = "胜利  VICTORY" if player_won else "败北  DEFEAT"
		_result_title_label.add_theme_color_override("font_color", COLOR_CYAN if player_won else COLOR_CRIMSON)

	var score_txt := str(summary.get("score_text", ""))
	if _result_sub_label != null:
		_result_sub_label.text = "中国科学技术大学东区 · %s  %s" % [mode_str, score_txt]

	var pk := int(summary.get("player_kills", 0))
	var pd := int(summary.get("player_deaths", 0))
	var pc := int(summary.get("player_crush_kills", 0))
	var blocks := int(summary.get("blocks_destroyed", _destroyed_blocks_total))
	if _result_stats_label != null:
		_result_stats_label.text = "个人击杀: %d   |   阵亡: %d   |   🧱 碎块砸杀: %d   |   破坏砖块: %d" % [pk, pd, pc, blocks]

	var rows: Array = summary.get("leaderboard", _last_leaderboard)
	_populate_board_container(_result_board_box, rows)


func update_hud_telemetry(data: Dictionary) -> void:
	var p_pos: Vector3 = data.get("player_pos", Vector3.ZERO)
	var p_yaw: float = float(data.get("player_yaw", PI))
	var entities: Array = data.get("minimap_entities", [])
	if _minimap != null:
		_minimap.update_radar(p_pos, p_yaw, entities)
	if _reticle != null:
		_reticle.player_pos = p_pos
		_reticle.player_yaw = p_yaw
		if data.has("skill_range"):
			_reticle.skill_range_m = float(data["skill_range"])
		if data.has("grapple_locked"):
			_reticle.grapple_locked = bool(data["grapple_locked"])
		if data.has("grapple_pulling"):
			_reticle.grapple_pulling = bool(data["grapple_pulling"])
		if data.has("grapple_distance"):
			_reticle.grapple_distance = float(data["grapple_distance"])
		if data.has("move_speed"):
			var spd := float(data["move_speed"])
			_reticle.move_speed = maxf(spd, float(data.get("grapple_pull_speed", 0.0)))
			_reticle.spread_px = maxf(_reticle.spread_px, clampf(spd * 0.9, 0.0, 9.0))
		elif data.has("grapple_pull_speed"):
			_reticle.move_speed = float(data["grapple_pull_speed"])
	if data.has("grapple_cooldown_ratio") and _grapple_cd_bar != null:
		var cd_rem := clampf(float(data["grapple_cooldown_ratio"]), 0.0, 1.0)
		_last_grapple_cd = cd_rem
		_grapple_cd_bar.value = (1.0 - cd_rem) * 100.0

	if data.has("is_dead"):
		var dead_now := bool(data["is_dead"])
		if dead_now:
			if not _is_player_dead:
				_death_elapsed = 0.0
			_is_player_dead = true
			if data.has("respawn_remaining"):
				_respawn_timer = maxf(0.0, float(data["respawn_remaining"]))
			if data.has("respawn_can_instant"):
				_respawn_can_instant = bool(data["respawn_can_instant"])
			else:
				_respawn_can_instant = _death_elapsed >= 0.25
			if data.has("last_killer_name"):
				_last_killer_name = str(data["last_killer_name"])
			if data.has("last_kill_source"):
				_last_kill_source = str(data["last_kill_source"])
			_refresh_death_overlay()
		else:
			_is_player_dead = false
			_respawn_can_instant = false
			_respawn_timer = 0.0
			if _death_overlay != null:
				_death_overlay.visible = false

	if data.has("location_name"):
		set_location_name(str(data["location_name"]))
	elif data.has("player_pos"):
		set_location_name(_resolve_ustc_location(p_pos))

	if data.has("time_remaining"):
		set_match_timer(float(data["time_remaining"]))
	if data.has("blocks_destroyed"):
		_destroyed_blocks_total = int(data["blocks_destroyed"])
	if data.has("scoreboard_rows"):
		update_scoreboard(data["scoreboard_rows"] as Array)


func set_location_name(loc: String) -> void:
	if _location_label != null and loc != "":
		_location_label.text = "📍 " + loc


func set_match_timer(seconds_remaining: float) -> void:
	if _timer_label == null:
		return
	var s := maxi(0, int(ceil(seconds_remaining)))
	_timer_label.text = "%02d:%02d" % [s / 60, s % 60]


func set_grapple_lock(locked: bool, distance: float, state: String = "ready") -> void:
	var s := state.to_lower()
	if _reticle != null:
		_reticle.grapple_locked = locked
		_reticle.grapple_pulling = s in ["pulling", "active", "swinging"]
		_reticle.grapple_distance = distance
	_update_grapple_card(s, distance, locked, _last_grapple_cd)


func set_skill_rangefinder(distance: float) -> void:
	if _reticle != null:
		_reticle.skill_range_m = distance


func add_crosshair_spread(amount_px: float) -> void:
	if _reticle != null:
		_reticle.spread_px = minf(_reticle.spread_px + amount_px, 26.0)


func set_destroyed_blocks_count(count: int) -> void:
	_destroyed_blocks_total = count


func update_scoreboard(rows: Array) -> void:
	_last_leaderboard = rows
	if _scoreboard_root != null and _scoreboard_root.visible:
		_populate_board_container(_scoreboard_rows_box, rows)
		_scoreboard_dirty = false
	else:
		_scoreboard_dirty = true


func get_selected_settings() -> Dictionary:
	var cfg := _get_config()
	var sens := _GameConfig.MOUSE_SENSITIVITY_DEFAULT
	if cfg != null:
		var ms: Dictionary = cfg.get("match_settings")
		sens = float(ms.get("mouse_sensitivity", _GameConfig.MOUSE_SENSITIVITY_DEFAULT))
	return {
		"mode": _selected_mode,
		"bot_count": _selected_bots,
		"difficulty": _selected_difficulty,
		"target_score": _selected_target_kills,
		"target_kills": _selected_target_kills,
		"graphics_preset": _selected_graphics,
		"mouse_sensitivity": sens,
	}


func get_minimap() -> MinimapScript:
	return _minimap


func get_hud_state() -> Dictionary:
	return {
		"in_match": _in_match,
		"is_paused": _is_paused,
		"is_dead": _is_player_dead,
		"keybinds_open": is_keybinds_open(),
		"menu_visible": _menu_root.visible if _menu_root != null else false,
		"combat_visible": _combat_root.visible if _combat_root != null else false,
		"skill_equipped": _is_skill_equipped,
		"skill_charges": _skill_charges,
		"is_third_person": _is_third_person,
		"is_sprinting": _is_sprinting,
		"hp": _current_hp,
		"weapon_id": _active_weapon_id,
		"graphics_preset": _selected_graphics,
	}


func push_killfeed(killer_name: String, victim_name: String, weapon_label: String, is_headshot: bool = false, is_crush: bool = false) -> void:
	if _killfeed_box == null:
		return
	var panel := PanelContainer.new()
	var sb := _make_glass_style(Color(0.05, 0.08, 0.12, 0.80), COLOR_AMBER if is_crush else COLOR_BORDER_SUBTLE, 5, 1)
	sb.content_margin_left = 10.0
	sb.content_margin_right = 10.0
	sb.content_margin_top = 4.0
	sb.content_margin_bottom = 4.0
	panel.add_theme_stylebox_override("panel", sb)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 6)
	panel.add_child(hbox)

	var k_lbl := Label.new()
	k_lbl.text = killer_name
	k_lbl.add_theme_font_size_override("font_size", 13)
	k_lbl.add_theme_color_override("font_color", COLOR_CYAN if killer_name.contains("科大") else Color(0.95, 0.82, 0.56))
	hbox.add_child(k_lbl)

	var w_lbl := Label.new()
	var tag := _format_weapon_tag(weapon_label, is_crush)
	if is_headshot:
		tag += " ⌖爆头"
	w_lbl.text = "[%s]" % tag
	w_lbl.add_theme_font_size_override("font_size", 12)
	w_lbl.add_theme_color_override("font_color", COLOR_AMBER if (is_crush or tag.contains("爆破")) else COLOR_TEXT_DIM)
	hbox.add_child(w_lbl)

	var v_lbl := Label.new()
	v_lbl.text = victim_name
	v_lbl.add_theme_font_size_override("font_size", 13)
	v_lbl.add_theme_color_override("font_color", COLOR_CRIMSON)
	hbox.add_child(v_lbl)

	_killfeed_box.add_child(panel)
	_killfeed_items.append({"node": panel, "age": 0.0})
	while _killfeed_items.size() > 5:
		var old: Dictionary = _killfeed_items.pop_front()
		var raw_n: Variant = old.get("node")
		if is_instance_valid(raw_n) and raw_n is Node:
			(raw_n as Node).queue_free()


func show_debris_crush_banner(custom_text: String = "⚠ 建筑碎块撞击! DEBRIS CRUSH") -> void:
	if _debris_banner_label != null:
		_debris_banner_label.text = custom_text
	_debris_banner_timer = 2.6
	if _debris_banner != null:
		_debris_banner.visible = true


# ---------------------------------------------------------------------------
# Event Subscriptions (Matching scripts/core/game_events.gd 100%)
# ---------------------------------------------------------------------------
func _connect_events() -> void:
	var ev := _get_events()
	if ev == null:
		return
	var pairs := [
		["match_started", _on_match_started],
		["match_paused", _on_match_paused],
		["match_ended", _on_match_ended],
		["score_updated", _on_score_updated],
		["player_health_changed", _on_player_health_changed],
		["player_died", _on_player_died],
		["player_respawned", _on_player_respawned],
		["weapon_changed", _on_weapon_changed],
		["ammo_changed", _on_ammo_changed],
		["ads_changed", _on_ads_changed],
		["camera_mode_changed", _on_camera_mode_changed],
		["sprint_state_changed", _on_sprint_state_changed],
		["hit_marker_triggered", _on_hit_marker_triggered],
		["damage_indicator_triggered", _on_damage_indicator_triggered],
		["grapple_state_changed", _on_grapple_state_changed],
		["skill_equip_toggled", _on_skill_equip_toggled],
		["skill_charges_changed", _on_skill_charges_changed],
		["weapon_fired", _on_weapon_fired_spread],
		["killfeed_entry", _on_killfeed_entry],
		["actor_killed", _on_actor_killed],
		["debris_crush_impact", _on_debris_crush_impact],
		["blocks_destroyed", _on_blocks_destroyed],
		["keybindings_changed", _on_keybindings_changed],
	]
	for pair: Array in pairs:
		var sig_name: String = pair[0]
		var cb: Callable = pair[1]
		if ev.has_signal(sig_name) and not ev.is_connected(sig_name, cb):
			ev.connect(sig_name, cb)


func _disconnect_events() -> void:
	var ev := _get_events()
	if ev == null:
		return
	var pairs := [
		["match_started", _on_match_started],
		["match_paused", _on_match_paused],
		["match_ended", _on_match_ended],
		["score_updated", _on_score_updated],
		["player_health_changed", _on_player_health_changed],
		["player_died", _on_player_died],
		["player_respawned", _on_player_respawned],
		["weapon_changed", _on_weapon_changed],
		["ammo_changed", _on_ammo_changed],
		["ads_changed", _on_ads_changed],
		["camera_mode_changed", _on_camera_mode_changed],
		["sprint_state_changed", _on_sprint_state_changed],
		["hit_marker_triggered", _on_hit_marker_triggered],
		["damage_indicator_triggered", _on_damage_indicator_triggered],
		["grapple_state_changed", _on_grapple_state_changed],
		["skill_equip_toggled", _on_skill_equip_toggled],
		["skill_charges_changed", _on_skill_charges_changed],
		["weapon_fired", _on_weapon_fired_spread],
		["killfeed_entry", _on_killfeed_entry],
		["actor_killed", _on_actor_killed],
		["debris_crush_impact", _on_debris_crush_impact],
		["blocks_destroyed", _on_blocks_destroyed],
		["keybindings_changed", _on_keybindings_changed],
	]
	for pair: Array in pairs:
		var sig_name: String = pair[0]
		var cb: Callable = pair[1]
		if ev.has_signal(sig_name) and ev.is_connected(sig_name, cb):
			ev.disconnect(sig_name, cb)


func _on_match_started(settings: Dictionary) -> void:
	_selected_mode = str(settings.get("mode", _selected_mode))
	_selected_target_kills = int(settings.get("target_score", settings.get("target_kills", _selected_target_kills)))
	if _mode_badge_label != null:
		_mode_badge_label.text = "小队攻防 TDM" if _selected_mode == "tdm" else "单人混战 FFA"
	if _score_label != null:
		_score_label.text = "蓝 0 : 0 红  / %d" % _selected_target_kills if _selected_mode == "tdm" else "击杀 0 / %d" % _selected_target_kills
	show_combat_hud()


func _on_match_paused(paused: bool) -> void:
	set_paused(paused)


func _on_match_ended(winner_team: int, summary: Dictionary) -> void:
	show_match_result(winner_team, summary)


func _on_score_updated(team_scores: Dictionary, leaderboard: Array) -> void:
	if _score_label != null:
		if _selected_mode == "tdm":
			var b := int(team_scores.get(_GameConfig.TEAM_DEFENDERS, team_scores.get("blue", 0)))
			var r := int(team_scores.get(_GameConfig.TEAM_RAIDERS, team_scores.get("red", 0)))
			_score_label.text = "蓝 %d : %d 红  / %d" % [b, r, _selected_target_kills]
		else:
			var p_kills := int(team_scores.get("player", team_scores.get(_GameConfig.TEAM_DEFENDERS, 0)))
			_score_label.text = "击杀 %d / %d" % [p_kills, _selected_target_kills]
	update_scoreboard(leaderboard)


func _on_player_health_changed(current_hp: float, max_hp: float) -> void:
	if current_hp < _current_hp - 0.5:
		_vignette_alpha = minf(_vignette_alpha + clampf((_current_hp - current_hp) / 60.0, 0.16, 0.48), 0.55)
	_current_hp = clampf(current_hp, 0.0, maxf(1.0, max_hp))
	_max_hp = maxf(1.0, max_hp)
	if _hp_bar != null:
		_hp_bar.max_value = _max_hp
		_hp_bar.value = _current_hp
		var ratio := _current_hp / _max_hp
		var fill_col := COLOR_GREEN if ratio > 0.55 else (COLOR_AMBER if ratio > 0.28 else COLOR_CRIMSON)
		var fill_sb := _hp_bar.get_theme_stylebox("fill") as StyleBoxFlat
		if fill_sb != null:
			fill_sb.bg_color = fill_col
	if _hp_trail_bar != null:
		_hp_trail_bar.max_value = _max_hp
	if _hp_value_label != null:
		_hp_value_label.text = "%d" % int(ceil(_current_hp))


func _on_player_died(killer_name: String, weapon_id: String) -> void:
	_is_player_dead = true
	_death_elapsed = 0.0
	_respawn_timer = _GameConfig.RESPAWN_DELAY
	_last_killer_name = killer_name
	_last_kill_source = weapon_id
	_refresh_death_overlay()


func _on_player_respawned(_player: Variant) -> void:
	_is_player_dead = false
	_respawn_timer = 0.0
	_death_elapsed = 0.0
	if _death_overlay != null:
		_death_overlay.visible = false
	_hp_trail = _max_hp


func _on_keybindings_changed() -> void:
	_refresh_dynamic_key_labels()


func _on_weapon_changed(weapon_id: String, weapon_name: String, _slot: int) -> void:
	_active_weapon_id = weapon_id
	_active_weapon_name = weapon_name
	var w_cfg: Dictionary = _GameConfig.WEAPONS.get(weapon_id, _GameConfig.WEAPONS["rifle"])
	_reload_duration = float(w_cfg.get("reload_time", 1.85))
	_refresh_weapon_card()


func _on_ammo_changed(mag: int, mag_max: int, reserve: int, is_reloading: bool) -> void:
	_mag_ammo = mag
	_mag_max = mag_max
	_reserve_ammo = reserve
	if is_reloading and not _is_reloading:
		_reload_elapsed = 0.0
	_is_reloading = is_reloading
	if _reload_bar != null:
		_reload_bar.visible = is_reloading
	if _reload_label != null:
		_reload_label.visible = is_reloading
	_refresh_weapon_card()


func _on_ads_changed(is_ads: bool, _target_fov: float) -> void:
	if _reticle != null:
		_reticle.is_ads = is_ads


func _on_camera_mode_changed(is_third_person: bool) -> void:
	_is_third_person = is_third_person
	if _camera_badge_label != null:
		var k_cam := _key_label("camera_toggle", "V")
		_camera_badge_label.text = ("第三人称 [%s]" if is_third_person else "第一人称 [%s]") % k_cam


func _on_sprint_state_changed(is_sprinting: bool) -> void:
	_is_sprinting = is_sprinting
	if _sprint_badge != null:
		_sprint_badge.visible = is_sprinting


func _on_hit_marker_triggered(is_headshot: bool, is_kill: bool, _damage: float) -> void:
	if _reticle == null:
		return
	_reticle.hitmarker_timer = 0.24 if is_kill else 0.16
	_reticle.hitmarker_scale = 1.32 if is_kill else (1.18 if is_headshot else 1.0)
	if is_kill:
		_reticle.hitmarker_color = COLOR_CRIMSON
		_reticle.hitmarker_label = "击杀!" if not is_headshot else "爆头击杀!"
	elif is_headshot:
		_reticle.hitmarker_color = COLOR_AMBER
		_reticle.hitmarker_label = "爆头"
	else:
		_reticle.hitmarker_color = Color.WHITE
		_reticle.hitmarker_label = ""


func _on_damage_indicator_triggered(source_world_pos: Vector3, amount: float) -> void:
	_vignette_alpha = minf(_vignette_alpha + clampf(amount / 55.0, 0.14, 0.45), 0.55)
	if _reticle != null:
		_reticle.damage_arcs.append({
			"pos": source_world_pos,
			"timer": 0.95,
			"duration": 0.95,
		})
		while _reticle.damage_arcs.size() > 6:
			_reticle.damage_arcs.pop_front()


func _on_grapple_state_changed(state: String, anchor_pos: Vector3, cooldown_ratio: float) -> void:
	var s := state.to_lower()
	var dist := 0.0
	if _reticle != null and anchor_pos != Vector3.ZERO:
		dist = _reticle.player_pos.distance_to(anchor_pos)
		_reticle.grapple_locked = s in ["locked", "target"]
		_reticle.grapple_pulling = s in ["pulling", "active", "swinging"]
		_reticle.grapple_distance = dist
	_update_grapple_card(s, dist, s in ["locked", "target"], cooldown_ratio)


func _on_skill_equip_toggled(is_equipped: bool) -> void:
	_is_skill_equipped = is_equipped
	if _reticle != null:
		_reticle.is_skill_mode = is_equipped
		_reticle.skill_charges = _skill_charges
	if _skill_banner != null:
		_skill_banner.visible = is_equipped
	_refresh_skill_card()
	_refresh_weapon_card()


func _on_skill_charges_changed(charges: int, max_charges: int, recharge_ratio: float) -> void:
	_skill_charges = charges
	_skill_max_charges = maxi(1, max_charges)
	_skill_recharge = clampf(recharge_ratio, 0.0, 1.0)
	if _reticle != null:
		_reticle.skill_charges = charges
	_refresh_skill_card()
	_refresh_weapon_card()


func _on_weapon_fired_spread(shooter: Variant, weapon_id: String, _m: Vector3, _h: Vector3, _n: Vector3, _s: String) -> void:
	if is_instance_valid(shooter) and shooter is Node and (shooter as Node).is_in_group("player"):
		add_crosshair_spread(11.0 if weapon_id == "shotgun" else 4.2)


func _on_killfeed_entry(killer_name: String, victim_name: String, weapon_label: String, is_headshot: bool, is_crush: bool) -> void:
	push_killfeed(killer_name, victim_name, weapon_label, is_headshot, is_crush)


func _on_actor_killed(
	victim_name: String,
	_victim_team: int,
	killer_name: String,
	_killer_team: int,
	weapon_id: String,
	is_headshot: bool,
	is_debris_crush: bool
) -> void:
	if is_debris_crush and killer_name.contains("科大"):
		show_debris_crush_banner("🧱 建筑碎块砸杀! DEBRIS CRUSH KILL (+%s)" % victim_name)
		if _reticle != null:
			_reticle.hitmarker_timer = 0.32
			_reticle.hitmarker_color = COLOR_AMBER
			_reticle.hitmarker_scale = 1.4
			_reticle.hitmarker_label = "🧱 碎块砸杀!"
	# Only auto-push killfeed if weapon_id isn't empty (in case main doesn't emit separate killfeed_entry)
	if _killfeed_items.is_empty():
		push_killfeed(killer_name, victim_name, weapon_id, is_headshot, is_debris_crush)


func _on_debris_crush_impact(victim: Variant, _debris: Variant, damage: float, _impact_pos: Vector3, attacker: Variant) -> void:
	if is_instance_valid(victim) and victim is Node and (victim as Node).is_in_group("player"):
		show_debris_crush_banner("⚠ 建筑碎块撞击! DEBRIS CRUSH (-%d HP)" % int(round(damage)))
		_vignette_alpha = 0.52
	elif is_instance_valid(attacker) and attacker is Node and (attacker as Node).is_in_group("player"):
		show_debris_crush_banner("🧱 建筑碎块砸中敌方! DEBRIS CRUSH (+%d)" % int(round(damage)))
		if _reticle != null:
			_reticle.hitmarker_timer = 0.25
			_reticle.hitmarker_color = COLOR_AMBER
			_reticle.hitmarker_scale = 1.28
			_reticle.hitmarker_label = "🧱 碎块重击"


func _on_blocks_destroyed(_bid: String, count: int, _center: Vector3, _mat: String) -> void:
	_destroyed_blocks_total += count


# ---------------------------------------------------------------------------
# UI Construction
# ---------------------------------------------------------------------------
func _build_theme() -> void:
	_theme = Theme.new()
	if _cjk_font != null:
		_theme.default_font = _cjk_font
	_theme.default_font_size = 15


func _build_all_ui() -> void:
	_root = Control.new()
	_root.name = "HUDRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = _theme
	add_child(_root)

	_build_combat_hud()
	_build_main_menu()
	_build_scoreboard_overlay()
	_build_pause_overlay()
	_build_result_overlay()

	_keybind_panel = KeybindPanelScript.new()
	_keybind_panel.name = "KeybindPanel"
	_keybind_panel.bindings_updated.connect(_refresh_dynamic_key_labels)
	_root.add_child(_keybind_panel)


func _build_main_menu() -> void:
	_menu_root = Control.new()
	_menu_root.name = "MainMenuOverlay"
	_menu_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu_root.mouse_filter = Control.MOUSE_FILTER_PASS
	_root.add_child(_menu_root)

	# Left dark frosted glass tactical panel (leaves center-right open for USTC 3D Campus panorama!)
	var left_panel := PanelContainer.new()
	left_panel.anchor_left = 0.03
	left_panel.anchor_right = 0.44
	left_panel.anchor_top = 0.05
	left_panel.anchor_bottom = 0.87
	var sb := _make_glass_style(Color(0.035, 0.062, 0.105, 0.82), Color(0.24, 0.68, 0.94, 0.48), 12, 1)
	sb.content_margin_left = 26.0
	sb.content_margin_right = 26.0
	sb.content_margin_top = 22.0
	sb.content_margin_bottom = 20.0
	left_panel.add_theme_stylebox_override("panel", sb)
	_menu_root.add_child(left_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	left_panel.add_child(vbox)

	var tag := Label.new()
	tag.text = "USTC EAST CAMPUS · GODOT 4.8 FORWARD+ NATIVE 3D"
	tag.add_theme_font_size_override("font_size", 11)
	tag.add_theme_color_override("font_color", COLOR_CYAN)
	vbox.add_child(tag)

	var title := Label.new()
	title.text = "USTC 校园战境"
	title.add_theme_font_size_override("font_size", 38)
	title.add_theme_color_override("font_color", COLOR_TEXT)
	vbox.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "中国科学技术大学东区 · 原生 3D 物理破坏战术对战"
	subtitle.add_theme_font_size_override("font_size", 14)
	subtitle.add_theme_color_override("font_color", COLOR_TEXT_DIM)
	vbox.add_child(subtitle)

	var sep := HSeparator.new()
	vbox.add_child(sep)

	# Interactive selectors
	_add_selector_row(vbox, "对战模式", [
		{"key": "ffa", "label": "单人混战 FFA"},
		{"key": "tdm", "label": "小队攻防 TDM"},
	], _mode_buttons, func(k: String) -> void:
		_selected_mode = k
		_refresh_pill_group(_mode_buttons, k)
	)
	_add_selector_row(vbox, "AI 数量", [
		{"key": "3", "label": "3 Bots"},
		{"key": "5", "label": "5 Bots"},
		{"key": "7", "label": "7 Bots"},
	], _bot_buttons, func(k: String) -> void:
		_selected_bots = int(k)
		_refresh_pill_group(_bot_buttons, k)
	)
	_add_selector_row(vbox, "战术难度", [
		{"key": "easy", "label": "普通"},
		{"key": "normal", "label": "战术"},
		{"key": "hard", "label": "精英"},
	], _diff_buttons, func(k: String) -> void:
		_selected_difficulty = k
		_refresh_pill_group(_diff_buttons, k)
	)
	_add_selector_row(vbox, "目标击杀", [
		{"key": "15", "label": "15 击杀"},
		{"key": "25", "label": "25 击杀"},
	], _kills_buttons, func(k: String) -> void:
		_selected_target_kills = int(k)
		_refresh_pill_group(_kills_buttons, k)
	)
	_add_selector_row(vbox, "画质预设", [
		{"key": "ultra", "label": "极致 Forward+"},
		{"key": "high", "label": "高画质"},
		{"key": "performance", "label": "流畅"},
	], _gfx_buttons, func(k: String) -> void:
		_set_graphics_selection(k)
	)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(spacer)

	# Deploy, Keybinds & Quit primary actions
	var action_row := HBoxContainer.new()
	action_row.add_theme_constant_override("separation", 10)
	vbox.add_child(action_row)

	var deploy_btn := _make_action_button("开始战斗  DEPLOY", COLOR_USTC_BLUE, COLOR_CYAN, 46.0)
	deploy_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	deploy_btn.pressed.connect(_on_deploy_pressed)
	action_row.add_child(deploy_btn)

	var keybind_menu_btn := _make_action_button("按键设置", Color(0.08, 0.16, 0.24, 0.92), COLOR_CYAN, 46.0)
	keybind_menu_btn.custom_minimum_size.x = 104.0
	keybind_menu_btn.pressed.connect(open_keybinds)
	action_row.add_child(keybind_menu_btn)

	var quit_btn := _make_action_button("退出", Color(0.24, 0.08, 0.10, 0.90), COLOR_CRIMSON, 46.0)
	quit_btn.custom_minimum_size.x = 84.0
	quit_btn.pressed.connect(_on_quit_pressed)
	action_row.add_child(quit_btn)

	# Crisp Bottom Controls Bar showing the dynamic user bindings
	var controls_bar := PanelContainer.new()
	controls_bar.anchor_left = 0.03
	controls_bar.anchor_right = 0.97
	controls_bar.anchor_top = 0.90
	controls_bar.anchor_bottom = 0.97
	var cb_sb := _make_glass_style(Color(0.03, 0.06, 0.10, 0.84), Color(0.24, 0.64, 0.88, 0.40), 8, 1)
	cb_sb.content_margin_left = 16.0
	cb_sb.content_margin_right = 16.0
	cb_sb.content_margin_top = 6.0
	cb_sb.content_margin_bottom = 6.0
	controls_bar.add_theme_stylebox_override("panel", cb_sb)
	_menu_root.add_child(controls_bar)

	_menu_controls_label = Label.new()
	_menu_controls_label.text = "WASD 移动 · Shift 疾跑 · Space 跳跃/抓钩跃顶 · E 抓钩飞楼 · Q 切换技能状态(左键直线发射/右键瞄准) · 1/2 切枪 · R 换弹 · V 切换1P/3P · Tab 战绩"
	_menu_controls_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_menu_controls_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_menu_controls_label.add_theme_font_size_override("font_size", 13)
	_menu_controls_label.add_theme_color_override("font_color", Color(0.86, 0.94, 1.0, 0.96))
	controls_bar.add_child(_menu_controls_label)

	# Initialize active pill states
	_refresh_pill_group(_mode_buttons, _selected_mode)
	_refresh_pill_group(_bot_buttons, str(_selected_bots))
	_refresh_pill_group(_diff_buttons, _selected_difficulty)
	_refresh_pill_group(_kills_buttons, str(_selected_target_kills))
	_refresh_pill_group(_gfx_buttons, _selected_graphics)


func _build_combat_hud() -> void:
	_combat_root = Control.new()
	_combat_root.name = "CombatHUD"
	_combat_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_combat_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_combat_root)

	# Fullscreen low-HP / damage vignette
	_damage_vignette = ColorRect.new()
	_damage_vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_damage_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_damage_vignette.color = Color(0.85, 0.06, 0.06, 0.0)
	_combat_root.add_child(_damage_vignette)

	# Center Tactical Reticle Layer
	_reticle = TacticalReticleLayer.new()
	_reticle.name = "TacticalReticleLayer"
	_reticle.cjk_font = _cjk_font
	_reticle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_root.add_child(_reticle)

	# --- TOP-LEFT: Circular USTC Campus Minimap ---
	var map_box := VBoxContainer.new()
	map_box.anchor_left = 0.015
	map_box.anchor_top = 0.02
	map_box.add_theme_constant_override("separation", 4)
	map_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_root.add_child(map_box)

	_minimap = MinimapScript.new()
	_minimap.name = "CampusMinimap"
	map_box.add_child(_minimap)

	var map_caption_pill := PanelContainer.new()
	map_caption_pill.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	map_caption_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cap_sb := _make_glass_style(Color(0.03, 0.06, 0.10, 0.82), Color(0.24, 0.62, 0.84, 0.48), 6, 1)
	cap_sb.content_margin_left = 10.0
	cap_sb.content_margin_right = 10.0
	cap_sb.content_margin_top = 2.0
	cap_sb.content_margin_bottom = 3.0
	map_caption_pill.add_theme_stylebox_override("panel", cap_sb)
	map_box.add_child(map_caption_pill)

	var map_caption := Label.new()
	map_caption.text = "中科大东区 · 战术雷达"
	map_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	map_caption.add_theme_font_size_override("font_size", 11)
	map_caption.add_theme_color_override("font_color", Color(0.88, 0.95, 1.0, 0.96))
	map_caption.add_theme_color_override("font_outline_color", Color(0.01, 0.02, 0.04, 0.90))
	map_caption.add_theme_constant_override("outline_size", 2)
	map_caption_pill.add_child(map_caption)

	# --- TOP-CENTER: Debris Crush Alert Banner & Active Skill-State Banner ---
	var top_center := VBoxContainer.new()
	top_center.anchor_left = 0.25
	top_center.anchor_right = 0.75
	top_center.anchor_top = 0.025
	top_center.add_theme_constant_override("separation", 8)
	top_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_root.add_child(top_center)

	_debris_banner = PanelContainer.new()
	_debris_banner.visible = false
	_debris_banner.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var db_sb := _make_glass_style(Color(0.42, 0.08, 0.04, 0.90), COLOR_AMBER, 8, 2)
	db_sb.content_margin_left = 20.0
	db_sb.content_margin_right = 20.0
	db_sb.content_margin_top = 7.0
	db_sb.content_margin_bottom = 7.0
	_debris_banner.add_theme_stylebox_override("panel", db_sb)
	top_center.add_child(_debris_banner)

	_debris_banner_label = Label.new()
	_debris_banner_label.text = "⚠ 建筑碎块撞击! DEBRIS CRUSH"
	_debris_banner_label.add_theme_font_size_override("font_size", 18)
	_debris_banner_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.56))
	_debris_banner.add_child(_debris_banner_label)

	_skill_banner = PanelContainer.new()
	_skill_banner.visible = false
	_skill_banner.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var sk_sb := _make_glass_style(Color(0.14, 0.09, 0.03, 0.88), COLOR_AMBER, 8, 2)
	sk_sb.content_margin_left = 18.0
	sk_sb.content_margin_right = 18.0
	sk_sb.content_margin_top = 6.0
	sk_sb.content_margin_bottom = 6.0
	_skill_banner.add_theme_stylebox_override("panel", sk_sb)
	top_center.add_child(_skill_banner)

	_skill_banner_label = Label.new()
	_skill_banner_label.text = "[技能状态] 直线爆破发射器 · 左键发射 · 右键瞄准 · Q切回武器"
	_skill_banner_label.add_theme_font_size_override("font_size", 14)
	_skill_banner_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.36))
	_skill_banner.add_child(_skill_banner_label)

	# --- TOP-RIGHT: Match Score, Timer, Live FPS & Kill Feed ---
	var tr_box := VBoxContainer.new()
	tr_box.anchor_left = 0.68
	tr_box.anchor_right = 0.985
	tr_box.anchor_top = 0.02
	tr_box.add_theme_constant_override("separation", 8)
	tr_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_root.add_child(tr_box)

	var score_panel := PanelContainer.new()
	score_panel.size_flags_horizontal = Control.SIZE_SHRINK_END
	var sp_sb := _make_glass_style(COLOR_BG_GLASS, COLOR_BORDER_SUBTLE, 8, 1)
	sp_sb.content_margin_left = 14.0
	sp_sb.content_margin_right = 14.0
	sp_sb.content_margin_top = 8.0
	sp_sb.content_margin_bottom = 8.0
	score_panel.add_theme_stylebox_override("panel", sp_sb)
	tr_box.add_child(score_panel)

	var score_row := HBoxContainer.new()
	score_row.add_theme_constant_override("separation", 14)
	score_panel.add_child(score_row)

	_mode_badge_label = Label.new()
	_mode_badge_label.text = "小队攻防 TDM"
	_mode_badge_label.add_theme_font_size_override("font_size", 12)
	_mode_badge_label.add_theme_color_override("font_color", COLOR_CYAN)
	score_row.add_child(_mode_badge_label)

	_score_label = Label.new()
	_score_label.text = "蓝 0 : 0 红  / 25"
	_score_label.add_theme_font_size_override("font_size", 16)
	_score_label.add_theme_color_override("font_color", COLOR_TEXT)
	score_row.add_child(_score_label)

	_timer_label = Label.new()
	_timer_label.text = "08:00"
	_timer_label.add_theme_font_size_override("font_size", 15)
	_timer_label.add_theme_color_override("font_color", COLOR_AMBER)
	score_row.add_child(_timer_label)

	_fps_label = Label.new()
	_fps_label.text = "60 FPS"
	_fps_label.add_theme_font_size_override("font_size", 12)
	_fps_label.add_theme_color_override("font_color", COLOR_GREEN)
	score_row.add_child(_fps_label)

	_killfeed_box = VBoxContainer.new()
	_killfeed_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	_killfeed_box.size_flags_horizontal = Control.SIZE_SHRINK_END
	_killfeed_box.add_theme_constant_override("separation", 5)
	_killfeed_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr_box.add_child(_killfeed_box)

	# --- BOTTOM-LEFT: Animated HP Bar, Current USTC Location, Camera & Sprint Badge ---
	var bl_panel := PanelContainer.new()
	bl_panel.anchor_left = 0.015
	bl_panel.anchor_right = 0.27
	bl_panel.anchor_top = 0.815
	bl_panel.anchor_bottom = 0.975
	var bl_sb := _make_glass_style(COLOR_BG_GLASS, COLOR_BORDER_SUBTLE, 10, 1)
	bl_sb.content_margin_left = 14.0
	bl_sb.content_margin_right = 14.0
	bl_sb.content_margin_top = 10.0
	bl_sb.content_margin_bottom = 10.0
	bl_panel.add_theme_stylebox_override("panel", bl_sb)
	_combat_root.add_child(bl_panel)

	var bl_box := VBoxContainer.new()
	bl_box.add_theme_constant_override("separation", 6)
	bl_panel.add_child(bl_box)

	var loc_row := HBoxContainer.new()
	loc_row.add_theme_constant_override("separation", 8)
	bl_box.add_child(loc_row)

	_location_label = Label.new()
	_location_label.text = "📍 第一教学楼前庭"
	_location_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_location_label.add_theme_font_size_override("font_size", 13)
	_location_label.add_theme_color_override("font_color", COLOR_CYAN)
	loc_row.add_child(_location_label)

	_camera_badge_label = Label.new()
	_camera_badge_label.text = "第一人称 [V]"
	_camera_badge_label.add_theme_font_size_override("font_size", 11)
	_camera_badge_label.add_theme_color_override("font_color", COLOR_TEXT_DIM)
	loc_row.add_child(_camera_badge_label)

	var hp_row := HBoxContainer.new()
	hp_row.add_theme_constant_override("separation", 10)
	bl_box.add_child(hp_row)

	_hp_value_label = Label.new()
	_hp_value_label.text = "100"
	_hp_value_label.custom_minimum_size.x = 54.0
	_hp_value_label.add_theme_font_size_override("font_size", 30)
	_hp_value_label.add_theme_color_override("font_color", COLOR_TEXT)
	hp_row.add_child(_hp_value_label)

	var hp_stack := Control.new()
	hp_stack.custom_minimum_size = Vector2(140.0, 16.0)
	hp_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hp_stack.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hp_row.add_child(hp_stack)

	_hp_trail_bar = ProgressBar.new()
	_hp_trail_bar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hp_trail_bar.show_percentage = false
	_hp_trail_bar.max_value = 100.0
	_hp_trail_bar.value = 100.0
	_hp_trail_bar.add_theme_stylebox_override("background", _make_flat_bar(Color(0.08, 0.12, 0.16, 0.90), 4))
	_hp_trail_bar.add_theme_stylebox_override("fill", _make_flat_bar(Color(1.0, 1.0, 1.0, 0.55), 4))
	hp_stack.add_child(_hp_trail_bar)

	_hp_bar = ProgressBar.new()
	_hp_bar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hp_bar.show_percentage = false
	_hp_bar.max_value = 100.0
	_hp_bar.value = 100.0
	_hp_bar.add_theme_stylebox_override("background", _make_flat_bar(Color(0.0, 0.0, 0.0, 0.0), 4))
	_hp_bar.add_theme_stylebox_override("fill", _make_flat_bar(COLOR_GREEN, 4))
	hp_stack.add_child(_hp_bar)

	# Sprint badge pill right above HP bar
	_sprint_badge = PanelContainer.new()
	_sprint_badge.visible = false
	_sprint_badge.anchor_left = 0.015
	_sprint_badge.anchor_top = 0.76
	var spr_sb := _make_glass_style(Color(0.04, 0.24, 0.36, 0.88), COLOR_CYAN, 6, 1)
	spr_sb.content_margin_left = 10.0
	spr_sb.content_margin_right = 10.0
	spr_sb.content_margin_top = 3.0
	spr_sb.content_margin_bottom = 3.0
	_sprint_badge.add_theme_stylebox_override("panel", spr_sb)
	_combat_root.add_child(_sprint_badge)

	_sprint_label = Label.new()
	_sprint_label.text = "⚡ [Shift] 疾跑 SPRINT"
	_sprint_label.add_theme_font_size_override("font_size", 12)
	_sprint_label.add_theme_color_override("font_color", COLOR_CYAN)
	_sprint_badge.add_child(_sprint_label)

	# --- BOTTOM-CENTER: [E] Grapple Card + [Q] Straight-Line Demolition Skill Card ---
	var bc_row := HBoxContainer.new()
	bc_row.anchor_left = 0.33
	bc_row.anchor_right = 0.67
	bc_row.anchor_top = 0.845
	bc_row.anchor_bottom = 0.975
	bc_row.alignment = BoxContainer.ALIGNMENT_CENTER
	bc_row.add_theme_constant_override("separation", 12)
	bc_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_root.add_child(bc_row)

	# [E] Grapple Card
	_grapple_card = PanelContainer.new()
	_grapple_card.custom_minimum_size = Vector2(168.0, 82.0)
	var gc_sb := _make_glass_style(COLOR_BG_GLASS, COLOR_BORDER_SUBTLE, 9, 1)
	gc_sb.content_margin_left = 12.0
	gc_sb.content_margin_right = 12.0
	gc_sb.content_margin_top = 8.0
	gc_sb.content_margin_bottom = 8.0
	_grapple_card.add_theme_stylebox_override("panel", gc_sb)
	bc_row.add_child(_grapple_card)

	var gc_v := VBoxContainer.new()
	gc_v.add_theme_constant_override("separation", 4)
	_grapple_card.add_child(gc_v)

	_grapple_head_label = Label.new()
	_grapple_head_label.text = "[E] 抓钩飞楼"
	_grapple_head_label.add_theme_font_size_override("font_size", 13)
	_grapple_head_label.add_theme_color_override("font_color", COLOR_CYAN)
	gc_v.add_child(_grapple_head_label)

	_grapple_status_label = Label.new()
	_grapple_status_label.text = "就绪 · 46m"
	_grapple_status_label.add_theme_font_size_override("font_size", 12)
	_grapple_status_label.add_theme_color_override("font_color", COLOR_TEXT_DIM)
	gc_v.add_child(_grapple_status_label)

	_grapple_cd_bar = ProgressBar.new()
	_grapple_cd_bar.custom_minimum_size.y = 6.0
	_grapple_cd_bar.show_percentage = false
	_grapple_cd_bar.max_value = 100.0
	_grapple_cd_bar.value = 100.0
	_grapple_cd_bar.add_theme_stylebox_override("background", _make_flat_bar(Color(0.08, 0.14, 0.20, 0.9), 3))
	_grapple_cd_bar.add_theme_stylebox_override("fill", _make_flat_bar(COLOR_CYAN, 3))
	gc_v.add_child(_grapple_cd_bar)

	# [Q] Straight-Line Demolition Bomb Skill Card
	_skill_card = PanelContainer.new()
	_skill_card.custom_minimum_size = Vector2(210.0, 82.0)
	var skc_sb := _make_glass_style(COLOR_BG_GLASS, COLOR_BORDER_SUBTLE, 9, 2)
	skc_sb.content_margin_left = 12.0
	skc_sb.content_margin_right = 12.0
	skc_sb.content_margin_top = 8.0
	skc_sb.content_margin_bottom = 8.0
	_skill_card.add_theme_stylebox_override("panel", skc_sb)
	bc_row.add_child(_skill_card)

	var skc_v := VBoxContainer.new()
	skc_v.add_theme_constant_override("separation", 4)
	_skill_card.add_child(skc_v)

	var skc_top := HBoxContainer.new()
	skc_v.add_child(skc_top)

	_skill_head_label = Label.new()
	_skill_head_label.text = "[Q] 直线爆破技能"
	_skill_head_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_skill_head_label.add_theme_font_size_override("font_size", 13)
	_skill_head_label.add_theme_color_override("font_color", COLOR_AMBER)
	skc_top.add_child(_skill_head_label)

	_skill_pips_label = Label.new()
	_skill_pips_label.text = "● ●"
	_skill_pips_label.add_theme_font_size_override("font_size", 14)
	_skill_pips_label.add_theme_color_override("font_color", COLOR_AMBER)
	skc_top.add_child(_skill_pips_label)

	_skill_status_label = Label.new()
	_skill_status_label.text = "按 Q 装备发射器"
	_skill_status_label.add_theme_font_size_override("font_size", 12)
	_skill_status_label.add_theme_color_override("font_color", COLOR_TEXT_DIM)
	skc_v.add_child(_skill_status_label)

	_skill_cd_bar = ProgressBar.new()
	_skill_cd_bar.custom_minimum_size.y = 6.0
	_skill_cd_bar.show_percentage = false
	_skill_cd_bar.max_value = 100.0
	_skill_cd_bar.value = 100.0
	_skill_cd_bar.add_theme_stylebox_override("background", _make_flat_bar(Color(0.14, 0.10, 0.06, 0.9), 3))
	_skill_cd_bar.add_theme_stylebox_override("fill", _make_flat_bar(COLOR_AMBER, 3))
	skc_v.add_child(_skill_cd_bar)

	# --- BOTTOM-RIGHT: Weapon Name, Ammo & Reload Progress Bar ---
	var br_panel := PanelContainer.new()
	br_panel.anchor_left = 0.72
	br_panel.anchor_right = 0.985
	br_panel.anchor_top = 0.805
	br_panel.anchor_bottom = 0.975
	var br_sb := _make_glass_style(COLOR_BG_GLASS, COLOR_BORDER_SUBTLE, 10, 1)
	br_sb.content_margin_left = 14.0
	br_sb.content_margin_right = 14.0
	br_sb.content_margin_top = 10.0
	br_sb.content_margin_bottom = 10.0
	br_panel.add_theme_stylebox_override("panel", br_sb)
	_combat_root.add_child(br_panel)

	var br_v := VBoxContainer.new()
	br_v.add_theme_constant_override("separation", 4)
	br_panel.add_child(br_v)

	_weapon_name_label = Label.new()
	_weapon_name_label.text = "QBZ-191 突击步枪"
	_weapon_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_weapon_name_label.add_theme_font_size_override("font_size", 14)
	_weapon_name_label.add_theme_color_override("font_color", COLOR_CYAN)
	br_v.add_child(_weapon_name_label)

	_ammo_label = Label.new()
	_ammo_label.text = "30 / 150"
	_ammo_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_ammo_label.add_theme_font_size_override("font_size", 28)
	_ammo_label.add_theme_color_override("font_color", COLOR_TEXT)
	br_v.add_child(_ammo_label)

	_slot_pills_label = Label.new()
	_slot_pills_label.text = "[1] 步枪   [2] 霰弹   [Q] 爆破"
	_slot_pills_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_slot_pills_label.add_theme_font_size_override("font_size", 11)
	_slot_pills_label.add_theme_color_override("font_color", COLOR_TEXT_DIM)
	br_v.add_child(_slot_pills_label)

	_reload_label = Label.new()
	_reload_label.visible = false
	_reload_label.text = "换弹中 RELOADING..."
	_reload_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_reload_label.add_theme_font_size_override("font_size", 11)
	_reload_label.add_theme_color_override("font_color", COLOR_AMBER)
	br_v.add_child(_reload_label)

	_reload_bar = ProgressBar.new()
	_reload_bar.visible = false
	_reload_bar.custom_minimum_size.y = 5.0
	_reload_bar.show_percentage = false
	_reload_bar.max_value = 100.0
	_reload_bar.value = 0.0
	_reload_bar.add_theme_stylebox_override("background", _make_flat_bar(Color(0.10, 0.14, 0.18, 0.9), 3))
	_reload_bar.add_theme_stylebox_override("fill", _make_flat_bar(COLOR_AMBER, 3))
	br_v.add_child(_reload_bar)

	# Death Screen Overlay with instant Space respawn prompt & countdown bar
	_death_overlay = Control.new()
	_death_overlay.name = "DeathOverlay"
	_death_overlay.visible = false
	_death_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_death_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_root.add_child(_death_overlay)

	var death_tint := ColorRect.new()
	death_tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	death_tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	death_tint.color = Color(0.28, 0.02, 0.04, 0.42)
	_death_overlay.add_child(death_tint)

	var death_card := PanelContainer.new()
	death_card.anchor_left = 0.28
	death_card.anchor_right = 0.72
	death_card.anchor_top = 0.34
	death_card.anchor_bottom = 0.66
	death_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var d_sb := _make_glass_style(Color(0.16, 0.03, 0.05, 0.90), COLOR_CRIMSON, 12, 2)
	d_sb.content_margin_left = 26.0
	d_sb.content_margin_right = 26.0
	d_sb.content_margin_top = 20.0
	d_sb.content_margin_bottom = 18.0
	death_card.add_theme_stylebox_override("panel", d_sb)
	_death_overlay.add_child(death_card)

	var d_box := VBoxContainer.new()
	d_box.alignment = BoxContainer.ALIGNMENT_CENTER
	d_box.add_theme_constant_override("separation", 10)
	death_card.add_child(d_box)

	var d_title := Label.new()
	d_title.text = "已阵亡  ELIMINATED"
	d_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	d_title.add_theme_font_size_override("font_size", 28)
	d_title.add_theme_color_override("font_color", COLOR_CRIMSON)
	d_box.add_child(d_title)

	_death_killer_label = Label.new()
	_death_killer_label.text = "被 敌方战士 击败"
	_death_killer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_death_killer_label.add_theme_font_size_override("font_size", 15)
	_death_killer_label.add_theme_color_override("font_color", COLOR_TEXT)
	d_box.add_child(_death_killer_label)

	var prompt_pill := PanelContainer.new()
	prompt_pill.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var pp_sb := _make_glass_style(Color(0.05, 0.22, 0.34, 0.92), COLOR_CYAN, 8, 2)
	pp_sb.content_margin_left = 22.0
	pp_sb.content_margin_right = 22.0
	pp_sb.content_margin_top = 7.0
	pp_sb.content_margin_bottom = 7.0
	prompt_pill.add_theme_stylebox_override("panel", pp_sb)
	d_box.add_child(prompt_pill)

	_death_prompt_label = Label.new()
	_death_prompt_label.text = "按 [SPACE] 立即复活"
	_death_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_death_prompt_label.add_theme_font_size_override("font_size", 19)
	_death_prompt_label.add_theme_color_override("font_color", Color(0.92, 0.98, 1.0, 1.0))
	prompt_pill.add_child(_death_prompt_label)

	_death_cd_bar = ProgressBar.new()
	_death_cd_bar.custom_minimum_size = Vector2(280.0, 8.0)
	_death_cd_bar.show_percentage = false
	_death_cd_bar.max_value = 100.0
	_death_cd_bar.value = 100.0
	_death_cd_bar.add_theme_stylebox_override("background", _make_flat_bar(Color(0.10, 0.04, 0.06, 0.90), 4))
	_death_cd_bar.add_theme_stylebox_override("fill", _make_flat_bar(COLOR_AMBER, 4))
	d_box.add_child(_death_cd_bar)

	_death_timer_label = Label.new()
	_death_timer_label.text = "自动复活倒计时: 3.0s"
	_death_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_death_timer_label.add_theme_font_size_override("font_size", 12)
	_death_timer_label.add_theme_color_override("font_color", COLOR_TEXT_DIM)
	d_box.add_child(_death_timer_label)


func _build_scoreboard_overlay() -> void:
	_scoreboard_root = Control.new()
	_scoreboard_root.name = "TabScoreboard"
	_scoreboard_root.visible = false
	_scoreboard_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scoreboard_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_scoreboard_root)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.18
	panel.anchor_right = 0.82
	panel.anchor_top = 0.16
	panel.anchor_bottom = 0.82
	var sb := _make_glass_style(Color(0.03, 0.06, 0.10, 0.90), COLOR_CYAN, 12, 1)
	sb.content_margin_left = 22.0
	sb.content_margin_right = 22.0
	sb.content_margin_top = 18.0
	sb.content_margin_bottom = 18.0
	panel.add_theme_stylebox_override("panel", sb)
	_scoreboard_root.add_child(panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)

	_scoreboard_title_label = Label.new()
	_scoreboard_title_label.text = "USTC 校园战境 · 实时战绩榜 (TAB)"
	_scoreboard_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_scoreboard_title_label.add_theme_font_size_override("font_size", 20)
	_scoreboard_title_label.add_theme_color_override("font_color", COLOR_CYAN)
	v.add_child(_scoreboard_title_label)

	v.add_child(_make_scoreboard_header_row())
	v.add_child(HSeparator.new())

	_scoreboard_rows_box = VBoxContainer.new()
	_scoreboard_rows_box.add_theme_constant_override("separation", 6)
	v.add_child(_scoreboard_rows_box)


func _build_pause_overlay() -> void:
	_pause_root = Control.new()
	_pause_root.name = "PauseOverlay"
	_pause_root.visible = false
	_pause_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_pause_root)

	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.01, 0.02, 0.04, 0.56)
	_pause_root.add_child(dim)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.28
	panel.anchor_right = 0.72
	panel.anchor_top = 0.14
	panel.anchor_bottom = 0.86
	var sb := _make_glass_style(Color(0.04, 0.07, 0.12, 0.92), COLOR_CYAN, 12, 1)
	sb.content_margin_left = 28.0
	sb.content_margin_right = 28.0
	sb.content_margin_top = 22.0
	sb.content_margin_bottom = 22.0
	panel.add_theme_stylebox_override("panel", sb)
	_pause_root.add_child(panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	panel.add_child(v)

	var title := Label.new()
	title.text = "暂停与设置  SETTINGS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", COLOR_TEXT)
	v.add_child(title)

	v.add_child(HSeparator.new())

	# Mouse Sensitivity slider
	var sens_row := HBoxContainer.new()
	sens_row.add_theme_constant_override("separation", 12)
	v.add_child(sens_row)
	var sens_lbl := Label.new()
	sens_lbl.text = "鼠标灵敏度"
	sens_lbl.custom_minimum_size.x = 110.0
	sens_row.add_child(sens_lbl)

	_sens_slider = HSlider.new()
	_sens_slider.min_value = 0.4
	_sens_slider.max_value = 2.5
	_sens_slider.step = 0.05
	_sens_slider.value = 1.0
	_sens_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sens_slider.value_changed.connect(_on_sensitivity_slider_changed)
	sens_row.add_child(_sens_slider)

	_sens_val_label = Label.new()
	_sens_val_label.text = "1.00x"
	_sens_val_label.custom_minimum_size.x = 56.0
	sens_row.add_child(_sens_val_label)

	# Master Volume slider + Mute
	var vol_row := HBoxContainer.new()
	vol_row.add_theme_constant_override("separation", 12)
	v.add_child(vol_row)
	var vol_lbl := Label.new()
	vol_lbl.text = "主音量"
	vol_lbl.custom_minimum_size.x = 110.0
	vol_row.add_child(vol_lbl)

	_vol_slider = HSlider.new()
	_vol_slider.min_value = 0.0
	_vol_slider.max_value = 1.0
	_vol_slider.step = 0.02
	_vol_slider.value = 0.85
	_vol_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vol_slider.value_changed.connect(_on_volume_slider_changed)
	vol_row.add_child(_vol_slider)

	_vol_val_label = Label.new()
	_vol_val_label.text = "85%"
	_vol_val_label.custom_minimum_size.x = 56.0
	vol_row.add_child(_vol_val_label)

	_mute_check = CheckButton.new()
	_mute_check.text = "静音 MUTE"
	_mute_check.toggled.connect(func(pressed: bool) -> void: mute_toggled.emit(pressed))
	v.add_child(_mute_check)

	# Graphics preset selector inside pause menu
	_add_selector_row(v, "画质预设", [
		{"key": "ultra", "label": "极致 Forward+"},
		{"key": "high", "label": "高画质"},
		{"key": "performance", "label": "流畅"},
	], _pause_gfx_buttons, func(k: String) -> void:
		_set_graphics_selection(k)
	)
	_refresh_pill_group(_pause_gfx_buttons, _selected_graphics)

	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(sp)

	var keybinds_pause_btn := _make_action_button("按键设置  KEYBINDS", Color(0.08, 0.17, 0.26, 0.94), COLOR_CYAN, 38.0)
	keybinds_pause_btn.pressed.connect(open_keybinds)
	v.add_child(keybinds_pause_btn)

	var resume_btn := _make_action_button("继续战斗  RESUME", COLOR_USTC_BLUE, COLOR_CYAN, 42.0)
	resume_btn.pressed.connect(func() -> void:
		set_paused(false)
		resume_requested.emit()
	)
	v.add_child(resume_btn)

	var row_mid := HBoxContainer.new()
	row_mid.add_theme_constant_override("separation", 10)
	v.add_child(row_mid)

	var restart_btn := _make_action_button("重新开局  RESTART", Color(0.10, 0.18, 0.28, 0.92), COLOR_BORDER_SUBTLE, 40.0)
	restart_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	restart_btn.pressed.connect(func() -> void: restart_match_requested.emit())
	row_mid.add_child(restart_btn)

	var menu_btn := _make_action_button("返回主菜单  MENU", Color(0.10, 0.16, 0.24, 0.92), COLOR_BORDER_SUBTLE, 40.0)
	menu_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu_btn.pressed.connect(func() -> void:
		show_main_menu()
		return_to_menu_requested.emit()
	)
	row_mid.add_child(menu_btn)

	var quit_btn := _make_action_button("退出软件  QUIT", Color(0.28, 0.08, 0.10, 0.92), COLOR_CRIMSON, 40.0)
	quit_btn.pressed.connect(_on_quit_pressed)
	v.add_child(quit_btn)


func _build_result_overlay() -> void:
	_result_root = Control.new()
	_result_root.name = "MatchResultOverlay"
	_result_root.visible = false
	_result_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_result_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_result_root)

	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.01, 0.02, 0.05, 0.65)
	_result_root.add_child(dim)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.18
	panel.anchor_right = 0.82
	panel.anchor_top = 0.10
	panel.anchor_bottom = 0.90
	var sb := _make_glass_style(Color(0.04, 0.07, 0.12, 0.92), COLOR_CYAN, 14, 2)
	sb.content_margin_left = 28.0
	sb.content_margin_right = 28.0
	sb.content_margin_top = 24.0
	sb.content_margin_bottom = 24.0
	panel.add_theme_stylebox_override("panel", sb)
	_result_root.add_child(panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)

	_result_title_label = Label.new()
	_result_title_label.text = "胜利  VICTORY"
	_result_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_title_label.add_theme_font_size_override("font_size", 36)
	_result_title_label.add_theme_color_override("font_color", COLOR_CYAN)
	v.add_child(_result_title_label)

	_result_sub_label = Label.new()
	_result_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_sub_label.add_theme_font_size_override("font_size", 15)
	_result_sub_label.add_theme_color_override("font_color", COLOR_TEXT_DIM)
	v.add_child(_result_sub_label)

	_result_stats_label = Label.new()
	_result_stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_stats_label.add_theme_font_size_override("font_size", 15)
	_result_stats_label.add_theme_color_override("font_color", COLOR_AMBER)
	v.add_child(_result_stats_label)

	v.add_child(HSeparator.new())
	v.add_child(_make_scoreboard_header_row())

	_result_board_box = VBoxContainer.new()
	_result_board_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_result_board_box.add_theme_constant_override("separation", 5)
	v.add_child(_result_board_box)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 12)
	v.add_child(btn_row)

	var again_btn := _make_action_button("再来一局  PLAY AGAIN", COLOR_USTC_BLUE, COLOR_CYAN, 44.0)
	again_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	again_btn.pressed.connect(func() -> void: restart_match_requested.emit())
	btn_row.add_child(again_btn)

	var menu_btn := _make_action_button("返回主菜单  MAIN MENU", Color(0.10, 0.16, 0.24, 0.92), COLOR_BORDER_SUBTLE, 44.0)
	menu_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu_btn.pressed.connect(func() -> void:
		show_main_menu()
		return_to_menu_requested.emit()
	)
	btn_row.add_child(menu_btn)

	var quit_btn := _make_action_button("退出软件  QUIT", Color(0.26, 0.08, 0.10, 0.92), COLOR_CRIMSON, 44.0)
	quit_btn.custom_minimum_size.x = 150.0
	quit_btn.pressed.connect(_on_quit_pressed)
	btn_row.add_child(quit_btn)


# ---------------------------------------------------------------------------
# UI Helpers & Live Card Updaters
# ---------------------------------------------------------------------------
func _key_label(action: String, fallback: String) -> String:
	var ib := _get_input_bindings()
	if ib != null and ib.has_method("get_binding_display"):
		var s := str(ib.call("get_binding_display", action))
		if s != "" and s != "-":
			return s
	var live := KeybindPanelScript.format_action_from_input_map(action, "")
	return live if live != "" else fallback


func _refresh_dynamic_key_labels() -> void:
	var k_fwd := _key_label("move_forward", "W")
	var k_left := _key_label("move_left", "A")
	var k_back := _key_label("move_back", "S")
	var k_right := _key_label("move_right", "D")
	var k_sprint := _key_label("sprint", "Shift")
	var k_jump := _key_label("jump", "Space")
	var k_grapple := _key_label("grapple", "E")
	var k_skill := _key_label("skill_toggle", "Q")
	var k_fire := _key_label("fire", "左键")
	var k_aim := _key_label("aim", "右键")
	var k_w1 := _key_label("weapon_1", "1")
	var k_w2 := _key_label("weapon_2", "2")
	var k_reload := _key_label("reload", "R")
	var k_cam := _key_label("camera_toggle", "V")
	var k_tab := _key_label("scoreboard", "Tab")

	var move_str := "%s%s%s%s" % [k_fwd, k_left, k_back, k_right]
	if _menu_controls_label != null:
		_menu_controls_label.text = "%s 移动 · %s 疾跑 · %s 跳跃/抓钩跃顶 · %s 抓钩飞楼 · %s 切换技能状态(%s直线发射/%s瞄准) · %s/%s 切枪 · %s 换弹 · %s 切换1P/3P · %s 战绩" % [
			move_str, k_sprint, k_jump, k_grapple, k_skill, k_fire, k_aim, k_w1, k_w2, k_reload, k_cam, k_tab
		]
	if _sprint_label != null:
		_sprint_label.text = "⚡ [%s] 疾跑 SPRINT" % k_sprint
	if _camera_badge_label != null:
		_camera_badge_label.text = ("第三人称 [%s]" if _is_third_person else "第一人称 [%s]") % k_cam
	if _grapple_head_label != null:
		_grapple_head_label.text = "[%s] 抓钩飞楼" % k_grapple
	if _skill_head_label != null:
		_skill_head_label.text = "[%s] 直线爆破技能" % k_skill
	if _skill_banner_label != null:
		_skill_banner_label.text = "[技能状态] 直线爆破发射器 · %s发射 · %s瞄准 · %s切回武器" % [k_fire, k_aim, k_skill]
	if _scoreboard_title_label != null:
		_scoreboard_title_label.text = "USTC 校园战境 · 实时战绩榜 (%s)" % k_tab.to_upper()
	if _reticle != null:
		_reticle.key_grapple = k_grapple
		_reticle.key_jump = k_jump
	_refresh_weapon_card()
	_refresh_skill_card()
	_update_grapple_card(_last_grapple_state, _last_grapple_dist, _last_grapple_locked, _last_grapple_cd)
	if _is_player_dead:
		_refresh_death_overlay()


func _refresh_death_overlay() -> void:
	if _death_overlay == null:
		return
	_death_overlay.visible = _is_player_dead and _in_match
	if not _death_overlay.visible:
		return
	var killer_txt := _last_killer_name if _last_killer_name != "" else "敌方战士"
	var src_txt := _format_weapon_tag(_last_kill_source, _last_kill_source.to_lower().contains("debris"))
	if _death_killer_label != null:
		_death_killer_label.text = "被 %s (%s) 击败" % [killer_txt, src_txt]
	var k_jump := _key_label("jump", "Space").to_upper()
	if _death_prompt_label != null:
		_death_prompt_label.text = "按 [%s] 立即复活" % k_jump
		var pulse := 0.72 + 0.28 * sin(Time.get_ticks_msec() * 0.012)
		var ready_now := _respawn_can_instant or _death_elapsed >= 0.24
		_death_prompt_label.modulate = Color(1.0, 1.0, 1.0, pulse if ready_now else 0.45)
	if _death_cd_bar != null:
		var ratio := clampf(_respawn_timer / maxf(0.1, _GameConfig.RESPAWN_DELAY), 0.0, 1.0)
		_death_cd_bar.value = ratio * 100.0
	if _death_timer_label != null:
		_death_timer_label.text = "自动复活倒计时: %.1fs" % maxf(0.0, _respawn_timer)


func _refresh_weapon_card() -> void:
	if _weapon_name_label == null or _ammo_label == null:
		return
	var k_skill := _key_label("skill_toggle", "Q")
	var k_w1 := _key_label("weapon_1", "1")
	var k_w2 := _key_label("weapon_2", "2")
	if _is_skill_equipped:
		_weapon_name_label.text = "💥 直线爆破发射器 [%s]" % k_skill
		_weapon_name_label.add_theme_color_override("font_color", COLOR_AMBER)
		_ammo_label.text = "%d / %d 弹" % [_skill_charges, _skill_max_charges]
		_ammo_label.add_theme_color_override("font_color", COLOR_AMBER if _skill_charges > 0 else COLOR_CRIMSON)
	else:
		_weapon_name_label.text = _active_weapon_name
		_weapon_name_label.add_theme_color_override("font_color", COLOR_CYAN)
		_ammo_label.text = "%d / %d" % [_mag_ammo, _reserve_ammo]
		_ammo_label.add_theme_color_override("font_color", COLOR_CRIMSON if _mag_ammo <= 0 else COLOR_TEXT)

	if _slot_pills_label != null:
		var s1 := ("▶[%s]步枪" if (not _is_skill_equipped and _active_weapon_id == "rifle") else "[%s]步枪") % k_w1
		var s2 := ("▶[%s]霰弹" if (not _is_skill_equipped and _active_weapon_id == "shotgun") else "[%s]霰弹") % k_w2
		var sq := ("▶[%s]爆破" if _is_skill_equipped else "[%s]爆破") % k_skill
		_slot_pills_label.text = "%s   %s   %s" % [s1, s2, sq]


func _refresh_skill_card() -> void:
	if _skill_card == null:
		return
	var k_skill := _key_label("skill_toggle", "Q")
	var k_fire := _key_label("fire", "左键")
	var k_aim := _key_label("aim", "右键")
	var sb := _skill_card.get_theme_stylebox("panel") as StyleBoxFlat
	if sb != null:
		if _is_skill_equipped:
			sb.bg_color = Color(0.20, 0.12, 0.03, 0.90)
			sb.border_color = COLOR_AMBER
			sb.set_border_width_all(2)
		else:
			sb.bg_color = COLOR_BG_GLASS
			sb.border_color = COLOR_BORDER_SUBTLE
			sb.set_border_width_all(1)

	if _skill_pips_label != null:
		var pips := ""
		for i in range(_skill_max_charges):
			pips += ("● " if i < _skill_charges else "○ ")
		_skill_pips_label.text = pips.strip_edges()

	if _skill_status_label != null:
		if _is_skill_equipped:
			_skill_status_label.text = ("已激活 · %s发射 / %s瞄准" % [k_fire, k_aim]) if _skill_charges > 0 else ("充能中 · 按%s切回主武器" % k_skill)
			_skill_status_label.add_theme_color_override("font_color", COLOR_AMBER)
		elif _skill_charges > 0:
			_skill_status_label.text = "就绪 (%d/%d) · 按%s切换" % [_skill_charges, _skill_max_charges, k_skill]
			_skill_status_label.add_theme_color_override("font_color", COLOR_TEXT_DIM)
		else:
			_skill_status_label.text = "充能中 %d%%" % int(round(_skill_recharge * 100.0))
			_skill_status_label.add_theme_color_override("font_color", COLOR_TEXT_DIM)

	if _skill_cd_bar != null:
		_skill_cd_bar.value = 100.0 if _skill_charges >= _skill_max_charges else (_skill_recharge * 100.0)


func _update_grapple_card(state: String, distance: float, locked: bool, cd_ratio: float) -> void:
	# Note: GrappleController emits cooldown_ratio in [0.0 (ready) .. 1.0 (just fired)].
	var cd_rem := clampf(cd_ratio, 0.0, 1.0)
	var ready_ratio := 1.0 - cd_rem
	_last_grapple_state = state
	_last_grapple_dist = distance
	_last_grapple_locked = locked
	_last_grapple_cd = cd_rem
	if _grapple_card == null:
		return
	var k_grapple := _key_label("grapple", "E")
	var k_jump := _key_label("jump", "Space")
	var sb := _grapple_card.get_theme_stylebox("panel") as StyleBoxFlat
	var active := state in ["pulling", "active", "swinging"]
	if sb != null:
		sb.border_color = COLOR_CYAN if (active or locked) else COLOR_BORDER_SUBTLE
		sb.set_border_width_all(2 if (active or locked) else 1)
	if _grapple_status_label != null:
		var pct := int(round(ready_ratio * 100.0))
		if active:
			_grapple_status_label.text = ("牵引中 · %s跃顶 (%d%%)" % [k_jump, pct]) if pct < 100 else ("牵引中 · %s跃顶" % k_jump)
			_grapple_status_label.add_theme_color_override("font_color", COLOR_CYAN)
		elif state == "cooldown" or cd_rem > 0.01:
			_grapple_status_label.text = "充能中 %d%%" % pct
			_grapple_status_label.add_theme_color_override("font_color", COLOR_TEXT_DIM)
		elif locked:
			_grapple_status_label.text = "锁定 %.0fm · 按%s飞楼" % [distance, k_grapple]
			_grapple_status_label.add_theme_color_override("font_color", COLOR_CYAN)
		else:
			_grapple_status_label.text = "就绪 · 46m"
			_grapple_status_label.add_theme_color_override("font_color", COLOR_TEXT_DIM)
	if _grapple_cd_bar != null:
		_grapple_cd_bar.value = ready_ratio * 100.0


func _add_selector_row(parent: VBoxContainer, label_text: String, options: Array, dict_out: Dictionary, on_pick: Callable) -> void:
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	parent.add_child(row)

	var lbl := Label.new()
	lbl.text = label_text
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", COLOR_TEXT_DIM)
	row.add_child(lbl)

	var pills := HBoxContainer.new()
	pills.add_theme_constant_override("separation", 8)
	row.add_child(pills)

	for opt in options:
		var key := str(opt["key"])
		var btn := Button.new()
		btn.text = str(opt["label"])
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size.y = 32.0
		btn.add_theme_font_size_override("font_size", 13)
		btn.pressed.connect(func() -> void: on_pick.call(key))
		pills.add_child(btn)
		dict_out[key] = btn


func _refresh_pill_group(group: Dictionary, selected_key: String) -> void:
	for k in group.keys():
		var btn := group[k] as Button
		if btn == null:
			continue
		var active := str(k) == selected_key
		var bg := Color(0.06, 0.36, 0.64, 0.95) if active else Color(0.08, 0.13, 0.19, 0.78)
		var border := COLOR_CYAN if active else Color(0.24, 0.38, 0.52, 0.40)
		var sb := _make_glass_style(bg, border, 6, 2 if active else 1)
		btn.add_theme_stylebox_override("normal", sb)
		btn.add_theme_stylebox_override("hover", _make_glass_style(bg.lightened(0.10), COLOR_CYAN, 6, 2 if active else 1))
		btn.add_theme_stylebox_override("pressed", sb)
		btn.add_theme_color_override("font_color", COLOR_TEXT if active else COLOR_TEXT_DIM)


func _set_graphics_selection(preset: String) -> void:
	_selected_graphics = preset
	_refresh_pill_group(_gfx_buttons, preset)
	_refresh_pill_group(_pause_gfx_buttons, preset)
	graphics_preset_changed.emit(preset)


func _make_action_button(text: String, bg: Color, border: Color, height: float) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size.y = height
	btn.add_theme_font_size_override("font_size", 16)
	btn.add_theme_color_override("font_color", COLOR_TEXT)
	btn.add_theme_stylebox_override("normal", _make_glass_style(bg, border, 8, 2))
	btn.add_theme_stylebox_override("hover", _make_glass_style(bg.lightened(0.14), border.lightened(0.12), 8, 2))
	btn.add_theme_stylebox_override("pressed", _make_glass_style(bg.darkened(0.12), border, 8, 2))
	return btn


func _make_glass_style(bg: Color, border: Color, radius: int, border_w: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	return sb


func _make_flat_bar(col: Color, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(radius)
	return sb


func _make_scoreboard_header_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var cols := [
		["#", 36.0], ["战士呼号", 180.0], ["阵营", 96.0], ["击杀", 64.0], ["阵亡", 64.0], ["砸杀", 64.0], ["得分", 72.0]
	]
	for c in cols:
		var l := Label.new()
		l.text = str(c[0])
		l.custom_minimum_size.x = float(c[1])
		if str(c[0]) == "战士呼号":
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.add_theme_font_size_override("font_size", 13)
		l.add_theme_color_override("font_color", COLOR_TEXT_DIM)
		row.add_child(l)
	return row


func _populate_board_container(container: VBoxContainer, rows: Array) -> void:
	if container == null:
		return
	for child in container.get_children():
		child.queue_free()
	for idx in range(mini(rows.size(), 10)):
		var r = rows[idx]
		if not (r is Dictionary):
			continue
		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 8)
		var is_player := bool(r.get("is_player", false)) or str(r.get("id", "")) == "player"
		var team_val = r.get("team", "red")
		var team_txt := "科大蓝队" if (str(team_val) == "blue" or (team_val is int and int(team_val) == 0)) else (
			"混战" if str(team_val) == "ffa" else "突袭红队"
		)
		var row_col := COLOR_CYAN if is_player else COLOR_TEXT
		var vals := [
			[str(idx + 1), 36.0],
			[str(r.get("name", "战士")), 180.0],
			[team_txt, 96.0],
			[str(int(r.get("kills", 0))), 64.0],
			[str(int(r.get("deaths", 0))), 64.0],
			[str(int(r.get("crush_kills", 0))), 64.0],
			[str(int(r.get("score", int(r.get("kills", 0)) * 100))), 72.0],
		]
		for v_idx in range(vals.size()):
			var l := Label.new()
			l.text = str(vals[v_idx][0])
			l.custom_minimum_size.x = float(vals[v_idx][1])
			if v_idx == 1:
				l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			l.add_theme_font_size_override("font_size", 14)
			l.add_theme_color_override("font_color", row_col)
			hbox.add_child(l)
		container.add_child(hbox)


func _format_weapon_tag(weapon_label: String, is_crush: bool) -> String:
	if is_crush:
		return "🧱 建筑碎块砸杀"
	var w := weapon_label.strip_edges().to_lower()
	if w.contains("debris") or w.contains("crush") or w.contains("碎块"):
		return "🧱 建筑碎块砸杀"
	if w.contains("bomb") or w.contains("rocket") or w.contains("launcher") or w.contains("爆破"):
		return "💥 直线爆破"
	if w.contains("shotgun") or w.contains("霰弹") or w.contains("m870"):
		return "霰弹"
	if w.contains("rifle") or w.contains("步枪") or w.contains("qbz"):
		return "步枪"
	return weapon_label if weapon_label != "" else "步枪"


func _resolve_ustc_location(pos: Vector3) -> String:
	var p2 := Vector2(pos.x, pos.z)
	var lm := _GameConfig.LANDMARKS
	var yj_bounds: Rect2 = lm["first_teaching_building"]["bounds"]
	if yj_bounds.has_point(p2):
		var floor_n := clampi(int(floor(maxf(0.0, pos.y) / 4.2)) + 1, 1, 5)
		return "第一教学楼 屋顶" if pos.y >= 16.0 else "第一教学楼 %dF" % floor_n
	var lib_bounds: Rect2 = lm["old_library"]["bounds"]
	if lib_bounds.has_point(p2):
		return "东区老图书馆 屋顶" if pos.y >= 12.2 else "东区老图书馆"
	var h2o_bounds: Rect2 = lm["h2o_auditorium"]["pond_rect"]
	if h2o_bounds.has_point(p2):
		return "水上报告厅 屋顶" if pos.y >= 10.0 else "水上报告厅"
	var cafe_bounds: Rect2 = lm["ustc_1958_cafe"]["bounds"]
	if cafe_bounds.has_point(p2):
		return "USTC 1958咖啡馆"
	if absf(pos.x - float(_GameConfig.ROADS["tianshi_x"])) < 7.0:
		return "天使路"
	if absf(pos.z - float(_GameConfig.ROADS["qinfen_z"])) < 6.0:
		return "勤奋路"
	if absf(pos.z - float(_GameConfig.ROADS["hongzhuan_z"])) < 6.5:
		return "红专路"
	if p2.length() < 16.0:
		return "郭沫若像广场中心"
	return "郭沫若广场"


# ---------------------------------------------------------------------------
# Button / Slider Handlers
# ---------------------------------------------------------------------------
func _on_deploy_pressed() -> void:
	var settings := get_selected_settings()
	var cfg := _get_config()
	if cfg != null:
		var ms: Dictionary = cfg.get("match_settings")
		ms["mode"] = settings["mode"]
		ms["bot_count"] = settings["bot_count"]
		ms["difficulty"] = settings["difficulty"]
		ms["target_score"] = settings["target_score"]
	start_match_requested.emit(settings)
	var ev := _get_events()
	if ev != null:
		ev.emit_signal("match_start_requested", settings)


func _on_quit_pressed() -> void:
	quit_requested.emit()
	if auto_quit_on_button:
		get_tree().quit()


func _on_sensitivity_slider_changed(mult: float) -> void:
	if _sens_val_label != null:
		_sens_val_label.text = "%.2fx" % mult
	var actual := _GameConfig.MOUSE_SENSITIVITY_DEFAULT * mult
	var cfg := _get_config()
	if cfg != null:
		var ms: Dictionary = cfg.get("match_settings")
		ms["mouse_sensitivity"] = actual
	sensitivity_changed.emit(actual)


func _on_volume_slider_changed(val: float) -> void:
	if _vol_val_label != null:
		_vol_val_label.text = "%d%%" % int(round(val * 100.0))
	volume_changed.emit(val)

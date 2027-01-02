class_name GameHUD
extends CanvasLayer

const _Kit := preload("res://scripts/ui/aaa_ui_kit.gd")
const MinimapScript = preload("res://scripts/ui/minimap_control.gd")
const KeybindPanelScript = preload("res://scripts/ui/keybind_panel.gd")
const LobbyPanelScript = preload("res://scripts/ui/lobby_panel.gd")
const _GameConfig := preload("res://scripts/core/game_config.gd")
const _PlayerProfileScript := preload("res://scripts/core/player_profile.gd")
## Modern Tactical Military FPS Homepage, Multiplayer Lobby & Combat HUD
## Title: 《科大战境 // USTC: BREACH》 (EAST CAMPUS TACTICAL OPERATIONS)
## - Matte Gunmetal + Tactical Slate + Hairline Grid + Friendly Cobalt / Signal Cyan / Tactical Amber
## - 3-Slot Live Ability Dock (E Grapple, Q Arcane Blast, F Barrier Wall — zero "敬请期待" placeholder)
## - Inline Operator Callsign Rename synced with PlayerProfile & LobbyPanel
## - Version Badge + Delta Updater Control wired to UpdaterManager
## - Pre-Allocated 16-Slot Floating Damage Numbers & Strict _draw() Polygon/Bar Guards

signal start_match_requested(settings: Dictionary)
signal resume_requested()
signal restart_match_requested()
signal return_to_menu_requested()
signal quit_requested()
signal sensitivity_changed(value: float)
signal volume_changed(linear: float)
signal mute_toggled(muted: bool)
signal graphics_preset_changed(preset: String)
signal multiplayer_match_start_requested(settings: Dictionary)
signal multiplayer_leave_requested()
signal window_mode_toggled(is_windowed: bool)
signal menu_view_changed(view_name: String)
signal menu_hero_preview_changed(preview_mode: String)
signal sandbox_restore_requested()
signal sandbox_collapse_requested()

const MAX_DAMAGE_NUMBERS: int = 16

const WING_DISPLAY_NAMES: Dictionary = {
	"yj_west_pavilion": "一教西亭",
	"yj_east_pavilion": "一教东亭",
	"yj_west_wing": "一教西翼",
	"yj_east_wing": "一教东翼",
	"yj_center_portico": "一教门廊",
	"h2o_cantilever": "水上报告厅",
	"lib_west_wing": "老图书馆西翼",
	"lib_east_wing": "老图书馆东翼",
	"lib_center_hall": "老图书馆主厅",
	"cafe_1958": "1958咖啡馆",
	"sgy_north_wing": "少年班学院北翼",
	"sgy_south_wing": "少年班学院南翼",
}


## Minimalist Architectural Hairline Rule (Zero "|" Pipes!)
class GoldUnderlineWedge extends Control:
	func _ready() -> void:
		custom_minimum_size = Vector2(210.0, 3.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if size.x < 24.0:
			return
		var bar_w := minf(42.0, size.x)
		if bar_w >= 1.5:
			draw_rect(Rect2(0.0, 0.5, bar_w, 1.8), _Kit.COL_AMBER, true)
		if size.x > 52.0:
			draw_line(Vector2(48.0, 1.4), Vector2(size.x, 1.4), Color(1.0, 1.0, 1.0, 0.22), 1.0, true)


## Clickable Interactive Loadout Showcase Card (Weapons & Skills -> live 3D Hero preview!)
class ShowcaseGearCard extends Button:
	var title_text: String = ""
	var subtitle_text: String = ""
	var tag_text: String = ""
	var icon_kind: String = "rifle" # rifle | shotgun | grapple | arcane | plus
	var accent_color: Color = Color(0.918, 0.722, 0.282, 1.0)
	var is_selected: bool = false
	var is_coming_soon: bool = false
	var cjk_font: Font = null
	var _hover_t: float = 0.0
	var _is_hovered: bool = false

	func _ready() -> void:
		text = ""
		flat = true
		focus_mode = Control.FOCUS_NONE
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var es := StyleBoxEmpty.new()
		add_theme_stylebox_override("normal", es)
		add_theme_stylebox_override("hover", es)
		add_theme_stylebox_override("pressed", es)
		add_theme_stylebox_override("focus", es)
		mouse_entered.connect(func() -> void: _is_hovered = true)
		mouse_exited.connect(func() -> void: _is_hovered = false)

	func set_selected(sel: bool) -> void:
		is_selected = sel
		queue_redraw()

	func _process(delta: float) -> void:
		var target := 1.0 if _is_hovered else 0.0
		if absf(_hover_t - target) > 0.004:
			_hover_t = lerpf(_hover_t, target, clampf(delta * 14.0, 0.0, 1.0))
			queue_redraw()

	func _draw() -> void:
		if size.x < 30.0 or size.y < 30.0:
			return
		var f := cjk_font if cjk_font != null else get_theme_default_font()
		var rect := Rect2(Vector2.ZERO, size)
		# Pure borderless Homepage-minimalist hover row (zero chamfered dark slabs!)
		var wash_a := 0.10 if is_selected else lerpf(0.0, 0.07, _hover_t)
		if wash_a > 0.005:
			draw_rect(rect, Color(1.0, 1.0, 1.0, wash_a), true)
		draw_line(Vector2(0.0, size.y - 0.5), Vector2(size.x, size.y - 0.5), Color(1.0, 1.0, 1.0, 0.08), 1.0, true)
		if is_selected:
			draw_rect(Rect2(0.0, 4.0, 2.5, maxf(4.0, size.y - 8.0)), accent_color, true)
		elif _hover_t > 0.05:
			draw_rect(Rect2(0.0, 8.0, 2.0, maxf(4.0, size.y - 16.0)), Color(accent_color.r, accent_color.g, accent_color.b, _hover_t * 0.75), true)

		# Small crisp vector glyph on top-left
		var ic := Vector2(24.0, size.y * 0.5)
		var gcol := accent_color if (is_selected or _hover_t > 0.3) else (_Kit.COL_IVORY_MUTED if is_coming_soon else _Kit.COL_IVORY)
		match icon_kind:
			"grapple":
				draw_arc(ic + Vector2(-6.0, 7.0), 2.5, 0.0, TAU, 12, gcol, 1.6, true)
				draw_line(ic + Vector2(-4.0, 5.0), ic + Vector2(8.0, -7.0), gcol, 1.9, true)
				draw_polyline(PackedVector2Array([ic + Vector2(1.0, -1.0), ic + Vector2(-5.0, -5.0), ic + Vector2(-7.0, -9.0)]), gcol, 1.6, true)
				draw_polyline(PackedVector2Array([ic + Vector2(1.0, -1.0), ic + Vector2(5.0, 5.0), ic + Vector2(9.0, 7.0)]), gcol, 1.6, true)
			"arcane", "arcane_blast":
				_Kit.Poly.outline(self, PackedVector2Array([
					ic + Vector2(0.0, -9.0), ic + Vector2(9.0, 0.0), ic + Vector2(0.0, 9.0), ic + Vector2(-9.0, 0.0)
				]), gcol, 1.7)
				draw_circle(ic, 3.2, gcol)
			"barrier", "barrier_wall":
				draw_rect(Rect2(ic.x - 10.0, ic.y - 8.0, 20.0, 6.5), gcol, true)
				draw_rect(Rect2(ic.x - 10.0, ic.y + 1.5, 9.0, 6.5), gcol, true)
				draw_rect(Rect2(ic.x + 1.0, ic.y + 1.5, 9.0, 6.5), gcol, true)
			"plus", "extensible_slot":
				draw_arc(ic, 8.5, 0.0, TAU, 8, Color(gcol.r, gcol.g, gcol.b, 0.45), 1.2, true)
				draw_line(ic + Vector2(-5.0, 0.0), ic + Vector2(5.0, 0.0), gcol, 1.8, true)
				draw_line(ic + Vector2(0.0, -5.0), ic + Vector2(0.0, 5.0), gcol, 1.8, true)
			"sniper", "shotgun":
				# Sleek scoped sniper rifle micro icon
				draw_rect(Rect2(ic.x - 13.0, ic.y - 1.4, 24.0, 2.8), gcol, true)
				draw_rect(Rect2(ic.x - 4.0, ic.y - 5.2, 11.0, 2.4), gcol, true)
				draw_rect(Rect2(ic.x + 6.0, ic.y - 0.5, 6.0, 4.5), gcol, true)
			_:
				draw_rect(Rect2(ic.x - 11.0, ic.y - 2.5, 20.0, 3.8), gcol, true)
				draw_rect(Rect2(ic.x - 2.0, ic.y + 1.0, 3.5, 6.5), gcol, true)
				draw_rect(Rect2(ic.x + 5.0, ic.y - 1.0, 6.0, 5.0), gcol, true)

		if f != null:
			var tx := 46.0
			draw_string(f, Vector2(tx, 23.0), title_text, HORIZONTAL_ALIGNMENT_LEFT, size.x - tx - 14.0, 13, _Kit.COL_IVORY if not is_coming_soon else _Kit.COL_IVORY_MUTED)
			if subtitle_text != "":
				draw_string(f, Vector2(tx, 41.0), subtitle_text, HORIZONTAL_ALIGNMENT_LEFT, size.x - tx - 14.0, 10, _Kit.COL_CHAMPAGNE if is_selected else _Kit.COL_IVORY_MUTED)
			if tag_text != "":
				draw_string(f, Vector2(size.x - 66.0, 21.0), tag_text, HORIZONTAL_ALIGNMENT_RIGHT, 54.0, 10, accent_color if not is_coming_soon else _Kit.COL_IVORY_MUTED)


## Bottom-Right Homepage Floating Mini-Medallion Skill Tile (Clickable -> Loadout + Preview)
class HomeSkillMedallion extends Button:
	var key_text: String = "E"
	var short_label: String = "抓钩"
	var icon_kind: String = "grapple"
	var accent_color: Color = Color(0.28, 0.78, 0.98, 1.0)
	var is_coming_soon: bool = false
	var cjk_font: Font = null
	var _hover_t: float = 0.0
	var _is_hovered: bool = false

	func _ready() -> void:
		custom_minimum_size = Vector2(60.0, 68.0)
		text = ""
		flat = true
		focus_mode = Control.FOCUS_NONE
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var es := StyleBoxEmpty.new()
		add_theme_stylebox_override("normal", es)
		add_theme_stylebox_override("hover", es)
		add_theme_stylebox_override("pressed", es)
		add_theme_stylebox_override("focus", es)
		mouse_entered.connect(func() -> void: _is_hovered = true)
		mouse_exited.connect(func() -> void: _is_hovered = false)

	func _process(delta: float) -> void:
		var target := 1.0 if _is_hovered else 0.0
		if absf(_hover_t - target) > 0.004:
			_hover_t = lerpf(_hover_t, target, clampf(delta * 14.0, 0.0, 1.0))
			queue_redraw()

	func _draw() -> void:
		if size.x < 30.0 or size.y < 30.0:
			return
		var f := cjk_font if cjk_font != null else get_theme_default_font()
		var sz := minf(44.0, minf(size.x - 4.0, size.y - 16.0))
		if sz < 16.0:
			return
		var bx := (size.x - sz) * 0.5
		var by := 2.0 - 2.0 * _hover_t
		var rect := Rect2(bx, by, sz, sz)
		var bg := Color(0.038, 0.046, 0.060, lerpf(0.44, 0.72, _hover_t))
		draw_rect(rect, bg, true)
		var rim := Color(1.0, 1.0, 1.0, lerpf(0.16, 0.48, _hover_t)) if not is_coming_soon else Color(1.0, 1.0, 1.0, 0.10)
		draw_rect(rect, rim, false, 1.0)
		if _hover_t > 0.05:
			draw_rect(Rect2(bx, by, sz, 2.0), Color(accent_color.r, accent_color.g, accent_color.b, _hover_t), true)

		var c := Vector2(bx + sz * 0.5, by + sz * 0.5)
		var ic := Color(0.92, 0.94, 0.97, 0.86).lerp(accent_color, _hover_t * 0.75) if not is_coming_soon else Color(0.72, 0.74, 0.78, 0.45)
		if icon_kind == "grapple":
			draw_arc(c + Vector2(-6.0, 6.5), 2.2, 0.0, TAU, 12, ic, 1.5, true)
			draw_line(c + Vector2(-4.0, 4.5), c + Vector2(7.0, -6.5), ic, 1.7, true)
			draw_polyline(PackedVector2Array([c + Vector2(1.5, -1.5), c + Vector2(-4.0, -4.0), c + Vector2(-6.5, -8.0)]), ic, 1.5, true)
			draw_polyline(PackedVector2Array([c + Vector2(1.5, -1.5), c + Vector2(4.0, 4.0), c + Vector2(8.0, 6.5)]), ic, 1.5, true)
		elif icon_kind in ["arcane", "arcane_blast"]:
			_Kit.Poly.outline(self, PackedVector2Array([
				c + Vector2(0.0, -9.0), c + Vector2(9.0, 0.0), c + Vector2(0.0, 9.0), c + Vector2(-9.0, 0.0)
			]), ic, 1.5)
			draw_circle(c, 2.8, ic)
		elif icon_kind in ["barrier", "barrier_wall"]:
			draw_rect(Rect2(c.x - 9.0, c.y - 7.5, 18.0, 5.5), ic, true)
			draw_rect(Rect2(c.x - 9.0, c.y + 1.0, 8.2, 5.5), ic, true)
			draw_rect(Rect2(c.x + 0.8, c.y + 1.0, 8.2, 5.5), ic, true)
		else:
			draw_line(c + Vector2(-5.0, 0.0), c + Vector2(5.0, 0.0), ic, 1.6, true)
			draw_line(c + Vector2(0.0, -5.0), c + Vector2(0.0, 5.0), ic, 1.6, true)

		if f != null:
			var cap_r := Rect2(bx + sz - 15.0, by + sz - 12.0, 15.0, 12.0)
			draw_rect(cap_r, Color(0.03, 0.038, 0.052, 0.82), true)
			draw_rect(cap_r, Color(1.0, 1.0, 1.0, 0.18), false, 1.0)
			draw_string(f, Vector2(cap_r.position.x, cap_r.position.y + 9.5), key_text, HORIZONTAL_ALIGNMENT_CENTER, cap_r.size.x, 9, _Kit.COL_TEXT_PRIMARY)
			draw_string(f, Vector2(0.0, by + sz + 15.0), short_label, HORIZONTAL_ALIGNMENT_CENTER, size.x, 10, Color(0.0, 0.0, 0.0, 0.72))
			draw_string(f, Vector2(0.0, by + sz + 14.0), short_label, HORIZONTAL_ALIGNMENT_CENTER, size.x, 10, Color(0.92, 0.94, 0.97, 0.85))


## Bottom-Left Minimalist AAA Precision Health Readout (Battlefield / Modern Warfare style)
class PvZHealthGauge extends Control:
	const SLANT: float = 0.0

	var cjk_font: Font = null
	var current_hp: float = 100.0
	var trail_hp: float = 100.0
	var max_hp: float = 100.0
	var heal_pulse: float = 0.0
	var is_regenerating: bool = false
	var overshield_hp: float = 0.0
	var max_overshield_hp: float = 50.0

	func _ready() -> void:
		custom_minimum_size = Vector2(228.0, 48.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_values(cur: float, trail: float, mx: float, heal_p: float = -1.0, regen: bool = false) -> void:
		current_hp = clampf(cur, 0.0, maxf(1.0, mx))
		trail_hp = clampf(trail, 0.0, maxf(1.0, mx))
		max_hp = maxf(1.0, mx)
		if heal_p >= 0.0:
			heal_pulse = clampf(heal_p, 0.0, 1.0)
		is_regenerating = regen
		queue_redraw()

	func update_overshield(shield_val: float, max_shield_val: float = 50.0) -> void:
		overshield_hp = maxf(0.0, shield_val)
		max_overshield_hp = maxf(1.0, max_shield_val)
		queue_redraw()

	func _draw() -> void:
		if size.x < 40.0 or size.y < 20.0:
			return
		var ratio := current_hp / max_hp
		var trail_ratio := trail_hp / max_hp
		var regen_active := is_regenerating or (heal_pulse > 0.05 and current_hp > 0.0 and current_hp < max_hp)
		var pulse_wave := 0.62 + 0.38 * sin(Time.get_ticks_msec() * 0.011)
		var regen_alpha := clampf(maxf(heal_pulse, pulse_wave) if is_regenerating else heal_pulse, 0.0, 0.94)

		# Minimalist Crisp Typography + Ultra-Slim 6px Precision Health Bar (no bulky icon boxes!)
		var bx := 2.0
		var by := 31.0
		var bw := maxf(40.0, minf(204.0, size.x - 8.0))
		var bh := 6.0
		var bg_rect := Rect2(bx, by, bw, bh)
		draw_rect(Rect2(bx, by + 1.0, bw, bh), Color(0.0, 0.0, 0.0, 0.35), true)
		draw_rect(bg_rect, Color(0.04, 0.05, 0.068, 0.52), true)

		var fill_col := Color(0.94, 0.96, 0.98, 0.94)
		if ratio <= 0.28:
			var p := 0.78 + 0.22 * sin(Time.get_ticks_msec() * 0.018)
			fill_col = Color(_Kit.COL_CRIMSON.r, _Kit.COL_CRIMSON.g, _Kit.COL_CRIMSON.b, p)
		elif ratio <= 0.55:
			fill_col = _Kit.COL_AMBER

		var trail_w := bw * trail_ratio
		if trail_ratio > ratio + 0.005 and trail_w >= 1.5:
			draw_rect(Rect2(bx, by, trail_w, bh), Color(0.95, 0.55, 0.50, 0.62), true)

		var fw := bw * ratio
		if fw >= 1.5:
			draw_rect(Rect2(bx, by, fw, bh), fill_col, true)
			if regen_active:
				draw_rect(Rect2(bx, by, fw, bh), Color(0.26, 0.88, 0.58, 0.34 * regen_alpha), true)

		for q in range(1, 4):
			var nx := bx + bw * (float(q) * 0.25)
			draw_line(Vector2(nx, by), Vector2(nx, by + bh), Color(0.02, 0.03, 0.05, 0.52), 1.0, true)

		var bar_rim := Color(1.0, 1.0, 1.0, 0.16).lerp(Color(0.28, 0.90, 0.62, 0.68), regen_alpha * 0.7 if regen_active else 0.0)
		draw_rect(bg_rect, bar_rim, false, 1.0)

		# Kinetic Cyan Over-Shield Bar (when overshield > 0)
		if overshield_hp > 0.05:
			var os_y := by + bh + 3.0
			var os_h := 4.0
			var os_bg := Rect2(bx, os_y, bw, os_h)
			draw_rect(os_bg, Color(0.03, 0.06, 0.09, 0.54), true)
			var os_ratio := clampf(overshield_hp / max_overshield_hp, 0.0, 1.0)
			var os_w := bw * os_ratio
			if os_w >= 1.5:
				draw_rect(Rect2(bx, os_y, os_w, os_h), Color(0.24, 0.88, 1.0, 0.95), true)
			draw_rect(os_bg, Color(0.32, 0.92, 1.0, 0.42), false, 1.0)

		if cjk_font != null:
			var hp_str := "%d" % int(ceil(current_hp))
			var num_col := _Kit.COL_TEXT_PRIMARY if ratio > 0.28 else _Kit.COL_CRIMSON
			if regen_active:
				num_col = num_col.lerp(Color(0.45, 0.96, 0.70, 1.0), regen_alpha * 0.50)
			draw_string(cjk_font, Vector2(2.0, 24.5), hp_str, HORIZONTAL_ALIGNMENT_LEFT, 92.0, 27, Color(0.0, 0.0, 0.0, 0.65))
			draw_string(cjk_font, Vector2(2.0, 23.0), hp_str, HORIZONTAL_ALIGNMENT_LEFT, 92.0, 27, num_col)
			var num_w := cjk_font.get_string_size(hp_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 27).x
			var mx_x := 2.0 + num_w + 5.0
			var mx_str := "/ %d" % int(round(max_hp))
			draw_string(cjk_font, Vector2(mx_x, 23.5), mx_str, HORIZONTAL_ALIGNMENT_LEFT, 56.0, 12, Color(0.0, 0.0, 0.0, 0.55))
			draw_string(cjk_font, Vector2(mx_x, 22.5), mx_str, HORIZONTAL_ALIGNMENT_LEFT, 56.0, 12, Color(0.84, 0.87, 0.92, 0.62))
			var mx_w := cjk_font.get_string_size(mx_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			var tag_x := mx_x + maxf(28.0, mx_w) + 8.0
			if overshield_hp > 0.05:
				var os_txt := "+%d" % int(ceil(overshield_hp))
				draw_string(cjk_font, Vector2(tag_x, 23.5), os_txt, HORIZONTAL_ALIGNMENT_LEFT, 48.0, 13, Color(0.0, 0.0, 0.0, 0.72))
				draw_string(cjk_font, Vector2(tag_x, 22.5), os_txt, HORIZONTAL_ALIGNMENT_LEFT, 48.0, 13, Color(0.28, 0.92, 1.0, 0.98))
				tag_x += 36.0
			if regen_active:
				draw_string(cjk_font, Vector2(tag_x, 23.5), "+HP", HORIZONTAL_ALIGNMENT_LEFT, 44.0, 11, Color(0.0, 0.0, 0.0, 0.68 * regen_alpha))
				draw_string(cjk_font, Vector2(tag_x, 22.5), "+HP", HORIZONTAL_ALIGNMENT_LEFT, 44.0, 11, Color(0.32, 0.94, 0.66, regen_alpha))


## Sleek Top-Center [A] [B] [C] Domination Status Strip + Capture Bar
class DominationStripWidget extends Control:
	var cjk_font: Font = null
	var points_state: Array[Dictionary] = []
	var player_zone_status: Dictionary = {}
	var _anim_t: float = 0.0

	func _ready() -> void:
		custom_minimum_size = Vector2(224.0, 26.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_state(pts: Array, zone_status: Dictionary) -> void:
		points_state.clear()
		for p in pts:
			if p is Dictionary:
				points_state.append((p as Dictionary).duplicate())
		if points_state.is_empty():
			for cfg in _GameConfig.DOMINATION_POINTS:
				var fallback_id := str(cfg.get("id", "A"))
				points_state.append({
					"id": fallback_id,
					"name": fallback_id,
					"owner": -1,
					"capturing": -1,
					"progress": 0.0,
					"contested": false,
				})
		player_zone_status = zone_status.duplicate() if zone_status is Dictionary else {}
		var in_zone := bool(player_zone_status.get("in_zone", false))
		var target_h := 64.0 if in_zone else 26.0
		if absf(custom_minimum_size.y - target_h) > 0.5:
			custom_minimum_size.y = target_h
		queue_redraw()

	func _process(delta: float) -> void:
		if not is_visible_in_tree():
			return
		var any_contested := bool(player_zone_status.get("contested", false))
		for p in points_state:
			if bool(p.get("contested", false)):
				any_contested = true
				break
		if any_contested:
			_anim_t += delta
			queue_redraw()

	func _color_for_point(owner_team: int, cap_team: int, progress: float, contested: bool) -> Color:
		var neutral_col := Color(0.902, 0.827, 0.588, 1.0)
		var blue_col := Color(0.231, 0.510, 0.965, 1.0)
		var red_col := Color(0.937, 0.267, 0.267, 1.0)
		var amber_col := Color(0.961, 0.620, 0.043, 1.0)
		if contested:
			var pulse := 0.5 + 0.5 * sin(_anim_t * 8.0)
			return amber_col.lerp(Color(1.0, 0.86, 0.42, 1.0), pulse * 0.45)
		if owner_team == 0:
			return blue_col
		if owner_team == 1:
			return red_col
		if cap_team == 0 or progress > 0.02:
			return neutral_col.lerp(blue_col, clampf(absf(progress), 0.20, 0.95))
		if cap_team == 1 or progress < -0.02:
			return neutral_col.lerp(red_col, clampf(absf(progress), 0.20, 0.95))
		return neutral_col

	func _draw() -> void:
		if size.x < 120.0 or size.y < 22.0:
			return
		var f := cjk_font if cjk_font != null else get_theme_default_font()
		var cnt := mini(3, points_state.size())
		if cnt <= 0:
			return
		var bw := 42.0
		var bh := 22.0
		var gap := 8.0
		var total_w := float(cnt) * bw + float(cnt - 1) * gap
		var sx := (size.x - total_w) * 0.5
		for i in range(cnt):
			var pt := points_state[i]
			var pid := str(pt.get("id", "A"))
			var own := int(pt.get("owner", -1))
			var cap := int(pt.get("capturing", -1))
			var prog := float(pt.get("visual_progress", pt.get("progress", 0.0)))
			var contested := bool(pt.get("contested", false))
			var col := _color_for_point(own, cap, prog, contested)

			var bx := sx + float(i) * (bw + gap)
			var rect := Rect2(bx, 1.0, bw, bh)
			draw_rect(rect, Color(0.036, 0.044, 0.058, 0.72), true)
			draw_rect(rect, Color(col.r, col.g, col.b, 0.68), false, 1.2)
			draw_rect(Rect2(bx, 1.0, bw, 2.2), col, true)
			var prog_w := bw * clampf(absf(prog), 0.0, 1.0)
			if prog_w >= 1.5 and own == -1:
				draw_rect(Rect2(bx, 1.0 + bh - 2.0, prog_w, 2.0), col, true)
			if f != null:
				draw_string(f, Vector2(bx, 16.5), pid, HORIZONTAL_ALIGNMENT_CENTER, bw, 12, _Kit.COL_TEXT_PRIMARY)

		# Compact centered capture progress bar when local player is inside a zone
		if bool(player_zone_status.get("in_zone", false)) and size.y >= 54.0:
			var zid := str(player_zone_status.get("id", ""))
			var zname := str(player_zone_status.get("name", "")).replace(" / ", "/")
			var z_own := int(player_zone_status.get("owner", -1))
			var z_cap := int(player_zone_status.get("capturing", -1))
			var z_prog := float(player_zone_status.get("progress", 0.0))
			var z_cont := bool(player_zone_status.get("contested", false))
			var z_col := _color_for_point(z_own, z_cap, z_prog, z_cont)

			var bar_w := minf(212.0, size.x - 8.0)
			var bar_x := (size.x - bar_w) * 0.5
			var panel_r := Rect2(bar_x, 28.0, bar_w, 32.0)
			draw_rect(panel_r, Color(0.036, 0.044, 0.058, 0.74), true)
			draw_rect(panel_r, Color(z_col.r, z_col.g, z_col.b, 0.52), false, 1.0)
			if f != null:
				var base_lbl := zid if zid != "" else zname
				var lbl_txt := "争夺中 · %s" % base_lbl if z_cont else base_lbl
				draw_string(f, Vector2(bar_x + 6.0, 44.0), lbl_txt, HORIZONTAL_ALIGNMENT_CENTER, bar_w - 12.0, 11, _Kit.COL_TEXT_PRIMARY)

			var track_x := bar_x + 12.0
			var track_w := maxf(24.0, bar_w - 24.0)
			var track_y := 50.0
			var track_h := 4.5
			draw_rect(Rect2(track_x, track_y, track_w, track_h), Color(1.0, 1.0, 1.0, 0.14), true)
			var fill_w := track_w * clampf(absf(z_prog), 0.0, 1.0)
			if fill_w >= 1.5:
				draw_rect(Rect2(track_x, track_y, fill_w, track_h), z_col, true)


## Low-Profile Minimalist Smoked-Glass Tactical Skill Module
class PvZAbilitySlotWidget extends Control:
	var slot_id: String = "arcane_blast"
	var icon_kind: String = "arcane"
	var display_name: String = "奥术爆破"
	var key_text: String = "Q"
	var accent_color: Color = Color(0.84, 0.71, 0.43, 1.0)
	var cjk_font: Font = null

	var is_hero_center: bool = false
	var is_extensible_placeholder: bool = false
	var ready_ratio: float = 1.0
	var cooldown_seconds: float = 0.0
	var is_active: bool = false
	var is_locked: bool = false
	var charges: int = -1
	var max_charges: int = 0
	var micro_tag: String = ""

	func _ready() -> void:
		custom_minimum_size = Vector2(64.0, 88.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if size.x < 24.0 or size.y < 24.0:
			return
		var badge_sz := 48.0
		var cx := size.x * 0.5
		var top_y := 18.0
		var cy := top_y + badge_sz * 0.5
		var half := badge_sz * 0.5

		var usable := (not is_extensible_placeholder) and (ready_ratio >= 0.995 if max_charges <= 1 else (charges > 0))
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.008)

		var tag_str := micro_tag
		if tag_str != "" and cjk_font != null:
			var tw := clampf(float(tag_str.length()) * 8.5 + 10.0, 36.0, size.x + 12.0)
			var tx := cx - tw * 0.5
			var ty := top_y - 16.0
			draw_string(cjk_font, Vector2(tx, ty + 11.5), tag_str, HORIZONTAL_ALIGNMENT_CENTER, tw, 10, Color(0.0, 0.0, 0.0, 0.75))
			draw_string(cjk_font, Vector2(tx, ty + 10.5), tag_str, HORIZONTAL_ALIGNMENT_CENTER, tw, 10, accent_color if is_active else _Kit.COL_TEXT_PRIMARY)

		var rect := Rect2(cx - half, top_y, badge_sz, badge_sz)
		var bg := Color(0.036, 0.044, 0.058, 0.48)
		if is_active:
			bg = Color(accent_color.r * 0.24 + 0.04, accent_color.g * 0.22 + 0.04, accent_color.b * 0.18 + 0.05, 0.68)
		elif not usable:
			bg = Color(0.025, 0.030, 0.040, 0.42)
		draw_rect(rect, bg, true)

		if is_active:
			draw_rect(Rect2(cx - half, top_y, badge_sz, 2.0), Color(accent_color.r, accent_color.g, accent_color.b, 0.75 + 0.25 * pulse), true)

		if not is_extensible_placeholder and ready_ratio < 0.995:
			var rem := clampf(1.0 - ready_ratio, 0.0, 1.0)
			var dark_h := badge_sz * rem
			if dark_h > 2.0:
				draw_rect(Rect2(cx - half + 1.0, top_y + 1.0, badge_sz - 2.0, maxf(1.5, dark_h - 1.0)), Color(0.02, 0.025, 0.036, 0.56), true)
			var line_y := top_y + dark_h
			if line_y > top_y + 3.0 and line_y < top_y + badge_sz - 3.0:
				draw_line(Vector2(cx - half + 2.0, line_y), Vector2(cx + half - 2.0, line_y), Color(accent_color.r, accent_color.g, accent_color.b, 0.65), 1.2, true)

		var icon_c := Vector2(cx, cy - (2.0 if max_charges > 1 else 0.0))
		var icon_col := accent_color if (is_active or is_locked) else (Color(0.94, 0.96, 0.98, 0.88) if usable else Color(0.60, 0.64, 0.70, 0.40))
		if icon_kind == "grapple":
			_draw_grapple_icon(icon_c, icon_col)
		elif icon_kind in ["arcane", "arcane_blast", "demolition_bomb"]:
			_draw_arcane_icon(icon_c, icon_col, is_active)
		elif icon_kind in ["barrier", "barrier_wall"]:
			_draw_barrier_icon(icon_c, icon_col)
		elif is_extensible_placeholder or icon_kind in ["plus", "extensible", "extensible_slot"]:
			_draw_extensible_icon(icon_c, _Kit.COL_TEXT_MUTED)
		else:
			draw_arc(icon_c, 10.0, 0.0, TAU, 6, icon_col, 1.6, true)
			draw_circle(icon_c, 3.0, icon_col)

		if not is_extensible_placeholder and cooldown_seconds > 0.08 and (max_charges <= 1 or charges <= 0) and cjk_font != null:
			var cd_txt := "%.1f" % cooldown_seconds
			draw_string(cjk_font, Vector2(cx - half, cy + 5.5), cd_txt, HORIZONTAL_ALIGNMENT_CENTER, badge_sz, 13, Color(0.0, 0.0, 0.0, 0.85))
			draw_string(cjk_font, Vector2(cx - half, cy + 4.5), cd_txt, HORIZONTAL_ALIGNMENT_CENTER, badge_sz, 13, _Kit.COL_TEXT_PRIMARY)

		if max_charges > 1 and not is_extensible_placeholder:
			var pip_w := 12.0
			var pip_gap := 4.0
			var tot_w := float(max_charges) * pip_w + float(max_charges - 1) * pip_gap
			var px := cx - tot_w * 0.5
			var py := top_y + badge_sz - 6.0
			for i in range(max_charges):
				var p_col := (accent_color if is_active else Color(0.95, 0.96, 0.98, 0.85)) if i < charges else Color(1.0, 1.0, 1.0, 0.16)
				draw_rect(Rect2(px + float(i) * (pip_w + pip_gap), py, pip_w, 2.2), p_col, true)

		var rim_col := Color(1.0, 1.0, 1.0, 0.16)
		var rim_w := 1.0
		if is_active:
			rim_col = Color(accent_color.r, accent_color.g, accent_color.b, 0.88)
			rim_w = 1.4
		elif usable:
			rim_col = Color(1.0, 1.0, 1.0, 0.24)
		draw_rect(rect, rim_col, false, rim_w)

		# Clean whispered keycap indicator below tile
		var kw := maxf(22.0, float(key_text.length()) * 6.5 + 10.0)
		var kh := 15.0
		var kx := cx - kw * 0.5
		var ky := top_y + badge_sz + 5.0
		var cap_rect := Rect2(kx, ky, kw, kh)
		draw_rect(cap_rect, Color(0.94, 0.96, 0.98, 0.92) if is_active else Color(0.036, 0.044, 0.058, 0.54), true)
		draw_rect(cap_rect, Color(1.0, 1.0, 1.0, 0.45) if is_active else Color(1.0, 1.0, 1.0, 0.14), false, 1.0)
		if cjk_font != null:
			var kcol := _Kit.COL_DARK_INK if is_active else Color(0.88, 0.91, 0.96, 0.86)
			draw_string(cjk_font, Vector2(kx, ky + 11.2), key_text, HORIZONTAL_ALIGNMENT_CENTER, kw, 10, kcol)

	func _draw_grapple_icon(c: Vector2, col: Color) -> void:
		var base := c + Vector2(-8.0, 9.5)
		var hub := c + Vector2(2.5, -2.5)
		var tip := c + Vector2(9.5, -9.5)
		draw_arc(base, 2.5, 0.0, TAU, 12, col, 1.6, true)
		draw_line(base + Vector2(1.8, -1.8), tip, col, 1.8, true)
		_Kit.Poly.safe_fill(self, PackedVector2Array([tip, tip + Vector2(-4.5, 1.4), tip + Vector2(-1.4, 4.5)]), col)
		draw_polyline(PackedVector2Array([hub, hub + Vector2(-6.0, -3.5), hub + Vector2(-8.5, -8.5)]), col, 1.6, true)
		draw_polyline(PackedVector2Array([hub, hub + Vector2(3.5, 6.0), hub + Vector2(8.5, 8.5)]), col, 1.6, true)

	func _draw_arcane_icon(c: Vector2, col: Color, active_glow: bool) -> void:
		var r1 := 10.5
		if active_glow:
			draw_circle(c, r1 * 0.65, Color(col.r, col.g, col.b, 0.20))
		_Kit.Poly.outline(self, PackedVector2Array([
			c + Vector2(0.0, -r1), c + Vector2(r1, 0.0), c + Vector2(0.0, r1), c + Vector2(-r1, 0.0)
		]), col, 1.6)
		for dir: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			draw_line(c + dir * (r1 + 1.2), c + dir * (r1 + 3.8), col, 1.4, true)
		draw_circle(c, 3.0, col)

	func _draw_barrier_icon(c: Vector2, col: Color) -> void:
		draw_rect(Rect2(c.x - 10.0, c.y - 8.0, 20.0, 5.5), col, true)
		draw_rect(Rect2(c.x - 10.0, c.y - 0.5, 9.0, 5.5), col, true)
		draw_rect(Rect2(c.x + 1.0, c.y - 0.5, 9.0, 5.5), col, true)
		draw_rect(Rect2(c.x - 10.0, c.y + 7.0, 20.0, 2.2), Color(col.r, col.g, col.b, 0.55), true)

	func _draw_extensible_icon(c: Vector2, col: Color) -> void:
		draw_line(c + Vector2(-6.0, 0.0), c + Vector2(6.0, 0.0), col, 1.8, true)
		draw_line(c + Vector2(0.0, -6.0), c + Vector2(0.0, 6.0), col, 1.8, true)


## Bottom-Right Minimalist Weapon Silhouette + Slim Precision Ammo Bar
class PvZWeaponGauge extends Control:
	const SLANT: float = 0.0

	var weapon_id: String = "rifle"
	var mag_ratio: float = 1.0
	var is_skill_mode: bool = false
	var is_wall_mode: bool = false
	var is_low: bool = false
	var is_empty: bool = false

	func _ready() -> void:
		custom_minimum_size = Vector2(186.0, 32.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_state(w_id: String, ratio: float, skill_mode: bool, low: bool, empty: bool, wall_mode: bool = false) -> void:
		weapon_id = w_id
		mag_ratio = clampf(ratio, 0.0, 1.0)
		is_skill_mode = skill_mode
		is_wall_mode = wall_mode
		is_low = low
		is_empty = empty
		queue_redraw()

	func _draw() -> void:
		if size.x < 40.0 or size.y < 18.0:
			return
		var icon_col := _Kit.COL_AMBER if is_skill_mode else (_Kit.COL_CYAN if is_wall_mode else Color(0.94, 0.96, 0.98, 0.80))
		var ic := Vector2(size.x - 32.0, 10.0)
		if is_skill_mode:
			draw_arc(ic, 7.0, 0.0, TAU, 16, icon_col, 1.4, true)
			draw_circle(ic, 3.0, icon_col)
		elif is_wall_mode:
			draw_rect(Rect2(ic.x - 10.0, ic.y - 6.0, 20.0, 4.5), icon_col, true)
			draw_rect(Rect2(ic.x - 10.0, ic.y + 0.5, 9.0, 4.5), icon_col, true)
			draw_rect(Rect2(ic.x + 1.0, ic.y + 0.5, 9.0, 4.5), icon_col, true)
		elif weapon_id == "sniper" or weapon_id == "shotgun":
			# Crisp precision scoped sniper rifle vector silhouette
			_Kit.Poly.safe_fill(self, PackedVector2Array([
				ic + Vector2(-34.0, -1.2), ic + Vector2(14.0, -1.2), ic + Vector2(26.0, 0.5),
				ic + Vector2(26.0, 5.8), ic + Vector2(14.0, 4.2), ic + Vector2(8.0, 2.4),
				ic + Vector2(4.0, 8.0), ic + Vector2(0.5, 7.6), ic + Vector2(2.5, 2.4),
				ic + Vector2(-14.0, 2.4), ic + Vector2(-14.0, 0.8), ic + Vector2(-34.0, 0.8),
			]), icon_col)
			# Mounted sniper scope tube & lens bell
			draw_rect(Rect2(ic.x - 12.0, ic.y - 5.8, 17.0, 2.6), icon_col, true)
			draw_rect(Rect2(ic.x - 15.0, ic.y - 6.4, 3.8, 3.8), icon_col, true)
			draw_line(ic + Vector2(-8.0, -3.2), ic + Vector2(-8.0, -1.2), icon_col, 1.4, true)
			draw_line(ic + Vector2(1.0, -3.2), ic + Vector2(1.0, -1.2), icon_col, 1.4, true)
		else:
			_Kit.Poly.safe_fill(self, PackedVector2Array([
				ic + Vector2(-27.0, -1.6), ic + Vector2(17.0, -1.6), ic + Vector2(24.0, -3.2),
				ic + Vector2(25.0, 4.0), ic + Vector2(14.0, 3.0), ic + Vector2(9.0, 3.0),
				ic + Vector2(6.0, 8.5), ic + Vector2(2.0, 8.5), ic + Vector2(4.0, 3.0),
				ic + Vector2(-3.0, 3.0), ic + Vector2(-5.5, 9.5), ic + Vector2(-10.0, 8.5),
				ic + Vector2(-8.0, 2.2), ic + Vector2(-19.0, 2.2), ic + Vector2(-19.0, 0.4),
				ic + Vector2(-27.0, 0.4),
			]), icon_col)

		var bx := 12.0
		var by := 23.0
		var bw := size.x - 16.0
		var bh := 4.5
		var bg_rect := Rect2(bx, by, bw, bh)
		draw_rect(bg_rect, Color(0.04, 0.05, 0.068, 0.50), true)

		var fill_col := Color(0.94, 0.96, 0.98, 0.92)
		if is_skill_mode:
			fill_col = _Kit.COL_AMBER
		elif is_wall_mode:
			fill_col = _Kit.COL_CYAN
		elif is_empty:
			fill_col = _Kit.COL_CRIMSON
		elif is_low:
			fill_col = _Kit.COL_AMBER

		var fw := bw * mag_ratio
		if fw >= 1.5:
			var fx := bx + (bw - fw)
			draw_rect(Rect2(fx, by, fw, bh), fill_col, true)
		draw_rect(bg_rect, Color(1.0, 1.0, 1.0, 0.14), false, 1.0)


## Center Tactical Reticle
class TacticalReticleLayer extends Control:
	var cjk_font: Font = null
	var spread_px: float = 0.0
	var is_ads: bool = false
	var active_weapon_id: String = "rifle"
	var sniper_scope_blend: float = 0.0
	var is_skill_mode: bool = false
	var is_wall_mode: bool = false
	var wall_mode_label: String = "竖直墙"
	var wall_pitch_deg: float = 0.0
	var wall_distance_m: float = 3.0
	var wall_charges: int = 2
	var skill_range_m: float = -1.0
	var skill_charges: int = 2

	var grapple_locked: bool = false
	var grapple_pulling: bool = false
	var grapple_distance: float = 0.0
	var move_speed: float = 0.0
	var speedline_intensity: float = 0.0
	var speedline_time: float = 0.0
	var arcane_sigil_angle: float = 0.0
	var arcane_focus_blend: float = 0.0

	var key_grapple: String = "E"
	var key_jump: String = "Space"
	var key_aim: String = "右键"

	var hitmarker_timer: float = 0.0
	var hitmarker_color: Color = Color.WHITE
	var hitmarker_scale: float = 1.0
	var hitmarker_label: String = ""

	var damage_arcs: Array[Dictionary] = []
	var player_pos: Vector3 = Vector3.ZERO
	var player_yaw: float = PI

	var _redraw_dirty: bool = true
	var _prev_ads: bool = false
	var _prev_weapon_id: String = "rifle"
	var _prev_scope_blend: float = 0.0
	var _prev_skill_mode: bool = false
	var _prev_wall_mode: bool = false
	var _prev_wall_label: String = "竖直墙"
	var _prev_wall_pitch: float = 0.0
	var _prev_wall_dist: float = 3.0
	var _prev_wall_charges: int = 2
	var _prev_skill_range: float = -1.0
	var _prev_skill_charges: int = 2
	var _prev_grapple_locked: bool = false
	var _prev_grapple_pulling: bool = false
	var _prev_grapple_dist: float = 0.0

	func _process(delta: float) -> void:
		if not is_visible_in_tree():
			return
		var dirty: bool = _redraw_dirty
		if spread_px > 0.02:
			spread_px = lerpf(spread_px, 0.0, clampf(delta * 10.0, 0.0, 1.0))
			if spread_px <= 0.02:
				spread_px = 0.0
			dirty = true
		if hitmarker_timer > 0.0:
			hitmarker_timer = maxf(hitmarker_timer - delta, 0.0)
			dirty = true
		var target_sl := 0.0
		if (grapple_pulling and move_speed > 14.0) or move_speed > 14.0:
			target_sl = clampf(0.46 + (move_speed - 14.0) / 16.0, 0.44, 0.95)
		if absf(speedline_intensity - target_sl) > 0.004 or speedline_intensity > 0.005:
			speedline_intensity = lerpf(speedline_intensity, target_sl, clampf(delta * (10.0 if target_sl > speedline_intensity else 5.5), 0.0, 1.0))
			if speedline_intensity <= 0.005 and target_sl <= 0.005:
				speedline_intensity = 0.0
			else:
				speedline_time += delta * (14.0 + move_speed * 0.45)
			dirty = true
		if is_skill_mode:
			arcane_focus_blend = lerpf(arcane_focus_blend, 1.0 if is_ads else 0.0, clampf(delta * 11.0, 0.0, 1.0))
			arcane_sigil_angle = fmod(arcane_sigil_angle + delta * lerpf(0.72, 1.82, arcane_focus_blend), TAU)
			dirty = true
		elif arcane_focus_blend > 0.004:
			arcane_focus_blend = lerpf(arcane_focus_blend, 0.0, clampf(delta * 10.0, 0.0, 1.0))
			if arcane_focus_blend <= 0.004:
				arcane_focus_blend = 0.0
			dirty = true
		if not damage_arcs.is_empty():
			var i := damage_arcs.size() - 1
			while i >= 0:
				damage_arcs[i]["timer"] = float(damage_arcs[i]["timer"]) - delta
				if float(damage_arcs[i]["timer"]) <= 0.0:
					damage_arcs.remove_at(i)
				i -= 1
			dirty = true

		if (
			_prev_ads != is_ads
			or _prev_weapon_id != active_weapon_id
			or absf(_prev_scope_blend - sniper_scope_blend) > 0.002
			or _prev_skill_mode != is_skill_mode
			or _prev_wall_mode != is_wall_mode
			or _prev_wall_label != wall_mode_label
			or absf(_prev_wall_pitch - wall_pitch_deg) > 0.5
			or absf(_prev_wall_dist - wall_distance_m) > 0.05
			or _prev_wall_charges != wall_charges
			or absf(_prev_skill_range - skill_range_m) > 0.2
			or _prev_skill_charges != skill_charges
			or _prev_grapple_locked != grapple_locked
			or _prev_grapple_pulling != grapple_pulling
			or absf(_prev_grapple_dist - grapple_distance) > 0.2
		):
			_prev_ads = is_ads
			_prev_weapon_id = active_weapon_id
			_prev_scope_blend = sniper_scope_blend
			_prev_skill_mode = is_skill_mode
			_prev_wall_mode = is_wall_mode
			_prev_wall_label = wall_mode_label
			_prev_wall_pitch = wall_pitch_deg
			_prev_wall_dist = wall_distance_m
			_prev_wall_charges = wall_charges
			_prev_skill_range = skill_range_m
			_prev_skill_charges = skill_charges
			_prev_grapple_locked = grapple_locked
			_prev_grapple_pulling = grapple_pulling
			_prev_grapple_dist = grapple_distance
			dirty = true

		if dirty:
			_redraw_dirty = false
			queue_redraw()

	func _draw() -> void:
		if size.x < 4.0 or size.y < 4.0:
			return
		var c := size * 0.5
		if speedline_intensity > 0.02:
			_draw_grapple_speedlines(c)
		_draw_damage_arcs(c)
		if is_skill_mode:
			_draw_skill_crosshair(c)
		elif is_wall_mode:
			_draw_wall_crosshair(c)
		elif sniper_scope_blend > 0.06:
			_draw_sniper_scope_overlay(c, sniper_scope_blend)
		else:
			_draw_weapon_crosshair(c)
		_draw_grapple_diamond(c)
		_draw_hitmarker(c)

	func _draw_sniper_scope_overlay(c: Vector2, alpha_t: float) -> void:
		var a: float = clampf(alpha_t, 0.0, 1.0)
		var r: float = minf(size.x, size.y) * 0.435
		if r < 60.0:
			return
		# 1. Crisp circular optical blackout surround (outer frame bands + polygon ring for zero leak!)
		var mask_col := Color(0.014, 0.016, 0.022, 0.96 * a)
		var segs: int = 64
		var far_r: float = c.length() + 40.0
		for i in range(segs):
			var a0: float = float(i) / float(segs) * TAU
			var a1: float = float(i + 1) / float(segs) * TAU
			var p_in0 := c + Vector2(cos(a0), sin(a0)) * r
			var p_in1 := c + Vector2(cos(a1), sin(a1)) * r
			var p_out0 := c + Vector2(cos(a0), sin(a0)) * far_r
			var p_out1 := c + Vector2(cos(a1), sin(a1)) * far_r
			_Kit.Poly.safe_fill(self, PackedVector2Array([p_in0, p_out0, p_out1, p_in1]), mask_col)

		# Subtle optical edge vignette & precision machined housing ring
		draw_arc(c, r - 3.5, 0.0, TAU, 64, Color(0.02, 0.03, 0.04, 0.45 * a), 7.0, true)
		draw_arc(c, r, 0.0, TAU, 64, Color(0.18, 0.21, 0.26, 0.90 * a), 2.4, true)
		draw_arc(c, r + 2.5, 0.0, TAU, 64, Color(0.04, 0.05, 0.07, 0.95 * a), 3.0, true)

		# 2. Precision Black Duplex Posts + Ultra-Fine Hairline Mil-Dot Stadia
		var heavy_col := Color(0.03, 0.035, 0.045, 0.94 * a)
		var fine_col := Color(0.05, 0.06, 0.08, 0.88 * a)
		var fine_hi := Color(0.88, 0.92, 0.96, 0.34 * a)
		var post_start: float = r * 0.46
		# Thick outer duplex posts (Left, Right, Bottom)
		draw_line(c + Vector2(-r, 0.0), c + Vector2(-post_start, 0.0), heavy_col, 3.6, true)
		draw_line(c + Vector2(post_start, 0.0), c + Vector2(r, 0.0), heavy_col, 3.6, true)
		draw_line(c + Vector2(0.0, post_start), c + Vector2(0.0, r), heavy_col, 3.6, true)
		# Razor-thin full-span optical crosshair hairs with subtle light edge so visible on dark shadows too
		draw_line(c + Vector2(-post_start, 0.0), c + Vector2(post_start, 0.0), fine_hi, 2.0, true)
		draw_line(c + Vector2(-post_start, 0.0), c + Vector2(post_start, 0.0), fine_col, 1.1, true)
		draw_line(c + Vector2(0.0, -r * 0.92), c + Vector2(0.0, post_start), fine_hi, 2.0, true)
		draw_line(c + Vector2(0.0, -r * 0.92), c + Vector2(0.0, post_start), fine_col, 1.1, true)

		# Mil-Dot calibrated windage & bullet-drop stadia ticks
		var step: float = r * 0.085
		for k in range(1, 5):
			var d: float = float(k) * step
			var tw: float = 4.2 if (k % 2 == 0) else 2.6
			# Horizontal windage marks
			draw_line(c + Vector2(-d, -tw), c + Vector2(-d, tw), fine_col, 1.2, true)
			draw_line(c + Vector2(d, -tw), c + Vector2(d, tw), fine_col, 1.2, true)
			# Vertical elevation/holdover marks (wider descending ladder on lower stadia)
			draw_line(c + Vector2(-tw, -d), c + Vector2(tw, -d), fine_col, 1.2, true)
			var b_tw: float = 3.5 + float(k) * 2.2
			draw_line(c + Vector2(-b_tw, d), c + Vector2(b_tw, d), fine_col, 1.3, true)

		# Illuminated 2px ruby-red precision center dot
		draw_circle(c, 2.6, Color(0.95, 0.14, 0.16, 0.35 * a))
		draw_circle(c, 1.5, Color(1.0, 0.24, 0.22, 0.98 * a))

		# Minimalist magnification readout tucked cleanly at lower-right inner edge
		if cjk_font != null and a > 0.45:
			var mag_pos := c + Vector2(r * 0.46, r * 0.60)
			draw_string(cjk_font, mag_pos, "4.0×", HORIZONTAL_ALIGNMENT_LEFT, 56.0, 11, Color(0.86, 0.90, 0.96, 0.72 * a))

	func _draw_grapple_speedlines(c: Vector2) -> void:
		var max_r := c.length()
		if max_r < 16.0:
			return
		for idx in range(26):
			var base_ang := float(idx) * TAU / 26.0
			var ang := base_ang + sin(float(idx) * 19.7 + floor(speedline_time * 0.7)) * 0.032
			var dir := Vector2(cos(ang), sin(ang))
			var phase := fmod(speedline_time * 0.45 + float(idx) * 0.37, 1.0)
			var inner_frac := clampf(lerpf(0.68, 0.84, phase) - speedline_intensity * 0.02, 0.66, 0.90)
			var outer_frac := clampf(inner_frac + 0.14 + speedline_intensity * 0.12, inner_frac + 0.06, 1.04)
			var alpha := speedline_intensity * (0.22 + 0.36 * (1.0 - phase))
			draw_line(c + dir * (max_r * inner_frac), c + dir * (max_r * outer_frac), Color(0.95, 0.98, 1.0, alpha), 1.3 + speedline_intensity * 1.0, true)

	func _draw_weapon_crosshair(c: Vector2) -> void:
		if is_ads:
			draw_circle(c, 3.2, Color(0.0, 0.0, 0.0, 0.86))
			draw_circle(c, 2.1, Color(0.24, 0.98, 0.50, 0.98))
			draw_circle(c, 1.0, Color(0.98, 1.0, 0.98, 1.0))
			return
		var gap := 7.5 + spread_px
		var arm := 9.5
		var col := Color(0.98, 0.99, 1.0, 0.95)
		var outline := Color(0.0, 0.0, 0.0, 0.72)
		draw_circle(c, 2.2, outline)
		draw_circle(c, 1.3, col)
		for dir: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
			draw_line(c + dir * gap, c + dir * (gap + arm), outline, 3.2, true)
			draw_line(c + dir * gap, c + dir * (gap + arm), col, 1.6, true)

	func _draw_skill_crosshair(c: Vector2) -> void:
		var f := arcane_focus_blend
		var outer_r := lerpf(28.0, 17.5, f)
		var inner_r := lerpf(17.0, 10.0, f)
		var has_charge := skill_charges > 0
		var col_main := _Kit.COL_IVORY if has_charge else _Kit.COL_CRIMSON
		var col_gold := _Kit.COL_GOLD_BRIGHT if has_charge else _Kit.COL_CRIMSON
		var dark := Color(0.0, 0.0, 0.0, 0.68)
		var arc_span := lerpf(0.94, 1.22, f)
		for idx in range(4):
			var a0 := arcane_sigil_angle + float(idx) * (PI * 0.5) - arc_span * 0.5
			var a1 := a0 + arc_span
			draw_arc(c, outer_r, a0, a1, 14, dark, 3.2, true)
			draw_arc(c, outer_r, a0, a1, 14, col_main.lerp(col_gold, 0.45 + f * 0.45), 1.7, true)
			var mid_a := (a0 + a1) * 0.5
			var dir_m := Vector2(cos(mid_a), sin(mid_a))
			draw_line(c + dir_m * (outer_r - 3.0), c + dir_m * (outer_r + 4.0), col_gold, 1.5, true)
		var inv_a := -arcane_sigil_angle * 1.2
		var pts := PackedVector2Array()
		for k in range(5):
			var ka := inv_a + float(k) * (PI * 0.5)
			pts.append(c + Vector2(cos(ka), sin(ka)) * inner_r)
		draw_polyline(pts, dark, 2.4, true)
		draw_polyline(pts, col_gold, 1.35, true)
		var d_r := lerpf(4.0, 3.0, f)
		var d_pts := PackedVector2Array([
			c + Vector2(0.0, -d_r), c + Vector2(d_r, 0.0), c + Vector2(0.0, d_r), c + Vector2(-d_r, 0.0), c + Vector2(0.0, -d_r),
		])
		draw_polyline(d_pts, dark, 2.8, true)
		draw_polyline(d_pts, col_gold, 1.6, true)
		draw_circle(c, 1.5, Color(1.0, 1.0, 1.0, 1.0))
		if cjk_font != null and skill_range_m > 0.5:
			var range_txt := ("聚能 %.0fm" if is_ads else "%.0fm") % skill_range_m
			var tp := c + Vector2(-60.0, outer_r + 17.0)
			draw_string(cjk_font, tp + Vector2(0.0, 1.0), range_txt, HORIZONTAL_ALIGNMENT_CENTER, 120.0, 11, Color(0.0, 0.0, 0.0, 0.80))
			draw_string(cjk_font, tp, range_txt, HORIZONTAL_ALIGNMENT_CENTER, 120.0, 11, col_gold if is_ads else col_main)

	func _draw_wall_crosshair(c: Vector2) -> void:
		var has_charge := wall_charges > 0
		var col := _Kit.COL_CYAN if has_charge else _Kit.COL_CRIMSON
		var dark := Color(0.0, 0.0, 0.0, 0.62)
		var w := 18.0
		var h := 12.0
		# Minimalist architectural alignment frame + tilt indicator
		for sx: float in [-1.0, 1.0]:
			for sy: float in [-1.0, 1.0]:
				var corner := c + Vector2(sx * w, sy * h)
				var pts := PackedVector2Array([
					corner + Vector2(-sx * 6.0, 0.0), corner, corner + Vector2(0.0, -sy * 5.0)
				])
				draw_polyline(pts, dark, 2.8, true)
				draw_polyline(pts, col, 1.4, true)
		draw_circle(c, 1.6, Color(1.0, 1.0, 1.0, 0.96))
		if cjk_font != null:
			var info_txt := "%s · %s切换" % [wall_mode_label, key_aim]
			var tp := c + Vector2(-80.0, h + 18.0)
			draw_string(cjk_font, tp + Vector2(0.0, 1.0), info_txt, HORIZONTAL_ALIGNMENT_CENTER, 160.0, 11, Color(0.0, 0.0, 0.0, 0.78))
			draw_string(cjk_font, tp, info_txt, HORIZONTAL_ALIGNMENT_CENTER, 160.0, 11, col)

	func _draw_grapple_diamond(c: Vector2) -> void:
		if is_skill_mode or is_wall_mode or (is_ads and not grapple_pulling):
			return
		if not grapple_locked and not grapple_pulling:
			return
		var col := _Kit.COL_AMBER if grapple_pulling else Color(0.76, 0.88, 0.96, 0.85)
		var r := 12.0 if grapple_pulling else 15.0
		var pts := PackedVector2Array([
			c + Vector2(0.0, -r), c + Vector2(r, 0.0), c + Vector2(0.0, r), c + Vector2(-r, 0.0), c + Vector2(0.0, -r),
		])
		draw_polyline(pts, Color(0.0, 0.0, 0.0, 0.52), 2.4, true)
		draw_polyline(pts, col, 1.3, true)
		if cjk_font != null:
			var txt := "牵引 · %s松开" % key_jump if grapple_pulling else "%.0fm [%s]" % [grapple_distance, key_grapple]
			var tp := c + Vector2(-70.0, -r - 7.0)
			draw_string(cjk_font, tp + Vector2(0.0, 1.0), txt, HORIZONTAL_ALIGNMENT_CENTER, 140.0, 10, Color(0.0, 0.0, 0.0, 0.72))
			draw_string(cjk_font, tp, txt, HORIZONTAL_ALIGNMENT_CENTER, 140.0, 10, col)

	func _draw_hitmarker(c: Vector2) -> void:
		if hitmarker_timer <= 0.0:
			return
		var a := clampf(hitmarker_timer / 0.16, 0.0, 1.0)
		var col := Color(hitmarker_color.r, hitmarker_color.g, hitmarker_color.b, a)
		var inner := 5.0 * hitmarker_scale
		var outer := 14.0 * hitmarker_scale
		for sx: float in [-1.0, 1.0]:
			for sy: float in [-1.0, 1.0]:
				var d := Vector2(sx, sy).normalized()
				draw_line(c + d * inner, c + d * outer, Color(0.0, 0.0, 0.0, a * 0.80), 3.6, true)
				draw_line(c + d * inner, c + d * outer, col, 2.0, true)
		if hitmarker_label != "" and cjk_font != null:
			var tp := c + Vector2(-60.0, -26.0)
			draw_string(cjk_font, tp + Vector2(0.0, 1.0), hitmarker_label, HORIZONTAL_ALIGNMENT_CENTER, 120.0, 12, Color(0.0, 0.0, 0.0, a * 0.80))
			draw_string(cjk_font, tp, hitmarker_label, HORIZONTAL_ALIGNMENT_CENTER, 120.0, 12, col)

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
			var angle := atan2(-to_src.dot(fwd), to_src.dot(right))
			var t := clampf(float(entry["timer"]) / float(entry["duration"]), 0.0, 1.0)
			draw_arc(c, arc_r, angle - 0.34, angle + 0.34, 20, Color(0.94, 0.24, 0.22, t * 0.92), 5.8, true)


@export var auto_quit_on_button: bool = true

var _cjk_font: Font = null
var _root: Control = null
var _theme: Theme = null

# Selected match config state (Quick Deploy defaults to FFA)
var _selected_mode: String = "ffa"
var _selected_bots: int = 5
var _selected_difficulty: String = "normal"
var _selected_target_kills: int = 25
var _selected_graphics: String = "high"

# Selector button groups & Minimalist Sliders
var _mode_buttons: Dictionary = {}
var _bot_buttons: Dictionary = {}
var _diff_buttons: Dictionary = {}
var _kills_buttons: Dictionary = {}
var _gfx_buttons: Dictionary = {}
var _pause_gfx_buttons: Dictionary = {}
var _sp_bots_slider: _Kit.MinimalSlider = null
var _sp_diff_slider: _Kit.MinimalSlider = null
var _sp_target_slider: _Kit.MinimalSlider = null
var _sp_gfx_slider: _Kit.MinimalSlider = null
var _pause_gfx_slider: _Kit.MinimalSlider = null
var _pause_mute_toggle: _Kit.MinimalToggleRow = null
var _pause_window_toggle: _Kit.MinimalToggleRow = null

# Top-level UI layers
var _menu_root: Control = null
var _combat_root: Control = null
var _scoreboard_root: Control = null
var _pause_root: Control = null
var _result_root: Control = null
var _keybind_panel: KeybindPanelScript = null
var _lobby_panel: LobbyPanelScript = null

# New AAA Homepage & Sub-Screen Containers
var _home_overlay: Control = null
var _home_medallion_box: HBoxContainer = null
var _subscreen_root: Control = null
var _sub_nav_tabs: Dictionary = {}
var _singleplayer_view: VBoxContainer = null
var _loadout_view: VBoxContainer = null
var _loadout_weapon_cards: Dictionary = {}
var _loadout_skill_box: VBoxContainer = null
var _loadout_grapple_card: ShowcaseGearCard = null
var _active_menu_tab: String = "home" # "home" | "single" | "host" | "join" | "loadout"
var _active_preview_mode: String = "rifle"

# Top-Right Octagonal Icon Utility Dock & Pause Mirror Controls
var _quick_window_btn: _Kit.OctIconButton = null
var _quick_mute_btn: _Kit.OctIconButton = null
var _pause_window_btn: _Kit.KineticButton = null
var _pause_menu_btn: _Kit.KineticButton = null
var _sandbox_pause_row: HBoxContainer = null
var _sandbox_controls_visible: bool = false
var _is_windowed_mode: bool = true
var _is_muted_state: bool = false

# Active combat HUD widgets
var _reticle: TacticalReticleLayer = null
var _minimap: MinimapScript = null
var _damage_vignette: ColorRect = null
var _debris_banner: PanelContainer = null
var _debris_banner_label: Label = null
var _wing_stress_banner: PanelContainer = null
var _wing_stress_banner_label: Label = null
var _skill_banner: PanelContainer = null
var _skill_banner_label: Label = null
var _winged_scoreboard: _Kit.WingedScoreboard = null
var _dom_strip_widget: DominationStripWidget = null
var _supply_callout_banner: PanelContainer = null
var _supply_callout_label: Label = null
var _supply_callout_timer: float = 0.0
var _buff_pill_panel: PanelContainer = null
var _buff_pill_label: Label = null
var _accolade_banner: PanelContainer = null
var _accolade_title_label: Label = null
var _accolade_detail_label: Label = null
var _accolade_timer: float = 0.0
var _accolade_duration: float = 2.1

var _vanquish_banner: PanelContainer = null
var _vanquish_title_label: Label = null
var _vanquish_points_label: Label = null
var _vanquish_timer: float = 0.0
var _vanquish_duration: float = 1.85

var _damage_num_layer: Control = null
var _damage_num_pool: Array[Dictionary] = []
var _damage_num_cursor: int = 0

var _death_overlay: Control = null
var _death_killer_label: Label = null
var _death_keycap_label: Label = null
var _death_prompt_label: Label = null
var _death_timer_label: Label = null
var _death_cd_bar: ProgressBar = null

var _scoreboard_title_label: Label = null
var _fps_label: Label = null
var _ping_label: Label = null
var _killfeed_box: VBoxContainer = null

var _hp_gauge: PvZHealthGauge = null
var _location_label: Label = null
var _camera_badge_label: Label = null
var _grapple_status_label: Label = null
var _sprint_label: Label = null

var _ability_dock_row: HBoxContainer = null
var _ability_slot_defs: Array[Dictionary] = []
var _ability_widgets: Dictionary = {}
var _grapple_tile: PvZAbilitySlotWidget = null
var _skill_tile: PvZAbilitySlotWidget = null
var _barrier_tile: PvZAbilitySlotWidget = null

# Homepage Operator Callsign & Version/Updater Controls
var _home_nick_edit: LineEdit = null
var _home_nick_apply_btn: _Kit.KineticButton = null
var _home_nick_feedback: Label = null
var _home_nick_feedback_timer: float = 0.0
var _version_label: Label = null
var _update_status_label: Label = null
var _update_btn: _Kit.KineticButton = null
var _updater_ref: Node = null
var _update_state: String = "idle" # "idle" | "checking" | "available" | "downloading" | "ready"

var _weapon_gauge: PvZWeaponGauge = null
var _weapon_name_label: Label = null
var _ammo_mag_label: Label = null
var _ammo_res_label: Label = null
var _slot_1_label: Label = null
var _slot_2_label: Label = null
var _slot_q_label: Label = null
var _reload_bar: ProgressBar = null
var _reload_label: Label = null

var _scoreboard_rows_box: VBoxContainer = null
var _sens_slider: _Kit.MinimalSlider = null
var _sens_val_label: Label = null
var _vol_slider: _Kit.MinimalSlider = null
var _vol_val_label: Label = null
var _mute_check: CheckButton = null

var _result_title_label: Label = null
var _result_sub_label: Label = null
var _result_mvp_panel: PanelContainer = null
var _result_mvp_label: Label = null
var _result_mvp_detail_label: Label = null
var _result_stats_label: Label = null
var _result_badges_row: HBoxContainer = null
var _result_board_box: VBoxContainer = null

# Runtime HUD state
var _in_match: bool = false
var _is_paused: bool = false
var _current_hp: float = 100.0
var _max_hp: float = 100.0
var _hp_trail: float = 100.0
var _heal_pulse: float = 0.0
var _is_regenerating: bool = false
var _regen_hold_timer: float = 0.0
var _vignette_alpha: float = 0.0
var _debris_banner_timer: float = 0.0
var _wing_stress_banner_timer: float = 0.0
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
var _active_weapon_name: String = "QBZ-191 战术步枪"
var _mag_ammo: int = 30
var _mag_max: int = 30
var _reserve_ammo: int = 150
var _is_skill_equipped: bool = false
var _is_wall_equipped: bool = false
var _skill_charges: int = 2
var _skill_max_charges: int = 2
var _skill_recharge: float = 1.0
var _barrier_charges: int = 2
var _barrier_max_charges: int = 2
var _barrier_recharge: float = 1.0
var _barrier_deploy_flash: float = 0.0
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


func _get_net() -> Node:
	return get_node_or_null("/root/NetworkManager")


func _get_profile() -> Node:
	return get_node_or_null("/root/PlayerProfile")


func _resolve_local_nickname() -> String:
	var prof := _get_profile()
	if prof != null and prof.has_method("get_nickname"):
		return str(prof.call("get_nickname"))
	var nm := _get_net()
	if nm != null:
		var ln := str(nm.get("local_nickname")).strip_edges()
		if ln != "":
			return ln
	return _PlayerProfileScript.DEFAULT_NICKNAME


func _resolve_app_version() -> String:
	if is_instance_valid(_updater_ref) and _updater_ref.has_method("get_current_version"):
		return str(_updater_ref.call("get_current_version"))
	const VER_PATH := "res://version.json"
	if FileAccess.file_exists(VER_PATH):
		var raw := FileAccess.get_file_as_string(VER_PATH)
		while raw.length() > 0 and raw.unicode_at(0) == 0xFEFF:
			raw = raw.substr(1)
		var parsed: Variant = JSON.parse_string(raw)
		if parsed is Dictionary:
			var ver := str((parsed as Dictionary).get("version", "")).strip_edges()
			if ver != "":
				return ver
	var cfg := _get_config()
	if cfg != null:
		var v: Variant = cfg.get("APP_VERSION")
		if v != null and str(v) != "":
			return str(v)
	return "4.0.0"


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	var al := _get_assets()
	_cjk_font = al.call("get_cjk_font") as Font if al != null else ThemeDB.fallback_font
	_ability_slot_defs = _load_skill_loadout_defs()
	_build_theme()
	_build_all_ui()
	_connect_events()
	_refresh_dynamic_key_labels()
	show_main_menu()


func _exit_tree() -> void:
	_disconnect_events()


func _process(delta: float) -> void:
	var prev_trail := _hp_trail
	var prev_heal := _heal_pulse
	var was_regen := _is_regenerating or _regen_hold_timer > 0.0
	_hp_trail = lerpf(_hp_trail, _current_hp, clampf(delta * 4.5, 0.0, 1.0))
	if _heal_pulse > 0.0:
		_heal_pulse = maxf(_heal_pulse - delta * 2.2, 0.0)
	if _regen_hold_timer > 0.0:
		_regen_hold_timer = maxf(_regen_hold_timer - delta, 0.0)
		if _regen_hold_timer <= 0.0 and _current_hp >= _max_hp - 0.01:
			_is_regenerating = false
	var regen_now := _is_regenerating or _regen_hold_timer > 0.0
	if _hp_gauge != null and (absf(_hp_trail - prev_trail) > 0.04 or absf(_heal_pulse - prev_heal) > 0.002 or _current_hp <= 28.0 or regen_now or was_regen != regen_now):
		_hp_gauge.set_values(_current_hp, _hp_trail, _max_hp, _heal_pulse, regen_now)

	if _is_skill_equipped and _skill_tile != null and _skill_tile.is_visible_in_tree():
		_skill_tile.queue_redraw()
	if _is_wall_equipped and _barrier_tile != null and _barrier_tile.is_visible_in_tree():
		_barrier_tile.queue_redraw()
	if _barrier_deploy_flash > 0.0:
		_barrier_deploy_flash = maxf(_barrier_deploy_flash - delta, 0.0)
		if _barrier_deploy_flash <= 0.0 and _barrier_tile != null:
			_barrier_tile.micro_tag = ""
			_barrier_tile.queue_redraw()
	if _home_nick_feedback_timer > 0.0:
		_home_nick_feedback_timer = maxf(_home_nick_feedback_timer - delta, 0.0)
		if _home_nick_feedback != null:
			_home_nick_feedback.modulate.a = clampf(_home_nick_feedback_timer * 1.5, 0.0, 1.0)
			if _home_nick_feedback_timer <= 0.0:
				_home_nick_feedback.visible = false

	var low_hp_pulse := 0.0
	if _in_match and _current_hp > 0.0 and _current_hp <= 30.0:
		low_hp_pulse = (0.14 + 0.07 * sin(Time.get_ticks_msec() * 0.008)) * clampf(1.0 - _current_hp / 36.0, 0.16, 1.0)
	_vignette_alpha = maxf(_vignette_alpha - delta * 1.4, 0.0)
	if _damage_vignette != null:
		_damage_vignette.color = Color(0.80, 0.08, 0.06, clampf(maxf(_vignette_alpha, low_hp_pulse), 0.0, 0.46))

	if _debris_banner_timer > 0.0:
		_debris_banner_timer = maxf(_debris_banner_timer - delta, 0.0)
		if _debris_banner != null:
			_debris_banner.visible = _debris_banner_timer > 0.0
			_debris_banner.modulate.a = clampf(_debris_banner_timer * 2.2, 0.0, 1.0)

	if _wing_stress_banner_timer > 0.0:
		_wing_stress_banner_timer = maxf(_wing_stress_banner_timer - delta, 0.0)
		if _wing_stress_banner != null:
			_wing_stress_banner.visible = _wing_stress_banner_timer > 0.0
			_wing_stress_banner.modulate.a = clampf(_wing_stress_banner_timer * 2.2, 0.0, 1.0)

	if _supply_callout_timer > 0.0 and _supply_callout_banner != null:
		_supply_callout_timer = maxf(_supply_callout_timer - delta, 0.0)
		_supply_callout_banner.visible = _supply_callout_timer > 0.0
		_supply_callout_banner.modulate.a = clampf(_supply_callout_timer * 2.0, 0.0, 1.0)

	if _accolade_timer > 0.0 and _accolade_banner != null:
		_accolade_timer = maxf(_accolade_timer - delta, 0.0)
		var acc_elapsed := _accolade_duration - _accolade_timer
		_accolade_banner.visible = _accolade_timer > 0.0
		_accolade_banner.pivot_offset = _accolade_banner.size * 0.5
		if acc_elapsed < 0.14:
			var t_a := clampf(acc_elapsed / 0.14, 0.0, 1.0)
			var s_a := lerpf(0.76, 1.06, t_a)
			_accolade_banner.scale = Vector2(s_a, s_a)
			_accolade_banner.modulate.a = t_a
		elif acc_elapsed < 0.24:
			var t_s := clampf((acc_elapsed - 0.14) / 0.10, 0.0, 1.0)
			var s_s := lerpf(1.06, 1.0, t_s)
			_accolade_banner.scale = Vector2(s_s, s_s)
			_accolade_banner.modulate.a = 1.0
		else:
			_accolade_banner.scale = Vector2.ONE
			_accolade_banner.modulate.a = clampf(_accolade_timer / 0.42, 0.0, 1.0)

	if _vanquish_timer > 0.0 and _vanquish_banner != null:
		_vanquish_timer = maxf(_vanquish_timer - delta, 0.0)
		var elapsed := _vanquish_duration - _vanquish_timer
		_vanquish_banner.visible = _vanquish_timer > 0.0
		_vanquish_banner.pivot_offset = _vanquish_banner.size * 0.5
		if elapsed < 0.14:
			var t_in := clampf(elapsed / 0.14, 0.0, 1.0)
			var s_pop := lerpf(0.72, 1.06, t_in)
			_vanquish_banner.scale = Vector2(s_pop, s_pop)
			_vanquish_banner.modulate.a = t_in
		elif elapsed < 0.24:
			var t_settle := clampf((elapsed - 0.14) / 0.10, 0.0, 1.0)
			var s_set := lerpf(1.06, 1.0, t_settle)
			_vanquish_banner.scale = Vector2(s_set, s_set)
			_vanquish_banner.modulate.a = 1.0
		else:
			_vanquish_banner.scale = Vector2.ONE
			_vanquish_banner.modulate.a = clampf(_vanquish_timer / 0.38, 0.0, 1.0)

	_update_damage_number_pool(delta)

	if _is_reloading and _reload_bar != null:
		_reload_elapsed += delta
		_reload_bar.value = clampf(_reload_elapsed / maxf(0.1, _reload_duration), 0.0, 1.0) * 100.0

	if _is_player_dead:
		_death_elapsed += delta
		_respawn_timer = maxf(_respawn_timer - delta, 0.0)
		_refresh_death_overlay()
	elif _death_overlay != null and _death_overlay.visible:
		_death_overlay.visible = false
	if _reticle != null:
		_reticle.visible = not _is_player_dead and not _is_paused

	var ki := _killfeed_items.size() - 1
	while ki >= 0:
		var item: Dictionary = _killfeed_items[ki]
		item["age"] = float(item["age"]) + delta
		var raw_node: Variant = item.get("node")
		var life := 5.5
		if is_instance_valid(raw_node) and raw_node is Control:
			var node := raw_node as Control
			if float(item["age"]) > life - 0.9:
				node.modulate.a = clampf((life - float(item["age"])) / 0.9, 0.0, 1.0)
			if float(item["age"]) >= life:
				node.queue_free()
				_killfeed_items.remove_at(ki)
		else:
			_killfeed_items.remove_at(ki)
		ki -= 1

	_fps_accum_time += delta
	if _fps_accum_time >= 0.25:
		_fps_accum_time = 0.0
		if _fps_label != null:
			_fps_label.text = "%d FPS" % Engine.get_frames_per_second()
		_refresh_ping_badge()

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
# Public API (100% Backward Compatible + New AAA Menu/Hero Signals)
# ---------------------------------------------------------------------------
func show_title_screen() -> void:
	show_main_menu()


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
	if _dom_strip_widget != null:
		_dom_strip_widget.visible = false
	if _supply_callout_banner != null:
		_supply_callout_banner.visible = false
		_supply_callout_timer = 0.0
	if _wing_stress_banner != null:
		_wing_stress_banner.visible = false
		_wing_stress_banner_timer = 0.0
	if _accolade_banner != null:
		_accolade_banner.visible = false
		_accolade_timer = 0.0
	if _buff_pill_panel != null:
		_buff_pill_panel.visible = false
	if _hp_gauge != null:
		_hp_gauge.update_overshield(0.0, 50.0)
	if _minimap != null:
		_minimap.set_supply_drop_marker(false, Vector3.ZERO, "")
		_minimap.set_game_mode("ffa")
	_hide_all_damage_numbers()
	var nm := _get_net()
	if nm != null and bool(nm.call("is_multiplayer")):
		select_menu_tab("host" if bool(nm.call("is_host")) else "join")
	else:
		select_menu_tab("home")
	_refresh_dynamic_key_labels()
	_refresh_quick_toggles()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func show_multiplayer_lobby() -> void:
	var nm := _get_net()
	var target := "join" if (nm != null and bool(nm.call("is_client"))) else "host"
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
	_hide_all_damage_numbers()
	select_menu_tab(target)
	_refresh_quick_toggles()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func select_menu_tab(tab_key: String) -> void:
	var normalized := tab_key if tab_key in ["home", "single", "host", "join", "loadout"] else "home"
	_active_menu_tab = normalized

	if _home_overlay != null:
		_home_overlay.visible = (normalized == "home")
	if _subscreen_root != null:
		_subscreen_root.visible = (normalized != "home")
	if _singleplayer_view != null:
		_singleplayer_view.visible = (normalized == "single")
	if _loadout_view != null:
		_loadout_view.visible = (normalized == "loadout")
	if _lobby_panel != null:
		var is_mp_tab := normalized in ["host", "join"]
		_lobby_panel.visible = is_mp_tab
		if is_mp_tab:
			_lobby_panel.set_active_tab(normalized)
		else:
			_lobby_panel.stop_discovery_if_running()

	for k in _sub_nav_tabs.keys():
		var t := _sub_nav_tabs[k] as _Kit.NavRibbonTab
		if t != null:
			t.set_selected(str(k) == normalized)

	# Determine semantic camera view name for MenuHeroStage ("lobby" when actively inside MP room!)
	var emit_view := normalized
	var nm := _get_net()
	if normalized in ["host", "join"] and nm != null and bool(nm.call("is_multiplayer")):
		emit_view = "lobby"
	menu_view_changed.emit(emit_view)


func set_hero_preview_mode(mode: String) -> void:
	var normalized := mode if mode in ["rifle", "sniper", "magic", "grapple"] else ("sniper" if mode == "shotgun" else "rifle")
	_active_preview_mode = normalized
	for k in _loadout_weapon_cards.keys():
		var c := _loadout_weapon_cards[k] as ShowcaseGearCard
		if c != null:
			c.set_selected(str(k) == normalized)
	if _loadout_skill_box != null:
		for child in _loadout_skill_box.get_children():
			if child is ShowcaseGearCard:
				var sc := child as ShowcaseGearCard
				var sc_mode := str(sc.get_meta("preview_mode", ""))
				sc.set_selected(sc_mode != "" and sc_mode == normalized)
	menu_hero_preview_changed.emit(normalized)


func get_lobby_panel() -> LobbyPanelScript:
	return _lobby_panel


func set_windowed_mode(windowed: bool) -> void:
	_is_windowed_mode = windowed
	if DisplayServer.get_name() != "headless":
		if windowed:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			DisplayServer.window_set_size(Vector2i(1280, 720))
		else:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	_refresh_quick_toggles()
	window_mode_toggled.emit(windowed)


func is_windowed_mode() -> bool:
	return _is_windowed_mode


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
	if _lobby_panel != null:
		_lobby_panel.stop_discovery_if_running()
	_respawn_timer = 0.0
	if _death_overlay != null:
		_death_overlay.visible = false
	if _vanquish_banner != null:
		_vanquish_banner.visible = false
		_vanquish_timer = 0.0
	if _accolade_banner != null:
		_accolade_banner.visible = false
		_accolade_timer = 0.0
	if _supply_callout_banner != null:
		_supply_callout_banner.visible = false
		_supply_callout_timer = 0.0
	if _wing_stress_banner != null:
		_wing_stress_banner.visible = false
		_wing_stress_banner_timer = 0.0
	if _buff_pill_panel != null:
		_buff_pill_panel.visible = false
	if _hp_gauge != null:
		_hp_gauge.update_overshield(0.0, 50.0)
	if _dom_strip_widget != null:
		_dom_strip_widget.visible = (_selected_mode == "domination")
		if _selected_mode == "domination":
			_dom_strip_widget.set_state([], {})
	if _minimap != null:
		_minimap.set_game_mode(_selected_mode)
		_minimap.set_supply_drop_marker(false, Vector3.ZERO, "")
	_hide_all_damage_numbers()
	_destroyed_blocks_total = 0
	_refresh_dynamic_key_labels()
	_refresh_ping_badge()
	var vp := get_viewport()
	if vp != null:
		var fo := vp.gui_get_focus_owner()
		if fo != null:
			fo.release_focus()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func set_paused(paused: bool) -> void:
	if not _in_match:
		return
	_is_paused = paused
	_pause_root.visible = paused
	_combat_root.visible = _in_match and not paused
	_scoreboard_root.visible = false
	if not paused and _keybind_panel != null:
		_keybind_panel.close_panel()
	if paused:
		_refresh_quick_toggles()
		if _pause_menu_btn != null:
			var nm := _get_net()
			var is_mp := nm != null and bool(nm.call("is_multiplayer"))
			_pause_menu_btn.set_label("断开返回大厅" if is_mp else "返回主页")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if paused else Input.MOUSE_MODE_CAPTURED


func open_keybinds() -> void:
	if _keybind_panel != null:
		_keybind_panel.open_panel()


func open_keybinds_panel() -> void:
	open_keybinds()


func close_keybinds_panel() -> void:
	if _keybind_panel != null:
		_keybind_panel.close_panel()


func get_keybind_panel() -> KeybindPanelScript:
	return _keybind_panel


func is_keybinds_open() -> bool:
	return _keybind_panel != null and _keybind_panel.visible


func is_capturing_keybind() -> bool:
	return _keybind_panel != null and _keybind_panel.is_capturing()


func set_skill_loadout(slot_defs: Array) -> void:
	var parsed: Array[Dictionary] = []
	for item in slot_defs:
		if item is Dictionary:
			parsed.append((item as Dictionary).duplicate(true))
	if parsed.is_empty():
		return
	_ability_slot_defs = parsed
	_rebuild_ability_dock()
	_rebuild_home_medallions()
	_rebuild_loadout_skill_cards()
	_refresh_dynamic_key_labels()


func spawn_damage_number(world_pos: Vector3, amount: float, is_headshot: bool = false, is_crush: bool = false) -> void:
	if _damage_num_pool.is_empty() or amount <= 0.5:
		return
	var slot: Dictionary = _damage_num_pool[_damage_num_cursor]
	_damage_num_cursor = (_damage_num_cursor + 1) % _damage_num_pool.size()
	var lbl_v: Variant = slot.get("label")
	if not is_instance_valid(lbl_v) or not (lbl_v is Label):
		return
	var lbl := lbl_v as Label
	var dmg_int := int(round(amount))
	if is_crush:
		lbl.text = "%d 碎块!" % dmg_int
		lbl.add_theme_font_size_override("font_size", 22)
		lbl.add_theme_color_override("font_color", _Kit.COL_CRIMSON)
	elif is_headshot:
		lbl.text = "%d!" % dmg_int
		lbl.add_theme_font_size_override("font_size", 24)
		lbl.add_theme_color_override("font_color", _Kit.COL_GOLD_BRIGHT)
	else:
		lbl.text = "%d" % dmg_int
		lbl.add_theme_font_size_override("font_size", 18)
		lbl.add_theme_color_override("font_color", _Kit.COL_IVORY)
	slot["active"] = true
	slot["age"] = 0.0
	slot["duration"] = 0.92 if (is_headshot or is_crush) else 0.76
	slot["world_pos"] = world_pos + Vector3(0.0, 0.25, 0.0)
	slot["drift_x"] = randf_range(-26.0, 26.0)
	slot["rise_px"] = 68.0 if (is_headshot or is_crush) else 52.0
	slot["is_big"] = is_headshot or is_crush
	lbl.scale = Vector2(1.25, 1.25) if (is_headshot or is_crush) else Vector2.ONE
	lbl.modulate.a = 1.0
	lbl.visible = false


func show_vanquish_callout(headline: String, points_text: String = "+100", accent: Color = _Kit.COL_GOLD_BRIGHT) -> void:
	if _vanquish_banner == null or _vanquish_title_label == null or _vanquish_points_label == null:
		return
	_vanquish_title_label.text = headline
	_vanquish_points_label.text = points_text
	_vanquish_points_label.add_theme_color_override("font_color", accent)
	var sb := _vanquish_banner.get_theme_stylebox("panel") as StyleBoxFlat
	if sb != null:
		sb.border_color = accent
	_vanquish_duration = 1.85
	_vanquish_timer = _vanquish_duration
	_vanquish_banner.visible = true


func show_match_result(winner_team: int, summary: Dictionary) -> void:
	var sum := summary.duplicate()
	if not sum.has("winner_team"):
		sum["winner_team"] = winner_team
	show_result_screen(sum)


func show_result_screen(summary: Dictionary) -> void:
	_in_match = false
	_is_paused = false
	_menu_root.visible = false
	_combat_root.visible = false
	_scoreboard_root.visible = false
	_pause_root.visible = false
	_result_root.visible = true
	_hide_all_damage_numbers()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	var winner_team := int(summary.get("winner_team", _GameConfig.TEAM_DEFENDERS))
	var player_won := bool(summary.get("player_won", winner_team == _GameConfig.TEAM_DEFENDERS))
	var mode_key := str(summary.get("mode", _selected_mode)).to_lower()
	var mode_zh := _get_mode_zh(mode_key)
	if _result_title_label != null:
		if mode_key == "sandbox":
			_result_title_label.text = "演练结束"
			_result_title_label.add_theme_color_override("font_color", _Kit.COL_CYAN)
		else:
			_result_title_label.text = "胜利" if player_won else "败北"
			_result_title_label.add_theme_color_override("font_color", _Kit.COL_GOLD_BRIGHT if player_won else _Kit.COL_CRIMSON)

	var score_txt := str(summary.get("score_text", ""))
	if _result_sub_label != null:
		_result_sub_label.text = "中科大东区 · %s   %s" % [mode_zh, score_txt]

	# Match MVP Card
	var mvp_raw: Variant = summary.get("mvp", {})
	var mvp: Dictionary = mvp_raw as Dictionary if mvp_raw is Dictionary else {}
	if _result_mvp_panel != null:
		var has_mvp := not mvp.is_empty() and str(mvp.get("name", "")) != ""
		_result_mvp_panel.visible = has_mvp
		if has_mvp:
			var mvp_name := str(mvp.get("name", "干员"))
			var mvp_team := int(mvp.get("team", -1))
			var mvp_team_zh := "科大蓝队" if mvp_team == 0 else ("突袭红队" if mvp_team == 1 else "混战")
			var mvp_kills := int(mvp.get("kills", 0))
			var mvp_deaths := int(mvp.get("deaths", 0))
			var mvp_score := int(mvp.get("score", 0))
			var mvp_caps := int(mvp.get("captures", 0))
			var mvp_long := float(mvp.get("longest_kill_m", 0.0))
			if _result_mvp_label != null:
				_result_mvp_label.text = "MVP · %s (%s)   %d 分" % [mvp_name, mvp_team_zh, mvp_score]
			if _result_mvp_detail_label != null:
				var parts: Array[String] = [
					"击败 %d" % mvp_kills,
					"阵亡 %d" % mvp_deaths,
				]
				if mvp_caps > 0:
					parts.append("占点 %d" % mvp_caps)
				if mvp_long >= 1.0:
					parts.append("最远击败 %.1fm" % mvp_long)
				var mvp_badges: Variant = mvp.get("badges", [])
				if mvp_badges is Array and not (mvp_badges as Array).is_empty():
					var bstrs: Array[String] = []
					for bv in (mvp_badges as Array):
						bstrs.append(str(bv))
					parts.append("称号: " + " · ".join(bstrs))
				_result_mvp_detail_label.text = "   ·   ".join(parts)

	# Personal Stats from summary["actor_stats"]
	var actor_stats_raw: Variant = summary.get("actor_stats", {})
	var actor_stats_map: Dictionary = actor_stats_raw as Dictionary if actor_stats_raw is Dictionary else {}
	var personal: Dictionary = _resolve_personal_actor_stats(actor_stats_map)
	var pk := int(personal.get("kills", summary.get("player_kills", 0)))
	var pd := int(personal.get("deaths", summary.get("player_deaths", 0)))
	var phs := int(personal.get("headshots", 0))
	var plong := float(personal.get("longest_kill_m", 0.0))
	var pstreak := int(personal.get("max_streak", 0))
	var pblocks := int(personal.get("blocks", summary.get("blocks_destroyed", _destroyed_blocks_total)))
	var pwings := int(personal.get("wings", summary.get("wings_collapsed", 0)))
	if _result_stats_label != null:
		_result_stats_label.text = "击杀/阵亡 %d/%d   ·   爆头 %d   ·   最远击败 %.1fm   ·   最高连杀 %d   ·   破坏砖块 %d   ·   坍塌楼翼 %d" % [
			pk, pd, phs, plong, pstreak, pblocks, pwings
		]

	# Earned Gold Title Badges (minimalist borderless inline pills!)
	if _result_badges_row != null:
		for ch in _result_badges_row.get_children():
			ch.queue_free()
		var badges_raw: Variant = personal.get("badges", summary.get("badges", []))
		var badges_arr: Array = badges_raw as Array if badges_raw is Array else []
		_result_badges_row.visible = not badges_arr.is_empty()
		for bv in badges_arr:
			var b_txt := str(bv).strip_edges()
			if b_txt == "":
				continue
			var pill := PanelContainer.new()
			var psb := StyleBoxFlat.new()
			psb.bg_color = Color(0.84, 0.71, 0.43, 0.10)
			psb.border_color = Color(0.84, 0.71, 0.43, 0.65)
			psb.set_border_width_all(0)
			psb.border_width_bottom = 1
			psb.set_corner_radius_all(0)
			psb.content_margin_left = 10.0
			psb.content_margin_right = 10.0
			psb.content_margin_top = 3.0
			psb.content_margin_bottom = 3.0
			pill.add_theme_stylebox_override("panel", psb)
			var bl := Label.new()
			bl.text = "★ " + b_txt
			bl.add_theme_font_size_override("font_size", 12)
			bl.add_theme_color_override("font_color", _Kit.COL_AMBER)
			pill.add_child(bl)
			_result_badges_row.add_child(pill)

	var rows: Array = summary.get("leaderboard", _last_leaderboard)
	_populate_board_container(_result_board_box, rows)


func update_domination_status(points_state: Array, player_zone_status: Dictionary) -> void:
	if _dom_strip_widget != null:
		_dom_strip_widget.visible = (_selected_mode == "domination" and _in_match)
		if _dom_strip_widget.visible:
			_dom_strip_widget.set_state(points_state, player_zone_status)
	if _minimap != null:
		if _selected_mode == "domination":
			_minimap.set_game_mode("domination")
			_minimap.set_domination_points(points_state)


func set_sandbox_controls_visible(vis: bool) -> void:
	_sandbox_controls_visible = vis
	if _sandbox_pause_row != null:
		_sandbox_pause_row.visible = vis


func show_supply_drop_callout(loc_name: String, state: String) -> void:
	if _supply_callout_banner == null or _supply_callout_label == null:
		return
	var st := state.strip_edges().to_lower()
	var prefix := "量子补给投放"
	var accent := _Kit.COL_GOLD_BRIGHT
	if st == "landed":
		prefix = "量子补给已着陆"
		accent = _Kit.COL_CYAN
	elif st == "opened":
		prefix = "量子补给已开启"
		accent = _Kit.COL_EMERALD
	_supply_callout_label.text = "%s · %s" % [prefix, loc_name] if loc_name != "" else prefix
	_supply_callout_label.add_theme_color_override("font_color", accent)
	var sb := _supply_callout_banner.get_theme_stylebox("panel") as StyleBoxFlat
	if sb != null:
		sb.border_color = accent
	_supply_callout_timer = 3.4
	_supply_callout_banner.modulate.a = 1.0
	_supply_callout_banner.visible = true


func update_supply_buff(buff_id: String, remaining: float, overshield: float, max_overshield: float = 50.0) -> void:
	if _hp_gauge != null:
		_hp_gauge.update_overshield(overshield, max_overshield)
	if _buff_pill_panel == null or _buff_pill_label == null:
		return
	var bid := buff_id.strip_edges().to_lower()
	if bid == "" or remaining <= 0.05:
		_buff_pill_panel.visible = false
		return
	var bname := ""
	var accent := _Kit.COL_GOLD_BRIGHT
	match bid:
		"overclock":
			bname = "超频奥术"
			accent = _Kit.COL_AMBER
		"shield":
			bname = "动能护盾"
			accent = _Kit.COL_CYAN
		"grapple":
			bname = "极速飞索"
			accent = _Kit.COL_EMERALD
		_:
			bname = bid
	_buff_pill_label.text = "%s  %.1fs" % [bname, remaining]
	_buff_pill_label.add_theme_color_override("font_color", accent)
	var sb := _buff_pill_panel.get_theme_stylebox("panel") as StyleBoxFlat
	if sb != null:
		sb.border_color = accent
	_buff_pill_panel.visible = true


func show_accolade_banner(title: String, detail: String = "") -> void:
	if _accolade_banner == null or _accolade_title_label == null or _accolade_detail_label == null:
		return
	_accolade_title_label.text = title
	_accolade_detail_label.text = detail
	_accolade_detail_label.visible = detail.strip_edges() != ""
	_accolade_duration = 2.15
	_accolade_timer = _accolade_duration
	_accolade_banner.visible = true


func update_hud_telemetry(data: Dictionary) -> void:
	var p_pos: Vector3 = data.get("player_pos", Vector3.ZERO)
	var p_yaw: float = float(data.get("player_yaw", PI))
	var entities: Array = data.get("minimap_entities", [])
	if _minimap != null:
		_minimap.update_radar(p_pos, p_yaw, entities)
	if _reticle != null:
		_reticle.player_pos = p_pos
		_reticle.player_yaw = p_yaw
		if data.has("weapon_id"):
			_reticle.active_weapon_id = str(data["weapon_id"])
		if data.has("sniper_scope_blend"):
			_reticle.sniper_scope_blend = clampf(float(data["sniper_scope_blend"]), 0.0, 1.0)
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

	if data.has("is_regenerating"):
		_is_regenerating = bool(data["is_regenerating"])
	if data.has("grapple_cooldown_ratio"):
		var cd_rem := clampf(float(data["grapple_cooldown_ratio"]), 0.0, 1.0)
		var g_locked := bool(data.get("grapple_locked", _last_grapple_locked))
		var g_pulling := bool(data.get("grapple_pulling", _last_grapple_state in ["pulling", "active", "swinging"]))
		var g_dist := float(data.get("grapple_distance", _last_grapple_dist))
		_update_grapple_tile("pulling" if g_pulling else ("locked" if g_locked else "ready"), g_dist, g_locked, cd_rem)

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
	if data.has("ping_ms") and _ping_label != null and _ping_label.visible:
		var p_ms := int(data["ping_ms"])
		_ping_label.text = "● %d ms" % p_ms
		_ping_label.add_theme_color_override("font_color", _Kit.COL_EMERALD if p_ms < 60 else (_Kit.COL_GOLD_BRIGHT if p_ms < 140 else _Kit.COL_CRIMSON))
	if data.has("scoreboard_rows"):
		update_scoreboard(data["scoreboard_rows"] as Array)


func set_location_name(loc: String) -> void:
	if _location_label != null and loc != "":
		_location_label.text = loc


func set_match_timer(seconds_remaining: float) -> void:
	if _winged_scoreboard == null:
		return
	var s := maxi(0, int(ceil(seconds_remaining)))
	_winged_scoreboard.timer_text = "%02d:%02d" % [s / 60, s % 60]
	_winged_scoreboard.queue_redraw()


func set_grapple_lock(locked: bool, distance: float, state: String = "ready") -> void:
	var s := state.to_lower()
	if _reticle != null:
		_reticle.grapple_locked = locked
		_reticle.grapple_pulling = s in ["pulling", "active", "swinging"]
		_reticle.grapple_distance = distance
	_update_grapple_tile(s, distance, locked, _last_grapple_cd)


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
	var clamped_bots := _clamp_bots_for_mode(_selected_mode, _selected_bots)
	var eff_target := _selected_target_kills
	if _selected_mode == "domination" and eff_target < 100:
		eff_target = 500
	var eff_duration := 1800.0 if _selected_mode == "sandbox" else (720.0 if _selected_mode == "domination" else 600.0)
	return {
		"mode": _selected_mode,
		"bot_count": clamped_bots,
		"difficulty": _selected_difficulty,
		"target_score": eff_target,
		"target_kills": eff_target,
		"match_duration": eff_duration,
		"graphics_preset": _selected_graphics,
		"mouse_sensitivity": sens,
	}


func get_minimap() -> MinimapScript:
	return _minimap


func get_hud_state() -> Dictionary:
	var nm := _get_net()
	var net_role := str(nm.call("get_role_name")) if (nm != null and nm.has_method("get_role_name")) else "offline"
	var ping_ms := int(nm.get("local_ping_ms")) if nm != null else 0
	return {
		"in_match": _in_match,
		"is_paused": _is_paused,
		"is_dead": _is_player_dead,
		"keybinds_open": is_keybinds_open(),
		"menu_visible": _menu_root.visible if _menu_root != null else false,
		"menu_tab": _active_menu_tab,
		"preview_mode": _active_preview_mode,
		"combat_visible": _combat_root.visible if _combat_root != null else false,
		"skill_equipped": _is_skill_equipped,
		"wall_equipped": _is_wall_equipped,
		"skill_charges": _skill_charges,
		"barrier_charges": _barrier_charges,
		"skill_slots_count": _ability_slot_defs.size(),
		"damage_pool_size": _damage_num_pool.size(),
		"is_third_person": _is_third_person,
		"is_sprinting": _is_sprinting,
		"is_windowed": _is_windowed_mode,
		"is_muted": _is_muted_state,
		"net_role": net_role,
		"ping_ms": ping_ms,
		"hp": _current_hp,
		"weapon_id": _active_weapon_id,
		"graphics_preset": _selected_graphics,
		"nickname": _resolve_local_nickname(),
		"app_version": _resolve_app_version(),
	}


func push_killfeed(killer_name: String, victim_name: String, weapon_label: String, is_headshot: bool = false, is_crush: bool = false, killer_team: int = -99, victim_team: int = -99) -> void:
	if _killfeed_box == null:
		return
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.055, 0.066, 0.092, 0.80)
	sb.border_color = _Kit.COL_GOLD_BRIGHT if (is_crush or is_headshot) else _Kit.COL_CRIMSON
	sb.border_width_right = 3
	sb.set_corner_radius_all(2)
	sb.content_margin_left = 10.0
	sb.content_margin_right = 10.0
	sb.content_margin_top = 3.0
	sb.content_margin_bottom = 3.0
	panel.add_theme_stylebox_override("panel", sb)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 6)
	panel.add_child(hbox)

	var k_lbl := Label.new()
	k_lbl.text = killer_name
	k_lbl.add_theme_font_size_override("font_size", 12)
	var is_local_k := (killer_name == _resolve_local_nickname()) or killer_name.contains("科大")
	var k_col := _Kit.COL_AZURE if is_local_k else _Kit.COL_IVORY
	if killer_team == _GameConfig.TEAM_DEFENDERS:
		k_col = _Kit.COL_AZURE
	elif killer_team == _GameConfig.TEAM_RAIDERS:
		k_col = _Kit.COL_CRIMSON
	elif killer_team == -1:
		k_col = _Kit.COL_AZURE if is_local_k else _Kit.COL_GOLD_BRIGHT
	k_lbl.add_theme_color_override("font_color", k_col)
	hbox.add_child(k_lbl)

	var w_lbl := Label.new()
	var tag := _format_weapon_tag(weapon_label, is_crush)
	if is_headshot:
		tag += " · 爆头"
	w_lbl.text = "[%s]" % tag
	w_lbl.add_theme_font_size_override("font_size", 11)
	w_lbl.add_theme_color_override("font_color", _Kit.COL_GOLD_BRIGHT if (is_crush or is_headshot or tag.contains("奥术")) else _Kit.COL_IVORY_MUTED)
	hbox.add_child(w_lbl)

	var v_lbl := Label.new()
	v_lbl.text = victim_name
	v_lbl.add_theme_font_size_override("font_size", 12)
	var is_local_v := (victim_name == _resolve_local_nickname())
	var v_col := _Kit.COL_CRIMSON
	if victim_team == _GameConfig.TEAM_DEFENDERS:
		v_col = _Kit.COL_AZURE
	elif victim_team == -1:
		v_col = _Kit.COL_CRIMSON if is_local_v else _Kit.COL_IVORY
	v_lbl.add_theme_color_override("font_color", v_col)
	hbox.add_child(v_lbl)

	_killfeed_box.add_child(panel)
	_killfeed_items.append({"node": panel, "age": 0.0})
	while _killfeed_items.size() > 5:
		var old: Dictionary = _killfeed_items.pop_front()
		var raw_n: Variant = old.get("node")
		if is_instance_valid(raw_n) and raw_n is Node:
			(raw_n as Node).queue_free()


func show_debris_crush_banner(custom_text: String = "建筑碎块撞击") -> void:
	if _debris_banner_label != null:
		_debris_banner_label.text = custom_text
	_debris_banner_timer = 2.4
	if _debris_banner != null:
		_debris_banner.visible = true


func show_wing_stress_warning(wing_id: String, wing_label: String = "") -> void:
	var resolved_label := wing_label.strip_edges()
	if resolved_label == "":
		resolved_label = str(WING_DISPLAY_NAMES.get(wing_id, wing_id))
	if _wing_stress_banner_label != null:
		_wing_stress_banner_label.text = "⚠ %s 承重危急!" % resolved_label
	_wing_stress_banner_timer = 2.8
	if _wing_stress_banner != null:
		_wing_stress_banner.modulate.a = 1.0
		_wing_stress_banner.visible = true


# ---------------------------------------------------------------------------
# Event Subscriptions (100% Matching scripts/core/game_events.gd)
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
		["barrier_equip_toggled", _on_barrier_equip_toggled],
		["barrier_preview_updated", _on_barrier_preview_updated],
		["barrier_charges_changed", _on_barrier_charges_changed],
		["barrier_wall_deployed", _on_barrier_wall_deployed],
		["player_nickname_changed", _on_player_nickname_changed],
		["magic_channel_changed", _on_magic_channel_changed],
		["weapon_fired", _on_weapon_fired_spread],
		["actor_damaged", _on_actor_damaged],
		["killfeed_entry", _on_killfeed_entry],
		["actor_killed", _on_actor_killed],
		["debris_crush_impact", _on_debris_crush_impact],
		["building_collapsed", _on_building_collapsed],
		["building_collapsed_directional", _on_building_collapsed_directional],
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
		["barrier_equip_toggled", _on_barrier_equip_toggled],
		["barrier_preview_updated", _on_barrier_preview_updated],
		["barrier_charges_changed", _on_barrier_charges_changed],
		["barrier_wall_deployed", _on_barrier_wall_deployed],
		["player_nickname_changed", _on_player_nickname_changed],
		["magic_channel_changed", _on_magic_channel_changed],
		["weapon_fired", _on_weapon_fired_spread],
		["actor_damaged", _on_actor_damaged],
		["killfeed_entry", _on_killfeed_entry],
		["actor_killed", _on_actor_killed],
		["debris_crush_impact", _on_debris_crush_impact],
		["building_collapsed", _on_building_collapsed],
		["building_collapsed_directional", _on_building_collapsed_directional],
		["blocks_destroyed", _on_blocks_destroyed],
		["keybindings_changed", _on_keybindings_changed],
	]
	for pair: Array in pairs:
		var sig_name: String = pair[0]
		var cb: Callable = pair[1]
		if ev.has_signal(sig_name) and ev.is_connected(sig_name, cb):
			ev.disconnect(sig_name, cb)


func _on_match_started(settings: Dictionary) -> void:
	_selected_mode = str(settings.get("mode", _selected_mode)).strip_edges().to_lower()
	_selected_target_kills = int(settings.get("target_score", settings.get("target_kills", _selected_target_kills)))
	var nm := _get_net()
	var is_mp := nm != null and bool(nm.call("is_multiplayer"))
	var is_host := nm != null and bool(nm.call("is_host"))
	set_sandbox_controls_visible(_selected_mode == "sandbox" and (not is_mp or is_host))
	_update_score_display(0, 0)
	show_combat_hud()


func _on_match_paused(paused: bool) -> void:
	set_paused(paused)


func _on_match_ended(winner_team: int, summary: Dictionary) -> void:
	show_match_result(winner_team, summary)


func _on_score_updated(team_scores: Dictionary, leaderboard: Array) -> void:
	var mode_now := str(team_scores.get("_mode", _selected_mode)).strip_edges().to_lower()
	if mode_now != "" and mode_now != _selected_mode:
		_selected_mode = mode_now
		if _minimap != null:
			_minimap.set_game_mode(_selected_mode)
		if _dom_strip_widget != null:
			_dom_strip_widget.visible = (_selected_mode == "domination" and _in_match)
	if team_scores.has("_target"):
		_selected_target_kills = int(team_scores.get("_target", _selected_target_kills))

	# Read explicit team/player score keys ONLY — ignore all _-prefixed metadata (_dom, _drop, _buffs, _mode, _target)
	if _selected_mode in ["tdm", "domination"]:
		var b := _read_int_score(team_scores, _GameConfig.TEAM_DEFENDERS, "blue")
		var r := _read_int_score(team_scores, _GameConfig.TEAM_RAIDERS, "red")
		_update_score_display(b, r)
	elif _selected_mode == "sandbox":
		_update_score_display(0, 0)
	else:
		var p_kills := 0
		if team_scores.has("player") and not (team_scores["player"] is Dictionary) and not (team_scores["player"] is Array):
			p_kills = int(team_scores["player"])
		else:
			p_kills = _read_int_score(team_scores, _GameConfig.TEAM_DEFENDERS, "blue")
		_update_score_display(p_kills, _selected_target_kills)
	update_scoreboard(leaderboard)


func _read_int_score(team_scores: Dictionary, int_key: int, str_key: String) -> int:
	if team_scores.has(int_key):
		var v: Variant = team_scores[int_key]
		if v is int or v is float:
			return int(v)
	if team_scores.has(str_key):
		var v2: Variant = team_scores[str_key]
		if v2 is int or v2 is float:
			return int(v2)
	return 0


func _update_score_display(left_v: int, right_v: int) -> void:
	if _winged_scoreboard == null:
		return
	_winged_scoreboard.mode_str = _selected_mode
	_winged_scoreboard.left_score = left_v
	_winged_scoreboard.right_score = right_v
	_winged_scoreboard.target_score = _selected_target_kills
	_winged_scoreboard.queue_redraw()


func _on_player_health_changed(current_hp: float, max_hp: float) -> void:
	var prev_hp := _current_hp
	if current_hp < prev_hp - 0.5:
		_vignette_alpha = minf(_vignette_alpha + clampf((prev_hp - current_hp) / 60.0, 0.14, 0.42), 0.46)
		_heal_pulse = 0.0
		_is_regenerating = false
		_regen_hold_timer = 0.0
	elif current_hp > prev_hp + 0.005 and prev_hp > 0.0:
		_hp_trail = maxf(_hp_trail, current_hp)
		_heal_pulse = 1.0
		if current_hp < max_hp - 0.01:
			_is_regenerating = true
			_regen_hold_timer = 0.35
		else:
			_is_regenerating = false
			_regen_hold_timer = 0.0
	_current_hp = clampf(current_hp, 0.0, maxf(1.0, max_hp))
	_max_hp = maxf(1.0, max_hp)
	if _current_hp >= _max_hp - 0.01 or _current_hp <= 0.0:
		_is_regenerating = false
		_regen_hold_timer = 0.0
	if _hp_gauge != null:
		_hp_gauge.set_values(_current_hp, _hp_trail, _max_hp, _heal_pulse, _is_regenerating or _regen_hold_timer > 0.0)


func _on_player_died(killer_name: String, weapon_id: String) -> void:
	_is_player_dead = true
	_death_elapsed = 0.0
	_heal_pulse = 0.0
	_is_regenerating = false
	_regen_hold_timer = 0.0
	_respawn_timer = _GameConfig.RESPAWN_DELAY
	_last_killer_name = killer_name
	_last_kill_source = weapon_id
	_vanquish_timer = 0.0
	if _vanquish_banner != null:
		_vanquish_banner.visible = false
	if _buff_pill_panel != null:
		_buff_pill_panel.visible = false
	if _hp_gauge != null:
		_hp_gauge.update_overshield(0.0, 50.0)
	_hide_all_damage_numbers()
	_refresh_death_overlay()


func _on_player_respawned(_player: Variant) -> void:
	_is_player_dead = false
	_respawn_timer = 0.0
	_death_elapsed = 0.0
	_heal_pulse = 0.0
	_is_regenerating = false
	_regen_hold_timer = 0.0
	if _death_overlay != null:
		_death_overlay.visible = false
	if _buff_pill_panel != null:
		_buff_pill_panel.visible = false
	_hp_trail = _max_hp
	if _hp_gauge != null:
		_hp_gauge.update_overshield(0.0, 50.0)
		_hp_gauge.set_values(_current_hp, _hp_trail, _max_hp, 0.0, false)


func _on_keybindings_changed() -> void:
	_refresh_dynamic_key_labels()


func _on_weapon_changed(weapon_id: String, weapon_name: String, _slot: int) -> void:
	_active_weapon_id = weapon_id
	_active_weapon_name = weapon_name
	var w_cfg: Dictionary = _GameConfig.WEAPONS.get(weapon_id, _GameConfig.WEAPONS["rifle"])
	_reload_duration = float(w_cfg.get("reload_time", 1.85))
	_refresh_weapon_display()


func _on_ammo_changed(mag: int, mag_max: int, reserve: int, is_reloading: bool) -> void:
	_mag_ammo = mag
	_mag_max = maxi(1, mag_max)
	_reserve_ammo = reserve
	if is_reloading and not _is_reloading:
		_reload_elapsed = 0.0
		var wcfg: Dictionary = _GameConfig.WEAPONS.get(_active_weapon_id, {})
		_reload_duration = float(wcfg.get("reload_time", 1.85))
	_is_reloading = is_reloading
	if _reload_bar != null:
		_reload_bar.visible = is_reloading
	if _reload_label != null:
		_reload_label.visible = is_reloading
	_refresh_weapon_display()


func _on_ads_changed(is_ads: bool, _target_fov: float) -> void:
	if _reticle != null:
		_reticle.is_ads = is_ads


func _on_camera_mode_changed(is_third_person: bool) -> void:
	_is_third_person = is_third_person
	if _camera_badge_label != null:
		var k_cam := _key_label("camera_toggle", "V")
		_camera_badge_label.text = ("[%s] 3P" if is_third_person else "[%s] 1P") % k_cam


func _on_sprint_state_changed(is_sprinting: bool) -> void:
	_is_sprinting = is_sprinting
	if _sprint_label != null:
		_sprint_label.visible = is_sprinting


func _on_hit_marker_triggered(is_headshot: bool, is_kill: bool, _damage: float) -> void:
	if _reticle == null:
		return
	_reticle.hitmarker_timer = 0.24 if is_kill else 0.16
	_reticle.hitmarker_scale = 1.30 if is_kill else (1.16 if is_headshot else 1.0)
	if is_kill:
		_reticle.hitmarker_color = _Kit.COL_CRIMSON
		_reticle.hitmarker_label = "爆头击败" if is_headshot else "击败"
	elif is_headshot:
		_reticle.hitmarker_color = _Kit.COL_GOLD_BRIGHT
		_reticle.hitmarker_label = "爆头"
	else:
		_reticle.hitmarker_color = _Kit.COL_IVORY
		_reticle.hitmarker_label = ""


func _on_damage_indicator_triggered(source_world_pos: Vector3, amount: float) -> void:
	_vignette_alpha = minf(_vignette_alpha + clampf(amount / 55.0, 0.14, 0.42), 0.46)
	if _reticle != null:
		_reticle.damage_arcs.append({"pos": source_world_pos, "timer": 0.90, "duration": 0.90})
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
	_update_grapple_tile(s, dist, s in ["locked", "target"], cooldown_ratio)


func _on_skill_equip_toggled(is_equipped: bool) -> void:
	_is_skill_equipped = is_equipped
	if is_equipped:
		_is_wall_equipped = false
		if _reticle != null:
			_reticle.is_wall_mode = false
	if _reticle != null:
		_reticle.is_skill_mode = is_equipped
		_reticle.skill_charges = _skill_charges
	_refresh_skill_banner()
	_refresh_skill_tile()
	_refresh_barrier_tile()
	_update_grapple_tile(_last_grapple_state, _last_grapple_dist, _last_grapple_locked, _last_grapple_cd)
	_refresh_weapon_display()


func _on_barrier_equip_toggled(is_equipped: bool) -> void:
	_is_wall_equipped = is_equipped
	if is_equipped:
		_is_skill_equipped = false
		if _reticle != null:
			_reticle.is_skill_mode = false
	if _reticle != null:
		_reticle.is_wall_mode = is_equipped
		_reticle.wall_charges = _barrier_charges
	_refresh_skill_banner()
	_refresh_skill_tile()
	_refresh_barrier_tile()
	_update_grapple_tile(_last_grapple_state, _last_grapple_dist, _last_grapple_locked, _last_grapple_cd)
	_refresh_weapon_display()


func _on_barrier_preview_updated(active: bool, mode_label: String, pitch_deg: float, distance: float) -> void:
	if _reticle != null:
		_reticle.is_wall_mode = active
		_reticle.wall_mode_label = mode_label
		_reticle.wall_pitch_deg = pitch_deg
		_reticle.wall_distance_m = distance
		_reticle.wall_charges = _barrier_charges


func _refresh_skill_banner() -> void:
	if _skill_banner == null or _skill_banner_label == null:
		return
	var k_fire := _key_label("fire", "左键")
	var k_aim := _key_label("aim", "右键")
	var k_skill := _key_label("skill_toggle", "Q")
	var k_wall := _key_label("skill_wall", "F")
	if _is_skill_equipped:
		_skill_banner.visible = true
		_skill_banner_label.text = "%s 发射 · %s 瞄准 · %s 取消" % [k_fire, k_aim, k_skill]
	elif _is_wall_equipped:
		_skill_banner.visible = true
		_skill_banner_label.text = "%s 放置 · %s 竖直/水平 · %s 取消" % [k_fire, k_aim, k_wall]
	else:
		_skill_banner.visible = false


func _on_skill_charges_changed(charges: int, max_charges: int, recharge_ratio: float) -> void:
	_skill_charges = charges
	_skill_max_charges = maxi(1, max_charges)
	_skill_recharge = clampf(recharge_ratio, 0.0, 1.0)
	if _reticle != null:
		_reticle.skill_charges = charges
	_refresh_skill_tile()
	_refresh_weapon_display()


func _on_magic_channel_changed(active: bool, aiming: bool) -> void:
	if active != _is_skill_equipped:
		_on_skill_equip_toggled(active)
	if _reticle != null and active:
		_reticle.is_ads = aiming


func _on_weapon_fired_spread(shooter: Variant, weapon_id: String, _m: Vector3, _h: Vector3, _n: Vector3, _s: String) -> void:
	if is_instance_valid(shooter) and shooter is Node and (shooter as Node).is_in_group("player"):
		add_crosshair_spread(12.0 if weapon_id == "sniper" else 4.2)


func _on_actor_damaged(victim: Variant, amount: float, hit_pos: Vector3, source: Variant, weapon_id: String, is_headshot: bool) -> void:
	if not _in_match:
		return
	var is_player_attacker := false
	if source is String:
		var ss := str(source).to_lower()
		is_player_attacker = ss == "player" or ss == _resolve_local_nickname().to_lower() or ss.contains("科大")
	elif is_instance_valid(source) and source is Node:
		is_player_attacker = (source as Node).is_in_group("player")
	if not is_player_attacker:
		return
	if is_instance_valid(victim) and victim is Node and (victim as Node).is_in_group("player"):
		return
	var w_low := weapon_id.to_lower()
	spawn_damage_number(hit_pos, amount, is_headshot, w_low.contains("debris") or w_low.contains("crush"))


func _on_killfeed_entry(killer_name: String, victim_name: String, weapon_label: String, is_headshot: bool, is_crush: bool) -> void:
	push_killfeed(killer_name, victim_name, weapon_label, is_headshot, is_crush)


func _on_actor_killed(victim_name: String, vt: int, killer_name: String, kt: int, weapon_id: String, is_headshot: bool, is_debris_crush: bool) -> void:
	var local_nick := _resolve_local_nickname()
	var is_player_kill := (killer_name == local_nick) or killer_name.to_lower() == "player" or (local_nick == _PlayerProfileScript.DEFAULT_NICKNAME and killer_name.contains("科大"))
	if is_player_kill:
		if is_debris_crush:
			show_vanquish_callout("碎块砸杀 · %s!" % victim_name, "+150", _Kit.COL_CRIMSON)
			show_debris_crush_banner("建筑碎块砸杀 · %s" % victim_name)
			if _reticle != null:
				_reticle.hitmarker_timer = 0.30
				_reticle.hitmarker_color = _Kit.COL_GOLD_BRIGHT
				_reticle.hitmarker_scale = 1.38
				_reticle.hitmarker_label = "碎块砸杀"
		elif is_headshot:
			show_vanquish_callout("爆头击败 · %s!" % victim_name, "+125", _Kit.COL_GOLD_BRIGHT)
		else:
			show_vanquish_callout("击败 %s" % victim_name, "+100", _Kit.COL_AZURE)
	if _killfeed_items.is_empty():
		push_killfeed(killer_name, victim_name, weapon_id, is_headshot, is_debris_crush, kt, vt)


func _on_debris_crush_impact(victim: Variant, _debris: Variant, damage: float, impact_pos: Vector3, attacker: Variant) -> void:
	if is_instance_valid(victim) and victim is Node and (victim as Node).is_in_group("player"):
		show_debris_crush_banner("建筑碎块撞击 · -%d" % int(round(damage)))
		_vignette_alpha = 0.44
	elif is_instance_valid(attacker) and attacker is Node and (attacker as Node).is_in_group("player"):
		show_debris_crush_banner("建筑碎块命中敌方 · +%d" % int(round(damage)))
		spawn_damage_number(impact_pos, damage, false, true)
		if _reticle != null:
			_reticle.hitmarker_timer = 0.24
			_reticle.hitmarker_color = _Kit.COL_GOLD_BRIGHT
			_reticle.hitmarker_scale = 1.24
			_reticle.hitmarker_label = "碎块重击"


func _on_building_collapsed(_bid: String, _wing_id: String, _center: Vector3, _intensity: float) -> void:
	if _in_match:
		show_vanquish_callout("楼翼坍塌!", "+200", _Kit.COL_GOLD_BRIGHT)


func _on_building_collapsed_directional(_bid: String, _wing_id: String, _center: Vector3, _dir: Vector3, _intensity: float) -> void:
	if _in_match:
		show_vanquish_callout("楼翼定向坍塌!", "+200", _Kit.COL_GOLD_BRIGHT)


func _on_blocks_destroyed(_bid: String, count: int, _center: Vector3, _mat: String) -> void:
	_destroyed_blocks_total += count


# ---------------------------------------------------------------------------
# Skill Loadout Loader
# ---------------------------------------------------------------------------
func _load_skill_loadout_defs() -> Array[Dictionary]:
	# Grapple is a universal movement ability for all players — ONLY tactical skills live in the skill dock!
	var fallback_list: Array[Dictionary] = [
		{
			"id": "arcane_blast", "display_name": "奥术爆破", "short_name": "奥术爆破", "category": "爆破技能",
			"icon": "arcane", "action": "skill_toggle", "default_key": "Q",
			"cooldown": float(_GameConfig.BOMB_SKILL.get("cooldown", 7.0)), "max_charges": int(_GameConfig.BOMB_SKILL.get("max_charges", 2)),
			"hero_slot": false, "accent_color": _Kit.COL_AMBER, "unlocked": true, "coming_soon": false,
			"description": "左键发射 · 右键瞄准",
		},
		{
			"id": "barrier_wall", "display_name": "构筑墙体", "short_name": "构筑墙体", "category": "构筑技能",
			"icon": "barrier", "action": "skill_wall", "default_key": "F",
			"cooldown": 9.0, "max_charges": 2,
			"hero_slot": false, "accent_color": _Kit.COL_CYAN, "unlocked": true, "coming_soon": false,
			"description": "左键放置 · 右键竖直/水平",
		},
	]
	var raw_entries: Array = []
	var cfg := _get_config()
	if cfg != null and cfg.has_method("get_active_skill_slots"):
		var res: Variant = cfg.call("get_active_skill_slots")
		if res is Array and not (res as Array).is_empty():
			raw_entries = res as Array
	if raw_entries.is_empty():
		raw_entries = fallback_list

	var out: Array[Dictionary] = []
	for idx in range(raw_entries.size()):
		var raw_v: Variant = raw_entries[idx]
		if not (raw_v is Dictionary):
			continue
		var src := raw_v as Dictionary
		var sid := str(src.get("id", "slot_%d" % (idx + 1)))
		if sid == "grapple" or bool(src.get("is_universal_ability", false)):
			continue
		if sid == "extensible_slot":
			continue
		var coming_soon := bool(src.get("coming_soon", not bool(src.get("unlocked", true))))
		var acc_v: Variant = src.get("accent_color", src.get("accent", _Kit.COL_AMBER if sid == "arcane_blast" else _Kit.COL_CYAN))
		var acc_col: Color = acc_v as Color if acc_v is Color else _Kit.COL_CYAN
		out.append({
			"id": sid,
			"name_zh": str(src.get("display_name", src.get("name_zh", sid))),
			"short_name": str(src.get("short_name", src.get("display_name", sid))),
			"role_zh": str(src.get("category", src.get("role_zh", "技能"))),
			"icon": str(src.get("icon", sid)),
			"key_action": str(src.get("action", src.get("key_action", ""))),
			"default_key": str(src.get("default_key", str(idx + 1))),
			"cooldown": float(src.get("cooldown", 0.0)),
			"max_charges": int(src.get("max_charges", 0)),
			"accent": acc_col,
			"coming_soon": coming_soon,
			"subtitle": str(src.get("subtitle", "已装配")),
			"description": str(src.get("description", "")),
			"hero_center": false,
		})
	return out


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


# ---------------------------------------------------------------------------
# 1. OPEN-CANVAS AAA HOMEPAGE + SLEEK SUB-SCREENS (Live 3D Hero Showcase!)
# ---------------------------------------------------------------------------
func _build_main_menu() -> void:
	_menu_root = Control.new()
	_menu_root.name = "MainMenuOverlay"
	_menu_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu_root.mouse_filter = Control.MOUSE_FILTER_PASS
	_root.add_child(_menu_root)

	# Soft Directional Left Vignette ONLY (0% -> 34% width) so sunlit USTC campus breathes wide open!
	var left_scrim := TextureRect.new()
	left_scrim.anchor_left = 0.0
	left_scrim.anchor_right = 0.36
	left_scrim.anchor_top = 0.0
	left_scrim.anchor_bottom = 1.0
	left_scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	left_scrim.stretch_mode = TextureRect.STRETCH_SCALE
	left_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left_scrim.texture = _Kit.make_linear_scrim(
		Vector2(0.0, 0.5),
		Vector2(1.0, 0.5),
		[0.0, 0.42, 0.78, 1.0],
		[
			Color(0.025, 0.030, 0.042, 0.56),
			Color(0.025, 0.030, 0.042, 0.32),
			Color(0.025, 0.030, 0.042, 0.08),
			Color(0.025, 0.030, 0.042, 0.0),
		]
	)
	_menu_root.add_child(left_scrim)

	# Subtle bottom ambient fade for micro footer + home medallions
	var bot_scrim := TextureRect.new()
	bot_scrim.anchor_left = 0.0
	bot_scrim.anchor_right = 1.0
	bot_scrim.anchor_top = 0.89
	bot_scrim.anchor_bottom = 1.0
	bot_scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bot_scrim.stretch_mode = TextureRect.STRETCH_SCALE
	bot_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bot_scrim.texture = _Kit.make_linear_scrim(
		Vector2(0.5, 1.0),
		Vector2(0.5, 0.0),
		[0.0, 0.60, 1.0],
		[Color(0.022, 0.028, 0.038, 0.38), Color(0.022, 0.028, 0.038, 0.10), Color(0.022, 0.028, 0.038, 0.0)]
	)
	_menu_root.add_child(bot_scrim)

	# --- TOP-RIGHT: Minimal Translucent Icon Utility Dock (32x32 subtle buttons) ---
	var util_dock := HBoxContainer.new()
	util_dock.anchor_left = 1.0
	util_dock.anchor_right = 1.0
	util_dock.anchor_top = 0.0
	util_dock.offset_left = -132.0
	util_dock.offset_right = -24.0
	util_dock.offset_top = 20.0
	util_dock.offset_bottom = 52.0
	util_dock.alignment = BoxContainer.ALIGNMENT_END
	util_dock.add_theme_constant_override("separation", 6)
	_menu_root.add_child(util_dock)

	_quick_window_btn = _Kit.OctIconButton.new()
	_quick_window_btn.set_icon_mode("window", false, "切换窗口 / 全屏")
	_quick_window_btn.pressed.connect(func() -> void: set_windowed_mode(not _is_windowed_mode))
	util_dock.add_child(_quick_window_btn)

	_quick_mute_btn = _Kit.OctIconButton.new()
	_quick_mute_btn.set_icon_mode("sound_on", false, "快速静音")
	_quick_mute_btn.pressed.connect(_on_quick_mute_pressed)
	util_dock.add_child(_quick_mute_btn)

	var gear_btn := _Kit.OctIconButton.new()
	gear_btn.set_icon_mode("settings", false, "自定义按键配置")
	gear_btn.pressed.connect(open_keybinds)
	util_dock.add_child(gear_btn)

	# --- TOP-RIGHT WHISPER-SUBTLE VERSION & DELTA UPDATER PILL ---
	var ver_panel := PanelContainer.new()
	ver_panel.name = "VersionUpdaterBar"
	ver_panel.anchor_left = 1.0
	ver_panel.anchor_right = 1.0
	ver_panel.anchor_top = 0.0
	ver_panel.offset_left = -414.0
	ver_panel.offset_right = -140.0
	ver_panel.offset_top = 20.0
	ver_panel.offset_bottom = 52.0
	var vp_sb := StyleBoxFlat.new()
	vp_sb.bg_color = Color(0.036, 0.044, 0.058, 0.42)
	vp_sb.border_color = Color(1.0, 1.0, 1.0, 0.12)
	vp_sb.set_border_width_all(1)
	vp_sb.set_corner_radius_all(0)
	vp_sb.content_margin_left = 10.0
	vp_sb.content_margin_right = 6.0
	vp_sb.content_margin_top = 3.0
	vp_sb.content_margin_bottom = 3.0
	ver_panel.add_theme_stylebox_override("panel", vp_sb)
	_menu_root.add_child(ver_panel)

	var ver_row := HBoxContainer.new()
	ver_row.add_theme_constant_override("separation", 8)
	ver_panel.add_child(ver_row)

	_version_label = Label.new()
	_version_label.text = "v%s" % _resolve_app_version()
	_version_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_version_label.add_theme_font_size_override("font_size", 11)
	_version_label.add_theme_color_override("font_color", Color(0.84, 0.88, 0.94, 0.82))
	ver_row.add_child(_version_label)

	_update_status_label = Label.new()
	_update_status_label.text = "已是最新"
	_update_status_label.visible = false
	_update_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_update_status_label.clip_text = true
	_update_status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_update_status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_update_status_label.add_theme_font_size_override("font_size", 10)
	_update_status_label.add_theme_color_override("font_color", _Kit.COL_TEXT_MUTED)
	ver_row.add_child(_update_status_label)

	var ver_sp := Control.new()
	ver_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ver_row.add_child(ver_sp)

	_update_btn = _Kit.KineticButton.new()
	_update_btn.variant = "brass"
	_update_btn.label_text = "检查更新"
	_update_btn.cjk_font = _cjk_font
	_update_btn.custom_minimum_size = Vector2(72.0, 24.0)
	_update_btn.pressed.connect(_on_update_btn_pressed)
	ver_row.add_child(_update_btn)

	# ========================================================================
	# VIEW A: REFINED OPEN-CANVAS AAA HOMEPAGE ("home")
	# ========================================================================
	_home_overlay = Control.new()
	_home_overlay.name = "AAAHomeOverlay"
	_home_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_home_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_root.add_child(_home_overlay)

	# Top-Left Minimalist Crest + High-Craft Title Lockup (ZERO neon glow!)
	var lockup_row := HBoxContainer.new()
	lockup_row.anchor_left = 0.0
	lockup_row.anchor_top = 0.0
	lockup_row.offset_left = 48.0
	lockup_row.offset_top = 34.0
	lockup_row.offset_right = 490.0
	lockup_row.offset_bottom = 104.0
	lockup_row.add_theme_constant_override("separation", 14)
	lockup_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_home_overlay.add_child(lockup_row)

	var crest := _Kit.make_emblem_rect(54.0)
	if crest.texture != null:
		lockup_row.add_child(crest)

	var title_stack := VBoxContainer.new()
	title_stack.alignment = BoxContainer.ALIGNMENT_CENTER
	title_stack.add_theme_constant_override("separation", 4)
	title_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lockup_row.add_child(title_stack)

	var main_title := _Kit.make_shadow_label("Campus Fight", 32, _Kit.COL_TEXT_PRIMARY)
	title_stack.add_child(main_title)

	var wedge := GoldUnderlineWedge.new()
	title_stack.add_child(wedge)

	# Whisper-Subtle Inline Callsign ("呼号") Bar (translucent smoked glass, no clunky dark slab)
	var callsign_panel := PanelContainer.new()
	callsign_panel.name = "HomeCallsignBar"
	callsign_panel.anchor_left = 0.0
	callsign_panel.anchor_top = 0.0
	callsign_panel.offset_left = 48.0
	callsign_panel.offset_top = 114.0
	callsign_panel.offset_right = 318.0
	callsign_panel.offset_bottom = 146.0
	var cs_sb := StyleBoxFlat.new()
	cs_sb.bg_color = Color(0.036, 0.044, 0.058, 0.40)
	cs_sb.border_color = Color(1.0, 1.0, 1.0, 0.12)
	cs_sb.set_border_width_all(1)
	cs_sb.set_corner_radius_all(0)
	cs_sb.content_margin_left = 10.0
	cs_sb.content_margin_right = 5.0
	cs_sb.content_margin_top = 3.0
	cs_sb.content_margin_bottom = 3.0
	callsign_panel.add_theme_stylebox_override("panel", cs_sb)
	_home_overlay.add_child(callsign_panel)

	var cs_row := HBoxContainer.new()
	cs_row.add_theme_constant_override("separation", 6)
	callsign_panel.add_child(cs_row)

	var cs_tag := Label.new()
	cs_tag.text = "呼号"
	cs_tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cs_tag.add_theme_font_size_override("font_size", 11)
	cs_tag.add_theme_color_override("font_color", Color(0.76, 0.80, 0.86, 0.72))
	cs_row.add_child(cs_tag)

	_home_nick_edit = LineEdit.new()
	_home_nick_edit.text = _resolve_local_nickname()
	_home_nick_edit.placeholder_text = "输入呼号"
	_home_nick_edit.max_length = 16
	_home_nick_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_Kit.style_line_edit(_home_nick_edit)
	_home_nick_edit.custom_minimum_size.y = 24.0
	_home_nick_edit.text_submitted.connect(func(_t: String) -> void: _on_home_nick_apply_pressed())
	cs_row.add_child(_home_nick_edit)

	_home_nick_apply_btn = _Kit.KineticButton.new()
	_home_nick_apply_btn.variant = "brass"
	_home_nick_apply_btn.label_text = "应用"
	_home_nick_apply_btn.cjk_font = _cjk_font
	_home_nick_apply_btn.custom_minimum_size = Vector2(46.0, 24.0)
	_home_nick_apply_btn.pressed.connect(_on_home_nick_apply_pressed)
	cs_row.add_child(_home_nick_apply_btn)

	_home_nick_feedback = Label.new()
	_home_nick_feedback.text = "已保存"
	_home_nick_feedback.visible = false
	_home_nick_feedback.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_home_nick_feedback.add_theme_font_size_override("font_size", 10)
	_home_nick_feedback.add_theme_color_override("font_color", _Kit.COL_AMBER)
	cs_row.add_child(_home_nick_feedback)

	# Mid-Left Typography-First Floating Navigation Stack (borderless hover wash!)
	var menu_stack := VBoxContainer.new()
	menu_stack.anchor_left = 0.0
	menu_stack.anchor_top = 0.0
	menu_stack.offset_left = 48.0
	menu_stack.offset_top = 168.0
	menu_stack.offset_right = 340.0
	menu_stack.offset_bottom = 498.0
	menu_stack.add_theme_constant_override("separation", 6)
	menu_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_home_overlay.add_child(menu_stack)

	var quick_play := _Kit.KineticButton.new()
	quick_play.variant = "hero_gold"
	quick_play.icon_kind = "play"
	quick_play.label_text = "快速开战"
	quick_play.sub_text = "混战模式"
	quick_play.cjk_font = _cjk_font
	quick_play.custom_minimum_size = Vector2(270.0, 50.0)
	quick_play.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	quick_play.pressed.connect(_on_deploy_pressed)
	menu_stack.add_child(quick_play)

	var gap_after_cta := Control.new()
	gap_after_cta.custom_minimum_size.y = 8.0
	menu_stack.add_child(gap_after_cta)

	var nav_defs := [
		["单人模式", "drill", "single"],
		["创建房间", "host", "host"],
		["加入房间", "join", "join"],
		["装备与按键", "loadout", "loadout"],
	]
	for nd: Array in nav_defs:
		var kbtn := _Kit.KineticButton.new()
		kbtn.variant = "menu"
		kbtn.label_text = str(nd[0])
		kbtn.icon_kind = str(nd[1])
		kbtn.cjk_font = _cjk_font
		kbtn.custom_minimum_size = Vector2(246.0, 38.0)
		kbtn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		var tab_target := str(nd[2])
		kbtn.pressed.connect(func() -> void: select_menu_tab(tab_target))
		menu_stack.add_child(kbtn)

	var gap_quit := Control.new()
	gap_quit.custom_minimum_size.y = 10.0
	menu_stack.add_child(gap_quit)

	var quit_ghost := _Kit.KineticButton.new()
	quit_ghost.variant = "ghost"
	quit_ghost.icon_kind = "quit"
	quit_ghost.label_text = "退出游戏"
	quit_ghost.cjk_font = _cjk_font
	quit_ghost.custom_minimum_size = Vector2(140.0, 28.0)
	quit_ghost.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	quit_ghost.pressed.connect(_on_quit_pressed)
	menu_stack.add_child(quit_ghost)

	# Bottom-Right Minimal Active Skills Strip (ONLY tactical skills Q & F — Grapple is universal!)
	_home_medallion_box = HBoxContainer.new()
	_home_medallion_box.anchor_left = 1.0
	_home_medallion_box.anchor_right = 1.0
	_home_medallion_box.anchor_top = 1.0
	_home_medallion_box.anchor_bottom = 1.0
	_home_medallion_box.offset_left = -180.0
	_home_medallion_box.offset_right = -24.0
	_home_medallion_box.offset_top = -86.0
	_home_medallion_box.offset_bottom = -14.0
	_home_medallion_box.alignment = BoxContainer.ALIGNMENT_END
	_home_medallion_box.add_theme_constant_override("separation", 8)
	_home_medallion_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_home_overlay.add_child(_home_medallion_box)
	_rebuild_home_medallions()

	# Bottom-Left Whisper-Clean Micro Footer
	var footer := _Kit.make_shadow_label("Campus Fight · Esc 设置", 10, Color(0.84, 0.87, 0.92, 0.66))
	footer.add_theme_color_override("font_shadow_color", Color(0.01, 0.015, 0.025, 0.85))
	footer.add_theme_constant_override("shadow_offset_x", 0)
	footer.add_theme_constant_override("shadow_offset_y", 1)
	footer.anchor_left = 0.0
	footer.anchor_top = 1.0
	footer.anchor_bottom = 1.0
	footer.offset_left = 48.0
	footer.offset_right = 460.0
	footer.offset_top = -28.0
	footer.offset_bottom = -12.0
	_home_overlay.add_child(footer)

	# ========================================================================
	# VIEW B: MINIMALIST OPEN-CANVAS SUB-SCREENS (Matches Homepage Aesthetic!)
	# ========================================================================
	_subscreen_root = Control.new()
	_subscreen_root.name = "AAASubscreenRoot"
	_subscreen_root.visible = false
	_subscreen_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_subscreen_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_root.add_child(_subscreen_root)

	# Extra-smooth left-rail atmospheric gradient (zero heavy box frame!)
	var sub_scrim := TextureRect.new()
	sub_scrim.anchor_left = 0.0
	sub_scrim.anchor_right = 0.50
	sub_scrim.anchor_top = 0.0
	sub_scrim.anchor_bottom = 1.0
	sub_scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sub_scrim.stretch_mode = TextureRect.STRETCH_SCALE
	sub_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sub_scrim.texture = _Kit.make_linear_scrim(
		Vector2(0.0, 0.5),
		Vector2(1.0, 0.5),
		[0.0, 0.58, 0.84, 1.0],
		[
			Color(0.020, 0.025, 0.036, 0.78),
			Color(0.020, 0.025, 0.036, 0.62),
			Color(0.020, 0.025, 0.036, 0.22),
			Color(0.020, 0.025, 0.036, 0.0),
		]
	)
	_subscreen_root.add_child(sub_scrim)

	# Top Borderless Typography Navigation Ribbon (← 主页 + gold-underlined tabs)
	var nav_ribbon := HBoxContainer.new()
	nav_ribbon.anchor_left = 0.0
	nav_ribbon.anchor_top = 0.0
	nav_ribbon.offset_left = 48.0
	nav_ribbon.offset_top = 24.0
	nav_ribbon.offset_right = 560.0
	nav_ribbon.offset_bottom = 58.0
	nav_ribbon.add_theme_constant_override("separation", 6)
	_subscreen_root.add_child(nav_ribbon)

	var back_btn := _Kit.MinimalTabButton.new()
	back_btn.label_text = "← 主页"
	back_btn.cjk_font = _cjk_font
	back_btn.custom_minimum_size = Vector2(72.0, 32.0)
	back_btn.pressed.connect(func() -> void: select_menu_tab("home"))
	nav_ribbon.add_child(back_btn)

	for tab_d: Array in [
		["single", "单人模式"],
		["host", "创建房间"],
		["join", "加入房间"],
		["loadout", "装备按键"],
	]:
		var tk := str(tab_d[0])
		var tab := _Kit.NavRibbonTab.new()
		tab.label_text = str(tab_d[1])
		tab.cjk_font = _cjk_font
		tab.custom_minimum_size = Vector2(86.0, 32.0)
		tab.pressed.connect(func() -> void: select_menu_tab(tk))
		nav_ribbon.add_child(tab)
		_sub_nav_tabs[tk] = tab

	# Open Borderless Left Column Container (x: 48..452 — zero heavy outer box!)
	var frame_body := VBoxContainer.new()
	frame_body.name = "SubscreenMinimalRail"
	frame_body.anchor_left = 0.0
	frame_body.anchor_top = 0.0
	frame_body.anchor_bottom = 1.0
	frame_body.offset_left = 48.0
	frame_body.offset_right = 452.0
	frame_body.offset_top = 78.0
	frame_body.offset_bottom = -36.0
	frame_body.add_theme_constant_override("separation", 10)
	_subscreen_root.add_child(frame_body)

	# --- SUB-SCREEN 1: MINIMALIST SINGLEPLAYER ("single") ---
	_singleplayer_view = VBoxContainer.new()
	_singleplayer_view.name = "SingleplayerView"
	_singleplayer_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_singleplayer_view.add_theme_constant_override("separation", 13)
	frame_body.add_child(_singleplayer_view)

	var sp_title := _Kit.make_shadow_label("单人模式", 24, _Kit.COL_TEXT_PRIMARY)
	_singleplayer_view.add_child(sp_title)
	var sp_wedge := GoldUnderlineWedge.new()
	_singleplayer_view.add_child(sp_wedge)

	_add_chip_row(_singleplayer_view, "模式", [
		{"key": "ffa", "label": "混战"},
		{"key": "tdm", "label": "红蓝"},
		{"key": "domination", "label": "据点"},
		{"key": "sandbox", "label": "沙盒"},
	], _mode_buttons, func(k: String) -> void:
		_selected_mode = k
		_refresh_chips(_mode_buttons, k)
		_selected_bots = _clamp_bots_for_mode(k, _selected_bots)
		_sync_sp_sliders_for_mode(k)
	)

	_sp_bots_slider = _Kit.MinimalSlider.new()
	_sp_bots_slider.cjk_font = _cjk_font
	_sp_bots_slider.value_changed.connect(func(v: float) -> void:
		_selected_bots = _clamp_bots_for_mode(_selected_mode, int(round(v)))
	)
	_singleplayer_view.add_child(_sp_bots_slider)

	_sp_diff_slider = _Kit.MinimalSlider.new()
	_sp_diff_slider.cjk_font = _cjk_font
	_sp_diff_slider.configure_discrete("难度", PackedStringArray(["轻松", "标准", "困难"]), _diff_key_to_idx(_selected_difficulty))
	_sp_diff_slider.value_changed.connect(func(v: float) -> void:
		_selected_difficulty = _diff_idx_to_key(int(round(v)))
	)
	_singleplayer_view.add_child(_sp_diff_slider)

	_sp_target_slider = _Kit.MinimalSlider.new()
	_sp_target_slider.cjk_font = _cjk_font
	_sp_target_slider.value_changed.connect(func(v: float) -> void:
		_selected_target_kills = maxi(1, int(round(v)))
	)
	_singleplayer_view.add_child(_sp_target_slider)

	_sp_gfx_slider = _Kit.MinimalSlider.new()
	_sp_gfx_slider.cjk_font = _cjk_font
	_sp_gfx_slider.configure_discrete("画质", PackedStringArray(["流畅", "高", "极致"]), _gfx_key_to_idx(_selected_graphics))
	_sp_gfx_slider.value_changed.connect(func(v: float) -> void:
		_set_graphics_selection(_gfx_idx_to_key(int(round(v))))
	)
	_singleplayer_view.add_child(_sp_gfx_slider)
	_sync_sp_sliders_for_mode(_selected_mode)

	var sp_spacer := Control.new()
	sp_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_singleplayer_view.add_child(sp_spacer)

	var deploy_btn := _Kit.KineticButton.new()
	deploy_btn.variant = "hero_gold"
	deploy_btn.icon_kind = "play"
	deploy_btn.label_text = "开始战斗"
	deploy_btn.cjk_font = _cjk_font
	deploy_btn.custom_minimum_size.y = 50.0
	deploy_btn.pressed.connect(_on_deploy_pressed)
	_singleplayer_view.add_child(deploy_btn)

	# --- SUB-SCREEN 2: MINIMALIST LOADOUT & KEYBINDS ("loadout") ---
	_loadout_view = VBoxContainer.new()
	_loadout_view.name = "LoadoutShowcaseView"
	_loadout_view.visible = false
	_loadout_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_loadout_view.add_theme_constant_override("separation", 10)
	frame_body.add_child(_loadout_view)

	var lo_title := _Kit.make_shadow_label("装备与按键", 24, _Kit.COL_TEXT_PRIMARY)
	_loadout_view.add_child(lo_title)
	var lo_wedge := GoldUnderlineWedge.new()
	_loadout_view.add_child(lo_wedge)

	var w_hdr := _Kit.SectionHeader.new()
	w_hdr.title_text = "武器"
	w_hdr.cjk_font = _cjk_font
	_loadout_view.add_child(w_hdr)

	var w_col := VBoxContainer.new()
	w_col.add_theme_constant_override("separation", 4)
	_loadout_view.add_child(w_col)

	for wd: Array in [
		["rifle", "QBZ-191 战术步枪", "[1] 消音全息 · 无限弹药", "rifle"],
		["sniper", "CS/LR4 战术狙击枪", "[2] 4× 密位镜 · 无限弹药", "sniper"],
	]:
		var wcard := ShowcaseGearCard.new()
		wcard.title_text = str(wd[1])
		wcard.subtitle_text = str(wd[2])
		wcard.icon_kind = str(wd[3])
		wcard.accent_color = _Kit.COL_GOLD_BRIGHT
		wcard.cjk_font = _cjk_font
		wcard.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		wcard.custom_minimum_size.y = 48.0
		var pm := str(wd[0])
		wcard.pressed.connect(func() -> void: set_hero_preview_mode(pm))
		w_col.add_child(wcard)
		_loadout_weapon_cards[pm] = wcard

	var sk_hdr := _Kit.SectionHeader.new()
	sk_hdr.title_text = "技能与机动"
	sk_hdr.cjk_font = _cjk_font
	_loadout_view.add_child(sk_hdr)

	_loadout_skill_box = VBoxContainer.new()
	_loadout_skill_box.add_theme_constant_override("separation", 4)
	_loadout_view.add_child(_loadout_skill_box)
	_rebuild_loadout_skill_cards()

	_loadout_grapple_card = ShowcaseGearCard.new()
	_loadout_grapple_card.title_text = "[%s] 战术抓钩" % _key_label("grapple", "E")
	_loadout_grapple_card.subtitle_text = "通用钢索机动"
	_loadout_grapple_card.tag_text = "通用"
	_loadout_grapple_card.icon_kind = "grapple"
	_loadout_grapple_card.accent_color = _Kit.COL_CYAN
	_loadout_grapple_card.cjk_font = _cjk_font
	_loadout_grapple_card.custom_minimum_size.y = 46.0
	_loadout_grapple_card.pressed.connect(func() -> void: set_hero_preview_mode("grapple"))
	_loadout_view.add_child(_loadout_grapple_card)

	var lo_spacer := Control.new()
	lo_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_loadout_view.add_child(lo_spacer)

	var kb_cta := _Kit.KineticButton.new()
	kb_cta.variant = "hero_gold"
	kb_cta.label_text = "按键设置"
	kb_cta.cjk_font = _cjk_font
	kb_cta.custom_minimum_size.y = 46.0
	kb_cta.pressed.connect(open_keybinds)
	_loadout_view.add_child(kb_cta)

	# --- SUB-SCREEN 3: MULTIPLAYER LOBBY PANEL ("host" / "join" / "lobby") ---
	_lobby_panel = LobbyPanelScript.new()
	_lobby_panel.name = "MultiplayerLobbyPanel"
	_lobby_panel.visible = false
	_lobby_panel.multiplayer_match_start_requested.connect(func(s: Dictionary) -> void:
		multiplayer_match_start_requested.emit(s)
	)
	_lobby_panel.multiplayer_leave_requested.connect(func() -> void:
		multiplayer_leave_requested.emit()
	)
	_lobby_panel.lobby_active_state_changed.connect(func(active_lobby: bool) -> void:
		if not _in_match:
			menu_view_changed.emit("lobby" if active_lobby else _active_menu_tab)
	)
	frame_body.add_child(_lobby_panel)

	# Initialize tab states & default hero preview
	_refresh_chips(_mode_buttons, _selected_mode)
	set_hero_preview_mode("rifle")


func _rebuild_home_medallions() -> void:
	if _home_medallion_box == null:
		return
	for child in _home_medallion_box.get_children():
		child.queue_free()
	for def in _ability_slot_defs:
		var sid := str(def.get("id", ""))
		var coming_soon := bool(def.get("coming_soon", false))
		var k_act := str(def.get("key_action", ""))
		var k_def := str(def.get("default_key", "3"))
		var key_disp := _key_label(k_act, k_def) if k_act != "" else k_def
		var med := HomeSkillMedallion.new()
		med.key_text = key_disp
		med.short_label = str(def.get("short_name", def.get("name_zh", sid)))
		med.icon_kind = str(def.get("icon", sid))
		med.accent_color = def.get("accent", _Kit.COL_AZURE) as Color
		med.is_coming_soon = coming_soon
		med.cjk_font = _cjk_font
		var target_preview := "magic" if sid in ["arcane_blast", "demolition_bomb"] else ("grapple" if sid == "grapple" else "rifle")
		med.pressed.connect(func() -> void:
			select_menu_tab("loadout")
			set_hero_preview_mode(target_preview)
		)
		_home_medallion_box.add_child(med)


func _rebuild_loadout_skill_cards() -> void:
	if _loadout_skill_box == null:
		return
	for child in _loadout_skill_box.get_children():
		child.queue_free()
	for def in _ability_slot_defs:
		var sid := str(def.get("id", ""))
		var coming_soon := bool(def.get("coming_soon", false))
		var k_act := str(def.get("key_action", ""))
		var k_def := str(def.get("default_key", "3"))
		var key_disp := _key_label(k_act, k_def) if k_act != "" else k_def
		var card := ShowcaseGearCard.new()
		card.title_text = "[%s] %s" % [key_disp, str(def.get("name_zh", sid))]
		card.subtitle_text = str(def.get("description", "战术技能模块"))
		card.tag_text = str(def.get("subtitle", "已装配"))
		card.icon_kind = str(def.get("icon", sid))
		card.accent_color = def.get("accent", _Kit.COL_CYAN) as Color
		card.is_coming_soon = coming_soon
		card.cjk_font = _cjk_font
		card.custom_minimum_size.y = 54.0
		var pm := "magic" if sid in ["arcane_blast", "demolition_bomb"] else ("grapple" if sid == "grapple" else "")
		card.set_meta("preview_mode", pm)
		card.set_selected(pm != "" and pm == _active_preview_mode)
		if pm != "":
			card.pressed.connect(func() -> void: set_hero_preview_mode(pm))
		_loadout_skill_box.add_child(card)


# ---------------------------------------------------------------------------
# 2. UNIFIED COMBAT HUD (Winged Scoreboard, PvZ:GW Dock, Shield HP, Weapon Gauge)
# ---------------------------------------------------------------------------
func _build_combat_hud() -> void:
	_combat_root = Control.new()
	_combat_root.name = "CombatHUD"
	_combat_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_combat_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_combat_root)

	var hud_bot_scrim := TextureRect.new()
	hud_bot_scrim.anchor_left = 0.0
	hud_bot_scrim.anchor_right = 1.0
	hud_bot_scrim.anchor_top = 0.85
	hud_bot_scrim.anchor_bottom = 1.0
	hud_bot_scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	hud_bot_scrim.stretch_mode = TextureRect.STRETCH_SCALE
	hud_bot_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_bot_scrim.texture = _Kit.make_linear_scrim(
		Vector2(0.5, 1.0),
		Vector2(0.5, 0.0),
		[0.0, 0.55, 1.0],
		[Color(0.02, 0.025, 0.036, 0.28), Color(0.02, 0.025, 0.036, 0.08), Color(0.02, 0.025, 0.036, 0.0)]
	)
	_combat_root.add_child(hud_bot_scrim)

	_damage_vignette = ColorRect.new()
	_damage_vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_damage_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_damage_vignette.color = Color(0.80, 0.08, 0.06, 0.0)
	_combat_root.add_child(_damage_vignette)

	_damage_num_layer = Control.new()
	_damage_num_layer.name = "FloatingDamagePool"
	_damage_num_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_damage_num_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_root.add_child(_damage_num_layer)
	_init_damage_number_pool()

	_reticle = TacticalReticleLayer.new()
	_reticle.name = "TacticalReticleLayer"
	_reticle.cjk_font = _cjk_font
	_reticle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_root.add_child(_reticle)

	# Top-Left Sleek Tactical Radar + Borderless Legend ("◆ 玩家  ● AI")
	_minimap = MinimapScript.new()
	_minimap.name = "CampusMinimap"
	_minimap.anchor_left = 0.0
	_minimap.anchor_top = 0.0
	_minimap.offset_left = 18.0
	_minimap.offset_top = 16.0
	_minimap.offset_right = 192.0
	_minimap.offset_bottom = 210.0
	_combat_root.add_child(_minimap)

	# Top-Center Custom Winged Chamfered Match Scoreboard + Alerts
	var top_center := VBoxContainer.new()
	top_center.anchor_left = 0.25
	top_center.anchor_right = 0.75
	top_center.anchor_top = 0.0
	top_center.offset_top = 12.0
	top_center.add_theme_constant_override("separation", 6)
	top_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_root.add_child(top_center)

	_winged_scoreboard = _Kit.WingedScoreboard.new()
	_winged_scoreboard.cjk_font = _cjk_font
	_winged_scoreboard.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	top_center.add_child(_winged_scoreboard)

	_dom_strip_widget = DominationStripWidget.new()
	_dom_strip_widget.cjk_font = _cjk_font
	_dom_strip_widget.visible = false
	_dom_strip_widget.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	top_center.add_child(_dom_strip_widget)

	_supply_callout_banner = PanelContainer.new()
	_supply_callout_banner.visible = false
	_supply_callout_banner.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var sc_sb := StyleBoxFlat.new()
	sc_sb.bg_color = Color(0.042, 0.052, 0.072, 0.86)
	sc_sb.border_color = _Kit.COL_GOLD_BRIGHT
	sc_sb.border_width_left = 3
	sc_sb.border_width_right = 3
	sc_sb.set_corner_radius_all(2)
	sc_sb.content_margin_left = 14.0
	sc_sb.content_margin_right = 14.0
	sc_sb.content_margin_top = 3.0
	sc_sb.content_margin_bottom = 3.0
	_supply_callout_banner.add_theme_stylebox_override("panel", sc_sb)
	top_center.add_child(_supply_callout_banner)

	_supply_callout_label = Label.new()
	_supply_callout_label.text = "量子补给投放"
	_supply_callout_label.add_theme_font_size_override("font_size", 12)
	_supply_callout_label.add_theme_color_override("font_color", _Kit.COL_GOLD_BRIGHT)
	_supply_callout_banner.add_child(_supply_callout_label)

	_debris_banner = PanelContainer.new()
	_debris_banner.visible = false
	_debris_banner.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var db_sb := StyleBoxFlat.new()
	db_sb.bg_color = Color(0.08, 0.06, 0.06, 0.88)
	db_sb.border_color = _Kit.COL_GOLD_BRIGHT
	db_sb.border_width_left = 3
	db_sb.border_width_right = 3
	db_sb.set_corner_radius_all(2)
	db_sb.content_margin_left = 16.0
	db_sb.content_margin_right = 16.0
	db_sb.content_margin_top = 4.0
	db_sb.content_margin_bottom = 4.0
	_debris_banner.add_theme_stylebox_override("panel", db_sb)
	top_center.add_child(_debris_banner)

	_debris_banner_label = Label.new()
	_debris_banner_label.text = "建筑碎块撞击"
	_debris_banner_label.add_theme_font_size_override("font_size", 14)
	_debris_banner_label.add_theme_color_override("font_color", _Kit.COL_GOLD_BRIGHT)
	_debris_banner.add_child(_debris_banner_label)

	_wing_stress_banner = PanelContainer.new()
	_wing_stress_banner.name = "WingStressBanner"
	_wing_stress_banner.visible = false
	_wing_stress_banner.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_wing_stress_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ws_sb := StyleBoxFlat.new()
	ws_sb.bg_color = Color(0.085, 0.062, 0.032, 0.90)
	ws_sb.border_color = Color("F59E0B")
	ws_sb.border_width_left = 3
	ws_sb.border_width_right = 3
	ws_sb.border_width_top = 1
	ws_sb.border_width_bottom = 1
	ws_sb.set_corner_radius_all(2)
	ws_sb.content_margin_left = 16.0
	ws_sb.content_margin_right = 16.0
	ws_sb.content_margin_top = 4.0
	ws_sb.content_margin_bottom = 4.0
	_wing_stress_banner.add_theme_stylebox_override("panel", ws_sb)
	top_center.add_child(_wing_stress_banner)

	_wing_stress_banner_label = Label.new()
	_wing_stress_banner_label.text = "⚠ 承重危急!"
	_wing_stress_banner_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wing_stress_banner_label.add_theme_font_size_override("font_size", 14)
	_wing_stress_banner_label.add_theme_color_override("font_color", Color("F59E0B"))
	_wing_stress_banner.add_child(_wing_stress_banner_label)

	_skill_banner = PanelContainer.new()
	_skill_banner.visible = false
	_skill_banner.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var sk_sb := StyleBoxFlat.new()
	sk_sb.bg_color = Color(0.036, 0.044, 0.058, 0.56)
	sk_sb.border_color = Color(1.0, 1.0, 1.0, 0.16)
	sk_sb.border_width_bottom = 1
	sk_sb.set_corner_radius_all(0)
	sk_sb.content_margin_left = 12.0
	sk_sb.content_margin_right = 12.0
	sk_sb.content_margin_top = 3.0
	sk_sb.content_margin_bottom = 3.0
	_skill_banner.add_theme_stylebox_override("panel", sk_sb)
	top_center.add_child(_skill_banner)

	_skill_banner_label = Label.new()
	_skill_banner_label.text = "奥术爆破就绪 · 左键发射 · 右键聚能 · Q 取消"
	_skill_banner_label.add_theme_font_size_override("font_size", 11)
	_skill_banner_label.add_theme_color_override("font_color", Color(0.94, 0.96, 0.98, 0.90))
	_skill_banner.add_child(_skill_banner_label)

	# Top-Right Whisper-Clean Ping + FPS & Kill Feed
	var tr_box := VBoxContainer.new()
	tr_box.anchor_left = 0.68
	tr_box.anchor_right = 1.0
	tr_box.anchor_top = 0.0
	tr_box.offset_top = 16.0
	tr_box.offset_right = -22.0
	tr_box.add_theme_constant_override("separation", 6)
	tr_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_root.add_child(tr_box)

	var perf_pill := PanelContainer.new()
	perf_pill.size_flags_horizontal = Control.SIZE_SHRINK_END
	perf_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var perf_sb := StyleBoxFlat.new()
	perf_sb.bg_color = Color(0.036, 0.044, 0.058, 0.40)
	perf_sb.border_color = Color(1.0, 1.0, 1.0, 0.10)
	perf_sb.set_border_width_all(1)
	perf_sb.set_corner_radius_all(0)
	perf_sb.content_margin_left = 8.0
	perf_sb.content_margin_right = 8.0
	perf_sb.content_margin_top = 2.0
	perf_sb.content_margin_bottom = 2.0
	perf_pill.add_theme_stylebox_override("panel", perf_sb)
	tr_box.add_child(perf_pill)

	var perf_row := HBoxContainer.new()
	perf_row.alignment = BoxContainer.ALIGNMENT_END
	perf_row.add_theme_constant_override("separation", 10)
	perf_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	perf_pill.add_child(perf_row)

	_ping_label = _Kit.make_shadow_label("● 0 ms", 11, _Kit.COL_EMERALD)
	_ping_label.visible = false
	perf_row.add_child(_ping_label)

	_fps_label = _Kit.make_shadow_label("60 FPS", 11, Color(0.90, 0.88, 0.82, 0.88))
	perf_row.add_child(_fps_label)

	_killfeed_box = VBoxContainer.new()
	_killfeed_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	_killfeed_box.size_flags_horizontal = Control.SIZE_SHRINK_END
	_killfeed_box.add_theme_constant_override("separation", 4)
	_killfeed_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr_box.add_child(_killfeed_box)

	# Upper-Center Kinetic Accolade Medal Banner (clear of scoreboard, domination strip & killfeed)
	var acc_anchor := CenterContainer.new()
	acc_anchor.anchor_left = 0.28
	acc_anchor.anchor_right = 0.72
	acc_anchor.anchor_top = 0.15
	acc_anchor.anchor_bottom = 0.22
	acc_anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_root.add_child(acc_anchor)

	_accolade_banner = PanelContainer.new()
	_accolade_banner.visible = false
	_accolade_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ac_sb := StyleBoxFlat.new()
	ac_sb.bg_color = Color(0.050, 0.058, 0.084, 0.92)
	ac_sb.border_color = _Kit.COL_GOLD_BRIGHT
	ac_sb.border_width_left = 4
	ac_sb.border_width_right = 4
	ac_sb.border_width_top = 1
	ac_sb.border_width_bottom = 2
	ac_sb.set_corner_radius_all(2)
	ac_sb.content_margin_left = 18.0
	ac_sb.content_margin_right = 18.0
	ac_sb.content_margin_top = 5.0
	ac_sb.content_margin_bottom = 5.0
	_accolade_banner.add_theme_stylebox_override("panel", ac_sb)
	acc_anchor.add_child(_accolade_banner)

	var ac_row := HBoxContainer.new()
	ac_row.add_theme_constant_override("separation", 10)
	ac_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_accolade_banner.add_child(ac_row)

	_accolade_title_label = Label.new()
	_accolade_title_label.text = "双杀"
	_accolade_title_label.add_theme_font_size_override("font_size", 18)
	_accolade_title_label.add_theme_color_override("font_color", _Kit.COL_GOLD_BRIGHT)
	ac_row.add_child(_accolade_title_label)

	_accolade_detail_label = Label.new()
	_accolade_detail_label.text = ""
	_accolade_detail_label.visible = false
	_accolade_detail_label.add_theme_font_size_override("font_size", 13)
	_accolade_detail_label.add_theme_color_override("font_color", _Kit.COL_CHAMPAGNE)
	ac_row.add_child(_accolade_detail_label)

	# Lower-Center Vanquish Callout Banner
	var vanq_anchor := CenterContainer.new()
	vanq_anchor.anchor_left = 0.25
	vanq_anchor.anchor_right = 0.75
	vanq_anchor.anchor_top = 0.69
	vanq_anchor.anchor_bottom = 0.77
	vanq_anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_root.add_child(vanq_anchor)

	_vanquish_banner = PanelContainer.new()
	_vanquish_banner.visible = false
	_vanquish_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v_sb := StyleBoxFlat.new()
	v_sb.bg_color = Color(0.055, 0.066, 0.095, 0.92)
	v_sb.border_color = _Kit.COL_GOLD_BRIGHT
	v_sb.border_width_left = 4
	v_sb.border_width_right = 4
	v_sb.border_width_top = 1
	v_sb.border_width_bottom = 2
	v_sb.set_corner_radius_all(2)
	v_sb.content_margin_left = 18.0
	v_sb.content_margin_right = 18.0
	v_sb.content_margin_top = 6.0
	v_sb.content_margin_bottom = 6.0
	_vanquish_banner.add_theme_stylebox_override("panel", v_sb)
	vanq_anchor.add_child(_vanquish_banner)

	var v_row := HBoxContainer.new()
	v_row.add_theme_constant_override("separation", 12)
	v_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vanquish_banner.add_child(v_row)

	_vanquish_title_label = Label.new()
	_vanquish_title_label.text = "击败 墨子号"
	_vanquish_title_label.add_theme_font_size_override("font_size", 17)
	_vanquish_title_label.add_theme_color_override("font_color", _Kit.COL_IVORY)
	v_row.add_child(_vanquish_title_label)

	_vanquish_points_label = Label.new()
	_vanquish_points_label.text = "+100"
	_vanquish_points_label.add_theme_font_size_override("font_size", 17)
	_vanquish_points_label.add_theme_color_override("font_color", _Kit.COL_GOLD_BRIGHT)
	v_row.add_child(_vanquish_points_label)

	# Bottom-Left Minimalist Health & Universal Mobility Cluster (Smoked-Glass Panel)
	var bl_panel := PanelContainer.new()
	bl_panel.name = "BottomLeftSmokedPanel"
	bl_panel.anchor_left = 0.0
	bl_panel.anchor_top = 1.0
	bl_panel.anchor_bottom = 1.0
	bl_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bl_panel.offset_left = 20.0
	bl_panel.offset_right = 304.0
	bl_panel.offset_top = -82.0
	bl_panel.offset_bottom = -14.0
	bl_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bl_sb := StyleBoxFlat.new()
	bl_sb.bg_color = Color(0.022, 0.028, 0.040, 0.44)
	bl_sb.border_color = Color(1.0, 1.0, 1.0, 0.10)
	bl_sb.set_border_width_all(1)
	bl_sb.border_width_left = 2
	bl_sb.set_corner_radius_all(0)
	bl_sb.content_margin_left = 11.0
	bl_sb.content_margin_right = 11.0
	bl_sb.content_margin_top = 6.0
	bl_sb.content_margin_bottom = 6.0
	bl_panel.add_theme_stylebox_override("panel", bl_sb)
	_combat_root.add_child(bl_panel)

	var bl_box := VBoxContainer.new()
	bl_box.alignment = BoxContainer.ALIGNMENT_END
	bl_box.add_theme_constant_override("separation", 3)
	bl_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bl_panel.add_child(bl_box)

	_buff_pill_panel = PanelContainer.new()
	_buff_pill_panel.visible = false
	_buff_pill_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_buff_pill_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bp_sb := StyleBoxFlat.new()
	bp_sb.bg_color = Color(0.036, 0.048, 0.068, 0.76)
	bp_sb.border_color = _Kit.COL_CYAN
	bp_sb.border_width_left = 3
	bp_sb.set_corner_radius_all(2)
	bp_sb.content_margin_left = 10.0
	bp_sb.content_margin_right = 10.0
	bp_sb.content_margin_top = 2.0
	bp_sb.content_margin_bottom = 2.0
	_buff_pill_panel.add_theme_stylebox_override("panel", bp_sb)
	bl_box.add_child(_buff_pill_panel)

	_buff_pill_label = Label.new()
	_buff_pill_label.text = "超频奥术 20.0s"
	_buff_pill_label.add_theme_font_size_override("font_size", 11)
	_buff_pill_label.add_theme_color_override("font_color", _Kit.COL_CYAN)
	_buff_pill_panel.add_child(_buff_pill_label)

	var meta_row := HBoxContainer.new()
	meta_row.add_theme_constant_override("separation", 10)
	meta_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bl_box.add_child(meta_row)

	_location_label = _Kit.make_shadow_label("第一教学楼 · 1F", 11, Color(0.92, 0.94, 0.98, 0.84))
	meta_row.add_child(_location_label)

	_camera_badge_label = _Kit.make_shadow_label("[V] 1P", 10, Color(0.76, 0.80, 0.86, 0.64))
	_camera_badge_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	meta_row.add_child(_camera_badge_label)

	_grapple_status_label = _Kit.make_shadow_label("[E] 抓钩", 10, Color(0.72, 0.84, 0.92, 0.70))
	_grapple_status_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	meta_row.add_child(_grapple_status_label)

	_sprint_label = _Kit.make_shadow_label("疾跑", 10, _Kit.COL_AMBER)
	_sprint_label.visible = false
	_sprint_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	meta_row.add_child(_sprint_label)

	_hp_gauge = PvZHealthGauge.new()
	_hp_gauge.cjk_font = _cjk_font
	bl_box.add_child(_hp_gauge)

	# Bottom-Center Low-Profile Tactical Skill Dock (ONLY skills Q & F — Grapple is universal movement!)
	_ability_dock_row = HBoxContainer.new()
	_ability_dock_row.anchor_left = 0.5
	_ability_dock_row.anchor_right = 0.5
	_ability_dock_row.anchor_top = 1.0
	_ability_dock_row.anchor_bottom = 1.0
	_ability_dock_row.offset_left = -104.0
	_ability_dock_row.offset_right = 104.0
	_ability_dock_row.offset_top = -100.0
	_ability_dock_row.offset_bottom = -12.0
	_ability_dock_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_ability_dock_row.add_theme_constant_override("separation", 10)
	_ability_dock_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_root.add_child(_ability_dock_row)
	_rebuild_ability_dock()

	# Bottom-Right Minimalist Weapon & Ammo Readout (Smoked-Glass Panel)
	var br_panel := PanelContainer.new()
	br_panel.name = "BottomRightSmokedPanel"
	br_panel.anchor_left = 1.0
	br_panel.anchor_right = 1.0
	br_panel.anchor_top = 1.0
	br_panel.anchor_bottom = 1.0
	br_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	br_panel.offset_left = -286.0
	br_panel.offset_right = -20.0
	br_panel.offset_top = -82.0
	br_panel.offset_bottom = -14.0
	br_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var br_sb := StyleBoxFlat.new()
	br_sb.bg_color = Color(0.022, 0.028, 0.040, 0.44)
	br_sb.border_color = Color(1.0, 1.0, 1.0, 0.10)
	br_sb.set_border_width_all(1)
	br_sb.border_width_right = 2
	br_sb.set_corner_radius_all(0)
	br_sb.content_margin_left = 11.0
	br_sb.content_margin_right = 11.0
	br_sb.content_margin_top = 6.0
	br_sb.content_margin_bottom = 6.0
	br_panel.add_theme_stylebox_override("panel", br_sb)
	_combat_root.add_child(br_panel)

	var br_box := VBoxContainer.new()
	br_box.alignment = BoxContainer.ALIGNMENT_END
	br_box.add_theme_constant_override("separation", 1)
	br_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	br_panel.add_child(br_box)

	_reload_label = _Kit.make_shadow_label("换弹中", 10, _Kit.COL_AMBER)
	_reload_label.visible = false
	_reload_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	br_box.add_child(_reload_label)

	var ammo_row := HBoxContainer.new()
	ammo_row.alignment = BoxContainer.ALIGNMENT_END
	ammo_row.add_theme_constant_override("separation", 5)
	ammo_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	br_box.add_child(ammo_row)

	_ammo_mag_label = _Kit.make_shadow_label("30", 30, _Kit.COL_TEXT_PRIMARY)
	ammo_row.add_child(_ammo_mag_label)

	_ammo_res_label = _Kit.make_shadow_label("/ 150", 13, Color(0.76, 0.80, 0.86, 0.64))
	_ammo_res_label.size_flags_vertical = Control.SIZE_SHRINK_END
	ammo_row.add_child(_ammo_res_label)

	_weapon_gauge = PvZWeaponGauge.new()
	_weapon_gauge.size_flags_horizontal = Control.SIZE_SHRINK_END
	br_box.add_child(_weapon_gauge)

	_reload_bar = ProgressBar.new()
	_reload_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reload_bar.visible = false
	_reload_bar.custom_minimum_size = Vector2(188.0, 3.0)
	_reload_bar.size_flags_horizontal = Control.SIZE_SHRINK_END
	_reload_bar.show_percentage = false
	_reload_bar.max_value = 100.0
	_reload_bar.value = 0.0
	_reload_bar.add_theme_stylebox_override("background", _make_flat_bar(Color(1.0, 1.0, 1.0, 0.16), 0))
	_reload_bar.add_theme_stylebox_override("fill", _make_flat_bar(_Kit.COL_GOLD_BRIGHT, 0))
	br_box.add_child(_reload_bar)

	var w_meta := HBoxContainer.new()
	w_meta.alignment = BoxContainer.ALIGNMENT_END
	w_meta.add_theme_constant_override("separation", 12)
	w_meta.mouse_filter = Control.MOUSE_FILTER_IGNORE
	br_box.add_child(w_meta)

	_weapon_name_label = _Kit.make_shadow_label("QBZ-191 战术步枪", 12, _Kit.COL_IVORY)
	w_meta.add_child(_weapon_name_label)

	_slot_1_label = _Kit.make_shadow_label("1 步枪", 11, _Kit.COL_GOLD_BRIGHT)
	_slot_2_label = _Kit.make_shadow_label("2 狙击", 11, _Kit.COL_IVORY_MUTED)
	_slot_q_label = _Kit.make_shadow_label("Q 奥术", 11, _Kit.COL_IVORY_MUTED)
	w_meta.add_child(_slot_1_label)
	w_meta.add_child(_slot_2_label)
	w_meta.add_child(_slot_q_label)

	# Cinematic Lower-Third Death Band
	_death_overlay = Control.new()
	_death_overlay.name = "DeathOverlay"
	_death_overlay.visible = false
	_death_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_death_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_root.add_child(_death_overlay)

	var death_tint := ColorRect.new()
	death_tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	death_tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	death_tint.color = Color(0.03, 0.035, 0.048, 0.44)
	_death_overlay.add_child(death_tint)

	var band := PanelContainer.new()
	band.anchor_left = 0.0
	band.anchor_right = 1.0
	band.anchor_top = 0.65
	band.anchor_bottom = 0.81
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var band_sb := StyleBoxFlat.new()
	band_sb.bg_color = Color(0.055, 0.064, 0.088, 0.92)
	band_sb.border_color = _Kit.COL_CRIMSON
	band_sb.border_width_top = 3
	band_sb.border_width_bottom = 0
	band_sb.set_corner_radius_all(0)
	band_sb.content_margin_top = 16.0
	band.add_theme_stylebox_override("panel", band_sb)
	_death_overlay.add_child(band)

	var d_box := VBoxContainer.new()
	d_box.alignment = BoxContainer.ALIGNMENT_CENTER
	d_box.add_theme_constant_override("separation", 8)
	band.add_child(d_box)

	_death_killer_label = Label.new()
	_death_killer_label.text = "被 敌方战士 击败"
	_death_killer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_death_killer_label.add_theme_font_size_override("font_size", 21)
	_death_killer_label.add_theme_color_override("font_color", _Kit.COL_IVORY)
	d_box.add_child(_death_killer_label)

	var prompt_row := HBoxContainer.new()
	prompt_row.alignment = BoxContainer.ALIGNMENT_CENTER
	prompt_row.add_theme_constant_override("separation", 10)
	d_box.add_child(prompt_row)

	var cap_panel := PanelContainer.new()
	var cap_sb := StyleBoxFlat.new()
	cap_sb.bg_color = _Kit.COL_GOLD_BRIGHT
	cap_sb.set_corner_radius_all(2)
	cap_sb.content_margin_left = 9.0
	cap_sb.content_margin_right = 9.0
	cap_sb.content_margin_top = 2.0
	cap_sb.content_margin_bottom = 2.0
	cap_panel.add_theme_stylebox_override("panel", cap_sb)
	prompt_row.add_child(cap_panel)

	_death_keycap_label = Label.new()
	_death_keycap_label.text = "SPACE"
	_death_keycap_label.add_theme_font_size_override("font_size", 12)
	_death_keycap_label.add_theme_color_override("font_color", _Kit.COL_DARK_INK)
	cap_panel.add_child(_death_keycap_label)

	_death_prompt_label = Label.new()
	_death_prompt_label.text = "立即复活"
	_death_prompt_label.add_theme_font_size_override("font_size", 15)
	_death_prompt_label.add_theme_color_override("font_color", _Kit.COL_IVORY)
	prompt_row.add_child(_death_prompt_label)

	var sep_dot := Label.new()
	sep_dot.text = "·"
	sep_dot.add_theme_font_size_override("font_size", 14)
	sep_dot.add_theme_color_override("font_color", _Kit.COL_IVORY_MUTED)
	prompt_row.add_child(sep_dot)

	_death_timer_label = Label.new()
	_death_timer_label.text = "3.0s 后自动复活"
	_death_timer_label.add_theme_font_size_override("font_size", 13)
	_death_timer_label.add_theme_color_override("font_color", _Kit.COL_IVORY_MUTED)
	prompt_row.add_child(_death_timer_label)

	var spacer_d := Control.new()
	spacer_d.size_flags_vertical = Control.SIZE_EXPAND_FILL
	d_box.add_child(spacer_d)

	_death_cd_bar = ProgressBar.new()
	_death_cd_bar.custom_minimum_size.y = 3.0
	_death_cd_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_death_cd_bar.show_percentage = false
	_death_cd_bar.max_value = 100.0
	_death_cd_bar.value = 100.0
	_death_cd_bar.add_theme_stylebox_override("background", _make_flat_bar(Color(1.0, 1.0, 1.0, 0.14), 0))
	_death_cd_bar.add_theme_stylebox_override("fill", _make_flat_bar(_Kit.COL_GOLD_BRIGHT, 0))
	d_box.add_child(_death_cd_bar)


func _rebuild_ability_dock() -> void:
	if _ability_dock_row == null:
		return
	for child in _ability_dock_row.get_children():
		child.queue_free()
	_ability_widgets.clear()
	_grapple_tile = null
	_skill_tile = null
	_barrier_tile = null

	for def in _ability_slot_defs:
		var sid := str(def.get("id", ""))
		var tile := PvZAbilitySlotWidget.new()
		tile.slot_id = sid
		tile.icon_kind = str(def.get("icon", sid))
		tile.display_name = str(def.get("name_zh", sid))
		tile.accent_color = def.get("accent", _Kit.COL_AZURE) as Color
		tile.cjk_font = _cjk_font
		tile.is_hero_center = bool(def.get("hero_center", false))
		tile.is_extensible_placeholder = bool(def.get("coming_soon", false))
		var mc := int(def.get("max_charges", 0))
		tile.max_charges = mc
		tile.charges = mc if mc > 0 else -1
		var k_act := str(def.get("key_action", ""))
		var k_def := str(def.get("default_key", "3"))
		tile.key_text = _key_label(k_act, k_def) if k_act != "" else k_def
		tile.ready_ratio = 1.0
		_ability_dock_row.add_child(tile)
		_ability_widgets[sid] = tile
		if sid == "grapple" or tile.icon_kind == "grapple":
			_grapple_tile = tile
		elif sid in ["arcane_blast", "demolition_bomb"] or tile.icon_kind in ["arcane", "arcane_blast"]:
			_skill_tile = tile
		elif sid == "barrier_wall" or tile.icon_kind in ["barrier", "barrier_wall"]:
			_barrier_tile = tile


func _init_damage_number_pool() -> void:
	_damage_num_pool.clear()
	if _damage_num_layer == null:
		return
	for _i in range(MAX_DAMAGE_NUMBERS):
		var lbl := _Kit.make_shadow_label("", 18, _Kit.COL_IVORY)
		lbl.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.88))
		lbl.add_theme_constant_override("outline_size", 3)
		lbl.visible = false
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_damage_num_layer.add_child(lbl)
		_damage_num_pool.append({
			"label": lbl, "active": false, "age": 0.0, "duration": 0.8,
			"world_pos": Vector3.ZERO, "drift_x": 0.0, "rise_px": 56.0, "is_big": false,
		})


func _hide_all_damage_numbers() -> void:
	for slot in _damage_num_pool:
		slot["active"] = false
		var lbl_v: Variant = slot.get("label")
		if is_instance_valid(lbl_v) and lbl_v is Label:
			(lbl_v as Label).visible = false


func _update_damage_number_pool(delta: float) -> void:
	var vp := get_viewport()
	var cam: Camera3D = vp.get_camera_3d() if vp != null else null
	for slot in _damage_num_pool:
		if not bool(slot["active"]):
			continue
		var lbl_v: Variant = slot.get("label")
		if not is_instance_valid(lbl_v) or not (lbl_v is Label):
			slot["active"] = false
			continue
		var lbl := lbl_v as Label
		var age := float(slot["age"]) + delta
		var dur := maxf(0.1, float(slot["duration"]))
		slot["age"] = age
		if age >= dur or not _in_match or _is_paused or _is_player_dead:
			slot["active"] = false
			lbl.visible = false
			continue
		if cam == null or not is_instance_valid(cam):
			lbl.visible = false
			continue
		var wpos: Vector3 = slot["world_pos"] as Vector3
		if cam.is_position_behind(wpos):
			lbl.visible = false
			continue
		var sp := cam.unproject_position(wpos)
		var t := clampf(age / dur, 0.0, 1.0)
		var ease_out := 1.0 - pow(1.0 - t, 2.4)
		lbl.position = sp + Vector2(float(slot["drift_x"]) * ease_out - 18.0, -float(slot["rise_px"]) * ease_out - 14.0)
		var sc := lerpf(1.25 if bool(slot["is_big"]) else 1.08, 0.92, clampf(t * 1.4, 0.0, 1.0))
		lbl.scale = Vector2(sc, sc)
		lbl.modulate.a = 1.0 if t < 0.62 else clampf((1.0 - t) / 0.38, 0.0, 1.0)
		lbl.visible = true


# ---------------------------------------------------------------------------
# 3. MINIMALIST SCOREBOARD, HOMEPAGE-STYLE PAUSE & CINEMATIC MATCH RESULT
# ---------------------------------------------------------------------------
func _build_scoreboard_overlay() -> void:
	_scoreboard_root = Control.new()
	_scoreboard_root.name = "TabScoreboard"
	_scoreboard_root.visible = false
	_scoreboard_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scoreboard_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_scoreboard_root)

	var veil := ColorRect.new()
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.color = Color(0.016, 0.021, 0.031, 0.72)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scoreboard_root.add_child(veil)

	var panel := MarginContainer.new()
	panel.anchor_left = 0.20
	panel.anchor_right = 0.80
	panel.anchor_top = 0.16
	panel.anchor_bottom = 0.82
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scoreboard_root.add_child(panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(v)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 12)
	v.add_child(hdr)
	var crest := _Kit.make_emblem_rect(28.0)
	if crest.texture != null:
		hdr.add_child(crest)

	_scoreboard_title_label = _Kit.make_shadow_label("战绩面板", 22, _Kit.COL_TEXT_PRIMARY)
	_scoreboard_title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hdr.add_child(_scoreboard_title_label)

	var sb_wedge := GoldUnderlineWedge.new()
	v.add_child(sb_wedge)

	v.add_child(_make_scoreboard_header_row())
	v.add_child(_make_hairline())

	_scoreboard_rows_box = VBoxContainer.new()
	_scoreboard_rows_box.add_theme_constant_override("separation", 2)
	v.add_child(_scoreboard_rows_box)


func _build_pause_overlay() -> void:
	_pause_root = Control.new()
	_pause_root.name = "PauseOverlay"
	_pause_root.visible = false
	_pause_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_pause_root)

	# Homepage-Identical Directional Left Scrim (live battlefield remains subtly visible on right!)
	var dim := TextureRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	dim.stretch_mode = TextureRect.STRETCH_SCALE
	dim.texture = _Kit.make_linear_scrim(
		Vector2(0.0, 0.5),
		Vector2(1.0, 0.5),
		[0.0, 0.45, 0.72, 1.0],
		[
			Color(0.018, 0.023, 0.034, 0.88),
			Color(0.018, 0.023, 0.034, 0.76),
			Color(0.018, 0.023, 0.034, 0.36),
			Color(0.018, 0.023, 0.034, 0.14),
		]
	)
	_pause_root.add_child(dim)

	# Top-Left Minimalist Header (identical to Homepage lockup!)
	var hdr := HBoxContainer.new()
	hdr.anchor_left = 0.0
	hdr.anchor_top = 0.0
	hdr.offset_left = 48.0
	hdr.offset_top = 38.0
	hdr.offset_right = 460.0
	hdr.offset_bottom = 104.0
	hdr.add_theme_constant_override("separation", 14)
	_pause_root.add_child(hdr)

	var crest := _Kit.make_emblem_rect(48.0)
	if crest.texture != null:
		hdr.add_child(crest)

	var title_stack := VBoxContainer.new()
	title_stack.alignment = BoxContainer.ALIGNMENT_CENTER
	title_stack.add_theme_constant_override("separation", 4)
	hdr.add_child(title_stack)

	var title := _Kit.make_shadow_label("暂停", 30, _Kit.COL_TEXT_PRIMARY)
	title_stack.add_child(title)
	title_stack.add_child(GoldUnderlineWedge.new())

	# Left Column: Homepage-Style Floating Borderless Action Stack
	var nav_col := VBoxContainer.new()
	nav_col.anchor_left = 0.0
	nav_col.anchor_top = 0.0
	nav_col.anchor_bottom = 1.0
	nav_col.offset_left = 48.0
	nav_col.offset_right = 318.0
	nav_col.offset_top = 136.0
	nav_col.offset_bottom = -42.0
	nav_col.add_theme_constant_override("separation", 8)
	_pause_root.add_child(nav_col)

	var resume_btn := _Kit.KineticButton.new()
	resume_btn.variant = "hero_gold"
	resume_btn.icon_kind = "play"
	resume_btn.label_text = "继续战斗"
	resume_btn.cjk_font = _cjk_font
	resume_btn.custom_minimum_size = Vector2(266.0, 50.0)
	resume_btn.pressed.connect(func() -> void:
		set_paused(false)
		resume_requested.emit()
	)
	nav_col.add_child(resume_btn)

	var gap1 := Control.new()
	gap1.custom_minimum_size.y = 8.0
	nav_col.add_child(gap1)

	var keybinds_pause_btn := _Kit.KineticButton.new()
	keybinds_pause_btn.variant = "menu"
	keybinds_pause_btn.icon_kind = "loadout"
	keybinds_pause_btn.label_text = "按键设置"
	keybinds_pause_btn.cjk_font = _cjk_font
	keybinds_pause_btn.custom_minimum_size = Vector2(246.0, 38.0)
	keybinds_pause_btn.pressed.connect(open_keybinds)
	nav_col.add_child(keybinds_pause_btn)

	var restart_btn := _Kit.KineticButton.new()
	restart_btn.variant = "menu"
	restart_btn.icon_kind = "drill"
	restart_btn.label_text = "重新开始"
	restart_btn.cjk_font = _cjk_font
	restart_btn.custom_minimum_size = Vector2(246.0, 38.0)
	restart_btn.pressed.connect(func() -> void: restart_match_requested.emit())
	nav_col.add_child(restart_btn)

	_sandbox_pause_row = HBoxContainer.new()
	_sandbox_pause_row.visible = _sandbox_controls_visible
	_sandbox_pause_row.add_theme_constant_override("separation", 6)
	nav_col.add_child(_sandbox_pause_row)

	var sb_restore_btn := _Kit.KineticButton.new()
	sb_restore_btn.variant = "menu"
	sb_restore_btn.label_text = "复原校园"
	sb_restore_btn.cjk_font = _cjk_font
	sb_restore_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sb_restore_btn.custom_minimum_size.y = 36.0
	sb_restore_btn.pressed.connect(func() -> void: sandbox_restore_requested.emit())
	_sandbox_pause_row.add_child(sb_restore_btn)

	var sb_collapse_btn := _Kit.KineticButton.new()
	sb_collapse_btn.variant = "menu"
	sb_collapse_btn.label_text = "楼翼爆破"
	sb_collapse_btn.cjk_font = _cjk_font
	sb_collapse_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sb_collapse_btn.custom_minimum_size.y = 36.0
	sb_collapse_btn.pressed.connect(func() -> void: sandbox_collapse_requested.emit())
	_sandbox_pause_row.add_child(sb_collapse_btn)

	_pause_menu_btn = _Kit.KineticButton.new()
	_pause_menu_btn.variant = "menu"
	_pause_menu_btn.icon_kind = "host"
	_pause_menu_btn.label_text = "返回主页"
	_pause_menu_btn.cjk_font = _cjk_font
	_pause_menu_btn.custom_minimum_size = Vector2(246.0, 38.0)
	_pause_menu_btn.pressed.connect(func() -> void:
		var nm := _get_net()
		if nm != null and bool(nm.call("is_multiplayer")):
			nm.call("leave_room", true, "left")
			multiplayer_leave_requested.emit()
		show_main_menu()
		return_to_menu_requested.emit()
	)
	nav_col.add_child(_pause_menu_btn)

	var nav_sp := Control.new()
	nav_sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	nav_col.add_child(nav_sp)

	var quit_btn := _Kit.KineticButton.new()
	quit_btn.variant = "ghost"
	quit_btn.icon_kind = "quit"
	quit_btn.label_text = "退出游戏"
	quit_btn.cjk_font = _cjk_font
	quit_btn.custom_minimum_size = Vector2(140.0, 30.0)
	quit_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	quit_btn.pressed.connect(_on_quit_pressed)
	nav_col.add_child(quit_btn)

	# Adjacent Minimalist Settings Column (Sliders + Hairline Switches — ZERO boxes!)
	var set_col := VBoxContainer.new()
	set_col.anchor_left = 0.0
	set_col.anchor_top = 0.0
	set_col.anchor_bottom = 1.0
	set_col.offset_left = 368.0
	set_col.offset_right = 636.0
	set_col.offset_top = 136.0
	set_col.offset_bottom = -42.0
	set_col.add_theme_constant_override("separation", 14)
	_pause_root.add_child(set_col)

	var set_hdr := _Kit.SectionHeader.new()
	set_hdr.title_text = "快捷设置"
	set_hdr.cjk_font = _cjk_font
	set_col.add_child(set_hdr)

	_sens_slider = _Kit.MinimalSlider.new()
	_sens_slider.cjk_font = _cjk_font
	_sens_slider.configure_range("鼠标灵敏度", 0.40, 2.50, 0.05, 1.00, "x", 2)
	_sens_slider.value_changed.connect(_on_sensitivity_slider_changed)
	set_col.add_child(_sens_slider)

	_vol_slider = _Kit.MinimalSlider.new()
	_vol_slider.cjk_font = _cjk_font
	_vol_slider.configure_range("主音量", 0.0, 100.0, 2.0, 85.0, "%", 0)
	_vol_slider.value_changed.connect(func(pct: float) -> void: _on_volume_slider_changed(pct * 0.01))
	set_col.add_child(_vol_slider)

	_pause_gfx_slider = _Kit.MinimalSlider.new()
	_pause_gfx_slider.cjk_font = _cjk_font
	_pause_gfx_slider.configure_discrete("画质", PackedStringArray(["流畅", "高", "极致"]), _gfx_key_to_idx(_selected_graphics))
	_pause_gfx_slider.value_changed.connect(func(v: float) -> void:
		_set_graphics_selection(_gfx_idx_to_key(int(round(v))))
	)
	set_col.add_child(_pause_gfx_slider)

	set_col.add_child(_make_hairline())

	_pause_mute_toggle = _Kit.MinimalToggleRow.new()
	_pause_mute_toggle.title_text = "静音"
	_pause_mute_toggle.on_text = "已静音"
	_pause_mute_toggle.off_text = "开启"
	_pause_mute_toggle.cjk_font = _cjk_font
	_pause_mute_toggle.set_state_no_signal(_is_muted_state)
	_pause_mute_toggle.toggled.connect(func(pressed: bool) -> void:
		_is_muted_state = pressed
		_refresh_quick_toggles()
		mute_toggled.emit(pressed)
	)
	set_col.add_child(_pause_mute_toggle)

	_pause_window_toggle = _Kit.MinimalToggleRow.new()
	_pause_window_toggle.title_text = "显示模式"
	_pause_window_toggle.on_text = "全屏"
	_pause_window_toggle.off_text = "窗口"
	_pause_window_toggle.cjk_font = _cjk_font
	_pause_window_toggle.set_state_no_signal(not _is_windowed_mode)
	_pause_window_toggle.toggled.connect(func(full_on: bool) -> void:
		set_windowed_mode(not full_on)
	)
	set_col.add_child(_pause_window_toggle)


func _build_result_overlay() -> void:
	_result_root = Control.new()
	_result_root.name = "MatchResultOverlay"
	_result_root.visible = false
	_result_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_result_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_result_root)

	# Soft Cinematic Smoked Veil (ZERO giant dark modal box!)
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.016, 0.021, 0.031, 0.84)
	_result_root.add_child(dim)

	var panel := MarginContainer.new()
	panel.anchor_left = 0.16
	panel.anchor_right = 0.84
	panel.anchor_top = 0.07
	panel.anchor_bottom = 0.93
	_result_root.add_child(panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)

	var title_box := HBoxContainer.new()
	title_box.alignment = BoxContainer.ALIGNMENT_CENTER
	title_box.add_theme_constant_override("separation", 14)
	v.add_child(title_box)

	var crest := _Kit.make_emblem_rect(40.0)
	if crest.texture != null:
		title_box.add_child(crest)

	_result_title_label = _Kit.make_shadow_label("胜利", 38, _Kit.COL_AMBER)
	_result_title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_box.add_child(_result_title_label)

	_result_sub_label = Label.new()
	_result_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_sub_label.add_theme_font_size_override("font_size", 13)
	_result_sub_label.add_theme_color_override("font_color", _Kit.COL_TEXT_MUTED)
	v.add_child(_result_sub_label)

	# Minimalist Hairline MVP Strip (transparent — zero boxy gold slabs!)
	_result_mvp_panel = PanelContainer.new()
	_result_mvp_panel.visible = false
	var mvp_sb := StyleBoxFlat.new()
	mvp_sb.bg_color = Color(1.0, 1.0, 1.0, 0.035)
	mvp_sb.border_color = Color(0.84, 0.71, 0.43, 0.35)
	mvp_sb.set_border_width_all(0)
	mvp_sb.border_width_top = 1
	mvp_sb.border_width_bottom = 1
	mvp_sb.set_corner_radius_all(0)
	mvp_sb.content_margin_left = 14.0
	mvp_sb.content_margin_right = 14.0
	mvp_sb.content_margin_top = 8.0
	mvp_sb.content_margin_bottom = 8.0
	_result_mvp_panel.add_theme_stylebox_override("panel", mvp_sb)
	v.add_child(_result_mvp_panel)

	var mvp_v := VBoxContainer.new()
	mvp_v.add_theme_constant_override("separation", 3)
	_result_mvp_panel.add_child(mvp_v)

	_result_mvp_label = Label.new()
	_result_mvp_label.text = "MVP"
	_result_mvp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_mvp_label.add_theme_font_size_override("font_size", 15)
	_result_mvp_label.add_theme_color_override("font_color", _Kit.COL_AMBER)
	mvp_v.add_child(_result_mvp_label)

	_result_mvp_detail_label = Label.new()
	_result_mvp_detail_label.text = ""
	_result_mvp_detail_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_mvp_detail_label.add_theme_font_size_override("font_size", 12)
	_result_mvp_detail_label.add_theme_color_override("font_color", _Kit.COL_TEXT_PRIMARY)
	mvp_v.add_child(_result_mvp_detail_label)

	_result_stats_label = Label.new()
	_result_stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_stats_label.add_theme_font_size_override("font_size", 12)
	_result_stats_label.add_theme_color_override("font_color", _Kit.COL_CHAMPAGNE)
	v.add_child(_result_stats_label)

	_result_badges_row = HBoxContainer.new()
	_result_badges_row.visible = false
	_result_badges_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_result_badges_row.add_theme_constant_override("separation", 10)
	v.add_child(_result_badges_row)

	v.add_child(_make_hairline())
	v.add_child(_make_scoreboard_header_row())

	_result_board_box = VBoxContainer.new()
	_result_board_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_result_board_box.add_theme_constant_override("separation", 2)
	v.add_child(_result_board_box)

	v.add_child(_make_hairline())

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 18)
	v.add_child(btn_row)

	var again_btn := _Kit.KineticButton.new()
	again_btn.variant = "hero_gold"
	again_btn.icon_kind = "play"
	again_btn.label_text = "再来一局"
	again_btn.cjk_font = _cjk_font
	again_btn.custom_minimum_size = Vector2(210.0, 46.0)
	again_btn.pressed.connect(func() -> void: restart_match_requested.emit())
	btn_row.add_child(again_btn)

	var menu_btn := _Kit.KineticButton.new()
	menu_btn.variant = "menu"
	menu_btn.label_text = "返回主页"
	menu_btn.cjk_font = _cjk_font
	menu_btn.custom_minimum_size = Vector2(148.0, 42.0)
	menu_btn.pressed.connect(func() -> void:
		show_main_menu()
		return_to_menu_requested.emit()
	)
	btn_row.add_child(menu_btn)

	var quit_btn := _Kit.KineticButton.new()
	quit_btn.variant = "ghost"
	quit_btn.icon_kind = "quit"
	quit_btn.label_text = "退出游戏"
	quit_btn.cjk_font = _cjk_font
	quit_btn.custom_minimum_size = Vector2(116.0, 34.0)
	quit_btn.pressed.connect(_on_quit_pressed)
	btn_row.add_child(quit_btn)


# ---------------------------------------------------------------------------
# UI Helpers & Live State Updaters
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
	var k_jump := _key_label("jump", "Space")
	var k_grapple := _key_label("grapple", "E")
	var k_aim := _key_label("aim", "右键")
	var k_cam := _key_label("camera_toggle", "V")
	var k_tab := _key_label("scoreboard", "Tab")
	var k_w1 := _key_label("weapon_1", "1")
	var k_w2 := _key_label("weapon_2", "2")

	_rebuild_home_medallions()
	_rebuild_loadout_skill_cards()
	if is_instance_valid(_loadout_grapple_card):
		_loadout_grapple_card.title_text = "[%s] 战术抓钩" % k_grapple
		_loadout_grapple_card.queue_redraw()
	var rifle_card_v: Variant = _loadout_weapon_cards.get("rifle")
	if is_instance_valid(rifle_card_v) and rifle_card_v is ShowcaseGearCard:
		var rc := rifle_card_v as ShowcaseGearCard
		rc.subtitle_text = "[%s] 消音全息 · 无限弹药" % k_w1
		rc.queue_redraw()
	var sniper_card_v: Variant = _loadout_weapon_cards.get("sniper")
	if is_instance_valid(sniper_card_v) and sniper_card_v is ShowcaseGearCard:
		var sc := sniper_card_v as ShowcaseGearCard
		sc.subtitle_text = "[%s] 4× 密位镜 · 无限弹药" % k_w2
		sc.queue_redraw()

	if _camera_badge_label != null:
		_camera_badge_label.text = ("[%s] 3P" if _is_third_person else "[%s] 1P") % k_cam
	_refresh_skill_banner()
	if _scoreboard_title_label != null:
		_scoreboard_title_label.text = "战绩面板 (%s)" % k_tab.to_upper()
	if _reticle != null:
		_reticle.key_grapple = k_grapple
		_reticle.key_jump = k_jump
		_reticle.key_aim = k_aim
	for def in _ability_slot_defs:
		var sid := str(def.get("id", ""))
		var w_raw: Variant = _ability_widgets.get(sid)
		if is_instance_valid(w_raw) and w_raw is PvZAbilitySlotWidget:
			var w := w_raw as PvZAbilitySlotWidget
			var ka := str(def.get("key_action", ""))
			var kd := str(def.get("default_key", "3"))
			w.key_text = _key_label(ka, kd) if ka != "" else kd
			w.queue_redraw()
	_refresh_weapon_display()
	_refresh_skill_tile()
	_refresh_barrier_tile()
	_update_grapple_tile(_last_grapple_state, _last_grapple_dist, _last_grapple_locked, _last_grapple_cd)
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
		_death_killer_label.text = "被 %s 击败   ·   %s" % [killer_txt, src_txt]
	var k_jump := _key_label("jump", "Space").to_upper()
	if _death_keycap_label != null:
		_death_keycap_label.text = k_jump
	if _death_prompt_label != null:
		var pulse := 0.72 + 0.28 * sin(Time.get_ticks_msec() * 0.012)
		var ready_now := _respawn_can_instant or _death_elapsed >= 0.24
		_death_prompt_label.modulate = Color(1.0, 1.0, 1.0, pulse if ready_now else 0.45)
	if _death_cd_bar != null:
		var ratio := clampf(_respawn_timer / maxf(0.1, _GameConfig.RESPAWN_DELAY), 0.0, 1.0)
		_death_cd_bar.value = ratio * 100.0
	if _death_timer_label != null:
		_death_timer_label.text = "%.1fs 后自动复活" % maxf(0.0, _respawn_timer)


func _refresh_weapon_display() -> void:
	if _weapon_name_label == null or _ammo_mag_label == null or _ammo_res_label == null:
		return
	var k_skill := _key_label("skill_toggle", "Q")
	var k_wall := _key_label("skill_wall", "F")
	var k_w1 := _key_label("weapon_1", "1")
	var k_w2 := _key_label("weapon_2", "2")
	var ratio := 1.0
	var is_low := false
	var is_empty := false
	if _is_skill_equipped:
		_weapon_name_label.text = "奥术爆破"
		_weapon_name_label.add_theme_color_override("font_color", _Kit.COL_AMBER)
		_ammo_mag_label.text = str(_skill_charges)
		_ammo_mag_label.add_theme_color_override("font_color", _Kit.COL_AMBER if _skill_charges > 0 else _Kit.COL_CRIMSON)
		_ammo_res_label.text = "/ %d" % _skill_max_charges
		ratio = float(_skill_charges) / float(maxi(1, _skill_max_charges))
		is_empty = _skill_charges <= 0
	elif _is_wall_equipped:
		_weapon_name_label.text = "构筑墙体"
		_weapon_name_label.add_theme_color_override("font_color", _Kit.COL_CYAN)
		_ammo_mag_label.text = str(_barrier_charges)
		_ammo_mag_label.add_theme_color_override("font_color", _Kit.COL_CYAN if _barrier_charges > 0 else _Kit.COL_CRIMSON)
		_ammo_res_label.text = "/ %d" % _barrier_max_charges
		ratio = float(_barrier_charges) / float(maxi(1, _barrier_max_charges))
		is_empty = _barrier_charges <= 0
	else:
		_weapon_name_label.text = _active_weapon_name
		_weapon_name_label.add_theme_color_override("font_color", Color(0.92, 0.94, 0.98, 0.86))
		_ammo_mag_label.text = str(_mag_ammo)
		is_empty = _mag_ammo <= 0
		is_low = _mag_ammo <= maxi(2, _mag_max / 5)
		var mag_col := _Kit.COL_CRIMSON if is_empty else (_Kit.COL_AMBER if is_low else _Kit.COL_TEXT_PRIMARY)
		_ammo_mag_label.add_theme_color_override("font_color", mag_col)
		_ammo_res_label.text = "/ ∞" if _reserve_ammo < 0 else ("/ %d" % _reserve_ammo)
		ratio = float(_mag_ammo) / float(maxi(1, _mag_max))

	if _weapon_gauge != null:
		_weapon_gauge.set_state(_active_weapon_id, ratio, _is_skill_equipped, is_low, is_empty, _is_wall_equipped)

	if _slot_1_label != null:
		var a1 := (not _is_skill_equipped) and (not _is_wall_equipped) and _active_weapon_id == "rifle"
		_slot_1_label.text = "%s 步枪" % k_w1
		_slot_1_label.add_theme_color_override("font_color", _Kit.COL_TEXT_PRIMARY if a1 else Color(0.76, 0.80, 0.86, 0.42))
	if _slot_2_label != null:
		var a2 := (not _is_skill_equipped) and (not _is_wall_equipped) and _active_weapon_id == "sniper"
		_slot_2_label.text = "%s 狙击" % k_w2
		_slot_2_label.add_theme_color_override("font_color", _Kit.COL_TEXT_PRIMARY if a2 else Color(0.76, 0.80, 0.86, 0.42))
	if _slot_q_label != null:
		if _is_wall_equipped:
			_slot_q_label.text = "%s 构筑" % k_wall
			_slot_q_label.add_theme_color_override("font_color", _Kit.COL_CYAN)
		else:
			_slot_q_label.text = "%s 奥术" % k_skill
			_slot_q_label.add_theme_color_override("font_color", _Kit.COL_AMBER if _is_skill_equipped else Color(0.76, 0.80, 0.86, 0.42))


func _refresh_skill_tile() -> void:
	if _skill_tile == null:
		return
	_skill_tile.is_active = _is_skill_equipped
	_skill_tile.charges = _skill_charges
	_skill_tile.max_charges = _skill_max_charges
	_skill_tile.ready_ratio = 1.0 if _skill_charges >= _skill_max_charges else _skill_recharge
	var cd_max := float(_GameConfig.BOMB_SKILL.get("cooldown", 7.0))
	_skill_tile.cooldown_seconds = 0.0 if _skill_charges >= _skill_max_charges else (1.0 - _skill_recharge) * cd_max
	_skill_tile.micro_tag = "就绪" if _is_skill_equipped else ""
	_skill_tile.queue_redraw()


func _refresh_barrier_tile() -> void:
	if _barrier_tile == null:
		return
	_barrier_tile.is_active = _is_wall_equipped
	_barrier_tile.charges = _barrier_charges
	_barrier_tile.max_charges = _barrier_max_charges
	_barrier_tile.ready_ratio = 1.0 if _barrier_charges >= _barrier_max_charges else _barrier_recharge
	var cd_max := 9.0
	var cfg := _get_config()
	if cfg != null and cfg.has_method("get_skill_catalog_entry"):
		var entry: Variant = cfg.call("get_skill_catalog_entry", "barrier_wall")
		if entry is Dictionary and float((entry as Dictionary).get("cooldown", 0.0)) > 0.1:
			cd_max = float((entry as Dictionary).get("cooldown", 9.0))
	_barrier_tile.cooldown_seconds = 0.0 if _barrier_charges >= _barrier_max_charges else (1.0 - _barrier_recharge) * cd_max
	if _is_wall_equipped:
		_barrier_tile.micro_tag = "预览"
	else:
		_barrier_tile.micro_tag = ""
	_barrier_tile.queue_redraw()


func _on_barrier_charges_changed(charges: int, max_charges: int, cooldown_remaining: float) -> void:
	_barrier_charges = charges
	_barrier_max_charges = maxi(1, max_charges)
	var cd_max := 9.0
	var cfg := _get_config()
	if cfg != null and cfg.has_method("get_skill_catalog_entry"):
		var entry: Variant = cfg.call("get_skill_catalog_entry", "barrier_wall")
		if entry is Dictionary and float((entry as Dictionary).get("cooldown", 0.0)) > 0.1:
			cd_max = float((entry as Dictionary).get("cooldown", 9.0))
	_barrier_recharge = 1.0 - clampf(cooldown_remaining / maxf(0.1, cd_max), 0.0, 1.0)
	_refresh_barrier_tile()


func _is_local_actor_id(actor_id: String) -> bool:
	var aid := actor_id.strip_edges()
	if aid == "":
		return false
	var nm := _get_net()
	if nm != null and bool(nm.call("is_multiplayer")):
		if nm.has_method("get_local_actor_id"):
			var local_aid := str(nm.call("get_local_actor_id")).strip_edges()
			if local_aid != "":
				return aid == local_aid
		if bool(nm.call("is_host")):
			return aid == "peer_1"
		var mp := get_tree().get_multiplayer() if is_inside_tree() else null
		if mp != null and mp.has_multiplayer_peer():
			return aid == "peer_%d" % mp.get_unique_id()
		return false
	return aid == "player" or aid == "peer_1"


func _on_barrier_wall_deployed(actor_id: String, _wall_id: String, _center: Vector3, grounded: bool) -> void:
	if not _is_local_actor_id(actor_id):
		return
	_barrier_deploy_flash = 0.9
	if _barrier_tile != null:
		_barrier_tile.micro_tag = "已构筑" if grounded else "空中构筑"
		_barrier_tile.queue_redraw()


func _on_player_nickname_changed(new_name: String) -> void:
	if _home_nick_edit != null and not _home_nick_edit.has_focus() and _home_nick_edit.text != new_name:
		_home_nick_edit.text = new_name


func _on_home_nick_apply_pressed() -> void:
	if _home_nick_edit == null:
		return
	var clean := _PlayerProfileScript.sanitize_nickname(_home_nick_edit.text)
	_home_nick_edit.text = clean
	var prof := _get_profile()
	if prof != null and prof.has_method("set_nickname"):
		prof.call("set_nickname", clean, true)
	else:
		var nm := _get_net()
		if nm != null:
			nm.set("local_nickname", clean)
	var nm_live := _get_net()
	if nm_live != null and bool(nm_live.call("is_multiplayer")) and nm_live.has_method("request_nickname_change"):
		nm_live.call("request_nickname_change", clean)
	if _home_nick_feedback != null:
		_home_nick_feedback.visible = true
		_home_nick_feedback.modulate.a = 1.0
		_home_nick_feedback_timer = 1.8


# ---------------------------------------------------------------------------
# UpdaterManager Wiring & UI State Machine
# ---------------------------------------------------------------------------
func bind_updater(updater: Node) -> void:
	if not is_instance_valid(updater):
		return
	_updater_ref = updater
	var pairs := [
		["update_check_completed", _on_update_check_completed],
		["update_download_progress", _on_update_download_progress],
		["update_ready", _on_update_ready],
		["update_failed", _on_update_failed],
	]
	for pair: Array in pairs:
		var sig_name: String = pair[0]
		var cb: Callable = pair[1]
		if updater.has_signal(sig_name) and not updater.is_connected(sig_name, cb):
			updater.connect(sig_name, cb)
	if _version_label != null and updater.has_method("get_current_version"):
		_version_label.text = "v%s" % str(updater.call("get_current_version"))


func _on_update_btn_pressed() -> void:
	if not is_instance_valid(_updater_ref) and get_parent() != null:
		var found := get_parent().get_node_or_null("UpdaterManager")
		if found != null:
			bind_updater(found)
	if not is_instance_valid(_updater_ref):
		if _update_status_label != null:
			_update_status_label.text = "离线版本"
			_update_status_label.visible = true
		return
	match _update_state:
		"idle":
			_update_state = "checking"
			if _update_btn != null:
				_update_btn.disabled = true
				_update_btn.set_label("检查中...")
			if _update_status_label != null:
				_update_status_label.text = "检查更新..."
				_update_status_label.visible = true
				_update_status_label.add_theme_color_override("font_color", _Kit.COL_TEXT_MUTED)
			if _updater_ref.has_method("check_for_updates"):
				_updater_ref.call("check_for_updates")
		"available":
			var info_now: Dictionary = _updater_ref.call("get_latest_update_info") if _updater_ref.has_method("get_latest_update_info") else {}
			if bool(info_now.get("requires_full_exe", false)):
				var full_d: Dictionary = info_now.get("full_exe", {}) if info_now.get("full_exe", {}) is Dictionary else {}
				var exe_url: String = str(full_d.get("url", "")).strip_edges()
				if exe_url == "":
					exe_url = "https://github.com/lxymol/USTC-Breach/releases/latest"
				OS.shell_open(exe_url)
				if _update_status_label != null:
					_update_status_label.text = "已打开下载页"
					_update_status_label.visible = true
					_update_status_label.add_theme_color_override("font_color", _Kit.COL_AMBER)
				return
			_update_state = "downloading"
			if _update_btn != null:
				_update_btn.disabled = true
				_update_btn.set_label("下载中...")
			if _updater_ref.has_method("download_and_stage_patch"):
				_updater_ref.call("download_and_stage_patch")
		"ready":
			if _updater_ref.has_method("apply_and_relaunch"):
				_updater_ref.call("apply_and_relaunch")


func _on_update_check_completed(has_update: bool, info: Dictionary) -> void:
	if has_update:
		_update_state = "available"
		var new_ver := str(info.get("version", ""))
		var req_full := bool(info.get("requires_full_exe", false))
		var patch_d: Dictionary = info.get("patch_pck", {}) if info.get("patch_pck", {}) is Dictionary else {}
		var p_bytes: int = int(patch_d.get("size", 0))
		var size_tag := ""
		if not req_full and p_bytes > 0:
			size_tag = " (%.1fMB)" % maxf(0.1, float(p_bytes) / 1048576.0) if p_bytes >= 1048576 else " (%dKB)" % maxi(1, int(p_bytes / 1024))
		if _update_btn != null:
			_update_btn.disabled = false
			_update_btn.set_label(("下载 v%s" % new_ver) if req_full else (("一键更新" + size_tag) if new_ver != "" else "一键更新"))
		if _update_status_label != null:
			_update_status_label.text = ("底包更新 v%s" % new_ver) if req_full else ("增量 v%s%s" % [new_ver, size_tag])
			_update_status_label.visible = true
			_update_status_label.add_theme_color_override("font_color", _Kit.COL_AMBER)
	else:
		_update_state = "idle"
		if _update_btn != null:
			_update_btn.disabled = false
			_update_btn.set_label("检查更新")
		if _update_status_label != null:
			_update_status_label.text = "已是最新"
			_update_status_label.visible = true
			_update_status_label.add_theme_color_override("font_color", _Kit.COL_EMERALD)


func _on_update_download_progress(received_bytes: int, total_bytes: int) -> void:
	if _update_status_label != null:
		_update_status_label.visible = true
		if total_bytes > 0:
			var pct := int(clampf(float(received_bytes) / float(total_bytes) * 100.0, 0.0, 100.0))
			_update_status_label.text = "下载 %d%%" % pct
		else:
			_update_status_label.text = "已下载 %d KB" % int(received_bytes / 1024)
		_update_status_label.add_theme_color_override("font_color", _Kit.COL_CYAN)


func _on_update_ready(version: String, _requires_restart: bool) -> void:
	_update_state = "ready"
	if _update_btn != null:
		_update_btn.disabled = false
		_update_btn.set_label("重启应用")
	if _update_status_label != null:
		_update_status_label.text = "v%s 就绪" % version
		_update_status_label.visible = true
		_update_status_label.add_theme_color_override("font_color", _Kit.COL_EMERALD)


func _on_update_failed(reason: String) -> void:
	_update_state = "idle"
	if _update_btn != null:
		_update_btn.disabled = false
		_update_btn.set_label("重试更新")
	if _update_status_label != null:
		_update_status_label.text = reason if reason.length() <= 16 else "检查失败"
		_update_status_label.tooltip_text = reason
		_update_status_label.visible = true
		_update_status_label.add_theme_color_override("font_color", _Kit.COL_CRIMSON)


func _update_grapple_tile(state: String, distance: float, locked: bool, cd_ratio: float) -> void:
	var cd_rem := clampf(cd_ratio, 0.0, 1.0)
	var ready_ratio := 1.0 - cd_rem
	_last_grapple_state = state
	_last_grapple_dist = distance
	_last_grapple_locked = locked
	_last_grapple_cd = cd_rem
	var active := state in ["pulling", "active", "swinging"]
	var cd_sec := cd_rem * float(_GameConfig.GRAPPLE.get("cooldown", 1.6))
	if _grapple_status_label != null:
		var k_g := _key_label("grapple", "E")
		if active:
			_grapple_status_label.text = "[%s] 牵引中" % k_g
			_grapple_status_label.add_theme_color_override("font_color", _Kit.COL_AMBER)
		elif cd_sec > 0.08:
			_grapple_status_label.text = "[%s] %.1fs" % [k_g, cd_sec]
			_grapple_status_label.add_theme_color_override("font_color", Color(0.62, 0.66, 0.72, 0.56))
		elif locked and not _is_skill_equipped and not _is_wall_equipped and distance > 0.5:
			_grapple_status_label.text = "[%s] %.0fm" % [k_g, distance]
			_grapple_status_label.add_theme_color_override("font_color", _Kit.COL_CYAN)
		else:
			_grapple_status_label.text = "[%s] 抓钩" % k_g
			_grapple_status_label.add_theme_color_override("font_color", Color(0.76, 0.80, 0.86, 0.58))
	if _grapple_tile == null:
		return
	_grapple_tile.ready_ratio = ready_ratio
	_grapple_tile.cooldown_seconds = cd_sec
	_grapple_tile.is_active = active
	_grapple_tile.is_locked = locked
	if active:
		_grapple_tile.micro_tag = "牵引中"
	elif locked and not _is_skill_equipped and not _is_wall_equipped and distance > 0.5:
		_grapple_tile.micro_tag = "%.0fm" % distance
	else:
		_grapple_tile.micro_tag = ""
	_grapple_tile.queue_redraw()


func _make_hairline() -> ColorRect:
	var line := ColorRect.new()
	line.custom_minimum_size.y = 1.0
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.color = _Kit.COL_GRID_LINE
	return line


func _make_flat_bar(col: Color, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(radius)
	return sb


func _add_chip_row(parent: VBoxContainer, label_text: String, options: Array, dict_out: Dictionary, on_pick: Callable) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)

	var lbl := Label.new()
	lbl.text = label_text
	lbl.custom_minimum_size.x = 52.0
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", _Kit.COL_TEXT_MUTED)
	row.add_child(lbl)

	var tabs := HBoxContainer.new()
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.add_theme_constant_override("separation", 4)
	row.add_child(tabs)

	for opt in options:
		var key := str(opt["key"])
		var btn := _Kit.MinimalTabButton.new()
		btn.label_text = str(opt["label"])
		btn.cjk_font = _cjk_font
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size.y = 28.0
		btn.pressed.connect(func() -> void: on_pick.call(key))
		tabs.add_child(btn)
		dict_out[key] = btn


func _refresh_chips(group: Dictionary, selected_key: String) -> void:
	for k in group.keys():
		var raw_chip: Variant = group[k]
		if is_instance_valid(raw_chip) and raw_chip is _Kit.MinimalTabButton:
			(raw_chip as _Kit.MinimalTabButton).set_selected(str(k) == selected_key)
		elif is_instance_valid(raw_chip) and raw_chip is _Kit.SkewChipButton:
			(raw_chip as _Kit.SkewChipButton).set_selected(str(k) == selected_key)


func _diff_key_to_idx(k: String) -> int:
	match k.strip_edges().to_lower():
		"easy":
			return 0
		"hard":
			return 2
		_:
			return 1


func _diff_idx_to_key(i: int) -> String:
	match clampi(i, 0, 2):
		0:
			return "easy"
		2:
			return "hard"
		_:
			return "normal"


func _gfx_key_to_idx(k: String) -> int:
	match k.strip_edges().to_lower():
		"performance", "low", "fast":
			return 0
		"ultra":
			return 2
		_:
			return 1


func _gfx_idx_to_key(i: int) -> String:
	match clampi(i, 0, 2):
		0:
			return "performance"
		2:
			return "ultra"
		_:
			return "high"


func _sync_sp_sliders_for_mode(mode_key: String) -> void:
	var m := mode_key.strip_edges().to_lower()
	if _sp_bots_slider != null:
		var min_b := 0.0 if m == "sandbox" else (2.0 if m == "domination" else 1.0)
		_selected_bots = _clamp_bots_for_mode(m, _selected_bots)
		_sp_bots_slider.configure_range("AI 数量", min_b, 12.0, 1.0, float(_selected_bots), " 名", 0)
	if _sp_target_slider != null:
		if m == "sandbox":
			_sp_target_slider.visible = false
		elif m == "domination":
			_sp_target_slider.visible = true
			if _selected_target_kills < 200:
				_selected_target_kills = 500
			_sp_target_slider.configure_range("目标积分", 200.0, 1000.0, 50.0, float(_selected_target_kills), " 分", 0)
		else:
			_sp_target_slider.visible = true
			if _selected_target_kills > 60:
				_selected_target_kills = 25
			_sp_target_slider.configure_range("目标击败", 10.0, 50.0, 5.0, float(_selected_target_kills), " 次", 0)


func _set_graphics_selection(preset: String) -> void:
	_selected_graphics = preset
	var g_idx := float(_gfx_key_to_idx(preset))
	if _sp_gfx_slider != null:
		_sp_gfx_slider.set_value_no_signal(g_idx)
	if _pause_gfx_slider != null:
		_pause_gfx_slider.set_value_no_signal(g_idx)
	graphics_preset_changed.emit(preset)


func _make_scoreboard_header_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var cols := [
		["#", 34.0], ["呼号", 180.0], ["阵营", 92.0], ["击杀", 60.0], ["阵亡", 60.0], ["砸杀", 60.0], ["得分", 68.0]
	]
	for c in cols:
		var l := Label.new()
		l.text = str(c[0])
		l.custom_minimum_size.x = float(c[1])
		if str(c[0]) == "呼号":
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.add_theme_font_size_override("font_size", 12)
		l.add_theme_color_override("font_color", _Kit.COL_IVORY_MUTED)
		row.add_child(l)
	return row


func _populate_board_container(container: VBoxContainer, rows: Array) -> void:
	if container == null:
		return
	for child in container.get_children():
		child.queue_free()
	for idx in range(mini(rows.size(), 10)):
		var r: Variant = rows[idx]
		if not (r is Dictionary):
			continue
		var rd := r as Dictionary
		var is_player := bool(rd.get("is_player", false)) or str(rd.get("id", "")) == "player"
		var team_val: Variant = rd.get("team", rd.get("team_id", "ffa"))
		var is_ffa := false
		var is_blue := false
		if team_val is int:
			var tv_i := int(team_val)
			if tv_i == -1:
				is_ffa = true
			elif tv_i == _GameConfig.TEAM_DEFENDERS:
				is_blue = true
		else:
			var tv_s := str(team_val).strip_edges().to_lower()
			if tv_s == "ffa" or tv_s == "-1" or tv_s == "":
				is_ffa = true
			elif tv_s == "blue" or tv_s == "0" or tv_s == "defenders" or tv_s == "defender":
				is_blue = true
		var tid_raw: Variant = rd.get("team_id", null)
		if tid_raw is int and int(tid_raw) == -1:
			is_ffa = true
			is_blue = false
		var team_txt := "混战" if is_ffa else ("科大蓝队" if is_blue else "突袭红队")

		var row_panel := PanelContainer.new()
		var rsb := StyleBoxFlat.new()
		rsb.bg_color = Color(1.0, 1.0, 1.0, 0.065) if is_player else Color(0.0, 0.0, 0.0, 0.0)
		rsb.border_color = _Kit.COL_AMBER if is_player else Color(1.0, 1.0, 1.0, 0.08)
		rsb.border_width_left = 2 if is_player else 0
		rsb.border_width_bottom = 1
		rsb.set_corner_radius_all(0)
		rsb.content_margin_left = 10.0
		rsb.content_margin_right = 10.0
		rsb.content_margin_top = 5.0
		rsb.content_margin_bottom = 5.0
		row_panel.add_theme_stylebox_override("panel", rsb)

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 8)
		row_panel.add_child(hbox)

		var row_col := _Kit.COL_GOLD_BRIGHT if is_player else _Kit.COL_IVORY
		var vals := [
			[str(idx + 1), 34.0],
			[str(rd.get("name", "战士")), 180.0],
			[team_txt, 92.0],
			[str(int(rd.get("kills", 0))), 60.0],
			[str(int(rd.get("deaths", 0))), 60.0],
			[str(int(rd.get("crush_kills", 0))), 60.0],
			[str(int(rd.get("score", int(rd.get("kills", 0)) * 100))), 68.0],
		]
		for v_idx in range(vals.size()):
			var l := Label.new()
			l.text = str(vals[v_idx][0])
			l.custom_minimum_size.x = float(vals[v_idx][1])
			if v_idx == 1:
				l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			l.add_theme_font_size_override("font_size", 13)
			var c_override := row_col
			if v_idx == 2:
				c_override = _Kit.COL_AMBER if is_ffa else (_Kit.COL_AZURE if is_blue else _Kit.COL_CRIMSON)
			l.add_theme_color_override("font_color", c_override)
			hbox.add_child(l)
		container.add_child(row_panel)


func _format_weapon_tag(weapon_label: String, is_crush: bool) -> String:
	if is_crush:
		return "碎块砸杀"
	var w := weapon_label.strip_edges().to_lower()
	if w.contains("debris") or w.contains("crush") or w.contains("碎块"):
		return "碎块砸杀"
	if w.contains("bomb") or w.contains("rocket") or w.contains("launcher") or w.contains("arcane") or w.contains("magic") or w.contains("爆破") or w.contains("奥术"):
		return "奥术爆破"
	if w.contains("sniper") or w.contains("狙击") or w.contains("cs/lr4") or w.contains("shotgun") or w.contains("霰弹") or w.contains("m870"):
		return "狙击枪"
	if w.contains("rifle") or w.contains("步枪") or w.contains("qbz"):
		return "步枪"
	return weapon_label if weapon_label != "" else "步枪"


func _resolve_ustc_location(pos: Vector3) -> String:
	var p2 := Vector2(pos.x, pos.z)
	var lm := _GameConfig.LANDMARKS
	var yj_bounds: Rect2 = lm["first_teaching_building"]["bounds"]
	if yj_bounds.has_point(p2):
		var floor_n := clampi(int(floor(maxf(0.0, pos.y) / 4.2)) + 1, 1, 5)
		return "第一教学楼 · 屋顶" if pos.y >= 16.0 else "第一教学楼 · %dF" % floor_n
	var lib_bounds: Rect2 = lm["old_library"]["bounds"]
	if lib_bounds.has_point(p2):
		return "东区老图书馆 · 屋顶" if pos.y >= 12.2 else "东区老图书馆"
	var h2o_bounds: Rect2 = lm["h2o_auditorium"]["pond_rect"]
	if h2o_bounds.has_point(p2):
		return "水上报告厅 · 屋顶" if pos.y >= 10.0 else "水上报告厅"
	var cafe_bounds: Rect2 = lm["ustc_1958_cafe"]["bounds"]
	if cafe_bounds.has_point(p2):
		return "1958 咖啡馆"
	var scgy_bounds: Rect2 = lm["vistas"]["scgy_building"]
	if scgy_bounds.has_point(p2):
		return "少年班学院 · 204#"
	if absf(pos.x - float(_GameConfig.ROADS["tianshi_x"])) < 7.0:
		return "天使路"
	if absf(pos.z - float(_GameConfig.ROADS["qinfen_z"])) < 6.0:
		return "勤奋路"
	if absf(pos.z - float(_GameConfig.ROADS["hongzhuan_z"])) < 6.5:
		return "红专路"
	if p2.length() < 16.0:
		return "郭沫若像"
	return "郭沫若广场"


# ---------------------------------------------------------------------------
# Button / Slider / Quick Utility Handlers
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


func _on_quick_mute_pressed() -> void:
	_is_muted_state = not _is_muted_state
	if _mute_check != null and _mute_check.button_pressed != _is_muted_state:
		_mute_check.set_pressed_no_signal(_is_muted_state)
	_refresh_quick_toggles()
	mute_toggled.emit(_is_muted_state)


func _refresh_quick_toggles() -> void:
	if DisplayServer.get_name() != "headless":
		_is_windowed_mode = (DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_FULLSCREEN and DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
	if _quick_window_btn != null:
		_quick_window_btn.set_icon_mode("fullscreen" if _is_windowed_mode else "window", not _is_windowed_mode, "切换全屏模式" if _is_windowed_mode else "切换窗口模式")
	if _pause_window_btn != null:
		_pause_window_btn.set_label("切换全屏" if _is_windowed_mode else "切换窗口")
	if _pause_window_toggle != null:
		_pause_window_toggle.set_state_no_signal(not _is_windowed_mode)
	if _pause_mute_toggle != null:
		_pause_mute_toggle.set_state_no_signal(_is_muted_state)
	if _quick_mute_btn != null:
		_quick_mute_btn.set_icon_mode("sound_muted" if _is_muted_state else "sound_on", _is_muted_state, "取消静音" if _is_muted_state else "快速静音")


func _refresh_ping_badge() -> void:
	if _ping_label == null:
		return
	var nm := _get_net()
	var is_mp := nm != null and bool(nm.call("is_multiplayer"))
	_ping_label.visible = is_mp
	if not is_mp:
		return
	var is_host := bool(nm.call("is_host"))
	var ping_ms := int(nm.get("local_ping_ms"))
	if is_host:
		_ping_label.text = "● 房主 0 ms"
		_ping_label.add_theme_color_override("font_color", _Kit.COL_AZURE)
	else:
		_ping_label.text = "● %d ms" % ping_ms
		var p_col := _Kit.COL_EMERALD if ping_ms < 60 else (_Kit.COL_GOLD_BRIGHT if ping_ms < 140 else _Kit.COL_CRIMSON)
		_ping_label.add_theme_color_override("font_color", p_col)


func _get_mode_zh(mode: String) -> String:
	match mode.strip_edges().to_lower():
		"tdm":
			return "红蓝对抗"
		"domination":
			return "据点争夺"
		"sandbox":
			return "自由沙盒"
		_:
			return "混战模式"


func _clamp_bots_for_mode(mode: String, count: int) -> int:
	var m := mode.strip_edges().to_lower()
	if m == "sandbox":
		return clampi(count, 0, 12)
	if m == "domination":
		return clampi(count, 2, 12)
	return clampi(count, 1, 12)


func _refresh_bot_chip_availability() -> void:
	var zero_chip: Variant = _bot_buttons.get("0")
	if is_instance_valid(zero_chip) and zero_chip is _Kit.SkewChipButton:
		var zbtn := zero_chip as _Kit.SkewChipButton
		var allow_zero := (_selected_mode == "sandbox")
		zbtn.disabled = not allow_zero
		zbtn.modulate.a = 1.0 if allow_zero else 0.38


func _resolve_personal_actor_stats(actor_stats_map: Dictionary) -> Dictionary:
	if actor_stats_map.is_empty():
		return {}
	var nm := _get_net()
	if nm != null and bool(nm.call("is_multiplayer")) and nm.has_method("get_local_actor_id"):
		var lid := str(nm.call("get_local_actor_id"))
		if lid != "" and actor_stats_map.has(lid) and actor_stats_map[lid] is Dictionary:
			return actor_stats_map[lid] as Dictionary
	if actor_stats_map.has("player") and actor_stats_map["player"] is Dictionary:
		return actor_stats_map["player"] as Dictionary
	if actor_stats_map.has("peer_1") and actor_stats_map["peer_1"] is Dictionary:
		return actor_stats_map["peer_1"] as Dictionary
	return {}

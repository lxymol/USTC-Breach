class_name GameHUD
extends CanvasLayer

const MinimapScript = preload("res://scripts/ui/minimap_control.gd")
const KeybindPanelScript = preload("res://scripts/ui/keybind_panel.gd")
const _GameConfig := preload("res://scripts/core/game_config.gd")
## AAA Tactical Shooter HUD & Menu System for USTC Campus Combat
## Inspired by THE FINALS, Titanfall 2, Apex Legends, Valorant, and Battlefield 2042:
## - Matte obsidian, pure crisp white, USTC Crimson (#D94336), and Tactical Gold (#F0B44C)
## - Sharp 0-2px architectural edges, 1px hairlines, 3px left accent bars, subtle drop shadows
## - Full-bleed gradient-scrim Title Screen showcasing the sunlit 3D USTC East Campus
## - Borderless combat HUD with custom chamfered segmented HP bar & 52x52 vector ability tiles
## - Cinematic lower-third Death Band, crisp Tab Scoreboard, Pause Settings, and Keybind Modal

signal start_match_requested(settings: Dictionary)
signal resume_requested()
signal restart_match_requested()
signal return_to_menu_requested()
signal quit_requested()
signal sensitivity_changed(value: float)
signal volume_changed(linear: float)
signal mute_toggled(muted: bool)
signal graphics_preset_changed(preset: String)

const COL_OBSIDIAN := Color(0.055, 0.062, 0.075, 0.92)
const COL_SLATE := Color(0.095, 0.105, 0.125, 0.86)
const COL_HAIRLINE := Color(1.0, 1.0, 1.0, 0.16)
const COL_CRIMSON := Color(0.851, 0.263, 0.212, 1.0)
const COL_GOLD := Color(0.941, 0.706, 0.298, 1.0)
const COL_ALLY_BLUE := Color(0.32, 0.64, 0.92, 1.0)
const COL_WHITE := Color(0.96, 0.97, 0.98, 1.0)
const COL_MUTED := Color(0.66, 0.69, 0.74, 0.92)
const COL_SHADOW := Color(0.0, 0.0, 0.0, 0.76)


## Custom borderless chamfered 10-segment shooter health bar (Titanfall 2 / Apex style)
class SegmentedHealthBar extends Control:
	const SEGMENTS: int = 10
	const SLANT_PX: float = 4.5
	const GAP_PX: float = 3.0

	var current_value: float = 100.0
	var trail_value: float = 100.0
	var max_value: float = 100.0

	func _ready() -> void:
		custom_minimum_size = Vector2(188.0, 12.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_values(cur: float, trail: float, mx: float) -> void:
		current_value = clampf(cur, 0.0, maxf(1.0, mx))
		trail_value = clampf(trail, 0.0, maxf(1.0, mx))
		max_value = maxf(1.0, mx)
		queue_redraw()

	func _draw() -> void:
		var w := size.x - SLANT_PX
		var h := size.y
		if w <= 20.0 or h <= 2.0:
			return
		var seg_w := (w - GAP_PX * float(SEGMENTS - 1)) / float(SEGMENTS)
		var cur_ratio := current_value / max_value
		var trail_ratio := trail_value / max_value

		var fill_col := Color(0.96, 0.97, 0.98, 0.98)
		if cur_ratio <= 0.28:
			var pulse := 0.76 + 0.24 * sin(Time.get_ticks_msec() * 0.016)
			fill_col = Color(0.88, 0.24, 0.20, pulse)
		elif cur_ratio <= 0.55:
			fill_col = Color(0.941, 0.706, 0.298, 0.98)

		for idx in range(SEGMENTS):
			var x0 := float(idx) * (seg_w + GAP_PX)
			var seg_start := float(idx) / float(SEGMENTS)
			var seg_end := float(idx + 1) / float(SEGMENTS)

			# Shadow & dark matte backing polygon
			var bg_poly := _quad(x0, 0.0, seg_w, h)
			draw_colored_polygon(_quad(x0 + 1.0, 1.5, seg_w, h), Color(0.0, 0.0, 0.0, 0.52))
			draw_colored_polygon(bg_poly, Color(0.06, 0.07, 0.09, 0.62))

			# Smooth damage drain trail
			if trail_ratio > seg_start:
				var tf := clampf((trail_ratio - seg_start) / (seg_end - seg_start), 0.0, 1.0)
				draw_colored_polygon(_quad(x0, 0.0, seg_w * tf, h), Color(0.94, 0.42, 0.36, 0.58))

			# Crisp active health fill
			if cur_ratio > seg_start:
				var cf := clampf((cur_ratio - seg_start) / (seg_end - seg_start), 0.0, 1.0)
				draw_colored_polygon(_quad(x0, 0.0, seg_w * cf, h), fill_col)

			# Crisp top hairline highlight on filled segments
			if cur_ratio >= seg_end:
				draw_line(
					Vector2(x0 + SLANT_PX, 0.5),
					Vector2(x0 + SLANT_PX + seg_w, 0.5),
					Color(1.0, 1.0, 1.0, 0.32),
					1.0,
					true
				)

	func _quad(x: float, y: float, w: float, h: float) -> PackedVector2Array:
		return PackedVector2Array([
			Vector2(x + SLANT_PX, y),
			Vector2(x + SLANT_PX + w, y),
			Vector2(x + w, y + h),
			Vector2(x, y + h),
		])


## Compact 52x52 Sharp Square Vector Ability Tile + Keycap Below (Apex / Valorant / THE FINALS)
class AbilityIconTile extends Control:
	const TILE_SIZE: float = 52.0

	var icon_kind: String = "grapple" # "grapple" or "arcane"
	var cjk_font: Font = null
	var key_text: String = "E"
	var ready_ratio: float = 1.0
	var is_active: bool = false
	var is_locked: bool = false
	var charges: int = -1
	var max_charges: int = 0
	var micro_tag: String = ""

	func _ready() -> void:
		custom_minimum_size = Vector2(68.0, 96.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var tx := (size.x - TILE_SIZE) * 0.5
		var ty := 18.0
		var tile_rect := Rect2(tx, ty, TILE_SIZE, TILE_SIZE)
		var tc := tile_rect.get_center()

		var usable := ready_ratio >= 0.995 if max_charges <= 0 else (charges > 0)
		var accent := Color(0.941, 0.706, 0.298, 1.0) if icon_kind == "arcane" else Color(0.96, 0.97, 0.98, 1.0)

		# 1. Optional ultra-compact micro-tag floating right above tile ONLY when active/locked
		if micro_tag != "" and cjk_font != null:
			var tag_col := accent if is_active else Color(0.95, 0.97, 0.99, 0.96)
			var tw := clampf(float(micro_tag.length()) * 9.5 + 10.0, 32.0, size.x)
			var tag_x := (size.x - tw) * 0.5
			draw_rect(Rect2(tag_x, 0.0, tw, 15.0), Color(0.055, 0.062, 0.075, 0.78), true)
			draw_string(cjk_font, Vector2(tag_x, 11.5), micro_tag, HORIZONTAL_ALIGNMENT_CENTER, tw, 10, tag_col)

		# 2. Matte obsidian sharp square tile + shadow
		draw_rect(Rect2(tx + 1.0, ty + 2.0, TILE_SIZE, TILE_SIZE), Color(0.0, 0.0, 0.0, 0.45), true)
		var bg_col := Color(0.11, 0.12, 0.15, 0.86) if is_active else Color(0.055, 0.062, 0.075, 0.76)
		draw_rect(tile_rect, bg_col, true)

		# Cooldown vertical recharge tint from bottom when recharging
		if ready_ratio < 0.995 and ready_ratio > 0.01:
			var fill_h := TILE_SIZE * clampf(ready_ratio, 0.0, 1.0)
			draw_rect(Rect2(tx, ty + TILE_SIZE - fill_h, TILE_SIZE, fill_h), Color(1.0, 1.0, 1.0, 0.07), true)

		# Subtle top accent bar when active or locked
		if is_active or is_locked:
			draw_rect(Rect2(tx, ty, TILE_SIZE, 2.5), accent, true)

		# 3. Crisp custom vector glyph
		var glyph_col := accent if (is_active or is_locked) else (Color(0.96, 0.97, 0.98, 0.92) if usable else Color(0.55, 0.58, 0.64, 0.55))
		if icon_kind == "grapple":
			_draw_grapple_vector(tc + Vector2(0.0, -1.0), glyph_col)
		else:
			_draw_arcane_vector(tc + Vector2(0.0, -2.0), glyph_col)

		# 4. Charge pips inside bottom area (for multi-charge skills like Arcane Blast)
		if max_charges > 0:
			var pip_w := 14.0
			var pip_gap := 4.0
			var total_w := float(max_charges) * pip_w + float(max_charges - 1) * pip_gap
			var px := tc.x - total_w * 0.5
			var py := ty + TILE_SIZE - 8.5
			for i in range(max_charges):
				var p_col := accent if i < charges else Color(1.0, 1.0, 1.0, 0.18)
				draw_rect(Rect2(px + float(i) * (pip_w + pip_gap), py, pip_w, 3.0), p_col, true)

		# 5. Crisp bottom edge cooldown sweep bar (2.5px)
		var bar_y := ty + TILE_SIZE - 2.5
		draw_rect(Rect2(tx, bar_y, TILE_SIZE, 2.5), Color(1.0, 1.0, 1.0, 0.14), true)
		var sweep_w := TILE_SIZE * clampf(ready_ratio, 0.0, 1.0)
		if sweep_w > 0.5:
			var sweep_col := accent if (is_active or usable) else Color(0.75, 0.78, 0.84, 0.65)
			draw_rect(Rect2(tx, bar_y, sweep_w, 2.5), sweep_col, true)

		# 6. Sharp 1px hairline border (highlights cleanly when active/locked)
		var border_col := accent if (is_active or is_locked) else (Color(1.0, 1.0, 1.0, 0.26) if usable else Color(1.0, 1.0, 1.0, 0.12))
		draw_rect(tile_rect, border_col, false, 1.5 if (is_active or is_locked) else 1.0)

		# 7. Crisp miniature square keycap directly underneath tile
		var kw := maxf(24.0, float(key_text.length()) * 7.5 + 10.0)
		var kh := 18.0
		var kx := tc.x - kw * 0.5
		var ky := ty + TILE_SIZE + 6.0
		var cap_rect := Rect2(kx, ky, kw, kh)
		if is_active:
			draw_rect(cap_rect, accent, true)
			if cjk_font != null:
				draw_string(cjk_font, Vector2(kx, ky + 13.5), key_text, HORIZONTAL_ALIGNMENT_CENTER, kw, 11, Color(0.05, 0.06, 0.08, 1.0))
		else:
			draw_rect(cap_rect, Color(0.055, 0.062, 0.075, 0.84), true)
			draw_rect(cap_rect, Color(1.0, 1.0, 1.0, 0.36), false, 1.0)
			if cjk_font != null:
				draw_string(cjk_font, Vector2(kx, ky + 13.5), key_text, HORIZONTAL_ALIGNMENT_CENTER, kw, 11, Color(0.96, 0.97, 0.98, 0.96))

	func _draw_grapple_vector(c: Vector2, col: Color) -> void:
		# Sleek 3-prong tactical grappling hook claw (vertical-angled upward) + anchor ring
		var base := c + Vector2(-9.5, 11.5)
		var hub := c + Vector2(3.0, -2.5)
		var tip := c + Vector2(11.0, -11.5)
		# Anchor eyelet ring + central forged shaft
		draw_arc(base, 3.0, 0.0, TAU, 14, col, 1.8, true)
		draw_line(base + Vector2(2.2, -2.2), tip, col, 2.2, true)
		# Center spearhead prong
		var center_prong := PackedVector2Array([
			tip,
			tip + Vector2(-5.2, 1.6),
			tip + Vector2(-1.6, 5.2),
		])
		draw_colored_polygon(center_prong, col)
		# Left curved grappling hook arm + inward barb
		var arm_l := PackedVector2Array([
			hub,
			hub + Vector2(-7.5, -4.5),
			hub + Vector2(-10.5, -10.5),
			hub + Vector2(-5.5, -9.5),
		])
		# Right curved grappling hook arm + inward barb
		var arm_r := PackedVector2Array([
			hub,
			hub + Vector2(4.5, 7.5),
			hub + Vector2(10.5, 10.5),
			hub + Vector2(9.5, 5.5),
		])
		draw_polyline(arm_l, col, 2.0, true)
		draw_polyline(arm_r, col, 2.0, true)

	func _draw_arcane_vector(c: Vector2, col: Color) -> void:
		# Geometric double-diamond arcane sigil & starburst core
		var r1 := 12.0
		var d1 := PackedVector2Array([
			c + Vector2(0.0, -r1),
			c + Vector2(r1, 0.0),
			c + Vector2(0.0, r1),
			c + Vector2(-r1, 0.0),
			c + Vector2(0.0, -r1),
		])
		draw_polyline(d1, col, 1.7, true)

		var r2 := 8.5
		var d2 := PackedVector2Array([
			c + Vector2(-r2, -r2),
			c + Vector2(r2, -r2),
			c + Vector2(r2, r2),
			c + Vector2(-r2, r2),
			c + Vector2(-r2, -r2),
		])
		draw_polyline(d2, Color(col.r, col.g, col.b, col.a * 0.65), 1.3, true)

		# 4 cardinal outer energy ticks
		for dir: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			draw_line(c + dir * 13.5, c + dir * 16.5, col, 1.5, true)
		# Luminous center diamond core
		draw_circle(c, 3.0, col)


## Center tactical reticle: dynamic hip-fire crosshair, reflex ADS dot, rotating gold/white
## arcane sigil, grapple lock-on diamond, hitmarker X, directional damage arc & wind speed-lines.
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
	var arcane_sigil_angle: float = 0.0
	var arcane_focus_blend: float = 0.0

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
			target_sl = clampf(0.50 + (move_speed - 8.0) / 24.0, 0.44, 0.95)
		elif move_speed > 13.5:
			target_sl = clampf((move_speed - 13.5) / 15.0, 0.0, 0.65)
		speedline_intensity = lerpf(speedline_intensity, target_sl, clampf(delta * (10.0 if target_sl > speedline_intensity else 5.5), 0.0, 1.0))
		if speedline_intensity > 0.01:
			speedline_time += delta * (14.0 + move_speed * 0.45)
		if is_skill_mode:
			arcane_focus_blend = lerpf(arcane_focus_blend, 1.0 if is_ads else 0.0, clampf(delta * 11.0, 0.0, 1.0))
			arcane_sigil_angle = fmod(arcane_sigil_angle + delta * lerpf(0.70, 1.80, arcane_focus_blend), TAU)
		else:
			arcane_focus_blend = lerpf(arcane_focus_blend, 0.0, clampf(delta * 10.0, 0.0, 1.0))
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
		var line_count := 26
		for idx in range(line_count):
			var base_ang := float(idx) * TAU / float(line_count)
			var jitter := sin(float(idx) * 19.7 + floor(speedline_time * 0.7)) * 0.032
			var ang := base_ang + jitter
			var dir := Vector2(cos(ang), sin(ang))
			var phase := fmod(speedline_time * 0.45 + float(idx) * 0.37, 1.0)
			var inner_frac := lerpf(0.62, 0.80, phase) - speedline_intensity * 0.07
			var outer_frac := clampf(inner_frac + 0.15 + speedline_intensity * 0.13, inner_frac + 0.08, 1.04)
			var p0 := c + dir * (max_r * inner_frac)
			var p1 := c + dir * (max_r * outer_frac)
			var alpha := speedline_intensity * (0.22 + 0.36 * (1.0 - phase))
			draw_line(p0, p1, Color(0.95, 0.97, 1.0, alpha), 1.3 + speedline_intensity * 1.0, true)

	func _draw_weapon_crosshair(c: Vector2) -> void:
		if is_ads:
			draw_circle(c, 3.2, Color(0.0, 0.0, 0.0, 0.86))
			draw_circle(c, 2.1, Color(0.24, 0.98, 0.50, 0.98))
			draw_circle(c, 1.0, Color(0.98, 1.0, 0.98, 1.0))
			return

		var gap := 7.5 + spread_px
		var arm := 9.5
		var col := Color(0.98, 0.98, 0.99, 0.94)
		var outline := Color(0.0, 0.0, 0.0, 0.72)

		draw_circle(c, 2.2, outline)
		draw_circle(c, 1.3, col)

		for dir: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
			var p0 := c + dir * gap
			var p1 := c + dir * (gap + arm)
			draw_line(p0, p1, outline, 3.2, true)
			draw_line(p0, p1, col, 1.5, true)

	func _draw_skill_crosshair(c: Vector2) -> void:
		var f := arcane_focus_blend
		var outer_r := lerpf(28.0, 17.5, f)
		var inner_r := lerpf(17.0, 10.0, f)
		var has_charge := skill_charges > 0
		var col_main := Color(0.96, 0.97, 0.98, 0.92) if has_charge else Color(0.85, 0.26, 0.21, 0.85)
		var col_gold := Color(0.941, 0.706, 0.298, 0.96) if has_charge else Color(0.85, 0.26, 0.21, 0.78)
		var dark := Color(0.0, 0.0, 0.0, 0.65)

		var arc_span := lerpf(0.94, 1.22, f)
		for idx in range(4):
			var a0 := arcane_sigil_angle + float(idx) * (PI * 0.5) - arc_span * 0.5
			var a1 := a0 + arc_span
			draw_arc(c, outer_r, a0, a1, 14, dark, 3.2, true)
			draw_arc(c, outer_r, a0, a1, 14, col_main.lerp(col_gold, 0.45 + f * 0.45), 1.6, true)
			var mid_a := (a0 + a1) * 0.5
			var dir_m := Vector2(cos(mid_a), sin(mid_a))
			draw_line(c + dir_m * (outer_r - 3.0), c + dir_m * (outer_r + 4.0), col_gold, 1.4, true)

		var inv_a := -arcane_sigil_angle * 1.2
		var pts := PackedVector2Array()
		for k in range(5):
			var ka := inv_a + float(k) * (PI * 0.5)
			pts.append(c + Vector2(cos(ka), sin(ka)) * inner_r)
		draw_polyline(pts, dark, 2.4, true)
		draw_polyline(pts, col_gold, 1.25, true)

		var d_r := lerpf(4.0, 3.0, f)
		var d_pts := PackedVector2Array([
			c + Vector2(0.0, -d_r),
			c + Vector2(d_r, 0.0),
			c + Vector2(0.0, d_r),
			c + Vector2(-d_r, 0.0),
			c + Vector2(0.0, -d_r),
		])
		draw_polyline(d_pts, dark, 2.8, true)
		draw_polyline(d_pts, col_gold, 1.5, true)
		draw_circle(c, 1.4, Color(1.0, 1.0, 1.0, 1.0))

		if cjk_font != null and skill_range_m > 0.5:
			var range_txt := ("聚能 %.0fm" if is_ads else "%.0fm") % skill_range_m
			var tp := c + Vector2(-60.0, outer_r + 17.0)
			draw_string(cjk_font, tp + Vector2(0.0, 1.0), range_txt, HORIZONTAL_ALIGNMENT_CENTER, 120.0, 11, Color(0.0, 0.0, 0.0, 0.80))
			draw_string(cjk_font, tp, range_txt, HORIZONTAL_ALIGNMENT_CENTER, 120.0, 11, col_gold if is_ads else col_main)

	func _draw_grapple_diamond(c: Vector2) -> void:
		if is_skill_mode or (is_ads and not grapple_pulling):
			return
		if not grapple_locked and not grapple_pulling:
			return
		var col := Color(0.941, 0.706, 0.298, 0.96) if grapple_pulling else Color(0.96, 0.97, 0.98, 0.92)
		var r := 16.0 if grapple_pulling else 21.0
		var pts := PackedVector2Array([
			c + Vector2(0.0, -r),
			c + Vector2(r, 0.0),
			c + Vector2(0.0, r),
			c + Vector2(-r, 0.0),
			c + Vector2(0.0, -r),
		])
		draw_polyline(pts, Color(0.0, 0.0, 0.0, 0.65), 3.0, true)
		draw_polyline(pts, col, 1.5, true)
		if cjk_font != null:
			var txt := "牵引中 · %s脱钩" % key_jump if grapple_pulling else "%.0fm [%s]" % [grapple_distance, key_grapple]
			var tp := c + Vector2(-75.0, -r - 8.0)
			draw_string(cjk_font, tp + Vector2(0.0, 1.0), txt, HORIZONTAL_ALIGNMENT_CENTER, 150.0, 11, Color(0.0, 0.0, 0.0, 0.80))
			draw_string(cjk_font, tp, txt, HORIZONTAL_ALIGNMENT_CENTER, 150.0, 11, col)

	func _draw_hitmarker(c: Vector2) -> void:
		if hitmarker_timer <= 0.0:
			return
		var a := clampf(hitmarker_timer / 0.16, 0.0, 1.0)
		var col := Color(hitmarker_color.r, hitmarker_color.g, hitmarker_color.b, a)
		var inner := 5.0 * hitmarker_scale
		var outer := 13.5 * hitmarker_scale
		for sx: float in [-1.0, 1.0]:
			for sy: float in [-1.0, 1.0]:
				var d := Vector2(sx, sy).normalized()
				draw_line(c + d * inner, c + d * outer, Color(0.0, 0.0, 0.0, a * 0.78), 3.4, true)
				draw_line(c + d * inner, c + d * outer, col, 1.8, true)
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
			var local_x := to_src.dot(right)
			var local_y := -to_src.dot(fwd)
			var angle := atan2(local_y, local_x)
			var t := clampf(float(entry["timer"]) / float(entry["duration"]), 0.0, 1.0)
			var span := 0.34
			var col := Color(0.851, 0.263, 0.212, t * 0.90)
			draw_arc(c, arc_r, angle - span, angle + span, 20, col, 5.5, true)


@export var auto_quit_on_button: bool = true

var _cjk_font: Font = null
var _root: Control = null
var _theme: Theme = null

# Selected match config state
var _selected_mode: String = "tdm"
var _selected_bots: int = 5
var _selected_difficulty: String = "normal"
var _selected_target_kills: int = 25
var _selected_graphics: String = "high"

# Selector button groups (flat architectural underline tabs)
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
var _death_keycap_label: Label = null
var _death_prompt_label: Label = null
var _death_timer_label: Label = null
var _death_cd_bar: ProgressBar = null

var _menu_controls_box: HBoxContainer = null
var _scoreboard_title_label: Label = null

var _score_left_label: Label = null
var _score_sep_label: Label = null
var _score_right_label: Label = null
var _score_target_label: Label = null
var _timer_label: Label = null
var _fps_label: Label = null
var _killfeed_box: VBoxContainer = null

var _hp_bar: SegmentedHealthBar = null
var _hp_value_label: Label = null
var _location_label: Label = null
var _camera_badge_label: Label = null
var _sprint_label: Label = null

var _grapple_tile: AbilityIconTile = null
var _skill_tile: AbilityIconTile = null

var _weapon_name_label: Label = null
var _ammo_mag_label: Label = null
var _ammo_res_label: Label = null
var _slot_1_label: Label = null
var _slot_2_label: Label = null
var _slot_q_label: Label = null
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
	# Smooth HP damage trail & subtle edge vignette
	var prev_trail := _hp_trail
	_hp_trail = lerpf(_hp_trail, _current_hp, clampf(delta * 4.5, 0.0, 1.0))
	if _hp_bar != null and (absf(_hp_trail - prev_trail) > 0.04 or _current_hp <= 28.0):
		_hp_bar.set_values(_current_hp, _hp_trail, _max_hp)

	var low_hp_pulse := 0.0
	if _in_match and _current_hp > 0.0 and _current_hp < 30.0:
		low_hp_pulse = (0.14 + 0.07 * sin(Time.get_ticks_msec() * 0.008)) * (1.0 - _current_hp / 30.0)
	_vignette_alpha = maxf(_vignette_alpha - delta * 1.4, 0.0)
	if _damage_vignette != null:
		_damage_vignette.color = Color(0.75, 0.08, 0.06, clampf(maxf(_vignette_alpha, low_hp_pulse), 0.0, 0.46))

	# Debris crush alert banner timer
	if _debris_banner_timer > 0.0:
		_debris_banner_timer = maxf(_debris_banner_timer - delta, 0.0)
		if _debris_banner != null:
			_debris_banner.visible = _debris_banner_timer > 0.0
			_debris_banner.modulate.a = clampf(_debris_banner_timer * 2.2, 0.0, 1.0)

	# Reload progress bar animation
	if _is_reloading and _reload_bar != null:
		_reload_elapsed += delta
		_reload_bar.value = clampf(_reload_elapsed / maxf(0.1, _reload_duration), 0.0, 1.0) * 100.0

	# Lower-third cinematic death band countdown
	if _is_player_dead:
		_death_elapsed += delta
		_respawn_timer = maxf(_respawn_timer - delta, 0.0)
		_refresh_death_overlay()
	elif _death_overlay != null and _death_overlay.visible:
		_death_overlay.visible = false
	if _reticle != null:
		_reticle.visible = not _is_player_dead and not _is_paused

	# Killfeed fade-out (validate Variant BEFORE casting to Control for Release safety)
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

	# Live FPS counter (4 Hz)
	_fps_accum_time += delta
	if _fps_accum_time >= 0.25:
		_fps_accum_time = 0.0
		if _fps_label != null:
			_fps_label.text = "%d FPS" % Engine.get_frames_per_second()

	# Tab Scoreboard visibility (rebuilds rows only while visible)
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
# Public API for main.gd & Automated QA (100% Preserved + Aliases)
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
	var mode_zh := "小队攻防" if str(summary.get("mode", _selected_mode)) == "tdm" else "单人混战"
	if _result_title_label != null:
		_result_title_label.text = "胜利" if player_won else "败北"
		_result_title_label.add_theme_color_override("font_color", COL_WHITE if player_won else COL_CRIMSON)

	var score_txt := str(summary.get("score_text", ""))
	if _result_sub_label != null:
		_result_sub_label.text = "中科大东区 · %s   %s" % [mode_zh, score_txt]

	var pk := int(summary.get("player_kills", 0))
	var pd := int(summary.get("player_deaths", 0))
	var pc := int(summary.get("player_crush_kills", 0))
	var blocks := int(summary.get("blocks_destroyed", _destroyed_blocks_total))
	if _result_stats_label != null:
		_result_stats_label.text = "击杀 %d   ·   阵亡 %d   ·   碎块砸杀 %d   ·   破坏砖块 %d" % [pk, pd, pc, blocks]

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

	if data.has("grapple_cooldown_ratio"):
		var cd_rem := clampf(float(data["grapple_cooldown_ratio"]), 0.0, 1.0)
		_last_grapple_cd = cd_rem
		if _grapple_tile != null:
			_grapple_tile.ready_ratio = 1.0 - cd_rem
			_grapple_tile.is_locked = bool(data.get("grapple_locked", _last_grapple_locked))
			_grapple_tile.is_active = bool(data.get("grapple_pulling", _last_grapple_state in ["pulling", "active", "swinging"]))
			if _grapple_tile.is_active:
				_grapple_tile.micro_tag = "牵引中"
			elif _grapple_tile.is_locked and not _is_skill_equipped and float(data.get("grapple_distance", _last_grapple_dist)) > 0.5:
				_grapple_tile.micro_tag = "%.0fm" % float(data.get("grapple_distance", _last_grapple_dist))
			else:
				_grapple_tile.micro_tag = ""
			_grapple_tile.queue_redraw()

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
		_location_label.text = loc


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
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.055, 0.062, 0.075, 0.66)
	sb.border_color = COL_GOLD if is_crush else COL_CRIMSON
	sb.border_width_right = 2
	sb.set_corner_radius_all(0)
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
	k_lbl.add_theme_color_override("font_color", COL_WHITE if killer_name.contains("科大") else Color(0.86, 0.88, 0.92))
	hbox.add_child(k_lbl)

	var w_lbl := Label.new()
	var tag := _format_weapon_tag(weapon_label, is_crush)
	if is_headshot:
		tag += " · 爆头"
	w_lbl.text = "[%s]" % tag
	w_lbl.add_theme_font_size_override("font_size", 11)
	w_lbl.add_theme_color_override("font_color", COL_GOLD if (is_crush or is_headshot or tag.contains("奥术")) else COL_MUTED)
	hbox.add_child(w_lbl)

	var v_lbl := Label.new()
	v_lbl.text = victim_name
	v_lbl.add_theme_font_size_override("font_size", 12)
	v_lbl.add_theme_color_override("font_color", COL_CRIMSON)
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
		["magic_channel_changed", _on_magic_channel_changed],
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
		["magic_channel_changed", _on_magic_channel_changed],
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
	_update_score_display(0, 0)
	show_combat_hud()


func _on_match_paused(paused: bool) -> void:
	set_paused(paused)


func _on_match_ended(winner_team: int, summary: Dictionary) -> void:
	show_match_result(winner_team, summary)


func _on_score_updated(team_scores: Dictionary, leaderboard: Array) -> void:
	if _selected_mode == "tdm":
		var b := int(team_scores.get(_GameConfig.TEAM_DEFENDERS, team_scores.get("blue", 0)))
		var r := int(team_scores.get(_GameConfig.TEAM_RAIDERS, team_scores.get("red", 0)))
		_update_score_display(b, r)
	else:
		var p_kills := int(team_scores.get("player", team_scores.get(_GameConfig.TEAM_DEFENDERS, 0)))
		_update_score_display(p_kills, _selected_target_kills)
	update_scoreboard(leaderboard)


func _update_score_display(left_v: int, right_v: int) -> void:
	if _score_left_label == null:
		return
	if _selected_mode == "tdm":
		_score_left_label.text = str(left_v)
		_score_left_label.add_theme_color_override("font_color", COL_ALLY_BLUE)
		_score_sep_label.text = ":"
		_score_right_label.text = str(right_v)
		_score_right_label.add_theme_color_override("font_color", COL_CRIMSON)
		_score_target_label.text = "/ %d" % _selected_target_kills
		_score_target_label.visible = true
	else:
		_score_left_label.text = str(left_v)
		_score_left_label.add_theme_color_override("font_color", COL_WHITE)
		_score_sep_label.text = "/"
		_score_right_label.text = str(_selected_target_kills)
		_score_right_label.add_theme_color_override("font_color", COL_MUTED)
		_score_target_label.visible = false


func _on_player_health_changed(current_hp: float, max_hp: float) -> void:
	if current_hp < _current_hp - 0.5:
		_vignette_alpha = minf(_vignette_alpha + clampf((_current_hp - current_hp) / 60.0, 0.14, 0.42), 0.46)
	_current_hp = clampf(current_hp, 0.0, maxf(1.0, max_hp))
	_max_hp = maxf(1.0, max_hp)
	if _hp_bar != null:
		_hp_bar.set_values(_current_hp, _hp_trail, _max_hp)
	if _hp_value_label != null:
		_hp_value_label.text = "%d" % int(ceil(_current_hp))
		var ratio := _current_hp / _max_hp
		var col := COL_WHITE if ratio > 0.55 else (COL_GOLD if ratio > 0.28 else COL_CRIMSON)
		_hp_value_label.add_theme_color_override("font_color", col)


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
	if _hp_bar != null:
		_hp_bar.set_values(_current_hp, _hp_trail, _max_hp)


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
	_mag_max = mag_max
	_reserve_ammo = reserve
	if is_reloading and not _is_reloading:
		_reload_elapsed = 0.0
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
		_camera_badge_label.text = ("%s · 第三人称" if is_third_person else "%s · 第一人称") % k_cam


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
		_reticle.hitmarker_color = COL_CRIMSON
		_reticle.hitmarker_label = "爆头击杀" if is_headshot else "击杀"
	elif is_headshot:
		_reticle.hitmarker_color = COL_GOLD
		_reticle.hitmarker_label = "爆头"
	else:
		_reticle.hitmarker_color = COL_WHITE
		_reticle.hitmarker_label = ""


func _on_damage_indicator_triggered(source_world_pos: Vector3, amount: float) -> void:
	_vignette_alpha = minf(_vignette_alpha + clampf(amount / 55.0, 0.14, 0.42), 0.46)
	if _reticle != null:
		_reticle.damage_arcs.append({
			"pos": source_world_pos,
			"timer": 0.90,
			"duration": 0.90,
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
	_update_grapple_tile(s, dist, s in ["locked", "target"], cooldown_ratio)


func _on_skill_equip_toggled(is_equipped: bool) -> void:
	_is_skill_equipped = is_equipped
	if _reticle != null:
		_reticle.is_skill_mode = is_equipped
		_reticle.skill_charges = _skill_charges
	if _skill_banner != null:
		_skill_banner.visible = is_equipped
	_refresh_skill_tile()
	_update_grapple_tile(_last_grapple_state, _last_grapple_dist, _last_grapple_locked, _last_grapple_cd)
	_refresh_weapon_display()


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
		show_debris_crush_banner("建筑碎块砸杀 · %s" % victim_name)
		if _reticle != null:
			_reticle.hitmarker_timer = 0.30
			_reticle.hitmarker_color = COL_GOLD
			_reticle.hitmarker_scale = 1.38
			_reticle.hitmarker_label = "碎块砸杀"
	if _killfeed_items.is_empty():
		push_killfeed(killer_name, victim_name, weapon_id, is_headshot, is_debris_crush)


func _on_debris_crush_impact(victim: Variant, _debris: Variant, damage: float, _impact_pos: Vector3, attacker: Variant) -> void:
	if is_instance_valid(victim) and victim is Node and (victim as Node).is_in_group("player"):
		show_debris_crush_banner("建筑碎块撞击 · -%d" % int(round(damage)))
		_vignette_alpha = 0.44
	elif is_instance_valid(attacker) and attacker is Node and (attacker as Node).is_in_group("player"):
		show_debris_crush_banner("建筑碎块命中敌方 · +%d" % int(round(damage)))
		if _reticle != null:
			_reticle.hitmarker_timer = 0.24
			_reticle.hitmarker_color = COL_GOLD
			_reticle.hitmarker_scale = 1.24
			_reticle.hitmarker_label = "碎块重击"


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


# ---------------------------------------------------------------------------
# 1. FULL-BLEED CINEMATIC TITLE SCREEN (Titanfall 2 / Valorant / THE FINALS)
# ---------------------------------------------------------------------------
func _build_main_menu() -> void:
	_menu_root = Control.new()
	_menu_root.name = "MainMenuOverlay"
	_menu_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu_root.mouse_filter = Control.MOUSE_FILTER_PASS
	_root.add_child(_menu_root)

	# Full-height soft horizontal left-edge scrim (sunlit 3D campus shines completely open on right!)
	var left_scrim := TextureRect.new()
	left_scrim.anchor_left = 0.0
	left_scrim.anchor_right = 0.56
	left_scrim.anchor_top = 0.0
	left_scrim.anchor_bottom = 1.0
	left_scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	left_scrim.stretch_mode = TextureRect.STRETCH_SCALE
	left_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left_scrim.texture = _make_linear_scrim(
		Vector2(0.0, 0.5),
		Vector2(1.0, 0.5),
		[0.0, 0.54, 0.80, 1.0],
		[
			Color(0.04, 0.047, 0.06, 0.84),
			Color(0.04, 0.047, 0.06, 0.62),
			Color(0.04, 0.047, 0.06, 0.22),
			Color(0.04, 0.047, 0.06, 0.0),
		]
	)
	_menu_root.add_child(left_scrim)

	# Subtle bottom gradient strip for whisper-clean keycap legend legibility
	var bot_scrim := TextureRect.new()
	bot_scrim.anchor_left = 0.0
	bot_scrim.anchor_right = 1.0
	bot_scrim.anchor_top = 0.88
	bot_scrim.anchor_bottom = 1.0
	bot_scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bot_scrim.stretch_mode = TextureRect.STRETCH_SCALE
	bot_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bot_scrim.texture = _make_linear_scrim(
		Vector2(0.5, 1.0),
		Vector2(0.5, 0.0),
		[0.0, 0.55, 1.0],
		[
			Color(0.035, 0.04, 0.052, 0.68),
			Color(0.035, 0.04, 0.052, 0.24),
			Color(0.035, 0.04, 0.052, 0.0),
		]
	)
	_menu_root.add_child(bot_scrim)

	# Clean Left Editorial Column (NO floating rounded card!)
	var col := VBoxContainer.new()
	col.anchor_left = 0.0
	col.anchor_right = 0.0
	col.anchor_top = 0.0
	col.anchor_bottom = 1.0
	col.offset_left = 56.0
	col.offset_right = 446.0
	col.offset_top = 56.0
	col.offset_bottom = -64.0
	col.add_theme_constant_override("separation", 14)
	_menu_root.add_child(col)

	# Editorial Title Lockup: USTC | 校园战境
	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 14)
	col.add_child(title_row)

	var brand := _make_shadow_label("USTC", 46, COL_WHITE)
	title_row.add_child(brand)

	var rule_v := ColorRect.new()
	rule_v.custom_minimum_size = Vector2(3.0, 40.0)
	rule_v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rule_v.color = COL_CRIMSON
	title_row.add_child(rule_v)

	var title_cn := _make_shadow_label("校园战境", 32, COL_WHITE)
	title_cn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(title_cn)

	var subtitle := _make_shadow_label("中国科学技术大学东区 · 物理破坏战术对战", 13, Color(0.82, 0.85, 0.90, 0.82))
	col.add_child(subtitle)

	# Architectural divider with crimson lead
	var rule_row := HBoxContainer.new()
	rule_row.add_theme_constant_override("separation", 0)
	col.add_child(rule_row)
	var r_lead := ColorRect.new()
	r_lead.custom_minimum_size = Vector2(44.0, 2.0)
	r_lead.color = COL_CRIMSON
	rule_row.add_child(r_lead)
	var r_rest := ColorRect.new()
	r_rest.custom_minimum_size.y = 1.0
	r_rest.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r_rest.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r_rest.color = COL_HAIRLINE
	rule_row.add_child(r_rest)

	var gap_top := Control.new()
	gap_top.custom_minimum_size.y = 6.0
	col.add_child(gap_top)

	# Primary Sharp AAA CTA Button
	var deploy_btn := _make_primary_button("开始战斗", 48.0)
	deploy_btn.pressed.connect(_on_deploy_pressed)
	col.add_child(deploy_btn)

	var gap_mid := Control.new()
	gap_mid.custom_minimum_size.y = 6.0
	col.add_child(gap_mid)

	# Sleek Single-Row Flat Underline Match Selectors (ZERO bulky pill grids!)
	_add_flat_selector_row(col, "对战模式", [
		{"key": "ffa", "label": "单人混战"},
		{"key": "tdm", "label": "小队攻防"},
	], _mode_buttons, func(k: String) -> void:
		_selected_mode = k
		_refresh_tab_group(_mode_buttons, k)
	)
	_add_flat_selector_row(col, "AI 数量", [
		{"key": "3", "label": "3"},
		{"key": "5", "label": "5"},
		{"key": "7", "label": "7"},
	], _bot_buttons, func(k: String) -> void:
		_selected_bots = int(k)
		_refresh_tab_group(_bot_buttons, k)
	)
	_add_flat_selector_row(col, "战术难度", [
		{"key": "easy", "label": "普通"},
		{"key": "normal", "label": "战术"},
		{"key": "hard", "label": "精英"},
	], _diff_buttons, func(k: String) -> void:
		_selected_difficulty = k
		_refresh_tab_group(_diff_buttons, k)
	)
	_add_flat_selector_row(col, "目标击杀", [
		{"key": "15", "label": "15 击杀"},
		{"key": "25", "label": "25 击杀"},
	], _kills_buttons, func(k: String) -> void:
		_selected_target_kills = int(k)
		_refresh_tab_group(_kills_buttons, k)
	)
	_add_flat_selector_row(col, "画质预设", [
		{"key": "ultra", "label": "极致"},
		{"key": "high", "label": "高画质"},
		{"key": "performance", "label": "流畅"},
	], _gfx_buttons, func(k: String) -> void:
		_set_graphics_selection(k)
	)

	var divider2 := ColorRect.new()
	divider2.custom_minimum_size.y = 1.0
	divider2.color = COL_HAIRLINE
	col.add_child(divider2)

	# Clean AAA Left-Aligned Secondary Nav Items
	var keybind_menu_btn := _make_nav_button("按键设置")
	keybind_menu_btn.pressed.connect(open_keybinds)
	col.add_child(keybind_menu_btn)

	var quit_btn := _make_nav_button("退出游戏", true)
	quit_btn.pressed.connect(_on_quit_pressed)
	col.add_child(quit_btn)

	# Minimal Bottom-Left Keycap Legend Strip (NO giant rounded bar!)
	_menu_controls_box = HBoxContainer.new()
	_menu_controls_box.anchor_left = 0.0
	_menu_controls_box.anchor_right = 1.0
	_menu_controls_box.anchor_top = 1.0
	_menu_controls_box.anchor_bottom = 1.0
	_menu_controls_box.offset_left = 56.0
	_menu_controls_box.offset_right = -40.0
	_menu_controls_box.offset_top = -38.0
	_menu_controls_box.offset_bottom = -14.0
	_menu_controls_box.add_theme_constant_override("separation", 16)
	_menu_controls_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_root.add_child(_menu_controls_box)

	# Initialize active tab states
	_refresh_tab_group(_mode_buttons, _selected_mode)
	_refresh_tab_group(_bot_buttons, str(_selected_bots))
	_refresh_tab_group(_diff_buttons, _selected_difficulty)
	_refresh_tab_group(_kills_buttons, str(_selected_target_kills))
	_refresh_tab_group(_gfx_buttons, _selected_graphics)


# ---------------------------------------------------------------------------
# 2. MINIMAL BORDERLESS COMBAT HUD (Apex / Titanfall 2 / Battlefield 2042)
# ---------------------------------------------------------------------------
func _build_combat_hud() -> void:
	_combat_root = Control.new()
	_combat_root.name = "CombatHUD"
	_combat_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_combat_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_combat_root)

	# Subtle top & bottom ambient HUD edge gradients so crisp pure-white borderless numerals
	# remain effortlessly legible over bright sunlit concrete/sky with ZERO ugly card boxes!
	var hud_top_scrim := TextureRect.new()
	hud_top_scrim.anchor_left = 0.0
	hud_top_scrim.anchor_right = 1.0
	hud_top_scrim.anchor_top = 0.0
	hud_top_scrim.anchor_bottom = 0.13
	hud_top_scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	hud_top_scrim.stretch_mode = TextureRect.STRETCH_SCALE
	hud_top_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_top_scrim.texture = _make_linear_scrim(
		Vector2(0.5, 0.0),
		Vector2(0.5, 1.0),
		[0.0, 0.55, 1.0],
		[Color(0.03, 0.035, 0.045, 0.36), Color(0.03, 0.035, 0.045, 0.12), Color(0.03, 0.035, 0.045, 0.0)]
	)
	_combat_root.add_child(hud_top_scrim)

	var hud_bot_scrim := TextureRect.new()
	hud_bot_scrim.anchor_left = 0.0
	hud_bot_scrim.anchor_right = 1.0
	hud_bot_scrim.anchor_top = 0.80
	hud_bot_scrim.anchor_bottom = 1.0
	hud_bot_scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	hud_bot_scrim.stretch_mode = TextureRect.STRETCH_SCALE
	hud_bot_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_bot_scrim.texture = _make_linear_scrim(
		Vector2(0.5, 1.0),
		Vector2(0.5, 0.0),
		[0.0, 0.55, 1.0],
		[Color(0.03, 0.035, 0.045, 0.44), Color(0.03, 0.035, 0.045, 0.14), Color(0.03, 0.035, 0.045, 0.0)]
	)
	_combat_root.add_child(hud_bot_scrim)

	# Fullscreen low-HP / damage vignette
	_damage_vignette = ColorRect.new()
	_damage_vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_damage_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_damage_vignette.color = Color(0.75, 0.08, 0.06, 0.0)
	_combat_root.add_child(_damage_vignette)

	# Center Tactical Reticle Layer
	_reticle = TacticalReticleLayer.new()
	_reticle.name = "TacticalReticleLayer"
	_reticle.cjk_font = _cjk_font
	_reticle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_root.add_child(_reticle)

	# --- TOP-LEFT: Clean Minimalist Circular Tactical Radar (NO caption pill!) ---
	_minimap = MinimapScript.new()
	_minimap.name = "CampusMinimap"
	_minimap.anchor_left = 0.0
	_minimap.anchor_top = 0.0
	_minimap.offset_left = 22.0
	_minimap.offset_top = 20.0
	_minimap.offset_right = 194.0
	_minimap.offset_bottom = 192.0
	_combat_root.add_child(_minimap)

	# --- TOP-CENTER: Sharp Debris Crush Alert & Slim Active Skill Strip ---
	var top_center := VBoxContainer.new()
	top_center.anchor_left = 0.25
	top_center.anchor_right = 0.75
	top_center.anchor_top = 0.0
	top_center.offset_top = 20.0
	top_center.add_theme_constant_override("separation", 6)
	top_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_root.add_child(top_center)

	_debris_banner = PanelContainer.new()
	_debris_banner.visible = false
	_debris_banner.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var db_sb := StyleBoxFlat.new()
	db_sb.bg_color = Color(0.06, 0.065, 0.08, 0.86)
	db_sb.border_color = COL_GOLD
	db_sb.border_width_left = 3
	db_sb.border_width_top = 1
	db_sb.set_corner_radius_all(0)
	db_sb.content_margin_left = 16.0
	db_sb.content_margin_right = 16.0
	db_sb.content_margin_top = 5.0
	db_sb.content_margin_bottom = 5.0
	_debris_banner.add_theme_stylebox_override("panel", db_sb)
	top_center.add_child(_debris_banner)

	_debris_banner_label = Label.new()
	_debris_banner_label.text = "建筑碎块撞击"
	_debris_banner_label.add_theme_font_size_override("font_size", 15)
	_debris_banner_label.add_theme_color_override("font_color", COL_GOLD)
	_debris_banner.add_child(_debris_banner_label)

	_skill_banner = PanelContainer.new()
	_skill_banner.visible = false
	_skill_banner.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var sk_sb := StyleBoxFlat.new()
	sk_sb.bg_color = Color(0.055, 0.062, 0.075, 0.72)
	sk_sb.border_color = COL_GOLD
	sk_sb.border_width_bottom = 2
	sk_sb.set_corner_radius_all(0)
	sk_sb.content_margin_left = 14.0
	sk_sb.content_margin_right = 14.0
	sk_sb.content_margin_top = 4.0
	sk_sb.content_margin_bottom = 4.0
	_skill_banner.add_theme_stylebox_override("panel", sk_sb)
	top_center.add_child(_skill_banner)

	_skill_banner_label = Label.new()
	_skill_banner_label.text = "奥术爆破  ·  左键施法  ·  右键聚能  ·  Q 切回武器"
	_skill_banner_label.add_theme_font_size_override("font_size", 12)
	_skill_banner_label.add_theme_color_override("font_color", COL_WHITE)
	_skill_banner.add_child(_skill_banner_label)

	# --- TOP-RIGHT: Borderless Drop-Shadowed Score/Timer Strip & Minimal Kill Feed ---
	var tr_box := VBoxContainer.new()
	tr_box.anchor_left = 0.65
	tr_box.anchor_right = 1.0
	tr_box.anchor_top = 0.0
	tr_box.offset_top = 20.0
	tr_box.offset_right = -28.0
	tr_box.add_theme_constant_override("separation", 10)
	tr_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_root.add_child(tr_box)

	var score_row := HBoxContainer.new()
	score_row.alignment = BoxContainer.ALIGNMENT_END
	score_row.add_theme_constant_override("separation", 8)
	score_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr_box.add_child(score_row)

	_score_left_label = _make_shadow_label("0", 22, COL_ALLY_BLUE)
	score_row.add_child(_score_left_label)

	_score_sep_label = _make_shadow_label(":", 18, COL_MUTED)
	score_row.add_child(_score_sep_label)

	_score_right_label = _make_shadow_label("0", 22, COL_CRIMSON)
	score_row.add_child(_score_right_label)

	_score_target_label = _make_shadow_label("/ 25", 13, COL_MUTED)
	_score_target_label.size_flags_vertical = Control.SIZE_SHRINK_END
	score_row.add_child(_score_target_label)

	var v_div1 := ColorRect.new()
	v_div1.custom_minimum_size = Vector2(1.0, 16.0)
	v_div1.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	v_div1.color = Color(1.0, 1.0, 1.0, 0.24)
	score_row.add_child(v_div1)

	_timer_label = _make_shadow_label("08:00", 17, COL_WHITE)
	score_row.add_child(_timer_label)

	var v_div2 := ColorRect.new()
	v_div2.custom_minimum_size = Vector2(1.0, 13.0)
	v_div2.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	v_div2.color = Color(1.0, 1.0, 1.0, 0.18)
	score_row.add_child(v_div2)

	_fps_label = _make_shadow_label("60 FPS", 11, Color(0.76, 0.80, 0.86, 0.72))
	_fps_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	score_row.add_child(_fps_label)

	_killfeed_box = VBoxContainer.new()
	_killfeed_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	_killfeed_box.size_flags_horizontal = Control.SIZE_SHRINK_END
	_killfeed_box.add_theme_constant_override("separation", 4)
	_killfeed_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr_box.add_child(_killfeed_box)

	# --- BOTTOM-LEFT: Borderless Tabular HP + Chamfered Segmented Bar + Subtle Location ---
	var bl_box := VBoxContainer.new()
	bl_box.anchor_left = 0.0
	bl_box.anchor_top = 1.0
	bl_box.anchor_bottom = 1.0
	bl_box.offset_left = 34.0
	bl_box.offset_right = 330.0
	bl_box.offset_top = -102.0
	bl_box.offset_bottom = -26.0
	bl_box.alignment = BoxContainer.ALIGNMENT_END
	bl_box.add_theme_constant_override("separation", 4)
	bl_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_root.add_child(bl_box)

	var meta_row := HBoxContainer.new()
	meta_row.add_theme_constant_override("separation", 10)
	meta_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bl_box.add_child(meta_row)

	_location_label = _make_shadow_label("第一教学楼前庭", 12, Color(0.88, 0.90, 0.94, 0.90))
	meta_row.add_child(_location_label)

	_camera_badge_label = _make_shadow_label("V · 第一人称", 11, Color(0.72, 0.76, 0.82, 0.75))
	meta_row.add_child(_camera_badge_label)

	_sprint_label = _make_shadow_label("疾跑", 11, COL_GOLD)
	_sprint_label.visible = false
	meta_row.add_child(_sprint_label)

	var hp_row := HBoxContainer.new()
	hp_row.add_theme_constant_override("separation", 12)
	hp_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bl_box.add_child(hp_row)

	_hp_value_label = _make_shadow_label("100", 40, COL_WHITE)
	_hp_value_label.custom_minimum_size.x = 72.0
	hp_row.add_child(_hp_value_label)

	_hp_bar = SegmentedHealthBar.new()
	_hp_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hp_row.add_child(_hp_bar)

	# --- BOTTOM-CENTER: Two Compact 52x52 Sharp Vector Ability Tiles (Apex / Valorant) ---
	var bc_row := HBoxContainer.new()
	bc_row.anchor_left = 0.5
	bc_row.anchor_right = 0.5
	bc_row.anchor_top = 1.0
	bc_row.anchor_bottom = 1.0
	bc_row.offset_left = -84.0
	bc_row.offset_right = 84.0
	bc_row.offset_top = -114.0
	bc_row.offset_bottom = -18.0
	bc_row.alignment = BoxContainer.ALIGNMENT_CENTER
	bc_row.add_theme_constant_override("separation", 14)
	bc_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_root.add_child(bc_row)

	_grapple_tile = AbilityIconTile.new()
	_grapple_tile.icon_kind = "grapple"
	_grapple_tile.cjk_font = _cjk_font
	_grapple_tile.key_text = "E"
	_grapple_tile.ready_ratio = 1.0
	bc_row.add_child(_grapple_tile)

	_skill_tile = AbilityIconTile.new()
	_skill_tile.icon_kind = "arcane"
	_skill_tile.cjk_font = _cjk_font
	_skill_tile.key_text = "Q"
	_skill_tile.ready_ratio = 1.0
	_skill_tile.charges = 2
	_skill_tile.max_charges = 2
	bc_row.add_child(_skill_tile)

	# --- BOTTOM-RIGHT: Borderless Oversized Mag Count + Reserve + Slim Slot Strip ---
	var br_box := VBoxContainer.new()
	br_box.anchor_left = 1.0
	br_box.anchor_right = 1.0
	br_box.anchor_top = 1.0
	br_box.anchor_bottom = 1.0
	br_box.offset_left = -310.0
	br_box.offset_right = -34.0
	br_box.offset_top = -126.0
	br_box.offset_bottom = -26.0
	br_box.alignment = BoxContainer.ALIGNMENT_END
	br_box.add_theme_constant_override("separation", 3)
	br_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_root.add_child(br_box)

	_reload_label = _make_shadow_label("换弹中", 11, COL_GOLD)
	_reload_label.visible = false
	_reload_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	br_box.add_child(_reload_label)

	var ammo_row := HBoxContainer.new()
	ammo_row.alignment = BoxContainer.ALIGNMENT_END
	ammo_row.add_theme_constant_override("separation", 6)
	ammo_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	br_box.add_child(ammo_row)

	_ammo_mag_label = _make_shadow_label("30", 42, COL_WHITE)
	ammo_row.add_child(_ammo_mag_label)

	_ammo_res_label = _make_shadow_label("/ 150", 17, Color(0.76, 0.80, 0.86, 0.72))
	_ammo_res_label.size_flags_vertical = Control.SIZE_SHRINK_END
	ammo_row.add_child(_ammo_res_label)

	_reload_bar = ProgressBar.new()
	_reload_bar.visible = false
	_reload_bar.custom_minimum_size = Vector2(148.0, 2.5)
	_reload_bar.size_flags_horizontal = Control.SIZE_SHRINK_END
	_reload_bar.show_percentage = false
	_reload_bar.max_value = 100.0
	_reload_bar.value = 0.0
	_reload_bar.add_theme_stylebox_override("background", _make_flat_bar(Color(1.0, 1.0, 1.0, 0.16), 0))
	_reload_bar.add_theme_stylebox_override("fill", _make_flat_bar(COL_GOLD, 0))
	br_box.add_child(_reload_bar)

	_weapon_name_label = _make_shadow_label("QBZ-191 突击步枪", 13, Color(0.90, 0.92, 0.96, 0.92))
	_weapon_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	br_box.add_child(_weapon_name_label)

	var slot_row := HBoxContainer.new()
	slot_row.alignment = BoxContainer.ALIGNMENT_END
	slot_row.add_theme_constant_override("separation", 12)
	slot_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	br_box.add_child(slot_row)

	_slot_1_label = _make_shadow_label("1 步枪", 11, COL_WHITE)
	_slot_2_label = _make_shadow_label("2 霰弹", 11, COL_MUTED)
	_slot_q_label = _make_shadow_label("Q 奥术", 11, COL_MUTED)
	slot_row.add_child(_slot_1_label)
	slot_row.add_child(_slot_2_label)
	slot_row.add_child(_slot_q_label)

	# --- CINEMATIC LOWER-THIRD DEATH BAND (Battlefield / THE FINALS — NO popup box!) ---
	_death_overlay = Control.new()
	_death_overlay.name = "DeathOverlay"
	_death_overlay.visible = false
	_death_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_death_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_root.add_child(_death_overlay)

	var death_tint := ColorRect.new()
	death_tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	death_tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	death_tint.color = Color(0.03, 0.035, 0.045, 0.44)
	_death_overlay.add_child(death_tint)

	var band := PanelContainer.new()
	band.anchor_left = 0.0
	band.anchor_right = 1.0
	band.anchor_top = 0.65
	band.anchor_bottom = 0.81
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var band_sb := StyleBoxFlat.new()
	band_sb.bg_color = Color(0.055, 0.062, 0.075, 0.90)
	band_sb.border_color = COL_CRIMSON
	band_sb.border_width_top = 2
	band_sb.border_width_bottom = 0
	band_sb.set_corner_radius_all(0)
	band_sb.content_margin_left = 0.0
	band_sb.content_margin_right = 0.0
	band_sb.content_margin_top = 18.0
	band_sb.content_margin_bottom = 0.0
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
	_death_killer_label.add_theme_color_override("font_color", COL_WHITE)
	d_box.add_child(_death_killer_label)

	var prompt_row := HBoxContainer.new()
	prompt_row.alignment = BoxContainer.ALIGNMENT_CENTER
	prompt_row.add_theme_constant_override("separation", 10)
	d_box.add_child(prompt_row)

	var cap_panel := PanelContainer.new()
	var cap_sb := StyleBoxFlat.new()
	cap_sb.bg_color = COL_WHITE
	cap_sb.set_corner_radius_all(2)
	cap_sb.content_margin_left = 8.0
	cap_sb.content_margin_right = 8.0
	cap_sb.content_margin_top = 2.0
	cap_sb.content_margin_bottom = 2.0
	cap_panel.add_theme_stylebox_override("panel", cap_sb)
	prompt_row.add_child(cap_panel)

	_death_keycap_label = Label.new()
	_death_keycap_label.text = "SPACE"
	_death_keycap_label.add_theme_font_size_override("font_size", 12)
	_death_keycap_label.add_theme_color_override("font_color", Color(0.05, 0.06, 0.08, 1.0))
	cap_panel.add_child(_death_keycap_label)

	_death_prompt_label = Label.new()
	_death_prompt_label.text = "立即复活"
	_death_prompt_label.add_theme_font_size_override("font_size", 15)
	_death_prompt_label.add_theme_color_override("font_color", COL_WHITE)
	prompt_row.add_child(_death_prompt_label)

	var sep_dot := Label.new()
	sep_dot.text = "·"
	sep_dot.add_theme_font_size_override("font_size", 14)
	sep_dot.add_theme_color_override("font_color", COL_MUTED)
	prompt_row.add_child(sep_dot)

	_death_timer_label = Label.new()
	_death_timer_label.text = "3.0s 后自动复活"
	_death_timer_label.add_theme_font_size_override("font_size", 13)
	_death_timer_label.add_theme_color_override("font_color", COL_MUTED)
	prompt_row.add_child(_death_timer_label)

	var spacer_d := Control.new()
	spacer_d.size_flags_vertical = Control.SIZE_EXPAND_FILL
	d_box.add_child(spacer_d)

	_death_cd_bar = ProgressBar.new()
	_death_cd_bar.custom_minimum_size.y = 2.5
	_death_cd_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_death_cd_bar.show_percentage = false
	_death_cd_bar.max_value = 100.0
	_death_cd_bar.value = 100.0
	_death_cd_bar.add_theme_stylebox_override("background", _make_flat_bar(Color(1.0, 1.0, 1.0, 0.12), 0))
	_death_cd_bar.add_theme_stylebox_override("fill", _make_flat_bar(COL_WHITE, 0))
	d_box.add_child(_death_cd_bar)


# ---------------------------------------------------------------------------
# 3. ARCHITECTURAL TAB SCOREBOARD, ESC PAUSE & MATCH RESULT OVERLAYS
# ---------------------------------------------------------------------------
func _build_scoreboard_overlay() -> void:
	_scoreboard_root = Control.new()
	_scoreboard_root.name = "TabScoreboard"
	_scoreboard_root.visible = false
	_scoreboard_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scoreboard_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_scoreboard_root)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.20
	panel.anchor_right = 0.80
	panel.anchor_top = 0.18
	panel.anchor_bottom = 0.80
	panel.add_theme_stylebox_override("panel", _make_architectural_panel(26.0, 22.0))
	_scoreboard_root.add_child(panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	v.add_child(hdr)
	var bar := ColorRect.new()
	bar.custom_minimum_size = Vector2(3.0, 22.0)
	bar.color = COL_CRIMSON
	hdr.add_child(bar)

	_scoreboard_title_label = Label.new()
	_scoreboard_title_label.text = "战绩面板"
	_scoreboard_title_label.add_theme_font_size_override("font_size", 19)
	_scoreboard_title_label.add_theme_color_override("font_color", COL_WHITE)
	hdr.add_child(_scoreboard_title_label)

	v.add_child(_make_scoreboard_header_row())
	v.add_child(_make_hairline())

	_scoreboard_rows_box = VBoxContainer.new()
	_scoreboard_rows_box.add_theme_constant_override("separation", 4)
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
	dim.color = Color(0.02, 0.025, 0.035, 0.68)
	_pause_root.add_child(dim)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.30
	panel.anchor_right = 0.70
	panel.anchor_top = 0.14
	panel.anchor_bottom = 0.86
	panel.add_theme_stylebox_override("panel", _make_architectural_panel(30.0, 24.0))
	_pause_root.add_child(panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	panel.add_child(v)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 12)
	v.add_child(hdr)
	var accent := ColorRect.new()
	accent.custom_minimum_size = Vector2(3.0, 24.0)
	accent.color = COL_CRIMSON
	hdr.add_child(accent)
	var title := Label.new()
	title.text = "暂停"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", COL_WHITE)
	hdr.add_child(title)

	v.add_child(_make_hairline())

	# Mouse Sensitivity slider
	var sens_row := HBoxContainer.new()
	sens_row.add_theme_constant_override("separation", 12)
	v.add_child(sens_row)
	var sens_lbl := Label.new()
	sens_lbl.text = "鼠标灵敏度"
	sens_lbl.custom_minimum_size.x = 92.0
	sens_lbl.add_theme_font_size_override("font_size", 13)
	sens_lbl.add_theme_color_override("font_color", COL_MUTED)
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
	_sens_val_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_sens_val_label.custom_minimum_size.x = 50.0
	_sens_val_label.add_theme_font_size_override("font_size", 13)
	_sens_val_label.add_theme_color_override("font_color", COL_WHITE)
	sens_row.add_child(_sens_val_label)

	# Master Volume slider
	var vol_row := HBoxContainer.new()
	vol_row.add_theme_constant_override("separation", 12)
	v.add_child(vol_row)
	var vol_lbl := Label.new()
	vol_lbl.text = "主音量"
	vol_lbl.custom_minimum_size.x = 92.0
	vol_lbl.add_theme_font_size_override("font_size", 13)
	vol_lbl.add_theme_color_override("font_color", COL_MUTED)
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
	_vol_val_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_vol_val_label.custom_minimum_size.x = 50.0
	_vol_val_label.add_theme_font_size_override("font_size", 13)
	_vol_val_label.add_theme_color_override("font_color", COL_WHITE)
	vol_row.add_child(_vol_val_label)

	_mute_check = CheckButton.new()
	_mute_check.text = "静音"
	_mute_check.add_theme_font_size_override("font_size", 13)
	_mute_check.add_theme_color_override("font_color", COL_WHITE)
	_mute_check.toggled.connect(func(pressed: bool) -> void: mute_toggled.emit(pressed))
	v.add_child(_mute_check)

	_add_flat_selector_row(v, "画质预设", [
		{"key": "ultra", "label": "极致"},
		{"key": "high", "label": "高画质"},
		{"key": "performance", "label": "流畅"},
	], _pause_gfx_buttons, func(k: String) -> void:
		_set_graphics_selection(k)
	)
	_refresh_tab_group(_pause_gfx_buttons, _selected_graphics)

	var sp := Control.new()
	sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(sp)

	v.add_child(_make_hairline())

	var resume_btn := _make_primary_button("继续游戏", 42.0)
	resume_btn.pressed.connect(func() -> void:
		set_paused(false)
		resume_requested.emit()
	)
	v.add_child(resume_btn)

	var keybinds_pause_btn := _make_secondary_button("按键设置", 38.0)
	keybinds_pause_btn.pressed.connect(open_keybinds)
	v.add_child(keybinds_pause_btn)

	var row_mid := HBoxContainer.new()
	row_mid.add_theme_constant_override("separation", 10)
	v.add_child(row_mid)

	var restart_btn := _make_secondary_button("重新开始", 38.0)
	restart_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	restart_btn.pressed.connect(func() -> void: restart_match_requested.emit())
	row_mid.add_child(restart_btn)

	var menu_btn := _make_secondary_button("返回主菜单", 38.0)
	menu_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu_btn.pressed.connect(func() -> void:
		show_main_menu()
		return_to_menu_requested.emit()
	)
	row_mid.add_child(menu_btn)

	var quit_btn := _make_secondary_button("退出桌面", 38.0, true)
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
	dim.color = Color(0.02, 0.025, 0.035, 0.72)
	_result_root.add_child(dim)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.18
	panel.anchor_right = 0.82
	panel.anchor_top = 0.11
	panel.anchor_bottom = 0.89
	panel.add_theme_stylebox_override("panel", _make_architectural_panel(32.0, 26.0))
	_result_root.add_child(panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)

	_result_title_label = Label.new()
	_result_title_label.text = "胜利"
	_result_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_title_label.add_theme_font_size_override("font_size", 38)
	_result_title_label.add_theme_color_override("font_color", COL_WHITE)
	v.add_child(_result_title_label)

	_result_sub_label = Label.new()
	_result_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_sub_label.add_theme_font_size_override("font_size", 14)
	_result_sub_label.add_theme_color_override("font_color", COL_MUTED)
	v.add_child(_result_sub_label)

	_result_stats_label = Label.new()
	_result_stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_stats_label.add_theme_font_size_override("font_size", 14)
	_result_stats_label.add_theme_color_override("font_color", COL_GOLD)
	v.add_child(_result_stats_label)

	v.add_child(_make_hairline())
	v.add_child(_make_scoreboard_header_row())

	_result_board_box = VBoxContainer.new()
	_result_board_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_result_board_box.add_theme_constant_override("separation", 4)
	v.add_child(_result_board_box)

	v.add_child(_make_hairline())

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 12)
	v.add_child(btn_row)

	var again_btn := _make_primary_button("再来一局", 42.0)
	again_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	again_btn.pressed.connect(func() -> void: restart_match_requested.emit())
	btn_row.add_child(again_btn)

	var menu_btn := _make_secondary_button("返回主菜单", 42.0)
	menu_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu_btn.pressed.connect(func() -> void:
		show_main_menu()
		return_to_menu_requested.emit()
	)
	btn_row.add_child(menu_btn)

	var quit_btn := _make_secondary_button("退出桌面", 42.0, true)
	quit_btn.custom_minimum_size.x = 132.0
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
	_rebuild_menu_keycaps([
		[move_str, "移动"],
		[k_sprint, "疾跑"],
		[k_jump, "跳跃"],
		[k_grapple, "抓钩"],
		[k_skill, "奥术爆破"],
		["%s/%s" % [k_w1, k_w2], "武器"],
		[k_reload, "换弹"],
		[k_cam, "视角"],
		[k_tab, "战绩"],
	])

	if _camera_badge_label != null:
		_camera_badge_label.text = ("%s · 第三人称" if _is_third_person else "%s · 第一人称") % k_cam
	if _skill_banner_label != null:
		_skill_banner_label.text = "奥术爆破  ·  %s施法  ·  %s聚能  ·  %s 切回武器" % [k_fire, k_aim, k_skill]
	if _scoreboard_title_label != null:
		_scoreboard_title_label.text = "战绩面板 (%s)" % k_tab.to_upper()
	if _reticle != null:
		_reticle.key_grapple = k_grapple
		_reticle.key_jump = k_jump
	if _grapple_tile != null:
		_grapple_tile.key_text = k_grapple
		_grapple_tile.queue_redraw()
	if _skill_tile != null:
		_skill_tile.key_text = k_skill
		_skill_tile.queue_redraw()
	_refresh_weapon_display()
	_refresh_skill_tile()
	_update_grapple_tile(_last_grapple_state, _last_grapple_dist, _last_grapple_locked, _last_grapple_cd)
	if _is_player_dead:
		_refresh_death_overlay()


func _rebuild_menu_keycaps(items: Array) -> void:
	if _menu_controls_box == null:
		return
	for child in _menu_controls_box.get_children():
		child.queue_free()
	for pair in items:
		if not (pair is Array) or (pair as Array).size() < 2:
			continue
		var entry := HBoxContainer.new()
		entry.add_theme_constant_override("separation", 5)
		entry.mouse_filter = Control.MOUSE_FILTER_IGNORE

		var cap := PanelContainer.new()
		cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.08, 0.09, 0.11, 0.80)
		sb.border_color = Color(1.0, 1.0, 1.0, 0.30)
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(2)
		sb.content_margin_left = 5.0
		sb.content_margin_right = 5.0
		sb.content_margin_top = 1.0
		sb.content_margin_bottom = 1.0
		cap.add_theme_stylebox_override("panel", sb)
		entry.add_child(cap)

		var k_lbl := Label.new()
		k_lbl.text = str(pair[0])
		k_lbl.add_theme_font_size_override("font_size", 11)
		k_lbl.add_theme_color_override("font_color", COL_WHITE)
		cap.add_child(k_lbl)

		var desc := _make_shadow_label(str(pair[1]), 11, Color(0.84, 0.87, 0.92, 0.86))
		desc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		entry.add_child(desc)

		_menu_controls_box.add_child(entry)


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
	var k_w1 := _key_label("weapon_1", "1")
	var k_w2 := _key_label("weapon_2", "2")
	if _is_skill_equipped:
		_weapon_name_label.text = "量子奥术爆破"
		_weapon_name_label.add_theme_color_override("font_color", COL_GOLD)
		_ammo_mag_label.text = str(_skill_charges)
		_ammo_mag_label.add_theme_color_override("font_color", COL_GOLD if _skill_charges > 0 else COL_CRIMSON)
		_ammo_res_label.text = "/ %d" % _skill_max_charges
	else:
		_weapon_name_label.text = _active_weapon_name
		_weapon_name_label.add_theme_color_override("font_color", Color(0.90, 0.92, 0.96, 0.92))
		_ammo_mag_label.text = str(_mag_ammo)
		var mag_col := COL_CRIMSON if _mag_ammo <= 0 else (COL_GOLD if _mag_ammo <= maxi(2, _mag_max / 5) else COL_WHITE)
		_ammo_mag_label.add_theme_color_override("font_color", mag_col)
		_ammo_res_label.text = "/ %d" % _reserve_ammo

	if _slot_1_label != null:
		var a1 := not _is_skill_equipped and _active_weapon_id == "rifle"
		_slot_1_label.text = "%s 步枪" % k_w1
		_slot_1_label.add_theme_color_override("font_color", COL_WHITE if a1 else Color(0.72, 0.76, 0.82, 0.50))
	if _slot_2_label != null:
		var a2 := not _is_skill_equipped and _active_weapon_id == "shotgun"
		_slot_2_label.text = "%s 霰弹" % k_w2
		_slot_2_label.add_theme_color_override("font_color", COL_WHITE if a2 else Color(0.72, 0.76, 0.82, 0.50))
	if _slot_q_label != null:
		_slot_q_label.text = "%s 奥术" % k_skill
		_slot_q_label.add_theme_color_override("font_color", COL_GOLD if _is_skill_equipped else Color(0.72, 0.76, 0.82, 0.50))


func _refresh_skill_tile() -> void:
	if _skill_tile == null:
		return
	_skill_tile.is_active = _is_skill_equipped
	_skill_tile.charges = _skill_charges
	_skill_tile.max_charges = _skill_max_charges
	_skill_tile.ready_ratio = 1.0 if _skill_charges >= _skill_max_charges else _skill_recharge
	_skill_tile.micro_tag = "施法中" if _is_skill_equipped else ""
	_skill_tile.queue_redraw()


func _update_grapple_tile(state: String, distance: float, locked: bool, cd_ratio: float) -> void:
	var cd_rem := clampf(cd_ratio, 0.0, 1.0)
	var ready_ratio := 1.0 - cd_rem
	_last_grapple_state = state
	_last_grapple_dist = distance
	_last_grapple_locked = locked
	_last_grapple_cd = cd_rem
	if _grapple_tile == null:
		return
	var active := state in ["pulling", "active", "swinging"]
	_grapple_tile.ready_ratio = ready_ratio
	_grapple_tile.is_active = active
	_grapple_tile.is_locked = locked
	if active:
		_grapple_tile.micro_tag = "牵引中"
	elif locked and not _is_skill_equipped and distance > 0.5:
		_grapple_tile.micro_tag = "%.0fm" % distance
	else:
		_grapple_tile.micro_tag = ""
	_grapple_tile.queue_redraw()


# ---------------------------------------------------------------------------
# Architectural Styling Primitives (Sharp 0-2px, Hairlines, Drop Shadows)
# ---------------------------------------------------------------------------
func _make_shadow_label(text: String, font_size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.68))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 2 if font_size >= 24 else 1)
	l.add_theme_constant_override("shadow_outline_size", 1 if font_size >= 28 else 0)
	return l


func _make_architectural_panel(pad_x: float, pad_y: float) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = COL_OBSIDIAN
	sb.border_color = COL_HAIRLINE
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(0)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


func _make_hairline() -> ColorRect:
	var line := ColorRect.new()
	line.custom_minimum_size.y = 1.0
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.color = COL_HAIRLINE
	return line


func _make_linear_scrim(from_uv: Vector2, to_uv: Vector2, offsets: Array, colors: Array) -> GradientTexture2D:
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array(offsets)
	grad.colors = PackedColorArray(colors)
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_LINEAR
	tex.fill_from = from_uv
	tex.fill_to = to_uv
	tex.width = 64
	tex.height = 64
	return tex


func _add_flat_selector_row(parent: VBoxContainer, label_text: String, options: Array, dict_out: Dictionary, on_pick: Callable) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	parent.add_child(row)

	var lbl := _make_shadow_label(label_text, 12, Color(0.76, 0.80, 0.86, 0.82))
	lbl.custom_minimum_size.x = 72.0
	lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(lbl)

	var tabs := HBoxContainer.new()
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.add_theme_constant_override("separation", 6)
	row.add_child(tabs)

	for opt in options:
		var key := str(opt["key"])
		var btn := Button.new()
		btn.text = str(opt["label"])
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size.y = 28.0
		btn.add_theme_font_size_override("font_size", 13)
		btn.pressed.connect(func() -> void: on_pick.call(key))
		tabs.add_child(btn)
		dict_out[key] = btn


func _refresh_tab_group(group: Dictionary, selected_key: String) -> void:
	for k in group.keys():
		var btn := group[k] as Button
		if btn == null:
			continue
		var active := str(k) == selected_key
		var normal_sb := StyleBoxFlat.new()
		normal_sb.set_corner_radius_all(0)
		normal_sb.content_margin_left = 6.0
		normal_sb.content_margin_right = 6.0
		normal_sb.content_margin_top = 3.0
		normal_sb.content_margin_bottom = 3.0
		if active:
			normal_sb.bg_color = Color(0.10, 0.115, 0.14, 0.88)
			normal_sb.border_color = COL_CRIMSON
			normal_sb.border_width_bottom = 2
		else:
			normal_sb.bg_color = Color(0.055, 0.065, 0.08, 0.56)
			normal_sb.border_color = Color(1.0, 1.0, 1.0, 0.14)
			normal_sb.border_width_bottom = 1

		var hover_sb := normal_sb.duplicate() as StyleBoxFlat
		hover_sb.bg_color = Color(0.14, 0.16, 0.20, 0.92) if active else Color(0.09, 0.105, 0.13, 0.78)
		hover_sb.border_color = COL_WHITE if not active else COL_CRIMSON

		btn.add_theme_stylebox_override("normal", normal_sb)
		btn.add_theme_stylebox_override("hover", hover_sb)
		btn.add_theme_stylebox_override("pressed", normal_sb)
		btn.add_theme_color_override("font_color", COL_WHITE if active else Color(0.80, 0.83, 0.88, 0.92))


func _set_graphics_selection(preset: String) -> void:
	_selected_graphics = preset
	_refresh_tab_group(_gfx_buttons, preset)
	_refresh_tab_group(_pause_gfx_buttons, preset)
	graphics_preset_changed.emit(preset)


func _make_primary_button(text: String, height: float) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size.y = height
	btn.add_theme_font_size_override("font_size", 17)
	btn.add_theme_color_override("font_color", COL_WHITE)
	var n := StyleBoxFlat.new()
	n.bg_color = COL_CRIMSON
	n.border_color = Color(1.0, 1.0, 1.0, 0.18)
	n.border_width_left = 3
	n.set_corner_radius_all(0)
	var h := StyleBoxFlat.new()
	h.bg_color = COL_CRIMSON.lightened(0.08)
	h.border_color = COL_WHITE
	h.border_width_left = 4
	h.set_corner_radius_all(0)
	var p := StyleBoxFlat.new()
	p.bg_color = COL_CRIMSON.darkened(0.10)
	p.border_color = COL_WHITE
	p.border_width_left = 3
	p.set_corner_radius_all(0)
	btn.add_theme_stylebox_override("normal", n)
	btn.add_theme_stylebox_override("hover", h)
	btn.add_theme_stylebox_override("pressed", p)
	return btn


func _make_nav_button(text: String, danger: bool = false) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.custom_minimum_size.y = 36.0
	btn.add_theme_font_size_override("font_size", 15)
	btn.add_theme_color_override("font_color", Color(0.90, 0.64, 0.62) if danger else Color(0.92, 0.94, 0.96))

	var n := StyleBoxFlat.new()
	n.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	n.border_color = Color(1.0, 1.0, 1.0, 0.14)
	n.border_width_left = 2
	n.content_margin_left = 14.0
	n.set_corner_radius_all(0)

	var h := StyleBoxFlat.new()
	h.bg_color = Color(1.0, 1.0, 1.0, 0.09)
	h.border_color = COL_CRIMSON if danger else COL_WHITE
	h.border_width_left = 4
	h.content_margin_left = 18.0
	h.set_corner_radius_all(0)

	btn.add_theme_stylebox_override("normal", n)
	btn.add_theme_stylebox_override("hover", h)
	btn.add_theme_stylebox_override("pressed", h)
	return btn


func _make_secondary_button(text: String, height: float, danger: bool = false) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size.y = height
	btn.add_theme_font_size_override("font_size", 14)
	btn.add_theme_color_override("font_color", Color(0.94, 0.72, 0.70) if danger else COL_WHITE)
	var n := StyleBoxFlat.new()
	n.bg_color = Color(1.0, 1.0, 1.0, 0.05)
	n.border_color = Color(COL_CRIMSON.r, COL_CRIMSON.g, COL_CRIMSON.b, 0.55) if danger else COL_HAIRLINE
	n.set_border_width_all(1)
	n.set_corner_radius_all(0)
	var h := StyleBoxFlat.new()
	h.bg_color = Color(COL_CRIMSON.r, COL_CRIMSON.g, COL_CRIMSON.b, 0.22) if danger else Color(1.0, 1.0, 1.0, 0.12)
	h.border_color = COL_CRIMSON if danger else COL_WHITE
	h.set_border_width_all(1)
	h.set_corner_radius_all(0)
	btn.add_theme_stylebox_override("normal", n)
	btn.add_theme_stylebox_override("hover", h)
	btn.add_theme_stylebox_override("pressed", h)
	return btn


func _make_flat_bar(col: Color, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(radius)
	return sb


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
		l.add_theme_color_override("font_color", COL_MUTED)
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
		var team_val: Variant = rd.get("team", "red")
		var is_blue := str(team_val) == "blue" or (team_val is int and int(team_val) == 0)
		var team_txt := "科大蓝队" if is_blue else ("混战" if str(team_val) == "ffa" else "突袭红队")

		var row_panel := PanelContainer.new()
		var rsb := StyleBoxFlat.new()
		rsb.bg_color = Color(1.0, 1.0, 1.0, 0.08) if is_player else Color(1.0, 1.0, 1.0, 0.025)
		rsb.border_color = COL_CRIMSON if is_player else Color(1.0, 1.0, 1.0, 0.06)
		rsb.border_width_left = 2 if is_player else 0
		rsb.border_width_bottom = 1
		rsb.set_corner_radius_all(0)
		rsb.content_margin_left = 8.0
		rsb.content_margin_right = 8.0
		rsb.content_margin_top = 4.0
		rsb.content_margin_bottom = 4.0
		row_panel.add_theme_stylebox_override("panel", rsb)

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 8)
		row_panel.add_child(hbox)

		var row_col := COL_GOLD if is_player else COL_WHITE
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
				c_override = COL_ALLY_BLUE if is_blue else (COL_MUTED if str(team_val) == "ffa" else COL_CRIMSON)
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
	if w.contains("shotgun") or w.contains("霰弹") or w.contains("m870"):
		return "霰弹枪"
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

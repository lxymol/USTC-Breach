class_name GameHUD
extends CanvasLayer

const MinimapScript = preload("res://scripts/ui/minimap_control.gd")
const KeybindPanelScript = preload("res://scripts/ui/keybind_panel.gd")
const LobbyPanelScript = preload("res://scripts/ui/lobby_panel.gd")
const _GameConfig := preload("res://scripts/core/game_config.gd")
## PvZ: Garden Warfare (GW2 / BFN) Inspired Multi-Skill Hero Shooter HUD & Menu System
## Designed for USTC Campus Combat with:
## - Bottom-Center: Iconic 3-slot (extensible to 4) curved/angled chamfered Ability Dock
##   driven by GameConfig.SKILL_LOADOUT_CATALOG (Grapple, Arcane Blast hero center, Extensible Slot)
## - Bottom-Left: Hexagonal USTC Defender Shield Crest + bold slanted emerald/gold/crimson HP gauge
## - Bottom-Right: Custom vector weapon silhouette + slanted magazine gauge + oversized ammo counter
## - Top-Center: Compact angled Match Score & Timer pill + lower-center PvZ:GW Vanquish Callout Banner
## - Pre-allocated 16-slot Floating World-to-Screen Damage Numbers pool (ZERO runtime allocations!)
## - Full-bleed sunlit USTC Title Screen with live 3-slot「技能装配」Loadout Strip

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

const MAX_DAMAGE_NUMBERS: int = 16

# Vibrant PvZ:GW-Inspired Hero Shooter Palette (High-Contrast against Sunlit Grass & Brick)
const COL_SLATE_DARK := Color(0.058, 0.075, 0.108, 0.92)
const COL_SLATE_MID := Color(0.095, 0.120, 0.165, 0.88)
const COL_BORDER := Color(1.0, 1.0, 1.0, 0.22)
const COL_COBALT := Color(0.11, 0.46, 0.92, 1.0)
const COL_AZURE := Color(0.24, 0.78, 0.98, 1.0)
const COL_GOLD := Color(0.96, 0.74, 0.22, 1.0)
const COL_EMERALD := Color(0.20, 0.88, 0.46, 1.0)
const COL_CRIMSON := Color(0.92, 0.25, 0.22, 1.0)
const COL_ARCANE := Color(0.72, 0.46, 1.0, 1.0)
const COL_WHITE := Color(0.97, 0.98, 1.0, 1.0)
const COL_MUTED := Color(0.72, 0.77, 0.85, 0.92)


## PvZ:GW Bottom-Left Hexagonal USTC Defender Shield Crest + Bold Slanted Vivid Health Bar
class PvZHealthGauge extends Control:
	const SLANT: float = 8.0

	var cjk_font: Font = null
	var current_hp: float = 100.0
	var trail_hp: float = 100.0
	var max_hp: float = 100.0

	func _ready() -> void:
		custom_minimum_size = Vector2(278.0, 62.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_values(cur: float, trail: float, mx: float) -> void:
		current_hp = clampf(cur, 0.0, maxf(1.0, mx))
		trail_hp = clampf(trail, 0.0, maxf(1.0, mx))
		max_hp = maxf(1.0, mx)
		queue_redraw()

	func _draw() -> void:
		var ratio := current_hp / max_hp
		var trail_ratio := trail_hp / max_hp

		# 1. Hexagonal USTC Defender Class Shield Crest on the left
		var sc := Vector2(26.0, 34.0)
		var shield := PackedVector2Array([
			sc + Vector2(0.0, -24.0),
			sc + Vector2(21.0, -14.0),
			sc + Vector2(19.0, 10.0),
			sc + Vector2(0.0, 24.0),
			sc + Vector2(-19.0, 10.0),
			sc + Vector2(-21.0, -14.0),
		])
		var shield_shadow := PackedVector2Array()
		for pt in shield:
			shield_shadow.append(pt + Vector2(1.5, 2.5))
		draw_colored_polygon(shield_shadow, Color(0.0, 0.0, 0.0, 0.45))
		draw_colored_polygon(shield, Color(0.09, 0.36, 0.80, 0.96))
		# Inner glossy chevron split
		var shield_hi := PackedVector2Array([
			sc + Vector2(0.0, -21.0),
			sc + Vector2(18.0, -12.0),
			sc + Vector2(16.0, -2.0),
			sc + Vector2(-16.0, -2.0),
			sc + Vector2(-18.0, -12.0),
		])
		draw_colored_polygon(shield_hi, Color(0.22, 0.58, 0.98, 0.45))
		# Gold rim & crisp white medical/defender emblem star inside shield
		var shield_loop := PackedVector2Array([
			shield[0], shield[1], shield[2], shield[3], shield[4], shield[5], shield[0]
		])
		draw_polyline(shield_loop, Color(0.96, 0.74, 0.22, 0.98), 2.2, true)
		# Clean crisp defender wing/star icon inside shield
		var star := PackedVector2Array([
			sc + Vector2(0.0, -11.0),
			sc + Vector2(3.5, -3.5),
			sc + Vector2(11.0, 0.0),
			sc + Vector2(3.5, 3.5),
			sc + Vector2(0.0, 11.0),
			sc + Vector2(-3.5, 3.5),
			sc + Vector2(-11.0, 0.0),
			sc + Vector2(-3.5, -3.5),
		])
		draw_colored_polygon(star, Color(0.98, 0.99, 1.0, 0.96))

		# 2. Bold Slanted PvZ:GW Health Bar extending smoothly from the shield crest
		var bx := 50.0
		var by := 32.0
		var bw := 214.0
		var bh := 18.0
		var bg_poly := _slant_quad(bx, by, bw, bh, SLANT)
		draw_colored_polygon(_slant_quad(bx + 1.5, by + 2.5, bw, bh, SLANT), Color(0.0, 0.0, 0.0, 0.50))
		draw_colored_polygon(bg_poly, Color(0.055, 0.070, 0.10, 0.88))

		# Vivid color shift: Emerald -> Solar Gold -> Pulsing Crimson
		var fill_col := Color(0.20, 0.88, 0.46, 1.0)
		if ratio <= 0.28:
			var p := 0.78 + 0.22 * sin(Time.get_ticks_msec() * 0.018)
			fill_col = Color(0.95, 0.24, 0.22, p)
		elif ratio <= 0.55:
			fill_col = Color(0.96, 0.74, 0.22, 1.0)

		var pad := 2.5
		var inner_w := bw - pad * 2.0
		var inner_h := bh - pad * 2.0

		# Damage drain white-coral trail
		var trail_w := inner_w * trail_ratio
		if trail_ratio > ratio + 0.005 and trail_w >= 1.5:
			draw_colored_polygon(
				_slant_quad(bx + pad, by + pad, trail_w, inner_h, SLANT * 0.78),
				Color(1.0, 0.88, 0.80, 0.78)
			)

		# Active vivid health fill + glossy top specular strip
		var fw := inner_w * ratio
		if fw >= 1.5:
			draw_colored_polygon(_slant_quad(bx + pad, by + pad, fw, inner_h, SLANT * 0.78), fill_col)
			draw_colored_polygon(
				_slant_quad(bx + pad + 1.2, by + pad, fw, inner_h * 0.36, SLANT * 0.30),
				Color(1.0, 1.0, 1.0, 0.28)
			)

		# Subtle 4-quarter notch dividers like PvZ:GW health chunks
		for q in range(1, 4):
			var nx := bx + pad + inner_w * (float(q) * 0.25)
			draw_line(
				Vector2(nx + SLANT * 0.78, by + pad),
				Vector2(nx, by + bh - pad),
				Color(0.04, 0.05, 0.08, 0.42),
				1.6,
				true
			)

		# Crisp bright rim around slanted health frame
		var loop := PackedVector2Array([bg_poly[0], bg_poly[1], bg_poly[2], bg_poly[3], bg_poly[0]])
		draw_polyline(loop, Color(0.92, 0.96, 1.0, 0.72), 1.6, true)

		# 3. Oversized chunky white HP numeral docked right above bar (dynamically kerned!)
		if cjk_font != null:
			var hp_str := "%d" % int(ceil(current_hp))
			var num_col := Color(0.98, 0.99, 1.0, 1.0) if ratio > 0.28 else Color(1.0, 0.40, 0.36, 1.0)
			draw_string(cjk_font, Vector2(58.0, 27.0), hp_str, HORIZONTAL_ALIGNMENT_LEFT, 100.0, 28, Color(0.0, 0.0, 0.0, 0.75))
			draw_string(cjk_font, Vector2(58.0, 25.5), hp_str, HORIZONTAL_ALIGNMENT_LEFT, 100.0, 28, num_col)
			var num_w := cjk_font.get_string_size(hp_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 28).x
			var mx_x := 58.0 + num_w + 6.0
			var mx_str := "/ %d" % int(round(max_hp))
			draw_string(cjk_font, Vector2(mx_x, 26.0), mx_str, HORIZONTAL_ALIGNMENT_LEFT, 64.0, 13, Color(0.0, 0.0, 0.0, 0.65))
			draw_string(cjk_font, Vector2(mx_x, 25.0), mx_str, HORIZONTAL_ALIGNMENT_LEFT, 64.0, 13, Color(0.84, 0.89, 0.96, 0.82))

	func _slant_quad(x: float, y: float, w: float, h: float, sl: float) -> PackedVector2Array:
		return PackedVector2Array([
			Vector2(x + sl, y),
			Vector2(x + sl + w, y),
			Vector2(x + w, y + h),
			Vector2(x, y + h),
		])


## Iconic PvZ:GW Chamfered Polygonal Extensible Ability Emblem Slot + Tilted Keycap Pill
class PvZAbilitySlotWidget extends Control:
	var slot_id: String = "grapple"
	var icon_kind: String = "grapple" # grapple | arcane_blast | extensible_slot | shield | heal | dash
	var display_name: String = "抓钩"
	var key_text: String = "E"
	var accent_color: Color = Color(0.24, 0.78, 0.98, 1.0)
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
		custom_minimum_size = Vector2(82.0, 114.0) if is_hero_center else Vector2(74.0, 114.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var badge_sz := 64.0 if is_hero_center else 56.0
		var y_lift := -8.0 if is_hero_center else 0.0
		var cx := size.x * 0.5
		var top_y := 22.0 + y_lift
		var cy := top_y + badge_sz * 0.5
		var half := badge_sz * 0.5
		var ch := 10.0 if is_hero_center else 8.5

		var usable := (not is_extensible_placeholder) and (ready_ratio >= 0.995 if max_charges <= 1 else (charges > 0))
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.009)

		# 1. Floating Micro-Tag above emblem (distance pill / 施法中 / 扩展槽)
		var tag_str := micro_tag
		if tag_str == "" and is_extensible_placeholder:
			tag_str = "扩展槽"
		if tag_str != "" and cjk_font != null:
			var tw := clampf(float(tag_str.length()) * 9.5 + 12.0, 38.0, size.x)
			var tx := cx - tw * 0.5
			var ty := top_y - 19.0
			var pill_bg := Color(0.06, 0.08, 0.12, 0.84) if not is_active else Color(accent_color.r * 0.24, accent_color.g * 0.20, accent_color.b * 0.12, 0.92)
			draw_rect(Rect2(tx, ty, tw, 15.0), pill_bg, true)
			var pill_border := accent_color if (is_active or is_locked) else Color(1.0, 1.0, 1.0, 0.22)
			draw_rect(Rect2(tx, ty, tw, 15.0), pill_border, false, 1.0)
			var tag_col := accent_color if is_active else (Color(0.97, 0.98, 1.0, 0.96) if not is_extensible_placeholder else Color(0.68, 0.74, 0.82, 0.85))
			draw_string(cjk_font, Vector2(tx, ty + 11.5), tag_str, HORIZONTAL_ALIGNMENT_CENTER, tw, 10, tag_col)

		# 2. Chamfered Octagonal Crest Polygon
		var poly := _chamfer_rect(cx - half, top_y, badge_sz, badge_sz, ch)
		var shadow_poly := PackedVector2Array()
		for pt in poly:
			shadow_poly.append(pt + Vector2(1.5, 3.0))
		draw_colored_polygon(shadow_poly, Color(0.0, 0.0, 0.0, 0.48))

		# Pulsing active halo behind hero crest when channeling or grappling
		if is_active:
			var halo_poly := _chamfer_rect(cx - half - 3.5, top_y - 3.5, badge_sz + 7.0, badge_sz + 7.0, ch + 2.0)
			draw_colored_polygon(halo_poly, Color(accent_color.r, accent_color.g, accent_color.b, 0.20 + 0.16 * pulse))

		# Backing fill
		var bg := Color(0.055, 0.072, 0.105, 0.86)
		if is_extensible_placeholder:
			bg = Color(0.05, 0.065, 0.095, 0.62)
		elif is_active:
			bg = Color(accent_color.r * 0.22, accent_color.g * 0.20, accent_color.b * 0.16, 0.94)
		elif usable:
			bg = Color(0.07, 0.095, 0.14, 0.90)
		draw_colored_polygon(poly, bg)

		# Subtle top glossy highlight band on ready abilities
		if usable and not is_extensible_placeholder:
			var hi := PackedVector2Array([
				Vector2(cx - half + ch, top_y + 2.0),
				Vector2(cx + half - ch, top_y + 2.0),
				Vector2(cx + half - 2.0, top_y + ch + 8.0),
				Vector2(cx - half + 2.0, top_y + ch + 8.0),
			])
			draw_colored_polygon(hi, Color(accent_color.r, accent_color.g, accent_color.b, 0.14 if not is_active else 0.28))

		# 3. Vertical Cooldown Fill Sweep (PvZ:GW tactile recharge overlay)
		if not is_extensible_placeholder and ready_ratio < 0.995:
			var rem := clampf(1.0 - ready_ratio, 0.0, 1.0)
			var dark_h := badge_sz * rem
			draw_rect(Rect2(cx - half + 3.0, top_y + 3.0, badge_sz - 6.0, maxf(0.0, dark_h - 3.0)), Color(0.02, 0.03, 0.05, 0.56), true)
			# Crisp glowing recharge water-line
			var line_y := top_y + dark_h
			if line_y > top_y + 4.0 and line_y < top_y + badge_sz - 4.0:
				draw_line(Vector2(cx - half + 4.0, line_y), Vector2(cx + half - 4.0, line_y), Color(accent_color.r, accent_color.g, accent_color.b, 0.85), 1.6, true)

		# 4. Crisp Vector Icon inside emblem
		var icon_c := Vector2(cx, cy - (2.0 if max_charges > 1 else 0.0))
		var icon_col := accent_color if (is_active or is_locked) else (Color(0.97, 0.98, 1.0, 0.96) if usable else Color(0.62, 0.67, 0.75, 0.55))
		if is_extensible_placeholder or icon_kind in ["plus", "extensible", "extensible_slot"]:
			_draw_extensible_icon(icon_c, Color(0.66, 0.74, 0.84, 0.68))
		elif icon_kind == "grapple":
			_draw_grapple_icon(icon_c, icon_col)
		elif icon_kind in ["arcane", "arcane_blast", "demolition_bomb"]:
			_draw_arcane_icon(icon_c, icon_col, is_active)
		else:
			_draw_generic_skill_icon(icon_c, icon_col)

		# 5. Live Cooldown Seconds Readout (PvZ:GW crisp numeric timer when recharging & 0 charges)
		if not is_extensible_placeholder and cooldown_seconds > 0.08 and (max_charges <= 1 or charges <= 0) and cjk_font != null:
			var cd_txt := "%.1f" % cooldown_seconds
			draw_string(cjk_font, Vector2(cx - half, cy + 7.0), cd_txt, HORIZONTAL_ALIGNMENT_CENTER, badge_sz, 16, Color(0.0, 0.0, 0.0, 0.88))
			draw_string(cjk_font, Vector2(cx - half, cy + 6.0), cd_txt, HORIZONTAL_ALIGNMENT_CENTER, badge_sz, 16, Color(1.0, 0.95, 0.78, 0.98))

		# 6. Multi-Charge Pips (only for multi-charge abilities like Arcane Blast)
		if max_charges > 1 and not is_extensible_placeholder:
			var pip_w := 16.0 if is_hero_center else 13.0
			var pip_gap := 4.0
			var tot_w := float(max_charges) * pip_w + float(max_charges - 1) * pip_gap
			var px := cx - tot_w * 0.5
			var py := top_y + badge_sz - 9.0
			for i in range(max_charges):
				var p_col := accent_color if i < charges else Color(1.0, 1.0, 1.0, 0.20)
				draw_rect(Rect2(px + float(i) * (pip_w + pip_gap), py, pip_w, 3.5), p_col, true)

		# 7. Crisp Polygonal Rim Border (bright white/gold/azure based on state)
		var rim_col := Color(1.0, 1.0, 1.0, 0.22)
		var rim_w := 1.4
		if is_extensible_placeholder:
			rim_col = Color(0.68, 0.76, 0.86, 0.34)
			rim_w = 1.2
		elif is_active:
			rim_col = accent_color
			rim_w = 2.6
		elif is_locked or usable:
			rim_col = accent_color.lerp(Color.WHITE, 0.35) if is_locked else Color(accent_color.r, accent_color.g, accent_color.b, 0.80)
			rim_w = 2.0
		var loop := PackedVector2Array()
		for pt in poly:
			loop.append(pt)
		loop.append(poly[0])
		draw_polyline(loop, rim_col, rim_w, true)

		# 8. Bold Tilted/Beveled Keycap Pill docked directly below crest
		var kw := maxf(28.0, float(key_text.length()) * 7.5 + 12.0)
		var kh := 19.0
		var kx := cx - kw * 0.5
		var ky := top_y + badge_sz + 6.0
		var sl := 3.5
		var cap := PackedVector2Array([
			Vector2(kx + sl, ky),
			Vector2(kx + sl + kw, ky),
			Vector2(kx + kw, ky + kh),
			Vector2(kx, ky + kh),
		])
		var cap_bg := accent_color if is_active else (Color(0.06, 0.08, 0.12, 0.72) if is_extensible_placeholder else Color(0.08, 0.105, 0.15, 0.92))
		draw_colored_polygon(cap, cap_bg)
		var cap_loop := PackedVector2Array([cap[0], cap[1], cap[2], cap[3], cap[0]])
		draw_polyline(cap_loop, Color.WHITE if is_active else (Color(1.0, 1.0, 1.0, 0.25) if is_extensible_placeholder else Color(0.90, 0.95, 1.0, 0.55)), 1.2, true)
		if cjk_font != null:
			var kcol := Color(0.05, 0.06, 0.09, 1.0) if is_active else (Color(0.68, 0.74, 0.82, 0.78) if is_extensible_placeholder else Color(0.97, 0.98, 1.0, 0.98))
			draw_string(cjk_font, Vector2(kx + 1.5, ky + 13.8), key_text, HORIZONTAL_ALIGNMENT_CENTER, kw, 11, kcol)

	func _chamfer_rect(x: float, y: float, w: float, h: float, c: float) -> PackedVector2Array:
		return PackedVector2Array([
			Vector2(x + c, y),
			Vector2(x + w - c, y),
			Vector2(x + w, y + c),
			Vector2(x + w, y + h - c),
			Vector2(x + w - c, y + h),
			Vector2(x + c, y + h),
			Vector2(x, y + h - c),
			Vector2(x, y + c),
		])

	func _draw_grapple_icon(c: Vector2, col: Color) -> void:
		var base := c + Vector2(-10.0, 12.0)
		var hub := c + Vector2(3.5, -3.0)
		var tip := c + Vector2(12.0, -12.0)
		draw_arc(base, 3.2, 0.0, TAU, 14, col, 2.0, true)
		draw_line(base + Vector2(2.4, -2.4), tip, col, 2.3, true)
		draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-5.8, 1.8), tip + Vector2(-1.8, 5.8)]), col)
		draw_polyline(PackedVector2Array([hub, hub + Vector2(-8.0, -4.5), hub + Vector2(-11.0, -11.0), hub + Vector2(-5.5, -9.8)]), col, 2.1, true)
		draw_polyline(PackedVector2Array([hub, hub + Vector2(4.5, 8.0), hub + Vector2(11.0, 11.0), hub + Vector2(9.8, 5.5)]), col, 2.1, true)

	func _draw_arcane_icon(c: Vector2, col: Color, active_glow: bool) -> void:
		var r1 := 14.5 if is_hero_center else 12.5
		if active_glow:
			draw_circle(c, r1 * 0.72, Color(col.r, col.g, col.b, 0.24))
		draw_polyline(PackedVector2Array([
			c + Vector2(0.0, -r1), c + Vector2(r1, 0.0), c + Vector2(0.0, r1), c + Vector2(-r1, 0.0), c + Vector2(0.0, -r1)
		]), col, 2.0, true)
		var r2 := r1 * 0.68
		draw_polyline(PackedVector2Array([
			c + Vector2(-r2, -r2), c + Vector2(r2, -r2), c + Vector2(r2, r2), c + Vector2(-r2, r2), c + Vector2(-r2, -r2)
		]), Color(col.r, col.g, col.b, col.a * 0.72), 1.5, true)
		for dir: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			draw_line(c + dir * (r1 + 1.5), c + dir * (r1 + 5.0), col, 1.8, true)
		draw_circle(c, 4.0, col)
		draw_circle(c, 2.0, Color(1.0, 0.99, 0.94, 0.98))

	func _draw_extensible_icon(c: Vector2, col: Color) -> void:
		# Clean future-loadout "+" socket emblem inside octagonal inner ring
		draw_arc(c, 13.5, 0.0, TAU, 8, Color(col.r, col.g, col.b, 0.45), 1.3, true)
		draw_line(c + Vector2(-7.5, 0.0), c + Vector2(7.5, 0.0), col, 2.2, true)
		draw_line(c + Vector2(0.0, -7.5), c + Vector2(0.0, 7.5), col, 2.2, true)

	func _draw_generic_skill_icon(c: Vector2, col: Color) -> void:
		draw_arc(c, 12.0, 0.0, TAU, 6, col, 2.0, true)
		draw_circle(c, 4.0, col)


## PvZ:GW Bottom-Right Vector Weapon Silhouette + Slanted Magazine Ammo Gauge
class PvZWeaponGauge extends Control:
	const SLANT: float = 8.0

	var weapon_id: String = "rifle" # rifle | shotgun | arcane
	var mag_ratio: float = 1.0
	var is_skill_mode: bool = false
	var is_low: bool = false
	var is_empty: bool = false

	func _ready() -> void:
		custom_minimum_size = Vector2(210.0, 44.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_state(w_id: String, ratio: float, skill_mode: bool, low: bool, empty: bool) -> void:
		weapon_id = w_id
		mag_ratio = clampf(ratio, 0.0, 1.0)
		is_skill_mode = skill_mode
		is_low = low
		is_empty = empty
		queue_redraw()

	func _draw() -> void:
		if size.x < 40.0 or size.y < 20.0:
			return
		# 1. Crisp Stylized Weapon Silhouette Icon on upper-right
		var icon_col := Color(0.96, 0.74, 0.22, 0.96) if is_skill_mode else Color(0.95, 0.97, 1.0, 0.92)
		var ic := Vector2(size.x - 42.0, 14.0)
		if is_skill_mode:
			_draw_arcane_orb_silhouette(ic, icon_col)
		elif weapon_id == "shotgun":
			_draw_shotgun_silhouette(ic, icon_col)
		else:
			_draw_rifle_silhouette(ic, icon_col)

		# 2. Slanted Magazine Ammo Gauge Bar spanning bottom
		var bx := 12.0
		var by := 29.0
		var bw := size.x - 22.0
		var bh := 12.0
		var bg := _slant_quad(bx, by, bw, bh, -SLANT)
		draw_colored_polygon(_slant_quad(bx + 1.5, by + 2.0, bw, bh, -SLANT), Color(0.0, 0.0, 0.0, 0.45))
		draw_colored_polygon(bg, Color(0.055, 0.072, 0.105, 0.88))

		var fill_col := Color(0.24, 0.78, 0.98, 0.96)
		if is_skill_mode:
			fill_col = Color(0.96, 0.74, 0.22, 0.98)
		elif is_empty:
			fill_col = Color(0.95, 0.25, 0.22, 0.96)
		elif is_low:
			fill_col = Color(0.96, 0.62, 0.18, 0.96)

		var pad := 2.0
		var iw := bw - pad * 2.0
		var ih := bh - pad * 2.0
		var fw := iw * mag_ratio
		if fw >= 1.5:
			# Right-aligned drain toward weapon silhouette (classic shooter feel!)
			var fx := bx + pad + (iw - fw)
			draw_colored_polygon(_slant_quad(fx, by + pad, fw, ih, -SLANT * 0.75), fill_col)
			draw_colored_polygon(_slant_quad(fx, by + pad, fw, ih * 0.36, -SLANT * 0.28), Color(1.0, 1.0, 1.0, 0.28))

		var loop := PackedVector2Array([bg[0], bg[1], bg[2], bg[3], bg[0]])
		draw_polyline(loop, Color(0.92, 0.96, 1.0, 0.65), 1.4, true)

	func _slant_quad(x: float, y: float, w: float, h: float, sl: float) -> PackedVector2Array:
		return PackedVector2Array([
			Vector2(x + sl, y),
			Vector2(x + sl + w, y),
			Vector2(x + w, y + h),
			Vector2(x, y + h),
		])

	func _draw_rifle_silhouette(c: Vector2, col: Color) -> void:
		# Sleek QBZ-191 tactical carbine silhouette facing left
		var body := PackedVector2Array([
			c + Vector2(-34.0, -2.0), c + Vector2(22.0, -2.0), c + Vector2(30.0, -4.0),
			c + Vector2(32.0, 5.0), c + Vector2(18.0, 4.0), c + Vector2(12.0, 4.0),
			c + Vector2(8.0, 11.0), c + Vector2(3.0, 11.0), c + Vector2(5.0, 4.0),
			c + Vector2(-4.0, 4.0), c + Vector2(-7.0, 12.0), c + Vector2(-13.0, 11.0),
			c + Vector2(-10.0, 3.0), c + Vector2(-24.0, 3.0), c + Vector2(-24.0, 0.5),
			c + Vector2(-34.0, 0.5),
		])
		draw_colored_polygon(body, col)
		# Low-profile reflex optic silhouette on top rail
		draw_rect(Rect2(c.x - 4.0, c.y - 6.0, 10.0, 3.5), col, true)

	func _draw_shotgun_silhouette(c: Vector2, col: Color) -> void:
		# Sleek M870 tactical shotgun silhouette facing left
		var body := PackedVector2Array([
			c + Vector2(-36.0, -2.5), c + Vector2(14.0, -2.5), c + Vector2(32.0, 2.5),
			c + Vector2(32.0, 8.5), c + Vector2(16.0, 5.0), c + Vector2(6.0, 3.0),
			c + Vector2(-12.0, 3.0), c + Vector2(-12.0, 4.5), c + Vector2(-26.0, 4.5),
			c + Vector2(-26.0, 1.0), c + Vector2(-36.0, 1.0),
		])
		draw_colored_polygon(body, col)
		draw_rect(Rect2(c.x - 2.0, c.y - 5.5, 9.0, 3.0), col, true)

	func _draw_arcane_orb_silhouette(c: Vector2, col: Color) -> void:
		draw_arc(c, 9.5, 0.0, TAU, 20, col, 1.8, true)
		draw_circle(c, 4.5, col)
		for dir: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
			draw_line(c + dir * 11.0, c + dir * 15.0, col, 1.6, true)


## Center Tactical Reticle (Dynamic Hip-Fire, Reflex ADS Dot, Rotating Gold/Violet Arcane Sigil,
## Grapple Diamond, Hitmarker X, Directional Damage Arc & Wind Speed-Lines)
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
			arcane_sigil_angle = fmod(arcane_sigil_angle + delta * lerpf(0.72, 1.82, arcane_focus_blend), TAU)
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
			draw_line(p0, p1, Color(0.95, 0.98, 1.0, alpha), 1.3 + speedline_intensity * 1.0, true)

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
			var p0 := c + dir * gap
			var p1 := c + dir * (gap + arm)
			draw_line(p0, p1, outline, 3.2, true)
			draw_line(p0, p1, col, 1.6, true)

	func _draw_skill_crosshair(c: Vector2) -> void:
		var f := arcane_focus_blend
		var outer_r := lerpf(28.0, 17.5, f)
		var inner_r := lerpf(17.0, 10.0, f)
		var has_charge := skill_charges > 0
		var col_main := Color(0.96, 0.98, 1.0, 0.94) if has_charge else Color(0.92, 0.26, 0.22, 0.86)
		var col_gold := Color(0.96, 0.74, 0.22, 0.98) if has_charge else Color(0.92, 0.26, 0.22, 0.80)
		var col_violet := Color(0.72, 0.48, 1.0, 0.82) if has_charge else Color(0.85, 0.26, 0.24, 0.65)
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
		draw_polyline(pts, col_violet.lerp(col_gold, f), 1.35, true)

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

	func _draw_grapple_diamond(c: Vector2) -> void:
		if is_skill_mode or (is_ads and not grapple_pulling):
			return
		if not grapple_locked and not grapple_pulling:
			return
		var col := Color(0.96, 0.74, 0.22, 0.98) if grapple_pulling else Color(0.32, 0.84, 1.0, 0.96)
		var r := 16.0 if grapple_pulling else 21.0
		var pts := PackedVector2Array([
			c + Vector2(0.0, -r), c + Vector2(r, 0.0), c + Vector2(0.0, r), c + Vector2(-r, 0.0), c + Vector2(0.0, -r),
		])
		draw_polyline(pts, Color(0.0, 0.0, 0.0, 0.68), 3.2, true)
		draw_polyline(pts, col, 1.7, true)
		if cjk_font != null:
			var txt := "牵引中 · %s脱钩" % key_jump if grapple_pulling else "%.0fm [%s]" % [grapple_distance, key_grapple]
			var tp := c + Vector2(-75.0, -r - 8.0)
			draw_string(cjk_font, tp + Vector2(0.0, 1.0), txt, HORIZONTAL_ALIGNMENT_CENTER, 150.0, 11, Color(0.0, 0.0, 0.0, 0.82))
			draw_string(cjk_font, tp, txt, HORIZONTAL_ALIGNMENT_CENTER, 150.0, 11, col)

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
			var local_x := to_src.dot(right)
			var local_y := -to_src.dot(fwd)
			var angle := atan2(local_y, local_x)
			var t := clampf(float(entry["timer"]) / float(entry["duration"]), 0.0, 1.0)
			var span := 0.34
			var col := Color(0.94, 0.24, 0.22, t * 0.92)
			draw_arc(c, arc_r, angle - span, angle + span, 20, col, 5.8, true)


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

# Selector button groups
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
var _lobby_panel: LobbyPanelScript = null
var _singleplayer_view: VBoxContainer = null
var _menu_tab_buttons: Dictionary = {}
var _active_menu_tab: String = "single" # "single" | "host" | "join"
var _quick_window_btn: Button = null
var _quick_mute_btn: Button = null
var _pause_window_btn: Button = null
var _pause_menu_btn: Button = null
var _is_windowed_mode: bool = true
var _is_muted_state: bool = false

# Active combat HUD widgets
var _reticle: TacticalReticleLayer = null
var _minimap: MinimapScript = null
var _damage_vignette: ColorRect = null
var _debris_banner: PanelContainer = null
var _debris_banner_label: Label = null
var _skill_banner: PanelContainer = null
var _skill_banner_label: Label = null

# PvZ:GW Vanquish Callout Banner (lower-center)
var _vanquish_banner: PanelContainer = null
var _vanquish_title_label: Label = null
var _vanquish_points_label: Label = null
var _vanquish_timer: float = 0.0
var _vanquish_duration: float = 1.85

# Pre-allocated 16-slot Floating World-to-Screen Damage Numbers Pool (ZERO runtime allocations!)
var _damage_num_layer: Control = null
var _damage_num_pool: Array[Dictionary] = []
var _damage_num_cursor: int = 0

var _death_overlay: Control = null
var _death_killer_label: Label = null
var _death_keycap_label: Label = null
var _death_prompt_label: Label = null
var _death_timer_label: Label = null
var _death_cd_bar: ProgressBar = null

var _menu_controls_box: HBoxContainer = null
var _menu_loadout_box: HBoxContainer = null
var _menu_loadout_hint: Label = null
var _scoreboard_title_label: Label = null

# Top-Center Angled Match Score & Timer Pill + Corner FPS
var _score_left_label: Label = null
var _score_sep_label: Label = null
var _score_right_label: Label = null
var _score_target_label: Label = null
var _timer_label: Label = null
var _fps_label: Label = null
var _ping_label: Label = null
var _killfeed_box: VBoxContainer = null

# Bottom-Left PvZ:GW Shield + Slanted Health Cluster
var _hp_gauge: PvZHealthGauge = null
var _location_label: Label = null
var _camera_badge_label: Label = null
var _sprint_label: Label = null

# Bottom-Center Data-Driven Extensible Ability Dock (3+ slots!)
var _ability_dock_row: HBoxContainer = null
var _ability_slot_defs: Array[Dictionary] = []
var _ability_widgets: Dictionary = {} # slot_id -> PvZAbilitySlotWidget
var _grapple_tile: PvZAbilitySlotWidget = null
var _skill_tile: PvZAbilitySlotWidget = null

# Bottom-Right PvZ:GW Weapon Silhouette + Slanted Ammo Gauge Cluster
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


func _get_net() -> Node:
	return get_node_or_null("/root/NetworkManager")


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
	# Smooth HP damage trail & shield gauge redraw
	var prev_trail := _hp_trail
	_hp_trail = lerpf(_hp_trail, _current_hp, clampf(delta * 4.5, 0.0, 1.0))
	if _hp_gauge != null and (absf(_hp_trail - prev_trail) > 0.04 or _current_hp <= 28.0):
		_hp_gauge.set_values(_current_hp, _hp_trail, _max_hp)

	# Keep hero arcane badge halo subtly pulsing when equipped
	if _is_skill_equipped and _skill_tile != null and _skill_tile.is_visible_in_tree():
		_skill_tile.queue_redraw()

	var low_hp_pulse := 0.0
	if _in_match and _current_hp > 0.0 and _current_hp < 30.0:
		low_hp_pulse = (0.14 + 0.07 * sin(Time.get_ticks_msec() * 0.008)) * (1.0 - _current_hp / 30.0)
	_vignette_alpha = maxf(_vignette_alpha - delta * 1.4, 0.0)
	if _damage_vignette != null:
		_damage_vignette.color = Color(0.80, 0.08, 0.06, clampf(maxf(_vignette_alpha, low_hp_pulse), 0.0, 0.46))

	# Debris crush alert banner timer
	if _debris_banner_timer > 0.0:
		_debris_banner_timer = maxf(_debris_banner_timer - delta, 0.0)
		if _debris_banner != null:
			_debris_banner.visible = _debris_banner_timer > 0.0
			_debris_banner.modulate.a = clampf(_debris_banner_timer * 2.2, 0.0, 1.0)

	# PvZ:GW Vanquish Callout Banner bounce & fade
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

	# Update pre-allocated Floating World-to-Screen Damage Numbers (ZERO allocations!)
	_update_damage_number_pool(delta)

	# Reload progress bar animation
	if _is_reloading and _reload_bar != null:
		_reload_elapsed += delta
		_reload_bar.value = clampf(_reload_elapsed / maxf(0.1, _reload_duration), 0.0, 1.0) * 100.0

	# Lower-third death band countdown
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

	# Live FPS & Multiplayer Ping counter (4 Hz)
	_fps_accum_time += delta
	if _fps_accum_time >= 0.25:
		_fps_accum_time = 0.0
		if _fps_label != null:
			_fps_label.text = "%d FPS" % Engine.get_frames_per_second()
		_refresh_ping_badge()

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
# Public API for main.gd & Automated QA (100% Preserved + New Multi-Skill Hooks)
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
	_hide_all_damage_numbers()
	var nm := _get_net()
	if nm != null and bool(nm.call("is_multiplayer")):
		select_menu_tab("host" if bool(nm.call("is_host")) else "join")
	else:
		select_menu_tab(_active_menu_tab)
	_refresh_dynamic_key_labels()
	_refresh_quick_toggles()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func show_multiplayer_lobby() -> void:
	var nm := _get_net()
	if nm != null and bool(nm.call("is_client")):
		_active_menu_tab = "join"
	else:
		_active_menu_tab = "host"
	show_main_menu()


func select_menu_tab(tab_key: String) -> void:
	var normalized := tab_key if tab_key in ["single", "host", "join"] else "single"
	_active_menu_tab = normalized
	_refresh_tab_group(_menu_tab_buttons, normalized)
	if _singleplayer_view != null:
		_singleplayer_view.visible = (normalized == "single")
	if _lobby_panel != null:
		_lobby_panel.visible = (normalized != "single")
		if normalized == "single":
			_lobby_panel.stop_discovery_if_running()
		else:
			_lobby_panel.set_active_tab(normalized)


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
	_scoreboard_root.visible = false
	if not paused and _keybind_panel != null:
		_keybind_panel.close_panel()
	if paused:
		_refresh_quick_toggles()
		if _pause_menu_btn != null:
			var nm := _get_net()
			var is_mp := nm != null and bool(nm.call("is_multiplayer"))
			_pause_menu_btn.text = "断开返回大厅" if is_mp else "返回主菜单"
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


## Dynamically updates the bottom-center ability dock & Title Screen loadout strip (2-4 skills!).
func set_skill_loadout(slot_defs: Array) -> void:
	var parsed: Array[Dictionary] = []
	for item in slot_defs:
		if item is Dictionary:
			parsed.append((item as Dictionary).duplicate(true))
	if parsed.is_empty():
		return
	_ability_slot_defs = parsed
	_rebuild_ability_dock()
	_rebuild_menu_loadout_strip()
	_refresh_dynamic_key_labels()


## Spawns a pooled floating world-space damage number (ZERO runtime allocations!).
func spawn_damage_number(world_pos: Vector3, amount: float, is_headshot: bool = false, is_crush: bool = false) -> void:
	if _damage_num_pool.is_empty() or amount <= 0.5:
		return
	var slot: Dictionary = _damage_num_pool[_damage_num_cursor]
	_damage_num_cursor = (_damage_num_cursor + 1) % _damage_num_pool.size()
	var lbl := slot["label"] as Label
	if not is_instance_valid(lbl):
		return
	var dmg_int := int(round(amount))
	if is_crush:
		lbl.text = "%d 碎块!" % dmg_int
		lbl.add_theme_font_size_override("font_size", 22)
		lbl.add_theme_color_override("font_color", COL_CRIMSON)
	elif is_headshot:
		lbl.text = "%d!" % dmg_int
		lbl.add_theme_font_size_override("font_size", 24)
		lbl.add_theme_color_override("font_color", COL_GOLD)
	else:
		lbl.text = "%d" % dmg_int
		lbl.add_theme_font_size_override("font_size", 18)
		lbl.add_theme_color_override("font_color", COL_WHITE)
	slot["active"] = true
	slot["age"] = 0.0
	slot["duration"] = 0.92 if (is_headshot or is_crush) else 0.76
	slot["world_pos"] = world_pos + Vector3(0.0, 0.25, 0.0)
	slot["drift_x"] = randf_range(-26.0, 26.0)
	slot["rise_px"] = 68.0 if (is_headshot or is_crush) else 52.0
	slot["is_big"] = is_headshot or is_crush
	lbl.scale = Vector2(1.25, 1.25) if (is_headshot or is_crush) else Vector2.ONE
	lbl.modulate.a = 1.0
	lbl.visible = false # Positioned cleanly on next _update_damage_number_pool pass


## Triggers the energetic PvZ:GW lower-center Vanquish / Milestone callout banner.
func show_vanquish_callout(headline: String, points_text: String = "+100", accent: Color = COL_GOLD) -> void:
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
	_in_match = false
	_is_paused = false
	_menu_root.visible = false
	_combat_root.visible = false
	_scoreboard_root.visible = false
	_pause_root.visible = false
	_result_root.visible = true
	_hide_all_damage_numbers()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	var player_won := bool(summary.get("player_won", winner_team == _GameConfig.TEAM_DEFENDERS))
	var mode_zh := "小队攻防" if str(summary.get("mode", _selected_mode)) == "tdm" else "单人混战"
	if _result_title_label != null:
		_result_title_label.text = "胜利" if player_won else "败北"
		_result_title_label.add_theme_color_override("font_color", COL_GOLD if player_won else COL_CRIMSON)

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
			_grapple_tile.cooldown_seconds = cd_rem * float(_GameConfig.GRAPPLE.get("cooldown", 1.6))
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
	if data.has("ping_ms") and _ping_label != null and _ping_label.visible:
		var p_ms := int(data["ping_ms"])
		_ping_label.text = "Ping: %d ms" % p_ms
		_ping_label.add_theme_color_override("font_color", COL_EMERALD if p_ms < 60 else (COL_GOLD if p_ms < 140 else COL_CRIMSON))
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
		"combat_visible": _combat_root.visible if _combat_root != null else false,
		"skill_equipped": _is_skill_equipped,
		"skill_charges": _skill_charges,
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
	}


func push_killfeed(killer_name: String, victim_name: String, weapon_label: String, is_headshot: bool = false, is_crush: bool = false) -> void:
	if _killfeed_box == null:
		return
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.055, 0.072, 0.105, 0.78)
	sb.border_color = COL_GOLD if (is_crush or is_headshot) else COL_CRIMSON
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
	k_lbl.add_theme_color_override("font_color", COL_AZURE if killer_name.contains("科大") else COL_WHITE)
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
		_score_left_label.text = "蓝 %d" % left_v
		_score_left_label.add_theme_color_override("font_color", COL_AZURE)
		_score_sep_label.text = ":"
		_score_right_label.text = "%d 红" % right_v
		_score_right_label.add_theme_color_override("font_color", COL_CRIMSON)
		_score_target_label.text = "/ %d" % _selected_target_kills
		_score_target_label.visible = true
	else:
		_score_left_label.text = "击杀 %d" % left_v
		_score_left_label.add_theme_color_override("font_color", COL_GOLD)
		_score_sep_label.text = "/"
		_score_right_label.text = "%d" % _selected_target_kills
		_score_right_label.add_theme_color_override("font_color", COL_MUTED)
		_score_target_label.visible = false


func _on_player_health_changed(current_hp: float, max_hp: float) -> void:
	if current_hp < _current_hp - 0.5:
		_vignette_alpha = minf(_vignette_alpha + clampf((_current_hp - current_hp) / 60.0, 0.14, 0.42), 0.46)
	_current_hp = clampf(current_hp, 0.0, maxf(1.0, max_hp))
	_max_hp = maxf(1.0, max_hp)
	if _hp_gauge != null:
		_hp_gauge.set_values(_current_hp, _hp_trail, _max_hp)


func _on_player_died(killer_name: String, weapon_id: String) -> void:
	_is_player_dead = true
	_death_elapsed = 0.0
	_respawn_timer = _GameConfig.RESPAWN_DELAY
	_last_killer_name = killer_name
	_last_kill_source = weapon_id
	_vanquish_timer = 0.0
	if _vanquish_banner != null:
		_vanquish_banner.visible = false
	_hide_all_damage_numbers()
	_refresh_death_overlay()


func _on_player_respawned(_player: Variant) -> void:
	_is_player_dead = false
	_respawn_timer = 0.0
	_death_elapsed = 0.0
	if _death_overlay != null:
		_death_overlay.visible = false
	_hp_trail = _max_hp
	if _hp_gauge != null:
		_hp_gauge.set_values(_current_hp, _hp_trail, _max_hp)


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
		_camera_badge_label.text = ("[%s] 第三人称" if is_third_person else "[%s] 第一人称") % k_cam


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
		_reticle.hitmarker_label = "爆头击败" if is_headshot else "击败"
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


func _on_actor_damaged(victim: Variant, amount: float, hit_pos: Vector3, source: Variant, weapon_id: String, is_headshot: bool) -> void:
	if not _in_match:
		return
	var is_player_attacker := false
	if source is String:
		var ss := str(source).to_lower()
		is_player_attacker = ss == "player" or ss.contains("科大")
	elif is_instance_valid(source) and source is Node:
		is_player_attacker = (source as Node).is_in_group("player")
	if not is_player_attacker:
		return
	# Never float player's own self-damage tick over their own face
	if is_instance_valid(victim) and victim is Node and (victim as Node).is_in_group("player"):
		return
	var w_low := weapon_id.to_lower()
	var is_crush := w_low.contains("debris") or w_low.contains("crush")
	spawn_damage_number(hit_pos, amount, is_headshot, is_crush)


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
	var is_player_kill := killer_name.contains("科大") or killer_name.to_lower() == "player"
	if is_player_kill:
		if is_debris_crush:
			show_vanquish_callout("碎块砸杀 · %s!" % victim_name, "+150", COL_CRIMSON)
			show_debris_crush_banner("建筑碎块砸杀 · %s" % victim_name)
			if _reticle != null:
				_reticle.hitmarker_timer = 0.30
				_reticle.hitmarker_color = COL_GOLD
				_reticle.hitmarker_scale = 1.38
				_reticle.hitmarker_label = "碎块砸杀"
		elif is_headshot:
			show_vanquish_callout("爆头击败 · %s!" % victim_name, "+125", COL_GOLD)
		else:
			show_vanquish_callout("击败 %s" % victim_name, "+100", COL_AZURE)
	if _killfeed_items.is_empty():
		push_killfeed(killer_name, victim_name, weapon_id, is_headshot, is_debris_crush)


func _on_debris_crush_impact(victim: Variant, _debris: Variant, damage: float, impact_pos: Vector3, attacker: Variant) -> void:
	if is_instance_valid(victim) and victim is Node and (victim as Node).is_in_group("player"):
		show_debris_crush_banner("建筑碎块撞击 · -%d" % int(round(damage)))
		_vignette_alpha = 0.44
	elif is_instance_valid(attacker) and attacker is Node and (attacker as Node).is_in_group("player"):
		show_debris_crush_banner("建筑碎块命中敌方 · +%d" % int(round(damage)))
		spawn_damage_number(impact_pos, damage, false, true)
		if _reticle != null:
			_reticle.hitmarker_timer = 0.24
			_reticle.hitmarker_color = COL_GOLD
			_reticle.hitmarker_scale = 1.24
			_reticle.hitmarker_label = "碎块重击"


func _on_building_collapsed(_bid: String, _wing_id: String, _center: Vector3, _intensity: float) -> void:
	if _in_match:
		show_vanquish_callout("楼翼坍塌!", "+200", COL_GOLD)


func _on_building_collapsed_directional(_bid: String, _wing_id: String, _center: Vector3, _dir: Vector3, _intensity: float) -> void:
	if _in_match:
		show_vanquish_callout("楼翼定向坍塌!", "+200", COL_GOLD)


func _on_blocks_destroyed(_bid: String, count: int, _center: Vector3, _mat: String) -> void:
	_destroyed_blocks_total += count


# ---------------------------------------------------------------------------
# Data-Driven Skill Loadout Loader (GameConfig.SKILL_LOADOUT_CATALOG + fallback)
# ---------------------------------------------------------------------------
func _load_skill_loadout_defs() -> Array[Dictionary]:
	var fallback_list: Array[Dictionary] = [
		{
			"id": "grapple",
			"display_name": "立体抓钩",
			"short_name": "抓钩",
			"category": "位移",
			"icon": "grapple",
			"action": "grapple",
			"default_key": "E",
			"cooldown": float(_GameConfig.GRAPPLE.get("cooldown", 1.6)),
			"max_charges": 1,
			"hero_slot": false,
			"accent_color": COL_AZURE,
			"unlocked": true,
			"coming_soon": false,
			"description": "46米编织钢索锚钩，自动跃顶并防卡死",
		},
		{
			"id": "arcane_blast",
			"display_name": "量子奥术爆破",
			"short_name": "奥术爆破",
			"category": "主技能",
			"icon": "arcane",
			"action": "skill_toggle",
			"default_key": "Q",
			"cooldown": float(_GameConfig.BOMB_SKILL.get("cooldown", 7.0)),
			"max_charges": int(_GameConfig.BOMB_SKILL.get("max_charges", 2)),
			"hero_slot": true,
			"accent_color": COL_GOLD,
			"unlocked": true,
			"coming_soon": false,
			"description": "双手凝聚奥术能量球，精准3.8m外科手术式破墙断柱",
		},
		{
			"id": "extensible_slot",
			"display_name": "自选技能槽",
			"short_name": "扩展槽",
			"category": "扩展",
			"icon": "plus",
			"action": "",
			"default_key": "3",
			"cooldown": 0.0,
			"max_charges": 0,
			"hero_slot": false,
			"accent_color": Color(0.64, 0.72, 0.84, 1.0),
			"unlocked": false,
			"coming_soon": true,
			"subtitle": "敬请期待",
			"description": "预留第三自选战术技能位，支持后续自由装配技能",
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
		var coming_soon := bool(src.get("coming_soon", not bool(src.get("unlocked", true))))
		var acc_v: Variant = src.get("accent_color", src.get("accent", COL_GOLD if sid == "arcane_blast" else COL_AZURE))
		var acc_col: Color = acc_v as Color if acc_v is Color else COL_AZURE
		var is_center := bool(src.get("hero_slot", src.get("hero_center", idx == 1 and raw_entries.size() == 3)))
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
			"subtitle": str(src.get("subtitle", "敬请期待" if coming_soon else "已装配")),
			"description": str(src.get("description", "")),
			"hero_center": is_center,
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
# 1. TITLE SCREEN WITH PVZ:GW SKILL LOADOUT STRIP (Sunlit 3D Campus Showcase)
# ---------------------------------------------------------------------------
func _build_main_menu() -> void:
	_menu_root = Control.new()
	_menu_root.name = "MainMenuOverlay"
	_menu_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu_root.mouse_filter = Control.MOUSE_FILTER_PASS
	_root.add_child(_menu_root)

	# Full-height soft left scrim leaving sunlit 3D USTC campus 100% open on right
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
		[0.0, 0.55, 0.82, 1.0],
		[
			Color(0.04, 0.055, 0.085, 0.86),
			Color(0.04, 0.055, 0.085, 0.62),
			Color(0.04, 0.055, 0.085, 0.20),
			Color(0.04, 0.055, 0.085, 0.0),
		]
	)
	_menu_root.add_child(left_scrim)

	var bot_scrim := TextureRect.new()
	bot_scrim.anchor_left = 0.0
	bot_scrim.anchor_right = 1.0
	bot_scrim.anchor_top = 0.86
	bot_scrim.anchor_bottom = 1.0
	bot_scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bot_scrim.stretch_mode = TextureRect.STRETCH_SCALE
	bot_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bot_scrim.texture = _make_linear_scrim(
		Vector2(0.5, 1.0),
		Vector2(0.5, 0.0),
		[0.0, 0.55, 1.0],
		[
			Color(0.035, 0.048, 0.075, 0.72),
			Color(0.035, 0.048, 0.075, 0.26),
			Color(0.035, 0.048, 0.075, 0.0),
		]
	)
	_menu_root.add_child(bot_scrim)

	# Left Hero Navigation & Loadout Column
	var col := VBoxContainer.new()
	col.anchor_left = 0.0
	col.anchor_right = 0.0
	col.anchor_top = 0.0
	col.anchor_bottom = 1.0
	col.offset_left = 48.0
	col.offset_right = 516.0
	col.offset_top = 34.0
	col.offset_bottom = -52.0
	col.add_theme_constant_override("separation", 10)
	_menu_root.add_child(col)

	# Subtle Top-Right Dual-Window Testing Quick Controls (Window/Fullscreen & Quick Mute)
	var quick_bar := HBoxContainer.new()
	quick_bar.anchor_left = 1.0
	quick_bar.anchor_right = 1.0
	quick_bar.anchor_top = 0.0
	quick_bar.offset_left = -236.0
	quick_bar.offset_right = -24.0
	quick_bar.offset_top = 18.0
	quick_bar.offset_bottom = 48.0
	quick_bar.alignment = BoxContainer.ALIGNMENT_END
	quick_bar.add_theme_constant_override("separation", 8)
	_menu_root.add_child(quick_bar)

	_quick_window_btn = _make_secondary_button("窗口模式", 28.0)
	_quick_window_btn.custom_minimum_size.x = 96.0
	_quick_window_btn.add_theme_font_size_override("font_size", 11)
	_quick_window_btn.pressed.connect(func() -> void: set_windowed_mode(not _is_windowed_mode))
	quick_bar.add_child(_quick_window_btn)

	_quick_mute_btn = _make_secondary_button("声音: 开", 28.0)
	_quick_mute_btn.custom_minimum_size.x = 92.0
	_quick_mute_btn.add_theme_font_size_override("font_size", 11)
	_quick_mute_btn.pressed.connect(_on_quick_mute_pressed)
	quick_bar.add_child(_quick_mute_btn)

	# Vibrant USTC Hero Lockup
	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 12)
	col.add_child(title_row)

	var brand := _make_shadow_label("USTC", 40, COL_WHITE)
	title_row.add_child(brand)

	var rule_v := ColorRect.new()
	rule_v.custom_minimum_size = Vector2(4.0, 34.0)
	rule_v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rule_v.color = COL_GOLD
	title_row.add_child(rule_v)

	var title_cn := _make_shadow_label("校园战境", 28, COL_WHITE)
	title_cn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(title_cn)

	var subtitle := _make_shadow_label("中国科学技术大学东区 · 多技能物理破坏与联机对战", 12, Color(0.84, 0.90, 0.98, 0.88))
	col.add_child(subtitle)

	# 3 Crisp Mode Tabs: 单人模式 | 创建联机房间 | 加入联机房间
	var mode_tab_row := HBoxContainer.new()
	mode_tab_row.add_theme_constant_override("separation", 6)
	col.add_child(mode_tab_row)
	for tab_opt: Dictionary in [
		{"key": "single", "label": "单人模式"},
		{"key": "host", "label": "创建联机房间"},
		{"key": "join", "label": "加入联机房间"},
	]:
		var tk := str(tab_opt["key"])
		var tbtn := Button.new()
		tbtn.text = str(tab_opt["label"])
		tbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tbtn.custom_minimum_size.y = 32.0
		tbtn.add_theme_font_size_override("font_size", 13)
		tbtn.pressed.connect(func() -> void: select_menu_tab(tk))
		mode_tab_row.add_child(tbtn)
		_menu_tab_buttons[tk] = tbtn

	# Gold + Cobalt accent divider
	var rule_row := HBoxContainer.new()
	rule_row.add_theme_constant_override("separation", 0)
	col.add_child(rule_row)
	var r_lead := ColorRect.new()
	r_lead.custom_minimum_size = Vector2(56.0, 3.0)
	r_lead.color = COL_GOLD
	rule_row.add_child(r_lead)
	var r_mid := ColorRect.new()
	r_mid.custom_minimum_size = Vector2(42.0, 3.0)
	r_mid.color = COL_COBALT
	rule_row.add_child(r_mid)
	var r_rest := ColorRect.new()
	r_rest.custom_minimum_size.y = 1.0
	r_rest.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r_rest.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r_rest.color = COL_BORDER
	rule_row.add_child(r_rest)

	# --- SINGLEPLAYER VIEW (100% Preserved!) ---
	_singleplayer_view = VBoxContainer.new()
	_singleplayer_view.name = "SingleplayerView"
	_singleplayer_view.add_theme_constant_override("separation", 9)
	col.add_child(_singleplayer_view)

	# Primary Energetic CTA Button
	var deploy_btn := _make_primary_button("开始战斗", 44.0)
	deploy_btn.pressed.connect(_on_deploy_pressed)
	_singleplayer_view.add_child(deploy_btn)

	# Compact Match Selectors
	_add_flat_selector_row(_singleplayer_view, "对战模式", [
		{"key": "ffa", "label": "单人混战"},
		{"key": "tdm", "label": "小队攻防"},
	], _mode_buttons, func(k: String) -> void:
		_selected_mode = k
		_refresh_tab_group(_mode_buttons, k)
	)
	_add_flat_selector_row(_singleplayer_view, "AI 数量", [
		{"key": "3", "label": "3"},
		{"key": "5", "label": "5"},
		{"key": "7", "label": "7"},
	], _bot_buttons, func(k: String) -> void:
		_selected_bots = int(k)
		_refresh_tab_group(_bot_buttons, k)
	)
	_add_flat_selector_row(_singleplayer_view, "战术难度", [
		{"key": "easy", "label": "普通"},
		{"key": "normal", "label": "战术"},
		{"key": "hard", "label": "精英"},
	], _diff_buttons, func(k: String) -> void:
		_selected_difficulty = k
		_refresh_tab_group(_diff_buttons, k)
	)
	_add_flat_selector_row(_singleplayer_view, "目标击杀", [
		{"key": "15", "label": "15 击杀"},
		{"key": "25", "label": "25 击杀"},
	], _kills_buttons, func(k: String) -> void:
		_selected_target_kills = int(k)
		_refresh_tab_group(_kills_buttons, k)
	)
	_add_flat_selector_row(_singleplayer_view, "画质预设", [
		{"key": "ultra", "label": "极致"},
		{"key": "high", "label": "高画质"},
		{"key": "performance", "label": "流畅"},
	], _gfx_buttons, func(k: String) -> void:
		_set_graphics_selection(k)
	)

	# --- PvZ:GW-Style「技能装配」Extensible Multi-Skill Loadout Strip ---
	var loadout_hdr := HBoxContainer.new()
	loadout_hdr.add_theme_constant_override("separation", 8)
	_singleplayer_view.add_child(loadout_hdr)
	var l_bar := ColorRect.new()
	l_bar.custom_minimum_size = Vector2(3.0, 14.0)
	l_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	l_bar.color = COL_GOLD
	loadout_hdr.add_child(l_bar)
	var l_title := _make_shadow_label("技能装配", 13, COL_WHITE)
	loadout_hdr.add_child(l_title)
	_menu_loadout_hint = _make_shadow_label("多技能扩展槽位已就绪", 11, Color(0.76, 0.84, 0.94, 0.80))
	_menu_loadout_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_menu_loadout_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	loadout_hdr.add_child(_menu_loadout_hint)

	_menu_loadout_box = HBoxContainer.new()
	_menu_loadout_box.add_theme_constant_override("separation", 8)
	_singleplayer_view.add_child(_menu_loadout_box)
	_rebuild_menu_loadout_strip()

	# --- MULTIPLAYER LOBBY PANEL (Host Create / Join LAN Browser / Live Lobby) ---
	_lobby_panel = LobbyPanelScript.new()
	_lobby_panel.name = "MultiplayerLobbyPanel"
	_lobby_panel.visible = false
	_lobby_panel.multiplayer_match_start_requested.connect(func(s: Dictionary) -> void:
		multiplayer_match_start_requested.emit(s)
	)
	_lobby_panel.multiplayer_leave_requested.connect(func() -> void:
		multiplayer_leave_requested.emit()
	)
	col.add_child(_lobby_panel)

	# Secondary Nav Row (Keybinds & Quit always accessible at bottom of left column)
	var nav_row := HBoxContainer.new()
	nav_row.add_theme_constant_override("separation", 10)
	col.add_child(nav_row)

	var keybind_menu_btn := _make_secondary_button("按键设置", 34.0)
	keybind_menu_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	keybind_menu_btn.pressed.connect(open_keybinds)
	nav_row.add_child(keybind_menu_btn)

	var quit_btn := _make_secondary_button("退出游戏", 34.0, true)
	quit_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	quit_btn.pressed.connect(_on_quit_pressed)
	nav_row.add_child(quit_btn)

	# Bottom Keycap Legend Strip
	_menu_controls_box = HBoxContainer.new()
	_menu_controls_box.anchor_left = 0.0
	_menu_controls_box.anchor_right = 1.0
	_menu_controls_box.anchor_top = 1.0
	_menu_controls_box.anchor_bottom = 1.0
	_menu_controls_box.offset_left = 52.0
	_menu_controls_box.offset_right = -36.0
	_menu_controls_box.offset_top = -36.0
	_menu_controls_box.offset_bottom = -12.0
	_menu_controls_box.add_theme_constant_override("separation", 15)
	_menu_controls_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_root.add_child(_menu_controls_box)

	_refresh_tab_group(_menu_tab_buttons, _active_menu_tab)
	_refresh_tab_group(_mode_buttons, _selected_mode)
	_refresh_tab_group(_bot_buttons, str(_selected_bots))
	_refresh_tab_group(_diff_buttons, _selected_difficulty)
	_refresh_tab_group(_kills_buttons, str(_selected_target_kills))
	_refresh_tab_group(_gfx_buttons, _selected_graphics)


func _rebuild_menu_loadout_strip() -> void:
	if _menu_loadout_box == null:
		return
	for child in _menu_loadout_box.get_children():
		child.queue_free()

	for def in _ability_slot_defs:
		var sid := str(def.get("id", ""))
		var coming_soon := bool(def.get("coming_soon", false))
		var accent: Color = def.get("accent", COL_AZURE) as Color
		var k_act := str(def.get("key_action", ""))
		var k_def := str(def.get("default_key", "3"))
		var key_disp := _key_label(k_act, k_def) if k_act != "" else k_def

		var btn := Button.new()
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size.y = 66.0
		var n_sb := StyleBoxFlat.new()
		n_sb.bg_color = Color(0.055, 0.072, 0.105, 0.80) if not coming_soon else Color(0.05, 0.065, 0.095, 0.58)
		n_sb.border_color = Color(accent.r, accent.g, accent.b, 0.72) if not coming_soon else Color(1.0, 1.0, 1.0, 0.20)
		n_sb.set_border_width_all(1)
		n_sb.border_width_top = 3
		n_sb.set_corner_radius_all(3)
		n_sb.content_margin_left = 8.0
		n_sb.content_margin_right = 8.0
		n_sb.content_margin_top = 6.0
		n_sb.content_margin_bottom = 6.0
		var h_sb := n_sb.duplicate() as StyleBoxFlat
		h_sb.bg_color = Color(0.09, 0.125, 0.185, 0.92)
		h_sb.border_color = COL_GOLD if not coming_soon else COL_AZURE
		btn.add_theme_stylebox_override("normal", n_sb)
		btn.add_theme_stylebox_override("hover", h_sb)
		btn.add_theme_stylebox_override("pressed", h_sb)

		var inner := VBoxContainer.new()
		inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inner.alignment = BoxContainer.ALIGNMENT_CENTER
		inner.add_theme_constant_override("separation", 3)
		btn.add_child(inner)

		var top_r := HBoxContainer.new()
		top_r.alignment = BoxContainer.ALIGNMENT_CENTER
		top_r.add_theme_constant_override("separation", 5)
		top_r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inner.add_child(top_r)

		var k_lbl := Label.new()
		k_lbl.text = "[%s]" % key_disp
		k_lbl.add_theme_font_size_override("font_size", 11)
		k_lbl.add_theme_color_override("font_color", accent if not coming_soon else COL_MUTED)
		top_r.add_child(k_lbl)

		var role_lbl := Label.new()
		role_lbl.text = str(def.get("role_zh", "技能"))
		role_lbl.add_theme_font_size_override("font_size", 11)
		role_lbl.add_theme_color_override("font_color", COL_MUTED)
		top_r.add_child(role_lbl)

		var name_lbl := Label.new()
		name_lbl.text = str(def.get("name_zh", sid))
		name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_lbl.add_theme_font_size_override("font_size", 12)
		name_lbl.add_theme_color_override("font_color", COL_WHITE if not coming_soon else Color(0.76, 0.82, 0.90, 0.82))
		inner.add_child(name_lbl)

		var sub_lbl := Label.new()
		sub_lbl.text = str(def.get("subtitle", "敬请期待" if coming_soon else "已装配"))
		sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sub_lbl.add_theme_font_size_override("font_size", 10)
		sub_lbl.add_theme_color_override("font_color", Color(0.62, 0.70, 0.82, 0.76) if coming_soon else COL_EMERALD)
		inner.add_child(sub_lbl)

		var desc_txt := str(def.get("description", ""))
		var info_msg := desc_txt if desc_txt != "" else ("「%s」已装配" % str(def.get("name_zh", sid)))
		btn.pressed.connect(func() -> void:
			if _menu_loadout_hint != null:
				_menu_loadout_hint.text = info_msg
				_menu_loadout_hint.add_theme_color_override("font_color", COL_GOLD)
		)
		_menu_loadout_box.add_child(btn)


# ---------------------------------------------------------------------------
# 2. PVZ:GW ENERGETIC MULTI-SKILL COMBAT HUD
# ---------------------------------------------------------------------------
func _build_combat_hud() -> void:
	_combat_root = Control.new()
	_combat_root.name = "CombatHUD"
	_combat_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_combat_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_combat_root)

	# Whisper-subtle bottom gradient so crisp white gauges stay razor-sharp over sunlit plaza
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
		[Color(0.03, 0.04, 0.06, 0.42), Color(0.03, 0.04, 0.06, 0.14), Color(0.03, 0.04, 0.06, 0.0)]
	)
	_combat_root.add_child(hud_bot_scrim)

	# Fullscreen damage / low-HP vignette
	_damage_vignette = ColorRect.new()
	_damage_vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_damage_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_damage_vignette.color = Color(0.80, 0.08, 0.06, 0.0)
	_combat_root.add_child(_damage_vignette)

	# Pre-allocated Floating World-to-Screen Damage Numbers Layer (16 reusable Labels, 0 runtime allocs!)
	_damage_num_layer = Control.new()
	_damage_num_layer.name = "FloatingDamagePool"
	_damage_num_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_damage_num_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_root.add_child(_damage_num_layer)
	_init_damage_number_pool()

	# Center Tactical Reticle Layer
	_reticle = TacticalReticleLayer.new()
	_reticle.name = "TacticalReticleLayer"
	_reticle.cjk_font = _cjk_font
	_reticle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_root.add_child(_reticle)

	# --- TOP-LEFT: Clean Circular Tactical Radar (NO caption pill!) ---
	_minimap = MinimapScript.new()
	_minimap.name = "CampusMinimap"
	_minimap.anchor_left = 0.0
	_minimap.anchor_top = 0.0
	_minimap.offset_left = 20.0
	_minimap.offset_top = 18.0
	_minimap.offset_right = 194.0
	_minimap.offset_bottom = 192.0
	_combat_root.add_child(_minimap)

	# --- TOP-CENTER: PvZ:GW Compact Angled Match Score & Timer Pill + Alerts ---
	var top_center := VBoxContainer.new()
	top_center.anchor_left = 0.25
	top_center.anchor_right = 0.75
	top_center.anchor_top = 0.0
	top_center.offset_top = 16.0
	top_center.add_theme_constant_override("separation", 6)
	top_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_root.add_child(top_center)

	var score_pill := PanelContainer.new()
	score_pill.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	score_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sp_sb := StyleBoxFlat.new()
	sp_sb.bg_color = Color(0.055, 0.072, 0.105, 0.86)
	sp_sb.border_color = Color(0.92, 0.96, 1.0, 0.45)
	sp_sb.set_border_width_all(1)
	sp_sb.border_width_bottom = 2
	sp_sb.set_corner_radius_all(3)
	sp_sb.content_margin_left = 18.0
	sp_sb.content_margin_right = 18.0
	sp_sb.content_margin_top = 5.0
	sp_sb.content_margin_bottom = 5.0
	score_pill.add_theme_stylebox_override("panel", sp_sb)
	top_center.add_child(score_pill)

	var score_row := HBoxContainer.new()
	score_row.alignment = BoxContainer.ALIGNMENT_CENTER
	score_row.add_theme_constant_override("separation", 10)
	score_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	score_pill.add_child(score_row)

	_score_left_label = _make_shadow_label("蓝 0", 18, COL_AZURE)
	score_row.add_child(_score_left_label)

	_score_sep_label = _make_shadow_label(":", 16, COL_MUTED)
	score_row.add_child(_score_sep_label)

	_score_right_label = _make_shadow_label("0 红", 18, COL_CRIMSON)
	score_row.add_child(_score_right_label)

	_score_target_label = _make_shadow_label("/ 25", 12, COL_MUTED)
	_score_target_label.size_flags_vertical = Control.SIZE_SHRINK_END
	score_row.add_child(_score_target_label)

	var v_div1 := ColorRect.new()
	v_div1.custom_minimum_size = Vector2(1.0, 16.0)
	v_div1.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	v_div1.color = Color(1.0, 1.0, 1.0, 0.24)
	score_row.add_child(v_div1)

	_timer_label = _make_shadow_label("08:00", 16, COL_WHITE)
	score_row.add_child(_timer_label)

	# Debris Crush Alert Banner (only shown during impact)
	_debris_banner = PanelContainer.new()
	_debris_banner.visible = false
	_debris_banner.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var db_sb := StyleBoxFlat.new()
	db_sb.bg_color = Color(0.08, 0.06, 0.06, 0.88)
	db_sb.border_color = COL_GOLD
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
	_debris_banner_label.add_theme_color_override("font_color", COL_GOLD)
	_debris_banner.add_child(_debris_banner_label)

	# Slim Active Skill Micro-Indicator (only shown while Q Arcane Channeling)
	_skill_banner = PanelContainer.new()
	_skill_banner.visible = false
	_skill_banner.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var sk_sb := StyleBoxFlat.new()
	sk_sb.bg_color = Color(0.06, 0.075, 0.115, 0.82)
	sk_sb.border_color = COL_GOLD
	sk_sb.border_width_bottom = 2
	sk_sb.set_corner_radius_all(2)
	sk_sb.content_margin_left = 14.0
	sk_sb.content_margin_right = 14.0
	sk_sb.content_margin_top = 4.0
	sk_sb.content_margin_bottom = 4.0
	_skill_banner.add_theme_stylebox_override("panel", sk_sb)
	top_center.add_child(_skill_banner)

	_skill_banner_label = Label.new()
	_skill_banner_label.text = "量子奥术爆破 · 左键施法 · 右键聚能 · Q 切回武器"
	_skill_banner_label.add_theme_font_size_override("font_size", 12)
	_skill_banner_label.add_theme_color_override("font_color", COL_WHITE)
	_skill_banner.add_child(_skill_banner_label)

	# --- TOP-RIGHT: Subtle FPS + Multiplayer Ping Pill & Clean Kill Feed ---
	var tr_box := VBoxContainer.new()
	tr_box.anchor_left = 0.68
	tr_box.anchor_right = 1.0
	tr_box.anchor_top = 0.0
	tr_box.offset_top = 18.0
	tr_box.offset_right = -24.0
	tr_box.add_theme_constant_override("separation", 8)
	tr_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_root.add_child(tr_box)

	var perf_row := HBoxContainer.new()
	perf_row.alignment = BoxContainer.ALIGNMENT_END
	perf_row.add_theme_constant_override("separation", 10)
	perf_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr_box.add_child(perf_row)

	_ping_label = _make_shadow_label("Ping: 0 ms", 11, COL_EMERALD)
	_ping_label.visible = false
	perf_row.add_child(_ping_label)

	_fps_label = _make_shadow_label("60 FPS", 11, Color(0.80, 0.86, 0.94, 0.72))
	perf_row.add_child(_fps_label)

	_killfeed_box = VBoxContainer.new()
	_killfeed_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	_killfeed_box.size_flags_horizontal = Control.SIZE_SHRINK_END
	_killfeed_box.add_theme_constant_override("separation", 4)
	_killfeed_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr_box.add_child(_killfeed_box)

	# --- LOWER-CENTER: Iconic PvZ:GW Vanquish / Milestone Callout Banner ---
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
	v_sb.bg_color = Color(0.055, 0.072, 0.11, 0.90)
	v_sb.border_color = COL_GOLD
	v_sb.border_width_left = 4
	v_sb.border_width_right = 4
	v_sb.border_width_top = 1
	v_sb.border_width_bottom = 2
	v_sb.set_corner_radius_all(3)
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
	_vanquish_title_label.add_theme_color_override("font_color", COL_WHITE)
	v_row.add_child(_vanquish_title_label)

	_vanquish_points_label = Label.new()
	_vanquish_points_label.text = "+100"
	_vanquish_points_label.add_theme_font_size_override("font_size", 17)
	_vanquish_points_label.add_theme_color_override("font_color", COL_GOLD)
	v_row.add_child(_vanquish_points_label)

	# --- BOTTOM-LEFT: PvZ:GW USTC Shield Crest + Slanted Health Gauge + Location Pill ---
	var bl_box := VBoxContainer.new()
	bl_box.anchor_left = 0.0
	bl_box.anchor_top = 1.0
	bl_box.anchor_bottom = 1.0
	bl_box.offset_left = 28.0
	bl_box.offset_right = 338.0
	bl_box.offset_top = -112.0
	bl_box.offset_bottom = -20.0
	bl_box.alignment = BoxContainer.ALIGNMENT_END
	bl_box.add_theme_constant_override("separation", 4)
	bl_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_root.add_child(bl_box)

	var meta_row := HBoxContainer.new()
	meta_row.add_theme_constant_override("separation", 8)
	meta_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bl_box.add_child(meta_row)

	var loc_pill := PanelContainer.new()
	loc_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lp_sb := StyleBoxFlat.new()
	lp_sb.bg_color = Color(0.055, 0.072, 0.105, 0.72)
	lp_sb.border_color = COL_COBALT
	lp_sb.border_width_left = 3
	lp_sb.set_corner_radius_all(2)
	lp_sb.content_margin_left = 8.0
	lp_sb.content_margin_right = 8.0
	lp_sb.content_margin_top = 2.0
	lp_sb.content_margin_bottom = 2.0
	loc_pill.add_theme_stylebox_override("panel", lp_sb)
	meta_row.add_child(loc_pill)

	_location_label = Label.new()
	_location_label.text = "第一教学楼 · 1F"
	_location_label.add_theme_font_size_override("font_size", 11)
	_location_label.add_theme_color_override("font_color", COL_WHITE)
	loc_pill.add_child(_location_label)

	_camera_badge_label = _make_shadow_label("[V] 第一人称", 11, Color(0.84, 0.89, 0.96, 0.84))
	_camera_badge_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	meta_row.add_child(_camera_badge_label)

	_sprint_label = _make_shadow_label("疾跑", 11, COL_GOLD)
	_sprint_label.visible = false
	_sprint_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	meta_row.add_child(_sprint_label)

	_hp_gauge = PvZHealthGauge.new()
	_hp_gauge.cjk_font = _cjk_font
	bl_box.add_child(_hp_gauge)

	# --- BOTTOM-CENTER: Iconic PvZ:GW 3-Slot Curved/Angled Extensible Ability Dock ---
	_ability_dock_row = HBoxContainer.new()
	_ability_dock_row.anchor_left = 0.5
	_ability_dock_row.anchor_right = 0.5
	_ability_dock_row.anchor_top = 1.0
	_ability_dock_row.anchor_bottom = 1.0
	_ability_dock_row.offset_left = -160.0
	_ability_dock_row.offset_right = 160.0
	_ability_dock_row.offset_top = -124.0
	_ability_dock_row.offset_bottom = -10.0
	_ability_dock_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_ability_dock_row.add_theme_constant_override("separation", 12)
	_ability_dock_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_root.add_child(_ability_dock_row)
	_rebuild_ability_dock()

	# --- BOTTOM-RIGHT: PvZ:GW Vector Weapon Silhouette + Slanted Ammo Gauge + Counter ---
	var br_box := VBoxContainer.new()
	br_box.anchor_left = 1.0
	br_box.anchor_right = 1.0
	br_box.anchor_top = 1.0
	br_box.anchor_bottom = 1.0
	br_box.offset_left = -318.0
	br_box.offset_right = -28.0
	br_box.offset_top = -134.0
	br_box.offset_bottom = -20.0
	br_box.alignment = BoxContainer.ALIGNMENT_END
	br_box.add_theme_constant_override("separation", 2)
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

	_ammo_mag_label = _make_shadow_label("30", 38, COL_WHITE)
	ammo_row.add_child(_ammo_mag_label)

	_ammo_res_label = _make_shadow_label("/ 150", 16, Color(0.80, 0.86, 0.94, 0.78))
	_ammo_res_label.size_flags_vertical = Control.SIZE_SHRINK_END
	ammo_row.add_child(_ammo_res_label)

	_weapon_gauge = PvZWeaponGauge.new()
	_weapon_gauge.size_flags_horizontal = Control.SIZE_SHRINK_END
	br_box.add_child(_weapon_gauge)

	_reload_bar = ProgressBar.new()
	_reload_bar.visible = false
	_reload_bar.custom_minimum_size = Vector2(188.0, 3.0)
	_reload_bar.size_flags_horizontal = Control.SIZE_SHRINK_END
	_reload_bar.show_percentage = false
	_reload_bar.max_value = 100.0
	_reload_bar.value = 0.0
	_reload_bar.add_theme_stylebox_override("background", _make_flat_bar(Color(1.0, 1.0, 1.0, 0.16), 0))
	_reload_bar.add_theme_stylebox_override("fill", _make_flat_bar(COL_GOLD, 0))
	br_box.add_child(_reload_bar)

	var w_meta := HBoxContainer.new()
	w_meta.alignment = BoxContainer.ALIGNMENT_END
	w_meta.add_theme_constant_override("separation", 12)
	w_meta.mouse_filter = Control.MOUSE_FILTER_IGNORE
	br_box.add_child(w_meta)

	_weapon_name_label = _make_shadow_label("QBZ-191 突击步枪", 12, Color(0.92, 0.95, 1.0, 0.94))
	w_meta.add_child(_weapon_name_label)

	_slot_1_label = _make_shadow_label("1 步枪", 11, COL_WHITE)
	_slot_2_label = _make_shadow_label("2 霰弹", 11, COL_MUTED)
	_slot_q_label = _make_shadow_label("Q 奥术", 11, COL_MUTED)
	w_meta.add_child(_slot_1_label)
	w_meta.add_child(_slot_2_label)
	w_meta.add_child(_slot_q_label)

	# --- CINEMATIC LOWER-THIRD DEATH BAND (Consistent Cobalt/Crimson/White Style) ---
	_death_overlay = Control.new()
	_death_overlay.name = "DeathOverlay"
	_death_overlay.visible = false
	_death_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_death_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat_root.add_child(_death_overlay)

	var death_tint := ColorRect.new()
	death_tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	death_tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	death_tint.color = Color(0.03, 0.038, 0.055, 0.44)
	_death_overlay.add_child(death_tint)

	var band := PanelContainer.new()
	band.anchor_left = 0.0
	band.anchor_right = 1.0
	band.anchor_top = 0.65
	band.anchor_bottom = 0.81
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var band_sb := StyleBoxFlat.new()
	band_sb.bg_color = Color(0.055, 0.070, 0.105, 0.92)
	band_sb.border_color = COL_CRIMSON
	band_sb.border_width_top = 3
	band_sb.border_width_bottom = 0
	band_sb.set_corner_radius_all(0)
	band_sb.content_margin_left = 0.0
	band_sb.content_margin_right = 0.0
	band_sb.content_margin_top = 16.0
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
	cap_sb.bg_color = COL_GOLD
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
	_death_keycap_label.add_theme_color_override("font_color", Color(0.05, 0.06, 0.09, 1.0))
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
	_death_cd_bar.custom_minimum_size.y = 3.0
	_death_cd_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_death_cd_bar.show_percentage = false
	_death_cd_bar.max_value = 100.0
	_death_cd_bar.value = 100.0
	_death_cd_bar.add_theme_stylebox_override("background", _make_flat_bar(Color(1.0, 1.0, 1.0, 0.14), 0))
	_death_cd_bar.add_theme_stylebox_override("fill", _make_flat_bar(COL_GOLD, 0))
	d_box.add_child(_death_cd_bar)


func _rebuild_ability_dock() -> void:
	if _ability_dock_row == null:
		return
	for child in _ability_dock_row.get_children():
		child.queue_free()
	_ability_widgets.clear()
	_grapple_tile = null
	_skill_tile = null

	for def in _ability_slot_defs:
		var sid := str(def.get("id", ""))
		var tile := PvZAbilitySlotWidget.new()
		tile.slot_id = sid
		tile.icon_kind = str(def.get("icon", sid))
		tile.display_name = str(def.get("name_zh", sid))
		tile.accent_color = def.get("accent", COL_AZURE) as Color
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


func _init_damage_number_pool() -> void:
	_damage_num_pool.clear()
	if _damage_num_layer == null:
		return
	for _i in range(MAX_DAMAGE_NUMBERS):
		var lbl := _make_shadow_label("", 18, COL_WHITE)
		lbl.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.88))
		lbl.add_theme_constant_override("outline_size", 3)
		lbl.visible = false
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_damage_num_layer.add_child(lbl)
		_damage_num_pool.append({
			"label": lbl,
			"active": false,
			"age": 0.0,
			"duration": 0.8,
			"world_pos": Vector3.ZERO,
			"drift_x": 0.0,
			"rise_px": 56.0,
			"is_big": false,
		})


func _hide_all_damage_numbers() -> void:
	for slot in _damage_num_pool:
		slot["active"] = false
		var lbl := slot.get("label") as Label
		if is_instance_valid(lbl):
			lbl.visible = false


func _update_damage_number_pool(delta: float) -> void:
	var vp := get_viewport()
	var cam: Camera3D = vp.get_camera_3d() if vp != null else null
	for slot in _damage_num_pool:
		if not bool(slot["active"]):
			continue
		var lbl := slot.get("label") as Label
		if not is_instance_valid(lbl):
			slot["active"] = false
			continue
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
		var dx := float(slot["drift_x"]) * ease_out
		var dy := -float(slot["rise_px"]) * ease_out
		lbl.position = sp + Vector2(dx - 18.0, dy - 14.0)
		var sc := lerpf(1.25 if bool(slot["is_big"]) else 1.08, 0.92, clampf(t * 1.4, 0.0, 1.0))
		lbl.scale = Vector2(sc, sc)
		lbl.modulate.a = 1.0 if t < 0.62 else clampf((1.0 - t) / 0.38, 0.0, 1.0)
		lbl.visible = true


# ---------------------------------------------------------------------------
# 3. TAB SCOREBOARD, ESC PAUSE & MATCH RESULT OVERLAYS (Cohesive Cobalt/Gold)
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
	panel.add_theme_stylebox_override("panel", _make_modal_panel(26.0, 22.0))
	_scoreboard_root.add_child(panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	v.add_child(hdr)
	var bar := ColorRect.new()
	bar.custom_minimum_size = Vector2(4.0, 22.0)
	bar.color = COL_GOLD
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
	dim.color = Color(0.02, 0.03, 0.05, 0.70)
	_pause_root.add_child(dim)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.30
	panel.anchor_right = 0.70
	panel.anchor_top = 0.14
	panel.anchor_bottom = 0.86
	panel.add_theme_stylebox_override("panel", _make_modal_panel(30.0, 24.0))
	_pause_root.add_child(panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	panel.add_child(v)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 12)
	v.add_child(hdr)
	var accent := ColorRect.new()
	accent.custom_minimum_size = Vector2(4.0, 24.0)
	accent.color = COL_GOLD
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

	var toggle_row := HBoxContainer.new()
	toggle_row.add_theme_constant_override("separation", 10)
	v.add_child(toggle_row)

	_mute_check = CheckButton.new()
	_mute_check.text = "快速静音"
	_mute_check.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mute_check.add_theme_font_size_override("font_size", 13)
	_mute_check.add_theme_color_override("font_color", COL_WHITE)
	_mute_check.toggled.connect(func(pressed: bool) -> void:
		_is_muted_state = pressed
		_refresh_quick_toggles()
		mute_toggled.emit(pressed)
	)
	toggle_row.add_child(_mute_check)

	_pause_window_btn = _make_secondary_button("窗口模式", 30.0)
	_pause_window_btn.custom_minimum_size.x = 128.0
	_pause_window_btn.add_theme_font_size_override("font_size", 12)
	_pause_window_btn.pressed.connect(func() -> void: set_windowed_mode(not _is_windowed_mode))
	toggle_row.add_child(_pause_window_btn)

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

	_pause_menu_btn = _make_secondary_button("返回主菜单", 38.0)
	_pause_menu_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pause_menu_btn.pressed.connect(func() -> void:
		var nm := _get_net()
		if nm != null and bool(nm.call("is_multiplayer")):
			nm.call("leave_room", true, "left")
			multiplayer_leave_requested.emit()
		show_main_menu()
		return_to_menu_requested.emit()
	)
	row_mid.add_child(_pause_menu_btn)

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
	dim.color = Color(0.02, 0.03, 0.05, 0.74)
	_result_root.add_child(dim)

	var panel := PanelContainer.new()
	panel.anchor_left = 0.18
	panel.anchor_right = 0.82
	panel.anchor_top = 0.11
	panel.anchor_bottom = 0.89
	panel.add_theme_stylebox_override("panel", _make_modal_panel(32.0, 26.0))
	_result_root.add_child(panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)

	_result_title_label = Label.new()
	_result_title_label.text = "胜利"
	_result_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_title_label.add_theme_font_size_override("font_size", 38)
	_result_title_label.add_theme_color_override("font_color", COL_GOLD)
	v.add_child(_result_title_label)

	_result_sub_label = Label.new()
	_result_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_sub_label.add_theme_font_size_override("font_size", 14)
	_result_sub_label.add_theme_color_override("font_color", COL_MUTED)
	v.add_child(_result_sub_label)

	_result_stats_label = Label.new()
	_result_stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_stats_label.add_theme_font_size_override("font_size", 14)
	_result_stats_label.add_theme_color_override("font_color", COL_AZURE)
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
	_rebuild_menu_loadout_strip()

	if _camera_badge_label != null:
		_camera_badge_label.text = ("[%s] 第三人称" if _is_third_person else "[%s] 第一人称") % k_cam
	if _skill_banner_label != null:
		_skill_banner_label.text = "量子奥术爆破 · %s施法 · %s聚能 · %s 切回武器" % [k_fire, k_aim, k_skill]
	if _scoreboard_title_label != null:
		_scoreboard_title_label.text = "战绩面板 (%s)" % k_tab.to_upper()
	if _reticle != null:
		_reticle.key_grapple = k_grapple
		_reticle.key_jump = k_jump
	for def in _ability_slot_defs:
		var sid := str(def.get("id", ""))
		var w := _ability_widgets.get(sid) as PvZAbilitySlotWidget
		if w != null:
			var ka := str(def.get("key_action", ""))
			var kd := str(def.get("default_key", "3"))
			w.key_text = _key_label(ka, kd) if ka != "" else kd
			w.queue_redraw()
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
		sb.bg_color = Color(0.08, 0.105, 0.15, 0.88)
		sb.border_color = Color(0.84, 0.92, 1.0, 0.36)
		sb.set_border_width_all(1)
		sb.border_width_bottom = 2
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

		var desc := _make_shadow_label(str(pair[1]), 11, Color(0.86, 0.90, 0.96, 0.88))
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
	var ratio := 1.0
	var is_low := false
	var is_empty := false
	if _is_skill_equipped:
		_weapon_name_label.text = "量子奥术爆破"
		_weapon_name_label.add_theme_color_override("font_color", COL_GOLD)
		_ammo_mag_label.text = str(_skill_charges)
		_ammo_mag_label.add_theme_color_override("font_color", COL_GOLD if _skill_charges > 0 else COL_CRIMSON)
		_ammo_res_label.text = "/ %d" % _skill_max_charges
		ratio = float(_skill_charges) / float(maxi(1, _skill_max_charges))
		is_empty = _skill_charges <= 0
	else:
		_weapon_name_label.text = _active_weapon_name
		_weapon_name_label.add_theme_color_override("font_color", Color(0.92, 0.95, 1.0, 0.94))
		_ammo_mag_label.text = str(_mag_ammo)
		is_empty = _mag_ammo <= 0
		is_low = _mag_ammo <= maxi(2, _mag_max / 5)
		var mag_col := COL_CRIMSON if is_empty else (COL_GOLD if is_low else COL_WHITE)
		_ammo_mag_label.add_theme_color_override("font_color", mag_col)
		_ammo_res_label.text = "/ %d" % _reserve_ammo
		ratio = float(_mag_ammo) / float(maxi(1, _mag_max))

	if _weapon_gauge != null:
		_weapon_gauge.set_state(_active_weapon_id, ratio, _is_skill_equipped, is_low, is_empty)

	if _slot_1_label != null:
		var a1 := not _is_skill_equipped and _active_weapon_id == "rifle"
		_slot_1_label.text = "%s 步枪" % k_w1
		_slot_1_label.add_theme_color_override("font_color", COL_AZURE if a1 else Color(0.74, 0.80, 0.88, 0.50))
	if _slot_2_label != null:
		var a2 := not _is_skill_equipped and _active_weapon_id == "shotgun"
		_slot_2_label.text = "%s 霰弹" % k_w2
		_slot_2_label.add_theme_color_override("font_color", COL_AZURE if a2 else Color(0.74, 0.80, 0.88, 0.50))
	if _slot_q_label != null:
		_slot_q_label.text = "%s 奥术" % k_skill
		_slot_q_label.add_theme_color_override("font_color", COL_GOLD if _is_skill_equipped else Color(0.74, 0.80, 0.88, 0.50))


func _refresh_skill_tile() -> void:
	if _skill_tile == null:
		return
	_skill_tile.is_active = _is_skill_equipped
	_skill_tile.charges = _skill_charges
	_skill_tile.max_charges = _skill_max_charges
	_skill_tile.ready_ratio = 1.0 if _skill_charges >= _skill_max_charges else _skill_recharge
	var cd_max := float(_GameConfig.BOMB_SKILL.get("cooldown", 7.0))
	_skill_tile.cooldown_seconds = 0.0 if _skill_charges >= _skill_max_charges else (1.0 - _skill_recharge) * cd_max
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
	_grapple_tile.cooldown_seconds = cd_rem * float(_GameConfig.GRAPPLE.get("cooldown", 1.6))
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
# Styling Primitives (Crisp PvZ:GW Cobalt / Gold / Slate Craftsmanship)
# ---------------------------------------------------------------------------
func _make_shadow_label(text: String, font_size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.72))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 2 if font_size >= 24 else 1)
	l.add_theme_constant_override("shadow_outline_size", 1 if font_size >= 28 else 0)
	return l


func _make_modal_panel(pad_x: float, pad_y: float) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = COL_SLATE_DARK
	sb.border_color = Color(0.32, 0.62, 0.98, 0.55)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


func _make_hairline() -> ColorRect:
	var line := ColorRect.new()
	line.custom_minimum_size.y = 1.0
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.color = COL_BORDER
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

	var lbl := _make_shadow_label(label_text, 12, Color(0.80, 0.86, 0.94, 0.88))
	lbl.custom_minimum_size.x = 70.0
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
		normal_sb.set_corner_radius_all(2)
		normal_sb.content_margin_left = 6.0
		normal_sb.content_margin_right = 6.0
		normal_sb.content_margin_top = 3.0
		normal_sb.content_margin_bottom = 3.0
		if active:
			normal_sb.bg_color = Color(0.11, 0.34, 0.72, 0.92)
			normal_sb.border_color = COL_GOLD
			normal_sb.border_width_bottom = 2
		else:
			normal_sb.bg_color = Color(0.06, 0.08, 0.115, 0.64)
			normal_sb.border_color = Color(1.0, 1.0, 1.0, 0.16)
			normal_sb.border_width_bottom = 1

		var hover_sb := normal_sb.duplicate() as StyleBoxFlat
		hover_sb.bg_color = Color(0.15, 0.42, 0.84, 0.96) if active else Color(0.10, 0.14, 0.20, 0.84)
		hover_sb.border_color = COL_WHITE if not active else COL_GOLD

		btn.add_theme_stylebox_override("normal", normal_sb)
		btn.add_theme_stylebox_override("hover", hover_sb)
		btn.add_theme_stylebox_override("pressed", normal_sb)
		btn.add_theme_color_override("font_color", COL_WHITE if active else Color(0.82, 0.86, 0.92, 0.92))


func _set_graphics_selection(preset: String) -> void:
	_selected_graphics = preset
	_refresh_tab_group(_gfx_buttons, preset)
	_refresh_tab_group(_pause_gfx_buttons, preset)
	graphics_preset_changed.emit(preset)


func _make_primary_button(text: String, height: float) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size.y = height
	btn.add_theme_font_size_override("font_size", 18)
	btn.add_theme_color_override("font_color", COL_WHITE)
	var n := StyleBoxFlat.new()
	n.bg_color = COL_COBALT
	n.border_color = COL_GOLD
	n.set_border_width_all(2)
	n.border_width_bottom = 4
	n.set_corner_radius_all(3)
	var h := StyleBoxFlat.new()
	h.bg_color = COL_COBALT.lightened(0.12)
	h.border_color = COL_WHITE
	h.set_border_width_all(2)
	h.border_width_bottom = 4
	h.set_corner_radius_all(3)
	var p := StyleBoxFlat.new()
	p.bg_color = COL_COBALT.darkened(0.10)
	p.border_color = COL_GOLD
	p.set_border_width_all(2)
	p.set_corner_radius_all(3)
	btn.add_theme_stylebox_override("normal", n)
	btn.add_theme_stylebox_override("hover", h)
	btn.add_theme_stylebox_override("pressed", p)
	return btn


func _make_secondary_button(text: String, height: float, danger: bool = false) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size.y = height
	btn.add_theme_font_size_override("font_size", 14)
	btn.add_theme_color_override("font_color", Color(0.96, 0.74, 0.72) if danger else COL_WHITE)
	var n := StyleBoxFlat.new()
	n.bg_color = Color(0.06, 0.08, 0.12, 0.78)
	n.border_color = Color(COL_CRIMSON.r, COL_CRIMSON.g, COL_CRIMSON.b, 0.65) if danger else COL_BORDER
	n.set_border_width_all(1)
	n.border_width_bottom = 2
	n.set_corner_radius_all(3)
	var h := StyleBoxFlat.new()
	h.bg_color = Color(COL_CRIMSON.r, COL_CRIMSON.g, COL_CRIMSON.b, 0.28) if danger else Color(0.12, 0.16, 0.24, 0.90)
	h.border_color = COL_CRIMSON if danger else COL_GOLD
	h.set_border_width_all(1)
	h.border_width_bottom = 2
	h.set_corner_radius_all(3)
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
		rsb.bg_color = Color(0.11, 0.32, 0.64, 0.32) if is_player else Color(1.0, 1.0, 1.0, 0.03)
		rsb.border_color = COL_GOLD if is_player else Color(1.0, 1.0, 1.0, 0.08)
		rsb.border_width_left = 3 if is_player else 0
		rsb.border_width_bottom = 1
		rsb.set_corner_radius_all(2)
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
				c_override = COL_AZURE if is_blue else (COL_MUTED if str(team_val) == "ffa" else COL_CRIMSON)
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


func _on_quick_mute_pressed() -> void:
	_is_muted_state = not _is_muted_state
	if _mute_check != null and _mute_check.button_pressed != _is_muted_state:
		_mute_check.set_pressed_no_signal(_is_muted_state)
	_refresh_quick_toggles()
	mute_toggled.emit(_is_muted_state)


func _refresh_quick_toggles() -> void:
	if DisplayServer.get_name() != "headless":
		_is_windowed_mode = (DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_FULLSCREEN and DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
	var win_txt := "窗口模式" if _is_windowed_mode else "全屏模式"
	if _quick_window_btn != null:
		_quick_window_btn.text = win_txt
	if _pause_window_btn != null:
		_pause_window_btn.text = "切换全屏" if _is_windowed_mode else "切换窗口"
	if _quick_mute_btn != null:
		_quick_mute_btn.text = "已静音" if _is_muted_state else "声音: 开"
		_quick_mute_btn.add_theme_color_override("font_color", COL_GOLD if _is_muted_state else COL_WHITE)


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
		_ping_label.text = "房主 · 0 ms"
		_ping_label.add_theme_color_override("font_color", COL_AZURE)
	else:
		_ping_label.text = "Ping: %d ms" % ping_ms
		var p_col := COL_EMERALD if ping_ms < 60 else (COL_GOLD if ping_ms < 140 else COL_CRIMSON)
		_ping_label.add_theme_color_override("font_color", p_col)

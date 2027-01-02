class_name AAAUIKit
extends Object
## Refined Minimalist AAA Tactical FPS Visual Toolkit (《科大战境 // USTC: BREACH》)
## Design Language: Battlefield / Modern Warfare / The Finals / Rainbow Six
##   - Smoked Translucent Obsidian (0.045, 0.052, 0.064, 0.72) & whisper-thin neutral mist hairlines (1.0, 1.0, 1.0, 0.12)
##   - Typography-first borderless navigation | Matte Alabaster primary CTA | Restrained Champagne & Steel accents
##   - ZERO neon cyan boxes or loud corner brackets | Strict non-degenerate polygon/bar guards (stderr == 0 B)

const EMBLEM_RES_PATH: String = "res://assets/ui/ustc_emblem.png"

# Refined Low-Profile AAA FPS Palette
const COL_GUNMETAL := Color(0.045, 0.052, 0.065, 0.68)
const COL_SLATE := Color(0.075, 0.088, 0.108, 0.64)
const COL_GRID_LINE := Color(1.0, 1.0, 1.0, 0.12)
const COL_COBALT := Color(0.32, 0.56, 0.86, 1.0)            # Muted Tactical Steel Blue
const COL_CYAN := Color(0.56, 0.78, 0.90, 1.0)              # Soft Ice Telemetry Accent
const COL_AMBER := Color(0.84, 0.71, 0.43, 1.0)             # Restrained Champagne Gold
const COL_DATUM_AMBER := Color(0.84, 0.71, 0.43, 1.0)
const COL_CRIMSON := Color(0.85, 0.30, 0.30, 1.0)           # Refined Hostile Crimson
const COL_TEXT_PRIMARY := Color(0.95, 0.96, 0.98, 1.0)      # Crisp Alabaster White
const COL_TEXT_MUTED := Color(0.62, 0.66, 0.72, 0.88)       # Muted Cool Mist
const COL_EMERALD := Color(0.28, 0.78, 0.52, 1.0)           # Understated Ready Green

# Backward-Compatible Semantic Aliases (mapped cleanly to Refined AAA Palette)
const COL_OBSIDIAN_GLASS := Color(0.042, 0.049, 0.062, 0.76)
const COL_OBSIDIAN_SOLID := Color(0.038, 0.045, 0.058, 0.86)
const COL_OBSIDIAN_CARD := Color(0.070, 0.082, 0.102, 0.56)
const COL_OBSIDIAN_HOVER := Color(1.0, 1.0, 1.0, 0.10)
const COL_GOLD_BRIGHT := Color(0.84, 0.71, 0.43, 1.0)       # Restrained Champagne Gold
const COL_GOLD_DEEP := Color(0.32, 0.56, 0.86, 1.0)         # Muted Steel Blue
const COL_CHAMPAGNE := Color(0.76, 0.80, 0.86, 1.0)         # Clean Silver Mist
const COL_IVORY := Color(0.95, 0.96, 0.98, 1.0)
const COL_IVORY_MUTED := Color(0.62, 0.66, 0.72, 0.88)
const COL_DARK_INK := Color(0.055, 0.065, 0.082, 1.0)
const COL_USTC_BLUE := Color(0.32, 0.56, 0.86, 1.0)
const COL_AZURE := Color(0.56, 0.78, 0.90, 1.0)
const COL_RIM_SUBTLE := Color(1.0, 1.0, 1.0, 0.12)
const COL_RIM_GOLD := Color(0.84, 0.71, 0.43, 0.42)

static var _cached_emblem_tex: Texture2D = null
static var _emblem_checked: bool = false


## Inner static polygon & technical bracket helpers (Release-safe & stderr=0B guarded)
class Poly:
	static func safe_fill(canvas: CanvasItem, pts: PackedVector2Array, col: Color) -> void:
		var n := pts.size()
		if n < 3:
			return
		for pt in pts:
			if not pt.is_finite():
				return
		var area2 := 0.0
		for i in range(n):
			var a := pts[i]
			var b := pts[(i + 1) % n]
			area2 += a.x * b.y - b.x * a.y
		if is_finite(area2) and absf(area2) * 0.5 > 0.5:
			canvas.draw_colored_polygon(pts, col)

	static func outline(canvas: CanvasItem, pts: PackedVector2Array, col: Color, width: float = 1.0) -> void:
		if pts.size() < 3 or not is_finite(width):
			return
		var loop := PackedVector2Array()
		for pt in pts:
			if not pt.is_finite():
				return
			loop.append(pt)
		loop.append(pts[0])
		canvas.draw_polyline(loop, col, width, true)

	static func chamfer(rect: Rect2, cut_tr: float = 4.0, cut_bl: float = 4.0, cut_tl: float = 0.0, cut_br: float = 0.0) -> PackedVector2Array:
		var x0 := rect.position.x
		var y0 := rect.position.y
		var x1 := rect.end.x
		var y1 := rect.end.y
		if rect.size.x < 4.0 or rect.size.y < 4.0:
			return PackedVector2Array([Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)])
		var max_cut := minf(rect.size.x, rect.size.y) * 0.35
		var tl := clampf(cut_tl, 0.0, max_cut)
		var tr := clampf(cut_tr, 0.0, max_cut)
		var br := clampf(cut_br, 0.0, max_cut)
		var bl := clampf(cut_bl, 0.0, max_cut)
		var raw: Array[Vector2] = []
		if tl > 0.5:
			raw.append(Vector2(x0, y0 + tl))
			raw.append(Vector2(x0 + tl, y0))
		else:
			raw.append(Vector2(x0, y0))
		if tr > 0.5:
			raw.append(Vector2(x1 - tr, y0))
			raw.append(Vector2(x1, y0 + tr))
		else:
			raw.append(Vector2(x1, y0))
		if br > 0.5:
			raw.append(Vector2(x1, y1 - br))
			raw.append(Vector2(x1 - br, y1))
		else:
			raw.append(Vector2(x1, y1))
		if bl > 0.5:
			raw.append(Vector2(x0 + bl, y1))
			raw.append(Vector2(x0, y1 - bl))
		else:
			raw.append(Vector2(x0, y1))
		return PackedVector2Array(raw)

	static func draw_corner_brackets(canvas: CanvasItem, rect: Rect2, col: Color, arm: float = 8.0, width: float = 1.5) -> void:
		if rect.size.x < arm * 2.5 or rect.size.y < arm * 2.5:
			return
		var x0 := rect.position.x
		var y0 := rect.position.y
		var x1 := rect.end.x
		var y1 := rect.end.y
		# Top-Left
		canvas.draw_polyline(PackedVector2Array([Vector2(x0, y0 + arm), Vector2(x0, y0), Vector2(x0 + arm, y0)]), col, width, true)
		# Top-Right
		canvas.draw_polyline(PackedVector2Array([Vector2(x1 - arm, y0), Vector2(x1, y0), Vector2(x1, y0 + arm)]), col, width, true)
		# Bottom-Right
		canvas.draw_polyline(PackedVector2Array([Vector2(x1, y1 - arm), Vector2(x1, y1), Vector2(x1 - arm, y1)]), col, width, true)
		# Bottom-Left
		canvas.draw_polyline(PackedVector2Array([Vector2(x0 + arm, y1), Vector2(x0, y1), Vector2(x0, y1 - arm)]), col, width, true)


static func load_emblem_texture() -> Texture2D:
	if not _emblem_checked:
		_emblem_checked = true
		if ResourceLoader.exists(EMBLEM_RES_PATH):
			var res: Variant = ResourceLoader.load(EMBLEM_RES_PATH)
			if is_instance_valid(res) and res is Texture2D:
				_cached_emblem_tex = res as Texture2D
	return _cached_emblem_tex


static func make_linear_scrim(from_uv: Vector2, to_uv: Vector2, offsets: Array, colors: Array) -> GradientTexture2D:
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


static func make_shadow_label(text: String, font_size: int, col: Color = COL_TEXT_PRIMARY) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.78))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 2 if font_size >= 22 else 1)
	l.add_theme_constant_override("shadow_outline_size", 1 if font_size >= 26 else 0)
	return l


static func make_emblem_rect(sz: float) -> TextureRect:
	var tr := TextureRect.new()
	tr.custom_minimum_size = Vector2(sz, sz)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.texture = load_emblem_texture()
	return tr


static func style_line_edit(le: LineEdit) -> void:
	le.custom_minimum_size.y = 30.0
	le.add_theme_font_size_override("font_size", 12)
	le.add_theme_color_override("font_color", COL_TEXT_PRIMARY)
	le.add_theme_color_override("font_placeholder_color", Color(0.66, 0.70, 0.76, 0.52))
	var n := StyleBoxFlat.new()
	n.bg_color = Color(0.04, 0.048, 0.062, 0.48)
	n.border_color = Color(1.0, 1.0, 1.0, 0.14)
	n.set_border_width_all(0)
	n.border_width_bottom = 1
	n.set_corner_radius_all(0)
	n.content_margin_left = 8.0
	n.content_margin_right = 8.0
	var f := n.duplicate() as StyleBoxFlat
	f.border_color = Color(0.95, 0.96, 0.98, 0.68)
	f.bg_color = Color(0.06, 0.075, 0.098, 0.72)
	le.add_theme_stylebox_override("normal", n)
	le.add_theme_stylebox_override("focus", f)


## ---------------------------------------------------------------------------
## 1. ChamferPanel: Smoked Translucent Frosted Panel + Whisper-Thin Hairline
## ---------------------------------------------------------------------------
class ChamferPanel extends MarginContainer:
	var bg_color: Color = Color(0.042, 0.049, 0.062, 0.76)
	var rim_color: Color = Color(1.0, 1.0, 1.0, 0.12)
	var cut_tr: float = 2.0
	var cut_bl: float = 2.0
	var cut_tl: float = 0.0
	var cut_br: float = 0.0
	var show_header_stripes: bool = false
	var top_accent_color: Color = Color(0.84, 0.71, 0.43, 0.78)
	var show_shadow: bool = true

	func configure_margins(left: float, top: float, right: float, bottom: float) -> void:
		add_theme_constant_override("margin_left", int(left))
		add_theme_constant_override("margin_top", int(top))
		add_theme_constant_override("margin_right", int(right))
		add_theme_constant_override("margin_bottom", int(bottom))

	func _draw() -> void:
		if size.x < 16.0 or size.y < 16.0:
			return
		var rect := Rect2(Vector2.ZERO, size)
		if show_shadow:
			draw_rect(Rect2(1.0, 3.0, size.x, size.y), Color(0.0, 0.0, 0.0, 0.28), true)
		draw_rect(rect, bg_color, true)
		# Crisp 1px ultra-subtle architectural hairline frame (zero loud neon L-brackets)
		draw_rect(rect, Color(1.0, 1.0, 1.0, 0.10), false, 1.0)
		draw_line(Vector2(0.0, 0.5), Vector2(size.x, 0.5), Color(1.0, 1.0, 1.0, 0.16), 1.0, true)
		var bar_w := minf(28.0, size.x * 0.12)
		if bar_w >= 4.0:
			draw_rect(Rect2(0.0, 0.0, bar_w, 2.0), top_accent_color, true)


## ---------------------------------------------------------------------------
## 2. KineticButton: Typography-First Borderless Nav & Matte Alabaster Primary CTA
## ---------------------------------------------------------------------------
class KineticButton extends Button:
	var variant: String = "menu" # "hero_gold" | "menu" | "primary_gold" | "secondary" | "danger" | "ghost" | "brass"
	var label_text: String = ""
	var sub_text: String = ""
	var icon_kind: String = "" # "play" | "drill" | "host" | "join" | "loadout" | "quit" | "back"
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
		add_theme_stylebox_override("disabled", es)
		add_theme_stylebox_override("focus", es)
		mouse_entered.connect(func() -> void: _is_hovered = true)
		mouse_exited.connect(func() -> void: _is_hovered = false)

	func set_label(new_label: String) -> void:
		label_text = new_label
		queue_redraw()

	func _process(delta: float) -> void:
		var target := 1.0 if (_is_hovered and not disabled) else 0.0
		if absf(_hover_t - target) > 0.004:
			_hover_t = lerpf(_hover_t, target, clampf(delta * 15.0, 0.0, 1.0))
			queue_redraw()

	func _draw() -> void:
		if size.x < 16.0 or size.y < 14.0:
			return
		var f := cjk_font if cjk_font != null else get_theme_default_font()
		var slide_x := (6.0 * _hover_t) if variant == "menu" else (3.0 * _hover_t if variant == "ghost" else 0.0)
		var is_primary := variant in ["hero_gold", "primary_gold"]
		var r := Rect2(slide_x, 0.0, size.x - slide_x, size.y)

		if variant == "ghost":
			var g_col := Color(0.84, 0.87, 0.92, 0.72).lerp(Color(0.95, 0.44, 0.44, 0.98), _hover_t)
			if _hover_t > 0.04:
				var line_w := maxf(2.0, 68.0 * _hover_t)
				draw_line(Vector2(slide_x, size.y - 3.0), Vector2(slide_x + line_w, size.y - 3.0), Color(0.88, 0.36, 0.36, 0.75 * _hover_t), 1.2, true)
			if icon_kind != "":
				_draw_icon(Vector2(slide_x + 11.0, size.y * 0.5 + 1.0), Color(0.0, 0.0, 0.0, 0.65), 6.5)
				_draw_icon(Vector2(slide_x + 10.0, size.y * 0.5), g_col, 6.5)
			if f != null:
				var gx := slide_x + (24.0 if icon_kind != "" else 2.0)
				draw_string(f, Vector2(gx + 1.0, size.y * 0.5 + 5.2), label_text, HORIZONTAL_ALIGNMENT_LEFT, size.x - gx, 13, Color(0.0, 0.0, 0.0, 0.75))
				draw_string(f, Vector2(gx, size.y * 0.5 + 4.2), label_text, HORIZONTAL_ALIGNMENT_LEFT, size.x - gx, 13, g_col)
			return

		if variant == "hero_gold":
			# Luxury Matte Alabaster / Ivory Primary CTA (Battlefield / MW / The Finals style!)
			draw_rect(Rect2(r.position.x + 1.0, r.position.y + 3.0, r.size.x, r.size.y), Color(0.0, 0.0, 0.0, 0.26), true)
			var base_col := Color(0.93, 0.94, 0.96, 0.94).lerp(Color(1.0, 1.0, 1.0, 0.99), _hover_t)
			if disabled:
				base_col = Color(0.22, 0.25, 0.30, 0.55)
			draw_rect(r, base_col, true)
			draw_rect(Rect2(r.position.x, r.position.y, 3.0, r.size.y), COL_AMBER, true)
		elif variant == "primary_gold":
			var base_col := Color(0.92, 0.94, 0.96, 0.92).lerp(Color(1.0, 1.0, 1.0, 0.98), _hover_t)
			if disabled:
				base_col = Color(0.20, 0.23, 0.28, 0.55)
			draw_rect(r, base_col, true)
			draw_rect(Rect2(r.position.x, r.position.y, 2.5, r.size.y), COL_AMBER, true)
		elif variant == "menu":
			# Typography-First Borderless Floating Menu Item (NO solid black box at rest!)
			if _hover_t > 0.02:
				draw_rect(r, Color(0.06, 0.08, 0.11, 0.42 * _hover_t), true)
				draw_rect(r, Color(1.0, 1.0, 1.0, 0.14 * _hover_t), false, 1.0)
				draw_rect(Rect2(r.position.x, r.position.y + 4.0, 2.2, maxf(2.0, r.size.y - 8.0)), Color(COL_AMBER.r, COL_AMBER.g, COL_AMBER.b, _hover_t), true)
			else:
				draw_rect(Rect2(r.position.x, r.position.y + r.size.y * 0.5 - 5.0, 1.5, 10.0), Color(1.0, 1.0, 1.0, 0.22), true)
		elif variant == "brass":
			var bg := Color(1.0, 1.0, 1.0, lerpf(0.05, 0.14, _hover_t))
			draw_rect(r, bg, true)
			draw_rect(r, Color(1.0, 1.0, 1.0, lerpf(0.14, 0.36, _hover_t)), false, 1.0)
		elif variant == "danger":
			var bg := Color(0.45, 0.12, 0.13, lerpf(0.28, 0.52, _hover_t))
			draw_rect(r, bg, true)
			draw_rect(r, Color(COL_CRIMSON.r, COL_CRIMSON.g, COL_CRIMSON.b, lerpf(0.42, 0.82, _hover_t)), false, 1.0)
		else:
			var bg := Color(1.0, 1.0, 1.0, lerpf(0.05, 0.13, _hover_t))
			draw_rect(r, bg, true)
			draw_rect(r, Color(1.0, 1.0, 1.0, lerpf(0.12, 0.32, _hover_t)), false, 1.0)

		if f == null:
			return
		var text_col := COL_DARK_INK if (is_primary and not disabled) else COL_TEXT_PRIMARY
		if variant == "brass":
			text_col = COL_TEXT_PRIMARY
		elif variant == "danger":
			text_col = Color(0.98, 0.84, 0.84)
		elif variant == "menu":
			text_col = Color(0.92, 0.94, 0.97, 0.86).lerp(Color.WHITE, _hover_t)

		if variant == "hero_gold":
			var icon_x := r.position.x + 24.0
			if icon_kind != "":
				_draw_icon(Vector2(icon_x, r.get_center().y), COL_DARK_INK, 8.2)
			var tx := r.position.x + (44.0 if icon_kind != "" else 18.0)
			var title_y := r.position.y + (24.0 if sub_text != "" else r.size.y * 0.5 + 6.5)
			draw_string(f, Vector2(tx, title_y), label_text, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 58.0, 18, COL_DARK_INK)
			if sub_text != "":
				draw_string(f, Vector2(tx, r.position.y + 40.0), sub_text, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 58.0, 10, Color(0.22, 0.26, 0.33, 0.88))
			var ax := r.end.x - 20.0 + 3.0 * _hover_t
			var ay := r.get_center().y
			draw_polyline(PackedVector2Array([Vector2(ax - 3.5, ay - 5.0), Vector2(ax + 2.0, ay), Vector2(ax - 3.5, ay + 5.0)]), COL_DARK_INK, 1.8, true)
		elif variant == "menu":
			var icon_x := r.position.x + 18.0
			if icon_kind != "":
				_draw_icon(Vector2(icon_x, r.get_center().y + 1.0), Color(0.0, 0.0, 0.0, 0.65), 6.8)
				_draw_icon(Vector2(icon_x, r.get_center().y), Color(0.86, 0.89, 0.94, 0.72).lerp(COL_AMBER, _hover_t), 6.8)
			var tx := r.position.x + (36.0 if icon_kind != "" else 14.0)
			var ty := r.get_center().y + 5.2
			draw_string(f, Vector2(tx, ty + 1.2), label_text, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 50.0, 15, Color(0.0, 0.0, 0.0, 0.76))
			draw_string(f, Vector2(tx, ty), label_text, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 50.0, 15, text_col)
		else:
			var fsz := 14 if is_primary else (11 if variant == "brass" else 13)
			var ty := r.get_center().y + float(fsz) * 0.36
			if not is_primary:
				draw_string(f, Vector2(r.position.x, ty + 1.0), label_text, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, fsz, Color(0.0, 0.0, 0.0, 0.55))
			draw_string(f, Vector2(r.position.x, ty), label_text, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, fsz, text_col)

	func _draw_icon(c: Vector2, col: Color, s: float) -> void:
		match icon_kind:
			"play":
				Poly.safe_fill(self, PackedVector2Array([
					c + Vector2(-s * 0.55, -s * 0.75),
					c + Vector2(s * 0.85, 0.0),
					c + Vector2(-s * 0.55, s * 0.75),
				]), col)
			"drill":
				draw_arc(c, s * 0.72, 0.0, TAU, 16, col, 1.6, true)
				draw_circle(c, 2.0, col)
				draw_line(c + Vector2(-s, 0.0), c + Vector2(-s * 0.45, 0.0), col, 1.5, true)
				draw_line(c + Vector2(s * 0.45, 0.0), c + Vector2(s, 0.0), col, 1.5, true)
				draw_line(c + Vector2(0.0, -s), c + Vector2(0.0, -s * 0.45), col, 1.5, true)
				draw_line(c + Vector2(0.0, s * 0.45), c + Vector2(0.0, s), col, 1.5, true)
			"host":
				draw_line(c + Vector2(-s * 0.5, s * 0.8), c + Vector2(-s * 0.5, -s * 0.8), col, 1.8, true)
				Poly.safe_fill(self, PackedVector2Array([
					c + Vector2(-s * 0.4, -s * 0.75),
					c + Vector2(s * 0.8, -s * 0.35),
					c + Vector2(-s * 0.4, s * 0.10),
				]), col)
			"join":
				draw_circle(c + Vector2(-s * 0.35, s * 0.35), 2.3, col)
				draw_arc(c + Vector2(-s * 0.35, s * 0.35), s * 0.62, -PI * 0.5, 0.0, 10, col, 1.6, true)
				draw_arc(c + Vector2(-s * 0.35, s * 0.35), s * 1.05, -PI * 0.5, 0.0, 12, col, 1.5, true)
			"loadout":
				var pts := PackedVector2Array([
					c + Vector2(0.0, -s * 0.85), c + Vector2(s * 0.85, 0.0),
					c + Vector2(0.0, s * 0.85), c + Vector2(-s * 0.85, 0.0),
				])
				Poly.outline(self, pts, col, 1.6)
				draw_circle(c, s * 0.28, col)
			"quit":
				draw_arc(c, s * 0.72, -PI * 0.25, PI * 1.25, 14, col, 1.6, true)
				draw_line(c + Vector2(0.0, -s * 0.9), c + Vector2(0.0, -s * 0.1), col, 1.8, true)


## ---------------------------------------------------------------------------
## 3. OctIconButton: 36x36 Sharp Technical Octagonal Utility Icon Button
## ---------------------------------------------------------------------------
class OctIconButton extends Button:
	var icon_mode: String = "window" # "window" | "fullscreen" | "sound_on" | "sound_muted" | "settings"
	var state_active: bool = false
	var _hover_t: float = 0.0
	var _is_hovered: bool = false

	func _ready() -> void:
		custom_minimum_size = Vector2(32.0, 32.0)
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

	func set_icon_mode(mode: String, active: bool = false, tip: String = "") -> void:
		icon_mode = mode
		state_active = active
		if tip != "":
			tooltip_text = tip
		queue_redraw()

	func _process(delta: float) -> void:
		var target := 1.0 if _is_hovered else 0.0
		if absf(_hover_t - target) > 0.004:
			_hover_t = lerpf(_hover_t, target, clampf(delta * 14.0, 0.0, 1.0))
			queue_redraw()

	func _draw() -> void:
		if size.x < 16.0 or size.y < 16.0:
			return
		var rect := Rect2(Vector2.ZERO, size)
		var bg := Color(0.04, 0.048, 0.062, lerpf(0.42, 0.72, _hover_t))
		if state_active and icon_mode == "sound_muted":
			bg = Color(0.28, 0.08, 0.08, 0.68)
		draw_rect(rect, bg, true)

		var rim := Color(COL_CRIMSON.r, COL_CRIMSON.g, COL_CRIMSON.b, 0.72) if icon_mode == "sound_muted" else Color(1.0, 1.0, 1.0, lerpf(0.14, 0.42, _hover_t))
		draw_rect(rect, rim, false, 1.0)

		var c := size * 0.5
		var ic := COL_CRIMSON if icon_mode == "sound_muted" else Color(0.92, 0.94, 0.97, 0.86).lerp(Color.WHITE, _hover_t)
		match icon_mode:
			"window":
				draw_rect(Rect2(c.x - 8.0, c.y - 5.0, 11.5, 9.0), ic, false, 1.5)
				draw_line(Vector2(c.x - 8.0, c.y - 2.5), Vector2(c.x + 3.5, c.y - 2.5), ic, 1.4, true)
				draw_polyline(PackedVector2Array([
					Vector2(c.x - 3.5, c.y - 8.0), Vector2(c.x + 8.0, c.y - 8.0),
					Vector2(c.x + 8.0, c.y + 1.0), Vector2(c.x + 4.5, c.y + 1.0),
				]), Color(ic.r, ic.g, ic.b, 0.72), 1.4, true)
			"fullscreen":
				for sx: float in [-1.0, 1.0]:
					for sy: float in [-1.0, 1.0]:
						var corner := c + Vector2(sx * 7.5, sy * 6.5)
						draw_polyline(PackedVector2Array([
							corner + Vector2(-sx * 4.5, 0.0), corner, corner + Vector2(0.0, -sy * 4.0)
						]), ic, 1.7, true)
			"sound_on":
				Poly.safe_fill(self, PackedVector2Array([
					c + Vector2(-8.0, -3.0), c + Vector2(-4.0, -3.0), c + Vector2(1.0, -7.0),
					c + Vector2(1.0, 7.0), c + Vector2(-4.0, 3.0), c + Vector2(-8.0, 3.0),
				]), ic)
				draw_arc(c + Vector2(1.5, 0.0), 4.5, -0.75, 0.75, 10, ic, 1.5, true)
				draw_arc(c + Vector2(1.5, 0.0), 7.8, -0.82, 0.82, 12, Color(ic.r, ic.g, ic.b, 0.72), 1.4, true)
			"sound_muted":
				Poly.safe_fill(self, PackedVector2Array([
					c + Vector2(-8.0, -3.0), c + Vector2(-4.0, -3.0), c + Vector2(1.0, -7.0),
					c + Vector2(1.0, 7.0), c + Vector2(-4.0, 3.0), c + Vector2(-8.0, 3.0),
				]), Color(ic.r, ic.g, ic.b, 0.85))
				draw_line(c + Vector2(3.5, -3.5), c + Vector2(9.0, 3.5), ic, 1.8, true)
				draw_line(c + Vector2(9.0, -3.5), c + Vector2(3.5, 3.5), ic, 1.8, true)
			"settings":
				draw_arc(c, 5.2, 0.0, TAU, 18, ic, 1.8, true)
				draw_circle(c, 2.0, ic)
				for k in range(8):
					var a := float(k) * (TAU / 8.0)
					var d := Vector2(cos(a), sin(a))
					draw_line(c + d * 5.8, c + d * 8.6, ic, 2.0, true)


## ---------------------------------------------------------------------------
## 4. SkewChipButton: Crisp Technical Rectilinear Selector Chip
## ---------------------------------------------------------------------------
class SkewChipButton extends Button:
	var label_text: String = ""
	var is_selected: bool = false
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
		if size.x < 14.0 or size.y < 14.0:
			return
		var rect := Rect2(Vector2.ZERO, size)
		var bg := Color(1.0, 1.0, 1.0, 0.14 + 0.04 * _hover_t) if is_selected else Color(1.0, 1.0, 1.0, lerpf(0.03, 0.08, _hover_t))
		draw_rect(rect, bg, true)

		var rim := Color(1.0, 1.0, 1.0, 0.36) if is_selected else Color(1.0, 1.0, 1.0, lerpf(0.10, 0.24, _hover_t))
		draw_rect(rect, rim, false, 1.0)
		if is_selected and size.x > 4.0:
			draw_rect(Rect2(0.0, size.y - 2.0, size.x, 2.0), COL_AMBER, true)

		var f := cjk_font if cjk_font != null else get_theme_default_font()
		if f != null:
			var col := Color.WHITE if is_selected else COL_TEXT_MUTED.lerp(COL_TEXT_PRIMARY, _hover_t)
			draw_string(f, Vector2(0.0, size.y * 0.5 + 4.5), label_text, HORIZONTAL_ALIGNMENT_CENTER, size.x, 12, col)


## ---------------------------------------------------------------------------
## 5. NavRibbonTab: Sharp Technical Top Ribbon Tab
## ---------------------------------------------------------------------------
class NavRibbonTab extends Button:
	var label_text: String = ""
	var is_selected: bool = false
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
		if size.x < 20.0 or size.y < 16.0:
			return
		# Pure borderless floating typography tab (matches Homepage minimalism!)
		if is_selected:
			draw_rect(Rect2(4.0, size.y - 2.0, maxf(2.0, size.x - 8.0), 2.0), COL_AMBER, true)
		elif _hover_t > 0.04:
			draw_rect(Rect2(8.0, size.y - 1.5, maxf(2.0, (size.x - 16.0) * _hover_t), 1.5), Color(1.0, 1.0, 1.0, 0.35 * _hover_t), true)

		var f := cjk_font if cjk_font != null else get_theme_default_font()
		if f != null:
			var col := Color.WHITE if is_selected else COL_TEXT_MUTED.lerp(COL_TEXT_PRIMARY, _hover_t)
			draw_string(f, Vector2(0.0, size.y * 0.5 + 4.8), label_text, HORIZONTAL_ALIGNMENT_CENTER, size.x, 13, Color(0.0, 0.0, 0.0, 0.72))
			draw_string(f, Vector2(0.0, size.y * 0.5 + 3.8), label_text, HORIZONTAL_ALIGNMENT_CENTER, size.x, 13, col)


## ---------------------------------------------------------------------------
## 6. SectionHeader: Minimalist Hairline Section Label
## ---------------------------------------------------------------------------
class SectionHeader extends Control:
	var title_text: String = ""
	var right_text: String = ""
	var cjk_font: Font = null
	var accent_color: Color = Color(0.84, 0.71, 0.43, 0.85)

	func _ready() -> void:
		custom_minimum_size = Vector2(120.0, 18.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_right_hint(txt: String, col: Color = Color(0.84, 0.71, 0.43, 0.85)) -> void:
		right_text = txt
		accent_color = col
		queue_redraw()

	func _draw() -> void:
		if size.x < 30.0:
			return
		var f := cjk_font if cjk_font != null else get_theme_default_font()
		var cy := size.y * 0.5
		draw_rect(Rect2(0.0, cy - 3.5, 2.0, 7.0), COL_AMBER, true)
		var text_end_x := 76.0
		if f != null:
			draw_string(f, Vector2(8.0, cy + 4.0), title_text, HORIZONTAL_ALIGNMENT_LEFT, size.x - 8.0, 11, COL_TEXT_MUTED)
			text_end_x = 8.0 + f.get_string_size(title_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 10.0
			if right_text != "":
				draw_string(f, Vector2(text_end_x, cy + 3.8), right_text, HORIZONTAL_ALIGNMENT_RIGHT, maxf(20.0, size.x - text_end_x), 10, accent_color)
				return
		if size.x - text_end_x > 16.0:
			draw_line(Vector2(text_end_x, cy), Vector2(size.x, cy), Color(1.0, 1.0, 1.0, 0.10), 1.0, true)


## ---------------------------------------------------------------------------
## 7. RadarPulseDot: Animated Signal Cyan/Emerald Discovery Pulse Indicator
## ---------------------------------------------------------------------------
class RadarPulseDot extends Control:
	var active: bool = true
	var _phase: float = 0.0

	func _ready() -> void:
		custom_minimum_size = Vector2(16.0, 16.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(delta: float) -> void:
		if not is_visible_in_tree() or not active:
			return
		_phase = fmod(_phase + delta * 1.15, 1.0)
		queue_redraw()

	func _draw() -> void:
		if size.x < 4.0 or size.y < 4.0:
			return
		var c := size * 0.5
		var ring_r := lerpf(3.0, 7.5, _phase)
		draw_arc(c, ring_r, 0.0, TAU, 16, Color(COL_CYAN.r, COL_CYAN.g, COL_CYAN.b, (1.0 - _phase) * 0.85), 1.4, true)
		draw_circle(c, 3.0, COL_EMERALD)


## ---------------------------------------------------------------------------
## 8. SquadRosterCard: Tactical Lobby Peer Card with Faction Tag & 3-Bar Signal
## ---------------------------------------------------------------------------
class SquadRosterCard extends Control:
	var cjk_font: Font = null
	var peer_name: String = "科大干员"
	var team: String = "blue"
	var is_host_peer: bool = false
	var is_local_peer: bool = false
	var ping_ms: int = 0

	func _ready() -> void:
		custom_minimum_size = Vector2(200.0, 38.0)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if size.x < 80.0 or size.y < 24.0:
			return
		var f := cjk_font if cjk_font != null else get_theme_default_font()
		var t_norm := team.strip_edges().to_lower()
		var fac_col := COL_COBALT if t_norm == "blue" else (COL_CRIMSON if t_norm == "red" else COL_AMBER)
		var rect := Rect2(Vector2.ZERO, size)
		var bg := Color(1.0, 1.0, 1.0, 0.06 if is_local_peer else 0.025)
		draw_rect(rect, bg, true)
		draw_line(Vector2(0.0, size.y - 0.5), Vector2(size.x, size.y - 0.5), Color(1.0, 1.0, 1.0, 0.08), 1.0, true)
		draw_rect(Rect2(0.0, 4.0, 2.5, maxf(4.0, size.y - 8.0)), fac_col, true)

		var sc := Vector2(22.0, size.y * 0.5)
		var sh := PackedVector2Array([
			sc + Vector2(0.0, -8.0), sc + Vector2(7.0, 0.0), sc + Vector2(0.0, 8.0), sc + Vector2(-7.0, 0.0),
		])
		Poly.safe_fill(self, sh, fac_col)
		Poly.outline(self, sh, COL_TEXT_PRIMARY, 1.0)

		if f != null:
			var nx := 38.0
			if is_host_peer:
				draw_string(f, Vector2(nx, size.y * 0.5 + 4.5), "★ 房主", HORIZONTAL_ALIGNMENT_LEFT, 48.0, 11, COL_AMBER)
				nx += 48.0
			var disp := peer_name + (" (我)" if is_local_peer else "")
			draw_string(f, Vector2(nx, size.y * 0.5 + 5.0), disp, HORIZONTAL_ALIGNMENT_LEFT, maxf(40.0, size.x - nx - 118.0), 13, COL_TEXT_PRIMARY)
			var team_zh := "蓝队" if t_norm == "blue" else ("红队" if t_norm == "red" else "混战")
			draw_string(f, Vector2(size.x - 118.0, size.y * 0.5 + 4.5), team_zh, HORIZONTAL_ALIGNMENT_CENTER, 38.0, 11, fac_col.lightened(0.25))

		var bars := 3 if (is_host_peer or ping_ms < 60) else (2 if ping_ms < 140 else 1)
		var sig_col := COL_EMERALD if bars == 3 else (COL_AMBER if bars == 2 else COL_CRIMSON)
		var bx := size.x - 74.0
		var base_y := size.y * 0.5 + 6.0
		for b in range(3):
			var bh := 5.0 + float(b) * 3.5
			var bc := sig_col if b < bars else Color(1.0, 1.0, 1.0, 0.18)
			draw_rect(Rect2(bx + float(b) * 5.0, base_y - bh, 3.2, bh), bc, true)
		if f != null:
			var p_txt := "本机" if is_host_peer else "%d ms" % ping_ms
			draw_string(f, Vector2(size.x - 56.0, size.y * 0.5 + 4.5), p_txt, HORIZONTAL_ALIGNMENT_RIGHT, 46.0, 11, sig_col)


## ---------------------------------------------------------------------------
## 9. WingedScoreboard: Low-Profile Minimalist Smoked-Glass Match Header
## ---------------------------------------------------------------------------
class WingedScoreboard extends Control:
	var cjk_font: Font = null
	var mode_str: String = "tdm"
	var left_score: int = 0
	var right_score: int = 0
	var target_score: int = 25
	var timer_text: String = "08:00"

	func _ready() -> void:
		custom_minimum_size = Vector2(248.0, 32.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if size.x < 240.0 or size.y < 28.0:
			return
		var f := cjk_font if cjk_font != null else get_theme_default_font()
		var cx := size.x * 0.5
		var h := 28.0
		var y0 := 2.0

		if mode_str in ["tdm", "domination"]:
			var outer := Rect2(cx - 118.0, y0, 236.0, h)
			draw_rect(outer, Color(0.038, 0.046, 0.060, 0.56), true)
			draw_rect(outer, Color(1.0, 1.0, 1.0, 0.12), false, 1.0)
			# Restrained 2px bottom team underlines (zero loud giant red/blue slabs!)
			draw_rect(Rect2(cx - 118.0, y0 + h - 2.0, 74.0, 2.0), Color(0.32, 0.58, 0.90, 0.90), true)
			draw_rect(Rect2(cx + 44.0, y0 + h - 2.0, 74.0, 2.0), Color(0.86, 0.34, 0.34, 0.90), true)
			# Hairline vertical dividers around center clock
			draw_line(Vector2(cx - 42.0, y0 + 5.0), Vector2(cx - 42.0, y0 + h - 5.0), Color(1.0, 1.0, 1.0, 0.12), 1.0, true)
			draw_line(Vector2(cx + 42.0, y0 + 5.0), Vector2(cx + 42.0, y0 + h - 5.0), Color(1.0, 1.0, 1.0, 0.12), 1.0, true)

			if f != null:
				draw_string(f, Vector2(cx - 112.0, y0 + 18.0), "蓝", HORIZONTAL_ALIGNMENT_LEFT, 18.0, 10, Color(0.56, 0.78, 0.98, 0.85))
				draw_string(f, Vector2(cx - 96.0, y0 + 20.0), str(left_score), HORIZONTAL_ALIGNMENT_CENTER, 50.0, 17, COL_TEXT_PRIMARY)
				draw_string(f, Vector2(cx + 46.0, y0 + 20.0), str(right_score), HORIZONTAL_ALIGNMENT_CENTER, 50.0, 17, COL_TEXT_PRIMARY)
				draw_string(f, Vector2(cx + 94.0, y0 + 18.0), "红", HORIZONTAL_ALIGNMENT_RIGHT, 18.0, 10, Color(0.95, 0.52, 0.52, 0.85))
				draw_string(f, Vector2(cx - 40.0, y0 + 16.5 if (target_score > 0 and target_score < 9000) else y0 + 19.5), timer_text, HORIZONTAL_ALIGNMENT_CENTER, 80.0, 12, COL_TEXT_PRIMARY)
				if target_score > 0 and target_score < 9000:
					draw_string(f, Vector2(cx - 40.0, y0 + 26.0), "%d" % target_score, HORIZONTAL_ALIGNMENT_CENTER, 80.0, 8, Color(0.70, 0.75, 0.82, 0.72))
		elif mode_str == "sandbox":
			var s_rect := Rect2(cx - 98.0, y0, 196.0, h)
			draw_rect(s_rect, Color(0.038, 0.046, 0.060, 0.56), true)
			draw_rect(s_rect, Color(1.0, 1.0, 1.0, 0.12), false, 1.0)
			draw_rect(Rect2(s_rect.position.x, y0 + h - 2.0, s_rect.size.x, 2.0), COL_CYAN, true)
			draw_line(Vector2(cx + 10.0, y0 + 6.0), Vector2(cx + 10.0, y0 + h - 6.0), Color(1.0, 1.0, 1.0, 0.12), 1.0, true)
			if f != null:
				draw_string(f, Vector2(cx - 88.0, y0 + 18.5), "自由沙盒", HORIZONTAL_ALIGNMENT_LEFT, 92.0, 12, COL_CYAN)
				draw_string(f, Vector2(cx + 14.0, y0 + 18.5), timer_text, HORIZONTAL_ALIGNMENT_RIGHT, 74.0, 13, COL_TEXT_PRIMARY)
		else:
			var f_rect := Rect2(cx - 98.0, y0, 196.0, h)
			draw_rect(f_rect, Color(0.038, 0.046, 0.060, 0.56), true)
			draw_rect(f_rect, Color(1.0, 1.0, 1.0, 0.12), false, 1.0)
			draw_rect(Rect2(f_rect.position.x, y0 + h - 2.0, f_rect.size.x, 2.0), COL_AMBER, true)
			if f != null:
				draw_string(f, Vector2(cx - 86.0, y0 + 19.0), "%d / %d" % [left_score, target_score], HORIZONTAL_ALIGNMENT_LEFT, 96.0, 14, COL_TEXT_PRIMARY)
				draw_string(f, Vector2(cx + 8.0, y0 + 19.0), timer_text, HORIZONTAL_ALIGNMENT_RIGHT, 78.0, 13, COL_TEXT_MUTED)


## ---------------------------------------------------------------------------
## 10. MinimalTabButton: Pure Borderless Minimalist Text Choice (Zero Boxes!)
## ---------------------------------------------------------------------------
class MinimalTabButton extends Button:
	var label_text: String = ""
	var is_selected: bool = false
	var cjk_font: Font = null
	var _hover_t: float = 0.0
	var _is_hovered: bool = false

	func _ready() -> void:
		text = ""
		flat = true
		focus_mode = Control.FOCUS_NONE
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		custom_minimum_size = Vector2(54.0, 28.0)
		var es := StyleBoxEmpty.new()
		add_theme_stylebox_override("normal", es)
		add_theme_stylebox_override("hover", es)
		add_theme_stylebox_override("pressed", es)
		add_theme_stylebox_override("disabled", es)
		add_theme_stylebox_override("focus", es)
		mouse_entered.connect(func() -> void: _is_hovered = true)
		mouse_exited.connect(func() -> void: _is_hovered = false)

	func set_selected(sel: bool) -> void:
		is_selected = sel
		queue_redraw()

	func _process(delta: float) -> void:
		var target := 1.0 if (_is_hovered and not disabled) else 0.0
		if absf(_hover_t - target) > 0.004:
			_hover_t = lerpf(_hover_t, target, clampf(delta * 15.0, 0.0, 1.0))
			queue_redraw()

	func _draw() -> void:
		if size.x < 12.0 or size.y < 12.0:
			return
		var f := cjk_font if cjk_font != null else get_theme_default_font()
		var base_a := 0.35 if disabled else 1.0
		if is_selected:
			var uw := maxf(10.0, size.x - 10.0)
			draw_rect(Rect2((size.x - uw) * 0.5, size.y - 2.0, uw, 2.0), Color(COL_AMBER.r, COL_AMBER.g, COL_AMBER.b, base_a), true)
		elif _hover_t > 0.04:
			var hw := maxf(6.0, (size.x - 14.0) * _hover_t)
			draw_rect(Rect2((size.x - hw) * 0.5, size.y - 1.5, hw, 1.5), Color(1.0, 1.0, 1.0, 0.28 * _hover_t * base_a), true)
		if f != null:
			var col := Color(1.0, 1.0, 1.0, base_a) if is_selected else COL_TEXT_MUTED.lerp(COL_TEXT_PRIMARY, _hover_t)
			col.a *= base_a
			draw_string(f, Vector2(0.0, size.y * 0.5 + 4.8), label_text, HORIZONTAL_ALIGNMENT_CENTER, size.x, 13, Color(0.0, 0.0, 0.0, 0.65 * base_a))
			draw_string(f, Vector2(0.0, size.y * 0.5 + 3.8), label_text, HORIZONTAL_ALIGNMENT_CENTER, size.x, 13, col)


## ---------------------------------------------------------------------------
## 11. MinimalSlider: Whisper-Thin Champagne-Gold Minimalist Slider Row
##     Supports continuous numbers AND discrete labeled tiers (e.g. 难度 / 画质)!
## ---------------------------------------------------------------------------
class MinimalSlider extends Control:
	signal value_changed(new_value: float)

	var title_text: String = ""
	var cjk_font: Font = null
	var min_value: float = 0.0
	var max_value: float = 10.0
	var step_value: float = 1.0
	var value: float = 5.0
	var suffix_text: String = ""
	var decimal_places: int = 0
	var discrete_labels: PackedStringArray = PackedStringArray()

	var _dragging: bool = false
	var _hovered: bool = false
	var _hover_t: float = 0.0

	func _ready() -> void:
		custom_minimum_size = Vector2(220.0, 42.0)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		mouse_entered.connect(func() -> void: _hovered = true)
		mouse_exited.connect(func() -> void: _hovered = false)

	func configure_range(p_title: String, p_min: float, p_max: float, p_step: float, p_val: float, p_suffix: String = "", p_decimals: int = 0) -> void:
		title_text = p_title
		min_value = p_min
		max_value = maxf(p_min + 0.001, p_max)
		step_value = maxf(0.001, p_step)
		suffix_text = p_suffix
		decimal_places = p_decimals
		discrete_labels = PackedStringArray()
		set_value_no_signal(p_val)

	func configure_discrete(p_title: String, labels: PackedStringArray, p_index: int) -> void:
		title_text = p_title
		discrete_labels = labels
		min_value = 0.0
		max_value = float(maxi(1, labels.size() - 1))
		step_value = 1.0
		suffix_text = ""
		decimal_places = 0
		set_value_no_signal(float(clampi(p_index, 0, maxi(0, labels.size() - 1))))

	func set_value_no_signal(v: float) -> void:
		var snapped_v := snappedf(clampf(v, min_value, max_value), step_value)
		value = clampf(snapped_v, min_value, max_value)
		queue_redraw()

	func set_value(v: float) -> void:
		var prev := value
		set_value_no_signal(v)
		if absf(value - prev) > 0.0001:
			value_changed.emit(value)

	func _format_display() -> String:
		if not discrete_labels.is_empty():
			var idx := clampi(int(round(value)), 0, discrete_labels.size() - 1)
			return discrete_labels[idx]
		if decimal_places <= 0:
			return "%d%s" % [int(round(value)), suffix_text]
		return ("%." + str(decimal_places) + "f%s") % [value, suffix_text]

	func _track_x0() -> float:
		return 6.0

	func _track_x1() -> float:
		return maxf(18.0, size.x - 6.0)

	func _apply_x(lx: float) -> void:
		var x0 := _track_x0()
		var x1 := _track_x1()
		var t := clampf((lx - x0) / maxf(1.0, x1 - x0), 0.0, 1.0)
		var raw := lerpf(min_value, max_value, t)
		set_value(raw)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_dragging = true
					_apply_x(mb.position.x)
					accept_event()
				elif _dragging:
					_dragging = false
					queue_redraw()
					accept_event()
		elif event is InputEventMouseMotion and _dragging:
			_apply_x((event as InputEventMouseMotion).position.x)
			accept_event()

	func _process(delta: float) -> void:
		var target := 1.0 if (_hovered or _dragging) else 0.0
		if absf(_hover_t - target) > 0.004:
			_hover_t = lerpf(_hover_t, target, clampf(delta * 15.0, 0.0, 1.0))
			queue_redraw()

	func _draw() -> void:
		if size.x < 30.0 or size.y < 24.0:
			return
		var f := cjk_font if cjk_font != null else get_theme_default_font()
		var x0 := _track_x0()
		var x1 := _track_x1()
		var track_w := maxf(10.0, x1 - x0)
		var frac := clampf((value - min_value) / maxf(0.001, max_value - min_value), 0.0, 1.0)
		var knob_x := x0 + track_w * frac
		var track_y := size.y - 10.0

		if f != null:
			var lbl_col := COL_TEXT_MUTED.lerp(COL_TEXT_PRIMARY, _hover_t * 0.65)
			draw_string(f, Vector2(0.0, 15.0), title_text, HORIZONTAL_ALIGNMENT_LEFT, size.x * 0.62, 12, Color(0.0, 0.0, 0.0, 0.68))
			draw_string(f, Vector2(0.0, 14.0), title_text, HORIZONTAL_ALIGNMENT_LEFT, size.x * 0.62, 12, lbl_col)
			var val_col := COL_AMBER if _dragging else COL_TEXT_PRIMARY
			var vtxt := _format_display()
			draw_string(f, Vector2(size.x * 0.45, 15.0), vtxt, HORIZONTAL_ALIGNMENT_RIGHT, size.x * 0.55, 13, Color(0.0, 0.0, 0.0, 0.68))
			draw_string(f, Vector2(size.x * 0.45, 14.0), vtxt, HORIZONTAL_ALIGNMENT_RIGHT, size.x * 0.55, 13, val_col)

		# Whisper-thin track rail
		draw_rect(Rect2(x0, track_y - 1.0, track_w, 2.0), Color(1.0, 1.0, 1.0, lerpf(0.16, 0.28, _hover_t)), true)
		var fill_w := knob_x - x0
		if fill_w >= 1.5:
			draw_rect(Rect2(x0, track_y - 1.0, fill_w, 2.0), COL_AMBER, true)

		# Subtle step tick marks for discrete labeled sliders (e.g. 3-tier 难度 / 画质)
		if discrete_labels.size() >= 2:
			var count := discrete_labels.size()
			for i in range(count):
				var tx := x0 + track_w * (float(i) / float(count - 1))
				var reached := float(i) <= value + 0.01
				draw_circle(Vector2(tx, track_y), 2.1, COL_AMBER if reached else Color(1.0, 1.0, 1.0, 0.30))

		# Minimalist alabaster thumb dot
		var r := lerpf(4.4, 5.8, _hover_t)
		if _hover_t > 0.05:
			draw_circle(Vector2(knob_x, track_y), r + 3.2, Color(COL_AMBER.r, COL_AMBER.g, COL_AMBER.b, 0.20 * _hover_t))
		draw_circle(Vector2(knob_x, track_y), r, COL_TEXT_PRIMARY)


## ---------------------------------------------------------------------------
## 12. MinimalToggleRow: Borderless Hairline Switch Row (Zero Blocky Buttons!)
## ---------------------------------------------------------------------------
class MinimalToggleRow extends Control:
	signal toggled(pressed: bool)

	var title_text: String = ""
	var on_text: String = "开启"
	var off_text: String = "关闭"
	var is_on: bool = false
	var cjk_font: Font = null

	var _hovered: bool = false
	var _hover_t: float = 0.0
	var _knob_t: float = 0.0

	func _ready() -> void:
		custom_minimum_size = Vector2(200.0, 30.0)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		mouse_entered.connect(func() -> void: _hovered = true)
		mouse_exited.connect(func() -> void: _hovered = false)

	func set_state_no_signal(val: bool) -> void:
		is_on = val
		_knob_t = 1.0 if val else 0.0
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				is_on = not is_on
				toggled.emit(is_on)
				queue_redraw()
				accept_event()

	func _process(delta: float) -> void:
		var dirty := false
		var ht := 1.0 if _hovered else 0.0
		if absf(_hover_t - ht) > 0.004:
			_hover_t = lerpf(_hover_t, ht, clampf(delta * 15.0, 0.0, 1.0))
			dirty = true
		var kt := 1.0 if is_on else 0.0
		if absf(_knob_t - kt) > 0.004:
			_knob_t = lerpf(_knob_t, kt, clampf(delta * 16.0, 0.0, 1.0))
			dirty = true
		if dirty:
			queue_redraw()

	func _draw() -> void:
		if size.x < 60.0 or size.y < 18.0:
			return
		var f := cjk_font if cjk_font != null else get_theme_default_font()
		var cy := size.y * 0.5
		if f != null:
			var lbl_col := COL_TEXT_MUTED.lerp(COL_TEXT_PRIMARY, _hover_t * 0.7)
			draw_string(f, Vector2(0.0, cy + 5.0), title_text, HORIZONTAL_ALIGNMENT_LEFT, size.x - 96.0, 12, Color(0.0, 0.0, 0.0, 0.65))
			draw_string(f, Vector2(0.0, cy + 4.0), title_text, HORIZONTAL_ALIGNMENT_LEFT, size.x - 96.0, 12, lbl_col)
			var st_txt := on_text if is_on else off_text
			var st_col := COL_AMBER if is_on else COL_TEXT_MUTED
			draw_string(f, Vector2(size.x - 96.0, cy + 4.0), st_txt, HORIZONTAL_ALIGNMENT_RIGHT, 52.0, 11, st_col)

		var sw_w := 32.0
		var sw_h := 14.0
		var sx := size.x - sw_w
		var sy := cy - sw_h * 0.5
		var track_col := Color(COL_AMBER.r, COL_AMBER.g, COL_AMBER.b, 0.34).lerp(Color(1.0, 1.0, 1.0, 0.14), 1.0 - _knob_t)
		draw_rect(Rect2(sx, sy, sw_w, sw_h), track_col, true)
		draw_rect(Rect2(sx, sy, sw_w, sw_h), Color(COL_AMBER.r, COL_AMBER.g, COL_AMBER.b, 0.75) if is_on else Color(1.0, 1.0, 1.0, lerpf(0.20, 0.42, _hover_t)), false, 1.0)
		var kx := lerpf(sx + 7.0, sx + sw_w - 7.0, _knob_t)
		draw_circle(Vector2(kx, cy), 4.2, COL_TEXT_PRIMARY if is_on else Color(0.80, 0.84, 0.90, 0.85))

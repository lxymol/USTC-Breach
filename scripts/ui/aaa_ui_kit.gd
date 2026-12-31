class_name AAAUIKit
extends Object
## Modern Tactical Military FPS Visual Toolkit (《科大战境 // USTC: BREACH》)
## Design Language: Valorant / MWIII / Delta Force / BF2042
##   - Matte Gunmetal (0.045, 0.060, 0.082, 0.90) + Tactical Slate (0.082, 0.105, 0.140, 0.88)
##   - Hairline Grid (0.22, 0.30, 0.40, 0.45) + 1px technical frames & corner L-brackets
##   - Friendly Cobalt #2B7AE4 | Signal Cyan #22B8CF | Tactical Amber #F59E0B | Hostile Crimson #EF4444
##   - ZERO vertical pipe "|" dividers | Strict non-degenerate polygon/bar guards (stderr == 0 B)

const EMBLEM_RES_PATH: String = "res://assets/ui/ustc_emblem.png"

# Modern Tactical FPS Core Palette
const COL_GUNMETAL := Color(0.045, 0.060, 0.082, 0.90)
const COL_SLATE := Color(0.082, 0.105, 0.140, 0.88)
const COL_GRID_LINE := Color(0.22, 0.30, 0.40, 0.45)
const COL_COBALT := Color(0.169, 0.478, 0.894, 1.0)         # #2B7AE4 Friendly Cobalt
const COL_CYAN := Color(0.133, 0.722, 0.812, 1.0)           # #22B8CF Signal Cyan
const COL_AMBER := Color(0.961, 0.620, 0.043, 1.0)          # #F59E0B Tactical Amber
const COL_DATUM_AMBER := Color(0.851, 0.643, 0.255, 1.0)    # #D9A441 Restrained Datum Amber
const COL_CRIMSON := Color(0.937, 0.267, 0.267, 1.0)        # #EF4444 Hostile Crimson
const COL_TEXT_PRIMARY := Color(0.945, 0.961, 0.976, 1.0)   # #F1F5F9 Tactical White
const COL_TEXT_MUTED := Color(0.545, 0.608, 0.690, 0.94)    # #8B9BB0 Muted Telemetry
const COL_EMERALD := Color(0.133, 0.773, 0.369, 1.0)        # #22C55E Tactical Ready Green

# Backward-Compatible Semantic Aliases (mapped cleanly to Tactical FPS Palette)
const COL_OBSIDIAN_GLASS := Color(0.045, 0.060, 0.082, 0.90)
const COL_OBSIDIAN_SOLID := Color(0.038, 0.050, 0.070, 0.95)
const COL_OBSIDIAN_CARD := Color(0.082, 0.105, 0.140, 0.88)
const COL_OBSIDIAN_HOVER := Color(0.118, 0.152, 0.204, 0.94)
const COL_GOLD_BRIGHT := Color(0.961, 0.620, 0.043, 1.0)    # Tactical Amber #F59E0B
const COL_GOLD_DEEP := Color(0.169, 0.478, 0.894, 1.0)      # Tactical Cobalt #2B7AE4
const COL_CHAMPAGNE := Color(0.133, 0.722, 0.812, 1.0)      # Signal Cyan #22B8CF
const COL_IVORY := Color(0.945, 0.961, 0.976, 1.0)          # #F1F5F9
const COL_IVORY_MUTED := Color(0.545, 0.608, 0.690, 0.94)   # #8B9BB0
const COL_DARK_INK := Color(0.045, 0.060, 0.082, 1.0)
const COL_USTC_BLUE := Color(0.169, 0.478, 0.894, 1.0)      # #2B7AE4
const COL_AZURE := Color(0.133, 0.722, 0.812, 1.0)          # #22B8CF
const COL_RIM_SUBTLE := Color(0.22, 0.30, 0.40, 0.45)
const COL_RIM_GOLD := Color(0.133, 0.722, 0.812, 0.56)

static var _cached_emblem_tex: Texture2D = null
static var _emblem_checked: bool = false


## Inner static polygon & technical bracket helpers (Release-safe & stderr=0B guarded)
class Poly:
	static func safe_fill(canvas: CanvasItem, pts: PackedVector2Array, col: Color) -> void:
		var n := pts.size()
		if n < 3:
			return
		var area2 := 0.0
		for i in range(n):
			var a := pts[i]
			var b := pts[(i + 1) % n]
			area2 += a.x * b.y - b.x * a.y
		if absf(area2) * 0.5 > 0.5:
			canvas.draw_colored_polygon(pts, col)

	static func outline(canvas: CanvasItem, pts: PackedVector2Array, col: Color, width: float = 1.0) -> void:
		if pts.size() < 3:
			return
		var loop := PackedVector2Array()
		for pt in pts:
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
			var res := ResourceLoader.load(EMBLEM_RES_PATH)
			if res is Texture2D:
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
	le.custom_minimum_size.y = 32.0
	le.add_theme_font_size_override("font_size", 13)
	le.add_theme_color_override("font_color", COL_TEXT_PRIMARY)
	le.add_theme_color_override("font_placeholder_color", Color(0.545, 0.608, 0.690, 0.65))
	var n := StyleBoxFlat.new()
	n.bg_color = Color(0.035, 0.048, 0.068, 0.94)
	n.border_color = COL_GRID_LINE
	n.set_border_width_all(1)
	n.border_width_bottom = 2
	n.set_corner_radius_all(0)
	n.content_margin_left = 10.0
	n.content_margin_right = 10.0
	var f := n.duplicate() as StyleBoxFlat
	f.border_color = COL_CYAN
	f.bg_color = Color(0.055, 0.075, 0.106, 0.98)
	le.add_theme_stylebox_override("normal", n)
	le.add_theme_stylebox_override("focus", f)


## ---------------------------------------------------------------------------
## 1. ChamferPanel: Sharp Rectilinear Tactical Frame + 1px Grid & L-Brackets
## ---------------------------------------------------------------------------
class ChamferPanel extends MarginContainer:
	var bg_color: Color = Color(0.045, 0.060, 0.082, 0.90)
	var rim_color: Color = Color(0.22, 0.30, 0.40, 0.65)
	var cut_tr: float = 4.0
	var cut_bl: float = 4.0
	var cut_tl: float = 0.0
	var cut_br: float = 0.0
	var show_header_stripes: bool = true
	var top_accent_color: Color = Color(0.133, 0.722, 0.812, 0.92) # Signal Cyan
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
		var eff_tr := minf(cut_tr, 6.0)
		var eff_bl := minf(cut_bl, 6.0)
		var eff_tl := minf(cut_tl, 6.0)
		var eff_br := minf(cut_br, 6.0)
		var poly := Poly.chamfer(rect, eff_tr, eff_bl, eff_tl, eff_br)

		if show_shadow:
			var sh := PackedVector2Array()
			for pt in poly:
				sh.append(pt + Vector2(2.0, 4.0))
			Poly.safe_fill(self, sh, Color(0.0, 0.0, 0.0, 0.46))

		Poly.safe_fill(self, poly, bg_color)

		# Subtle top technical header band (no fantasy stripes)
		if show_header_stripes and size.y > 60.0:
			var hdr_h := minf(32.0, size.y * 0.22)
			draw_rect(Rect2(1.0, 1.0, size.x - 2.0, hdr_h), Color(0.133, 0.722, 0.812, 0.045), true)
			draw_line(Vector2(1.0, hdr_h), Vector2(size.x - 1.0, hdr_h), Color(0.22, 0.30, 0.40, 0.32), 1.0, true)

		# 1px hairline technical frame + corner L-brackets
		Poly.outline(self, poly, Color(0.22, 0.30, 0.40, 0.55), 1.0)
		var top_x0 := eff_tl
		var top_x1 := size.x - eff_tr
		if top_x1 - top_x0 > 12.0:
			draw_line(Vector2(top_x0, 0.6), Vector2(top_x1, 0.6), rim_color, 1.0, true)
			var bar_w := minf(44.0, (top_x1 - top_x0) * 0.24)
			if bar_w >= 4.0:
				draw_rect(Rect2(top_x0, 0.0, bar_w, 2.5), top_accent_color, true)
		Poly.draw_corner_brackets(self, Rect2(1.0, 1.0, size.x - 2.0, size.y - 2.0), Color(top_accent_color.r, top_accent_color.g, top_accent_color.b, 0.72), 7.0, 1.4)


## ---------------------------------------------------------------------------
## 2. KineticButton: Crisp Rectilinear Tactical Action & Menu Button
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
		var slide_x := (8.0 * _hover_t) if variant == "menu" else (3.0 * _hover_t if variant == "ghost" else 0.0)
		var is_primary := variant in ["hero_gold", "primary_gold"]
		var cut := 4.0 if variant == "hero_gold" else (2.0 if variant in ["menu", "primary_gold"] else 0.0)
		var r := Rect2(slide_x, 0.0, size.x - slide_x, size.y)

		if variant == "ghost":
			var g_col := COL_TEXT_MUTED.lerp(COL_CRIMSON, _hover_t)
			if _hover_t > 0.04:
				var line_w := maxf(2.0, 82.0 * _hover_t)
				draw_line(Vector2(slide_x, size.y - 3.0), Vector2(slide_x + line_w, size.y - 3.0), COL_CRIMSON, 1.6, true)
			if icon_kind != "":
				_draw_icon(Vector2(slide_x + 13.0, size.y * 0.5 + 1.0), Color(0.0, 0.0, 0.0, 0.70), 7.2)
				_draw_icon(Vector2(slide_x + 12.0, size.y * 0.5), g_col, 7.2)
			if f != null:
				var gx := slide_x + (28.0 if icon_kind != "" else 4.0)
				draw_string(f, Vector2(gx + 1.0, size.y * 0.5 + 5.6), label_text, HORIZONTAL_ALIGNMENT_LEFT, size.x - gx, 14, Color(0.0, 0.0, 0.0, 0.85))
				draw_string(f, Vector2(gx, size.y * 0.5 + 4.4), label_text, HORIZONTAL_ALIGNMENT_LEFT, size.x - gx, 14, g_col)
			return

		var poly := Poly.chamfer(r, cut, cut, 0.0, 0.0)
		var sh := PackedVector2Array()
		for pt in poly:
			sh.append(pt + Vector2(1.5, 3.0))
		Poly.safe_fill(self, sh, Color(0.0, 0.0, 0.0, 0.42))

		if variant == "hero_gold":
			var base_col := Color(0.11, 0.34, 0.68, 0.96).lerp(COL_COBALT, 0.45 + 0.45 * _hover_t)
			if disabled:
				base_col = Color(0.16, 0.19, 0.24, 0.65)
			Poly.safe_fill(self, poly, base_col)
			# Crisp Tactical Amber vertical anchor strip on left edge
			draw_rect(Rect2(r.position.x, r.position.y, 4.5, maxf(2.0, r.size.y - cut)), COL_AMBER, true)
			# Subtle top technical scan highlight
			draw_line(Vector2(r.position.x + 5.0, r.position.y + 1.0), Vector2(r.end.x - cut, r.position.y + 1.0), Color(0.133, 0.722, 0.812, 0.55 + 0.35 * _hover_t), 1.5, true)
			Poly.outline(self, poly, COL_CYAN.lerp(COL_TEXT_PRIMARY, _hover_t * 0.45), 1.3)
		elif variant == "primary_gold":
			var base_col := Color(0.11, 0.32, 0.64, 0.95).lerp(COL_COBALT, 0.4 + 0.5 * _hover_t)
			if disabled:
				base_col = Color(0.16, 0.19, 0.24, 0.65)
			Poly.safe_fill(self, poly, base_col)
			draw_rect(Rect2(r.position.x, r.position.y, 3.5, maxf(2.0, r.size.y - cut)), COL_CYAN, true)
			Poly.outline(self, poly, COL_CYAN if _hover_t > 0.2 else Color(0.28, 0.62, 0.96, 0.72), 1.2)
		elif variant == "menu":
			var bg := Color(0.045, 0.060, 0.082, lerpf(0.76, 0.94, _hover_t))
			Poly.safe_fill(self, poly, bg)
			var bar_w := lerpf(3.0, 5.0, _hover_t)
			draw_rect(Rect2(r.position.x, r.position.y, bar_w, maxf(2.0, r.size.y - cut)), COL_COBALT.lerp(COL_CYAN, _hover_t), true)
			if _hover_t > 0.04:
				draw_line(
					Vector2(r.position.x + bar_w, r.position.y + 0.8),
					Vector2(r.end.x - cut, r.position.y + 0.8),
					Color(0.133, 0.722, 0.812, 0.75 * _hover_t),
					1.3,
					true
				)
			Poly.outline(self, poly, Color(0.22, 0.30, 0.40, 0.55).lerp(COL_CYAN, _hover_t * 0.85), 1.0)
		elif variant == "brass":
			var bg := COL_SLATE.lerp(Color(0.13, 0.18, 0.25, 0.96), _hover_t)
			Poly.safe_fill(self, poly, bg)
			Poly.outline(self, poly, COL_GRID_LINE.lerp(COL_CYAN, 0.35 + 0.65 * _hover_t), 1.0)
		elif variant == "danger":
			var bg := Color(0.14, 0.055, 0.062, lerpf(0.84, 0.96, _hover_t))
			Poly.safe_fill(self, poly, bg)
			Poly.outline(self, poly, Color(COL_CRIMSON.r, COL_CRIMSON.g, COL_CRIMSON.b, lerpf(0.60, 0.98, _hover_t)), 1.2)
		else:
			var bg := COL_SLATE.lerp(COL_OBSIDIAN_HOVER, _hover_t)
			Poly.safe_fill(self, poly, bg)
			Poly.outline(self, poly, COL_GRID_LINE.lerp(COL_CYAN, _hover_t * 0.8), 1.0)

		if f == null:
			return
		var text_col := COL_TEXT_PRIMARY
		if variant == "brass":
			text_col = COL_CYAN if _hover_t > 0.25 else COL_TEXT_PRIMARY
		elif variant == "danger":
			text_col = Color(0.99, 0.82, 0.82)
		elif variant == "menu":
			text_col = COL_TEXT_PRIMARY.lerp(Color.WHITE, _hover_t)

		if variant == "hero_gold":
			var icon_x := r.position.x + 28.0
			if icon_kind != "":
				_draw_icon(Vector2(icon_x, r.get_center().y), COL_AMBER, 10.0)
			var tx := r.position.x + (50.0 if icon_kind != "" else 22.0)
			var title_y := r.position.y + (27.0 if sub_text != "" else r.size.y * 0.5 + 7.0)
			draw_string(f, Vector2(tx, title_y), label_text, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 66.0, 20, COL_TEXT_PRIMARY)
			if sub_text != "":
				draw_string(f, Vector2(tx, r.position.y + 45.0), sub_text, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 66.0, 11, Color(0.84, 0.91, 0.98, 0.86))
			var ax := r.end.x - 24.0 + 3.0 * _hover_t
			var ay := r.get_center().y
			draw_polyline(PackedVector2Array([Vector2(ax - 4.0, ay - 6.0), Vector2(ax + 2.0, ay), Vector2(ax - 4.0, ay + 6.0)]), COL_AMBER, 2.0, true)
		elif variant == "menu":
			var icon_x := r.position.x + 26.0
			if icon_kind != "":
				_draw_icon(Vector2(icon_x, r.get_center().y), COL_TEXT_MUTED.lerp(COL_CYAN, 0.35 + 0.65 * _hover_t), 8.0)
			var tx := r.position.x + (46.0 if icon_kind != "" else 20.0)
			var ty := r.get_center().y + 5.5
			draw_string(f, Vector2(tx, ty + 1.0), label_text, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 64.0, 15, Color(0.0, 0.0, 0.0, 0.65))
			draw_string(f, Vector2(tx, ty), label_text, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 64.0, 15, text_col)
			if _hover_t > 0.08:
				var ax := r.end.x - 18.0
				var ay := r.get_center().y
				draw_polyline(PackedVector2Array([Vector2(ax - 3.5, ay - 4.5), Vector2(ax + 1.5, ay), Vector2(ax - 3.5, ay + 4.5)]), Color(COL_CYAN.r, COL_CYAN.g, COL_CYAN.b, _hover_t), 1.8, true)
		else:
			var fsz := 15 if is_primary else (11 if variant == "brass" else 13)
			var ty := r.get_center().y + float(fsz) * 0.36
			draw_string(f, Vector2(r.position.x, ty + 1.0), label_text, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, fsz, Color(0.0, 0.0, 0.0, 0.60))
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
		custom_minimum_size = Vector2(36.0, 36.0)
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
		var poly := Poly.chamfer(Rect2(Vector2.ZERO, size), 5.0, 5.0, 5.0, 5.0)
		var sh := PackedVector2Array()
		for pt in poly:
			sh.append(pt + Vector2(1.0, 2.0))
		Poly.safe_fill(self, sh, Color(0.0, 0.0, 0.0, 0.36))

		var bg := Color(0.045, 0.060, 0.082, lerpf(0.82, 0.96, _hover_t))
		if state_active and icon_mode == "sound_muted":
			bg = Color(0.24, 0.07, 0.07, 0.92)
		Poly.safe_fill(self, poly, bg)

		var rim := COL_CRIMSON if icon_mode == "sound_muted" else COL_GRID_LINE.lerp(COL_CYAN, 0.35 + 0.65 * _hover_t)
		Poly.outline(self, poly, rim, 1.2)

		var c := size * 0.5
		var ic := COL_CRIMSON if icon_mode == "sound_muted" else COL_TEXT_PRIMARY.lerp(COL_CYAN, _hover_t)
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
		var bg := Color(0.169, 0.478, 0.894, 0.24 + 0.08 * _hover_t) if is_selected else Color(0.065, 0.085, 0.118, lerpf(0.84, 0.94, _hover_t))
		draw_rect(rect, bg, true)

		var rim := COL_CYAN if is_selected else COL_GRID_LINE.lerp(COL_CYAN, _hover_t * 0.75)
		draw_rect(rect, rim, false, 1.2 if is_selected else 1.0)
		if is_selected and size.x > 4.0:
			draw_rect(Rect2(0.0, size.y - 2.5, size.x, 2.5), COL_CYAN, true)

		var f := cjk_font if cjk_font != null else get_theme_default_font()
		if f != null:
			var col := COL_TEXT_PRIMARY if is_selected else COL_TEXT_MUTED.lerp(COL_TEXT_PRIMARY, _hover_t)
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
		var rect := Rect2(Vector2.ZERO, size)
		var bg := Color(0.090, 0.125, 0.175, 0.92) if is_selected else Color(0.045, 0.060, 0.082, lerpf(0.78, 0.90, _hover_t))
		draw_rect(rect, bg, true)
		if is_selected:
			draw_rect(rect, COL_CYAN, false, 1.0)
			draw_rect(Rect2(0.0, size.y - 2.5, size.x, 2.5), COL_CYAN, true)
		else:
			draw_rect(rect, COL_GRID_LINE.lerp(COL_CYAN, _hover_t * 0.7), false, 1.0)

		var f := cjk_font if cjk_font != null else get_theme_default_font()
		if f != null:
			var col := COL_CYAN if is_selected else COL_TEXT_MUTED.lerp(COL_TEXT_PRIMARY, _hover_t)
			draw_string(f, Vector2(0.0, size.y * 0.5 + 5.0), label_text, HORIZONTAL_ALIGNMENT_CENTER, size.x, 13, Color(0.0, 0.0, 0.0, 0.80))
			draw_string(f, Vector2(0.0, size.y * 0.5 + 3.8), label_text, HORIZONTAL_ALIGNMENT_CENTER, size.x, 13, col)


## ---------------------------------------------------------------------------
## 6. SectionHeader: Zero-Pipe Tactical Section Divider (Cobalt Datum Block)
## ---------------------------------------------------------------------------
class SectionHeader extends Control:
	var title_text: String = ""
	var right_text: String = ""
	var cjk_font: Font = null
	var accent_color: Color = Color(0.133, 0.722, 0.812, 0.92)

	func _ready() -> void:
		custom_minimum_size = Vector2(120.0, 20.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_right_hint(txt: String, col: Color = Color(0.133, 0.722, 0.812, 0.92)) -> void:
		right_text = txt
		accent_color = col
		queue_redraw()

	func _draw() -> void:
		if size.x < 30.0:
			return
		var f := cjk_font if cjk_font != null else get_theme_default_font()
		var cy := size.y * 0.5
		draw_rect(Rect2(0.0, cy - 4.0, 6.0, 8.0), COL_COBALT, true)
		draw_rect(Rect2(8.0, cy - 4.0, 2.0, 8.0), COL_AMBER, true)
		var text_end_x := 82.0
		if f != null:
			draw_string(f, Vector2(16.0, cy + 4.5), title_text, HORIZONTAL_ALIGNMENT_LEFT, size.x - 16.0, 12, COL_TEXT_PRIMARY)
			text_end_x = 16.0 + f.get_string_size(title_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 10.0
			if right_text != "":
				draw_string(f, Vector2(text_end_x, cy + 4.0), right_text, HORIZONTAL_ALIGNMENT_RIGHT, maxf(20.0, size.x - text_end_x), 11, accent_color)
				return
		if size.x - text_end_x > 16.0:
			draw_line(Vector2(text_end_x, cy), Vector2(size.x, cy), COL_GRID_LINE, 1.0, true)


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
		var fac_col := COL_COBALT if team == "blue" else (COL_CRIMSON if team == "red" else COL_AMBER)
		var rect := Rect2(Vector2.ZERO, size)
		var bg := Color(fac_col.r * 0.14 + 0.045, fac_col.g * 0.14 + 0.055, fac_col.b * 0.16 + 0.075, 0.92 if is_local_peer else 0.82)
		draw_rect(rect, bg, true)
		draw_rect(rect, Color(fac_col.r, fac_col.g, fac_col.b, 0.72 if is_local_peer else 0.36), false, 1.0)
		draw_rect(Rect2(0.0, 0.0, 4.0, size.y), fac_col, true)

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
			var team_zh := "蓝队" if team == "blue" else ("红队" if team == "red" else "混战")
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
## 9. WingedScoreboard: Sharp Tactical Top-Center Match Score Header
## ---------------------------------------------------------------------------
class WingedScoreboard extends Control:
	var cjk_font: Font = null
	var mode_str: String = "tdm"
	var left_score: int = 0
	var right_score: int = 0
	var target_score: int = 25
	var timer_text: String = "08:00"

	func _ready() -> void:
		custom_minimum_size = Vector2(316.0, 44.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if size.x < 120.0 or size.y < 24.0:
			return
		var f := cjk_font if cjk_font != null else get_theme_default_font()
		var cx := size.x * 0.5
		var h := 36.0
		var y0 := 2.0

		if mode_str == "tdm":
			var lw := PackedVector2Array([
				Vector2(cx - 144.0, y0 + 2.0),
				Vector2(cx - 46.0, y0 + 2.0),
				Vector2(cx - 42.0, y0 + h - 2.0),
				Vector2(cx - 134.0, y0 + h - 2.0),
			])
			var rw := PackedVector2Array([
				Vector2(cx + 46.0, y0 + 2.0),
				Vector2(cx + 144.0, y0 + 2.0),
				Vector2(cx + 134.0, y0 + h - 2.0),
				Vector2(cx + 42.0, y0 + h - 2.0),
			])
			var sh_off := Vector2(0.0, 2.5)
			Poly.safe_fill(self, PackedVector2Array([lw[0] + sh_off, lw[1] + sh_off, lw[2] + sh_off, lw[3] + sh_off]), Color(0.0, 0.0, 0.0, 0.44))
			Poly.safe_fill(self, PackedVector2Array([rw[0] + sh_off, rw[1] + sh_off, rw[2] + sh_off, rw[3] + sh_off]), Color(0.0, 0.0, 0.0, 0.44))

			Poly.safe_fill(self, lw, Color(0.055, 0.120, 0.240, 0.92))
			Poly.safe_fill(self, rw, Color(0.240, 0.065, 0.072, 0.92))
			draw_line(lw[0], lw[1], COL_COBALT, 2.4, true)
			draw_line(rw[0], rw[1], COL_CRIMSON, 2.4, true)
			Poly.outline(self, lw, Color(0.28, 0.58, 0.96, 0.45), 1.0)
			Poly.outline(self, rw, Color(0.96, 0.34, 0.34, 0.45), 1.0)

			var c_rect := Rect2(cx - 46.0, y0, 92.0, h + 2.0)
			draw_rect(c_rect, COL_GUNMETAL, true)
			draw_rect(c_rect, COL_GRID_LINE, false, 1.0)
			draw_line(Vector2(c_rect.position.x, y0), Vector2(c_rect.end.x, y0), COL_CYAN, 1.5, true)

			if f != null:
				draw_string(f, Vector2(cx - 130.0, y0 + 23.0), "蓝", HORIZONTAL_ALIGNMENT_LEFT, 24.0, 12, Color(0.55, 0.82, 1.0, 0.95))
				draw_string(f, Vector2(cx - 110.0, y0 + 25.0), str(left_score), HORIZONTAL_ALIGNMENT_CENTER, 56.0, 20, COL_TEXT_PRIMARY)
				draw_string(f, Vector2(cx + 54.0, y0 + 25.0), str(right_score), HORIZONTAL_ALIGNMENT_CENTER, 56.0, 20, COL_TEXT_PRIMARY)
				draw_string(f, Vector2(cx + 106.0, y0 + 23.0), "红", HORIZONTAL_ALIGNMENT_RIGHT, 24.0, 12, Color(1.0, 0.58, 0.56, 0.95))
				draw_string(f, Vector2(cx - 42.0, y0 + 21.0), timer_text, HORIZONTAL_ALIGNMENT_CENTER, 84.0, 15, COL_TEXT_PRIMARY)
				draw_string(f, Vector2(cx - 42.0, y0 + 34.0), "目标 %d" % target_score, HORIZONTAL_ALIGNMENT_CENTER, 84.0, 9, COL_CYAN)
		else:
			var f_rect := Rect2(cx - 118.0, y0 + 1.0, 236.0, h - 1.0)
			draw_rect(f_rect, COL_GUNMETAL, true)
			draw_line(Vector2(f_rect.position.x, f_rect.position.y), Vector2(f_rect.end.x, f_rect.position.y), COL_CYAN, 2.2, true)
			draw_rect(f_rect, COL_GRID_LINE, false, 1.0)
			if f != null:
				draw_string(f, Vector2(cx - 102.0, y0 + 24.0), "击杀 %d / %d" % [left_score, target_score], HORIZONTAL_ALIGNMENT_LEFT, 124.0, 15, COL_AMBER)
				draw_string(f, Vector2(cx + 18.0, y0 + 24.0), timer_text, HORIZONTAL_ALIGNMENT_RIGHT, 84.0, 15, COL_TEXT_PRIMARY)

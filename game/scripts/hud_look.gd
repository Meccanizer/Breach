class_name HudLook
## Shared finish for the in-match interface.

const PAPER := Color("#fff1cc")
const MUTED := Color("#d7cba7")
const RED := Color("#ff7951")
const BRASS := Color("#ffbc54")
const ENAMEL := Color("#f3db9e")
const DARK := Color("#15160e")
const SURFACE := Color("#353422")
const LINE := Color("#978762")
const EDGE := 18.0
const ITEM_KEYS := {"frag": "8", "flash": "9", "smoke": "7", "strip": "5", "charge": "6", "medkit": "H"}
const TYPE := preload("res://art/type/IBMPlexMono-SemiBold.otf")

static var _theme: Theme
static var _pictures := {}


static func font() -> Font:
	return TYPE


static func theme() -> Theme:
	if _theme == null:
		_theme = Theme.new()
		_theme.default_font = font()
	return _theme


static func ui_scale(bounds: Vector2) -> float:
	return clampf(minf(bounds.x / 1280.0, bounds.y / 800.0), 0.4, 1.25)


static func style(fill: Color, border: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = Color(border, border.a * 0.55)
	box.border_width_bottom = 1
	return box


## Keep the current drawing transform so text can be rasterized in window pixels.
static func layout(on: CanvasItem, origin: Vector2, zoom: Vector2) -> void:
	var transform := Transform2D(0.0, zoom, 0.0, origin)
	on.set_meta(&"hud_layout", transform)
	on.draw_set_transform_matrix(transform)


## Clipped corners and painted registration stripes from a stamped equipment plate.
static func plate(on: CanvasItem, rect: Rect2, opacity := 0.56) -> void:
	var a := rect.position
	var b := rect.end
	var cut := minf(9.0, rect.size.y * 0.22)
	on.draw_colored_polygon(PackedVector2Array([
		a + Vector2(cut, 0), Vector2(b.x, a.y), b - Vector2(0, cut),
		b - Vector2(cut, 0), Vector2(a.x, b.y), a + Vector2(0, cut)
	]), Color(DARK, opacity))


static func panel(on: CanvasItem, rect: Rect2, accent := BRASS) -> void:
	plate(on, rect, 0.76)
	var start := rect.position + Vector2(12, 0)
	on.draw_rect(Rect2(start, Vector2(rect.size.x - 12, 2)), Color(accent, 0.65))
	for i in 3:
		var at := start + Vector2(4 + i * 8, 2)
		on.draw_line(at, at + Vector2(-4, 8), Color(RED, 0.9), 4)


static func cell(on: CanvasItem, rect: Rect2, strength := 0.0, accent := ENAMEL) -> void:
	on.draw_rect(rect, Color(accent, 0.045 + strength * 0.14))
	on.draw_rect(Rect2(rect.position, Vector2(rect.size.x, 1)), Color(LINE, 0.4))
	if strength > 0:
		on.draw_rect(Rect2(rect.position, Vector2(4, rect.size.y)), Color(BRASS, strength))


static func rule(on: CanvasItem, left: Vector2, width: float) -> void:
	on.draw_line(left, left + Vector2(width, 0), Color(LINE, 0.7), 1.0)


static func fit(text: String, font_size: int, width: float) -> String:
	if font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= width:
		return text
	while text and font().get_string_size(text + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > width:
		text = text.left(-1)
	return text + "…"


static func keycap(on: CanvasItem, rect: Rect2, text: String, accent := MUTED) -> void:
	if text.is_empty():
		return
	on.draw_rect(rect, Color(accent, 0.13 * accent.a))
	on.draw_rect(Rect2(rect.position, Vector2(2, rect.size.y)), Color(accent, accent.a * 0.7))
	write(on, rect.get_center() + Vector2(0, 5), fit(text, 13, rect.size.x - 4), 13, accent, HORIZONTAL_ALIGNMENT_CENTER, false)


static func icon(on: CanvasItem, item: String, rect: Rect2, strength := 1.0) -> void:
	if not _pictures.has(item):
		var path := "res://art/icons/%s.png" % item
		_pictures[item] = load(path) if ResourceLoader.exists(path) else null
	var picture: Texture2D = _pictures[item]
	if picture == null:
		if item in ["frag", "flash"]:
			var center := rect.get_center()
			var size := minf(rect.size.x, rect.size.y) * 0.32
			var tint := Color("9da95c") if item == "frag" else Color("c6d3df")
			tint.a = strength
			if item == "frag":
				on.draw_circle(center + Vector2(0, size * 0.2), size, tint)
				for x in [-0.4, 0.4]:
					on.draw_line(center + Vector2(x, -0.6) * size, center + Vector2(x, 0.9) * size, Color(DARK, strength * 0.65), 2.0)
			else:
				on.draw_style_box(style(tint, tint), Rect2(center - Vector2(size * 0.6, size), Vector2(size * 1.2, size * 2.3)))
				for y in [-0.5, 0.0, 0.5]:
					on.draw_line(center + Vector2(-0.5, y) * size, center + Vector2(0.5, y) * size, Color(DARK, strength * 0.7), 2.0)
			on.draw_arc(center + Vector2(0.4, -1.35) * size, size * 0.35, 0, TAU, 12, tint, 2.0)
			on.draw_line(center + Vector2(-0.3, -1.2) * size, center + Vector2(0.7, -0.7) * size, tint, 3.0)
		return
	var ratio := picture.get_size()
	ratio *= minf(rect.size.x / ratio.x, rect.size.y / ratio.y)
	var at := Rect2(rect.get_center() - ratio / 2.0, ratio)
	on.draw_texture_rect(picture, Rect2(at.position + Vector2(0, 2), at.size), false, Color(0.02, 0.035, 0.04, strength * 0.7))
	on.draw_texture_rect(picture, at, false, Color(1, 1, 1, strength))


static func motion(on: Node, seconds: float, step: Callable, transition := Tween.TRANS_CUBIC) -> Tween:
	var tween := on.create_tween().set_trans(transition).set_ease(Tween.EASE_OUT)
	tween.tween_method(step, 0.0, 1.0, seconds)
	return tween


static func ticks(on: CanvasItem, rect: Rect2, share: float, color: Color, count := 16) -> void:
	var width := rect.size.x / count
	for i in count:
		var at := Rect2(rect.position + Vector2(i * width, 0), Vector2(width - 2, rect.size.y))
		on.draw_rect(at, Color(LINE, 0.8))
		at.size.x *= clampf(share * count - i, 0.0, 1.0)
		if at.size.x > 0.0:
			on.draw_rect(at, color)


## side: a HORIZONTAL_ALIGNMENT. at is the baseline's left end, or its right end or middle.
static func write(on: CanvasItem, at: Vector2, text: String, size: int, color := PAPER, side := HORIZONTAL_ALIGNMENT_LEFT, edge := true) -> void:
	if text.is_empty() or color.a <= 0.0:
		return
	var transform: Transform2D = on.get_meta(&"hud_layout", Transform2D.IDENTITY)
	var scale := on.get_window().content_scale_factor
	var pixels := maxi(1, roundi(size * transform.get_scale().y * scale))
	var point := (transform * at) * scale
	var width := font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
	if side == HORIZONTAL_ALIGNMENT_RIGHT:
		point.x -= width
	elif side == HORIZONTAL_ALIGNMENT_CENTER:
		point.x -= width * 0.5
	point = point.round()
	on.draw_set_transform(Vector2.ZERO, 0, Vector2.ONE / scale)
	if edge:
		on.draw_string_outline(TYPE, point, text, 0, -1, pixels, 2, Color(DARK, 0.8 * color.a), 0, TextServer.DIRECTION_AUTO, TextServer.ORIENTATION_HORIZONTAL, 1.0)
	else:
		on.draw_string(TYPE, point + Vector2.DOWN, text, 0, -1, pixels, Color(DARK, 0.8 * color.a), 0, TextServer.DIRECTION_AUTO, TextServer.ORIENTATION_HORIZONTAL, 1.0)
	on.draw_string(TYPE, point, text, 0, -1, pixels, color, 0, TextServer.DIRECTION_AUTO, TextServer.ORIENTATION_HORIZONTAL, 1.0)
	on.draw_set_transform_matrix(transform)


## The place where one more would fit.
static func pouch(on: CanvasItem, at: Vector2, high: float, strength := 0.3) -> void:
	on.draw_rect(Rect2(at - Vector2(high * 0.15, 0), Vector2(high * 0.3, high)), Color(PAPER, strength), false, 1.0)


## Helmet or vest, filled from below by how much of it is left.
static func armor(on: CanvasItem, at: Rect2, is_helmet: bool, left: float) -> void:
	var points := PackedVector2Array()
	if is_helmet:
		for i in 9:
			var turn := PI + PI * i / 8.0
			points.append(Vector2(0.5 + cos(turn) * 0.44, 0.62 + sin(turn) * 0.54))
		points.append_array([Vector2(0.98, 0.76), Vector2(0.72, 0.76), Vector2(0.66, 0.9), Vector2(0.34, 0.9), Vector2(0.28, 0.76), Vector2(0.02, 0.76)])
	else:
		points = PackedVector2Array([Vector2(0.18, 0.04), Vector2(0.34, 0.04), Vector2(0.38, 0.22), Vector2(0.62, 0.22), Vector2(0.66, 0.04), Vector2(0.82, 0.04),
				Vector2(0.84, 0.34), Vector2(0.96, 0.44), Vector2(0.94, 0.96), Vector2(0.06, 0.96), Vector2(0.04, 0.44), Vector2(0.16, 0.34)])
	for i in points.size():
		points[i] = at.position + points[i] * at.size
	on.draw_colored_polygon(points, Color(DARK, 0.6))
	if left > 0:
		var level := at.end.y - at.size.y * clampf(left, 0.0, 1.0)
		var water := PackedVector2Array([Vector2(at.position.x - 1, level), Vector2(at.end.x + 1, level), at.end + Vector2(1, 1), Vector2(at.position.x - 1, at.end.y + 1)])
		for part in Geometry2D.intersect_polygons(points, water):
			on.draw_colored_polygon(part, Color(PAPER, 0.85) if left > 0.35 else Color(RED, 0.95))
	points.append(points[0])
	on.draw_polyline(points, Color(PAPER, 0.75 if left > 0 else 0.3), 1.5, true)

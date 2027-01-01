class_name HudLook
## How everything on the screen looks: enamel cream, oxide red and brass on dark olive plates with slanted ends, thin lines,
## narrow type, and small signs in Cyrillic as on old machines. The signs only decorate; whatever one must know is in English too.

const PAPER := Color(0.93, 0.89, 0.78)
const RED := Color(0.79, 0.25, 0.17)
const BRASS := Color(0.86, 0.65, 0.29)
const DARK := Color(0.075, 0.085, 0.062)
const PLATE := 0.55 ## how solid the plates are
const SLANT := 0.35 ## how far a slanted end leans, per pixel of height

## How each magazine is built: its width for its height, how far it curves, and its height compared with the longest.
const MAGAZINES := {
	"pistol": [0.36, 0.0, 0.72], "smg": [0.26, 0.0, 1.0], "rifle": [0.36, 0.55, 1.0], "sniper": [0.62, 0.0, 0.55], "shotgun": [0.5, 0.0, 0.75], "carbine": [0.36, 0.3, 1.0],
	"glock": [0.36, 0.0, 0.72], "deagle": [0.42, 0.0, 0.78], "mp5": [0.26, 0.5, 0.95], "dmr": [0.4, 0.2, 0.75], "lmg": [0.75, 0.0, 0.8], "launcher": [0.5, 0.0, 0.6], "rpk": [0.4, 0.6, 1.0], "bizon": [0.26, 0.0, 1.0], "g36c": [0.36, 0.3, 1.0],
}
const SLICES := 10

static var _font: SystemFont
static var _theme: Theme


## Comes with Windows; other systems use what is closest. Nothing is shipped with the game.
static func font() -> Font:
	if _font == null:
		_font = SystemFont.new()
		_font.font_names = PackedStringArray(["Bahnschrift", "DIN Alternate", "Roboto Condensed", "Arial Narrow", "sans-serif"])
		_font.font_weight = 600
		_font.font_stretch = 80
	return _font


static func theme() -> Theme:
	if _theme == null:
		_theme = Theme.new()
		_theme.default_font = font()
	return _theme


## A dark plate. lean: how far its left and right ends slant, in pixels at the top; x moves the left end, y the right one.
static func plate(on: CanvasItem, at: Rect2, lean := Vector2.ZERO, solid := PLATE) -> void:
	on.draw_colored_polygon(PackedVector2Array([at.position + Vector2(lean.x, 0), Vector2(at.end.x + lean.y, at.position.y), at.end, Vector2(at.position.x, at.end.y)]), Color(DARK, solid))


## A slanted bar, for edges and for things one counts. share: how much of it is filled.
static func bar(on: CanvasItem, at: Rect2, color: Color, lean := 0.0) -> void:
	on.draw_colored_polygon(PackedVector2Array([at.position + Vector2(lean, 0), Vector2(at.end.x + lean, at.position.y), at.end, Vector2(at.position.x, at.end.y)]), color)


## side: a HORIZONTAL_ALIGNMENT. at is the baseline's left end, or its right end or middle.
static func write(on: CanvasItem, at: Vector2, text: String, size: int, color := PAPER, side := HORIZONTAL_ALIGNMENT_LEFT, edge := true) -> void:
	var wide := font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	at.x -= wide if side == HORIZONTAL_ALIGNMENT_RIGHT else wide / 2 if side == HORIZONTAL_ALIGNMENT_CENTER else 0.0
	if edge:
		on.draw_string_outline(font(), at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, maxi(4, size / 7), Color(DARK, 0.6 * color.a))
	on.draw_string(font(), at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


## A magazine seen from the side with the rounds in it, the top one next to go. at: its top in the middle; high: the height
## of the longest kind. strength: 0 to 1.
static func magazine(on: CanvasItem, at: Vector2, high: float, gun: String, rounds: int, strength := 1.0) -> void:
	var build: Array = MAGAZINES.get(gun, MAGAZINES.smg)
	var full := maxi(1, Gear.magazine_of(gun))
	high *= build[2]
	var pitch := high * 0.95 / full
	var apart := pitch >= 3.0 # the rounds of smaller ones would only flicker, so they are one block
	if apart: # whole pixels, so every round looks the same
		pitch = floorf(pitch)
		high = pitch * full / 0.95
	var wide: float = high * build[0]
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	for i in SLICES + 1:
		var share := float(i) / SLICES
		var middle := at + Vector2(-build[1] * wide * share * share, high * share)
		left.append(middle - Vector2(wide / 2, 0))
		right.append(middle + Vector2(wide / 2, 0))
	var back := right.duplicate()
	back.reverse()
	on.draw_colored_polygon(left + back, Color(DARK, 0.7 * strength))
	for i in mini(rounds, full):
		var top := i * pitch + 1.0
		var share := (top + pitch / 2) / high
		var half := wide / 2 - maxf(1.5, wide * 0.12)
		var middle: float = at.x - build[1] * wide * share * share
		on.draw_rect(Rect2(middle - half, at.y + (roundf(top) if apart else top), half * 2, pitch - maxf(1.0, roundf(pitch * 0.3)) if apart else pitch + 0.3), Color(BRASS, strength))
	var line := Color(PAPER, 0.85 * strength)
	var thin := maxf(1.0, high / 60.0)
	on.draw_polyline(left, line, thin, true)
	on.draw_polyline(right, line, thin, true)
	var foot := Vector2(wide * 0.06, 0)
	on.draw_line(left[-1] - foot, right[-1] + foot, line, thin * 2.5)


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

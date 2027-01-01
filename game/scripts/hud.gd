extends CanvasLayer
## Rounds left, frames per second, and a dot in the middle of the view. Drawn sharp, above the pixel picture. Everything
## stays at the edges of the screen.

@export var rifle: Rifle

const COUNT_FOR := 0.5 ## seconds between new numbers, so they can be read

var _notice_left := 0.0
var _notice_tween: Tween
var _dot_tween: Tween
var _dot_target := false
var _dot_alpha := 0.0
var _last_ammo := 0
var _frames := 0
var _worst := 0.0 ## longest frame since the last number, in seconds
var _counting := 0.0

@onready var ammo: AmmoView = $Ammo
@onready var hotbar: Hotbar = $Hotbar
@onready var _speed: Label = $Fps
@onready var _dot: Control = $Dot
@onready var _notice: Label = $Notice


func _ready() -> void:
	ammo.rifle = rifle
	ammo.game = get_node_or_null("../Match")
	hotbar.game = ammo.game
	hotbar.weapon_panel = ammo
	for part in get_children():
		if part is Control:
			part.theme = HudLook.theme()
	_notice.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_notice.offset_left = -160
	_notice.offset_right = 160
	_notice.offset_top = -208
	_notice.offset_bottom = -175
	_notice.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_notice.add_theme_font_size_override("font_size", 16)
	_notice.add_theme_constant_override("outline_size", 0)
	_notice.add_theme_stylebox_override("normal", HudLook.style(Color(HudLook.DARK, 0.72), HudLook.LINE))
	_notice.add_theme_color_override("font_color", HudLook.PAPER)
	_notice.hide()
	var diagnostics := HudLook.style(Color(HudLook.DARK, 0.43), HudLook.LINE)
	diagnostics.content_margin_left = 8
	diagnostics.content_margin_right = 8
	_speed.add_theme_stylebox_override("normal", diagnostics)
	_speed.add_theme_constant_override("outline_size", 0)
	_speed.add_theme_font_size_override("font_size", 13)
	_speed.add_theme_color_override("font_color", HudLook.PAPER)
	_speed.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_speed.position = Vector2(26, 14)
	_speed.hide()


## Shows a line of text for a moment.
func notice(text: String) -> void:
	_notice.text = text
	_notice_left = 2.0
	_notice.show()
	if _notice_tween:
		_notice_tween.kill()
	_notice.pivot_offset = _notice.size / 2
	_notice.scale = Vector2(0.93, 0.93)
	_notice_tween = _notice.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_notice_tween.tween_property(_notice, "scale", Vector2.ONE, 0.23)


func _process(delta: float) -> void:
	_count(delta)
	_notice_left -= delta
	_notice.visible = _notice_left > 0
	_notice.modulate.a = minf(_notice.scale.x * 10.0 - 9.0, clampf(_notice_left * 4.0, 0.0, 1.0))
	var target := rifle.aim < 0.5 and rifle.is_armed() and not rifle.stowed and not (ammo.game and ammo.game.is_on() and ammo.game.is_dead())
	if target != _dot_target:
		_dot_target = target
		if _dot_tween:
			_dot_tween.kill()
		var from := _dot_alpha
		_dot_tween = HudLook.motion(self, 0.14, func(t: float) -> void:
			_dot_alpha = lerpf(from, 1.0 if target else 0.0, t))
	_dot.modulate.a = _dot_alpha
	_dot.visible = _dot_alpha > 0.0
	_dot.pivot_offset = _dot.size / 2
	var shot := rifle.ammo < _last_ammo and rifle.reload_share() <= 0.0
	_dot.scale = _dot.scale.lerp(Vector2.ONE * (1.55 if shot else 1.0), 1.0 - exp(-22.0 * delta))
	_last_ammo = rifle.ammo
	if _dot.visible:
		_place_dot()


## The dot shows where the barrel points, so one sees a heavy gun catching up.
func _place_dot() -> void:
	var way := rifle.camera.global_basis.inverse() * rifle.barrel_way()
	var size := _dot.get_viewport_rect().size
	var far := size.x / 2 / tan(deg_to_rad(rifle.camera.fov) / 2) # pixels; the camera's angle is measured across
	_dot.position = size / 2 + Vector2(way.x, -way.y) / -way.z * far - _dot.size / 2


func _count(delta: float) -> void:
	_frames += 1
	_counting += delta
	_worst = maxf(_worst, delta)
	if _counting < COUNT_FOR:
		return
	_speed.text = "%d FPS   slowest %.1f ms" % [roundi(_frames / _counting), _worst * 1000]
	if not Session.is_host():
		_speed.text += "   ping %d ms" % Session.delay()
	_speed.size = Vector2(HudLook.font().get_string_size(_speed.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 18, 23)
	if not _speed.visible:
		_speed.show()
		_speed.modulate.a = 0.0
		_speed.create_tween().tween_property(_speed, "modulate:a", 1.0, 0.25)
	_frames = 0
	_counting = 0.0
	_worst = 0.0

extends CanvasLayer
## Rounds left, frames per second, and a dot in the middle of the view. Drawn sharp, above the pixel picture. Everything
## stays at the edges of the screen.

@export var rifle: Rifle

const COUNT_FOR := 0.5 ## seconds between new numbers, so they can be read

var _notice_left := 0.0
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
	hotbar.rifle = rifle
	hotbar.game = ammo.game
	for part in get_children():
		if part is Control:
			part.theme = HudLook.theme()


## Shows a line of text for a moment.
func notice(text: String) -> void:
	_notice.text = text
	_notice_left = 2.0


func _process(delta: float) -> void:
	_count(delta)
	_notice_left -= delta
	_notice.visible = _notice_left > 0
	_dot.visible = rifle.aim < 0.5 and rifle.is_armed() and not rifle.stowed # the sights take over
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
	_frames = 0
	_counting = 0.0
	_worst = 0.0

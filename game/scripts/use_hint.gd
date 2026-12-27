class_name UseHint
extends HBoxContainer
## Shows what one can use right now: the thing itself glows a little, and beside it stands the key to press.
## Everything that can be used goes through this, so it always looks the same.

const FADE := 9.0 ## per second
const EDGE := Vector2(0.22, 0.3) ## share of the screen on each side that stays free, so the key is never hidden by the gun
const INK := Color(0.95, 0.92, 0.83)
const GLOW := &"marked" ## the uniform in pixel_lit.gdshaderinc
const ALWAYS := &"glows" ## meta of what glows a little all the time, such as loot: how much

var thing: Node3D ## what is pointed at, or null
var text := ""
var key := ""

var _spot := Vector3.ZERO ## where the key goes, seen from the thing
var _glow := {} ## by thing: how much of it shows; several while one fades out

@onready var _key: Label = $Key/Label
@onready var _text: Label = $Text


## Call this every frame while something is in reach, and with null when nothing is.
func point_at(what: Node3D, spot := Vector3.ZERO, with_key := "", does := "") -> void:
	thing = what
	if what == null:
		return
	_spot = spot
	key = Settings.label_for(with_key)
	text = does
	if not _glow.has(what):
		_glow[what] = what.get_meta(ALWAYS, 0.0)


func _process(delta: float) -> void:
	for one: Variant in _glow.keys():
		if not is_instance_valid(one):
			_glow.erase(one)
			continue
		var least: float = one.get_meta(ALWAYS, 0.0)
		var goal := least + 1.0 if one == thing else least
		_glow[one] = move_toward(_glow[one], goal, delta * FADE)
		_mark(one, _glow[one])
		if one != thing and _glow[one] == least:
			_glow.erase(one)
	if not is_instance_valid(thing):
		thing = null
	var camera := get_viewport().get_camera_3d()
	var at := thing.to_global(_spot) if thing else Vector3.ZERO
	visible = thing != null and camera != null and not camera.is_position_behind(at)
	if not visible:
		return
	_key.text = key
	_text.text = text
	modulate.a = _glow[thing] - float(thing.get_meta(ALWAYS, 0.0))
	position = (camera.unproject_position(at) + Vector2(26, -size.y / 2)).clamp(get_viewport_rect().size * EDGE, get_viewport_rect().size * (Vector2.ONE - EDGE) - size).round()


func _mark(what: Node3D, amount: float) -> void:
	if what is GeometryInstance3D:
		what.set_instance_shader_parameter(GLOW, amount)
	for mesh: GeometryInstance3D in what.find_children("*", "GeometryInstance3D", true, false):
		mesh.set_instance_shader_parameter(GLOW, amount)


static func make() -> UseHint:
	var hint := UseHint.new()
	hint.name = "UseHint"
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint.add_theme_constant_override("separation", 8)
	hint.visible = false
	var key_cap := cap("", 20)
	key_cap.name = "Key"
	hint.add_child(key_cap)
	var does := words("", 0.9, 20)
	does.name = "Text"
	hint.add_child(does)
	return hint


## A key as it looks on a keyboard. The control list uses it too.
static func cap(letter: String, font_size := 16) -> PanelContainer:
	var key_cap := PanelContainer.new()
	key_cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var look := StyleBoxFlat.new()
	look.bg_color = Color(0.07, 0.07, 0.06, 0.55)
	look.border_color = Color(0.93, 0.90, 0.80, 0.75)
	look.set_border_width_all(2)
	look.content_margin_left = 9
	look.content_margin_right = 9
	look.content_margin_top = 1
	look.content_margin_bottom = 2
	key_cap.add_theme_stylebox_override("panel", look)
	var label := Label.new()
	label.name = "Label"
	label.text = letter
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", INK)
	key_cap.add_child(label)
	return key_cap


static func words(line: String, strength := 0.9, font_size := 16) -> Label:
	var label := Label.new()
	label.text = line
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color(INK, strength))
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	return label

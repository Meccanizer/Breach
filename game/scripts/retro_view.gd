extends CanvasLayer
## Native resolution by default. The optional retro modes tint the view or also enlarge pixels.
## Menus and the HUD go on higher canvas layers and stay sharp.

const TARGET_LINES := 720.0 ## more is finer; the retro look stays, since every pixel covers 2 or more of a big screen's
const SMALLEST := 1.0 / 180.0 ## of the picture's height; small things such as bullets never get thinner than this

const WORDS_FIT := 1080.0 ## screen height for which the text is laid out; it grows and shrinks with the screen

const DAY := [Vector3(0.93, 1.03, 0.97), Vector3(1.03, 1.01, 0.91)]
const DARK := [Vector3(0.86, 1.0, 1.10), Vector3(1.04, 1.0, 0.90)]

var low_size := Vector2i(1280, 720) ## size of the 3D picture before enlarging
var _mode := 0
var _finish := ShaderMaterial.new()


func _ready() -> void:
	layer = 0
	_finish.shader = preload("res://shaders/retro.gdshader")
	var screen := ColorRect.new()
	screen.material = _finish
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(screen)
	var view := get_viewport()
	view.scaling_3d_mode = Viewport.SCALING_3D_MODE_NEAREST
	view.msaa_3d = Viewport.MSAA_DISABLED
	view.size_changed.connect(_fit)
	_fit()


## How many screen pixels one picture pixel covers: the whole number that lands closest to that many lines.
static func shrink_for(height: int) -> int:
	var more := maxi(1, ceili(height / TARGET_LINES))
	var less := maxi(1, more - 1)
	return more if absf(height / float(more) - TARGET_LINES) < absf(height / float(less) - TARGET_LINES) else less


## The size to draw something so that it can still be seen at this distance.
static func visual_radius(real: float, distance: float, vertical_fov_deg: float) -> float:
	var height := 2.0 * distance * tan(deg_to_rad(vertical_fov_deg) / 2.0)
	return maxf(real, height * SMALLEST / 2.0)


## Cooler shadows for dark scenes.
func set_dark(dark: bool) -> void:
	var tints: Array = DARK if dark else DAY
	_finish.set_shader_parameter("shadow_tint", tints[0])
	_finish.set_shader_parameter("highlight_tint", tints[1])


func configure(mode: int, aa: int) -> void:
	_mode = mode
	visible = mode != 0
	get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if aa else Viewport.SCREEN_SPACE_AA_DISABLED
	_fit()


func _fit() -> void:
	var size := get_window().size
	var words := maxf(size.y / WORDS_FIT, 0.5)
	if not is_equal_approx(get_window().content_scale_factor, words):
		get_window().content_scale_factor = words
	var shrink := shrink_for(size.y) if _mode == 2 else 1
	get_viewport().scaling_3d_scale = 1.0 / shrink
	low_size = Vector2i(maxi(1, size.x / shrink), maxi(1, size.y / shrink))
	_finish.set_shader_parameter("low_size", Vector2(low_size))

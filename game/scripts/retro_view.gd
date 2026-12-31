extends CanvasLayer
## Native + retro colors. Draw after 3D and before even the default UI canvas.

const SMALLEST := 1.0 / 180.0 ## of the picture's height; small things such as bullets never get thinner than this

const WORDS_FIT := 1080.0 ## screen height for which the text is laid out; it grows and shrinks with the screen

const DAY := [Vector3(0.93, 1.03, 0.97), Vector3(1.03, 1.01, 0.91)]
const DARK := [Vector3(0.86, 1.0, 1.10), Vector3(1.04, 1.0, 0.90)]

var _finish := ShaderMaterial.new()


func _ready() -> void:
	layer = -1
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


## The size to draw something so that it can still be seen at this distance.
static func visual_radius(real: float, distance: float, vertical_fov_deg: float) -> float:
	var height := 2.0 * distance * tan(deg_to_rad(vertical_fov_deg) / 2.0)
	return maxf(real, height * SMALLEST / 2.0)


## Cooler shadows for dark scenes.
func set_dark(dark: bool) -> void:
	var tints: Array = DARK if dark else DAY
	_finish.set_shader_parameter("shadow_tint", tints[0])
	_finish.set_shader_parameter("highlight_tint", tints[1])


func configure(aa: int) -> void:
	show()
	get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if aa else Viewport.SCREEN_SPACE_AA_DISABLED
	_fit()


func _fit() -> void:
	var size := get_window().size
	var words := maxf(size.y / WORDS_FIT, 0.5)
	if not is_equal_approx(get_window().content_scale_factor, words):
		get_window().content_scale_factor = words
	get_viewport().scaling_3d_scale = 1.0

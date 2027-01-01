class_name Flashlight
extends SpotLight3D
## The light under the barrel. Points along -z.

const WIDTH := 42.0 ## degrees across
const REACH := 18.0
const ENERGY := 2.2
const COLOR := Color(1.0, 0.98, 0.91)
const BEAM_LENGTH := 5.0

var _beam: MeshInstance3D


func _ready() -> void:
	_beam = MeshInstance3D.new()
	spot_angle = WIDTH / 2 # Godot measures from the middle
	spot_angle_attenuation = 0.7
	spot_range = REACH
	spot_attenuation = 0.9
	light_energy = ENERGY
	add_to_group(SmokeView.LIGHTS)
	set_meta("on_smoke", 0.35)
	light_color = COLOR
	light_bake_mode = Light3D.BAKE_DISABLED
	shadow_enabled = true
	shadow_bias = 0.06
	shadow_normal_bias = 2.0
	# faint haze inside the cone
	var cone := CylinderMesh.new()
	cone.top_radius = 0.015
	cone.bottom_radius = tan(deg_to_rad(WIDTH / 2)) * BEAM_LENGTH * 0.6
	cone.height = BEAM_LENGTH
	cone.radial_segments = 20
	cone.rings = 1
	cone.cap_top = false
	cone.cap_bottom = false
	var haze := ShaderMaterial.new()
	haze.shader = load("res://shaders/beam.gdshader")
	_beam.mesh = cone
	_beam.material_override = haze
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_beam.rotation.x = PI / 2 # the narrow end sits at the light
	_beam.position.z = -BEAM_LENGTH / 2
	add_child(_beam)


func toggle() -> void:
	visible = not visible

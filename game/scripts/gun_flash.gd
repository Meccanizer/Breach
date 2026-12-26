class_name GunFlash
extends Node3D
## A hard-edged star and a real light at the muzzle, on for a moment after each shot. Points along -z.

const DURATION := 0.04
const REACH := 6.0
const ENERGY := 0.5
const COLOR := Color(1.0, 0.83, 0.55)
const SPIKES := 9

var _light: OmniLight3D
var _star: MeshInstance3D
var _left := 0.0


func _ready() -> void:
	_light = OmniLight3D.new()
	_star = MeshInstance3D.new()
	_light.omni_range = REACH
	_light.light_color = COLOR
	_light.shadow_enabled = false
	_light.omni_attenuation = 0.55 # even light over the area instead of a hot spot on the nearest wall
	_light.light_bake_mode = Light3D.BAKE_DISABLED
	_light.position.z = -0.15
	_light.add_to_group(SmokeView.LIGHTS)
	_light.set_meta("on_smoke", 2.5) # smoke catches a flash more than walls do
	add_child(_light)
	_star.mesh = _make_star()
	_star.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_star)
	var glow := MeshInstance3D.new()
	var card := QuadMesh.new()
	card.size = Vector2.ONE * 2
	var paint := ShaderMaterial.new()
	paint.shader = load("res://shaders/glow.gdshader")
	paint.set_shader_parameter("tint", Color(1.0, 0.62, 0.25))
	glow.mesh = card
	glow.material_override = paint
	glow.scale = Vector3.ONE * 0.045
	glow.position.z = -0.02
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(glow)
	hide()


func fire() -> void:
	_left = DURATION
	_light.light_energy = ENERGY * randf_range(0.85, 1.15)
	_star.rotation.z = randf() * TAU
	_star.scale = Vector3.ONE * randf_range(0.8, 1.2)
	show()


func _process(delta: float) -> void:
	if not visible:
		return
	_left -= delta
	if _left <= 0:
		hide()


## One long spike forward and a ring of short ones, as flat-shaded pyramids.
func _make_star() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	_spike(tool, Vector3.FORWARD, 0.11, 0.011)
	var dice := RandomNumberGenerator.new()
	dice.seed = 5
	for i in SPIKES:
		var angle := TAU * (i + dice.randf_range(-0.35, 0.35)) / SPIKES
		var way := Vector3(cos(angle), sin(angle), -0.45).normalized()
		_spike(tool, way, dice.randf_range(0.015, 0.045), 0.006)
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color(1.0, 0.93, 0.68)
	glow.cull_mode = BaseMaterial3D.CULL_DISABLED
	glow.disable_fog = true
	tool.set_material(glow)
	return tool.commit()


func _spike(tool: SurfaceTool, way: Vector3, length: float, width: float) -> void:
	var side := way.cross(Vector3.UP if absf(way.y) < 0.9 else Vector3.RIGHT).normalized() * width
	var other := way.cross(side).normalized() * width
	var base := [side, other, -side, -other]
	for i in 4:
		tool.add_vertex(base[i])
		tool.add_vertex(base[(i + 1) % 4])
		tool.add_vertex(way * length)

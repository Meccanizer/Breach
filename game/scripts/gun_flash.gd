class_name GunFlash
extends Node3D
## Burning powder and a real light at the muzzle, on for a moment after each shot: a ragged star and a flame ahead, another
## shape every time, as large as the gun makes them. Points along -z.

## By gun, in the core's order: size of the star and length of the flame in meters, spikes, light, how far that reaches.
const KINDS: Array[Array] = [
	[0.070, 0.13, 6, 0.40, 5.0], # M1911
	[0.065, 0.14, 7, 0.38, 5.0], # UZI
	[0.110, 0.26, 7, 0.60, 7.0], # AKM
	[0.075, 0.20, 5, 0.48, 6.0], # M4A1, with a flash hider
	[0.150, 0.42, 7, 0.90, 9.0], # M24
	[0.160, 0.38, 9, 0.90, 8.5], # 870
	[0.070, 0.13, 6, 0.40, 5.0], # Glock
	[0.140, 0.28, 8, 0.75, 7.5], # Deagle
	[0.060, 0.13, 6, 0.36, 5.0], # MP5
	[0.120, 0.32, 5, 0.75, 8.0], # SVD
	[0.100, 0.28, 5, 0.62, 7.5], # M249
	[0.022, 0.05, 5, 0.07, 2.5], # M79: low pressure, hardly any
	[0.115, 0.30, 6, 0.65, 7.5], # RPK
	[0.055, 0.12, 6, 0.34, 5.0], # Bizon
	[0.095, 0.24, 5, 0.58, 7.0], # G36C: a short barrel, more burns outside
]
const DURATION := 0.05
const COLOR := Color(1.0, 0.78, 0.48)
const AIMED := 0.45 ## size while its owner looks through the sights right above it
const WEAK := 0.18 ## share of shots that burn nearly all of their powder inside
const FLAT := 0.34 ## width of the flame against its length

var _light: OmniLight3D
var _star: MeshInstance3D
var _flame: MeshInstance3D
var _glow: MeshInstance3D
var _left := 0.0
var _full := 0.0 ## energy of the light at first


func _ready() -> void:
	_light = OmniLight3D.new()
	_light.light_color = COLOR
	_light.shadow_enabled = false
	_light.omni_attenuation = 0.55 # even light over the area instead of a hot spot on the nearest wall
	_light.light_bake_mode = Light3D.BAKE_DISABLED
	_light.position.z = -0.15
	_light.add_to_group(SmokeView.LIGHTS)
	_light.set_meta("on_smoke", 2.5) # smoke catches a flash more than walls do
	add_child(_light)
	var card := QuadMesh.new()
	card.size = Vector2.ONE * 2
	_star = _piece(card, _paint(false))
	_flame = _piece(_make_flame(), _paint(true))
	var haze := ShaderMaterial.new()
	haze.shader = load("res://shaders/glow.gdshader")
	haze.set_shader_parameter("tint", Color(1.0, 0.55, 0.2))
	_glow = _piece(card, haze)
	_star.position.z = -0.015
	_glow.position.z = -0.03
	_shape(2, 1.0, 1.0)
	hide()


## gun: its place in the core's list. aim: 1 when the shooter of this gun sees it over the sights.
func fire(gun := 2, aim := 0.0) -> void:
	_left = DURATION
	var size := randf_range(0.8, 1.25) * (0.5 if randf() < WEAK else 1.0)
	_shape(gun, size, lerpf(1.0, AIMED, smoothstep(0.0, 1.0, aim)))
	for piece: MeshInstance3D in [_star, _flame]:
		piece.material_override.set_shader_parameter("seed", randf())
	_flame.rotation.z = randf() * TAU
	_burn(0.0)
	show()


func _shape(gun: int, size: float, seen: float) -> void:
	var kind: Array = KINDS[gun] if gun >= 0 and gun < KINDS.size() else KINDS[2]
	var long: float = kind[1] * size * randf_range(0.8, 1.25)
	_star.position.y = (seen - 1.0) * 0.03 # under the line of sight
	_star.scale = Vector3.ONE * kind[0] * size * seen
	_star.material_override.set_shader_parameter("spikes", float(kind[2] + randi_range(-1, 1)))
	_flame.scale = Vector3(long * FLAT * seen, long * FLAT * seen, long)
	_glow.scale = Vector3.ONE * kind[0] * size * 1.5 * seen
	_light.omni_range = kind[4]
	_full = kind[3] * size


func _burn(age: float) -> void:
	_light.light_energy = _full * (1.0 - age * 0.7)
	for piece: MeshInstance3D in [_star, _flame]:
		piece.material_override.set_shader_parameter("age", age)


func _process(delta: float) -> void:
	if not visible:
		return
	_left -= delta
	if _left <= 0:
		hide()
	else:
		_burn(1.0 - _left / DURATION)


func _piece(mesh: Mesh, paint: Material) -> MeshInstance3D:
	var piece := MeshInstance3D.new()
	piece.mesh = mesh
	piece.material_override = paint
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(piece)
	return piece


func _paint(flame: bool) -> ShaderMaterial:
	var paint := ShaderMaterial.new()
	paint.shader = load("res://shaders/muzzle_flash.gdshader")
	paint.set_shader_parameter("flame", flame)
	paint.set_shader_parameter("cells", 18.0 if flame else 26.0)
	return paint


## Three sheets through the barrel's line, one meter long and wide.
func _make_flame() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 3:
		var side := Vector3.RIGHT.rotated(Vector3.BACK, i * PI / 3) * 0.5
		for corner: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]:
			tool.set_uv(corner)
			tool.add_vertex(Vector3.FORWARD * corner.x + side * (corner.y * 2.0 - 1.0))
	return tool.commit()

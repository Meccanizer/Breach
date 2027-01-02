class_name SmokeView
extends MultiMeshInstance3D
## Draws all smoke and dust of a world in one go. Where it is and how it moves is decided in the core.

const MOST := 1024 ## as many as the core keeps
const LIVE := 8 ## flashes and flashlights that light it up at the same time
const LIGHTS := &"lights_smoke" ## the group those lights are in
const AROUND := Color(0.15, 0.155, 0.15) ## light in a room away from its lamps
const LAMP_SHARE := 0.36 ## how strongly lamps and windows show on smoke
const SUN_SHARE := 0.18
const TINTS := [Color(0.84, 0.85, 0.82), Color(0.80, 0.80, 0.78), # smoke, gun smoke, then dust by wall material
	Color(0.80, 0.88, 0.86), Color(0.58, 0.48, 0.36), Color(0.88, 0.86, 0.80), Color(0.66, 0.47, 0.38), Color(0.70, 0.68, 0.62), Color(0.78, 0.74, 0.60)]

@export var world: GameWorld

var _paint := ShaderMaterial.new()
var _haze := ShaderMaterial.new()
var _sheet: MeshInstance3D


func _ready() -> void:
	top_level = true
	var card := QuadMesh.new()
	card.size = Vector2.ONE
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.use_custom_data = true
	multimesh.mesh = card
	multimesh.instance_count = MOST
	multimesh.visible_instance_count = 0
	_paint.shader = load("res://shaders/smoke.gdshader")
	_paint.set_shader_parameter("lumps", make_lumps())
	_paint.set_shader_parameter("tints", TINTS.map(func(c: Color) -> Vector3: return Vector3(c.r, c.g, c.b)))
	material_override = _paint
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3.ONE * -500, Vector3.ONE * 1000) # smoke is everywhere; don't cull
	_haze.shader = load("res://shaders/smoke_inside.gdshader")
	_haze.render_priority = 10 # over the puffs
	_sheet = MeshInstance3D.new()
	_sheet.mesh = card
	_sheet.material_override = _haze
	_sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sheet.custom_aabb = custom_aabb
	_sheet.top_level = true
	_sheet.hide()
	add_child(_sheet)
	if world:
		_tell_lamps.call_deferred()


func count() -> int:
	return multimesh.visible_instance_count


## The core works out for every puff which lamps, windows and sunbeams reach it.
func _tell_lamps() -> void:
	var places := PackedVector3Array()
	var colors := PackedColorArray()
	var ranges := PackedFloat32Array() # 0 is the sun, whose place is the way towards it
	var sources := world.find_children("*", "MovingLights", true, false)
	for lamp: Dictionary in sources[0].lamps() if not sources.is_empty() else []:
		var light: Light3D = lamp.light
		var is_sun := light is DirectionalLight3D
		places.append(light.global_basis.z if is_sun else light.global_position)
		colors.append(light.light_color * lamp.full * (SUN_SHARE if is_sun else LAMP_SHARE))
		ranges.append(0.0 if is_sun else light.omni_range)
	world.light_smoke(AROUND, places, colors, ranges)


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if world == null or camera == null:
		return
	var view := camera.get_camera_transform()
	var eye := view.origin
	world.draw_smoke(multimesh, eye, -view.basis.z, Engine.get_physics_interpolation_fraction(), camera.get_frustum())
	var inside := world.smoke_at(eye) # color, and thickness per meter as alpha
	_sheet.visible = inside.a > 0.02
	if _sheet.visible:
		_haze.set_shader_parameter("color", Vector3(inside.r, inside.g, inside.b) * 0.84)
		_haze.set_shader_parameter("thickness", inside.a)
	if multimesh.visible_instance_count > 0:
		_tell_live_lights(eye)


func _tell_live_lights(eye: Vector3) -> void:
	var lights := get_tree().get_nodes_in_group(LIGHTS).filter(func(light: Light3D) -> bool: return light.is_visible_in_tree() and light.light_energy > 0)
	lights.sort_custom(func(a: Light3D, b: Light3D) -> bool: return a.global_position.distance_squared_to(eye) < b.global_position.distance_squared_to(eye))
	var at: Array[Vector4] = []
	var color: Array[Vector4] = []
	var way: Array[Vector4] = []
	for light: Light3D in lights.slice(0, LIVE):
		var spot := light as SpotLight3D
		var omni := light as OmniLight3D
		var from := light.global_position
		var ahead := -light.global_basis.z
		var strength := light.light_energy * float(light.get_meta("on_smoke", 1.0))
		at.append(Vector4(from.x, from.y, from.z, spot.spot_range if spot else omni.omni_range))
		color.append(Vector4(light.light_color.r * strength, light.light_color.g * strength, light.light_color.b * strength, spot.spot_attenuation if spot else omni.omni_attenuation))
		way.append(Vector4(ahead.x, ahead.y, ahead.z, cos(deg_to_rad(spot.spot_angle)) if spot else -1.0))
	_paint.set_shader_parameter("live_count", at.size())
	if not at.is_empty():
		_paint.set_shader_parameter("live_at", at)
		_paint.set_shader_parameter("live_color", color)
		_paint.set_shader_parameter("live_way", way)


## Soft noise from 0 to 1 that repeats without a seam.
static func make_lumps() -> ImageTexture:
	const SIZE := 64
	var dice := RandomNumberGenerator.new()
	dice.seed = 11
	var sum := PackedFloat32Array()
	sum.resize(SIZE * SIZE)
	var weight := 1.0
	for cells: int in [6, 12, 24]:
		var grid := PackedFloat32Array()
		for i in cells * cells:
			grid.append(dice.randf())
		for y in SIZE:
			for x in SIZE:
				var u := float(x) * cells / SIZE
				var v := float(y) * cells / SIZE
				var c := int(u)
				var r := int(v)
				var fu := smoothstep(0.0, 1.0, u - c)
				var fv := smoothstep(0.0, 1.0, v - r)
				var top := lerpf(grid[r * cells + c], grid[r * cells + (c + 1) % cells], fu)
				var low := lerpf(grid[(r + 1) % cells * cells + c], grid[(r + 1) % cells * cells + (c + 1) % cells], fu)
				sum[y * SIZE + x] += lerpf(top, low, fv) * weight
		weight *= 0.5
	var least := 9.0
	var most := -9.0
	for value in sum:
		least = minf(least, value)
		most = maxf(most, value)
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_L8)
	for y in SIZE:
		for x in SIZE:
			image.set_pixel(x, y, Color.from_hsv(0, 0, (sum[y * SIZE + x] - least) / (most - least)))
	return ImageTexture.create_from_image(image)

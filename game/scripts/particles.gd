class_name Particles
extends MultiMeshInstance3D
## Sparks, splinters, grit, paper flakes, glass glints, embers and fireballs, in chunky pixels. Only for show: they
## touch nothing and hide nobody. All are drawn in one go and fly by themselves in the shader.
## An explosion also lights up the room for a moment.

enum { GRIT, SPARK, SPLINTER, FLAKE, EMBER, FIRE, GLINT, DROP, MIST }

const MOST := 2048 ## the oldest goes first
const DOWN := 6.0 ## meters to look for the ground below
const GLOW := 1.8 ## how bright an explosion is at first
const GLOW_TIME := 0.32 ## seconds until it is dark again
const COLORS := [
	[Color(0.75, 0.90, 0.88), Color(0.55, 0.72, 0.70)], # glass
	[Color(0.62, 0.42, 0.22), Color(0.40, 0.25, 0.13), Color(0.78, 0.60, 0.36)], # wood
	[Color(0.90, 0.88, 0.82), Color(0.76, 0.73, 0.64), Color(0.66, 0.56, 0.34)], # drywall and its paper
	[Color(0.66, 0.30, 0.20), Color(0.48, 0.20, 0.14), Color(0.74, 0.68, 0.60)], # brick and mortar
	[Color(0.66, 0.64, 0.58), Color(0.48, 0.47, 0.43)], # concrete
	[Color(0.78, 0.74, 0.60), Color(0.60, 0.56, 0.44)], # blinds
	[Color(0.24, 0.016, 0.014), Color(0.16, 0.010, 0.010), Color(0.32, 0.026, 0.020)], # blood, see Gore.FLESH
] ## by wall material

@export var world: GameWorld

var _next := 0
var _used := 0
var _kinds := PackedByteArray()
var _now := 0.0
var _paint := ShaderMaterial.new()
var _glow: OmniLight3D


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
	_paint.shader = load("res://shaders/particle.gdshader")
	_paint.set_shader_parameter("lumps", SmokeView.make_lumps())
	material_override = _paint
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3.ONE * -500, Vector3.ONE * 1000)
	_glow = OmniLight3D.new()
	_glow.light_color = Color(1.0, 0.68, 0.34)
	_glow.light_energy = 0
	_glow.omni_range = 9
	_glow.omni_attenuation = 0.8
	_glow.light_bake_mode = Light3D.BAKE_DISABLED
	_glow.add_to_group(SmokeView.LIGHTS)
	add_child(_glow)


func _process(delta: float) -> void:
	_now += delta
	_paint.set_shader_parameter("now", _now)
	if _glow.light_energy > 0:
		_glow.light_energy = maxf(0.0, _glow.light_energy - GLOW / GLOW_TIME * delta)


## How bright the light of the last explosion still is.
func glow() -> float:
	return _glow.light_energy


## How many have been made and not yet replaced; those whose time is up are not drawn.
func count() -> int:
	return _used


func count_of(kind: int) -> int:
	return _kinds.count(kind)


## What a bullet throws out of a wall. gone: how much of the wall went with it, in square meters.
func hit(at: Vector3, normal: Vector3, kind: int, gone := 0.0) -> void:
	var light := _light(at + normal * 0.1)
	var ground := _ground(at + normal * 0.1)
	var more := 1.0 + minf(gone * 25.0, 3.0)
	_grit(at, normal, kind, int(9 * more), 3.4, light, ground)
	match kind:
		Kit.CONCRETE, Kit.BRICK:
			_sparks(at, normal, randi_range(6, 11) if kind == Kit.CONCRETE else randi_range(2, 5), 7.0, ground)
		Kit.WOOD:
			for i in int(5 * more):
				_add(SPLINTER, at, _spray(normal, 0.7) * randf_range(1.2, 4.0), 0.016, randf_range(1.2, 2.6), 9.0, 1.2, _tone(kind, light), ground)
		Kit.DRYWALL, Kit.BLIND:
			for i in int(3 * more):
				_add(FLAKE, at, _spray(normal, 0.8) * randf_range(0.8, 2.6), randf_range(0.015, 0.035), randf_range(1.6, 3.0), 2.2, 2.6, _tone(kind, light), ground)
		Kit.GLASS:
			for i in int(8 * more):
				_add(GLINT, at, _spray(normal * (1.0 if randf() < 0.4 else -1.0), 0.8) * randf_range(0.8, 3.4), randf_range(0.01, 0.03), randf_range(0.8, 1.8), 9.0, 0.6, _tone(kind, light) * 1.3, ground)


## An explosion on a wall: a short fireball on both sides, sparks, burning bits that drift up, and the wall's own grit.
func explode(at: Vector3, normal: Vector3, kind: int, wide := 1.0) -> void:
	var ground := _ground(at + normal * 0.3)
	var camera := get_viewport().get_camera_3d()
	var near_side := 1.0 if camera == null or (camera.global_position - at).dot(normal) > 0 else -1.0
	_glow.global_position = at + normal * near_side * 0.6 + Vector3.UP * 0.2
	_glow.light_energy = GLOW * wide
	for side: Vector3 in [normal, -normal]:
		var from := at + side * 0.2
		var light := _light(from + side * 0.2).lerp(Color(1.0, 0.8, 0.5), 0.5)
		for i in 9:
			var way := _spray(side, 0.9)
			_add(FIRE, from + way * randf_range(0.0, 0.35) * wide, way * randf_range(0.6, 3.6), randf_range(0.5, 1.05) * wide, randf_range(0.28, 0.6), -1.2, 5.0, Color.WHITE, ground, 1.0, randf_range(0.0, 0.05))
		_sparks(from, side, 34, 13.0, ground)
		_grit(from, side, kind, 46, 7.0, light, ground)
		for i in 20:
			_add(EMBER, from + _spray(side, 1.0) * randf_range(0.1, 0.7), _spray(side, 0.9) * randf_range(0.6, 4.0), 0.012, randf_range(1.4, 3.6), -0.5, 2.2, Color.WHITE, ground, randf_range(0.6, 0.95), randf_range(0.0, 0.2))
		if kind == Kit.WOOD:
			for i in 26:
				_add(SPLINTER, from, _spray(side, 0.8) * randf_range(2.0, 8.0), randf_range(0.016, 0.035), randf_range(1.6, 3.4), 9.0, 1.0, _tone(kind, light), ground)
		elif kind == Kit.DRYWALL or kind == Kit.BLIND:
			for i in 26:
				_add(FLAKE, from, _spray(side, 0.9) * randf_range(1.0, 6.0), randf_range(0.02, 0.06), randf_range(2.0, 4.5), 1.8, 2.4, _tone(kind, light), ground)


## Somebody was hit: most of it flies on with the bullet, a little comes back. lost: how much health it cost.
func blood(at: Vector3, way: Vector3, lost: float) -> void:
	var light := _light(at - way * 0.1)
	var ground := _ground(at)
	var amount := int(clampf(8.0 + lost * 0.45, 10.0, 80.0))
	for i in amount:
		var on := i % 3 > 0
		var speed := _spray(way if on else -way, 0.55) * randf_range(0.6, 5.5 if on else 2.4)
		_add(DROP, at + way * (0.12 if on else -0.05), speed, randf_range(0.008, 0.022), randf_range(0.7, 1.5), 9.8, 0.8, _tone(Gore.FLESH, light), ground)
	for i in clampi(int(lost / 14.0), 2, 9):
		_add(MIST, at + way * randf_range(-0.05, 0.2), _spray(way, 0.5) * randf_range(0.3, 2.0), randf_range(0.10, 0.22) * (1.0 + minf(lost, 200.0) / 250.0), randf_range(0.18, 0.42), 1.0, 4.0, _tone(Gore.FLESH, light), ground)


## A few drops out of an open wound.
func drip(at: Vector3, speed: Vector3) -> void:
	var light := _light(at)
	var ground := _ground(at)
	for i in 3:
		_add(DROP, at, speed * randf_range(0.6, 1.1) + Vector3(randf_range(-0.3, 0.3), randf_range(-0.2, 0.3), randf_range(-0.3, 0.3)), randf_range(0.010, 0.024), 1.2, 9.8, 0.6, _tone(Gore.FLESH, light), ground)


## A bullet strikes a helmet or a plate.
func sparks(at: Vector3, normal: Vector3) -> void:
	_sparks(at, normal, randi_range(6, 10), 5.0, _ground(at))


func _grit(at: Vector3, normal: Vector3, kind: int, amount: int, speed: float, light: Color, ground: float) -> void:
	for i in amount:
		_add(GRIT, at + normal * 0.02, _spray(normal, 0.65) * speed * randf_range(0.2, 1.0), randf_range(0.006, 0.02), randf_range(0.6, 1.6), 9.8, 0.9, _tone(kind, light), ground)


func _sparks(at: Vector3, normal: Vector3, amount: int, speed: float, ground: float) -> void:
	for i in amount:
		_add(SPARK, at + normal * 0.02, _spray(normal, 0.8) * speed * randf_range(0.25, 1.0), 0.007, randf_range(0.18, 0.55), 8.0, 2.0, Color.WHITE, ground, randf_range(0.75, 1.0))


func _spray(way: Vector3, wide: float) -> Vector3:
	return (way + Vector3(randf_range(-1, 1), randf_range(-0.7, 1), randf_range(-1, 1)) * wide).normalized()


func _tone(kind: int, light: Color) -> Color:
	var tone: Color = COLORS[kind].pick_random()
	return tone * light * randf_range(0.85, 1.15)


func _light(at: Vector3) -> Color:
	return world.light_at(at) if world else Color.WHITE


func _ground(at: Vector3) -> float:
	var below := PhysicsRayQueryParameters3D.create(at, at + Vector3.DOWN * DOWN)
	var hit_there := get_world_3d().direct_space_state.intersect_ray(below)
	return hit_there.position.y if hit_there else at.y - 50.0


func _add(kind: int, at: Vector3, speed: Vector3, size: float, life: float, pull: float, air: float, tone: Color, ground: float, heat := 1.0, wait := 0.0) -> void:
	multimesh.set_instance_transform(_next, Transform3D(Basis(speed, Vector3(size, life, ground), Vector3(pull, air, randf())), at))
	multimesh.set_instance_color(_next, tone)
	multimesh.set_instance_custom_data(_next, Color(kind, _now + wait, heat, 0))
	if _next == _kinds.size():
		_kinds.append(kind)
	else:
		_kinds[_next] = kind
	_next = (_next + 1) % MOST
	_used = mini(_used + 1, MOST)
	multimesh.visible_instance_count = _used

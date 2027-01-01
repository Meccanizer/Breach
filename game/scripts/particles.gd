class_name Particles
extends MultiMeshInstance3D
## Sparks, splinters, grit, paper flakes, glass glints, embers and fireballs, in chunky pixels. Only for show. The core
## moves all that is solid, so it falls, bounces and lies on things. Only fireballs, mist and blood drops fly in the shader
## of this one; the drops also trace their flight for surface impacts.
## An explosion also lights up the room for a moment.

signal blood_landed(hit: Dictionary, width: float)

const BitView := preload("res://scripts/bit_view.gd")

enum { GRIT, SPARK, SPLINTER, FLAKE, EMBER, FIRE, GLINT, DROP, MIST }

const MOST := 2048 ## the oldest goes first
const DROP_AIR := 0.8
const DROP_GRAVITY := 9.8
const DOWN := 6.0 ## meters to look for the ground below
const GLOW := 1.8 ## how bright an explosion is at first
const GLOW_TIME := 0.32 ## seconds until it is dark again
const _FORMS := {GRIT: BitView.Form.GRIT, SPARK: BitView.Form.SPARK, SPLINTER: BitView.Form.SPLINTER, FLAKE: BitView.Form.FLAKE, EMBER: BitView.Form.EMBER, GLINT: BitView.Form.GLINT}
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

var _drops: Dictionary[int, Dictionary] = {}
var _next := 0
var _used := 0
var _kinds := PackedByteArray()
var _now := 0.0
var _paint := ShaderMaterial.new()
var _glow: OmniLight3D
var _bits: MultiMeshInstance3D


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
	_bits = BitView.new(world)
	add_child(_bits)


func _process(delta: float) -> void:
	_now += delta
	_paint.set_shader_parameter("now", _now)
	if _glow.light_energy > 0:
		_glow.light_energy = maxf(0.0, _glow.light_energy - GLOW / GLOW_TIME * delta)


## How bright the light of the last explosion still is.
func glow() -> float:
	return _glow.light_energy


## How many there are. Of fireballs, mist and blood: how many have been made and not yet replaced.
func count() -> int:
	var sum := _used
	for form: int in _FORMS.values():
		sum += world.bit_count(form) if world else 0
	return sum


func count_of(kind: int) -> int:
	if _FORMS.has(kind):
		return world.bit_count(_FORMS[kind]) if world else 0
	return _kinds.count(kind)


## What a bullet throws out of a wall. gone: how much of the wall went with it, in square meters.
func hit(at: Vector3, normal: Vector3, kind: int, gone := 0.0) -> void:
	var light := _light(at + normal * 0.1)
	var more := 1.0 + minf(gone * 25.0, 3.0)
	_grit(at, normal, kind, int(9 * more), 3.4, light)
	match kind:
		Kit.CONCRETE, Kit.BRICK:
			_sparks(at, normal, randi_range(6, 11) if kind == Kit.CONCRETE else randi_range(2, 5), 7.0)
		Kit.WOOD:
			for i in int(5 * more):
				_bit(SPLINTER, kind, at, _spray(normal, 0.7) * randf_range(1.2, 4.0), randf_range(0.05, 0.10), randf_range(4.0, 8.0), light)
		Kit.DRYWALL, Kit.BLIND:
			for i in int(3 * more):
				_bit(FLAKE, kind, at, _spray(normal, 0.8) * randf_range(0.8, 2.6), randf_range(0.02, 0.045), randf_range(3.5, 7.0), light)
		Kit.GLASS:
			for i in int(8 * more):
				_bit(GLINT, kind, at, _spray(normal * (1.0 if randf() < 0.4 else -1.0), 0.8) * randf_range(0.8, 3.4), randf_range(0.015, 0.045), randf_range(3.0, 7.0), light)


## An explosion on a wall: a short fireball on both sides, sparks, burning bits that drift down, and the wall's own grit.
func explode(at: Vector3, normal: Vector3, kind: int, wide := 1.0) -> void:
	var ground := _ground(at + normal * 0.3)
	var camera := get_viewport().get_camera_3d()
	var near_side := 1.0 if camera == null or (camera.global_position - at).dot(normal) > 0 else -1.0
	_glow.global_position = at + normal * near_side * 0.6 + Vector3.UP * 0.2
	_glow.light_energy = GLOW * wide
	for side: Vector3 in [normal, -normal]:
		var from := at + side * 0.2
		var light := _light(from + side * 0.2)
		for i in 9:
			var way := _spray(side, 0.9)
			_add(FIRE, from + way * randf_range(0.0, 0.35) * wide, way * randf_range(0.6, 3.6), randf_range(0.5, 1.05) * wide, randf_range(0.28, 0.6), -1.2, 5.0, Color.WHITE, ground, 1.0, randf_range(0.0, 0.05))
		_sparks(from, side, 34, 13.0)
		_grit(from, side, kind, 46, 7.0, light)
		for i in 20:
			_bit(EMBER, kind, from, _spray(side + Vector3.UP * 0.5, 0.9) * randf_range(1.0, 5.0), 0.012, randf_range(1.4, 3.6), Color.BLACK, randf_range(0.6, 0.95), randf_range(0.0, 0.2))
		if kind == Kit.WOOD:
			for i in 26:
				_bit(SPLINTER, kind, from, _spray(side, 0.8) * randf_range(2.0, 8.0), randf_range(0.06, 0.16), randf_range(6.0, 11.0), light)
		elif kind == Kit.DRYWALL or kind == Kit.BLIND:
			for i in 26:
				_bit(FLAKE, kind, from, _spray(side, 0.9) * randf_range(1.0, 6.0), randf_range(0.03, 0.07), randf_range(5.0, 9.0), light)


## Damage determines both the droplet count and speed. Blasts spray away from the charge. A shot drives most of it out of
## the far side, in a tight cone along its way, and lets a few drops fall back. through: meters from where it goes in to there.
func blood(at: Vector3, way: Vector3, damage: float, blast: bool, through := 0.0) -> void:
	var amount := clampi(int((damage - 5.0) * (0.55 if blast else 0.85)), 0, 96)
	if amount == 0:
		return
	way = way.normalized()
	var light := _light(at)
	var ground := _ground(at)
	var speed := clampf(3.5 + damage * 0.07, 3.5, 13.0)
	var out := at + way * through
	if through > 0.0: # not out on the far side of a wall they lean on
		var ray := PhysicsRayQueryParameters3D.create(at, out + way * 0.03, 1)
		for person: CollisionObject3D in get_tree().get_nodes_in_group(&"players") + get_tree().get_nodes_in_group(&"avatars"):
			ray.exclude += [person.get_rid()]
		var wall := get_world_3d().direct_space_state.intersect_ray(ray)
		if wall:
			out = at + way * maxf(at.distance_to(wall.position) - 0.03, 0.0)
	for i in amount:
		var size := randf_range(0.012, 0.030)
		if blast:
			_drop(at, _spray(way, 0.7) * speed * randf_range(0.35, 1.1), size, light)
		elif i % 8 == 0:
			_drop(at, _spray(-way, 0.6) * randf_range(0.6, 2.2), size, light)
		else:
			_drop(out, _spray(way, 0.26) * speed * randf_range(0.45, 1.15), size, light)
	for i in clampi(int(damage / 14.0), 1, 7) if blast else 0: # only a blast leaves a red haze
		_add(MIST, out, _spray(way, 0.6 if blast else 0.3) * speed * randf_range(0.2, 0.7), randf_range(0.16, 0.34), randf_range(0.25, 0.5), 0.8, 6.0, _tone(Gore.FLESH, light) * 1.5, ground)


## A few drops out of an open wound.
func drip(at: Vector3, speed: Vector3) -> void:
	var light := _light(at)
	for i in 3:
		_drop(at, speed * randf_range(0.6, 1.1) + Vector3(randf_range(-0.3, 0.3), randf_range(-0.2, 0.3), randf_range(-0.3, 0.3)), randf_range(0.010, 0.024), light)


func _drop(at: Vector3, speed: Vector3, size: float, light: Color) -> void:
	var slot := _next
	var life := randf_range(1.3, 2.0) # long enough to come down from head height
	_add(DROP, at, speed, size, life, DROP_GRAVITY, DROP_AIR, _tone(Gore.FLESH, light), -10000.0)
	_drops[slot] = {"start": at, "last": at, "speed": speed, "size": size, "age": 0.0, "life": life}


func _physics_process(delta: float) -> void:
	if _drops.is_empty():
		return
	var ignore: Array[RID] = []
	for person: CollisionObject3D in get_tree().get_nodes_in_group(&"players") + get_tree().get_nodes_in_group(&"avatars"):
		ignore.append(person.get_rid())
	var space := get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.ZERO, 1, ignore)
	for slot: int in _drops.keys():
		var drop: Dictionary = _drops[slot]
		var age := minf(drop.age + delta, drop.life)
		# Match the shader trajectory and sweep the full distance moved this tick.
		var slow := (1.0 - exp(-DROP_AIR * age)) / DROP_AIR
		var at: Vector3 = drop.start + drop.speed * slow + Vector3.DOWN * DROP_GRAVITY * (age - slow) / DROP_AIR
		ray.from = drop.last
		ray.to = at
		var hit := space.intersect_ray(ray)
		if hit:
			_drops.erase(slot)
			multimesh.set_instance_custom_data(slot, Color(DROP, _now - drop.life - 1.0, 1.0, 0.0))
			blood_landed.emit(hit, clampf(drop.size * 10.0, 0.12, 0.27))
		elif age >= drop.life:
			_drops.erase(slot)
		else:
			drop.last = at
			drop.age = age


## A bullet strikes a helmet or a plate.
func sparks(at: Vector3, normal: Vector3) -> void:
	_sparks(at, normal, randi_range(6, 10), 5.0)


func _grit(at: Vector3, normal: Vector3, kind: int, amount: int, speed: float, light: Color) -> void:
	for i in amount:
		_bit(GRIT, kind, at + normal * 0.02, _spray(normal, 0.65) * speed * randf_range(0.2, 1.0), randf_range(0.006, 0.02), randf_range(1.2, 3.5), light)


func _sparks(at: Vector3, normal: Vector3, amount: int, speed: float, _unused := 0.0) -> void:
	for i in amount:
		_bit(SPARK, 0, at + normal * 0.02, _spray(normal, 0.8) * speed * randf_range(0.25, 1.0), 0.007, randf_range(0.18, 0.55), Color.BLACK, randf_range(0.75, 1.0))


## One that the core moves. heat: of sparks and embers.
func _bit(kind: int, look: int, at: Vector3, speed: Vector3, size: float, life: float, light: Color, heat := 0.0, wait := 0.0) -> void:
	if world == null:
		return
	var tone := _tone(look, Color.WHITE) if heat == 0.0 else Color(heat, 0, 0)
	var high := 0.16 if kind == SPLINTER else 0.2 if kind == FLAKE or kind == GLINT else 1.0
	world.throw_bit(_FORMS[kind], look, at, speed, size, high, life, tone, light, wait)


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
	_drops.erase(_next)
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

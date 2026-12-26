class_name Debris
extends Node3D
## Chips and chunks that fly off walls, bounce once or twice and stay on the floor for a while.
## Each piece is its own node, so it is lit by wherever it flies and lands.

const LIMIT := 340 ## the oldest goes first
const GRAVITY := 9.8
const BOUNCE := 0.28
const CHIP := 0.03 ## smaller pieces than this vanish quickly
const SHAPES := 5 ## different pieces of each material
## How long, high and deep a piece is compared with its size, and how crooked, by wall material.
const PROPORTIONS := [Vector3(1.0, 0.12, 0.8), Vector3(1.7, 0.3, 0.45), Vector3(1.2, 0.3, 0.9), Vector3(1.1, 0.6, 0.8), Vector3(1.0, 0.75, 0.9), Vector3(2.4, 0.06, 0.5), Vector3(1.0, 0.5, 0.7)]
const CROOKED := [0.42, 0.22, 0.34, 0.2, 0.3, 0.12, 0.36]
const PICTURES := ["glass", "wood", "gypsum", "bricks", "concrete", "blind", "flesh"] ## by wall material; the last one is for Gore

@export var world: GameWorld ## knows how bright it is where

var _pool: Array[MeshInstance3D] = []
var _flying: Array[Dictionary] = []
var _shapes: Array = [] # by wall material
var _materials: Array[Material] = []


func _ready() -> void:
	top_level = true
	var dice := RandomNumberGenerator.new()
	dice.seed = 3
	for kind in PICTURES.size():
		var some: Array[Mesh] = []
		for i in SHAPES:
			some.append(_make_chunk(dice, PROPORTIONS[kind], CROOKED[kind]))
		_shapes.append(some)
	for picture: String in PICTURES:
		var m: Material = load("res://art/materials/%s.tres" % picture)
		_materials.append(Surfaces.for_prop(m, Vector2(0.3, 0.2)) if m is ShaderMaterial else m)


func count() -> int:
	return _flying.size()


func pieces() -> Array[MeshInstance3D]:
	var found: Array[MeshInstance3D] = []
	for one in _flying:
		found.append(one.node)
	return found


## Many pieces from one spot, thrown away from the surface.
func burst(at: Vector3, normal: Vector3, kind: int, amount: int, speed: float, size: float) -> void:
	for i in amount:
		var spread := Vector3(randf_range(-1, 1), randf_range(-0.5, 1), randf_range(-1, 1)) * 0.7
		throw(at + normal * 0.02, (normal + spread) * speed * randf_range(0.35, 1.0), kind, size * randf_range(0.5, 1.4))


func throw(at: Vector3, speed: Vector3, kind: int, size: float) -> void:
	var node: MeshInstance3D
	if _flying.size() >= LIMIT:
		node = _flying.pop_front().node
	elif _pool.is_empty():
		node = MeshInstance3D.new()
		node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED # see _light
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
	else:
		node = _pool.pop_back()
	node.mesh = _shapes[kind].pick_random()
	_light(node, at)
	node.material_override = _materials[kind]
	node.show()
	var flat := Vector3(speed.x, 0, speed.z)
	var life := randf_range(1.0, 1.8) if size < CHIP else randf_range(9.0, 13.0)
	var one := {"node": node, "at": at, "speed": speed, "size": Vector3.ONE * size, "high": size * float(PROPORTIONS[kind].y),
		"turn": Vector3(randf(), randf(), randf()) * TAU, "spin": Vector3(randf_range(-9, 9), randf_range(-9, 9), randf_range(-9, 9)),
		"life": life, "floor": _ground_below(at + flat * 0.25), "room": _room_ahead(at, flat), "still": false}
	_flying.append(one)
	_place(one)


func _ground_below(at: Vector3) -> float:
	var hit := _ray(at + Vector3.UP * 0.05, at + Vector3.DOWN * 8)
	return hit.position.y if hit else at.y - 8


## How far it can fly sideways before it meets a wall.
func _room_ahead(at: Vector3, flat: Vector3) -> float:
	if flat.length_squared() < 0.01:
		return 0.0
	var way := flat.normalized()
	var hit := _ray(at + way * 0.06, at + way * 6)
	return at.distance_to(hit.position) - 0.05 if hit else INF


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	return get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to))


func _process(delta: float) -> void:
	var done := 0
	for one in _flying:
		one.life -= delta
		if one.life <= 0:
			one.node.hide()
			_pool.append(one.node)
			done += 1
			continue
		if one.still and one.life > 0.4:
			continue
		if not one.still:
			_fly(one, delta)
		_place(one)
	if done > 0:
		_flying = _flying.filter(func(one: Dictionary) -> bool: return one.life > 0)


func _fly(one: Dictionary, delta: float) -> void:
	one.speed.y -= GRAVITY * delta
	var step: Vector3 = one.speed * delta
	one.room -= Vector2(step.x, step.z).length()
	if one.room <= 0: # reached a wall: drop down along it
		one.speed.x = 0.0
		one.speed.z = 0.0
		step.x = 0.0
		step.z = 0.0
		one.room = INF
	one.at += step
	one.turn += one.spin * delta
	var rest: float = one.floor + one.high * 0.5
	if one.at.y > rest:
		return
	one.at.y = rest
	if one.speed.y < -1.2:
		one.speed = Vector3(one.speed.x * 0.55, -one.speed.y * BOUNCE, one.speed.z * 0.55)
		one.spin *= 0.5
	else:
		one.still = true
		one.turn = Vector3(0, one.turn.y, 0) # lies flat
		_light(one.node, one.at + Vector3.UP * 0.1)


func _place(one: Dictionary) -> void:
	var shrink := clampf(one.life / 0.4, 0.02, 1.0)
	one.node.transform = Transform3D(Basis.from_euler(one.turn).scaled_local(one.size * shrink), one.at)


## Baked light doesn't reach things that move, so each piece is told how bright it is around it.
func _light(node: MeshInstance3D, at: Vector3) -> void:
	var light := world.light_at(at) if world else Color.BLACK
	node.set_instance_shader_parameter("around", Vector3(light.r, light.g, light.b))


## A crooked block with flat sides, about 1 m long.
static func _make_chunk(dice: RandomNumberGenerator, proportions: Vector3, crooked: float) -> ArrayMesh:
	var corners: Array[Vector3] = []
	for i in 8:
		var corner := Vector3(1 if i & 1 else -1, 1 if i & 2 else -1, 1 if i & 4 else -1) * 0.5
		var off := Vector3(dice.randf_range(-1, 1), dice.randf_range(-0.6, 0.6), dice.randf_range(-1, 1)) * crooked
		corners.append((corner + off) * proportions)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side: Array in [[0, 2, 3, 1], [4, 5, 7, 6], [0, 4, 6, 2], [1, 3, 7, 5], [0, 1, 5, 4], [2, 6, 7, 3]]:
		for triangle: Array in [[side[0], side[2], side[1]], [side[0], side[3], side[2]]]:
			var a := corners[triangle[0]]
			var b := corners[triangle[1]]
			var c := corners[triangle[2]]
			var normal := (c - a).cross(b - a).normalized()
			for corner: Vector3 in [a, b, c]:
				tool.set_normal(normal)
				var most := normal.abs().max_axis_index()
				tool.set_uv(Vector2(corner.z, corner.y) if most == 0 else Vector2(corner.x, corner.z) if most == 1 else Vector2(corner.x, corner.y))
				tool.add_vertex(corner)
	tool.generate_tangents()
	return tool.commit()

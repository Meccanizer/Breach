class_name Debris
extends Node3D
## Chips and chunks that fly off walls and things, bounce and stay on the floor for a while. The core moves them, so they
## meet walls, holes and furniture, and fall when what they lie on is gone. They are drawn as flat pictures.

const BitView := preload("res://scripts/bit_view.gd")
const CHIP := 0.03 ## smaller pieces than this vanish quickly
const PICTURES := ["glass", "wood", "gypsum", "bricks", "concrete", "blind", "flesh"] ## by wall material; the last one is for Gore

@export var world: GameWorld

var _view: MultiMeshInstance3D


func _ready() -> void:
	top_level = true
	_view = BitView.new(world, true)
	add_child(_view)


func count() -> int:
	return world.bit_count(BitView.Form.CHUNK) if world else 0


## Where they all are.
func pieces() -> PackedVector3Array:
	return world.bit_places(BitView.Form.CHUNK) if world else PackedVector3Array()


## Many pieces from one spot, thrown away from the surface.
func burst(at: Vector3, normal: Vector3, kind: int, amount: int, speed: float, size: float) -> void:
	if world == null:
		return
	var light := world.light_at(at + normal * 0.1)
	for i in amount:
		var spread := Vector3(randf_range(-1, 1), randf_range(-0.5, 1), randf_range(-1, 1)) * 0.7
		_throw(at + normal * 0.02, (normal + spread) * speed * randf_range(0.35, 1.0), kind, size * randf_range(0.5, 1.4), light)


func throw(at: Vector3, speed: Vector3, kind: int, size: float) -> void:
	if world:
		_throw(at, speed, kind, size, world.light_at(at))


func _throw(at: Vector3, speed: Vector3, kind: int, size: float, light: Color) -> void:
	var life := randf_range(1.6, 2.8) if size < CHIP else randf_range(10.0, 15.0)
	var tone: Color = Particles.COLORS[kind].pick_random() * randf_range(0.85, 1.15)
	world.throw_bit(BitView.Form.CHUNK, kind, at, speed, size * 1.25, BitView.HIGH[kind], life, tone, light)

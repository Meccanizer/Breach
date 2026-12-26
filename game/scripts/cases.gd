class_name Cases
extends MultiMeshInstance3D
## Spent cases that fly out of guns, bounce and lie around for a while. Flat pictures that face the viewer, all drawn at once.

const MOST := 160 ## the oldest goes first
const LENGTH := 0.044
const WIDTH := 0.012
const SHELL := Vector2(0.066, 0.021) ## length and width of one from a shotgun
const GRAVITY := 9.8
const BOUNCE := 0.36
const STAYS := 30.0 ## seconds


class Case:
	var at: Vector3
	var speed: Vector3
	var axis: Vector3 ## where its open end points
	var spin: Vector3
	var light: Color
	var shell := false ## red, from a shotgun
	var age := 0.0
	var still := false


@export var world: GameWorld

var _cases: Array[Case] = [] # the oldest first


func _ready() -> void:
	top_level = true
	var card := QuadMesh.new()
	card.size = Vector2.ONE
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = card
	multimesh.instance_count = MOST
	multimesh.visible_instance_count = 0
	var paint := ShaderMaterial.new()
	paint.shader = load("res://shaders/case.gdshader")
	material_override = paint
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3.ONE * -500, Vector3.ONE * 1000)


func count() -> int:
	return _cases.size()


## Where one is, counted from the oldest.
func place(which: int) -> Vector3:
	return _cases[which].at


## Its length and width.
func size_of(which: int) -> Vector2:
	return SHELL if _cases[which].shell else Vector2(LENGTH, WIDTH)


## Throws one out along -z of this place. push: the speed of whoever holds the gun.
func eject(from: Transform3D, push: Vector3, shell := false) -> void:
	var turned := from.basis.orthonormalized()
	var one := Case.new()
	one.shell = shell
	one.at = from.origin
	one.speed = push + turned * Vector3(randf_range(-0.35, 0.35), randf_range(0.7, 1.5), -randf_range(2.2, 3.2))
	one.axis = (turned * Vector3(1, randf_range(-0.2, 0.2), 0)).normalized()
	one.spin = Vector3(randf_range(-10, 10), randf_range(-26, 26), randf_range(-10, 10))
	one.light = _light(one.at)
	if _cases.size() >= MOST:
		_cases.pop_front()
	_cases.append(one)


func _process(delta: float) -> void:
	for one in _cases:
		one.age += delta
		if not one.still:
			_fly(one, delta)
	while not _cases.is_empty() and _cases[0].age > STAYS:
		_cases.pop_front()
	multimesh.visible_instance_count = _cases.size()
	for i in _cases.size():
		var one := _cases[i]
		var size := size_of(i)
		multimesh.set_instance_transform(i, Transform3D(Basis(one.axis, Vector3(size.x, size.y, 0), Vector3.BACK), one.at))
		multimesh.set_instance_color(i, Color(one.light, 0.0 if one.shell else 1.0))


func _fly(one: Case, delta: float) -> void:
	one.speed.y -= GRAVITY * delta
	var step := one.speed * delta
	one.axis = (one.axis + one.spin.cross(one.axis) * delta).normalized()
	var query := PhysicsRayQueryParameters3D.create(one.at, one.at + step + step.normalized() * WIDTH)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or hit.collider is CharacterBody3D:
		one.at += step
		return
	one.at = hit.position + hit.normal * WIDTH * 0.6
	var into := one.speed.dot(hit.normal)
	var along: Vector3 = one.speed - hit.normal * into
	if hit.normal.y > 0.7 and into > -0.9: # too slow to bounce again: it lies down
		one.still = true
		one.axis = Vector3(one.axis.x, 0, one.axis.z).normalized() if Vector2(one.axis.x, one.axis.z).length() > 0.05 else Vector3.RIGHT
		one.light = _light(one.at + Vector3.UP * 0.05)
		return
	one.speed = along * 0.6 - hit.normal * into * BOUNCE
	one.spin = Vector3(randf_range(-14, 14), randf_range(-14, 14), randf_range(-14, 14))


func _light(at: Vector3) -> Color:
	return world.light_at(at) * 1.15 if world else Color.WHITE

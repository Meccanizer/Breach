class_name GroundShadows
extends MultiMeshInstance3D
## The soft dark patch under everything loose. The bake has no shadow of things that move, and without one they seem to float.
## All of them are drawn at once.

const MOST := 1024
const REACH := 0.7 ## meters: higher above the ground there is none left
const RIM := 0.09 ## how far it goes beyond the thing
const LIFT := 0.006 ## above the ground, so it doesn't flicker
const DARKEST := 0.62

var _place := {} ## by thing: its number
var _free: Array[int] = []
var _seen := {} ## by thing: [place, darkness], for tests: without a screen the drawing keeps nothing


func _init() -> void:
	name = "GroundShadows"
	top_level = true
	var card := PlaneMesh.new()
	card.size = Vector2.ONE
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = card
	multimesh.instance_count = MOST
	multimesh.visible_instance_count = 0
	var paint := ShaderMaterial.new()
	paint.shader = load("res://shaders/ground_shadow.gdshader")
	material_override = paint
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	custom_aabb = AABB(Vector3.ONE * -500, Vector3.ONE * 1000)


func _ready() -> void:
	WarmUp.prepare(multimesh.mesh, material_override, true, false, true)


func count() -> int:
	return _place.size()


## Where the shadow of this thing lies, and how dark it is from 0 to 1.
func of(thing: Node3D) -> Array:
	return _seen[thing]


## bounds: the space the thing takes up now.
func place(thing: RigidBody3D, bounds: AABB) -> void:
	if not _place.has(thing):
		if _place.size() >= MOST:
			return
		_place[thing] = _free.pop_back() if _free else _place.size()
		multimesh.visible_instance_count = maxi(multimesh.visible_instance_count, _place[thing] + 1)
	var i: int = _place[thing]
	var middle := bounds.get_center()
	var from := Vector3(middle.x, bounds.position.y + minf(0.1, bounds.size.y / 2), middle.z)
	var ray := PhysicsRayQueryParameters3D.create(from, Vector3(middle.x, bounds.position.y - REACH, middle.z), 1)
	ray.exclude = [thing.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty() or hit.normal.y < 0.5:
		multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))
		_seen[thing] = [Vector3.ZERO, 0.0]
		return
	var high := clampf((bounds.position.y - hit.position.y) / REACH, 0.0, 1.0)
	var size := Vector2(bounds.size.x, bounds.size.z) + Vector2.ONE * RIM * 2 * (1.0 + high * 1.5)
	var flat := Basis(Quaternion(Vector3.UP, hit.normal)) * Basis.from_scale(Vector3(size.x, 1, size.y))
	multimesh.set_instance_transform(i, Transform3D(flat, hit.position + hit.normal * LIFT))
	_seen[thing] = [hit.position, DARKEST * (1.0 - high) * (1.0 - high)]
	multimesh.set_instance_custom_data(i, Color(size.x, size.y, DARKEST * (1.0 - high) * (1.0 - high), RIM * (1.0 + high * 1.5) * 2))


func drop(thing: RigidBody3D) -> void:
	if not _place.has(thing):
		return
	var i: int = _place[thing]
	_place.erase(thing)
	_seen.erase(thing)
	_free.append(i)
	multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO))

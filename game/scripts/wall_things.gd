class_name WallThings
extends Node3D
## Radiators, boards, fuse boxes: they come down when too much of the wall behind them is gone.
## Works for every node in the group "hung" that has a child "Mesh" and its back at z = 0, like Furniture makes them.
## Bodies are let go and fall by themselves; flat things like carpets are laid down here.

signal landed(thing: Node3D, at: Vector3)

const GROUP := &"hung"
const HOLD := 0.5 ## it falls when less than this share of the wall behind it is left
const SPOTS := Vector2i(5, 4) ## places on its back that the wall holds
const GRAVITY := 9.8
const TIP := 1.1 ## radians per second
const LOW := 0.25 ## lying things up to this high don't stop feet
const SEEN_BY_BULLETS_ONLY := 1 << 5


class Fall:
	var thing: Node3D
	var body: AABB ## its size, seen from itself
	var from: Transform3D
	var drop := 0.0
	var speed := 0.0
	var most_drop := 0.0
	var lean := 0.0
	var spin := 0.0
	var most_lean := PI / 2
	var landed := false


@export var world: GameWorld
@export var particles: Particles
@export var props: Props

var _spots := {} ## by panel: [{thing, at}]
var _held := {} ## by thing: how many places hold it
var _full := {} ## by thing: how many held it at first
var _falls: Array[Fall] = []


func _ready() -> void:
	world.pieces_broken.connect(_on_pieces_broken)
	await get_tree().physics_frame # walls can be felt from now on
	await get_tree().physics_frame
	for thing: Node3D in get_tree().get_nodes_in_group(GROUP):
		if world.is_ancestor_of(thing):
			_find_wall(thing)


func falling() -> int:
	return _falls.size()


func _find_wall(thing: Node3D) -> void:
	var body := _body(thing)
	var held := 0
	for i in SPOTS.x * SPOTS.y:
		var share := (Vector2(i % SPOTS.x, i / SPOTS.x) + Vector2.ONE * 0.5) / Vector2(SPOTS)
		var spot := Vector3(body.position.x + body.size.x * share.x, body.position.y + body.size.y * share.y, 0)
		var hit := _ray(thing, thing.global_transform * (spot + Vector3.BACK * 0.02), thing.global_transform * (spot + Vector3.FORWARD * 0.3))
		if hit.is_empty():
			continue
		held += 1
		if hit.collider is BreakablePanel:
			if not _spots.has(hit.collider):
				_spots[hit.collider] = []
			_spots[hit.collider].append({"thing": thing, "at": hit.collider.to_local(hit.position)})
	_held[thing] = held
	_full[thing] = held


func _on_pieces_broken(panel: BreakablePanel, places: PackedVector3Array, _blast: bool) -> void:
	if not _spots.has(panel):
		return
	var gone := {}
	var size: float = Kit.PIECE[panel.panel_material]
	for place in places:
		var at := panel.to_local(place)
		gone[Vector2i(floori(at.x / size), floori(at.y / size))] = true
	var left := []
	for spot: Dictionary in _spots[panel]:
		if not gone.has(Vector2i(floori(spot.at.x / size), floori(spot.at.y / size))):
			left.append(spot)
			continue
		if not is_instance_valid(spot.thing) or not _held.has(spot.thing): # the blast itself may have broken it
			continue
		_held[spot.thing] -= 1
		if _held[spot.thing] < _full[spot.thing] * HOLD:
			_held.erase(spot.thing)
			_let_go(spot.thing)
	_spots[panel] = left


func _let_go(thing: Node3D) -> void:
	if thing is RigidBody3D:
		if props:
			if not props.release(thing):
				return
		else:
			thing.freeze = false
		thing.linear_velocity = thing.global_basis.z * 0.25
		thing.angular_velocity = thing.global_basis.x * TIP # so it ends up on its face
		return
	var fall := Fall.new()
	fall.thing = thing
	fall.body = _body(thing)
	fall.from = thing.global_transform
	var front := thing.global_transform * Vector3(0, fall.body.position.y + 0.05, fall.body.end.z + 0.05)
	var ground := _ray(thing, front, front + Vector3.DOWN * 12)
	fall.most_drop = maxf(0, front.distance_to(ground.position) - 0.05) if ground else 12.0
	_falls.append(fall)


func _physics_process(delta: float) -> void:
	for fall in _falls:
		if fall.landed:
			_topple(fall, delta)
		else:
			_drop(fall, delta)
		_place(fall)
	_falls = _falls.filter(func(fall: Fall) -> bool: return not (fall.landed and fall.lean >= fall.most_lean))


func _drop(fall: Fall, delta: float) -> void:
	fall.speed += GRAVITY * delta
	fall.drop += fall.speed * delta
	if fall.drop < fall.most_drop:
		return
	fall.drop = fall.most_drop
	fall.landed = true
	fall.spin = 0.7
	fall.most_lean = _room_to_lean(fall)
	_hit_floor(fall, 0.0)


func _topple(fall: Fall, delta: float) -> void:
	fall.spin += 1.5 * GRAVITY / fall.body.size.y * sin(fall.lean) * delta
	fall.lean += fall.spin * delta
	if fall.lean < fall.most_lean:
		return
	fall.lean = fall.most_lean
	_hit_floor(fall, fall.body.size.y * sin(fall.lean) * 0.6)
	if _place(fall).size.y < LOW and fall.thing is CollisionObject3D:
		fall.thing.collision_layer = SEEN_BY_BULLETS_ONLY


## How far it can tip forward over its lower front edge.
func _room_to_lean(fall: Fall) -> float:
	var body := fall.body
	if body.size.y < body.size.z * 1.3: # stands firmly on its own
		return 0.0
	var most := PI / 2
	var place := _tipped(fall)
	for part in range(1, 6):
		var high := body.size.y * part / 5.0
		for side: float in [0.05, 0.5, 0.95]:
			var from := place * Vector3(body.position.x + body.size.x * side, body.position.y + high - 0.01, body.end.z + 0.005)
			var hit := _ray(fall.thing, from, from + place.basis.z * high)
			if hit:
				most = minf(most, asin(clampf(from.distance_to(hit.position) / high, 0, 1)))
	return most


func _hit_floor(fall: Fall, ahead: float) -> void:
	var at := _tipped(fall) * Vector3(fall.body.get_center().x, fall.body.position.y, fall.body.end.z) if ahead == 0 else \
			fall.from * Vector3(fall.body.get_center().x, fall.body.position.y, fall.body.end.z + ahead) + Vector3.DOWN * fall.drop
	if particles:
		particles.hit(at + Vector3.UP * 0.03, Vector3.UP, Kit.CONCRETE)
	landed.emit(fall.thing, at)


func _tipped(fall: Fall) -> Transform3D:
	var edge := Vector3(0, fall.body.position.y, fall.body.end.z)
	var tip := Transform3D(Basis(Vector3.RIGHT, fall.lean), edge) * Transform3D(Basis(), -edge)
	return Transform3D(Basis(), Vector3.DOWN * fall.drop) * fall.from * tip


## Moves it, and what bullets feel of it. Returns the space it takes up.
func _place(fall: Fall) -> AABB:
	fall.thing.global_transform = _tipped(fall)
	for shape: Node in fall.thing.get_children():
		if shape is CollisionShape3D and shape.has_meta("box"):
			var size: Vector3 = shape.shape.size
			world.move_box(shape.get_meta("box"), shape.global_transform * AABB(-size / 2, size))
	return fall.thing.global_transform * fall.body


func _body(thing: Node3D) -> AABB:
	var mesh: MeshInstance3D = thing.get_node("Mesh")
	return mesh.transform * mesh.get_aabb()


func _ray(thing: Node3D, from: Vector3, to: Vector3) -> Dictionary:
	var ray := PhysicsRayQueryParameters3D.create(from, to)
	var skip: Array[RID] = []
	if thing is CollisionObject3D:
		skip.append(thing.get_rid())
	for player: CollisionObject3D in get_tree().get_nodes_in_group(&"players"):
		skip.append(player.get_rid())
	ray.exclude = skip
	return get_world_3d().direct_space_state.intersect_ray(ray)

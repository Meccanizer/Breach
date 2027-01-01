class_name Doors
extends Node3D
## Lets people use the doors of a world: finds the one within reach, stops a leaf that would run into somebody,
## and puts handles on them.

signal barred(door: BreakablePanel, is_barred: bool) ## something holds it up, or no longer does

const REACH := Props.REACH ## meters from the eye
const LOOK := 0.75 ## how directly one has to look at the handle, as a cosine, when not at the leaf itself
const HANDLE_HEIGHT := 1.0
const HANDLE_FROM_EDGE := 0.08
const SPACE := 0.18 ## meters kept free ahead of a moving leaf
const HEAVY := 45.0 ## kilograms: such a thing bars a door
const SHOVE := 2.0 ## m/s a door gives to what it runs into
const STUCK := 0.5 ## m/s: slower than this in spite of the shove, a thing has nowhere to go
const SLABS := [[0.0, 0.0, 0.5, 0.42], [0.5, 0.0, 0.5, 0.3], [0.0, 0.42, 0.42, 0.58], [0.42, 0.42, 0.58, 0.26], [0.5, 0.68, 0.5, 0.32]] ## what a door falls into: left, low, wide and high, as shares of it
const USABLE := 0.35 ## a door with a larger share of it gone can't be used

@export var world: GameWorld
@export var debris: Debris
@export var props: Props ## where broken locks and boards fall down

var _doors: Array[BreakablePanel] = []
var _handles := {} # by door: its handles
var _frame: ArrayMesh # of every glass door
var _leaf := BoxShape3D.new()
var _pushed := {} # by door: what it shoved a moment ago
var _barred := {} # those that are held up
var _locks := {} # by door: the padlock on both of its sides


func _ready() -> void:
	for panel: BreakablePanel in world.find_children("*", "BreakablePanel", true, false):
		if panel.hinge > 0:
			_doors.append(panel)
			if panel.panel_material == Kit.GLASS:
				_add_frame(panel)
			_add_handles(panel)
	world.pieces_broken.connect(_on_pieces_broken)
	world.lock_broken.connect(_on_lock_broken)
	world.board_broke.connect(_on_board_broke)
	_bar_doors()


## What was put up to hold a door shut names the door it belongs to; both leaves of a double door have the same name.
func _bar_doors() -> void:
	var bars := {}
	for node: Node3D in world.find_children("*", "Node3D", true, false):
		var name: String = node.get_meta("gone", {}).get("unless", "")
		if name:
			if not bars.has(name):
				bars[name] = {"doors": [], "boards": [], "locks": []}
			bars[name]["boards" if node is BreakablePanel else "locks"].append(node)
	for door in _doors:
		var bar: Dictionary = bars.get(door.get_meta("lock", ""), {})
		if bar:
			bar.doors.append(door)
			_locks[door] = bar.locks
	for bar: Dictionary in bars.values():
		var middle := Vector3.ZERO
		for lock: MeshInstance3D in bar.locks:
			middle += lock.global_transform * _lock_middle(lock) / bar.locks.size()
		if bar.doors:
			world.bar_doors(bar.doors, bar.boards, not bar.locks.is_empty(), middle)


## The padlock hangs at the bottom of its mesh; above it are the hasp and the links.
func _lock_middle(lock: MeshInstance3D) -> Vector3:
	var box := lock.get_aabb()
	return Vector3(box.get_center().x, box.position.y + minf(0.035, box.size.y / 2), 0)


func _on_lock_broken(door: BreakablePanel, _at: Vector3, way: Vector3) -> void:
	for lock: MeshInstance3D in _locks.get(door, []):
		if props:
			props.toss_in(lock, lock.global_transform, way * randf_range(0.2, 0.8) + Vector3.UP * randf_range(0.3, 1.0) + lock.global_basis.z * 0.6, 0.4, "metal")
		lock.get_parent().remove_child(lock)
		lock.queue_free()
	for one: BreakablePanel in _locks.keys():
		if _locks[one] == _locks.get(door) and one != door:
			_locks.erase(one)
	_locks.erase(door)


## It falls in two, where it was hit.
func _on_board_broke(board: BreakablePanel, at: Vector3, way: Vector3) -> void:
	if props == null:
		return
	var size := _size(board)
	var cut := clampf((board.global_transform.affine_inverse() * at).x, size.x * 0.2, size.x * 0.8)
	for part: Vector2 in [Vector2(0, cut), Vector2(cut, size.x)]:
		var half := MeshInstance3D.new()
		half.mesh = BoxMesh.new()
		half.mesh.size = Vector3(part.y - part.x - 0.02, size.y, board.thickness)
		half.material_override = board.edge if board.edge else board.face
		var middle := Vector3((part.x + part.y) / 2, size.y / 2, -board.thickness / 2)
		props.toss_in(half, board.global_transform * Transform3D(Basis(), middle), way * randf_range(0.6, 1.6) + board.global_basis.x * (0.5 if part.x > 0 else -0.5) + Vector3.UP * randf_range(0, 0.6), 1.2, "wood")
		half.free()
	if debris:
		for i in 10:
			debris.throw(at + board.global_basis.x * randf_range(-0.12, 0.12) + board.global_basis.y * randf_range(-0.08, 0.08), way * randf_range(0.5, 2.5) + Vector3(randf_range(-1, 1), randf_range(-0.3, 1.2), randf_range(-1, 1)), Kit.WOOD, randf_range(0.02, 0.07))


## The door somebody with these eyes would open now, or null.
func in_reach(eye: Vector3, ahead: Vector3) -> BreakablePanel:
	var space := get_world_3d().direct_space_state
	var seen := space.intersect_ray(_ray(eye, eye + ahead * REACH))
	if seen and seen.collider is BreakablePanel and _is_usable(seen.collider):
		return seen.collider
	var best: BreakablePanel = null
	var best_look := LOOK
	for door in _doors:
		var way := door.global_transform * _handle_spot(door) - eye
		var look := way.normalized().dot(ahead)
		if way.length() > REACH or look < best_look or not _is_usable(door):
			continue
		var between := space.intersect_ray(_ray(eye, eye + way))
		if between.is_empty() or between.collider == door:
			best = door
			best_look = look
	return best


## Looks right at a door that can be opened.
func is_faced(eye: Vector3, ahead: Vector3) -> bool:
	return faced(eye, ahead) != null


## The usable door right where one looks, or null. past: something in the hand, which one sees past.
func faced(eye: Vector3, ahead: Vector3, past: CollisionObject3D = null) -> BreakablePanel:
	var ray := _ray(eye, eye + ahead * REACH)
	if past:
		ray.exclude = ray.exclude + [past.get_rid()]
	var door := get_world_3d().direct_space_state.intersect_ray(ray).get("collider") as BreakablePanel
	return door if door and _is_usable(door) else null


## A door that can't be used, or a plank across it, right where one looks: {door, text}, or nothing.
func shut_in_reach(eye: Vector3, ahead: Vector3) -> Dictionary:
	var seen := get_world_3d().direct_space_state.intersect_ray(_ray(eye, eye + ahead * REACH))
	var panel := seen.get("collider") as BreakablePanel
	if panel == null:
		return {}
	if world.is_barred(panel):
		return {"door": panel, "text": "Locked" if world.is_locked(panel) else "Boarded up"}
	return {"door": panel, "text": "Boarded up"} if panel.get_meta("gone", {}).has("unless") else {}


## Where its handle is, seen from the door.
func handle_spot(door: BreakablePanel) -> Vector3:
	return _handle_spot(door)


func is_open(door: BreakablePanel) -> bool:
	return absf(world.door_angle(door)) > 2.0


func handles(door: BreakablePanel) -> int:
	return _handles.get(door, []).size()


func _physics_process(_delta: float) -> void:
	for door in _doors:
		var way := world.door_turns(door)
		if way != 0:
			_light_frame(door)
			var is_barred := _is_barred(door, way)
			world.hold_door(door, is_barred)
			if is_barred != _barred.has(door):
				if is_barred:
					_barred[door] = true
				else:
					_barred.erase(door)
				barred.emit(door, is_barred)


func _is_usable(panel: BreakablePanel) -> bool:
	return panel.hinge > 0 and not world.is_barred(panel) and panel.hole_area() < _size(panel).x * _size(panel).y * USABLE


## People and heavy things stop a door. Light things get pushed along, unless they can't go anywhere.
func _is_barred(door: BreakablePanel, way: int) -> bool:
	var size := _size(door)
	_leaf.size = Vector3(size.x, size.y - 0.1, SPACE)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _leaf
	var off := SPACE / 2 if way > 0 else -door.thickness - SPACE / 2
	query.transform = door.global_transform * Transform3D(Basis(), Vector3(size.x / 2, size.y / 2 + 0.05, off))
	query.collision_mask = 1 | Props.SMALL
	var barred := false
	var before: Array = _pushed.get(door, [])
	var now := []
	for hit: Dictionary in get_world_3d().direct_space_state.intersect_shape(query, 16):
		if hit.collider is CharacterBody3D:
			barred = true
		var thing := hit.collider as RigidBody3D
		if thing == null:
			continue
		if thing.freeze or thing.mass > HEAVY:
			barred = true
			continue
		var ahead := door.global_basis.z * way
		if thing in before and thing.linear_velocity.dot(ahead) < STUCK:
			barred = true
		now.append(thing)
		Props.wake(thing)
		thing.apply_central_impulse(ahead * maxf(0.0, SHOVE - thing.linear_velocity.dot(ahead)) * thing.mass)
	_pushed[door] = now
	return barred


func _add_handles(door: BreakablePanel) -> void:
	var pair: Array[Node3D] = []
	for front: bool in [true, false]:
		var handle := Furniture.make("door_handle")
		handle.position = _handle_spot(door) + Vector3(0, 0, 0.0 if front else -door.thickness)
		handle.rotation.y = 0.0 if front else PI
		door.add_child(handle)
		pair.append(handle)
	_handles[door] = pair
	_light_frame(door)


func _add_frame(door: BreakablePanel) -> void:
	if _frame == null:
		_frame = Kit.glass_door_frame()
	var frame := MeshInstance3D.new()
	frame.name = "Frame"
	frame.mesh = _frame
	frame.material_override = load("res://art/materials/white_paint.tres")
	frame.gi_mode = GeometryInstance3D.GI_MODE_DISABLED # it moves, so its light comes from where it is
	door.add_child(frame)


func _light_frame(door: BreakablePanel) -> void:
	var frame := door.get_node_or_null("Frame") as MeshInstance3D
	var parts: Array[MeshInstance3D] = []
	if frame:
		parts.append(frame)
	for handle: Node3D in _handles.get(door, []):
		parts.append(handle.get_node("Mesh"))
	for part in parts:
		# Handles are spawned after baking and turn with the door. Sample
		# their own side of the door, including on solid wooden doors.
		var at := part.global_transform * part.get_aabb().get_center()
		var light := BakedLight.around(world, at + part.global_basis.z * 0.15)
		var color: Color = light[0]
		var bright := color.get_luminance()
		if bright < Props.DIMMEST:
			color = color * (Props.DIMMEST / bright) if bright > 0.0 else Color.WHITE * Props.DIMMEST
		part.layers |= MovingLights.LAYER
		part.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		part.set_instance_shader_parameter("around", Vector3(color.r, color.g, color.b))
		part.set_instance_shader_parameter("around_way", light[1])


## Nothing holds the wood together without the glass.
func _drop_frame(door: BreakablePanel) -> void:
	for handle: Node3D in _handles.get(door, []):
		handle.queue_free()
	_handles[door] = []
	var frame := door.get_node_or_null("Frame")
	if frame == null:
		return
	door.remove_child(frame)
	frame.queue_free()
	if debris:
		for i in 36:
			var at := Vector3(randf_range(0, Kit.LEAF.x), randf_range(0, Kit.LEAF.y), 0)
			if i % 3 > 0:
				at.x = Kit.STILE / 2 if i % 3 == 1 else Kit.LEAF.x - Kit.STILE / 2
			debris.throw(door.global_transform * at, door.global_basis.z * randf_range(-1.5, 1.5) + Vector3(randf_range(-0.6, 0.6), randf_range(-0.5, 1), randf_range(-0.6, 0.6)), Kit.WOOD, randf_range(0.07, 0.2))


## Too little of it was left to hold together: the rest falls out of the doorway in a few large parts.
func _fall_apart(door: BreakablePanel, blast: bool) -> void:
	for handle: Node3D in _handles.get(door, []):
		handle.queue_free()
	_handles[door] = []
	if props == null:
		return
	var size := _size(door)
	for part: Array in SLABS:
		var slab := MeshInstance3D.new()
		slab.mesh = BoxMesh.new()
		slab.mesh.size = Vector3(size.x * part[2] - 0.04, size.y * part[3] - 0.04, door.thickness)
		slab.material_override = door.face
		var middle := Vector3(size.x * (part[0] + part[2] / 2), size.y * (part[1] + part[3] / 2), -door.thickness / 2)
		var way := door.global_basis.z * randf_range(-1.0, 1.0) * (4.0 if blast else 1.0) + door.global_basis.x * randf_range(-0.3, 0.3)
		props.toss_in(slab, door.global_transform * Transform3D(Basis(), middle), way, 3.0, "wood")
		slab.free()


func _on_pieces_broken(panel: BreakablePanel, places: PackedVector3Array, blast: bool) -> void:
	if panel.hinge > 0 and panel.panel_material == Kit.GLASS: # the handles are on the frame
		if panel.hole_area() >= _size(panel).x * _size(panel).y - 0.001:
			_drop_frame(panel)
		return
	if panel.hinge > 0 and panel.hole_area() >= _size(panel).x * _size(panel).y - 0.001:
		_fall_apart(panel, blast)
		return
	if handles(panel) == 0:
		return
	var spot := panel.global_transform * _handle_spot(panel)
	for place in places:
		if place.distance_to(spot) < 0.09:
			for handle: Node3D in _handles[panel]:
				handle.queue_free()
			_handles[panel] = []
			return


func _handle_spot(door: BreakablePanel) -> Vector3:
	return Vector3(_size(door).x - HANDLE_FROM_EDGE if door.hinge == 1 else HANDLE_FROM_EDGE, HANDLE_HEIGHT, 0)


func _size(panel: BreakablePanel) -> Vector2:
	return Vector2(panel.columns, panel.rows) * float(Kit.PIECE[panel.panel_material])


func _ray(from: Vector3, to: Vector3) -> PhysicsRayQueryParameters3D:
	var ray := PhysicsRayQueryParameters3D.create(from, to)
	var people: Array[RID] = []
	for player: CollisionObject3D in get_tree().get_nodes_in_group(&"players"):
		people.append(player.get_rid())
	ray.exclude = people
	return ray

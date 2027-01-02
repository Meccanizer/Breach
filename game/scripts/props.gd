class_name Props
extends Node3D
## Everything that stands around: it is pushed, shot to pieces, thrown about by blasts, opened and used.
## Works for every body in the group "prop" that Furniture made. See docs/props.md.

const BlastEffects := preload("res://scripts/blast_effects.gd")

signal part_broken(thing: Node3D, part: String, at: Vector3)
signal fell_apart(thing: Node3D, at: Vector3)
signal used(thing: Node3D, part: String, on: bool)
signal bumped(thing: Node3D, at: Vector3, speed: float)

const GROUP := &"prop"
const SMALL := 1 << 6 ## the physics layer of things too small to stop a person
const SMALL_SIZE := 0.32 ## meters; nothing on it is longer
## The share of its damage a bullet keeps when it goes through, and what a square meter of it withstands.
const KEEPS := {"wood": 0.58, "metal": 0.16, "glass": 0.87, "china": 0.52, "cloth": 0.85, "plastic": 0.72, "paper": 0.85, "plant": 0.9, "flesh": 0.6}
const TOUGH := {"wood": 46.0, "metal": 240.0, "glass": 5.0, "china": 17.0, "cloth": 55.0, "plastic": 34.0, "paper": 18.0, "plant": 22.0, "flesh": 60.0}
const LOOKS := {"wood": Kit.WOOD, "metal": Kit.CONCRETE, "glass": Kit.GLASS, "china": Kit.DRYWALL, "cloth": Kit.DRYWALL, "plastic": Kit.DRYWALL, "paper": Kit.DRYWALL, "plant": Kit.WOOD, "flesh": Gore.FLESH}
const DUSTY := {"wood": 0.42, "metal": 0.18, "plastic": 0.25, "plant": 0.25} ## how much dust it gives off, next to a wall. The others: DUSTY_ELSE
const DUSTY_ELSE := 0.32
const BRITTLE: Array[String] = ["glass", "china"]
const BULLET_PUSH := 0.3 ## newton seconds per point of damage
const MELEE_TIP := 6.0 ## rad/s reached by a swing, scaled to the furniture's inertia
const MOST_KICK := 4.5 ## m/s one bullet can give to something light
const BLAST_REACH := 5.0
const BLAST_DAMAGE := 170.0
const BLAST_SPEED := 8.0 ## m/s given to things right beside it
const MOST_PIECES := 110 ## lying around; the oldest go first
const PIECE_STAYS := 40.0 ## seconds
const SHOVE := 420.0 ## newtons a person can push with
const REACH := 2.7 ## meters from the eye, for everything a hand can do
const ASIDE := 0.32 ## a drawer or door whose edge is this far beside where one looks is still meant
const SAME_FURNITURE := 1.6 ## and this far, when one looks at the very furniture it belongs to
const OPEN_TIME := 0.42 ## seconds for drawers, appliances and other moving parts
const CUPBOARD_TIME := 0.14
## Includes cupboards built into counters and benches in the house maps.
const CUPBOARDS: Array[String] = ["kitchen_cabinet", "wall_cabinet", "sink_unit", "wall_unit", "wardrobe", "nightstand",
	"bar_counter", "reception_desk", "plant_bench", "workbench", "tool_bench", "radio_table", "tv_and_console", "wine_rack"]
const DIMMEST := 0.17 ## how dark the light on things may get, so one can still see what lies in an open drawer
const PAST_GLASS := 0.6 ## of its speed is left after breaking a pane
const FALL_HURTS := 5.0 ## m/s: faster than this a brittle thing breaks when it hits something


class State:
	var thing: RigidBody3D
	var kind := ""
	var parts := {} ## by name: what furniture.json says
	var health := {}
	var shapes := {} ## by part
	var meshes := {} ## by part, for those drawn on their own
	var turned := {} ## by moving part: how far it is open, 0 to 1
	var goal := {}
	var rest := {} ## by moving part: where its nodes are when shut
	var start: Transform3D
	var moved := false ## and so out of its baked light
	var split := false ## every part is drawn on its own
	var is_piece := false
	var speed := Vector3.ZERO
	var age := 0.0
	var number := 0 ## the same on every computer, in a round with others: see SharedThings
	var is_felt := true ## by bullets


@export var world: GameWorld
@export var particles: Particles
@export var debris: Debris

var shared: SharedThings ## only in a round with others

var _states := {} ## by thing
var _dusty := -1 ## the last physics frame that raised any
var _boxes := {} ## by the core's number: [State, part]
var _awake := {} ## by thing
var _moving: Array[State] = [] ## with a door or drawer on its way
var _pieces: Array[State] = []
var _tick := 0
var _shadows: GroundShadows
var _requested: Array[String] = []


func _ready() -> void:
	top_level = true
	_shadows = GroundShadows.new()
	add_child(_shadows)
	world.box_hit.connect(_on_box_hit)
	world.box_melee.connect(_on_box_melee)
	world.exploded.connect(_on_exploded)
	await get_tree().physics_frame
	var kinds := {}
	for thing: Node3D in get_tree().get_nodes_in_group(GROUP):
		if world.is_ancestor_of(thing) and not _states.has(thing):
			adopt(thing)
			kinds[thing.get_meta("kind")] = true
	for kind: String in kinds: # so nothing has to be read from disk when it breaks
		if Furniture.parts(kind).size() == 1:
			continue
		for part: String in Furniture.parts(kind):
			var path := Furniture.part_path(kind, part)
			if path != "" and ResourceLoader.load_threaded_request(path) == OK:
				_requested.append(path)


## Each threaded request holds a loader token even after a synchronous
## load of the same mesh. Release the round's prefetches on teardown.
func _exit_tree() -> void:
	for path in _requested:
		ResourceLoader.load_threaded_get(path)
	_requested.clear()


## Takes care of this thing from now on. Things that come into the world later have no baked light.
func adopt(thing: RigidBody3D) -> void:
	var state := State.new()
	state.thing = thing
	state.kind = thing.get_meta("kind", "")
	state.parts = Furniture.parts(state.kind).duplicate()
	for shape: Node in thing.get_children():
		if shape is MeshInstance3D and state.parts.has(String(shape.name)):
			state.meshes[String(shape.name)] = shape
	for part: String in state.parts:
		var node := thing.get_node_or_null(NodePath(state.parts[part].get("node", ""))) as MeshInstance3D if state.parts[part].has("node") else null
		if node:
			state.meshes[part] = node
	_watch(state)
	if thing.freeze:
		# A fixed cabinet may have unbaked drawers or doors. Keep the
		# cabinet's baked mesh on the world layer.
		for mesh: MeshInstance3D in thing.find_children("*", "MeshInstance3D", true, false):
			if mesh.gi_mode == GeometryInstance3D.GI_MODE_DISABLED:
				_live_mesh(mesh)
		_light(state)
	else:
		_leave_baked_light(state)
	if shared:
		shared.came(state)


func owns(box: int) -> bool:
	return _boxes.has(box)


func pieces() -> int:
	return _pieces.size()


func state_of(thing: Node3D) -> State:
	return _states.get(thing)


## Can be moved: nothing holds it to a wall or the floor. (On a guest's computer everything is frozen.)
func is_loose(thing: Node3D) -> bool:
	var state: State = _states.get(thing)
	return state != null and (shared.is_loose(state) if shared else not state.thing.freeze or state.thing.has_meta("hauled"))


## Whether this computer says what happens to it: always, except on a guest's in a round.
func _decides(state: State) -> bool:
	return shared == null or shared.leads or state.number == 0


func _is_ours(body: RigidBody3D) -> bool:
	var state: State = _states.get(body)
	return state == null or _decides(state)


func _watch(state: State) -> void:
	var thing := state.thing
	state.start = thing.global_transform
	_states[thing] = state
	for shape: Node in thing.get_children():
		if not shape is CollisionShape3D:
			continue
		var part: String = shape.get_meta("part", "body")
		if not state.shapes.has(part):
			state.shapes[part] = []
		state.shapes[part].append(shape)
		if state.is_felt:
			_feel(state, shape)
	for part: String in state.parts:
		state.health[part] = _toughness(state, part)
		if state.parts[part].has("moves"):
			state.turned[part] = 0.0
			state.goal[part] = 0.0
			state.rest[part] = {}
			for node: Node3D in _nodes(state, part):
				state.rest[part][node] = node.transform
	thing.sleeping_state_changed.connect(func() -> void: _note_awake(state))
	thing.tree_exiting.connect(func() -> void: _forget(state))
	_note_awake(state)


## Lets bullets meet this shape.
func _feel(state: State, shape: CollisionShape3D) -> void:
	var part: String = shape.get_meta("part", "body")
	if not shape.has_meta("box"):
		shape.set_meta("box", world.add_solid(shape.global_transform, Furniture.shape_size(shape), KEEPS[_stuff(state, part)]))
	_boxes[shape.get_meta("box")] = [state, part]


func _note_awake(state: State) -> void:
	if state.thing.sleeping or state.thing.freeze:
		if _awake.erase(state.thing):
			_follow(state)
			if shared:
				shared.rests(state)
	else:
		_awake[state.thing] = state


func _stuff(state: State, part: String) -> String:
	return state.parts.get(part, {}).get("stuff", Furniture.facts(state.kind).get("stuff", "wood"))


func _toughness(state: State, part: String) -> float:
	if state.parts[part].has("tough"):
		return state.parts[part].tough
	var area := 0.0
	for shape: CollisionShape3D in state.shapes.get(part, []):
		var s := Furniture.shape_size(shape)
		area += maxf(s.x * s.y, maxf(s.y * s.z, s.x * s.z))
	var stuff := _stuff(state, part)
	return TOUGH[stuff] * (0.35 + sqrt(area))


func _nodes(state: State, part: String) -> Array:
	var found: Array = state.shapes.get(part, []).duplicate()
	if state.meshes.has(part):
		found.append(state.meshes[part])
	return found


# --- hits ---

## A hand strike tips loose furniture even when it hits near its center of mass.
## Bullets keep their ordinary point impulse; anchored furniture and guests stay put.
func _on_box_melee(_at: Vector3, box: int, way: Vector3) -> void:
	if not _boxes.has(box):
		return
	var state: State = _boxes[box][0]
	var thing := state.thing
	if thing.freeze or state.is_piece or not _decides(state):
		return
	var forward := Vector3(way.x, 0, way.z).normalized()
	if forward.is_zero_approx():
		return
	var axis := Vector3.UP.cross(forward)
	# Use the physics body's actual inertia, including its assembled collision shapes.
	var inverse_inertia := thing.get_inverse_inertia_tensor()
	if is_zero_approx(inverse_inertia.determinant()):
		return
	wake(thing)
	var speed := maxf(0.0, MELEE_TIP - thing.angular_velocity.dot(axis))
	thing.apply_torque_impulse(inverse_inertia.inverse() * (axis * speed))


func _on_box_hit(at: Vector3, normal: Vector3, box: int, amount: float, way: Vector3) -> void:
	if not _boxes.has(box):
		return
	var state: State = _boxes[box][0]
	var part: String = _boxes[box][1]
	_chip(at, normal, _stuff(state, part), 5)
	_push(state, way * minf(amount * BULLET_PUSH, state.thing.mass * MOST_KICK), at)
	damage(state.thing, part, amount, at, way)


func _on_exploded(_panel: BreakablePanel, at: Vector3, normal: Vector3, heavy: bool) -> void:
	var strength := 1.0 if heavy else 0.65
	for thing: RigidBody3D in _states.keys():
		if thing.global_position.distance_to(at) > BLAST_REACH + 1.5 or not _states.has(thing):
			continue
		var state: State = _states[thing]
		var middle := _middle(state)
		var near := (1.0 - middle.distance_to(at) / BLAST_REACH) * strength
		if near > 0 and BlastEffects.exposed(world, at, normal, middle):
			var speed := (middle - at).normalized() * near + Vector3.UP * near * 0.45
			_push(state, speed * BLAST_SPEED * minf(thing.mass, 40.0), middle + Vector3(randf(), randf(), randf()) * 0.15)
			# A near blast can break joints even when no single panel has taken
			# enough damage to detach. Heavy metal assemblies and fixed anchors
			# still take individual part damage below.
			if _decides(state) and state.parts.size() > 1 and state.kind not in Furniture.STURDY:
				var joint_strength: float = TOUGH[Furniture.facts(state.kind).get("stuff", "wood")]
				if BLAST_DAMAGE * near * near >= joint_strength * (0.75 + minf(thing.mass / 90.0, 1.0)):
					_break(state, "", middle, speed.normalized())
					continue
		for part: String in state.parts.keys():
			if not _states.has(thing) or not state.parts.has(part):
				continue
			var from := _middle(state, part)
			var hurt := (1.0 - from.distance_to(at) / BLAST_REACH) * strength
			if hurt > 0 and BlastEffects.exposed(world, at, normal, from):
				damage(thing, part, BLAST_DAMAGE * hurt * hurt, from, (from - at).normalized())


func _push(state: State, impulse: Vector3, at: Vector3) -> void:
	if state.thing.freeze:
		return
	wake(state.thing)
	state.thing.apply_impulse(impulse, at - state.thing.global_position)


## Setting `sleeping` would do it too, but then the thing doesn't say so, and nobody here would look after it.
static func wake(thing: RigidBody3D) -> void:
	PhysicsServer3D.body_set_state(thing.get_rid(), PhysicsServer3D.BODY_STATE_SLEEPING, false)


## What lay on it or leaned against it notices that it is going or changing: a sleeping body would stay in the air.
static func wake_around(what: RigidBody3D) -> void:
	if not what.is_inside_tree():
		return
	var box := Carry.box_of(what)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = BoxShape3D.new()
	query.shape.size = box.size + Vector3.ONE * 0.12
	query.transform = what.global_transform * Transform3D(Basis(), box.get_center())
	query.collision_mask = 1 | SMALL
	query.exclude = [what.get_rid()]
	for hit: Dictionary in what.get_world_3d().direct_space_state.intersect_shape(query, 32):
		if hit.collider is RigidBody3D and not hit.collider.freeze:
			wake(hit.collider)


## Hurts one part. When it has had enough it breaks off, and with it whatever it carried.
func damage(thing: Node3D, part: String, amount: float, at: Vector3, way: Vector3) -> void:
	var state: State = _states.get(thing)
	if state == null or not state.health.has(part) or not _decides(state):
		return
	state.health[part] -= amount
	if state.health[part] > 0:
		return
	if state.kind in Furniture.STURDY and not state.parts[part].get("loose", false):
		state.health[part] = INF
		if state.kind in Furniture.ON_WALL: # its hooks give way, that's all
			_let_loose(state)
		return
	_break(state, part, at, way)


func _break(state: State, part: String, at: Vector3, way: Vector3) -> void:
	if shared:
		shared.begin_break(state, part, at, way)
	if part.is_empty():
		_fall_apart(state, at, way)
	else:
		_take_apart(state, part, at, way)
	if shared:
		shared.end_break()


## Goes the same way on every computer, piece by piece.
func _take_apart(state: State, part: String, at: Vector3, way: Vector3) -> void:
	var stuff := _stuff(state, part)
	var shards: Array = Furniture.facts(state.kind).get("shatters", [])
	if state.parts.size() == 1:
		if stuff == "metal": # dented, but there is nothing left to take off
			state.health[part] = INF
			_let_loose(state)
			return
		_splinter(state, part, way)
		_remove(state)
		fell_apart.emit(state.thing, at)
		return
	if _is_root(state, part) or part in shards and shards.size() == state.parts.size():
		_fall_apart(state, at, way)
		return
	for name: String in (shards if part in shards else [part]):
		if state.parts.has(name):
			_come_off(state, name, at, way)
	# what it carried has nothing to stand on now
	var more := true
	while more:
		more = false
		for other: String in state.parts.keys():
			var on: Array = state.parts[other].get("on", [])
			if not on.is_empty() and not on.any(func(name: String) -> bool: return state.parts.has(name)):
				_come_off(state, other, _middle(state, other), Vector3.ZERO)
				more = true
	if state.parts.is_empty():
		_remove(state)
		return
	if is_loose(state.thing):
		_part_ways(state)
		wake(state.thing)


func _is_root(state: State, part: String) -> bool:
	return state.parts[part].get("on", []).is_empty() and \
			state.parts.values().filter(func(one: Dictionary) -> bool: return one.get("on", []).is_empty()).size() == 1


## Table legs without a top have nothing to do with each other any more: what holds together best stays one thing.
func _part_ways(state: State) -> void:
	var groups: Array[Array] = []
	for part: String in state.parts:
		var mine: Array = [part]
		for group: Array in groups.duplicate():
			if group.any(func(other: String) -> bool: return mine.any(func(one: String) -> bool:
					return other in state.parts[one].get("on", []) or one in state.parts[other].get("on", []))):
				mine.append_array(group)
				groups.erase(group)
		groups.append(mine)
	groups.sort_custom(func(a: Array, b: Array) -> bool: return a.size() > b.size())
	for group: Array in groups.slice(1):
		for part: String in group:
			_make_piece(state, part, Vector3.ZERO)
			_strip(state, part)


## What was screwed on or hung up comes down.
func _let_loose(state: State) -> void:
	release(state.thing)


## False when the host will say so: this computer only follows.
func release(thing: RigidBody3D) -> bool:
	if thing.has_meta("hauled"): # it is free already, and in somebody's hands
		return true
	if shared and _states.has(thing) and not shared.loosens(_states[thing]):
		return false
	thing.freeze = false
	thing.sleeping = false
	if _states.has(thing):
		_note_awake(_states[thing])
	return true


func _come_off(state: State, part: String, at: Vector3, way: Vector3) -> void:
	_split(state)
	part_broken.emit(state.thing, part, at)
	if _stuff(state, part) in BRITTLE and not part in Furniture.facts(state.kind).get("shatters", []):
		_splinter(state, part, way)
	else:
		_chip(at, -way if way else Vector3.UP, _stuff(state, part), 8)
		_make_piece(state, part, way)
	_strip(state, part)


func _fall_apart(state: State, at: Vector3, way: Vector3) -> void:
	_split(state)
	for part: String in state.parts.keys():
		_make_piece(state, part, way * 0.4 + (_middle(state, part) - _middle(state)).normalized() * 0.6)
	_chip(at, -way if way else Vector3.UP, _stuff(state, state.parts.keys()[0]), 12)
	fell_apart.emit(state.thing, at)
	_remove(state)


## From now on every part is drawn on its own.
func _split(state: State) -> void:
	if state.split:
		return
	state.split = true
	var shards: Array = Furniture.facts(state.kind).get("shatters", [])
	if shards: # solid as one until now
		for shape: CollisionShape3D in state.shapes.get(shards[0], []):
			_forget_box(shape)
			shape.queue_free()
			state.thing.remove_child(shape)
		for part: String in shards:
			state.shapes[part] = []
			for box: Array in state.parts[part].get("solid", []):
				var shape := Furniture.add_shape(state.thing, box, part)
				state.shapes[part].append(shape)
				_feel(state, shape)
	var whole: MeshInstance3D = state.thing.get_node_or_null("Mesh")
	for part: String in state.parts:
		if state.meshes.has(part):
			continue
		var mesh := Furniture.part_mesh(state.kind, part)
		if whole == null:
			continue
		var node := MeshInstance3D.new()
		node.name = part
		if mesh == null: # not cut up yet: a plain block will do
			if not state.shapes.has(part):
				node.free()
				continue
			mesh = BoxMesh.new()
			mesh.size = Furniture.shape_size(state.shapes[part][0])
			node.transform = state.shapes[part][0].transform
		node.mesh = mesh
		node.material_override = whole.material_override
		state.thing.add_child(node)
		state.meshes[part] = node
	if whole:
		whole.queue_free()
		state.thing.remove_child(whole)
	_leave_baked_light(state)


func _make_piece(state: State, part: String, way: Vector3) -> void:
	if not state.meshes.has(part):
		_splinter(state, part, way)
		return
	var old: MeshInstance3D = state.meshes[part]
	var body := RigidBody3D.new()
	body.name = "Piece"
	body.set_meta("kind", state.kind)
	var middle := _middle(state, part)
	add_child(body)
	body.global_transform = Transform3D(state.thing.global_basis, middle)
	var node := MeshInstance3D.new()
	node.name = part
	node.mesh = old.mesh
	node.material_override = old.material_override
	body.add_child(node)
	node.global_transform = old.global_transform
	var volume := 0.0
	var size := Vector3.ZERO
	var shapes: Array = state.shapes.get(part, [])
	for shape: CollisionShape3D in shapes:
		var copy := CollisionShape3D.new()
		copy.shape = shape.shape
		copy.set_meta("part", part)
		body.add_child(copy)
		copy.global_transform = shape.global_transform
		volume += _volume_of(shape)
		size = size.max(Furniture.shape_size(shape))
	if shapes.is_empty(): # too thin for a box of its own, but it has to land somewhere
		var copy := CollisionShape3D.new()
		copy.shape = BoxShape3D.new()
		copy.shape.size = (old.mesh.get_aabb().size).max(Vector3.ONE * 0.02)
		copy.set_meta("part", part)
		body.add_child(copy)
		copy.global_transform = Transform3D(old.global_basis, middle)
		volume = _volume_of(copy)
		size = copy.shape.size
	body.mass = clampf(state.thing.mass * volume / maxf(_volume(state), 1e-6), 0.05, state.thing.mass)
	_set_layers(body, maxf(size.x, maxf(size.y, size.z)))
	var piece := State.new()
	piece.thing = body
	piece.kind = state.kind
	piece.parts = {part: {"stuff": _stuff(state, part)}}
	piece.meshes = {part: node}
	piece.split = true
	piece.is_piece = true
	_watch(piece)
	_leave_baked_light(piece)
	_pieces.append(piece)
	body.linear_velocity = state.thing.linear_velocity + way * randf_range(0.8, 2.0)
	body.angular_velocity = state.thing.angular_velocity + Vector3(randf_range(-3, 3), randf_range(-3, 3), randf_range(-3, 3)) * clampf(way.length(), 0.2, 1.0)
	if shared:
		shared.number_piece(piece)
	if _pieces.size() > MOST_PIECES and _decides(_pieces[0]):
		_remove(_pieces[0])


## A copy of this mesh as a loose thing, such as a magazine that was let go. In a round with others only this computer
## has it, so it stops no bullets. along: more meshes that belong to it and have the same origin.
func toss_in(source: MeshInstance3D, at: Transform3D, speed: Vector3, mass: float, stuff: String, along: Array = []) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.name = "Piece"
	body.set_meta("kind", "")
	body.mass = mass
	var box := source.mesh.get_aabb()
	var node := MeshInstance3D.new()
	node.name = "body"
	node.mesh = source.mesh
	node.material_override = source.material_override
	for i in source.get_surface_override_material_count():
		node.set_surface_override_material(i, source.get_surface_override_material(i))
	node.layers = source.layers
	node.position = -box.get_center()
	body.add_child(node)
	for other: MeshInstance3D in along:
		var more := MeshInstance3D.new()
		more.mesh = other.mesh
		more.material_override = other.material_override
		more.layers = other.layers
		node.add_child(more)
	Furniture.add_shape(body, [0, 0, 0, box.size.x, box.size.y, box.size.z], "body")
	_set_layers(body, 0.0) # however large: people kick it aside, it never pushes or lifts them
	add_child(body)
	body.global_transform = at.orthonormalized() * Transform3D(Basis(), box.get_center())
	body.linear_velocity = speed
	body.angular_velocity = Vector3(randf_range(-4, 4), randf_range(-2, 2), randf_range(-4, 4))
	var piece := State.new()
	piece.thing = body
	piece.parts = {"body": {"stuff": stuff}}
	piece.meshes = {"body": node}
	piece.is_felt = shared == null
	piece.split = true
	piece.is_piece = true
	_watch(piece)
	_leave_baked_light(piece)
	_pieces.append(piece)
	return body


static func _set_layers(body: RigidBody3D, longest: float) -> void:
	var small := longest < SMALL_SIZE
	body.collision_layer = SMALL if small else 1
	body.collision_mask = 1 | (SMALL if small else 0)
	body.continuous_cd = small


static func _volume_of(shape: CollisionShape3D) -> float:
	var size := Furniture.shape_size(shape)
	return size.x * size.y * size.z


func _volume(state: State) -> float:
	var sum := 0.0
	for shapes: Array in state.shapes.values():
		for shape: CollisionShape3D in shapes:
			sum += _volume_of(shape)
	return sum


## Takes a part off its thing.
func _strip(state: State, part: String) -> void:
	wake_around(state.thing)
	for shape: CollisionShape3D in state.shapes.get(part, []):
		_forget_box(shape)
		shape.queue_free()
		state.thing.remove_child(shape)
	if state.meshes.has(part):
		state.meshes[part].queue_free()
		state.meshes.erase(part)
	if _stuff(state, part) == "glass":
		Furniture.bare_bulb(state.thing)
	for list: Dictionary in [state.shapes, state.parts, state.health, state.turned, state.goal, state.rest]:
		list.erase(part)


func _forget_box(shape: CollisionShape3D) -> void:
	if shape.has_meta("box"):
		if is_instance_valid(world): # it goes first when the whole room is taken down
			world.remove_box(shape.get_meta("box"))
		_boxes.erase(shape.get_meta("box"))


func _remove(state: State) -> void:
	wake_around(state.thing)
	state.thing.queue_free()
	_forget(state)


## Also when somebody else frees the thing.
func _forget(state: State) -> void:
	if not _states.has(state.thing):
		return
	for shapes: Array in state.shapes.values():
		for shape: CollisionShape3D in shapes:
			_forget_box(shape)
	_states.erase(state.thing)
	_awake.erase(state.thing)
	_pieces.erase(state)
	_moving.erase(state)
	_shadows.drop(state.thing)
	if shared:
		shared.gone(state)


# --- how it looks ---

func _chip(at: Vector3, normal: Vector3, stuff: String, amount: int) -> void:
	_raise_dust(at, normal, stuff, maxi(0, amount - 5) * 0.003)
	if debris and stuff != "metal":
		debris.burst(at, normal, LOOKS[stuff], amount, 2.2, 0.02)
	if particles:
		particles.hit(at, normal, LOOKS[stuff])


## It hangs in the air like smoke, and hides what is behind it when much is shot at.
func _raise_dust(at: Vector3, normal: Vector3, stuff: String, gone: float) -> void:
	var tick := Engine.get_physics_frames()
	if stuff == "flesh" or gone == 0.0 and tick == _dusty: # one cloud for all a shot goes through at once
		return
	_dusty = tick
	world.raise_dust(at, normal, LOOKS[stuff], gone, DUSTY.get(stuff, DUSTY_ELSE))


## Nothing is left of this part but chips and shards.
func _splinter(state: State, part: String, way: Vector3) -> void:
	var stuff := _stuff(state, part)
	for shape: CollisionShape3D in state.shapes.get(part, []):
		var size := Furniture.shape_size(shape)
		var amount := clampi(int(12 * (size.x * size.y + size.y * size.z + size.x * size.z) / 0.3), 5, 26)
		for i in amount:
			var spot := shape.global_transform * (Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * size)
			if debris:
				debris.throw(spot, way * randf_range(0.5, 2.5) + Vector3(randf_range(-1, 1), randf_range(0, 1.4), randf_range(-1, 1)), LOOKS[stuff], randf_range(0.03, 0.10))
		_raise_dust(shape.global_position, -way if way else Vector3.UP, stuff, clampf(size.length() * 0.02, 0.005, 0.04))
		if particles:
			particles.hit(shape.global_position, -way if way else Vector3.UP, LOOKS[stuff], size.length() * 0.1)


func _middle(state: State, part := "") -> Vector3:
	var sum := Vector3.ZERO
	var count := 0
	for name: String in ([part] if part else state.shapes.keys()):
		for shape: CollisionShape3D in state.shapes.get(name, []):
			sum += shape.global_position
			count += 1
	if count > 0:
		return sum / count
	if state.meshes.has(part):
		var mesh: MeshInstance3D = state.meshes[part]
		return mesh.global_transform * mesh.get_aabb().get_center()
	return state.thing.global_position


## Things that may move are not in the bake: they get the light of wherever they are.
func _leave_baked_light(state: State) -> void:
	state.moved = true
	for mesh: Node in state.thing.find_children("*", "MeshInstance3D", true, false):
		_live_mesh(mesh)
	_light(state)


static func _live_mesh(mesh: MeshInstance3D) -> void:
	mesh.layers |= MovingLights.LAYER
	mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mesh.set_instance_shader_parameter("baked_slice", -1.0)


func _light(state: State) -> void:
	var light := light_around(_middle(state) + Vector3.UP * 0.15)
	var bright := (light[0] as Color).get_luminance()
	if bright < DIMMEST:
		light[0] = light[0] * (DIMMEST / bright) if bright > 0.0 else Color.WHITE * DIMMEST
	_shadows.place(state.thing, _bounds(state))
	for mesh: Node in state.thing.find_children("*", "MeshInstance3D", true, false):
		mesh.set_instance_shader_parameter("around", Vector3(light[0].r, light[0].g, light[0].b))
		mesh.set_instance_shader_parameter("around_way", light[1])


func light_around(at: Vector3) -> Array:
	return BakedLight.around(world, at)


## The space it takes up, in the world.
func _bounds(state: State) -> AABB:
	var all := AABB()
	for shapes: Array in state.shapes.values():
		for shape: CollisionShape3D in shapes:
			var size := Furniture.shape_size(shape)
			var one := shape.global_transform * AABB(-size / 2, size)
			all = one if all.size == Vector3.ZERO else all.merge(one)
	return all


# --- movement ---

func _physics_process(delta: float) -> void:
	_tick += 1
	for player: CharacterBody3D in get_tree().get_nodes_in_group(&"players"):
		if player.get_world_3d() == get_world_3d(): # tests have several
			_shove(player, delta)
	for thing: RigidBody3D in _awake.keys():
		var state: State = _awake.get(thing)
		if state:
			_watch_flight(state)
	for state: State in _moving.duplicate():
		_open_further(state, delta)
	for state: State in _pieces.duplicate():
		state.age += delta
		if state.age > PIECE_STAYS and state.thing.sleeping and _decides(state):
			_remove(state)
			break


func _watch_flight(state: State) -> void:
	var thing := state.thing
	if thing.global_position.y < -40 and _decides(state):
		_remove(state)
		return
	show_moved(state)
	var before := state.speed
	state.speed = thing.linear_velocity
	var jolt := (state.speed - before).length()
	if jolt < 1.0 or before.length() < 1.0:
		return
	bumped.emit(thing, thing.global_position, jolt)
	if not _decides(state):
		return
	_strike(state, before, jolt)
	if jolt > FALL_HURTS and not state.is_piece:
		for part: String in state.parts.keys():
			if state.parts.has(part) and _stuff(state, part) in BRITTLE:
				damage(thing, part, (jolt - FALL_HURTS) * 12 + 10, _middle(state, part), before.normalized())
				if not _states.has(thing):
					return


## Bullets, light and shadow learn where it is now.
func show_moved(state: State) -> void:
	var thing := state.thing
	_follow(state)
	if not state.moved and (thing.global_position.distance_squared_to(state.start.origin) > 0.0004 or thing.global_basis.y.dot(state.start.basis.y) < 0.9995):
		_leave_baked_light(state)
	elif state.moved and (_tick + thing.get_instance_id()) % 5 == 0:
		_light(state)
	else:
		_shadows.place(thing, _bounds(state))


## What flies into a window or a thin wall may go through it.
func _strike(state: State, speed: Vector3, jolt: float) -> void:
	var from := _middle(state)
	var way := speed.normalized()
	var ray := PhysicsRayQueryParameters3D.create(from, from + way * (_bounds(state).size.length() / 2 + 0.25))
	ray.exclude = [state.thing.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if hit and hit.collider is BreakablePanel and world.strike(hit.collider, hit.position, way, 0.5 * state.thing.mass * jolt * jolt):
		if hit.collider.panel_material == Kit.GLASS:
			PhysicsServer3D.body_add_collision_exception(state.thing.get_rid(), hit.rid) # it is still in the way for one more step
			state.thing.linear_velocity = speed * PAST_GLASS
			state.speed = state.thing.linear_velocity


## Bullets feel the boxes where they are now.
func _follow(state: State) -> void:
	if not state.is_felt:
		return
	for shapes: Array in state.shapes.values():
		for shape: CollisionShape3D in shapes:
			world.move_solid(shape.get_meta("box"), shape.global_transform)


## People walk into things and move them, as far as their weight allows, and kick the small ones aside.
func _shove(player: CharacterBody3D, delta: float) -> void:
	var walking := Vector3(player.velocity.x, 0, player.velocity.z)
	var wants: Vector3 = walking
	if player is Player and (player as Player).move_input != Vector2.ZERO:
		var input: Vector2 = player.move_input.limit_length()
		wants = player.global_basis * Vector3(input.x, 0, -input.y) * 2.2
	for i in player.get_slide_collision_count():
		var hit := player.get_slide_collision(i)
		var body := hit.get_collider() as RigidBody3D
		if body == null or hit.get_normal().y > 0.7:
			continue
		var way := Vector3(-hit.get_normal().x, 0, -hit.get_normal().z).normalized()
		var state: State = _states.get(body)
		if state and not _decides(state):
			shared.want_lean(state, wants, way, hit.get_position())
		elif not body.freeze:
			lean(body, wants, way, hit.get_position(), delta)
	kick(player.global_position, walking)


## Somebody who wants to go this fast is held up by it there. way: from them to the thing, level.
func lean(body: RigidBody3D, wants: Vector3, way: Vector3, at: Vector3, delta: float) -> void:
	var missing := wants.dot(way) - body.linear_velocity.dot(way)
	if missing > 0:
		wake(body)
		body.apply_impulse(way * minf(missing * body.mass, SHOVE * delta), Vector3(at.x, body.global_position.y + 0.3, at.z) - body.global_position)


## Small things fly aside where somebody walks. at: between the feet.
func kick(at: Vector3, walking: Vector3) -> void:
	if walking.length() < 0.5:
		return
	var feet := PhysicsShapeQueryParameters3D.new()
	feet.shape = SphereShape3D.new()
	feet.shape.radius = 0.34
	feet.collision_mask = SMALL
	feet.transform = Transform3D(Basis(), at + Vector3.UP * 0.2 + walking.normalized() * 0.1)
	for hit: Dictionary in get_world_3d().direct_space_state.intersect_shape(feet, 8):
		var body := hit.collider as RigidBody3D
		if body == null or body.freeze or not _is_ours(body):
			continue
		var aside := body.global_position - at
		aside.y = 0
		var goal := (walking + aside.normalized() * 1.2) * clampf(2.0 / body.mass, 0.3, 1.0)
		if body.linear_velocity.dot(walking.normalized()) < goal.length() * 0.7:
			wake(body)
			body.apply_impulse((goal - Vector3(body.linear_velocity.x, 0, body.linear_velocity.z)) * body.mass * 0.6 + Vector3.UP * body.mass * 0.3, Vector3.UP * 0.05)


# --- use ---

## What the key would work on: {thing, part, node, spot, text}, or nothing. spot is seen from node.
## Whoever looks anywhere at a piece of furniture means the nearest door or drawer of it; direct: they look right at that one.
## aside: they look past it.
func in_reach(eye: Vector3, ahead: Vector3) -> Dictionary:
	var ray := PhysicsRayQueryParameters3D.create(eye, eye + ahead * REACH, 1 | SMALL)
	for player: CollisionObject3D in get_tree().get_nodes_in_group(&"players"):
		ray.exclude += [player.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	var state: State = _states.get(hit.collider) if hit else null
	if state == null or state.is_piece:
		return _usable_aside(eye, ahead)
	var best := ""
	var nearest := SAME_FURNITURE
	var owner_id: int = state.thing.shape_find_owner(hit.shape)
	var aimed: String = state.thing.shape_owner_get_owner(owner_id).get_meta("part", "body")
	for part: String in state.parts:
		if not state.parts[part].has("use"):
			continue
		var far := 0.0 if part == aimed else 0.001 + _nearest_on(state, part, hit.position).distance_to(hit.position)
		if far < nearest:
			nearest = far
			best = part
	return _usable(state, best).merged({"direct": best == aimed}) if best else _usable_aside(eye, ahead)


func _looks_through(state: State, eye: Vector3, ahead: Vector3) -> bool:
	var seen := state.thing.global_transform.affine_inverse()
	return Carry.box_of(state.thing).intersects_segment(seen * eye, seen * (eye + ahead * REACH)) != null


## Nothing else is in the way.
func _can_touch(state: State, eye: Vector3, spot: Vector3) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(eye, spot, 1)
	for player: CollisionObject3D in get_tree().get_nodes_in_group(&"players"):
		ray.exclude += [player.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	return hit.is_empty() or hit.collider == state.thing


## The spot of this part that is nearest to a place.
func _nearest_on(state: State, part: String, place: Vector3) -> Vector3:
	var best := _middle(state, part)
	var least := INF
	for shape: CollisionShape3D in state.shapes.get(part, []):
		if not shape.shape is BoxShape3D:
			continue
		var half: Vector3 = shape.shape.size / 2
		var spot := shape.global_transform * (shape.global_transform.affine_inverse() * place).clamp(-half, half)
		if spot.distance_squared_to(place) < least:
			least = spot.distance_squared_to(place)
			best = spot
	return best


## What one just misses. aside: so whatever is hit squarely can come first.
func _usable_aside(eye: Vector3, ahead: Vector3) -> Dictionary:
	var best: State = null
	var best_part := ""
	var nearest := ASIDE
	for state: State in _states.values():
		if state.is_piece or not is_instance_valid(state.thing) or state.thing.global_position.distance_squared_to(eye) > (REACH + 1.5) * (REACH + 1.5):
			continue
		for part: String in state.parts:
			if not state.parts[part].has("use"):
				continue
			var way := _middle(state, part) - eye
			for closer in 2: # from its middle to the edge that is nearest to where one looks
				way = _nearest_on(state, part, eye + ahead * maxf(0.0, way.dot(ahead))) - eye
			var off := way.cross(ahead).length()
			if way.length() > REACH or way.dot(ahead) <= 0.0:
				continue
			if off >= ASIDE and off < SAME_FURNITURE and _looks_through(state, eye, ahead): # between the legs of a table
				off = lerpf(ASIDE * 0.8, ASIDE, off / SAME_FURNITURE)
			if off >= nearest or not _can_touch(state, eye, eye + way * 0.99) and not _can_touch(state, eye, _middle(state, part)):
				continue
			nearest = off
			best = state
			best_part = part
	if best == null:
		return {}
	return _usable(best, best_part).merged({"aside": true})


## The same rule controls the initial reach and the speed of both local and replicated motion.
static func _cupboard_door(state: State, part: String) -> bool:
	return (part.begins_with("door") or part == "flap") and state.kind in CUPBOARDS


func _usable(state: State, best: String) -> Dictionary:
	var words: Array = state.parts[best].use
	var node: Node3D = state.meshes.get(best, state.thing)
	var on: bool = state.goal.get(best, 1.0 if state.thing.get_meta("on_" + best, false) else 0.0) > 0.5
	return {"thing": state.thing, "part": best, "node": node, "spot": node.to_local(_middle(state, best)), "on": on,
		"quick": _cupboard_door(state, best), "text": words[1] if words.size() > 1 and on else words[0]}


## Opens or shuts a door or drawer, turns a tap, flushes. Things with an effect are switched on and off.
func use(thing: Node3D, part: String) -> void:
	var state: State = _states.get(thing)
	if state == null or not state.parts.has(part):
		return
	if not _decides(state):
		shared.want_use(state, part)
		return
	var on: bool = state.goal[part] < 0.5 if state.goal.has(part) else not thing.get_meta("on_" + part, false)
	switch(state, part, on)
	if shared:
		shared.was_used(state, part, on)


func switch(state: State, part: String, on: bool) -> void:
	if state.goal.has(part):
		state.goal[part] = 1.0 if on else 0.0
		if not state in _moving:
			_moving.append(state)
	else:
		state.thing.set_meta("on_" + part, on and state.parts[part].use.size() > 1)
	used.emit(state.thing, part, on)


func _open_further(state: State, delta: float) -> void:
	var busy := false
	for part: String in state.goal:
		if state.turned[part] == state.goal[part]:
			continue
		var duration := CUPBOARD_TIME if _cupboard_door(state, part) else OPEN_TIME
		state.turned[part] = move_toward(state.turned[part], state.goal[part], delta / duration)
		busy = busy or state.turned[part] != state.goal[part]
		var way := moved_by(state.parts[part].moves, smoothstep(0.0, 1.0, state.turned[part]))
		for node: Node3D in state.rest[part]:
			node.transform = way * state.rest[part][node]
	_follow(state)
	if not state.thing.freeze:
		wake(state.thing)
	if not busy:
		_moving.erase(state)


## Where a door or drawer is when it is open this far, seen from its thing.
static func moved_by(moves: Dictionary, share: float) -> Transform3D:
	if moves.has("slide"):
		var by: Array = moves.slide
		return Transform3D(Basis(), Vector3(by[0], by[1], by[2]) * share)
	var at := Vector3(moves.hinge[0], moves.hinge[1], moves.hinge[2])
	var axis := Vector3(moves.axis[0], moves.axis[1], moves.axis[2]).normalized()
	var turn := Basis(axis, deg_to_rad(moves.angle) * share)
	return Transform3D(turn, at - turn * at)

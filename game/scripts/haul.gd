class_name Haul
extends Node3D
## Furniture is carried with both hands: no gun meanwhile, no throwing, no letting go in mid-air. A ghost shows where it
## would go, green where it can stand and red where not, and only there can it be put down. Small things: see Carry.
##
## It can be stacked on other furniture. Broken pieces and other small stuff are not in the way and hold nothing up: they
## are pushed aside, or swept away, when furniture is put where they lie.
##
## Everybody sees it in front of whoever carries it, and bullets still meet it there. Its owner sees a smaller copy low in
## the view instead. In a round with others the host decides who takes what and where it goes, see SharedThings.

signal taken(id: int, thing: RigidBody3D)
signal placed(id: int, thing: RigidBody3D)

const HEAVIEST := 100.0 ## kilograms
const SMALLEST := 0.45 ## meters; what is shorter than that is no furniture
const LOOSE: Array[String] = ["cardboard_box", "suitcase", "bottle_crate", "radio", "jars", "shoes", "bucket"] ## one hand carries and throws these
const BESIDE := 0.25 ## meters beside where one looks it is still meant
const REACH := 3.0 ## meters from the eye to where it is put
const DROP := 3.0 ## meters below that the floor is looked for
const CLEAR := 0.36 ## meters from the middle of the player to the thing
const TURN := PI / 12 ## one step around the upright
const FLAT := 0.7 ## the ground's normal points up at least that much
const LIFT := 0.005 ## it is put this far above the ground and settles
const SLACK := 0.02 ## meters it may touch what is beside it
const SUPPORT := 0.06 ## meters below each corner there has to be something
const CORNERS := 0.85 ## how far out those corners are
const HIGHEST := 0.8 ## meters above the eye its underside may be put
const SNUG := 0.004 ## meters it may reach into what it is let down beside
const RAISED: Array[float] = [0.0, 0.12, 0.25, 0.45, 0.7] ## meters above where one looks, to let it down from
const SPOTS: Array[float] = [-1.0, -0.5, 0.0, 0.5, 1.0] ## where under each box it is felt for a hold, both ways
const CENTRED := 0.35 ## meters from the middle of the furniture below, one still means the middle
const NUDGES: Array[float] = [0.035, 0.07, 0.12] ## meters it shifts by itself to find a hold on furniture
const SLOWEST := 0.55 ## share of the usual speed with the heaviest
const HOLD_AT := 1.05 ## meters above the feet: the middle of what is carried
const LOWEST := 0.22 ## and the lowest its underside gets
const NEAR := 0.5 ## the copy in view is this much nearer and smaller than it looks, so walls don't cut into it
const GOOD := Color(0.15, 1.0, 0.3)
const BAD := Color(1.0, 0.12, 0.08)


class Load:
	var thing: RigidBody3D
	var home: Transform3D ## where it stood
	var layer := 1
	var mask := 1
	var gone: Callable


var world: GameWorld
var props: Props
var player: Player
var game: Match

var thing: RigidBody3D ## what I carry
var at := Transform3D() ## where it would go
var fits := false ## and whether it can
var spot: Node3D ## in the middle of the ghost, for the hint
var turn := Basis() ## how it is turned, seen from the way I face, see _grid

var _loads := {} ## by player
var _view: Node3D ## the copy I see
var _ghost: Node3D
var _paint: ShaderMaterial
var _sway := Vector3.ZERO
var _last_way := Vector3.ZERO
var _small: Array[RID] = [] ## see _clutter
var _small_when := -1
var _vain := {} ## the last search for a hold that found none


func _init() -> void:
	name = "Haul"
	top_level = true
	process_priority = 10 # after the bodies have moved
	_paint = ShaderMaterial.new()
	_paint.shader = load("res://shaders/haul_ghost.gdshader")


func _ready() -> void:
	var box := BoxMesh.new()
	WarmUp.prepare(box, _paint)
	spot = Node3D.new()
	spot.name = "Spot"
	add_child(spot)
	props.part_broken.connect(func(what: Node3D, _part: String, _at: Vector3) -> void:
		if what == thing:
			_copy.call_deferred())


func is_busy() -> bool:
	return thing != null


## Who carries this, or 0.
func carrier_of(what: Node3D) -> int:
	for id: int in _loads:
		if _loads[id].thing == what:
			return id
	return 0


func thing_of(id: int) -> RigidBody3D:
	return _loads[id].thing if _loads.has(id) else null


## Share of the usual walking speed that is left.
func slows() -> float:
	return lerpf(1.0, SLOWEST, clampf(thing.mass / HEAVIEST, 0.0, 1.0)) if thing else 1.0


## Whether both hands take it, and it can only be put down, not thrown.
static func is_furniture(what: Node3D) -> bool:
	if not what is RigidBody3D or not what.has_meta("kind"):
		return false
	var kind: String = what.get_meta("kind")
	if kind in LOOSE or not (Furniture.SIZES.has(kind) or Furniture._dir(kind) == Furniture.HOUSE_DIR):
		return false
	var size := Furniture.size_of(kind)
	return maxf(size.x, maxf(size.y, size.z)) >= SMALLEST


func can_take(what: Node3D) -> bool:
	if not is_furniture(what) or what.is_queued_for_deletion() or what.has_meta("held") or not props.is_loose(what):
		return false
	return not props.state_of(what).is_piece and (what as RigidBody3D).mass <= HEAVIEST


## The furniture one looks at, or null.
func in_reach(eye: Vector3, ahead: Vector3) -> RigidBody3D:
	if thing:
		return null
	var hit := _ray(eye, eye + ahead * Props.REACH, _people())
	if hit and can_take(hit.collider):
		return hit.collider
	# between the legs of a chair one still means the chair
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = SphereShape3D.new()
	query.shape.radius = BESIDE
	query.collision_mask = 1
	query.exclude = _people()
	query.transform.origin = eye
	query.motion = ahead * (eye.distance_to(hit.position) if hit else Props.REACH)
	var space := get_world_3d().direct_space_state
	query.transform.origin += query.motion * space.cast_motion(query)[1]
	query.motion = Vector3.ZERO
	for one: Dictionary in space.intersect_shape(query, 4):
		if can_take(one.collider):
			var middle: Vector3 = one.collider.global_transform * Carry.box_of(one.collider).get_center()
			var seen := _ray(eye, middle, _people())
			if seen and seen.collider != one.collider:
				continue
			return one.collider
	return null


# --- what my player wants ---

func take(what: RigidBody3D) -> void:
	if thing or what == null or not can_take(what):
		return
	if game.things:
		game.things.want_haul(what)
	else:
		begin(game._me, what)


## Puts it where the ghost is. False when it can't stand there.
func place() -> bool:
	if thing == null:
		return false
	_aim()
	if not fits:
		return false
	if game.things:
		game.things.want_place(thing, at)
	else:
		finish(game._me, at)
	return true


## Around the upright, in steps.
func spin(count: int) -> void:
	turn = (Basis(Vector3.UP, TURN * count) * turn).orthonormalized()


## Smooth rotation while the turn key is held. Wheel rotation remains in fixed steps.
func spin_held(delta: float) -> void:
	turn = (Basis(Vector3.UP, PI * 0.75 * delta) * turn).orthonormalized()


## Over onto the next side, away from the player. Always a quarter, because it has to lie flat.
func tip() -> void:
	var axis := Vector3.RIGHT
	var best := -1.0
	for i in 3: # around its own edge, or it would end up standing on a corner
		if absf(turn[i].y) < 0.5 and absf(turn[i].x) > best:
			best = absf(turn[i].x)
			axis = turn[i] * signf(turn[i].x)
	turn = (Basis(axis.normalized(), -PI / 2) * turn).orthonormalized()


# --- on every computer ---

func begin(id: int, what: RigidBody3D) -> void:
	if _loads.has(id):
		return
	var one := Load.new()
	one.thing = what
	one.home = what.global_transform
	one.layer = what.collision_layer
	one.mask = what.collision_mask
	one.gone = _lose.bind(id) # shot to pieces in the hands
	_loads[id] = one
	Props.wake_around(what)
	what.set_meta("held", true)
	what.set_meta("hauled", true)
	what.linear_velocity = Vector3.ZERO
	what.angular_velocity = Vector3.ZERO
	what.freeze = true
	what.collision_layer = 0
	what.collision_mask = 0
	what.tree_exiting.connect(one.gone)
	var state := props.state_of(what)
	state.speed = Vector3.ZERO
	props._note_awake(state)
	if id == game._me:
		thing = what
		turn = _grid().inverse() * Basis(Vector3.UP, snappedf(_heading(what.global_basis), TURN)) * _upright(what.global_basis)
		_sway = Vector3.ZERO
		_copy()
		what.hide()
	_show_arms(id, what)
	_carry(id)
	_sound(what)
	taken.emit(id, what)


func finish(id: int, to: Transform3D) -> void:
	var one: Load = _loads.get(id)
	if one == null:
		return
	var what := one.thing
	what.tree_exiting.disconnect(one.gone)
	_lose(id)
	what.global_transform = to
	what.collision_layer = one.layer
	what.collision_mask = one.mask
	what.remove_meta("held")
	what.remove_meta("hauled")
	what.show()
	_clear_out(what)
	var state := props.state_of(what)
	state.speed = Vector3.ZERO
	if props._decides(state):
		what.freeze = false
		what.linear_velocity = Vector3.ZERO
		what.angular_velocity = Vector3.ZERO
		what.sleeping = false # it settles, and what lay in it falls out if it was tipped over
	props._note_awake(state)
	props.show_moved(state)
	_sound(what)
	placed.emit(id, what)


## Whoever carried it is dead or gone: it is stood on the floor beside them, or else where it came from.
func put_down_for(id: int) -> Transform3D:
	var one: Load = _loads[id]
	var feet := _feet(id)
	var facing := _facing(id)
	var hold := _hold(one.thing)
	for far: float in [0.0, 0.5, 1.0]:
		for i in 8:
			var way := facing * Basis(Vector3.UP, i * PI / 4) * Vector3.FORWARD
			var basis_ := facing * hold
			var half := half_of(one.thing, basis_)
			var middle := feet + Vector3.UP * 0.9 + way * (CLEAR + absf(way.x) * half.x + absf(way.z) * half.z + far)
			var ground := _ray(middle, middle + Vector3.DOWN * DROP, _but(one.thing))
			if ground and ground.normal.y > FLAT:
				var there := _stand(one.thing, basis_, ground.position)
				if can_stand(one.thing, there, _but(one.thing, false), feet + Vector3.UP * 1.2):
					return there
	return one.home


func _lose(id: int) -> void:
	var one: Load = _loads[id]
	_loads.erase(id)
	_show_arms(id, null)
	if one.thing == thing and id == game._me:
		thing = null
		fits = false
		for copy: Node3D in [_view, _ghost]:
			if copy:
				copy.queue_free()
		_view = null
		_ghost = null


func _show_arms(id: int, what: RigidBody3D) -> void:
	var body: Variant = game.bodies.get(id)
	if is_instance_valid(body) and body is Avatar:
		(body as Avatar).body.haul = half_of(what, _hold(what)) if what else Vector3.ZERO


# --- where it can stand ---

static func middle_of(what: RigidBody3D) -> Vector3:
	return Carry.box_of(what).get_center()


## Half its size along the world's axes when turned like this.
static func half_of(what: RigidBody3D, basis_: Basis) -> Vector3:
	var size := Carry.box_of(what).size
	return (basis_.x.abs() * size.x + basis_.y.abs() * size.y + basis_.z.abs() * size.z) / 2


## Turned like this with its underside right above the ground there.
static func _stand(what: RigidBody3D, basis_: Basis, ground: Vector3) -> Transform3D:
	return Transform3D(basis_, ground + Vector3.UP * (half_of(what, basis_).y + LIFT) - basis_ * middle_of(what))


## Nothing is in its way there, it stands on something that holds it up, and one can reach there from the eye. Broken
## pieces and small stuff are neither in the way nor anything to stand on. Nobody stands it on a person.
func can_stand(what: RigidBody3D, to: Transform3D, but: Array[RID], eye: Vector3, slack := SLACK) -> bool:
	var box := Carry.box_of(what)
	var middle := to * box.get_center()
	var up := to.basis.inverse() * Vector3.UP
	var axis := up.abs().max_axis_index()
	if absf(up[axis]) < 0.99: # on an edge or a corner
		return false
	if middle.y - half_of(what, to.basis).y > eye.y + HIGHEST:
		return false
	var past := but + _clutter()
	if _in_the_way(what, to, past, slack):
		return false
	var under := past + _people()
	var corners := true
	var a := (axis + 1) % 3
	var b := (axis + 2) % 3
	for i: int in [-1, 1]:
		for k: int in [-1, 1]:
			var corner := Vector3.ZERO
			corner[axis] = -signf(up[axis]) * box.size[axis] / 2
			corner[a] = i * box.size[a] / 2 * CORNERS
			corner[b] = k * box.size[b] / 2 * CORNERS
			var foot := middle + to.basis * corner
			var ground := _ray(foot + Vector3.UP * 0.1, foot + Vector3.DOWN * SUPPORT, under)
			corners = corners and not ground.is_empty() and ground.normal.y >= FLAT
	if not corners and not _is_balanced(what, to, under):
		return false
	var between := _ray(eye, middle, past)
	return between.is_empty() or not (between.collider is StaticBody3D or between.collider is BreakablePanel)


func _in_the_way(what: RigidBody3D, to: Transform3D, but: Array[RID], slack: float) -> bool:
	var space := get_world_3d().direct_space_state
	for query: PhysicsShapeQueryParameters3D in _queries(what, to, but, slack):
		if space.intersect_shape(query, 1):
			return true
	return false


## Its boxes where they would be, each this much smaller all around.
func _queries(what: RigidBody3D, to: Transform3D, but: Array[RID], slack: float) -> Array[PhysicsShapeQueryParameters3D]:
	var all: Array[PhysicsShapeQueryParameters3D] = []
	for shape: Node in what.get_children():
		if not shape is CollisionShape3D or shape.is_queued_for_deletion():
			continue
		var room := BoxShape3D.new()
		room.size = (Furniture.shape_size(shape) - Vector3.ONE * slack * 2).maxf(0.005)
		var query := PhysicsShapeQueryParameters3D.new()
		query.collision_mask = 1
		query.exclude = but
		query.shape = room
		query.transform = to * (shape as CollisionShape3D).transform
		all.append(query)
	return all


## For a top that is smaller than it, or not flat: some of it rests on furniture, and its weight is well inside what
## rests, so it neither hangs in the air nor tips over.
func _is_balanced(what: RigidBody3D, to: Transform3D, but: Array[RID]) -> bool:
	var feet := PackedVector2Array()
	var on_furniture := false
	var lowest := INF
	var weight := Vector3.ZERO
	var volume := 0.0
	for shape: Node in what.get_children():
		if not shape is CollisionShape3D or shape.is_queued_for_deletion():
			continue
		var size := Furniture.shape_size(shape)
		var place: Transform3D = to * (shape as CollisionShape3D).transform
		weight += place.origin * size.x * size.y * size.z
		volume += size.x * size.y * size.z
		var down := place.basis.inverse() * Vector3.DOWN
		var axis := down.abs().max_axis_index()
		var a := (axis + 1) % 3
		var b := (axis + 2) % 3
		# nothing at all right under this one: no need to feel for it spot by spot
		var below := BoxShape3D.new()
		below.size = Vector3(size.x, size.y, size.z)
		below.size[axis] = SUPPORT + 0.03
		var spot := Vector3.ZERO
		spot[axis] = signf(down[axis]) * (size[axis] / 2 + SUPPORT / 2 - 0.015)
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = below
		query.transform = place * Transform3D(Basis(), spot)
		query.collision_mask = 1
		query.exclude = but
		if get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty():
			continue
		for i: float in SPOTS:
			for k: float in SPOTS:
				spot = Vector3.ZERO
				spot[axis] = signf(down[axis]) * size[axis] / 2
				spot[a] = i * maxf(0.0, size[a] / 2 - 0.005)
				spot[b] = k * maxf(0.0, size[b] / 2 - 0.005)
				var foot := place * spot
				var ground := _ray(foot + Vector3.UP * 0.03, foot + Vector3.DOWN * SUPPORT, but)
				if ground and ground.normal.y >= FLAT:
					feet.append(Vector2(foot.x, foot.z))
					lowest = minf(lowest, foot.y)
					on_furniture = on_furniture or ground.collider is RigidBody3D
	if not on_furniture or volume <= 0.0:
		return false
	weight /= volume
	var held := Geometry2D.convex_hull(feet) # closed: the first point again at the end
	var middle := Vector2(weight.x, weight.z)
	if held.size() < 4 or not Geometry2D.is_point_in_polygon(middle, held):
		return false
	var margin := clampf((weight.y - lowest) * 0.12, 0.04, 0.12)
	for i in held.size() - 1:
		if middle.distance_to(Geometry2D.get_closest_point_to_segment(middle, held[i], held[i + 1])) < margin:
			return false
	return true


## Let down from a little above there until it first touches something, so it rests on whatever sticks out furthest
## under it: the back of a chair, the arms of a sofa. Nothing when there is no room above or nothing below.
func _rest(what: RigidBody3D, basis_: Basis, ground: Vector3, but: Array[RID]) -> Variant:
	var space := get_world_3d().direct_space_state
	var past := but + _clutter()
	for high: float in RAISED:
		var from := _stand(what, basis_, ground + Vector3.UP * (high + 0.02))
		if _in_the_way(what, from, past, SNUG):
			continue
		var fall := DROP
		for fine in 2: # twice, because one cast is only exact to a few centimeters over a long way
			var safe := 1.0
			var unsafe := 1.0
			for query: PhysicsShapeQueryParameters3D in _queries(what, from, past, SNUG):
				query.motion = Vector3.DOWN * fall
				var share := space.cast_motion(query)
				if share[0] < safe:
					safe = share[0]
					unsafe = share[1]
			if fine == 0 and safe >= 1.0:
				return null
			from.origin.y -= fall * safe
			fall = fall * (unsafe - safe) + 0.001
		from.origin.y += LIFT - SNUG
		return from
	return null


## Puts the ghost there, on the ground or on what is below. Whether it can stand.
func _settle(goal: Vector3, basis_: Basis, eye: Vector3, but: Array[RID]) -> bool:
	var others := _but(thing, false)
	var ground := _ray(goal + Vector3.UP * 0.05, goal + Vector3.DOWN * DROP, but)
	if ground:
		goal = ground.position
	at = _stand(thing, basis_, goal)
	if ground.is_empty():
		return false
	if ground.normal.y > FLAT and can_stand(thing, at, others, eye):
		return true
	var rest: Variant = _rest(thing, basis_, goal, others)
	if rest != null and can_stand(thing, rest, others, eye):
		at = rest
		return true
	return false


## Where one looks, or else a little beside it: centred on the furniture below, or shifted to where it finds a hold.
func _settle_on(under: RigidBody3D, goal: Vector3, basis_: Basis, eye: Vector3, but: Array[RID]) -> bool:
	if _settle(goal, basis_, eye, but):
		return true
	var first := at
	# that search is dear, so near where it just came to nothing it isn't done again at once
	if _vain and _vain.under == under and _vain.basis == basis_ and Engine.get_physics_frames() - _vain.when < 8 and goal.distance_to(_vain.goal) < 0.05:
		return false
	var middle := under.global_transform * middle_of(under)
	var centre := Vector3(middle.x, goal.y, middle.z)
	if centre.distance_to(goal) > CENTRED:
		centre = goal
	var tries: Array[Vector3] = [centre]
	for far: float in NUDGES:
		for axis in 3:
			if absf(basis_[axis].y) < 0.5:
				var way := Vector3(basis_[axis].x, 0, basis_[axis].z).normalized() * far
				tries.append_array([centre + way, centre - way])
	for other: Vector3 in tries:
		if _settle(other, basis_, eye, but):
			return true
	at = first
	_vain = {"under": under, "basis": basis_, "goal": goal, "when": Engine.get_physics_frames()}
	return false


## Finds where I point at, and whether it can stand there.
func _aim() -> void:
	var eye := player.camera.global_position
	var ahead := player.aim_dir()
	var but := _but(thing)
	var basis_ := (_grid() * turn).orthonormalized()
	var half := half_of(thing, basis_)
	var seen := _ray(eye, eye + ahead * REACH, but)
	var goal: Vector3 = seen.position if seen else eye + ahead * REACH
	var under: RigidBody3D = null
	if seen and seen.collider is RigidBody3D and props.state_of(seen.collider) != null:
		under = seen.collider
	if seen and seen.normal.y <= FLAT: # a wall: right in front of it
		var out := Vector3(seen.normal.x, 0, seen.normal.z).normalized()
		if under: # high up on the side of furniture: on top of it
			var bounds := under.global_transform * Carry.box_of(under)
			if seen.position.y > bounds.get_center().y:
				var inward := minf(_reach_along(thing, basis_, out), _reach_along(under, under.global_basis, out))
				var top := Vector3(goal.x - out.x * inward, bounds.end.y, goal.z - out.z * inward)
				fits = _settle_on(under, top, basis_, eye, but)
				if fits:
					return
			under = null
		goal += out * (_reach_along(thing, basis_, out) + SLACK)
	# not into my own legs
	var feet := player.global_position
	var way := Vector3(goal.x - feet.x, 0, goal.z - feet.z)
	var level := way.normalized() if way.length() > 0.05 else _facing(game._me) * Vector3.FORWARD
	var least := CLEAR + _reach_along(thing, basis_, level)
	if way.length() < least:
		goal = Vector3(feet.x, goal.y, feet.z) + level * least
	var ground := _ray(goal + Vector3.UP * 0.05, goal + Vector3.DOWN * DROP, but)
	if ground:
		goal = ground.position
	# close to a wall it slides up to it instead of into it
	var middle := goal + Vector3.UP * (half.y + LIFT)
	for axis in 3:
		if absf(basis_[axis].y) > 0.5:
			continue
		for side: float in [1.0, -1.0]:
			var out: Vector3 = basis_[axis].normalized() * side
			var far: float = Carry.box_of(thing).size[axis] / 2
			var wall := _ray(middle, middle + out * far, but)
			if wall and absf(wall.normal.y) < 0.3:
				var back: Vector3 = out * (far - middle.distance_to(wall.position) + 0.005)
				middle -= back
				goal -= back
	fits = _settle_on(under, goal, basis_, eye, but) if under else _settle(goal, basis_, eye, but)


## The way I face, in the same steps as things are turned: so they line up with the walls by themselves.
func _grid() -> Basis:
	return Basis(Vector3.UP, snappedf(player.global_rotation.y, TURN))


## How far it goes from its middle that way, level.
static func _reach_along(what: RigidBody3D, basis_: Basis, way: Vector3) -> float:
	var size := Carry.box_of(what).size
	return (absf(basis_.x.dot(way)) * size.x + absf(basis_.y.dot(way)) * size.y + absf(basis_.z.dot(way)) * size.z) / 2


func _ray(from: Vector3, to: Vector3, but: Array[RID]) -> Dictionary:
	return get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, 1, but))


func _people() -> Array[RID]:
	var all: Array[RID] = []
	for one: Node in get_tree().get_nodes_in_group(&"players"):
		if one is CollisionObject3D:
			all.append(one.get_rid())
	return all


func _but(what: RigidBody3D, people := true) -> Array[RID]:
	var all: Array[RID] = _people() if people else ([] as Array[RID])
	all.append(what.get_rid())
	all.append_array(_clutter())
	return all


## Broken pieces and loose stuff too small to be furniture: as far as furniture goes, it isn't there.
func _is_clutter(state: Props.State) -> bool:
	if state.is_piece:
		return true
	var size := Carry.box_of(state.thing).size
	return maxf(size.x, maxf(size.y, size.z)) < SMALLEST and props.is_loose(state.thing)


## All of it, looked up once a step.
func _clutter() -> Array[RID]:
	if _small_when != Engine.get_physics_frames():
		_small_when = Engine.get_physics_frames()
		_small = []
		for one: Props.State in props._states.values():
			if is_instance_valid(one.thing) and _is_clutter(one):
				_small.append(one.thing.get_rid())
	return _small


## What lies where it has just been put makes room: small splinters are swept away, the rest is moved beside it.
func _clear_out(what: RigidBody3D) -> void:
	var found := {}
	var space := get_world_3d().direct_space_state
	for query: PhysicsShapeQueryParameters3D in _queries(what, what.global_transform, [what.get_rid()] as Array[RID], 0.0):
		query.collision_mask = 1 | Props.SMALL
		for hit: Dictionary in space.intersect_shape(query, 32):
			if hit.collider is RigidBody3D:
				found[hit.collider] = true
	for body: RigidBody3D in found:
		var state := props.state_of(body)
		if state == null or body.has_meta("held") or not _is_clutter(state) or not props._decides(state):
			continue
		var size := Carry.box_of(body).size
		if state.is_piece and maxf(size.x, maxf(size.y, size.z)) < Props.SMALL_SIZE:
			props._remove(state)
		elif not _move_beside(body, what) and state.is_piece:
			props._remove(state)


## To the nearest side of it that has no wall in between.
func _move_beside(body: RigidBody3D, what: RigidBody3D) -> bool:
	var box := Carry.box_of(body)
	var from := body.global_transform * box.get_center()
	var middle := what.global_transform * middle_of(what)
	var nearest := Vector3(from.x - middle.x, 0, from.z - middle.z)
	nearest = nearest.normalized() if nearest.length() > 0.01 else Vector3.RIGHT
	var but := _but(what)
	but.append(body.get_rid())
	for i: int in [0, 1, -1, 2, -2, 3, -3, 4]:
		var way := Basis(Vector3.UP, i * PI / 4) * nearest
		var far := _reach_along(what, what.global_basis, way) + box.size.length() / 2 + 0.02
		var to := Vector3(middle.x, from.y + 0.03, middle.z) + way * far
		if _ray(from, to, but).is_empty():
			body.global_position += to - from
			body.linear_velocity = Vector3.ZERO
			body.angular_velocity = Vector3.ZERO
			Props.wake(body)
			return true
	return false


# --- how it is carried ---

## Upright, with its long side across: that way it sticks through walls the least.
static func _hold(what: RigidBody3D) -> Basis:
	var size := Carry.box_of(what).size
	return Basis(Vector3.UP, PI / 2 if size.z > size.x else 0.0)


## Which way its front points, level; for something lying on its back, its top.
static func _heading(basis_: Basis) -> float:
	var side := basis_.z if absf(basis_.z.y) < 0.8 else basis_.y
	return atan2(side.x, side.z)


## What is left of how it stands once that is taken away, in quarters.
static func _upright(basis_: Basis) -> Basis:
	var left := Basis(Vector3.UP, -_heading(basis_)) * basis_.orthonormalized()
	var y := Vector3.ZERO
	var z := Vector3.ZERO
	var i := left.y.abs().max_axis_index()
	y[i] = signf(left.y[i])
	var rest := left.z
	rest[i] = 0.0
	var k := rest.abs().max_axis_index()
	z[k] = signf(rest[k]) if rest[k] != 0.0 else 1.0
	return Basis(y.cross(z), y, z)


func _feet(id: int) -> Vector3:
	if id == game._me:
		return player.global_position
	var body: Variant = game.bodies.get(id)
	return (body as Node3D).global_position if is_instance_valid(body) else _loads[id].thing.global_position


func _facing(id: int) -> Basis:
	if id == game._me:
		return Basis(Vector3.UP, player.global_rotation.y)
	var body: Variant = game.bodies.get(id)
	return Basis(Vector3.UP, (body as Node3D).global_rotation.y) if is_instance_valid(body) else Basis()


func _is_low(id: int) -> bool:
	if id == game._me:
		return player.is_crouched()
	var body: Variant = game.bodies.get(id)
	return is_instance_valid(body) and body.has_method("is_crouched") and body.is_crouched()


## In front of whoever has it, for everybody else and for bullets.
func _carry(id: int) -> void:
	var what: RigidBody3D = _loads[id].thing
	var facing := _facing(id)
	var basis_ := facing * _hold(what)
	var half := half_of(what, _hold(what))
	var high := maxf(HOLD_AT - (0.4 if _is_low(id) else 0.0), LOWEST + half.y)
	what.global_transform = Transform3D(basis_, _feet(id) + facing * Vector3(0, high, -(CLEAR + half.z)) - basis_ * middle_of(what))


func _physics_process(_delta: float) -> void:
	for id: int in _loads.keys():
		var state := props.state_of(_loads[id].thing)
		if state == null: # shot to pieces a moment ago
			_loads[id].thing.tree_exiting.disconnect(_loads[id].gone)
			_lose(id)
			continue
		_carry(id)
		props.show_moved(state)
	if thing:
		_aim()


func _process(delta: float) -> void:
	for id: int in _loads:
		_carry(id)
	if thing and _view and _ghost:
		_ghost.global_transform = at
		spot.global_position = at * middle_of(thing)
		_paint.set_shader_parameter("color", GOOD if fits else BAD)
		_show_in_hand(delta)


## Low in the middle of the view, always about equally big there, and a little behind every turn of the head.
func _show_in_hand(delta: float) -> void:
	var eye := player.camera.global_transform
	var size := Carry.box_of(thing).size
	var long := size.length()
	var share := 0.62 * pow(long, 0.3) / long * NEAR
	var way := eye.basis.get_euler()
	_sway += Vector3(angle_difference(_last_way.y, way.y), angle_difference(_last_way.x, way.x), 0) * 0.25
	_last_way = way
	_sway = (_sway * exp(-10.0 * delta)).clampf(-0.12, 0.12)
	var pace := Vector2(player.velocity.x, player.velocity.z).length()
	var step := Time.get_ticks_msec() * 0.001 * 9.0
	var bob := Vector3(sin(step * 0.5) * 0.008, absf(sin(step * 0.5)) * 0.012, 0) * clampf(pace / 3.0, 0.0, 1.0)
	var hold := Basis(Vector3.RIGHT, 0.12) * Basis(Vector3.UP, 0.35) * _hold(thing)
	var half := half_of(thing, _hold(thing)) * share / NEAR
	var middle := (Vector3(0, -0.34 - half.y * 0.55, -0.72 - half.z) + Vector3(_sway.x, -_sway.y, 0) + bob) * NEAR
	_view.global_transform = eye * Transform3D(hold.scaled(Vector3.ONE * share), middle - hold * middle_of(thing) * share)
	if Engine.get_process_frames() % 6 == 0:
		_light_view()


## The copy is lit like the thing itself, see Props.
func _light_view() -> void:
	for mesh: MeshInstance3D in _view.get_children():
		var source: Variant = mesh.get_meta("of")
		if is_instance_valid(source):
			for what: StringName in [&"around", &"around_way"]:
				var value: Variant = (source as MeshInstance3D).get_instance_shader_parameter(what)
				if value != null:
					mesh.set_instance_shader_parameter(what, value)


## Makes what I see of it anew: the one in hand and the ghost.
func _copy() -> void:
	if not is_instance_valid(thing) or not thing.is_inside_tree():
		return
	for old: Node3D in [_view, _ghost]:
		if old:
			old.queue_free()
	_view = _copied("View", null)
	_ghost = _copied("Ghost", _paint)
	_ghost.global_transform = at
	_light_view()
	_show_in_hand(0.0)


func _copied(called: String, paint: Material) -> Node3D:
	var all := Node3D.new()
	all.name = called
	add_child(all)
	for mesh: MeshInstance3D in thing.find_children("*", "MeshInstance3D", true, false):
		if not mesh.visible or mesh.is_queued_for_deletion() or mesh.mesh == null:
			continue
		var one := MeshInstance3D.new()
		one.mesh = mesh.mesh
		one.material_override = paint if paint else mesh.material_override
		one.transform = thing.global_transform.affine_inverse() * mesh.global_transform
		one.layers = mesh.layers | MovingLights.LAYER
		one.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		one.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		one.set_meta("of", mesh)
		all.add_child(one)
		if paint == null:
			one.set_instance_shader_parameter("baked_slice", -1.0)
	return all


## Every computer makes this sound by itself, so the host needn't send it along.
func _sound(what: RigidBody3D) -> void:
	props.bumped.emit(what, what.global_position, 1.6)
	if game.things:
		game.things.hush(what)

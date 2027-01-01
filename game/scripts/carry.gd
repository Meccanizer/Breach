class_name Carry
extends Node3D
## The left hand picks up loose things, carries them about, throws them and sets them down.
## What is carried stays a real body: a spring of limited strength pulls it to the hand, so walls stop it, weight makes it
## lag, and it is dropped when it gets stuck. pick_up, toss, set_down and drop are what a player wants to do, whatever
## key or computer it came from; each checks by itself whether it is possible.

signal picked_up(thing: RigidBody3D)
signal let_go(thing: RigidBody3D, thrown: bool)
signal reaches(thing: RigidBody3D) ## the hand is on its way there
signal lowers(thing: RigidBody3D, to: Vector3, turn: Basis) ## to: where its middle will be

enum { FREE, REACHING, HOLDING, SWINGING, SETTING }

const HEAVIEST := 12.0 ## kilograms one hand can lift
const LONGEST := 1.3 ## meters; anything longer is no use indoors
const WIDEST := 0.55 ## its second longest side, or one couldn't see past it
const NEAR := 0.13 ## small things are also found this far beside where one looks
const HAND := Vector3(-0.24, -0.17, -0.47) ## where things are held, seen from the eye; bigger ones further out
const LONG := 0.2 ## meters; longer things point ahead
const REACH_TIME := 0.2 ## seconds until the hand is there
const FETCH_TIME := 0.38 ## and until it has brought the thing up
const SWING_TIME := 0.14 ## back before a throw
const SWING := Vector3(-0.03, 0.09, 0.15) ## how far back
const FORCE := 250.0 ## newtons the arm can pull with
const MOST_PULL := 90.0 ## m/s2, so light things don't push others about
const STIFF := Vector2(20.0, 11.0) ## how fast it follows the hand, for the lightest and the heaviest
const LAG := 0.25 ## share of the hand's speed the heaviest things don't keep up with
const TURN := Vector2(12.0, 5.0) ## how fast it turns with the player
const STUCK := 0.6 ## meters from the hand
const STUCK_TIME := 0.8 ## seconds like that, or out of sight, until it is let go
const THROW_WORK := 90.0 ## joules a throw puts in
const THROW_SPEED := Vector2(3.0, 12.0) ## m/s, slowest and fastest
const THROW_AT := Vector2(1.5, 14.0) ## meters ahead of the eye, nearest and furthest; right at a wall it still goes into the wall, not along it
const LOWER_SPEED := 1.5 ## m/s when setting something down
const LOWER_TIME := 2.2 ## seconds until it is let go in any case
const HARDEST := 4.5 ## m/s: the arm gives way, so knocks in the hand are never harder and glass stays whole
const SLOWER := 0.3 ## share of the speed the heaviest things take away

@export var world: GameWorld
@export var props: Props
@export var player: Player
@export var rifle: Rifle

var thing: RigidBody3D ## in the hand, or about to be
var since := 0.0 ## seconds since it was picked up

var _doing := FREE
var _time := 0.0 ## seconds doing that
var _box: AABB ## around the thing, seen from it
var _hold: Basis ## how it is held, seen from the way the player faces
var _from: Vector3 ## where its middle was when the hand took it
var _down: Vector3 ## where its middle goes when set down
var _down_turn: Basis
var _goal: Vector3 ## where its middle should be now
var _goal_speed := Vector3.ZERO
var _stuck := 0.0
var _leaving: Array[RigidBody3D] = [] ## let go, but still where the player is
var _before: Transform3D ## one step ago
var _since_step := 0.0


func _ready() -> void:
	top_level = true
	get_tree().physics_frame.connect(_soften) # that is before Props looks for knocks
	if rifle and rifle.model:
		for moment: Array in [["reached", REACHING], ["tossed", SWINGING]]: # the hand on screen knows best when
			if rifle.model.has_signal(moment[0]):
				rifle.model.connect(moment[0], func() -> void: _time = INF if _doing == moment[1] else _time)


# Whose hand it is. SharedThings has some for players at other computers, who have neither camera nor gun here.

func _eye() -> Transform3D:
	return player.camera.global_transform


func _feet() -> Vector3:
	return player.global_position


func _facing() -> Basis:
	return Basis(Vector3.UP, player.global_rotation.y)


func _body() -> PhysicsBody3D:
	return player


## How far away the thing may be.
func _reach() -> float:
	return Props.REACH + 0.3


func is_busy() -> bool:
	return _doing != FREE


## Share of the usual walking speed that is left.
func slows() -> float:
	return 1.0 - SLOWER * _heavy() if _in_hand() else 1.0


func middle_of(what: RigidBody3D) -> Vector3:
	return what.global_transform * box_of(what).get_center()


## Around all it is solid with, seen from it.
static func box_of(what: RigidBody3D) -> AABB:
	var box := AABB()
	for shape: Node in what.get_children():
		if shape is CollisionShape3D and not shape.is_queued_for_deletion():
			var size := Furniture.shape_size(shape)
			var one: AABB = shape.transform * AABB(-size / 2, size)
			box = box.merge(one) if box.size else one
	return box


## Loose, light and small enough, and in nobody's hand. Furniture takes both hands, see Haul.
func can_lift(what: Node3D) -> bool:
	var body := what as RigidBody3D
	if body == null or not props.is_loose(body) or body.mass > HEAVIEST or body.has_meta("held") or Haul.is_furniture(body):
		return false
	var size := box_of(body).size
	var sides := [size.x, size.y, size.z]
	sides.sort()
	return sides[2] <= LONGEST and sides[1] <= WIDEST


## What could be picked up here: {thing, node, spot, text}, or nothing. usable is what Props found to use: that comes
## first when one looks right at it, and so do doors.
func in_reach(eye: Vector3, ahead: Vector3, usable := {}) -> Dictionary:
	if is_busy():
		return {}
	var hit := _see(eye, eye + ahead * Props.REACH)
	var found: RigidBody3D = null
	if hit and can_lift(hit.collider):
		if usable and usable.thing == hit.collider and _is_part_there(hit, usable.part):
			return {}
		found = hit.collider
	elif usable and not usable.get("aside", false) or hit and hit.collider is BreakablePanel and hit.collider.hinge > 0:
		return {}
	else:
		found = _beside(eye, ahead, eye.distance_to(hit.position) if hit else Props.REACH)
	if found == null:
		return {}
	return {"thing": found, "node": found, "spot": box_of(found).get_center(), "text": "Pick up"}


func _is_part_there(hit: Dictionary, part: String) -> bool:
	var state := props.state_of(hit.collider)
	var shape: Node = hit.collider.shape_owner_get_owner(hit.collider.shape_find_owner(hit.shape))
	if shape.get_meta("part", "body") == part:
		return true
	if state.shapes.has(part):
		return false
	var spot: Vector3 = hit.collider.to_local(hit.position) # solid as one until it breaks, see docs/props.md
	return state.parts[part].get("solid", []).any(func(box: Array) -> bool:
		var size := Vector3(box[3], box[4], box[5])
		return AABB(Vector3(box[0], box[1], box[2]) - size / 2, size).grow(0.01).has_point(spot))


## Something small close to where one looks.
func _beside(eye: Vector3, ahead: Vector3, far: float) -> RigidBody3D:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = SphereShape3D.new()
	query.shape.radius = NEAR
	query.collision_mask = Props.SMALL
	query.transform.origin = eye
	query.motion = ahead * far
	var space := get_world_3d().direct_space_state
	query.transform.origin = eye + ahead * far * space.cast_motion(query)[1]
	query.motion = Vector3.ZERO
	var best: RigidBody3D = null
	var nearest := INF
	for one: Dictionary in space.intersect_shape(query, 8):
		if not can_lift(one.collider):
			continue
		var middle := middle_of(one.collider)
		var off := (middle - eye).cross(ahead).length()
		if off < nearest and _see(eye, middle).get("collider", one.collider) == one.collider:
			nearest = off
			best = one.collider
	return best


func _see(from: Vector3, to: Vector3, but: Array[RID] = []) -> Dictionary:
	var ray := PhysicsRayQueryParameters3D.create(from, to, 1 | Props.SMALL)
	for one: CollisionObject3D in get_tree().get_nodes_in_group(&"players"):
		but.append(one.get_rid())
	ray.exclude = but
	return get_world_3d().direct_space_state.intersect_ray(ray)


# --- what a player can want ---

func pick_up(what: RigidBody3D) -> void:
	if is_busy() or rifle and rifle.is_busy() or not can_lift(what):
		return
	if middle_of(what).distance_to(_eye().origin) > _reach():
		return
	thing = what
	thing.set_meta("held", true)
	thing.tree_exiting.connect(_release.bind(false)) # shot to pieces in the hand
	since = INF
	_do(REACHING)
	if rifle:
		rifle.holding = true
	_show("reach")
	reaches.emit(thing)


func toss() -> void:
	if _doing == HOLDING:
		_do(SWINGING)
		_show("toss")


## Puts it down where the player looks, or right below when there is no room to stand it on.
func set_down() -> void:
	if _doing == REACHING:
		drop()
	if _doing != HOLDING:
		return
	var eye := player.camera.global_position
	var but: Array[RID] = [thing.get_rid()]
	var spot := _see(eye, eye + player.aim_dir() * Props.REACH, but.duplicate())
	if spot.is_empty() or spot.normal.y < 0.7:
		var middle := thing.global_transform * _box.get_center()
		spot = _see(middle, middle + Vector3.DOWN * 2.2, but.duplicate())
	if spot.is_empty() or spot.normal.y < 0.7:
		drop()
		return
	var turn := _facing() * _hold
	lower(spot.position + Vector3.UP * (_half(turn).y - 0.005), turn)


## to: where its middle goes.
func lower(to: Vector3, turn: Basis) -> void:
	_down_turn = turn
	_down = to
	_do(SETTING)
	_goal = thing.global_transform * _box.get_center()
	lowers.emit(thing, to, turn)


## Just opens the hand.
func drop() -> void:
	_release(false)


# --- how it goes ---

func _do(what: int) -> void:
	_doing = what
	_time = 0.0


## The hands on screen play along as far as they have the movements.
func _show(clip: StringName, on: Variant = null) -> void:
	if rifle and rifle.model and rifle.model.has_method(clip):
		rifle.model.callv(clip, [] if on == null else [on])


func _in_hand() -> bool:
	return _doing in [HOLDING, SWINGING, SETTING]


func _physics_process(delta: float) -> void:
	_since_step -= delta
	_leaving = _leaving.filter(func(one: Variant) -> bool: return is_instance_valid(one) and not _is_apart(one))
	if _doing == FREE:
		return
	if not _is_there():
		_release(false)
		return
	if rifle and rifle.is_handled(): # both hands are at the gun now
		drop()
		return
	_time += delta
	since += delta
	_before = thing.global_transform
	match _doing:
		REACHING:
			if _time >= REACH_TIME:
				_grab()
			return
		SWINGING:
			if _time >= SWING_TIME:
				_throw()
				return
		SETTING:
			if _has_landed():
				_release(false)
				return
	if _is_stuck(delta):
		drop()
		return
	_pull(delta)


func _soften() -> void:
	if _in_hand() and _is_there():
		var state := props.state_of(thing)
		state.speed = thing.linear_velocity + (state.speed - thing.linear_velocity).limit_length(HARDEST)


func _is_there() -> bool:
	return not thing.is_queued_for_deletion() and props.is_loose(thing)


func _grab() -> void:
	_box = box_of(thing)
	_hold = _way_to_hold()
	_from = thing.global_transform * _box.get_center()
	_goal = _from
	_goal_speed = Vector3.ZERO
	_stuck = 0.0
	since = 0.0
	_leaving.erase(thing)
	if _body():
		_body().add_collision_exception_with(thing)
		thing.add_collision_exception_with(_body())
	thing.can_sleep = false
	Props.wake_around(thing)
	Props.wake(thing)
	thing.continuous_cd = true # or thin walls would let it through when thrown
	_do(HOLDING)
	_show("carry", true)
	picked_up.emit(thing)


func _release(thrown: bool) -> void:
	if _doing == FREE:
		return
	var was := thing
	var held := _in_hand()
	_doing = FREE
	thing = null
	if rifle:
		rifle.holding = false
	if not thrown:
		_show("carry", false)
	was.tree_exiting.disconnect(_release)
	was.remove_meta("held")
	if not was.is_queued_for_deletion():
		if held:
			was.can_sleep = true
			_leaving.append(was)
			_draw(was, Transform3D())
	let_go.emit(was, thrown)


## Solid for the player again as soon as they are apart.
func _is_apart(one: RigidBody3D) -> bool:
	var box := box_of(one)
	var off := one.global_transform * box.get_center() - (_feet() + Vector3.UP * 0.9)
	var room := box.size.length() / 2
	if absf(off.y) < 0.9 + room and Vector2(off.x, off.z).length() < 0.32 + room:
		return false
	if _body():
		_body().remove_collision_exception_with(one)
		one.remove_collision_exception_with(_body())
	return true


func _heavy() -> float:
	return clampf(thing.mass / HEAVIEST, 0.0, 1.0)


## Whole things upright, as they stood; long ones along the view, where they hide the least.
func _way_to_hold() -> Basis:
	var seen := _facing().inverse() * thing.global_basis.orthonormalized()
	if not props.state_of(thing).is_piece:
		var side := seen.z if absf(seen.z.y) < 0.8 else seen.y
		seen = Basis(Vector3.UP, atan2(side.x, side.z))
	var longest := _box.size.max_axis_index()
	var along: Vector3 = seen[longest]
	if _box.size[longest] > LONG and (absf(along.y) < 0.7 or props.state_of(thing).is_piece):
		seen = Basis(Quaternion(along, Vector3.FORWARD if along.z < 0 else Vector3.BACK)) * seen
	return seen.orthonormalized()


## Half its size along the world's axes when turned like this.
func _half(turn: Basis) -> Vector3:
	return (turn.x.abs() * _box.size.x + turn.y.abs() * _box.size.y + turn.z.abs() * _box.size.z) / 2


## Where the middle of the thing belongs, seen from the eye.
func _hand() -> Vector3:
	var half := _half(_hold)
	var ahead := minf(half.z, 0.12 + half.z * 0.3) # long things are held near their end
	return HAND + Vector3(-half.x * 0.9, -half.y * 0.6, -ahead) + (SWING if _doing == SWINGING else Vector3.ZERO)


func _pull(delta: float) -> void:
	var last := _goal
	var turn := _facing() * _hold
	if _doing == SETTING:
		_goal = _goal.move_toward(_down, LOWER_SPEED * delta)
		turn = _down_turn
	else:
		var view := _eye()
		_goal = _from.lerp(view * _hand(), smoothstep(0.0, FETCH_TIME, since)) if since < FETCH_TIME else view * _hand()
	_goal_speed = _goal_speed.lerp(((_goal - last) / delta).limit_length(8.0), 0.35)
	var heavy := _heavy()
	var stiff := lerpf(STIFF.x, STIFF.y, heavy)
	var off := _goal - thing.global_transform * _box.get_center()
	var pull := off * stiff * stiff + (_goal_speed * (1.0 - LAG * heavy) - thing.linear_velocity) * stiff * 1.7
	var force := pull.limit_length(MOST_PULL) * thing.mass - thing.get_gravity() * thing.mass
	thing.apply_central_force(force.limit_length(FORCE))
	var left := (turn * thing.global_basis.orthonormalized().inverse()).get_rotation_quaternion()
	if left.w < 0:
		left = -left
	var spin := left.get_axis() * left.get_angle() * lerpf(TURN.x, TURN.y, heavy) if left.get_angle() > 0.001 else Vector3.ZERO
	thing.angular_velocity += ((spin - thing.angular_velocity) * 0.3).limit_length(60.0 * delta)


## Caught behind something, or on the other side of a wall.
func _is_stuck(delta: float) -> bool:
	var middle := thing.global_transform * _box.get_center()
	var but: Array[RID] = [thing.get_rid()]
	var hidden := _see(_eye().origin, middle, but)
	var far := middle.distance_to(_goal) > STUCK or hidden and hidden.collider is StaticBody3D or hidden and hidden.collider is BreakablePanel
	_stuck = _stuck + delta if far else maxf(0.0, _stuck - delta)
	return _stuck > STUCK_TIME or middle.distance_to(_eye().origin) > _reach() + 0.7


func _has_landed() -> bool:
	return _time > LOWER_TIME or _goal.is_equal_approx(_down) and thing.linear_velocity.length() < 0.12 and thing.angular_velocity.length() < 0.3


func _throw() -> void:
	var eye := player.camera.global_position
	var ahead := player.aim_dir()
	var but: Array[RID] = [thing.get_rid()]
	var seen := _see(eye, eye + ahead * THROW_AT.y, but)
	var target := eye + ahead * (maxf(eye.distance_to(seen.position), THROW_AT.x) if seen else THROW_AT.y)
	var way := target - thing.global_transform * _box.get_center()
	var speed := clampf(sqrt(2.0 * THROW_WORK / thing.mass), THROW_SPEED.x, THROW_SPEED.y)
	var flight := minf(way.length() / speed, 0.6)
	thing.linear_velocity = way.normalized() * speed - thing.get_gravity() * flight / 2 + player.velocity * 0.5 # a bit up, so it gets there
	thing.angular_velocity = player.camera.global_basis * Vector3(-randf_range(3, 6), randf_range(-1, 1), randf_range(-1, 1)) * (1.0 - 0.7 * _heavy())
	props.state_of(thing).speed = thing.linear_velocity # the throw itself is no knock
	_release(true)


# --- between two steps ---

## Bodies move in fixed steps, but the eyes glide (see player.gd). So near to them, one would see the thing tremble.
func _process(delta: float) -> void:
	_since_step = clampf(_since_step + delta, 0.0, 1.0 / Engine.physics_ticks_per_second)
	if not _in_hand() or not _is_there():
		return
	var now := thing.global_transform
	var shown := _before.interpolate_with(now, _since_step * Engine.physics_ticks_per_second)
	_draw(thing, shown * now.affine_inverse())


func _draw(what: RigidBody3D, off: Transform3D) -> void:
	for mesh: Node in what.find_children("*", "MeshInstance3D", true, false):
		if mesh.is_inside_tree():
			RenderingServer.instance_set_transform(mesh.get_instance(), off * mesh.global_transform)

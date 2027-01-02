class_name SharedThings
extends Node
## Furniture, small things and their pieces in a round with others: the host's computer moves and breaks them, the guests'
## show the same. Match makes one when a round with others begins; without it everybody has things of their own.
##
## Every thing has a number, the same everywhere: first in the order of their paths in the map, then as the host counts on.
## On a guest's computer all of them are frozen and glide to where the host says, a moment late so that the way is smooth.
## Only what moves is sent. What happens to them (used, broken, let loose) comes as an event, and Props does the same here.
## What a guest carries is the one exception: it follows their hand at once, by the same Carry as always, while a Hand
## carries it on the host's computer. When they let go it flies on here until the host's flight has caught up.

const EVERY := 3 ## fixed steps between two messages about what moves
const DELAY := 0.07 ## seconds between what the messages say and the picture, when nearly all take equally long
const LAGS := 30 ## messages that show how long they take
const DRIFT := 0.1 ## how much faster or slower time may pass to follow the network
const RECORD := 21 ## bytes for each thing: number, place, turn, and how hard it hit something
const MOST := 46 ## things in one message, so that it fits into one packet
const STILL := 0.001 ## meters
const STILL_TURN := 0.999999 ## cosine of half the angle
const REPEATS := 3 ## more messages after it has stopped, as one may get lost
const LATE := 0.5 ## meters a guest may be off, for the host is always a bit behind
const LEANS := 0.12 ## seconds a guest's push lasts without news
const GENTLE := 9.0 ## how fast a wrong place is made good, per second
const CAUGHT_UP := 0.3 ## meters between the flight here and the host's
const LONGEST_FLIGHT := 1.2 ## seconds until the host's flight counts in any case
const ASK_AGAIN := 0.5 ## seconds

enum { FOLLOWS, HELD, FLIES } ## whom a thing obeys on a guest's computer: the host, the own hand, or nobody for a moment


## Where a thing was at some moment of the host's clock.
class Moment:
	var at: float
	var place: Vector3
	var turn: Quaternion
	var loud: float ## it hit something, this fast in m/s
	var last: bool ## and stays there

	func _init(when: float, where: Vector3, turned: Quaternion, hit := 0.0, stays := false) -> void:
		at = when
		place = where
		turn = turned
		loud = hit
		last = stays


class One:
	var number := 0
	var state: Props.State
	# on the host's computer
	var told_place: Vector3
	var told_turn: Quaternion
	var same := REPEATS + 1 ## messages in a row that said the same
	var is_open := false ## the others don't know yet where it comes to rest
	var loud := 0.0
	# on a guest's
	var is_fast := false ## screwed on
	var way: Array[Moment] = [] ## oldest first
	var off := Vector3.ZERO ## what is shown is still this far from where it should be
	var off_turn := Quaternion()
	var obeys := FOLLOWS
	var waits := 0 ## answers to come: may I have it?
	var let := 0.0 ## when it left my hand, on my clock
	var is_starved := false ## the next message is late
	var hit := -1.0 ## seconds later it hit something here
	var freed := INF ## when the host let it go, on the host's clock
	var is_hauled := false ## somebody has it in both hands, and Haul says where it is


## The left hand of a guest, on the host's computer. What it wants comes from the guest, how it goes is up to physics.
class Hand extends Carry:
	var game: Match
	var id := 0
	var _seen := Transform3D()
	var _heard := -1.0
	var _since := 0.0

	func _ready() -> void:
		super()
		look(0.0)

	func look(delta: float) -> void:
		if not game._states.has(id):
			_seen = Transform3D(Basis(), game._place_of(id) + Vector3.UP * (Player.STAND_HEIGHT - Player.EYES_BELOW_TOP))
			return
		var state: PackedFloat32Array = game._states[id]
		_since = 0.0 if state[0] != _heard else minf(_since + delta, 0.1)
		_heard = state[0]
		_seen.origin = Vector3(state[1], state[2] + state[9] - Player.EYES_BELOW_TOP, state[3]) + Vector3(state[6], 0, state[8]) * _since
		var turn := Basis.from_euler(Vector3(state[5], state[4], 0))
		_seen.basis = Basis(_seen.basis.get_rotation_quaternion().slerp(turn.get_rotation_quaternion(), 0.5)) if delta > 0 else turn

	func _physics_process(delta: float) -> void:
		look(delta)
		super(delta)

	func _process(_delta: float) -> void: # nobody's eyes are that near
		pass

	func _eye() -> Transform3D:
		return _seen

	func _feet() -> Vector3:
		return game._place_of(id)

	func _facing() -> Basis:
		var ahead := -_seen.basis.z if absf(_seen.basis.z.y) < 0.99 else _seen.basis.y * signf(_seen.basis.z.y)
		return Basis(Vector3.UP, atan2(-ahead.x, -ahead.z))

	func _body() -> PhysicsBody3D:
		return game.bodies.get(id) as PhysicsBody3D

	func _reach() -> float:
		return super() + LATE


var game: Match
var props: Props
var carry: Carry
var haul: Haul ## may be missing in tests
var leads := false ## this is the host's computer

var sent := 0 ## messages, for tests and for looking at the traffic
var sent_bytes := 0
var biggest := 0

var _all := {} ## by number
var _next := 1
var _clock := 0.0
var _tick := 0
var _began := false
# on the host's computer
var _hands := {} ## by player
var _pushes := {} ## by player, by number: [wants, way, spot seen from its middle, until when]
var _apart := {} ## by player: the things their body goes through
var _resting := {} ## by number: came to rest in this step
var _breaking: Props.State
var _around := PhysicsShapeQueryParameters3D.new()
# on a guest's
var _going := {} ## by number: on their way
var _lags: Array[float] = []
var _late := 0.0 ## seconds from the host's clock to what is shown here
var _late_goal := 0.0
var _heard := -INF ## when the last message about places came
var _leans := {} ## by number: what I push at
var _is_known := false ## the host knows that my things have numbers
var _ask_wait := 0.0
var _is_told := false ## the host takes it out of my hand, so it needn't be asked
var _is_replaying := false


func _ready() -> void:
	name = "SharedThings"
	_around.shape = CapsuleShape3D.new()
	leads = game.is_host()
	props.shared = self
	carry.reaches.connect(_on_reaches)
	carry.picked_up.connect(_on_picked_up)
	carry.lowers.connect(_on_lowers)
	carry.let_go.connect(_on_let_go)
	props.bumped.connect(_on_bumped)
	game.someone_died.connect(func(id: int, _by: int) -> void:
		if id == game._me:
			carry.drop())
	if leads:
		if game.doors:
			game.doors.barred.connect(func(door: BreakablePanel, is_barred: bool) -> void:
				_say("door", [game.world.panel_number(door), is_barred, game.world.door_angle(door), game.world.door_target(door)]))
		return
	for what: String in ["moved", "rest", "used", "broke", "loose", "gone", "came", "held", "refused", "door", "hauled", "stood", "boarded"]:
		game.hears[StringName("thing_" + what)] = _on_told.bind(StringName("_on_" + what))


# --- numbers ---

## Once Props knows everything that stands in the map.
func _begin() -> void:
	_began = true
	var names := {}
	for thing: RigidBody3D in props._states:
		var state := props.state_of(thing)
		if not state.is_piece:
			names[state] = _name_for_all(state)
	var states := names.keys()
	states.sort_custom(func(a: Props.State, b: Props.State) -> bool: return names[a] < names[b])
	for state: Props.State in states:
		_know(state)


## Names that Godot made up differ from computer to computer, so then its kind and place count.
func _name_for_all(state: Props.State) -> String:
	var path := String(props.world.get_path_to(state.thing))
	var at := state.start.origin
	return "@%s %.3f %.3f %.3f" % [state.kind, at.x, at.y, at.z] if path.contains("@") else path


func _know(state: Props.State) -> void:
	var one := One.new()
	one.number = _next
	one.state = state
	one.told_place = state.start.origin
	one.told_turn = state.start.basis.get_rotation_quaternion()
	state.number = _next
	_all[_next] = one
	_next += 1
	if state.is_piece: # the others may have it a little beside, so they are told even if it never moves
		one.same = 0
		one.is_open = true
	if not leads:
		one.is_fast = state.thing.freeze
		if not one.is_fast:
			_freeze(one)
			if not state.is_piece and state.thing.global_transform != state.start:
				state.thing.global_transform = state.start


func _freeze(one: One) -> void:
	var thing := one.state.thing
	thing.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	thing.freeze = true
	thing.linear_velocity = Vector3.ZERO
	thing.angular_velocity = Vector3.ZERO
	one.state.speed = Vector3.ZERO
	props._note_awake(one.state)


func number_of(thing: Node3D) -> int:
	var state := props.state_of(thing)
	return state.number if state else 0


func places() -> Dictionary:
	var found := {}
	for number: int in _all:
		found[number] = _all[number].state.thing.global_transform
	return found


func _one_of(thing: Node3D) -> One:
	return _all.get(number_of(thing))


# --- messages ---

func _say(what: String, about: Array, surely := true, to := 0) -> void:
	if not game.is_on():
		return
	var people := 1 if to else game.session.multiplayer.get_peers().size()
	if people == 0:
		return
	_count(about, people)
	game.session.tell(to, StringName("thing_" + what), about, surely)


func _ask(what: StringName, about: Array, surely := true) -> void:
	if game.is_on():
		_count(about, 1)
		game._ask(what, about, surely)


func _count(about: Array, people: int) -> void:
	var bytes := var_to_bytes(about).size() + 40 # with the message's name and address
	sent += people
	sent_bytes += bytes * people
	biggest = maxi(biggest, bytes)


func _on_told(from: int, about: Array, does: StringName) -> void:
	if from == 1 and _began and game.is_on():
		call(does, about)


## What a player wants. Match has looked at the types already.
func hear(from: int, what: StringName, about: Array) -> void:
	if not leads or not _began:
		return
	if what == &"things":
		_greet(from, about[0], about[1])
		return
	var one: One = _all.get(about[0])
	if one == null or not _may(from):
		if what == &"pick":
			_say("refused", [about[0]], true, from)
		return
	match what:
		&"use": _hear_use(from, one, about[1])
		&"lean": _hear_lean(from, one, about[1], about[2], about[3])
		&"pick": _hear_pick(from, one)
		&"haul": _hear_haul(from, one)
		&"board": _hear_board(from, one, about[1], about[2])
		&"stand": _hear_stand(from, one, about[1], about[2])
		&"set_down": _hear_set_down(from, one, about[1], about[2])
		&"let_go": _hear_let_go(from, one, about[1], about[2], about[3], about[4])


func _may(id: int) -> bool:
	return not game.is_dead(id) and game.may_interact(id)


# --- every step ---

func _physics_process(delta: float) -> void:
	if not game.is_on():
		return
	_clock += delta
	_tick += 1
	if not _began:
		if _tick < 3: # Props takes everything in during the first
			return
		_begin()
	if leads:
		_lead(delta)
	else:
		_follow(delta)


func _lead(delta: float) -> void:
	for id: int in game.teams:
		if haul and haul.thing_of(id) and (game.is_dead(id) or not game.bodies.has(id)):
			_stand(id, haul.put_down_for(id))
		if id != game._me:
			_care_for(id, delta)
	if _tick % EVERY == 0:
		_send_places()
	if _resting:
		_send_rest(_resting.values())
		_resting.clear()


## What a guest's body does to things, on the host's computer.
func _care_for(id: int, delta: float) -> void:
	if game.is_dead(id) or not game.bodies.has(id):
		_pushes.erase(id)
		_apart.erase(id)
		if _hands.has(id):
			_hands[id].drop()
			_hands[id].queue_free()
			_hands.erase(id)
		return
	if not game._states.has(id) or not _may(id):
		return
	var state: PackedFloat32Array = game._states[id]
	props.kick(game._place_of(id), Vector3(state[6], 0, state[8]).limit_length(8.0))
	_let_through(id, Vector2(state[6], state[8]).length() > 0.3)
	var pushes: Dictionary = _pushes.get(id, {})
	for number: int in pushes.keys():
		var push: Array = pushes[number]
		if push[3] < _clock or not _all.has(number):
			pushes.erase(number)
			continue
		var thing: RigidBody3D = _all[number].state.thing
		if not thing.freeze:
			props.lean(thing, push[0], push[1], thing.global_position + push[2], delta)


## Guests are stopped by furniture on their own computers, and tell what they push at. Their bodies here are put where they
## say, so they would shove everything with endless force. Hence they go through what they touch while they walk; who
## stands still is solid.
func _let_through(id: int, walks: bool) -> void:
	var body := game.bodies[id] as PhysicsBody3D
	if body == null or body.collision_layer == 0:
		return
	var through: Dictionary = _apart.get_or_add(id, {})
	if not walks and through.is_empty():
		return
	_around.shape.radius = 0.42 if walks else 0.3
	_around.shape.height = 1.7
	_around.transform.origin = body.global_position + Vector3.UP * 0.95
	_around.collision_mask = 1
	_around.exclude = [body.get_rid()]
	var near := {}
	for hit: Dictionary in props.get_world_3d().direct_space_state.intersect_shape(_around, 16):
		var thing := hit.collider as RigidBody3D
		if thing == null or thing.freeze:
			continue
		near[thing] = true
		if walks and not through.has(thing):
			through[thing] = true
			body.add_collision_exception_with(thing)
	var hand: Hand = _hands.get(id)
	for thing: Variant in through.keys():
		if not is_instance_valid(thing):
			through.erase(thing)
		elif not near.has(thing):
			through.erase(thing)
			if hand == null or hand.thing != thing and not thing in hand._leaving: # else the hand sees to it
				body.remove_collision_exception_with(thing)


# --- the host says where things are ---

func _send_places() -> void:
	var data := PackedByteArray()
	var used := 0
	for state: Props.State in props._awake.values():
		var one: One = _all.get(state.number)
		if one == null:
			continue
		var place := state.thing.global_position
		var turn := state.thing.global_basis.get_rotation_quaternion()
		if place.distance_squared_to(one.told_place) < STILL * STILL and absf(turn.dot(one.told_turn)) > STILL_TURN and one.loud == 0.0:
			one.same += 1
			if one.same > REPEATS:
				continue
		else:
			one.same = 0
		if used == 0:
			data.resize(4 + MOST * RECORD)
			data.encode_float(0, _clock)
			used = 4
		_write(data, used, one.number, place, turn, one.loud)
		used += RECORD
		one.told_place = place
		one.told_turn = turn
		one.is_open = true
		one.loud = 0.0
		if used == data.size():
			_say("moved", [data], false)
			data = PackedByteArray()
			used = 0
	if used:
		data.resize(used)
		_say("moved", [data], false)


## The greatest part of the turn is left out: it follows from the other three.
static func _write(data: PackedByteArray, at: int, number: int, place: Vector3, turn: Quaternion, loud: float) -> void:
	data.encode_u16(at, number)
	data.encode_float(at + 2, place.x)
	data.encode_float(at + 6, place.y)
	data.encode_float(at + 10, place.z)
	var parts := Vector4(turn.x, turn.y, turn.z, turn.w)
	var most := parts.abs().max_axis_index()
	parts *= 32767.0 / 0.7072 * (1.0 if parts[most] >= 0 else -1.0)
	var to := at + 14
	for i in 4:
		if i != most:
			data.encode_s16(to, clampi(roundi(parts[i]), -32767, 32767))
			to += 2
	data.encode_u8(at + 20, most | clampi(roundi(loud * 4.0), 0, 63) << 2)


static func _read(data: PackedByteArray, at: int, when: float) -> Moment:
	var last := data.decode_u8(at + 20)
	var turn := Vector4.ZERO
	var from := at + 14
	for i in 4:
		if i != last & 3:
			turn[i] = data.decode_s16(from) * 0.7072 / 32767.0
			from += 2
	turn[last & 3] = sqrt(maxf(0.0, 1.0 - turn.length_squared()))
	return Moment.new(when, Vector3(data.decode_float(at + 2), data.decode_float(at + 6), data.decode_float(at + 10)), Quaternion(turn.x, turn.y, turn.z, turn.w).normalized(), (last >> 2) / 4.0)


func _send_rest(ones: Array, to := 0) -> void:
	var numbers := PackedInt32Array()
	var where := PackedFloat32Array()
	for one: One in ones:
		if not _all.has(one.number):
			continue
		var place := one.state.thing.global_position
		var turn := one.state.thing.global_basis.get_rotation_quaternion()
		if to == 0:
			if not one.is_open and place.distance_squared_to(one.told_place) < STILL * STILL and absf(turn.dot(one.told_turn)) > STILL_TURN:
				continue
			one.told_place = place
			one.told_turn = turn
			one.is_open = false
			one.same = REPEATS + 1
		numbers.append(one.number)
		where.append_array([place.x, place.y, place.z, turn.x, turn.y, turn.z, turn.w])
	if numbers or to:
		_say("rest", [_clock, numbers, where], true, to)


## A guest has given numbers too. While their map was loading they heard nothing, so they are told what has moved since.
func _greet(id: int, count: int, names: int) -> void:
	if count != _all.size() or names != _names():
		push_warning("Player %d has other things in the map: %d instead of %d" % [id, count, _all.size()])
	_send_rest(_all.values().filter(func(one: One) -> bool: return not one.state.thing.global_transform.is_equal_approx(one.state.start)), id)
	if haul:
		for by: int in haul._loads:
			_say("hauled", [number_of(haul.thing_of(by)), by], true, id)


## Differs when two maps don't have the same things.
func _names() -> int:
	var kinds: Array[String] = []
	for one: One in _all.values():
		kinds.append(one.state.kind)
	return hash(kinds)


# --- what Props tells ---

func is_loose(state: Props.State) -> bool:
	if state.number == 0: # only this computer has it
		return false
	return not state.thing.freeze or state.thing.has_meta("hauled") if leads else not _all[state.number].is_fast


func rests(state: Props.State) -> void:
	if leads and _all.has(state.number):
		_resting[state.number] = _all[state.number]


## Something new, such as a plank that was taken off a window. Only the host's computer makes those.
func came(state: Props.State) -> void:
	if not leads or not _began or state.kind == "":
		return
	_know(state)
	var at := state.thing.global_transform
	_say("came", [state.number, state.kind, at.origin, at.basis.get_rotation_quaternion()])


func gone(state: Props.State) -> void:
	if not _all.has(state.number):
		return
	_all.erase(state.number)
	_going.erase(state.number)
	_resting.erase(state.number)
	if leads and state != _breaking and state.thing.is_queued_for_deletion(): # not when the whole map is taken down
		_say("gone", [state.number])


func begin_break(state: Props.State, part: String, at: Vector3, way: Vector3) -> void:
	if leads and state.number:
		_breaking = state
		_say("broke", [state.number, part, at, way, _next])


func end_break() -> void:
	_breaking = null


func number_piece(piece: Props.State) -> void:
	if leads and _breaking or _is_replaying:
		_know(piece)


## False: it waits for the host's word.
func loosens(state: Props.State) -> bool:
	if leads and state.number:
		_say("loose", [state.number])
	return leads or state.number == 0


func was_used(state: Props.State, part: String, on: bool) -> void:
	if leads and state.number:
		_say("used", [state.number, part, on])


func want_use(state: Props.State, part: String) -> void:
	_ask(&"use", [state.number, part])


func want_lean(state: Props.State, wants: Vector3, way: Vector3, at: Vector3) -> void:
	if is_loose(state) and wants.dot(way) > 0:
		_leans[state.number] = [state.number, wants, way, at - state.thing.global_position]


func _on_bumped(thing: Node3D, _at: Vector3, speed: float) -> void:
	var one := _one_of(thing)
	if one == null:
		return
	if leads:
		one.loud = maxf(one.loud, speed)
	elif one.obeys == FLIES and one.hit < 0:
		one.hit = _clock - one.let


# --- the host hears what guests want ---

func _hear_use(from: int, one: One, part: String) -> void:
	var state := one.state
	if state.is_piece or not state.parts.has(part) or not state.parts[part].has("use"):
		return
	if props._middle(state, part).distance_to(_eye_of(from)) < Props.REACH + 0.4 + LATE:
		props.use(state.thing, part)


func _eye_of(id: int) -> Vector3:
	var high: float = game._states[id][9] if game._states.has(id) else Player.STAND_HEIGHT
	return game._place_of(id) + Vector3.UP * (high - Player.EYES_BELOW_TOP)


func _hear_lean(from: int, one: One, wants: Vector3, way: Vector3, at: Vector3) -> void:
	way.y = 0
	wants.y = 0
	if way.length() < 0.1 or at.length() > 3.0 or (one.state.thing.global_position + at).distance_to(game._place_of(from) + Vector3.UP * 0.9) > 1.4 + LATE:
		return
	if not _pushes.has(from):
		_pushes[from] = {}
	if _pushes[from].size() < 6 or _pushes[from].has(one.number):
		_pushes[from][one.number] = [wants.limit_length(7.0), way.normalized(), at, _clock + LEANS]


func _hear_pick(from: int, one: One) -> void:
	if haul and haul.thing_of(from):
		_say("refused", [one.number], true, from)
		return
	if not _hands.has(from):
		var hand := Hand.new()
		hand.name = "Hand%d" % from
		hand.game = game
		hand.id = from
		hand.world = props.world
		hand.props = props
		hand.reaches.connect(func(thing: RigidBody3D) -> void: _tell_held(thing, from, true))
		hand.let_go.connect(func(thing: RigidBody3D, _thrown: bool) -> void: _tell_held(thing, from, false))
		_hands[from] = hand
		add_child(hand)
	_hands[from].look(0.0)
	_hands[from].pick_up(one.state.thing)
	if _hands[from].thing != one.state.thing:
		_say("refused", [one.number], true, from)


func _hear_set_down(from: int, one: One, to: Vector3, turn: Quaternion) -> void:
	var hand := _hand_with(from, one)
	if hand and turn.is_finite() and turn.length() > 0.5 and to.distance_to(hand._eye().origin) < hand._reach() + 0.5:
		hand.lower(to, Basis(turn.normalized()))


## at, turn: where it was in the guest's hand. That counts if it can be true.
func _hear_let_go(from: int, one: One, at: Vector3, turn: Quaternion, speed: Vector3, spin: Vector3) -> void:
	var hand := _hand_with(from, one)
	if hand == null:
		return
	var thing := one.state.thing
	if turn.is_finite() and turn.length() > 0.5:
		var place := Transform3D(Basis(turn.normalized()), at)
		var middle := place * hand._box.get_center()
		var but: Array[RID] = [thing.get_rid()]
		var eye := hand._eye().origin
		var between := hand._see(eye, middle, but)
		if middle.distance_to(eye) < hand._reach() and at.distance_to(thing.global_position) < 1.5 \
				and not (between and (between.collider is StaticBody3D or between.collider is BreakablePanel)):
			thing.global_transform = place
	var own: PackedFloat32Array = game._states.get(from, PackedFloat32Array())
	var most := clampf(sqrt(2.0 * Carry.THROW_WORK / thing.mass), Carry.THROW_SPEED.x, Carry.THROW_SPEED.y) + 4.0 + (Vector3(own[6], own[7], own[8]).limit_length(8.0).length() if own else 0.0)
	thing.linear_velocity = speed.limit_length(most)
	thing.angular_velocity = spin.limit_length(12.0)
	one.state.speed = thing.linear_velocity # letting go is no knock
	hand.drop()


func _hand_with(id: int, one: One) -> Hand:
	var hand: Hand = _hands.get(id)
	if hand == null or hand.thing != one.state.thing:
		return null
	if hand._doing == Carry.REACHING: # the guest's was quicker, for messages don't all take equally long
		hand._grab()
	return hand


func _tell_held(thing: RigidBody3D, by: int, holds: bool) -> void:
	var one := _one_of(thing)
	if one:
		one.is_open = true # so they are told where it comes to rest
		_say("held", [one.number, by, holds, _clock])


# --- furniture, in both hands ---

func want_haul(thing: RigidBody3D) -> void:
	_ask_or_hear(&"haul", [number_of(thing)])


func want_board(thing: RigidBody3D, eye: Vector3, ahead: Vector3) -> void:
	_ask_or_hear(&"board", [number_of(thing), eye, ahead])


func _hear_board(from: int, one: One, eye: Vector3, ahead: Vector3) -> void:
	var thing := one.state.thing
	var hand: Carry = carry if from == game._me else _hands.get(from)
	if hand == null or hand.thing != thing or not Windows.is_plank(thing, props):
		return
	if eye.distance_to(_eye_of(from)) > LATE + 0.4 or ahead.length() < 0.5:
		return
	var windows := game.get_node_or_null("../Windows") as Windows
	if windows == null:
		return
	var offer := windows.in_reach(eye, ahead.normalized(), true, thing)
	if offer and windows.nail_up(offer.window, offer.place):
		_say("boarded", [offer.window.number, offer.place])
		props._remove(one.state)


func _on_boarded(about: Array) -> void:
	var windows := game.get_node_or_null("../Windows") as Windows
	if windows and about[0] >= 0 and about[0] < windows.all().size():
		windows.nail_up(windows.all()[about[0]], about[1])


func want_place(thing: RigidBody3D, at: Transform3D) -> void:
	_ask_or_hear(&"stand", [number_of(thing), at.origin, at.basis.get_rotation_quaternion()])


func _ask_or_hear(what: StringName, about: Array) -> void:
	_ask(what, about) # Match brings the host's own wishes here too


func _hear_haul(from: int, one: One) -> void:
	var thing := one.state.thing
	var hand: Hand = _hands.get(from)
	if haul == null or haul.thing_of(from) or hand and hand.is_busy() or not haul.can_take(thing):
		return
	var eye := _eye_of(from)
	var near := (thing.global_transform * Carry.box_of(thing)).grow(0.05)
	if eye.distance_to(eye.clamp(near.position, near.end)) > Props.REACH + LATE:
		return
	_say("hauled", [one.number, from])
	haul.begin(from, thing)


## It goes only where it can really stand. Otherwise nothing happens, and they go on carrying it.
func _hear_stand(from: int, one: One, at: Vector3, turn: Quaternion) -> void:
	var thing := one.state.thing
	if haul == null or haul.thing_of(from) != thing or not turn.is_finite() or turn.length() < 0.5:
		return
	var to := Transform3D(Basis(turn.normalized()), at)
	var eye := _eye_of(from)
	var far := to * Haul.middle_of(thing)
	var but: Array[RID] = [thing.get_rid()]
	var body := (haul.player if from == game._me else game.bodies.get(from)) as CollisionObject3D
	if body: # they have moved on since, and their own computer has looked
		but.append(body.get_rid())
	if far.distance_to(eye) < Haul.REACH + Carry.box_of(thing).size.length() + LATE and haul.can_stand(thing, to, but, eye, Haul.SLACK * 2):
		_stand(from, to)


func _stand(id: int, to: Transform3D) -> void:
	var one := _one_of(haul.thing_of(id))
	_say("stood", [one.number, id, to.origin, to.basis.get_rotation_quaternion()])
	one.is_open = true # so they are told where it comes to rest
	one.same = 0
	haul.finish(id, to)


## What Haul does sounds everywhere by itself.
func hush(thing: RigidBody3D) -> void:
	var one := _one_of(thing)
	if one:
		one.loud = 0.0


func _on_hauled(about: Array) -> void:
	var one: One = _all.get(about[0])
	if one == null or haul == null:
		return
	one.is_hauled = true
	_still(one)
	haul.begin(about[1], one.state.thing)


func _on_stood(about: Array) -> void:
	var one: One = _all.get(about[0])
	if one == null or haul == null:
		return
	_still(one)
	one.is_hauled = false
	haul.finish(about[1], Transform3D(Basis(about[3]), about[2]))


func _still(one: One) -> void:
	one.obeys = FOLLOWS
	one.way.clear()
	one.off = Vector3.ZERO
	one.off_turn = Quaternion()
	one.is_starved = false
	_going.erase(one.number)


# --- my own hand ---

func _on_reaches(thing: RigidBody3D) -> void:
	var one := _one_of(thing)
	if one == null:
		return
	if leads:
		_tell_held(thing, game._me, true)
	else:
		one.waits += 1
		_ask(&"pick", [one.number])


func _on_picked_up(thing: RigidBody3D) -> void:
	var one := _one_of(thing)
	if leads or one == null:
		return
	one.obeys = HELD
	one.freed = INF
	thing.freeze = false
	thing.sleeping = false
	props._note_awake(one.state)


func _on_lowers(thing: RigidBody3D, to: Vector3, turn: Basis) -> void:
	if not leads and _one_of(thing):
		_ask(&"set_down", [number_of(thing), to, turn.get_rotation_quaternion()])


func _on_let_go(thing: RigidBody3D, _thrown: bool) -> void:
	var one := _one_of(thing)
	if one == null or thing.is_queued_for_deletion():
		return
	if leads:
		_tell_held(thing, game._me, false)
		return
	if one.obeys == HELD:
		one.obeys = FLIES
		one.let = _clock
		one.freed = INF
		one.hit = -1.0
		_going[one.number] = one
	if _is_told:
		_obey(one)
	else:
		_ask(&"let_go", [one.number, thing.global_position, thing.global_basis.get_rotation_quaternion(), thing.linear_velocity, thing.angular_velocity])


## The host says that I don't have it.
func _lose(one: One) -> void:
	_is_told = true
	carry.drop()
	_is_told = false


# --- a guest shows what the host says ---

func _follow(delta: float) -> void:
	_ask_wait -= delta
	if not _is_known and _ask_wait <= 0:
		_ask_wait = ASK_AGAIN
		_ask(&"things", [_all.size(), _names()])
	if _leans and _tick % EVERY == 0:
		for lean: Array in _leans.values():
			_ask(&"lean", lean, false)
		_leans.clear()
	if _going.is_empty():
		return
	_late = move_toward(_late, _late_goal, DRIFT * delta)
	var now := _showing()
	for one: One in _going.values():
		_move_on(one, now, delta)


## On the host's clock.
func _showing() -> float:
	return _clock - _late


## Only one in ten messages may come too late to be shown on time.
func _hear_clock(when: float) -> void:
	if _clock - _heard > 1.0: # clocks don't run equally fast for long
		_lags.clear()
	_heard = _clock
	_lags.append(_clock - when)
	if _lags.size() > LAGS:
		_lags.pop_front()
	var all := _lags.duplicate()
	all.sort()
	_late_goal = all[all.size() * 9 / 10] + DELAY
	if all.size() == 1 or absf(_late_goal - _late) > 0.25:
		_late = _late_goal


func _move_on(one: One, now: float, delta: float) -> void:
	while one.way.size() > 1 and one.way[1].at <= now:
		one.way.pop_front()
		if one.way[0].loud > 0 and one.obeys == FOLLOWS:
			props.bumped.emit(one.state.thing, one.state.thing.global_position, one.way[0].loud)
			if one.way.is_empty(): # it is gone
				return
	if one.obeys == HELD:
		return
	if one.way.size() == 1 and one.obeys == FOLLOWS and not one.way[0].last and now > one.way[0].at:
		one.is_starved = true
	if one.obeys == FLIES:
		if now < one.freed or not (now > one.freed + LONGEST_FLIGHT or one.hit >= 0 and now > one.freed + one.hit or _is_near(one, now)):
			return
		_obey(one)
	if one.way.is_empty():
		_going.erase(one.number)
		return
	var easing := exp(-GENTLE * delta)
	one.off *= easing
	one.off_turn = Quaternion().slerp(one.off_turn, easing)
	if one.off.length_squared() < 1e-6 and absf(one.off_turn.w) > 0.999999:
		one.off = Vector3.ZERO
		one.off_turn = Quaternion()
	var at := _place_at(one, now)
	at = Transform3D(at.basis * Basis(one.off_turn), at.origin + one.off)
	if at != one.state.thing.global_transform:
		one.state.thing.global_transform = at
		props.show_moved(one.state)
	if one.way.size() == 1 and now >= one.way[0].at and one.off == Vector3.ZERO and one.off_turn == Quaternion() and (one.way[0].last or now > one.way[0].at + 1.0):
		one.way.clear()
		one.is_starved = false
		_going.erase(one.number)


func _place_at(one: One, now: float) -> Transform3D:
	var a := one.way[0]
	if one.way.size() == 1 or now <= a.at:
		return Transform3D(Basis(a.turn), a.place)
	var b := one.way[1]
	var share := clampf((now - a.at) / (b.at - a.at), 0.0, 1.0)
	return Transform3D(Basis(a.turn.slerp(b.turn, share)), a.place.lerp(b.place, share))


func _is_near(one: One, now: float) -> bool:
	return not one.way.is_empty() and one.way[-1].at >= one.freed and _place_at(one, now).origin.distance_to(one.state.thing.global_position) < CAUGHT_UP


## From where it is now, softly, to where the host has it.
func _obey(one: One) -> void:
	one.obeys = FOLLOWS
	one.freed = INF
	_freeze(one)
	_going[one.number] = one
	if one.way:
		_ease(one)


func _ease(one: One) -> void:
	var goal := _place_at(one, _showing())
	one.off = one.state.thing.global_position - goal.origin
	one.off_turn = (goal.basis.get_rotation_quaternion().inverse() * one.state.thing.global_basis.get_rotation_quaternion()).normalized()
	if one.off_turn.w < 0:
		one.off_turn = -one.off_turn
	one.is_starved = false


func _add(number: int, moment: Moment) -> void:
	var one: One = _all.get(number)
	if one == null or one.is_hauled or not moment.place.is_finite() or one.way and moment.at < one.way[-1].at:
		return
	if one.way and moment.at == one.way[-1].at:
		moment.loud = maxf(moment.loud, one.way.pop_back().loud)
	if one.way.is_empty() and one.obeys == FOLLOWS: # it stood here until now
		var thing := one.state.thing
		one.way.append(Moment.new(moment.at - EVERY / float(Engine.physics_ticks_per_second), thing.global_position, thing.global_basis.get_rotation_quaternion()))
	one.way.append(moment)
	_going[number] = one
	if one.is_starved: # not all at once where it should have been by now
		_ease(one)


func _on_moved(about: Array) -> void:
	var data: PackedByteArray = about[0]
	var when := data.decode_float(0)
	_hear_clock(when)
	for at in range(4, data.size() - RECORD + 1, RECORD):
		_add(data.decode_u16(at), _read(data, at, when))


func _on_rest(about: Array) -> void:
	_is_known = true
	if _lags.is_empty():
		_hear_clock(about[0])
	var numbers: PackedInt32Array = about[1]
	var where: PackedFloat32Array = about[2]
	for i in numbers.size():
		var k := i * 7
		_add(numbers[i], Moment.new(about[0], Vector3(where[k], where[k + 1], where[k + 2]), Quaternion(where[k + 3], where[k + 4], where[k + 5], where[k + 6]).normalized(), 0.0, true))


func _on_used(about: Array) -> void:
	var one: One = _all.get(about[0])
	if one and one.state.parts.has(about[1]):
		props.switch(one.state, about[1], about[2])


func _on_broke(about: Array) -> void:
	var one: One = _all.get(about[0])
	_next = about[4]
	if one and (about[1] == "" or one.state.parts.has(about[1])):
		_is_replaying = true
		props._break(one.state, about[1], about[2], about[3])
		_is_replaying = false


func _on_loose(about: Array) -> void:
	var one: One = _all.get(about[0])
	if one and one.is_fast:
		one.is_fast = false
		_freeze(one)
		props._leave_baked_light(one.state)


func _on_gone(about: Array) -> void:
	if _all.has(about[0]):
		props._remove(_all[about[0]].state)


func _on_came(about: Array) -> void:
	var thing := Furniture.make(about[1]) as RigidBody3D
	props.world.add_child(thing)
	thing.global_transform = Transform3D(Basis(about[3]), about[2])
	props.adopt(thing)
	_next = about[0]
	_know(props.state_of(thing))


func _on_held(about: Array) -> void:
	var one: One = _all.get(about[0])
	if one == null:
		return
	var thing := one.state.thing
	var is_mine := carry.thing == thing
	if about[1] == game._me:
		if about[2]:
			one.waits -= 1
		else:
			one.freed = about[3]
			if is_mine and one.waits == 0:
				_lose(one)
	elif about[2]:
		if is_mine:
			_lose(one)
		thing.set_meta("held", true)
	elif not is_mine:
		thing.remove_meta("held")


func _on_refused(about: Array) -> void:
	var one: One = _all.get(about[0])
	if one == null:
		return
	one.waits -= 1
	if one.waits > 0:
		return
	if carry.thing == one.state.thing:
		_lose(one)
	elif one.obeys == FLIES and one.freed == INF:
		_obey(one)


## Match tells which way a door goes, but not when somebody stands in it.
func _on_door(about: Array) -> void:
	var door := game.world.panel_by_number(about[0])
	if door:
		game.world.set_door(door, about[2], about[3])
		game.world.hold_door(door, about[1])

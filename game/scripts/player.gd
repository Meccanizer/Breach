class_name Player
extends CharacterBody3D
## First-person movement: run, sprint, jump, climb over things, quiet walk, crouch, lie down and crawl, lean, look around.
## The view bobs with every step.

signal pushes_glass(pane: BreakablePanel, at: Vector3, way: Vector3) ## walks or climbs against a window. way: level, where to
signal vaulted(ledge: Dictionary) ## starts to climb, see Vault.find
signal climbs_through(panels: Array) ## is right in a window now and pushes out what is left of these

const SPRINT := 1.4 ## times as fast as running; forward only, with nothing else to do for the hands
const WALK := 2.5
const CROUCH := 2.0
const CRAWL := 0.9
const STAND_HEIGHT := 1.8
const CROUCH_HEIGHT := 0.9 ## fits a 1 m crawl hole
const PRONE_HEIGHT := 0.6
const CROUCH_TIME := 0.3 ## seconds
const PRONE_TIME := 0.55 ## from a crouch
const EYES_FOLLOW := 20.0 ## how closely the eyes follow the body down and up, per second
const LEGS := Vector2(0.4, 1.55) ## meters behind the head where they begin and end when lying
const LEGS_THICK := 0.16
const MOST_TWIST := 0.8 ## radians between where one looks and how the legs lie
const LEGS_TURN := 4.0 ## radians per second they follow
const LYING_LOOK := Vector2(-0.6, 0.8) ## how far down and up one can look then
const LEAN_OUT := [0.36, 0.3, 0.24] ## meters the head goes to the side: standing, crouched, lying
const LEAN_DOWN := 0.05
const LEAN_ROLL := 0.24 ## radians
const LEAN_FOLLOW := 15.0
const HEAD_ROOM := 0.16 ## meters kept free around the head when it leans out
const EYES_BELOW_TOP := 0.2
const STEP := 0.15 ## torn edges up to this high don't catch your feet
const GRAVITY := 14.0
const ACCELERATION := 45.0
const AIR_ACCELERATION := 9.0 ## little say over where you go once you're off the ground
const JUMP_HEIGHT := 0.75 ## onto a crate or a window sill
const LANDING := 0.25 ## seconds of slower steps after a jump, so hopping around doesn't pay
const MOUSE_TURN := 0.0022
const STEP_LENGTHS := [Vector2(0, 0.6), Vector2(2.0, 0.8), Vector2(4.5, 1.6), Vector2(6.3, 2.05)] ## meters per step, by speed
const BOB := [Vector2(0, 0), Vector2(2.5, 0.013), Vector2(4.5, 0.028), Vector2(6.3, 0.046)] ## how far the eyes rise and fall, by speed
const SWAY := 0.6 ## and go from side to side, compared with that
const ROLL := 0.24 ## radians the head tilts per meter of bobbing
const DIP := 0.022 ## how hard a landing pushes the head down, per m/s of falling
const DIP_SPRING := 15.0
const STUMBLE := 0.2 ## seconds without ground under the feet until it counts as being in the air
const CLIMB := 14.0 ## how fast the eyes catch up with the feet on stairs, per second
const MOST_CLIMB := 0.2 ## meters they may be behind
const PULL_UP := Vector2(0.2, 0.2) ## seconds to get up onto a ledge: always, and more per meter
const ACROSS := 2.7 ## m/s over it
const LEAN := 0.07 ## radians the head tilts towards the hand on the ledge

@export var use_keyboard := true

var move_input := Vector2.ZERO ## x right, y forward
var scouting := false
var held := false ## the round doesn't let anyone go yet; looking around is fine
var wants_walk := false
var wants_sprint := false
var hands_busy := false ## shooting, aiming or reloading
var hands_full := false ## nothing is left to climb with
var wants_crouch := false
var wants_prone := false
var wants_lean := 0.0 ## -1 to the left, 1 to the right
var run_speed := 4.5 ## depends on the gun in hand
var slowed := 1.0 ## share of the usual speed, below 1 while aiming
var steady := 0.0 ## 1 holds the view nearly still, for aiming
var steps := 0.0 ## taken so far; feet touch the ground at whole numbers

var _pitch := 0.0
var _height := STAND_HEIGHT
var _low := 0.0 ## 0 standing, 1 crouched, 2 lying
var _eyes := STAND_HEIGHT ## follows the height softly
var _eyes_speed := 0.0
var _legs_way := 0.0 ## the direction one lies in, like rotation.y
var _side := 0.0 ## how far one leans: -1 to the left, 1 to the right
var _side_speed := 0.0
var _side_goal := 0.0
var _landing := 0.0
var _falling := 0.0 ## how fast, in the last step
var _bob := 0.0 ## meters
var _dip := 0.0 ## of the head after a landing, in meters
var _dip_speed := 0.0
var _air := 0.0 ## seconds without ground under the feet
var _climb := 0.0 ## meters the eyes are still below or above where they belong
var _moved := Vector3.ZERO ## in the last fixed step
var _since_step := 0.0 ## seconds
var _vault := {} ## what I climb over right now, see Vault.find
var _vault_time := 0.0
var _lean := 0.0 ## radians
var _vault_from := Vector3.ZERO
var _wants_mouse := false ## the game or spectator camera owns the pointer, not a menu

## How the hands' work turns the head, in radians: a reload draws the eyes along a little.
var view_shake := Vector3.ZERO ## temporary radians, composed with looking, leaning and recoil
var nod := Vector3.ZERO

@onready var camera: Camera3D = $Camera
@onready var _shape: CollisionShape3D = $Shape


func _ready() -> void:
	add_to_group(&"players")
	floor_snap_length = 0.2
	platform_floor_layers = 0 # whatever rolls underfoot carries or throws nobody
	if use_keyboard:
		Settings.reset_stances()
		get_window().focus_exited.connect(_lose_focus)
		get_window().focus_entered.connect(_restore_mouse)
		hold_mouse()


func aim_dir() -> Vector3:
	return -camera.global_basis.z


## Up is positive, in radians.
func tilt() -> float:
	return _pitch


## From the feet to the top of the head.
func height() -> float:
	return _height


func is_crouched() -> bool:
	return _height < STAND_HEIGHT


## On the ground, or on the way there or back.
func is_prone() -> bool:
	return _low > 1.0


## Just lying down or getting up: the hands are needed for that.
func is_changing() -> bool:
	return _low > 1.0 and _low < 2.0


## How far one leans now, -1 to 1.
func leaning() -> float:
	return _side


## The direction the body lies in, like rotation.y. Standing it is the same as that.
func lies_toward() -> float:
	return _legs_way if is_prone() else rotation.y


func is_sprinting() -> bool:
	return wants_sprint and not held and move_input.y > 0.5 and not (hands_busy or is_crouched() or wants_crouch or wants_walk)


## Really in the air, not just between two steps of a staircase.
func is_in_air() -> bool:
	return _air >= STUMBLE


func jump() -> void:
	if is_on_floor() and not is_crouched() and not held:
		velocity.y = sqrt(2.0 * GRAVITY * JUMP_HEIGHT)
		_air = STUMBLE


## What one could climb over from here, see Vault.find.
func find_ledge() -> Dictionary:
	return Vault.find(self) if is_on_floor() and _vault.is_empty() and not held and not scouting and not is_prone() else {}


func is_vaulting() -> bool:
	return not _vault.is_empty()


## How fast the body really moves, also while it climbs.
func pace() -> Vector3:
	return _moved * Engine.physics_ticks_per_second if _vault else velocity


## Climbs over what is right ahead, or jumps if there is nothing. True if it climbs.
func leap() -> bool:
	if free_flight or held or not _vault.is_empty():
		return false
	if wants_prone or is_prone():
		wants_prone = false
		return false
	var ledge := {} if hands_full else find_ledge()
	if ledge.is_empty() or ledge.has("smash"):
		jump()
		return false
	_vault = ledge
	_vault_time = 0.0
	_vault_from = global_position
	velocity = Vector3.ZERO
	vaulted.emit(ledge)
	return true


## Up with a hand on the ledge, then across with the knees drawn up. Nothing can be in the way: Vault has looked.
func _climb_on(delta: float) -> void:
	var before := global_position
	var up: Vector3 = _vault.up
	var end: Vector3 = _vault.end
	var rises: float = PULL_UP.x + PULL_UP.y * _vault.rise
	var starts := rises * 0.6
	var crosses := up.distance_to(end) / ACROSS
	var was := _vault_time
	_vault_time += delta
	var high := 1.0 - (1.0 - minf(_vault_time / rises, 1.0)) ** 2
	var along := clampf((_vault_time - starts) / crosses, 0.0, 1.0)
	along = lerpf(along, smoothstep(0.0, 1.0, along), 0.5)
	global_position = _vault_from.lerp(up, high) + (end - up) * along
	_moved = global_position - before
	velocity = Vector3.ZERO
	_air = 0.0
	if _vault_time >= starts and was < starts and _vault.through:
		climbs_through.emit(_vault.through)
	if along >= 1.0:
		velocity = _vault.way * (ACROSS * 0.8 if _vault.over else 0.5)
		_vault = {}


## Turns by these angles in radians: left is positive, up is positive.
func look(turn: float, tilt: float) -> void:
	if is_prone(): # no further than the back bends; the legs follow, see _drag_legs
		var twist := angle_difference(_legs_way, rotation.y)
		turn = clampf(turn, minf(-MOST_TWIST - twist, 0.0), maxf(MOST_TWIST - twist, 0.0))
	rotate_y(turn)
	_pitch = clampf(_pitch + tilt, minf(LYING_LOOK.x if is_prone() else -1.55, _pitch), maxf(LYING_LOOK.y if is_prone() else 1.55, _pitch))
	camera.rotation.x = _pitch


func _mouse_look(event: InputEventMouseMotion) -> void:
	# screen_relative is raw displacement, independent of HUD stretch and frame time.
	var speed := MOUSE_TURN * Settings.sensitivity * lerpf(1.0, Settings.ads_multiplier, steady)
	var motion := event.screen_relative * speed
	look(-motion.x, motion.y if Settings.invert_y else -motion.y)


func _unhandled_input(event: InputEvent) -> void:
	if not use_keyboard or Settings.visible:
		return
	if event is InputEventMouse and not _wants_mouse:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_mouse_look(event)
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
			return
		hold_mouse()
		get_viewport().set_input_as_handled() # this click only takes the mouse back
	elif (event is InputEventKey or event is InputEventMouseButton) and event.is_pressed() and not event.is_echo() and Settings.action_for(event) == KEY_SPACE:
		leap()


func hold_mouse() -> void:
	_wants_mouse = true
	_restore_mouse()


func release_mouse() -> void:
	_wants_mouse = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _lose_focus() -> void:
	Settings.reset_stances()
	if _wants_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Focus can return during a different round, while loading, or with Esc still open.
## This only restores camera input. Match and WarmUp own the keyboard and phase locks.
func _restore_mouse() -> void:
	if _wants_mouse and is_inside_tree() and get_window().has_focus() and not OS.has_environment("BREACH_QUIET"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(delta: float) -> void:
	_since_step = clampf(_since_step + delta, 0.0, 1.0 / Engine.physics_ticks_per_second)
	var speed := Vector2(velocity.x, velocity.z).length() if not is_in_air() else 0.0
	if speed > 0.1:
		steps += speed * delta / _at_speed(STEP_LENGTHS, speed)
	else:
		_bob = move_toward(_bob, 0, delta * 0.1)
	_bob = lerpf(_bob, _at_speed(BOB, speed) * lerpf(1.0, 0.12, steady), 1.0 - exp(-9.0 * delta))
	_dip_speed += (-_dip * DIP_SPRING * DIP_SPRING - _dip_speed * DIP_SPRING * 1.3) * delta
	_dip += _dip_speed * delta
	_climb *= exp(-CLIMB * delta)
	_lean = lerpf(_lean, LEAN if _vault else 0.0, 1.0 - exp(-9.0 * delta))
	var eyes := _spring(_eyes, _eyes_speed, _height, EYES_FOLLOW, delta)
	_eyes = eyes.x
	_eyes_speed = eyes.y
	var side := _spring(_side, _side_speed, _side_goal, LEAN_FOLLOW, delta)
	_side = side.x
	_side_speed = side.y
	_move_eyes()


## One step towards a goal that starts and ends softly, however long the step is. Returns the new place and speed.
static func _spring(at: float, speed: float, goal: float, stiff: float, delta: float) -> Vector2:
	var off := at - goal
	var push := (speed + stiff * off) * delta
	var fades := exp(-stiff * delta)
	return Vector2(goal + (off + push) * fades, (speed - stiff * push) * fades)


## Down when a foot takes the weight, up in between, and over to the side of that foot. Only the head's place and roll
## change, never where it looks, so bobbing can't spoil anyone's aim.
func _move_eyes() -> void:
	var step := steps * PI
	var up := -0.5 * cos(step * 2.0) + 0.08 * sin(step * 4.0) # a round curve, a bit quicker down than up
	camera.position = Vector3(cos(step) * _bob * SWAY + _side * _lean_out(), _eyes - EYES_BELOW_TOP + up * _bob + _dip + _climb - absf(_side) * LEAN_DOWN * clampf(2.0 - _low, 0.0, 1.0), 0)
	# the body moves in fixed steps; the eyes glide from one to the next, or fast screens would show the steps
	var late := 1.0 - _since_step * Engine.physics_ticks_per_second
	camera.position -= global_basis.inverse() * _moved * late
	camera.rotation = Vector3(_pitch + nod.x, nod.y, nod.z + _lean - _side * LEAN_ROLL - cos(step) * _bob * ROLL) + view_shake


## Meters per step at this speed.
static func step_length(speed: float) -> float:
	return _at_speed(STEP_LENGTHS, speed)


static func _at_speed(table: Array, speed: float) -> float:
	for i in range(1, table.size()):
		if speed <= table[i].x:
			return lerpf(table[i - 1].y, table[i].y, inverse_lerp(table[i - 1].x, table[i].x, speed))
	return table[-1].y


func blast_push(kick: Vector3) -> void:
	_vault.clear()
	velocity += kick


var free_flight := false

func _physics_process(delta: float) -> void:
	if use_keyboard:
		_read_keys()
	if free_flight:
		var rise := float(Settings.pressed(KEY_SPACE)) - float(wants_crouch) if use_keyboard else 0.0
		var heading := camera.global_basis * Vector3(move_input.x, 0, -move_input.y)
		velocity = (heading + Vector3.UP * rise).limit_length() * (14.0 if wants_sprint else 5.0)
		global_position += velocity * delta
		_falling = 0
		return
	_change_height(delta)
	_find_lean()
	if _vault:
		_climb_on(delta)
		_since_step -= delta
		return
	var grounded := is_on_floor()
	if grounded and _falling > 2.5: # a jump or a drop, not a small ledge
		_landing = LANDING
		_dip_speed = -minf(_falling, 9.0) * DIP * DIP_SPRING
	_falling = 0.0 if grounded else -velocity.y
	_landing -= delta
	var speed := CRAWL * (0.4 if is_changing() else 1.0) if is_prone() else CROUCH if is_crouched() else (WALK if wants_walk else (run_speed * SPRINT if is_sprinting() else run_speed))
	speed *= slowed * (0.6 if _landing > 0 else 1.0)
	var input := move_input.limit_length() if not held else Vector2.ZERO
	var target := (global_basis * Vector3(input.x, 0, -input.y)) * speed
	var change := (ACCELERATION if grounded else AIR_ACCELERATION) * delta
	velocity.x = move_toward(velocity.x, target.x, change)
	velocity.z = move_toward(velocity.z, target.z, change)
	velocity.y -= GRAVITY * delta
	var before := global_position
	_step_up(delta)
	move_and_slide()
	if is_prone():
		_drag_legs(before, delta)
	_moved = global_position - before
	if input != Vector2.ZERO and not scouting:
		_push_glass()
	_air = 0.0 if is_on_floor() else _air + delta
	if (grounded and is_on_floor()) or (_moved.y > 0 and velocity.y <= 0): # stairs and ledges: the feet hop, the eyes follow softly
		_climb = clampf(_climb - _moved.y, -MOST_CLIMB, MOST_CLIMB)
		_moved.y = 0
	_since_step -= delta


func _push_glass() -> void:
	for i in get_slide_collision_count():
		var hit := get_slide_collision(i)
		var pane := hit.get_collider() as BreakablePanel
		if pane and pane.panel_material == Kit.GLASS and pane.hinge == 0:
			var way := pane.global_basis.z * (1.0 if (pane.global_position - global_position).dot(pane.global_basis.z) > 0 else -1.0)
			pushes_glass.emit(pane, hit.get_position(), way)
			return


func _read_keys() -> void:
	var held := func(key: Key) -> float: return 1.0 if Settings.pressed(key) else 0.0
	move_input = Vector2(held.call(KEY_D) - held.call(KEY_A), held.call(KEY_W) - held.call(KEY_S))
	wants_sprint = Settings.pressed(KEY_SHIFT)
	wants_walk = Settings.pressed(KEY_ALT)
	wants_crouch = Settings.crouch_pressed()


func _change_height(delta: float) -> void:
	if wants_prone and (is_in_air() or _vault or _low <= 1.0 and not _find_room_to_lie()):
		wants_prone = false
	var goal := 2.0 if wants_prone else 1.0 if wants_crouch or _vault else 0.0
	if goal < 1.0 and _low > 0.0 and not _has_room(STAND_HEIGHT):
		goal = minf(_low, 1.0)
	if goal < 2.0 and _low > 1.0 and not _has_room(CROUCH_HEIGHT):
		goal = 2.0 if _low > 1.5 else _low
	if goal == _low:
		return
	_low = move_toward(_low, goal, delta / (PRONE_TIME if _low > 1.0 or _low == 1.0 and goal > 1.0 else CROUCH_TIME))
	_height = lerpf(STAND_HEIGHT, CROUCH_HEIGHT, _low) if _low <= 1.0 else lerpf(CROUCH_HEIGHT, PRONE_HEIGHT, _low - 1.0)
	_shape.shape.height = _height
	_shape.position.y = _height / 2


## Check after physics has registered the randomized furniture and other players.
func clear_spawn() -> void:
	var origin := global_position
	var space := get_world_3d().direct_space_state
	var body := CapsuleShape3D.new()
	body.radius = _shape.shape.radius + 0.025
	body.height = STAND_HEIGHT
	for ring in range(0, 9):
		for step in maxi(1, ring * 8):
			var offset := Vector3.RIGHT.rotated(Vector3.UP, TAU * step / maxi(1, ring * 8)) * ring * 0.35
			var at := origin + offset
			var floor_ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.25, at + Vector3.DOWN * 0.45, collision_mask, [get_rid()])
			var floor_hit := space.intersect_ray(floor_ray)
			if not floor_hit or floor_hit.normal.y < 0.85:
				continue
			at = floor_hit.position + Vector3.UP * 0.04
			if not _is_free(body, Transform3D(Basis.IDENTITY, at + Vector3.UP * STAND_HEIGHT / 2)):
				continue
			if ring > 0 and space.intersect_ray(PhysicsRayQueryParameters3D.create(origin + Vector3.UP, at + Vector3.UP, collision_mask, [get_rid()])):
				continue
			global_position = at
			velocity = Vector3.ZERO
			return


func _has_room(high: float) -> bool:
	var body := CapsuleShape3D.new()
	body.radius = _shape.shape.radius - 0.02
	body.height = high - 0.04
	return _is_free(body, Transform3D(Basis.IDENTITY, global_position + Vector3.UP * (high / 2 + 0.02)))


func _is_free(shape: Shape3D, at: Transform3D) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform = at
	query.collision_mask = collision_mask
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


## The direction to lie in that is nearest to where one looks and has room for the legs.
func _find_room_to_lie() -> bool:
	for off: float in [0.0, 0.25, -0.25, 0.5, -0.5, 0.75, -0.75]:
		if _legs_fit(rotation.y + off):
			_legs_way = wrapf(rotation.y + off, -PI, PI)
			return true
	return false


func _legs_fit(way: float) -> bool:
	var legs := CapsuleShape3D.new()
	legs.radius = LEGS_THICK
	legs.height = LEGS.y - LEGS.x
	var back := Basis(Vector3.UP, way).z
	if is_on_floor(): # on a ramp they lie along it
		back = back.slide(get_floor_normal()).normalized()
	var turn := Basis(back.cross(Vector3.UP).normalized(), back, back.cross(Vector3.UP).normalized().cross(back))
	return _is_free(legs, Transform3D(turn, global_position + Vector3.UP * (LEGS_THICK + 0.06) + back * (LEGS.x + LEGS.y) / 2))


## The legs come along behind like a trailer and turn towards where one looks, unless something is in their way there.
## Crawling back or sideways ends where they meet something.
func _drag_legs(before: Vector3, delta: float) -> void:
	var gone := global_position - before
	gone.y = 0
	var ahead := gone.dot(-Basis(Vector3.UP, _legs_way).z)
	if gone.length() > 0.0001:
		var way := _legs_way
		if ahead > 0.0:
			var to_feet := Basis(Vector3.UP, _legs_way).z * LEGS.y - gone
			way = atan2(to_feet.x, to_feet.z)
		if _legs_fit(way):
			_legs_way = way
		elif ahead < gone.length() * 0.3:
			var here := global_position
			global_position = before
			if _legs_fit(_legs_way):
				velocity = Vector3(0, velocity.y, 0)
			else: # they are in something already: then it doesn't hold anybody
				global_position = here
	var twist := angle_difference(_legs_way, rotation.y)
	var eager := 0.15 if gone.length() > 0.004 else MOST_TWIST * 0.6
	if absf(twist) > eager:
		var turned := wrapf(_legs_way + signf(twist) * minf(absf(twist) - eager, LEGS_TURN * delta), -PI, PI)
		if _legs_fit(turned):
			_legs_way = turned


func _lean_out() -> float:
	return lerpf(LEAN_OUT[0], LEAN_OUT[1], _low) if _low <= 1.0 else lerpf(LEAN_OUT[1], LEAN_OUT[2], _low - 1.0)


## As far as there is room for the head.
func _find_lean() -> void:
	_side_goal = 0.0
	if wants_lean == 0.0 or is_sprinting() or _vault or is_in_air():
		return
	var head := PhysicsShapeQueryParameters3D.new()
	head.shape = SphereShape3D.new()
	(head.shape as SphereShape3D).radius = HEAD_ROOM
	head.collision_mask = collision_mask
	head.exclude = [get_rid()]
	head.transform = Transform3D(Basis.IDENTITY, global_position + Vector3.UP * (_height - EYES_BELOW_TOP))
	head.motion = global_basis.x * signf(wants_lean) * _lean_out()
	_side_goal = clampf(wants_lean, -1.0, 1.0) * get_world_3d().direct_space_state.cast_motion(head)[0]


## Lifts the player over a small ledge when the way is blocked at foot height but free just above it.
func _step_up(delta: float) -> void:
	var forward := Vector3(velocity.x, 0, velocity.z) * delta
	if not is_on_floor() or forward.length_squared() < 1e-6:
		return
	# look a little further than one frame, so the rounded feet don't ride up the edge
	var ahead := forward.normalized() * maxf(forward.length(), 0.08)
	if not test_move(global_transform, ahead):
		return
	var lifted := global_transform.translated(Vector3.UP * STEP)
	if test_move(global_transform, Vector3.UP * STEP) or test_move(lifted, ahead):
		return
	global_position.y += STEP

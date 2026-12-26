class_name Avatar
extends CharacterBody3D
## Another player, as everybody else sees them. The network hands it states; it shows them a moment later, so that uneven
## delays don't show. On the host it also tells the core where the body is, from the newest state.

const DELAY := 0.1 ## seconds between the fastest message and the picture
const CARRY := 0.3 ## seconds it goes on without news, ever slower
const SNAP := 3.0 ## meters; less than that is always walked
const CATCH_UP := 9.0 ## how fast a wrong guess is made good, per second
const DRIFT := 0.08 ## how much faster or slower time may pass to follow the network
const LAGS := 45 ## messages over which the shortest delay is looked for
const STAND := Player.STAND_HEIGHT
const CROUCH := Player.CROUCH_HEIGHT
const PRONE := Player.PRONE_HEIGHT
const RADIUS := 0.3
const SOFT_FALL := 2.5 ## m/s; slower than this nobody bends their knees
const LIGHT_EVERY := 0.09 ## seconds
const LIGHT_EASE := 0.45 ## how much of a change is taken over each time
const SHADOW := Vector2(0.62, 0.5) ## meters, without the soft rim
const LYING_SHADOW := Vector2(0.6, 1.55)
const ARM_ROOM := 0.6 ## meters to each side of somebody lying
const LIES := 1.35 ## meters from the feet to where the head comes down
## The capsules: from joint, to joint (see AvatarBody.JOINTS), radius, zone, and how far along they reach.
const PARTS := [
	[4, 5, 0.115, 0], [2, 3, 0.185, 1, 0.65], [0, 2, 0.165, 2],
	[6, 7, 0.06, 3], [7, 8, 0.05, 3], [8, 20, 0.055, 3], [13, 14, 0.06, 3], [14, 15, 0.05, 3], [15, 21, 0.055, 3],
	[9, 10, 0.085, 4], [10, 11, 0.075, 4], [11, 12, 0.065, 4], [16, 17, 0.085, 4], [17, 18, 0.075, 4], [18, 19, 0.065, 4],
]

@export var world: GameWorld

var number := 0 ## the player's number, also the body's number in the core
var team := 0 ## 0 attacker, 1 defender: which model
var is_host_side := false ## only then it tells the core where its body is
var is_dead := false
var body: AvatarBody

var _states: Array[Pose] = [] ## oldest first
var _lags: Array[float] = []
var _lag := 0.0 ## between the sender's clock and ours
var _clock := 0.0
var _shown := Pose.new()
var _wrong := Vector3.ZERO ## how far the picture still is from where it should be
var _wrong_turn := Vector2.ZERO ## yaw, pitch
var _ahead: AvatarBody.Gait ## of the newest state
var _shape: CapsuleShape3D
var _shape_node: CollisionShape3D
var _was_in_air := false
var _falls := 0.0
var _friend := -1
var _light := []
var _light_wait := 0.0
var _shadow: MultiMeshInstance3D
var _shadow_wait := 0
var _ground := NAN ## height of the ground below, NAN for none in reach
var _slope := Vector3.UP
var _way := Vector3.FORWARD ## it fell
var _drop := 0.0 ## m/s, of a dead one with no ground below


class Pose:
	var at := 0.0
	var pos := Vector3.ZERO
	var yaw := 0.0
	var pitch := 0.0
	var velocity := Vector3.ZERO
	var height := STAND
	var in_air := false
	var gun := -1
	var torch := false
	var lean := 0.0 ## -1 to the left, 1 to the right
	var twist := 0.0 ## the legs of somebody lying point this much further to the left than they look


## Has everything an avatar can show drawn once by WarmUp, and measures the figures. Whoever starts the map calls it from
## its own _ready, because the avatars themselves come later. by: any node in the tree.
static func prepare(by: Node) -> void:
	var stage := Node3D.new()
	by.add_child(stage)
	stage.hide()
	for who in 2:
		var figure := AvatarBody.new()
		figure.team = who
		stage.add_child(figure)
		figure.measure_once()
		figure._read_skin()
		for blue: bool in [true, false]:
			figure.wear_band(blue)
			for mesh in figure.meshes:
				WarmUp.prepare(mesh.mesh, mesh.material_override)
	for path: String in AvatarBody.GUNS.keys().map(AvatarBody.gun_path):
		var gun := AvatarBody.make_gun(path)
		for mesh: MeshInstance3D in gun.find_children("*", "MeshInstance3D", true, false):
			WarmUp.prepare(mesh.mesh, mesh.material_override)
		gun.free()
	by.remove_child(stage)
	stage.free()


func _ready() -> void:
	add_to_group(&"avatars")
	collision_layer = 1
	collision_mask = 1
	_shape = CapsuleShape3D.new()
	_shape.radius = RADIUS
	_shape.height = STAND
	_shape_node = CollisionShape3D.new()
	_shape_node.name = "Shape"
	_shape_node.shape = _shape
	_shape_node.position.y = STAND / 2
	add_child(_shape_node)
	body = AvatarBody.new()
	body.name = "Body"
	body.team = team
	add_child(body)
	_ahead = AvatarBody.Gait.new(body._length)
	if _friend >= 0:
		body.wear_band(_friend == 1)
	_make_shadow()
	hide() # until it is known where
	if is_host_side:
		body.measure_once()


func _exit_tree() -> void:
	_leave_core()


# --- what the network says ---

func take_state(state: Dictionary, at: float) -> void:
	if is_dead:
		return
	var new := Pose.new()
	new.at = at
	new.pos = state.pos
	new.yaw = state.yaw
	new.pitch = state.pitch
	new.velocity = state.velocity
	new.height = state.height
	new.in_air = state.in_air
	new.gun = state.gun
	new.torch = state.torch
	new.lean = state.get("lean", 0.0)
	new.twist = state.get("twist", 0.0)
	var first := _states.is_empty()
	if not first and at <= _states[0].at:
		return
	var place := _states.size()
	while place > 0 and _states[place - 1].at >= at:
		place -= 1
		if _states[place].at == at:
			return
	_lags.append(_clock - at)
	if _lags.size() > LAGS:
		_lags.pop_front()
	if first:
		_states.append(new)
		_lag = _clock - at
		_shown = new
		body.take_gun(new.gun, true)
		show()
		_place_body(0.0)
		return
	var before := _sample(_showing())
	_states.insert(place, new)
	var after := _sample(_showing())
	_wrong += before.pos - after.pos
	_wrong_turn += Vector2(angle_difference(after.yaw, before.yaw), before.pitch - after.pitch)
	if _wrong.length() > SNAP:
		_wrong = Vector3.ZERO
		_wrong_turn = Vector2.ZERO


## The sender's clock in the newest state, below 0 before the first one.
func newest_time() -> float:
	return _states[-1].at if _states else -1.0


func shoot() -> void:
	if not is_dead:
		body.shoot()


func strike() -> void:
	if not is_dead:
		body.strike()


func reload(seconds: float) -> void:
	if not is_dead:
		body.reload(seconds)


## A bullet struck it. way: where the bullet went.
func flinch(way: Vector3, zone: int, lost: float) -> void:
	if not is_dead:
		body.flinch(way.rotated(Vector3.UP, -global_rotation.y), zone, lost)


## Where a bullet or a flash leaves the gun it is seen with. Points along -z.
func muzzle() -> Transform3D:
	return body.muzzle()


## The clip one sees most of.
func clip() -> String:
	return body.clip()


## Blue around the arm for one's own team, red for the other.
func show_side(is_friend: bool) -> void:
	_friend = int(is_friend)
	if body:
		body.wear_band(is_friend)


# --- picture ---

func _process(delta: float) -> void:
	_clock += delta
	if is_dead:
		_lie_down(delta)
		return
	if _states.is_empty():
		return
	_lag = move_toward(_lag, _lags.min(), DRIFT * delta)
	var now := _showing()
	while _states.size() > 2 and _states[1].at <= now:
		_states.pop_front()
	_shown = _sample(now)
	_wrong *= exp(-CATCH_UP * delta)
	_wrong_turn *= exp(-CATCH_UP * delta)
	if _wrong.length_squared() < 1e-6:
		_wrong = Vector3.ZERO
	_shown.pos += _wrong
	_shown.yaw += _wrong_turn.x
	_shown.pitch += _wrong_turn.y
	_place_body(delta)
	_light_wait -= delta
	if _light_wait <= 0.0:
		_light_wait = LIGHT_EVERY
		_take_light()
	_place_shadow()


func _showing() -> float:
	return _clock - _lag - DELAY


## How it was, or probably is, at this moment of the sender's clock.
func _sample(at: float) -> Pose:
	var pose := Pose.new()
	var a := _states[-1]
	var b: Pose = null
	for i in range(_states.size() - 1, 0, -1):
		if _states[i].at <= at:
			break
		b = _states[i]
		a = _states[i - 1]
	pose.at = at
	pose.in_air = a.in_air
	pose.gun = a.gun
	pose.torch = a.torch
	pose.pos = a.pos
	pose.yaw = a.yaw
	pose.pitch = a.pitch
	pose.height = a.height
	pose.lean = a.lean
	pose.twist = a.twist
	pose.velocity = a.velocity
	if b == null:
		var since := clampf(at - a.at, 0.0, CARRY)
		pose.pos += Vector3(a.velocity.x, 0, a.velocity.z) * (since - since * since / (2.0 * CARRY))
		pose.velocity *= 1.0 - since / CARRY
	elif at < a.at:
		pose.velocity = Vector3.ZERO # nothing is known of before
	elif a.pos.distance_to(b.pos) < SNAP:
		var share := (at - a.at) / (b.at - a.at)
		pose.pos = a.pos.lerp(b.pos, share)
		pose.yaw = lerp_angle(a.yaw, b.yaw, share)
		pose.pitch = lerpf(a.pitch, b.pitch, share)
		pose.height = lerpf(a.height, b.height, share)
		pose.lean = lerpf(a.lean, b.lean, share)
		pose.twist = lerpf(a.twist, b.twist, share)
		pose.velocity = a.velocity.lerp(b.velocity, share)
	return pose


func _place_body(delta: float) -> void:
	global_transform = Transform3D(Basis(Vector3.UP, _shown.yaw), _shown.pos)
	velocity = _shown.velocity
	if _shape.height != _shown.height:
		_shape.height = _shown.height
		_shape_node.position.y = _shown.height / 2
	if _shown.in_air != _was_in_air:
		_was_in_air = _shown.in_air
		if _shown.in_air and velocity.y > 1.0:
			body.jump()
		elif not _shown.in_air and _falls > SOFT_FALL:
			body.land()
		_falls = 0.0
	if _shown.in_air:
		_falls = maxf(_falls, -velocity.y)
	body.lie = _flat(_shown.height)
	body.crouch = _low(_shown.height)
	body.pitch = _shown.pitch
	body.lean = _shown.lean
	body.twist = _shown.twist
	if _shown.gun != body._wanted_gun:
		body.take_gun(_shown.gun)
	body.torch.visible = _shown.torch and body.gun >= 0
	body.gait.advance(delta, velocity.rotated(Vector3.UP, -_shown.yaw), body.crouch, _shown.in_air, body.lie)
	body.advance(delta)


## 1 crouched; standing and lying the body is straight.
func _low(height: float) -> float:
	return clampf(inverse_lerp(STAND, CROUCH, height), 0.0, 1.0) * (1.0 - smoothstep(0.45, 1.0, _flat(height))) # down on the knees first, then flat


func _flat(height: float) -> float:
	return clampf(inverse_lerp(CROUCH - 0.005, PRONE, height), 0.0, 1.0)


func is_lying() -> bool:
	return not is_dead and _shown.height < CROUCH - 0.01


func _take_light() -> void:
	var here := _add_lamps(BakedLight.around(world, _middle()), _middle())
	var bright := (here[0] as Color).get_luminance()
	if bright > 0.0 and bright < Props.DIMMEST:
		here[0] *= Props.DIMMEST / bright
	if _light:
		here = [(_light[0] as Color).lerp(here[0], LIGHT_EASE), (_light[1] as Vector3).lerp(here[1], LIGHT_EASE)]
	_light = here
	body.light(here[0], here[1])


func _middle() -> Vector3:
	return body.global_transform * Vector3(0, 1.1, 0) if is_dead else global_position + Vector3.UP * _shown.height * 0.65


## The room's lamps, windows and sun as far as they reach this one. MovingLights does that for the player's own gun, but
## by what the viewer has in sight; somebody in the sun has to be bright from a dark window too, and the other way round.
func _add_lamps(here: Array, at: Vector3) -> Array:
	var lamps := world.get_node_or_null("MovingLights") as MovingLights
	if lamps == null:
		return here
	var sum: Color = here[0]
	var lean: Vector3 = here[1] * sum.get_luminance()
	for lamp: Dictionary in lamps.lamps():
		var light: Light3D = lamp.light
		var way := light.global_basis.z
		var strength: float = lamp.full
		if lamp.sun:
			if lamps.sun_is_live or not world.is_clear(at, at + way * 40.0):
				continue
		else:
			var reach: float = (light as OmniLight3D).omni_range
			way = light.global_position - at
			var far := way.length()
			if far >= reach:
				continue
			strength *= pow(1.0 - pow(far / reach, 4.0), 2.0) * pow(maxf(far, 0.3), -(light as OmniLight3D).omni_attenuation)
			if strength < 0.01 or not world.is_clear(at, light.global_position):
				continue
			way /= far
		# light from one side, as an average and a lean
		sum += light.light_color * strength * 0.33
		lean += way * light.light_color.get_luminance() * strength * 0.45
	return [sum, (lean / maxf(sum.get_luminance(), 0.0001)).limit_length(1.2)]


# --- shadow ---

func _make_shadow() -> void:
	_shadow = MultiMeshInstance3D.new()
	_shadow.name = "GroundShadow"
	_shadow.top_level = true
	var card := PlaneMesh.new()
	card.size = Vector2.ONE
	_shadow.multimesh = MultiMesh.new()
	_shadow.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_shadow.multimesh.use_custom_data = true
	_shadow.multimesh.mesh = card
	_shadow.multimesh.instance_count = 1
	_shadow.multimesh.set_instance_transform(0, Transform3D())
	var paint := ShaderMaterial.new()
	paint.shader = load("res://shaders/ground_shadow.gdshader")
	_shadow.material_override = paint
	_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shadow.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(_shadow)


func _place_shadow() -> void:
	_shadow_wait -= 1
	if _shadow_wait <= 0:
		_shadow_wait = 3
		var hit := _ray(global_position + Vector3.UP * 0.4, global_position + Vector3.DOWN * (GroundShadows.REACH + 0.6))
		_ground = hit.position.y if hit else NAN
		_slope = hit.normal if hit else Vector3.UP
	var middle := global_position
	var size := SHADOW
	var turn := global_basis
	if is_lying():
		size = SHADOW.lerp(LYING_SHADOW, body.lie)
		middle = body.global_transform * Vector3(0, 0.9, 0)
		turn = global_basis * Basis(Vector3.UP, _shown.twist)
	if is_dead:
		middle = body.global_transform * Vector3(0, 0.9, 0)
		size = LYING_SHADOW
		turn = Basis(Vector3.UP, atan2(_way.x, _way.z))
	var high := (global_position.y - _ground) / GroundShadows.REACH
	_shadow.visible = not is_nan(_ground) and high < 1.0 and _slope.y > 0.5
	if not _shadow.visible:
		return
	high = clampf(high, 0.0, 1.0)
	var rim := GroundShadows.RIM * 1.5 * (1.0 + high * 1.5)
	size += Vector2.ONE * rim * 2
	middle.y = _ground
	_shadow.global_transform = Transform3D(Basis(Quaternion(Vector3.UP, _slope)) * turn * Basis.from_scale(Vector3(size.x, 1, size.y)), middle + _slope * GroundShadows.LIFT)
	var dark := GroundShadows.DARKEST * (1.0 - high) * (1.0 - high)
	_shadow.multimesh.set_instance_custom_data(0, Color(size.x, size.y, dark, rim * 2))


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var ray := PhysicsRayQueryParameters3D.create(from, to, 1, [get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(ray)


# --- bullets ---

func _physics_process(delta: float) -> void:
	if not is_host_side or is_dead or _states.is_empty():
		return
	var newest := _states[-1]
	var known := _clock - _lag - newest.at < CARRY # else it stands still
	_ahead.run_speed = body.gait.run_speed
	_ahead.advance(delta, newest.velocity.rotated(Vector3.UP, -newest.yaw) if known else Vector3.ZERO, _low(newest.height), newest.in_air, _flat(newest.height))
	world.set_body(number, hit_parts())


## The body in the newest state as capsules for GameWorld.set_body: from xyz, to xyz, radius, zone.
## Only the host moves the legs along with the newest state.
func hit_parts() -> PackedFloat32Array:
	var found := PackedFloat32Array()
	if _states.is_empty():
		return found
	var newest := _states[-1]
	var place := Transform3D(Basis(Vector3.UP, newest.yaw), newest.pos)
	var joints := place * body.joints(_ahead, newest.pitch, _low(newest.height), newest.gun >= 0, _flat(newest.height), newest.lean, newest.twist)
	found.resize(PARTS.size() * 8)
	var i := 0
	for part: Array in PARTS:
		var a := joints[part[0]]
		var b := joints[part[1]]
		if part.size() > 4:
			b = a.lerp(b, part[4])
		found[i] = a.x
		found[i + 1] = a.y
		found[i + 2] = a.z
		found[i + 3] = b.x
		found[i + 4] = b.y
		found[i + 5] = b.z
		found[i + 6] = part[2]
		found[i + 7] = part[3]
		i += 8
	return found


func _leave_core() -> void:
	if is_host_side and is_instance_valid(world):
		world.remove_body(number)


# --- death ---

## Falls over the way the shot pushed it and stays lying. zone: where it was struck.
func die(way: Vector3, zone: int) -> void:
	if is_dead:
		return
	is_dead = true
	_leave_core()
	collision_layer = 0
	collision_mask = 0
	_shape_node.disabled = true
	_way = _free_way(Vector3(way.x, 0, way.z)) if body.lie < 0.5 else Basis(Vector3.UP, _shown.yaw + _shown.twist) * Vector3.FORWARD
	var here := _ray(global_position + Vector3.UP * 0.5, global_position + Vector3.DOWN)
	var there := _ray(global_position + _way * LIES * 0.8 + Vector3.UP * 0.8, global_position + _way * LIES * 0.8 + Vector3.DOWN)
	var rise := clampf((there.position.y - here.position.y) / (LIES * 0.8), -0.6, 0.6) if here and there else 0.0
	# to the side with more room, so that nobody lies on it
	var across := _way.cross(Vector3.UP)
	var chest := global_position + Vector3.UP * 0.5
	var right := _ray(chest, chest + across * 1.5)
	var left := _ray(chest, chest - across * 1.5)
	if right and (left.is_empty() or chest.distance_to(left.position) > chest.distance_to(right.position)):
		across = -across
	body.drop_gun(velocity * 0.4 + across * 2.0)
	var into_body := -global_rotation.y
	body.fall(_way.rotated(Vector3.UP, into_body), zone, rise, _aside().rotated(Vector3.UP, into_body))


func _lie_down(delta: float) -> void:
	var falling := body.fall_on(delta)
	var hit := _ray(global_position + Vector3.UP * 0.5, global_position + Vector3.DOWN * 0.6)
	if hit and global_position.y + _drop * delta <= hit.position.y + 0.02:
		global_position.y = move_toward(global_position.y, hit.position.y, 2.0 * delta)
		_drop = 0.0
	else:
		_drop -= Player.GRAVITY * delta
		global_position.y += _drop * delta
		falling = true
	_light_wait -= delta
	if _light_wait <= 0.0:
		_light_wait = LIGHT_EVERY
		_take_light()
	_shadow_wait = 0
	_place_shadow()
	if not falling or global_position.y < -60.0:
		set_process(false)


## How far the body has to move so that its arms don't end up in a wall beside it.
func _aside() -> Vector3:
	var across := _way.cross(Vector3.UP)
	var push := Vector3.ZERO
	for side: Vector3 in [across, -across]:
		for along: float in [-0.2, 0.3, 0.7]:
			var from := global_position + _way * along + Vector3.UP * 0.25
			var hit := _ray(from, from + side * ARM_ROOM)
			if hit:
				var needed: Vector3 = side * (from.distance_to(hit.position) - ARM_ROOM)
				if needed.length() > push.length():
					push = needed
	return push


## The direction nearest to this one with room to lie.
func _free_way(way: Vector3) -> Vector3:
	way = way.normalized() if way.length() > 0.01 else global_basis.z
	var ball := PhysicsShapeQueryParameters3D.new()
	ball.shape = SphereShape3D.new()
	(ball.shape as SphereShape3D).radius = 0.28
	ball.collision_mask = 1
	ball.exclude = [get_rid()]
	ball.transform = Transform3D(Basis(), global_position + Vector3.UP * 0.4)
	var best := way
	var most := -1.0
	for turn: float in [0.0, 0.5, -0.5, 1.0, -1.0, 1.5, -1.5, 2.0, -2.0, 2.6, -2.6, PI]:
		var one := way.rotated(Vector3.UP, turn)
		ball.motion = one * LIES
		var free: float = get_world_3d().direct_space_state.cast_motion(ball)[0]
		if free > most + 0.05:
			most = free
			best = one
		if free >= 1.0:
			break
	return best

class_name Rifle
extends Node3D
## The gun in hand: fires, counts rounds, reloads, and moves with its owner. The core decides what its bullets do.

signal fired(muzzle: Transform3D)
signal shot(gun: int, from: Vector3, way: Vector3, stray: float, dice: int) ## all it takes to repeat it on another computer
signal reloaded ## the new magazine is in, or one more shell
signal loading(step: String, seconds: float) ## one step of loading loose shells begins: the clip of GunModel, and how long it takes
signal racked ## loading shells ends with working the pump
signal clicked ## the trigger was pulled on an empty gun
signal recoiled(turn: Vector2) ## the view should turn by this many degrees: x left, y up

const REACH := 80.0 ## how far ahead to look for what the player is aiming at
const TICK := 1.0 / 60.0
const AIM_VIEW := 60.0 ## degrees across, down from the camera's own
const KICK_BACK := 0.014 ## meters
const KICK_UP := 0.9 ## degrees
const LOWER_TIME := 0.18 ## seconds to drop the gun for a sprint, and to bring it back
const LOWERED := Vector3(0.0, -0.035, 0.03) ## how far it drops; the hands do the rest
const LOWERED_TURN := Vector3(-0.10, 0.34, 0.16) ## and turns, in radians
const ASIDE := Vector3(0.07, -0.17, 0.06) ## and how much further for a full left hand, as long as the hands have no movement for that
const ASIDE_TIME := 0.26
const RAISED := Vector3(-0.01, 0.07, -0.02) ## how far it comes up while reloading, so the hands' work can be seen
const RAISE_TIME := 0.25
const SWITCH_TIME := 0.35
const LIGHT_EVERY := 0.1 ## seconds between looks at how bright it is here
const LIGHT_EASE := 7.0 ## how fast the gun follows that, per second
const CLIMB := 0.42 ## degrees the view jumps up per shot, with the sights raised
const WANDER := 0.2 ## and to the side
const HIP_RECOIL := 1.9 ## times as much from the hip
const AIR_RECOIL := 1.4 ## and in the air
const LYING_RECOIL := 0.7 ## the elbows are on the ground
const RETURN := 0.65 ## share of the climb that comes back by itself after the last shot
const BURST_GAP := 0.3 ## seconds without a shot until the pattern starts over
const STRIDE := 1.5 ## meters per step, for owners that don't count their own
const GIRTH := 0.045 ## of the barrel, with some room around it
const BEYOND := 0.05 ## meters kept free ahead of the muzzle
const SHOULDER := Vector3(0.14, -0.16, 0) ## where it is held, seen from the eye
const IN_VIEW := Vector2(0.44, 0.36) ## a gun pushed back by a wall stays this low and this far right, per meter ahead of the eye
const HUGGED := Vector2(0.30, 0.24) ## and this when shooting right at it
const DAMPING := 0.72 ## how soon the gun stops swinging past where one looks; 1 is not at all
const EASE := 0.03 ## seconds the lightest gun takes to follow the arms
const HEFT := 0.16 ## and what weight adds, per second of catch_up
const MOST_BEHIND := 44.0 ## degrees it can stay behind the view, per second of catch_up
const FAST_TURN := 380.0 ## degrees per second; turning like that leaves it nearly that far behind
const SWING_ROLL := 0.6 ## how much it leans into a turn, compared with how far it is behind
## How the gun moves to hit with its butt, and bare hands to hit with a fist, as long as the model has no clip for it:
## seconds, how far (right, up, back in meters), how it turns (up, left, over to the left in radians).
const BUTT := [[0.0, Vector3.ZERO, Vector3.ZERO], [0.09, Vector3(0.03, 0.01, 0.07), Vector3(0.10, -0.25, -0.10)], [0.20, Vector3(-0.06, 0.10, -0.22), Vector3(0.35, 1.25, 0.50)],
	[0.29, Vector3(-0.05, 0.09, -0.18), Vector3(0.30, 1.10, 0.45)], [0.62, Vector3.ZERO, Vector3.ZERO]]
const FIST := [[0.0, Vector3(0.05, -0.20, 0.10), Vector3.ZERO], [0.08, Vector3(0.03, -0.02, 0.07), Vector3(0.05, -0.10, -0.10)], [0.15, Vector3(-0.09, 0.17, -0.27), Vector3(0.12, 0.15, 0.35)],
	[0.23, Vector3(-0.08, 0.14, -0.22), Vector3(0.10, 0.12, 0.30)], [0.5, Vector3(0.05, -0.22, 0.10), Vector3.ZERO]]
const HANDS := "res://data/hands.tres"
const SQUARE_UP := 0.5 ## seconds the barrel stays level after a shot, even against a wall

@export var stats: WeaponStats
@export var guns: Array[WeaponStats] ## to switch between
@export var world: GameWorld
@export var camera: Camera3D
@export var muzzle: Node3D
@export var torch: Node3D
@export var model: GunModel ## the gun and hands one sees; it moves the muzzle and the torch along
@export var shooter: CollisionObject3D ## never aimed at by its own gun

var trigger := false
var held_back := false ## the round doesn't allow shooting yet
var host_validates := false ## Match spawns host bullets after checking the request.
var owner_number := 0 ## of the person who holds it: their own bullets don't strike them
var aiming := false ## wanted
var aim := 0.0 ## 0 at the hip, 1 fully raised
var ammo := 0
var reloading := false
var throws_away := false ## and the old magazine is empty, so it is not kept
var racks := false ## this reload ends with racking the slide or bolt, because the gun ran completely empty
var sprinting := false ## wanted: the gun is held low
var holding := false ## its owner has something else in the left hand: the gun is down until that is gone
var barred: Array[WeaponStats] = [] ## these stay put away, see bar()
var stowed := false ## and out of sight, because both hands are needed
var hauling := false ## they have furniture, see Haul
var lowered := 0.0 ## 0 ready, 1 fully down
var resting := false ## its owner crouches, which steadies the arms
var lying := false ## and even more so on the ground
var unsteady := false ## its owner is in the air
var pace := Vector3.ZERO ## how its owner moves, for the swing of the gun

var _hands: WeaponStats ## bare ones
var _armed := true ## false: empty hands
var _spare := {} ## by gun: the rounds in each spare magazine, fullest first; guns that aren't listed never run out
var _rounds := {} ## left in the guns that are not in hand
var _switching := 0.0
var _walked := 0.0 ## in steps
var _swing := 0.0

var _pulled := false ## the trigger, one step ago
var _aside := 0.0 ## 0 to 1
var _raised := 0.0 ## 0 to 1
var _light := [] ## on the gun now: [color, way]
var _light_here := []
var _light_wait := 0.0
var _strike := -1.0 ## seconds since a blow with the butt or fist began; below 0 when there is none
var _strike_ends := 0.0
var _strike_clip := false ## the model moves the hands for it
var _spent := false ## the trigger has been held since the hand was full; it has to be let go first
var _wait := 0.0 ## until the next shot
var _reload_left := 0.0
var _loading := "" ## what the hands do now with loose shells: start, shell or end
var _enough := false ## no more shells: the trigger was pulled
var _wanted := -1 ## the rounds in the magazine that goes in; -1 for the fullest
var _hip: Transform3D
var suppression := 0.0 ## 0..1, supplied by local combat stress
var _easy := Transform3D() ## how steps and turns move whatever the hands hold
var _sights: Transform3D
var _reload_next := false ## asked for while the bolt was still being worked
var _wide_view := 90.0
var _kick := 0.0
var _burst := 0 ## shots since the trigger was last at rest
var _since_shot := 9.0
var _push := Vector2.ZERO ## recoil still to come, in degrees
var _climbed := Vector2.ZERO ## and how far it has moved the view
var _behind := Vector2.ZERO ## where the barrel points, seen from the view, in radians: x left, y up
var _swinging := Vector2.ZERO ## how fast that changes, in radians per second
var _turning := Vector2.ZERO ## how fast the view turns
var _view := Vector2.ZERO ## where it looked in the last frame
var _time := 0.0
var _blocked := 0.0 ## meters of the gun for which there is no room ahead
var _level := 0.0 ## 1 holds it up to shoot, even against a wall


func _ready() -> void:
	if stats:
		ammo = stats.magazine
	_hip = transform
	_hands = load(HANDS)
	_line_up_sights()
	if camera:
		_wide_view = camera.fov
		_view = _looks()
	if model:
		model.set_process(false) # it moves right after the gun does
		for gun in guns:
			model.prepare(gun)
		model.prepare(_hands)
		if stats:
			model.show_gun(stats)


## Aiming puts the sights of the gun in hand in the middle of the view.
func _line_up_sights() -> void:
	if stats == null:
		return
	var turn := Basis(Quaternion((stats.front_sight - stats.rear_sight).normalized(), Vector3.FORWARD))
	_sights = Transform3D(turn, Vector3(0, 0, -stats.eye_to_rear) - turn * stats.rear_sight)


func _process(delta: float) -> void:
	_switching = maxf(0.0, _switching - delta)
	if _strike >= 0.0:
		_strike += delta
		if _strike >= _strike_ends:
			_strike = -1.0
	aim = move_toward(aim, (0.5 if model and model.needs_bolt else 1.0) if aiming and not reloading and _strike < 0.0 and not sprinting and not holding and _switching <= 0.0 else 0.0, delta / stats.aim_time)
	lowered = move_toward(lowered, 1.0 if (sprinting or holding or not _armed) and _strike < 0.0 else 0.0, delta / LOWER_TIME)
	_aside = move_toward(_aside, 1.0 if holding and not (model and model.has_method("carry")) else 0.0, delta / ASIDE_TIME)
	_raised = move_toward(_raised, 1.0 if reloading and (_reload_left > RAISE_TIME or _loading in ["start", "shell"]) else 0.0, delta / RAISE_TIME)
	_kick = move_toward(_kick, 0.0, delta * 11.0)
	_follow_view(delta)
	_recoil(delta)
	var raised := smoothstep(0.0, 1.0, aim) * (1.0 - smoothstep(0.05, 0.3, _blocked)) # no room to aim right at a wall
	var low := smoothstep(0.0, 1.0, lowered)
	var pose := _hip.translated(stats.held).interpolate_with(_sights, raised)
	pose = Transform3D(Basis.from_euler(LOWERED_TURN * low), LOWERED * low + ASIDE * smoothstep(0.0, 1.0, _aside) + RAISED * smoothstep(0.0, 1.0, _raised)) * pose
	if _strike >= 0.0 and not _strike_clip:
		pose = _struck_pose() * pose
	var kick := _kick * stats.kick * lerpf(1.6, 0.45, raised)
	var sway := _sway(delta)
	pose.origin += sway * lerpf(1.0, 0.12, raised)
	pose.origin.z += KICK_BACK * kick
	pose *= Transform3D(Basis(Vector3.RIGHT, deg_to_rad(KICK_UP * kick)), Vector3.ZERO)
	_easy = Transform3D(_off_view(), sway)
	var lean := Transform3D(Basis(), pose.origin) * Transform3D(Basis(Vector3.BACK, _behind.x * -SWING_ROLL), Vector3.ZERO) * Transform3D(Basis(), -pose.origin)
	transform = Transform3D(_off_view(), Vector3.ZERO) * lean * pose
	if camera:
		camera.fov = lerpf(_wide_view, AIM_VIEW, raised)
	if model:
		model.visible = (_armed or _strike >= 0.0) and not (stowed and _aside >= 1.0)
		_move_hands(delta, raised, low)
		_take_light(delta)
	_give_way(delta)


## The gun gets brighter and darker with the place its owner is in.
func _take_light(delta: float) -> void:
	if world == null:
		return
	_light_wait -= delta
	if _light_wait <= 0.0:
		_light_wait = LIGHT_EVERY
		_light_here = BakedLight.around(world, camera.global_position)
	var share := 1.0 - exp(-LIGHT_EASE * delta)
	_light = [_light[0].lerp(_light_here[0], share), _light[1].lerp(_light_here[1], share)] if _light else _light_here
	model.light(_light)


func _move_hands(delta: float, raised: float, low: float) -> void:
	model.aim = raised
	model.sprinting = low
	model.walking = _swing
	model.stride = _walked / 2.0
	model.advance(delta)
	_carry_along()


func _carry_along() -> void:
	muzzle.global_transform = model.muzzle.global_transform.orthonormalized()
	if torch:
		torch.global_transform = model.torch.global_transform.orthonormalized()


## The gun has weight: when the view turns, it first stays behind, then swings after it. Light guns do that at once.
func _follow_view(delta: float) -> void:
	if camera == null or delta <= 0:
		return
	_time += delta
	var now := _looks()
	var turned := Vector2(angle_difference(_view.x, now.x), now.y - _view.y)
	_view = now
	_turning = _turning.lerp(turned / delta, 1.0 - exp(-30.0 * delta))
	var goal := -_turning.normalized() * deg_to_rad(MOST_BEHIND * stats.catch_up) * tanh(_turning.length() / deg_to_rad(FAST_TURN))
	var pull := 1.0 / (EASE + HEFT * stats.catch_up) # the same spring all the way, so it never jerks
	var parts := ceili(delta * 480.0)
	for i in parts: # in small steps, so slow computers get the same swing
		var step := delta / parts
		_swinging += ((goal - _behind) * pull * pull - _swinging * 2.0 * DAMPING * pull) * step
		_behind += _swinging * step


func _looks() -> Vector2:
	var turn := camera.global_basis.get_euler()
	return Vector2(turn.y, turn.x)


func _off_view() -> Basis:
	var waver := deg_to_rad(stats.waver) * (0.2 if lying else 0.5 if resting else 1.0)
	var drift := Vector2(sin(_time * 1.1) + 0.5 * sin(_time * 2.7 + 1.0), sin(_time * 1.6 + 2.0) + 0.4 * sin(_time * 3.3)) * waver
	var stress := Vector3(sin(_time * 6.7) + 0.35 * sin(_time * 13.1), sin(_time * 5.3 + 1.4), sin(_time * 7.9)) * suppression
	return Basis.from_euler(Vector3(_behind.y + drift.y, _behind.x + drift.x, 0) + stress * Vector3(0.012, 0.016, 0.009))


## Where the barrel points. Bullets go there, wherever its owner looks.
func barrel_way() -> Vector3:
	return camera.global_basis * _off_view() * Vector3.FORWARD


## Keeps the gun out of walls, floors and doors: they push it straight back along the body.
func _give_way(delta: float) -> void:
	if camera == null or not is_inside_tree():
		return
	var tip := camera.to_local(model.muzzle.global_position if model else muzzle.global_position)
	var need := -tip.z + BEYOND
	var free := _room_ahead(tip, need)
	var blocked := maxf(0.0, need - free)
	_blocked = lerpf(_blocked, blocked, 1.0 - exp((-45.0 if blocked > _blocked else -10.0) * delta))
	var shooting := trigger or aiming or _since_shot < SQUARE_UP
	_level = move_toward(_level, 1.0 if shooting else 0.0, delta * (9.0 if shooting else 4.0))
	if _blocked < 0.001:
		return
	# the closer the muzzle gets to the eye, the less it may be off to the side, or one would lose sight of it
	var corner := IN_VIEW.lerp(HUGGED, _level) * (need - _blocked - BEYOND)
	var push := Vector3(minf(0, corner.x - tip.x), maxf(0, -corner.y - tip.y), _blocked)
	transform = Transform3D(Basis(), push) * transform
	if model:
		_carry_along()


## How far a barrel can reach from beside the eye, up to `need` meters.
func _room_ahead(tip: Vector3, need: float) -> float:
	var ball := SphereShape3D.new()
	ball.radius = GIRTH
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = ball
	query.transform = Transform3D(Basis(), camera.to_global(Vector3(SHOULDER.x, SHOULDER.y, 0)))
	query.motion = camera.global_basis * Vector3(tip.x - SHOULDER.x, tip.y - SHOULDER.y, -need)
	if shooter:
		query.exclude = [shooter.get_rid()]
	return get_world_3d().direct_space_state.cast_motion(query)[0] * need


## Both hands are needed for what it is doing.
func is_busy() -> bool:
	return is_handled() or is_hand_away()


## Raising the first gun still takes SWITCH_TIME, but doesn't delay the next pickup.
func can_loot() -> bool:
	return not holding and not reloading and _strike < 0.0 and not is_hand_away()


## Being reloaded or switched.
func is_handled() -> bool:
	return _armed and (reloading or _switching > 0.0) or _strike >= 0.0


## The left hand is at a door, a drawer, a grenade: no shooting with the other one alone.
func is_hand_away() -> bool:
	return model != null and model.hand_away


## The gun swings a little with every step.
func _sway(delta: float) -> Vector3:
	var speed := Vector2(pace.x, pace.z).length()
	_walked = (shooter as Player).steps if shooter is Player else _walked + speed * delta / STRIDE
	_swing = lerpf(_swing, clampf(speed / 6.0, 0.0, 1.0) if not unsteady else 0.0, 1.0 - exp(-9.0 * delta))
	var step := _walked * PI - 0.35 # the hands follow a little after the body
	return Vector3(cos(step) * 0.011, -pow(sin(step), 2) * 0.013, 0) * _swing


## Hits with the butt of the gun, or with the fist when there is none. Only shows it: see Melee.
func strike(seconds: float) -> void:
	_strike = 0.0
	_strike_ends = seconds
	if model:
		if not _armed:
			model.show_gun(_hands)
		_strike_clip = model.strike("butt" if _armed else "punch", seconds)


## Where the gun is during a blow, seen from where it would be. It turns around the grip.
func _struck_pose() -> Transform3D:
	var beats := BUTT if _armed else FIST
	var i := 0
	while i < beats.size() - 2 and _strike > beats[i + 1][0]:
		i += 1
	var share: float = clampf((_strike - beats[i][0]) / (beats[i + 1][0] - beats[i][0]), 0.0, 1.0)
	share = share * share if i == 1 else smoothstep(0.0, 1.0, share) # it lands at full speed
	var turn: Vector3 = beats[i][2].lerp(beats[i + 1][2], share)
	var grip := _hip.origin
	return Transform3D(Basis(), grip + beats[i][1].lerp(beats[i + 1][1], share)) * Transform3D(Basis.from_euler(turn), Vector3.ZERO) * Transform3D(Basis(), -grip)


## One wheel step picks the nearest occupied slot in that direction.
func cycle(direction: int) -> void:
	var current := guns.find(stats)
	if current < 0 or not _armed or _strike >= 0.0:
		return
	for step in range(1, guns.size()):
		var slot := posmod(current + direction * step, guns.size())
		if guns[slot] != null and not guns[slot] in barred:
			switch_to(slot)
			return


## Puts another of its guns in hand. Each keeps the rounds it had.
func switch_to(which: int) -> void:
	if which < 0 or which >= guns.size() or guns[which] == stats or guns[which] in barred:
		return
	_rounds[stats] = ammo
	_take_up(guns[which])


## Puts these guns out of reach of the hands, [] for none. One in hand makes way for another, or for bare hands.
func bar(these: Array[WeaponStats]) -> void:
	barred = these
	if _armed and not stats in barred:
		return
	if _armed:
		_rounds[stats] = ammo
		_armed = false
		reloading = false
		_reload_next = false
		_loading = ""
		_reload_left = 0.0
		trigger = false
	var free := _free()
	if free:
		_armed = true
		_take_up(stats if stats in free else free[0])


## The guns the hands may take.
func _free() -> Array[WeaponStats]:
	return guns.filter(func(gun: WeaponStats) -> bool: return gun != null and not gun in barred)


func _take_up(gun: WeaponStats) -> void:
	stats = gun
	ammo = _rounds.get(stats, stats.magazine)
	reloading = false
	_loading = ""
	_reload_left = 0.0
	_wait = SWITCH_TIME
	_switching = SWITCH_TIME
	_behind = Vector2.ZERO
	_swinging = Vector2.ZERO
	_reload_next = false
	_line_up_sights()
	if model:
		model.show_gun(stats)
		model.raise(SWITCH_TIME)


## How steps and turns move something else in the hands, seen from the camera.
func hands_sway() -> Transform3D:
	return _easy


func is_armed() -> bool:
	return _armed


## How fast its owner runs with this, m/s. Bare hands have their own speed, whatever they held last.
func run_speed() -> float:
	return (stats if _armed else _hands).run_speed


## Everything its owner has now: guns, the rounds in each, and by gun the rounds in each spare magazine. No guns at all: empty hands.
var endless_ammo := false

func give(all: Array, rounds: Array, spare: Dictionary) -> void:
	guns.assign(all)
	_spare = {}
	_rounds = {}
	for i in all.size():
		_rounds[all[i]] = rounds[i]
		_spare[all[i]] = []
	for gun: WeaponStats in spare:
		_spare[gun] = spare[gun].duplicate()
	var free := _free()
	_armed = not free.is_empty()
	reloading = false
	trigger = false
	if _armed:
		_take_up(free[0])
	elif not guns.is_empty():
		stats = guns[0]
		ammo = _rounds[stats]


func add_gun(gun: WeaponStats, rounds: int) -> void:
	if not _spare.has(gun):
		_spare[gun] = []
	_rounds[gun] = rounds
	if not gun in guns:
		var at := guns.size()
		if not Match.gun_name(gun.gun) in Gear.SIDEARMS: # as in Gear.Pack.take
			while at > 0 and guns[at - 1] and Match.gun_name(guns[at - 1].gun) in Gear.SIDEARMS:
				at -= 1
		guns.insert(at, gun)
		if model:
			model.prepare(gun)
	if not _armed and gun == stats: # the one last held, and the hands are bare
		ammo = rounds
	if not _armed and not gun in barred:
		_armed = true
		_take_up(gun)


## Puts it out of its owner's hands and pockets, with the spare magazines for it. The rounds that were in it.
func lose_gun(gun: WeaponStats) -> int:
	var rounds := ammo if gun == stats else int(_rounds.get(gun, 0))
	if _spare.has(gun):
		_spare[gun].clear()
	guns.erase(gun)
	_rounds.erase(gun)
	if gun == stats:
		var free := _free()
		_armed = not free.is_empty()
		if _armed:
			_take_up(free[0])
	return rounds


func add_magazine(gun: WeaponStats, rounds: int) -> void:
	if not _spare.has(gun):
		_spare[gun] = []
	Gear.add_to(_spare[gun], rounds)


func lose_magazine(gun: WeaponStats, rounds: int) -> void:
	if _spare.has(gun):
		_spare[gun].erase(rounds)


## The rounds in each spare magazine for a gun, fullest first.
func spares(gun: WeaponStats) -> Array:
	return _spare.get(gun, [])


func rounds_in(gun: WeaponStats) -> int:
	return ammo if gun == stats else int(_rounds.get(gun, gun.magazine))


## Spare magazines left for the gun in hand, or -1 when they never run out.
func magazines() -> int:
	return _spare[stats].size() if _spare.has(stats) else -1


func has_reload_in_progress() -> bool:
	return reloading or _reload_next


## Would another magazine, or a shell, give it more rounds?
func can_reload() -> bool:
	if not _armed or reloading:
		return false
	if stats.loose:
		return ammo < stats.magazine and magazines() != 0
	return Gear.swap(ammo, _spare[stats].duplicate(), stats.chamber) != ammo if _spare.has(stats) else ammo < stats.magazine


## wanted: puts in the spare magazine with this many rounds; left out, the fullest.
func reload(wanted := -1) -> void:
	if not can_reload() and (not _armed or reloading or stats.loose or not wanted in spares(stats)):
		return
	_wanted = wanted
	_reload_next = model != null and model.needs_bolt # first the shot is finished
	if _reload_next:
		return
	reloading = true
	throws_away = ammo <= stats.chamber and not stats.loose
	racks = ammo == 0 # with a round still in the chamber it is just a new magazine
	if stats.loose:
		_enough = false
		_load("start", stats.load_start)
		return
	_reload_left = stats.empty_reload_time if racks else stats.reload_time
	if model:
		model.reload(_reload_left, racks)


func _load(what: String, seconds: float) -> void:
	_loading = what
	_reload_left += seconds # what the last step ran over is not lost
	var clip := "load_end_empty" if what == "end" and racks else "load_" + what
	loading.emit(clip, seconds)
	if model:
		model.load_shells(clip, seconds)


## One step of loading shells is over: the next one.
func _go_on_loading() -> void:
	if _loading == "shell":
		ammo = Gear.load_one(ammo, stats.magazine, _spare[stats]) if _spare.has(stats) else ammo + 1
		reloaded.emit()
	if _loading == "end":
		_loading = ""
		reloading = false
	elif _enough and _loading == "shell" or ammo >= stats.magazine or magazines() == 0:
		_load("end", stats.load_end_empty if racks else stats.load_end)
		if racks:
			racked.emit()
	else:
		_load("shell", stats.load_shell)


## Shells that would still fit and that its owner has.
func shells_to_load() -> int:
	var have := stats.magazine
	if _spare.has(stats):
		have = 0
		for left: int in _spare[stats]:
			have += left
	return mini(stats.magazine - ammo, have)


## How far the reload has come, 0 to 1; 0 when there is none, and for loose shells, where one sees them go in.
func reload_share() -> float:
	return clampf(1.0 - _reload_left / (stats.empty_reload_time if racks else stats.reload_time), 0.001, 1.0) if reloading and not stats.loose else 0.0


func _physics_process(delta: float) -> void:
	if reloading:
		_reload_left -= delta
		_enough = _enough or trigger and not _pulled
		if _reload_left <= 0 and stats.loose:
			_go_on_loading()
		elif _reload_left <= 0:
			reloading = false
			ammo = Gear.swap(ammo, _spare[stats], stats.chamber, _wanted) if _spare.has(stats) else stats.magazine + mini(ammo, stats.chamber)
			reloaded.emit()
	if _reload_next:
		reload(_wanted)
	_wait -= delta
	_spent = holding or _spent and trigger
	if not _armed or held_back:
		return
	if _strike >= 0.0:
		_spent = true
		return
	if trigger and not _spent and not _pulled and ammo == 0 and not reloading and lowered < 0.15:
		clicked.emit()
		if model:
			model.dry_fire()
	_pulled = trigger
	if trigger and not _spent and not reloading and not is_hand_away() and ammo > 0 and _wait <= 0 and lowered < 0.15:
		# keep the exact rate, but never store up shots during a stall
		_wait = maxf(_wait, -TICK) + 60.0 / stats.rounds_per_minute
		_shoot()


func _shoot() -> void:
	if not endless_ammo:
		ammo -= 1
	var eye := camera.global_position
	var forward := barrel_way()
	var query := PhysicsRayQueryParameters3D.create(eye, eye + forward * REACH)
	if shooter:
		query.exclude = [shooter.get_rid()]
	var seen := get_world_3d().direct_space_state.intersect_ray(query)
	var target: Vector3 = seen.get("position", eye + forward * REACH)
	var from := muzzle.global_position
	# With the barrel through a wall, start at the eye, so the shot hits that wall and not what is behind it.
	if (target - eye).dot(forward) < (from - eye).dot(forward) + 0.05:
		from = eye
	_kick = 1.0
	var way := (target - from).normalized()
	var dice := randi_range(1, 0x7fffffff)
	if not host_validates:
		world.fire(stats.gun, from, way, stats.stray, dice, owner_number)
	shot.emit(stats.gun, from, way, stats.stray, dice)
	_add_recoil()
	if model:
		model.shoot(ammo == 0)
	fired.emit(muzzle.global_transform)


## Every burst climbs and wanders in the same pattern, so it can be learned. The hip adds force and some chance.
func _add_recoil() -> void:
	_burst = _burst + 1 if _since_shot < BURST_GAP else 1
	_since_shot = 0.0
	var force := stats.kick * lerpf(HIP_RECOIL, 1.0, aim) * (AIR_RECOIL if unsteady else LYING_RECOIL if lying else 1.0)
	var up := CLIMB * (1.3 if _burst == 1 else 1.0 - 0.4 * minf(_burst / 12.0, 1.0))
	var side := WANDER * (sin(_burst * 0.55 + 0.4) + randf_range(-0.4, 0.4) * lerpf(1.5, 0.5, aim))
	_push += Vector2(side, up) * force


func _recoil(delta: float) -> void:
	_since_shot += delta
	var step := _push * (1.0 - exp(-38.0 * delta))
	_push -= step
	_climbed += step
	if _since_shot > 0.12:
		var back := _climbed * (1.0 - exp(-7.0 * delta))
		_climbed -= back
		step -= back * RETURN
	if step != Vector2.ZERO:
		var before := _looks() if camera else Vector2.ZERO
		recoiled.emit(step)
		if camera: # this comes from the gun, so it isn't left behind
			_view += Vector2(angle_difference(before.x, _looks().x), _looks().y - before.y)

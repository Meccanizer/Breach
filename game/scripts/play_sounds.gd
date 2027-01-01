class_name PlaySounds
extends Node
## Lets one hear what people do and how the round goes: steps, guns, hands, clock, winning. Sounds itself hears what
## happens to walls, things and bodies.

const HEAVY_GUNS: Array[int] = [2, 3, 4, 9, 10, 12, 14] ## with the deeper magazine sounds
const MAG_IN := 0.62 ## share of a reload after which the new magazine is in, and the slide or bolt racked
const RACK := 0.82
const PUMP := 0.3 ## seconds after the last shell
const HARD := 5.5 ## m/s: a landing one feels in the knees
const WEAK := 40.0 ## health below which one hears one's heart
const TOOK := {"helmet": "take_armor", "vest_light": "take_armor", "vest_heavy": "take_armor"}

@export var sounds: Sounds
@export var player: Player
@export var rifle: Rifle
@export var game: Match
@export var melee: Melee

var _step := 0
var _was_in_air := false
var _fall := 0.0
var _was_low := false
var _was_lying := false
var _gun: WeaponStats
var _reloading := false
var _walked := {} ## by player: [where, steps]
var _second := 99


func _ready() -> void:
	rifle.shot.connect(func(gun: int, _from: Vector3, _way: Vector3, _stray: float, _dice: int) -> void:
		sounds.shot(gun, rifle.muzzle.global_position)
		if rifle.ammo > 0: # after the last one it is only worked when there are new ones
			_work(gun, rifle.global_position))
	rifle.reloaded.connect(func() -> void:
		if rifle.stats.loose and not rifle.stats.reload_sounds.has("load_shell"):
			sounds.at("shell_in", rifle.global_position))
	rifle.racked.connect(func() -> void:
		if not rifle.stats.reload_sounds.has("load_end_empty"):
			sounds.later("pump", PUMP, rifle.global_position))
	rifle.loading.connect(func(step: String, _seconds: float) -> void: _hear_clip(rifle.stats, step, rifle.global_position))
	rifle.clicked.connect(func() -> void: sounds.at("dry", rifle.global_position))
	_gun = rifle.stats
	if melee:
		melee.swung.connect(func(_butt: bool) -> void: sounds.at("swing", rifle.global_position))
		melee.struck.connect(func(at: Vector3, wall: int, body: int, butt: bool) -> void: _blow(at, wall, body, butt))
	if not game.is_on():
		return
	sounds.me = game.session.me()
	game.packages.beeped.connect(func(at: Vector3, carried: bool, mine: bool) -> void:
		sounds.at("package_alarm" if carried else "package_beep", at, 0.4 if mine else 1.0))
	game.phase_began.connect(_on_phase)
	game.someone_shot.connect(func(id: int, gun: int, from: Vector3) -> void:
		if id != game.session.me():
			sounds.shot(gun, from)
			_work(gun, from))
	game.someone_reloads.connect(func(id: int, seconds: float, gun: int) -> void:
		if id != game.session.me() and game.bodies.has(id):
			_reload_at(_hands(id), gun, seconds, false))
	game.someone_struck.connect(func(id: int, butt: bool, hit: Dictionary) -> void:
		if id != game.session.me():
			_at_hands("swing", id)
		if hit:
			_blow(hit.at, hit.wall, hit.body, butt))
	game.someone_took.connect(func(id: int, item: String) -> void:
		var what: String = "take_gun" if Gear.is_gun(item) else "take_ammo" if Gear.gun_of(item) else TOOK.get(item, "take_item")
		_at_hands(what, id))
	player.vaulted.connect(func(ledge: Dictionary) -> void: _climb(ledge.spot))
	game.someone_climbs.connect(func(id: int, at: Vector3) -> void:
		if id != game.session.me():
			_climb(at))
	game.someone_died.connect(_on_death)
	sounds.round_reports_hits = true
	game.body_struck.connect(func(body: Node3D, zone: int, _lost: float, at: Vector3, _way: Vector3, armored: bool, _gun: int, _fatal: bool) -> void:
		if body:
			sounds.body_hit(body.number, zone, at, armored))
	game.heals.connect(func(_seconds: float) -> void: sounds.at("medkit", _hands(game.session.me())))


## A hand slaps the ledge, clothes scrape over it.
func _climb(at: Vector3) -> void:
	sounds.at("jump", at)
	sounds.at("rustle", at + Vector3.UP * 0.3)


func _hands(id: int) -> Vector3:
	if id == game.session.me():
		return player.global_position + Vector3.UP * 1.2
	return game.bodies[id].global_position + Vector3.UP * 1.2


func _at_hands(what: String, id: int) -> void:
	if id == game.session.me() or game.bodies.has(id):
		sounds.at(what, _hands(id))


# Avatar interpolation runs on render frames. Sampling it in fixed ticks
# made a single slow frame look like a sprint followed by several stops.
func _process(delta: float) -> void:
	if game.is_on() and delta > 0.0:
		for id: int in game.bodies:
			if id != game.session.me() and not game.is_dead(id):
				_hear_walking(id, delta)


func _physics_process(_delta: float) -> void:
	if game.is_on():
		_count_down()
		sounds.heartbeat(clampf(1.0 - game.vitals.health / WEAK, 0.0, 1.0) if not game.is_dead() else 0.0)
		if game.is_dead():
			return
	_hear_myself()
	_hear_my_gun()


func _hear_myself() -> void:
	var feet := player.global_position
	var air := player.is_in_air()
	if air and not _was_in_air and player.velocity.y > 0:
		sounds.at("jump", feet)
	elif _was_in_air and not air:
		sounds.at("land_hard" if _fall > HARD else "land_soft", feet)
	_fall = maxf(_fall, -player.velocity.y) if air else 0.0
	_was_in_air = air
	if player.is_crouched() != _was_low:
		_was_low = player.is_crouched()
		sounds.at("crouch" if _was_low else "stand", feet, 0.6)
	if player.is_prone() != _was_lying:
		_was_lying = player.is_prone()
		sounds.at("rustle", feet)
	var step := floori(player.steps)
	if step != _step and not air:
		if _was_lying: # cloth over the floor, no feet
			sounds.at("rustle", feet, 0.5)
		else:
			sounds.footstep(feet, "", _how(Vector2(player.velocity.x, player.velocity.z).length(), _was_low), true)
	_step = step


static func _how(speed: float, low: bool) -> String:
	return "crouch" if low else "walk" if speed < 2.8 else "run" # between a quick walk and a laden sniper's run


## Others are only seen moving; their steps follow from how far they get.
func _hear_walking(id: int, delta: float) -> void:
	var body: Node3D = game.bodies[id]
	if not body.is_visible_in_tree():
		_walked.erase(id)
		return
	var at := body.global_position
	if not _walked.has(id):
		_walked[id] = [at, 0.0]
		return
	var before: Vector3 = _walked[id][0]
	var way := Vector2(at.x - before.x, at.z - before.z).length()
	_walked[id][0] = at
	var speed := way / delta
	var low := speed < Player.CROUCH + 0.2
	if body is Avatar:
		if body.is_in_air():
			return
		speed = Vector2(body.velocity.x, body.velocity.z).length()
		low = body.is_crouched()
	if speed < 0.4 or way > 12.0 * delta or absf(at.y - before.y) > 0.6:
		return # ignore corrections and teleports
	var step: float = _walked[id][1]
	_walked[id][1] = step + way / Player.step_length(speed)
	if floori(_walked[id][1]) != floori(step):
		if body.has_method("is_lying") and body.is_lying():
			sounds.at("rustle", at, 0.5)
		else:
			sounds.footstep(at, "", _how(speed, low))


func _hear_my_gun() -> void:
	if rifle.is_armed() and rifle.stats != _gun:
		_gun = rifle.stats
		sounds.at("gun_raise", rifle.global_position)
	if rifle.reloading and not _reloading:
		var seconds := rifle.stats.empty_reload_time if rifle.racks else rifle.stats.reload_time
		if not rifle.stats.loose: # shells are heard as they go in
			_reload_at(rifle.global_position, rifle.stats.gun, seconds, rifle.racks)
	_reloading = rifle.reloading


## Plays what a gun's stats name for a clip, stretched as the clip is. False when they name nothing.
func _hear_clip(stats: WeaponStats, clip: String, place: Vector3, rate := 1.0, wait := 0.0) -> bool:
	if stats == null or not stats.reload_sounds.get(clip) is Dictionary:
		return false
	for sound: String in stats.reload_sounds[clip]:
		var times: Variant = stats.reload_sounds[clip][sound]
		for at: float in (times if times is Array else [times]):
			sounds.later(sound, wait + at * rate, place)
	return true


func _reload_at(place: Vector3, gun: int, seconds: float, racks: bool) -> void:
	var stats := Gear.stats_of(Match.gun_name(gun))
	if stats and stats.loose:
		var shells := roundi((seconds - stats.load_start - stats.load_end) / stats.load_shell)
		for i in shells:
			if _hear_clip(stats, "load_shell", place, 1.0, stats.load_start + stats.load_shell * i):
				continue
			sounds.later("shell_in", stats.load_start + stats.load_shell * (i + 1), place)
		return
	var kind := "_heavy" if gun in HEAVY_GUNS else "_light"
	var when := [seconds * 0.22, seconds * (MAG_IN if racks else 0.75), seconds * RACK]
	var clip := "reload_empty" if racks else "reload"
	if stats and _hear_clip(stats, clip, place, seconds / (stats.empty_reload_time if racks else stats.reload_time)):
		return
	if stats and stats.reload_sounds.has(clip): # measured on this gun's own movements
		var length := stats.empty_reload_time if racks else stats.reload_time
		when = stats.reload_sounds[clip].map(func(at: float) -> float: return at * seconds / length)
	var out_kind := "mag_out" + kind
	var in_kind := "mag_in" + kind
	var rack_kind := "rack" + kind
	var own: String = Sounds.GUNS[gun]
	if ResourceLoader.exists(Sounds.DIR + "mag_in_" + own + ".wav"): # this gun has recordings of its own
		out_kind = ("mag_out_empty_" if racks else "mag_out_") + own
		in_kind = "mag_in_" + own
		rack_kind = "rack_" + own
	sounds.later(out_kind, when[0], place)
	sounds.later(in_kind, when[1], place)
	if racks:
		sounds.later(rack_kind, when[2], place)


## A fist or a gun butt meets something. People say it themselves.
func _blow(at: Vector3, wall: int, body: int, butt: bool) -> void:
	if body != 0:
		return
	sounds.at("blow_butt" if butt else "blow_fist", at)
	if wall == Kit.WOOD:
		sounds.at("bump_wood_heavy", at, 0.7 if butt else 0.4)


## The bolt or pump after a shot, and the case it throws out.
func _work(gun: int, place: Vector3) -> void:
	if not gun in Sounds.BY_HAND:
		return
	var out: float = Gear.stats_of(Match.gun_name(gun)).moments.get("work_bolt", {}).get("case_out", 0.4)
	if _hear_clip(Gear.stats_of(Match.gun_name(gun)), "work_bolt", place):
		pass
	elif gun == 5:
		sounds.later("pump", maxf(0.0, out - 0.11), place)
	else:
		sounds.later("bolt_back", maxf(0.0, out - 0.2), place)
		sounds.later("bolt_forward", out + 0.12, place)
	if place.distance_to(sounds.ear()) < 10.0:
		sounds.case_falls(place, out + 0.45)


# --- the round ---

func _count_down() -> void:
	var second := ceili(game.time_left)
	if second == _second:
		return
	_second = second
	match game.phase:
		MatchRules.COUNTDOWN when second > 0: sounds.here("round_tick_last" if second == 1 else "round_tick")
		MatchRules.FIGHT when second == 30: sounds.here("round_30")
		MatchRules.FIGHT when second == 10: sounds.here("round_last_ten")


func _on_phase(now: int) -> void:
	_second = 99
	match now:
		MatchRules.LOOTING: sounds.here("round_loot")
		MatchRules.FIGHT: sounds.here("round_fight")
		MatchRules.OVER:
			sounds.here("round_%s_%s" % ["won" if game.winner == game.my_team() else "lost", ["attackers", "defenders"][game.my_team()]])


func _on_death(id: int, _by: int) -> void:
	_at_hands("die", id)
	if id != game.session.me() and game.teams.get(id) == game.my_team():
		sounds.here("round_mate_down")

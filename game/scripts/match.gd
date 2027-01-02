class_name Match
extends Node
## One round of Break-in, as one computer sees it: who is alive, what everybody carries, who was hit, who wins.
## The host decides all of that. The others ask it (`_ask`) and are told what happened (`_say`); the host's own player goes
## the same way. Each computer decides only where its own player is. Without a round it does nothing: free play.

const BlastEffects := preload("res://scripts/blast_effects.gd")
const TeamPing := preload("res://scripts/team_ping.gd")
const Packages := preload("res://scripts/packages.gd")

signal pinged(id: int, at: Vector3, title: String, line: String)
signal phase_began(now: int)
signal someone_died(id: int, by: int)
signal was_hurt(id: int, lost: float, zone: int, at: Vector3, way: Vector3)
signal body_struck(body: Node3D, zone: int, lost: float, at: Vector3, way: Vector3, armored: bool, gun: int, fatal: bool) ## for Gore
signal body_fell(body: Node3D, gun: int, zone: int, at: Vector3, way: Vector3, force: float)
signal grenade_detonated(item: String, at: Vector3)

signal someone_shot(id: int, gun: int, from: Vector3)
signal someone_struck(id: int, butt: bool, hit: Dictionary) ## hit: at, wall, body as GameWorld.blow says; empty when it met nothing
signal someone_climbs(id: int, at: Vector3) ## over a ledge there
signal someone_reloads(id: int, seconds: float, gun: int)
signal someone_took(id: int, item: String)
signal carries_changed ## what I carry
signal heals(seconds: float) ## I use a medkit now
signal told(text: String) ## something to read for a moment

const AVATAR := "res://scripts/avatar.gd"
const EVERY := 2 ## fixed steps between two messages about where people are
const REPEAT := 2.0 ## seconds between two reminders of what the clock says
const HOLD := 1.5 ## meters: how far from their spawn people may be while they are held
const PLANT_REACH := 2.4 ## meters from the eye, on both sides of the connection
const BLOW_PAUSE := 350 ## milliseconds between two blows; honest games take longer
const SHOULDER := 200.0 ## joules of somebody pushing through a broken window
const REACH := 4.5 ## meters: things further away can't be taken, however late the message is
const HEAL := Vector2(40.0, 10.0) ## health a medkit gives, and how much per second
const BLASTS := {false: Vector2(110.0, 2.4), true: Vector2(190.0, 3.6)} ## damage right beside it, and how far it reaches
const GRENADE := Vector2(190.0, 5.0) ## the same for one from the launcher
const CHARGES: Array[String] = ["strip", "charge"] ## small and heavy
const MOST_SHOWN_ROLES := 5 ## players per team; in bigger teams friends can't hurt each other
const RING := [Vector2(0, 0), Vector2(1.1, 0), Vector2(-1.1, 0), Vector2(0, 1.1), Vector2(0, -1.1), Vector2(1.1, 1.1), Vector2(-1.1, -1.1), Vector2(1.1, -1.1),
	Vector2(-1.1, 1.1), Vector2(2.2, 0), Vector2(-2.2, 0), Vector2(0, 2.2), Vector2(0, -2.2), Vector2(2.2, 1.1), Vector2(-2.2, -1.1), Vector2(2.2, -1.1), Vector2(-2.2, 1.1)]
## What a player may ask for, and what has to come with it. Anything else is thrown away.
const ASKS := {
	&"loaded": [],
	&"ping": [TYPE_VECTOR3, TYPE_VECTOR3],
	&"me": [TYPE_PACKED_FLOAT32_ARRAY],
	&"shot": [TYPE_INT, TYPE_VECTOR3, TYPE_VECTOR3, TYPE_INT],
	&"reload": [TYPE_INT, TYPE_FLOAT],
	&"reloaded": [TYPE_INT, TYPE_INT],
	&"lay": [TYPE_STRING, TYPE_INT],
	&"door": [TYPE_INT, TYPE_VECTOR3, TYPE_BOOL],
	&"glass": [TYPE_INT, TYPE_VECTOR3, TYPE_VECTOR3],
	&"climb": [TYPE_VECTOR3],
	&"clear": [TYPE_INT, TYPE_VECTOR3],
	&"smoke": [TYPE_VECTOR3, TYPE_VECTOR3],
	&"grenade": [TYPE_STRING, TYPE_VECTOR3, TYPE_VECTOR3],
	&"blow": [TYPE_VECTOR3, TYPE_VECTOR3, TYPE_BOOL],
	&"take": [TYPE_INT, TYPE_INT],
	&"plant": [TYPE_STRING, TYPE_INT, TYPE_VECTOR3, TYPE_VECTOR3],
	&"set_off": [TYPE_STRING, TYPE_INT],
	&"medkit": [TYPE_INT, TYPE_BOOL], # request number, start or cancel
	&"grab": [TYPE_INT], # a package
	&"put_package": [],
	# about furniture and small things: SharedThings hears these
	&"things": [TYPE_INT, TYPE_INT],
	&"use": [TYPE_INT, TYPE_STRING],
	&"lean": [TYPE_INT, TYPE_VECTOR3, TYPE_VECTOR3, TYPE_VECTOR3],
	&"pick": [TYPE_INT],
	&"haul": [TYPE_INT],
	&"board": [TYPE_INT, TYPE_VECTOR3, TYPE_VECTOR3],
	&"stand": [TYPE_INT, TYPE_VECTOR3, TYPE_QUATERNION],
	&"set_down": [TYPE_INT, TYPE_VECTOR3, TYPE_QUATERNION],
	&"let_go": [TYPE_INT, TYPE_VECTOR3, TYPE_QUATERNION, TYPE_VECTOR3, TYPE_VECTOR3],
}

@export var world: GameWorld
@export var player: Player
@export var rifle: Rifle
@export var doors: Doors
@export var loot: Node3D ## a Loot
@export var hud: RoundHud

var session: Node
var grenades: HandGrenades
var make_body: Callable ## () -> Avatar; tests use something simpler
var times := [5.0, 35.0, 120.0] ## countdown, looting, fight; empty for the usual ones
var hears := {} ## for Session: what comes over the network, by name

var pings := TeamPing.new()
var phase := MatchRules.WAITING
var time_left := 0.0
var winner := 0
var how := MatchRules.NONE
var role := "" ## mine, when I attack
var pack := Gear.Pack.new() ## what I carry
var vitals := Vitals.new() ## mine
var medkit_equipped := false
var medkit_pending := false
var healing_left := 0.0 ## seconds remaining at the last host update
var _kit_request := 0
var _pending_lays := {} ## requests awaiting a host result, by item
var _fight_token := 0 ## first sent by the host when Fight starts, never valid during preparation
var _next_push := 0 # when a window may be pushed again, in milliseconds
var things: SharedThings ## only in a round with others
var bodies := {} ## by player: what shows them. Mine is hidden until I fall
var packages: Packages ## what the attackers are after; only in a round
var teams := {} ## by player, as the round began
var _names := {} ## by player, also of those who have left

var _me := 1
var _host := false
var _unseen: Node3D ## holds my own body
var _on := false
var outside := preload("res://scripts/outside_watch.gd").new()
var hand_item := ""
var appearances := {} ## reliable visual loadouts, independent of the stream of poses
var _gone := {} ## who is dead
var _clock := 0.0
var _tick := 0
var _opened_at := {}
var _ping := 0.0
var _announced := false
var _reloading: WeaponStats
var _planted := {} ## by number: {node, by, heavy, panel, at}
# only the host has these
var _rules: MatchRules
var _packs := {}
var _ours := {} # numbers of what attackers laid down, see may_take
var _blows := {} ## by player: when the last one was, in milliseconds
var _vitals := {}
var _kit_serials := {} ## last request per player, even after it ends
var _healing := {} ## remaining HP by player, on the host
var _states := {} ## the newest from everybody
var _places := {} ## where they started
var _home := Vector3.ZERO ## where the attackers did
var _blames := 0 ## whose charge is going off right now
var _next_number := 1
var _repeat := 0.0
var admin: Node
var timer_frozen := false
var _going_on := false


func _ready() -> void:
	if session == null:
		session = get_node_or_null("/root/Session")
	_on = session != null and not session.round.is_empty()
	set_physics_process(_on)
	rifle.reloaded.connect(_on_new_magazine)
	rifle.shot.connect(func(_gun: int, _from: Vector3, _way: Vector3, _stray: float, _dice: int) -> void: count_rounds())
	if not _on:
		if hud:
			hud.watch.call_deferred(self)
		return
	_me = session.me()
	_host = session.is_host()
	session.ended.connect(func(_why: String) -> void: _stop())
	teams = session.round.teams.duplicate()
	for id: int in session.players:
		_names[id] = session.players[id].name
	if not make_body.is_valid():
		var avatar: GDScript = load(AVATAR)
		avatar.call("prepare", self)
		make_body = func() -> Node3D: return avatar.new()
	for what: StringName in ASKS:
		hears[what] = _on_asked.bind(what)
	for what: String in ["pinged", "phase", "people", "shots", "reloads", "blows", "climbs", "door_now", "smokes", "grenades", "grenade_burst", "taken", "dropped", "lay_result", "health", "hit", "death", "walls", "planted", "blown", "healing", "went", "lies", "outside", "exposed", "defender_outside", "equipment", "packages"]:
		hears[StringName(what)] = _on_told.bind(StringName("_on_" + what))
	rifle.owner_number = _me
	rifle.host_validates = is_host()
	rifle.shot.connect(func(gun: int, from: Vector3, way: Vector3, _stray: float, dice: int) -> void: _ask(&"shot", [gun, from, way, dice]))
	if is_host():
		world.lead()
		world.body_hit.connect(_on_body_hit)
		world.exploded.connect(_on_exploded)
		if loot:
			loot.connect("fell", func(number: int, to: Transform3D) -> void: session.tell(0, &"lies", [number, to]))
		world.door_used.connect(func(door: BreakablePanel, _opens: bool) -> void: _tell_door(door))
		world.door_burst.connect(func(door: BreakablePanel, _at: Vector3, _way: Vector3) -> void: _tell_door(door, true))
		world.door_stopped.connect(func(door: BreakablePanel, _open: bool) -> void: _tell_door(door))
	else:
		world.follow()
		if doors:
			doors.set_physics_process(false) # the host's decide what bars a door
	_hold_back()
	_begin()
	if hud:
		hud.watch(self)


func _begin() -> void:
	var places := _starts()
	player.global_transform = places[_me]
	for id: int in teams:
		_add_body(id, places[id])
	packages = Packages.new()
	packages.game = self
	packages.home = _home
	add_child(packages)
	var roles := _roles()
	role = roles.get(_me, "")
	pack = Gear.Pack.of_role(role) if role else Gear.Pack.new()
	_wear(vitals, pack)
	for gun in Gear.GUNS: # any of them may be found, and loading its model takes a moment
		if rifle.model and Gear.stats_of(gun):
			rifle.model.prepare(Gear.stats_of(gun))
	_arm()
	if loot:
		var starts: Array[Vector3] = []
		for id in _team(session.DEFENDERS):
			starts.append(places[id].origin)
		_ours.clear()
		loot.fill(session.round.dice, starts)
	if is_host():
		outside.setup(world)
		_rules = MatchRules.new()
		_rules.set_practice(session.round.practice)
		if times:
			_rules.set_times(times[0], times[1], times[2])
		for id: int in teams:
			_rules.add(id, teams[id])
			_places[id] = places[id].origin
			_vitals[id] = Vitals.new()
			_packs[id] = Gear.Pack.of_role(roles[id]) if roles.has(id) else Gear.Pack.new()
			_wear(_vitals[id], _packs[id])
	for id: int in teams:
		var carried: Gear.Pack = _packs[id] if is_host() else Gear.Pack.of_role(roles[id]) if roles.has(id) else Gear.Pack.new()
		_on_equipment([id, carried.appearance()])
	session.match_node = self


## From now on furniture and small things are the same for everybody. For Play, when the map is ready.
func share(props: Props, carry: Carry, haul: Haul = null) -> void:
	if _on and session.is_online():
		things = SharedThings.new()
		things.game = self
		things.props = props
		things.carry = carry
		things.haul = haul
		add_child(things)


func is_on() -> bool:
	return _on


func is_host() -> bool:
	return _host


func is_dead(id := 0) -> bool:
	return _gone.has(id if id else _me)


func my_team() -> int:
	return teams.get(_me, 0)


## Still standing in that team.
func alive(team: int) -> int:
	return _team(team).filter(func(id: int) -> bool: return not _gone.has(id)).size()


func living_friends() -> Array[int]:
	return _team(my_team()).filter(func(id: int) -> bool: return not _gone.has(id))


func name_of(id: int) -> String:
	return _names.get(id, "Somebody")


func may_move() -> bool:
	return not is_dead() and (phase == MatchRules.FIGHT or phase == MatchRules.OVER or phase == MatchRules.LOOTING)


func scouting() -> bool:
	return phase == MatchRules.LOOTING and my_team() == session.ATTACKERS


## Attackers find nothing in the house. What one of them put down they may take back.
func may_take(number: int) -> bool:
	return not _on or my_team() == session.DEFENDERS or _ours.has(number)


func may_fight() -> bool:
	return not is_dead() and phase == MatchRules.FIGHT


func may_shoot() -> bool:
	return may_fight() or phase == MatchRules.OVER and not is_dead()


func may_melee() -> bool:
	return may_fight() or phase == MatchRules.LOOTING and not is_dead() and my_team() == session.DEFENDERS


func may_plant() -> bool:
	return may_fight() or phase == MatchRules.LOOTING and not is_dead()


func may_detonate() -> bool:
	return may_fight() and _fight_token != 0


func _stop() -> void:
	if admin:
		admin.cleanup()
	outside.clear()
	_pending_lays.clear()
	_clear_medkit()
	_healing.clear()
	_on = false
	set_physics_process(false)
	player.held = true
	rifle.held_back = true


# --- the start ---

## In the same order on every computer.
func _team(team: int) -> Array[int]:
	var all: Array[int] = []
	for id: int in teams:
		if teams[id] == team:
			all.append(id)
	all.sort()
	return all


func _roles() -> Dictionary:
	var roles := {}
	var attackers := _team(session.ATTACKERS)
	var drawn := Gear.roles_for(attackers.size(), session.round.dice)
	for i in attackers.size():
		roles[attackers[i]] = drawn[i]
	return roles


## Attackers start together, defenders spread over the house. The same on every computer.
func _starts() -> Dictionary:
	var dice := RandomNumberGenerator.new()
	dice.seed = session.round.dice
	var spots := [[], []]
	var marked := world.get_node_or_null("Spawns")
	for marker: Node3D in marked.get_children() if marked else []:
		if marker.name.begins_with("Yard") or marker.name.begins_with("Attack"):
			spots[session.ATTACKERS].append(marker)
		elif marker.name != "Roof":
			spots[session.DEFENDERS].append(marker)
	var places := {}
	for team: int in [session.ATTACKERS, session.DEFENDERS]:
		var here: Array = spots[team]
		for i in range(here.size() - 1, 0, -1):
			var other := dice.randi_range(0, i)
			var one: Node3D = here[i]
			here[i] = here[other]
			here[other] = one
		if team == session.ATTACKERS:
			here = here.slice(0, 1)
			_home = (here[0] as Node3D).global_position if here else player.global_position
		var ids := _team(team)
		for i in ids.size():
			var at: Transform3D = (here[i % here.size()] as Node3D).global_transform if here else player.global_transform
			var slot := i / maxi(here.size(), 1)
			var beside: Vector2 = RING[slot % RING.size()]
			# Large attacking teams share a single marker. Continue in fresh rows.
			if slot >= RING.size():
				beside = Vector2((slot - RING.size()) % 5 - 2, 3 + (slot - RING.size()) / 5) * 1.1
			at.origin += Vector3(beside.x, 0, beside.y)
			places[ids[i]] = at
	return places


func _add_body(id: int, at: Transform3D) -> void:
	var body: Node3D = make_body.call()
	body.name = "Body%d" % id
	body.world = world
	body.number = id
	body.team = teams[id]
	body.is_host_side = is_host()
	bodies[id] = body
	if id == _me: # one sees one's own hands instead, until one falls
		_unseen = Node3D.new()
		_unseen.name = "Unseen"
		_unseen.hide()
		add_child(_unseen)
	(_unseen if id == _me else self).add_child(body)
	body.global_transform = at
	body.show_side(teams[id] == my_team())
	if id == _me and body is CollisionObject3D:
		body.collision_layer = 0
		body.collision_mask = 0


static func _wear(who: Vitals, what: Gear.Pack) -> void:
	if what.helmet:
		who.wear_helmet()
	who.wear_vest(what.vest)


## Puts into my hands what is in my pack.
func _arm() -> void:
	var guns := []
	var rounds := []
	var spare := {}
	for gun in pack.guns:
		if Gear.stats_of(gun):
			guns.append(Gear.stats_of(gun))
			rounds.append(pack.rounds[gun])
	for gun: String in pack.magazines:
		if Gear.stats_of(gun):
			spare[Gear.stats_of(gun)] = pack.magazines[gun]
	rifle.give(guns, rounds, spare)
	carries_changed.emit()


# --- every step ---

func _physics_process(delta: float) -> void:
	_clock += delta
	_tick += 1
	if _tick == 2:
		player.clear_spawn()
	if not timer_frozen:
		time_left = maxf(0.0, time_left - delta)
	outside.own_left = maxf(0.0, outside.own_left - delta)
	# Announce readiness only after the loading cover has released keyboard input.
	if phase == MatchRules.WAITING and _tick >= 3 and not get_node_or_null("../WarmUp"):
		_ping -= delta
		if _ping <= 0:
			_ping = 0.5
			if session.trace_controls and not _announced:
				_announced = true
				print("Round ready peer=%d serial=%d keyboard=%s" % [_me, session.round.serial, player.use_keyboard])
			_ask(&"loaded", [])
	if is_host():
		if phase == MatchRules.WAITING and session.is_online():
			for id: int in teams:
				if not session.players.has(id) and not _gone.has(id):
					player_left(id)
			if not session.round.practice and (alive(0) == 0 or alive(1) == 0):
				_stop()
				session.to_lobby()
				return
		_lead(delta)
		if not _on:
			return
	_hold_back()
	_watch_reload()
	if _tick % EVERY == 0 and not is_dead():
		_ask(&"me", [_my_state()], false)


func _hold_back() -> void:
	player.held = not may_move()
	rifle.held_back = not may_shoot()


func _my_state() -> PackedFloat32Array:
	var at := player.global_position
	var way := player.pace()
	var torch: Node3D = rifle.torch.get_node_or_null("Flashlight") if rifle.torch else null
	var flags := (1 if player.is_in_air() else 0) + (2 if torch and torch.visible and rifle.is_armed() else 0)
	flags |= Gear.HANDS.find(hand_item) << 4
	if medkit_equipped:
		flags |= 4
	if healing_left > 0:
		flags |= 8
	return PackedFloat32Array([_clock, at.x, at.y, at.z, player.rotation.y, player.tilt(), way.x, way.y, way.z, player.height(), flags,
			rifle.stats.gun if rifle.is_armed() else -1, player.leaning(), angle_difference(player.rotation.y, player.lies_toward())])


static func _read_state(state: PackedFloat32Array) -> Dictionary:
	return {"pos": Vector3(state[1], state[2], state[3]), "yaw": state[4], "pitch": state[5], "velocity": Vector3(state[6], state[7], state[8]),
			"hand_item": Gear.in_hand(int(state[10])), "height": state[9], "medkit": int(state[10]) & 4 != 0, "healing": int(state[10]) & 8 != 0,
			"in_air": int(state[10]) & 1 != 0, "torch": int(state[10]) & 2 != 0, "gun": int(state[11]),
			"lean": clampf(state[12], -1.0, 1.0), "twist": clampf(state[13], -1.0, 1.0)}


func _watch_reload() -> void:
	if rifle.reloading and _reloading == null:
		_reloading = rifle.stats
		_ask(&"reload", [rifle.stats.gun, rifle.stats.time_to_load(rifle.racks, rifle.shells_to_load())])
	elif _reloading and not rifle.reloading:
		_reloading = null


func _on_new_magazine() -> void:
	count_rounds()
	if _on:
		_ask(&"reloaded", [rifle.stats.gun, rifle.ammo])


## The gun counts its own rounds and magazines; my pack follows.
func count_rounds() -> void:
	for gun in pack.guns:
		var stats := Gear.stats_of(gun)
		if stats:
			pack.rounds[gun] = rifle.rounds_in(stats)
	for gun in Gear.GUNS:
		var stats := Gear.stats_of(gun)
		var left := rifle.spares(stats) if stats else []
		pack.magazines.erase(gun)
		if left:
			pack.magazines[gun] = left.duplicate()
	carries_changed.emit()


static var _gun_names := {}


static func gun_name(gun: int) -> String:
	if _gun_names.is_empty():
		for item in Gear.GUNS:
			var stats := Gear.stats_of(item)
			if stats:
				_gun_names[stats.gun] = item
	return _gun_names.get(gun, "")


# --- messages ---

func _ask(what: StringName, about: Array, surely := true) -> void:
	if is_host():
		_on_asked(_me, about, what)
	else:
		session.tell(1, what, about, surely)


## To everybody, here too.
func _say(what: StringName, about: Array, surely := true) -> void:
	session.tell(0, what, about, surely)
	call(StringName("_on_" + what), about)


func _say_to(id: int, what: StringName, about: Array) -> void:
	if id == _me:
		call(StringName("_on_" + what), about)
	else:
		session.tell(id, what, about)


func _on_told(from: int, about: Array, does: StringName) -> void:
	if _on and from == 1 and not is_host():
		call(does, about)


## A changed or broken game may send anything, so everything is looked at before it is used.
func _on_asked(from: int, about: Array, what: StringName) -> void:
	if not _on or not is_host() or not teams.has(from) or about.size() != ASKS[what].size():
		return
	for i in about.size():
		if typeof(about[i]) != ASKS[what][i] or about[i] is Vector3 and not about[i].is_finite() or about[i] is float and not is_finite(about[i]):
			return
	match what:
		&"loaded":
			_rules.loaded(from)
			_say_to(from, &"phase", _phase_now())
			if packages.placed:
				_say_to(from, &"packages", [packages.state()])
		&"ping": _hear_ping(from, about[0], about[1])
		&"me": _hear_state(from, about[0])
		&"shot": _hear_shot(from, about[0], about[1], about[2], about[3])
		&"reload": _hear_reload(from, about[0], about[1])
		&"reloaded": _hear_reloaded(from, about[0], about[1])
		&"lay": _hear_lay(from, about[0], about[1])
		&"door": _hear_door(from, about[0], about[1], about[2])
		&"glass": _hear_glass(from, about[0], about[1], about[2])
		&"climb": _hear_climb(from, about[0])
		&"clear": _hear_clear(from, about[0], about[1])
		&"smoke": _hear_smoke(from, about[0], about[1])
		&"grenade": _hear_grenade(from, about[0], about[1], about[2])
		&"blow": _hear_blow(from, about[0], about[1], about[2])
		&"take": _hear_take(from, about[0], about[1])
		&"plant": _hear_plant(from, about[0], about[1], about[2], about[3])
		&"set_off": _hear_set_off(from, about[0], about[1])
		&"medkit": _hear_medkit(from, about[0], about[1])
		&"grab": packages.grab(from, about[0])
		&"put_package" when _rules.may_fight(from): packages.drop(from, true)
		_ when things: things.hear(from, what, about)


# --- the host decides ---

func _lead(delta: float) -> void:
	var before := phase # left() can also finish a round between steps
	_rules.step(0.0 if timer_frozen and phase != MatchRules.OVER else delta)
	packages.lead(delta) # one brought home ends the round
	if _rules.phase() == MatchRules.OVER:
		timer_frozen = false
	_repeat -= delta
	if _rules.phase() != before or _repeat <= 0:
		_repeat = REPEAT
		if _rules.phase() == MatchRules.FIGHT and before != MatchRules.FIGHT:
			_fight_token = randi_range(1, 0x7fffffff)
		if _rules.phase() == MatchRules.OVER and before != MatchRules.OVER:
			session.count_win(_rules.winner())
		_say(&"phase", _phase_now())
	if phase == MatchRules.FIGHT and before == phase:
		for id: int in teams:
			outside.observe(self, id, _place_of(id), delta)
	for id: int in _healing.keys():
		if not _may_treat(id):
			_healing.erase(id)
			continue
		var share := minf(_healing[id], HEAL.y * delta)
		_vitals[id].heal(share)
		_healing[id] -= share
		if _healing[id] < 0.00001:
			_healing.erase(id)
		if _tick % 6 == 0 or not _healing.has(id):
			_tell_health(id)
			_tell_treatment(id)
	var walls := world.take_changes()
	if walls:
		session.tell(0, &"walls", [walls])
	if _tick % EVERY == 0:
		_say(&"people", [_states], false)
	if _rules.is_finished() and not _going_on:
		_going_on = true
		_stop()
		session.next_round()


func _phase_now() -> Array:
	return [_rules.phase(), _rules.time_left(), _rules.winner(), _rules.how(), session.score, _fight_token, timer_frozen]


func ping() -> void:
	if _on and not is_dead() and phase in [MatchRules.LOOTING, MatchRules.FIGHT]:
		_ask(&"ping", [player.camera.global_position, player.aim_dir()])


func _hear_ping(id: int, eye: Vector3, way: Vector3) -> void:
	if is_dead(id) or _rules.phase() not in [MatchRules.LOOTING, MatchRules.FIGHT]:
		return
	var mark := pings.resolve(self, id, eye, way)
	if mark:
		for peer in _team(teams[id]):
			_say_to(peer, &"pinged", mark)


func _on_pinged(mark: Array) -> void:
	if teams.get(mark[0]) == my_team():
		pinged.emit(mark[0], mark[1], mark[2], mark[3])


func _hear_state(id: int, state: PackedFloat32Array) -> void:
	if state.size() != 14 or Array(state).any(func(value: float) -> bool: return not is_finite(value)) or _gone.has(id):
		return
	var at := Vector3(state[1], state[2], state[3])
	if _rules.phase() in [MatchRules.WAITING, MatchRules.COUNTDOWN] and at.distance_to(_places[id]) > HOLD:
		return
	if _states.has(id) and _states[id][0] >= state[0]: # overtaken on the way
		return
	# Never take a client's word for active treatment.
	var flags := int(state[10])
	var held: String = Gear.in_hand(flags)
	state[10] = flags & 3
	if _healing.has(id):
		state[10] += 12
	elif flags & 4 and _packs[id].items.has("medkit"):
		state[10] += 4
	elif (held in CHARGES or held in Gear.GRENADES) and _packs[id].items.has(held):
		state[10] += flags & Gear.HANDS_BITS
	elif held == "detonator" and _planted.values().any(func(one: Dictionary) -> bool: return one.by == id):
		state[10] += flags & Gear.HANDS_BITS
	var shown := gun_name(int(state[11]))
	if not shown in _packs[id].guns or _barred(id, shown):
		state[11] = -1
	_states[id] = state
	outside.observe(self, id, at) # catch a brief re-entry between host steps


## Avatars render buffered states. The host knows the shooter's round trip
## (snapshot out, shot back). Only the host selects a bounded body history.
static func _rewind_ticks(rtt_ms: int) -> int:
	# The newest capsules already lag by half a state interval on average.
	var ticks := (Avatar.DELAY + rtt_ms * 0.001) * 60.0 - EVERY * 0.5
	return clampi(roundi(ticks), 0, 12)


func _hear_shot(id: int, gun: int, from: Vector3, way: Vector3, dice: int) -> void:
	var name := gun_name(gun)
	var carried: Gear.Pack = _packs[id]
	if not name in carried.guns:
		return
	if _healing.has(id) or not _rules.may_shoot(id) or _barred(id, name) or carried.rounds[name] <= 0 or (
			dice < 1 or dice > 0x7fffffff or not is_finite(way.length()) or way.length() < 0.5 or from.distance_to(_place_of(id)) > REACH):
		# Local prediction ran synchronously just before this request.
		if id == _me and rifle.stats and rifle.stats.gun == gun:
			rifle.ammo = carried.rounds[name]
			count_rounds()
		return
	if not admin or not admin.enabled(id, "Ammo"):
		carried.rounds[name] -= 1
	var rtt := 0
	if id != _me and multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		var peer: ENetPacketPeer = multiplayer.multiplayer_peer.get_peer(id)
		if peer:
			rtt = roundi(peer.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME))
	world.fire(gun, from, way.normalized(), Gear.stats_of(name).stray, dice, id, _rewind_ticks(rtt))
	_say(&"shots", [id, gun, from, way, dice])


## Somebody who carries a package has only their sidearm.
func _barred(id: int, gun: String) -> bool:
	return packages.carries(id) and not gun in Gear.SIDEARMS


func _hear_blow(id: int, eye: Vector3, way: Vector3, butt: bool) -> void:
	var now := Time.get_ticks_msec()
	if not _rules.may_melee(id) or way.length() < 0.5 or eye.distance_to(_place_of(id)) > REACH or now - _blows.get(id, -10000) < BLOW_PAUSE:
		return
	_blows[id] = now
	butt = butt and _packs[id].guns.any(func(gun: String) -> bool: return not _barred(id, gun))
	_say(&"blows", [id, butt, world.blow(eye, way.normalized(), butt, id, _rules.may_fight(id))])


func _hear_reload(id: int, gun: int, seconds: float) -> void:
	if gun_name(gun) in _packs[id].guns and not _barred(id, gun_name(gun)):
		_say(&"reloads", [id, clampf(seconds, 0.5, 8.0), gun])


## rounds: how many are in the gun now. That tells which magazine it was.
func _hear_reloaded(id: int, gun: int, rounds: int) -> void:
	var name := gun_name(gun)
	if name in _packs[id].guns and not _barred(id, name):
		_packs[id].reload(name, rounds - mini(_packs[id].rounds[name], Gear.stats_of(name).chamber))
		_tell_equipment(id)


func _hear_lay(id: int, item: String, rounds: int) -> void:
	var carried: Gear.Pack = _packs[id]
	if not loot or not may_interact(id) or _healing.has(id) or not (Gear.is_gun(item) or Gear.gun_of(item) or carried.items.has(item)):
		_say_to(id, &"lay_result", [item, rounds, false])
		return
	var what: Array[Array] = [[item, rounds if Gear.gun_of(item) else -1]]
	if Gear.is_gun(item) and item in carried.guns:
		what = carried.with_magazines(item)
	var accepted := carried.lay_down(item, rounds)
	if accepted:
		var at := _before(_place_of(id), _states[id][4] if _states.has(id) else 0.0)
		_drop(what, at, id, true)
		_tell_equipment(id)
	_say_to(id, &"lay_result", [item, rounds, accepted])


## A step ahead of somebody, unless a wall is in between.
func _before(feet: Vector3, turn: float) -> Vector3:
	var ahead := feet + Basis(Vector3.UP, turn) * Vector3.FORWARD * 0.6
	return ahead if world.is_clear(feet + Vector3.UP * 0.6, ahead + Vector3.UP * 0.6) else feet


func _place_of(id: int) -> Vector3:
	return Vector3(_states[id][1], _states[id][2], _states[id][3]) if _states.has(id) else _places.get(id, Vector3.ZERO)


## For Voice on the host: about where somebody speaks from and hears. My own is the camera, which follows whom I watch.
func head_of(id: int) -> Vector3:
	if id == _me:
		return player.camera.global_position
	return _place_of(id) + Vector3.UP * ((_states[id][9] if _states.has(id) else Player.STAND_HEIGHT) - 0.15)


func may_interact(id: int) -> bool:
	return _rules.may_move(id) and not (_rules.phase() == MatchRules.LOOTING and teams[id] == session.ATTACKERS)


func _hear_door(id: int, number: int, eye: Vector3, opening: bool) -> void:
	var door := world.panel_by_number(number)
	if may_interact(id) and door and door.hinge > 0 and eye.distance_to(_place_of(id)) < REACH:
		# Two open requests must never toggle the same leaf twice.
		if opening:
			_opened_at[number] = _clock
		elif _clock - _opened_at.get(number, -1.0) < 0.25:
			return
		if opening != (not is_zero_approx(world.door_target(door))):
			world.use_door(door, eye)


func _hear_glass(id: int, number: int, at: Vector3, way: Vector3) -> void:
	var pane := world.panel_by_number(number)
	if may_interact(id) and pane and at.distance_to(_place_of(id)) < REACH and way.length() > 0.5:
		push_out(world, pane, at, way.normalized())


func _hear_climb(id: int, at: Vector3) -> void:
	if may_interact(id) and at.distance_to(_place_of(id)) < REACH:
		_say(&"climbs", [id, at])


## Somebody climbs through a window: what is left in it goes. It has to be broken already.
func _hear_clear(id: int, number: int, at: Vector3) -> void:
	var part := world.panel_by_number(number)
	if may_interact(id) and part and at.distance_to(_place_of(id)) < REACH and _is_at(part, at):
		Vault.clear(world, part)


static func _is_at(part: BreakablePanel, at: Vector3) -> bool:
	var size := Vector2(part.columns, part.rows) * float(Kit.PIECE[part.panel_material])
	var near := part.global_transform.affine_inverse() * at
	return absf(near.z) < 1.0 and Rect2(Vector2.ZERO, size).grow(0.5).has_point(Vector2(near.x, near.y))


## A pane with a hole gives way to somebody who pushes against it; a whole one holds.
static func push_out(world: GameWorld, pane: BreakablePanel, at: Vector3, way: Vector3) -> void:
	if pane.panel_material == Kit.GLASS and pane.hole_area() > 0:
		world.strike(pane, at, way, SHOULDER)


func _tell_door(door: BreakablePanel, bursts := false) -> void:
	session.tell(0, &"door_now", [world.panel_number(door), world.door_angle(door), world.door_target(door), bursts])


func _hear_smoke(id: int, from: Vector3, speed: Vector3) -> void:
	if not _rules.may_fight(id) or from.distance_to(_place_of(id)) > REACH or not _packs[id].spend("smoke"):
		return
	_tell_equipment(id)
	_say(&"smokes", [id, from, speed.limit_length(20.0)])


func _hear_take(id: int, number: int, in_hand: int) -> void:
	var item: String = loot.item_of(number) if loot else ""
	if item == "" or _healing.has(id) or not loot.is_near(number, _place_of(id), REACH) or Gear.is_gun(item) and Gear.stats_of(item) == null or teams[id] != session.DEFENDERS and not _ours.has(number) or not may_interact(id):
		return
	var carried: Gear.Pack = _packs[id]
	item = carried.pickup(item)
	if Gear.gun_of(item) and loot.rounds_of(number) == 0:
		return
	var left := carried.makes_room(item, gun_name(in_hand))
	if left == "" and not carried.can_take(item):
		return
	var rounds: int = loot.rounds_of(number)
	if loot.take(number) == "":
		return
	if left:
		_drop(carried.part_with(left), _place_of(id), id)
	carried.take(item, rounds)
	if item == "helmet":
		_vitals[id].wear_helmet()
	elif Gear.ITEMS[item].has("vest"):
		_vitals[id].wear_vest(carried.vest)
	_say(&"taken", [number, id, item, rounds, left])
	_tell_health(id)


## by: who put it down on purpose, 0 when it fell from the dead.
func _drop(what: Array, at: Vector3, by := 0, settle := false) -> void:
	if loot == null or what.is_empty():
		return
	var there := []
	for i in what.size():
		var turn := i * TAU / what.size()
		var place := at + Vector3(cos(turn), 0, sin(turn)) * (0.26 if what.size() > 1 else 0.0) + Vector3.UP * 0.5
		var number: int = loot.drop(what[i][0], what[i][1], place, -1, settle)
		var placement: Variant = loot.node_of(number).global_transform if settle else place
		there.append([what[i][0], what[i][1], placement, number])
		if teams.get(by, session.DEFENDERS) == session.ATTACKERS:
			_ours[number] = true
	session.tell(0, &"dropped", [there, teams.get(by, session.DEFENDERS) == session.ATTACKERS])


func _tell_health(id: int) -> void:
	var one: Vitals = _vitals[id]
	if one.helmet <= 0: # a broken one is worth nothing, and makes room for another
		_packs[id].helmet = false
	if one.vest <= 0:
		_packs[id].vest = 0
	_tell_equipment(id)
	_say_to(id, &"health", [one.health, one.helmet, one.vest, one.vest_kind])


func _on_body_hit(id: int, zone: int, gun: int, damage: float, at: Vector3, way: Vector3, by: int, far: float, shot: int) -> void:
	hurt(id, zone, gun, damage, at, way, by, far, shot)


## gun: -1 for a blast. far: meters the bullet flew.
func hurt(id: int, zone: int, gun: int, damage: float, at: Vector3, way: Vector3, by: int, far := 10.0, shot := 0) -> void:
	if not _vitals.has(id) or not _rules.can_be_hurt(id) or (admin and admin.enabled(id, "God")):
		return
	if _rules.phase() == MatchRules.FIGHT and id != by and teams.get(by, -1) == teams[id] and _team(teams[id]).size() > MOST_SHOWN_ROLES:
		return
	var armored := is_armored(_vitals[id], gun, zone, shot)
	var lost: float = _vitals[id].hurt(gun, zone, damage, far, shot)
	if _rules.phase() == MatchRules.FIGHT:
		session.record_damage(id, by, lost, _vitals[id].is_dead(), _rules.phase())
	_tell_health(id)
	_say(&"hit", [id, lost, zone, at, way, armored, gun, damage, _vitals[id].is_dead()])
	if _vitals[id].is_dead():
		_healing.erase(id)
		_rules.died(id)
		packages.drop(id)
		_drop(_packs[id].contents(), _place_of(id))
		_packs[id] = Gear.Pack.new()
		_say(&"death", [id, by, zone, way, gun, at, damage])


## Something takes part of a hit there.
static func is_armored(who: Vitals, gun: int, zone: int, shot := 0) -> bool:
	return who.helmet_protects(shot) if gun >= 0 and zone == 0 else who.vest > 0 and (gun < 0 or zone in [1, 2])


## For whoever hears `exploded`: the strength of what just went off.
static func blast_of(from: GameWorld, heavy: bool) -> Vector2:
	return GRENADE if from and from.grenade_owner() >= 0 else BLASTS[heavy]


## People right beside it get it worst; walls that still stand keep it off.
func _on_exploded(_panel: BreakablePanel, at: Vector3, normal: Vector3, heavy: bool) -> void:
	var blast := blast_of(world, heavy)
	var by := _blames if _blames else world.grenade_owner()
	for id: int in teams:
		if _gone.has(id):
			continue
		var chest: Vector3 = _place_of(id) + Vector3.UP * (_states[id][9] * 0.65 if _states.has(id) else 1.2)
		var far := chest.distance_to(at)
		if far < blast.y and BlastEffects.exposed(world, at, normal, chest):
			hurt(id, 1, -1, blast.x * (1.0 - far / blast.y), chest, (chest - at).normalized(), by if by > 0 else id)


## The stripes block players. Charges must touch the first physical surface beyond them.
func charge_surface(eye: Vector3, way: Vector3, id := 0) -> Dictionary:
	var ray := PhysicsRayQueryParameters3D.create(eye, eye + way.normalized() * PLANT_REACH)
	ray.collision_mask &= ~Barriers.LAYER
	var body: CollisionObject3D = player if id == 0 or id == _me else bodies.get(id) as CollisionObject3D
	if body:
		ray.exclude = [body.get_rid()]
	var hit := world.get_world_3d().direct_space_state.intersect_ray(ray)
	return hit if hit and hit.collider is BreakablePanel else {}


func _hear_plant(id: int, item: String, number: int, at: Vector3, normal: Vector3) -> void:
	if not _rules.may_plant(id) or item not in CHARGES or normal.length() < 0.5:
		return
	var panel := world.panel_by_number(number)
	if not panel or not _states.has(id):
		return
	# Reconstruct a guest's eye from the last known pose. Never trust a supplied ray origin.
	var eye := player.camera.global_position
	if id != _me:
		var pose := _read_state(_states[id])
		var height := clampf(pose.height, Player.PRONE_HEIGHT, Player.STAND_HEIGHT)
		eye = pose.pos + Vector3.UP * (height - Player.EYES_BELOW_TOP)
		eye += Basis(Vector3.UP, pose.yaw).x * pose.lean * Player.LEAN_OUT[0]
	if eye.is_equal_approx(at):
		return
	var hit := charge_surface(eye, at - eye, id)
	if not hit or hit.collider != panel or hit.position.distance_to(at) > 0.05 or hit.normal.dot(normal.normalized()) < 0.95:
		return
	if not _packs[id].spend(item):
		return
	_tell_equipment(id)
	_say(&"planted", [_next_number, number, hit.position, hit.normal, item == "charge", id])
	_next_number += 1


func _hear_set_off(id: int, item: String, token: int) -> void:
	if not _rules.may_detonate(id) or token == 0 or token != _fight_token:
		return
	for number: int in _planted.keys():
		if not _planted.has(number) or _planted[number].by != id or _planted[number].item != item:
			continue
		var charge: Dictionary = _planted[number]
		_say(&"blown", [number])
		_blames = id
		world.blast(charge.panel, charge.at, charge.heavy)
		_blames = 0


func _may_treat(id: int) -> bool:
	return _rules.phase() in [MatchRules.LOOTING, MatchRules.FIGHT] and may_interact(id)


func _tell_treatment(id: int) -> void:
	_say_to(id, &"healing", [_kit_serials[id], _healing.get(id, 0.0) / HEAL.y, _packs[id].items.get("medkit", 0)])


func _hear_medkit(id: int, request: int, start: bool) -> void:
	var last: int = _kit_serials.get(id, 0)
	if not start:
		if request == last and _healing.erase(id):
			_tell_health(id)
			_tell_treatment(id)
		return
	if request <= last or _healing.has(id):
		return
	_kit_serials[id] = request
	if _may_treat(id) and _vitals[id].health < 100 and _packs[id].spend("medkit"):
		_healing[id] = HEAL.x
		_tell_equipment(id)
	_tell_treatment(id) # zero seconds explicitly rejects the request


## For Session: somebody's game is gone.
func player_left(id: int) -> void:
	if not _on or not bodies.has(id) or _rules == null:
		return
	_drop(_packs[id].contents() if not _gone.has(id) else [], _place_of(id))
	_healing.erase(id)
	if admin:
		admin.forget(id)
	packages.drop(id)
	_rules.left(id)
	_say(&"went", [id])


# --- what happened, on every computer ---

func _on_phase(about: Array) -> void:
	var before := phase
	phase = about[0]
	time_left = about[1]
	winner = about[2]
	how = about[3]
	session.score = about[4]
	_fight_token = about[5]
	timer_frozen = about.size() > 6 and about[6]
	if phase != before:
		outside.clear()
		if phase not in [MatchRules.LOOTING, MatchRules.FIGHT]:
			_clear_medkit()
		_hold_back()
		print("Round %d: %s" % [session.round.get("number", 0), ["waiting", "countdown", "looting", "fight", "over"][phase]]) # for the log, when somebody reports a problem
		phase_began.emit(phase)


func _on_outside(about: Array) -> void:
	var id: int = about[0]
	if phase == MatchRules.FIGHT and my_team() == session.ATTACKERS and teams.get(id) == session.DEFENDERS and not is_dead(id) and about[1]:
		outside.marked[id] = true
	else:
		outside.marked.erase(id)


## A generic team alert; no identity or position is sent.
func _on_defender_outside(_about: Array) -> void:
	if phase == MatchRules.FIGHT and my_team() == session.DEFENDERS:
		told.emit("A defender is outside")


## Only to the defender concerned: [SAFE, WARNED or MARKED, seconds until marked].
func _on_exposed(about: Array) -> void:
	var mine: bool = phase == MatchRules.FIGHT and my_team() == session.DEFENDERS and not is_dead()
	outside.own = about[0] if mine else outside.SAFE
	outside.own_left = about[1]


func _tell_equipment(id: int) -> void:
	var items: PackedInt64Array = _packs[id].appearance()
	if appearances.get(id) != items and not is_dead(id):
		_say(&"equipment", [id, items])


func _on_equipment(about: Array) -> void:
	var id: int = about[0]
	if not bodies.has(id) or is_dead(id):
		return
	appearances[id] = about[1]
	if bodies[id].has_method("show_equipment"):
		bodies[id].show_equipment(about[1])


func _on_people(about: Array) -> void:
	for id: int in about[0]:
		if bodies.has(id) and not _gone.has(id):
			bodies[id].take_state(_read_state(about[0][id]), about[0][id][0])


func _on_shots(about: Array) -> void:
	var id: int = about[0]
	if bodies.has(id):
		bodies[id].shoot()
	someone_shot.emit(id, about[1], about[2])
	if id != _me and not is_host():
		world.fire(about[1], about[2], about[3].normalized(), Gear.stats_of(gun_name(about[1])).stray, about[4], id)


func _on_blows(about: Array) -> void:
	if bodies.has(about[0]):
		bodies[about[0]].strike()
	someone_struck.emit(about[0], about[1], about[2])


func _on_climbs(about: Array) -> void:
	someone_climbs.emit(about[0], about[1])


func _on_reloads(about: Array) -> void:
	if bodies.has(about[0]):
		bodies[about[0]].reload(about[1])
	someone_reloads.emit(about[0], about[1], about[2])


func _on_door_now(about: Array) -> void:
	var door := world.panel_by_number(about[0])
	if door:
		world.set_door(door, about[1], about[2])
		if about[3]:
			world.fling_door(door)
			world.door_burst.emit(door, door.global_position, Vector3.ZERO)
		elif doors:
			world.door_used.emit(door, not is_zero_approx(about[2]))


func _on_smokes(about: Array) -> void:
	if about[0] != _me: # mine has left my hand already
		world.throw_smoke(about[1], about[2])


func _on_taken(about: Array) -> void:
	if _on and not is_host():
		loot.take(about[0])
	someone_took.emit(about[1], about[2])
	if about[1] != _me:
		return
	var item: String = about[2]
	var held := false # the gun that makes room was the one in hand
	if about[4]:
		held = rifle.is_armed() and rifle.stats == Gear.stats_of(about[4])
		pack.part_with(about[4])
		rifle.lose_gun(Gear.stats_of(about[4]))
	pack.take(item, about[3])
	if Gear.is_gun(item):
		rifle.add_gun(Gear.stats_of(item), pack.rounds[item])
		if held:
			rifle.switch_to(rifle.guns.find(Gear.stats_of(item)))
	elif Gear.gun_of(item) and Gear.stats_of(Gear.gun_of(item)):
		rifle.add_magazine(Gear.stats_of(Gear.gun_of(item)), about[3] if about[3] >= 0 else Gear.magazine_of(Gear.gun_of(item)))
	told.emit(Gear.title_of(item))
	carries_changed.emit()


func _on_dropped(about: Array) -> void:
	for one: Array in about[0]:
		if one[2] is Transform3D:
			loot.place_drop(one[0], one[1], one[3], one[2])
		else:
			loot.drop(one[0], one[1], one[2], one[3])
		if about[1]:
			_ours[one[3]] = true


## Where something came to lie that fell off its furniture.
func _on_lies(about: Array) -> void:
	loot.lay(about[0], about[1])


func _on_health(about: Array) -> void:
	vitals.health = about[0]
	vitals.vest_kind = about[3]
	vitals.helmet = about[1]
	vitals.vest = about[2]
	pack.helmet = about[1] > 0
	pack.vest = about[3] if about[2] > 0 else 0
	carries_changed.emit()


func _on_hit(about: Array) -> void:
	if about[0] == _me and about[6] < 0 and not about[8]:
		player.blast_push(BlastEffects.velocity(about[4], about[7]))
	was_hurt.emit(about[0], about[1], about[2], about[3], about[4])
	body_struck.emit(bodies.get(about[0]), about[2], about[1], about[3], about[4], about[5], about[6], about[8])


func _on_death(about: Array) -> void:
	var id: int = about[0]
	if _gone.has(id):
		return
	_gone[id] = true
	outside.forget(id)
	appearances.erase(id)
	if bodies.has(id):
		if id == _me:
			_unseen.show()
		bodies[id].die(about[3], about[2], about[4], about[5], about[6])
	body_fell.emit(bodies.get(id), about[4], about[2], about[5], about[3], about[6])
	if id == _me:
		_clear_medkit()
		outside.own = outside.SAFE
		pack = Gear.Pack.new()
		_arm()
		_hold_back()
	someone_died.emit(id, about[1])


func _on_walls(about: Array) -> void:
	world.apply_changes(about[0])


func _on_planted(about: Array) -> void:
	if about[5] == _me:
		pack.spend("charge" if about[4] else "strip") # only after host acceptance
	var panel := world.panel_by_number(about[1])
	if panel == null:
		return
	var node := ChargeModel.make("charge" if about[4] else "strip")
	panel.add_child(node)
	node.stick(world, about[2], about[3])
	_planted[about[0]] = {"node": node, "by": about[5], "heavy": about[4], "item": "charge" if about[4] else "strip", "panel": panel, "at": about[2]}
	carries_changed.emit()


func _on_blown(about: Array) -> void:
	if _planted.has(about[0]):
		if is_instance_valid(_planted[about[0]].node):
			_planted[about[0]].node.queue_free()
		_planted.erase(about[0])
		carries_changed.emit()


func _on_healing(about: Array) -> void:
	if about[0] != _kit_request or is_dead() or not medkit_pending and healing_left <= 0:
		return
	var left: float = about[1]
	if medkit_pending:
		# Even if cancelled in transit, an accepted use has already spent one.
		medkit_pending = false
		if about[2] > 0:
			pack.items["medkit"] = about[2]
		else:
			pack.items.erase("medkit")
		carries_changed.emit()
		if medkit_equipped:
			if left > 0:
				heals.emit(left)
			else:
				told.emit("Cannot treat now")
	if medkit_equipped:
		healing_left = left
		if left <= 0:
			_clear_medkit()


func _on_packages(about: Array) -> void:
	packages.take_state(about[0])


func _on_went(about: Array) -> void:
	var id: int = about[0]
	_gone[id] = true
	outside.forget(id)
	appearances.erase(id)
	_states.erase(id)
	if bodies.has(id):
		bodies[id].queue_free()
		bodies.erase(id)
	told.emit(name_of(id) + " has left the game")


# --- what my player does ---

## Asks for a thing that lies in reach.
func want(number: int) -> void:
	var item := pack.pickup(loot.item_of(number))
	if not item or medkit_equipped or _on and (not may_move() or scouting() or not may_take(number)):
		return
	if Gear.gun_of(item) and loot.rounds_of(number) == 0:
		told.emit("No rounds left")
		return
	var in_hand := rifle.stats.gun if rifle.is_armed() else -1
	if pack.why_not(item):
		told.emit(pack.why_not(item))
	elif _on:
		_ask(&"take", [number, in_hand])
	elif item:
		var left := pack.makes_room(item, gun_name(in_hand))
		if not left and not pack.can_take(item):
			return
		var rounds: int = loot.rounds_of(number)
		loot.take(number)
		if left:
			for one: Array in pack.with_magazines(left):
				loot.drop(one[0], one[1], _before(player.global_position, player.rotation.y) + Vector3.UP * 0.5)
		_on_taken([number, _me, item, rounds, left])


func take_package(number: int) -> void:
	_ask(&"grab", [number])


func put_package_down() -> void:
	_ask(&"put_package", [])


## Requests a drop as soon as the inventory cell is clicked.
func lay_down(item: String, rounds := -1) -> bool:
	if not loot or medkit_equipped or item == "medkit" and medkit_pending:
		return false
	if _on and (not may_move() or scouting()):
		return false
	var gun := item if Gear.is_gun(item) else Gear.gun_of(item)
	if gun and rifle.is_armed() and Gear.stats_of(gun) == rifle.stats and rifle.has_reload_in_progress():
		return false
	if Gear.is_gun(item):
		if not item in pack.guns or _pending_lays.has(item):
			return false
	elif gun:
		if not rounds in pack.magazines.get(gun, []):
			return false
	elif not has_item(item):
		return false
	if _on:
		_pending_lays[item] = int(_pending_lays.get(item, 0)) + 1
		_ask(&"lay", [item, rounds])
	else:
		var left: int = rifle.rounds_in(Gear.stats_of(item)) if Gear.is_gun(item) else rounds if gun else -1
		if not _finish_lay(item, rounds):
			return false
		var at := _before(player.global_position, player.rotation.y) + Vector3.UP * 0.5
		loot.drop(item, left, at, -1, true)
	return true


func _on_lay_result(about: Array) -> void:
	var item: String = about[0]
	var pending: int = _pending_lays.get(item, 0)
	if pending > 1:
		_pending_lays[item] = pending - 1
	else:
		_pending_lays.erase(item)
	if about[2]:
		_finish_lay(item, about[1])


func _finish_lay(item: String, rounds: int) -> bool:
	if not pack.lay_down(item, rounds):
		return false
	if Gear.is_gun(item):
		rifle.lose_gun(Gear.stats_of(item))
	elif Gear.gun_of(item):
		rifle.lose_magazine(Gear.stats_of(Gear.gun_of(item)), rounds)
	carries_changed.emit()
	return true


func gun_drop_pending(gun: int) -> bool:
	return _pending_lays.has(gun_name(gun))


func reload_drop_pending(gun: int) -> bool:
	return gun_drop_pending(gun) or _pending_lays.has("ammo_" + gun_name(gun))


## For trying things out in free play: every gun, the best vest and full magazines.
func practice_pack() -> void:
	pack = Gear.Pack.new()
	pack.take("vest_heavy")
	for gun: WeaponStats in rifle.guns:
		pack.guns.append(gun_name(gun.gun))
		pack.rounds[pack.guns[-1]] = gun.magazine
	fill_magazines()
	for gun in pack.guns: # with everything carried the pouches would run out
		if pack.guns.size() > Gear.MOST_GUNS and pack.magazines.get(gun, []).size() < 2:
			pack.magazines[gun] = [Gear.magazine_of(gun), Gear.magazine_of(gun)]
	_arm()


## Full guns, as many full magazines as fit, the same number for each gun, and charges to try out.
func fill_magazines() -> void:
	var in_hand := rifle.stats
	pack.magazines.clear()
	for gun in pack.guns:
		pack.rounds[gun] = Gear.magazine_of(gun)
	for i in pack.room() if pack.guns else 0:
		pack.take("ammo_" + pack.guns[i % pack.guns.size()])
	pack.items["strip"] = 4
	pack.items["charge"] = 2
	_arm()
	rifle.switch_to(rifle.guns.find(in_hand))


func use_door(door: BreakablePanel, eye: Vector3, opening: bool) -> void:
	_ask(&"door", [world.panel_number(door), eye, opening])


## My fist or gun butt gets there.
func strike(eye: Vector3, way: Vector3, butt: bool) -> void:
	_ask(&"blow", [eye, way, butt])


## Walks or climbs against a window.
func push_glass(pane: BreakablePanel, at: Vector3, way: Vector3) -> void:
	if pane.hole_area() > 0 and Time.get_ticks_msec() >= _next_push:
		_next_push = Time.get_ticks_msec() + 100
		_ask(&"glass", [world.panel_number(pane), at, way])


## I climb over a ledge there.
func climb(at: Vector3) -> void:
	_ask(&"climb", [at])


## I push what is left of a window out of my way.
func clear_window(part: BreakablePanel, at: Vector3) -> void:
	_ask(&"clear", [world.panel_number(part), at])


## The can has just left my hand.
func threw_smoke(from: Vector3, speed: Vector3) -> void:
	pack.spend("smoke")
	carries_changed.emit()
	_ask(&"smoke", [from, speed])


func has_item(item: String) -> bool:
	return pack.items.get(item, 0) > _pending_lays.get(item, 0)


## Those that stick to walls now. item: "strip" or "charge", or "" for both.
func charges(mine := false, item := "") -> int:
	return _planted.values().filter(func(one: Dictionary) -> bool: return (not mine or one.by == _me) and item in ["", one.item]).size()


## Sticks a charge to this wall. False when that isn't possible. In free play it happens right here.
func plant(item: String, panel: BreakablePanel, at: Vector3, normal: Vector3) -> bool:
	if _on and not may_plant() or panel == null or item not in CHARGES or not has_item(item):
		return false
	if _on:
		_ask(&"plant", [item, world.panel_number(panel), at, normal])
	else:
		_on_planted([_next_number, world.panel_number(panel), at, normal, item == "charge", _me])
		_next_number += 1
	return true


## The switch: all of mine of this kind go off.
func set_off(item: String) -> void:
	if _on:
		if may_detonate():
			_ask(&"set_off", [item, _fight_token])
		return
	for number: int in _planted.keys():
		if _planted.has(number) and _planted[number].item == item:
			var charge: Dictionary = _planted[number]
			_on_blown([number])
			if is_instance_valid(charge.panel):
				world.blast(charge.panel, charge.at, charge.heavy)


func equip_medkit() -> bool:
	if not _on or not may_move() or scouting() or phase == MatchRules.OVER or medkit_pending:
		return false
	if not has_item("medkit"):
		told.emit("No medkit")
		return false
	medkit_equipped = true
	return true


func use_medkit() -> bool:
	if not medkit_equipped or medkit_pending or healing_left > 0:
		return false
	if vitals.health >= 100:
		told.emit("You are not hurt")
		return false
	_kit_request += 1
	medkit_pending = true
	_ask(&"medkit", [_kit_request, true])
	return true


func cancel_medkit() -> void:
	if not medkit_equipped:
		return
	medkit_equipped = false
	if medkit_pending or healing_left > 0:
		healing_left = 0.0
		_ask(&"medkit", [_kit_request, false])


func _clear_medkit() -> void:
	medkit_equipped = false
	medkit_pending = false
	healing_left = 0.0


## For trying things out, on the host only: puts something into my pack.
func give_item(item: String) -> void:
	if is_host() and _packs.has(_me):
		if not _packs[_me].take(item):
			return
		pack.take(item)
		_tell_equipment(_me)
		if item == "helmet":
			_vitals[_me].wear_helmet()
			_tell_health(_me)
			return
		carries_changed.emit()


func throw_grenade(item: String, at: Vector3, speed: Vector3) -> void:
	if is_on():
		# Spend only after the host accepts; rejected requests leave the pack intact.
		_ask(&"grenade", [item, at, speed])
	else:
		grenades.spawn(grenades.next_number(), item, 0, at, speed)


func _hear_grenade(id: int, item: String, at: Vector3, speed: Vector3) -> void:
	if item not in ["frag", "flash"] or not _rules.may_fight(id) or at.distance_to(_place_of(id)) > REACH:
		return
	if not _packs[id].spend(item):
		return
	_tell_equipment(id)
	_say(&"grenades", [grenades.next_number(), item, id, at, speed.limit_length(20.0)])


func _on_grenades(about: Array) -> void:
	if about[2] == _me:
		pack.spend(about[1])
		carries_changed.emit()
	grenades.spawn(about[0], about[1], about[2], about[3], about[4])


func burst_grenade(number: int, item: String, owner: int, at: Vector3) -> void:
	if is_on() and not is_host():
		return
	if item == "frag" and is_on():
		for id: int in teams:
			if _gone.has(id):
				continue
			var chest: Vector3 = _place_of(id) + Vector3.UP * (_states[id][9] * 0.65 if _states.has(id) else 1.2)
			var distance := at.distance_to(chest)
			if distance < 7.0 and world.is_clear(at, chest):
				hurt(id, 1, -1, 180.0 * (1.0 - distance / 7.0), chest, at.direction_to(chest), owner)
	if is_on():
		_say(&"grenade_burst", [number, item, at])
	else:
		_on_grenade_burst([number, item, at])


func _on_grenade_burst(about: Array) -> void:
	grenades.burst(about[0], about[1], about[2])
	grenade_detonated.emit(about[1], about[2])

class_name Soldiers
extends Node3D
## Soldiers for trying things out: they stand still, take hits with armor and all like players do, and fall. DevTools puts them there.

const BlastEffects := preload("res://scripts/blast_effects.gd")

signal told(text: String) ## something to read for a moment
signal died(one: Avatar)
signal body_struck(body: Node3D, zone: int, lost: float, at: Vector3, way: Vector3, armored: bool, gun: int, fatal: bool) ## for Gore
signal body_fell(body: Node3D, gun: int, zone: int, at: Vector3, way: Vector3, force: float)

const MOST := 8 ## the oldest leaves for a new one
const FAR := 15.0 ## meters at most from whoever puts them there
const FIRST := 1000 ## their numbers start above any player's
const ZONES: Array[String] = ["Head", "Chest", "Belly", "Arm", "Leg"]
const TELL_EVERY := 0.05 ## seconds between two states, as from the network

@export var world: GameWorld

var _all: Array[Avatar] = [] ## oldest first
var _about := {} ## by number: {vitals, state, title}
var _next := FIRST
var _next_role := [0, 0]
var _clock := 0.0
var _wait := 0.0


func _ready() -> void:
	Avatar.prepare(self)
	world.body_hit.connect(_on_body_hit)
	world.exploded.connect(_on_exploded)


## One stands where somebody with these eyes looks, turned towards them. Null when there is no room.
func spawn(is_friend: bool, eye: Vector3, ahead: Vector3) -> Avatar:
	var place := _place(eye, ahead)
	if not place.is_finite():
		told.emit("No room there")
		return null
	while _all.size() >= MOST:
		_leave(_all[0])
	var roles := Gear.ROLES.keys()
	var role: String = roles[_next_role[int(is_friend)] % roles.size()] # one after another, for every kind of armor
	_next_role[int(is_friend)] += 1
	var what: Dictionary = Gear.ROLES[role]
	var vitals := Vitals.new()
	if what.helmet:
		vitals.wear_helmet()
	if what.vest:
		vitals.wear_vest(what.vest)
	var stats := Gear.stats_of(what.gun)
	var one := Avatar.new()
	one.name = "Soldier%d" % _next
	one.world = world
	one.number = _next
	one.team = int(is_friend) # friends look like defenders
	one.is_host_side = true
	add_child(one)
	one.global_position = place
	one.show_side(is_friend)
	var way := eye - place
	_about[_next] = {"vitals": vitals, "title": "%s %s" % ["Friendly" if is_friend else "Enemy", what.title.to_lower()], "state": {"pos": place, "yaw": atan2(-way.x, -way.z),
			"pitch": 0.0, "velocity": Vector3.ZERO, "height": Avatar.STAND, "in_air": false, "gun": stats.gun if stats else -1, "torch": false}}
	_all.append(one)
	one.take_state(_about[_next].state, _clock)
	var pack := Gear.Pack.of_role(role)
	one.show_equipment(pack.appearance())
	var worn := Gear.Pack.new() # nothing drops from a soldier, so armor stays on the body
	worn.helmet = pack.helmet
	worn.vest = pack.vest
	one.stays_on = worn.appearance()[0]
	_next += 1
	var wears: Array[String] = []
	if what.vest:
		wears.append("heavy vest" if what.vest == 2 else "light vest")
	if what.helmet:
		wears.append("helmet")
	told.emit("%s: %s" % [_about[one.number].title, ", ".join(wears) if wears else "no armor"])
	return one


func count() -> int:
	return _all.size()


func vitals_of(one: Avatar) -> Vitals:
	return _about[one.number].vitals


func _physics_process(delta: float) -> void:
	_clock += delta
	_wait -= delta
	if _wait > 0.0:
		return
	_wait = TELL_EVERY
	for one in _all:
		one.take_state(_about[one.number].state, _clock)


## The floor under the place looked at, a little nearer when something is in the way.
func _place(eye: Vector3, ahead: Vector3) -> Vector3:
	var space := get_world_3d().direct_space_state
	var people: Array[RID] = []
	for player: CollisionObject3D in get_tree().get_nodes_in_group(&"players"):
		people.append(player.get_rid())
	var ray := PhysicsRayQueryParameters3D.create(eye, eye + ahead * FAR, 1, people)
	var hit := space.intersect_ray(ray)
	var spot: Vector3 = hit.position if hit else eye + ahead * FAR
	var body := CapsuleShape3D.new()
	body.radius = Avatar.RADIUS
	body.height = Avatar.STAND - 0.1
	var fits := PhysicsShapeQueryParameters3D.new()
	fits.shape = body
	fits.collision_mask = 1
	var back := Vector3(-ahead.x, 0, -ahead.z).normalized()
	for step in 12:
		var from := spot + back * (0.05 + step * 0.2)
		if (from - eye).dot(back) > -0.7: # as near as that it would stand in whoever looks
			break
		from.y = maxf(spot.y, minf(eye.y, spot.y + 1.0)) + 0.1
		var ground := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 12, 1, people))
		if ground.is_empty() or ground.normal.y < 0.7:
			continue
		fits.transform.origin = ground.position + Vector3.UP * (Avatar.STAND / 2 + 0.06)
		if space.intersect_shape(fits, 1).is_empty():
			return ground.position
	return Vector3.INF


func _on_body_hit(id: int, zone: int, gun: int, damage: float, at: Vector3, way: Vector3, _by: int, far: float, shot: int) -> void:
	if _about.has(id):
		_hurt(_body_of(id), gun, zone, damage, at, way, far, shot)


func _on_exploded(_panel: BreakablePanel, at: Vector3, normal: Vector3, heavy: bool) -> void:
	var blast := Match.blast_of(world, heavy)
	for one: Avatar in _all.duplicate():
		var chest := one.global_position + Vector3.UP * 1.2
		var far := chest.distance_to(at)
		if far < blast.y and BlastEffects.exposed(world, at, normal, chest):
			_hurt(one, -1, 1, blast.x * (1.0 - far / blast.y), chest, (chest - at).normalized())


func _hurt(one: Avatar, gun: int, zone: int, damage: float, at: Vector3, way: Vector3, far := 10.0, shot := 0) -> void:
	if one == null or one.is_dead:
		return
	var vitals := vitals_of(one)
	var armored := Match.is_armored(vitals, gun, zone, shot)
	var lost := vitals.hurt(gun, zone, damage, far, shot)
	body_struck.emit(one, zone, lost, at, way, armored, gun, vitals.is_dead())
	var where := "Blast" if gun < 0 else ZONES[zone]
	if not vitals.is_dead():
		told.emit("%s: %d health left" % [where, ceili(vitals.health)])
		return
	told.emit("%s: dead" % where)
	one.die(way, zone, gun, at, damage)
	body_fell.emit(one, gun, zone, at, way, damage)
	died.emit(one)


func _body_of(id: int) -> Avatar:
	for one in _all:
		if one.number == id:
			return one
	return null


func _leave(one: Avatar) -> void:
	_all.erase(one)
	_about.erase(one.number)
	one.queue_free()

class_name Gore
extends Node3D
## Blood and torn bodies: what sprays out of somebody who is hit, what it leaves on walls, floor and clothes, and what comes
## off when the shot that kills was a heavy one. Only for show, the same on every computer up to chance.

const FLESH := 6 ## for Debris and Particles, after the wall materials
const BlastEffects := preload("res://scripts/blast_effects.gd")
const MOST := 768 ## stains, the oldest goes first. All are drawn in one go
const PIXEL := 0.017 ## meters
const SOAKS := 64 ## so many of the newest stains still take in more
const WIDEST := 1.2 ## meters a stain grows to that way
const POOL := 1.1 ## meters across when it has grown
const POOL_TIME := 14.0
const SPURTS := 3.2 ## seconds a stump bleeds
const BLOWS := 15 ## fist and gun butt come after all guns, and tear nothing off
const HEAVY: Array[int] = [2, 3, 4, 5, 7, 9, 10, 11, 12, 14] ## guns that tear the body: all but small pistols and SMGs
const TORN := 70.0 ## damage of a blast that takes limbs off
const BLOWN_UP := 105.0 ## and that leaves nothing whole
const PELLETS := {5: 8} ## by gun: how many share its kick
const HURTS: Array[float] = [42.0, 27.0, 44.0, 37.0, 125.0, 24.8, 33.0, 68.0, 28.0, 78.0, 36.0, 40.0, 44.0, 24.0, 35.0] ## by gun: what a bullet does to the dead, see core/tuning.h
const LIMB_HOLDS := 90.0 ## damage a dead arm, leg or head takes before it comes off
const TRUNK_HOLDS := 260.0 ## and chest or belly before the next limb goes
const SETTLED := 3 ## physics frames after a death in which bullets still belong to the living
const OWN_BLAST := 20 ## the same for blasts: whoever one of them killed is not struck by it again
const SPRAY := 3.5 ## meters behind somebody at which a wall still gets its share
const SPRAY_SPEED := 9.0 ## m/s, as Particles.blood()
const THICK: Array[float] = [0.2, 0.26, 0.26, 0.1, 0.14] ## by zone: meters from where a bullet goes in to where it comes out
const LIMBS: Array[String] = ["LeftElbow", "RightElbow", "LeftKnee", "RightKnee", "LeftShoulder", "RightShoulder"]

@export var world: GameWorld
@export var particles: Particles
@export var debris: Debris
@export var props: Props
@export var sounds: Sounds

var _stains: MultiMeshInstance3D
var _next := 0
var _places: Array[Dictionary] = [] ## by stain: {at, wide, panel}
var _pools: Array[Dictionary] = [] ## still growing
var _wounds: Array[Dictionary] = [] ## stumps that bleed: {marker, left}
var _sprayed: Array[Dictionary] = [] ## on their way to a wall: {from, to, wide, wait}
var _fired: Array[Dictionary] = [] ## shots just heard of: {from, gun, frame}
var _rounds := {} ## bullets in flight while somebody lies dead, by id: Round
var _others: Array[RID] = [] ## all people, for rays
var _others_at := -1


class Round:
	var at: Vector3
	var gun := 0
	var born := 0 ## physics frame
	var struck: Array[Avatar] = []


func _ready() -> void:
	top_level = true
	var card := QuadMesh.new()
	card.size = Vector2.ONE
	_stains = MultiMeshInstance3D.new()
	_stains.multimesh = MultiMesh.new()
	_stains.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_stains.multimesh.use_custom_data = true
	_stains.multimesh.mesh = card
	_stains.multimesh.instance_count = MOST
	_stains.multimesh.visible_instance_count = 0
	var look := ShaderMaterial.new()
	look.shader = load("res://shaders/blood.gdshader")
	_stains.material_override = look
	_stains.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_stains.custom_aabb = AABB(Vector3.ONE * -500, Vector3.ONE * 1000)
	add_child(_stains)
	WarmUp.prepare(card, look, true, false, true)
	particles.blood_landed.connect(_on_blood_landed)
	if world:
		world.pieces_broken.connect(_on_pieces_broken)
		world.bullet_fired.connect(_on_bullet_fired)
		world.bullet_ended.connect(_on_bullet_ended)
		world.exploded.connect(_on_exploded)


func stains() -> int:
	return _places.filter(func(one: Dictionary) -> bool: return one.wide > 0.0).size()


# --- what happens to somebody ---

## A bullet or a blast struck this one. lost: health it cost.
func hit(one: Avatar, zone: int, lost: float, at: Vector3, way: Vector3, _armored: bool, gun: int, fatal: bool) -> void:
	if not fatal:
		_bleed(at, way, lost, gun, zone)
	if one and one.is_visible_in_tree():
		one.flinch(way, zone, lost)
		if lost >= 1.0:
			one.body.wound(at, clampf(0.035 + lost * 0.0009, 0.04, 0.10))


## This one has just died and begins to fall. gun: below 0 for a blast; force: the damage it did.
func fell(one: Avatar, gun: int, zone: int, at: Vector3, way: Vector3, force: float) -> void:
	_bleed(at, way, force, gun, zone)
	if one == null:
		return
	_pools.append({"one": one, "wait": 1.0, "stain": -1, "grown": 0.0})
	var cuts := cuts_for(gun, zone, force, one.number, one.body.nearest_cut(at))
	if cuts:
		_tear(one, cuts, gun, zone, at, way, one.velocity * 0.5)


## Takes these pieces off and throws them about.
func _tear(one: Avatar, cuts: Array[String], gun: int, zone: int, at: Vector3, way: Vector3, along: Vector3) -> void:
	if sounds:
		sounds.at("gore", at)
	var burst := gun in HEAVY and zone == 0
	var middle := one.body.middle() - Vector3.UP * 0.3 if one.is_dead else one.global_position + Vector3.UP * 0.9
	for part in one.body.take_apart(cuts):
		if burst and part.name == "Head":
			continue # there is nothing left of it
		var out: Vector3 = (part.at.origin - middle).normalized()
		var speed: Vector3 = along + (way * 4.5 + out * 2.5 + Vector3.UP * 2.2 if gun < 0 else way * 2.4 + Vector3.UP * 1.2) * randf_range(0.7, 1.2)
		props.toss_in(part.meshes[0], part.at, speed, part.mass, part.stuff, part.meshes.slice(1))
	for cut in cuts:
		var marker := one.body.marker(cut)
		if marker:
			_wounds.append({"marker": marker, "left": SPURTS})
			_chunks(marker.global_position, way, 9 if burst else 5)
	if burst:
		_chunks(at, way, 10)
		debris.burst(at, way, Kit.DRYWALL, 5, 4.0, 0.016) # bone
	elif cuts.size() > 3:
		_chunks(middle, way, 16)


## Where a body comes apart. at_wound: the joint nearest to where it was struck.
static func cuts_for(gun: int, zone: int, force: float, number: int, at_wound: String) -> Array[String]:
	var cuts: Array[String] = []
	if gun >= BLOWS:
		return cuts
	if gun in HEAVY:
		if zone == 0:
			cuts.append("Neck")
		elif zone >= 3 and at_wound:
			cuts.append(at_wound)
	elif gun < 0 and force >= BLOWN_UP:
		cuts.assign(AvatarBody.CUTS.keys())
	elif gun < 0 and force >= TORN:
		var first := number * 7 % LIMBS.size() # the same ones on every computer
		cuts.append(LIMBS[first])
		cuts.append(LIMBS[(first + 3) % LIMBS.size()])
	return cuts


func _chunks(at: Vector3, way: Vector3, amount: int) -> void:
	for i in amount:
		debris.throw(at, (way + Vector3(randf_range(-1, 1), randf_range(-0.1, 1.2), randf_range(-1, 1))) * randf_range(1.0, 4.0), FLESH, randf_range(0.025, 0.075))


# --- blood in the air ---

## It leaves where the bullet comes out, or all over on the side away from a blast, and what is behind gets sprayed.
func _bleed(at: Vector3, way: Vector3, force: float, gun: int, zone: int) -> void:
	particles.blood(at, way, force, gun < 0, 0.0 if gun < 0 else THICK[clampi(zone, 0, 4)])
	if force < 5.0 or gun >= BLOWS:
		return
	var strong := clampf(force / 55.0, 0.45, 1.7)
	var wide := 0.9 if gun < 0 else 0.24
	for i in ceili((9.0 if gun < 0 else 7.0) * strong):
		var aside := Vector3(randfn(0, 1), randfn(0, 1), randfn(0, 1)) * wide if i else Vector3.ZERO # the first goes straight on
		var ahead := (way + aside).normalized()
		var on := _ray(at, at + ahead * SPRAY)
		if on.is_empty():
			continue
		var far := at.distance_to(on.position)
		var near := 1.0 - far / SPRAY
		if i and randf() > near * 1.25: # a far wall gets less of it
			continue
		var size := lerpf(0.11, 0.58, near) * strong * randf_range(0.65, 1.15) * (1.5 if i == 0 else 1.0)
		_sprayed.append({"from": on.position + on.normal * 0.05, "to": on.position - on.normal * 0.05, "wide": clampf(size, 0.12, 1.0), "wait": far / SPRAY_SPEED})


func _spray_lands(delta: float) -> void:
	for spray: Dictionary in _sprayed.duplicate():
		spray.wait -= delta
		if spray.wait <= 0.0:
			_sprayed.erase(spray)
			var on := _ray(spray.from, spray.to) # the bullet may have taken that piece of wall along
			if on:
				stain(on, spray.wide, false, true)


# --- the dead ---

## A shot is heard of before the world sends its bullets off. Any kind unknown counts as a pistol.
func note_shot(gun: int, from: Vector3) -> void:
	_fired.append({"from": from, "gun": gun, "frame": Engine.get_physics_frames()})


func _dead() -> Array[Avatar]:
	var found: Array[Avatar] = []
	for one: Node in get_tree().get_nodes_in_group(&"avatars"):
		if one is Avatar and one.is_dead and one.body.ragdoll and not one.body.ragdoll.is_gone() and one.is_visible_in_tree():
			found.append(one)
	return found


func _on_bullet_fired(id: int, at: Vector3, _way: Vector3) -> void:
	if _dead().is_empty():
		return
	var one := Round.new()
	one.at = at
	one.born = Engine.get_physics_frames()
	for shot in _fired:
		if shot.from.distance_squared_to(at) < 0.0001:
			one.gun = shot.gun
	_rounds[id] = one


## Where a wall stopped it is as far as it got, so nobody behind that is struck.
func _on_bullet_ended(id: int, at: Vector3) -> void:
	if _rounds.has(id):
		_fly(_rounds[id], at)
		_rounds.erase(id)


func _follow_bullets() -> void:
	while _fired and _fired[0].frame < Engine.get_physics_frames() - 2:
		_fired.pop_front()
	if _rounds.is_empty():
		return
	var ids := world.bullet_ids()
	var places := world.bullet_positions()
	var flying := {}
	for i in ids.size():
		if _rounds.has(ids[i]):
			flying[ids[i]] = _rounds[ids[i]]
			_fly(_rounds[ids[i]], places[i])
	_rounds = flying


## The core no longer knows the dead, so each step of a bullet is held against them here. It flies on as if nothing was there.
func _fly(one: Round, to: Vector3) -> void:
	var from := one.at
	one.at = to
	if from.is_equal_approx(to):
		return
	for body in _dead():
		if body in one.struck or one.born <= body.died_at + SETTLED:
			continue
		var on: Dictionary = body.body.ragdoll.meets(from, to)
		if on:
			one.struck.append(body)
			shoot_dead(body, on.piece, on.zone, one.gun, on.at, from.direction_to(to))


func shoot_dead(one: Avatar, piece: String, zone: int, gun: int, at: Vector3, way: Vector3) -> void:
	var force := HURTS[gun]
	var pellets: int = PELLETS.get(gun, 1)
	var taken: float = one.body.ragdoll.shoot(piece, way, gun, at, force, 1.0 / pellets)
	_bleed(at, way, force, gun, zone)
	if sounds:
		sounds.at("hit_body", at)
	var limb := piece != "Torso" and piece != "Pelvis"
	var cut := ""
	if taken >= (LIMB_HOLDS if limb else TRUNK_HOLDS) or limb and gun in HEAVY and pellets == 1:
		cut = one.body.cut_at(piece, at)
	one.body.wound(at, clampf(0.035 + force * 0.0009, 0.04, 0.10))
	if cut:
		one.body.ragdoll.heal(piece)
		_tear(one, [cut], gun, zone, at, way, Vector3.ZERO)


func _on_exploded(_panel: BreakablePanel, at: Vector3, normal: Vector3, heavy: bool) -> void:
	var blast := Match.blast_of(world, heavy)
	for one in _dead():
		var middle := one.body.middle() + Vector3.UP * 0.1
		var far := middle.distance_to(at)
		if Engine.get_physics_frames() > one.died_at + OWN_BLAST and far < blast.y and BlastEffects.exposed(world, at, normal, middle):
			blast_dead(one, at, blast.x * (1.0 - far / blast.y))


func blast_dead(one: Avatar, from: Vector3, force: float) -> void:
	var at := one.body.middle()
	var way := from.direction_to(at)
	one.body.ragdoll.blast(from, force)
	_bleed(at, way, force, -1, 1)
	var cuts: Array[String] = []
	if force >= BLOWN_UP:
		cuts.assign(AvatarBody.CUTS.keys())
	elif force >= TORN: # the two nearest to it that are left
		cuts.assign(LIMBS.filter(func(cut: String) -> bool: return not one.body.is_off(cut)))
		cuts.sort_custom(func(a: String, b: String) -> bool: return from.distance_squared_to(one.body.joint_of(a)) < from.distance_squared_to(one.body.joint_of(b)))
		cuts.resize(mini(cuts.size(), 2))
	if cuts:
		_tear(one, cuts, -1, 1, at, way, Vector3.ZERO)


# --- stains ---

func _on_blood_landed(on: Dictionary, wide: float) -> void:
	stain(on, wide)


## on: what a ray found there. Returns its number, or -1 where it can't stay: on things that move, and past an edge.
func stain(on: Dictionary, wide: float, pool := false, sprayed := false) -> int:
	if not _holds(on):
		return -1
	var panel := on.collider as BreakablePanel
	var normal: Vector3 = on.normal
	if not pool and _soaks(on.position, normal, wide):
		return -1
	var up := Vector3.UP if absf(normal.y) < 0.9 else Vector3.RIGHT.rotated(Vector3.UP, 0.0 if pool else randf() * TAU)
	var turn := Basis.looking_at(-normal, up)
	while not _fits(on.position, turn, wide):
		wide *= 0.6
		if wide < 0.1:
			return -1
	var number := _next
	_next = (_next + 1) % MOST
	var place := {"at": on.position, "wide": wide, "panel": panel, "turn": turn, "normal": normal, "pool": pool, "most": minf(wide * (3.0 if sprayed else 2.0), WIDEST)}
	if number == _places.size():
		_places.append(place)
	else:
		_places[number] = place
	_stains.multimesh.visible_instance_count = _places.size()
	_stains.multimesh.set_instance_custom_data(number, Color(randf(), 1.0 if pool else 0.5 if sprayed else 0.0, maxf(6.0, roundf(wide / PIXEL)), 0))
	_put(number, 1.0)
	return number


## Blood on fresh blood makes that stain larger instead of ever darker, and leaves room for others.
func _soaks(at: Vector3, normal: Vector3, wide: float) -> bool:
	for i in mini(_places.size(), SOAKS):
		var number := posmod(_next - 1 - i, MOST)
		if number >= _places.size():
			continue
		var one := _places[number]
		if one.wide < wide * 0.7 or one.pool or one.normal.dot(normal) < 0.95 or at.distance_to(one.at) > one.wide * 0.25:
			continue
		var more := minf(one.wide + wide * 0.22, one.most)
		if more > one.wide and _fits(one.at, one.turn, more):
			one.wide = more
			var look := _stains.multimesh.get_instance_custom_data(number)
			look.b = roundf(more / PIXEL)
			_stains.multimesh.set_instance_custom_data(number, look)
			_put(number, 1.0)
		return true
	return false


func _put(number: int, share: float) -> void:
	var one := _places[number]
	_stains.multimesh.set_instance_transform(number, Transform3D((one.turn as Basis).scaled_local(Vector3.ONE * maxf(one.wide * share, 0.0001)), one.at + one.normal * (0.004 + number % 128 * 0.00002)))


func _fits(at: Vector3, turn: Basis, wide: float) -> bool:
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var from := at + turn * Vector3(corner.x * wide * 0.4, corner.y * wide * 0.4, 0.05)
		var on := _ray(from, from - turn.z * 0.1)
		if on.is_empty() or not _holds(on):
			return false
	return true


## Blood stays on what neither moves nor shatters.
func _holds(on: Dictionary) -> bool:
	var panel := on.collider as BreakablePanel
	return panel.hinge <= 0 and panel.panel_material != Kit.GLASS if panel else on.collider is StaticBody3D


## Blood goes with the piece of wall it was on.
func _on_pieces_broken(panel: BreakablePanel, places: PackedVector3Array, _blast: bool) -> void:
	for i in _places.size():
		var one := _places[i]
		if one.wide <= 0.0 or one.panel != panel:
			continue
		for place in places:
			if place.distance_to(one.at) < one.wide * 0.4 + 0.06:
				one.wide = 0.0
				_put(i, 0.0)
				break


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	return get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, 1, _people()))


func _people() -> Array[RID]:
	if _others_at != Engine.get_physics_frames(): # hundreds of rays may ask in one frame
		_others_at = Engine.get_physics_frames()
		_others.clear()
		for one: CollisionObject3D in get_tree().get_nodes_in_group(&"players") + get_tree().get_nodes_in_group(&"avatars"):
			_others.append(one.get_rid())
	return _others


# --- what goes on for a while ---

func _physics_process(delta: float) -> void:
	if world:
		_follow_bullets()
	_spray_lands(delta)
	for wound: Dictionary in _wounds.duplicate():
		wound.left -= delta
		if wound.left <= 0.0 or not is_instance_valid(wound.marker):
			_wounds.erase(wound)
			continue
		var strong: float = wound.left / SPURTS
		var marker: Node3D = wound.marker
		if randf() < strong * (0.35 + 0.65 * pow(maxf(sin(wound.left * 9.0), 0.0), 2.0)): # with the heartbeat
			particles.drip(marker.global_position, -marker.global_basis.z * (0.8 + 2.4 * strong))
	for pool: Dictionary in _pools.duplicate():
		_grow(pool, delta)


## It spreads under whoever lies there.
func _grow(pool: Dictionary, delta: float) -> void:
	pool.wait -= delta
	if pool.wait > 0.0:
		return
	if not is_instance_valid(pool.one):
		_pools.erase(pool)
		return
	if pool.stain < 0:
		var chest: Vector3 = (pool.one as Avatar).body.middle() + Vector3.UP * 0.4
		var on := _ray(chest, chest + Vector3.DOWN * 1.5)
		pool.stain = stain(on, POOL * randf_range(0.8, 1.15), true) if on else -1
		if pool.stain < 0:
			_pools.erase(pool)
			return
		pool.place = _places[pool.stain]
	if not is_same(_places[pool.stain], pool.place) or pool.place.wide <= 0.0: # taken by a newer one, or the floor is gone
		_pools.erase(pool)
		return
	pool.grown += delta / POOL_TIME
	_put(pool.stain, 0.15 + 0.85 * sqrt(minf(pool.grown, 1.0)))
	if pool.grown >= 1.0:
		_pools.erase(pool)

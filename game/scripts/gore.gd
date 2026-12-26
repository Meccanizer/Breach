class_name Gore
extends Node3D
## Blood and torn bodies: what sprays out of somebody who is hit, what it leaves on walls, floor and clothes, and what comes
## off when the shot that kills was a heavy one. Only for show, the same on every computer up to chance.

const FLESH := 6 ## for Debris and Particles, after the wall materials
const MOST := 128 ## stains, the oldest goes first
const BEHIND := 2.6 ## meters blood flies on to a wall
const PIXEL := 0.017 ## meters
const POOL := 1.1 ## meters across when it has grown
const POOL_TIME := 14.0
const SPURTS := 3.2 ## seconds a stump bleeds
const BLOWS := 6 ## fist and gun butt come after all guns, and tear nothing off
const HEAVY := 2 ## guns from here on tear the body: rifle, machine gun, sniper rifle
const TORN := 70.0 ## damage of a blast that takes limbs off
const BLOWN_UP := 105.0 ## and that leaves nothing whole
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
	if world:
		world.pieces_broken.connect(_on_pieces_broken)


func stains() -> int:
	return _places.filter(func(one: Dictionary) -> bool: return one.wide > 0.0).size()


# --- what happens to somebody ---

## A bullet or a blast struck this one. lost: health it cost. armored: a helmet or vest took part of it.
func hit(one: Avatar, zone: int, lost: float, at: Vector3, way: Vector3, armored: bool) -> void:
	if one == null or not one.is_visible_in_tree():
		_splash_behind(at, way, lost)
		return
	one.flinch(way, zone, lost)
	if armored:
		particles.sparks(at, -way)
	if lost < 1.0:
		return
	particles.blood(at, way, lost)
	one.body.wound(at, clampf(0.035 + lost * 0.0009, 0.04, 0.10))
	_splash_behind(at, way, lost)


## This one has just died and begins to fall. gun: below 0 for a blast; force: the damage it did.
func fell(one: Avatar, gun: int, zone: int, at: Vector3, way: Vector3, force: float) -> void:
	if one == null:
		return
	_pools.append({"one": one, "wait": 1.0, "stain": -1, "grown": 0.0})
	var cuts := cuts_for(gun, zone, force, one.number, one.body.nearest_cut(at))
	if cuts.is_empty():
		return
	if sounds:
		sounds.at("gore", at)
	var burst := gun >= 0 and zone == 0
	for part in one.body.take_apart(cuts):
		if burst and part.name == "Head":
			continue # there is nothing left of it
		var out: Vector3 = (part.at.origin - (one.global_position + Vector3.UP * 0.9)).normalized()
		var speed: Vector3 = one.velocity * 0.5 + (way * 4.5 + out * 2.5 + Vector3.UP * 2.2 if gun < 0 else way * 2.4 + Vector3.UP * 1.2) * randf_range(0.7, 1.2)
		props.toss_in(part.meshes[0], part.at, speed, part.mass, part.stuff, part.meshes.slice(1))
	for cut in cuts:
		var marker := one.body.marker(cut)
		if marker:
			_wounds.append({"marker": marker, "left": SPURTS})
			_chunks(marker.global_position, way, 9 if burst else 5)
	if burst:
		_chunks(at, way, 10)
		debris.burst(at, way, Kit.DRYWALL, 5, 4.0, 0.016) # bone
		particles.blood(at, way, 220)
		_splash_behind(at, way, 200)
	elif cuts.size() > 3:
		_chunks(one.global_position + Vector3.UP, way, 16)
		for i in 5:
			_splash_behind(at, (way + Vector3(randf_range(-1, 1), randf_range(-0.8, 0.5), randf_range(-1, 1))).normalized(), 150)


## Where a body comes apart. at_wound: the joint nearest to where it was struck.
static func cuts_for(gun: int, zone: int, force: float, number: int, at_wound: String) -> Array[String]:
	var cuts: Array[String] = []
	if gun >= BLOWS:
		return cuts
	if gun >= HEAVY:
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


# --- stains ---

func _splash_behind(at: Vector3, way: Vector3, lost: float) -> void:
	if lost < 1.0:
		return
	var on := _ray(at, at + (way + Vector3.DOWN * 0.12) * BEHIND)
	if on:
		stain(on, clampf(0.28 + lost * 0.004, 0.3, 0.8) * randf_range(0.8, 1.2))
	var below := at + way * randf_range(0.2, 0.7) + Vector3(randf_range(-0.2, 0.2), 0, randf_range(-0.2, 0.2))
	var floor_there := _ray(below, below + Vector3.DOWN * 2.6)
	if floor_there:
		stain(floor_there, randf_range(0.25, 0.45))


## on: what a ray found there. Returns its number, or -1 where it can't stay: on things that move, and past an edge.
func stain(on: Dictionary, wide: float, pool := false) -> int:
	var panel := on.collider as BreakablePanel
	if panel and (panel.hinge > 0 or panel.panel_material == Kit.GLASS) or not (panel or on.collider is StaticBody3D):
		return -1
	var normal: Vector3 = on.normal
	var up := Vector3.UP if absf(normal.y) < 0.9 else Vector3.RIGHT.rotated(Vector3.UP, 0.0 if pool else randf() * TAU)
	var turn := Basis.looking_at(-normal, up)
	while not _fits(on.position, turn, wide):
		wide *= 0.6
		if wide < 0.1:
			return -1
	var number := _next
	_next = (_next + 1) % MOST
	var place := {"at": on.position, "wide": wide, "panel": panel, "turn": turn, "normal": normal}
	if number == _places.size():
		_places.append(place)
	else:
		_places[number] = place
	_stains.multimesh.visible_instance_count = _places.size()
	_stains.multimesh.set_instance_custom_data(number, Color(randf(), 1.0 if pool else 0.0, maxf(6.0, roundf(wide / PIXEL)), 0))
	_put(number, 1.0)
	return number


func _put(number: int, share: float) -> void:
	var one := _places[number]
	_stains.multimesh.set_instance_transform(number, Transform3D((one.turn as Basis).scaled_local(Vector3.ONE * maxf(one.wide * share, 0.0001)), one.at + one.normal * (0.004 + number * 0.00002)))


func _fits(at: Vector3, turn: Basis, wide: float) -> bool:
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var from := at + turn * Vector3(corner.x * wide * 0.4, corner.y * wide * 0.4, 0.05)
		if _ray(from, from - turn.z * 0.1).is_empty():
			return false
	return true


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
	var found: Array[RID] = []
	for one: CollisionObject3D in get_tree().get_nodes_in_group(&"players") + get_tree().get_nodes_in_group(&"avatars"):
		found.append(one.get_rid())
	return found


# --- what goes on for a while ---

func _physics_process(delta: float) -> void:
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

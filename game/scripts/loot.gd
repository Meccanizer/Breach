class_name Loot
extends Node3D
## What lies in drawers, wardrobes and crates, and on the floor. fill() rolls it from one number, so every computer has the
## same things with the same numbers at the same places without a word being sent. After that only the numbers travel:
## who took which, and what was dropped.
## The things are plain pictures without a body. In a drawer they follow it; when what holds them breaks or tips over they
## fall to the floor below, always to the same spot. Which furniture has room, and where, is in furniture.json: docs/props.md.

signal fell(number: int, to: Transform3D) ## off its furniture, or through a hole; to is where it comes to lie, see lay()

const SHARED := "res://art/rifle/rifle" ## pictures that the smoke grenade and the small charge share with the first rifle
const REACH := Props.REACH
const VISIBLE_RANGE := 35.0
const BESIDE := 0.14 ## small things are also found this far beside where one looks, more for larger ones
const SHARE := 0.40 ## of all places hold something, and more for each defender, up to MOST_SHARE
const SHARE_EACH := 0.045
const MOST_SHARE := 0.72
const GUN_SHARE := 0.25 ## of what is hidden are firearms
const OPENLY := 24.0 ## things lie on tables, and as many on the floor, and more for each defender
const OPENLY_EACH := 4.0
const NEAREST := 2 ## pieces of furniture around a start, one of which holds a firearm
const SAME_FLOOR := Vector2(-0.6, 2.5) ## how far below and above the feet of a start counts as the same storey
const WALL := 4.0 ## meters longer a way counts with a wall in between
const ROOM_REACH := 9.0 ## furniture that sees each other over at most this is in one room
const ROOM_SHARE := 2.0 ## no room has more than this times what it would have if all were spread evenly
const START_GUNS := {"pistol": 5.0, "smg": 4.0, "shotgun": 2.0, "rifle": 1.2}
const HOUSE_GUNS: Array[String] = ["pistol", "smg", "shotgun", "rifle", "deagle", "dmr", "bizon", "rpk"] ## one of each is placed before extra guns
const ATTACKER_ONLY_LOOT: Array[String] = ["lmg", "ammo_lmg"] ## can enter the house through player drops
const EXTRA_GUNS := {"pistol": [2.0, 0.0], "smg": [3.0, 0.4], "rifle": [3.0, 1.5], "shotgun": [2.5, 0.8], "deagle": [0.6, 1.0], "dmr": [0.8, 2.5], "bizon": [1.0, 0.6]} ## draw weight and additional preference for nearby rooms
const REST := {"medkit": 0.65, "vest_light": 1.7, "vest_heavy": 0.8, "helmet": 1.7, "smoke": 0.5, "frag": 0.4, "flash": 0.4, "charge": 0.2, "strip": 0.2, "ammo": 4.0}
const WET: Array[String] = ["washing_machine", "sink_unit", "kitchen_cabinet", "wall_cabinet", "fridge", "wash_basin", "mirror"] ## kitchens and bathrooms, where medkits are
const TABLES := {"dining_table": "top", "coffee_table": "top", "stool": "seat", "workbench": "top", "tv_stand": "top", "nightstand": "top", "telephone_table": "top",
	"sewing_machine_table": "top", "kitchen_cabinet": "top", "washing_machine": "top", "reception_desk": "top", "bar_counter": "top", "plant_bench": "top", "tool_bench": "top",
	"cutting_table": "top", "radio_table": "top"} ## things may lie openly on these
const BESIDE_THESE: Array[String] = ["dining_table", "coffee_table", "sofa_bed", "armchair", "wardrobe", "wall_unit", "iron_bed", "bookshelf", "crate", "workbench", "tool_cabinet", "stove", "fridge", "nightstand", "kitchen_cabinet",
	"hay_bales", "cart", "potato_bin", "wine_rack", "stacked_furniture", "tool_bench", "bar_counter"] ## and on the floor next to these
const OPEN := {"ammo": 4.0, "pistol": 1.7, "smg": 1.5, "shotgun": 0.9, "rifle": 0.9, "carbine": 0.9, "sniper": 0.4, "glock": 1.2, "deagle": 0.6, "mp5": 1.0, "dmr": 0.4, "launcher": 0.025, "rpk": 0.2, "bizon": 0.8, "g36c": 0.6, "helmet": 1.0, "vest_light": 1.0, "medkit": 0.4, "smoke": 0.3, "frag": 0.25, "flash": 0.25, "strip": 0.1} ## how often each lies openly
## Room for what is too long for a drawer. Such places are not counted among the containers.
const LONG := {
	"wardrobe": [{"behind": "door_m", "on": "base", "box": [0.133, 0.81, -0.02, 0.114, 1.4, 0.44], "stands": true}], # between the coats and the shelves
	"iron_bed": [{"behind": "", "on": "", "box": [-0.19, 0.12, 0.0, 0.365, 0.24, 1.7]}, {"behind": "", "on": "", "box": [0.19, 0.12, 0.0, 0.365, 0.24, 1.7]}],
	"bathtub": [{"behind": "", "on": "body", "box": [0.0, 0.305, 0.0, 1.06, 0.24, 0.35]}],
}
const OVERHEAD := 1.9 ## above the feet: too high to look into, so the first gun is never up there
const STEEL := 2.5 ## times brighter than other loose things in the same light, or dark steel is lost in a drawer. Held guns have GunModel.BRIGHTER
const GRAVITY := 9.8
const GLINT := 1.2 ## how much a pickup glows while nobody can reach it: small and often dark, it needs more than a door. In reach it is 1 more, see UseHint
const TIPPED := 0.6 ## how upright furniture must be to keep what is in it, as a cosine
const FIRST := 3 ## physics steps until walls can be felt

@export var world: GameWorld
@export var props: Props


class Item:
	var number := 0
	var item := ""
	var rounds := -1
	var node: MeshInstance3D
	var size := Vector3.ZERO ## as it lies: long, thick, wide
	var thing: RigidBody3D ## what it lies in, or null
	var behind := ""
	var on := ""
	var box: AABB ## the room it has there, seen from the thing when shut
	var tie: RemoteTransform3D ## keeps it where it lies in the thing
	var ground: Object ## what carries it on the floor


## One spot where something could lie.
class Place:
	var thing: RigidBody3D
	var kind := ""
	var start: Transform3D
	var behind := ""
	var on := ""
	var box: AABB
	var stands := false
	var extra := false ## not counted, only for long things
	var middle: Vector3
	var room := 0
	var ways: Array[float] = [] ## how far it is from each start
	var near := 0.0 ## the shortest of them
	var used := false


class Fall:
	var it: Item
	var from: Transform3D
	var to: Transform3D
	var time := 0.0
	var length := 0.0


static var _models := {} ## by item: {mesh, look, size, bright}

var _items := {} ## by number
var _held: Array[Item] = [] ## those in furniture
var _falls: Array[Fall] = []
var _holes: Array = [] ## [step, panel]: floors that lost pieces a moment ago
var _next := 1
var _tick := 0
var _first := {} ## where each piece of furniture stood when the map was loaded, before physics touched it
var _seed := 0
var _wanted: Array = [] ## what fill was asked for too early
var _is_full := false
var _dice := RandomNumberGenerator.new()
var _places: Array[Place] = []
var _share := SHARE ## of the places are used this round
var _in_room := {} ## how many things lie in each room
var _room_size := {} ## and how many places it has
var _in_thing := {} ## the places used in each piece of furniture
var _thing_size := {}


func _ready() -> void:
	top_level = true
	global_transform = Transform3D()
	props.part_broken.connect(_on_part_broken)
	props.fell_apart.connect(_on_fell_apart)
	world.pieces_broken.connect(func(panel: BreakablePanel, _where: PackedVector3Array, _blast: bool) -> void: _note_hole(panel))
	world.panel_opened.connect(_note_hole)
	for thing: Node in get_tree().get_nodes_in_group(Props.GROUP):
		if thing is RigidBody3D and world.is_ancestor_of(thing):
			_first[thing] = thing.global_transform
	if WarmUp.is_needed():
		for item: String in Gear.ITEMS:
			var model := _model(item)
			WarmUp.prepare(model.mesh, model.look)
			WarmUp.prepare(model.hull, LootMark.ink())
		WarmUp.prepare(LootMark.card(), LootMark.beam_look())


# --- what one can do ---

## Puts loot into everything that has room for it, and forgets what was there before. starts: the feet of each defender.
## Called right after the map was loaded it waits three physics steps, until walls can be felt: is_full() tells.
func fill(dice_seed: int, starts: Array[Vector3]) -> void:
	if _tick < FIRST:
		_wanted = [dice_seed, starts]
		return
	_wanted = []
	for number: int in _items.keys():
		_remove(_items[number])
	_next = 1
	_seed = dice_seed
	_dice.seed = dice_seed
	_find_places(starts)
	_deal(starts)
	_is_full = true


func is_full() -> bool:
	return _is_full


## What somebody with these eyes could take now: {number, item, node, spot, text}, or nothing. spot is seen from node.
func in_reach(eye: Vector3, ahead: Vector3, may := Callable(), reach := REACH) -> Dictionary:
	var best: Item = null
	var nearest := INF
	var depth := INF
	for it: Item in _items.values():
		if not it.node.visible or it.node.global_position.distance_squared_to(eye) > (reach + 0.8) * (reach + 0.8) or not _is_open(it, 0.5) or may.is_valid() and not may.call(it.number):
			continue
		var body := it.node.global_transform
		var wide := clampf(it.size.z / 2, 0.0, 0.1)
		var spots: Array[Vector3] = []
		var off := INF
		var beside := body.affine_inverse() * eye
		var front := Vector3(clampf(beside.x, -it.size.x * 0.4, it.size.x * 0.4), it.size.y * 0.25, clampf(beside.z, -it.size.z * 0.45, it.size.z * 0.45))
		for along: float in [0.0, -0.4, 0.4, -0.2, 0.2, INF]:
			var spot := body * (front if along == INF else Vector3(it.size.x * along, it.size.y / 2, 0))
			var way := spot - eye
			if way.length() > reach or way.dot(ahead) <= 0.0:
				continue
			spots.append(spot)
			off = minf(off, maxf(0.0, way.cross(ahead).length() - wide) + (0.0005 if along == INF else absf(along) * 0.001))
		# Two items may overlap the crosshair. Prefer the one in front.
		var distance := eye.distance_squared_to(body.origin)
		var better := off < nearest or (is_equal_approx(off, nearest) and distance < depth)
		if off < BESIDE and better and spots.any(func(spot: Vector3) -> bool: return _can_see(eye, spot)) and not _is_falling(it):
			nearest = off
			depth = distance
			best = it
	if best == null:
		return {}
	return {"number": best.number, "item": best.item, "node": best.node, "spot": Vector3.UP * best.size.y / 2, "off": nearest, "text": text_for(best.item, best.rounds)}


## rounds: how many are in it. That is only said when some are missing.
static func text_for(item: String, rounds := -1) -> String:
	var title := Gear.title_of(item)
	var full := Gear.magazine_of(Gear.gun_of(item) if Gear.gun_of(item) else item)
	var left := "" if rounds < 0 or rounds >= full else ", empty" if rounds == 0 else ", %d of %d rounds" % [rounds, full]
	return "Take " + (title if title.left(2) == title.left(2).to_upper() else title[0].to_lower() + title.substr(1)) + left


## Takes it out of the world and says what it was, or "" when somebody was faster. Ask rounds_of() before.
func take(number: int) -> String:
	var it: Item = _items.get(number)
	if it == null:
		return ""
	_remove(it)
	return it.item


## Lets something fall to the floor below. Things dropped at the same spot come to lie side by side, always the same way for
## the same number. number: given by whoever decides, or left out for the next free one. Returns it, or -1 for nonsense.
func drop(item: String, rounds: int, at: Vector3, number := -1, settle := false) -> int:
	if not Gear.ITEMS.has(item):
		return -1
	if _items.has(number):
		_remove(_items[number])
	var it := _make(item, rounds, number)
	var turn := it.number * 2.4
	it.node.global_transform = Transform3D(Basis(Vector3.UP, turn), at)
	it.node.show()
	_let_fall(it, _aside(at, Vector3(cos(turn), 0, sin(turn)) * 0.12), settle)
	return it.number


## Applies the host's final placement for an inventory drop.
func place_drop(item: String, rounds: int, number: int, to: Transform3D) -> void:
	if _items.has(number):
		return
	_make(item, rounds, number)
	lay(number, to)


## Puts something into this piece of furniture; hold: which of the places in furniture.json. Returns its number, -1 if it doesn't fit.
func put_in(item: String, thing: RigidBody3D, hold: int, rounds := -1) -> int:
	var holds: Array = Furniture.facts(thing.get_meta("kind")).get("holds", [])
	if hold >= holds.size() or not Gear.ITEMS.has(item):
		return -1
	var place := _place_in(thing, holds[hold])
	_dice.seed = _next * 100 + hold # lies the same way everywhere
	return _put(item, place, rounds) if _fits(item, place) else -1


## Moves something to where the one who decides says it lies, see the signal fell.
func lay(number: int, to: Transform3D) -> void:
	var it: Item = _items.get(number)
	if it:
		_untie(it)
		_falls = _falls.filter(func(fall: Fall) -> bool: return fall.it != it)
		it.node.global_transform = to
		it.ground = _floor_below(to.origin + Vector3.UP * 0.1).get("collider")
		it.node.show()
		_light(it)


func item_of(number: int) -> String:
	return _items[number].item if _items.has(number) else ""


## How many are in a gun or a magazine; -1 for everything else, and for what is gone.
func rounds_of(number: int) -> int:
	return _items[number].rounds if _items.has(number) else -1


func numbers() -> Array[int]:
	var all: Array[int] = []
	all.assign(_items.keys())
	return all


func node_of(number: int) -> MeshInstance3D:
	return _items[number].node if _items.has(number) else null


func is_near(number: int, at: Vector3, reach: float) -> bool:
	return _items.has(number) and _items[number].node.global_position.distance_to(at) < reach


## The furniture it lies in: {thing, behind, on, box}, or nothing when it lies about.
func home_of(number: int) -> Dictionary:
	var it: Item = _items.get(number)
	return {"thing": it.thing, "behind": it.behind, "on": it.on, "box": it.box} if it and it.thing else {}


## Which share of all containers fill() put something into.
func filled() -> float:
	var all := _places.filter(func(place: Place) -> bool: return not place.extra)
	return all.filter(func(place: Place) -> bool: return place.used).size() / maxf(all.size(), 1.0)


# --- dealing it out ---

func _find_places(starts: Array[Vector3]) -> void:
	_places.clear()
	_in_room.clear()
	_room_size.clear()
	_in_thing.clear()
	_thing_size.clear()
	var things: Array = get_tree().get_nodes_in_group(Props.GROUP).filter(func(thing: Node) -> bool: return thing is RigidBody3D and world.is_ancestor_of(thing))
	var paths := {}
	for thing: Node in things:
		paths[thing] = _name_for_all(thing)
	things.sort_custom(func(a: Node, b: Node) -> bool: return paths[a] < paths[b])
	var rays := _ray_through(things)
	var one_each: Array[Place] = []
	for thing: RigidBody3D in things:
		if not _inside(_start_of(thing).origin):
			continue
		var kind: String = thing.get_meta("kind", "")
		var first := _places.size()
		for hold: Dictionary in Furniture.facts(kind).get("holds", []):
			_places.append(_place_in(thing, hold))
			_thing_size[thing] = _thing_size.get(thing, 0) + 1
		for hold: Dictionary in LONG.get(kind, []):
			var place := _place_in(thing, hold)
			place.extra = true
			if place.behind or not _is_blocked(rays, place.start * Vector3(0, 0.15, 0), place.start * Vector3(signf(place.box.get_center().x) * 1.0, 0.15, 0)): # not between bed and wall
				_places.append(place)
		if _places.size() > first:
			one_each.append(_places[first])
	_find_rooms(rays, one_each)
	var rooms := {}
	for place in one_each:
		rooms[place.thing] = place.room
	for place in _places:
		place.room = rooms[place.thing]
		if not place.extra:
			_room_size[place.room] = _room_size.get(place.room, 0) + 1
		place.near = INF
		for start in starts:
			var high := place.middle.y - start.y
			var way := place.middle.distance_to(start)
			if high < SAME_FLOOR.x or high > SAME_FLOOR.y:
				way += 1000.0
			elif _is_blocked(rays, start + Vector3.UP * 1.2, place.middle, true):
				way += WALL
			way = snappedf(way, 0.001)
			place.ways.append(way)
			place.near = minf(place.near, way)


## Its path in the map. Names that Godot made up differ from computer to computer, so then its kind and place count.
func _name_for_all(thing: Node) -> String:
	var path := String(world.get_path_to(thing))
	if not path.contains("@"):
		return path
	var at := _start_of(thing).origin
	return "@%s %.3f %.3f %.3f" % [thing.get_meta("kind", ""), at.x, at.y, at.z]


## Where it stood at first, to the millimeter: chance must not hang on what physics did to it on this computer.
func _start_of(thing: Node3D) -> Transform3D:
	var state := props.state_of(thing)
	var start: Transform3D = _first.get(thing, state.start if state else thing.global_transform)
	return Transform3D(start.basis, start.origin.snappedf(0.001))


func _place_in(thing: RigidBody3D, hold: Dictionary) -> Place:
	var place := Place.new()
	place.thing = thing
	place.kind = thing.get_meta("kind", "")
	place.start = _start_of(thing)
	place.behind = hold.behind
	place.on = hold.on
	var size := Vector3(hold.box[3], hold.box[4], hold.box[5])
	place.box = AABB(Vector3(hold.box[0], hold.box[1], hold.box[2]) - size / 2, size)
	place.stands = hold.get("stands", false)
	place.middle = place.start * place.box.get_center()
	return place


## Furniture that sees each other stands in one room; walls and doors part them.
func _find_rooms(rays: PhysicsRayQueryParameters3D, all: Array[Place]) -> void:
	for i in all.size():
		all[i].room = i
	for i in all.size():
		for j in range(i + 1, all.size()):
			var a := all[i]
			var b := all[j]
			if a.room == b.room or absf(a.start.origin.y - b.start.origin.y) > 2.0 or a.middle.distance_to(b.middle) > ROOM_REACH or _is_blocked(rays, a.middle, b.middle):
				continue
			var old := b.room
			for one in all:
				if one.room == old:
					one.room = a.room


func _deal(starts: Array[Vector3]) -> void:
	var count := _places.filter(func(place: Place) -> bool: return not place.extra).size()
	_share = minf(SHARE + SHARE_EACH * starts.size(), MOST_SHARE)
	var total := roundi(count * _share)
	var guns: Array[String] = []
	for i in starts.size(): # these come first, so there is room for them
		var gun := _put_near(starts[i], i)
		if gun:
			guns.append(gun)
	# Every round offers the complete loadout, even with one defender.
	for gun in HOUSE_GUNS:
		if not gun in guns and _put_somewhere(gun):
			guns.append(gun)
	for item: String in ["helmet", "vest_light", "vest_heavy", "medkit", "smoke", "frag", "flash", "strip", "charge"]:
		_put_somewhere(item)
	var most := maxi(starts.size() + 1, roundi(total * GUN_SHARE))
	while guns.size() < most:
		var gun := _pick(EXTRA_GUNS, func(name: String) -> float: return EXTRA_GUNS[name][0])
		if not _put_somewhere(gun, EXTRA_GUNS[gun][1]):
			gun = "pistol"
			if not _put_somewhere(gun):
				break
		guns.append(gun)
	for tries in count * 2:
		if _places.filter(func(place: Place) -> bool: return place.used and not place.extra).size() >= total:
			break
		var item := _pick(REST, func(name: String) -> float: return REST[name])
		if item == "ammo":
			item = "ammo_" + (guns[_dice.randi_range(0, guns.size() - 1)] if guns else "pistol")
		_put_somewhere(item)
	_lay_openly(starts.size(), guns)
	_complete_set()
	_supply_guns()


## Only map weapons get spares. Reserve three IDs per possible gun so differences
## in local placement never change the IDs of other piles or later player drops.
func _supply_guns() -> void:
	var base := _next
	_next += 3 * (base - 1)
	for gun: Item in _items.values():
		if not Gear.is_gun(gun.item) or gun.item == "launcher":
			continue
		_dice.seed = hash([_seed, "spares", gun.number])
		var count := _dice.randi_range(1, 3)
		var ammo := "ammo_" + gun.item
		var size: Vector3 = _model(ammo).size
		var center := gun.node.global_position
		var angle := _dice.randf() * TAU
		var first := base + 3 * (gun.number - 1)
		var walls := _ray_through([])
		for i in 96:
			var offset := Vector3.RIGHT.rotated(Vector3.UP, angle + i * 2.39996) * (0.32 + 0.22 * floori(i / 10.0))
			var floor_hit := _floor_below(center + offset + Vector3.UP * 0.15)
			if not floor_hit or floor_hit.normal.y < 0.9:
				continue
			var at: Vector3 = floor_hit.position
			if center.y - at.y > 2.25 or not _inside(at):
				continue
			if _is_blocked(walls, center + Vector3.UP * 0.05, at + Vector3.UP * 0.05):
				continue
			if _items.values().any(func(other: Item) -> bool:
				return other.node.global_position.distance_to(at) < 0.5 * (maxf(other.size.x, other.size.z) + maxf(size.x, size.z)) + 0.035):
				continue
			if not _is_empty(Transform3D(Basis.IDENTITY, at + Vector3.UP * (size.y / 2 + 0.03)), size, null):
				continue
			_lay_at(ammo, Transform3D(Basis.IDENTITY, at), floor_hit.collider, first)
			first += 1
			count -= 1
			if count == 0:
				break
		# A tightly enclosed gun may have no free floor nearby. Stack any
		# remaining spares with it, following the same drawer or shelf.
		for i in count:
			var above := Vector3.UP * (gun.size.y + 0.005 + i * size.y)
			if gun.tie:
				var place := Place.new()
				place.thing = gun.thing
				place.kind = gun.thing.get_meta("kind")
				place.box = gun.box
				place.behind = gun.behind
				place.on = gun.on
				var local := gun.thing.to_local(center + above)
				_tie(_make(ammo, -1, first + i), place, Transform3D(Basis.IDENTITY, local))
			else:
				_lay_at(ammo, Transform3D(Basis.IDENTITY, center + above), gun.ground, first + i)


func _inside(at: Vector3) -> bool:
	var rooms: Dictionary = world.get_meta("room_corners", {})
	for id: String in rooms:
		if id in Barriers.OUTSIDE:
			continue
		var room: Array = rooms[id]
		if absf(at.y - room[1]) < 2.5 and Geometry2D.is_point_in_polygon(Vector2(at.x, -at.z), room[0]):
			return true
	return rooms.is_empty()


## Long guns and bulky gear may not fit any remaining container. Use clear
## floor near indoor markers. Reserve IDs independently of local physics.
func _complete_set() -> void:
	var markers := world.get_node_or_null("Spawns")
	if not markers:
		return
	for item: String in Gear.ITEMS:
		var number := _next
		_next += 1
		if item in ["launcher", "ammo_launcher"] or item in ATTACKER_ONLY_LOOT or _items.values().any(func(it: Item) -> bool: return it.item == item):
			continue
		var size: Vector3 = _model(item).size
		for marker: Node3D in markers.get_children():
			var at := marker.global_position
			if not _inside(at):
				continue
			var ground := _floor_below(at + Vector3.UP * 0.25)
			if not ground or absf(ground.position.y - at.y) > 0.2:
				continue
			at = ground.position
			if _items.values().any(func(it: Item) -> bool: return it.node.global_position.distance_to(at) < 0.85):
				continue
			if _is_empty(Transform3D(Basis.IDENTITY, at + Vector3.UP * (size.y / 2 + 0.03)), size, null):
				_lay_at(item, Transform3D(Basis.IDENTITY, at), ground.collider, number)
				break


## A firearm for this start. Which one is chance, but it is among the nearest furniture that has room for one.
func _put_near(start: Vector3, i: int) -> String:
	var near := _places.duplicate()
	var order := {}
	for k in _places.size():
		order[_places[k]] = k
	near = near.filter(func(place: Place) -> bool: return place.middle.y - start.y < OVERHEAD)
	near.sort_custom(func(a: Place, b: Place) -> bool: return a.ways[i] < b.ways[i] or a.ways[i] == b.ways[i] and order[a] < order[b])
	var left := START_GUNS.duplicate()
	var reach := NEAREST
	var put := ""
	while put == "":
		var here := _first_things(near, reach)
		var gun := _pick(left, func(name: String) -> float: return left[name])
		var fitting := here.filter(func(place: Place) -> bool: return _is_free(place) and _fits(gun, place))
		if fitting:
			_put(gun, fitting[_dice.randi_range(0, fitting.size() - 1)])
			put = gun
			break
		left.erase(gun)
		if left.is_empty():
			if here.size() == near.size(): # nothing holds a gun: it lies at the feet
				put = "pistol"
				_lay_on_floor(put, start, _dice.randf() * TAU)
				break
			left = START_GUNS.duplicate()
			reach *= 2
	return put


func _first_things(near: Array, count: int) -> Array:
	var things := {}
	var here := []
	for place: Place in near:
		things[place.thing] = true
		if things.size() > count:
			break
		here.append(place)
	return here


## Prefer nearby rooms and group matching ammunition with a weapon.
func _put_somewhere(item: String, near_bonus := 0.0) -> bool:
	var gun := Gear.gun_of(item)
	var weapons := _items.values().filter(func(it: Item) -> bool: return it.item == gun) if gun else []
	var shares: Array[float] = []
	var sum := 0.0
	for place in _places:
		var share := 0.0
		if _is_free(place) and _belongs(item, place) and _has_share_left(place) and _fits(item, place):
			share = 1.0 / (1.0 + 4.0 * _in_room.get(place.room, 0) / maxf(_room_size.get(place.room, 1), 1.0))
			share *= 1.0 + (6.0 + near_bonus) / (1.0 + minf(place.near, 60.0))
			for weapon: Item in weapons:
				if weapon.thing and _in_thing[weapon.thing][0].room == place.room:
					share *= 12.0
					break
		shares.append(share)
		sum += share
	if sum <= 0.0:
		return false
	var at := _dice.randf() * sum
	for i in _places.size():
		at -= shares[i]
		if at <= 0.0 and shares[i] > 0.0:
			_put(item, _places[i])
			return true
	return false


func _belongs(item: String, place: Place) -> bool:
	if place.extra:
		return Gear.is_gun(item)
	return item != "medkit" or place.kind in WET


## Not taken, nothing in the way, and not too much in one piece of furniture.
func _is_free(place: Place) -> bool:
	if place.used:
		return false
	var inside: Array = _in_thing.get(place.thing, [])
	var room: int = _thing_size.get(place.thing, 0)
	return inside.size() <= maxi(room / 4, int(room * _share)) and not inside.any(func(other: Place) -> bool: return other.box.intersects(place.box))


func _has_share_left(place: Place) -> bool:
	return _in_room.get(place.room, 0) < maxi(1, ceili(_room_size.get(place.room, 1) * _share * ROOM_SHARE))


## One name from the list, by how often each should come.
func _pick(list: Dictionary, weight: Callable) -> String:
	var sum := 0.0
	for name: String in list:
		sum += weight.call(name)
	var at := _dice.randf() * sum
	for name: String in list:
		at -= weight.call(name)
		if at <= 0.0:
			return name
	return list.keys()[-1]


func _put(item: String, place: Place, rounds := -1) -> int:
	var it := _make(item, rounds)
	place.used = true
	if not place in _in_thing.get_or_add(place.thing, []):
		_in_thing[place.thing].append(place)
	_in_room[place.room] = _in_room.get(place.room, 0) + 1
	var lies := _lie(it.size, place)
	if place.on == "": # under it, on the floor
		it.node.global_transform = place.start * lies
		var ground := _floor_below(it.node.global_position + Vector3.UP * 0.1)
		if ground:
			it.node.global_position.y = ground.position.y
			it.ground = ground.collider
		it.node.show()
		_light(it)
		return it.number
	_tie(it, place, lies)
	return it.number


## From now on it goes wherever that part of the furniture goes. lies: seen from the thing when it is shut.
func _tie(it: Item, place: Place, lies: Transform3D) -> void:
	it.thing = place.thing
	it.behind = place.behind
	it.on = place.on
	it.box = place.box
	var carrier: Node3D = place.thing
	if Furniture.parts(place.kind).get(place.on, {}).has("moves"):
		var state := props.state_of(place.thing)
		carrier = state.meshes.get(place.on, place.thing) if state else place.thing.get_node_or_null(place.on)
		if state and state.rest.get(place.on, {}).has(carrier):
			lies = state.rest[place.on][carrier].affine_inverse() * lies
	it.tie = RemoteTransform3D.new()
	it.tie.update_scale = false
	it.tie.transform = lies
	carrier.add_child(it.tie)
	it.tie.remote_path = it.tie.get_path_to(it.node)
	it.node.global_transform = it.tie.global_transform
	_held.append(it)
	_show(it)


## The angles, seen from above, at which something of this size fits into the place.
func _angles(size: Vector3, place: Place) -> Array[int]:
	var room := place.box.size - Vector3(0.01, 0, 0.01)
	var found: Array[int] = []
	if place.stands:
		if size.x < room.y and size.y < room.x and size.z < room.z:
			found.append(0)
		return found
	if size.y > room.y:
		return found
	for angle in range(0, 180, 15):
		var c := absf(cos(deg_to_rad(angle)))
		var s := absf(sin(deg_to_rad(angle)))
		if size.x * c + size.z * s <= room.x and size.x * s + size.z * c <= room.z:
			found.append(angle)
	return found


func _fits(item: String, place: Place) -> bool:
	return not _angles(_model(item).size, place).is_empty()


## How it lies there, seen from the thing. Its origin is at its bottom, its length along x.
func _lie(size: Vector3, place: Place) -> Transform3D:
	var box := place.box
	if place.stands: # on its butt, its top leaning against the wall on the right
		var lean := asin(clampf((box.size.x - size.y - 0.01) / size.x, 0.0, 0.2))
		var turn := Basis(Vector3.BACK, -lean) * Basis(Vector3.BACK, -PI / 2)
		var spare := box.size.z - size.z
		return Transform3D(turn, Vector3(box.position.x + 0.004 + size.x / 2 * sin(lean), box.position.y + size.x / 2 * cos(lean) + size.y * sin(lean), box.get_center().z + (_dice.randf() - 0.5) * spare))
	var angles := _angles(size, place)
	var angle := deg_to_rad(angles[_dice.randi_range(0, angles.size() - 1)])
	var takes := Vector2(size.x * absf(cos(angle)) + size.z * absf(sin(angle)), size.x * absf(sin(angle)) + size.z * absf(cos(angle)))
	var spare := Vector2(box.size.x, box.size.z) - takes
	var at := Vector3(box.get_center().x + (_dice.randf() - 0.5) * spare.x, box.position.y, box.get_center().z + (_dice.randf() - 0.5) * spare.y)
	return Transform3D(Basis(Vector3.UP, angle + (PI if _dice.randf() < 0.5 else 0.0)), at)


## Some things on tables and on the floor. Whether there is room depends on where furniture
## stands now, which may differ from computer to computer: so each has its own dice and keeps its number even if it finds no room.
func _lay_openly(people: int, guns: Array[String]) -> void:
	var tables := _of_kinds(TABLES.keys())
	var count := roundi(OPENLY + OPENLY_EACH * people)
	for i in mini(count, tables.size()):
		_dice.seed = hash([_seed, "table", i])
		var number := _next
		_next += 1
		var table: RigidBody3D = tables.pop_at(_dice.randi_range(0, tables.size() - 1))
		var kind: String = table.get_meta("kind")
		var item := _pick_open(guns)
		var part: Dictionary = Furniture.parts(kind).get(TABLES[kind], {})
		if part.is_empty() or part.get("solid", []).is_empty():
			continue
		var top: Array = part.solid[0]
		var hold := {"behind": "", "on": TABLES[kind], "box": [top[0], top[1] + top[4] / 2 + 0.17 + 0.002, top[2], top[3] - 0.04, 0.34, top[5] - 0.04]}
		if not _fits(item, _place_in(table, hold)):
			item = "ammo_" + (guns[0] if guns else "pistol")
		var size: Vector3 = _model(item).size
		if not _fits(item, _place_in(table, hold)):
			continue
		for tries in 12:
			var place := _place_in(table, hold)
			var lies := _lie(size, place)
			if _is_empty(place.start * Transform3D(lies.basis, lies.origin + Vector3.UP * (size.y / 2 + 0.006)), size, table):
				_tie(_make(item, -1, number), place, lies)
				break
	_lay_beside("floor", _of_kinds(BESIDE_THESE), count, _pick_open.bind(guns))


func _pick_open(guns: Array[String]) -> String:
	var item := _pick(OPEN, func(name: String) -> float: return OPEN[name])
	return "ammo_" + (guns[_dice.randi_range(0, guns.size() - 1)] if guns else "pistol") if item == "ammo" else item


## On the floor along one side of each of these.
func _lay_beside(what: String, things: Array, count: int, pick: Callable) -> void:
	for i in mini(count, things.size()):
		_dice.seed = hash([_seed, what, i])
		var number := _next
		_next += 1
		var thing: RigidBody3D = things.pop_at(_dice.randi_range(0, things.size() - 1))
		var item: String = pick.call()
		var start := _place_in(thing, {"behind": "", "on": "", "box": [0, 0.1, 0, 0.1, 0.1, 0.1]}).start
		var around := Carry.box_of(thing)
		var size: Vector3 = _model(item).size
		var first := _dice.randi_range(0, 3)
		for side in 4:
			var turn := Basis(Vector3.UP, (first + side) * PI / 2)
			var room := (turn.inverse() * around.size).abs()
			var out: float = room.z / 2 + size.z / 2 + 0.03 + _dice.randf() * 0.08
			var at := start * Transform3D(turn * Basis(Vector3.UP, (_dice.randf() - 0.5) * 0.12), turn * Vector3((_dice.randf() - 0.5) * 0.3, 0, out))
			var ground := _floor_below(at.origin + Vector3.UP * 0.3)
			if ground and _inside(ground.position) and absf(ground.position.y - start.origin.y) < 0.05 and _is_empty(at.translated(Vector3.UP * (size.y / 2 + 0.03)), size + Vector3(0, 0.02, 0), null):
				at.origin.y = ground.position.y
				_lay_at(item, at, ground.collider, number)
				break


func _of_kinds(kinds: Array) -> Array:
	var found := get_tree().get_nodes_in_group(Props.GROUP).filter(func(thing: Node) -> bool: return thing is RigidBody3D and world.is_ancestor_of(thing) and thing.get_meta("kind", "") in kinds and _inside(_start_of(thing).origin))
	found.sort_custom(func(a: Node, b: Node) -> bool: return _name_for_all(a) < _name_for_all(b))
	return found


func _lay_at(item: String, at: Transform3D, ground: Object, number := -1) -> void:
	var it := _make(item, -1, number)
	it.node.global_transform = at
	it.ground = ground
	it.node.show()
	_light(it)


func _lay_on_floor(item: String, at: Vector3, turn: float) -> void:
	var ground := _floor_below(at + Vector3.UP * 0.5)
	_lay_at(item, Transform3D(Basis(Vector3.UP, turn), ground.get("position", at)), ground.get("collider"))


func _is_empty(at: Transform3D, size: Vector3, but: RigidBody3D) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = BoxShape3D.new()
	query.shape.size = size
	query.transform = at
	query.collision_mask = 1 | Props.SMALL
	query.exclude = _people()
	for hit: Dictionary in get_world_3d().direct_space_state.intersect_shape(query, 8):
		if hit.collider != but:
			return false
		if but.shape_owner_get_owner(but.shape_find_owner(hit.shape)).get_meta("part", "") != TABLES.get(but.get_meta("kind"), ""):
			return false # something that belongs to the table lies there
	return true


# --- the things themselves ---

func _make(item: String, rounds: int, number := -1) -> Item:
	var it := Item.new()
	it.number = number if number > 0 else _next
	_next = maxi(_next, it.number + 1)
	it.item = item
	var gun := item if Gear.is_gun(item) else Gear.gun_of(item)
	it.rounds = rounds if rounds >= 0 or gun == "" else Gear.magazine_of(gun)
	var model := _model(item)
	it.size = model.size
	it.node = MeshInstance3D.new()
	it.node.name = "Item%d" % it.number
	it.node.mesh = model.mesh
	it.node.material_override = model.look
	it.node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	it.node.layers |= MovingLights.LAYER
	it.node.visible = false
	it.node.visibility_range_end = VISIBLE_RANGE
	it.node.set_instance_shader_parameter(UseHint.GLOW, GLINT)
	it.node.set_meta(UseHint.ALWAYS, GLINT)
	LootMark.put_on(it.node, item, model.hull, it.size.y)
	add_child(it.node)
	_items[it.number] = it
	return it


func _remove(it: Item) -> void:
	_untie(it)
	_falls = _falls.filter(func(fall: Fall) -> bool: return fall.it != it)
	_items.erase(it.number)
	it.node.queue_free()
	it.node.name = "Gone"


func _untie(it: Item) -> void:
	if is_instance_valid(it.tie):
		it.tie.queue_free()
		it.tie.remote_path = NodePath()
	it.tie = null
	it.thing = null
	_held.erase(it)


## One mesh for each item, lying flat: its length along x, its bottom at the origin.
static func _model(item: String) -> Dictionary:
	if _models.has(item):
		return _models[item]
	var on_side := Basis(Vector3.UP, PI / 2) * Basis(Vector3.BACK, -PI / 2) # guns: the left side up
	var model := {}
	if Gear.is_gun(item):
		var own := Gear.stats_of(item).model
		var parts := func(name: String) -> bool: return not name in ["Arms", "Cartridge"]
		model = _merge(own, on_side, parts, true)
		model.look = _gun_look(item, on_side)
	elif Gear.gun_of(item):
		var gun := Gear.gun_of(item)
		if Gear.stats_of(gun).loose: # a carton of shells
			model = _merge("res://art/%s/shells.glb" % gun, Basis(), func(_name: String) -> bool: return true)
			model.look = _gun_look(gun)
		else: # the very one that goes into the gun
			model = _merge(Gear.stats_of(gun).model, Basis(Vector3.BACK, -PI / 2), func(name: String) -> bool: return name == "Magazine")
			model.look = _gun_look(gun, Basis(Vector3.BACK, -PI / 2))
	elif item == "smoke":
		model = _merge("res://art/rifle/smoke_grenade.glb", Basis(Vector3.BACK, -PI / 2), func(_name: String) -> bool: return true)
		model.look = _look_of(SHARED)
	elif item in ["frag", "flash"]:
		var shape: PrimitiveMesh = SphereMesh.new() if item == "frag" else CylinderMesh.new()
		if shape is SphereMesh:
			shape.radius = 0.045
			shape.height = 0.11
		else:
			shape.top_radius = 0.028
			shape.bottom_radius = 0.028
			shape.height = 0.13
		model = _settle(shape, Basis(Vector3.BACK, PI / 2))
		var paint := StandardMaterial3D.new()
		paint.albedo_color = Color("566331") if item == "frag" else Color("b3bac4")
		paint.metallic = 0.55
		paint.roughness = 0.65
		model.look = paint
	elif item == "strip": # the small charge: two blocks of TNT
		model = _merge("res://art/rifle/charge.glb", Basis(Vector3.BACK, Vector3.RIGHT, Vector3.UP), func(_name: String) -> bool: return true)
		model.look = _look_of(SHARED)
	elif item == "charge": # the heavy one: a long pad
		model = _from("res://art/items/strip.obj", "res://art/items/items.tres")
	elif item == "plank":
		model = _from("res://art/small/plank.obj", "res://art/small/small.tres")
	else:
		model = _from("res://art/items/%s.obj" % item, "res://art/items/%s.tres" % ("vest" if item.begins_with("vest_") else "items"))
	model.bright = STEEL if Gear.is_gun(item) or Gear.gun_of(item) or item in ["smoke", "strip"] else 1.0
	model.hull = LootMark.hull_of(model.mesh)
	_models[item] = model
	return model


static func _from(mesh: String, look: String) -> Dictionary:
	var model := _settle(load(mesh), Basis())
	model.look = load(look)
	return model


## All meshes of a scene whose names are wanted, as one.
static func _merge(path: String, turn: Basis, wanted: Callable, whole := false) -> Dictionary:
	var packed := load(path) as PackedScene
	if packed == null:
		return {"mesh": null}
	var scene: Node3D = packed.instantiate()
	if whole:
		AvatarBody.drop_parked(scene)
	var all := SurfaceTool.new()
	var found := false
	for part: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		if not wanted.call(String(part.name)):
			continue
		var at := part.transform
		var above := part.get_parent()
		while above != scene:
			at = above.transform * at if above is Node3D else at
			above = above.get_parent()
		for i in part.mesh.get_surface_count():
			all.append_from(part.mesh, i, at)
			found = true
	scene.free()
	return _settle(all.commit(), turn) if found else {"mesh": null}


static func _settle(mesh: Mesh, turn: Basis) -> Dictionary:
	var box := Transform3D(turn) * mesh.get_aabb()
	var at := Transform3D(turn, -Vector3(box.get_center().x, box.position.y, box.get_center().z))
	if not at.is_equal_approx(Transform3D()):
		var all := SurfaceTool.new()
		for i in mesh.get_surface_count():
			all.append_from(mesh, i, at)
		mesh = all.commit()
	return {"mesh": mesh, "size": box.size}


static func _gun_look(gun: String, turned := Basis()) -> ShaderMaterial:
	return preload("res://scripts/gun_look.gd").of(Gear.stats_of(gun).model, turned)


## Pictures of a gun's model, which lie beside it.
static func _look_of(files: String) -> ShaderMaterial:
	var look := ShaderMaterial.new()
	look.shader = load("res://shaders/weapon.gdshader")
	for picture: String in ["color", "normal", "orm"]:
		var file := "%s_%s.png" % [files, picture]
		look.set_shader_parameter({"color": "picture", "normal": "bumps", "orm": "surface"}[picture], load(file if ResourceLoader.exists(file) else "%s_%s.png" % [SHARED, picture]))
	look.set_shader_parameter("shine", 0.5)
	look.set_shader_parameter("bump_strength", 0.55)
	return look


## Things in furniture get the same light as the drawer they lie in, others that of their spot. See Props.
func _light(it: Item) -> void:
	var at := it.thing.global_transform * Carry.box_of(it.thing).get_center() if it.thing else it.node.global_position
	var light := props.light_around(at + Vector3.UP * 0.15)
	var color: Color = light[0]
	var bright := color.get_luminance()
	if bright < Props.DIMMEST:
		color = color * (Props.DIMMEST / bright) if bright > 0.0 else Color.WHITE * Props.DIMMEST
	it.node.set_instance_shader_parameter("around", Vector3(color.r, color.g, color.b) * _model(it.item).bright)
	it.node.set_instance_shader_parameter("around_way", light[1])


# --- open and shut ---

func _is_open(it: Item, share := 0.02) -> bool:
	if it.thing == null or it.behind == "":
		return true
	var state := props.state_of(it.thing)
	if state == null:
		return false
	if it.behind.begins_with("flap_"): # a cardboard box: any of its flaps lets one look in
		return ["flap_f", "flap_b", "flap_l", "flap_r"].any(func(flap: String) -> bool: return not state.parts.has(flap) or state.turned.get(flap, 0.0) > share)
	return not state.parts.has(it.behind) or state.turned.get(it.behind, 0.0) > share


## What is shut in isn't drawn.
func _show(it: Item) -> void:
	var open := _is_open(it) and (it.thing == null or it.thing.visible) # hidden while I carry it, see Haul
	if open and not it.node.visible:
		_light(it)
	it.node.visible = open


func _can_see(eye: Vector3, spot: Vector3) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(eye, spot + Vector3.UP * 0.015, 1, _people())
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


func _people() -> Array[RID]:
	var all: Array[RID] = []
	for one: Node in get_tree().get_nodes_in_group(&"players"):
		if one is CollisionObject3D:
			all.append(one.get_rid())
	return all


# --- falling ---

func _on_part_broken(thing: Node3D, part: String, _at: Vector3) -> void:
	for it: Item in _held.duplicate():
		if it.thing == thing and it.on == part:
			_spill(it, true)


func _on_fell_apart(thing: Node3D, _at: Vector3) -> void:
	for it: Item in _held.duplicate():
		if it.thing == thing:
			_spill(it, false)


## Out of its furniture. stands: that is still there, so it comes to lie beside it.
func _spill(it: Item, stands: bool) -> void:
	var middle := it.node.global_transform * Vector3(0, it.size.y / 2, 0)
	var at := middle
	if stands and is_instance_valid(it.thing):
		at = _beside(it, middle)
	else:
		at = _aside(middle, Vector3(cos(it.number * 2.4), 0, sin(it.number * 2.4)) * 0.12)
	_untie(it)
	it.node.show()
	_let_fall(it, at)


## The nearest free floor beside its furniture: in front of it when it stands, on any side when it lies.
func _beside(it: Item, middle: Vector3) -> Vector3:
	var place := it.thing.global_transform.orthonormalized()
	var box := Carry.box_of(it.thing)
	var inside := place.affine_inverse() * middle
	var room := Vector2(it.size.x, it.size.z).length() * 0.4 + 0.05
	var ways := []
	for axis in 3:
		for side: float in [1.0, -1.0]:
			var way := Vector3.ZERO
			way[axis] = side
			var out := place.basis * way
			if absf(out.y) > 0.5:
				continue
			out = Vector3(out.x, 0, out.z).normalized()
			var far := (box.end[axis] - inside[axis] if side > 0 else inside[axis] - box.position[axis]) + room
			var first := axis == 2 and side > 0 and place.basis.y.y > TIPPED
			ways.append([snappedf(far, 0.001) - (100.0 if first else 0.0), middle + out * far])
	ways.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var rays := _ray_through([])
	for way: Array in ways:
		if not _is_blocked(rays, middle, way[1]):
			return way[1]
	return middle


func _aside(from: Vector3, by: Vector3) -> Vector3:
	return from if _is_blocked(_ray_through([]), from, from + by * 1.8) else from + by


## at: above where it comes to lie.
func _let_fall(it: Item, at: Vector3, settle := false) -> void:
	var fall := Fall.new()
	fall.it = it
	fall.from = it.node.global_transform
	at = Vector3(snappedf(at.x, 0.01), at.y, snappedf(at.z, 0.01)) # furniture never stands exactly the same twice
	var ground := _floor_below(at + Vector3.UP * 0.05)
	it.ground = ground.get("collider")
	var turn := it.number * 2.4
	fall.to = Transform3D(Basis(Vector3.UP, turn), ground.get("position", at))
	if ground and ground.normal.y < 0.999:
		fall.to.basis = Basis(Quaternion(Vector3.UP, ground.normal)) * fall.to.basis
	if settle:
		it.node.global_transform = fall.to
		_light(it)
		return
	fall.length = clampf(sqrt(2.0 * maxf(fall.from.origin.y - fall.to.origin.y, 0.0) / GRAVITY), 0.12, 2.0)
	_falls = _falls.filter(func(other: Fall) -> bool: return other.it != it)
	_falls.append(fall)
	_light(it)
	fell.emit(it.number, fall.to)


func _is_falling(it: Item) -> bool:
	return _falls.any(func(fall: Fall) -> bool: return fall.it == it)


## Floors, stairs and walls below: furniture may stand elsewhere on another computer, so it doesn't count.
func _floor_below(from: Vector3) -> Dictionary:
	return _hit_building(_ray_through([]), from, from + Vector3.DOWN * 60.0)


func _ray_through(things: Array) -> PhysicsRayQueryParameters3D:
	var ray := PhysicsRayQueryParameters3D.new()
	var skip := _people()
	for thing: CollisionObject3D in things:
		skip.append(thing.get_rid())
	ray.exclude = skip
	ray.collision_mask = 1
	return ray


func _hit_building(ray: PhysicsRayQueryParameters3D, from: Vector3, to: Vector3, through_doors := false) -> Dictionary:
	ray.from = from
	ray.to = to
	for i in 40:
		var hit := get_world_3d().direct_space_state.intersect_ray(ray)
		if hit.is_empty() or hit.collider is StaticBody3D or hit.collider is BreakablePanel and not (through_doors and hit.collider.hinge > 0):
			return hit
		ray.exclude += [hit.rid]
	return {}


func _is_blocked(ray: PhysicsRayQueryParameters3D, from: Vector3, to: Vector3, through_doors := false) -> bool:
	return not _hit_building(ray, from, to, through_doors).is_empty()


func _note_hole(panel: BreakablePanel) -> void:
	if _holes.is_empty() or _holes[-1][1] != panel:
		_holes.append([_tick + 2, panel])


func _physics_process(delta: float) -> void:
	_tick += 1
	if _wanted and _tick >= FIRST:
		fill(_wanted[0], _wanted[1])
	while _holes and _holes[0][0] <= _tick:
		_look_at_floor(_holes.pop_front()[1])
	for fall: Fall in _falls.duplicate():
		_fall_on(fall, delta)
	for i in range(_tick % 6, _held.size(), 6): # each ten times a second
		if i < _held.size():
			_look_after(_held[i])


## What lay on this floor falls on if there is nothing under it any more.
func _look_at_floor(panel: Object) -> void:
	for it: Item in _items.values():
		if it.thing or it.ground == null or is_instance_valid(panel) and it.ground != panel or _is_falling(it):
			continue
		var ground := _floor_below(it.node.global_position + Vector3.UP * 0.05)
		if ground and ground.position.y < it.node.global_position.y - 0.03:
			_let_fall(it, it.node.global_position)


func _fall_on(fall: Fall, delta: float) -> void:
	fall.time += delta
	var share := minf(fall.time / fall.length, 1.0)
	var at := fall.from.origin.lerp(fall.to.origin, share)
	at.y = lerpf(fall.from.origin.y, fall.to.origin.y, share * share)
	fall.it.node.global_transform = Transform3D(Basis(fall.from.basis.get_rotation_quaternion().slerp(fall.to.basis.get_rotation_quaternion(), share)), at)
	if share >= 1.0:
		_falls.erase(fall)
		_light(fall.it)


## Something in furniture: is it still held, and can it be seen?
func _look_after(it: Item) -> void:
	var state := props.state_of(it.thing) if is_instance_valid(it.thing) else null
	if state == null or not is_instance_valid(it.tie) or not state.parts.has(it.on):
		_spill(it, state != null)
		return
	_show(it)
	if it.thing.sleeping or it.thing.freeze:
		return
	if it.thing.global_basis.y.y < TIPPED and it.thing.linear_velocity.length() < 0.3 and not it.thing.has_meta("held"):
		_spill(it, true)
	elif it.node.visible:
		_light(it)

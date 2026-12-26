extends "res://builders/building.gd"
## The walls, floors, doors and windows of a worn panel block: flats on both sides of long corridors, a stairwell at each end,
## a flat roof and a yard. apartments.gd puts the furniture and the light into it.
## Seen from above, forward f runs north from the south gable and x east from the middle of the corridor. The entrance and the
## yard are on the west side, where the sun comes from. Inside a flat, depth v is measured from the corridor's wall outward.

const STOREYS := 2 ## storeys above the ground floor repeat the upper one's flats
const SLAB := 0.3
const RISE := H + SLAB ## from one floor to the next
const HALF := 1.5 ## half the corridor's width
const DEEP := 6.0 ## from the corridor's wall to the outer wall's inner face
const LONG := 21.5 ## the corridor
const OUTER := 0.25 ## outer walls, stairwells and walls between flats
const THIN := 0.125 ## drywall inside flats
const BOARD := 0.0625 ## partitions of planks

# stairs
const WELL := 2.75 ## a stairwell's width
const STEPS := 9 ## in one flight
const STEP_HIGH := RISE / (2 * STEPS)
const STEP_DEEP := 0.28
const FLIGHT := 1.25 ## width of a flight; 0.25 stays open between two
const LANDING := 1.75 ## v where the lower flight starts
const TURN := LANDING + STEP_DEEP * (STEPS - 1) ## v where the half landing starts
const RAIL := 0.95

const PARAPET := 0.5
const BALCONY := 1.25 ## m out from the wall
const GROUND := -0.3 ## the yard lies two steps below the ground floor
const YARD := Rect2(-21, -5, 33, 32) ## inside the fence: x, f, and their sizes

const WEST := -1
const EAST := 1
const NORTHWARD := Vector3.FORWARD

# the light behind a wall that falls through its holes to its front
const SUNSET := Color(1.0, 0.94, 0.82) ## outside in the west
const SHADE := Color(0.62, 0.68, 0.76) ## outside in the east
const FROM_FLATS := Color(0.34, 0.35, 0.34) ## out of the flats into the corridor
const FROM_ROOMS := Color(0.20, 0.20, 0.19)

var brick: Dictionary
var concrete: Dictionary
var drywall: Dictionary
var partition: Dictionary
var white_boards: Dictionary
var look := {} ## what the walls of every room look like, and some floors
var storey := 0 ## the one being built, 0 is the ground floor
var side := WEST ## of the corridor
var flat := "" ## the name that parts of the current flat start with


func build() -> Node:
	_make_materials()
	_make_root("Apartments", "res://scripts/room.gd")
	root.all_baked = "res://scenes/apartments_static.lmbake"
	root.sun_live = "res://scenes/apartments_sun.lmbake"
	root.live_share = 0.85
	_choose_looks()
	brick = _kind(Kit.BRICK, OUTER, boards, clay, FROM_ROOMS)
	concrete = _kind(Kit.CONCRETE, OUTER, boards, stone, FROM_ROOMS)
	drywall = _kind(Kit.DRYWALL, THIN, boards, plaster, FROM_ROOMS)
	partition = _kind(Kit.WOOD, BOARD, planks, planks, FROM_ROOMS)
	white_boards = _kind(Kit.WOOD, BOARD, look.white_wood, planks, FROM_ROOMS)
	props = _new_group("Props")
	_new_group("Rooms")
	_new_group("Spawns")
	for i in STOREYS:
		storey = i
		group = _new_group("Storey%d" % (i + 1))
		_corridor()
		if i == 0:
			_lobby()
			_caretaker()
			_workshop()
			_family_flat()
			_shared_flat()
		else:
			_old_lady()
			_renovation()
			_piano_flat()
			_walk_through_flat()
		_gables()
	storey = STOREYS
	group = _new_group("Roof")
	_roof()
	group = _new_group("Stairs")
	_stairs(WEST)
	_stairs(EAST)
	group = _new_group("Yard")
	_yard()
	group = null
	return root


func _choose_looks() -> void:
	var paper_like := func(file: String, tint := Color.WHITE, called := "") -> Material:
		return Surfaces.make(file, Vector2(4, 2.8), 0.85, 0.2, 1.0, tint, called)
	var painted := func(file: String) -> Material:
		return Surfaces.make(file, Vector2(4, 2.8), 0.6, 0.35)
	var mint: Material = painted.call("kitchen_mint")
	var ochre: Material = painted.call("kitchen_wall")
	var shop: Material = painted.call("shop_wall")
	var bath := Surfaces.make("bath_wall", Vector2(4, 2.8), 0.4, 0.45)
	var warm_bath := Surfaces.make("bath_wall_warm", Vector2(4, 2.8), 0.4, 0.45)
	var sprigs: Material = paper_like.call("paper_sprigs")
	var stripped: Material = paper_like.call("stripped")
	var leaves: Material = paper_like.call("paper_leaves")
	look = {
		corridor = wall, stairs = Surfaces.make("stairs_wall", Vector2(4, RISE), 0.6, 0.35),
		facade = Surfaces.make("facade", Vector2(6, RISE), 0.9, 0.15, 1.0, Color(0.74, 0.75, 0.77)), # the low sun shines right at it
		store = shop, caretaker = ochre, workshop = shop, wash = warm_bath, office = leaves,
		family_bath = bath, family_hall = paper, family_kitchen = ochre, family_living = paper_like.call("paper_trellis"), family_bedroom = sprigs,
		shared_bath = warm_bath, shared_kitchen = ochre, shared_hall = shop, shared_room = leaves,
		lady_bath = bath, lady_hall = paper, lady_kitchen = mint, lady_living = paper_like.call("paper_medallions"),
		renovation = stripped,
		piano_living = paper_like.call("paper_stripes"), piano_hall = paper, piano_kitchen = mint, piano_bath = bath,
		piano_bedroom = paper_like.call("paper_sprigs", Color(0.88, 0.96, 1.0), "paper_sprigs_cool"),
		walk_hall = sprigs, walk_bath = warm_bath, walk_kitchen = mint, walk_living = paper_like.call("paper_circles"), walk_bedroom = leaves,
		white_wood = Surfaces.make("white_wood", Vector2(2, 1), 0.5, 0.4),
		small_tiles = Surfaces.make("small_tiles", Vector2(2, 2), 0.3, 0.5, 0.6), lino = Surfaces.make("lino", Vector2(4, 4), 0.35, 0.45, 0.6),
		parquet = Surfaces.make("parquet", Vector2(4, 4), 0.4, 0.4, 0.7), red_boards = Surfaces.make("floor_boards", Vector2(4, 2), 0.45, 0.4),
		felt = Surfaces.make("felt", Vector2(4, 4), 0.95, 0.1), asphalt = Surfaces.make("asphalt", Vector2(4, 4), 0.95, 0.1),
		lawn = Surfaces.make("lawn", Vector2(4, 4), 1.0, 0.05), fence = Surfaces.make("fence", Vector2(4, 2.5), 0.9, 0.15),
		garage = Surfaces.make("garage", Vector2(2.5, 2.1), 0.6, 0.35),
		# painted concrete, worn through to the bare one along the edges
		steps = Surfaces.over(Surfaces.make("concrete", Vector2(2, 2), 0.7, 0.3, 1.0, Color(0.72, 0.70, 0.68), "painted_steps"),
				Surfaces.make("concrete", Vector2(2, 2), 0.9, 0.2, 1.0, Color(1.25, 1.22, 1.15), "worn_steps"), Kit.CONCRETE),
		brown_door = _padded(Color.WHITE, "brown"), blue_door = _padded(Color(0.55, 0.78, 1.0), "blue"), black_door = _padded(Color(0.5, 0.62, 0.62), "black"),
		gray_door = Surfaces.make("door", Vector2(1, 2.125), 0.5, 0.4, 1.0, Color(0.72, 0.84, 0.82), "door_gray"),
	}
	leaf_face = Surfaces.make("white_door", Vector2(1, 2.125), 0.5, 0.4)
	frame_face = Surfaces.make("white_paint", Vector2(2, 2), 0.5, 0.4)
	lined = true


func _padded(tint: Color, called: String) -> Material:
	return Surfaces.make("padded_door", Vector2(1, 2.125), 0.55, 0.3, 1.0, tint, "padded_door_" + called)


func _new_group(name: String) -> Node3D:
	var made := Node3D.new()
	made.name = name
	root.add_child(made)
	return made


# --- places ---

func _floor() -> float:
	return storey * RISE


func _x(v: float) -> float:
	return side * (HALF + v)


## The way from the outer wall back to the corridor.
func _inward() -> Vector3:
	return Vector3(-side, 0, 0)


## The same kind of wall with its two sides dressed. Both can be rows, as in _kind(), by the f or v that the wall runs along.
func _dressed(kind: Dictionary, front: Variant, back: Variant = null, behind := Color.TRANSPARENT) -> Dictionary:
	var made := kind.duplicate()
	made.face = front
	made.back = back if back else front
	if behind.a > 0:
		made.behind = behind
	return made


## An outer wall as its rooms see it.
func _outer(front: Variant) -> Dictionary:
	return _dressed(brick, front, look.facade, SUNSET if side == WEST else SHADE)


## A door that looks different from its two sides. front: the side towards the corridor or the south.
func _with_leaf(door: Dictionary, front: Material, back: Material) -> Dictionary:
	door.leaf = [front, back]
	return door


## The way into a flat.
func _entrance(at: float, hinge_low: bool, angle: float, outside: Material) -> Dictionary:
	return _with_leaf(_door(at, hinge_low, angle), outside, panel_door)


## A wall that runs along the corridor, `v` deep in the building. Its front faces the corridor. Openings are given by their f.
func _along(name: String, kind: Dictionary, v: float, from: float, to: float, openings: Array = [], height := H) -> void:
	kind.start = from
	for o: Dictionary in openings:
		o.at -= from
	_wall(flat + name, kind, Vector3(_x(v), _floor(), -from), NORTHWARD, _inward(), to - from, openings, height)


## A wall that runs from the corridor outward and faces south. Openings are given by their v.
func _across(name: String, kind: Dictionary, f: float, from: float, to: float, openings: Array = [], height := H) -> void:
	kind.start = from
	for o: Dictionary in openings:
		o.at -= from
	_wall(flat + name, kind, Vector3(_x(from), _floor(), -f), -_inward(), Vector3.BACK, to - from, openings, height)


## The floor under a part of the building, reaching under the walls around it.
func _ground(name: String, f0: float, f1: float, v0: float, v1: float, face: Material) -> void:
	_plate(name, minf(_x(v0), _x(v1)), maxf(_x(v0), _x(v1)), f0, f1, _floor(), face)


## A floor with the ceiling of the storey below under it. Through holes in the roof the sky shines down.
func _plate(name: String, x0: float, x1: float, f0: float, f1: float, y: float, face: Material) -> void:
	var top := y > STOREYS * RISE - 0.1
	_slab(flat + name + "Floor", x0, x1, f0, f1, y, SLAB, face, DAYLIGHT if top else FROM_ROOMS, boards if y > 0.1 else null, top)


## Marks a room by the clear space between its walls.
func _room(name: String, f0: float, f1: float, v0: float, v1: float, height := H) -> void:
	_mark_room(flat + name, Vector3(minf(_x(v0), _x(v1)), _floor(), -f1), Vector3(maxf(_x(v0), _x(v1)), _floor() + height, -f0))


func _mark_room(name: String, low: Vector3, high: Vector3) -> void:
	var marker := Marker3D.new()
	marker.name = name
	marker.position = (low + high) / 2
	marker.set_meta("size", high - low)
	root.get_node("Rooms").add_child(marker, true)
	_add_probes(low, high)


## turn: where the player looks, in degrees; 0 is north, 90 west.
func _spawn(name: String, x: float, f: float, y: float, turn: float) -> void:
	var marker := Marker3D.new()
	marker.name = name
	marker.position = Vector3(x, y + 0.05, -f)
	marker.rotation_degrees.y = turn
	root.get_node("Spawns").add_child(marker)


func _enter(name: String, on_side: int) -> void:
	flat = "%s%d" % [name, storey + 1]
	side = on_side


# --- corridors and stairwell walls ---

func _corridor() -> void:
	_enter("Corridor", WEST)
	_mark_room(flat, Vector3(-HALF, _floor(), -LONG), Vector3(HALF, _floor() + H, 0))
	_plate("", -HALF - THIN, HALF + THIN, -OUTER, LONG + OUTER, _floor(), tiles)
	_stairwell_walls(WEST)
	_stairwell_walls(EAST)


## The walls between a stairwell and the rest of the storey.
func _stairwell_walls(on_side: int) -> void:
	_enter("SouthStairs" if on_side == WEST else "NorthStairs", on_side)
	var roof := storey == STOREYS
	var height := H if roof else RISE # open up to the next storey
	var front := _dressed(concrete, look.facade if roof else look.corridor, look.stairs)
	if on_side == WEST:
		_along("Front", front, 0, 0, WELL + OUTER, [_with_leaf(_door(0.75, true, 30), look.gray_door, look.gray_door)] if roof else [_passage(0.5, 1.5)])
		var behind: Variant = look.facade if roof else [look.store, 2.75, look.caretaker] if storey == 0 else [look.lady_bath, 2.375, look.lady_kitchen]
		_across("Side", _dressed(concrete, look.stairs, behind), WELL, OUTER, DEEP + (OUTER if roof else 0.0))
		_ground("", -OUTER, WELL, THIN, DEEP + OUTER if storey == 0 else LANDING, stone)
		_room("", 0, WELL, OUTER, DEEP, height)
	else:
		_along("Front", front, 0, LONG - WELL - OUTER, LONG, [_with_leaf(_door(LONG - WELL + 0.5, true, 0), look.gray_door, look.gray_door)])
		var before: Material = look.facade if roof else look.shared_room if storey == 0 else look.walk_bedroom
		_across("Side", _dressed(concrete, before, look.stairs), LONG - WELL - OUTER, OUTER, DEEP + (OUTER if roof else 0.0))
		_ground("", LONG - WELL, LONG + OUTER, THIN, DEEP + OUTER if storey == 0 else LANDING, stone)
		_room("", LONG - WELL, LONG, OUTER, DEEP, height)


## The two ends of the building, in one piece from the west wall to the east wall.
func _gables() -> void:
	flat = "South%d" % (storey + 1)
	var y := _floor()
	var ground := storey == 0
	var stairwell := _dressed(concrete, look.stairs, look.facade, SHADE)
	var middle := DEEP + HALF # from the west wall's inner face to the middle of the corridor
	_wall(flat + "Stairs", stairwell, Vector3(-middle, y, 0), Vector3.RIGHT, Vector3.FORWARD, DEEP, [_window(DEEP - 3.0, 1.25)])
	var kitchen := _window(DEEP + 3.5, 1.5) if ground else _window(DEEP + 2.0, 1.75)
	kitchen.at -= DEEP - 2 * HALF
	var south := _dressed(brick, [look.corridor, HALF, look.family_bath, 4.0, look.family_kitchen] if ground else [look.corridor, HALF, look.piano_living],
			look.facade, SHADE)
	south.start = -HALF
	_wall(flat, south, Vector3(-HALF, y, 0), Vector3.RIGHT, Vector3.FORWARD, 2 * HALF + DEEP, [_window(HALF - 0.75, 1.5), kitchen])
	flat = "North%d" % (storey + 1)
	_wall(flat + "Stairs", stairwell, Vector3(HALF, y, -LONG), Vector3.RIGHT, Vector3.BACK, DEEP, [_window(1.75, 1.25)])
	var north := _dressed(brick, [look.office, -4.0, look.wash, -HALF - THIN, look.corridor] if ground else [look.renovation, -HALF - THIN, look.corridor],
			look.facade, SHADE)
	north.start = -middle
	_wall(flat, north, Vector3(-middle, y, -LONG), Vector3.RIGHT, Vector3.BACK, 2 * HALF + DEEP,
			[_window(DEEP - (4.75 if ground else 5.0), 1.5 if ground else 1.75), _window(middle - 0.75, 1.5)])


# --- ground floor ---

func _lobby() -> void:
	_enter("Lobby", WEST)
	_along("Front", _dressed(brick, look.corridor, look.stairs), 0, 7.75, 12.375, [_passage(10, 2)])
	_across("North", _dressed(brick, look.stairs, look.workshop), 12.125, OUTER, DEEP)
	var entrance := _with_leaf(_double_door(8.25, 85, true), look.gray_door, look.gray_door)
	_along("West", _outer(look.stairs), DEEP, 7.75, 12.25, [entrance, _window(10.875, 1.0, 1)])
	_ground("", 7.75, 12.25, THIN, DEEP + OUTER, tiles)
	_room("", 8, 12.125, OUTER, DEEP)


func _caretaker() -> void:
	_enter("Caretaker", WEST)
	_along("Front", _dressed(brick, look.corridor, look.store, FROM_FLATS), 0, WELL + OUTER, 7.75, [_entrance(4, false, 0, look.gray_door)])
	_across("North", _dressed(brick, [look.store, 2.75, look.caretaker], look.stairs), 7.75, OUTER, DEEP, [_entrance(4.25, false, 0, panel_door)])
	_along("Middle", _dressed(drywall, look.store, look.caretaker), 2.75, WELL + OUTER, 7.75, [_door(5.25, true, 20)])
	_along("West", _outer(look.caretaker), DEEP, WELL, 7.75, [_window(4.5, 1.75)])
	_ground("Store", WELL, 7.75, THIN, 2.75, stone)
	_ground("", WELL, 7.75, 2.75, DEEP + OUTER, look.lino)
	_room("Store", WELL + OUTER, 7.75, OUTER, 2.75)
	_room("", WELL + OUTER, 7.75, 2.75 + THIN, DEEP)


## Once a flat: the entrance is a box of planks, the rest one large workshop with an office and a washroom that link up again.
func _workshop() -> void:
	_enter("Workshop", WEST)
	_along("Front", _dressed(brick, look.corridor, [look.workshop, 18.375, look.wash], FROM_FLATS), 0, 12.375, LONG, [_entrance(12.875, true, 0, look.gray_door)])
	_along("Booth", partition, 2.125, 12.375, 14.5625)
	_across("BoothNorth", partition, 14.5, OUTER, 2.125, [_with_leaf(_door(0.75, false, 95), panel_door, panel_door)])
	_across("Back", _dressed(drywall, look.workshop, [look.wash, 2.375, look.office]), 18.25, OUTER, DEEP, [_door(0.75, false), _door(3.5, true, 60)])
	_along("Wash", _dressed(drywall, look.wash, look.office), 2.375, 18.375, LONG, [_door(19.25, false)])
	_along("West", _outer([look.workshop, 18.375, look.office]), DEEP, 12.25, LONG + OUTER, [_window(12.875, 2), _window(15.5, 2), _window(19, 1.75)])
	_ground("", 12.25, 18.25, THIN, DEEP + OUTER, stone)
	_ground("Wash", 18.25, LONG + OUTER, THIN, 2.375, look.small_tiles)
	_ground("Office", 18.25, LONG + OUTER, 2.375, DEEP + OUTER, look.lino)
	_room("Booth", 12.375, 14.5, OUTER, 2.125)
	_room("", 14.5625, 18.25, OUTER, DEEP)
	_room("Wash", 18.375, LONG, OUTER, 2.375)
	_room("Office", 18.375, LONG, 2.375 + THIN, DEEP)


## A hall in the middle; the kitchen lies behind the living room, the bedroom reaches through the whole flat.
func _family_flat() -> void:
	_enter("Family", EAST)
	var t := THIN
	_along("Front", _dressed(drywall, look.corridor, [look.family_bath, 2.25, look.family_hall, 6.375, look.family_bedroom], FROM_FLATS), 0, 0, 9.125,
			[_entrance(2.75, true, 0, look.brown_door)])
	_across("Bath", white_boards, 2.25, t, 2.375, [_door(0.75, false)])
	_along("Middle", _dressed(drywall, [look.family_bath, 2.25, look.family_hall], [look.family_kitchen, 2.75, look.family_living]), 2.375, 0, 6.375,
			[_door(4.25, true, 95)])
	_across("Kitchen", _dressed(drywall, look.family_kitchen, look.family_living), 2.75, 2.375 + THIN, DEEP, [_door(3.75, true, 0)])
	_across("Bedroom", _dressed(drywall, [look.family_hall, 2.375, look.family_living], look.family_bedroom), 6.375, t, DEEP, [_door(0.75, false, 15)])
	_across("North", _dressed(brick, look.family_bedroom, [look.shared_bath, 3, look.shared_kitchen]), 9.125, OUTER, DEEP)
	_along("East", _outer([look.family_kitchen, 2.75, look.family_living, 6.375, look.family_bedroom]), DEEP, -OUTER, 9.25, [_window(0.5, 1.5), _window(3.75, 1.75), _window(7, 1.5)])
	_ground("Bath", -OUTER, 2.25, THIN, 2.375, look.small_tiles)
	_ground("Hall", 2.25, 6.375, THIN, 2.375, look.lino)
	_ground("Kitchen", -OUTER, 2.75, 2.375, DEEP + OUTER, look.lino)
	_ground("Living", 2.75, 6.375, 2.375, DEEP + OUTER, look.parquet)
	_ground("Bedroom", 6.375, 9.25, THIN, DEEP + OUTER, look.red_boards)
	_room("Bath", 0, 2.25, t, 2.375)
	_room("Hall", 2.25 + BOARD, 6.375, t, 2.375)
	_room("Kitchen", 0, 2.75, 2.375 + THIN, DEEP)
	_room("Living", 2.75 + THIN, 6.375, 2.375 + THIN, DEEP)
	_room("Bedroom", 6.375 + THIN, 9.125, t, DEEP)


## Rooms on both sides of a hall that runs through to a window.
func _shared_flat() -> void:
	_enter("Shared", EAST)
	_along("Front", _dressed(brick, look.corridor, [look.shared_bath, 12.5, look.shared_hall, 14.75, look.shared_room], FROM_FLATS), 0, 9.125, LONG - WELL - OUTER,
			[_entrance(13.25, true, 0, panel_door)])
	_across("South", _dressed(drywall, [look.shared_bath, 3, look.shared_kitchen], look.shared_hall), 12.5, OUTER, DEEP, [_door(1, true), _door(4, true, 95)])
	_along("Bath", _dressed(drywall, look.shared_bath, look.shared_kitchen), 3, 9.375, 12.5)
	_across("Room", _dressed(drywall, look.shared_hall, look.shared_room), 14.75, OUTER, DEEP, [_with_leaf(_door(2.25, false, 70), panel_door, leaf_face)])
	_along("East", _outer([look.shared_kitchen, 12.5, look.shared_hall, 14.75, look.shared_room]), DEEP, 9.25, LONG - WELL, [_window(10, 1.75), _window(13, 1.25), _window(15.5, 2)])
	_ground("Bath", 9.25, 12.5, THIN, 3, look.small_tiles)
	_ground("Kitchen", 9.25, 12.5, 3, DEEP + OUTER, tiles)
	_ground("Hall", 12.5, 14.75, THIN, DEEP + OUTER, look.red_boards)
	_ground("Room", 14.75, LONG - WELL, THIN, DEEP + OUTER, look.red_boards)
	_room("Bath", 9.375, 12.5, OUTER, 3)
	_room("Kitchen", 9.375, 12.5, 3 + THIN, DEEP)
	_room("Hall", 12.5 + THIN, 14.75, OUTER, DEEP)
	_room("Room", 14.75 + THIN, LONG - WELL - OUTER, OUTER, DEEP)


# --- upper floors ---

## One big room with a balcony over the entrance, and a large kitchen. Open doors let the sun through to the corridor.
func _old_lady() -> void:
	_enter("OldLady", WEST)
	_along("Front", _dressed(brick, look.corridor, [look.lady_bath, 5.125, look.lady_hall, 7.75, look.lady_living], FROM_FLATS), 0, WELL + OUTER, 12.375,
			[_entrance(6.5, true, 80, look.brown_door)])
	_across("Bath", white_boards, 5.125, OUTER, 2.375, [_door(0.75, false)])
	_along("Middle", _dressed(drywall, [look.lady_bath, 5.125, look.lady_hall], look.lady_kitchen), 2.375, WELL + OUTER, 7.75, [_door(5.75, true, -90)])
	_across("Living", _dressed(drywall, [look.lady_hall, 2.375, look.lady_kitchen], look.lady_living), 7.75, OUTER, DEEP, [_door(0.75, false, 0)])
	_across("North", _dressed(brick, look.lady_living, look.renovation), 12.125, OUTER, DEEP)
	_along("West", _outer([look.lady_kitchen, 7.75, look.lady_living]), DEEP, WELL, 12.25, [_window(3.75, 2), _window(8.25, 1.5), _door(10, false, 0)])
	_balcony(7.875)
	_ground("Bath", WELL, 5.125, THIN, 2.375, look.small_tiles)
	_ground("Hall", 5.125, 7.75, THIN, 2.375, look.red_boards)
	_ground("Kitchen", WELL, 7.75, 2.375, DEEP + OUTER, look.lino)
	_ground("Living", 7.75, 12.25, THIN, DEEP + OUTER, look.red_boards)
	_room("Bath", WELL + OUTER, 5.125, OUTER, 2.375)
	_room("Hall", 5.125 + BOARD, 7.75, OUTER, 2.375)
	_room("Kitchen", WELL + OUTER, 7.75, 2.375 + THIN, DEEP)
	_room("Living", 7.75 + THIN, 12.125, OUTER, DEEP)


## Empty: the walls around the kitchen are torn out up to a low rest, and the back rooms have no doors in them yet.
func _renovation() -> void:
	_enter("Renovation", WEST)
	var bare := _dressed(drywall, plaster)
	var t := THIN
	_along("Front", _dressed(drywall, look.corridor, look.renovation, FROM_FLATS), 0, 12.375, LONG, [_entrance(15.5, false, 95, panel_door)])
	_across("KitchenRest", bare, 14.875, 3.5, DEEP, [], 1.0)
	_across("Back", bare, 17.625, t, DEEP, [_door(0.75, false, 0), _passage(3.25, 1.5)])
	_along("Middle", bare, 2.375, 17.75, LONG, [_door(20.25, false, 45)])
	_across("Bath", partition, 19.875, t, 2.375)
	_along("West", _outer(look.renovation), DEEP, 12.25, LONG + OUTER, [_window(12.75, 1.5), _window(15.25, 2), _window(18.5, 2)])
	_ground("", 12.25, 17.625, THIN, DEEP + OUTER, stone)
	_ground("Bath", 17.625, 19.875, THIN, 2.375, stone)
	_ground("Store", 19.875, LONG + OUTER, THIN, 2.375, stone)
	_ground("Bedroom", 17.625, LONG + OUTER, 2.375, DEEP + OUTER, planks)
	_room("", 12.375, 17.625, t, DEEP)
	_room("Bath", 17.75, 19.875, t, 2.375)
	_room("Store", 19.875 + BOARD, LONG, t, 2.375)
	_room("Bedroom", 17.75, LONG, 2.375 + THIN, DEEP)


## The classic plan: a hall with everything around it, windows on two sides of the living room.
func _piano_flat() -> void:
	_enter("Piano", EAST)
	_along("Front", _dressed(brick, look.corridor, [look.piano_living, 3.875, look.piano_hall, 6.5, look.piano_bath], FROM_FLATS), 0, 0, 9.375,
			[_entrance(4.75, true, 0, look.blue_door)])
	_across("Living", _dressed(drywall, look.piano_living, [look.piano_hall, 3.25, look.piano_kitchen]), 3.875, OUTER, DEEP, [_door(1.5, false, 40)])
	_along("Kitchen", _dressed(drywall, look.piano_hall, look.piano_kitchen), 3.25, 4, 6.5, [_door(4.75, true, 0)])
	_across("Back", _dressed(drywall, [look.piano_hall, 3.25, look.piano_kitchen], [look.piano_bath, 1.875, look.piano_bedroom]), 6.5, OUTER, DEEP,
			[_door(0.5, true), _door(2.1875, true, 0)])
	_along("Bath", _dressed(white_boards, look.white_wood, look.piano_bedroom), 1.875, 6.625, 9.125)
	_across("North", _dressed(brick, [look.piano_bath, 1.875, look.piano_bedroom], [look.walk_hall, 1.75, look.walk_bath, 3.625, look.walk_kitchen]), 9.125, OUTER, DEEP)
	_along("East", _outer([look.piano_living, 3.875, look.piano_kitchen, 6.5, look.piano_bedroom]), DEEP, -OUTER, 9.25, [_window(1, 2), _window(4.5, 1.5), _window(7, 1.5)])
	_ground("Living", -OUTER, 3.875, THIN, DEEP + OUTER, look.parquet)
	_ground("Hall", 3.875, 6.5, THIN, 3.25, look.parquet)
	_ground("Kitchen", 3.875, 6.5, 3.25, DEEP + OUTER, tiles)
	_ground("Bath", 6.5, 9.25, THIN, 1.875, look.small_tiles)
	_ground("Bedroom", 6.5, 9.25, 1.875, DEEP + OUTER, look.parquet)
	_room("Living", 0, 3.875, OUTER, DEEP)
	_room("Hall", 4, 6.5, OUTER, 3.25)
	_room("Kitchen", 4, 6.5, 3.25 + THIN, DEEP)
	_room("Bath", 6.625, 9.125, OUTER, 1.875)
	_room("Bedroom", 6.625, 9.125, 1.875 + BOARD, DEEP)


## Hall, bath and kitchen in a row; the living room leads to the bedroom and has the second balcony.
func _walk_through_flat() -> void:
	_enter("WalkThrough", EAST)
	var t := THIN
	_along("Front", _dressed(drywall, look.corridor, [look.walk_hall, 12.25, look.walk_living, 15.625, look.walk_bedroom], FROM_FLATS), 0, 9.375, LONG - WELL - OUTER,
			[_entrance(9.75, true, 0, look.black_door)])
	_along("Bath", _dressed(drywall, look.walk_hall, look.walk_bath), 1.75, 9.375, 12.25, [_door(10.5, false)])
	_along("Kitchen", _dressed(drywall, look.walk_bath, look.walk_kitchen), 3.625, 9.375, 12.25)
	_across("Living", _dressed(drywall, [look.walk_hall, 1.75, look.walk_bath, 3.625, look.walk_kitchen], look.walk_living), 12.25, t, DEEP,
			[_door(0.5, true, 0), _door(4.25, false, 90)])
	_across("Bedroom", _dressed(drywall, look.walk_living, look.walk_bedroom), 15.625, t, DEEP, [_door(3, true, 10)])
	_along("East", _outer([look.walk_kitchen, 12.25, look.walk_living, 15.625, look.walk_bedroom]), DEEP, 9.25, LONG - WELL, [_window(10, 1.75), _door(12.75, true, 0), _window(14, 1.25), _window(16.25, 1.75)])
	_balcony(12.375)
	_ground("Hall", 9.25, 12.25, THIN, 1.75, look.lino)
	_ground("Bath", 9.25, 12.25, 1.75, 3.625, look.small_tiles)
	_ground("Kitchen", 9.25, 12.25, 3.625, DEEP + OUTER, look.lino)
	_ground("Living", 12.25, 15.625, THIN, DEEP + OUTER, look.parquet)
	_ground("Bedroom", 15.625, LONG - WELL, THIN, DEEP + OUTER, look.red_boards)
	_room("Hall", 9.375, 12.25, t, 1.75)
	_room("Bath", 9.375, 12.25, 1.75 + THIN, 3.625)
	_room("Kitchen", 9.375, 12.25, 3.625 + THIN, DEEP)
	_room("Living", 12.25 + THIN, 15.625, t, DEEP)
	_room("Bedroom", 15.625 + THIN, LONG - WELL - OUTER, t, DEEP)


## A balcony of 3.5 m that starts at f, with a sheet of boards around it.
func _balcony(f: float) -> void:
	var v := DEEP + OUTER
	_slab(flat + "BalconyFloor", minf(_x(v), _x(v + BALCONY)), maxf(_x(v), _x(v + BALCONY)), f, f + 3.5, _floor(), 0.2, stone)
	_along("Balcony", partition, v + BALCONY - BOARD, f, f + 3.5, [], 1.0)
	_across("Balcony", partition, f, v, v + BALCONY - BOARD, [], 1.0)
	_across("Balcony", partition, f + 3.5 - BOARD, v, v + BALCONY - BOARD, [], 1.0)
	_belt(Vector3(minf(_x(v), _x(v + BALCONY)), _floor() - 0.2, -f - 3.5), Vector3(maxf(_x(v), _x(v + BALCONY)), _floor(), -f))


# --- roof ---

func _roof() -> void:
	flat = ""
	var y := _floor()
	var out := DEEP + OUTER
	_plate("Middle", -HALF - THIN, HALF + THIN, -OUTER, LONG + OUTER, y, look.felt)
	side = WEST
	_ground("West", WELL, LONG + OUTER, THIN, out, look.felt)
	side = EAST
	_ground("East", -OUTER, LONG - WELL, THIN, out, look.felt)
	# the stairs come up in two small houses
	for on_side: int in [WEST, EAST]:
		_stairwell_walls(on_side)
		var south := on_side == WEST
		_wall(flat + "End", _dressed(concrete, look.stairs, look.facade, SHADE), Vector3(_x(DEEP if south else 0.0), y, 0.0 if south else -LONG), Vector3.RIGHT,
				Vector3.FORWARD if south else Vector3.BACK, DEEP)
		var f := -OUTER if south else LONG - WELL - OUTER
		_plate("Lid", minf(_x(0), _x(out)), maxf(_x(0), _x(out)), f, f + WELL + 2 * OUTER, y + RISE, look.felt)
	# a low wall around the edge
	flat = ""
	var edge := _dressed(brick, look.facade, look.facade, SHADE)
	side = WEST
	_along("Parapet", edge, DEEP, WELL + OUTER, LONG + OUTER, [], PARAPET)
	side = EAST
	_along("Parapet", edge, DEEP, -OUTER, LONG - WELL - OUTER, [], PARAPET)
	_wall("Parapet", edge, Vector3(-HALF, y, 0), Vector3.RIGHT, Vector3.FORWARD, 2 * HALF + DEEP, [], PARAPET)
	_wall("Parapet", edge, Vector3(-HALF - DEEP, y, -LONG), Vector3.RIGHT, Vector3.BACK, 2 * HALF + DEEP, [], PARAPET)
	for i in STOREYS + 1:
		_belt(Vector3(-HALF - out, i * RISE - SLAB, -LONG - OUTER), Vector3(HALF + out, i * RISE, OUTER))
	_belt(Vector3(-HALF - out, y + RISE - SLAB, -WELL - OUTER), Vector3(-HALF, y + RISE, OUTER))
	_belt(Vector3(HALF, y + RISE - SLAB, -LONG - OUTER), Vector3(HALF + out, y + RISE, WELL + OUTER - LONG))


## A band of plaster around the building that covers the cut edges of a floor.
func _belt(low: Vector3, high: Vector3) -> void:
	var t := 0.02
	var band := Shape.new()
	band.box(Vector3(low.x - t, low.y, low.z - t), Vector3(low.x, high.y, high.z + t))
	band.box(Vector3(high.x, low.y, low.z - t), Vector3(high.x + t, high.y, high.z + t))
	band.box(Vector3(low.x, low.y, low.z - t), Vector3(high.x, high.y, low.z))
	band.box(Vector3(low.x, low.y, high.z), Vector3(high.x, high.y, high.z + t))
	_put_shape("Belt", band.mesh(), look.facade, Transform3D.IDENTITY)


# --- stairs ---

## Two flights to every storey. The lower one runs along the gable, up to a half landing at the outer wall.
func _stairs(on_side: int) -> void:
	side = on_side
	var south := side == WEST
	flat = "South" if south else "North"
	var gable := 0.0 if south else LONG
	var inward := 1.0 if south else -1.0 # from the gable into the well, along f
	var out := Vector3(side, 0, 0)
	var lower := -(gable + inward * FLIGHT / 2) # z of the flights' middles
	var upper := -(gable + inward * (WELL - FLIGHT / 2))
	for i in STOREYS:
		var y := i * RISE
		_flight(Vector3(_x(LANDING), y, lower), out)
		_flight(Vector3(_x(TURN), y + RISE / 2, upper), -out)
		var a := Vector3(_x(TURN), y + RISE / 2 - 0.2, -gable)
		var b := Vector3(_x(DEEP), y + RISE / 2, -(gable + inward * WELL))
		_put_boxes(flat + "HalfLanding", [[a.min(b), a.max(b)]], stone)
	# nothing leads further up from the top landing
	var end := Vector3(_x(LANDING) + side * 0.03, STOREYS * RISE, -(gable + inward * (WELL - FLIGHT) / 2))
	_railing(end, Vector3(0, 0, 1), WELL - FLIGHT)
	_outer_stair_wall(-OUTER if south else LONG - WELL)
	_cover_edges(gable, inward)
	# the gable has no floor to stand on beside the open well
	for i in range(1, STOREYS + 1):
		var a := Vector3(_x(LANDING), i * RISE - SLAB, -gable)
		var b := Vector3(_x(DEEP), i * RISE, -(gable - inward * OUTER))
		_put_boxes(flat + "Beam", [[a.min(b), a.max(b)]], stone)


## Plaster over the cut edges of the floors that end at the open well.
func _cover_edges(gable: float, inward: float) -> void:
	var t := 0.015
	var face := -(gable + inward * WELL) # z of the wall across from the gable
	var trim := Shape.new()
	for i in range(1, STOREYS + 1):
		var y := i * RISE
		var parts := [[Vector3(_x(LANDING), y - SLAB, face), Vector3(_x(DEEP), y, face + inward * t)],
				[Vector3(_x(LANDING), y - SLAB, -gable), Vector3(_x(LANDING) + side * t, y, face)]]
		for part: Array in parts:
			trim.box(part[0].min(part[1]), part[0].max(part[1]))
	_put_shape(flat + "Trim", trim.mesh(), stone, Transform3D.IDENTITY)


## The stairwell's wall on the long side, in one strip from the ground to its roof, with a window above each half landing.
func _outer_stair_wall(f: float) -> void:
	var top := STOREYS * RISE + H
	var x := _x(DEEP)
	var done := 0.0
	var width := WELL + OUTER
	var kind := _dressed(concrete, look.stairs, look.facade, SUNSET if side == WEST else SHADE)
	for i in STOREYS + 1:
		var last := i == STOREYS
		var sill := snappedf(top - 0.06, 0.125) if last else floorf((i * RISE + RISE / 2 + 0.875) * 8) / 8
		kind.foot = done - RISE / 2 # the paint starts anew at every half landing
		_wall(flat + "Outer", kind, Vector3(x, done, -f), NORTHWARD, _inward(), width, [], sill - done)
		done = sill
		if not last:
			kind.foot = done - RISE / 2
			_wall(flat + "Outer", kind, Vector3(x, done, -f), NORTHWARD, _inward(), width, [_window(0.75 if f < 0 else 0.5, 1.75, 2, 0, 1.5)], 1.5)
			done += 1.5
	var a := Vector3(x, done, -f)
	var b := Vector3(_x(DEEP + OUTER), top, -(f + width))
	_put_boxes(flat + "Beam", [[a.min(b), a.max(b)]], stone)


## One flight that starts at the front of its first step and climbs along `way`. Its open side lies at +z before it is turned.
func _flight(foot: Vector3, way: Vector3) -> void:
	var holder := Node3D.new()
	holder.transform = Transform3D(Basis(Vector3.UP, atan2(-way.z, way.x)), foot)
	_put(flat + "Flight", holder)
	var half := FLIGHT / 2
	var slope := STEP_HIGH / STEP_DEEP
	var under := func(s: float) -> float: return maxf(0.0, s * slope - 0.14) # the smooth underside
	var steps := _shape_once("flight", func(shape: Shape) -> void:
		for i in STEPS:
			var a := i * STEP_DEEP
			var b := a + STEP_DEEP if i < STEPS - 1 else a
			var low := i * STEP_HIGH
			var top := low + STEP_HIGH
			var worn := top - 0.035
			var nose := a + 0.06
			shape.quad(Vector3(a, low, -half), Vector3(a, worn, -half), Vector3(a, worn, half), Vector3(a, low, half))
			for part: Array in [[-half, 0.0, 0.35, 0.85], [0.0, half, 0.85, 0.35]]: # feet wear the edges down, most of all in the middle
				shape.quad(Vector3(a, worn, part[0]), Vector3(a, top, part[0]), Vector3(a, top, part[1]), Vector3(a, worn, part[1]), [0, part[2], part[3], 0])
				if b > a:
					shape.quad(Vector3(a, top, part[1]), Vector3(a, top, part[0]), Vector3(nose, top, part[0]), Vector3(nose, top, part[1]), [part[3], part[2], 0, 0])
			if b == a:
				continue
			shape.quad(Vector3(nose, top, half), Vector3(nose, top, -half), Vector3(b, top, -half), Vector3(b, top, half))
			for z: float in [half, -half]:
				var corners: Array[Vector3] = [Vector3(a, under.call(a), z), Vector3(a, top, z), Vector3(b, top, z), Vector3(b, under.call(b), z)]
				if z < 0:
					corners.reverse()
				shape.quad(corners[0], corners[1], corners[2], corners[3])
			if under.call(b) > 0:
				shape.quad(Vector3(b, under.call(b), half), Vector3(b, under.call(b), -half), Vector3(a, under.call(a), -half), Vector3(a, under.call(a), half)))
	var body := StaticBody3D.new()
	body.name = "Steps"
	body.add_to_group("solid", true)
	holder.add_child(body)
	var mesh := _mesh_node(steps, look.steps)
	mesh.name = "Mesh"
	body.add_child(mesh)
	for i in STEPS - 1:
		_add_box_shape(body, Vector3(i * STEP_DEEP, under.call(i * STEP_DEEP), -half), Vector3((i + 1) * STEP_DEEP, (i + 1) * STEP_HIGH, half))
	# feet glide up a smooth slope along the edges of the steps
	var long := STEPS * STEP_DEEP
	var slide := StaticBody3D.new()
	slide.name = "Slope"
	holder.add_child(slide)
	var wedge := PackedVector3Array()
	for z: float in [-half, half]:
		for point: Vector2 in [Vector2(-STEP_DEEP, 0.004), Vector2(long - STEP_DEEP, RISE / 2 + 0.004), Vector2(long - STEP_DEEP, RISE / 2 - 0.15), Vector2(0, 0)]:
			wedge.append(Vector3(point.x, point.y, z))
	_add_hull(slide, wedge)
	# the railing on the open side
	var fence := PackedVector3Array()
	for z: float in [half, half + 0.04]:
		for point: Vector2 in [Vector2(-STEP_DEEP / 2, STEP_HIGH / 2), Vector2(long - STEP_DEEP, RISE / 2)]:
			fence.append(Vector3(point.x, point.y, z))
			fence.append(Vector3(point.x, point.y + RAIL, z))
	_add_hull(slide, fence)
	var rails := _shape_once("rails", func(shape: Shape) -> void:
		var z := half + 0.02
		for i in range(0, STEPS, 2):
			var s := (i + 0.5) * STEP_DEEP if i < STEPS - 1 else long - STEP_DEEP + 0.02
			shape.box(Vector3(s - 0.012, minf(i + 1, STEPS) * STEP_HIGH - 0.1, z - 0.012), Vector3(s + 0.012, s * slope + STEP_HIGH + RAIL - 0.05, z + 0.012))
		var tilted := Transform3D(Basis(Vector3.BACK, atan(slope)), Vector3(0, STEP_HIGH, z))
		var reach := (long - STEP_DEEP) / cos(atan(slope))
		for level: float in [RAIL - 0.05, 0.5]:
			var thick := 0.025 if level > 0.6 else 0.01
			shape.box(Vector3(0.1, level - thick, -thick), Vector3(reach, level + thick, thick), tilted), false)
	var rail := _mesh_node(rails, iron, Transform3D.IDENTITY, false)
	rail.name = "Rails"
	holder.add_child(rail)


func _add_hull(body: StaticBody3D, points: PackedVector3Array) -> void:
	var shape := CollisionShape3D.new()
	shape.name = "Shape"
	shape.shape = ConvexPolygonShape3D.new()
	shape.shape.points = points
	body.add_child(shape, true)


## A level railing that stops people but no bullets. middle: at its foot. along: the way it runs.
func _railing(middle: Vector3, along: Vector3, long: float) -> void:
	var body := StaticBody3D.new()
	body.transform = Transform3D(Basis(Vector3.UP, atan2(-along.z, along.x)), middle)
	_put(flat + "Railing", body)
	var shape := CollisionShape3D.new()
	shape.name = "Shape"
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(long, RAIL, 0.04)
	shape.position.y = RAIL / 2
	body.add_child(shape)
	var bars := _shape_once("railing %.2f" % long, func(s: Shape) -> void:
		var count := maxi(1, roundi(long / 0.5))
		for i in count + 1:
			var x := -long / 2 + 0.02 + (long - 0.04) * i / count
			s.box(Vector3(x - 0.012, 0, -0.012), Vector3(x + 0.012, RAIL - 0.05, 0.012))
		s.box(Vector3(-long / 2, 0.49, -0.01), Vector3(long / 2, 0.51, 0.01))
		s.box(Vector3(-long / 2, RAIL - 0.05, -0.025), Vector3(long / 2, RAIL, 0.025)), false)
	var mesh := _mesh_node(bars, iron, Transform3D.IDENTITY, false)
	mesh.name = "Bars"
	body.add_child(mesh)


# --- outside ---

func _yard() -> void:
	flat = ""
	var west := -HALF - DEEP - OUTER
	var low := Vector3(YARD.position.x, 0, -YARD.end.y)
	var high := Vector3(YARD.end.x, 0, -YARD.position.y)
	var road := west - 4.5 # the drive in front of the house, which turns to the garages
	var turn := -15.5
	_put_boxes("Asphalt", [[Vector3(road, GROUND - 1, low.z), Vector3(west, GROUND, high.z)], [Vector3(low.x, GROUND - 1, low.z), Vector3(road, GROUND, turn)]], look.asphalt)
	_put_boxes("Lawn", [[Vector3(low.x, GROUND - 1, turn), Vector3(road, GROUND, high.z)], [Vector3(west, GROUND - 1, low.z), Vector3(high.x, GROUND, high.z)]], look.lawn)
	var curbs := Shape.new() # too low to stop a foot
	curbs.box(Vector3(road - 0.12, GROUND, turn - 0.12), Vector3(road, GROUND + 0.05, high.z))
	curbs.box(Vector3(low.x, GROUND, turn - 0.12), Vector3(road - 0.12, GROUND + 0.05, turn))
	_put_shape("Curbs", curbs.mesh(), stone, Transform3D.IDENTITY)
	# the porch, with two steps on its three open sides
	var porch := [Vector3(west - 2, GROUND, -10.75), Vector3(west, -0.004, -7.75)]
	var step := Vector3(STEP_DEEP, 0, STEP_DEEP)
	_put_boxes("Porch", [porch, [Vector3(porch[0].x - step.x, GROUND, porch[0].z - step.z), Vector3(west, GROUND / 2, porch[1].z + step.z)]], stone)
	_porch_slopes(porch[0], porch[1])
	# walls around the property; the one towards the sun is low, so the yard gets some of it
	var t := 0.15
	var foot := Vector3(0, GROUND, 0)
	_put_boxes("FenceNorth", [[low, Vector3(high.x, 2.5, low.z + t)]], look.fence, foot)
	_put_boxes("FenceSouth", [[Vector3(low.x, 0, high.z - t), Vector3(high.x, 2.5, high.z)]], look.fence, foot)
	_put_boxes("FenceEast", [[Vector3(high.x - t, 0, low.z + t), Vector3(high.x, 2.5, high.z - t)]], look.fence, foot)
	_put_boxes("FenceWest", [[Vector3(low.x, 0, low.z + t), Vector3(low.x + t, 0.95, high.z - t)]], clay, foot)
	_put_boxes("FenceCap", [[Vector3(low.x, 0.95, low.z + t), Vector3(low.x + t + 0.04, 1, high.z - t)]], stone, foot)
	_garages(Vector3(-19.5, GROUND, low.z + 0.3), Vector3(-10, GROUND + 2.4, low.z + 5.3))
	_keep_inside(low, high)
	_spawn("Yard", -15, 9.25, GROUND, -90)
	_spawn("Yard2", -12, 3, GROUND, -60)
	_spawn("OldLady", -5, 10.5, RISE, 90)
	_spawn("Family", 5, 5, 0, -90)
	_spawn("Roof", 0, 8, STOREYS * RISE, 0)


func _garages(low: Vector3, high: Vector3) -> void:
	_put_boxes("Garages", [[low, high]], look.facade)
	_put_boxes("GarageRoof", [[Vector3(low.x - 0.1, high.y, low.z), Vector3(high.x + 0.1, high.y + 0.12, high.z + 0.2)]], look.felt)
	var door := _shape_once("garage door", func(s: Shape) -> void:
		s.box(Vector3(0, 0, 0), Vector3(2.5, 2.1, 0.04)))
	for i in 3:
		_put_shape("GarageDoor", door, look.garage, Transform3D(Basis(), Vector3(low.x + 0.45 + i * 3.1, low.y, high.z)))


## Lets feet glide over the porch's steps.
func _porch_slopes(low: Vector3, high: Vector3) -> void:
	var body := StaticBody3D.new()
	_put("PorchSlopes", body)
	var out := 2 * STEP_DEEP
	for way: Vector3 in [Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
		var points := PackedVector3Array()
		var one := Vector3(low.x, 0, low.z if way.z <= 0 else high.z)
		var two := Vector3(high.x if way.z != 0 else low.x, 0, high.z if way.z >= 0 else low.z)
		for corner: Vector3 in [one, two]:
			points.append(corner)
			points.append(corner + Vector3(0, GROUND, 0))
			points.append(corner + Vector3(0, GROUND, 0) + way * out)
		_add_hull(body, points)


## Walls of nothing above the fence, and wide ground under everything, so nobody ever leaves the world.
func _keep_inside(low: Vector3, high: Vector3) -> void:
	var body := StaticBody3D.new()
	_put("Border", body)
	var tall := 30.0
	for box: Array in [
			[Vector3(low.x - 1, GROUND, low.z), Vector3(low.x, tall, high.z)], [Vector3(high.x, GROUND, low.z), Vector3(high.x + 1, tall, high.z)],
			[Vector3(low.x - 1, GROUND, low.z - 1), Vector3(high.x + 1, tall, low.z)], [Vector3(low.x - 1, GROUND, high.z), Vector3(high.x + 1, tall, high.z + 1)]]:
		_add_box_shape(body, box[0], box[1])
	var far := MeshInstance3D.new()
	far.mesh = PlaneMesh.new()
	far.mesh.size = Vector2(400, 400)
	far.material_override = Surfaces.for_prop(look.lawn, Vector2(400, 400))
	far.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	far.set_instance_shader_parameter("around", Vector3(1.0, 1.05, 1.1)) # it is too large to bake
	far.position = Vector3((low.x + high.x) / 2, GROUND - 0.05, (low.z + high.z) / 2)
	_put("FarGround", far)

extends "res://builders/apartments_shell.gd"
## The lived-in block: furniture that tells who lives behind each door, lamps, daylight and baked light.
## Every light has a visible source: a lamp, a window or the open sky.

enum { SOUTH, NORTH, OUT, IN } ## where the front of a thing looks: along f, away from the corridor or back to it

const MIDDLE := -HALF ## v of the corridor's middle line
const THREAD := 0.01 ## between a thing and the wall behind it
const DAY_FILL := 0.34 ## light from a window into the room, per square meter of glass
const DAY_GLOW := 0.55 ## the same for guns and people

var things: Node3D
var _windows := 0


func build() -> Node:
	super()
	things = _new_group("Furniture")
	for i in STOREYS:
		storey = i
		_furnish_corridor()
		if i == 0:
			_furnish_ground_stairs()
			_furnish_lobby()
			_furnish_caretaker()
			_furnish_workshop()
			_furnish_family()
			_furnish_shared()
		else:
			_furnish_old_lady()
			_furnish_renovation()
			_furnish_piano()
			_furnish_walk_through()
	storey = STOREYS
	_furnish_roof()
	storey = 0
	_furnish_yard()
	_light()
	_add_reflections()
	_add_live_lights()
	return root


# --- placing things ---

func _yaw(way: int) -> float:
	return [0.0, PI, side * PI / 2, -side * PI / 2][way]


## A thing with its middle at f and v. lift: how high it stands, on a table or a stack. turn: degrees away from its way.
func _place(name: String, f: float, v: float, way := SOUTH, lift := 0.0, turn := 0.0) -> Node3D:
	return _place_at(name, Vector3(_x(v), _floor() + lift, -f), _yaw(way) + deg_to_rad(turn))


func _place_at(name: String, at: Vector3, yaw: float) -> Node3D:
	var thing := Furniture.make(name)
	thing.position = at
	thing.rotation.y = yaw
	things.add_child(thing, true) # a lasting name, so baked light finds it again
	return thing


## A thing that stands with its back to a wall. face: the f or v of that wall's surface. along: its place on the wall.
func _by(name: String, way: int, face: float, along: float, lift := 0.0) -> Node3D:
	var middle: float = face + (Furniture.SIZES[name].z / 2 + THREAD) * (-1 if way == SOUTH or way == IN else 1)
	return _place(name, middle, along, way, lift) if way == SOUTH or way == NORTH else _place(name, along, middle, way, lift)


## A thing that hangs on a breakable wall and falls with it. height: of its middle above the floor.
func _hang(name: String, way: int, face: float, along: float, height: float) -> Node3D:
	var thing := _place(name, face, along, way, height) if way == SOUTH or way == NORTH else _place(name, along, face, way, height)
	thing.add_to_group("hung", true)
	return thing


## A lamp under the ceiling. energy 0: it is dead.
func _hang_lamp(name: String, f: float, v: float, energy: float, color := WARM) -> void:
	var lamp := _place(name, f, v, SOUTH, H)
	lamp.get_node("Bulb").visible = energy > 0
	if energy > 0:
		_static_light("Lamp", lamp.position + Vector3.DOWN * 0.36, color, energy, 9)


func _floor_lamp(f: float, v: float, energy: float) -> void:
	var lamp := _place("floor_lamp", f, v)
	_static_light("Lamp", lamp.position + Vector3.UP * 1.62, WARM, energy, 7)


## Daylight comes in through every window that is placed.
func _glaze(name: String, kind: Dictionary, start: Vector3, along: Vector3, front: Vector3, o: Dictionary) -> void:
	super(name, kind, start, along, front, o)
	var size: float = o.wide * (o.high - o.low)
	var at: Vector3 = start + along * (o.at + o.wide / 2) + Vector3.UP * (o.low + o.high) / 2
	var sunny := front.x > 0.5
	var fill := SpotLight3D.new()
	fill.name = "Fill"
	fill.position = at + front * 0.06
	fill.basis = Basis.looking_at(front + Vector3.DOWN * 0.12)
	fill.light_color = GLOW_SUNNY if sunny else DAYLIGHT
	fill.light_energy = DAY_FILL * size
	fill.spot_range = 9
	fill.spot_angle = 86
	fill.spot_angle_attenuation = 0.6
	fill.light_bake_mode = Light3D.BAKE_STATIC
	fill.shadow_enabled = true
	root.add_child(fill, true)
	_windows += 1
	_window_glow("WindowGlow%d" % _windows, at + front * 0.5, DAY_GLOW, GLOW_SUNNY if sunny else GLOW_SHADY)


## A solid thing made of boxes in meters around its own foot.
func _build(name: String, boxes: Array, material: Material, f: float, v: float, lift := 0.0) -> void:
	group = things
	_put_boxes(name, boxes, material, Vector3(_x(v), _floor() + lift, -f))
	group = null


# --- corridors and stairs ---

func _furnish_corridor() -> void:
	side = WEST
	var upper := storey > 0
	# the garbage chute at the north end; its pipe runs through all storeys
	_by("garbage_chute", SOUTH, LONG, -0.42)
	_build("ChutePipe", [[Vector3(-0.17, 0, -0.17), Vector3(0.17, H - 1.2, 0.17)]], iron, LONG - 0.26, -0.42, 1.2)
	if upper:
		_hang_lamp("flat_lamp", 4.6, MIDDLE, 0.6)
		_hang_lamp("flat_lamp", 10.4, MIDDLE, 0.55)
		_hang_lamp("flat_lamp", 16.2, MIDDLE, 0)
		_hang_lamp("flat_lamp", 20.0, MIDDLE, 0.5)
		_place("doormat", 7.0, -0.35, IN)
		_by("chair", IN, 0, 8.3)
		_place("jars", 8.3, -0.26, IN, 0.48)
		_hang("radiator", IN, 0, 11.2, 0.45)
		_place("cardboard_box", 14.0, -0.28, IN)
		_place("cardboard_box", 14.0, -0.27, IN, 0.38, 9)
		_place("crate", 13.3, -0.34)
		_place("bucket", 14.7, -0.25)
		_by("suitcase", IN, 0, 17.6)
	else:
		_hang_lamp("flat_lamp", 3.0, MIDDLE, 0.55)
		_hang_lamp("flat_lamp", 8.6, MIDDLE, 0)
		_hang_lamp("flat_lamp", 14.6, MIDDLE, 0.7)
		_hang_lamp("flat_lamp", 19.6, MIDDLE, 0.35)
		_hang("radiator", IN, 0, 7.0, 0.45)
		_by("wardrobe", IN, 0, 18.3) # nobody ever carried it up
		_by("bottle_crate", IN, 0, 17.3)
		_place("crate", 15.3, -0.33)
	side = EAST
	if upper:
		_place("doormat", 5.25, -0.35, IN)
		_place("doormat", 10.25, -0.35, IN)
		_hang("electric_meter", IN, 0, 6.2, 1.55)
		_hang("electric_meter", IN, 0, 11.2, 1.55)
		_hang("fuse_box", IN, 0, 12.4, 1.45)
		_place("pram", 8.2, -0.28, NORTH)
		_by("bicycle", IN, 0, 16.4)
		_by("telephone_table", NORTH, 0, -0.45)
		_place("potted_plant", 0.25, -1.1)
	else:
		_place("doormat", 3.25, -0.35, IN)
		_place("doormat", 13.75, -0.35, IN)
		_place("shoes", 4.1, -0.2, IN)
		_hang("electric_meter", IN, 0, 4.3, 1.55)
		_hang("electric_meter", IN, 0, 12.8, 1.55)
		_hang("fuse_box", IN, 0, 5.4, 1.45)
		_by("bicycle", IN, 0, 9.4)
		_place("crate", 16.4, -0.34)
		_place("cardboard_box", 16.4, -0.32, IN, 0.56, -7)
		_place("cardboard_box", 17.1, -0.27, IN)
		_by("stool", NORTH, 0, -0.5)
		_place("potted_plant", 0.2, -0.5, NORTH, 0.45)
	# the lamps on the landings of both stairwells
	for on_side: int in [WEST, EAST]:
		side = on_side
		var f := WELL / 2 if side == WEST else LONG - WELL / 2
		_hang_lamp("flat_lamp", f, 1.0, 0.45)


func _furnish_ground_stairs() -> void:
	side = WEST
	_hang("fuse_box", SOUTH, WELL, 0.95, 1.5)
	_place("pram", 2.3, 5.4, OUT)
	_place("crate", 2.35, 4.45)
	_place("cardboard_box", 1.75, 5.65, IN)
	side = EAST
	_hang("fuse_box", NORTH, LONG - WELL, 0.95, 1.5)
	_place("crate", LONG - 2.35, 5.6)
	_place("bottle_crate", LONG - 2.3, 5.6, NORTH, 0.56)
	_place("bucket", LONG - 2.4, 4.9)


# --- ground floor ---

func _furnish_lobby() -> void:
	side = WEST
	_hang_lamp("flat_lamp", 10.6, 3.2, 0.6)
	_hang("mailboxes", NORTH, 8, 3.4, 1.35)
	_hang("mailboxes", NORTH, 8, 2.1, 1.35)
	_hang("notice_board", SOUTH, 12.125, 2.9, 1.55)
	_hang("radiator", SOUTH, 12.125, 4.7, 0.45)
	_by("bench", SOUTH, 12.125, 2.9)
	_place("potted_plant", 11.85, 5.7)
	_by("bicycle", OUT, OUTER, 9.0)
	_place("doormat", 9.25, 5.3, IN)
	_place("bucket", 8.25, 0.95)


## A key-keeper who really lives behind his storeroom.
func _furnish_caretaker() -> void:
	side = WEST
	_hang_lamp("ceiling_lamp", 5.0, 1.4, 0.55)
	_by("bookshelf", NORTH, 3, 0.75)
	_place("crate", 3.35, 2.35)
	_place("crate", 3.33, 2.35, SOUTH, 0.56, 6)
	_place("bucket", 3.25, 1.45)
	_by("kitchen_cabinet", SOUTH, 7.75, 0.75)
	_place("radio", 7.55, 0.75, SOUTH, 0.85)
	_place("bottle_crate", 7.5, 1.5)
	_place("bucket", 7.5, 2.0)
	_hang("coat_rack", SOUTH, 7.75, 1.75, 1.7)

	_hang_lamp("ceiling_lamp", 5.4, 4.4, 0.5)
	_place("iron_bed", 3.46, 4.98, IN)
	_by("tv_stand", OUT, 2.875, 3.6)
	_by("dining_table", IN, 6, 5.35)
	_place("chair", 5.35, 4.95, OUT)
	_place("jars", 5.65, 5.7, IN, 0.75)
	_by("wardrobe", SOUTH, 7.75, 3.55)
	_hang("curtain", IN, 6, 4.12, 1.6)
	_hang("curtain", IN, 6, 6.62, 1.6)
	_place("rug", 5.0, 4.0, OUT)


## Radios, bicycles and everything else that somebody wants repaired.
func _furnish_workshop() -> void:
	side = WEST
	_hang_lamp("ceiling_lamp", 13.4, 1.2, 0.45)
	_hang("coat_rack", NORTH, 12.375, 1.68, 1.75)

	_hang_lamp("ceiling_lamp", 14.6, 4.3, 0.55)
	_hang_lamp("ceiling_lamp", 16.9, 3.0, 0)
	_build("Workbench", [[Vector3(-0.32, 0.79, -0.95), Vector3(0.32, 0.86, 0.95)], [Vector3(-0.3, 0, -0.9), Vector3(0.3, 0.79, -0.82)],
			[Vector3(-0.3, 0, 0.82), Vector3(0.3, 0.79, 0.9)], [Vector3(-0.28, 0.2, -0.82), Vector3(0.28, 0.24, 0.82)]], planks, 16.35, 5.66)
	_place("radio", 16.0, 5.7, IN, 0.86)
	_place("radio", 16.9, 5.8, IN, 0.86, 30)
	_place("stool", 16.5, 5.0)
	_work_lamp(17.35, 5.0, Vector3(-0.35, -0.25, 0.9))
	_by("kitchen_cabinet", IN, 6, 13.2)
	_by("kitchen_cabinet", IN, 6, 14.02)
	_place("jars", 13.3, 5.75, IN, 0.85)
	_by("bookshelf", NORTH, 12.375, 3.1)
	_by("bookshelf", NORTH, 12.375, 3.95)
	_by("tv_stand", OUT, OUTER, 15.9)
	_by("tv_stand", OUT, OUTER, 16.75)
	_by("washing_machine", SOUTH, 18.25, 2.62)
	_by("bicycle", SOUTH, 15.55, 3.9)
	# cover in the middle of the room
	_place("crate", 13.9, 4.2)
	_place("crate", 13.9, 3.58)
	_place("crate", 13.88, 3.9, SOUTH, 0.56, 5)
	_place("fridge", 17.7, 5.6, IN)

	_hang_lamp("flat_lamp", 19.9, 1.3, 0.4)
	_hang("wash_basin", OUT, OUTER, 19.95, 0.8)
	_hang("mirror", OUT, OUTER, 19.95, 1.5)
	_hang("water_heater", OUT, OUTER, 20.75, 1.6)
	_by("toilet", SOUTH, LONG, 1.2)
	_place("bucket", 21.2, 2.1)

	_hang_lamp("ceiling_lamp", 19.9, 4.2, 0.45)
	_by("dining_table", IN, 6, 19.9)
	_place("telephone_table", 21.25, 5.7, SOUTH)
	_place("chair", 19.9, 4.95, OUT)
	_by("bookshelf", NORTH, 18.375, 5.35)
	_hang("radiator", SOUTH, LONG, 4.0, 0.45)
	_place("cardboard_box", 21.2, 2.85, OUT)
	_place("cardboard_box", 21.2, 2.85, OUT, 0.38, 8)
	_by("suitcase", SOUTH, LONG, 4.95)


## Two children, one income: everything in its place.
func _furnish_family() -> void:
	side = EAST
	_hang_lamp("flat_lamp", 1.2, 1.2, 0.4)
	_by("bathtub", NORTH, 0, 1.1)
	_by("toilet", IN, 2.375, 1.0)
	_hang("wash_basin", OUT, THIN, 1.15, 0.8)
	_hang("mirror", OUT, THIN, 1.15, 1.45)
	_by("washing_machine", OUT, THIN, 1.8)
	_hang("water_heater", NORTH, 0, 2.1, 1.65)

	_hang_lamp("ceiling_lamp", 4.4, 1.2, 0.4)
	_hang("coat_rack", OUT, THIN, 4.55, 1.7)
	_place("shoes", 4.4, 0.32, OUT)
	_place("shoes", 4.75, 0.32, OUT, 0.0, 12)
	_by("telephone_table", OUT, THIN, 5.4)

	_hang_lamp("ceiling_lamp", 1.4, 4.2, 0.5)
	_by("stove", NORTH, 0, 2.8)
	_by("sink_unit", NORTH, 0, 3.38)
	_by("kitchen_cabinet", NORTH, 0, 4.1)
	_by("kitchen_cabinet", NORTH, 0, 4.92)
	_by("fridge", NORTH, 0, 5.66)
	_hang("wall_cabinet", NORTH, 0, 2.95, 1.75)
	_place("jars", 0.25, 4.9, NORTH, 0.85)
	_by("dining_table", IN, 6, 1.6)
	_place("stool", 1.3, 5.05)
	_place("stool", 2.45, 5.6)

	_hang_lamp("ceiling_lamp", 4.6, 4.2, 0.35)
	_by("wall_unit", SOUTH, 6.375, 4.55)
	_by("sofa_bed", IN, 6, 4.85)
	_by("tv_stand", OUT, 2.5, 5.7)
	_place("coffee_table", 4.85, 4.45, IN)
	_place("armchair", 3.32, 5.5, NORTH)
	_place("rug", 4.7, 4.1, IN)
	_floor_lamp(3.2, 3.1, 0.35)
	_hang("curtain", IN, 6, 3.38, 1.6)
	_hang("curtain", IN, 6, 5.86, 1.6)

	_hang_lamp("ceiling_lamp", 7.8, 3.2, 0.3)
	_place("iron_bed", 8.66, 4.95, IN)
	_place("iron_bed", 8.66, 2.55, IN)
	_by("nightstand", SOUTH, 9.125, 3.75)
	_hang("wall_carpet", SOUTH, 9.125, 4.7, 1.55)
	_by("wardrobe", NORTH, 6.5, 3.3)
	_place("suitcase", 6.8, 3.3, NORTH, 2.0)
	_by("sewing_machine_table", IN, 6, 7.75)
	_place("chair", 7.75, 5.2, OUT)
	_by("bookshelf", OUT, THIN, 8.6)
	_place("rug", 7.75, 3.6)
	_place("potted_plant", 6.8, 5.7)
	_hang("curtain", IN, 6, 6.95, 1.6)


## Three strangers behind one door: everything there is twice, and nothing matches.
func _furnish_shared() -> void:
	side = EAST
	_hang_lamp("flat_lamp", 10.9, 1.6, 0.4)
	_by("bathtub", NORTH, 9.375, 2.2)
	_by("toilet", NORTH, 9.375, 0.6)
	_by("washing_machine", OUT, OUTER, 10.5)
	_by("washing_machine", OUT, OUTER, 11.15)
	_hang("wash_basin", IN, 3, 10.7, 0.8)
	_hang("wash_basin", IN, 3, 11.3, 0.8)
	_hang("mirror", IN, 3, 10.7, 1.45)
	_hang("water_heater", NORTH, 9.375, 1.2, 1.65)
	_place("bucket", 11.0, 2.75)

	_hang_lamp("ceiling_lamp", 10.9, 4.4, 0.5)
	_by("stove", NORTH, 9.375, 3.42)
	_by("stove", NORTH, 9.375, 3.95)
	_by("sink_unit", NORTH, 9.375, 4.53)
	_by("kitchen_cabinet", NORTH, 9.375, 5.3)
	_hang("wall_cabinet", NORTH, 9.375, 3.6, 1.7)
	_hang("wall_cabinet", NORTH, 9.375, 5.3, 1.7)
	_by("fridge", OUT, 3.125, 10.5)
	_by("fridge", OUT, 3.125, 11.15)
	_by("dining_table", IN, 6, 10.9)
	_place("stool", 10.65, 5.05)
	_place("stool", 11.75, 5.65)
	_place("bottle_crate", 12.25, 5.7)

	_hang_lamp("ceiling_lamp", 13.7, 2.0, 0.45)
	_hang("coat_rack", SOUTH, 14.75, 1.3, 1.7)
	_place("shoes", 14.55, 1.0)
	_place("shoes", 14.5, 1.4, SOUTH, 0.0, -20)
	_by("telephone_table", SOUTH, 14.75, 4.0)
	_by("wardrobe", SOUTH, 14.75, 5.05)
	_by("suitcase", IN, 6, 13.6)
	_place("cardboard_box", 12.95, 5.6)

	_hang_lamp("ceiling_lamp", 16.7, 3.2, 0.45)
	_place("iron_bed", 18.05, 1.25, OUT)
	_place("iron_bed", 18.05, 4.98, IN)
	_place("iron_bed", 16.55, 0.72, SOUTH)
	_by("nightstand", SOUTH, 18.5, 2.5)
	_by("nightstand", SOUTH, 18.5, 3.7)
	_by("dining_table", IN, 6, 16.4)
	_place("radio", 16.1, 5.75, IN, 0.75)
	_place("chair", 16.4, 5.05, OUT)
	_by("wardrobe", NORTH, 14.875, 4.4)
	_place("suitcase", 15.15, 4.4, NORTH, 2.0)
	_place("bottle_crate", 15.15, 5.6)
	_hang("curtain", IN, 6, 17.86, 1.6)


# --- upper floors ---

## Forty years in the same rooms: carpets on the walls, plants, jars for the winter.
func _furnish_old_lady() -> void:
	side = WEST
	_hang_lamp("flat_lamp", 4.0, 1.3, 0.35)
	_by("bathtub", NORTH, 3, 1.15)
	_by("toilet", OUT, OUTER, 4.2)
	_hang("wash_basin", IN, 2.375, 3.85, 0.8)
	_hang("mirror", IN, 2.375, 3.85, 1.45)
	_hang("water_heater", NORTH, 3, 2.1, 1.65)

	_hang_lamp("ceiling_lamp", 6.6, 1.3, 0.4)
	_hang("coat_rack", IN, 2.375, 7.26, 1.75)
	_place("shoes", 7.45, 2.15, IN)

	_hang_lamp("ceiling_lamp", 5.0, 4.2, 0.4)
	_by("stove", NORTH, 3, 2.82)
	_by("sink_unit", NORTH, 3, 3.4)
	_by("kitchen_cabinet", NORTH, 3, 4.12)
	_by("kitchen_cabinet", NORTH, 3, 4.94)
	_hang("wall_cabinet", NORTH, 3, 3.6, 1.7)
	_hang("wall_cabinet", NORTH, 3, 4.6, 1.7)
	_place("jars", 3.25, 4.1, NORTH, 0.85)
	_place("jars", 3.25, 5.0, NORTH, 0.85)
	_by("fridge", SOUTH, 7.75, 2.85)
	_place("radio", 7.45, 2.85, SOUTH, 1.45)
	_by("dining_table", IN, 6, 4.9)
	_place("chair", 4.9, 5.0, OUT)
	_place("chair", 5.75, 5.6, SOUTH)
	_by("bookshelf", SOUTH, 7.75, 4.4)
	_place("crate", 7.4, 5.6)
	_place("jars", 7.4, 5.6, SOUTH, 0.56)
	_place("potted_plant", 6.6, 5.72)
	_hang("curtain", IN, 6, 3.4, 1.6)
	_hang("curtain", IN, 6, 6.1, 1.6)

	_hang_lamp("ceiling_lamp", 10.2, 2.6, 0.4)
	_by("wall_unit", OUT, OUTER, 10.65)
	_place("iron_bed", 11.68, 4.0, IN)
	_hang("wall_carpet", SOUTH, 12.125, 3.9, 1.6)
	_by("nightstand", SOUTH, 12.125, 2.75)
	_by("sofa_bed", NORTH, 7.875, 3.6)
	_hang("wall_carpet", NORTH, 7.875, 3.6, 1.7)
	_place("coffee_table", 9.35, 3.6)
	_by("tv_stand", IN, 6, 11.7)
	_place("armchair", 8.35, 5.4, NORTH)
	_place("rug", 9.9, 2.3, OUT)
	_floor_lamp(8.15, 2.35, 0.35)
	_place("potted_plant", 9.2, 5.72)
	# the balcony
	_place("crate", 8.35, 7.0)
	_place("jars", 8.35, 7.0, IN, 0.56)
	_place("potted_plant", 9.0, 7.2)
	_place("bucket", 9.45, 7.25)


## The paper is off, the tiles have not come, and the men sleep on the sofa.
func _furnish_renovation() -> void:
	side = WEST
	_hang_lamp("ceiling_lamp", 15.6, 2.4, 0)
	_work_lamp(16.55, 2.9, Vector3(0.45, -0.12, -0.9))
	# a table of planks on crates
	_place("crate", 13.5, 2.0)
	_place("crate", 13.5, 3.4)
	_build("Planks", [[Vector3(-1.05, 0, -0.29), Vector3(1.05, 0.05, 0.29)]], planks, 13.5, 2.7, 0.56)
	_place("bucket", 13.4, 2.3, SOUTH, 0.61)
	_place("bucket", 14.2, 1.7)
	_sacks(12.75, 0.6)
	_sacks(17.35, 2.35)
	_place("bathtub", 16.7, 5.4, IN)
	_place("cardboard_box", 14.55, 5.4)
	_place("cardboard_box", 14.55, 4.85, SOUTH, 0.0, 5)
	_place("cardboard_box", 14.55, 5.15, SOUTH, 0.38, -4)
	_hang("radiator", IN, 6, 13.5, 0.45)
	_place("stool", 15.3, 5.5)
	_place("radio", 15.3, 5.5, IN, 0.45)

	_place("toilet", 19.45, 1.2, SOUTH)
	_place("cardboard_box", 19.5, 2.0)
	_place("bucket", 18.2, 0.5)
	_hang_lamp("ceiling_lamp", 18.8, 1.2, 0.35)

	_place("crate", 20.35, 0.5)
	_place("crate", 20.36, 0.5, SOUTH, 0.56, 4)
	_sacks(21.15, 0.6)
	_hang_lamp("ceiling_lamp", 20.7, 1.2, 0.25)

	_hang_lamp("ceiling_lamp", 19.6, 4.2, 0.45)
	_by("sofa_bed", IN, 6, 18.95)
	_place("stool", 20.3, 5.6)
	_place("bottle_crate", 21.2, 5.0)
	_by("suitcase", SOUTH, LONG, 5.6)
	_place("cardboard_box", 18.1, 2.85, OUT)
	_place("cardboard_box", 18.1, 2.85, OUT, 0.38, 7)


## A teacher with more books than shelves.
func _furnish_piano() -> void:
	side = EAST
	_hang_lamp("ceiling_lamp", 1.9, 3.0, 0.35)
	_by("piano", OUT, OUTER, 1.35)
	_place("chair", 1.35, 1.3, IN)
	_by("bookshelf", SOUTH, 3.875, 3.2)
	_by("bookshelf", SOUTH, 3.875, 4.02)
	_by("bookshelf", SOUTH, 3.875, 4.84)
	_floor_lamp(3.6, 5.65, 0.4)
	_by("sofa_bed", IN, 6, 1.95)
	_place("coffee_table", 1.95, 4.5, IN)
	_place("armchair", 0.45, 4.35, NORTH)
	_place("rug", 1.95, 3.2, IN)
	_place("potted_plant", 0.3, 5.65)
	_hang("radiator", NORTH, 0, 2.85, 0.45)
	_hang("curtain", IN, 6, 0.62, 1.6)
	_hang("curtain", IN, 6, 3.36, 1.6)

	_hang_lamp("ceiling_lamp", 5.2, 1.6, 0.4)
	_hang("coat_rack", NORTH, 4, 0.75, 1.75)
	_place("shoes", 4.2, 0.95, NORTH)
	_by("telephone_table", NORTH, 4, 0.5)

	_hang_lamp("ceiling_lamp", 5.2, 4.6, 0.45)
	_by("stove", NORTH, 4, 3.7)
	_by("sink_unit", NORTH, 4, 4.3)
	_by("kitchen_cabinet", NORTH, 4, 5.05)
	_hang("wall_cabinet", NORTH, 4, 4.9, 1.7)
	_by("fridge", SOUTH, 6.5, 3.74)
	_by("kitchen_cabinet", SOUTH, 6.5, 4.5)
	_by("dining_table", IN, 6, 5.3)
	_place("stool", 5.2, 5.0)

	_hang_lamp("flat_lamp", 7.8, 1.0, 0.4)
	_by("bathtub", SOUTH, 9.125, 1.05)
	_by("toilet", OUT, OUTER, 8.1)
	_hang("wash_basin", IN, 1.875, 7.6, 0.8)
	_hang("mirror", IN, 1.875, 7.6, 1.45)

	_hang_lamp("ceiling_lamp", 7.8, 4.0, 0)
	_floor_lamp(6.85, 5.4, 0.35)
	_place("iron_bed", 8.66, 3.65, OUT)
	_by("nightstand", SOUTH, 9.125, 4.85)
	_by("wardrobe", NORTH, 6.625, 4.3)
	_place("suitcase", 6.9, 4.3, NORTH, 2.0)
	_by("bookshelf", OUT, 1.9375, 8.6)
	_by("sewing_machine_table", IN, 6, 7.75)
	_hang("curtain", IN, 6, 8.75, 1.6)


## A young couple with a pram and their grandparents' furniture.
func _furnish_walk_through() -> void:
	side = EAST
	_hang_lamp("ceiling_lamp", 10.9, 0.95, 0.4)
	_place("doormat", 10.25, 0.5, IN)
	_place("shoes", 11.2, 0.3, OUT)
	_hang("mirror", NORTH, 9.375, 1.35, 1.5)

	_hang_lamp("flat_lamp", 10.8, 2.75, 0.35)
	_place("bathtub", 9.375 + 0.36, 2.72, NORTH)
	_by("toilet", SOUTH, 12.25, 3.25)
	_by("washing_machine", IN, 3.625, 10.75)
	_hang("wash_basin", SOUTH, 12.25, 2.35, 0.8)
	_hang("mirror", SOUTH, 12.25, 2.35, 1.45)

	_hang_lamp("ceiling_lamp", 10.8, 4.8, 0.45)
	_by("stove", NORTH, 9.375, 4.05)
	_by("sink_unit", NORTH, 9.375, 4.63)
	_by("kitchen_cabinet", NORTH, 9.375, 5.38)
	_hang("wall_cabinet", NORTH, 9.375, 4.3, 1.7)
	_hang("wall_cabinet", NORTH, 9.375, 5.2, 1.7)
	_by("fridge", OUT, 3.75, 10.6)
	_by("dining_table", IN, 6, 10.65)
	_place("stool", 11.55, 5.78)

	_hang_lamp("ceiling_lamp", 14.0, 2.6, 0.4)
	_by("sofa_bed", NORTH, 12.375, 2.87)
	_hang("wall_carpet", NORTH, 12.375, 2.87, 1.7)
	_place("coffee_table", 13.9, 2.6)
	_by("tv_stand", SOUTH, 15.625, 2.25)
	_by("bookshelf", SOUTH, 15.625, 1.35)
	_by("bookshelf", SOUTH, 15.625, 0.55)
	_hang("coat_rack", OUT, THIN, 14.4, 1.75)
	_place("armchair", 15.1, 5.45, SOUTH)
	_floor_lamp(15.35, 4.6, 0.35)
	_place("rug", 14.1, 3.6, IN)
	_by("bicycle", IN, 7.4, 14.9) # on the balcony

	_hang_lamp("ceiling_lamp", 17.0, 3.0, 0.35)
	_by("wardrobe", SOUTH, 18.5, 4.6)
	_place("cardboard_box", 18.2, 4.4, SOUTH, 2.0)
	_place("iron_bed", 17.53, 0.62, SOUTH)
	_place("iron_bed", 17.53, 1.5, SOUTH)
	_hang("wall_carpet", SOUTH, 18.5, 1.3, 1.65)
	_by("nightstand", SOUTH, 18.5, 2.2)
	_place("pram", 17.9, 2.8, SOUTH)
	_by("sewing_machine_table", IN, 6, 17.1)
	_place("rug", 17.0, 4.6)
	_hang("curtain", IN, 6, 16.0, 1.6)


# --- roof and yard ---

func _furnish_roof() -> void:
	group = things
	for spot: Vector2 in [Vector2(-4.6, 6.4), Vector2(4.6, 3.6), Vector2(-4.6, 13.2), Vector2(4.6, 11.0), Vector2(-4.2, 19.2)]: # x, f
		_put_boxes("Vent", [[Vector3(-0.45, 0, -0.35), Vector3(0.45, 1.15, 0.35)]], look.facade, Vector3(spot.x, _floor(), -spot.y))
		_put_boxes("VentLid", [[Vector3(-0.55, 1.23, -0.45), Vector3(0.55, 1.29, 0.45)]], iron, Vector3(spot.x, _floor(), -spot.y))
	for spot: Vector3 in [Vector3(-2.6, 5.0, 20), Vector3(3.0, 6.6, -35), Vector3(-3.1, 10.0, 60), Vector3(2.4, 14.4, 5), Vector3(-6.4, 16.6, -20), Vector3(5.9, 8.2, 40)]:
		_antenna(Vector3(spot.x, _floor(), -spot.y), deg_to_rad(spot.z))
	group = null
	side = WEST
	# somebody comes up here in the evening
	_place("chair", 12.0, 4.6, IN, 0.0, 170)
	_place("bottle_crate", 11.4, 4.9)
	_place("crate", 17.4, 2.2)
	_place("crate", 17.4, 2.85)
	_place("bucket", 9.0, 3.4)
	side = EAST
	_place("crate", 16.6, 1.4)
	_place("cardboard_box", 16.6, 1.4, SOUTH, 0.56, 10)
	for on_side: int in [WEST, EAST]:
		side = on_side
		_hang_lamp("flat_lamp", WELL / 2 if side == WEST else LONG - WELL / 2, 1.0, 0.45 if side == WEST else 0.0)


## A television aerial on a pole with two wires.
func _antenna(foot: Vector3, turn: float) -> void:
	var shape := _shape_once("antenna", func(s: Shape) -> void:
		s.box(Vector3(-0.02, 0, -0.02), Vector3(0.02, 2.6, 0.02))
		s.box(Vector3(-0.12, 0, -0.12), Vector3(0.12, 0.06, 0.12))
		s.box(Vector3(-0.6, 2.44, -0.015), Vector3(0.6, 2.47, 0.015))
		for i in 6:
			var x := -0.55 + i * 0.22
			var half := 0.46 - i * 0.05
			s.box(Vector3(x - 0.01, 2.45, -half), Vector3(x + 0.01, 2.47, half)), false)
	_put_shape("Antenna", shape, iron, Transform3D(Basis(Vector3.UP, turn), foot), false)


func _furnish_yard() -> void:
	var y := GROUND
	for f: float in [5.9, 12.4]: # one on each side of the porch, backs to the house
		_place_at("bench", Vector3(-8.15, y, -f), -PI / 2)
	_street_lamp(Vector3(-12.6, y, -6.4), PI / 2, 0.8)
	_street_lamp(Vector3(-12.6, y, -14.9), PI / 2, 0.0)
	_place_at("swing", Vector3(-17.2, y, -5.6), 0.35)
	_place_at("carpet_frame", Vector3(-15.6, y, -0.6), 0.0)
	for i in 3:
		_place_at("garbage_bin", Vector3(-20.2, y, -16.6 - i * 1.0), PI / 2)
	_place_at("bicycle", Vector3(-8.02, y, -14.5), PI / 2)
	_place_at("bucket", Vector3(-8.05, y, -6.95), 0)
	_place_at("crate", Vector3(-19.6, y, -20.9), 0.1)
	_place_at("crate", Vector3(-18.9, y, -20.9), 0)
	_place_at("bench", Vector3(9.6, y, -4.0), -PI / 2)
	_place_at("carpet_frame", Vector3(10.0, y, -10.5), PI / 2)
	_place_at("garbage_bin", Vector3(8.4, y, -15.0), PI / 2)
	# foundation blocks that were left over; good to hide behind
	group = things
	var block := [[Vector3(-1.2, 0, -0.3), Vector3(1.2, 0.58, 0.3)]]
	for spot: Vector4 in [Vector4(-13.6, 0, 12.6, 0), Vector4(-13.4, 0.58, 12.6, 0), Vector4(-16.4, 0, 13.4, 1), Vector4(-19.0, 0, 9.0, 1), Vector4(9.8, 0, 7.4, 1), Vector4(-10.6, 0, 19.0, 0)]:
		var boxes := block if spot.w == 0 else [[Vector3(-0.3, 0, -1.2), Vector3(0.3, 0.58, 1.2)]]
		_put_boxes("Block", boxes, stone, Vector3(spot.x, y + spot.y, -spot.z))
	# a sandbox without much sand
	_put_boxes("Sandbox", [[Vector3(-1, 0, -1), Vector3(1, 0.22, -0.9)], [Vector3(-1, 0, 0.9), Vector3(1, 0.22, 1)],
			[Vector3(-1, 0, -0.9), Vector3(-0.9, 0.22, 0.9)], [Vector3(0.9, 0, -0.9), Vector3(1, 0.22, 0.9)]], planks, Vector3(-17.6, y, -2.2))
	group = null


## It stands on the lawn and leans over the drive.
func _street_lamp(foot: Vector3, yaw: float, energy: float) -> void:
	_place_at("street_lamp", foot, yaw)
	if energy > 0:
		_static_light("Lamp", foot + Basis(Vector3.UP, yaw) * Vector3(0, 3.7, 0.2), WARM, energy, 11)


## A builder's lamp on three legs. aim: where it shines, with x away from the corridor and z along f.
func _work_lamp(f: float, v: float, aim: Vector3) -> void:
	var foot := Vector3(_x(v), _floor(), -f)
	var way := Vector3(aim.x * side, aim.y, -aim.z).normalized()
	var stand := _shape_once("work lamp", func(s: Shape) -> void:
		for i in 3:
			var leg := Transform3D(Basis(Vector3.UP, i * TAU / 3) * Basis(Vector3.RIGHT, deg_to_rad(16)), Vector3(0, 0.96, 0))
			s.box(Vector3(-0.012, -1.0, -0.012), Vector3(0.012, 0, 0.012), leg)
		s.box(Vector3(-0.012, 0.9, -0.012), Vector3(0.012, 1.18, 0.012)), false)
	var head := _shape_once("work lamp head", func(s: Shape) -> void:
		s.box(Vector3(-0.15, -0.1, 0), Vector3(0.15, 0.1, 0.09)), false)
	group = things
	_put_shape("WorkLamp", stand, iron, Transform3D(Basis(), foot), false)
	var turned := Transform3D(Basis.looking_at(way), foot + Vector3(0, 1.22, 0))
	_put_shape("WorkLampHead", head, iron, turned, false)
	var pane := QuadMesh.new()
	pane.size = Vector2(0.26, 0.16)
	var glow := _mesh_node(pane, load("res://art/materials/bulb.tres"), turned * Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0, -0.005)), false)
	glow.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_put("WorkLampGlow", glow)
	group = null
	var light := SpotLight3D.new()
	light.name = "WorkLight"
	light.position = turned.origin + way * 0.05
	light.basis = turned.basis
	light.light_color = Color(1.0, 0.94, 0.80)
	light.light_energy = 1.6
	light.spot_range = 9
	light.spot_angle = 52
	light.shadow_enabled = true
	light.light_bake_mode = Light3D.BAKE_STATIC
	things.add_child(light, true) # MovingLights copies only round lamps, so guns and people get a glow instead
	_windows += 1
	_window_glow("WindowGlow%d" % _windows, light.position + way * 0.8, 0.6, light.light_color)


## Three sacks of plaster.
func _sacks(f: float, v: float) -> void:
	var boxes := []
	for i in 3:
		var shift := 0.03 * (i % 2)
		boxes.append([Vector3(-0.3 + shift, i * 0.14, -0.2), Vector3(0.3 + shift, i * 0.14 + 0.13, 0.2 - shift)])
	_build("Sacks", boxes, plaster, f, v)


# --- light ---

## Still pictures for the floors that shine: the tiled corridors, the lobby, two kitchens and the parquet.
func _add_reflections() -> void:
	for i in STOREYS:
		_shine("ShineCorridor%d" % (i + 1), Vector3(0, i * RISE + 1.3, -LONG / 2), Vector3(2 * HALF + 0.2, H + 0.2, LONG + 0.2), Vector3(0, 0.2, 0))
	for room: String in ["Lobby1", "Shared1Kitchen", "Family1Living", "Piano2Kitchen", "Piano2Living", "WalkThrough2Living"]:
		var marker: Marker3D = root.get_node("Rooms/" + room)
		_shine("Shine" + room, marker.position, marker.get_meta("size") + Vector3.ONE * 0.2, Vector3(0, 0.2, 0))


func _light() -> void:
	var sun := _add_sun()
	sun.light_energy = 4.0
	sun.directional_shadow_max_distance = 60
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS # looks the same as four and draws far less
	var env := _add_sky()
	var lightmap := _add_light_map("res://scenes/apartments_static.lmbake")
	if lightmap.light_data == null: # plain light until the first bake
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.80, 0.86, 0.92)
		env.ambient_light_energy = 0.55

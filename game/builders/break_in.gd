extends "res://builders/break_in_things.gd"
## An old family villa to break into, somewhere in the east: two floors, a cellar, a glazed veranda with a balcony on top and a
## garage, with slanted walls and a bay. The plan is docs/maps/break_in.json (tools/draw_map_plan.py checks and draws it);
## nothing here says where a wall or a bed stands. Walls: break_in_shell.gd, floors, stairs and roof: break_in_floors.gd,
## things without a model: break_in_things.gd, what differs between rounds: scripts/break_in_round.gd.

const BAKED := "res://scenes/break_in_static.lmbake"
const SUNNY := "res://scenes/break_in_sun.lmbake"
const DAY_FILL := 0.5 ## light from a window into the room, per square meter of glass
const DAY_GLOW := 0.55 ## the same for guns and people
const LAMP_FOR := 26.0 ## one lamp for so many square meters
## Lamps: what hangs there and how bright each is.
const LAMPS := {"hall": ["ceiling_lamp", 1.1], "living": ["ceiling_lamp", 1.1], "study": ["ceiling_lamp", 0.95], "bath": ["flat_lamp", 1.1], "dining": ["ceiling_lamp", 1.05], "kitchen": ["ceiling_lamp", 1.1], "pantry": ["flat_lamp", 0.9],
	"stairs": ["ceiling_lamp", 1.1], "laundry": ["flat_lamp", 1.0], "garage": ["flat_lamp", 1.4], "veranda": ["flat_lamp", 0.5], "parents": ["ceiling_lamp", 0.85], "grandma": ["ceiling_lamp", 0.85], "guest": ["ceiling_lamp", 0.85],
	"children": ["ceiling_lamp", 0.9], "bath2": ["flat_lamp", 1.1], "sitting": ["ceiling_lamp", 0.95], "landing": ["ceiling_lamp", 1.0], "cellar": ["flat_lamp", 1.3], "store": ["flat_lamp", 1.3]}
const MORE_LAMPS := {"living": [Vector2(9.3, 7.7)], "cellar": [Vector2(23.4, 10.7)]} ## where the others leave a corner dark

var things: Node3D
var _windows := 0


func build() -> Node:
	if not FileAccess.file_exists(ProjectSettings.globalize_path(PLAN)):
		return _rebuild_floors("res://scenes/break_in.tscn")
	_make_materials()
	_make_root("BreakIn", "res://scripts/break_in.gd")
	root.all_baked = BAKED
	root.sun_live = SUNNY
	root.live_share = 0.85
	_read_plan()
	_choose_looks()
	_skins()
	props = _new_group("Props")
	_new_group("Rooms")
	_new_group("Spawns")
	_plan_walls()
	_walls()
	_all_floors()
	things = _new_group("Furniture")
	_furnish()
	_furnish_yard()
	_hang_lamps()
	_mark_rooms()
	_mark_starts()
	_tell_versions()
	_write_things()
	_probe_the_air()
	_light()
	_add_live_lights()
	print("%d panels, %d of them slabs in floors; %d boxes of floor for bullets; %d nodes" % [root.find_children("*", "BreakablePanel", true, false).size(), slabs,
			root.floor_boxes.size() / 2, root.find_children("*", "", true, false).size()])
	return root


# --- furniture ---

func _furnish() -> void:
	for id: String in rooms:
		var room: Dictionary = rooms[id]
		var all := []
		for t: Dictionary in room.get("things", []):
			var thing := _thing(t, room.z)
			if thing:
				thing.set_meta("stands_in", id)
			all.append(thing)
		var setup := 0
		for other: Dictionary in room.get("other", []):
			setup += 1
			for move: Array in other.moves:
				var thing: Node3D = all[int(move[0])]
				var spots: Dictionary = thing.get_meta("spots", {})
				spots[setup] = [_in_world(_point(move[1]), thing.position.y), deg_to_rad(move[2])]
				thing.set_meta("spots", spots)
				thing.set_meta("room", id)
				_leave_out(thing)


## What may stand elsewhere has no part in the baked light.
func _leave_out(thing: Node3D) -> void:
	for mesh: Node in thing.find_children("*", "GeometryInstance3D", true, false):
		mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED


## A thing of the plan. z: the floor it stands on.
func _thing(t: Dictionary, z: float) -> Node3D:
	var thing: Node3D
	var high: float = z + t.get("lift", 0.0)
	if t.has("kind"):
		thing = Furniture.make(t.kind)
		if t.kind in Furniture.ON_WALL:
			high += Furniture.size_of(t.kind).y / 2
	elif t.block == "old bath":
		thing = Furniture.make("bathtub")
	else:
		thing = _stand_in(t.block, Vector3(t.size[0], t.height, t.size[1]), t.get("opens", 0) > 0)
	thing.position = _in_world(_point(t.at), high)
	thing.rotation.y = deg_to_rad(t.get("turn", 0))
	if t.has("sometimes"):
		thing.set_meta("gone", {"truck": false})
		_leave_out(thing)
	things.add_child(thing, true) # a lasting name, so baked light finds it again
	return thing


## Walls that stand on their own: one thick panel that heavy charges break.
func _masonry(t: Dictionary, z: float) -> Node3D:
	var brick: bool = t.get("material", "brick") == "brick"
	var size := Vector2(t.size[0], t.size[1])
	var turn := deg_to_rad(t.get("turn", 0))
	if size.y > size.x:
		size = Vector2(size.y, size.x)
		turn += PI / 2
	var skin := clay if brick else stone
	var kind := _kind(Kit.BRICK if brick else Kit.CONCRETE, size.y, skin, skin, SUNSET)
	var way := Vector2.from_angle(turn)
	var front := Vector3(-way.y, 0, -way.x)
	var wide := maxf(0.25, floorf(size.x / 0.125 + 0.001) * 0.125)
	var tall: float = floorf(t.height / 0.125 + 0.001) * 0.125
	group = things
	var start: Vector2 = _point(t.at) - way * wide / 2 + Vector2(-way.y, way.x) * size.y / 2
	_solid_wall(t.block.to_pascal_case(), kind, _in_world(start, z), _in_world(way), front, 0, wide, 0, tall)
	group = null
	return null


func _furnish_yard() -> void:
	for t: Dictionary in plan.yard.things:
		match t.block:
			"low wall", "concrete fence", "concrete blocks", "flower bed":
				_masonry(t, -0.01)
			"well":
				_ring(t, 0.25)
				_put_boxes_at("WellRoof", t, [[Vector3(-0.72, 1.0, -0.05), Vector3(-0.62, 2.0, 0.05)], [Vector3(0.62, 1.0, -0.05), Vector3(0.72, 2.0, 0.05)],
						[Vector3(-0.9, 2.0, -0.5), Vector3(0.9, 2.06, 0.5)], [Vector3(-0.62, 1.4, -0.06), Vector3(0.62, 1.52, 0.06)]])
			"coal bunker":
				_ring(t, 0.125)
				var coal := t.duplicate()
				coal.merge({block = "coal heap", size = [t.size[0] - 0.5, t.size[1] - 0.5], height = 0.9}, true)
				_thing(coal, 0)
			"row of garages", "transformer hut", "wood shed":
				_shed(t)
			_:
				_thing(t, 0)


func _put_boxes_at(name: String, t: Dictionary, boxes: Array) -> void:
	group = things
	_put_boxes(name, boxes, planks, _in_world(_point(t.at)))
	group = null


## Four walls around a place, whose corners meet without standing in each other.
func _ring(t: Dictionary, thick: float) -> void:
	var w: float = t.size[0]
	var d: float = t.size[1]
	for side: float in [-1, 1]:
		var long := t.duplicate()
		long.merge({at = [t.at[0], t.at[1] + side * (d - thick) / 2], size = [w, thick]}, true)
		_masonry(long, -0.01)
		var short := t.duplicate()
		short.merge({at = [t.at[0] + side * (w - thick) / 2, t.at[1]], size = [d - 2 * thick, thick], turn = 90}, true)
		_masonry(short, -0.01)


## A small building in the yard: walls that break around an empty inside, a gate on its long side and a flat roof.
func _shed(t: Dictionary) -> void:
	var material: int = KINDS[t.material]
	var thick: float = THICK[material]
	var skin: Material = {"concrete": look.fence, "brick": clay, "wood": planks}[t.material]
	var kind := _kind(material, thick, skin, _core(material), FROM_ROOMS)
	var name: String = t.block.to_pascal_case()
	var half := Vector2(t.size[0], t.size[1]) / 2
	var middle := _point(t.at)
	var tall: float = floorf(t.height / 0.125) * 0.125
	group = things
	var towards := (Vector2(8, 8) - middle)
	# seen from the middle: which way each wall looks, how long it is and how far away
	for side: Array in [[Vector2.RIGHT, half.y, half.x], [Vector2.LEFT, half.y, half.x], [Vector2.UP, half.x, half.y], [Vector2.DOWN, half.x, half.y]]:
		var out: Vector2 = side[0]
		var ends: float = side[1] if out.x == 0 else side[1] - thick # the long walls stand between the others
		var way := Vector2(-out.y, out.x)
		var start: Vector2 = middle + out * side[2] - way * ends
		var openings := []
		if out.x != 0 and out.x * towards.x > 0:
			var gates := 2 if t.block == "row of garages" else 1
			for i in gates:
				var at := snappedf(ends * 2 * (i + 0.5) / gates - 1.0, 0.125)
				openings.append({n = -1, kind = "double door", at = at, from = at, wide = 2.0, low = 0.0, high = 2.125, top = 2.125, outside = false})
		var front := Vector3(out.x, 0, -out.y)
		if openings:
			var w := Wall.new()
			w.name = name
			w.left = "garage"
			w.right = "yard"
			w.material = material
			var done := 0.0
			for o: Dictionary in openings:
				_solid_wall(name, kind, _in_world(start), _in_world(way), front, done, o.from, 0, tall)
				_solid_wall(name + "Above", kind, _in_world(start), _in_world(way), front, o.from, o.from + o.wide, o.top, tall)
				_doors(w, kind, _in_world(start), _in_world(way), front, o)
				done = o.from + o.wide
			_solid_wall(name, kind, _in_world(start), _in_world(way), front, done, _whole(ends * 2), 0, tall)
		else:
			_solid_wall(name, kind, _in_world(start), _in_world(way), front, 0, _whole(ends * 2), 0, tall)
	_prism(name + "Roof", _square(middle, half * 2 + Vector2.ONE * 0.3), tall, tall + 0.12, "ground", look.felt)
	group = null


func _whole(size: float) -> float:
	return snappedf(size, 0.125)


# --- light ---

## Places in a room far from its walls and from each other, the middle first. Not over stairs.
func _places_in(id: String, count: int) -> Array[Vector2]:
	var outline := _corners(rooms[id])
	var low := outline[0]
	var high := outline[0]
	for p in outline:
		low = low.min(p)
		high = high.max(p)
	var free: Array = [] # [place, how far from the next wall]
	for x in range(1, 24):
		for y in range(1, 24):
			var p := low + (high - low) * Vector2(x, y) / 24
			if not Geometry2D.is_point_in_polygon(p, outline):
				continue
			var near := INF
			for w in walls:
				if w.sheet == rooms[id].sheet and id in [w.left, w.right]:
					near = minf(near, p.distance_to(Geometry2D.get_closest_point_to_segment(p, w.a, w.b)))
			for well in _wells:
				if (well.high > rooms[id].z + 1 and well.low < rooms[id].z + 3 or well.low < rooms[id].z and well.high > rooms[id].z) and Geometry2D.is_point_in_polygon(p, _grown(well.outline, 0.4)):
					near = 0.0
			if near > 0.4:
				free.append([p, near])
	var all: Array[Vector2] = []
	for i in count:
		var best := Vector2.ZERO
		var most := -1.0
		for one: Array in free:
			var good: float = one[1]
			for other in all:
				good = minf(good, other.distance_to(one[0]) * 0.5)
			if good > most:
				most = good
				best = one[0]
		all.append(best)
	return all


func _middle_of(id: String) -> Vector2:
	return _places_in(id, 1)[0]


func _hang_lamps() -> void:
	for id: String in rooms:
		var room: Dictionary = rooms[id]
		if room.has("outside"):
			continue
		var top: float = _ceiling(id) if room.sheet == "cellar" else room.z + _ceiling_high(id)
		for at in _places_in(id, clampi(roundi(_size_of(_corners(room)) / LAMP_FOR), 1, 5)):
			_lamp_at(LAMPS[id][0], at, top, LAMPS[id][1])
		for at: Vector2 in MORE_LAMPS.get(id, []):
			_lamp_at(LAMPS[id][0], at, top, LAMPS[id][1])


func _lamp_at(kind: String, at: Vector2, top: float, energy: float, reach := 9.0) -> void:
	var lamp := Furniture.make(kind)
	lamp.position = _in_world(at, top)
	things.add_child(lamp, true)
	lamp.get_node("Bulb").visible = energy > 0
	if energy > 0:
		_static_light("Lamp", lamp.position + Vector3.DOWN * 0.36, WARM, energy, reach)


## Daylight comes in through every window that looks out.
func _glaze(name: String, kind: Dictionary, start: Vector3, along: Vector3, front: Vector3, o: Dictionary) -> void:
	super(name, kind, start, along, front, o)
	if kind.behind != SUNSET:
		return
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


## Where the bake measures the light for everything that moves: in every room at the height of guns and of heads, and in the yard.
func _probe_the_air() -> void:
	var places: Array[Vector3] = []
	for id: String in rooms:
		var room: Dictionary = rooms[id]
		if room.has("outside"):
			continue
		var outline := _corners(room)
		var inner := Geometry2D.offset_polygon(outline, -0.35, Geometry2D.JOIN_MITER)
		var heights: Array[float] = [0.6, 1.7]
		var low := outline[0]
		var high := outline[0]
		for p in outline:
			low = low.min(p)
			high = high.max(p)
		var count := ((high - low) / PROBE_EVERY).ceil()
		for x in int(count.x):
			for y in int(count.y):
				var p := low + (high - low) * (Vector2(x, y) + Vector2(0.5, 0.5)) / count
				if not inner.is_empty() and Geometry2D.is_point_in_polygon(p, inner[0]):
					for h in heights:
						places.append(_in_world(p, room.z + h))
	var area := _yard_area()
	for x in range(int(area.position.x) + 1, int(area.end.x), 4):
		for y in range(int(area.position.y) + 1, int(area.end.y), 4):
			var id := _room_at("ground", Vector2(x, y))
			if id == "yard" or id == "":
				places.append(_in_world(Vector2(x, y), 1.2))
	var openings: Dictionary = root.get_meta("openings")
	for n: int in openings: # on both sides of the doors that lead out, or they are as dark as what lies between
		var o: Dictionary = openings[n]
		if "door" in o.kind and o.rooms.any(func(id: String) -> bool: return id in ["yard", "earth"]):
			for far: float in [-0.5, 0.5]:
				for h: float in [0.6, 1.7]:
					places.append(o.at + o.way * far + Vector3.UP * h)
	for i in places.size():
		var probe := LightmapProbe.new()
		probe.name = "Probe%d" % i
		probe.position = places[i]
		root.add_child(probe)
	print("%d places where the light is measured" % places.size())


func _light() -> void:
	var sun := _add_sun()
	sun.light_energy = 4.0
	sun.directional_shadow_max_distance = 60
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	var env := _add_sky()
	var lightmap := _add_light_map(BAKED)
	if lightmap.light_data == null: # plain light until the first bake
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.80, 0.86, 0.92)
		env.ambient_light_energy = 0.55


# --- marks for the game ---

func _mark_rooms() -> void:
	for id: String in rooms:
		var room: Dictionary = rooms[id]
		if room.has("outside"):
			continue
		var marker := Marker3D.new()
		marker.name = id.to_pascal_case()
		marker.position = _in_world(_middle_of(id), room.z + minf(1.2, room.high / 2))
		root.get_node("Rooms").add_child(marker, true)


## Where somebody looks at first is the longest free view, see test_every_start_has_a_view.
func _mark_starts() -> void:
	for start: Dictionary in plan.starts:
		_mark_start(start.room.to_pascal_case(), _in_world(_point(start.at), rooms[start.room].z), deg_to_rad(start.look - 90))
	var area: Array = plan.spawn.area
	_mark_start("Yard", _in_world(Vector2(area[0] + area[2], area[1] + area[3]) / 2), deg_to_rad(plan.spawn.look - 90)) # along the way out, with cover from the windows

	_mark_start("YardRear", _in_world(Vector2(21.0, 27.0)), PI)


func _mark_start(name: String, at: Vector3, yaw: float) -> void:
	var marker := Marker3D.new()
	marker.name = name
	marker.position = at + Vector3.UP * 0.05
	marker.rotation.y = yaw
	root.get_node("Spawns").add_child(marker, true)


## What break_in_round.gd has to know of the plan.
func _tell_versions() -> void:
	var rules: Dictionary = plan.versions.duplicate()
	for list: String in ["inner", "outer", "ways", "rooms"]:
		rules[list] = []
	rules.setups = {}
	for id: String in rooms:
		if not rooms[id].has("outside"):
			rules.rooms.append(id)
		if rooms[id].has("other"):
			rules.setups[id] = rooms[id].other.size()
	for o: Dictionary in plan.openings:
		if o.has("lock"):
			rules["inner" if o.lock.begins_with("D") else "outer"].append(o.lock)
	for w in walls:
		for o: Dictionary in w.openings:
			if o.kind != "window" and o.kind != "gap" and w.left in rules.rooms and w.right in rules.rooms:
				rules.ways.append([w.left, w.right, o.get("lock", "")])
	for s: Dictionary in plan.stairs:
		if s.low[0] in rules.rooms and s.top[0] in rules.rooms:
			rules.ways.append([s.low[0], s.top[0], ""])
	root.versions = rules
	root.set_meta("openings", open_at)
	root.set_meta("room_corners", _all_corners())


func _all_corners() -> Dictionary:
	var all := {}
	for id: String in rooms:
		all[id] = [_corners(rooms[id]), rooms[id].z]
	return all

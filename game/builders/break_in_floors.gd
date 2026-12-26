extends "res://builders/break_in_shell.gd"
## The floors, ceilings, roofs, stairs and the ground of the break-in house.
## A floor has the outline of its room and never breaks at its rim, where it lies on the walls. In the middle of the rooms
## upstairs a slab lies in it that charges break. For bullets all floors of one height are laid out in boxes, see _feel_floors().

const RISER := 0.15 ## the highest step the game climbs
const RUNG := 0.125 ## how finely the edges of floors stop bullets
const RIM := 0.45 ## of an upper floor, which holds when the middle breaks
const FENCE := 2.5
const SKY_HIGH := 14.0 ## how high the world's border reaches
const STEP_WIDE := 0.2 ## of the steps down into the boiler house

var _floors := {} ## by [top, thickness]: outlines without dents
var _wells: Array[Dictionary] = [] ## holes in floors: {outline, low, high}: cuts every floor between these heights
var slabs := 0


func _all_floors() -> void:
	group = _new_group("Floors")
	_find_wells()
	_ground()
	for id: String in rooms:
		var room: Dictionary = rooms[id]
		var outline := _corners(room)
		match room.sheet:
			"cellar":
				_floor(id, outline, room.z, 0.3, stone, null)
				_floor(id + "Ceiling", _grown(outline, -0.126), -0.2, -0.2 - _ceiling(id), null, _look_of(id) if id != "bunker" else stone)
			"ground":
				if room.has("within"):
					_floor(id + "Roof", _grown(outline, 0.08), room.z + _ceiling_high(id) + 0.06, 0.06, planks if id == "booth" else look.felt, planks)
				else:
					_floor(id, outline, room.z, 0.2, _floor_look(id), stone)
			"upper":
				if room.has("within"):
					_floor(id + "Roof", outline, room.z + 2.375 + 0.05, 0.05, planks, planks)
				else:
					var thick := 0.125 if id == "loft" else PLATE
					_floor(id, outline, room.z, thick, _floor_look(id), boards if id != "loft" else planks, id not in ["gallery", "roofn", "roofe", "loft"])
	# above the rooms that have no other over them
	for one: Array in [["hall", 5.6, PLATE, false], ["linen", 5.6, PLATE, false], ["blue", 5.6, PLATE, true], ["broken", 5.6, PLATE, false], ["radio", 5.6, PLATE, true],
			["dorm", 5.6, PLATE, false], ["sewing", 5.6, PLATE, false], ["garage", 3.55, PLATE, false], ["boiler", 3.8, PLATE, false], ["work", 2.8, PLATE, false],
			["green", 3.3, PLATE, false], ["barn", 5.3, PLATE, false], ["wood", 2.5, 0.125, false], ["attic", 7.9, PLATE, false]]:
		var under: String = one[0]
		_floor(under + "Roof", _corners(rooms[under]), one[1], one[2], planks if under in ["dorm", "sewing"] else look.felt, planks if under in ["barn", "wood", "attic"] else boards, one[3])
	_outer_edges()
	for s: Dictionary in plan.stairs:
		if s.get("climb", false):
			continue
		if s.get("ramp", false):
			_slope(s)
		else:
			_flight(s)
	_lay_landings()
	_steps_at_ways()
	_shafts()
	root.set_meta("stairs", _stairs_to_walk())
	_feel_floors()
	_border()
	group = null


func _floor_look(id: String) -> Material:
	return {front = tiles, tea = look.parquet, kitchen = look.lino, ruin = stone, walls = planks, hall = look.parquet, back = look.lino, wash = look.small_tiles,
			green = stone, court = look.asphalt, boiler = stone, garage = stone, work = stone, office = look.parquet, east = look.lino, guard = look.red_boards,
			cold = look.small_tiles, barn = stone, wood = stone, gallery = look.red_boards, linen = look.red_boards, blue = look.parquet, dorm = look.red_boards,
			sewing = look.red_boards, broken = stone, radio = look.lino, loft = planks, roofn = look.felt, roofe = look.felt}[id]


## How high the walls of a room are, from its own floor.
func _ceiling_high(id: String) -> float:
	for w in walls:
		if w.left == id:
			return w.high
	return rooms[id].high


## The height of a cellar's ceiling.
func _ceiling(id: String) -> float:
	return rooms[id].z + floorf(rooms[id].high / 0.125 + 0.001) * 0.125


func _grown(outline: PackedVector2Array, by: float) -> PackedVector2Array:
	return Geometry2D.offset_polygon(outline, by, Geometry2D.JOIN_MITER)[0]


# --- outlines ---

func _square(middle: Vector2, size: Vector2, turn := 0.0) -> PackedVector2Array:
	var all := PackedVector2Array()
	for corner: Vector2 in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)]:
		all.append(middle + (corner * size).rotated(turn))
	return all


func _find_wells() -> void:
	for s: Dictionary in plan.stairs:
		var f := _flight_of(s)
		if s.get("ramp", false) or s.top[0] == "roofe" or s.top[0] == "roofn":
			continue
		var outline := _square(_point(s.at), Vector2(f.long, f.wide), f.way.angle())
		if s.get("climb", false): # one has to stand up on the last pieces
			outline = _square(_point(s.at) + Vector2(0, 0.3), _point(s.size) + Vector2(0.15, 0.1))
		_wells.append({outline = outline, low = f.z0 + 0.1, high = f.z1 + 0.05})
		if f.z0 < -1.0: # low ceilings end a little earlier, so that nobody knocks their head
			_wells.append({outline = _square(f.low - f.way * 0.2, Vector2(0.5, f.wide), f.way.angle()), low = f.z0 + 0.1, high = -0.21})
	for drop: Dictionary in plan.drops:
		if drop.has("wide"):
			var z: float = rooms[drop.from].z
			_wells.append({outline = _square(_point(drop.at), Vector2.ONE * drop.wide), low = z - 0.4, high = z + 0.05})
			if z <= 0: # down through the cellar's ceiling too
				_wells[-1].low = -1.0


## What is left of an outline without dents on one side of a line. way: along the line; the left side stays.
func _cut(outline: PackedVector2Array, on: Vector2, way: Vector2) -> PackedVector2Array:
	var left := PackedVector2Array()
	for i in outline.size():
		var p := outline[i]
		var q := outline[(i + 1) % outline.size()]
		var a := way.cross(p - on)
		var b := way.cross(q - on)
		if a >= -1e-5:
			left.append(p)
		if a > 1e-5 and b < -1e-5 or a < -1e-5 and b > 1e-5:
			left.append(p.lerp(q, a / (a - b)))
	return left


func _size_of(outline: PackedVector2Array) -> float:
	var sum := 0.0
	for i in outline.size():
		sum += outline[i].cross(outline[(i + 1) % outline.size()])
	return absf(sum) / 2


func _to_left(outline: PackedVector2Array) -> PackedVector2Array:
	var sum := 0.0
	for i in outline.size():
		sum += outline[i].cross(outline[(i + 1) % outline.size()])
	if sum < 0:
		outline.reverse()
	return outline


## Cuts holes without dents out of pieces without dents. What comes out has none either.
func _without(pieces: Array[PackedVector2Array], hole: PackedVector2Array) -> Array[PackedVector2Array]:
	hole = _to_left(hole)
	var left: Array[PackedVector2Array] = []
	for piece in pieces:
		var rest := piece
		for i in hole.size():
			if rest.size() < 3:
				break
			var on := hole[i]
			var way := (hole[(i + 1) % hole.size()] - on).normalized()
			var off := _cut(rest, on, -way)
			if off.size() >= 3 and _size_of(off) > 0.0004:
				left.append(off)
			rest = _cut(rest, on, way)
	return left


# --- floors ---

## face: how it looks from above, below: from underneath; null when nobody sees it. breaks: whether a slab lies in its middle.
func _floor(name: String, outline: PackedVector2Array, top: float, thick: float, face: Material, below: Material, breaks := false) -> void:
	outline = _between_walls(_to_left(outline), top, thick)
	var pieces: Array[PackedVector2Array] = []
	for piece in Geometry2D.decompose_polygon_in_convex(outline):
		pieces.append(_to_left(piece))
	var holes: Array[PackedVector2Array] = []
	for well in _wells:
		if well.high > top - thick and well.low < top and Geometry2D.intersect_polygons(outline, well.outline):
			holes.append(well.outline)
			pieces = _without(pieces, well.outline)
	if breaks:
		var slab := _room_for_slab(outline, holes)
		if slab:
			pieces = _without(pieces, _square(slab.middle, slab.size, slab.turn))
			_slab_in(name, slab, top, thick, face, below)
	_plate(name.to_pascal_case() + "Floor", pieces, top, thick, face, below)


## Where a wall goes on above a floor, the floor ends at the wall's face instead of in its middle.
func _between_walls(outline: PackedVector2Array, top: float, thick: float) -> PackedVector2Array:
	var count := outline.size()
	var on: Array[Vector2] = []
	var way: Array[Vector2] = []
	var moved := false
	for i in count:
		var p := outline[i]
		way.append((outline[(i + 1) % count] - p).normalized())
		var long := p.distance_to(outline[(i + 1) % count])
		var back := 0.0
		var covered := 0.0
		for w in walls:
			if w.low > top - thick + 0.01 or w.low + w.high < top - 0.01 or absf(way[i].cross(w.way)) > 0.02 or absf(way[i].cross(w.a - p)) > 0.03:
				continue
			var from := (w.a - p).dot(way[i])
			var to := (w.b - p).dot(way[i])
			var shared := minf(maxf(from, to), long) - maxf(minf(from, to), 0.0)
			if shared > 0.05:
				back = maxf(back, w.thick / 2)
				covered += shared
		if back > 0 and covered < long - 0.1:
			print("a floor at %.2f m keeps %.2f m from its edge at %s though only %.1f of %.1f m have a wall" % [top, back, p, covered, long])
		moved = moved or back > 0
		on.append(p + Vector2(-way[i].y, way[i].x) * back)
	if not moved:
		return outline
	var new := PackedVector2Array()
	for i in count:
		var j := (i + count - 1) % count
		var hit: Variant = Geometry2D.line_intersects_line(on[j], way[j], on[i], way[i])
		new.append(hit if hit and hit.distance_to(outline[i]) < 0.6 else on[i])
	return new


func _plate(name: String, pieces: Array[PackedVector2Array], top: float, thick: float, face: Material, below: Material) -> void:
	var body := StaticBody3D.new()
	_put(name, body)
	var level := [snappedf(top, 0.001), snappedf(thick, 0.001)]
	if not _floors.has(level):
		_floors[level] = []
	var above := Shape.new()
	var under := Shape.new()
	for piece in pieces:
		_floors[level].append(piece)
		var hull := PackedVector3Array()
		for i in piece.size():
			var p := piece[i]
			var q := piece[(i + 1) % piece.size()]
			hull.append(_in_world(p, top))
			hull.append(_in_world(p, top - thick))
			if not _is_shared(pieces, piece, (p + q) / 2, q - p):
				under.quad(_in_world(p, top - thick), _in_world(p, top), _in_world(q, top), _in_world(q, top - thick))
			if i > 0 and i < piece.size() - 1:
				_triangle(above, _in_world(piece[0], top), _in_world(q, top), _in_world(p, top))
				_triangle(under, _in_world(piece[0], top - thick), _in_world(p, top - thick), _in_world(q, top - thick))
		_add_hull(body, hull)
	for one: Array in [["Top", above, face], ["Below", under, below]]:
		if one[2]:
			var mesh := _mesh_node(one[1].mesh(), one[2])
			mesh.name = one[0]
			body.add_child(mesh)


## Whether the side of a piece touches another piece, so nobody sees it.
func _is_shared(pieces: Array[PackedVector2Array], mine: PackedVector2Array, middle: Vector2, way: Vector2) -> bool:
	var beyond := middle + Vector2(way.y, -way.x).normalized() * 0.004
	return pieces.any(func(piece: PackedVector2Array) -> bool: return piece != mine and Geometry2D.is_point_in_polygon(beyond, piece))


## The largest slab, up to 3 m long, that keeps away from the walls and the holes: {middle, size, turn}.
func _room_for_slab(outline: PackedVector2Array, holes: Array[PackedVector2Array]) -> Dictionary:
	var inner := Geometry2D.offset_polygon(outline, -RIM)
	if inner.is_empty():
		return {}
	var turn := (outline[1] - outline[0]).angle()
	var best := {}
	var most := 1.4
	var middle := _middle(outline)
	for x in range(-6, 7):
		for y in range(-6, 7):
			for wide: float in [1.0, 1.5, 2.0, 2.5, 3.0]:
				for deep: float in [1.0, 1.5, 2.0, 2.5, 3.0]:
					if wide * deep <= most:
						continue
					var at := middle + Vector2(x, y) * 0.35
					var slab := _square(at, Vector2(wide, deep), turn)
					var fits := Array(slab).all(func(p: Vector2) -> bool: return Geometry2D.is_point_in_polygon(p, inner[0]))
					if fits and not holes.any(func(hole: PackedVector2Array) -> bool: return not Geometry2D.intersect_polygons(Geometry2D.offset_polygon(slab, 0.2)[0], hole).is_empty()):
						most = wide * deep
						best = {middle = at, size = Vector2(wide, deep), turn = turn}
	return best


func _slab_in(name: String, slab: Dictionary, top: float, thick: float, face: Material, below: Material) -> void:
	var skin := Surfaces.over(Surfaces.two(face, below) if face != below else face, stone, Kit.CONCRETE)
	var p := Kit.panel(Kit.CONCRETE, Vector3.ZERO, Vector3.UP, slab.size.x, slab.size.y, thick, skin, stone)
	var turned := Basis(Vector3.UP, slab.turn)
	p.transform = Transform3D(turned * Kit.facing(Vector3.UP), _in_world(slab.middle, top) + turned * Vector3(-slab.size.x / 2, 0, slab.size.y / 2))
	p.light_behind = SUNSET if top > 5 else FROM_ROOMS
	_put(name.to_pascal_case() + "Slab", p)
	slabs += 1


## The cut edges of the floors, which show between the storeys outside, get a strip of plaster.
func _outer_edges() -> void:
	var strip := Shape.new()
	for w in walls:
		if w.is_fixed or w.is_rail or not (_is_outside(w.left) or _is_outside(w.right)):
			continue
		var top := w.low + w.high
		var high := PLATE if absf(top + PLATE - 2.8) < 0.01 or absf(top + PLATE - 5.6) < 0.01 or top > 3 else 0.125
		var out := w.thick / 2 + 0.015
		var side := -1.0 if _is_outside(w.right) else 1.0
		var from := w.at(0, side * w.thick / 2 - side * w.thick / 2)
		var turned := Transform3D(Basis(Vector3.UP, w.way.angle()), _in_world(from, top))
		var near := minf(0, -side * out)
		strip.box(Vector3(-0.02, -0.02, near), Vector3(w.long + 0.02, high + 0.01, near + out), turned)
	_put_shape("Edges", strip.mesh(), look.out, Transform3D.IDENTITY)


# --- what bullets feel ---

## Lays each height out in a grid and joins the cells to boxes as long and wide as possible.
func _feel_floors() -> void:
	var boxes := PackedVector3Array()
	for level: Array in _floors:
		var rows := {}
		for piece: PackedVector2Array in _floors[level]:
			var low := piece[0]
			var high := piece[0]
			for p in piece:
				low = low.min(p)
				high = high.max(p)
			for y in range(floori(low.y / RUNG), ceili(high.y / RUNG)):
				# where the middle line of this row crosses the piece
				var line := (y + 0.5) * RUNG
				var from := INF
				var to := -INF
				for i in piece.size():
					var p := piece[i]
					var q := piece[(i + 1) % piece.size()]
					if (p.y - line) * (q.y - line) < 0:
						var x := lerpf(p.x, q.x, (line - p.y) / (q.y - p.y))
						from = minf(from, x)
						to = maxf(to, x)
				if from < to:
					if not rows.has(y):
						rows[y] = []
					rows[y].append(Vector2i(roundi(from / RUNG), roundi(to / RUNG)))
		var open := {} # by run: the row it began in
		var numbers := rows.keys()
		numbers.sort()
		for y: int in range(numbers[0], numbers[-1] + 2):
			var runs := {}
			var row: Array = rows.get(y, [])
			row.sort_custom(func(p: Vector2i, q: Vector2i) -> bool: return p.x < q.x)
			var last := Vector2i(1, 0)
			for run: Vector2i in row:
				if last.x > last.y:
					last = run
				elif run.x <= last.y:
					last.y = maxi(last.y, run.y)
				else:
					runs[last] = true
					last = run
			if last.x < last.y:
				runs[last] = true
			for run: Vector2i in open.keys():
				if not runs.has(run):
					boxes.append(Vector3(run.x * RUNG, level[0] - level[1], -y * RUNG))
					boxes.append(Vector3(run.y * RUNG, level[0], -open[run] * RUNG))
					open.erase(run)
			for run: Vector2i in runs:
				if not open.has(run):
					open[run] = y
	root.floor_boxes = boxes


# --- stairs ---

## A straight stair with steps up to 15 cm high, and a smooth slope over them that the feet glide on.
func _flight(s: Dictionary) -> void:
	var f := _flight_of(s)
	var rise: float = f.z1 - f.z0
	var count := ceili(rise / RISER - 0.001)
	var high := rise / count
	var deep: float = f.long / (count - 1)
	var half: float = f.wide / 2 - 0.01
	var steel: bool = s.name.begins_with("Steel")
	var name: String = s.name.to_pascal_case()
	var holder := Node3D.new()
	holder.transform = Transform3D(Basis(Vector3.UP, f.way.angle()), _in_world(f.low, f.z0))
	_put(name, holder)
	var body := StaticBody3D.new()
	body.name = "Steps"
	body.add_to_group("turned", true)
	holder.add_child(body)
	var skin: Material = iron if steel else planks if s.top[0] in ["gallery", "loft", "attic"] else stone
	var shape := Shape.new()
	for i in count - 1:
		var top := high * (i + 1)
		var low := top - 0.04 if steel else maxf(0.0, top - high - 0.16)
		var box := [Vector3(deep * i, low, -half), Vector3(deep * (i + 1), top, half)]
		shape.box(box[0], box[1])
		_add_box_shape(body, box[0], box[1])
	if steel: # two beams carry it
		var tilted := Transform3D(Basis(Vector3.BACK, atan2(rise, f.long)), Vector3(0, 0, 0))
		for side: float in [-half, half - 0.05]:
			shape.box(Vector3(0, -0.1, side), Vector3(Vector2(f.long, rise).length(), 0.04, side + 0.05), tilted)
	var mesh := _mesh_node(shape.mesh(), skin)
	mesh.name = "Mesh"
	body.add_child(mesh)
	var slide := StaticBody3D.new()
	slide.name = "Slope"
	holder.add_child(slide)
	var wedge := PackedVector3Array()
	for z: float in [-half, half]:
		for point: Vector2 in [Vector2(-deep, 0.004), Vector2(f.long, rise + 0.004), Vector2(f.long, rise - 0.15), Vector2(0, 0)]:
			wedge.append(Vector3(point.x, point.y, z))
	_add_hull(slide, wedge)


## For the test: how one walks each stair, from the plan.
func _stairs_to_walk() -> Array:
	var all := []
	for s: Dictionary in plan.stairs:
		if s.get("climb", false):
			continue
		var f := _flight_of(s)
		var beyond: Vector2 = f.top + f.way * (1.3 if s.name.begins_with("Steel") else 0.35)
		all.append({name = s.name, low = _point(s.low[1]), way = [_in_world(_point(s.low[1]), f.z0), _in_world(f.low - f.way * 0.2, f.z0), _in_world((f.low + f.top) / 2, (f.z0 + f.z1) / 2), _in_world(beyond, f.z1),
				] + ([] if s.name.begins_with("Steel") else [_in_world(_point(s.top[1]), f.z1)])})
	return all


## From the last steps over to where the railing is open.
func _lay_landings() -> void:
	for one in _landings:
		_prism("Landing", one.outline, one.z - 0.12, one.z, "ground", planks)


## Rubble that somebody could walk up, with single bricks on it.
func _slope(s: Dictionary) -> void:
	var f := _flight_of(s)
	var body := StaticBody3D.new()
	body.name = "Slope"
	body.transform = Transform3D(Basis(Vector3.UP, f.way.angle()), _in_world(f.low, f.z0))
	_put(s.name.to_pascal_case(), body)
	var half: float = f.wide / 2
	var top := Vector3(f.long + 0.15, f.z1 - f.z0, 0)
	var shape := Shape.new()
	var edge := Vector3(f.long - 0.06, top.y * (f.long - 0.06) / top.x, 0) # outside the wall
	var points := PackedVector3Array()
	var lip := PackedVector3Array() # lies on the wall below the hole
	for side: float in [-1, 1]:
		points.append_array([Vector3(0, 0, half * side * 1.15), edge + Vector3(0, 0, half * side), Vector3(f.long - 0.1, 0, half * side * 1.2)])
		lip.append_array([edge + Vector3(0, 0, half * side), top + Vector3(0, 0, half * side), top + Vector3(0, -0.08, half * side), edge + Vector3(0, -0.06, half * side)])
	_add_hull(body, points)
	_add_hull(body, lip)
	shape.quad(points[3], points[0], points[1], points[4])
	shape.quad(points[3], points[4], points[5], points[5])
	shape.quad(points[2], points[1], points[0], points[0])
	shape.quad(lip[4], lip[0], lip[1], lip[5])
	var dice := RandomNumberGenerator.new()
	dice.seed = 5
	for i in 46:
		var along := dice.randf_range(0.03, 0.97)
		var size := Vector3(0.12, 0.05, 0.06) * dice.randf_range(0.8, 1.6)
		var turned := Basis.from_euler(Vector3(dice.randf_range(-0.3, 0.3), dice.randf() * TAU, atan2(top.y, top.x) + dice.randf_range(-0.2, 0.2)))
		shape.box(-size, size, Transform3D(turned, Vector3(top.x * along, top.y * along - 0.02, dice.randf_range(-half, half) * 0.95)))
	var mesh := _mesh_node(shape.mesh(), clay)
	mesh.name = "Mesh"
	body.add_child(mesh)
	# bullets feel it as flat blocks under its slope
	var feels := []
	var parts := 14
	for i in parts:
		var from := top.x * i / parts
		var high := top.y * (i + 0.5) / parts
		feels.append([body.transform * Transform3D(Basis(), Vector3(from + top.x / parts / 2, high / 2, 0)), Vector3(top.x / parts, high, f.wide)])
	body.add_to_group("turned", true)
	body.set_meta("feels", feels[0])
	body.set_meta("feels_too", feels.slice(1))


## The boiler house lies 75 cm lower than everything around it and the hayloft 30 cm lower than the dormitory: steps behind
## each way that leads down.
func _steps_at_ways() -> void:
	for n: int in open_at:
		var o: Dictionary = open_at[n]
		if o.kind in ["loophole", "window"]:
			continue
		for i in 2:
			var z: float = rooms[o.rooms[i]].z if rooms.has(o.rooms[i]) else 0.0
			if o.at.y - z > Player.STEP:
				_steps(o.at, o.way if i == 0 else -o.way, o.wide, o.at.y - z)


func _steps(at: Vector3, into: Vector3, wide: float, rise: float) -> void:
	var way := Vector2(into.x, -into.z)
	var foot := Vector2(at.x, -at.z) + way * 0.125
	var z := at.y - rise
	var count := ceili(rise / RISER - 0.001)
	var high := rise / count
	for i in range(1, count):
		_prism("Step", _square(foot + way * STEP_WIDE * (i - 0.5), Vector2(STEP_WIDE, wide), way.angle()), z, z + high * (count - i), "ground", stone)
	var slide := StaticBody3D.new() # feet glide on it
	slide.transform = Transform3D(Basis(Vector3.UP, way.angle()), _in_world(foot, z))
	_put("StepSlope", slide)
	var wedge := PackedVector3Array()
	for side: float in [-wide / 2, wide / 2]:
		for point: Vector2 in [Vector2(0, rise + 0.004), Vector2(STEP_WIDE * count, 0.004), Vector2(0, rise - high)]:
			wedge.append(Vector3(point.x, point.y, side))
	_add_hull(slide, wedge)


## Walls of earth beside the stairs that lead down from the open.
func _shafts() -> void:
	for s: Dictionary in plan.stairs:
		if s.top[0] != "yard" or s.low[0] == "yard":
			continue
		var f := _flight_of(s)
		var foot: Vector2 = f.low - f.way * 0.5
		for w in walls: # as far as the house
			var hit: Variant = Geometry2D.segment_intersects_segment(f.low, foot, w.a, w.b) if w.is_fixed else null
			if hit:
				foot = hit
		var long: float = foot.distance_to(f.top)
		for side: float in [-1, 1]:
			_prism("Shaft", _square((foot + f.top) / 2 + f.way.orthogonal() * side * (f.wide / 2 + 0.1), Vector2(long, 0.2), f.way.angle()), f.z0, -0.01, "cellar", stone)
		_prism("Shaft", _square(f.top + f.way * 0.1, Vector2(0.2, f.wide), f.way.angle()), f.z0, -0.01, "cellar", stone)
		var bottom: Array[PackedVector2Array] = [_square((foot + f.top) / 2, Vector2(long, f.wide), f.way.angle())]
		_plate("ShaftFloor", bottom, f.z0, 0.3, stone, null)


# --- outside ---

func _yard_area() -> Rect2:
	var a: Array = plan.yard.area
	return Rect2(a[0], a[1], a[2] - a[0], a[3] - a[1])


func _ground() -> void:
	var area := _yard_area()
	var all: Array[PackedVector2Array] = [PackedVector2Array([area.position, Vector2(area.end.x, area.position.y), area.end, Vector2(area.position.x, area.end.y)])]
	all = _without(all, Geometry2D.offset_polygon(_corners(rooms.boiler), 0.13, Geometry2D.JOIN_MITER)[0])
	for well in _wells:
		if well.low <= -1.0 and well.high > 0:
			all = _without(all, well.outline)
	for s: Dictionary in plan.stairs: # the way from the outer steps to the cellar's wall
		if s.top[0] == "yard" and s.low[0] != "yard":
			var f := _flight_of(s)
			all = _without(all, _square(f.low - f.way * 0.15, Vector2(0.35, f.wide), f.way.angle()))
	_plate("Ground", all, -0.01, 0.19, look.lawn, null)


## A fence around the yard, something that stops everybody behind it, and grass as far as one sees.
func _border() -> void:
	var area := _yard_area()
	var low := area.position
	var high := area.end
	var ring := _put_boxes("Fence", [[Vector3(low.x - 0.15, 0, -high.y), Vector3(low.x, FENCE, -low.y)], [Vector3(high.x, 0, -high.y), Vector3(high.x + 0.15, FENCE, -low.y)],
			[Vector3(low.x - 0.15, 0, -low.y), Vector3(high.x + 0.15, FENCE, -low.y + 0.15)], [Vector3(low.x - 0.15, 0, -high.y - 0.15), Vector3(high.x + 0.15, FENCE, -high.y)]], look.fence)
	var body := StaticBody3D.new()
	body.name = "Border"
	ring.add_child(body)
	for box: Array in [[Vector3(low.x - 1, 0, -high.y), Vector3(low.x, SKY_HIGH, -low.y)], [Vector3(high.x, 0, -high.y), Vector3(high.x + 1, SKY_HIGH, -low.y)],
			[Vector3(low.x - 1, 0, -low.y), Vector3(high.x + 1, SKY_HIGH, -low.y + 1)], [Vector3(low.x - 1, 0, -high.y - 1), Vector3(high.x + 1, SKY_HIGH, -high.y)]]:
		_add_box_shape(body, box[0], box[1])
	var far := Shape.new()
	for box: Array in [[-200, low.y, low.x, high.y], [high.x, low.y, 200, high.y], [-200, -200, 200, low.y], [-200, high.y, 200, 200]]:
		far.quad(Vector3(box[0], 0, -box[1]), Vector3(box[0], 0, -box[3]), Vector3(box[2], 0, -box[3]), Vector3(box[2], 0, -box[1]))
	var plane := _mesh_node(far.mesh(false), look.lawn.duplicate(), Transform3D(Basis(), Vector3(0, -0.02, 0)))
	plane.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	plane.set_instance_shader_parameter("around", Vector3(1.0, 1.05, 1.1)) # it is too large to bake
	_put("FarGround", plane)

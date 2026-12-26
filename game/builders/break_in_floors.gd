extends "res://builders/break_in_shell.gd"
## The floors, ceilings, roofs, stairs and the ground of the break-in house.
## A floor has the outline of its room and never breaks at its rim, where it lies on the walls. In the middle of the rooms
## upstairs a slab lies in it that charges break. For bullets all floors of one height are laid out in boxes, see _feel_floors().

const RISER := 0.15 ## the highest step the game climbs
const RUNG := 0.125 ## how finely the edges of floors stop bullets
const RIM := 0.45 ## of an upper floor, which holds when the middle breaks
const FENCE := 2.5
const SKY_HIGH := 14.0 ## how high the world's border reaches
const EAVES := 0.45 ## how far the roof reaches over the walls
const EARTH := 0.6 ## how thick the earth around the cellar is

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
			"ground":
				_floor(id, outline, room.z, 0.2, _floor_look(id), boards)
			"upper":
				_floor(id, outline, room.z, PLATE, _floor_look(id), boards, id not in ["landing", "balcony"])
				if not room.has("outside"):
					_floor(id + "Roof", outline, room.z + room.high, PLATE, look.felt, boards)
	for id: String in ["pantry", "laundry", "garage"]: # no other room lies over them
		_floor(id + "Roof", _corners(rooms[id]), rooms[id].high, PLATE, look.felt, boards)
	_floor("BayRoof", _bay(), rooms.living.high, PLATE, look.felt, boards)
	_outer_edges()
	for s: Dictionary in plan.stairs:
		_flight(s)
	_lay_landings()
	_shafts()
	_earth()
	_roof()
	root.set_meta("stairs", _stairs_to_walk())
	_feel_floors()
	_border()
	group = null


func _floor_look(id: String) -> Material:
	return {hall = tiles, living = look.parquet, study = look.parquet, bath = look.small_tiles, dining = look.parquet, kitchen = look.lino, pantry = stone, stairs = look.red_boards, laundry = look.small_tiles,
			garage = stone, veranda = look.red_boards, parents = look.red_boards, grandma = look.red_boards, guest = look.parquet, children = look.red_boards, bath2 = look.small_tiles, sitting = look.parquet,
			landing = look.red_boards, balcony = look.felt}[id]


## The corners of the living room's bay, which has a roof of its own.
func _bay() -> PackedVector2Array:
	return _corners(rooms.living).slice(1, 5)


## How high the walls of a room are, from its own floor.
func _ceiling_high(id: String) -> float:
	for w in walls:
		if w.left == id and not w.is_rail:
			return w.high
	return rooms[id].high - PLATE


## The height of a cellar's ceiling.
func _ceiling(id: String) -> float:
	return rooms[id].z + rooms[id].high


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
		if s.top[0] == "balcony":
			continue
		var outline := _square(_point(s.at), Vector2(f.long, f.wide), f.way.angle())
		_wells.append({outline = outline, low = f.z0 + 0.1, high = f.z1 + 0.05})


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
		var high := PLATE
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
	var skin: Material = iron if steel else stone if f.z0 < 0 else planks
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
		var f := _flight_of(s)
		var beyond: Vector2 = f.top + f.way * (1.3 if s.name.begins_with("Steel") else 0.35)
		all.append({name = s.name, low = _point(s.low[1]), way = [_in_world(_point(s.low[1]), f.z0), _in_world(f.low - f.way * 0.2, f.z0), _in_world((f.low + f.top) / 2, (f.z0 + f.z1) / 2), _in_world(beyond, f.z1),
				] + ([] if s.name.begins_with("Steel") else [_in_world(_point(s.top[1]), f.z1)])})
	return all


## From the last steps over to where the railing is open.
func _lay_landings() -> void:
	for one in _landings:
		_prism("Landing", one.outline, one.z - 0.12, one.z, "ground", planks)


## Where the way from the steps outside meets the cellar's wall.
func _foot_of_shaft(f: Dictionary) -> Vector2:
	for w in walls:
		var hit: Variant = Geometry2D.segment_intersects_segment(f.low, f.low - f.way * 3.0, w.a, w.b) if w.is_fixed and w.sheet == "cellar" else null
		if hit:
			return hit
	push_error("the steps outside lead nowhere")
	return f.low


## Walls of earth beside the stairs that lead down from the open. They reach into the cellar's wall and under the lawn.
func _shafts() -> void:
	for s: Dictionary in plan.stairs:
		if s.top[0] != "yard" or s.low[0] == "yard":
			continue
		var f := _flight_of(s)
		var foot := _foot_of_shaft(f)
		var long: float = foot.distance_to(f.top)
		for side: float in [-1, 1]:
			_prism("Shaft", _square((foot + f.top) / 2 + f.way * 0.1 + f.way.orthogonal() * side * (f.wide / 2 + 0.15), Vector2(long + 0.2, 0.3), f.way.angle()), f.z0 - 0.3, -0.01, "cellar", look.lawn)
		_prism("Shaft", _square(f.top + f.way * 0.15, Vector2(0.3, f.wide + 0.6), f.way.angle()), f.z0 - 0.3, -0.01, "cellar", look.lawn)
		var bottom: Array[PackedVector2Array] = [_square((foot + f.top) / 2 - f.way * 0.1, Vector2(long + 0.2, f.wide + 0.2), f.way.angle())] # a little under the cellar's floor, whose edge is askew
		_plate("ShaftFloor", bottom, f.z0 - 0.004, 0.3, stone, null)


## The earth around the cellar, from below its floor up to the lawn. Without it one saw the fence and the sky through every seam
## between the cellar's walls and the floor above: the lawn is a thin plate that nobody sees from below.
func _earth() -> void:
	for w in walls:
		if w.right != "earth":
			continue
		var outside := w.thick / 2 - 0.02 # it reaches a little into the wall
		var parts := [[-EARTH, w.long + EARTH]]
		for o: Dictionary in w.openings: # there the shaft goes on
			var wide: float = o.wide
			for s: Dictionary in plan.stairs:
				if s.top[0] == "yard" and s.low[0] == w.left:
					wide = _flight_of(s).wide + 0.3
			var at: float = w.from + o.from + o.wide / 2
			parts = [[-EARTH, at - wide / 2], [at + wide / 2, w.long + EARTH]]
		for part: Array in parts:
			_prism("Earth", PackedVector2Array([w.at(part[0], -outside - EARTH), w.at(part[1], -outside - EARTH), w.at(part[1], -outside), w.at(part[0], -outside)]), w.low - 0.3, -0.02, "cellar", stone)


## A slanted roof with a flat top over the upper floor. Nobody gets there; its bottom closes it.
func _roof() -> void:
	var outline := PackedVector2Array()
	for id: String in rooms:
		if rooms[id].sheet == "upper" and not rooms[id].has("outside"):
			if outline.is_empty():
				outline = _corners(rooms[id])
				continue
			var next := Geometry2D.merge_polygons(outline, _corners(rooms[id]))
			next.sort_custom(func(p: PackedVector2Array, q: PackedVector2Array) -> bool: return _size_of(p) > _size_of(q))
			outline = next[0]
	outline = _to_left(outline)
	for i in range(outline.size() - 1, -1, -1): # only where it really bends
		var p := outline[i]
		var q := outline[(i + 1) % outline.size()]
		var before := outline[i - 1]
		if absf((p - before).normalized().cross((q - p).normalized())) < 0.03:
			outline.remove_at(i)
	var low: float = rooms.landing.z + rooms.landing.high + 0.02
	var high := low + 1.7
	var eaves := _moved(outline, EAVES)
	var top := _moved(outline, -2.2)
	var tin := Surfaces.make("metal", Vector2(1, 1), 0.6, 0.4, 1.0, Color(0.62, 0.36, 0.30), "roof_tin")
	var slope := Shape.new()
	var under := Shape.new()
	var body := StaticBody3D.new()
	body.add_to_group("turned", true)
	_put("Roof", body)
	for i in outline.size():
		var j := (i + 1) % outline.size()
		slope.quad(_in_world(eaves[i], low), _in_world(top[i], high), _in_world(top[j], high), _in_world(eaves[j], low))
		slope.quad(_in_world(eaves[i], low - 0.12), _in_world(eaves[i], low), _in_world(eaves[j], low), _in_world(eaves[j], low - 0.12))
		under.quad(_in_world(outline[i], low - 0.12), _in_world(eaves[i], low - 0.12), _in_world(eaves[j], low - 0.12), _in_world(outline[j], low - 0.12))
		var hull := PackedVector3Array()
		for p: Vector2 in [eaves[i], eaves[j]]:
			hull.append(_in_world(p, low - 0.12))
			hull.append(_in_world(p, low))
		for p: Vector2 in [top[i], top[j]]:
			hull.append(_in_world(p, low))
			hull.append(_in_world(p, high))
		_add_hull(body, hull)
	var lid := Shape.new()
	for piece in Geometry2D.decompose_polygon_in_convex(top):
		_to_left(piece)
		for i in range(1, piece.size() - 1):
			_triangle(lid, _in_world(piece[0], high), _in_world(piece[i + 1], high), _in_world(piece[i], high))
	for one: Array in [["Slopes", slope, tin], ["Eaves", under, planks], ["Lid", lid, look.felt]]:
		var mesh := _mesh_node(one[1].mesh(), one[2])
		mesh.name = one[0]
		body.add_child(mesh)
	body.set_meta("feels", [Transform3D(Basis(), _in_world(_middle(outline), low + 0.8)), Vector3(12, 1.4, 6)])


## An outline whose sides all move out by the same way; every corner stays a corner.
func _moved(outline: PackedVector2Array, by: float) -> PackedVector2Array:
	var new := PackedVector2Array()
	var count := outline.size()
	for i in count:
		var into := (outline[i] - outline[i - 1]).normalized()
		var on := (outline[(i + 1) % count] - outline[i]).normalized()
		var a := Vector2(into.y, -into.x) * by
		var b := Vector2(on.y, -on.x) * by
		new.append(outline[i] + (a + b) / (1.0 + into.dot(on)))
	return new


# --- outside ---

func _yard_area() -> Rect2:
	var a: Array = plan.yard.area
	return Rect2(a[0], a[1], a[2] - a[0], a[3] - a[1])


func _ground() -> void:
	var area := _yard_area()
	var all: Array[PackedVector2Array] = [PackedVector2Array([area.position, Vector2(area.end.x, area.position.y), area.end, Vector2(area.position.x, area.end.y)])]
	for well in _wells:
		if well.low <= -1.0 and well.high > 0:
			all = _without(all, well.outline)
	for s: Dictionary in plan.stairs: # the way from the outer steps to the cellar's wall
		if s.top[0] == "yard" and s.low[0] != "yard":
			var f := _flight_of(s)
			var foot := _foot_of_shaft(f)
			all = _without(all, _square((f.low + foot) / 2, Vector2(f.low.distance_to(foot), f.wide), f.way.angle()))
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
	for box: Array in [[Vector3(low.x - 1, -0.5, -high.y), Vector3(low.x, SKY_HIGH, -low.y)], [Vector3(high.x, -0.5, -high.y), Vector3(high.x + 1, SKY_HIGH, -low.y)],
			[Vector3(low.x - 1, -0.5, -low.y), Vector3(high.x + 1, SKY_HIGH, -low.y + 1)], [Vector3(low.x - 1, -0.5, -high.y - 1), Vector3(high.x + 1, SKY_HIGH, -high.y)]]:
		_add_box_shape(body, box[0], box[1])
	var far := Shape.new()
	for box: Array in [[-200, low.y, low.x, high.y], [high.x, low.y, 200, high.y], [-200, -200, 200, low.y], [-200, high.y, 200, 200]]:
		far.quad(Vector3(box[0], 0, -box[1]), Vector3(box[0], 0, -box[3]), Vector3(box[2], 0, -box[3]), Vector3(box[2], 0, -box[1]))
	var plane := _mesh_node(far.mesh(false), look.lawn.duplicate(), Transform3D(Basis(), Vector3(0, -0.02, 0)))
	plane.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	plane.set_instance_shader_parameter("around", Vector3(1.0, 1.05, 1.1)) # it is too large to bake
	_put("FarGround", plane)

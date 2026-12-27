extends "res://builders/building.gd"
## The walls of the break-in house, with everything that opens in them, read from docs/maps/break_in.json.
## The plan counts x to the east, y to the north and z up; here that is Vector3(x, z, -y). No two walls run the same way, so
## every wall gets as many whole pieces as fit between its corners, and a post (breakable at runtime) at each corner takes the rest.
## What differs from round to round is all there in the scene and marked; scripts/break_in_round.gd takes away what a round
## doesn't have.

const PLAN := "res://../docs/maps/break_in.json"
const THICK := {Kit.BRICK: 0.25, Kit.CONCRETE: 0.25, Kit.WOOD: 0.0625, Kit.DRYWALL: 0.125}
const KINDS := {"brick": Kit.BRICK, "concrete": Kit.CONCRETE, "wood": Kit.WOOD, "drywall": Kit.DRYWALL, "glass": Kit.WOOD}
const PLATE := 0.175 ## how thick a floor is between two storeys
const HIGH := 3.375 ## the walls of the ground floor
const SUNSET := Color(1.0, 0.94, 0.82) ## the light behind an outer wall
const FROM_ROOMS := Color(0.20, 0.20, 0.19) ## and behind an inner one
const POST_OUT := 0.01 ## posts stand this much out of the walls
const POST_IN := 0.012 ## how far it reaches into the ends of the walls, so that no sun gets through the seam


class Wall:
	var name := ""
	var sheet := ""
	var a: Vector2
	var b: Vector2
	var way: Vector2 ## from a to b
	var long := 0.0
	var low := 0.0
	var high := 0.0
	var left := "" ## the room there, seen along the way
	var right := ""
	var material := 0
	var thick := 0.0
	var is_rail := false
	var is_fixed := false ## doesn't break: there is earth behind it, or it is too short
	var from := 0.0 ## where its pieces start and end
	var to := 0.0
	var openings: Array = []

	func at(along: float, side := 0.0) -> Vector2:
		return a + way * along + Vector2(-way.y, way.x) * side


var plan := {}
var rooms := {} ## by id
var look := {} ## by room: its walls
var walls: Array[Wall] = []
var open_at := {} ## for the test: by number of the opening, where its middle is, at its foot, and the way through


func _read_plan() -> void:
	plan = JSON.parse_string(FileAccess.get_file_as_string(ProjectSettings.globalize_path(PLAN)))
	for room: Dictionary in plan.rooms:
		rooms[room.id] = room


func _point(p: Array) -> Vector2:
	return Vector2(p[0], p[1])


func _corners(room: Dictionary) -> PackedVector2Array:
	var all := PackedVector2Array()
	for p: Array in room.corners:
		all.append(_point(p))
	return all


func _in_world(p: Vector2, y := 0.0) -> Vector3:
	return Vector3(p.x, y, -p.y)


## The room a place on a storey lies in, or "" outside.
func _room_at(sheet: String, p: Vector2) -> String:
	for id: String in rooms:
		if rooms[id].sheet == sheet and Geometry2D.is_point_in_polygon(p, _corners(rooms[id])):
			return id
	return ""


# --- how it looks ---

func _choose_looks() -> void:
	# one picture reaches from the floor to the ceiling, so none begins anew above the doors
	var paper_like := func(file: String, tint := Color.WHITE, called := "") -> Material:
		return Surfaces.make(file, Vector2(4, HIGH), 0.85, 0.2, 1.0, tint, (called if called else file) + "_tall")
	var painted := func(file: String) -> Material:
		return Surfaces.make(file, Vector2(4, HIGH), 0.6, 0.35, 1.0, Color.WHITE, file + "_tall")
	var plain := Surfaces.make("wall", Vector2(8, HIGH), 0.6, 0.35, 1.0, Color.WHITE, "wall_tall")
	look = {
		out = Surfaces.make("facade", Vector2(6, HIGH + PLATE), 0.9, 0.15, 1.0, Color(0.74, 0.75, 0.77), "facade_tall"),
		hall = painted.call("stairs_wall"), living = paper_like.call("paper_medallions"), study = paper_like.call("paper_leaves"), bath = Surfaces.make("bath_wall", Vector2(4, HIGH), 0.4, 0.45, 1.0, Color.WHITE, "bath_wall_tall"),
		dining = paper_like.call("paper_stripes"), kitchen = painted.call("kitchen_mint"), pantry = plain, stairs = plain, laundry = painted.call("kitchen_wall"), garage = painted.call("shop_wall"),
		veranda = Surfaces.make("white_wood", Vector2(2, 1), 0.5, 0.4), parents = paper_like.call("paper_sprigs"), grandma = paper_like.call("paper_trellis"), guest = paper_like.call("paper_circles"),
		children = paper_like.call("paper_sprigs", Color(0.88, 0.96, 1.0), "paper_sprigs_cool"), bath2 = Surfaces.make("bath_wall_warm", Vector2(4, HIGH), 0.4, 0.45, 1.0, Color.WHITE, "bath_wall_warm_tall"),
		sitting = paper_like.call("wallpaper"), landing = plain, cellar = clay, store = clay, earth = stone,
	}
	look.merge({
		small_tiles = Surfaces.make("small_tiles", Vector2(2, 2), 0.3, 0.5, 0.6), lino = Surfaces.make("lino", Vector2(4, 4), 0.35, 0.45, 0.6),
		parquet = Surfaces.make("parquet", Vector2(4, 4), 0.4, 0.4, 0.7), red_boards = Surfaces.make("floor_boards", Vector2(4, 2), 0.45, 0.4),
		felt = Surfaces.make("felt", Vector2(4, 4), 0.95, 0.1), asphalt = Surfaces.make("asphalt", Vector2(4, 4), 0.95, 0.1),
		lawn = Surfaces.make("lawn", Vector2(4, 4), 1.0, 0.05), fence = Surfaces.make("fence", Vector2(4, 2.5), 0.9, 0.15),
	})
	frame_face = Surfaces.make("white_paint", Vector2(2, 2), 0.5, 0.4)
	lined = true


## A door's picture, as large as the leaf it is on.
func _leaf_look(what: String, size: Vector2) -> Material:
	var called := "%s_%dx%d" % [what, roundi(size.x * 100), roundi(size.y * 100)]
	match what:
		"garage": return Surfaces.make(what, size, 0.6, 0.35, 1.0, Color.WHITE, called)
		"door_gray": return Surfaces.make("door", size, 0.5, 0.4, 1.0, Color(0.72, 0.84, 0.82), called)
		_: return Surfaces.make(what, size, 0.5, 0.4, 1.0, Color.WHITE, called)


func _look_of(id: String) -> Material:
	return look.out if id in ["", "yard", "balcony"] else look[id]


func _is_outside(id: String) -> bool:
	return id in ["yard", "balcony", "earth"]


func _core(material: int) -> Material:
	return {Kit.BRICK: clay, Kit.CONCRETE: stone, Kit.WOOD: planks, Kit.DRYWALL: plaster}[material]


# --- from the plan to whole pieces ---

func _plan_walls() -> void:
	for one: Dictionary in plan.walls:
		var w := Wall.new()
		w.sheet = one.sheet
		w.a = _point(one.a)
		w.b = _point(one.b)
		w.long = w.a.distance_to(w.b)
		w.way = (w.b - w.a) / w.long
		w.low = one.low
		w.left = one.rooms[0]
		w.right = one.rooms[1]
		w.name = "%s%s" % [w.left.capitalize().replace(" ", ""), w.right.capitalize().replace(" ", "")]
		w.material = KINDS[one.material]
		w.thick = THICK[w.material]
		w.is_rail = one.get("rail", false)
		w.is_fixed = w.right == "earth"
		w.high = one.high if w.is_rail else _wall_top(w, one.low + one.high) - w.low
		for o: Dictionary in one.openings:
			w.openings.append(o.duplicate())
		walls.append(w)
	_cut_ways()
	_find_ends()


## Where a wall ends: a floor or a roof lies on it, in the cellar right on its top.
func _wall_top(w: Wall, top: float) -> float:
	return top if w.sheet == "cellar" else top - PLATE


## Gaps in railings, which the plan only tells by its stairs.
func _cut_ways() -> void:
	for s: Dictionary in plan.stairs:
		_open_to_stair(_flight_of(s))


## Where a stair passes a railing at its upper end, the railing is open, and a landing reaches from its last step to there.
var _landings: Array[Dictionary] = []

func _open_to_stair(f: Dictionary) -> void:
	for w in walls:
		if not w.is_rail or absf(w.low - f.z1) > 0.1 or Geometry2D.segment_intersects_segment(f.low, f.top + f.way * 1.5, w.a, w.b) == null:
			continue
		var hits: Array[Vector2] = []
		for side: float in [-1, 1]:
			var hit: Variant = Geometry2D.line_intersects_line(f.low + f.way.orthogonal() * side * f.wide / 2, f.way, w.a, w.way)
			hits.append(hit)
		var from := minf((hits[0] - w.a).dot(w.way), (hits[1] - w.a).dot(w.way)) - 0.06
		var to := maxf((hits[0] - w.a).dot(w.way), (hits[1] - w.a).dot(w.way)) + 0.06
		from = maxf(from, 0.05)
		to = minf(to, w.long - 0.05)
		w.openings.append({n = -1, kind = "gap", at = (from + to) / 2, wide = to - from, bottom = w.low, high = w.high})
		var corners: Array[Vector2] = [f.top - f.way.orthogonal() * f.wide / 2, f.top + f.way.orthogonal() * f.wide / 2]
		if (hits[0] - corners[0]).dot(f.way) > 0.02 or (hits[1] - corners[1]).dot(f.way) > 0.02:
			var ahead := func(i: int) -> Vector2: return hits[i] if (hits[i] - corners[i]).dot(f.way) > 0.02 else corners[i] + f.way * 0.02
			_landings.append({outline = PackedVector2Array([corners[0], corners[1], ahead.call(1), ahead.call(0)]), z = f.z1})
		return


## A straight stair: {low, top: the ends of its middle line, way: up, wide, long, z0, z1}.
func _flight_of(s: Dictionary) -> Dictionary:
	var size := _point(s.size)
	var along := Vector2.from_angle(deg_to_rad(s.get("turn", 0)))
	if size.y > size.x:
		along = along.orthogonal()
	if along.dot(_point(s.top[1]) - _point(s.low[1])) < 0:
		along = -along
	var half := along * maxf(size.x, size.y) / 2
	var z := func(id: String) -> float: return 0.0 if id == "yard" else rooms[id].z
	return {low = _point(s.at) - half, top = _point(s.at) + half, way = along, wide = minf(size.x, size.y), long = maxf(size.x, size.y),
			z0 = z.call(s.low[0]), z1 = z.call(s.top[0])}


## How far from each corner a wall's pieces begin, so that no two walls stand in each other, and the posts that fill the corners.
func _find_ends() -> void:
	var nodes := [] # [sheet, place, [wall, whether it starts here], ...]
	for w in walls:
		for starts: bool in [true, false]:
			var p := w.a if starts else w.b
			var found := false
			for node: Array in nodes:
				if node[0] == w.sheet and p.distance_to(node[1]) < 0.05:
					node.append([w, starts])
					found = true
					break
			if not found:
				nodes.append([w.sheet, p, [w, starts]])
	for node: Array in nodes:
		for i in range(2, node.size()):
			var w: Wall = node[i][0]
			var out := w.way if node[i][1] else -w.way
			var need := 0.0
			for j in range(2, node.size()):
				if j == i:
					continue
				var other: Wall = node[j][0]
				var there := other.way if node[j][1] else -other.way
				var turn := absf(out.cross(there))
				if turn > 0.26:
					need = maxf(need, (other.thick / 2 + w.thick / 2 * absf(out.dot(there))) / turn)
			if node[i][1]:
				w.from = need
			else:
				w.to = w.long - need
	for w in walls:
		var unit: float = 0.125 if w.material in [Kit.BRICK, Kit.CONCRETE] else 0.0625
		var room := w.to - w.from
		var whole := floorf(room / unit + 0.001) * unit
		if whole < 0.5 and w.openings.is_empty():
			w.is_fixed = true
		if not w.is_fixed:
			w.from += (room - whole) / 2
			w.to = w.from + whole
		_fit_openings(w, unit)
	group = _new_group("Posts")
	for node: Array in nodes:
		_post(node)


## Moves the openings onto whole pieces.
func _fit_openings(w: Wall, unit: float) -> void:
	var long := w.to - w.from
	w.openings.sort_custom(func(p: Dictionary, q: Dictionary) -> bool: return p.at < q.at)
	var done := 0.0
	for o: Dictionary in w.openings:
		var wide := minf(maxf(unit, snappedf(o.wide, unit)), floorf(long / unit + 0.001) * unit)
		if o.kind == "door" and wide < 1.0 and o.wide >= 1.0:
			push_error("%s: a door doesn't fit" % w.name)
		if o.kind == "gap": # rather wider than too narrow
			wide = minf(ceilf(o.wide / unit) * unit, floorf(long / unit + 0.001) * unit)
		var from := clampf(snappedf(o.at - w.from - wide / 2, unit), done, maxf(done, long - wide))
		if absf(from + wide / 2 + w.from - o.at) > 0.13 and o.kind != "gap":
			print("%s: the %s of the plan moved by %.2f m" % [w.name, o.kind, from + wide / 2 + w.from - o.at])
		if from + wide > long + 0.001:
			push_error("%s: the %s doesn't fit" % [w.name, o.kind])
		o.from = from
		o.wide = wide
		o.low = snappedf(o.bottom - w.low, unit)
		o.top = minf({"door": o.low + 2.125, "glass door": o.low + 2.125, "double glass door": o.low + 2.125, "double door": o.low + (2.125 if o.wide < 2.1 else 2.25), "passage": o.low + 2.5, "gap": w.high}
				.get(o.kind, o.low + maxf(unit, snappedf(o.high, unit))), w.high)
		done = from + wide


# --- posts ---

func _post(node: Array) -> void:
	var ends := node.slice(2)
	if ends.size() < 3:
		_post_between(node[1], ends, node[0])
		return
	var angle := func(end: Array) -> float: return (end[0].way if end[1] else -end[0].way).angle()
	ends.sort_custom(func(p: Array, q: Array) -> bool: return angle.call(p) < angle.call(q))
	for i in ends.size(): # one from each wall to the next around the corner
		var next: Array = ends[(i + 1) % ends.size()]
		if fposmod(angle.call(next) - angle.call(ends[i]), TAU) < PI + 0.05:
			_post_between(node[1], [ends[i], next], node[0])


func _post_between(at: Vector2, ends: Array, sheet: String) -> void:
	var points := PackedVector2Array()
	var low := INF
	var high := -INF
	var filled := false
	for one: Array in ends:
		var w: Wall = one[0]
		var end: float = (w.from if one[1] else w.long - w.to) + POST_IN
		var out := w.way if one[1] else -w.way
		filled = filled or end > POST_IN + 0.004
		low = minf(low, w.low)
		high = maxf(high, w.low + w.high)
		for side: float in [-1, 1]:
			points.append(at + out * end + out.orthogonal() * side * (w.thick / 2 + POST_OUT))
			if ends.size() == 1:
				points.append(at + out.orthogonal() * side * (w.thick / 2 + POST_OUT))
	if not filled:
		return
	var hull := Geometry2D.convex_hull(points)
	hull.remove_at(hull.size() - 1) # it ends where it began
	var fill: Array[PackedVector2Array] = []
	for one: Array in ends: # in sharp corners it would reach into the walls: there it is cut, and what is left beside the wall stands on its own
		var w: Wall = one[0]
		var out := w.way if one[1] else -w.way
		var end: Vector2 = at + out * ((w.from if one[1] else w.long - w.to) + POST_IN)
		var side := out.orthogonal() * 9.0
		var beyond := PackedVector2Array([end + side, end - side, end - side + out * 9.0, end + side + out * 9.0])
		var half := out.orthogonal() * (w.thick / 2 + POST_OUT)
		for piece in Geometry2D.intersect_polygons(hull, beyond):
			fill.append_array(Geometry2D.clip_polygons(piece, PackedVector2Array([end + half - out, end - half - out, end - half + out * 9.0, end + half + out * 9.0])))
		var kept := Geometry2D.clip_polygons(hull, beyond)
		if kept.is_empty():
			return
		hull = kept[0]
	for piece in fill:
		if absf(_area(piece)) > 0.00002:
			_prism("Post", piece, low, high, sheet, stone)
	_prism("Post", hull, low, high, sheet, stone)


func _area(outline: PackedVector2Array) -> float:
	var sum := 0.0
	for i in outline.size():
		sum += outline[i].cross(outline[(i + 1) % outline.size()]) / 2
	return sum


## An upright block over any outline without dents, dressed like the rooms it looks into. It never breaks.
func _prism(name: String, outline: PackedVector2Array, low: float, high: float, sheet: String, top_look: Material) -> void:
	if Geometry2D.is_polygon_clockwise(outline):
		outline.reverse()
	for i in range(outline.size() - 1, -1, -1): # a side too short to draw would be a slit
		if outline.size() > 3 and outline[i].distance_to(outline[i - 1]) < 0.006:
			outline.remove_at(i)
	var sides := {}
	var count := outline.size()
	for i in count:
		var p := outline[i]
		var q := outline[(i + 1) % count]
		if p.distance_to(q) < 0.005:
			continue
		var out := (q - p).orthogonal().normalized() * -1.0
		if out.dot((p + q) / 2 - _middle(outline)) < 0:
			out = -out
		var skin := _look_of(_room_at(sheet, (p + q) / 2 + out * 0.12))
		if not sides.has(skin):
			sides[skin] = Shape.new()
		# seen from outside, q is on the right of p when the outline runs counterclockwise
		sides[skin].quad(_in_world(p, low), _in_world(p, high), _in_world(q, high), _in_world(q, low))
	var body := StaticBody3D.new()
	body.add_to_group("turned", true)
	_put(name, body)
	var hull := PackedVector3Array()
	for p in outline:
		hull.append(_in_world(p, low))
		hull.append(_in_world(p, high))
	_add_hull(body, hull)
	for skin: Material in sides:
		var mesh := _mesh_node(sides[skin].mesh(), skin)
		mesh.name = "Mesh"
		body.add_child(mesh, true)
	var lid := Shape.new()
	for i in range(1, count - 1):
		_triangle(lid, _in_world(outline[0], high), _in_world(outline[i + 1], high), _in_world(outline[i], high))
	var cap := _mesh_node(lid.mesh(false), top_look, Transform3D.IDENTITY, false)
	cap.name = "Lid"
	body.add_child(cap)
	# what bullets feel: the narrowest box around it
	var best := INF
	for i in count:
		var along := (outline[(i + 1) % count] - outline[i]).normalized()
		var from := Vector2.INF
		var to := -Vector2.INF
		for p in outline:
			var here := Vector2(p.dot(along), p.dot(along.orthogonal()))
			from = from.min(here)
			to = to.max(here)
		var size := to - from
		if size.x * size.y < best:
			best = size.x * size.y
			var middle := along * (from.x + to.x) / 2 + along.orthogonal() * (from.y + to.y) / 2
			body.set_meta("feels", [Transform3D(Basis(Vector3.UP, along.angle()), _in_world(middle, (low + high) / 2)), Vector3(size.x, high - low, size.y)])


func _middle(outline: PackedVector2Array) -> Vector2:
	var sum := Vector2.ZERO
	for p in outline:
		sum += p
	return sum / outline.size()


## Corners run clockwise as seen from outside.
func _triangle(s: Shape, a: Vector3, b: Vector3, c: Vector3) -> void:
	var normal := (c - a).cross(b - a).normalized()
	for p: Vector3 in [a, b, c]:
		s._tool.set_normal(normal)
		s._tool.set_tangent(Plane(Vector3.RIGHT, 1))
		s._tool.set_color(Color(1, 0, 0))
		s._tool.set_uv(Vector2(p.x, p.z * signf(normal.y)))
		s._tool.add_vertex(p)


func _add_hull(body: StaticBody3D, points: PackedVector3Array) -> void:
	var shape := CollisionShape3D.new()
	shape.name = "Shape"
	shape.shape = ConvexPolygonShape3D.new()
	shape.shape.points = points
	body.add_child(shape, true)


func _new_group(name: String) -> Node3D:
	var made := Node3D.new()
	made.name = name
	root.add_child(made)
	return made


# --- walls ---

func _walls() -> void:
	var groups := {}
	for w in walls:
		if not groups.has(w.sheet):
			groups[w.sheet] = _new_group(w.sheet.capitalize() + "Walls")
		group = groups[w.sheet]
		if w.is_fixed:
			_fixed_wall(w)
		else:
			_panel_wall(w)
	group = null


func _outline(w: Wall, from: float, to: float) -> PackedVector2Array:
	return PackedVector2Array([w.at(from, -w.thick / 2), w.at(to, -w.thick / 2), w.at(to, w.thick / 2), w.at(from, w.thick / 2)])


func _fixed_wall(w: Wall) -> void:
	var done := w.from
	for o: Dictionary in w.openings:
		_prism(w.name, _outline(w, done, w.from + o.from), w.low, w.low + w.high, w.sheet, stone)
		if o.top < w.high - 0.01:
			_prism(w.name + "Above", _outline(w, w.from + o.from, w.from + o.from + o.wide), w.low + o.top, w.low + w.high, w.sheet, stone)
		if o.n >= 0:
			_fill(w, _kind(w.material, w.thick, stone, stone, FROM_ROOMS), _in_world(w.at(w.from, w.thick / 2), w.low), _in_world(w.way), Vector3(-w.way.y, 0, -w.way.x), o)
		done = w.from + o.from + o.wide
	if w.to - done > 0.01:
		_prism(w.name, _outline(w, done, w.to), w.low, w.low + w.high, w.sheet, stone)


func _panel_wall(w: Wall) -> void:
	var front := Vector3(-w.way.y, 0, -w.way.x) # to the left
	var along := _in_world(w.way)
	var start := _in_world(w.at(w.from, w.thick / 2), w.low)
	var outer := _is_outside(w.left) or _is_outside(w.right)
	var kind := _kind(w.material, w.thick, _look_of(w.left), _core(w.material), SUNSET if outer else FROM_ROOMS, _look_of(w.right))
	kind.foot = w.low - _foot(w)
	if w.is_rail:
		kind.face = planks if w.material == Kit.WOOD else clay
		kind.back = kind.face
	var length := w.to - w.from
	var top := w.high
	if top > LONGEST: # a second row of pieces above the openings
		top = 2.625
		for o: Dictionary in w.openings:
			top = maxf(top, o.top)
		_solid_wall(w.name + "High", kind, start, along, front, 0, length, top, w.high)
	var done := 0.0
	for o: Dictionary in w.openings:
		_solid_wall(w.name, kind, start, along, front, done, o.from, 0, top)
		_solid_wall(w.name + "Below", kind, start, along, front, o.from, o.from + o.wide, 0, o.low)
		_solid_wall(w.name + "Above", kind, start, along, front, o.from, o.from + o.wide, o.top, top)
		_fill(w, kind, start, along, front, o)
		done = o.from + o.wide
	_solid_wall(w.name, kind, start, along, front, done, length, 0, top)


## The height that the paint of a wall starts at.
func _foot(w: Wall) -> float:
	var room: Dictionary = rooms.get(w.left, {})
	return room.z if room.has("z") else w.low


## What stands in an opening.
func _fill(w: Wall, kind: Dictionary, start: Vector3, along: Vector3, front: Vector3, o: Dictionary) -> void:
	var name := w.name
	o.at = o.from
	o.high = o.top
	o.outside = false
	var tag := "%d" % o.n
	if o.n >= 0:
		var middle := w.at(w.from + o.from + o.wide / 2)
		open_at[int(o.n)] = {kind = o.kind, at = _in_world(middle, w.low + o.low), way = front, rooms = [w.left, w.right], wide = o.wide, high = o.top - o.low,
				key = o.get("lock", "")}
	match o.kind:
		"door", "glass door", "double door", "double glass door":
			_doors(w, kind, start, along, front, o)
		"window":
			o.across = maxi(1, roundi(o.wide / 0.7))
			_glaze(name + tag, kind, start, along, front, o)
		"passage":
			_put_shape(name + "Lining", _lining(o.wide, o.top - o.low, kind.thickness), frame_face, _opening(start, along, front, o))


func _doors(w: Wall, kind: Dictionary, start: Vector3, along: Vector3, front: Vector3, o: Dictionary) -> void:
	var tall: float = o.top - o.low
	var foot: Vector3 = start + Vector3.UP * o.low
	var low_is_left := along.dot(Vector3.UP.cross(front)) > 0
	var pair: bool = o.kind in ["double door", "double glass door"]
	var glazed: bool = "glass" in o.kind
	var gate: bool = pair and o.wide > 2.1 and (_is_outside(w.left) or _is_outside(w.right))
	var wide: float = o.wide / 2 if pair else o.wide
	var high := snappedf(tall, 0.0625)
	var halves: bool = gate and w.left == "garage" # one picture across both leaves
	var skin: Material = planks if gate and not halves else _leaf_look("garage" if halves else "door_gray" if _is_outside(w.left) or _is_outside(w.right) else "door" if w.material == Kit.WOOD else "white_door", Vector2(wide * 2 if halves else wide, high))
	var leaf := _kind(Kit.WOOD, LEAF, skin, planks, kind.behind, skin)
	for i in 2 if pair else 1:
		var from: float = o.from + wide * i
		var at_start := i == 0
		var hinge := 1 if at_start == low_is_left else 2
		var door: BreakablePanel
		if glazed:
			door = Kit.glass_door(foot + along * (from if low_is_left else from + wide) - front * 0.02, front, hinge)
		else:
			door = _panel(leaf, foot, along, front, from, from + wide, 0, high)
			door.hinge = hinge
		door.texture_offset = Vector2(wide * (i if low_is_left else 1 - i), 0) if gate else Vector2.ZERO
		door.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC if not glazed else door.gi_mode
		if o.has("lock"):
			door.set_meta("lock", o.lock)
		_put(w.name + "Door", door)
	_put_shape(w.name + "Frame", _gate_frame(o.wide, tall, kind.thickness), frame_face, _opening(start, along, front, o))
	if o.has("lock"):
		_bar(w.name + o.lock, foot, along, front, o, tall)


## What holds a door shut in some rounds: planks across it, or a chain with a padlock.
func _bar(name: String, foot: Vector3, along: Vector3, front: Vector3, o: Dictionary, tall: float) -> void:
	var wood := _kind(Kit.WOOD, 0.03, planks, planks)
	var beside: float = 0.125
	for i in 3:
		var low := snappedf(tall * (0.2 + 0.27 * i), 0.0625)
		var plank := _panel(wood, foot + front * (0.052 + 0.002 * i), along, front, o.from - beside, o.from + o.wide + beside, low, low + 0.1875)
		plank.set_meta("gone", {"unless": o.lock, "how": "boarded"})
		plank.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
		_put(name + "Plank", plank)
	var chain := _shape_once("chain", func(s: Shape) -> void:
		for side: float in [-1, 1]: # a hasp, a link on each side of it and the lock
			s.box(Vector3(-0.16, -0.02, 0), Vector3(0.16, 0.02, 0.012))
			s.box(Vector3(-0.02, -0.02, 0.012), Vector3(0.02, 0.02, 0.03))
			s.box(Vector3(0.012 * side - 0.005, -0.06, 0.018), Vector3(0.012 * side + 0.005, -0.01, 0.026))
			s.box(Vector3(-0.035, -0.12, 0.008), Vector3(0.035, -0.055, 0.036)), false)
	for back: bool in [false, true]:
		var away := along if o.kind == "double door" else along
		var at: Vector3 = foot + away * (o.from + (o.wide / 2 if o.kind == "double door" else o.wide - 0.12)) + Vector3.UP * 1.2
		var lock := _mesh_node(chain, iron, Transform3D(Kit.facing(-front if back else front), at - (front * (LEAF + 0.001) if back else front * -0.001)), false)
		lock.set_meta("gone", {"unless": o.lock, "how": "locked"})
		_put(name + "Lock", lock)


## Boards around a doorway of any size, clear of its leaves.
func _gate_frame(wide: float, tall: float, thickness: float) -> ArrayMesh:
	return _shape_once("gate %s" % [[wide, tall, thickness]], func(s: Shape) -> void:
		for z: float in [0.0, -thickness - 0.02]:
			s.box(Vector3(-FRAME, 0, z), Vector3(0, tall + FRAME, z + 0.02))
			s.box(Vector3(wide, 0, z), Vector3(wide + FRAME, tall + FRAME, z + 0.02))
			s.box(Vector3(0, tall, z), Vector3(wide, tall + FRAME, z + 0.02))
		var back := -thickness
		var fore := -LEAF - 0.005
		if fore - back > 0.02:
			s.box(Vector3(0, 0, back), Vector3(0.015, tall, fore))
			s.box(Vector3(wide - 0.015, 0, back), Vector3(wide, tall, fore))
			s.box(Vector3(0.015, tall - 0.015, back), Vector3(wide - 0.015, tall, fore)))

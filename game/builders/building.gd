extends RefCounted
## What all buildings are made of: breakable walls with doors and windows, fixed things, lamps, daylight and baked light.
## Distances run "forward" from the south end: forward f is z = -f. The sun comes from the west (-x) and a little from the south.

const PROBE_EVERY := 1.4 ## meters
const H := 2.75 ## ceiling height
const SUN := Color(1.0, 0.925, 0.75)
const SUN_WAY := Vector3(1, -tan(deg_to_rad(12)), -0.42) ## the way sunlight travels
const WARM := Color(1.0, 0.90, 0.72)
const DAYLIGHT := Color(0.86, 0.93, 1.0) ## what the open sky gives while baking
const GLOW_SUNNY := Color(1.0, 0.95, 0.86) ## daylight from windows on the sun's side, for guns and people
const GLOW_SHADY := Color(0.93, 0.97, 1.0)

const DOOR := Vector2(1.0, 2.125)
const LEAF := 0.05 ## how thick a door is
const FRAME := 0.06
const LONGEST := 3.5 ## m; larger panels redraw too slowly when hit
const LONGEST_SLAB := 4.25 ## concrete has larger pieces, so fewer of them

var root: GameWorld
var props: Node3D
var group: Node3D ## where new parts go; the root if empty
var wall: Material
var paper: Material
var tiles: Material
var boards: Material
var planks: Material
var stone: Material
var plaster: Material
var clay: Material
var panel_door: Material
var iron: ShaderMaterial
var leaf_face: Material ## what doors look like that say nothing else
var frame_face: Material ## and the wood around doors and windows
var lined := false ## whether windows and passages have boards on their inner sides too
var _meshes := {} # shapes that are used many times


## A shape put together from boxes and flat quads. Its texture coordinates are meters, so it takes the walls' materials as they are.
class Shape:
	var _tool := SurfaceTool.new()

	func _init() -> void:
		_tool.begin(Mesh.PRIMITIVE_TRIANGLES)

	## Corners run clockwise as seen from outside, starting at the lower left.
	## wear: how far each corner's outer layer is gone, from 0 to 1, for materials made with Surfaces.over().
	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, wear: Array[float] = [0, 0, 0, 0]) -> void:
		var right := (d - a).normalized()
		var normal := (c - a).cross(b - a).normalized()
		var up := normal.cross(right)
		var corners: Array[Vector3] = [a, b, c, d]
		for i: int in [0, 1, 2, 0, 2, 3]:
			_tool.set_normal(normal)
			_tool.set_tangent(Plane(right, 1))
			_tool.set_color(Color(1, wear[i], 0))
			_tool.set_uv(Vector2(corners[i].dot(right), -corners[i].dot(up)))
			_tool.add_vertex(corners[i])

	func box(low: Vector3, high: Vector3, turned := Transform3D.IDENTITY) -> void:
		var middle := (low + high) / 2
		var half := (high - low) / 2
		for right: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
			_side(turned, middle, half, right, Vector3.UP)
		_side(turned, middle, half, Vector3.RIGHT, Vector3.FORWARD)
		_side(turned, middle, half, Vector3.RIGHT, Vector3.BACK)

	func _side(turned: Transform3D, middle: Vector3, half: Vector3, right: Vector3, up: Vector3) -> void:
		var out := middle + right.cross(up) * half
		var r := right * half
		var u := up * half
		quad(turned * (out - r - u), turned * (out - r + u), turned * (out + r + u), turned * (out + r - u))

	## light_map: whether light is baked onto it. Thin things are better off without.
	func mesh(light_map := true) -> ArrayMesh:
		_tool.index()
		var made := _tool.commit()
		if light_map:
			made.lightmap_unwrap(Transform3D.IDENTITY, 0.1)
		return made


func _make_materials() -> void:
	wall = Surfaces.make("wall", Vector2(8, 2.8), 0.6, 0.35)
	paper = Surfaces.make("wallpaper", Vector2(4, 2.8), 0.85, 0.25)
	tiles = Surfaces.make("floor", Vector2(3.333, 3.333), 0.18, 0.7, 0.6)
	boards = Surfaces.make("ceiling", Vector2(4, 4), 0.85, 0.25)
	planks = Surfaces.make("wood", Vector2(2, 1), 0.55, 0.3)
	Surfaces.make("blind", Vector2(1, 1), 0.6, 0.35) # for Windows, which hangs the blinds up
	stone = Surfaces.make("concrete", Vector2(2, 2), 0.85, 0.25)
	plaster = Surfaces.make("gypsum", Vector2(1, 1), 0.95, 0.1)
	clay = Surfaces.make("bricks", Vector2(1, 0.4167), 0.85, 0.25)
	panel_door = Surfaces.make("door", Vector2(1, 2.125), 0.5, 0.4)
	iron = Surfaces.make("metal", Vector2(1, 1), 0.45, 0.6)
	leaf_face = panel_door
	frame_face = planks
	Surfaces.glass() # for splinters


func _make_root(name: String, script: String) -> void:
	root = GameWorld.new()
	root.name = name
	root.set_script(load(script))


func _add_live_lights() -> void:
	var moving_lights := MovingLights.new()
	moving_lights.name = "MovingLights"
	root.add_child(moving_lights)
	var hole_lights := HoleLights.new()
	hole_lights.name = "HoleLights"
	root.add_child(hole_lights)


# --- walls with openings ---

## What a wall is made of and how it looks. behind: the light that waits on its back, for holes.
## face and back: a material, or a row of them for a wall that passes several rooms: [material, up to here, next material, ...].
func _kind(material: int, thickness: float, face: Variant, edge: Material, behind := DAYLIGHT, back: Variant = null) -> Dictionary:
	return {material = material, thickness = thickness, face = face, edge = edge, behind = behind, back = back if back else face,
			start = 0.0, foot = 0.0} # where the wall starts in the rows' numbers, and how high above the picture's foot


## The material that a row has at one place.
func _look(row: Variant, at: float) -> Material:
	if row is Material:
		return row
	for i in range(1, row.size(), 2):
		if at < row[i]:
			return row[i - 1]
	return row[-1]


## hinge_low: hung at the end of the opening where the wall starts. angle: how far it stands open, above 0 towards the wall's front.
## outside: the leaf is flush with the wall's back instead of its front.
func _door(at: float, hinge_low := true, angle := 0.0, outside := false) -> Dictionary:
	return {at = at, wide = DOOR.x, low = 0.0, high = DOOR.y, leaves = [[0.0, hinge_low, angle]], outside = outside}


## Tinted glass in a wooden frame, for where one would really stand: entrances, halls, kitchens, verandas.
func _glass_door(at: float, hinge_low := true, angle := 0.0, outside := false) -> Dictionary:
	return _door(at, hinge_low, angle, outside).merged({glass = true})


func _double_door(at: float, angle := 0.0, outside := false) -> Dictionary:
	return {at = at, wide = DOOR.x * 2, low = 0.0, high = DOOR.y, leaves = [[0.0, true, angle], [DOOR.x, false, angle]], outside = outside}


## across: panes side by side.
func _window(at: float, wide: float, across := 2, low := 0.875, high := 2.25) -> Dictionary:
	return {at = at, wide = wide, low = low, high = high, across = across}


func _passage(at: float, wide: float, high := 2.25) -> Dictionary:
	return {at = at, wide = wide, low = 0.0, high = high}


## One straight wall with its openings, from the first to the last. start: its foot at one end, on the front face. along: the way it runs.
func _wall(name: String, kind: Dictionary, start: Vector3, along: Vector3, front: Vector3, length: float, openings: Array = [], height := H) -> void:
	var done := 0.0
	for o: Dictionary in openings:
		_solid_wall(name, kind, start, along, front, done, o.at, 0, height)
		_solid_wall(name + "Below", kind, start, along, front, o.at, o.at + o.wide, 0, o.low)
		_solid_wall(name + "Above", kind, start, along, front, o.at, o.at + o.wide, o.high, height)
		if o.has("leaves"):
			_hang_doors(name, kind, start, along, front, o)
		elif o.has("across"):
			_glaze(name, kind, start, along, front, o)
		elif lined:
			_put_shape(name + "Lining", _lining(o.wide, o.high, kind.thickness), frame_face, _opening(start, along, front, o))
		done = o.at + o.wide
	_solid_wall(name, kind, start, along, front, done, length, 0, height)


func _solid_wall(name: String, kind: Dictionary, start: Vector3, along: Vector3, front: Vector3, from: float, to: float, low: float, high: float) -> void:
	if to - from < 0.01 or high - low < 0.01:
		return
	for row: Variant in [kind.face, kind.back]:
		if row is Array:
			for i in range(1, row.size(), 2):
				var cut: float = row[i] - kind.start
				if cut > from + 0.01 and cut < to - 0.01:
					_solid_wall(name, kind, start, along, front, from, cut, low, high)
					_solid_wall(name, kind, start, along, front, cut, to, low, high)
					return
	var parts := ceili((to - from) / LONGEST - 0.001)
	for i in parts:
		var a := from + snappedf((to - from) * i / parts, 0.125)
		var b := to if i == parts - 1 else from + snappedf((to - from) * (i + 1) / parts, 0.125)
		_put(name, _panel(kind, start, along, front, a, b, low, high))


func _panel(kind: Dictionary, start: Vector3, along: Vector3, front: Vector3, a: float, b: float, low: float, high: float) -> BreakablePanel:
	var piece: float = Kit.PIECE[kind.material]
	for size: float in [b - a, high - low]:
		if absf(size / piece - roundf(size / piece)) > 0.01:
			push_error("%.4f m is not a whole number of pieces" % size)
	var right := Vector3.UP.cross(front)
	var corner := start + along * (a if along.dot(right) > 0 else b) + Vector3.UP * low
	var face := _look(kind.face, kind.start + (a + b) / 2)
	var back := _look(kind.back, kind.start + (a + b) / 2)
	if face != back:
		face = Surfaces.two(face, back)
	var p := Kit.panel(kind.material, corner, front, b - a, high - low, kind.thickness, Surfaces.over(face, kind.edge, kind.material), kind.edge)
	p.light_behind = kind.behind
	p.texture_offset = Vector2(corner.dot(right), -low - kind.foot) # goes on from one panel to the next
	return p


func _hang_doors(name: String, kind: Dictionary, start: Vector3, along: Vector3, front: Vector3, o: Dictionary) -> void:
	var foot: Vector3 = start - front * kind.thickness if o.outside else start
	var way: Vector3 = -front if o.outside else front
	var look: Array = o.get("leaf", [leaf_face, leaf_face])
	var leaf := _kind(Kit.WOOD, LEAF, look[0], planks, kind.behind, look[1])
	for one: Array in o.leaves:
		var from: float = o.at + one[0]
		var low_is_left := along.dot(Vector3.UP.cross(way)) > 0
		var hinge := 1 if one[1] == low_is_left else 2
		var door: BreakablePanel
		if o.has("glass"):
			door = Kit.glass_door(foot + along * (from if low_is_left else from + DOOR.x) - way * 0.02, way, hinge)
		else:
			door = _panel(leaf, foot, along, way, from, from + DOOR.x, 0, DOOR.y)
			door.hinge = hinge
		door.start_angle = -one[2] if o.outside else one[2]
		door.texture_offset = Vector2.ZERO
		_put(name + "Door", door)
	_put_shape(name + "Frame", _door_frame(o.wide, kind.thickness, o.outside), frame_face, _opening(start, along, front, o))


func _glaze(name: String, kind: Dictionary, start: Vector3, along: Vector3, front: Vector3, o: Dictionary) -> void:
	var tall: float = o.high - o.low
	var bar := snappedf(tall * 0.62, 0.01)
	var face := Surfaces.pane(o.wide, tall, o.across, bar)
	var pane := _panel(_kind(Kit.GLASS, 0.01, face, face), start - front * 0.1, along, front, o.at, o.at + o.wide, o.low, o.high)
	pane.gi_mode = GeometryInstance3D.GI_MODE_DISABLED # light passes as if it weren't there
	pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_put(name + "Glass", pane)
	var opening := _opening(start, along, front, o)
	var paint := Surfaces.over(frame_face, planks, Kit.WOOD)
	_put(name + "WindowFrame", Kit.window_frame(opening.origin - front * 0.075, front, o.wide, tall, o.across, bar, paint, paint))
	_put_shape(name + "WindowLining", _window_lining(o.wide, tall, kind.thickness if lined else 0.0), frame_face, opening)


## The lower left corner of an opening, on the wall's front face.
func _opening(start: Vector3, along: Vector3, front: Vector3, o: Dictionary) -> Transform3D:
	var at: float = o.at if along.dot(Vector3.UP.cross(front)) > 0 else o.at + o.wide
	return Transform3D(Kit.facing(front), start + along * at + Vector3.UP * o.low)


## Boards around a doorway on both faces, and lining inside it, clear of the leaf.
func _door_frame(wide: float, thickness: float, outside: bool) -> ArrayMesh:
	return _shape_once("door %s" % [[wide, thickness, outside]], func(s: Shape) -> void:
		var tall := DOOR.y
		for z: float in [0.0, -thickness - 0.02]:
			s.box(Vector3(-FRAME, 0, z), Vector3(0, tall + FRAME, z + 0.02))
			s.box(Vector3(wide, 0, z), Vector3(wide + FRAME, tall + FRAME, z + 0.02))
			s.box(Vector3(0, tall, z), Vector3(wide, tall + FRAME, z + 0.02))
		var back := -thickness + LEAF + 0.005 if outside else -thickness
		var fore := 0.0 if outside else -LEAF - 0.005
		if fore - back > 0.02:
			s.box(Vector3(0, 0, back), Vector3(0.015, tall, fore))
			s.box(Vector3(wide - 0.015, 0, back), Vector3(wide, tall, fore))
			s.box(Vector3(0.015, tall - 0.015, back), Vector3(wide - 0.015, tall, fore)))


## Boards around a passage without a door.
func _lining(wide: float, tall: float, thickness: float) -> ArrayMesh:
	return _shape_once("passage %s" % [[wide, tall, thickness]], func(s: Shape) -> void:
		var back := -thickness - 0.02
		s.box(Vector3(-FRAME, 0, back), Vector3(0.015, tall + FRAME, 0.02))
		s.box(Vector3(wide - 0.015, 0, back), Vector3(wide + FRAME, tall + FRAME, 0.02))
		s.box(Vector3(0.015, tall - 0.015, back), Vector3(wide - 0.015, tall + FRAME, 0.02)))


## The sill and what covers the cut sides of the wall. lining: how thick that is, 0 leaves them bare.
func _window_lining(wide: float, tall: float, lining := 0.0) -> ArrayMesh:
	return _shape_once("window %s" % [[wide, tall, lining]], func(s: Shape) -> void:
		if lining > 0:
			for z: Array in [[-lining - 0.005, -0.135], [-0.075, 0.005]]: # behind and before the glass
				s.box(Vector3(0, 0, z[0]), Vector3(0.012, tall, z[1]))
				s.box(Vector3(wide - 0.012, 0, z[0]), Vector3(wide, tall, z[1]))
				s.box(Vector3(0.012, tall - 0.012, z[0]), Vector3(wide - 0.012, tall, z[1]))
			s.box(Vector3(-0.05, -0.02, -lining - 0.06), Vector3(wide + 0.05, 0.012, -0.135)) # the sheet metal outside
		s.box(Vector3(-0.06, -0.03, -0.075), Vector3(wide + 0.06, 0.005, 0.12))) # the sill


# --- floors ---

## A concrete slab whose top lies at `y`, in as few panels as allowed. face: how it looks from above.
## facing_down: its front is the ceiling, so the light behind it falls into the room below.
func _slab(name: String, x0: float, x1: float, f0: float, f1: float, y: float, thickness: float, face: Material, behind := DAYLIGHT,
		below: Material = null, facing_down := false) -> void:
	var look := Surfaces.over(face if not below or below == face else Surfaces.two(below, face) if facing_down else Surfaces.two(face, below),
			stone, Kit.CONCRETE)
	var across := ceili((x1 - x0) / LONGEST_SLAB - 0.001)
	var ahead := ceili((f1 - f0) / LONGEST_SLAB - 0.001)
	for i in across:
		for j in ahead:
			var a := Vector2(x0 + snappedf((x1 - x0) * i / across, 0.125), f0 + snappedf((f1 - f0) * j / ahead, 0.125))
			var b := Vector2(x0 + snappedf((x1 - x0) * (i + 1) / across, 0.125), f0 + snappedf((f1 - f0) * (j + 1) / ahead, 0.125))
			var corner := Vector3(a.x, y - thickness, -b.y) if facing_down else Vector3(a.x, y, -a.y)
			var p := Kit.panel(Kit.CONCRETE, corner, Vector3.DOWN if facing_down else Vector3.UP, b.x - a.x, b.y - a.y, thickness, look, stone)
			p.texture_offset = Vector2(corner.x, corner.z * (-1 if facing_down else 1))
			p.light_behind = behind
			_put(name, p)


# --- things that don't break ---

func _put(name: String, node: Node3D) -> void:
	node.name = name
	(group if group else root).add_child(node, true) # a lasting name, so baked light finds it again


func _shape_once(key: String, fill: Callable, light_map := true) -> ArrayMesh:
	if not _meshes.has(key):
		var shape := Shape.new()
		fill.call(shape)
		_meshes[key] = shape.mesh(light_map)
	return _meshes[key]


func _mesh_node(mesh: Mesh, material: Material, at := Transform3D.IDENTITY, light_map := true) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.transform = at
	node.gi_mode = GeometryInstance3D.GI_MODE_STATIC if light_map else GeometryInstance3D.GI_MODE_DYNAMIC
	return node


## Something to look at that stops nobody.
func _put_shape(name: String, mesh: Mesh, material: Material, at: Transform3D, light_map := true) -> void:
	_put(name, _mesh_node(mesh, material, at, light_map))


## Boxes that stop people and bullets, given as [low corner, high corner], in one piece. at: where their coordinates start.
func _put_boxes(name: String, boxes: Array, material: Material, at := Vector3.ZERO) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = at
	body.add_to_group("solid", true)
	var shape := Shape.new()
	for box: Array in boxes:
		shape.box(box[0], box[1])
		_add_box_shape(body, box[0], box[1])
	var mesh := _mesh_node(shape.mesh(), material)
	mesh.name = "Mesh"
	body.add_child(mesh)
	_put(name, body)
	return body


func _add_box_shape(body: StaticBody3D, low: Vector3, high: Vector3) -> void:
	var shape := CollisionShape3D.new()
	shape.name = "Shape"
	shape.shape = BoxShape3D.new()
	shape.shape.size = high - low
	shape.position = (low + high) / 2
	body.add_child(shape, true)


## A solid, unbreakable box with its center at `at`.
func _box(name: String, at: Vector3, size: Vector3, material: ShaderMaterial, repeat := Vector2.ZERO, turn := 0.0) -> Node3D:
	var body := StaticBody3D.new()
	body.name = name
	body.position = at
	body.rotation.y = turn
	body.add_to_group("solid", true)
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	mesh.mesh.size = size
	mesh.mesh.add_uv2 = true
	# a box's texture is laid out three across and two down
	var meters := repeat if repeat != Vector2.ZERO else Vector2(maxf(size.x, size.z) * 3, size.y * 2)
	mesh.material_override = Surfaces.for_prop(material, meters if repeat == Vector2.ZERO else repeat * 2)
	mesh.name = "Mesh"
	body.add_child(mesh)
	var shape := CollisionShape3D.new()
	shape.name = "Shape"
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	body.add_child(shape)
	(props if props else root).add_child(body, true) # a lasting name, so baked light finds it again
	return body


func _pipe(name: String, from: Vector3, to: Vector3, radius: float, material: Material) -> void:
	var mesh := MeshInstance3D.new()
	mesh.name = name
	mesh.mesh = CylinderMesh.new()
	mesh.mesh.top_radius = radius
	mesh.mesh.bottom_radius = radius
	mesh.mesh.height = from.distance_to(to)
	mesh.mesh.radial_segments = 10
	mesh.mesh.rings = 1
	mesh.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC # too thin for a light picture of its own
	mesh.material_override = material
	mesh.position = (from + to) / 2
	mesh.basis = Basis(Quaternion(Vector3.UP, (to - from).normalized()))
	props.add_child(mesh, true)


# --- light ---

## A lamp on a cord. ceiling: how high the cord starts.
func _lamp(at: Vector3, energy: float, ceiling := H) -> void:
	_pipe("Cord", at + Vector3(0, 0.12, 0), Vector3(at.x, ceiling, at.z), 0.008, iron)
	var shade := MeshInstance3D.new()
	shade.name = "Shade"
	shade.mesh = CylinderMesh.new()
	shade.mesh.top_radius = 0.05
	shade.mesh.bottom_radius = 0.19
	shade.mesh.height = 0.12
	shade.mesh.radial_segments = 14
	shade.mesh.cap_bottom = false
	shade.mesh.add_uv2 = true # part of the bake, so it shades the ceiling
	shade.material_override = Surfaces.for_prop(iron, Vector2(1, 0.4), Color.WHITE, true)
	shade.position = at + Vector3(0, 0.08, 0)
	props.add_child(shade, true)
	var bulb := MeshInstance3D.new()
	bulb.name = "Bulb"
	bulb.mesh = SphereMesh.new()
	bulb.mesh.radius = 0.045
	bulb.mesh.height = 0.09
	bulb.mesh.radial_segments = 10
	bulb.mesh.rings = 5
	bulb.material_override = Surfaces.bulb()
	bulb.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bulb.position = at + Vector3(0, 0.03, 0)
	props.add_child(bulb, true)
	_static_light("Lamp", at - Vector3(0, 0.05, 0), WARM, energy, 9)


func _static_light(name: String, at: Vector3, color: Color, energy: float, reach: float, shadow := true) -> void:
	var light := OmniLight3D.new()
	light.name = name
	light.position = at
	light.light_color = color
	light.light_energy = energy
	light.omni_range = reach
	light.shadow_enabled = shadow
	light.light_bake_mode = Light3D.BAKE_STATIC
	root.add_child(light, true)


func _add_sun() -> DirectionalLight3D:
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = SUN
	sun.light_energy = 6.0
	sun.light_angular_distance = 0.6
	sun.shadow_enabled = true
	sun.light_bake_mode = Light3D.BAKE_STATIC
	sun.basis = Basis.looking_at(SUN_WAY)
	root.add_child(sun)
	return sun


func _add_sky() -> Environment:
	var sky := WorldEnvironment.new()
	sky.name = "Sky"
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = load("res://art/sky/sky.tres")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED # the sky must not shine on indoor floors
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.fog_enabled = true
	env.fog_light_color = Color(0.80, 0.80, 0.77)
	env.fog_light_energy = 0.36
	env.fog_density = 0.010
	env.fog_sky_affect = 0.0
	sky.environment = env
	root.add_child(sky)
	return env


## data: the last bake, kept while only things without baked light change. It must be redone when walls or props move.
func _add_light_map(data: String) -> LightmapGI:
	var lightmap := LightmapGI.new()
	lightmap.set_script(load("res://scripts/baked_light.gd"))
	lightmap.name = "LightmapGI"
	lightmap.quality = LightmapGI.BAKE_QUALITY_HIGH
	lightmap.bounces = 4
	lightmap.bounce_indirect_energy = 1.4
	lightmap.directional = true
	lightmap.environment_mode = LightmapGI.ENVIRONMENT_MODE_CUSTOM_COLOR
	lightmap.environment_custom_color = DAYLIGHT
	lightmap.environment_custom_energy = 1.9
	lightmap.generate_probes_subdiv = LightmapGI.GENERATE_PROBES_SUBDIV_8
	if ResourceLoader.exists(data):
		lightmap.light_data = load(data)
	root.add_child(lightmap)
	return lightmap


## Places in a room where the bake also measures the light in the air, for everything that moves.
func _add_probes(low: Vector3, high: Vector3, every := PROBE_EVERY) -> void:
	var size := high - low
	var count := Vector3i(maxi(1, roundi(size.x / every)), maxi(1, roundi(size.y / 1.0)), maxi(1, roundi(size.z / every)))
	for x in count.x:
		for y in count.y:
			for z in count.z:
				var probe := LightmapProbe.new()
				probe.name = "Probe%d" % root.get_child_count()
				probe.position = low + size * (Vector3(x, y, z) + Vector3.ONE * 0.5) / Vector3(count)
				root.add_child(probe, true)


## Daylight from a window, for guns and people.
func _window_glow(name: String, at: Vector3, energy: float, color: Color) -> void:
	var marker := Marker3D.new()
	marker.name = name
	marker.position = at
	marker.set_meta("color", color)
	marker.set_meta("energy", energy)
	root.add_child(marker)


## One still picture of a room, for the shine on floors and metal.
func _shine(name: String, at: Vector3, size: Vector3, from: Vector3) -> void:
	var shine := ReflectionProbe.new()
	shine.name = name
	shine.position = at
	shine.size = size
	shine.origin_offset = from
	shine.box_projection = true
	shine.interior = false # the bright window is the sky seen through glass
	shine.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
	shine.update_mode = ReflectionProbe.UPDATE_ONCE
	root.add_child(shine)

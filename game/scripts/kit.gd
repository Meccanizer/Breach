class_name Kit
## Places breakable panels by the side of the room they stand on.

enum { GLASS, WOOD, DRYWALL, BRICK, CONCRETE, BLIND }

const PIECE := [0.0625, 0.0625, 0.0625, 0.125, 0.125, 0.03125] ## as in core/include/core/tuning.h


## The panel's front faces `front`. `corner` is its lower-left corner as seen from the front.
## For floors and ceilings, "up" points toward -z on a floor and +z on a ceiling.
static func panel(material: int, corner: Vector3, front: Vector3, width: float, height: float, thickness: float,
		face: Material = null, edge: Material = null) -> BreakablePanel:
	var p := BreakablePanel.new()
	p.panel_material = material
	p.columns = roundi(width / PIECE[material])
	p.rows = roundi(height / PIECE[material])
	p.thickness = thickness
	p.face = face
	p.edge = edge
	p.transform = Transform3D(facing(front), corner)
	return p


const LEAF := Vector2(1.0, 2.125) ## a glass door
const STILE := 0.11 ## how wide the wood beside and above its pane is
const FOOT := 0.24 ## and below it
const BAR := 0.93 ## how high its crossbar is


## A door of tinted glass in a wooden frame. hinge: 1 left, 2 right, seen from the front.
## It is hung up by the world like any other door; Doors gives it handles and lets the frame fall with the last of the glass.
static func glass_door(corner: Vector3, front: Vector3, hinge: int) -> BreakablePanel:
	var look := Surfaces.pane(LEAF.x, LEAF.y, 1, BAR)
	var door := panel(GLASS, corner, front, LEAF.x, LEAF.y, 0.01, look, look)
	door.hinge = hinge
	door.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	door.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return door


## The wood of a glass door, seen from the door's corner.
static func glass_door_frame() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var deep := 0.022 # to both sides of the glass
	for part: Array in [[Vector2(0, 0), Vector2(STILE, LEAF.y)], [Vector2(LEAF.x - STILE, 0), LEAF], [Vector2(STILE, LEAF.y - STILE), Vector2(LEAF.x - STILE, LEAF.y)],
			[Vector2(STILE, 0), Vector2(LEAF.x - STILE, FOOT)], [Vector2(STILE, BAR - 0.03), Vector2(LEAF.x - STILE, BAR + 0.03)]]:
		var half := Vector3((part[1].x - part[0].x) / 2, (part[1].y - part[0].y) / 2, deep)
		var middle := Vector3(part[0].x + half.x, part[0].y + half.y, -0.005)
		for side: Array in [[Vector3.RIGHT, Vector3.UP], [Vector3.LEFT, Vector3.UP], [Vector3.FORWARD, Vector3.UP], [Vector3.BACK, Vector3.UP], [Vector3.RIGHT, Vector3.FORWARD], [Vector3.RIGHT, Vector3.BACK]]:
			var right: Vector3 = side[0]
			var up: Vector3 = side[1]
			var out := right.cross(up)
			var corners: Array[Vector3] = []
			for way: Vector2 in [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1)]:
				corners.append(middle + (out + right * way.x + up * way.y) * half)
			for i: int in [0, 1, 2, 0, 2, 3]:
				tool.set_normal(out)
				tool.set_tangent(Plane(right, 1))
				tool.set_color(Color(1, 0, 0))
				# the grain runs along the wood
				tool.set_uv(Vector2(corners[i].dot(right), -corners[i].dot(up)) if half.y > half.x else Vector2(-corners[i].dot(up), corners[i].dot(right)))
				tool.add_vertex(corners[i])
	tool.index()
	return tool.commit()


## The wood of a window: a border, posts that divide it `across` times and a bar at this height, all one piece wide.
## It breaks like any wood. The corner is the opening's.
static func window_frame(corner: Vector3, front: Vector3, width: float, height: float, across: int, bar: float,
		face: Material = null, edge: Material = null) -> BreakablePanel:
	var frame := panel(WOOD, corner, front, width, height, 0.06, face, edge)
	var piece: float = PIECE[WOOD]
	var beam := clampi(roundi(bar / piece - 0.5), 1, frame.rows - 2)
	var gaps := PackedInt32Array()
	for i in across:
		var from := roundi(width * i / across / piece - 0.5) + 1 if i else 1
		var to := roundi(width * (i + 1) / across / piece - 0.5) if i < across - 1 else frame.columns - 1
		gaps.append_array([from, 1, to - from, beam - 1, from, beam + 1, to - from, frame.rows - beam - 2])
	frame.gaps = gaps
	return frame


## Square meters of a panel, seen from the front, before anything broke.
static func solid_area(whole: BreakablePanel) -> float:
	var pieces := whole.columns * whole.rows
	for i in range(0, whole.gaps.size(), 4):
		pieces -= whole.gaps[i + 2] * whole.gaps[i + 3]
	return pieces * float(PIECE[whole.panel_material]) ** 2


static func is_window_frame(node: Node) -> bool:
	return node is BreakablePanel and not node.gaps.is_empty()


static func facing(front: Vector3) -> Basis:
	if front == Vector3.UP:
		return Basis(Vector3.RIGHT, -PI / 2)
	if front == Vector3.DOWN:
		return Basis(Vector3.RIGHT, PI / 2)
	return Basis(Vector3.UP, atan2(front.x, front.z))

extends "res://builders/building.gd"
## The stage 1 room, laid out like docs/concept-art/01-hallway-day.png.
## A corridor 3 x 14 m, a sunlit side room behind the brick wall on the left, a dim one behind the drywall on the right.
## Distances run "forward" from where the concept picture was taken.

const W := 1.5       # half the corridor's width
const START := -1.5
const END := 12.5
const FAR_LEFT := -6.25
const FAR_RIGHT := 5.12

# The concept art's light colors, converted from the linear values Blender uses. SKY is what falls through holes.
const SKY := Color(0.83, 0.945, 0.906)
const DIM := Color(0.42, 0.36, 0.27) ## what falls out of the badly lit room on the right


func build() -> Node:
	_make_materials()
	_make_root("Hallway", "res://scripts/room.gd")
	_corridor()
	_sunny_room()
	_dim_room()
	_outside()
	_props()
	_seal_corners()
	_light()
	_add_live_lights()
	return root


func _add(name: String, material: int, x: float, f: float, y: float, front: Vector3, width: float, height: float,
		thickness: float, face: Material, edge: Material, behind := Color.BLACK) -> void:
	var p := Kit.panel(material, Vector3(x, y, -f), front, width, height, thickness, Surfaces.over(face, edge, material), edge)
	p.name = name
	p.light_behind = behind
	# textures continue from one panel to the next
	match front:
		Vector3.RIGHT: p.texture_offset = Vector2(f, -y)
		Vector3.LEFT: p.texture_offset = Vector2(3.3 - f, -y)
		Vector3.UP: p.texture_offset = Vector2(x, -f)
		Vector3.DOWN: p.texture_offset = Vector2(x, f)
		_: p.texture_offset = Vector2(x + 5.0, -y)
	root.add_child(p)


func _corridor() -> void:
	for i in 4:
		var f := START + i * 3.5
		_add("Floor%d" % i, Kit.CONCRETE, -W, f, 0, Vector3.UP, 3.0, 3.5, 0.3, tiles, stone)
		_add("Ceiling%d" % i, Kit.WOOD, -W, f + 3.5, H, Vector3.DOWN, 3.0, 3.5, 0.1, boards, planks, SKY)
		_add("Brick%d" % i, Kit.BRICK, -W, f, 0, Vector3.RIGHT, 3.5, H, 0.25, wall, clay, SUN if i in [1, 2] else SKY)
	# right side, with a door in the third stretch
	_add("Drywall0", Kit.DRYWALL, W, 2, 0, Vector3.LEFT, 3.5, H, 0.12, wall, plaster, SKY)
	_add("Drywall1", Kit.DRYWALL, W, 5.5, 0, Vector3.LEFT, 3.5, H, 0.12, wall, plaster, DIM)
	_add("Drywall2a", Kit.DRYWALL, W, 6.25, 0, Vector3.LEFT, 0.75, H, 0.12, wall, plaster, DIM)
	_add("Door", Kit.WOOD, W, 7.25, 0, Vector3.LEFT, 1.0, 2.125, 0.05, panel_door, planks, DIM)
	_add("Drywall2b", Kit.DRYWALL, W, 7.25, 2.125, Vector3.LEFT, 1.0, 0.625, 0.12, wall, plaster, DIM)
	_add("Drywall2c", Kit.DRYWALL, W, 9, 0, Vector3.LEFT, 1.75, H, 0.12, wall, plaster, DIM)
	_add("Drywall3", Kit.DRYWALL, W, 12.5, 0, Vector3.LEFT, 3.5, H, 0.12, wall, plaster, SKY)
	var door: BreakablePanel = root.get_node("Door")
	door.texture_offset = Vector2.ZERO
	door.hinge = 1 # nothing stands within 1.05 m of it, on either side
	# both ends
	_add("Start", Kit.CONCRETE, W, START, 0, Vector3.FORWARD, 3.0, H, 0.3, wall, stone, SKY)
	_add("EndLeft", Kit.CONCRETE, -W, END, 0, Vector3.BACK, 1.0, H, 0.3, wall, stone, SKY)
	_add("EndRight", Kit.CONCRETE, W - 1, END, 0, Vector3.BACK, 1.0, H, 0.3, wall, stone, SKY)
	_add("EndBelow", Kit.CONCRETE, -W + 1, END, 0, Vector3.BACK, 1.0, 0.75, 0.3, wall, stone, SKY)
	_add("EndAbove", Kit.CONCRETE, -W + 1, END, 2.25, Vector3.BACK, 1.0, 0.5, 0.3, wall, stone, SKY)
	var end_glass := Surfaces.pane(1.0, 1.5, 2, 0.87)
	_add("EndGlass", Kit.GLASS, -W + 1, END + 0.1, 0.75, Vector3.BACK, 1.0, 1.5, 0.01, end_glass, end_glass)


func _sunny_room() -> void: # forward 1 to 8, x -6.25 to -1.75
	var x := FAR_LEFT
	_add("SunFloorA", Kit.WOOD, x, 1, 0, Vector3.UP, 4.5, 3.5, 0.1, planks, planks)
	_add("SunFloorB", Kit.WOOD, x, 4.5, 0, Vector3.UP, 4.5, 3.5, 0.1, planks, planks)
	_add("SunCeilingA", Kit.WOOD, x, 4.5, H, Vector3.DOWN, 4.5, 3.5, 0.1, boards, planks, SKY)
	_add("SunCeilingB", Kit.WOOD, x, 8, H, Vector3.DOWN, 4.5, 3.5, 0.1, boards, planks, SKY)
	_add("SunNear", Kit.DRYWALL, -W - 0.25, 1, 0, Vector3.FORWARD, 4.5, H, 0.12, paper, plaster, SKY)
	_add("SunFar", Kit.DRYWALL, x, 8, 0, Vector3.BACK, 4.5, H, 0.12, paper, plaster, SKY)
	_add("SunLeftA", Kit.BRICK, x, 1, 0, Vector3.RIGHT, 1.0, H, 0.25, paper, clay, SUN)
	_add("SunBelow", Kit.BRICK, x, 2, 0, Vector3.RIGHT, 3.5, 0.75, 0.25, paper, clay, SUN)
	_add("SunAbove", Kit.BRICK, x, 2, 2.5, Vector3.RIGHT, 3.5, 0.25, 0.25, paper, clay, SUN)
	_add("SunLeftB", Kit.BRICK, x, 5.5, 0, Vector3.RIGHT, 2.5, H, 0.25, paper, clay, SUN)
	var sun_glass := Surfaces.pane(3.5, 1.75, 4, 0.95)
	_add("SunGlass", Kit.GLASS, x - 0.1, 2, 0.75, Vector3.RIGHT, 3.5, 1.75, 0.01, sun_glass, sun_glass)


func _dim_room() -> void: # forward 2 to 9, x 1.62 to 5.12
	var x := FAR_RIGHT
	for i in 2:
		var f := 2 + i * 3.5
		_add("DimFloor%d" % i, Kit.WOOD, W + 0.12, f, 0, Vector3.UP, 3.5, 3.5, 0.1, planks, planks)
		_add("DimCeiling%d" % i, Kit.WOOD, W + 0.12, f + 3.5, H, Vector3.DOWN, 3.5, 3.5, 0.1, boards, planks, SKY)
		_add("DimRight%d" % i, Kit.BRICK, x, f + 3.5, 0, Vector3.LEFT, 3.5, H, 0.25, paper, clay, SKY)
	_add("DimNear", Kit.BRICK, x, 2, 0, Vector3.FORWARD, 3.5, H, 0.25, paper, clay, SKY)
	_add("DimFar", Kit.BRICK, W + 0.12, 9, 0, Vector3.BACK, 3.5, H, 0.25, paper, clay, SKY)


func _outside() -> void:
	_box("Ground", Vector3(-0.5, -0.55, -5.5), Vector3(60, 0.5, 60), stone, Vector2(30, 30))
	# footings under the walls, so there is no gap in the floor once a wall is gone
	_box("FootingLeft", Vector3(-W - 0.125, -0.16, -5.5), Vector3(0.25, 0.3, 14), stone)
	_box("FootingRight", Vector3(W + 0.06, -0.16, -5.5), Vector3(0.12, 0.3, 14), stone)


## Walls stand edge to edge, so their outer corners are open. Without these, sunlight leaks in while baking.
func _seal_corners() -> void:
	var tall := 2.9
	for post: Array in [
			[-W - 0.125, END + 0.15, 0.25, 0.3], [W + 0.06, END + 0.15, 0.12, 0.3], [-W - 0.125, START - 0.15, 0.25, 0.3], [W + 0.06, START - 0.15, 0.12, 0.3],
			[FAR_LEFT - 0.125, 0.94, 0.25, 0.12], [FAR_LEFT - 0.125, 8.06, 0.25, 0.12], [FAR_RIGHT + 0.125, 1.875, 0.25, 0.25], [FAR_RIGHT + 0.125, 9.125, 0.25, 0.25]]:
		_box("Corner", Vector3(post[0], tall / 2 - 0.02, -post[1]), Vector3(post[2], tall, post[3]), stone)
	# and along the tops of the walls, beside the ceilings: middle x, middle forward, width, depth
	for beam: Array in [
			[-W - 0.125, 5.5, 0.25, 14.6], [W + 0.06, 5.5, 0.12, 14.6], [0.0, END + 0.15, 3.0, 0.3], [0.0, START - 0.15, 3.0, 0.3],
			[FAR_LEFT - 0.125, 4.5, 0.25, 7.24], [-4.0, 0.94, 4.5, 0.12], [-4.0, 8.06, 4.5, 0.12],
			[FAR_RIGHT + 0.125, 5.5, 0.25, 7.5], [3.37, 1.875, 3.5, 0.25], [3.37, 9.125, 3.5, 0.25]]:
		_box("Beam", Vector3(beam[0], H + 0.06, -beam[1]), Vector3(beam[2], 0.12, beam[3]), planks)


func _props() -> void:
	props = Node3D.new()
	props.name = "Props"
	root.add_child(props)
	var pipe := Surfaces.for_prop(iron, Vector2(0.4, 14))
	_pipe("PipeA", Vector3(W - 0.1, 2.58, 1.5), Vector3(W - 0.1, 2.58, -12.5), 0.05, pipe)
	_pipe("PipeB", Vector3(W - 0.22, 2.62, 1.5), Vector3(W - 0.22, 2.62, -12.5), 0.03, pipe)
	for f in [1.5, 4.5, 8.0, 11.0]:
		_box("Bracket", Vector3(W - 0.13, 2.62, -f), Vector3(0.26, 0.14, 0.05), iron)
	for i in 11:
		_box("Radiator", Vector3(W - 0.09, 0.48, -4.35 - i * 0.1), Vector3(0.12, 0.62, 0.07), iron)
	_box("Board", Vector3(W - 0.02, 1.62, -3.35), Vector3(0.04, 0.65, 0.95), planks)
	for note in [[3.12, 1.68, 0.22, 0.30], [3.45, 1.60, 0.20, 0.28], [3.66, 1.72, 0.15, 0.20]]:
		_box("Note", Vector3(W - 0.044, note[1], -note[0]), Vector3(0.008, note[3], note[2]), plaster)
	_box("FuseBox", Vector3(-W + 0.06, 1.55, -8.9), Vector3(0.12, 0.5, 0.4), iron)
	_box("Crate", Vector3(1.05, 0.28, -9.6), Vector3(0.6, 0.56, 0.6), planks)
	_box("CrateTop", Vector3(1.1, 0.74, -9.55), Vector3(0.42, 0.36, 0.42), planks)
	_box("Table", Vector3(-4.6, 0.4, -7.2), Vector3(0.8, 0.8, 1.4), planks)
	_box("Cupboard", Vector3(3.4, 0.9, -8.7), Vector3(1.2, 1.8, 0.45), planks)
	for side in [[6.22, 0.06], [7.28, 0.06]]:
		_box("DoorFrame", Vector3(W - 0.02, 1.065, -side[0]), Vector3(0.05, 2.13, side[1]), planks)
	_box("DoorTop", Vector3(W - 0.02, 2.16, -6.75), Vector3(0.05, 0.06, 1.12), planks)
	_put("EndFrame", Kit.window_frame(Vector3(-W + 1, 0.75, -END - 0.075), Vector3.BACK, 1.0, 1.5, 2, 0.87, planks, planks))
	_put("SunFrame", Kit.window_frame(Vector3(FAR_LEFT - 0.075, 0.75, -2), Vector3.RIGHT, 3.5, 1.75, 4, 0.95, planks, planks))


func _light() -> void:
	_lamp(Vector3(0, 2.3, -2.7), 0.62)
	_lamp(Vector3(0, 2.3, -8.2), 0.95)
	_lamp(Vector3(3.3, 2.3, -5.5), 0.45)
	# soft greenish fill, as in the concept art
	for f in [0.6, 5.2, 10.4]:
		_static_light("Fill", Vector3(0, 2.45, -f), Color(0.86, 0.95, 0.94), 0.16, 7)
	_static_light("FillSunny", Vector3(-4, 2.3, -5.5), Color(0.88, 0.95, 0.98), 0.5, 7)
	_add_sun()
	_add_sky()

	# daylight from the windows, for guns and people
	_window_glow("WindowGlowEnd", Vector3(0, 1.5, -END + 0.4), 0.55, GLOW_SHADY)
	_window_glow("WindowGlowSunny", Vector3(FAR_LEFT + 0.5, 1.6, -3.75), 0.9, GLOW_SUNNY)

	# one still picture of each room, for the shine on floors and metal
	_shine("Shine", Vector3(0, 1.2, -5.5), Vector3(3.2, 3.2, 14.2), Vector3(0, 0, -2))
	_shine("ShineSunny", Vector3(-4, 1.2, -4.5), Vector3(4.6, 3.2, 7.2), Vector3.ZERO)
	_shine("ShineDim", Vector3(3.37, 1.2, -5.5), Vector3(3.6, 3.2, 7.2), Vector3.ZERO)

	for room: Array in [[-W, W, START, END], [FAR_LEFT, -W - 0.25, START, END], [W + 0.12, FAR_RIGHT, START, END]]:
		_add_probes(Vector3(room[0], 0, -room[3]), Vector3(room[1], 2.75, -room[2]))
	_add_light_map("res://scenes/hallway_static.lmbake")

extends SceneTree
## Run with the Windows editor after importing the project.

var failures := 0

func _initialize() -> void:
	create_timer(90).timeout.connect(quit.bind(1))
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)


func frames(count: int) -> void:
	for i in count:
		await physics_frame


func run() -> void:
	await coverings()
	await furniture()
	await edge_lighting()
	await hallway_decoration()
	for map: String in ["hallway", "hallway_sun", "break_in", "break_in_sun", "apartments", "apartments_sun"]:
		await frames_in_map(map)
	print("Destruction checks ", "passed" if failures == 0 else "failed")
	quit(int(failures > 0))


func add_cover(world: GameWorld, name: String, at: Vector3, wall: bool) -> MeshInstance3D:
	var holder := Node3D.new()
	holder.name = name
	holder.position = at
	if wall:
		holder.add_to_group("hung")
	var mesh := MeshInstance3D.new()
	mesh.name = "Mesh"
	mesh.mesh = BoxMesh.new()
	mesh.mesh.size = Vector3(2, 1.4, 0.01) if wall else Vector3(2, 0.01, 1.4)
	mesh.material_override = load("res://art/furniture/living.tres")
	holder.add_child(mesh)
	world.add_child(holder)
	return mesh


func coverings() -> void:
	var world := GameWorld.new()
	var wall := Kit.panel(Kit.DRYWALL, Vector3(-1, 0, 0), Vector3.BACK, 2, 2, 0.125)
	var floor_panel := Kit.panel(Kit.CONCRETE, Vector3(2, 0, 0.75), Vector3.UP, 2, 1.5, 0.125)
	world.add_child(wall)
	world.add_child(floor_panel)
	var carpet := add_cover(world, "wall_carpet", Vector3(0, 1, 0.015), true)
	var rug := add_cover(world, "rug", Vector3(3, 0.01, 0), false)
	var lamp := load("res://scripts/furniture.gd").make("ceiling_lamp") as RigidBody3D
	lamp.position = Vector3(3, -0.125, 0)
	world.add_child(lamp)
	var manager = load("res://scripts/wall_things.gd").new()
	manager.world = world
	root.add_child(world)
	root.add_child(manager)
	await frames(5)
	check(lamp.freeze, "Ceiling fixture begins attached")
	for cover: MeshInstance3D in [carpet, rug]:
		var surface: ShaderMaterial = cover.material_override
		check(surface.shader.resource_path == "res://shaders/pixel_lit_covering.gdshader", str(cover.get_path()) + " attached to its surface")
		var panel := wall if cover == carpet else floor_panel
		var spots: Array = manager._spots.get(panel, [])
		check(not spots.is_empty(), "Panel owns the covering samples")
		if spots.is_empty():
			continue
		var mask: Image = spots[0].covering.mask
		@warning_ignore("integer_division")
		var pixel := Vector2i(mask.get_width() / 2, mask.get_height() / 2)
		check(mask.get_pixelv(pixel).r > 0.9, "Covering begins supported")
		var at := Vector3(0, 1, 0) if cover == carpet else Vector3(3, 0, 0)
		world.blast(panel, at, false)
		await frames(3)
		check(mask.get_pixelv(pixel).r < 0.1, "The portion over the hole was clipped")
		check(mask.get_pixel(0, 0).r > 0.9 and cover.visible, "Supported corner remained visible")
		if cover == rug:
			check(not lamp.freeze, "Ceiling fixture came loose below the opening")
		world.wreck(panel)
		await frames(3)
		check(not cover.visible, "Covering disappears after losing its last support")
	manager.queue_free()
	world.queue_free()
	await frames(2)


func furniture() -> void:
	var world := GameWorld.new()
	var props = load("res://scripts/props.gd").new()
	props.world = world
	var table := load("res://scripts/furniture.gd").make("dining_table") as RigidBody3D
	table.freeze = true
	var blast_panel := Kit.panel(Kit.DRYWALL, Vector3(-1, 0, -0.6), Vector3.BACK, 2, 2, 0.125)
	world.add_child(blast_panel)
	world.add_child(table)
	world.add_child(props)
	root.add_child(world)
	await frames(4)
	check(props.state_of(table) != null, "Furniture adopted")
	var weak = props.state_of(table)
	var parts: int = weak.parts.size() if weak else 0
	check(parts > 1, "Dining table has authored fragments")
	world.blast(blast_panel, Vector3(0, 0.6, -0.6), true)
	await frames(4)
	check(not is_instance_valid(table), "Charged furniture broke apart")
	check(props.pieces() >= 2, "Blast spawned multiple furniture pieces")
	world.queue_free()
	await frames(2)


func edge_lighting() -> void:
	var world: GameWorld = load("res://scenes/hallway.tscn").instantiate()
	root.add_child(world)
	await frames(3)
	var panel: BreakablePanel = world.get_node("Drywall1")
	var mesh := panel.mesh
	var hint := mesh.lightmap_size_hint
	world.blast(panel, panel.to_global(Vector3(0.25, 1.2, 0)), false)
	await frames(3)
	check(panel.hole_area() > 0 and panel.mesh == mesh, "Breach updates the baked mesh in place")
	check(mesh.lightmap_size_hint == hint and mesh.get_surface_count() == 2, "Breach keeps the original face charts")
	var skin := mesh.surface_get_arrays(0)
	var edge := mesh.surface_get_arrays(1)
	for color: Color in skin[Mesh.ARRAY_COLOR]:
		if color.b != 0:
			check(false, "Undamaged skin opted into edge lighting")
			break
	for i in edge[Mesh.ARRAY_COLOR].size():
		var uv: Vector2 = edge[Mesh.ARRAY_TEX_UV2][i]
		var color: Color = edge[Mesh.ARRAY_COLOR][i]
		if color.b < 0.99 or uv.x < 0 or uv.x > 0.5:
			check(false, "Exposed edge cannot sample both baked charts")
			break
	world.queue_free()
	await frames(2)


func hallway_decoration() -> void:
	var world: GameWorld = load("res://scenes/hallway.tscn").instantiate()
	var manager = load("res://scripts/wall_things.gd").new()
	manager.world = world
	root.add_child(world)
	root.add_child(manager)
	await frames(5)
	var note: StaticBody3D = world.get_node("Props/Note")
	var board: StaticBody3D = world.get_node("Props/Board")
	var rid: int = note.get_node("Shape").get_meta("box")
	world.wreck(world.get_node("Drywall1"))
	await frames(3)
	check(not is_instance_valid(note) and not is_instance_valid(board), "Hallway notice board and notes lose their wall mount")
	check(world.box_kind(rid) == 0, "Destroyed note no longer blocks bullets")
	manager.queue_free()
	world.queue_free()
	await frames(2)


func frames_in_map(map: String) -> void:
	var world: GameWorld = load("res://scenes/" + map + ".tscn").instantiate()
	root.add_child(world)
	await frames(3)
	var registered: Dictionary = world.get("frames")
	check(not registered.is_empty(), map + " frame registration")
	if registered.is_empty():
		world.queue_free()
		await frames(2)
		return
	var leaf: BreakablePanel = registered.keys()[0]
	var trim: Node3D = registered[leaf][0]
	var shape: CollisionShape3D
	if trim is StaticBody3D:
		shape = trim.get_node("Shape")
	else:
		shape = trim.find_children("*", "CollisionShape3D", true, false)[0]
	var from: Vector3 = shape.global_position + shape.global_basis.z * (shape.shape.size.z / 2 + 0.01)
	var to := shape.global_position - shape.global_basis.z * 0.005
	var ray := PhysicsRayQueryParameters3D.create(from, to)
	var space := world.get_world_3d().direct_space_state
	var body := shape.get_parent() as StaticBody3D
	var rid := body.get_rid()
	check(space.intersect_ray(ray).get("rid") == rid, map + " frame collision")
	world.blast(leaf, leaf.to_global(Vector3(0.5, 1, 0)), true)
	await frames(3)
	for i in 10: # wall meshes are redrawn on later frames
		await process_frame
	check(not is_instance_valid(trim), map + " frame removed")
	check(leaf.mesh.get_surface_count() == 0, map + " unsupported leaf removed")
	check(space.intersect_ray(ray).get("rid") != rid, map + " frame collision removed")
	world.queue_free()
	await frames(2)

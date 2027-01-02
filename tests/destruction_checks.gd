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
	await wall_fragments()
	await coverings()
	await furniture()
	await edge_lighting()
	for map: String in ["break_in", "break_in_sun"]:
		await corner_posts(map)
	await hallway_decoration()
	await doors()
	for map: String in ["hallway", "hallway_sun", "break_in", "break_in_sun", "apartments", "apartments_sun"]:
		await frames_in_map(map)
	print("Destruction checks ", "passed" if failures == 0 else "failed")
	quit(int(failures > 0))


func wall_fragments() -> void:
	var world := GameWorld.new()
	var panel := Kit.panel(Kit.WOOD, Vector3.ZERO, Vector3.BACK, 2, 2, 0.0625)
	var debris = load("res://scripts/debris.gd").new()
	debris.world = world
	var impacts = load("res://scripts/impacts.gd").new()
	impacts.world = world
	impacts.debris = debris
	world.add_child(panel)
	world.add_child(debris)
	world.add_child(impacts)
	root.add_child(world)
	var guest := GameWorld.new()
	var twin := Kit.panel(Kit.WOOD, Vector3(20, 0, 0), Vector3.BACK, 2, 2, 0.0625)
	guest.add_child(twin)
	root.add_child(guest)
	world.lead()
	guest.follow()
	var drop_batches: Array[PackedVector3Array] = []
	world.panel_fragments.connect(func(_panel: BreakablePanel, _pieces: PackedVector3Array, drops: PackedVector3Array, _blast: bool) -> void:
		if not drops.is_empty():
			drop_batches.append(drops))
	var shoot := func(c: int, r: int) -> void:
		var at := Vector3((c + 0.5) / 16.0, (r + 0.5) / 16.0, 0)
		world.strike(panel, panel.to_global(at), -panel.global_basis.z, 140.0)
	for i in range(6, 21):
		shoot.call(i, 6)
		shoot.call(6, i)
		shoot.call(20, i)
		if i < 12 or i > 15:
			shoot.call(i, 20)
	await frames(2)
	check(drop_batches.is_empty(), "Wood island stays while still attached")
	var ray := PhysicsRayQueryParameters3D.create(Vector3(0.8, 0.8, 0.2), Vector3(0.8, 0.8, -0.2))
	var space := world.get_world_3d().direct_space_state
	check(space.intersect_ray(ray).get("collider") == panel, "Attached wood still blocks the opening")
	for c in range(12, 16):
		shoot.call(c, 20)
	await frames(2)
	check(drop_batches.size() == 1, "Cutting the connection drops the interior wood section")
	check(space.intersect_ray(ray).is_empty(), "Detached wood no longer blocks the opening")
	guest.apply_changes(world.take_changes())
	await frames(2)
	check(world.solid_tiles(panel) == guest.solid_tiles(twin), "Host and guest drop the same wall cells")
	if not drop_batches.is_empty():
		check(drop_batches[0].size() > 100, "Collapse emits the unsupported section, not just the last shot")
	var long_piece: RigidBody3D
	for body in debris._fragments:
		var mesh: MeshInstance3D = body.get_child(0)
		var bounds := mesh.mesh.get_aabb().size
		if bounds.x > 0.4 and bounds.x > bounds.y * 3 and (not long_piece or body.global_position.y > long_piece.global_position.y):
			long_piece = body
	check(long_piece != null, "The wood section splits into long 3D planks")
	if long_piece:
		var height := long_piece.global_position.y
		await frames(18)
		check(long_piece.global_position.y < height - 0.2, "Loose wood tumbles downward under gravity")
	world.queue_free()
	guest.queue_free()
	await frames(2)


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
		world.repair(panel)
		check(cover.visible and mask.get_pixelv(pixel).r > 0.9, "Covering comes back with a repaired panel")
		world.blast(panel, at, true)
		await frames(3)
		check(mask.get_pixelv(pixel).r < 0.1, "A covering that came back can be clipped again")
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
	for i in 10: # the mesh follows on a later frame
		await process_frame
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


func corner_posts(map: String) -> void:
	var world: GameWorld = load("res://scenes/" + map + ".tscn").instantiate()
	world.dice = 5
	var guest: GameWorld = load("res://scenes/" + map + ".tscn").instantiate()
	guest.dice = 5
	guest.position.x = 500
	root.add_child(world)
	root.add_child(guest)
	world.lead()
	guest.follow()
	await frames(3)
	var tried := 0
	for post: BreakablePanel in world.get_node("Posts").get_children():
		if post.thickness < 0.1 or post.columns < 3 or tried == 8:
			continue
		tried += 1
		var twin: BreakablePanel = guest.get_node("Posts/" + String(post.name))
		var label := map + " " + post.name
		var skins := post.get_children().filter(func(child: Node) -> bool: return child is MeshInstance3D)
		var whole := skins.map(func(skin: MeshInstance3D) -> Mesh: return skin.mesh)
		var looks := skins.map(func(skin: MeshInstance3D) -> Array: return [skin.material_override, skin.get_instance_shader_parameter("baked_rect"), skin.get_instance_shader_parameter("baked_slice")])
		world.blast(post, post.to_global(Vector3(post.columns * 0.0625, 1.5, 0)), false)
		await frames(2)
		guest.apply_changes(world.take_changes())
		await frames(2)
		for i in 10:
			await process_frame
		check(post.hole_area() > 0 and post.mesh.get_surface_count() == 1, label + " shows its broken edges")
		for i in skins.size():
			var skin: MeshInstance3D = skins[i]
			check(skin.is_visible_in_tree() and skin.mesh != whole[i], label + " keeps what is left of " + skin.name)
			if skin.mesh.get_surface_count() != 1:
				check(false, label + " lost all of " + skin.name)
				continue
			if skin.name != "Lid":
				check(_area(skin.mesh) < _area(whole[i]) - 0.01, label + " has a hole in " + skin.name)
				check(_same_picture(skin.mesh, whole[i]), label + " moved the texture or the light of " + skin.name)
			var other: MeshInstance3D = twin.get_node(NodePath(skin.name))
			check(other.mesh.get_surface_count() == 1 and is_equal_approx(_area(other.mesh), _area(skin.mesh)), label + " looks the same for guests")
		world.wreck(post)
		await frames(2)
		for i in 10:
			await process_frame
		check(skins.all(func(skin: MeshInstance3D) -> bool: return not skin.is_visible_in_tree() or skin.mesh.get_surface_count() == 0), label + " is gone")
		guest.apply_changes(world.take_changes())
		await frames(2)
		for place: GameWorld in [world, guest]: # the blast reached its neighbors too
			for other: BreakablePanel in place.get_node("Posts").get_children():
				if other.hole_area() > 0:
					place.repair(other)
		check(post.mesh.get_surface_count() == 0, label + " has no broken edges after its repair")
		for i in skins.size():
			var skin: MeshInstance3D = skins[i]
			check(skin.is_visible_in_tree() and skin.mesh == whole[i], label + " gets back " + skin.name)
			check(looks[i] == [skin.material_override, skin.get_instance_shader_parameter("baked_rect"), skin.get_instance_shader_parameter("baked_slice")], label + " keeps the light of " + skin.name)
	check(tried == 8, map + " has corner posts")
	world.queue_free()
	guest.queue_free()
	await frames(2)


func _area(mesh: Mesh) -> float:
	var faces := mesh.get_faces()
	var sum := 0.0
	for i in range(0, faces.size(), 3):
		sum += (faces[i + 1] - faces[i]).cross(faces[i + 2] - faces[i]).length() / 2
	return sum


## Whether every spot of a worn skin has the place in the picture and in the baked light that it had on the whole one.
func _same_picture(worn: Mesh, whole: Mesh) -> bool:
	var now := worn.surface_get_arrays(0)
	var then := whole.surface_get_arrays(0)
	var index: PackedInt32Array = then[Mesh.ARRAY_INDEX]
	for i in now[Mesh.ARRAY_VERTEX].size():
		var at: Vector3 = now[Mesh.ARRAY_VERTEX][i]
		var found := false
		for k in range(0, index.size(), 3):
			var a: Vector3 = then[Mesh.ARRAY_VERTEX][index[k]]
			var u: Vector3 = then[Mesh.ARRAY_VERTEX][index[k + 1]] - a
			var v: Vector3 = then[Mesh.ARRAY_VERTEX][index[k + 2]] - a
			var normal := u.cross(v).normalized()
			if absf(normal.dot(at - a)) > 0.12: # dents lie behind it
				continue
			var s := (at - a).cross(v).dot(normal) / u.cross(v).dot(normal)
			var t := u.cross(at - a).dot(normal) / u.cross(v).dot(normal)
			var same := true
			for part: Array in [[Mesh.ARRAY_TEX_UV, 0.01], [Mesh.ARRAY_TEX_UV2, 0.01]]:
				var p: Vector2 = then[part[0]][index[k]]
				var q: Vector2 = then[part[0]][index[k + 1]] - p
				var r: Vector2 = then[part[0]][index[k + 2]] - p
				same = same and (p + q * s + r * t).distance_to(now[part[0]][i]) < part[1]
			if same:
				found = true
				break
		if not found:
			return false
	return true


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


## A double door and a glass door: handles that mirror each other, and leaves that go whole at 20 percent, without planks.
func doors() -> void:
	var world := GameWorld.new()
	var props = load("res://scripts/props.gd").new()
	props.world = world
	var doors = load("res://scripts/doors.gd").new()
	doors.world = world
	doors.props = props
	var leaves: Array[BreakablePanel] = [Kit.panel(Kit.WOOD, Vector3(0, 0, 0), Vector3.BACK, 1.0, 2.125, 0.06),
			Kit.panel(Kit.WOOD, Vector3(1, 0, 0), Vector3.BACK, 1.0, 2.125, 0.06),
			Kit.glass_door(Vector3(3, 0, 0), Vector3.BACK, 1), Kit.glass_door(Vector3(4, 0, 0), Vector3.BACK, 2)]
	leaves[0].hinge = 1
	leaves[1].hinge = 2
	for leaf in leaves:
		world.add_child(leaf)
	world.add_child(props)
	world.add_child(doors)
	root.add_child(world)
	await frames(4)
	for pair: Array in [[leaves[0], leaves[1]], [leaves[2], leaves[3]]]:
		var width: float = pair[0].columns * Kit.PIECE[pair[0].panel_material]
		for face in 2:
			var boxes: Array[AABB] = []
			for leaf: BreakablePanel in pair:
				var mesh: MeshInstance3D = doors._handles[leaf][face].get_node("Mesh")
				boxes.append(leaf.global_transform.affine_inverse() * mesh.global_transform * mesh.get_aabb())
			var label := "%s handles, face %d" % [pair[0].panel_material, face]
			check(absf(boxes[0].position.x - (width - boxes[1].end.x)) < 0.001 and absf(boxes[0].end.x - (width - boxes[1].position.x)) < 0.001, label + " mirror each other")
			check(absf(boxes[0].position.y - boxes[1].position.y) < 0.001 and absf(boxes[0].position.z - boxes[1].position.z) < 0.001, label + " at one height")
			# the plate is by the edge that opens, the lever reaches from it towards the hinges
			check(absf(width - boxes[0].end.x - 0.059) < 0.002 and boxes[0].get_center().x < width - doors.HANDLE_FROM_EDGE, label + " point to the hinges")
	for leaf: BreakablePanel in [leaves[0], leaves[2]]:
		var area := Kit.solid_area(leaf)
		var most := 0.0
		for i in 400:
			if leaf.hole_area() >= area - 0.001:
				break
			most = leaf.hole_area() / area
			world.strike(leaf, leaf.to_global(Vector3(0.1 + 0.08 * (i * 7 % 11), 0.2 + 0.13 * (i * 5 % 13), 0)), Vector3.FORWARD, 900)
			await frames(1)
		await frames(3)
		check(leaf.hole_area() >= area - 0.001 and most < 0.2 and most > 0.05, "Door %d went whole, after %.2f gone" % [leaf.panel_material, most])
		check(doors.handles(leaf) == 0 and props.pieces() == 0, "Door %d left no handle and no planks" % leaf.panel_material)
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

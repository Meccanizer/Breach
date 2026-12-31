extends SceneTree
## godot --headless --path game --script ../tests/slab_checks.gd
## Probe each insert with the actual collision space, native sight trace and render mesh.

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func run() -> void:
	for map in ["break_in", "apartments", "hallway"]:
		await audit(map, false)
		await audit(map, true)
	print("Slab checks ", "passed" if not failures else "failed")
	quit(int(failures > 0))


func audit(map: String, sun: bool) -> void:
	var scene := map + ("_sun" if sun else "")
	var world: GameWorld = load("res://scenes/" + scene + ".tscn").instantiate()
	if map == "break_in":
		var bake := scene if sun else "break_in_static"
		var light: LightmapGI = world.get_node("LightmapGI")
		var users: Array = load("res://scenes/" + bake + ".lmbake").get("user_data")
		var lit := {}
		for i in range(0, users.size(), 4):
			var mesh := light.get_node_or_null(users[i])
			check(mesh != null, bake + " missing mesh " + str(users[i]))
			if mesh and mesh.has_meta("bay"):
				lit[mesh] = true
		check(lit.size() == 57, bake + " shared panels in lightmap")
	# Chairs, lamps etc. can stand on the test point. Check the actual building in isolation.
	for node in world.find_children("*", "RigidBody3D", true, false):
		if is_instance_valid(node):
			node.collision_layer = 0
	var camera := Camera3D.new()
	world.add_child(camera)
	root.add_child(world)
	await physics_frame
	await physics_frame
	var space := world.get_world_3d().direct_space_state
	var targets := []
	var ground := []
	var levels := {}
	for panel: BreakablePanel in world.find_children("*", "BreakablePanel", true, false):
		if absf(panel.global_basis.z.y) < 0.99 or panel.panel_material == Kit.GLASS:
			continue
		var normal := panel.global_basis.z
		var at := panel.to_global(Vector3(panel.columns, panel.rows, 0) * (0.5 * Kit.PIECE[panel.panel_material]))
		# Some roof panel centres sit on partition walls in the room below.
		if map == "apartments":
			at += panel.global_basis.y * 0.25
		var top := at + normal * 0.01
		var bottom := at - normal * (panel.thickness + 0.01)
		# A shallow ground covering has permanent backing at its lower face.
		var backed := map in ["apartments", "hallway"] and is_zero_approx(at.y)
		if backed:
			ground.append(at)
			world.blast(panel, at, true)
			continue
		var name := str(panel.get_path())
		var key := roundi(at.y * 100)
		levels[key] = levels.get(key, 0) + 1
		var ray := PhysicsRayQueryParameters3D.create(top, bottom, 1)
		var reverse := PhysicsRayQueryParameters3D.create(bottom, top, 1)
		check(space.intersect_ray(ray).get("collider") == panel, name + " top")
		check(space.intersect_ray(reverse).get("collider") == panel, name + " underside")
		check(not world.is_clear(top, bottom), name + " solid before blast")
		targets.append([panel, ray, reverse, name])
		var side := targets.size() % 2
		world.blast(panel, at - normal * panel.thickness * side, targets.size() % 4 < 2)
	await physics_frame
	await physics_frame
	for target in targets:
		var panel: BreakablePanel = target[0]
		var ray: PhysicsRayQueryParameters3D = target[1]
		var label: String = target[3]
		check(panel.hole_area() > 0, label + " opened")
		check(world.is_clear(ray.from, ray.to) and world.is_clear(ray.to, ray.from), label + " native sight")
		check(space.intersect_ray(ray).is_empty() and space.intersect_ray(target[2]).is_empty(), label + " residual collision")
		var triangles := TriangleMesh.new()
		if panel.mesh.get_surface_count() and triangles.create_from_faces(panel.mesh.get_faces()):
			check(triangles.intersect_segment(panel.to_local(ray.from), panel.to_local(ray.to)).is_empty(), label + " render mesh")
	print(scene, " shared panels by elevation (cm) ", levels)
	if map == "break_in":
		check(levels.get(0) == 9 and levels.get(355) == 48, "House coverage")
		for spot: Vector3 in [Vector3(5, -3.2, -11), Vector3(16, -3.2, -11), Vector3(4, 0, -4), Vector3(5, 6.975, -4), Vector3(2.875, 0, -10.5)]:
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(spot + Vector3.UP * 0.05, spot + Vector3.DOWN * 0.3, 1))
			check(hit.get("collider") is StaticBody3D, "Protected boundary or bearing at " + str(spot))
	else:
		check(levels == ({305: 39, 580: 28, 885: 4} if map == "apartments" else {275: 8}), map + " coverage")
		check(not ground.is_empty(), map + " ground covering")
		for point: Vector3 in ground:
			var ray := PhysicsRayQueryParameters3D.create(point + Vector3.UP * 0.05, point + Vector3.DOWN * 0.6, 1)
			check(space.intersect_ray(ray).get("collider") is StaticBody3D, map + " ground under " + str(point))
			check(not world.is_clear(ray.from, ray.to), map + " solid backing under " + str(point))
	world.queue_free()
	await process_frame
	await process_frame

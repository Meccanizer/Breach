extends SceneTree
## What stands in the shade stays out of the sun's shadow maps until a hole lets the sun in or it is moved.
##   godot --headless --path game --script ../tests/sun_shade_checks.gd

var failures := 0


func _initialize() -> void:
	create_timer(50.0).timeout.connect(quit.bind(1))
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	print("ok    " if ok else "FAIL  ", message)
	if not ok:
		failures += 1


func thing_at(world: Node3D, at: Vector3) -> MeshInstance3D:
	var thing := MeshInstance3D.new()
	thing.mesh = BoxMesh.new()
	thing.mesh.size = Vector3.ONE * 0.4
	thing.position = at
	world.add_child(thing)
	return thing


func run() -> void:
	var Shade = load("res://scripts/sun_shade.gd")
	var world := GameWorld.new()
	var sun := DirectionalLight3D.new() # shines along -z
	world.add_child(sun)
	# a wall of 4 x 3 m at z = 0, the sun on its front
	var wall: BreakablePanel = load("res://scripts/kit.gd").panel(2, Vector3.ZERO, Vector3.BACK, 4.0, 3.0, 0.2, null, null)
	world.add_child(wall)
	root.add_child(world) # it counts its walls now
	var sunny := thing_at(world, Vector3(2, 1.5, 1))
	var dark := thing_at(world, Vector3(1.5, 1.5, -2))
	var aside := thing_at(world, Vector3(3, 1.5, -2))
	var carried := thing_at(world, Vector3(3, 0.5, -2))
	carried.layers |= 1 << 9
	var shade = Shade.new()
	shade.world = world
	shade.sun = sun
	world.add_child(shade)
	for i in 8:
		await physics_frame
	var casts := func(thing: GeometryInstance3D) -> bool: return thing.layers & sun.shadow_caster_mask != 0
	check(casts.call(sunny), "what the sun shines on throws a shadow")
	check(casts.call(wall), "so does the wall")
	check(not casts.call(dark) and not casts.call(aside) and not casts.call(carried), "what is behind the wall doesn't")
	check(dark.layers & 0xFFFFFFFF != 0 and carried.layers & 1 << 9 != 0, "but is still drawn and lit")
	world.strike(wall, Vector3(1.5, 1.5, 0), Vector3.FORWARD, 100000.0)
	for i in 20:
		await physics_frame
		await process_frame
	check(wall.hole_area() > 0.0, "the wall has a hole")
	check(casts.call(dark), "what the sun reaches through it throws a shadow")
	check(not casts.call(aside), "what is beside that doesn't")
	carried.position.x = 9
	for i in 10:
		await process_frame
	check(casts.call(carried), "what is carried off throws a shadow again")
	check(shade.shaded() == 1 and shade.is_done(), "one thing is left in the shade")
	print("%d failures" % failures)
	quit(mini(failures, 1))

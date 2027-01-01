extends SceneTree
## godot --headless --path game --script ../tests/projectile_presentation_checks.gd

var failures := 0


func _initialize() -> void:
	create_timer(15.0).timeout.connect(quit.bind(1))
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func run() -> void:
	var world := GameWorld.new()
	root.add_child(world)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.make_current()
	var bullets = load("res://scripts/bullet_view.gd").new()
	bullets.world = world
	root.add_child(bullets)
	var particles = load("res://scripts/particles.gd").new()
	particles.world = world
	root.add_child(particles)
	var gore = load("res://scripts/gore.gd").new()
	gore.particles = particles
	root.add_child(gore)
	await physics_frame

	var muzzle := Vector3(0, 1.5, -1)
	world.fire(2, muzzle, Vector3.FORWARD, 0.0, 7, 0)
	await physics_frame
	await physics_frame
	await process_frame
	bullets._process(0.0)
	var ids := world.bullet_ids()
	check(ids.size() == 1 and bullets.drawn() == 1, "Live core projectile has one model")
	if ids.size() == 1 and bullets.drawn() == 1:
		var shot = bullets._shots[ids[0]]
		var pose: Transform3D = bullets._cores.multimesh.get_instance_transform(0)
		var trail: Array = bullets.trails()[0]
		var expected: Vector3 = shot.from.lerp(shot.to, Engine.get_physics_interpolation_fraction())
		check(shot.to.is_equal_approx(world.bullet_positions()[0]), "Visual updates use the core position")
		check(trail[1].is_equal_approx(expected), "Wake head follows the simulated segment")
		var along: Vector3 = shot.from.direction_to(shot.to)
		var start: Vector3 = trail[0]
		check(((expected - start).cross(along)).length() < 0.001, "Wake points along its simulated step")
		if DisplayServer.get_name() != "headless":
			check(pose.origin.is_equal_approx(expected), "Slug nose follows the simulated segment")
			check((-pose.basis.z.normalized()).is_equal_approx(along), "Slug points along its simulated step")
		check(trail[0].distance_to(trail[1]) <= bullets.TRAIL + 0.001, "Wake stays short")
	var wake: PackedVector3Array = bullets._tails.multimesh.mesh.get_faces()
	check(wake.size() == 36, "Wake is a six-sided mesh")
	check(bullets._cores.multimesh.mesh.get_aabb().size.z > 5.0, "Slug has a pointed nose and body")

	var spark_count: int = particles.count_of(particles.SPARK)
	var drop_count: int = particles.count_of(particles.DROP)
	gore.hit(null, 1, 20.0, muzzle, Vector3.FORWARD, true, 2, false)
	var light: int = particles.count_of(particles.DROP) - drop_count
	drop_count += light
	gore.hit(null, 1, 65.0, muzzle, Vector3.FORWARD, false, 2, false)
	check(light > 0 and particles.count_of(particles.DROP) - drop_count > light, "Droplet count scales with damage")
	check(particles.count_of(particles.SPARK) == spark_count and particles.count_of(particles.MIST) == 0, "Player bullet hits emit droplets only, including armored hits")
	particles.hit(muzzle, Vector3.BACK, Kit.CONCRETE)
	check(particles.count_of(particles.SPARK) > spark_count, "Concrete keeps its sparks")
	print("Projectile presentation checks ", "failed" if failures else "passed")
	quit(int(failures > 0))

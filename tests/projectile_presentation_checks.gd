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
		var drawn_radius: float = load("res://scripts/retro_view.gd").visual_radius(bullets.RADIUS, camera.global_position.distance_to(expected), camera.fov)
		check(trail[0].distance_to(trail[1]) <= maxf(maxf(bullets.TRAIL, shot.from.distance_to(shot.to) * bullets.STREAK), drawn_radius * bullets.LONG) + 0.001, "Wake stays short")
		check(trail[0].distance_to(trail[1]) <= shot.start.distance_to(expected) + 0.001, "Wake does not reach behind the start")
	var wake: PackedVector3Array = bullets._tails.multimesh.mesh.get_faces()
	check(wake.size() == 36, "Wake is a six-sided mesh")
	var slug: AABB = bullets._cores.multimesh.mesh.get_aabb()
	check(slug.position.z == 0.0 and slug.size.z > 2.5 * slug.size.x, "Slug is slim, with its nose at the simulated point")
	var retro = load("res://scripts/retro_view.gd")
	var near: float = retro.visual_radius(bullets.RADIUS, 0.5, 75.0)
	var far: float = retro.visual_radius(bullets.RADIUS, 50.0, 75.0)
	check(is_equal_approx(near, bullets.RADIUS) and far > retro.visual_radius(bullets.RADIUS, 10.0, 75.0), "Far bullets are drawn larger")

	world.set_process(false)
	world.set_physics_process(false)
	bullets._shots.clear()
	bullets._clock = 10.0
	bullets._flown = [[muzzle, muzzle + Vector3.FORWARD, 0.01, bullets._clock, bullets.COLOR]]
	bullets._process(0.1)
	check(bullets.drawn() == 0 and bullets._tails.multimesh.visible_instance_count == 1, "The trail stays when the bullet is gone")
	bullets._process(bullets.LINGER)
	check(bullets._tails.multimesh.visible_instance_count == 0, "And fades away")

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

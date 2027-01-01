extends SceneTree
## godot --headless --path game --script ../tests/sound_load_checks.gd
## However many sounds begin, only so many paths are looked along per tick, and those left out get their turn soon after.

var failed := 0


func _initialize() -> void:
	create_timer(30.0).timeout.connect(quit.bind(1))
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failed += 1
		push_error(message)


func run() -> void:
	seed(7)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.position = Vector3(0, 1.6, 4)
	var world := GameWorld.new()
	var wall := Kit.panel(Kit.DRYWALL, Vector3(-3, 0, 0), Vector3.BACK, 6, 3, 0.1)
	world.add_child(wall)
	root.add_child(world)
	var sounds = load("res://scripts/sounds.gd").new()
	sounds.quiet_ambience = true
	sounds.world = world
	root.add_child(sounds)
	for i in 3:
		await physics_frame
	check(sounds._listens, "listens")
	sounds.set_physics_process(false) # ticks by hand from here on
	sounds.set_process(false)

	sounds._physics_process(1.0 / 60.0)
	var spot := Vector3(0, 1.5, -2)
	for name: String in ["shot_rifle", "tail_in_rifle", "hit_wood", "ricochet"]:
		sounds.at(name, spot)
	check(sounds.PATHS - sounds._paths_left == 1, "sounds of one place share one path")

	var most := 0
	var names: Array = sounds.ABOUT.keys().filter(func(name: String) -> bool: return name.begins_with("hit_") or name.begins_with("break_") or name.begins_with("bump_"))
	for tick in 60:
		sounds._physics_process(1.0 / 60.0)
		check(sounds._paths_left >= sounds.PATHS_NEW, "some are kept for new sounds")
		for i in 40:
			sounds.at(names[i % names.size()], Vector3(randf_range(-2.5, 2.5), randf_range(0.5, 2.5), randf_range(-4, -1)))
		check(sounds._paths_left >= 0, "never more than there are")
		most = maxi(most, sounds._path_ends.size())
	check(most == sounds.PATHS, "the limit is reached: %d" % most)
	check(sounds.count() > 20, "many at once: %d" % sounds.count())

	# What began without a path of its own hears the truth soon.
	for i in sounds.PATH_TICKS:
		sounds._physics_process(1.0 / 60.0)
	for voice in sounds._voices:
		if voice.player.playing:
			check(not voice.asks or sounds._tick % sounds.PATH_TICKS == sounds._voices.find(voice) % sounds.PATH_TICKS, "nobody waits for long")
			check(is_equal_approx(voice.target_obstruction, 1.0 - sounds.openness(camera.position, voice.player.global_position)), "the right path")

	# Between two ticks nothing has to be done again for frames.
	var told := [0]
	sounds.spatial_sample.connect(func(_at: Vector3, _closed: float) -> void: told[0] += 1)
	for i in 5:
		sounds._process(0.004)
	check(told[0] <= sounds.VOICES + sounds.LOOPS, "voices are set once per tick: %d" % told[0])
	sounds.hush()
	sounds.queue_free()
	world.queue_free()
	await create_timer(0.1).timeout
	print("Sound load checks: most paths in a tick %d, failed %d" % [most, failed])
	quit(mini(failed, 1))

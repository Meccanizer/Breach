extends SceneTree
## godot --path game --script ../tests/spatial_audio_checks.gd
## Use an empty XDG_DATA_HOME to avoid saved volume settings in the capture.
## Add -- --wav=/absolute/path.wav to save the stereo samples in the order logged.

var capture := AudioEffectCapture.new()
var baseline := "--baseline" in OS.get_cmdline_user_args()
var peaks := {}
var energy := {}
var sounds
var recording_path := ""
var recording := PackedByteArray()


func _initialize() -> void:
	create_timer(45.0).timeout.connect(quit.bind(1))
	run.call_deferred()


func run() -> void:
	root.audio_listener_enable_3d = true
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--wav="):
			recording_path = arg.trim_prefix("--wav=")
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.position = Vector3(0, 1.6, 0)
	sounds = load("res://scripts/sounds.gd").new()
	sounds.quiet_ambience = true
	root.add_child(sounds)
	AudioServer.add_bus_effect(0, capture)
	await create_timer(0.1).timeout
	for d: int in [1, 3, 8, 15]:
		for side: String in ["left", "right", "front", "rear", "above", "below"]:
			var foot := Vector3(0, 0, -d)
			match side:
				"left": foot = Vector3(-d, 0, 0)
				"right": foot = Vector3(d, 0, 0)
				"rear": foot.z = d
				"above": foot.y = 3.55
				"below": foot.y = -3.55
			await sample(side + str(d), foot)
	await sample("run", Vector3(0, 0, -3), "run")
	await sample("crouch", Vector3(0, 0, -3), "crouch")
	await sample("carpet", Vector3(0, 0, -3), "walk", "carpet")
	await sample("self", Vector3.ZERO)
	camera.rotation.y = PI
	await sample("turned", Vector3(3, 0, 0))
	camera.rotation.y = 0
	var world := GameWorld.new()
	var door := Kit.panel(Kit.WOOD, Vector3(-0.5, 0, -1.5), Vector3.BACK, 1, 2.125, 0.05)
	door.hinge = 1
	world.add_child(door)
	var masonry := Kit.panel(Kit.BRICK, Vector3(8, 0, -1.5), Vector3.BACK, 4, 3, 0.15)
	world.add_child(masonry)
	root.add_child(world)
	world.add_box(AABB(Vector3(-6, -1, -1.55), Vector3(5.5, 5, 0.1)))
	world.add_box(AABB(Vector3(0.5, -1, -1.55), Vector3(5.5, 5, 0.1)))
	world.add_box(AABB(Vector3(-0.5, 2.125, -1.55), Vector3(1.0, 1.875, 0.1)))
	sounds.world = world
	await physics_frame
	var muzzle := Vector3(0, 1.6, -3)
	if not baseline:
		assert(is_zero_approx(sounds.openness(camera.position, muzzle)))
	await sample("closed", Vector3(0, 0, -3))
	await sample("rifle_closed", muzzle)
	if baseline:
		world.blast(door, Vector3(0, 0.85, -1.5), true)
	else:
		check_breach_transition(world, door, muzzle)
	await physics_frame
	if not baseline:
		assert(is_equal_approx(sounds.openness(camera.position, muzzle), 1.0))
		var offset := Vector3.RIGHT * 0.64
		var nearby: float = sounds.openness(camera.position + offset, muzzle + offset)
		assert(nearby > 0.0 and nearby < 1.0)
		var wall_ear := camera.position + Vector3.RIGHT * 10.0
		var wall_source := muzzle + Vector3.RIGHT * 10.0
		assert(is_zero_approx(sounds.openness(wall_ear, wall_source)))
		world.blast(masonry, wall_ear.lerp(wall_source, 0.5), false)
		assert(is_equal_approx(sounds.openness(wall_ear, wall_source), 1.0))
	await sample("breach", Vector3(0, 0, -3))
	await sample("rifle_breach", muzzle)
	world.add_box(AABB(Vector3(-6, 3.35, -6), Vector3(12, 0.2, 12)))
	world.add_box(AABB(Vector3(-6, -0.2, -6), Vector3(12, 0.2, 12)))
	await sample("upstairs", Vector3(3, 3.55, 0))
	await sample("downstairs", Vector3(3, -3.55, 0))
	await sample("same_floor", Vector3(3, 0, 0))
	sounds.world = null
	for d: int in [8, 24, 33, 42, 80]:
		await sample("rifle" + str(d), Vector3(0, 1.6, -d))
	await sample("combat", Vector3(-3, 0, 0))
	if not baseline:
		assert(peaks.front1.x > peaks.front3.x and peaks.front3.x > peaks.front8.x and peaks.front8.x > peaks.front15.x)
		assert(peaks.left3.x > peaks.left3.y * 2 and peaks.right3.y > peaks.right3.x * 2)
		assert(peaks.turned.x > peaks.turned.y)
		assert(peaks.front3.x > peaks.rear3.x and peaks.above3.x > peaks.below3.x)
		assert(peaks.run.x > peaks.front3.x and peaks.front3.x > peaks.crouch.x)
		assert(energy.front3 > energy.carpet and peaks.front3.x > peaks.self.x)
		assert(peaks.same_floor.y > peaks.upstairs.y and peaks.same_floor.y > peaks.downstairs.y)
		assert(energy.rifle8 > energy.rifle24 and energy.rifle24 > energy.rifle42 and energy.rifle42 > energy.rifle80)
		assert(peaks.closed.x > peaks.front3.x * db_to_linear(-5.0))
		assert(peaks.breach.x > peaks.closed.x * db_to_linear(1.5))
		assert(is_equal_approx(peaks.breach.x, peaks.front3.x))
		assert(energy.rifle_closed > energy.rifle_breach * db_to_linear(-10.0))
		assert(energy.rifle_breach > energy.rifle_closed * db_to_linear(2.0))
		assert(peaks.combat.x < 1.0 and peaks.combat.y < 1.0)
	sounds.hush()
	sounds.queue_free()
	world.queue_free()
	await create_timer(0.15).timeout
	AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)
	if not recording_path.is_empty():
		var wave := AudioStreamWAV.new()
		wave.format = AudioStreamWAV.FORMAT_16_BITS
		wave.stereo = true
		wave.mix_rate = int(AudioServer.get_mix_rate())
		wave.data = recording
		assert(wave.save_to_wav(recording_path) == OK)
	print("Finished mix checks")
	quit()


func check_breach_transition(world: GameWorld, door: BreakablePanel, muzzle: Vector3) -> void:
	sounds.hush()
	sounds.shot(2, muzzle)
	var active: AudioStreamPlayer3D = sounds.voice_of("shot_rifle")
	assert(active != null)
	var closed_gain := active.volume_db
	world.blast(door, Vector3(0, 0.85, -1.5), true)
	sounds._listens = true
	for i in sounds.PATH_TICKS:
		sounds._physics_process(1.0 / 60.0)
	assert(is_equal_approx(active.volume_db, closed_gain))
	sounds._process(1.0 / 60.0)
	assert(active.volume_db > closed_gain and active.volume_db < closed_gain + sounds.THICK)
	sounds._listens = false


func sample(label: String, at: Vector3, how := "walk", surface := "wood") -> void:
	sounds.hush()
	await create_timer(0.06).timeout
	capture.clear_buffer()
	var kind = sounds._steps[surface][how]
	kind.last = -1
	seed(371)
	if label == "combat":
		for i in 30:
			sounds.shot(i % 6, Vector3(i * 0.55 - 8, 1.6, -2))
	if label.begins_with("rifle"):
		for layer in sounds._shots[2]:
			layer.last = -1
		sounds.shot(2, at)
	elif baseline:
		sounds.footstep(at, surface, how)
	else:
		sounds.call("footstep", at, surface, how, label == "self")
	if label == "combat":
		print("Combat step admitted ", sounds.playing().has(kind.name), " active voices ", sounds.count())
		if not baseline:
			assert(sounds.playing().has(kind.name))
	await create_timer(0.36).timeout
	var peak := Vector2.ZERO
	var power := 0.0
	var frames := capture.get_buffer(capture.get_frames_available())
	for frame in frames:
		peak = peak.max(frame.abs())
		power += frame.length_squared()
	if not recording_path.is_empty():
		append_samples(frames)
	peaks[label] = peak
	energy[label] = power
	print("%s %.2f %.2f dBFS peak, %.2f dB energy" % [label, linear_to_db(peak.x), linear_to_db(peak.y), linear_to_db(sqrt(power))])


func append_samples(frames: PackedVector2Array) -> void:
	var start := recording.size()
	var silence := int(AudioServer.get_mix_rate() * 0.35)
	recording.resize(start + (frames.size() + silence) * 4)
	for i in frames.size():
		recording.encode_s16(start + i * 4, roundi(clampf(frames[i].x, -1.0, 1.0) * 32767.0))
		recording.encode_s16(start + i * 4 + 2, roundi(clampf(frames[i].y, -1.0, 1.0) * 32767.0))

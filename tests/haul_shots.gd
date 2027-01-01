extends SceneTree
## Saves pictures of furniture being carried: in the view of whoever has it, with its ghost, and as the others see it.
## Run without --headless, from the project root:
##   godot --path game --script ../tests/haul_shots.gd -- <existing directory>
var scene
var out := ""


func _initialize() -> void:
	create_timer(55.0).timeout.connect(quit.bind(1)) # never hang on an error
	run.call_deferred()


func capture(label: String) -> void:
	for i in 14:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join(label + ".png"))


func steps(count: int) -> void:
	for i in count:
		await physics_frame


func nearest(kind: String):
	for thing in scene.props._states:
		if thing.get_meta("kind", "") == kind and not thing.has_meta("held"):
			return thing
	var made = load("res://scripts/furniture.gd").make(kind)
	scene.world.add_child(made)
	scene.props.adopt(made)
	return made


func run() -> void:
	out = OS.get_cmdline_user_args()[0]
	var session = root.get_node("Session")
	session.changes_scene = false
	session.players = {1: {"name": "Viewer", "team": 1}, 2: {"name": "Other", "team": 1}}
	session.begin_round()
	scene = load(session.PLAY).instantiate()
	root.size = Vector2i(1280, 720)
	root.add_child(scene)
	while scene.has_node("WarmUp"):
		await process_frame
	var game = scene.game
	game._on_asked(2, [], &"loaded")
	await steps(15)
	game._lead(10.0)
	game._lead(40.0)
	var player = scene.player
	var haul = scene.haul
	player.use_keyboard = false
	player.held = false
	await steps(60)
	# the longest free way from where one starts
	var eye: Vector3 = player.camera.global_position
	var best := 0.0
	var way := 0.0
	for i in 24:
		var ahead := Basis(Vector3.UP, i * PI / 12) * Vector3.FORWARD
		var hit: Dictionary = haul._ray(eye, eye + ahead * 12.0, haul._people())
		var far: float = eye.distance_to(hit.position) if hit else 12.0
		if far > best:
			best = far
			way = i * PI / 12
	player.rotation.y = way
	for kind: String in ["chair", "sofa_bed", "wardrobe", "nightstand"]:
		player._pitch = -0.5
		haul.begin(1, nearest(kind))
		await steps(20)
		print(kind, " fits ", haul.fits)
		await capture(kind + "_low")
		haul.tip()
		await steps(5)
		await capture(kind + "_tipped")
		player._pitch = 0.5
		player.rotation.y = way + PI
		await steps(20)
		print(kind, " behind fits ", haul.fits)
		await capture(kind + "_behind")
		player.rotation.y = way
		haul.finish(1, Transform3D(Basis(), Vector3(0, -20, 0)))
	# somebody else
	player._pitch = -0.15
	var body = game.bodies[2]
	var ahead := Basis(Vector3.UP, way) * Vector3.FORWARD
	for kind: String in ["chair", "sofa_bed", "wardrobe"]:
		haul.begin(2, nearest(kind))
		for turn: float in [0.0, 1.9]:
			for i in 50:
				var state := PackedFloat32Array([i / 60.0 + 100.0 * turn + 1000 * kind.length(), 0, 0, 0, way + PI * 0.75 + turn, 0, 0, 0, 0, 1.8, 0, 0, 0, 0])
				var at: Vector3 = player.global_position + ahead * minf(best - 0.8, 3.2)
				state[1] = at.x
				state[2] = at.y
				state[3] = at.z
				game._states[2] = state
				body._states.clear()
				body.take_state(game._read_state(state), state[0])
				await physics_frame
			await capture("other_%s_%d" % [kind, int(turn)])
		haul.finish(2, Transform3D(Basis(), Vector3(0, -20, 0)))
	quit()

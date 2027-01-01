extends SceneTree
## Saves pictures of furniture being carried: in the view of whoever has it, with its ghost, and as the others see it.
## Run without --headless, from the project root:
##   godot --path game --script ../tests/haul_shots.gd -- <existing directory> [stacks]
## With "stacks": only furniture put on furniture.
var scene
var out := ""


func _initialize() -> void:
	create_timer(55.0).timeout.connect(quit.bind(1)) # never hang on an error
	run.call_deferred()


## A new one, so that a pair of the same kind is two things.
func made(kind: String):
	var thing = load("res://scripts/furniture.gd").make(kind)
	scene.world.add_child(thing)
	scene.props.adopt(thing)
	return thing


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
	if OS.get_cmdline_user_args().has("stacks"):
		await stacks()
		quit()
		return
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


## The ghost on top of something, and what is left once it is put down. On a floor of their own, where nothing is about.
func stacks() -> void:
	var player = scene.player
	var haul = scene.haul
	player.set_physics_process(false)
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(8, 1, 8)
	var slab := MeshInstance3D.new()
	slab.mesh = BoxMesh.new()
	slab.mesh.size = shape.shape.size
	ground.add_child(shape)
	ground.add_child(slab)
	scene.add_child(ground)
	ground.global_position = Vector3(50, 29.5, 50)
	var lamp := OmniLight3D.new()
	lamp.omni_range = 12.0
	scene.add_child(lamp)
	lamp.global_position = Vector3(51, 33, 51)
	var number := 0
	for pair: Array in [["dining_table", "dining_table"], ["chair", "dining_table"], ["chair", "chair"], ["chair", "sofa_bed"],
			["coffee_table", "crate"], ["crate", "wardrobe"]]:
		player.global_position = Vector3(50, 30, 51.4)
		player.rotation.y = 0.0
		var lower = made(pair[1])
		var upper = made(pair[0])
		upper.global_position = Vector3(53, 30.01, 53)
		haul.begin(1, lower)
		haul.finish(1, Transform3D(Basis(), Vector3(50, 30.01, 49.2)))
		await steps(40)
		haul.begin(1, upper)
		var bounds: AABB = lower.global_transform * scene.carry.box_of(lower)
		var aim := Vector3(bounds.get_center().x, bounds.end.y, bounds.get_center().z)
		if pair[1] in ["chair", "sofa_bed"]:
			aim.y = 30.46
		elif pair[1] == "wardrobe": # its top is above the eyes: high on its front
			aim = Vector3(aim.x, 31.75, bounds.end.z)
		var to: Vector3 = aim - player.camera.global_position
		player.rotation.y = atan2(-to.x, -to.z)
		player._pitch = atan2(to.y, Vector2(to.x, to.z).length())
		await steps(20)
		number += 1
		print(pair, " fits ", haul.fits, " at ", haul.at.origin - Vector3(50, 30, 49.2))
		await capture("stack_%d_%s_on_%s_ghost" % [number, pair[0], pair[1]])
		if haul.place():
			await steps(90)
			await capture("stack_%d_%s_on_%s_done" % [number, pair[0], pair[1]])
		else:
			haul.finish(1, Transform3D(Basis(), Vector3(0, -20, 0)))
		for one: Node3D in [upper, lower]:
			scene.props._remove(scene.props.state_of(one))
		await steps(5)

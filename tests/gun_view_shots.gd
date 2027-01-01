extends SceneTree
## Saves pictures of a gun as its owner sees it: at the hip, aiming, firing and through both reloads.
## Run without --headless, from the project root:
##   godot --path game --script ../tests/gun_view_shots.gd -- <existing directory> [res://data/rifle.tres]
const YARD := Vector3(14, 0, 8)
var scene
var out := ""


func _initialize() -> void:
	create_timer(60.0).timeout.connect(quit.bind(1)) # never hang on an error
	run.call_deferred()


func capture(label: String) -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join(label + ".png"))


func run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0]
	var stats = load(args[1] if args.size() > 1 else "res://data/rifle.tres")
	var session = root.get_node("Session")
	session.changes_scene = false
	session.players = {1: {"name": "Viewer", "team": 0}, 2: {"name": "Target", "team": 1}}
	session.begin_round()
	scene = load(session.PLAY).instantiate()
	scene.get_node("Player").use_keyboard = false
	root.size = Vector2i(1280, 720)
	root.add_child(scene)
	scene.game.set_physics_process(false)
	scene.player.set_physics_process(false)
	scene.player.set_process(false)
	while scene.has_node("WarmUp"):
		await process_frame
	scene.player.global_position = YARD
	var rifle = scene.rifle
	var model = rifle.model
	model.show_gun(stats)
	rifle.set_process(false)
	model.set_process(false)
	var hip: Transform3D = rifle.transform
	model.advance(1.0)
	await capture("hip")
	model.shoot()
	for frame in 4:
		model.advance(0.02)
		await capture("fire_%d" % frame)
	model.advance(1.0)
	for empty in [false, true]:
		var clip := "reload_empty" if empty else "reload"
		var seconds: float = model.reload_length(empty)
		model.reload(seconds, empty)
		var steps := 20 if empty else 8
		for step in steps:
			model.advance(seconds / steps - 0.001)
			await capture("%s_%d" % [clip, step])
		model.advance(1.0)
	# the same line-up as in Rifle: both sights in the middle of the view
	model.aim = 1.0
	model.advance(1.0)
	var along: Vector3 = (stats.front_sight - stats.rear_sight).normalized()
	var turn: Basis = Basis.looking_at(along).inverse()
	rifle.transform = Transform3D(turn, Vector3(0, 0, -stats.eye_to_rear) - turn * stats.rear_sight)
	scene.player.camera.fov = 60
	await capture("aim")
	rifle.transform = hip
	quit()

extends SceneTree
## Measures the noise in live shadows by themselves and saves pictures. Run without --headless, from the project root:
##   godot --path game --script ../tests/shadow_shots.gd -- <existing directory> [label] [trial]
## Per view: "specks" is the share of pixels where the shadow's own part of the picture differs from all around it, "crawl" the
## share where it changes as the camera moves 1 mm. With "trial" it goes through other settings too.
const STEPS := 3
var scene
var out := ""
var label := ""
var light: Light3D


func _initialize() -> void:
	create_timer(100.0).timeout.connect(quit.bind(1)) # never hang on an error
	run.call_deferred()


func picture() -> Image:
	for i in 2:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	return image


## What the shadow takes away: one signed number per pixel.
func shade(view: String) -> PackedInt32Array:
	light.shadow_enabled = true
	var with := await picture()
	if view:
		with.save_png(out.path_join("%s_%s.png" % [label, view]))
	with.convert(Image.FORMAT_L8)
	light.shadow_enabled = false
	var without := await picture()
	without.convert(Image.FORMAT_L8)
	light.shadow_enabled = true
	var a := with.get_data()
	var b := without.get_data()
	var found := PackedInt32Array()
	found.resize(a.size())
	for i in a.size():
		found[i] = b[i] - a[i]
	return found


func measure(view: String, eye: Vector3, at: Vector3) -> void:
	var camera: Camera3D = scene.player.camera
	camera.global_position = eye
	camera.look_at(at)
	for i in 4:
		await process_frame
	var wide := root.get_texture().get_width()
	var before := await shade(view)
	var specks := 0
	var count := 0
	for i in range(wide + 2, before.size() - wide - 2, 3):
		count += 1
		var v := before[i]
		var low := mini(mini(before[i - 2], before[i + 2]), mini(before[i - wide * 2], before[i + wide * 2])) if i > wide * 2 and i < before.size() - wide * 2 else v
		var high := maxi(maxi(before[i - 2], before[i + 2]), maxi(before[i - wide * 2], before[i + wide * 2])) if i > wide * 2 and i < before.size() - wide * 2 else v
		specks += int(v > high + 12 or v < low - 12)
	var crawl := 0
	for step in STEPS:
		camera.global_position += camera.global_basis.x * 0.001
		var now := await shade("")
		for i in range(0, now.size(), 3):
			crawl += int(absi(now[i] - before[i]) > 20)
		before = now
	print("%-12s %-6s specks %.3f %%  crawl %.3f %%" % [label, view, 100.0 * specks / count, 100.0 * crawl / count / STEPS])


func run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0]
	label = args[1] if args.size() > 1 else "now"
	var session = root.get_node("Session")
	session.changes_scene = false
	session.players = {1: {"name": "Viewer", "team": 0}, 2: {"name": "Target", "team": 1}}
	session.begin_round()
	scene = load(session.PLAY).instantiate()
	scene.get_node("Player").use_keyboard = false
	root.size = Vector2i(1280, 720)
	root.add_child(scene)
	while scene.has_node("WarmUp"):
		await process_frame
	scene.game.set_physics_process(false)
	scene.set_physics_process(false)
	scene.player.set_physics_process(false)
	scene.player.set_process(false)
	scene.rifle.hide()
	scene.get_node("Hud").hide()
	light = scene.world.get_node("Sun")
	await sunny()
	if args.size() > 2:
		for way: Array in [["hard", 0.0, 0, 0.1, 2.0, 1.0, 0], ["low4", 0.0, 2, 0.1, 2.0, 1.0, 2], ["hard4", 0.0, 2, 0.1, 2.0, 1.0, 0], ["hard4_bias", 0.0, 2, 0.1, 4.0, 1.0, 0]]:
			label = way[0]
			light.light_angular_distance = way[1]
			light.directional_shadow_mode = way[2]
			light.shadow_bias = way[3]
			light.shadow_normal_bias = way[4]
			light.shadow_blur = way[5]
			RenderingServer.directional_soft_shadow_filter_set_quality(way[6])
			await sunny()
		label = args[1]
	light.hide()
	light = scene.rifle.torch.get_node("Flashlight")
	scene.rifle.show()
	scene.rifle.model.hide()
	scene.rifle.torch.show()
	light.show()
	await measure("torch", Vector3(1.72, 1.53, -10.5) + Vector3(1.0, 0, 0), Vector3(0.7, 0.43, -12.5))
	if args.size() > 2:
		for way: Array in [["t_hard", 0.03, 1.0, 0], ["t_hard_bias", 0.06, 2.0, 0]]:
			label = way[0]
			light.shadow_bias = way[1]
			light.shadow_normal_bias = way[2]
			RenderingServer.positional_soft_shadow_filter_set_quality(way[3])
			await measure("torch", Vector3(1.72, 1.53, -10.5) + Vector3(1.0, 0, 0), Vector3(0.7, 0.43, -12.5))
	quit()


func sunny() -> void:
	await measure("yard", Vector3(20, 1.7, 9), Vector3(12, 1.5, -2))
	await measure("van", Vector3(20, 1.7, 9), Vector3(20, 1.3, 5.3))
	await measure("wall", Vector3(14, 1.7, 3), Vector3(8, 1.6, -1))
	await measure("room", Vector3(2.9, 1.53, -10.3), Vector3(1.72, 0.03, -11.52))

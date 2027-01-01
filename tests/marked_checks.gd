extends SceneTree
## A defender who is outside: the words they get, the rim the attackers see around them, and that both go away again.
## Without a screen: godot --headless --path game --script ../tests/marked_checks.gd
## With pictures: python tools/quiet.py 110 godot --path game --script ../tests/marked_checks.gd -- <existing directory> <defender|attacker>
const OPEN := Vector3(14, 0, 8) ## in the yard
const INSIDE := Vector3(12, 0, -4)
var scene
var out := ""
var failed := 0


func _initialize() -> void:
	create_timer(90.0).timeout.connect(quit.bind(1)) # never hang on an error
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	if not ok:
		failed += 1
		push_error(what)


func frames(count: int) -> void:
	for i in count:
		await process_frame


func capture(label: String) -> void:
	await frames(3)
	if out:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(out.path_join(label + ".png"))


## mine: my team, 0 attacks, 1 defends.
func open(mine: int) -> void:
	var session = root.get_node("Session")
	session.changes_scene = false
	session.players = {1: {"name": "Viewer", "team": mine}, 2: {"name": "Other", "team": 1 - mine}}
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
	scene.game._on_phase([3, 90.0, 0, 0, session.score, 1]) # MatchRules.FIGHT


func look(feet: Vector3, at: Vector3, fov := 75.0) -> void:
	scene.player.global_position = feet
	var camera: Camera3D = scene.player.camera
	camera.fov = fov
	camera.global_position = feet + Vector3.UP * 1.6
	camera.look_at(at)


func overlaid(body: Node3D) -> int:
	return body.find_children("*", "MeshInstance3D", true, false).filter(func(mesh: MeshInstance3D) -> bool: return mesh.material_overlay != null).size()


func defender() -> void:
	await open(1)
	var game = scene.game
	var hud = scene.round_hud
	look(OPEN, INSIDE + Vector3.UP * 1.5)
	hud.big.text = ""
	hud.small.text = ""
	game.outside.observe(game, 1, OPEN)
	game.outside.own_left = 1.6
	await frames(2)
	check(hud.warning.text == "Get back inside: marked in 2", "Warning: " + hud.warning.text)
	await capture("marked_warning")
	game.outside.observe(game, 1, OPEN, 3.0)
	await frames(2)
	check(hud.warning.text == "You are marked: attackers can see you", "Marked: " + hud.warning.text)
	await capture("marked_told")
	game.outside.observe(game, 1, INSIDE)
	await frames(2)
	check(hud.warning.text == "", "Cleared inside")
	game.outside.observe(game, 1, OPEN, 3.0)
	game._on_death([1, 2, 0, Vector3.FORWARD, 0, OPEN, 100.0])
	await frames(2)
	check(hud.warning.text == "", "Cleared on death")


func attacker() -> void:
	await open(0)
	var game = scene.game
	var body = game.bodies[2]
	var gun := AvatarGun.number()
	var stand := func(feet: Vector3, time: float) -> void:
		body.take_state({"pos": feet, "yaw": 0.5, "pitch": 0.0, "velocity": Vector3.ZERO, "height": 1.8, "in_air": false, "torch": false, "gun": gun}, time)
	var loadout = load("res://scripts/gear.gd").Pack.new()
	loadout.take("rifle")
	body.show_equipment(loadout.appearance())
	scene.rifle.hide()
	scene.round_hud.big.text = ""
	scene.round_hud.small.text = ""
	var spot := OPEN + Vector3(0, 0, -3)
	stand.call(spot, 1.0)
	look(OPEN, spot + Vector3.UP * 1.0)
	await frames(30)
	check(overlaid(body) == 0, "No rim before the mark")
	game._on_outside([2, true])
	await frames(30)
	check(overlaid(body) > 0, "Rim on the marked defender")
	await capture("marked_open")
	look(OPEN + Vector3(0, 0, 9), spot + Vector3.UP)
	await capture("marked_far")
	look(OPEN, spot + Vector3.UP * 1.0)
	game._on_outside([2, false])
	await frames(2)
	check(overlaid(body) == 0, "Rim gone on re-entry")
	# behind a wall
	stand.call(INSIDE, 1.05)
	game._on_outside([2, true])
	look(Vector3(18, 0, 7), INSIDE + Vector3.UP, 45.0)
	await frames(90)
	await capture("marked_wall")
	game._on_phase([4, 5.0, 0, 1, root.get_node("Session").score, 1]) # MatchRules.OVER
	await frames(2)
	check(overlaid(body) == 0, "Rim gone at round end")
	game._on_phase([3, 90.0, 0, 0, root.get_node("Session").score, 1])
	game._on_outside([2, true])
	await frames(2)
	check(overlaid(body) > 0, "Rim again")
	game._on_death([2, 1, 0, Vector3.FORWARD, 0, INSIDE, 100.0])
	await frames(3)
	check(overlaid(body) == 0, "Rim gone on death, the dropped gun's too")


class AvatarGun:
	static func number() -> int:
		return load("res://data/rifle.tres").gun


func run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args else ""
	var which := args[1] if args.size() > 1 else ""
	if which != "attacker":
		await defender()
		scene.queue_free()
		root.get_node("Session").match_node = null
		await frames(3)
		root.get_node("Session").leave()
	if which != "defender":
		await attacker()
	print("Marked checks ", "failed" if failed else "passed")
	quit(int(failed > 0))

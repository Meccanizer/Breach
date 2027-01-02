extends SceneTree
## Start host and guest with the same empty directory, as in haul_peers.gd.
var session
var game
var play
var host: bool
var folder: String
var failures := 0

func _initialize() -> void:
	create_timer(90.0).timeout.connect(quit.bind(1))
	run.call_deferred()

func mark(label: String, data := "ok") -> void:
	var file := FileAccess.open(folder.path_join(label), FileAccess.WRITE)
	file.store_string(data)
	file.close()

func wait_for(label: String) -> String:
	var path := folder.path_join(label)
	while not FileAccess.file_exists(path) or FileAccess.get_file_as_string(path).is_empty():
		await process_frame
	return FileAccess.get_file_as_string(path)

func sync(label: String) -> void:
	mark(("host" if host else "guest") + label)
	await wait_for(("guest" if host else "host") + label)

func steps(count: int) -> void:
	for i in count:
		await physics_frame

func check(ok: bool, label: String) -> void:
	print("ok   " if ok else "FAIL ", "host " if host else "guest ", label)
	failures += int(not ok)

func run() -> void:
	host = OS.get_cmdline_user_args()[0] == "host"
	folder = OS.get_cmdline_user_args()[1]
	session = root.get_node("Session")
	session.only_here = true
	session.changes_scene = false
	session.my_name = "host" if host else "guest"
	if host:
		session.first_port = 31000 + OS.get_process_id() % 1000
		check(session.host(), "started session")
		var invite := JoinCode.read(session.code)
		mark("code", JoinCode.make("127.0.0.1", "", invite.port, invite.secret))
		while session.players.size() < 2 or session.players.values().any(func(p): return p.has("here")):
			await process_frame
		session.begin_round()
	else:
		check(session.join(await wait_for("code")), "joined session")
		while not session.round:
			await process_frame
	play = load("res://scenes/play.tscn").instantiate()
	game = play.get_node("Match")
	game.times = [0.3, 0.3, 60]
	root.add_child(play)
	while game.phase != MatchRules.FIGHT:
		await physics_frame
	play.player.set_physics_process(false)
	play.set_physics_process(false)
	var windows = play.get_node("Windows")
	var pane := Kit.panel(Kit.GLASS, Vector3(49, 20.7, 48), Vector3.BACK, 2, 2, 0.01)
	play.world.add_child(pane)
	play.world.adopt(pane)
	var empty_nodes: Array[Node] = []
	windows._add(pane, empty_nodes, empty_nodes)
	var opening = windows.all().back()
	var eye: Vector3 = pane.to_global(Vector3(1, 0.8, 1.4))
	play.player.global_position = eye - Vector3.UP * (play.player.STAND_HEIGHT - play.player.EYES_BELOW_TOP) + (Vector3.RIGHT * 4 if host else Vector3.ZERO)
	play.player.rotation.y = 0
	play.player._pitch = 0
	play.player.camera.rotation.x = 0
	await sync("ready")
	await steps(40)
	if host:
		var furniture = load("res://scripts/furniture.gd")
		var plank := furniture.make("plank") as RigidBody3D
		play.world.add_child(plank)
		plank.global_position = eye + Vector3(0, -0.15, -0.5)
		play.props.adopt(plank)
		mark("plank", str(game.things.number_of(plank)))
	var number := int(await wait_for("plank"))
	while not game.things._all.has(number):
		await physics_frame
	var plank: RigidBody3D = game.things._all[number].state.thing
	if not host:
		play.carry.pick_up(plank)
		play.carry._grab()
	await steps(25)
	await sync("holding")
	var before: Dictionary = game.pack.items.duplicate()
	if not host:
		game.things.want_board(plank, eye + Vector3.RIGHT * 20, Vector3.FORWARD)
	await steps(8)
	check(opening.boards.is_empty(), "rejects a boarding request from a distant eye")
	if not host:
		game.things.want_board(plank, eye, Vector3.FORWARD)
	await steps(25)
	await sync("boarded")
	check(opening.boards.size() == 1, "both peers see exactly one board")
	check(not game.things._all.has(number), "loose plank consumed on both peers")
	check(not play.carry.is_busy(), "carrying hand released")
	check(game.pack.items == before, "inventory unchanged")
	print("Peer boarding failures ", failures)
	await sync("done")
	session.leave()
	quit(int(failures > 0))

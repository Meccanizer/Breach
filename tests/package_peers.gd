extends SceneTree
## Two peers over loopback: the guest attacks, the host defends. Both see the same places and state, the guest takes a
## package, is marked, lets go, takes it again, brings it home and drops it off. Start both:
##   godot --headless --path game --script ../tests/package_peers.gd -- host <empty directory>
##   godot --headless --path game --script ../tests/package_peers.gd -- guest <the same directory>
var session
var game
var play
var packages
var host: bool
var folder: String
var failed := false
var beeps: Array = []


func _initialize() -> void:
	create_timer(80.0).timeout.connect(quit.bind(1)) # never hang on an error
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


## Both say what they see, and it has to be the same.
func compare(label: String) -> void:
	var said := var_to_str([packages.state(), game.phase, game.winner, game.how, session.score])
	mark(("host" if host else "guest") + "see" + label, said)
	var other := await wait_for(("guest" if host else "host") + "see" + label)
	check(said == other, "%s differs: %s / %s" % [label, said, other])
	print("Compared ", label, " ", packages.state())


func steps(count: int) -> void:
	for i in count:
		await physics_frame


func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(("host " if host else "guest ") + label)
		failed = true


## My player stands beside this one and looks at it.
func face(number: int) -> void:
	var at: Vector3 = packages.all[number].at
	var player = play.player
	for far: float in [0.9, 0.7, 1.3]:
		for i in 8:
			var way := Vector3(cos(i * TAU / 8), 0, sin(i * TAU / 8))
			player.global_position = at + way * far
			player.rotation.y = atan2(way.x, way.z)
			await steps(3)
			var eye: Vector3 = player.camera.global_position
			player.look(0.0, atan2(at.y + 0.22 - eye.y, Vector2(at.x - eye.x, at.z - eye.z).length()) - player.tilt())
			await steps(3)
			if packages.in_reach(player.camera.global_position, player.aim_dir()):
				return
	check(false, "can't get at the package")


func run() -> void:
	host = OS.get_cmdline_user_args()[0] == "host"
	folder = OS.get_cmdline_user_args()[1]
	session = root.get_node("Session")
	session.only_here = true
	session.changes_scene = false
	session.my_name = "host" if host else "guest"
	if host:
		session.first_port = 27000 + OS.get_process_id() % 5000
		check(session.host(), "host")
		var invite := JoinCode.read(session.code)
		mark("code", JoinCode.make("127.0.0.1", "", invite.port, invite.secret))
		while session.players.size() < 2 or session.players.values().any(func(p): return p.has("here")):
			await process_frame
		session.begin_round(false, true) # the teams change sides: the guest attacks
	else:
		check(session.join(await wait_for("code")), "join")
		while not session.round:
			await process_frame
	play = load("res://scenes/play.tscn").instantiate()
	game = play.get_node("Match")
	game.times = [1.5, 20.0, 90.0]
	play.get_node("Player").use_keyboard = false
	root.add_child(play)
	packages = game.packages
	packages.beeped.connect(func(_at: Vector3, carried: bool, _mine: bool) -> void: beeps.append(carried))
	while game.phase < MatchRules.COUNTDOWN or not packages.placed:
		await physics_frame
	var guest: int = session.multiplayer.get_peers()[0] if host else session.me()
	check(game.teams[guest] == session.ATTACKERS, "the guest attacks")
	check(packages.all.size() == 1, "one for two")
	await compare("places")
	check(packages.markers().size() == (1 if host else 0), "only the defender is shown where")
	while game.phase < MatchRules.LOOTING:
		await physics_frame
	await sync("looting")
	await steps(130)
	check(not beeps.is_empty() and not beeps.has(true), "it beeps here too")
	if host:
		game._lead(25.0)
	while game.phase != MatchRules.FIGHT:
		await physics_frame
	play.player.set_physics_process(false)
	check(packages.markers().is_empty(), "no marker in the fight")
	await sync("fight")

	# the guest takes it with the key
	var primary := ""
	if not host:
		primary = game.pack.guns[0]
		await face(0)
		play.use()
	await steps(40)
	check(packages.carried_by(guest) == 0, "the guest has it")
	await compare("taken")
	if not host:
		check(play.rifle.is_armed() and load("res://scripts/match.gd").gun_name(play.rifle.stats.gun) != primary, "sidearm in hand")
		play._select_gun(0)
		check(load("res://scripts/match.gd").gun_name(play.rifle.stats.gun) != primary, "no primary")
		check(packages.markers().size() == 1, "where to take it")
	else:
		check(packages._views[0].root.get_parent() != packages, "the case is on them")
	beeps.clear()
	await sync("carrying")
	await steps(120)
	check(beeps.size() >= 2 and not beeps.has(false), "it beeps faster: %d in 2 s" % beeps.size())
	while not packages.is_marked(guest):
		await physics_frame
	await compare("marked")
	await steps(10)
	if host:
		var body = game.bodies[guest]
		check(body.find_children("*", "MeshInstance3D", true, false).any(func(mesh: MeshInstance3D) -> bool: return mesh.material_overlay != null), "the defender sees the rim")
	else:
		check(play.round_hud.warning_text.begins_with("You are marked"), "told: " + play.round_hud.warning_text)
	await sync("seen")

	# X, and again
	if not host:
		play.drop_held()
	await steps(40)
	check(not packages.carries(guest) and not packages.is_marked(guest), "let go")
	await compare("dropped")
	if not host:
		play.rifle.switch_to(0)
		check(load("res://scripts/match.gd").gun_name(play.rifle.stats.gun) == primary, "the primary is back")
		await face(0)
		play.use()
	await steps(40)
	check(packages.carried_by(guest) == 0 and not packages.is_marked(guest), "taken again, not yet marked")
	await compare("again")
	await sync("home")
	if not host:
		play.player.global_position = packages.home
	await steps(60)
	check(game.phase == MatchRules.FIGHT, "not at once")
	var left: float = packages.drop_off_left(guest)
	check(left > 1.0 and left < 2.5, "dropping off: %.2f s left" % left)
	if not host:
		check(play.round_hud.drop_off_text.begins_with("Stay here"), "shown: " + play.round_hud.drop_off_text)
	await compare("dropping")
	while game.phase != MatchRules.OVER:
		await physics_frame
	await steps(20)
	check(game.winner == session.ATTACKERS and game.how == MatchRules.DELIVERED, "the attackers have won by it")
	await compare("over")
	print(OS.get_cmdline_user_args()[0], " package peers ", "failed" if failed else "passed")
	await sync("done")
	await steps(10 if host else 2)
	session.leave()
	play.queue_free()
	await steps(3)
	quit(int(failed))

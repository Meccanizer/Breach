extends SceneTree
## Two peers over loopback: the host kills the guest and shoots what is left, and both have to see it come apart. Start both:
##   godot --headless --path game --script ../tests/corpse_peers.gd -- host <empty directory>
##   godot --headless --path game --script ../tests/corpse_peers.gd -- guest <the same directory>
var session
var game
var play
var host: bool
var folder: String
var failed := false


func _initialize() -> void:
	create_timer(60.0).timeout.connect(quit.bind(1)) # never hang on an error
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
	if not ok:
		push_error(("host " if host else "guest ") + label)
		failed = true


func run() -> void:
	host = OS.get_cmdline_user_args()[0] == "host"
	folder = OS.get_cmdline_user_args()[1]
	session = root.get_node("Session")
	session.only_here = true
	session.changes_scene = false
	session.my_name = "host" if host else "guest"
	if host:
		session.first_port = 26000 + OS.get_process_id() % 5000
		check(session.host(), "host")
		var invite := JoinCode.read(session.code)
		mark("code", JoinCode.make("127.0.0.1", "", invite.port, invite.secret))
		while session.players.size() < 2 or session.players.values().any(func(p): return p.has("here")):
			await process_frame
		session.begin_round()
	else:
		check(session.join(await wait_for("code")), "join")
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
	play.player.global_position = Vector3(50, 6, 48 if host else 46)
	# something to lie on, up where nothing is in the way
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(20, 1, 20)
	ground.add_child(shape)
	play.add_child(ground)
	ground.global_position = Vector3(50, 5.5, 47)
	var me: int = session.me()
	var victim: int = session.multiplayer.get_peers()[0] if host else me
	await sync("there")
	await steps(40)
	if host:
		game._packs[me].take("rifle")
		game._packs[me].rounds["rifle"] = 10
		game.hurt(victim, 1, 0, 500.0, game._place_of(victim) + Vector3.UP * 1.3, Vector3.FORWARD, me)
	while not game.bodies[victim].is_dead:
		await physics_frame
	var body = game.bodies[victim].body
	check(not body.is_off("LeftKnee") and not body.is_off("Neck"), "whole at first")
	await steps(240)
	await sync("lies")
	# each computer lets it fall a little differently, so the trunk is what both are sure to hit. Six rifle shots take a limb
	for shot in 8:
		if host:
			var at: Vector3 = body.ragdoll.get_node("Torso").global_position
			var from := at + Vector3(0.1, 1.5, 0.1)
			game._hear_shot(me, Gear.stats_of("rifle").gun, from, at - from, 5 + shot)
		await steps(20)
	await sync("shot")
	var off: Array = body.CUTS.keys().filter(func(cut: String) -> bool: return cut != "Waist" and body.is_off(cut))
	print("host" if host else "guest", " hurt ", body.ragdoll._parts.Torso.hurt, " off ", off, " phase ", game.phase)
	check(off.size() > 0, "the corpse stayed whole")
	await sync("finish")
	print("DONE ", "host" if host else "guest", " failures=", int(failed))
	session.leave()
	play.queue_free()
	await steps(12)
	quit(int(failed))

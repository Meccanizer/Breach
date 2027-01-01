extends SceneTree
## Two peers over loopback: the guest carries a chair, may not leave it in the air, puts it down, stands it on a table,
## and dies with it in hand. Start both:
##   godot --headless --path game --script ../tests/haul_peers.gd -- host <empty directory>
##   godot --headless --path game --script ../tests/haul_peers.gd -- guest <the same directory>
var session
var game
var play
var host: bool
var folder: String
var failed := false


func _initialize() -> void:
	create_timer(50.0).timeout.connect(quit.bind(1)) # never hang on an error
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
	play.player.rotation.y = 0.0
	# something to stand on, up where nothing is in the way
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(20, 1, 20)
	ground.add_child(shape)
	play.add_child(ground)
	ground.global_position = Vector3(50, 5.5, 47)
	var me: int = session.me()
	var guest: int = session.multiplayer.get_peers()[0] if host else me
	var haul = play.haul
	await sync("there")
	await steps(40)
	var chair: RigidBody3D
	var names := []
	for thing in play.props._states:
		if thing.get_meta("kind", "") == "chair":
			names.append([game.things.number_of(thing), thing])
	names.sort_custom(func(a, b): return a[0] < b[0])
	chair = names[0][1]
	var table: RigidBody3D
	var tables := []
	for thing in play.props._states:
		if thing.get_meta("kind", "") == "dining_table":
			tables.append([game.things.number_of(thing), thing])
	tables.sort_custom(func(a, b): return a[0] < b[0])
	table = tables[0][1]
	if host:
		table.global_transform = Transform3D(Basis(), Vector3(52, 6.01, 46))
		table.freeze = false
		play.props.wake(table)
		chair.global_transform = Transform3D(Basis(), Vector3(50, 6.01, 44.6))
		chair.freeze = false
		play.props.wake(chair)
	await steps(60)
	check(chair.global_position.distance_to(Vector3(50, 6, 44.6)) < 0.1, "the chair is not there: %s" % chair.global_position)
	await sync("stands")
	if not host:
		haul.take(chair)
	await steps(30)
	check(haul.carrier_of(chair) == guest, "nobody carries it")
	check(chair.visible == host, "only its owner sees a copy instead")
	if host:
		check(chair.global_position.distance_to(Vector3(50, 6.6, 45.4)) < 0.6, "not in front of them: %s" % chair.global_position)
		check(game.bodies[guest].body.haul != Vector3.ZERO, "their arms hang down")
		haul.take(chair)
		check(haul.thing == null, "two people took it")
	await sync("carried")
	# what a changed game might ask for: leave it in the air, or inside the floor
	if not host:
		for bad: Vector3 in [Vector3(50, 7.2, 44.5), Vector3(50, 5.8, 44.5), Vector3(50, 6.005, 30)]:
			game.things.want_place(chair, Transform3D(Basis(), bad))
	await steps(30)
	check(haul.carrier_of(chair) == guest, "it was left where it can't stand")
	await sync("refused")
	if not host:
		play.player._pitch = -0.75
		play.player.camera.rotation.x = -0.75
		await steps(3)
		haul.spin(2)
		haul.tip()
		await steps(3)
		check(haul.fits, "no room")
		check(haul.place(), "not placed")
	await steps(90)
	check(haul.carrier_of(chair) == 0 and chair.visible and chair.collision_layer == 1, "still carried")
	check(chair.freeze != host, "the host moves it, the guest follows")
	check(absf(chair.global_basis.y.y) < 0.05, "it isn't on its side")
	var mine := chair.global_position
	mark(("host" if host else "guest") + "place", var_to_str(mine))
	var other: Vector3 = str_to_var(await wait_for(("guest" if host else "host") + "place"))
	check(other.distance_to(mine) < 0.02, "it is elsewhere for the other: %s %s" % [other, mine])
	if not host:
		haul.take(chair)
	await steps(30)
	check(haul.carrier_of(chair) == guest, "not taken again")
	await sync("again")
	# on top of the table: the host looks again and lets it
	if not host:
		play.player.rotation.y = -PI / 2
		var to: Vector3 = Vector3(52, 6.76, 46) - play.player.camera.global_position
		play.player._pitch = atan2(to.y, Vector2(to.x, to.z).length())
		play.player.camera.rotation.x = play.player._pitch
		haul.tip()
		haul.tip()
		haul.tip()
		await steps(3)
		check(haul.fits and haul.at.origin.y > 6.7, "no room on the table: %s" % haul.at)
		check(haul.place(), "not put on the table")
	await steps(120)
	check(haul.carrier_of(chair) == 0 and chair.global_position.y > 6.7, "it is not on the table: %s" % chair.global_position)
	await sync("stacked")
	# and with the table gone from under it, it falls, for both
	if host:
		play.props._remove(play.props.state_of(table))
	await steps(120)
	check(chair.global_position.y < 6.5, "it floats: %s" % chair.global_position)
	await sync("fallen")
	if not host:
		haul.take(chair)
	await steps(30)
	check(haul.carrier_of(chair) == guest, "not taken a third time")
	await sync("third")
	if host:
		game.hurt(guest, 1, 0, 500.0, game._place_of(guest) + Vector3.UP * 1.3, Vector3.FORWARD, me)
	await steps(90)
	check(haul.carrier_of(chair) == 0 and haul.thing == null, "the dead still carry it")
	check(absf(chair.global_position.y - 6.0) < 0.05 and chair.global_basis.y.y > 0.99, "it was not stood on the floor: %s" % chair.global_transform)
	await sync("finish")
	print("DONE ", "host" if host else "guest", " failures=", int(failed))
	session.leave()
	play.queue_free()
	await steps(12)
	quit(int(failed))

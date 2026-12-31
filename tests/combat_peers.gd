extends SceneTree
## python3 tests/combat_peers.py [one-way delay in milliseconds]
## The files synchronize the test drivers. All game messages go through ENet.
var session
var game
var play
var host: bool
var folder: String
var role: String
var accepted := 0
var impacts := 0
var failed := false


func _initialize() -> void:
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
	mark(role + label)
	await wait_for(("guest" if host else "host") + label)


func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(role + " " + label)
		failed = true


func run() -> void:
	var args := OS.get_cmdline_user_args()
	role = args[0]
	host = role == "host"
	folder = args[1]
	session = root.get_node("Session")
	session.only_here = true
	session.changes_scene = false
	session.my_name = role
	if host:
		session.first_port = 26000 + OS.get_process_id() % 5000
		check(session.host(), "host")
		var invite := JoinCode.read(session.code)
		mark("port", str(invite.port))
		mark("code", JoinCode.make("127.0.0.1", "", int(args[2]), invite.secret))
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
	var me: int = session.me()
	var other: int = session.multiplayer.get_peers()[0]
	var feet := Vector3(50, 6, 50 if host else 45)
	play.player.global_position = feet
	play.player.rotation.y = 0.0 if host else PI
	game.pack = Gear.Pack.new()
	game.pack.take("pistol")
	game._arm()
	if host:
		for id in [me, other]:
			game._packs[id] = Gear.Pack.from_data(game.pack.to_data())
			game._vitals[id] = Vitals.new()
			game._tell_health(id)
	game.someone_shot.connect(func(_id, _gun, _from): accepted += 1)
	game.was_hurt.connect(func(_id, _lost, _zone, _at, _way): impacts += 1)
	await sync("armed")
	for trial in 4:
		var shooter := host == (trial % 2 == 0)
		var moving := trial >= 2
		play.player.global_position = feet
		await sync(str(trial))
		for frame in 68:
			if moving and not shooter:
				play.player.global_position.x = feet.x + (frame - 32) * 4.0 / 60.0
			await physics_frame
			if shooter and frame == 38:
				var rifle = game.rifle
				var target: Vector3 = game.bodies[other].global_position + Vector3.UP * 1.26
				var avatar = game.bodies[other]
				print(role, " aiming x=", target.x, " newest x=", avatar._states[-1].pos.x, " shown age ticks=", (avatar.newest_time() - avatar._shown.at)*60)
				rifle.camera.global_position = feet + Vector3.UP * 1.5
				rifle.camera.look_at(target)
				rifle._behind = Vector2.ZERO
				rifle.muzzle.global_position = rifle.camera.global_position - rifle.camera.global_basis.z * 0.4
				rifle.trigger = true
				rifle._physics_process(1.0 / 60)
				rifle.trigger = false
		await sync("end" + str(trial))
		print(role, " trial=", trial, " moving=", moving, " shooter=", shooter, " rtt_ms=", session.delay(), " shots=", accepted, " impacts=", impacts, " hp=", game.vitals.health, " rounds=", game.pack.rounds.pistol)
		check(accepted == trial + 1 and impacts == accepted, "one impact per shot")
		if host:
			for id in [me, other]:
				mark("health%d-%d" % [trial, id], str(game._vitals[id].health))
				check(game._packs[id].rounds.pistol == 15 - int((trial + (2 if id == me else 1)) / 2.0), "authoritative ammo")
		check(is_equal_approx(game.vitals.health, float(await wait_for("health%d-%d" % [trial, me]))), "owner HP")
	check(game.pack.rounds.pistol == 13, "owner ammo")
	# Follow a nonlethal helmet hit through host, owner and both avatar displays.
	var victim: int = other if host else me
	var speed: float = game.pack.speed_multiplier()
	var hp: float = game.vitals.health
	await sync("before_helmet")
	if host:
		game._packs[victim].take("helmet")
		game._vitals[victim].wear_helmet()
		game._tell_health(victim)
	for frame in 18:
		await physics_frame
	check(game.bodies[victim].equipment.has("helmet"), "helmet visible")
	if not host:
		check(game.pack.helmet and game.vitals.helmet > 0 and game.pack.speed_multiplier() < speed, "helmet equipped")
	await sync("worn")
	if host:
		game.hurt(victim, 0, 0, 10.0, game._place_of(victim) + Vector3.UP * 1.6, Vector3.FORWARD, me, 8.0, 1001)
		check(not game._packs[victim].helmet and game._vitals[victim].helmet == 0, "host helmet consumed")
	for frame in 18:
		await physics_frame
	check(not game.bodies[victim].equipment.has("helmet"), "helmet hidden")
	if not host:
		check(is_equal_approx(game.vitals.health, hp - 8.8), "mitigated health")
		check(not game.pack.helmet and game.vitals.helmet == 0 and is_equal_approx(game.pack.speed_multiplier(), speed), "helmet weight restored")
		check(play.round_hud._shown[3] == 0, "HUD cleared")
	print(role, " helmet cleared, owner hp=", game.vitals.health)
	await sync("finish")
	print("DONE ", role, " failures=", int(failed))
	session.leave()
	play.queue_free()
	for frame in 12:
		await process_frame
	quit(int(failed))

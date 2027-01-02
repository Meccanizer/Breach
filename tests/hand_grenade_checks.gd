extends SceneTree
## Windows Godot headless: --path game --script ../tests/hand_grenade_checks.gd
var failed := 0
var checks := 0
var play
var game

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		push_error(message)

func run() -> void:
	var session = root.get_node("Session")
	session.changes_scene = false
	for id in [1, 2]:
		session.players[id] = {"name": str(id), "team": id - 1}
	session.begin_round()
	session.round.dice = 782
	play = load("res://scenes/play.tscn").instantiate()
	root.add_child(play)
	game = play.game
	game._on_asked(2, [], &"loaded")
	while play.has_node("WarmUp"):
		await process_frame
	for frame in 15:
		await physics_frame
	game._lead(10.0)
	game._lead(40.0)
	check(game.phase == MatchRules.FIGHT, "Fight phase")
	play.player.set_physics_process(false)
	play.set_physics_process(false)
	play.player.global_position = Vector3(50, 6, 50)
	play.player.rotation = Vector3.ZERO
	play.player.camera.rotation = Vector3.ZERO
	for id in [1, 2]:
		game.bodies[id].set_physics_process(false)
		game._packs[id] = Gear.Pack.new()
		game._packs[id].items = {"frag": 2, "flash": 2, "smoke": 2}
		game._vitals[id] = Vitals.new()
		game._vitals[id].health = 1000.0
		var state: PackedFloat32Array = game._my_state()
		state[1] = 50.0 + (2.0 if id == 2 else 0.0)
		state[2] = 6.0
		state[3] = 50.0
		game._on_asked(id, [state], &"me")
	game.pack = Gear.Pack.from_data(game._packs[1].to_data())
	var hands = play.charge_hands
	hands.thrown.disconnect(play.throw_grenade)
	var throws := [0]
	hands.thrown.connect(func() -> void: throws[0] += 1)
	for item in Gear.GRENADES:
		hands.drop()
		check(hands.hold(item), "Equip " + item)
		hands._up = 0.0
		hands.place()
		check(hands.aiming_grenade and hands._placing < 0.0, "Hold aims without throwing " + item)
		play.game.grenades._process(0.016)
		check(play.game.grenades._line.get_surface_count() > 0, "Arc drawn " + item)
		var before: int = throws[0]
		hands._swing(10.0)
		check(throws[0] == before, "Holding aim never cooks or throws " + item)
		hands.release_grenade()
		check(not hands.aiming_grenade and hands._placing == 0.0, "Release starts throw " + item)
		hands._swing(0.21)
		hands._swing(0.3)
		check(throws[0] == before + 1, "Release throws exactly once " + item)
		hands.drop()
		hands.release_grenade()
		check(hands._placing < 0.0, "Stowing cancels throw " + item)
	var grenades = game.grenades
	grenades.clear()
	var at: Vector3 = play.player.camera.global_position
	var count: int = game._packs[1].items.frag
	game._on_asked(1, ["frag", at + Vector3.RIGHT * 100.0, Vector3.ZERO], &"grenade")
	check(grenades.flying.is_empty() and game._packs[1].items.frag == count, "Reject distant origin without spending")
	game._on_asked(1, ["bogus", at, Vector3.ZERO], &"grenade")
	check(grenades.flying.is_empty(), "Reject invalid type")
	game._on_asked(1, ["frag", at, Vector3.RIGHT * 1000.0], &"grenade")
	check(grenades.flying.size() == 1 and game._packs[1].items.frag == count - 1, "Host accepts and spends once")
	check(game.pack.items.frag == count - 1, "Accepted throw updates local inventory")
	var number: int = grenades.flying.keys()[0]
	check(grenades.flying[number].speed.length() <= 20.001, "Host caps launch speed")
	var prior: float = game._vitals[2].health
	game.burst_grenade(number, "frag", 1, Vector3(52, 7.2, 49))
	check(game._vitals[2].health < prior, "Frag hurts nearby player")
	check(not grenades.flying.has(number), "Burst removes projectile")
	grenades.clear()
	var front := at + Vector3.FORWARD * 3.0
	grenades.burst(-1, "flash", front)
	check(grenades._blind_left > 0.0, "Exposed flash blinds local player")
	var facing: float = grenades._blind_time
	grenades.clear()
	grenades.burst(-1, "flash", at + Vector3.BACK * 3.0)
	check(grenades._blind_time < facing, "Looking away reduces flash duration")
	grenades.clear()
	grenades.burst(-1, "flash", at + Vector3.RIGHT * 30.0)
	check(grenades._blind_left == 0.0, "Flash outside range does not blind")
	var shield := Kit.panel(Kit.CONCRETE, at + Vector3(-1, -1, -1.5), Vector3.BACK, 6, 3, 0.125)
	play.world.add_child(shield)
	play.world.adopt(shield)
	grenades.clear()
	grenades.burst(-1, "flash", front)
	check(grenades._blind_left == 0.0, "Solid wall blocks flash")
	prior = game._vitals[2].health
	game.burst_grenade(-1, "frag", 1, front)
	check(game._vitals[2].health == prior, "Solid wall blocks frag damage")
	play.world.retire(shield)
	shield.queue_free()
	# A real collider exercises the shared flight/prediction solver.
	var wall := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.2, 5, 5)
	collision.shape = shape
	wall.add_child(collision)
	root.add_child(wall)
	wall.global_position = Vector3(55, 7, 50)
	await physics_frame
	var next: Array = grenades.advance(Vector3(54, 7, 50), Vector3.RIGHT * 15.0, 0.1)
	check(next[0].x < 54.91 and next[1].x < 0.0, "Swept grenade bounces without crossing wall")
	grenades.spawn(900, "flash", 1, at, Vector3.ZERO)
	grenades.flying[900].age = 1.59
	grenades._physics_process(0.02)
	check(not grenades.flying.has(900), "Host fuse triggers flash burst")
	grenades.clear()
	check(grenades.flying.is_empty() and grenades._blind_left == 0.0, "Round cleanup clears flight and flash")
	print("HAND GRENADES: %d checks, %d failures" % [checks, failed])
	root.remove_child(play)
	play.queue_free()
	wall.queue_free()
	await process_frame
	quit(1 if failed else 0)

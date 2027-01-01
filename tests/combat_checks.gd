extends SceneTree
## Host scene with a synthetic guest. Drive the trigger and reliable request handler separately.
var game
var play
var failed := 0
var checks := 0
var hits := 0
var accepted := 0
var fired := 0
const FEET := Vector3(50, 6, 50)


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
	play.player.global_position = FEET
	play.player.rotation = Vector3.ZERO
	for id in [1, 2]:
		game.bodies[id].set_physics_process(false)
		game._packs[id] = Gear.Pack.new()
		game._packs[id].take("pistol")
		game._vitals[id] = Vitals.new()
		var state: PackedFloat32Array = game._my_state()
		state[0] += 1
		game._on_asked(id, [state], &"me")
	game.pack = Gear.Pack.from_data(game._packs[1].to_data())
	game._arm()
	game._tell_health(1)
	game._hold_back()
	game.someone_shot.connect(func(_id, _gun, _at): accepted += 1)
	game.was_hurt.connect(func(_id, _lost, _zone, _at, _way): hits += 1)
	play.world.bullet_fired.connect(func(_id, _from, _way): fired += 1)
	for shooter in [1, 2]:
		for moving in [false, true]:
			attempt(shooter, moving, false)
		attempt(shooter, false, true)
	var ammo: int = game._packs[2].rounds.pistol
	game._packs[2].rounds.pistol = 5
	for request in [[0, FEET, Vector3.ZERO, 1], [0, FEET, Vector3.UP, 0], [0, FEET, Vector3.INF, 1],
			[0, FEET + Vector3.UP * 10, Vector3.DOWN, 1], [3, FEET, Vector3.UP, 1]]:
		game._on_asked(2, request, &"shot")
	play.world.notification(Node.NOTIFICATION_PHYSICS_PROCESS)
	check(game._packs[2].rounds.pistol == 5 and accepted == 0 and fired == 0, "Invalid guest requests rejected before firing")
	game._packs[2].rounds.pistol = ammo
	blast_checks()
	await speed_checks()
	helmet_checks()
	print("Combat checks ", checks, " failures ", failed)
	session.leave()
	play.queue_free()
	for frame in 12:
		await process_frame
	quit(int(failed != 0))


func attempt(shooter: int, moving: bool, empty: bool) -> void:
	var victim := 3 - shooter
	var rifle = game.rifle
	rifle.camera.global_transform = Transform3D(Basis(), FEET + Vector3.UP * 1.5)
	rifle.muzzle.global_transform = rifle.camera.global_transform.translated(Vector3(0.04, -0.04, -0.4))
	rifle._behind = Vector2.ZERO
	var origin: Vector3 = rifle.camera.global_position
	play.world.remove_body(shooter)
	for tick in range(-12, 1):
		var center := origin + Vector3.FORWARD * 3 + Vector3.RIGHT * ((tick + 6) * 4.5 / 60.0 if moving else 0.0)
		play.world.set_body(victim, PackedFloat32Array([center.x, center.y, center.z, center.x, center.y, center.z, 0.18, 1]))
		if tick < 0:
			play.world.notification(Node.NOTIFICATION_PHYSICS_PROCESS)
	game._vitals[victim].health = 100
	var rounds := 0 if empty else 10
	game._packs[shooter].rounds.pistol = rounds
	fired = 0
	hits = 0
	accepted = 0
	if shooter == 1:
		rifle.ammo = 10 # include a stale local prediction when the authoritative magazine is empty
		rifle._wait = 0
		rifle._switching = 0
		rifle.trigger = true
		rifle._physics_process(1.0 / 60)
		rifle.trigger = false
	else:
		game._on_asked(2, [0, origin, Vector3.FORWARD, 1543], &"shot")
	play.world.notification(Node.NOTIFICATION_PHYSICS_PROCESS)
	var expected := int(not empty)
	print("shooter=", shooter, " moving=", moving, " empty=", empty, " accepted=", accepted, " fired=", fired, " hits=", hits, " hp=", game._vitals[victim].health)
	check(accepted == expected and fired == expected and hits == expected, "Exactly one hit per accepted aligned shot")
	check(game._packs[shooter].rounds.pistol == rounds - expected, "Host ammo")
	if shooter == 1:
		check(rifle.ammo == rounds - expected and game.pack.rounds.pistol == rifle.ammo, "Host local ammo")


## A charge hurts as much as ever right beside it, but not far off.
func blast_checks() -> void:
	var chest: Vector3 = game._place_of(2) + Vector3.UP * (game._states[2][9] * 0.65)
	game._gone[1] = true # only the guest stands in these blasts
	for case: Array in [[false, 0.3, 96.25], [false, 1.2, 55.0], [false, 2.3, 110.0 / 24], [false, 2.5, 0.0],
			[true, 1.8, 95.0], [true, 3.5, 190.0 / 36], [true, 3.7, 0.0]]:
		game._vitals[2] = Vitals.new()
		var full: float = game._vitals[2].health
		var at: Vector3 = chest + Vector3.RIGHT * case[1]
		game._on_exploded(null, at, Vector3.RIGHT, case[0])
		var lost: float = full - game._vitals[2].health
		check(absf(lost - case[2]) < 0.1, "Blast at %.1f m, heavy %s: lost %.1f" % [case[1], case[0], lost])
	game._vitals[2] = Vitals.new()
	game._gone.erase(1)


## The gun in hand sets the pace, and bare hands don't keep the last gun's.
func speed_checks() -> void:
	var rifle = play.rifle
	var expected := {"pistol": 5.2, "smg": 4.9, "shotgun": 4.5, "rifle": 4.2, "sniper": 3.7}
	for gun: String in expected:
		var stats := Gear.stats_of(gun)
		rifle.give([stats], [stats.magazine], {})
		await physics_frame
		await physics_frame
		check(is_equal_approx(play.player.run_speed, expected[gun]), "Running speed with the %s: %.2f" % [gun, play.player.run_speed])
		rifle.lose_gun(stats)
		await physics_frame
		await physics_frame
		check(is_equal_approx(play.player.run_speed, 5.2), "Bare hands after the %s: %.2f" % [gun, play.player.run_speed])
	var sniper := Gear.stats_of("sniper")
	rifle.give([sniper, Gear.stats_of("smg")], [5, 25], {})
	rifle.switch_to(1)
	await physics_frame
	await physics_frame
	check(is_equal_approx(play.player.run_speed, 4.9), "Switching guns changes the speed")
	game._arm()


func helmet_checks() -> void:
	game._vitals[1] = Vitals.new()
	game._tell_health(1)
	var speed: float = game.pack.speed_multiplier()
	game.give_item("helmet")
	check(game.pack.helmet and game.vitals.helmet > 0 and game.pack.speed_multiplier() < speed, "Equipped helmet")
	var at := FEET + Vector3.UP * 1.6
	game.hurt(1, 3, 0, 5.0, at, Vector3.FORWARD, 2, 8.0, 99)
	check(game.pack.helmet and game.vitals.helmet == Vitals.full(-1), "Arm leaves helmet intact")
	var hp: float = game.vitals.health
	for pellet in 2:
		game.hurt(1, 0, 5, 5.0, at, Vector3.FORWARD, 2, 8.0, 100)
	check(is_equal_approx(game.vitals.health, hp - 2 * 11 * (1 - 0.75 * 0.85)), "Both pellets share mitigation")
	check(not game.pack.helmet and game.vitals.helmet == 0 and not game._packs[1].helmet, "Owner and host clear helmet")
	check(is_equal_approx(game.pack.speed_multiplier(), speed), "Helmet weight removed")
	check(game.pack.can_take("helmet") and not ["helmet", -1] in game._packs[1].contents(), "Broken helmet cannot drop")
	hp = game.vitals.health
	game.hurt(1, 0, 5, 5.0, at, Vector3.FORWARD, 2, 8.0, 101)
	check(is_equal_approx(game.vitals.health, hp - 11), "Next shot unprotected")
	var number: int = play.loot.drop("helmet", -1, at)
	game._ours[number] = true
	game._hear_take(1, number, 0)
	check(game.pack.helmet and game.vitals.helmet == Vitals.full(-1), "Loot replaces broken helmet")
	var previous: Array = play.loot.numbers()
	game.hurt(1, 0, 4, 125.0, at, Vector3.FORWARD, 2, 8.0, 102)
	check(game.is_dead() and not game.pack.helmet and game.vitals.helmet == 0, "Lethal impact consumes replacement")
	for id in play.loot.numbers():
		if not id in previous:
			check(play.loot.item_of(id) != "helmet", "No intact helmet on ground after lethal shot")

extends SceneTree
## Windows Godot --headless --path game --script ../tests/suppression_checks.gd
var failures := 0
var checks := 0

func _initialize() -> void:
	create_timer(30.0).timeout.connect(quit.bind(1))
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func fire(world: GameWorld, stress: Node, gun: int, start: Vector3, mine := false) -> void:
	stress.note_shot(gun, start, mine)
	world.fire(gun, start, Vector3.BACK, 0.0, 7, 2)
	world.notification(Node.NOTIFICATION_PHYSICS_PROCESS)
	stress._physics_process(1.0 / 60.0)

func run() -> void:
	var world := GameWorld.new()
	root.add_child(world)
	world.set_physics_process(false)
	var player = load("res://scenes/player.tscn").instantiate()
	player.use_keyboard = false
	root.add_child(player)
	player.set_physics_process(false)
	player.set_process(false)
	player.camera.position = Vector3(0, 1.6, 0)
	var rifle = player.get_node("Camera/Rifle")
	rifle.set_process(false)
	rifle.set_physics_process(false)
	var game = load("res://scripts/match.gd").new()
	var stress = load("res://scripts/combat_stress.gd").new()
	stress.world = world
	stress.player = player
	stress.rifle = rifle
	stress.game = game
	root.add_child(stress)
	stress.set_process(false)
	stress.set_physics_process(false)
	await physics_frame
	var head: Vector3 = player.camera.global_position
	var start := head + Vector3(0.5, 0, -4)
	fire(world, stress, 2, start)
	check(stress.suppression > 0.15, "First-tick rifle near miss suppresses")
	stress._process(0.1)
	check(player.view_shake.length() > 0.0 and rifle.suppression > 0.0 and stress._screen.visible, "Pressure drives camera, weapon and vignette")
	var pressure: float = stress.suppression
	for i in 3:
		world.notification(Node.NOTIFICATION_PHYSICS_PROCESS)
		stress._physics_process(1.0 / 60.0)
	check(is_equal_approx(stress.suppression, pressure), "A bullet does not repeatedly add pressure")
	stress._process(0.2)
	check(is_equal_approx(stress.suppression, pressure), "Recovery waits for quiet period")
	stress._process(4.0)
	check(stress.suppression == 0.0, "Suppression fully recovers")
	stress.reset()
	fire(world, stress, 4, start, true)
	check(stress.suppression == 0.0, "Own fire never suppresses")
	stress.reset()
	fire(world, stress, 4, start)
	check(stress.suppression > pressure * 1.5, "Sniper round suppresses more than rifle")
	stress.reset()
	fire(world, stress, 5, start)
	for i in 3:
		world.notification(Node.NOTIFICATION_PHYSICS_PROCESS)
		stress._physics_process(1.0 / 60.0)
	check(stress.suppression > 0.0 and stress.suppression <= Gear.stats_of("shotgun").suppression, "Pellets share one pressure budget")
	stress.reset()
	fire(world, stress, 4, head + Vector3(8, 0, -4))
	check(stress.suppression == 0.0, "Distant bullet does not suppress")
	var wall := Kit.panel(Kit.CONCRETE, Vector3(-4, 0, -3.5), Vector3.BACK, 8, 4, 0.4)
	world.add_child(wall)
	world.adopt(wall)
	await physics_frame
	stress.reset()
	fire(world, stress, 2, head + Vector3(0.5, 0, -5))
	check(stress.suppression == 0.0, "Stopped round does not suppress through intact cover")
	stress.reset()
	stress._on_exploded(null, head + Vector3(1, 0, 0), Vector3.UP, true)
	check(stress._trauma > 0.2, "Nearby explosion gives substantial shake")
	stress.reset()
	stress._on_exploded(null, head + Vector3(500, 0, 0), Vector3.UP, true)
	check(stress._trauma == 0.0, "Distant explosion gives no shake")
	stress.flash(head + Vector3(0, 0, -1), 0.35, 6.0)
	check(stress._trauma > 0.0, "Visible nearby flash gives shake")
	stress.reset()
	stress.flash(head + Vector3(0, 0, 1), 0.35, 6.0)
	check(stress._trauma == 0.0, "Flash behind the head gives no visual flinch")
	stress.reset()
	game.grenade_detonated.emit("flash", head + Vector3(0, 0, -1))
	var front_flash: float = stress._trauma
	check(front_flash > 0.2, "Flashbang detonation signal drives camera shake")
	stress.reset()
	game.grenade_detonated.emit("flash", head + Vector3(0, 0, 1))
	check(stress._trauma > 0.0 and stress._trauma < front_flash, "Looking away reduces flashbang shake")
	stress.reset()
	game.grenade_detonated.emit("flash", head + Vector3(0, 0, -5))
	check(stress._trauma == 0.0, "Solid cover blocks flashbang shake")
	stress.reset()
	game.grenade_detonated.emit("frag", head + Vector3(1, 0, 0))
	check(stress._trauma > 0.5, "Frag detonation signal drives camera shake")
	stress.reset()
	# Suppression affects the actual barrel direction even with the sights raised.
	rifle.aim = 1.0
	rifle.suppression = 0.0
	var steady_barrel: Vector3 = rifle.barrel_way()
	rifle.suppression = 1.0
	check(rifle.barrel_way().angle_to(steady_barrel) > 0.005, "Suppression sways the aimed barrel")
	stress.reset()
	stress.suppress(10.0)
	check(stress.suppression == 1.0, "Pressure caps at one")
	player.scouting = true
	stress._process(0.1)
	check(stress.suppression == 0.0 and player.view_shake == Vector3.ZERO and rifle.suppression == 0.0 and not stress._screen.visible, "Scouting clears all effects")
	player.scouting = false
	stress.suppress(0.6)
	game.phase_began.emit(MatchRules.FIGHT)
	check(stress.suppression == 0.0 and stress._shots.is_empty(), "Phase transition resets effects and tracked rounds")
	stress.suppress(0.6)
	game._on = true
	game._gone[1] = true
	stress._process(0.1)
	check(stress.suppression == 0.0 and player.view_shake == Vector3.ZERO and rifle.suppression == 0.0, "Death clears first-person effects")
	stress.queue_free()
	game.free()
	player.queue_free()
	world.queue_free()
	await process_frame
	print("Suppression checks: %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))

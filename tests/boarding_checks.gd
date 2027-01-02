extends SceneTree
## Windows Godot: --headless --path game --script ../tests/boarding_checks.gd

var failures := 0
var play

func _initialize() -> void:
	create_timer(90.0).timeout.connect(quit.bind(1))
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	print("ok   " if ok else "FAIL ", message)
	failures += int(not ok)

func steps(count: int) -> void:
	for i in count:
		await physics_frame

func look(at: Vector3) -> void:
	var way: Vector3 = at - play.player.camera.global_position
	play.player.rotation.y = atan2(-way.x, -way.z)
	play.player._pitch = atan2(way.y, Vector2(way.x, way.z).length())
	play.player.camera.rotation.x = play.player._pitch

func run() -> void:
	play = load("res://scenes/play.tscn").instantiate()
	root.add_child(play)
	while play.has_node("WarmUp"):
		await process_frame
	play.player.set_physics_process(false)
	await steps(60)
	var windows = play.get_node("Windows")
	check(not Gear.ITEMS.has("plank"), "Planks are outside inventory equipment")
	var supplies := 0
	for thing in play.props._states:
		if thing.get_meta("kind", "") == "plank":
			supplies += 1
	check(supplies > 0, "Physical plank supplies are available")
	var pane := Kit.panel(Kit.GLASS, Vector3(49, 20.7, 48), Vector3.BACK, 2, 2, 0.01)
	play.world.add_child(pane)
	var empty_nodes: Array[Node] = []
	windows._add(pane, empty_nodes, empty_nodes)
	var opening = windows.all().back()
	var aim: Vector3 = pane.to_global(Vector3(1, 0.8, 0))
	var eye: Vector3 = pane.to_global(Vector3(1, 0.8, 1.4))
	play.player.global_position = eye - Vector3.UP * (play.player.STAND_HEIGHT - play.player.EYES_BELOW_TOP)
	look(aim)
	var furniture = load("res://scripts/furniture.gd")
	var plank := furniture.make("plank") as RigidBody3D
	play.world.add_child(plank)
	plank.global_position = eye + Vector3(0, -0.15, -0.5)
	play.props.adopt(plank)
	await steps(3)
	check(play.carry.can_lift(plank), "A plank is carried in one hand")
	plank.global_position = eye + Vector3(0, -0.15, -0.5)
	play.carry.pick_up(plank)
	check(not play.rifle.is_busy(), "Weapon is ready for pickup")
	if play.carry.thing:
		play.carry._grab()
	check(play.carry.thing == plank, "Plank picked up without an inventory slot")
	check(not play._boarding_target().is_empty(), "A carried plank offers window boarding")
	var inventory_before: Dictionary = play.game.pack.items.duplicate()
	play.use()
	await steps(2)
	check(opening.boards.size() == 1, "F attaches a plank across the window")
	check(not play.carry.is_busy() and not is_instance_valid(plank), "Placement consumes the carried physical plank")
	check(play.game.pack.items == inventory_before, "Boarding leaves inventory unchanged")
	var offer: Dictionary = windows.in_reach(eye, eye.direction_to(aim), true)
	check(not offer.is_empty() and offer.place != 0, "The next plank selects another free position")
	var blocker := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(0.6, 0.6, 0.2)
	blocker.add_child(shape)
	play.add_child(blocker)
	blocker.global_position = eye.lerp(aim, 0.5)
	await steps(2)
	check(windows.in_reach(eye, eye.direction_to(aim), true).is_empty(), "Cannot board through a solid obstruction")
	blocker.queue_free()
	await steps(2)
	for i in windows.room_for(opening):
		windows.nail_up(opening, i)
	check(windows.in_reach(eye, eye.direction_to(aim), true).is_empty(), "Full windows offer no more boards")
	check(windows.in_reach(pane.to_global(Vector3(1, 0.8, -1)), Vector3.BACK, true).is_empty(), "Cannot board from outside")
	print("Boarding failures ", failures)
	play.queue_free()
	await steps(3)
	quit(int(failures > 0))

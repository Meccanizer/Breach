extends SceneTree
## Doors open and shut with a charge, a medkit or something carried out, and none of it is put away.
## BREACH_QUIET=1 godot --headless --path game --script ../tests/hands_full_checks.gd

var failures := 0
var scene


func _initialize() -> void:
	create_timer(60.0).timeout.connect(quit.bind(1))
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("ok   " if ok else "FAIL ", what)
	failures += int(not ok)


func press(code: int) -> void:
	var key := InputEventKey.new()
	key.physical_keycode = code
	key.pressed = true
	scene._unhandled_key_input(key)


func steps(count: int) -> void:
	for i in count:
		await physics_frame


func run() -> void:
	var session = root.get_node("Session")
	session.changes_scene = false
	session.players = {1: {"name": "Me", "team": 0}, 2: {"name": "Other", "team": 1}}
	session.begin_round()
	scene = load(session.PLAY).instantiate()
	root.add_child(scene)
	while scene.has_node("WarmUp"):
		await process_frame
	var game = scene.game
	var player = scene.player
	game._on_asked(2, [], &"loaded")
	await steps(15)
	game._lead(10.0)
	game._lead(40.0)
	check(game.phase == MatchRules.FIGHT, "Fight phase")
	game.pack.items.clear() # whatever the dice gave the role, there is room for these two
	game._packs[1].items.clear()
	game.give_item("charge")
	game.give_item("medkit")
	player.held = false
	player.set_physics_process(false)
	# stand in front of a shut door that can be used
	var door
	var out := Vector3.ZERO
	for one in scene.doors._doors:
		if scene.doors._is_usable(one) and not scene.doors.is_open(one):
			var middle: Vector3 = one.global_transform * Vector3(one.columns * one.piece_size() / 2 if one.has_method("piece_size") else 0.5, 1.45, 0)
			for side: float in [1.0, -1.0]:
				var eye: Vector3 = middle + one.global_basis.z * side * 1.0
				if scene.doors.faced(eye, (middle - eye).normalized()) == one:
					door = one
					out = one.global_basis.z * side
					player.global_position = eye - (player.camera.global_position - player.global_position)
					player.look_at(player.global_position - out)
					break
		if door:
			break
	check(door != null, "Found a door to stand at")
	player.camera.rotation.x = 0.0
	game._rules.place(1, player.global_position) if game._rules.has_method("place") else null
	await steps(4)
	var face := func() -> bool: return scene.doors.in_reach(player.camera.global_position, player.aim_dir()) == door
	check(face.call(), "Faces it")

	scene.hold_charge("charge")
	await steps(3)
	check(scene.charge_hands.is_out(), "Charge is out")
	press(KEY_F)
	await steps(50)
	check(scene.doors.is_open(door), "Charge out: opens")
	check(scene.charge_hands.is_out(), "and the charge stays out")
	scene.world.use_door(door, player.camera.global_position)
	await steps(60)
	check(not scene.doors.is_open(door), "Shut again")
	scene.put_charge_away()
	await steps(3)

	check(game.equip_medkit(), "Medkit is out")
	await steps(3)
	press(KEY_F)
	await steps(50)
	check(scene.doors.is_open(door), "Medkit out: opens")
	check(game.medkit_equipped, "and the medkit stays out")
	scene.world.use_door(door, player.camera.global_position)
	game.cancel_medkit()
	await steps(60)

	var thing: RigidBody3D
	for one in scene.props._states:
		if scene.carry.can_lift(one):
			thing = one
			break
	check(thing != null, "Found something to carry")
	scene.carry.thing = thing
	scene.carry._doing = 2
	scene.carry.set_physics_process(false)
	thing.freeze = true
	thing.global_position = player.camera.global_position + player.aim_dir() * 0.4
	await steps(3)
	press(KEY_F)
	await steps(50)
	check(scene.doors.is_open(door), "Carrying: opens, seen past what is carried")
	check(scene.carry.thing == thing and scene.carry._doing == 2, "and it is not set down")
	quit(mini(failures, 1))

extends SceneTree
## Furniture is taken in both hands, turned, and put down only where it can stand.
## BREACH_QUIET=1 godot --headless --path game --script ../tests/haul_checks.gd

var failures := 0
var scene
var furniture ## loaded late: it needs the autoloads


func _initialize() -> void:
	create_timer(45.0).timeout.connect(quit.bind(1))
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


func look(at: Vector3) -> void:
	var player = scene.player
	var way: Vector3 = at - player.camera.global_position
	player.rotation.y = atan2(-way.x, -way.z)
	player._pitch = atan2(way.y, Vector2(way.x, way.z).length())
	player.camera.rotation.x = player._pitch


func box(size: Vector3, at: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	body.add_child(shape)
	scene.add_child(body)
	body.global_position = at
	return body


func make(kind: String, at: Vector3) -> RigidBody3D:
	var thing := furniture.make(kind) as RigidBody3D
	scene.world.add_child(thing)
	thing.global_position = at
	scene.props.adopt(thing)
	return thing


func run() -> void:
	furniture = load("res://scripts/furniture.gd")
	scene = load("res://scenes/play.tscn").instantiate()
	root.add_child(scene)
	while scene.has_node("WarmUp"):
		await process_frame
	var haul = scene.haul
	var player = scene.player
	player.set_physics_process(false)
	# up where nothing is in the way: a floor of 8 by 8 meters with a wall at its end
	box(Vector3(8, 1, 8), Vector3(50, 19.5, 50))
	box(Vector3(8, 3, 0.2), Vector3(50, 21.5, 46.1))
	player.global_position = Vector3(50, 20, 51)
	var chair := make("chair", Vector3(50, 20.01, 49.2))
	var sofa := make("sofa_bed", Vector3(47.5, 20.01, 52))
	var piano := make("piano", Vector3(52.5, 20.01, 52))
	await steps(30)

	check(not haul.can_take(piano), "A piano is too heavy")
	check(haul.can_take(sofa), "A sofa is not")
	check(not scene.carry.can_lift(chair), "One hand no longer takes a chair")
	look(chair.global_position + Vector3.UP * 0.45)
	await steps(2)
	check(haul.in_reach(player.camera.global_position, player.aim_dir()) == chair, "Looks at the chair")
	check(scene.hint.thing == chair and scene.hint.key == Settings_label("Y"), "and is told the key")
	press(KEY_Y)
	await steps(3)
	check(haul.thing == chair, "Takes it")
	check(not chair.visible and chair.collision_layer == 0, "It is out of the way")
	check(haul._view != null and haul._view.get_child_count() > 0, "One sees it in hand")
	check(haul._ghost != null and haul._ghost.get_child_count() > 0, "and a ghost")
	check(scene.rifle.holding and scene.rifle.stowed, "The gun is away")

	look(Vector3(50, 20, 49))
	await steps(2)
	await process_frame
	check(haul.fits, "Fits on free floor")
	check(haul._paint.get_shader_parameter("color") == haul.GOOD, "green there")
	var before: Basis = haul.at.basis
	press(KEY_R)
	await steps(2)
	check(absf(before.z.angle_to(haul.at.basis.z) - haul.TURN) < 0.01, "R turns it by one step")
	press(KEY_T)
	await steps(2)
	check(absf(haul.at.basis.y.y) < 0.01, "T tips it over")
	check(haul.fits, "and it still fits")
	for i in 3:
		press(KEY_T)
	await steps(2)
	check(haul.at.basis.y.y > 0.99, "Four times and it stands again")

	player._pitch = 0.9
	player.camera.rotation.x = 0.9
	player.rotation.y = PI
	player.global_position = Vector3(50, 20, 53.8) # at the edge: nothing below
	await steps(2)
	await process_frame
	check(not haul.fits, "Not in the air")
	check(haul._paint.get_shader_parameter("color") == haul.BAD, "red there")
	for key: int in [KEY_E, KEY_X, KEY_Y, KEY_1, KEY_V, KEY_G]:
		press(key)
	scene.carry.drop()
	scene.drop_held()
	await steps(3)
	check(haul.thing == chair, "and no key lets go of it there")

	player.global_position = Vector3(50, 20, 51)
	look(sofa.global_position + Vector3(0, 0.3, 0))
	player.global_position = Vector3(48.6, 20, 51)
	look(sofa.global_position)
	await steps(2)
	var inside: bool = haul.can_stand(chair, Transform3D(Basis(), sofa.global_position), haul._but(chair, false), player.camera.global_position)
	check(not inside, "Not inside other furniture")

	player.global_position = Vector3(50, 20, 48)
	look(Vector3(50, 20.9, 46.2))
	await steps(2)
	check(haul.fits, "Aimed at a wall it goes in front of it")
	press(KEY_E)
	await steps(40)
	check(haul.thing == null, "Put down")
	check(chair.visible and chair.collision_layer == 1 and not chair.has_meta("held") and not chair.freeze, "It is a thing like any other again")
	check(absf(chair.global_position.y - 20.0) < 0.03 and chair.global_basis.y.y > 0.99, "and stands on the floor")
	check(not scene.rifle.holding, "The gun comes back")

	# shot to pieces in the hands
	look(chair.global_position + Vector3.UP * 0.4)
	await steps(2)
	press(KEY_Y)
	await steps(2)
	check(haul.thing == chair, "Taken again")
	scene.props._remove(scene.props.state_of(chair))
	await steps(3)
	check(haul.thing == null and haul._loads.is_empty() and not scene.rifle.holding, "Gone: the hands are free")

	# every kind can be taken and stands where it was put
	player.global_position = Vector3(50, 20, 52)
	look(Vector3(50, 20, 49.5))
	sofa.queue_free()
	piano.queue_free()
	await steps(3)
	var kinds: Array = furniture.SIZES.keys() + furniture._read(furniture.HOUSE_FACTS).keys()
	var bad: Array[String] = []
	var tried := 0
	for kind: String in kinds:
		if kind in furniture.FLAT or furniture.is_fixed(kind):
			continue
		var one := make(kind, Vector3(50, 20.0, 48.5))
		if haul.can_take(one):
			tried += 1
			haul.begin(scene.game._me, one)
			for tips in 2:
				await steps(1)
				haul._aim()
				if not haul.fits:
					bad.append("%s %s no room" % [kind, "tipped" if tips else "upright"])
				haul.tip()
			haul.tip()
			haul.tip()
			haul._aim()
			if haul.place():
				await steps(25)
				if is_instance_valid(one) and (absf(one.global_position.y - 20.0) > 0.05 or one.global_basis.y.y < 0.99):
					bad.append("%s fell to %s" % [kind, one.global_position])
			else:
				haul.finish(scene.game._me, haul.at)
		one.queue_free()
		await steps(1)
	print("tried ", tried, " kinds; ", bad)
	check(tried > 30 and bad.is_empty(), "Every kind stands where it is put")
	print("Furniture failures ", failures)
	scene.queue_free()
	await steps(5)
	quit(mini(failures, 1))


func Settings_label(key: String) -> String:
	return root.get_node("Settings").label_for(key)

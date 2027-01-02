extends SceneTree
## Furniture is taken in both hands, turned, and put down only where it can stand.
## BREACH_QUIET=1 godot --headless --path game --script ../tests/haul_checks.gd

var failures := 0
var scene
var furniture ## loaded late: it needs the autoloads


func _initialize() -> void:
	create_timer(110.0).timeout.connect(quit.bind(1))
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
	check(scene.hint.thing == chair and scene.hint.key == Settings_label("F"), "and is told the key")
	press(KEY_F)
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
	var turn_before: Basis = haul.turn
	# Headless Windows has no captured mouse or physical keyboard state, so exercise
	# the elapsed-time rotation directly. Held input and UI gating are manual checks.
	haul.spin_held(0.2)
	check(absf(turn_before.z.angle_to(haul.turn.z) - PI * 0.15) < 0.01, "Held rotation advances continuously with elapsed time")

	haul.turn = turn_before
	press(KEY_G)
	await steps(2)
	check(absf(haul.at.basis.y.y) < 0.01, "G tips it over")
	check(haul.fits, "and it still fits")
	for i in 3:
		press(KEY_G)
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
	for key: int in [KEY_E, KEY_F, KEY_X, KEY_T, KEY_Y, KEY_1, KEY_V]:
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
	press(KEY_T)
	await steps(40)
	check(haul.thing == null, "Put down")
	check(chair.visible and chair.collision_layer == 1 and not chair.has_meta("held") and not chair.freeze, "It is a thing like any other again")
	check(absf(chair.global_position.y - 20.0) < 0.03 and chair.global_basis.y.y > 0.99, "and stands on the floor")
	check(not scene.rifle.holding, "The gun comes back")

	# shot to pieces in the hands
	look(chair.global_position + Vector3.UP * 0.4)
	await steps(2)
	press(KEY_T)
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
	await stacking()
	await clutter()
	print("Furniture failures ", failures)
	scene.queue_free()
	await steps(5)
	quit(mini(failures, 1))


## Takes it in hand, looks there and puts it down. Whether the ghost was green.
func put(thing: RigidBody3D, at: Vector3, turn := Basis(), from := Vector3(50, 20, 51)) -> bool:
	var haul = scene.haul
	scene.player.global_position = from
	haul.begin(scene.game._me, thing)
	look(at)
	haul.turn = turn
	await steps(2)
	haul._aim()
	var placed: bool = haul.place()
	if not placed:
		haul.finish(scene.game._me, Transform3D(Basis(), Vector3(53, 20.01, 53)))
	return placed


func upright(thing: RigidBody3D) -> bool:
	return thing.global_basis.y.y > 0.98


func stacking() -> void:
	var haul = scene.haul
	# what goes on what, and how high its lowest point must end up at least
	for pair: Array in [["dining_table", "dining_table", 0.7], ["chair", "dining_table", 0.7], ["crate", "wardrobe", 1.9],
			["stool", "stool", 0.4], ["chair", "chair", 0.4], ["nightstand", "coffee_table", 0.45], ["dining_table", "stool", -1.0],
			["chair", "sofa_bed", 0.4], ["crate", "armchair", 0.35], ["coffee_table", "crate", 0.1]]:
		var lower := make(pair[1], Vector3(50, 20.01, 49.2))
		var upper := make(pair[0], Vector3(53, 20.01, 49))
		await steps(20)
		var was := lower.global_position
		var bounds: AABB = lower.global_transform * scene.carry.box_of(lower)
		var aim := Vector3(bounds.get_center().x, bounds.end.y, bounds.get_center().z)
		if pair[1] in ["chair", "sofa_bed", "armchair"]: # the seat, in front of the back
			aim = Vector3(bounds.get_center().x, 20.46, bounds.get_center().z + 0.08)
		var green := await put(upper, aim)
		var put_at := upper.global_position
		await steps(180)
		var high: float = (upper.global_transform * scene.carry.box_of(upper)).position.y - 20.0
		var still := upper.global_position.distance_to(put_at) < 0.06 and upright(upper) and lower.global_position.distance_to(was) < 0.03 and upright(lower)
		if pair[2] < 0.0:
			check(not green or still, "%s on %s: refused, or stays (green %s)" % [pair[0], pair[1], green])
		else:
			check(green and still and high > pair[2], "%s on %s stays put (green %s, %.2f high, moved %.3f, lower %.3f)" % [pair[0], pair[1], green, high,
					upper.global_position.distance_to(put_at), lower.global_position.distance_to(was)])
		upper.free()
		lower.free()
		await steps(2)

	# on its side on another on its side
	var lower := make("wardrobe", Vector3(50, 20.01, 48.6))
	await steps(5)
	var side := Basis(Vector3.BACK, PI / 2)
	check(await put(lower, Vector3(50, 20, 48.8), side), "A wardrobe on its side on the floor")
	await steps(90)
	var upper := make("wardrobe", Vector3(53, 20.01, 49))
	await steps(2)
	var top: float = (lower.global_transform * scene.carry.box_of(lower)).end.y
	var green := await put(upper, Vector3(50, top, 48.8), side)
	var put_at := upper.global_position
	await steps(180)
	check(green and upper.global_position.distance_to(put_at) < 0.12 and upper.global_position.y > top - 0.1, "and another one on it") # the lower one lies a little askew
	upper.free()
	lower.free()

	# high on the side of it means on top of it
	lower = make("wardrobe", Vector3(50, 20.01, 48.4))
	upper = make("crate", Vector3(53, 20.01, 49))
	await steps(20)
	var front: float = (lower.global_transform * scene.carry.box_of(lower)).end.z
	green = await put(upper, Vector3(50, 21.75, front), Basis(), Vector3(50, 20, 50.4))
	check(green and upper.global_position.y > 21.9, "Looking high at its side puts it on top: %s" % upper.global_position)
	await steps(60)

	# the one below goes
	haul.begin(scene.game._me, lower)
	await steps(90)
	check(upper.global_position.y < 20.1, "Taken from under it, it falls: %s" % upper.global_position)
	haul.finish(scene.game._me, Transform3D(Basis(), Vector3(53, 20.01, 53)))
	upper.free()
	lower.free()
	lower = make("dining_table", Vector3(50, 20.01, 49.2))
	upper = make("chair", Vector3(53, 20.01, 49))
	await steps(20)
	check(await put(upper, Vector3(50, 20.76, 49.2)), "A chair on the table again")
	await steps(200)
	check(upper.sleeping and lower.sleeping, "Both fall asleep")
	scene.props._remove(scene.props.state_of(lower))
	await steps(90)
	check(upper.global_position.y < 20.3, "Destroyed under it, it falls: %s" % upper.global_position)
	upper.free()


func clutter() -> void:
	var haul = scene.haul
	var table := make("dining_table", Vector3(50, 20.01, 48))
	await steps(20)
	scene.props._fall_apart(scene.props.state_of(table), Vector3(50, 20.5, 48), Vector3.RIGHT * 0.2)
	await steps(150)
	var pieces: Array = scene.props._pieces.duplicate()
	var middle := Vector3.ZERO
	var biggest: RigidBody3D = pieces[0].thing
	for one in pieces:
		if one.thing.mass > biggest.mass:
			biggest = one.thing
	middle = biggest.global_position
	var bottle := make("radio", Vector3(middle.x, 20.3, middle.z))
	await steps(30)
	check(pieces.size() > 3, "A table in pieces: %d" % pieces.size())
	var chest := make("nightstand", Vector3(53, 20.01, 49))
	await steps(5)
	var green := await put(chest, Vector3(middle.x, 20, middle.z))
	check(green, "Pieces are not in the way")
	check(chest.global_position.y < 20.05, "and it does not climb onto them: %s" % chest.global_position)
	var fastest := 0.0
	for i in 120:
		await physics_frame
		for one in scene.props._pieces:
			fastest = maxf(fastest, one.thing.linear_velocity.length())
		fastest = maxf(fastest, chest.linear_velocity.length())
	check(fastest < 4.0 and upright(chest) and chest.global_position.distance_to(Vector3(middle.x, 20, middle.z)) < 0.4,
			"nothing flies off: %.1f m/s, at %s, meant for %s, upright %s" % [fastest, chest.global_position, middle, upright(chest)])
	chest.free()
	bottle.queue_free()

	var wardrobe := make("wardrobe", Vector3(50, 20.01, 49))
	await steps(20)
	var eye: Vector3 = Vector3(50, 21.6, 51)
	var held := make("chair", Vector3(53, 20.01, 49))
	await steps(5)
	var but: Array[RID] = [held.get_rid()]
	check(not haul.can_stand(held, Transform3D(Basis(), Vector3(50, 20.005, 49)), but, eye), "Still not inside whole furniture")
	check(not haul.can_stand(held, Transform3D(Basis(), Vector3(51.5, 20.6, 49.5)), but, eye), "nor in mid-air")
	check(not haul.can_stand(held, Transform3D(Basis(), Vector3(50.8, 20.6, 49)), but, eye), "nor stuck to the side of something")
	check(not haul.can_stand(held, Transform3D(Basis(), Vector3(50, 20.005, 46.25)), but, eye), "nor in a wall")
	scene.player.global_position = Vector3(51.5, 20, 49.5)
	await steps(2)
	check(not haul.can_stand(held, Transform3D(Basis(), Vector3(51.5, 20.005, 49.5)), but, eye), "nor in a person")
	check(not haul.can_stand(held, Transform3D(Basis(), Vector3(51.5, 21.815, 49.5)), but, eye + Vector3.UP), "nor on a head")
	scene.player.global_position = Vector3(50, 20, 51)
	wardrobe.free()
	held.free()


func Settings_label(key: String) -> String:
	return root.get_node("Settings").label_for(key)

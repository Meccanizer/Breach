extends SceneTree
## After importing the project, run from the repository root with
## godot --headless --path game --script ../tests/round_checks.gd

var failed := false


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(message)


func run() -> void:
	var invite := JoinCode.make("192.168.1.7", "203.0.113.7", 24565, 12345, 24566, true)
	var decoded := JoinCode.read(invite)
	check(decoded.needs_answer and decoded.outer == 24566 and decoded.secret == 12345, "Host code")
	var reply := JoinCode.make_answer("203.0.113.8", 24567)
	check(JoinCode.read_answer(reply) == {"address": "203.0.113.8", "port": 24567}, "Answer code")
	check(JoinCode.read_answer(invite).is_empty(), "Host code is not an answer")
	var empty := Gear.Pack.new()
	check(empty.speed_multiplier() > 1.0, "Empty pack speed boost")
	for role in Gear.ROLES:
		var pack := Gear.Pack.of_role(role)
		var about: Dictionary = Gear.ROLES[role]
		check(pack.count_magazines() == about.magazines + about.sidearm_magazines - 2 and pack.rounds[pack.guns[0]] == Gear.magazine_of(pack.guns[0]) and pack.count_magazines() <= pack.room(), role + " magazines")
		check(pack.items.get("medkit") == 1, role + " medkit")
		if role == "breacher":
			check(pack.items.strip == 5 and pack.items.charge == 2, "Breacher charges")
		var speed := pack.speed_multiplier()
		check(speed < 1.0 and speed == Gear.Pack.from_data(pack.to_data()).speed_multiplier(), "Pack speed")
		pack.spend("medkit")
		check(pack.speed_multiplier() > speed, "Spending equipment restores speed")
		check(pack.take("medkit"), role + " can replace a used kit")
	var session = root.get_node("Session")
	session.changes_scene = false
	for team in [1, 0]:
		session.practice(team)
		session.round.dice = 782
		var scene = load("res://scenes/play.tscn").instantiate()
		var game = scene.get_node("Match")
		game.times[0] = 0.1
		root.add_child(scene)
		while scene.has_node("WarmUp"):
			await process_frame
		for frame in 18:
			await physics_frame
		check(game.may_move() and not game.may_fight(), "Preparation movement")
		check(game.time_left > 34 and game.time_left <= 35, "Loot timer")
		check(scene.barriers.is_up and scene.barriers.visible, "House boundary")
		check(game.may_interact(1) == (team == 1), "Scouts cannot enter or interact")
		var speeds := [250, 290, 600, 720, 1000, 280, 320, 400, 330, 850, 700, 60, 745, 340, 690]
		for gun in speeds.size():
			check(is_equal_approx(scene.world.bullet_speed(gun), speeds[gun]), "Muzzle speed")
		var loot = scene.loot
		var kinds := {}
		var base := int((loot._next + 3) / 4.0)
		var rng := RandomNumberGenerator.new()
		for number in loot.numbers():
			var item: String = loot.item_of(number)
			kinds[item] = true
			if Gear.is_gun(item):
				rng.seed = hash([session.round.dice, "spares", number])
				for i in rng.randi_range(1, 3):
					var spare: int = base + 3 * (number - 1) + i
					check(loot.item_of(spare) == "ammo_" + item and loot.rounds_of(spare) == Gear.magazine_of(item), "Matching full spare for " + item)
			check(loot._inside(loot.node_of(number).global_position), "Outdoor loot")
		for kind in load("res://scripts/gear.gd").ITEMS:
			if kind in ["lmg", "ammo_lmg"]:
				check(not kinds.has(kind), "Attacker-only loot in house: " + kind)
			else:
				check(kinds.has(kind), "Missing " + kind)
		if team == 1:
			for rounds in [15, 9]:
				game.want(loot.drop("pistol", rounds, scene.player.global_position + Vector3.UP))
			for pack in [game.pack, game._packs[1]]:
				check(pack.guns.size() == 1 and pack.magazines.get("pistol") == [9], "Duplicate gun")
			var tested := false
			for door in scene.doors._doors:
				var id = scene.world.panel_number(door)
				scene.world.set_door(door, 0, 0)
				game._hear_door(1, id, scene.player.global_position, true)
				var target = scene.world.door_target(door)
				if target == 0:
					continue
				game._hear_door(1, id, scene.player.global_position, true)
				game._hear_door(1, id, scene.player.global_position, false)
				check(scene.world.door_target(door) == target, "Contested door")
				tested = true
				break
			check(tested, "No usable door")
			var post = scene.world.get_node("Posts").get_child(0)
			scene.world.blast(post, post.global_position + Vector3.UP * 1.1, true)
			await physics_frame
			check(post.hole_area() > 0 and post.layers != 0, "Corner damage")
		var start: Vector3 = scene.player.global_position
		scene.player.use_keyboard = false
		scene.player.move_input = Vector2(0, 1)
		for frame in 12:
			await physics_frame
		check(start.distance_to(scene.player.global_position) > 0.2, "Player stuck after joining")
		scene.queue_free()
		await process_frame
		await process_frame
	# Give the audio mixer time to release the last round's ambience and countdown.
	await create_timer(0.1).timeout
	print("Round checks ", "failed" if failed else "passed")
	quit(int(failed))

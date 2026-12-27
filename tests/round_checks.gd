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
	var session = root.get_node("Session")
	session.changes_scene = false
	for team in [1, 0]:
		session.practice(team)
		session.round.dice = 782
		var scene = load("res://scenes/play.tscn").instantiate()
		var game = scene.get_node("Match")
		game.times[0] = 0.1
		root.add_child(scene)
		for frame in 18:
			await physics_frame
		check(game.may_move() and not game.may_fight(), "Preparation movement")
		check(game.time_left > 34 and game.time_left <= 35, "Loot timer")
		check(scene.barriers.is_up, "House boundary")
		check(game.may_interact(1) == (team == 1), "Scouts cannot enter or interact")
		for gun in 6:
			check(is_equal_approx(scene.world.bullet_speed(gun), 400.0), "Muzzle speed")
		var loot = scene.loot
		var kinds := {}
		for number in loot.numbers():
			kinds[loot.item_of(number)] = true
			check(loot._inside(loot.node_of(number).global_position), "Outdoor loot")
		for kind in load("res://scripts/gear.gd").ITEMS:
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
	print("Round checks ", "failed" if failed else "passed")
	quit(int(failed))

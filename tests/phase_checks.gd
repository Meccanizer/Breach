extends SceneTree
## godot --headless --path game --script ../tests/phase_checks.gd
## A real host scene with synthetic peers. Requests go through the same dispatcher as network input.

var failed := 0
var checks := 0
var play
var game
var session


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		push_error(message)


func panel(material: int, feet: Vector3, distance: float) -> BreakablePanel:
	var wall := Kit.panel(material, feet + Vector3(-1, 0, -distance), Vector3.BACK, 2, 3, 0.05)
	play.world.add_child(wall)
	play.world.adopt(wall)
	return wall


func move_to(id: int, feet: Vector3) -> void:
	var state: PackedFloat32Array = game._my_state()
	state[1] = feet.x
	state[2] = feet.y
	state[3] = feet.z
	game._on_asked(id, [state], &"me")


func shoot(id: int, allowed: bool) -> void:
	var pack: Gear.Pack = game._packs[id]
	var weapon := pack.guns[0]
	var before: int = pack.rounds[weapon]
	game._on_asked(id, [Gear.stats_of(weapon).gun, game._place_of(id) + Vector3.UP, Vector3.UP, 88], &"shot")
	check(pack.rounds[weapon] == before - int(allowed), "Host shot permission for %d in phase %d" % [id, game.phase])


func hit(by: int, id: int) -> void:
	game.hurt(id, 1, 0, 500.0, game._place_of(id) + Vector3.UP, Vector3.FORWARD, by)


func run() -> void:
	session = root.get_node("Session")
	session.changes_scene = false
	# A small team and a large one exercise both sides of the Fight friendly-fire rule.
	for id in range(1, 9):
		session.players[id] = {"name": "Peer %d" % id, "team": 0 if id <= 2 else 1}
	session.begin_round()
	session.round.dice = 782
	play = load("res://scenes/play.tscn").instantiate()
	root.add_child(play)
	game = play.game
	for id in range(2, 9):
		game._on_asked(id, [], &"loaded")
	for frame in 15:
		await physics_frame
	check(game.phase == MatchRules.COUNTDOWN and play.player.held and play.rifle.held_back, "Countdown locks")
	var cover: MeshInstance3D = play.get_node("Windows/PreparationStripes")
	check(cover.visible and cover.material_override.get_shader_parameter("opaque"), "Attackers cannot see through prep windows")
	game.give_item("strip")
	play.hold_charge("strip")
	check(not play.charge_hands.is_out() and not play.melee.strike(), "Countdown blocks charges and melee")
	shoot(2, false)
	game._lead(game.time_left + 0.1)

	# Use isolated panels away from the furnished house for reproducible rays.
	var feet := Vector3(50, 5, 50)
	var defender := feet + 10 * Vector3.RIGHT
	var pane := panel(Kit.GLASS, defender, 1.0)
	var wall := panel(Kit.DRYWALL, feet, 1.5)
	var behind := panel(Kit.WOOD, feet, 2.0)
	play.player.set_physics_process(false)
	play.player.global_position = feet
	play.player.rotation = Vector3.ZERO
	move_to(3, defender)
	move_to(2, defender + Vector3.RIGHT)
	for frame in 4:
		await physics_frame
	check(play.barriers.is_up and play.player.scouting and not play.player.held and play.rifle.held_back, "Scouting keeps movement and barriers")
	check(not play.melee.strike(), "Scouts cannot melee")
	var scout_smoke: int = game._packs[2].items.get("smoke", 0)
	var next_loot: int = game.loot._next
	game._on_asked(2, ["smoke", -1], &"lay")
	check(game._packs[2].items.get("smoke", 0) == scout_smoke and game.loot._next == next_loot, "Host rejects scout inventory drops")
	shoot(2, false)
	var blow := [defender + Vector3.UP * 1.5, Vector3.FORWARD, false]
	game._on_asked(2, [blow[0] + Vector3.RIGHT * 0.65, Vector3.FORWARD, false], &"blow")
	await physics_frame
	check(pane.hole_area() == 0, "Host rejects scout melee")
	game._on_asked(3, blow, &"blow")
	await physics_frame
	check(pane.hole_area() > 0, "Defender melee breaks glass")
	hit(3, 1)
	check(game.vitals.health == 100, "Looting blocks PvP")

	var have: int = game.pack.items.strip
	var target: Vector3 = play.player.camera.global_position + Vector3.FORWARD * 1.5
	var number: int = play.world.panel_number(wall)
	game._on_asked(2, ["strip", number, target, Vector3.BACK], &"plant")
	game._on_asked(1, ["strip", number, target + Vector3.RIGHT * 1.2, Vector3.BACK], &"plant")
	game._on_asked(1, ["strip", play.world.panel_number(behind), target + Vector3.FORWARD * 0.5, Vector3.BACK], &"plant")
	check(game.charges() == 0 and game._packs[1].items.strip == have, "Host rejects distant, off-panel and obstructed plants")
	play.hold_charge("strip")
	await physics_frame
	check(play.charge_hands.is_out() and play.hint.thing == wall, "Scout can equip with placement prompt")
	play.place_charge()
	for frame in 34:
		await physics_frame
	check(game.charges(true) == 1 and game.pack.items.get("strip", 0) == have - 1 and game._packs[1].items.get("strip", 0) == have - 1, "Plant spends once locally and on host")
	check(not play.hint.thing or not "detonate" in play.hint.text.to_lower(), "No early detonation prompt")
	var early := ["strip", 0]
	game._on_asked(1, early, &"set_off")
	check(game.charges() == 1, "Host rejects early detonation")
	play.detonate_charge()
	game._lead(game.time_left + 0.1)
	game._on_asked(1, early, &"set_off")
	for frame in 10:
		await physics_frame
	check(game.phase == MatchRules.FIGHT and not play.barriers.is_up and not play.player.scouting, "Fight opens barriers")
	check(not cover.visible, "Fight uncovers windows")
	check(game.charges() == 1 and play.charge_hands.has_detonator(), "Neither pending click nor queued request detonates at Fight")
	play.detonate_charge()
	for frame in 10:
		await physics_frame
	check(game.charges() == 0 and wall.hole_area() > 0, "Fresh Fight input detonates the planted charge")

	game._packs[3].take("pistol")
	shoot(3, true)
	hit(3, 4)
	check(not game.is_dead(4), "Fight protects large teams")
	hit(1, 2)
	check(game.is_dead(2), "Fight does not protect small teams")
	game._lead(game.time_left + 0.1)
	check(game.phase == MatchRules.OVER and game.how == MatchRules.TIME and session.score == [0, 1], "One time win")
	check(not play.rifle.held_back and not game.may_fight(), "Surviving player can shoot without opening other actions")
	var final_stats: Dictionary = session.stats.duplicate(true)
	var banner: String = play.round_hud.banner_title
	shoot(3, true)
	hit(3, 4)
	check(game.is_dead(4), "Over allows large-team friendly fire")
	hit(1, 3)
	check(game.is_dead(3), "Over allows enemy kills")
	hit(5, 1)
	check(game.is_dead() and play.player.held and play.rifle.held_back, "Death locks restored in Over")
	game._lead(0.5)
	check(game.winner == 1 and game.how == MatchRules.TIME and session.score == [0, 1], "Over elimination leaves winner, reason and score unchanged")
	check(session.stats == final_stats and session.stats[2].deaths == 1, "Only competitive deaths count")
	check(play.round_hud.banner_title == banner, "Over death preserves winner banner")
	play.queue_free()
	await process_frame
	await process_frame
	print("Phase checks %d/%d passed" % [checks - failed, checks])
	quit(int(failed > 0))

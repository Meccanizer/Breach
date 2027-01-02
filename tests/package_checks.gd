extends SceneTree
## The packages: how many and where, who may take them, what a carrier can't do, the beeping, the mark and the delivery.
## Host scene with synthetic guests. Without a screen: godot --headless --path game --script ../tests/package_checks.gd
## With pictures: python tools/quiet.py 150 godot --path game --script ../tests/package_checks.gd -- <existing directory>
var Packages ## these are loaded when the game's own names exist
var Matches
var Things
var session
var scene
var game
var packages
var out := ""
var checks := 0
var failed := 0
var beeps: Array = []


func _initialize() -> void:
	create_timer(170.0).timeout.connect(quit.bind(1)) # never hang on an error
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		push_error(what)


func frames(count: int) -> void:
	for i in count:
		await process_frame


func steps(count: int) -> void:
	for i in count:
		await physics_frame


func capture(label: String) -> void:
	if out:
		await frames(4)
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(out.path_join(label + ".png"))


## teams: by player, from number 1 on, which is the one at this computer. 0 attacks, 1 defends.
func open(teams: Array, dice := 782, map := 0, practice := false) -> void:
	session = root.get_node("Session")
	session.changes_scene = false
	session.players = {}
	for i in teams.size():
		session.players[i + 1] = {"name": "P%d" % (i + 1), "team": teams[i]}
	session.round = {}
	session.score = [0, 0]
	session.begin_round(practice, false, false, map)
	session.round.dice = dice
	scene = load(session.MAPS[map]).instantiate()
	scene.get_node("Player").use_keyboard = false
	game = scene.get_node("Match")
	game.times = [30.0, 30.0, 600.0]
	root.size = Vector2i(1280, 720)
	root.add_child(scene)
	for id in range(2, teams.size() + 1):
		game._on_asked(id, [], &"loaded")
	while scene.has_node("WarmUp"):
		await process_frame
	await steps(12)
	packages = game.packages
	scene.player.set_physics_process(false)
	beeps = []
	packages.beeped.connect(func(at: Vector3, carried: bool, mine: bool) -> void: beeps.append([at, carried, mine]))


func close() -> void:
	scene.queue_free()
	session.match_node = null
	await frames(3)
	session.leave()


func fight() -> void:
	game._lead(31.0)
	game._lead(31.0)
	check(game.phase == MatchRules.FIGHT, "Fight phase")


## A synthetic guest stands there.
func place(id: int, feet: Vector3) -> void:
	var state: PackedFloat32Array = game._my_state()
	state[0] = Time.get_ticks_msec() / 1000.0
	state[1] = feet.x
	state[2] = feet.y
	state[3] = feet.z
	state[11] = -1
	game._states[id] = state


## My player stands beside this one and looks at it, as near as the room allows.
func face(number: int) -> bool:
	var at: Vector3 = packages.all[number].at
	var player = scene.player
	for far: float in [0.9, 0.7, 1.3]:
		for i in 8:
			var way := Vector3(cos(i * TAU / 8), 0, sin(i * TAU / 8))
			player.global_position = at + way * far
			player.rotation.y = atan2(way.x, way.z)
			player.look(0.0, -atan2(1.4, far) - player.tilt())
			await steps(4)
			var eye: Vector3 = player.camera.global_position
			player.look(0.0, atan2(at.y + 0.22 - eye.y, Vector2(at.x - eye.x, at.z - eye.z).length()) - player.tilt())
			await frames(2)
			var wall: bool = packages._ray(eye, at + Vector3.UP * 0.22).is_empty()
			if wall and eye.distance_to(at + Vector3.UP * 0.22) < Things.REACH:
				return true
	return false


func press(code: int) -> void:
	var key := InputEventKey.new()
	key.physical_keycode = code
	key.pressed = true
	scene.player.use_keyboard = true
	scene._command(key)
	scene.player.use_keyboard = false


func where_are_they(expected: int, label: String) -> void:
	check(packages.all.size() == expected, "%s: %d packages instead of %d" % [label, packages.all.size(), expected])
	var rooms: Array = packages.rooms()
	var used := []
	for one: Dictionary in packages.all:
		var inside: Array = rooms.filter(func(room: Dictionary) -> bool: return absf(one.at.y - room.floor) < 0.3 and Geometry2D.is_point_in_polygon(Vector2(one.at.x, one.at.z), room.outline))
		check(inside.size() > 0, "%s: not in a room, %s" % [label, one.at])
		if inside:
			check(not inside[0].name in used, "%s: two in %s" % [label, inside[0].name])
			used.append(inside[0].name)
		check(packages._is_free(one.at, one.yaw), "%s: inside furniture or a wall, %s" % [label, one.at])
		check(not game.world.is_clear(one.at + Vector3.UP * 0.5, one.at + Vector3.UP * 40.0), "%s: under the open sky, %s" % [label, one.at])
		check(one.at.distance_to(packages.home) > packages.DELIVER, "%s: already at home" % label)
		check(one.by == 0 and not one.marked, label + ": nobody has it yet")


func counting() -> void:
	for expected: Array in [[1, 1], [2, 1], [4, 1], [5, 2], [8, 2], [9, 3], [12, 3], [13, 4]]:
		check(Packages.count_for(expected[0], 20) == expected[1], "%d players, %d packages" % expected)
	check(Packages.count_for(32, 3) == 3, "Never more than there are rooms")


func spawning() -> void:
	for expected: Array in [[2, 1], [5, 2], [9, 3]]:
		var teams := []
		for i in expected[0]:
			teams.append(i % 2)
		await open(teams)
		where_are_they(expected[1], "%d players" % expected[0])
		var seen := {}
		for dice in (12 if expected[0] == 9 else 3):
			session.round.dice = 1000 + dice * 7919
			packages.place()
			where_are_they(expected[1], "%d players, round %d" % [expected[0], dice])
			var sounds = scene.get_node("Sounds")
			var rest = sounds._kinds.package_beep
			for one: Dictionary in packages.all:
				seen[Vector3i(one.at)] = true
				var far: float = one.at.distance_to(packages.home) # through walls, from where the attackers start
				var level: float = rest.loud - linear_to_db(maxf(far / rest.near, 1.0)) - sounds.THICK
				check(far < rest.far * 0.8 and level > -30.0, "Heard from outside: %d m, %.0f dB" % [far, level])
		if expected[0] == 9:
			check(seen.size() > 15, "Places change from round to round: %d" % seen.size())
			var first: Array = packages.state()
			packages.place()
			check(packages.state() == first, "The same number, the same places")
		await close()
	await open([0, 1], 782, 1)
	where_are_they(1, "hallway")
	check(game.world.get_node_or_null("Rooms") == null, "The hallway has no room markers")
	await close()


func attacking() -> void:
	await open([0, 1, 0, 0])
	var me := 1
	check(game.packages != null and packages.all.size() == 1, "One for four")
	check(scene.round_hud._goal.begins_with("Find a beeping package"), "Goal: " + scene.round_hud._goal)
	await create_timer(0.5).timeout
	await capture("start_attackers")
	check(packages.markers().is_empty(), "Attackers are told nothing")
	check(packages.in_reach(packages.all[0].at + Vector3.UP, Vector3.DOWN).is_empty(), "Not before the fight")
	game._lead(31.0)
	check(game.phase == MatchRules.LOOTING and packages.markers().is_empty(), "Attackers see no marker while scouting")
	place(3, packages.all[0].at)
	game._on_asked(3, [0], &"grab")
	check(not packages.carries(3), "Host refuses before the fight")
	game._lead(31.0)
	check(game.phase == MatchRules.FIGHT, "Fight phase")

	# beeping where it lies
	check(await face(0), "Somewhere to stand by the package")
	var sounds = scene.get_node("Sounds")
	beeps.clear()
	var played := {}
	for i in 360:
		await physics_frame
		for voice in sounds._voices:
			if voice.player.playing and voice.kind.name.begins_with("package_"):
				played[voice.kind.name] = true
	check(beeps.size() == 3 and beeps.all(func(beep: Array) -> bool: return not beep[1]), "Beeps every 2 s where it lies: %d in 6 s" % beeps.size())
	check(played.has("package_beep") and not played.has("package_alarm"), "The resting sound: %s" % str(played.keys()))
	var view: Dictionary = packages._views[0]
	view.wait = 0.0
	await steps(2)
	await frames(1)
	check(view.flash.visible and view.light.visible and view.light.light_energy > 0.0, "It glows when it beeps")
	await create_timer(0.6).timeout
	check(not view.flash.visible and not view.light.visible, "And goes dark again")

	# taking it, with the key
	scene.round_hud.say("", "", 0.0)
	scene._show_what_can_be_used()
	check(scene.hint.text == "Take the package" and scene.hint.key == "F", "Hint: " + scene.hint.text)
	await capture("case_hint")
	var primary: String = game.pack.guns[0]
	var sidearm: String = game.pack.guns[1]
	check(not primary in Gear.SIDEARMS and sidearm in Gear.SIDEARMS and Matches.gun_name(scene.rifle.stats.gun) == primary, "Starts with the primary in hand")
	press(KEY_F)
	await steps(4)
	check(packages.carries(me), "F takes it")
	check(scene.rifle.is_armed() and Matches.gun_name(scene.rifle.stats.gun) == sidearm, "The sidearm comes out")
	check(view.root.get_parent() != packages, "It hangs on the carrier")

	# no primary
	press(KEY_1)
	check(Matches.gun_name(scene.rifle.stats.gun) == sidearm, "Key 1 doesn't draw the primary")
	scene.rifle.cycle(1)
	scene.rifle.switch_to(0)
	scene._use_carried(primary, -1)
	check(Matches.gun_name(scene.rifle.stats.gun) == sidearm, "Nor the wheel or the inventory")
	var eye: Vector3 = scene.player.camera.global_position
	var left: int = game._packs[me].rounds[primary]
	game._on_asked(me, [Gear.stats_of(primary).gun, eye, Vector3.UP, 5], &"shot")
	check(game._packs[me].rounds[primary] == left, "Host refuses a shot with the primary")
	var reloads := []
	game.someone_reloads.connect(func(_id: int, _seconds: float, gun: int) -> void: reloads.append(gun))
	game._on_asked(me, [Gear.stats_of(primary).gun, 2.0], &"reload")
	var spare: Array = game._packs[me].magazines.get(primary, []).duplicate()
	game._on_asked(me, [Gear.stats_of(primary).gun, 1], &"reloaded")
	check(reloads.is_empty() and game._packs[me].rounds[primary] == left and game._packs[me].magazines.get(primary, []) == spare, "Host refuses to reload it")
	await create_timer(0.6).timeout
	var had: int = game._packs[me].rounds[sidearm]
	game._on_asked(me, [Gear.stats_of(sidearm).gun, scene.player.camera.global_position, Vector3.UP, 6], &"shot")
	check(game._packs[me].rounds[sidearm] == had - 1, "The sidearm fires")

	# beeping while carried
	beeps.clear()
	played.clear()
	for i in 360:
		await physics_frame
		for voice in sounds._voices:
			if voice.player.playing and voice.kind.name.begins_with("package_"):
				played[voice.kind.name] = true
	check(beeps.size() >= 9 and beeps.size() <= 11 and beeps.all(func(beep: Array) -> bool: return beep[1] and beep[2]), "Beeps every 0.6 s carried: %d in 6 s" % beeps.size())
	check(played.has("package_alarm"), "The carried sound")
	var rest = sounds._kinds.package_beep
	var alarm = sounds._kinds.package_alarm
	check(alarm.loud >= rest.loud + 5.0 and alarm.far > rest.far, "Louder and further while carried")
	check(rest.far >= 60.0, "Heard from far outside")

	# marked: those 6 s have done it
	check(packages.is_marked(me), "Marked after 5 s")
	await frames(2)
	check(scene.round_hud.warning_text == "You are marked: defenders can see you", "The carrier is told: " + scene.round_hud.warning_text)
	await capture("carrier_marked")

	# X lets go of it
	press(KEY_X)
	await steps(4)
	check(not packages.carries(me) and not packages.is_marked(me), "X drops it, and the mark goes")
	check(Array(game.pack.guns) == [primary, sidearm], "X dropped the package, not a gun")
	await frames(2)
	check(scene.round_hud.warning_text == "", "Warning gone")
	check(view.root.get_parent() == packages and packages.all[0].at.distance_to(scene.player.global_position) < 1.5, "It lies by my feet")
	scene.rifle.switch_to(0)
	check(Matches.gun_name(scene.rifle.stats.gun) == primary, "The primary is back")

	# the five seconds begin anew
	game._on_asked(me, [0], &"grab")
	game._lead(4.8)
	check(packages.carries(me) and not packages.is_marked(me), "Not marked before 5 s")
	game._lead(0.25)
	check(packages.is_marked(me), "Marked at 5 s")
	game._on_asked(me, [], &"put_package")
	await steps(4)

	# one without a sidearm has bare hands
	game._packs[me].spend(sidearm)
	game.pack.spend(sidearm)
	scene.rifle.lose_gun(Gear.stats_of(sidearm))
	var rounds: int = scene.rifle.ammo
	game._on_asked(me, [0], &"grab")
	await frames(2)
	check(packages.carries(me) and not scene.rifle.is_armed(), "Bare hands without a sidearm")
	check(scene.melee.strike() and not scene.melee._butt, "A fist, not the butt")
	game._on_asked(me, [], &"put_package")
	await frames(2)
	check(scene.rifle.is_armed() and Matches.gun_name(scene.rifle.stats.gun) == primary and scene.rifle.ammo == rounds, "And the primary comes back")

	# one per hand, and dropped where the carrier dies or leaves
	place(3, packages.all[0].at)
	place(4, packages.all[0].at + Vector3(30, 0, 0))
	game._on_asked(4, [0], &"grab")
	check(not packages.carries(4), "Too far away to take")
	game._on_asked(3, [0], &"grab")
	check(packages.carries(3), "A guest takes it")
	place(4, packages.all[0].at)
	game._on_asked(4, [0], &"grab")
	check(packages.carried_by(3) == 0 and not packages.carries(4), "Nobody takes it from them")
	var fell: Vector3 = packages.all[0].at
	place(3, fell)
	game.hurt(3, 0, -1, 1000.0, fell, Vector3.UP, 2)
	await steps(2)
	check(game.is_dead(3) and not packages.carries(3) and packages.all[0].at.distance_to(fell) < 0.6, "Drops where the carrier dies")
	game._on_asked(3, [0], &"grab")
	check(not packages.carries(3), "The dead take nothing")
	place(4, packages.all[0].at)
	game._on_asked(4, [0], &"grab")
	check(packages.carries(4), "Somebody else takes it up")
	game.player_left(4)
	await steps(2)
	check(packages.all[0].by == 0 and packages.all[0].at.distance_to(fell) < 0.6 and packages._views[0].root.is_inside_tree(), "Drops where the carrier leaves")

	# bringing it home
	check(await face(0), "Back to it")
	await create_timer(0.8).timeout # the blow is over and the gun is up
	press(KEY_F)
	await steps(4)
	check(packages.carries(me), "Taken again")
	check(packages.markers().size() == 1 and packages.markers()[0][0] == "home" and packages.markers()[0][1].distance_to(packages.home + Vector3.UP) < 0.1, "The carrier sees where to take it")
	scene.player.global_position = packages.home + Vector3(packages.DELIVER + 6.0, 0, 0)
	scene.player.rotation.y = PI / 2
	scene.player.look(0.0, -0.1 - scene.player.tilt())
	await steps(20)
	check(game.phase == MatchRules.FIGHT, "Not yet there")
	scene.round_hud.say("", "", 0.0)
	await capture("delivery_marker")
	var near: Vector3 = packages.home + Vector3(packages.DELIVER - 0.3, 0, 0)
	scene.player.global_position = near
	await steps(60)
	var remaining: float = packages.drop_off_left(me)
	check(game.phase == MatchRules.FIGHT and remaining > 1.5 and remaining < 2.3, "Dropping off takes time: %.2f s left" % remaining)
	await frames(2)
	check(scene.round_hud.drop_off_text.begins_with("Stay here"), "The carrier sees it: " + scene.round_hud.drop_off_text)
	await capture("dropping_off")
	scene.player.global_position = packages.home + Vector3(packages.DELIVER + 1.0, 0, 0)
	await steps(6)
	await frames(2)
	check(packages.drop_off_left(me) < 0.0 and scene.round_hud.drop_off_text == "", "Leaving stops it")
	scene.player.global_position = near
	await steps(160)
	check(game.phase == MatchRules.FIGHT, "And it began anew")
	await steps(30)
	check(game.phase == MatchRules.OVER and game.winner == 0 and game.how == MatchRules.DELIVERED, "Dropped off, the attackers win")
	check(session.score[0] == 1 and session.score[1] == 0, "It counts")
	check(scene.round_hud.banner_title == "Attackers win" and "package" in scene.round_hud._subtitle, "Banner: " + scene.round_hud._subtitle)
	check(packages.markers().is_empty(), "No marker after the round")
	await close()


## The three seconds at home, to the step: only the host's clock, moved by hand.
func dropping_off() -> void:
	await open([0, 1, 0, 0])
	fight()
	game.set_physics_process(false)
	var far: Vector3 = packages.home + Vector3(20, 0, 0)
	place(3, packages.all[0].at)
	game._on_asked(3, [0], &"grab")
	place(3, packages.home)
	game._lead(2.9)
	check(game.phase == MatchRules.FIGHT and packages.drop_off_left(3) >= 0.0, "Not before 3 s")
	place(3, far)
	game._lead(0.2)
	check(game.phase == MatchRules.FIGHT and packages.drop_off_left(3) < 0.0, "Leaving resets")
	place(3, packages.home)
	game._lead(2.9)
	check(game.phase == MatchRules.FIGHT, "From the beginning after leaving")
	game._on_asked(3, [], &"put_package")
	check(not packages.carries(3) and not packages.all[0].there, "Put down at home it isn't delivered")
	game._lead(0.2)
	check(game.phase == MatchRules.FIGHT, "Lying there wins nothing")
	game._on_asked(3, [0], &"grab")
	game._lead(2.9)
	check(packages.carries(3) and game.phase == MatchRules.FIGHT, "From the beginning after dropping")
	game.hurt(3, 0, -1, 1000.0, packages.home, Vector3.UP, 2)
	check(game.is_dead(3) and not packages.carries(3) and not packages.all[0].there, "Dying drops it")
	game._lead(0.2)
	check(game.phase == MatchRules.FIGHT, "The dead deliver nothing")
	place(4, packages.all[0].at)
	game._on_asked(4, [0], &"grab")
	place(4, packages.home)
	game._lead(2.9)
	check(game.phase == MatchRules.FIGHT, "From the beginning for the next one")
	game._lead(0.15)
	check(game.phase == MatchRules.OVER and game.winner == 0 and game.how == MatchRules.DELIVERED, "3 s and they have won")
	await close()
	# the clock comes first
	for remaining: float in [2.0, 3.0]:
		await open([0, 1, 0])
		fight()
		game.set_physics_process(false)
		place(1, packages.all[0].at)
		game._on_asked(1, [0], &"grab")
		game._rules.adjust_time(remaining - game._rules.time_left())
		game._repeat = 0.0
		place(1, packages.home)
		if remaining < 3.0:
			game._lead(0.5)
			await frames(2)
			check(scene.round_hud.drop_off_text.begins_with("The time runs out first"), "The carrier is warned: " + scene.round_hud.drop_off_text)
			await capture("too_late")
			game._lead(remaining - 0.5)
		else:
			game._lead(remaining) # both end in the same step
		check(game.phase == MatchRules.OVER and game.winner == 1 and game.how == MatchRules.TIME, "Time out beats the drop-off, %d s left" % remaining)
		await close()


func defending() -> void:
	await open([1, 0, 0, 1, 1])
	check(packages.all.size() == 2, "Two for five")
	var tags: Control = scene.get_node("Hud/PlayerTags")
	check(scene.round_hud._goal.begins_with("Don't let the attackers"), "Goal: " + scene.round_hud._goal)
	await create_timer(0.5).timeout
	await capture("start_defenders")
	for phase in [MatchRules.COUNTDOWN, MatchRules.LOOTING]:
		await frames(3)
		check(game.phase == phase, "Phase before the fight")
		check(packages.markers().size() == 2 and packages.markers()[0][1].distance_to(packages.all[0].at + Vector3.UP * 0.75) < 0.01, "Defenders see where they lie")
		check(tags.places.size() == 2 and tags.places.values().all(func(label: Label) -> bool: return label.visible), "Markers on screen")
		if phase == MatchRules.LOOTING:
			check(await face(0), "By the package")
			scene.player.global_position += (scene.player.global_position - packages.all[0].at) * 0.4
			scene.round_hud.say("", "", 0.0)
			await capture("defender_marker")
		game._lead(31.0)
	await frames(3)
	check(game.phase == MatchRules.FIGHT and packages.all[0].by == 0, "The fight, and it still lies there")
	check(packages.markers().is_empty() and tags.places.values().all(func(label: Label) -> bool: return not label.visible), "No marker once the fight begins")

	check(await face(0), "By the package")
	scene._show_what_can_be_used()
	check(scene.hint.thing == null or scene.hint.text != "Take the package", "No hint for defenders")
	press(KEY_F)
	game._on_asked(1, [0], &"grab")
	await steps(4)
	check(not packages.carries(1) and packages.all[0].by == 0, "Defenders can't take it")

	# an attacker carries it off
	var body = game.bodies[2]
	var at: Vector3 = packages.all[0].at
	var room_side: Vector3 = (scene.player.global_position - at).normalized()
	place(2, at)
	await steps(30)
	game._on_asked(2, [0], &"grab")
	await frames(30)
	check(packages.carries(2), "An attacker takes it")
	check(packages._views[0].root.get_parent() == body.body.skeleton.get_node("Package") and packages._views[0].root.is_visible_in_tree(), "Others see the case on their back")
	var overlaid := func() -> int: return body.find_children("*", "MeshInstance3D", true, false).filter(func(mesh: MeshInstance3D) -> bool: return mesh.material_overlay != null).size()
	check(overlaid.call() == 0, "No rim before the 5 s")
	if out: # the case on somebody's back, from behind and from the side
		scene.rifle.hide()
		scene.set_physics_process(false)
		var camera: Camera3D = scene.player.camera
		scene.player.set_process(false)
		var middle: Vector3 = body.global_position + Vector3.UP * 1.1
		var turn: float = body.global_rotation.y
		for shot: Array in [["carried_back", 0.35], ["carried_side", 1.4]]:
			for off: float in [0.0, 0.3, -0.3, -2.0 * shot[1], -2.0 * shot[1] + 0.3, 0.9, -0.9]:
				var way := Basis(Vector3.UP, turn + shot[1] + off) * Vector3.BACK
				camera.global_position = middle + way * 1.8 + Vector3.UP * 0.2
				if packages._ray(middle, camera.global_position).is_empty():
					break
			camera.look_at(middle)
			await capture(shot[0])
		scene.player.set_process(true)
	game._lead(5.1)
	await frames(30)
	check(packages.is_marked(2) and overlaid.call() > 0, "Marked carriers have a rim")
	check(packages._views[0].mesh.material_overlay != null, "The case has it too")
	await frames(3)
	var tag: HBoxContainer = tags.labels.get(2)
	scene.player.set_process(false)
	var camera: Camera3D = scene.player.camera
	var far: Vector3 = at + room_side * 7.0 + Vector3.UP * 1.6
	camera.global_position = far
	camera.look_at(at + Vector3.UP * 1.1)
	await frames(6)
	tag = tags.labels.get(2)
	check(tag != null and tag.visible and "PACKAGE" in tag.get_node("PlayerName").text, "Tag over the carrier")
	await capture("marked_carrier")
	scene.player.set_process(true)
	game._on_asked(2, [], &"put_package")
	await frames(30)
	check(not packages.carries(2) and overlaid.call() == 0, "The rim goes with the package")
	check(packages._views[0].mesh.material_overlay == null and not packages._views[0].mesh in body.body.meshes, "The case is its own again")
	check(packages.markers().is_empty(), "No marker for a dropped one")
	await close()


## Only with a screen: the case in its glow, and that the glow doesn't show through walls.
func pictures() -> void:
	await open([1, 0])
	fight()
	check(await face(0), "By the package")
	scene.rifle.hide()
	scene.round_hud.hide()
	scene.get_node("Hud").hide()
	scene.set_physics_process(false)
	packages.set_physics_process(false)
	var view: Dictionary = packages._views[0]
	view.glow = 0.0
	await capture("case_dark")
	packages.set_process(false)
	view.flash.visible = true
	view.look.albedo_color.a = 0.75
	view.light.visible = true
	view.light.light_energy = packages.LIGHT
	await capture("case_glow")
	# from the other side of a wall
	scene.player.set_process(false)
	var camera: Camera3D = scene.player.camera
	var at: Vector3 = packages.all[0].at
	var tried := 0
	for i in 16:
		var way := Vector3(cos(i * TAU / 16), 0, sin(i * TAU / 16))
		var eye := at + way * 4.0 + Vector3.UP * 1.6
		# every side of the case has a wall in the way
		var hidden := true
		for corner: Vector3 in [Vector3(-0.4, 0, 0), Vector3(0.4, 0, 0), Vector3(0, 0, -0.4), Vector3(0, 0, 0.4), Vector3(0, 0.3, 0)]:
			hidden = hidden and not game.world.is_clear(eye, at + Vector3.UP * 0.22 + corner)
		if not hidden or tried >= 3:
			continue
		camera.global_position = eye
		camera.look_at(at + Vector3.UP * 0.3)
		view.flash.visible = false
		view.light.visible = false
		await create_timer(1.5).timeout # the room's own light fades in after such a jump
		await capture("wall_%d_dark" % tried)
		var dark := root.get_texture().get_image()
		view.flash.visible = true
		view.light.visible = true
		await capture("wall_%d_glow" % tried)
		var glowing := root.get_texture().get_image()
		var changed := 0
		for x in range(0, dark.get_width(), 2):
			for y in range(0, dark.get_height(), 2):
				var a := glowing.get_pixel(x, y)
				var b := dark.get_pixel(x, y)
				if absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b) > 0.12:
					changed += 1
		print("From behind walls, view %d: %d of %d sampled pixels change with the glow" % [tried, changed, dark.get_width() * dark.get_height() / 4])
		tried += 1
	await close()


func practising() -> void:
	for team in [1, 0]:
		await open([team], 782, 0, true)
		check(packages.all.size() == 1, "A practice round has one")
		fight()
		if team == 0:
			check(await face(0), "By the package")
			press(KEY_F)
			await steps(4)
			check(packages.carries(1), "Practising attacker takes it")
			scene.player.global_position = packages.home
			await steps(200)
			check(game.winner == 0 and game.how == MatchRules.DELIVERED and game.phase == MatchRules.OVER, "And wins the practice")
		await close()
	session.changes_scene = false
	var free = load(session.PLAY).instantiate()
	free.get_node("Player").use_keyboard = false
	root.add_child(free)
	await steps(20)
	check(free.game.packages == null and free.find_children("Package*", "", true, false).is_empty(), "Free play has none")
	free.queue_free()
	await frames(3)


func run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args else ""
	Packages = load("res://scripts/packages.gd")
	Matches = load("res://scripts/match.gd")
	Things = load("res://scripts/props.gd")
	counting()
	await spawning()
	await attacking()
	await dropping_off()
	await defending()
	await practising()
	if out:
		await pictures()
	await create_timer(0.1).timeout
	print("Package checks ", "failed" if failed else "passed", " (%d checks, %d failed)" % [checks, failed])
	quit(int(failed > 0))

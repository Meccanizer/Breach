extends SceneTree
## Run in a clean, temporary Godot profile (the optional mouse persistence test writes settings).
## XDG_DATA_HOME=$(mktemp -d) BREACH_QUIET=1 godot --headless --path game --script ../tests/interaction_checks.gd -- --test-profile

var failures := 0
var checks := 0
var scene
var game
var settings


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(what)


func button(on: Node, title: String) -> BaseButton:
	for child in on.find_children("*", "BaseButton", true, false):
		if child.text == title:
			return child
	return null


func press(code: int, down := true) -> void:
	if code < 0:
		var click := InputEventMouseButton.new()
		click.button_index = -code
		click.pressed = down
		scene._command(click)
	else:
		var key := InputEventKey.new()
		key.physical_keycode = code
		key.pressed = down
		scene._unhandled_key_input(key)


func mouse() -> void:
	var player = scene.player
	for resolution in [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(3840, 2160)]:
		root.size = resolution
		for steps in [30, 60, 144]:
			for aiming in [0.0, 0.5, 1.0]:
				player.steady = aiming
				var start: Vector2 = Vector2(player.rotation.y, player.tilt())
				var event := InputEventMouseMotion.new()
				event.screen_relative = Vector2(180, 90) / steps
				event.relative = event.screen_relative / root.content_scale_factor
				for frame in steps:
					player._mouse_look(event)
				var turned := Vector2(angle_difference(start.x, player.rotation.y), player.tilt() - start.y)
				var expected: Vector2 = Vector2(-180, 90 if settings.invert_y else -90) * 0.0022 * settings.sensitivity * lerpf(1.0, settings.ads_multiplier, aiming)
				check(turned.distance_to(expected) < 0.0001, "Mouse %s at %d Hz, ADS %.1f" % [resolution, steps, aiming])
				player.look(-turned.x, -turned.y)
	player.steady = 0
	root.size = Vector2i(1920, 1080)


func preferences() -> void:
	scene._pause(true)
	scene.round_hud.button("settings").pressed.emit()
	check(settings.visible, "Esc settings")
	settings.find_child("sensitivity", true, false).value = 1.5
	settings.find_child("ads_multiplier", true, false).value = 0.4
	button(settings, "Invert Y").button_pressed = true
	var other = load("res://scripts/settings.gd").new()
	root.add_child(other)
	check(other.sensitivity == 1.5 and is_equal_approx(other.ads_multiplier, 0.4) and other.invert_y, "Mouse settings reloaded")
	other.free()
	mouse()
	settings._buttons[-MOUSE_BUTTON_WHEEL_UP].pressed.emit()
	var key := InputEventKey.new()
	key.pressed = true
	key.physical_keycode = KEY_J
	settings._input(key)
	button(settings, "Reset mouse").pressed.emit()
	check(settings.bindings[-MOUSE_BUTTON_WHEEL_UP] == KEY_J and settings.sensitivity == 1 and settings.ads_multiplier == 1 and not settings.invert_y, "Mouse reset preserves bindings")
	button(settings, "Reset controls").pressed.emit()
	check(settings.bindings[-MOUSE_BUTTON_WHEEL_UP] == -MOUSE_BUTTON_WHEEL_UP, "Full reset")
	settings.hide()
	scene._pause(false)


## Keeps to a file of its own, so it needs no test profile.
func frame_limit() -> void:
	var script = load("res://scripts/settings.gd")
	# limit, refresh rate, VSync, cap
	for case in [[-1, 239.97, false, 240], [-1, 239.97, true, 252], [-1, 60.0, false, 60], [-1, 60.0, true, 63],
			[60, 239.97, true, 60], [144, 239.97, true, 144], [144, 239.97, false, 144], [240, 239.97, true, 252],
			[240, 60.0, true, 63], [240, 60.0, false, 240], [0, 239.97, false, 0], [0, 60.0, true, 0],
			[-1, -1.0, false, 0], [-1, -1.0, true, 0], [144, -1.0, true, 144]]:
		check(script.fps_cap(case[0], case[1], case[2]) == case[3], "FPS cap %s" % [case])
	var path := "user://fps_test.cfg"
	DirAccess.remove_absolute(path)
	var open := func() -> Array:
		var other = script.new()
		other.file = path
		root.add_child(other)
		return [other, other.find_children("*", "OptionButton", true, false)]
	var made: Array = open.call()
	var rate: int = made[0]._refresh_rate()
	check(made[1][1].selected == 0, "VSync off by default") # headless has no real VSync to ask about
	check(made[1][2].selected == 0 and Engine.max_fps == rate, "FPS limit is the monitor's by default")
	made[1][2].item_selected.emit(made[0].FPS_LIMITS.find(144))
	check(Engine.max_fps == 144 and made[0].value("video", "FPS limit", -1) == 144, "Chosen limit applies and is saved")
	Engine.max_fps = 0
	made[0].open()
	check(Engine.max_fps == 0, "Same screen leaves a lifted cap alone")
	made[0].free()
	made = open.call()
	check(made[1][2].selected == made[0].FPS_LIMITS.find(144) and Engine.max_fps == 144, "FPS limit reloaded")
	made[0].free()
	for saved in [200, "fast"]:
		var config := ConfigFile.new()
		config.set_value("video", "VSync", 1) # an older config, or one with a limit no longer listed
		config.set_value("video", "FPS limit", saved)
		config.save(path)
		made = open.call()
		check(made[1][1].selected == 1 and made[1][2].selected == 0, "Saved VSync kept, limit %s is Monitor" % saved)
		made[0].free()
	var old := ConfigFile.new()
	old.set_value("video", "VSync", 1)
	old.save(path)
	made = open.call()
	check(made[1][1].selected == 1 and made[1][2].selected == 0, "Config without a limit gets Monitor")
	made[0].free()
	DirAccess.remove_absolute(path)
	settings._apply_video()


func target(item: String, rounds := -1) -> int:
	var point: Vector3 = scene.player.camera.global_position + scene.player.aim_dir() * 0.55
	var number: int = scene.loot.drop(item, rounds, point)
	scene.loot.lay(number, Transform3D(Basis(), point))
	return number


func looting() -> void:
	var gun = scene.rifle
	var kit := target("medkit")
	press(KEY_F)
	press(KEY_H)
	check(not scene.loot.item_of(kit) and game.medkit_equipped and not gun.is_armed(), "Unarmed kit pickup and draw")
	press(KEY_H)
	scene._physics_process(0.016)
	check(not game.medkit_equipped and not gun.holding and not gun.is_armed(), "Unarmed restoration")
	for item in ["pistol", "medkit", "smg", "pistol"]:
		var number := target(item, 9)
		press(KEY_F)
		check(not scene.loot.item_of(number) and not gun.is_hand_away(), "Same-press pickup " + item)
	check(game.pack.magazines.pistol == [9] and game.pack.guns.size() == 2, "Rapid armed and unarmed grabs plus ammo")
	gun._process(0.36)
	var empty := target("pistol", 0)
	press(KEY_F)
	check(scene.loot.item_of(empty) == "pistol", "Empty duplicate stays")
	scene.loot.take(empty)
	var swap := target("rifle", 8)
	press(KEY_F)
	check(not scene.loot.item_of(swap) and game.pack.guns == ["rifle", "pistol"] and game.pack.rounds.rifle == 8, "Primary swaps the primary, not the gun in hand")
	check(game.pack.to_data() == game._packs[1].to_data(), "Authoritative pack")
	var stale := target("sniper", 3)
	check(game.pack.makes_room("sniper", "pistol") == "rifle" and game.pack.makes_room("glock", "rifle") == "pistol", "Primary for primary, sidearm for sidearm, whatever is in hand")
	scene.loot.take(stale)
	gun._process(0.36)
	var full := target("ammo_smg", 5)
	press(KEY_F)
	var extra := target("ammo_smg", 3)
	press(KEY_F)
	check(not scene.loot.item_of(full) and scene.loot.item_of(extra) and game.pack.count_magazines() == 2, "Capacity enforced")
	scene.loot.take(extra)
	gun.strike(0.5)
	var missed := target("medkit")
	press(KEY_F)
	gun._process(0.55)
	scene._physics_process(0.016)
	check(scene.loot.item_of(missed) == "medkit", "Occupied hand does not replay F")
	scene.loot.take(missed)
	check(not gun.is_busy(), "Ready before timed pickup")
	var ready := target("medkit")
	press(KEY_F)
	check(not scene.loot.item_of(ready) and not gun.is_busy(), "Armed pickup, no recovery")
	var race := target("smoke")
	game._places[2] = scene.player.global_position
	for id in [2, 1, 2]:
		game._on_asked(id, [race, -1], &"take")
	check(game._packs[2].items.get("smoke") == 1 and not game.has_item("smoke") and not scene.loot.item_of(race), "First player wins, repeat denied")
	var far: int = scene.loot.drop("medkit", -1, scene.player.global_position + Vector3.RIGHT * 20)
	game._on_asked(2, [far, -1], &"take")
	check(scene.loot.item_of(far) == "medkit", "Host rejects out of reach")


func cabinet_keypress() -> void:
	# Real use ray into the left door, clear of other objects.
	var thing = load("res://scripts/furniture.gd").make("wall_cabinet")
	scene.world.add_child(thing)
	scene.player.set_physics_process(false)
	scene.player.global_position = Vector3(60, 5, 60)
	scene.player.rotation = Vector3.ZERO
	thing.global_position = scene.player.camera.global_position + Vector3(0.195, 0, -1.3)
	scene.props.adopt(thing)
	var state = scene.props.state_of(thing)
	await physics_frame
	press(KEY_F)
	check(state.goal.door_l == 1.0 and not scene.rifle.is_hand_away(), "Armed F starts cabinet immediately")
	scene.props._open_further(state, 1.0 / 60.0)
	check(state.turned.door_l > 0, "Motion on first tick")
	scene.props._open_further(state, 0.124)
	check(state.turned.door_l == 1.0, "Open by 141 ms")


func cupboards() -> void:
	var count := 0
	for kind in Array(scene.props.CUPBOARDS) + ["fridge"]:
		var thing = load("res://scripts/furniture.gd").make(kind)
		scene.world.add_child(thing)
		thing.global_position = Vector3(40, 5, 40)
		scene.props.adopt(thing)
		var state = scene.props.state_of(thing)
		for part in state.goal:
			var fast: bool = kind != "fridge" and (part.begins_with("door") or part == "flap")
			check(scene.props._usable(state, part).quick == fast, kind + " " + part)
			scene.props.use(thing, part)
			for frame in 9:
				scene.props._open_further(state, 1.0 / 60)
			check(is_equal_approx(state.turned[part], 1.0 if fast else 0.15 / 0.42), "Motion " + kind + " " + part)
			if fast:
				count += 1
			scene.props._open_further(state, 0.5)
	print("Cupboard doors checked: ", count)
	check(count >= 20, "Includes built-ins")


func wheel() -> void:
	var gun = scene.rifle
	var first = gun.stats
	press(-MOUSE_BUTTON_WHEEL_DOWN)
	press(-MOUSE_BUTTON_WHEEL_DOWN, false)
	check(gun.stats != first and gun.ammo == 8, "Wheel press and release switch once")
	press(-MOUSE_BUTTON_WHEEL_UP)
	check(gun.stats == first and gun.ammo == 9, "Reverse and restore")
	scene.watcher.on = true
	press(-MOUSE_BUTTON_WHEEL_DOWN)
	check(gun.stats == first, "Spectator ignores wheel")
	scene.watcher.on = false
	gun.holding = true
	press(-MOUSE_BUTTON_WHEEL_DOWN)
	check(gun.stats == first, "Occupied hands ignore wheel")
	gun.holding = false
	settings.open()
	press(-MOUSE_BUTTON_WHEEL_DOWN)
	check(gun.stats == first, "Settings shield wheel")
	settings.hide()
	press(KEY_TAB)
	press(-MOUSE_BUTTON_WHEEL_DOWN)
	check(scene.inventory.visible and gun.stats == first, "Tab inventory shields wheel")
	press(KEY_TAB)
	scene._pause(true)
	press(-MOUSE_BUTTON_WHEEL_DOWN)
	check(gun.stats == first, "Pause shields wheel")
	scene._pause(false)
	settings.bindings[-MOUSE_BUTTON_WHEEL_UP] = KEY_J
	press(-MOUSE_BUTTON_WHEEL_UP)
	check(gun.stats == first, "Old wheel binding inactive")
	press(KEY_J)
	check(gun.stats != first, "Remapped cycle")
	settings.bindings[-MOUSE_BUTTON_WHEEL_UP] = -MOUSE_BUTTON_WHEEL_UP
	var carried: Array = gun.guns.duplicate()
	gun.guns.assign([first, null, gun.stats, Gear.stats_of("shotgun")]) # whichever place the first one has in the pack
	press(-MOUSE_BUTTON_WHEEL_UP)
	check(gun.stats == first, "Skip vacant slot")
	press(-MOUSE_BUTTON_WHEEL_UP)
	check(gun.stats == gun.guns[3], "Wrap backwards")
	press(-MOUSE_BUTTON_WHEEL_DOWN)
	check(gun.stats == first, "Wrap forwards")
	gun.guns.assign(carried)
	gun._process(0.4)


func tick(times: int) -> void:
	for i in times:
		scene.charge_hands._physics_process(0.02)
		scene.charge_hands._process(0.02)
	scene._physics_process(0.016)


func smoke(fights: bool) -> void:
	var hands = scene.charge_hands
	if not fights:
		game._packs[1].items.erase("strip")
		game.pack.items.erase("strip")
		for pack in [game._packs[1], game.pack]:
			pack.items.smoke = 2
	var thrown: int = scene.world.smoke_cans().size()
	press(KEY_T)
	press(KEY_F)
	check(hands.item == "" and scene.world.smoke_cans().size() == thrown, "T and F throw nothing")
	press(KEY_7)
	tick(20)
	check(hands.item == "smoke" and scene.rifle.stowed and game.hand_item == "smoke", "7 takes smoke in hand, the gun is away")
	check(hands._models.smoke.is_visible_in_tree() and not hands._detonator.visible, "and it can be seen")
	game._states.erase(1) # the clock stands still here, and a state of the same time counts as overtaken
	game._hear_state(1, game._my_state())
	check(game._read_state(game._states[1]).hand_item == "smoke", "The host passes on what is in the hand")
	scene.place_charge()
	hands.release_grenade()
	tick(15)
	if not fights:
		check(game.pack.items.smoke == 2 and hands.item == "smoke", "No throw before the fight")
		press(KEY_7)
		tick(1)
		check(hands.item == "" and not scene.rifle.stowed, "7 puts it away")
		return
	check(game.pack.items.smoke == 1 and game._packs[1].items.smoke == 1, "Releasing left click throws one")
	scene.place_charge()
	hands.release_grenade()
	tick(5)
	check(game.pack.items.smoke == 1, "Not two at once")
	tick(60)
	check(hands.item == "smoke", "The next one comes up")
	scene.place_charge()
	hands.release_grenade()
	tick(40)
	check(not game.has_item("smoke") and hands.item == "" and not scene.rifle.stowed, "After the last one the gun comes back")
	press(KEY_7)
	check(hands.item == "", "None left, none in hand")


func treatment() -> void:
	var gun = scene.rifle
	var first = gun.stats
	var kits: int = game.pack.items.medkit
	press(KEY_H)
	press(-MOUSE_BUTTON_LEFT)
	check(game.medkit_equipped and game.healing_left == 0 and game.pack.items.medkit == kits, "Full health spends nothing")
	press(-MOUSE_BUTTON_WHEEL_DOWN)
	check(gun.stats == first, "Wheel respects medkit")
	press(KEY_H)
	press(KEY_TAB)
	scene.inventory.used.emit("medkit", -1)
	check(not scene.inventory.visible and game.medkit_equipped and not game.medkit_pending, "Inventory draws only")
	game.vitals.health = 30
	press(-MOUSE_BUTTON_LEFT)
	check(not game.medkit_equipped and not game.medkit_pending and game.pack.items.medkit == kits, "Host rejects stale HP and restores weapon")
	game._vitals[1].health = 30
	game._tell_health(1)
	settings.bindings[-MOUSE_BUTTON_LEFT] = KEY_U
	press(KEY_H)
	press(-MOUSE_BUTTON_LEFT)
	check(game.medkit_equipped and game.healing_left == 0, "Old primary cannot treat")
	press(KEY_U)
	press(KEY_U)
	game._on_asked(1, [game._kit_request, true], &"medkit")
	check(game.healing_left == 4.0 and game.pack.items.medkit == kits - 1, "Only one accepted start")
	var left: int = game._packs[1].rounds[game.gun_name(first.gun)]
	game._on_asked(1, [first.gun, scene.player.camera.global_position, Vector3.UP, 123], &"shot")
	check(game._packs[1].rounds[game.gun_name(first.gun)] == left, "Host blocks shooting during treatment")
	scene._physics_process(0.016)
	scene.charge_hands._physics_process(0.016)
	check(gun.stowed and scene.charge_hands._kit.is_visible_in_tree() and is_equal_approx(scene.player.slowed, game.pack.speed_multiplier() * 0.45), "Kit visible and movement reduced")
	game._tick = 60
	game._lead(1.0)
	check(game.healing_left == 3 and is_equal_approx(game.vitals.health, 40), "Host-confirmed progress")
	press(KEY_1 + gun.guns.find(first)) # the key of the gun it should come back to
	game._lead(1.0)
	check(not game.medkit_equipped and game.healing_left == 0 and game.vitals.health == 40 and game.pack.items.medkit == kits - 1, "Switch stops treatment without refund")
	press(KEY_H)
	press(KEY_U)
	for frame in 240:
		game._tick += 1
		game._lead(1.0 / 60)
	scene._physics_process(0.016)
	scene.charge_hands._physics_process(0.016)
	check(absf(game.vitals.health - 80) < 0.01 and game.healing_left == 0 and not game.medkit_equipped, "40 HP in four seconds")
	check(not gun.stowed and not gun.holding and gun.stats == first and not scene.charge_hands.visible, "Weapon restored")
	game.give_item("medkit")
	press(KEY_H)
	press(KEY_U)
	check(game.healing_left > 0, "Treatment before death")
	game.hurt(1, 1, 0, 500.0, scene.player.global_position, Vector3.FORWARD, 3)
	check(game.is_dead() and not game.medkit_equipped and game._healing.is_empty() and scene.watcher.on, "Death stops healing")
	press(KEY_H)
	check(not game.medkit_equipped, "Spectator has no hands")
	game._packs[2].take("medkit")
	game._vitals[2].health = 20
	game._on_asked(2, [1, true], &"medkit")
	check(game._healing.has(2), "Other peer starts treatment")
	game._lead(game.time_left + 1.0)
	check(game.phase == MatchRules.OVER and game._healing.is_empty() and game._vitals[2].health == 20, "Round ending cancels before further healing")


func run() -> void:
	settings = root.get_node("Settings")
	var session = root.get_node("Session")
	session.changes_scene = false
	session.players = {1: {"team": 1, "name": "Host"}, 2: {"team": 1, "name": "Guest"}, 3: {"team": 0, "name": "Other"}}
	session.begin_round()
	session.round.dice = 782
	scene = load("res://scenes/play.tscn").instantiate()
	game = scene.get_node("Match")
	game.times[0] = 0.1
	root.add_child(scene)
	for id in [2, 3]:
		game._on_asked(id, [], &"loaded")
	while scene.has_node("WarmUp"):
		await process_frame
	for frame in 20:
		await physics_frame
	check(game.phase == MatchRules.LOOTING, "Loot phase")
	game._vitals[3].health = 50
	game._on_asked(3, [1, true], &"medkit")
	check(not game._healing.has(3) and game._packs[3].items.medkit == 1, "No treatment while scouting")
	if "--test-profile" in OS.get_cmdline_user_args():
		preferences()
	frame_limit()
	for action in settings.bindings:
		settings.bindings[action] = action
	settings.sensitivity = 1.0
	settings.ads_multiplier = 1.0
	settings.invert_y = false
	mouse()
	looting()
	await cabinet_keypress()
	cupboards()
	wheel()
	smoke(false)
	game._lead(game.time_left + 0.1)
	smoke(true)
	treatment()
	scene.queue_free()
	await process_frame
	await process_frame
	print("Interaction checks: ", checks, ", failures: ", failures)
	quit(int(failures > 0))

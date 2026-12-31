extends SceneTree
## Run with tests/repeated_rounds.sh. Real ENet sessions, full maps and scene changes.
## Synchronize the test drivers out of band so a slow peer cannot miss an assertion.

const ROUNDS := 12
var session
var who: String
var folder: String
var host: bool
var checks := 0
var failed := 0
var serial := 0
var shots := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		push_error("%s serial=%d %s" % [who, serial, message])


func mark(stage: String, contents := "ok") -> void:
	var file := FileAccess.open(folder.path_join("%s-%d-%s" % [who, serial, stage]), FileAccess.WRITE)
	file.store_string(contents)
	file.close()


func together(stage: String) -> void:
	mark(stage)
	if host:
		for peer in ["a", "b"]:
			while not FileAccess.file_exists(folder.path_join("%s-%d-%s" % [peer, serial, stage])):
				await process_frame


func key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func tap(code: Key) -> void:
	key(code, true)
	key(code, false)


## Optional windowed guest. Headless Godot cannot own an OS pointer.
func check_focus(scene) -> void:
	tap(KEY_ESCAPE)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = Vector2(8, 8)
	click.pressed = true
	root.push_input(click)
	click.pressed = false
	root.push_input(click)
	check(scene.round_hud.pause.visible and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "Esc owns pointer outside panel")
	tap(KEY_ESCAPE)
	check(Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "resume recaptures")
	var other := Window.new()
	other.hide()
	other.force_native = true
	other.size = Vector2i(200, 200)
	root.add_child(other)
	other.show()
	other.grab_focus()
	for i in 10:
		await process_frame
	check(not root.has_focus() and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "focus loss releases pointer")
	other.queue_free()
	root.grab_focus()
	for i in 10:
		await process_frame
	check(root.has_focus() and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "refocus restores camera")
	print("Focus cycle ", serial, " mouse=", Input.mouse_mode, " focused=", root.has_focus())


func run() -> void:
	var args := OS.get_cmdline_user_args()
	who = args[0]
	folder = args[1]
	host = who == "host"
	session = root.get_node("Session")
	session.only_here = true
	session.first_port = 27000 + int(folder.hash() % 10000)
	session.obeyed = true
	session.my_name = who
	session.round_begins.connect(func(info: Dictionary) -> void:
		load("res://scripts/warm_up.gd").even_headless = who == "b" and info.serial % 3 == 1
		if who == ("a" if info.serial % 2 else "b"):
			OS.delay_msec(350))
	change_scene_to_file(session.MENU)
	await scene_changed
	if host:
		check(session.host(), "host")
		mark("code", session.code)
		while session.players.size() != 3 or session.players.values().any(func(p): return p.has("here")):
			await process_frame
	else:
		check(session.join(FileAccess.get_file_as_string(folder.path_join("host-0-code"))), "join")
	for index in ROUNDS:
		if index % 4 == 0 and host:
			current_scene.start_button.pressed.emit()
		while not session.match_node or session.round.serial == serial:
			await process_frame
		check(session.round.serial > serial and session.round.teams.size() == 3, "new round identity")
		serial = session.round.serial
		var game = session.match_node
		var scene = current_scene
		var player = game.player
		if host:
			game._rules.set_times(0.4, 60, 60)
		while game.phase == MatchRules.WAITING:
			await physics_frame
		check(game.phase == MatchRules.COUNTDOWN and player.held and game.rifle.held_back, "countdown locks")
		check(player.use_keyboard and not scene.watcher.on and player.is_physics_processing(), "live controls after load")
		tap(KEY_ESCAPE)
		check(scene.round_hud.pause.visible, "Esc opens menu")
		root.focus_exited.emit()
		root.focus_entered.emit()
		tap(KEY_ESCAPE)
		check(not scene.round_hud.pause.visible, "Esc returns")
		while game.phase == MatchRules.COUNTDOWN:
			await physics_frame
		await physics_frame
		check(game.phase == MatchRules.LOOTING and not player.held and game.rifle.held_back, "looting locks")
		check(scene.barriers.is_up and player.scouting == (game.my_team() == 0), "team scouting and barriers")
		tap(KEY_TAB)
		check(scene.inventory.visible, "inventory opens")
		tap(KEY_ESCAPE)
		check(not scene.inventory.visible, "inventory closes")
		root.focus_exited.emit()
		root.focus_entered.emit()
		if DisplayServer.get_name() != "headless":
			await check_focus(scene)
		var start: Vector3 = player.global_position
		var moved := 0.0
		for code in [KEY_W, KEY_D, KEY_S, KEY_A]:
			key(code, true)
			for frame in 12:
				await physics_frame
			key(code, false)
			moved = Vector2(player.position.x - start.x, player.position.z - start.z).length()
			if moved > 0.2:
				break
		print("peer=%s id=%d serial=%d team=%d seed=%d start=%s keyboard=%s held=%s rifle=%s scout=%s watch=%s move=%.3f" % [
			who, session.me(), serial, game.my_team(), session.round.dice, start, player.use_keyboard, player.held,
			game.rifle.held_back, player.scouting, scene.watcher.on, moved])
		check(moved > 0.2, "physical key movement")
		await together("moved")
		# Give a guest a test charge and a clear surface after measuring actual spawn movement.
		var mine := false
		if index == 0:
			var planter: int = game._team(0)[1]
			mine = session.me() == planter
			var feet := Vector3(60, 5, 60)
			var wall := Kit.panel(Kit.DRYWALL, feet + Vector3(-1, 0, -1.5), Vector3.BACK, 2, 3, 0.05)
			game.world.add_child(wall)
			game.world.adopt(wall)
			if host:
				game._packs[planter].items["strip"] = 1
			if mine:
				player.set_physics_process(false)
				player.global_position = feet
				player.rotation = Vector3.ZERO
				game.pack.items["strip"] = 1
				tap(KEY_G)
				for frame in 18:
					await physics_frame
				scene.place_charge()
			for frame in 180:
				if game.charges() > 0:
					break
				await physics_frame
			check(game.charges() == 1, "guest plant replicated")
			if mine:
				check(not game.has_item("strip"), "confirmed guest spend")
				for frame in 36:
					await physics_frame
				scene.detonate_charge()
				game._ask(&"set_off", ["strip", 0])
			await together("planted")
		if host:
			game._lead(61.0)
		while game.phase == MatchRules.LOOTING:
			await physics_frame
		await physics_frame
		check(game.phase == MatchRules.FIGHT and not player.held and not game.rifle.held_back and not player.scouting and not scene.barriers.is_up, "combat controls")
		if index == 0:
			for frame in 10:
				await physics_frame
			check(game.charges() == 1, "no queued detonation")
			if mine:
				game._ask(&"set_off", ["strip", 0])
				for frame in 10:
					await physics_frame
				check(game.charges() == 1, "host refuses stale Fight token")
				scene.detonate_charge()
			for frame in 120:
				if game.charges() == 0:
					break
				await physics_frame
			check(game.charges() == 0, "guest Fight detonation replicated")
		var paired: Array = game._team(0) if game._team(0).size() == 2 else game._team(1)
		var victim: int = paired[index % 2]
		await together("fight")
		if host:
			game.hurt(victim, 0, 0, 500, game._place_of(victim) + Vector3.UP, Vector3.RIGHT, paired[1 - index % 2])
		while not game.is_dead(victim):
			await physics_frame
		if victim == session.me():
			scene.watcher.next()
			check(scene.watcher.on and scene.watcher.whom != victim and player.held and game.rifle.held_back and not player.is_physics_processing(), "dead spectator")
		else:
			check(not player.held and not scene.watcher.on, "survivor")
		shots = 0
		game.someone_shot.connect(func(_id, _gun, _from): shots += 1)
		await together("death")
		if host:
			game._lead(61.0)
		while game.phase == MatchRules.FIGHT:
			await physics_frame
		check(game.phase == MatchRules.OVER and game.winner == 1 and player.held == game.is_dead(), "result and death lock")
		check(game.rifle.held_back == game.is_dead(), "only survivors can shoot in Over")
		var results: Array = [game.winner, game.how, session.score.duplicate(), session.stats.duplicate(true)]
		var shooter: int = paired[1 - index % 2]
		await together("over")
		if game.teams[shooter] == 0:
			if session.me() == shooter:
				game._ask(&"shot", [game.rifle.stats.gun, player.global_position + Vector3.UP, Vector3.UP, 123])
			for frame in 90:
				if shots > 0:
					break
				await physics_frame
			check(shots == 1, "Over shot accepted and relayed")
		await together("shots")
		var opponent: int = game._team(1 - game.teams[shooter])[0]
		if host:
			game.hurt(opponent, 0, 0, 500, game._place_of(opponent) + Vector3.UP, Vector3.RIGHT, shooter)
		for frame in 90:
			if game.is_dead(opponent):
				break
			await physics_frame
		check(game.is_dead(opponent) and game.phase == MatchRules.OVER, "Over death replicated")
		check(results == [game.winner, game.how, session.score, session.stats], "result frozen")
		await together("result")
		if index % 4 == 3:
			if host:
				tap(KEY_ESCAPE)
				scene.round_hud.button("lobby").pressed.emit()
			while not session.round.is_empty() or not current_scene or current_scene == scene:
				await process_frame
			check(session.score == [0, 0] and session.players.size() == 3 and current_scene.lobby.visible, "lobby reset")
			await together("lobby")
		elif host:
			game._lead(7.0)
	print("DONE ", who, " rounds=", ROUNDS, " checks=", checks, " failures=", failed)
	if not host:
		await create_timer(0.6).timeout
	quit(int(failed > 0))

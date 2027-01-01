extends SceneTree
## Three separate ENet processes. Files synchronize test steps only.
var failed := false
var who: String
var folder: String
var session
var helper_hit := false
const RANGE_TARGET := Vector3(50, 6, 45)


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	if not ok:
		failed = true
		push_error(who + " " + what)


func mark(stage: String, contents := "ok") -> void:
	var file := FileAccess.open(folder.path_join(who + stage), FileAccess.WRITE)
	file.store_string(contents)
	file.close()


func together(stage: String) -> void:
	mark(stage)
	for peer in ["host", "helper", "defender"]:
		while not FileAccess.file_exists(folder.path_join(peer + stage)):
			await process_frame


func tap(code: Key) -> void:
	for pressed in [true, false]:
		var key := InputEventKey.new()
		key.physical_keycode = code
		key.keycode = code
		key.pressed = pressed
		Input.parse_input_event(key)
		Input.flush_buffered_events()


## Fire through the rifle signal and the normal client-to-host shot request.
func shoot(game) -> void:
	var eye: Vector3 = game.player.global_position + Vector3.UP * 1.5
	game.rifle.camera.global_position = eye
	game.rifle.camera.look_at(RANGE_TARGET + Vector3.UP * 1.24)
	game.rifle._behind = Vector2.ZERO
	game.rifle.muzzle.global_position = eye - game.rifle.camera.global_basis.z * 0.4
	game.rifle.trigger = true
	game.rifle._physics_process(1.0 / 60)
	game.rifle.trigger = false


func run() -> void:
	var args := OS.get_cmdline_user_args()
	who = args[0]
	folder = args[1]
	var host := who == "host"
	session = root.get_node("Session")
	session.changes_scene = false
	session.only_here = true
	session.my_name = who
	if host:
		session.first_port = 32000 + folder.hash() % 12000
		if not session.host():
			quit(1)
			return
		mark("code", session.code)
		while session.players.size() < 3 or session.players.values().any(func(p): return p.has("here")):
			await process_frame
		for id: int in session.players:
			session.players[id].team = int(session.players[id].name == "defender")
		session.begin_round()
	else:
		check(session.join(FileAccess.get_file_as_string(folder.path_join("hostcode"))), "Join")
	while not session.round:
		await process_frame
	var ids := {}
	for id: int in session.players:
		ids[session.players[id].name] = id
	var target: int = ids.defender
	var scene = load(session.PLAY).instantiate()
	var game = scene.get_node("Match")
	game.times = [0.2, 0.3, 60.0]
	root.add_child(scene)
	while game.phase != MatchRules.FIGHT:
		await physics_frame
	tap(KEY_TAB)
	check(scene.inventory.visible and scene.inventory.cells.size() > 0, "Tab opens both")
	tap(KEY_TAB)
	check(not scene.inventory.visible, "Tab closes")
	var settings = root.get_node("Settings")
	settings.bindings[KEY_TAB] = KEY_I
	tap(KEY_TAB)
	check(not scene.inventory.visible, "Former binding")
	var avatar = game.bodies[target]
	if host:
		for item in ["rifle", "pistol", "helmet", "vest_light", "medkit", "strip"]:
			var at = game._place_of(target)
			game._drop([[item, -1]], at)
			game._hear_take(target, game.loot.numbers().max(), -1)
	while not avatar.equipment.has("strip"):
		await physics_frame
	if who == "defender":
		game.player.set_physics_process(false)
		game.player.global_position = Vector3(40, 0, 8)
		game.rifle.switch_to(1)
	else:
		while not game.outside.marked.has(target):
			await physics_frame
	check(game.outside.marked.has(target) == (who != "defender"), "Attacker-only marker")
	await together("reveal")
	for frame in 180: # the switch takes a moment to reach the others
		if avatar.body.gun == 0 and avatar.equipment.models.has("rifle") and avatar.equipment.models.rifle.visible:
			break
		await physics_frame
	check(avatar.body.gun == 0 and avatar.equipment.models.rifle.visible and not avatar.equipment.models.pistol.visible, "Weapon switch and sling")
	check(avatar.equipment.models.helmet.visible and avatar.equipment.models.vest_light.visible, "Armor")
	await together("slung") # nobody drops it before everyone has looked
	if who == "defender":
		game.player.global_position = Vector3(12, 0, -4)
		check(game.lay_down("rifle"), "Drop rifle")
	while game.outside.marked.has(target) or avatar.equipment.has("rifle"):
		await physics_frame
	await together("inside")
	if who == "defender":
		scene.hold_charge("strip")
	while avatar.equipment._hand != "strip":
		await physics_frame
	check(avatar.equipment.models.strip.get_parent() == avatar.body._hold_node and not avatar.body._gun_node.visible, "Charge in hand")
	await together("charge")
	if who == "defender":
		scene.put_charge_away()
	while avatar.equipment._hand:
		await physics_frame
	await together("stowed")
	if host:
		# Controlled self-damage to break armor and allow healing, never an assist.
		game.hurt(target, 0, 0, 12, avatar.global_position + Vector3.UP * 1.6, Vector3.FORWARD, target, 10, 111)
	while avatar.equipment.has("helmet"):
		await physics_frame
	if who == "defender":
		check(game.equip_medkit() and game.use_medkit(), "Treat")
	while not avatar.body.healing:
		await physics_frame
	check(not avatar.equipment.has("medkit") and avatar.body._kit.visible and not avatar.body._gun_node.visible, "Medkit spent and in hand")
	await together("heal")
	game.player.set_physics_process(false)
	game.player.global_position = RANGE_TARGET if who == "defender" else RANGE_TARGET + Vector3(-1 if host else 1, 0, 5)
	game.player.rotation.y = PI if who == "defender" else 0.0
	await together("range")
	for frame in 55:
		await physics_frame
	if who == "helper":
		shoot(game)
	if host:
		for frame in 120:
			if session._damaged_by[target].has(ids.helper):
				helper_hit = true
				break
			await physics_frame
		check(helper_hit, "Guest shot reached the defender")
		for attempt in 10:
			if game.is_dead(target):
				break
			shoot(game)
			for frame in 12:
				await physics_frame
		check(game.is_dead(target), "Host fired lethal shot")
		print("Guest hit before host kill: ", helper_hit)
	while game.phase != MatchRules.OVER or not session.stats[target].deaths:
		await physics_frame
	if host:
		game.hurt(ids.helper, 1, 2, 1000, game._place_of(ids.helper) + Vector3.UP, Vector3.FORWARD, 1)
	await create_timer(0.25).timeout
	for frame in 180: # word of the death may still be on its way
		if who == "host" or scene.watcher.on:
			break
		await physics_frame
	tap(KEY_I)
	check(scene.inventory.visible, "Remapped scoreboard while alive or watching")
	if who != "host":
		check(scene.watcher.on and scene.inventory.cells.is_empty(), "Dead spectator has scoreboard only")
	check(avatar.equipment.bits == 0 and not avatar.body._gun_node and not avatar.body._kit.visible, "Equipment removed on death")
	check(session.stats[1] == {"kills": 1, "deaths": 0, "assists": 0}, "Killer")
	check(session.stats[ids.helper] == {"kills": 0, "deaths": 0, "assists": 1}, "Helper")
	check(session.stats[target] == {"kills": 0, "deaths": 1, "assists": 0}, "Defender")
	print(who, " sees ", session.stats)
	await together("scored")
	if host:
		session.begin_round(false, true)
	while session.round.number != 2:
		await process_frame
	scene.queue_free()
	await process_frame
	check(session.stats[ids.helper].assists == 1 and session.round.teams[target] == 0, "Carry totals across swap")
	scene = load(session.PLAY).instantiate()
	root.add_child(scene)
	while scene.game.phase == MatchRules.WAITING:
		await process_frame
	check(not scene.game.is_dead(target) and scene.game.bodies[target].equipment.bits != 0, "Fresh role on respawn")
	await together("respawn")
	if host:
		session.to_lobby()
	while session.round:
		await process_frame
	check(session.stats.is_empty(), "Lobby reset")
	scene.queue_free()
	await create_timer(0.15).timeout
	await together("reset")
	if who == "helper":
		session.leave()
	else:
		while session.players.has(ids.helper):
			await process_frame
		check(session.players.size() == 2 and session.stats.is_empty(), "Departure removed from both rosters")
		if host:
			await create_timer(0.3).timeout
	print(who, " assisted kill ", "failed" if failed else "passed")
	quit(int(failed))

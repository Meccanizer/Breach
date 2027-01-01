extends SceneTree
## Run two processes like lobby_checks.gd, with -- host <invite-file> and -- guest <invite-file>.
## The guest uses ordinary reliable take/use requests, including a repeat for the same loot.
var session
var game
var play
var cabinet
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)


func until(condition: Callable, label: String) -> void:
	for tick in 600:
		if condition.call():
			return
		await physics_frame
	push_error("Timed out: " + label)
	failures += 1
	quit(1)
	await process_frame


func open_settings(panel: Node) -> void:
	var settings = root.get_node("Settings")
	for child in panel.find_children("*", "Button", true, false):
		if child.text == "Settings" and child.is_visible_in_tree():
			child.pressed.emit()
			check(settings.visible and settings.find_child("sensitivity", true, false) != null, "Shared mouse controls")
			settings.hide()
			return
	check(false, "No Settings button")


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var host := args[0] == "host"
	session = root.get_node("Session")
	session.only_here = true
	session.first_port = 37000 + int(args[1].hash() % 9000)
	session.changes_scene = false
	var menu = load("res://scenes/menu.tscn").instantiate()
	root.add_child(menu)
	menu.remembers = false
	open_settings(menu)
	if host:
		check(session.host(), "Loopback host")
		var file := FileAccess.open(args[1], FileAccess.WRITE)
		file.store_string(session.code)
		file.close()
		await until(func(): return session.players.size() == 2 and not session.players.values()[1].has("here"), "connection")
		open_settings(menu.lobby)
		session.begin_round()
	else:
		check(session.join(FileAccess.get_file_as_string(args[1])), "Loopback join")
		await until(func(): return not session.round.is_empty(), "round start")
	menu.free()
	play = load("res://scenes/play.tscn").instantiate()
	game = play.get_node("Match")
	game.times = [0.1, 0.3, 90.0]
	root.add_child(play)
	await until(func(): return game.may_fight(), "Fight")
	var number: int = game.loot._next
	for one in game.things._all.values():
		if one.state.kind in ["kitchen_cabinet", "wall_cabinet"] and one.state.goal.has("door_l"):
			cabinet = one.state
			break
	check(cabinet != null, "Map has cabinet")
	if host:
		await observe_guest(session.players.keys()[1])
	else:
		await interact(number)
	session.match_node = null
	play.queue_free()
	await process_frame
	await process_frame
	print(args[0], " interaction failures: ", failures)
	quit(int(failures > 0))


func observe_guest(id: int) -> void:
	await until(func(): return cabinet.turned.door_l > 0.99, "cabinet opened on host")
	game._vitals[id].health = 30
	game._tell_health(id)
	game._drop([["pistol", 11], ["medkit", -1], ["medkit", -1], ["ammo_pistol", 6]], game._place_of(id))
	var next_drop: int = game.loot._next
	await until(func(): return game.loot.item_of(next_drop + 2) == "pistol", "fast drops arrive")
	check(game.loot.rounds_of(next_drop) == 6 and game.loot.rounds_of(next_drop + 2) == 11, "Host keeps magazine and gun rounds")
	check(game.loot._next == next_drop + 3, "Repeated requests cannot manufacture loot")
	await until(func(): return game._packs[id].guns == ["pistol"] and game._packs[id].items.get("medkit", 0) == 2, "dropped loot recovered")
	var body = game.bodies[id].body
	await until(func(): return body.medkit and not body.healing, "drawn remote kit")
	check(body._kit.visible and not body._gun_node.visible, "Remote model holding kit")
	await until(func(): return body.healing, "remote treatment")
	check(game._packs[id].items.medkit == 1 and game._packs[id].guns == ["pistol"], "Host inventory")
	await until(func(): return not game._healing.has(id) and not body.medkit, "remote cancel")
	check(game._vitals[id].health > 30 and game._vitals[id].health < 50, "Partial healing")
	await until(func(): return body.healing, "remote second treatment")
	await until(func(): return not game._healing.has(id) and not body.medkit, "remote completion")
	check(not game._packs[id].items.has("medkit") and not body._kit.visible and body._gun_node.visible, "Remote weapon restored")
	game._drop([["medkit", -1]], game._place_of(id))
	await until(func(): return game._kit_serials.get(id, 0) == 3 and not game._healing.has(id), "cancel in transit")
	check(not game._packs[id].items.has("medkit"), "Host spent exactly one on immediate cancel")
	print("Host final HP ", game._vitals[id].health)
	await create_timer(0.5).timeout


func interact(number: int) -> void:
	play.player.set_physics_process(false)
	play.player.global_position = play.props._middle(cabinet, "door_l") - Vector3.UP * 1.5 + Vector3.BACK
	await create_timer(0.4).timeout
	play.props.use(cabinet.thing, "door_l")
	await until(func(): return cabinet.turned.door_l > 0.99, "replicated cabinet motion")
	await until(func(): return game.loot.item_of(number + 2) == "medkit", "loot drop")
	for offset in [0, 1, 1, 2, 3]:
		game.want(number + offset)
	await until(func(): return game.pack.items.get("medkit", 0) == 2 and game.pack.count_magazines() == 1, "guest inventory")
	check(play.rifle.ammo == 11, "No duplicate ammo")
	play.inventory.laid.emit("ammo_pistol", 6)
	play.inventory.laid.emit("medkit", -1)
	play.inventory.laid.emit("pistol", -1)
	check(game.gun_drop_pending(0) and game.pack.guns.has("pistol"), "Click requests the drop immediately and waits for host")
	play.inventory.laid.emit("ammo_pistol", 6)
	game._ask(&"lay", ["pistol", -1])
	var dropped := number + 4
	await until(func(): return game._pending_lays.is_empty() and game.loot.item_of(dropped + 2) == "pistol", "confirmed drops")
	check(game.pack.guns.is_empty() and game.pack.count_magazines() == 0 and game.pack.items.medkit == 1, "Each confirmed drop removes one item")
	check(game.loot.rounds_of(dropped) == 6 and game.loot.rounds_of(dropped + 2) == 11, "Replica keeps exact rounds")
	for offset in 3:
		check(not game.loot._is_falling(game.loot._items[dropped + offset]), "Drop is ready for pickup on arrival")
		game.want(dropped + offset)
	await until(func(): return game.pack.items.get("medkit", 0) == 2 and game.pack.guns.has("pistol") and not play.rifle.is_busy(), "recovered drops")
	play._draw_medkit()
	await create_timer(0.5).timeout
	check(game.use_medkit() and game.medkit_pending and game.healing_left == 0, "Wait for host before starting progress")
	check(not game.use_medkit(), "Duplicate use suppressed")
	await until(func(): return game.healing_left > 0 and game.healing_left < 3.5, "host progress")
	game.cancel_medkit()
	await create_timer(0.5).timeout
	var partial: float = game.vitals.health
	check(not game.medkit_equipped and game.healing_left == 0 and game.pack.items.medkit == 1, "Guest cancellation")
	play._draw_medkit()
	game.use_medkit()
	await until(func(): return not game.medkit_equipped, "end of treatment")
	check(absf(game.vitals.health - partial - 40) < 0.01 and not game.has_item("medkit"), "Guest completion")
	await until(func(): return game.loot.item_of(number + 7) == "medkit", "last kit")
	game.want(number + 7)
	await until(func(): return game.has_item("medkit"), "last pickup")
	play._draw_medkit()
	check(game.use_medkit() and game.medkit_pending, "Start in transit")
	game.cancel_medkit()
	await until(func(): return not game.medkit_pending, "cancelled kit receipt")
	check(not game.medkit_equipped and game.healing_left == 0 and not game.has_item("medkit"), "Late acceptance cannot re-equip")
	print("Guest final HP ", game.vitals.health)
	await create_timer(0.4).timeout

extends SceneTree
## Windows Godot --headless --path game --script ../tests/admin_peers.gd -- host|guest <invite-file>
var session
var game
var host := false
var failed := 0
var stage := "connect"
var messages := {}


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		failed += 1
		push_error(stage + " / " + label)


func sync(label: String) -> void:
	stage = label
	while not messages.has(label):
		session.tell(0, &"checkpoint", [label])
		await create_timer(0.1).timeout
	session.tell(0, &"checkpoint", [label])
	print("OK ", label)


func run() -> void:
	var args := OS.get_cmdline_user_args()
	host = args[0] == "host"
	create_timer(75).timeout.connect(func() -> void:
		push_error("Timeout at " + stage)
		quit(1))
	session = root.get_node("Session")
	session.only_here = true
	session.first_port = 32778
	if host:
		check(session.host(), "started")
		var file := FileAccess.open(args[1], FileAccess.WRITE)
		file.store_string(session.code)
		file.close()
		while session.players.size() != 2 or session.players.values()[1].has("here"):
			await process_frame
		session.begin_round()
	else:
		check(session.join(FileAccess.get_file_as_string(args[1])), "joined")
	while not session.match_node or session.match_node.phase < MatchRules.COUNTDOWN:
		await process_frame
	game = session.match_node
	var admin = game.admin
	var guest: int = session.players.keys().filter(func(id): return id != 1)[0]
	game.hears[&"checkpoint"] = func(_from, data): messages[data[0]] = true
	await sync("ready")
	if host:
		var f8 := InputEventKey.new()
		f8.physical_keycode = KEY_F8
		f8.pressed = true
		admin.panel._input(f8)
		check(admin.panel.shade.visible and not game.player.use_keyboard and not game.player._wants_mouse, "F8 blocks gameplay")
		check(admin.panel.selected_id == game._me, "roster starts on host")
		var row: Button = admin.panel.player_rows[guest]
		await process_frame
		var select := InputEventMouseButton.new()
		select.button_index = MOUSE_BUTTON_LEFT
		select.position = row.get_global_transform() * (row.size * 0.5)
		select.pressed = true
		root.push_input(select, true)
		select.pressed = false
		root.push_input(select, true)
		check(row.button_pressed and admin.panel.selected_id == guest, "roster selects guest")
		admin.panel.pages.current_tab = 1
		admin.panel._update()
		check(admin.panel.selected_id == guest, "equipment tab keeps selected player")
		admin.panel._press("Restart", "")
		check(admin.panel.confirm.visible, "restart confirmation")
		admin.panel.confirm.hide()
		admin.panel._input(f8)
		check(not admin.panel.shade.visible and game.player.use_keyboard, "F8 restored controls")
		for box in admin.panel.debug.checks:
			box.button_pressed = true
		admin.run("Skip")
		admin.run("Freeze")
	else:
		check(admin.panel == null and admin.run("God", 1) == "Host only", "guest refused")
		session.tell(1, &"admin_result", ["flags", ["Flight","Ammo"]])
		session.tell(1, &"admin", ["God", 1])
		session.tell(1, &"admin_result", ["move", Vector3.UP * 999])
	await sync("authority")
	while game.phase != MatchRules.FIGHT:
		await physics_frame
	check(not game.rifle.endless_ammo and not game.player.free_flight and game.player.position.y < 999, "forgery")
	check(game.phase == MatchRules.FIGHT and game.timer_frozen, "fight frozen")
	var left: float = game.time_left
	await sync("before grants")
	var door: BreakablePanel = game.world.get_node("GroundWalls/HallStudyDoor")
	if host:
		admin.run("+30")
		admin.run("Bring", guest)
		admin.run("Clear", guest)
		for item in ["pistol", "ammo_pistol", "helmet", "smoke", "charge"]:
			admin.run("Give", guest, item)
		for cheat in ["Ammo", "Flight"]:
			admin.run(cheat, guest)
		admin.panel._execute("God")
		check(admin.enabled(guest, "God") and not admin.enabled(game._me, "God"), "panel action targets selected guest")
		game.hurt(guest, 1, 0, 500, Vector3.UP, Vector3.UP, 1)
		game.world.wreck(door)
	await sync("grants")
	await create_timer(0.25).timeout
	check(is_equal_approx(game.time_left, left + 30), "adjust frozen clock")
	check(door.hole_area() > 0, "door destroyed")
	check(not game.is_dead(guest), "invulnerable")
	if host:
		check(game._place_of(guest).distance_to(game.player.global_position) < 2, "bring player")
	await sync("observed destruction")
	if host:
		admin._publish(["repair", game.world.panel_number(door)])
	else:
		check(game.player.free_flight and game.rifle.endless_ammo, "flags")
		check(game.pack.helmet and game.pack.guns.has("pistol") and game.pack.items.has("charge") and game.pack.items.has("smoke") and game.pack.count_magazines() == 1, "gear")
	await sync("repair")
	await process_frame
	check(door.hole_area() == 0 and game.world.solid_tiles(door).size() > 0, "collision restored")
	if host:
		admin.run("Disable")
		game.hurt(guest, 1, 0, 500, game._place_of(guest), Vector3.UP, 1)
		check(game.is_dead(guest), "god off")
		admin.run("Revive", guest)
		check(game._rules.is_alive(guest), "rules revive")
	await sync("revival")
	check(not game.is_dead(guest) and not game.timer_frozen, "revived and clock resumed")
	if not host:
		check(game.player.is_physics_processing() and game.player.collision_layer != 0 and not game.get_parent().watcher.on, "spectator reset")
		check(not game.rifle.endless_ammo and not game.player.free_flight and game.vitals.health == 100, "flags and health")
	var serial: int = session.round.serial
	# Exercise the same SharedThings replication as an aimed furniture command.
	var play = game.get_parent()
	var furniture = load("res://scripts/furniture.gd")
	var kind: String = furniture.small_kinds()[0]
	var place := Vector3(100,100,100)
	var prop_id: int = game.things._next
	await sync("before furniture")
	if host:
		admin.run("Flight", 1)
		game.player.use_keyboard = false
		game.player.global_position = place
		game.player.rotation = Vector3.ZERO
		game.player.camera.rotation = Vector3.ZERO
		await physics_frame
		var thing := furniture.make(kind) as RigidBody3D
		game.world.add_child(thing)
		thing.freeze = true
		thing.global_position = game.player.camera.global_position + Vector3.FORWARD * 2 - furniture.middle_of(kind)
		play.props.adopt(thing)
		await physics_frame
	await sync("furniture")
	check(game.things._all.has(prop_id), "prop adopted")
	await sync("seen")
	if host:
		admin.run("Destroy")
	await sync("removed")
	check(not game.things._all.has(prop_id), "prop removed")
	await sync("absent")
	if host:
		admin.run("Restore")
	await sync("restored")
	check(game.things._all.has(prop_id + 1), "prop recreated")
	await sync("reload")
	if host:
		admin.run("Flight", guest)
		admin.run("God", 1)
		admin.run("Hallway")
	while session.round.serial == serial or not session.match_node or session.match_node.phase < MatchRules.COUNTDOWN:
		await process_frame
	game = session.match_node
	check(session.round.map == 1 and game.get_parent().scene_file_path.ends_with("play_hallway.tscn"), "map loaded")
	check(not game.player.free_flight and game.admin.flags.is_empty(), "reset")
	game.hears[&"checkpoint"] = func(_from, data): messages[data[0]] = true
	await sync("map")
	if not host:
		session._pass_on(1, serial, &"admin_result", ["flags", ["Flight"]])
		check(not game.player.free_flight, "stale result rejected")
	if host:
		game.admin.run("God", guest)
		while session.players.has(guest):
			await process_frame
		check(not game.admin.flags.has(guest), "disconnect cleanup")
	else:
		await create_timer(0.4).timeout
	session.leave()
	await create_timer(0.4).timeout # let audio finish releasing the old map
	print("Admin failures: ", failed)
	quit(int(failed != 0))

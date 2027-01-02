extends SceneTree
## Start host, then two guests with --script ../tests/ping_peers.gd -- host|guest <shared invite file>.
var failed := 0
var heard := []


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	if not ok:
		failed += 1
		push_error(what)


func run() -> void:
	create_timer(90).timeout.connect(quit.bind(1))
	var args := OS.get_cmdline_user_args()
	var host := args[0] == "host"
	var session = root.get_node("Session")
	session.only_here = true
	session.first_port = 32941
	if host:
		check(session.host(), "host starts")
		var file := FileAccess.open(args[1], FileAccess.WRITE)
		file.store_string(session.code)
		file.close()
		while session.players.size() < 3 or session.players.values().any(func(p): return p.has("here")):
			await process_frame
		session.players[1].team = session.DEFENDERS
		session.players.values()[1].team = session.DEFENDERS
		session.players.values()[2].team = session.ATTACKERS
		session.begin_round()
	else:
		check(session.join(FileAccess.get_file_as_string(args[1])), "guest joins")
	while not session.match_node or session.match_node.phase < MatchRules.COUNTDOWN:
		await process_frame
	var game = session.match_node
	var tags = game.get_node("../Hud/PlayerTags")
	game.pinged.connect(func(id, at, title, line): heard.append([id, at, title, line]))
	var ping = load("res://scripts/team_ping.gd")
	for group in ping.LINES.values():
		for clip in group:
			check(load(ping.SOUND % clip).get_length() > 0.4, clip)
	check(ping.category("medkit") == "other" and ping.category("ammo_rifle") == "ammo", "fallback and ammo")
	game.ping()
	check(heard.is_empty(), "no countdown pings")
	while game.phase != MatchRules.LOOTING:
		await process_frame
	if host:
		var eye: Vector3 = game.head_of(1)
		game.loot.place_drop("ammo_pistol", -1, 7800, Transform3D(Basis.IDENTITY, eye + Vector3.DOWN))
		var categories := {"vest_light": "vest_light", "vest_heavy": "vest_heavy", "helmet": "helmet",
			"ammo_rifle": "ammo", "medkit": "other", "smoke": "other", "pistol": "gun"}
		for item: String in categories:
			game.loot.place_drop(item, -1, 7900, Transform3D(Basis.IDENTITY, eye + Vector3.DOWN * 0.65))
			var mark: Array = ping.new().resolve(game, 1, eye, Vector3.DOWN)
			check(mark.size() == 4 and mark[3] in ping.LINES[categories[item]], item + " callout")
			game.loot.take(7900)
		for id in game.teams:
			game.loot.place_drop("rifle", 30, 8000 + game.teams.keys().find(id), Transform3D(Basis.IDENTITY, game.head_of(id) + Vector3.DOWN * 0.65))
	await create_timer(0.65).timeout
	var defender: bool = game.my_team() == session.DEFENDERS
	if not host:
		game._ask(&"ping", [game.player.camera.global_position, Vector3.DOWN])
		game._ask(&"ping", [game.player.camera.global_position, Vector3.DOWN])
	await create_timer(1.0).timeout
	print("Received ", heard)
	check(heard.size() == 1, "only one team ping after duplicate requests")
	if heard:
		check(heard[0][2] == ("AKM" if defender else ""), "only defenders identify weapons")
		check(heard[0][3] in ping.LINES["gun" if defender else "attack"], "correct voice")
		check(tags.pings.size() == 1 and tags.radio.stream != null, "visible and audible")
	if host:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_MIDDLE
		event.pressed = true
		game.player.camera.rotation.x = -PI / 2
		game.get_parent()._command(event)
	await create_timer(1).timeout
	check(heard.size() == (2 if defender else 1), "middle click goes to teammates only")
	await create_timer(5.5).timeout
	check(tags.pings.is_empty(), "expired")
	print("Ping checks failed: ", failed)
	if host:
		await create_timer(0.5).timeout
	quit(int(failed > 0))

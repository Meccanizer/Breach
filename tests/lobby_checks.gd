extends SceneTree
## Two local Godot processes, one sharing a single code through a temporary file.
## Pass -- host <file> or -- guest <file> after the script argument.
## Add --lan to both to test instant hosting on the local network instead of loopback.

func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var session = root.get_node("Session")
	var args := OS.get_cmdline_user_args()
	var lan := "--lan" in args
	session.only_here = not lan
	if not lan:
		session.first_port = 37000 + int(args[1].hash() % 9000)
	var host := args[0] == "host"
	change_scene_to_file("res://scenes/menu.tscn")
	await scene_changed
	current_scene.remembers = false
	if host:
		current_scene.skip_router.button_pressed = lan
		current_scene.host_button.pressed.emit()
		assert(session.is_online() and session.code)
		assert(current_scene.code_label.text == session.code and session._router == null)
		var invite := JoinCode.read(session.code)
		assert(not invite.needs_answer and invite.port == session._port)
		if lan:
			assert(session.reach in ["lan", "vpn"])
			var addresses := IP.get_local_addresses()
			assert(invite.home in addresses or invite.internet in addresses)
		else:
			assert(invite.home == "127.0.0.1")
		var file := FileAccess.open(args[1], FileAccess.WRITE)
		file.store_string(session.code)
		file.close()
		while session.players.size() != 2 or session.players.values()[1].has("here"):
			await process_frame
		current_scene.start_button.pressed.emit()
	else:
		current_scene.code_field.text = FileAccess.get_file_as_string(args[1])
		current_scene.join_button.pressed.emit()
		assert(session.is_online())
	while not session.match_node:
		await process_frame
	var original = session.code
	var teams = session.round.teams.duplicate()
	var serial = session.round.serial
	var play = current_scene
	play._pause(true)
	var button = play.round_hud.button("lobby")
	assert(button.is_visible_in_tree() == host)
	if host:
		while session.match_node.phase < MatchRules.COUNTDOWN:
			await process_frame
		session.score[0] = 1
		session.stats[1].kills = 1
		button.pressed.emit()
	else:
		session.to_lobby()
		assert(not session.round.is_empty())
	while not session.round.is_empty() or not current_scene or current_scene == play:
		await process_frame
	assert(session.is_online() and session.players.size() == 2)
	assert(session.score == [0, 0] and current_scene.lobby.visible)
	assert(session.stats.is_empty())
	assert(session.code == original)
	print("Lobby restored, both connected, score cleared")
	if host:
		await create_timer(0.5).timeout
		current_scene.start_button.pressed.emit()
	while not session.match_node or session.match_node.phase < MatchRules.COUNTDOWN:
		await process_frame
	assert(session.round.serial > serial and session.round.teams == teams)
	assert(session.stats.size() == 2 and session.stats[1] == session.NO_SCORE)
	print("Restarted with same teams")
	await create_timer(0.5 if host else 0.1).timeout
	session.changes_scene = false
	session.leave()
	current_scene.queue_free()
	# Allow the mixer to release the countdown and ambient sounds.
	await create_timer(0.15).timeout
	quit()

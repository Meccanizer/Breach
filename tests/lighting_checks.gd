extends SceneTree
## Graphical loopback check. Run two copies with -- host <empty-directory> and
## -- guest <same-directory>. Add --baseline to record the old renderer too.

func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var host := args[0] == "host"
	var path := args[1] + "/"
	var session = root.get_node("Session")
	session.only_here = true
	session.first_port = 29846
	change_scene_to_file("res://scenes/menu.tscn")
	await scene_changed
	current_scene.remembers = false
	if host:
		current_scene.skip_router.button_pressed = false
		current_scene.host_button.pressed.emit()
		var invite := FileAccess.open(path + "invite", FileAccess.WRITE)
		invite.store_string(session.code)
		invite.close()
		while session.players.size() != 2 or session.players.values()[1].has("here"):
			await process_frame
	else:
		while not FileAccess.file_exists(path + "invite"):
			await process_frame
		current_scene.code_field.text = FileAccess.get_file_as_string(path + "invite")
		current_scene.join_button.pressed.emit()
	for n in 4:
		if host:
			seed(1234 if n % 2 == 0 else 214)
			if n % 2 == 0:
				current_scene.start_button.pressed.emit()
			else:
				session.next_round()
		await scene_changed
		while not session.match_node or session.match_node.phase < MatchRules.COUNTDOWN or current_scene.has_node("WarmUp"):
			await process_frame
		current_scene.player.use_keyboard = false
		current_scene.get_node("Hud").hide()
		var world = current_scene.world
		var sun = world.get_node("Sun")
		var bake = world.get_node("LightmapGI").light_data.resource_path
		var lights := root.find_children("*", "DirectionalLight3D", true, false).filter(func(l): return l.is_visible_in_tree())
		print(args[0], " round ", n, " dice ", session.round.dice, " sun ", sun.visible, " energy ", sun.light_energy, " shadows ", sun.shadow_enabled, " bake ", bake, " active ", lights)
		assert(root.find_children("*", "WorldEnvironment", true, false).size() == 1)
		assert(world.get_world_3d().environment == world.get_node("Sky").environment)
		assert(not root.disable_3d)
		if not "--baseline" in args:
			assert(sun.shadow_enabled and lights == [sun] and bake == world.sun_live)
			assert(root.get_node("RetroView").visible and root.scaling_3d_scale == 1.0)
		var camera := Camera3D.new()
		current_scene.add_child(camera)
		camera.make_current()
		for view in [
			["yard", Vector3(3, 2, 8), Vector3(13, 1.7, 0)],
			["table", Vector3(2.1, 1.55, -11.1), Vector3(3.9, 0.65, -13.2)],
			["cabinet", Vector3(13.5, 1.55, -7.2), Vector3(11.4, 0.95, -7.8)],
		]:
			camera.look_at_from_position(view[1], view[2])
			await create_timer(0.42).timeout
			await RenderingServer.frame_post_draw
			var frame := root.get_texture().get_image()
			assert(frame.save_png(path + "%s%d-%s.png" % [args[0], n, view[0]]) == OK)
		if host:
			while not FileAccess.file_exists(path + "guest%d-cabinet.png" % n):
				await process_frame
			if n % 2 == 1:
				session.to_lobby()
		if n % 2 == 1:
			await scene_changed
			assert(current_scene.lobby.visible)
			await create_timer(0.5 if host else 0.1).timeout
	print(args[0], " completed four rounds")
	quit()

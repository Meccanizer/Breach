extends SceneTree
## Windows: exercise delayed Steam avatar delivery, cache reuse, and lobby roster layout.
class FakeSteam extends RefCounted:
	var requests := 0
	func getSteamID() -> int:
		return 101
	func getPlayerAvatar(_size: int, _account: int) -> void:
		requests += 1


func _initialize() -> void:
	create_timer(45).timeout.connect(quit.bind(1))
	run.call_deferred()


func run() -> void:
	var session = root.get_node("Session")
	session.only_here = true
	session.obeyed = true
	session.changes_scene = false
	session.first_port = 45900
	assert(session.host(true))
	session.players = {1: {"name": "Carson", "team": 0}, 2: {"name": "Long Player Name Here", "team": 1}, 3: {"name": "Mendez", "team": 0, "here": false}}
	var menu = load("res://scenes/menu.tscn").instantiate()
	root.add_child(menu)
	await process_frame
	await process_frame
	assert(menu.lobby.visible and not menu.front.visible)
	assert(not menu.get_node("MenuColumn").visible)
	assert(menu.team_lists[0].get_child_count() == 2)
	assert(menu.team_lists[1].get_child_count() == 1)
	assert(menu.team_headers[0].text.ends_with("01"))
	assert(not menu.start_button.disabled)
	var fake := FakeSteam.new()
	session.steam = fake
	session.steam_ready = true
	var icon = menu.team_lists[0].get_child(0).get_child(0)
	assert(icon.picture == null)
	assert(session.profile_picture(1) == null)
	assert(session.profile_picture(1) == null and fake.requests == 1)
	var image := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	image.fill(Color("5e9ab5"))
	session._avatar_loaded(101, 64, image.get_data())
	assert(icon.picture != null)
	assert(session.profile_picture(1) == icon.picture and fake.requests == 1)
	# Invalid image data must not replace a good cached picture.
	session._avatar_loaded(101, 64, PackedByteArray([1, 2]))
	assert(session.profile_picture(1) == icon.picture)
	session.steam_ready = false
	for bounds in [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(960, 600)]:
		root.size = bounds
		await process_frame
		await process_frame
		assert(menu.lobby.size.x <= menu.size.x - 80)
		if DisplayServer.get_name() != "headless" and OS.get_cmdline_user_args():
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0].path_join("lobby-%d.png" % bounds.x))
	# A full roster must stay inside the team scroll areas.
	for id in range(4, 33):
		session.players[id] = {"name": "Player %d" % id, "team": id % 2}
	menu._refresh()
	await process_frame
	await process_frame
	assert(menu.team_lists[0].get_parent().size.y == 228)
	session.leave()
	menu.queue_free()
	await process_frame
	print("Lobby layout, delayed profile pictures, caching and fallback checks passed")
	quit()

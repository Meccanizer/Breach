extends SceneTree
## A staged full game scene with fixed poses. Run with --headless or pass
## -- <existing output directory> on a graphical run for screenshots.
var scene
var game
var tags
var camera: Camera3D
var failed := false
const YARD := Vector3(14, 0, 8)


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	if not ok:
		failed = true
		push_error(what)


func pose(id: int, at: Vector3, yaw: float, pack: Gear.Pack, held: int, item := "") -> void:
	var avatar = game.bodies[id]
	game._on_equipment([id, pack.appearance()])
	avatar.take_state({"pos": at, "yaw": yaw, "pitch": 0.0, "velocity": Vector3.ZERO,
		"height": 1.8, "in_air": false, "torch": false, "gun": held, "hand_item": item}, 0)
	avatar.set_process(false)
	avatar._take_light()


func capture(label: String) -> void:
	await process_frame
	await process_frame
	if DisplayServer.get_name() != "headless" and OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		var path := OS.get_cmdline_user_args()[0].path_join(label + ".png")
		check(root.get_texture().get_image().save_png(path) == OK, "Save " + path)


func run() -> void:
	var session = root.get_node("Session")
	session.changes_scene = false
	session.players = {1: {"name": "Parker", "team": 0}, 2: {"name": "Marlow", "team": 0},
		3: {"name": "Nightingale", "team": 0}, 4: {"name": "Ellis", "team": 1}, 5: {"name": "Reed", "team": 1}}
	session.begin_round()
	session.round.number = 4
	session.round.dice = 782
	scene = load(session.PLAY).instantiate()
	scene.get_node("Player").use_keyboard = false
	root.add_child(scene)
	game = scene.game
	game.set_physics_process(false)
	scene.player.set_physics_process(false)
	scene.player.set_process(false)
	while scene.has_node("WarmUp"):
		await process_frame
	game._on_phase([MatchRules.FIGHT, 86.0, 0, 0, [2, 1], 1])
	scene.round_hud._big_left = 0
	scene.round_hud._phase_for = 20
	camera = scene.player.camera
	scene.player.global_position = YARD
	tags = scene.get_node("Hud/PlayerTags")
	var pack := Gear.Pack.of_role("breacher")
	pack.take("rifle")
	pose(2, YARD + Vector3(-0.95, 0, -2.7), -0.44, pack, 5)
	var leader := Gear.Pack.of_role("leader")
	leader.take("pistol")
	pose(3, YARD + Vector3(0.72, 0, -2.65), 2.5, leader, 2)
	var enemy := Gear.Pack.new()
	for item in ["helmet", "pistol", "vest_light", "smoke", "medkit"]:
		enemy.take(item)
	pose(4, YARD + Vector3(0.6, 0, -6), 2.3, enemy, 0)
	camera.global_position = YARD + Vector3.UP * 1.37
	camera.look_at(YARD + Vector3(0, 1.04, -2.7))
	await capture("teammates")
	check(tags.labels.has(2) and tags.labels.has(3) and not tags.labels.has(1) and not tags.labels.has(4), "Only living teammates")
	check(tags.labels[2].get_child(0).custom_minimum_size == Vector2(24, 24), "Profile icon beside teammate name")
	check(tags.labels[2].get_node("PlayerName").get_theme_font_size("font_size") == 19, "Compact teammate name")
	var partner = game.bodies[2]
	var before = partner.hit_parts()
	var stripped := Gear.Pack.new()
	stripped.take("shotgun")
	partner.show_equipment(stripped.appearance())
	check(before == partner.hit_parts(), "No equipment hitboxes")
	partner.show_equipment(pack.appearance())
	check(not game.bodies[1].is_visible_in_tree(), "No local body")
	game._on_outside([4, true])
	await capture("outside")
	check(tags.labels[4].visible, "Outside marker visible")
	game._on_outside([4, false])
	tags._process(0.1)
	check(not tags.labels[4].visible, "No enemy tag on re-entry")
	session.record_damage(5, 1, 14, false, MatchRules.FIGHT)
	session.record_damage(5, 3, 90, true, MatchRules.FIGHT)
	game._gone[5] = true
	scene.show_inventory(true)
	await capture("scoreboard")
	var click := InputEventMouseButton.new()
	click.position = scene.inventory.scoreboard.rect.get_center() * scene.inventory._scale
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	scene.inventory._gui_input(click)
	check(scene.inventory.visible, "Clicking the scoreboard leaves inventory open")
	var settings = root.get_node("Settings")
	var original: int = settings.bindings[KEY_TAB]
	settings.bindings[KEY_TAB] = -MOUSE_BUTTON_XBUTTON1
	click.button_index = MOUSE_BUTTON_XBUTTON1
	scene.inventory._gui_input(click)
	check(not scene.inventory.visible, "Remapped mouse toggle")
	settings.bindings[KEY_TAB] = original
	scene.show_inventory(true)
	for id in range(6, 33):
		session.players[id] = {"name": "Player %02d WWWWWWWWWW" % id, "team": id % 2}
		if id < 31:
			game.teams[id] = id % 2
	root.size = Vector2i(1024, 768)
	await capture("roster")
	check(scene.inventory.scoreboard.rect.end.y <= scene.inventory.size.y / scene.inventory._scale, "Large roster fits")
	scene.show_inventory(false)
	for id in range(6, 33):
		game.teams.erase(id)
		session.players.erase(id)
	var rig: Skeleton3D = partner.body.skeleton
	var anchor: Vector3 = rig.global_transform * rig.get_bone_global_pose(partner.body._bones.Head).origin + Vector3.UP * 0.34
	for resolution in [Vector2i(1280, 720), Vector2i(1024, 768), Vector2i(1920, 1080)]:
		root.size = resolution
		await process_frame
		for distance in [2.0, 8.0, 18.0]:
			for aiming in [false, true]:
				camera.global_position = anchor + Vector3.BACK * distance
				camera.look_at(anchor)
				scene.rifle.aiming = aiming
				scene.rifle.aim = float(aiming)
				scene.rifle._process(0.05)
				scene.get_node("Hud")._process(0.01)
				# A heavy gun is still swinging after the camera jumped; measure from the middle of the screen, not its aim dot.
				scene.get_node("Hud/Dot").visible = false
				tags._process(0.5)
				var label: HBoxContainer = tags.labels[2]
				check(label.visible and label.modulate.a > 0.2 and label.modulate.a < 0.36, "Crosshair fade %s at %s ADS %s" % [resolution, distance, aiming])
				camera.rotate_y(0.32)
				tags._process(0.04)
				check(label.modulate.a > 0.36 and label.modulate.a < 1.0, "Smooth transition")
				tags._process(0.5)
				check(label.visible and label.modulate.a > 0.95, "Opacity restored")
				camera.rotate_y(PI)
				tags._process(0.1)
				check(not label.visible, "Behind camera")
	game._gone[2] = true
	camera.look_at(anchor)
	tags._process(0.1)
	check(not tags.labels[2].visible, "Dead teammate hidden")
	game._gone.erase(2)
	scene.rifle.aim = 0.0
	scene.rifle.aiming = false
	camera.rotation = Vector3(-0.17, 0, 0)
	pose(1, YARD, 0, game.pack, -1)
	session.record_damage(1, 4, 100, true, MatchRules.FIGHT)
	game._on_health([0, 0, 0, 0])
	game._on_death([1, 4, 1, Vector3.BACK, 0, YARD + Vector3.UP, 100])
	scene.watcher.next()
	scene.watcher._process(1.0)
	scene.round_hud._big_left = 0
	scene.show_inventory(true)
	await capture("spectator")
	check(scene.watcher.on and scene.inventory.cells.is_empty(), "Only scoreboard while spectating")
	# Let the audio mixer finish releasing the scene's ambient loops before exit.
	scene.queue_free()
	await create_timer(0.15).timeout
	print("Player view checks ", "failed" if failed else "passed")
	quit(int(failed))

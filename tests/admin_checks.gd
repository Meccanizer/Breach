extends SceneTree
## Run with Windows Godot --headless --path game --script ../tests/admin_checks.gd
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func run() -> void:
	var session := root.get_node("Session")
	session.practice(0)
	while not session.match_node or session.match_node.phase != MatchRules.COUNTDOWN:
		await process_frame
	var game = session.match_node
	var play = game.get_parent()
	var admin = game.admin
	admin.panel.open_panel()
	if "--render-panel" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://panel.png")
	for page in 5:
		admin.panel.pages.current_tab = page
		admin.panel._update()
		await process_frame
	for box in admin.panel.debug.checks:
		box.button_pressed = true
	admin.panel.close_panel()
	admin.run("Start")
	await physics_frame
	await physics_frame
	check(game.phase == MatchRules.LOOTING, "start")
	admin.run("Skip")
	await physics_frame
	await physics_frame
	for item: String in Gear.ITEMS:
		admin.run("Clear", 1)
		admin.run("Give", 1, item)
		check(game._packs[1].to_data() == game.pack.to_data() and not game.pack.is_empty(), "grant " + item)
	admin.run("Clear", 1)
	admin.run("Give", 1, "rifle")
	admin.run("Refill", 1)
	check(game.pack.count_magazines() == game.pack.room(), "refill")
	admin.run("Ammo", 1)
	var before: int = game.pack.rounds.rifle
	game._hear_shot(1, Gear.stats_of("rifle").gun, game._place_of(1) + Vector3.UP, Vector3.UP, 42)
	check(game._packs[1].rounds.rifle == before, "unlimited ammo on host")
	admin.run("Flight", 1)
	admin.run("God", 1)
	game.player.use_keyboard = false
	game.player.global_position = Vector3(100, 100, 100)
	game.player.rotation = Vector3.ZERO
	game.player.camera.rotation = Vector3.ZERO
	var at: Vector3 = game.player.camera.global_position
	var wall := Kit.panel(Kit.DRYWALL, at + Vector3(-1,-1,-4), Vector3.BACK, 2, 3, 0.05)
	game.world.add_child(wall)
	game.world.adopt(wall)
	await physics_frame
	check(admin.tools.aim().get("collider") == wall, "ray")
	admin.run("Breach")
	await physics_frame
	await physics_frame
	check(wall.hole_area() > 0, "breach")
	admin.run("Restore")
	check(wall.hole_area() == 0, "repair through hole")
	admin.run("Destroy")
	await physics_frame
	await physics_frame
	check(wall.hole_area() > 5.9, "whole wall")
	admin.run("Restore")
	check(wall.hole_area() == 0, "restore missing wall")
	var furniture = load("res://scripts/furniture.gd")
	var kind: String = furniture.small_kinds()[0]
	var thing := furniture.make(kind) as RigidBody3D
	game.world.add_child(thing)
	thing.freeze = true
	thing.global_position = game.player.camera.global_position + Vector3.FORWARD * 2 - Vector3.UP * furniture.size_of(kind).y * 0.5
	play.props.adopt(thing)
	await physics_frame
	var count: int = play.props._states.size()
	admin.run("Destroy")
	await process_frame
	await physics_frame
	check(not is_instance_valid(thing), "targeted prop removed")
	admin.run("Restore")
	check(play.props._states.size() == count, "targeted prop restored")
	var window = play.get_node("Windows").all()[0]
	admin.tools._wreck(window.pane)
	for i in 4:
		await physics_frame
	check(window.gone and window.pane.hole_area() > 0, "window removed")
	admin.tools.repair(game.world.panel_number(window.pane))
	check(not window.gone and window.pane.hole_area() == 0, "window restored")
	admin.run("Respawn", 1)
	check(game.pack.guns.size() > 0 and game.player.global_position.is_equal_approx(game._places[1]), "spawn role and position")
	admin.run("Switch", 1)
	check(session.players[1].team == 1 and game.my_team() == 0, "next team")
	admin.run("Disable")
	check(not game.rifle.endless_ammo and not game.player.free_flight, "all cheats off")
	game.hurt(1, 1, 0, 10, game.player.global_position, Vector3.UP, 1)
	admin.run("Heal", 1)
	check(game.vitals.health == 100, "heal")
	admin.run("Attackers")
	await physics_frame
	await physics_frame
	check(game.phase == MatchRules.OVER and session.score[0] == 1, "force victory")
	admin.run("Reset score")
	check(session.score == [0,0], "score reset")
	session.leave()
	await create_timer(0.4).timeout
	print("Admin checks failed: ", failures)
	quit(int(failures != 0))

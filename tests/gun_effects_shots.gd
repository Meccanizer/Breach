extends SceneTree
## Saves pictures of muzzle flashes, gun smoke and a grenade. Run without --headless, from the project root:
##   godot --path game --script ../tests/gun_effects_shots.gd -- <existing directory>
const YARD := Vector3(14, 0, 8)
const SMOKY := {2: [1, 3, 10, 30, 60], 0: [7], 1: [32], 5: [1, 6], 4: [1], 10: [100]} ## by gun: after how many shots
const PER_MINUTE := {0: 300, 1: 600, 2: 600, 4: 40, 5: 70, 10: 800}
var scene
var out := ""


func _initialize() -> void:
	create_timer(200.0).timeout.connect(quit.bind(1)) # never hang on an error
	run.call_deferred()


func capture(label: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join("effect_%s.png" % label))


func steps(count: int) -> void:
	for i in count:
		await physics_frame


func run() -> void:
	out = OS.get_cmdline_user_args()[0]
	var session = root.get_node("Session")
	session.changes_scene = false
	session.players = {1: {"name": "Viewer", "team": 0}, 2: {"name": "Target", "team": 1}}
	session.begin_round()
	scene = load(session.PLAY).instantiate()
	scene.get_node("Player").use_keyboard = false
	root.size = Vector2i(1280, 720)
	root.add_child(scene)
	while scene.has_node("WarmUp"):
		await process_frame
	scene.game.set_physics_process(false)
	scene.set_physics_process(false)
	scene.player.set_physics_process(false)
	scene.player.set_process(false)
	scene.get_node("Hud").hide()
	var rifle = scene.rifle
	var world = scene.world
	rifle.set_process(false)
	rifle.set_physics_process(false)
	scene.player.global_position = YARD
	scene.player.rotation.y = PI / 2 # along the yard
	await steps(5)
	var flash = scene.flash
	flash.set_process(false)
	for gun in 15:
		flash.fire(gun)
		await capture("flash_%02d_hip" % gun)
	flash.hide()
	# through the sights, as Rifle lines them up
	var hip: Transform3D = rifle.transform
	rifle.transform = rifle._sights
	scene.player.camera.fov = 60
	await capture("aim_before")
	for shot in 3:
		flash.fire(2, 1.0)
		await capture("aim_%d" % shot)
	flash.hide()
	rifle.transform = hip
	scene.player.camera.fov = 90
	var ahead: Vector3 = -scene.player.camera.global_basis.z
	# in a room, down its longest way
	var room: Node3D = world.get_node("Spawns").get_children().filter(func(one) -> bool: return not (one.name.begins_with("Yard") or one.name.begins_with("Attack") or one.name == "Roof"))[0]
	var space = scene.get_world_3d().direct_space_state
	var best := 0.0
	var turned := 0.0
	for i in 32:
		var from: Vector3 = room.global_position + Vector3.UP * 1.6
		var way := Vector3.FORWARD.rotated(Vector3.UP, i * TAU / 32)
		var met: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + way * 30, 1))
		var far: float = from.distance_to(met.position) if met else 30.0
		if far > best:
			best = far
			turned = i * TAU / 32
	scene.player.global_position = room.global_position
	scene.player.rotation.y = turned
	await steps(5)
	var inside: Vector3 = -scene.player.camera.global_basis.z
	print("room ", room.name, " ", best)
	var shots := 0
	for goal: int in [0, 5, 30, 60]:
		while shots < goal:
			shots += 1
			world.fire(3, rifle.muzzle.global_position, inside, 0.01, 500 + shots, 0)
			await steps(6)
		await capture("room_after_%02d" % goal)
	flash.fire(3)
	await capture("room_flash")
	flash.hide()
	scene.player.global_position = YARD
	scene.player.rotation.y = PI / 2
	await steps(700)
	for gun: int in SMOKY:
		var fired := 0
		var wait := 0.0
		for goal: int in SMOKY[gun]:
			while fired < goal:
				wait -= 1.0 / 60.0
				if wait <= 0.0:
					wait += 60.0 / PER_MINUTE[gun]
					fired += 1
					world.fire(gun, rifle.muzzle.global_position, ahead + Vector3.UP * 0.12, 0.01, 100 + fired, 0)
				await physics_frame
			await steps(4)
			await capture("smoke_%02d_after_%03d" % [gun, goal])
			print("gun %d after %d: %d puffs, hides %.2f" % [gun, goal, world.smoke_count(), world.smoke_between(scene.player.camera.global_position, scene.player.camera.global_position + ahead * 12)])
			if goal == 1:
				await steps(40)
				await capture("smoke_%02d_settled" % gun)
		await steps(180)
		await capture("smoke_%02d_later" % gun)
		await steps(540)
	# from the side: somebody fires, and a grenade comes to the house
	var one = load("res://scripts/avatar.gd").new()
	one.number = 50
	one.team = 1
	one.is_host_side = true
	one.world = world
	scene.add_child(one)
	one.take_state({"pos": YARD + Vector3(-3, 0, -0.5), "yaw": 0.0, "pitch": 0.0, "velocity": Vector3.ZERO, "height": 1.8, "in_air": false, "gun": 2, "torch": false}, 0.0)
	rifle.hide()
	await steps(10)
	one.body.flash.set_process(false)
	for gun: int in [0, 2, 4, 11]:
		one.body.flash.fire(gun)
		await capture("flash_%02d_side" % gun)
	one.body.flash.hide()
	one.hide()
	var eye: Vector3 = scene.player.camera.global_position
	var bursts := []
	world.exploded.connect(func(panel, at, _normal, heavy) -> void: bursts.append([panel, at, heavy, world.grenade_owner()]))
	scene.player.camera.look_at(Vector3(8, 1.4, -1))
	world.fire(11, eye + Vector3.DOWN * 0.2, eye.direction_to(Vector3(8, 1.6, -1)), 0.0, 5, 50)
	await steps(4)
	await capture("grenade_flies")
	var left := 200
	while bursts.is_empty() and left > 0:
		left -= 1
		await physics_frame
	await capture("grenade_0")
	await steps(8)
	await capture("grenade_1")
	await steps(60)
	await capture("grenade_2")
	await steps(400)
	await capture("grenade_3")
	world.fire(11, eye, eye.direction_to(Vector3(10.6, 2.9, -1)), 0.0, 6, 50)
	await steps(150)
	await capture("grenade_wall")
	print("burst ", bursts)
	quit()

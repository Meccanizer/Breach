extends SceneTree
## Saves pictures of blood and of what is left of the dead. Run without --headless, from the project root:
##   godot --path game --script ../tests/gore_shots.gd -- <existing directory>
const YARD := Vector3(14, 0, 8)
var scene
var out := ""


func _initialize() -> void:
	create_timer(100.0).timeout.connect(quit.bind(1)) # never hang on an error
	run.call_deferred()


func capture(label: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join("gore_%s.png" % label))


func look(from: Vector3, to: Vector3) -> void:
	scene.player.camera.global_position = from
	scene.player.camera.look_at(to)


func steps(count: int) -> void:
	for i in count:
		await physics_frame


func stand(number: int, at: Vector3, way: Vector3):
	var one = load("res://scripts/avatar.gd").new()
	one.number = number
	one.team = number % 2
	one.is_host_side = true
	one.world = scene.world
	scene.add_child(one)
	one.take_state({"pos": at, "yaw": atan2(-way.x, -way.z), "pitch": 0.0, "velocity": Vector3.ZERO, "height": 1.8, "in_air": false, "gun": 2, "torch": false}, 0.0)
	return one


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
	scene.rifle.hide()
	scene.get_node("Hud").hide()
	var gore = scene.get_node("Gore")
	# the outer wall of the house, as seen from the yard, and whoever stands before it
	var ray := PhysicsRayQueryParameters3D.create(Vector3(14, 1.6, 3), Vector3(8, 1.6, -1), 1)
	var on: Dictionary = scene.get_world_3d().direct_space_state.intersect_ray(ray)
	print("wall ", on.position, " ", on.normal, " ", on.collider)
	var back: Vector3 = on.normal
	var side := back.cross(Vector3.UP)
	# kind, gun, zone, meters to the wall, damage
	var all := [["head_rifle", 2, 0, 0.8, 110.0], ["chest_pistol", 0, 1, 0.5, 37.0], ["head_far", 2, 0, 2.6, 110.0], ["open", 0, 1, 4.5, 37.0]]
	for i in all.size():
		var about: Array = all[i]
		var foot: Vector3 = on.position + back * about[3] + side * [-0.95, 0.15, 2.2, -1.5][i]
		var down: Dictionary = scene.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(foot + back * 0.0, foot + Vector3.DOWN * 4, 1))
		foot.y = down.position.y if down else 0.0
		var one = stand(50 + i, foot, back)
		await steps(6)
		look(foot + back * 2.6 + side * 1.6 + Vector3.UP * 1.7, foot + Vector3.UP * 1.2 - back * 0.4)
		await steps(6)
		await capture(about[0] + "_before")
		var at: Vector3 = foot + Vector3.UP * (1.68 if about[2] == 0 else 1.3) + back * 0.12
		one.die(-back, about[2], about[1], at, about[4])
		gore.fell(one, about[1], about[2], at, -back, about[4])
		for shot in 3:
			await steps(3)
			await capture("%s_fly%d" % [about[0], shot])
		await steps(150)
		await capture(about[0] + "_after")
		if i == 3: # now the dead one is shot to pieces, through the world
			for piece: String in ["LeftLowerLeg", "RightUpperArm", "Head"]:
				var aim: Vector3 = one.body.ragdoll.get_node(piece).global_position
				var from := aim + back * 1.2 + Vector3.UP * 1.2
				for turn in 32: # from where nothing else of it is in the way
					var out_way := Vector3(cos(turn * 2.4), 0.3 + 0.05 * (turn % 16), sin(turn * 2.4))
					if one.body.ragdoll.meets(aim + out_way, aim - out_way * 0.2).get("piece") == piece:
						from = aim + out_way * 1.5
						break
				gore.note_shot(2, from)
				scene.world.fire(2, from, aim - from, 0.0, 7, 0)
				await steps(4)
				if piece == "Head":
					await capture("corpse_fly")
				await steps(40)
			print("off: ", ["LeftKnee", "LeftHip", "RightShoulder", "RightElbow", "Neck"].filter(func(cut: String) -> bool: return one.body.is_off(cut)))
			await steps(60)
			var middle: Vector3 = one.body.middle()
			look(middle + back * 1.3 + Vector3.UP * 1.5, middle)
			print("middle ", middle, " torso ", one.body.ragdoll.get_node("Torso").global_position, " eye ", scene.player.camera.global_position)
			await steps(3)
			await capture("corpse_after")
			gore._on_exploded(null, middle - side * 2.9 + Vector3.UP * 0.4, back, true)
			await steps(5)
			look(middle + back * 2.6 + side * 0.5 + Vector3.UP * 1.6, middle)
			await capture("corpse_blast")
	print("stains ", gore.stains(), " fps ", Engine.get_frames_per_second())
	quit()

extends SceneTree
## Pictures of props in the map from two clear sides, to look for faces that flicker through each other. Without --headless:
##   godot --path game --script ../tests/prop_shots.gd -- <existing directory> <label> <kind> [kind...]
var scene


func _initialize() -> void:
	create_timer(100.0).timeout.connect(quit.bind(1))
	run.call_deferred()


func run() -> void:
	var args := OS.get_cmdline_user_args()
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
	var space = scene.get_world_3d().direct_space_state
	var camera: Camera3D = scene.player.camera
	for kind in args.slice(2):
		for thing in scene.world.find_children("*", "Node3D", true, false):
			if str(thing.get_meta("kind", "")) != kind:
				continue
			var box := AABB()
			for mesh in thing.find_children("*", "MeshInstance3D", true, false):
				var one: AABB = mesh.global_transform * mesh.get_aabb()
				box = one if box.size == Vector3.ZERO else box.merge(one)
			var middle := box.get_center()
			var far := box.size.length() * 0.55 + 0.5
			var found: Array[Vector3] = []
			for i in 16:
				var eye := middle + Vector3(far, 0.5, 0).rotated(Vector3.UP, i * TAU / 16)
				var ray := PhysicsRayQueryParameters3D.create(eye, middle)
				ray.hit_from_inside = true
				ray.exclude = [scene.player.get_rid()]
				var hit: Dictionary = space.intersect_ray(ray)
				if hit.is_empty() or hit.collider == thing or thing.is_ancestor_of(hit.collider):
					found.append(eye)
			for i in mini(2, found.size()):
				camera.global_position = found[i * found.size() / 2]
				camera.look_at(middle)
				for frame in 8:
					await process_frame
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png(args[0].path_join("%s_%s%d.png" % [args[1], kind, i]))
			print(kind, " ", found.size(), " clear sides")
			break
	quit()

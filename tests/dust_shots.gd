extends SceneTree
## Saves pictures of dust and debris: a wall after 1, 5 and 20 shots at one spot, furniture shot at, a wall and a junction
## right after a heavy charge, and what lies on the floor of wood and glass afterwards.
## Run without --headless, from the project root:
##   python tools/quiet.py 110 <godot> --audio-driver Dummy --path game --script ../tests/dust_shots.gd -- <existing directory> [name to begin with] [shots|blast|debris]
var scene
var world
var camera: Camera3D
var out := ""
var begins := ""


func _initialize() -> void:
	create_timer(100.0).timeout.connect(quit.bind(1)) # never hang on an error
	run.call_deferred()


func capture(label: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join(begins + label + ".png"))


func wait(seconds: float) -> void:
	for i in int(seconds * 60):
		await physics_frame


## Somewhere in front of a wall of this material with nothing in the way: [panel, place on it, normal].
func find_wall(material: int, room := 3.2, wide := 2.5) -> Array:
	var pieces: Array = load("res://scripts/kit.gd").PIECE
	for panel in world.find_children("*", "BreakablePanel", true, false):
		if panel.panel_material != material or absf(panel.global_basis.z.y) > 0.1 or panel.columns * pieces[material] < wide or panel.rows * pieces[material] < 2.0 or panel.get_hinge() > 0:
			continue
		for side: float in [1.0, -1.0]:
			var at: Vector3 = panel.to_global(Vector3(panel.columns * pieces[material] * 0.5, 1.35, 0.0 if side > 0 else -panel.thickness))
			var normal: Vector3 = panel.global_basis.z * side
			var aside := normal.cross(Vector3.UP)
			var free := true
			for off: float in [-0.5, 0.0, 0.5]:
				var seen := root.world_3d.direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(at + normal * 0.05 + aside * off, at + normal * room + aside * off * 0.3 + Vector3.UP * 0.2))
				free = free and seen.is_empty() and world.is_clear(at + normal * 0.05 + aside * off, at + normal * room)
			if free and world.light_at(at + normal).get_luminance() > 0.25:
				return [panel, at, normal]
	return []


func look(from: Vector3, at: Vector3) -> void:
	camera.look_at_from_position(from, at)


func shoot(at: Vector3, normal: Vector3, count: int, far := 2.4) -> void:
	var aside := normal.cross(Vector3.UP)
	for i in count:
		var spot := at + aside * 0.13 * (i % 3 - 1) + Vector3.UP * 0.11 * (i % 4 - 1.5)
		var from := at + normal * far + aside * 0.5 - Vector3.UP * 0.1
		world.fire(2, from, (spot - from).normalized())
		await wait(0.1)


func run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0]
	begins = args[1] + "_" if args.size() > 1 else ""
	var what := args[2] if args.size() > 2 else ""
	var session = root.get_node("Session")
	session.changes_scene = false
	session.players = {1: {"name": "Viewer", "team": 0}, 2: {"name": "Target", "team": 1}}
	session.begin_round()
	scene = load(session.PLAY).instantiate()
	scene.get_node("Player").use_keyboard = false
	root.size = Vector2i(1280, 720)
	root.add_child(scene)
	scene.game.set_physics_process(false)
	scene.player.set_physics_process(false)
	scene.player.set_process(false)
	while scene.has_node("WarmUp"):
		await process_frame
	scene.player.camera.get_node("Rifle").hide()
	scene.get_node("Hud").hide()
	world = scene.get_node("World")
	camera = Camera3D.new()
	camera.fov = 70
	root.add_child(camera)
	camera.make_current()
	seed(3)
	if what in ["", "shots"]:
		await shots()
	if what in ["", "blast"]:
		await blast()
	if what in ["", "debris"]:
		await debris()
	quit()


func shots() -> void:
	for material: int in [2, 3]:
		var label: String = {2: "drywall", 3: "brick"}[material]
		var found := find_wall(material)
		if found.is_empty():
			print("no wall of ", label)
			continue
		var at: Vector3 = found[1]
		var normal: Vector3 = found[2]
		var eye := at + normal * 3.0 + Vector3.UP * 0.25
		look(eye, at)
		await capture(label + "_0")
		for count: int in [1, 5, 20]:
			# a spot of its own for each, with the air clear
			var spot := at + normal.cross(Vector3.UP) * (-0.8 if count == 1 else 0.8 if count == 5 else 0.0)
			look(spot + normal * 3.0 + Vector3.UP * 0.25, spot)
			await shoot(spot, normal, count)
			await wait(0.15)
			print(label, " ", count, " shots hide ", snappedf(world.smoke_between(camera.global_position, spot + normal * 0.03), 0.01))
			await capture("%s_%d" % [label, count])
			await wait(9.0)
	# a thing of wood
	for thing: Node3D in get_nodes_in_group(&"prop"):
		if thing.get_meta("kind") in ["wardrobe", "bookcase", "dresser", "nightstand", "table", "desk", "dining_table"] and world.light_at(thing.global_position + Vector3.UP).get_luminance() > 0.25:
			var at: Vector3 = thing.global_position + Vector3.UP * 0.4
			for turn in 8:
				var way := Vector3.BACK.rotated(Vector3.UP, turn * TAU / 8)
				var seen := root.world_3d.direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(at + way * 2.6 + Vector3.UP * 0.4, at))
				if seen.get("collider") == thing and world.is_clear(at + way * 2.6 + Vector3.UP * 0.4, at):
					look(at + way * 2.6 + Vector3.UP * 0.4, at)
					await shoot(seen.position, way, 5, 1.2)
					print("thing ", thing.get_meta("kind"))
					await capture("thing_5")
					await wait(7.0)
					return


func blast() -> void:
	var found := find_wall(3)
	for wide: float in [1.8, 1.2]:
		if found.is_empty():
			found = find_wall(3, 3.0, wide)
	if found.is_empty():
		print("no brick wall, so one of drywall")
		found = find_wall(2)
	var at: Vector3 = found[1] + found[2] * 0.01
	var eye: Vector3 = at + found[2] * 3.0 + Vector3.UP * 0.25
	look(eye, at)
	await capture("blast_before")
	world.blast(found[0], at, true)
	for moment: Array in [[0.1, "a"], [0.6, "b"], [1.5, "c"], [7.0, "d"]]:
		await wait(moment[0])
		print("blast hides ", snappedf(world.smoke_between(eye, at - found[2] * 2.0), 0.01))
		await capture("blast_" + moment[1])


func debris() -> void:
	var found := find_wall(2)
	var at: Vector3 = found[1] + found[2] * 1.0
	var thrower = scene.get_node("Debris")
	var bits = scene.get_node("Particles")
	look(at + found[2] * 1.9 + Vector3.UP * 0.2, at + Vector3.DOWN * 1.3)
	var aside: Vector3 = found[2].cross(Vector3.UP)
	for kind: int in [1, 0, 2, 3, 4]:
		var from: Vector3 = at + aside * (kind - 3.2) * 0.45
		for i in 14:
			thrower.throw(from, Vector3(randf_range(-0.8, 0.8), randf_range(0, 2), randf_range(-0.8, 0.8)), kind, randf_range(0.03, 0.16))
		bits.hit(from, Vector3.UP, kind, 0.1)
	await wait(0.3)
	await capture("debris_flying")
	await wait(2.5)
	await capture("debris_lies")
	look(at + found[2] * 0.9 - aside * 1.1 - Vector3.UP * 0.2, at - aside * 1.1 + Vector3.DOWN * 1.35)
	await capture("debris_near")
	print("chunks ", thrower.count())

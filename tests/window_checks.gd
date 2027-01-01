extends SceneTree
## godot --headless --path game --script ../tests/window_checks.gd
## Omit --headless to also measure the rendered translucency on each side.

var failures := 0


func _initialize() -> void:
	create_timer(20.0).timeout.connect(quit.bind(1))
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func run() -> void:
	var view := SubViewport.new()
	view.size = Vector2i(128, 128)
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var world := GameWorld.new()
	for i in 4:
		var start := Vector3(i * 4, 0, 0)
		world.add_child(Kit.panel(Kit.GLASS, start, Vector3.BACK, 2, 2, 0.01))
		world.add_child(Kit.window_frame(start + Vector3.BACK * 0.025, Vector3.BACK, 2, 2, 2, 1.25))
	world.add_child(Kit.panel(Kit.GLASS, Vector3(20, 3, 0), Vector3.UP, 2, 2, 0.01))
	var door := Kit.panel(Kit.GLASS, Vector3(24, 0, 0), Vector3.BACK, 1, 2, 0.01)
	door.hinge = 1
	world.add_child(door)
	view.add_child(world)
	var windows = load("res://scripts/windows.gd").new()
	windows.world = world
	view.add_child(windows)
	var panes: Array = windows.all()
	check(panes.size() == 4, "Glass roofs and doors are not windows")
	var overlay: MeshInstance3D = windows.get_node("PreparationStripes")
	var cover := overlay.material_override as ShaderMaterial
	check(cover.get_shader_parameter("opaque"), "Prep cover is configured to block sight")
	check(not overlay.visible, "Windows start uncovered")
	windows.show_preparation(MatchRules.WAITING)
	check(overlay.visible, "Covered while waiting for the round")
	windows.show_preparation(MatchRules.COUNTDOWN)
	check(overlay.visible, "Covered from countdown")
	check(panes[0].pane.visible and panes[0].frame.visible, "Prep keeps the glass and frame visible")
	windows.show_preparation(MatchRules.FIGHT)
	check(not overlay.visible and panes[0].pane.visible, "Fight restores normal glass")
	windows.show_preparation(MatchRules.COUNTDOWN)
	for one in panes:
		check(windows.nail_up(one, 0), "Can add a wooden board")
	await physics_frame
	await physics_frame
	await physics_frame
	windows.show_preparation(MatchRules.LOOTING)
	for one in panes:
		var butt: bool = one.number >= 2
		var from := Vector3.BACK if one.number % 2 else Vector3.FORWARD
		var at: Vector3 = one.pane.to_global(Vector3(0.4, 0.75, 0))
		var hit := world.blow(at + from * 0.8, -from, butt, 0)
		check(hit.get("wall") == Kit.GLASS, "Off-center melee reaches pane %d" % one.number)
	for frame in 10: # meshes are redrawn on a later frame
		await process_frame
	for one in panes:
		check(is_equal_approx(one.pane.hole_area(), 4.0) and one.pane.mesh.get_surface_count() == 0, "Whole pane shattered %d" % one.number)
		check(one.frame.hole_area() == 0 and one.boards[0].hole_area() == 0 and not one.gone, "Separate frame and board remain")
		var far: Vector3 = one.pane.to_global(Vector3(1.65, 1.65, 0))
		var query := PhysicsRayQueryParameters3D.create(far + Vector3.BACK, far + Vector3.FORWARD, 1)
		check(world.get_world_3d().direct_space_state.intersect_ray(query).is_empty(), "No distant glass collision")
	check(overlay.visible, "Shattered windows remain covered")
	if DisplayServer.get_name() != "headless":
		var camera := Camera3D.new()
		camera.set_orthogonal(0.5, 0.05, 100)
		view.add_child(camera)
		for side in [-1, 1]:
			camera.rotation.y = PI if side < 0 else 0.0
			for distance in [1.0, 40.0]:
				camera.position = Vector3(0.4, 0.75, side * distance)
				await RenderingServer.frame_post_draw
				var image := view.get_texture().get_image()
				for pixel in [Vector2i(32, 64), Vector2i(96, 64)]:
					var alpha: float = image.get_pixelv(pixel).a
					check(alpha > 0.98, "Prep blocks the full view, opacity %f at %f m" % [alpha, side * distance])
	windows.show_preparation(MatchRules.FIGHT)
	check(not overlay.visible and panes[0].pane.mesh.get_surface_count() == 0, "Fight removes stripes without restoring glass")
	print("Window checks ", "failed" if failures else "passed")
	quit(int(failures > 0))

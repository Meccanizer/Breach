extends SceneTree
## godot --path game --script ../tests/barrier_checks.gd
## With --headless only the collision and round transitions can be checked.

var failed := false


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(message)


func run() -> void:
	var view := SubViewport.new()
	view.size = Vector2i(128, 128)
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var house := Node3D.new()
	view.add_child(house)
	var floor_plan := PackedVector2Array([Vector2(-10, -10), Vector2(10, -10), Vector2(10, 10), Vector2(-10, 10)])
	house.set_meta("room_corners", {"room": [floor_plan, 0.0]})
	var player := CharacterBody3D.new()
	view.add_child(player)
	var barrier = load("res://scripts/barriers.gd").new()
	view.add_child(barrier)
	barrier.set_process(false)
	barrier.enclose(house)
	check(not barrier.visible, "Hidden until preparation")
	barrier.set_up(true, player)
	check(player.collision_mask & barrier.LAYER != 0 and barrier._body.collision_layer == barrier.LAYER, "Blocks at once")
	barrier._process(0.2)
	check(barrier.visible and is_equal_approx(barrier._shown, 0.5), "Fades in")
	barrier._process(0.2)
	if DisplayServer.get_name() != "headless":
		var camera := Camera3D.new()
		view.add_child(camera)
		for side in [-1, 1]:
			camera.rotation.y = PI if side < 0 else 0.0
			for distance in [1.0, 4.1, 7.5]:
				camera.position = Vector3(0, 1.5, -10.0 - barrier.OUT + side * distance)
				await RenderingServer.frame_post_draw
				var alpha := view.get_texture().get_image().get_pixel(64, 64).a
				var fade := 1.0 - smoothstep(1.2, 7.0, distance)
				check(alpha >= 0.36 * fade - 0.01 and alpha <= 0.46 * fade + 0.01, "Unexpected opacity %f at %f m" % [alpha, distance])
	barrier.set_up(false, player)
	check(player.collision_mask & barrier.LAYER == 0 and barrier._body.collision_layer == 0, "Opens at once")
	barrier._process(0.2)
	check(barrier.visible and is_equal_approx(barrier._shown, 0.5), "Fades out")
	barrier._process(0.2)
	check(not barrier.visible, "Hidden after preparation")
	print("Barrier checks ", "failed" if failed else "passed")
	quit(int(failed))

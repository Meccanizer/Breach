extends SceneTree
## Draws the small pictures of guns and items for the screen from their models: art/icons/<item>.png. Again after a model changed:
## python tools/quiet.py 60 <godot> --path game --script res://builders/icons.gd [-- rifle ammo_rifle]     only these

const SIZE := Vector2i(256, 128)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var gear: GDScript = load("res://scripts/gear.gd")
	var loot: GDScript = load("res://scripts/loot.gd")
	var out := ProjectSettings.globalize_path("res://art/icons")
	DirAccess.make_dir_recursive_absolute(out)
	var view := SubViewport.new()
	view.size = SIZE
	view.own_world_3d = true
	view.transparent_bg = true
	view.msaa_3d = Viewport.MSAA_8X
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.transform = Transform3D(Basis(Vector3.RIGHT, -PI / 2), Vector3(0, 2, 0))
	view.add_child(camera)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, 25, 0)
	sun.light_energy = 0.62
	view.add_child(sun)
	var air := WorldEnvironment.new()
	air.environment = Environment.new()
	air.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	air.environment.ambient_light_color = Color.WHITE
	air.environment.ambient_light_energy = 0.30
	view.add_child(air)
	var white := StandardMaterial3D.new()
	white.roughness = 1.0
	white.cull_mode = BaseMaterial3D.CULL_DISABLED
	var body := MeshInstance3D.new()
	body.material_override = white
	view.add_child(body)
	var wanted := OS.get_cmdline_user_args()
	for item: String in gear.ITEMS:
		if wanted and not item in wanted:
			continue
		var model: Dictionary = loot._model(item)
		body.mesh = model.mesh
		var size: Vector3 = model.size
		body.rotation.y = PI / 2 if size.z > size.x else 0.0
		var across := maxf(size.x, size.z)
		var high := minf(size.x, size.z)
		camera.size = maxf(high, across * SIZE.y / SIZE.x) * 1.08
		for i in 3:
			await process_frame
		await RenderingServer.frame_post_draw
		view.get_texture().get_image().save_png(out.path_join(item + ".png"))
	print("PASS icons")
	quit()

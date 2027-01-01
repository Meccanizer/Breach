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
	sun.rotation_degrees = Vector3(-60, 28, -15)
	sun.light_energy = 0.85
	view.add_child(sun)
	var air := WorldEnvironment.new()
	air.environment = Environment.new()
	air.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	air.environment.ambient_light_color = Color.WHITE
	air.environment.ambient_light_energy = 0.56
	view.add_child(air)
	var finish := StandardMaterial3D.new()
	finish.roughness = 0.85
	finish.cull_mode = BaseMaterial3D.CULL_DISABLED
	finish.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	finish.albedo_color = Color(1.48, 1.52, 1.55)
	var body := MeshInstance3D.new()
	body.set_instance_shader_parameter("around", Vector3(0.56, 0.57, 0.59))
	body.set_instance_shader_parameter("around_way", Vector3(-0.35, 0.75, 0.55).normalized())
	view.add_child(body)
	var wanted := OS.get_cmdline_user_args()
	for item: String in gear.ITEMS:
		if wanted and not item in wanted:
			continue
		var model: Dictionary = loot._model(item)
		body.mesh = model.mesh
		var look: ShaderMaterial = model.look
		finish.albedo_texture = look.get_shader_parameter("picture")
		var gun_material := Gear.is_gun(item) or Gear.gun_of(item) != ""
		body.material_override = look if gun_material else finish
		finish.normal_texture = null if gun_material else look.get_shader_parameter("bumps")
		finish.normal_enabled = finish.normal_texture != null
		finish.normal_scale = 0.5
		var size: Vector3 = model.size
		body.rotation.y = PI / 2 if size.z > size.x else 0.0
		var across := maxf(size.x, size.z)
		var high := minf(size.x, size.z)
		camera.size = maxf(high, across * SIZE.y / SIZE.x) * 1.08
		for i in 3:
			await process_frame
		await RenderingServer.frame_post_draw
		var image := view.get_texture().get_image()
		var crop := image.get_used_rect()
		if not crop.has_area():
			push_error("Empty icon: " + item)
			quit(1)
			return
		var icon := image.get_region(crop.grow(2).intersection(Rect2i(Vector2i.ZERO, SIZE)))
		if gun_material:
			_grade(icon)
		var result := icon.save_png(out.path_join(item + ".png"))
		if result != OK:
			push_error("Could not save icon: " + item)
			quit(1)
			return
	print("PASS icons")
	quit()


## Lift the dark material detail enough to read against the inventory's graphite background.
func _grade(icon: Image) -> void:
	for y in icon.get_height():
		for x in icon.get_width():
			var pixel := icon.get_pixel(x, y)
			if pixel.a == 0.0:
				continue
			var warmth := clampf((pixel.r - pixel.b) * 2.6, 0.0, 0.24)
			pixel.r = minf(1.0, lerpf(0.16, 1.0, pow(pixel.r, 0.56)) + warmth)
			pixel.g = minf(1.0, lerpf(0.18, 1.0, pow(pixel.g, 0.56)) + warmth * 0.28)
			pixel.b = maxf(0.0, lerpf(0.20, 1.0, pow(pixel.b, 0.56)) - warmth * 0.54)
			icon.set_pixel(x, y, pixel)

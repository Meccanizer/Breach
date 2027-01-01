extends SceneTree
## Second step of tools/gun_kinds.py, see there.


func _initialize() -> void:
	var from := OS.get_cmdline_user_args()[0]
	for file in DirAccess.get_files_at(from):
		if not file.ends_with("_kinds.png"):
			continue
		var gun := file.trim_suffix("_kinds.png")
		var image := Image.load_from_file(from.path_join(file))
		image.convert(Image.FORMAT_RGBA8)
		image.generate_mipmaps()
		var to := "res://art/%s/%s_kinds.res" % [gun, gun]
		print(to, " ", error_string(ResourceSaver.save(ImageTexture.create_from_image(image), to, ResourceSaver.FLAG_COMPRESS)))
	quit()

extends SceneTree
## Did an import change how the lightmap lies on the props? Write down the old state, change models, import, compare.
##   godot --headless --path game --script ../tests/uv2_checks.gd -- save|compare <file>

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var now := {}
	for dir in ["furniture", "house", "small"]:
		for file in DirAccess.get_files_at("res://art/" + dir):
			if not file.ends_with(".obj.import"):
				continue
			var mesh: ArrayMesh = load("res://art/%s/%s" % [dir, file.trim_suffix(".import")])
			var sets := []
			for i in mesh.get_surface_count():
				var arrays := mesh.surface_get_arrays(i)
				sets.append([arrays[Mesh.ARRAY_TEX_UV2], arrays[Mesh.ARRAY_INDEX], arrays[Mesh.ARRAY_TEX_UV]])
			now[dir + "/" + file] = [mesh.lightmap_size_hint, sets]
	if args[0] == "save":
		FileAccess.open(args[1], FileAccess.WRITE).store_var(now)
		quit()
		return
	var old: Dictionary = FileAccess.open(args[1], FileAccess.READ).get_var()
	var bad := 0
	for name in old:
		var gone := 0
		for i in old[name][1].size():
			var before := triangles(old[name][1][i])
			var after := triangles(now[name][1][i])
			for triangle in before:
				gone += maxi(0, before[triangle] - after.get(triangle, 0))
		if gone or old[name][0] != now[name][0]:
			bad += 1
			print("changed: %s, %s -> %s, %d triangles lie elsewhere" % [name, old[name][0], now[name][0], gone])
	print("%d of %d models have other lightmap coordinates" % [bad, old.size()])
	quit(mini(bad, 1))


## How often there is each triangle: where its corners lie in the picture and on the lightmap. In any order, as the import sorts them.
func triangles(arrays: Array) -> Dictionary:
	var found := {}
	if arrays[0] == null:
		return found
	for k in range(0, arrays[1].size(), 3):
		var corners := []
		for c in 3:
			var at: int = arrays[1][k + c]
			corners.append(Vector4i(roundi(arrays[2][at].x * 2000), roundi(arrays[2][at].y * 2000), roundi(arrays[0][at].x * 2000), roundi(arrays[0][at].y * 2000)))
		corners.sort()
		found[corners] = found.get(corners, 0) + 1
	return found

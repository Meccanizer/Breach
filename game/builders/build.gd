extends SceneTree
## Builds a scene from code and saves it, so scenes are repeatable.
## godot --headless --path game --script res://builders/build.gd -- lightmap_check


func _initialize() -> void:
	for scene_name in OS.get_cmdline_user_args():
		var root: Node = load("res://builders/%s.gd" % scene_name).new().build()
		_own(root, root)
		var packed := PackedScene.new()
		packed.pack(root)
		var path := "res://scenes/%s.tscn" % scene_name
		print("BUILT ", path, " " if ResourceSaver.save(packed, path) == OK else " FAILED")
		root.free()
	quit()


func _own(node: Node, root: Node) -> void:
	for child in node.get_children():
		child.owner = root
		if child.scene_file_path == "":
			_own(child, root)

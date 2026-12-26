@tool
extends EditorPlugin
## Godot only bakes lightmaps from a button in the editor. This presses that button for us.
## godot -e --path game -- --bake=res://scenes/x.tscn --out=res://scenes/x.lmbake
## Does nothing in a normal editor session.

const TIMEOUT := 900.0


func _enter_tree() -> void:
	var scene := _arg("--bake=")
	if scene != "":
		_bake.call_deferred(scene, _arg("--out="))


func _arg(prefix: String) -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(prefix):
			return arg.trim_prefix(prefix)
	return ""


func _bake(scene: String, out: String) -> void:
	while EditorInterface.get_resource_filesystem().is_scanning():
		await get_tree().process_frame
	await _seconds(1.0)
	EditorInterface.open_scene_from_path(scene)
	await _seconds(2.0)
	var root := EditorInterface.get_edited_scene_root()
	var lightmap: LightmapGI = root.find_children("*", "LightmapGI", true, false)[0]
	lightmap.light_data = null
	EditorInterface.get_selection().clear()
	EditorInterface.get_selection().add_node(lightmap)
	EditorInterface.edit_node(lightmap)
	await _seconds(0.5)
	var button := _find_button(EditorInterface.get_base_control())
	if button == null:
		_finish("FAIL no bake button", 1)
		return
	if FileAccess.file_exists(out):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(out))
	var start := Time.get_ticks_msec()
	button.pressed.emit()
	await _seconds(0.2)
	for dialog: Node in EditorInterface.get_base_control().find_children("*", "EditorFileDialog", true, false):
		if dialog.visible and "*.lmbake" in "".join(dialog.filters):
			dialog.hide()
			dialog.file_selected.emit(out)
	while lightmap.light_data == null and Time.get_ticks_msec() - start < TIMEOUT * 1000:
		await get_tree().process_frame
	if lightmap.light_data == null:
		_finish("FAIL baking made no light data", 1)
		return
	EditorInterface.save_scene()
	await _seconds(1.0)
	while EditorInterface.get_resource_filesystem().is_scanning():
		await get_tree().process_frame
	_finish("PASS baked %d panels and props in %.1f s to %s" % [lightmap.light_data.get_user_count(), (Time.get_ticks_msec() - start) / 1000.0, lightmap.light_data.resource_path], 0)


func _find_button(node: Node) -> Button:
	for button: Button in node.find_children("*", "Button", true, false):
		if button.text == "Bake Lightmaps":
			return button
	return null


func _seconds(time: float) -> void:
	await get_tree().create_timer(time).timeout


func _finish(message: String, code: int) -> void:
	print("BAKE ", message)
	get_tree().quit(code)

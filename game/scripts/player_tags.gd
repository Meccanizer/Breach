extends Control
## Draw in HUD coordinates, after the player and spectator cameras have moved.
const MarkedOutline := preload("res://scripts/marked_outline.gd")
var game: Match
var outline := MarkedOutline.new()
var labels := {}
var dot: Control


func _ready() -> void:
	name = "PlayerTags"
	mouse_filter = MOUSE_FILTER_IGNORE
	process_priority = 60
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	dot = get_node_or_null("../Dot")
	outline.prepare(game.bodies.values())


func _process(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	var crosshair := dot.position + dot.size * 0.5 if dot and dot.visible else size * 0.5
	for id: int in labels.keys():
		if not game.bodies.has(id):
			labels[id].queue_free()
			labels.erase(id)
	outline.prune()
	for id: int in game.bodies:
		if id == game.session.me():
			continue
		var friend: bool = game.teams[id] == game.my_team()
		var revealed: bool = game.phase == MatchRules.FIGHT and game.my_team() == game.session.ATTACKERS and game.outside.marked.has(id)
		var body: Node3D = game.bodies[id]
		var tag: Label = labels.get(id)
		outline.set_on(body, revealed and game.is_on() and not game.is_dead(id))
		if not camera or not game.is_on() or game.is_dead(id) or not body.is_visible_in_tree() or not (friend or revealed):
			if tag:
				tag.hide()
			continue
		var at := body.global_position + Vector3.UP * 1.95
		if body is Avatar:
			var rig: Skeleton3D = body.body.skeleton
			at = rig.global_transform * rig.get_bone_global_pose(body.body._bones.Head).origin + Vector3.UP * 0.34
		if camera.is_position_behind(at) or not camera.is_position_in_frustum(at):
			if tag:
				tag.hide()
			continue
		var point := camera.unproject_position(at)
		if not tag:
			tag = UseHint.words(game.name_of(id) if friend else "◆  OUTSIDE  ·  " + game.name_of(id), 1.0, 23)
			tag.mouse_filter = MOUSE_FILTER_IGNORE
			tag.add_theme_color_override("font_color", Color("aadeff") if friend else Color("ff8359"))
			tag.add_theme_color_override("font_outline_color", Color("171612"))
			tag.add_theme_constant_override("outline_size", 7)
			add_child(tag)
			tag.reset_size()
			labels[id] = tag
		tag.position = (point - tag.size * Vector2(0.5, 1.0)).clamp(Vector2.ZERO, size - tag.size)
		tag.show()
		var distance := crosshair.distance_to(tag.get_rect().get_center())
		var alpha := lerpf(0.26, 1.0, smoothstep(36.0, 180.0, distance)) if friend else 1.0
		tag.modulate.a = lerpf(tag.modulate.a, alpha, 1.0 - exp(-16.0 * delta))

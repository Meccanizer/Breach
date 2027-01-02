extends Control
## Draw in HUD coordinates, after the player and spectator cameras have moved.
const MarkedOutline := preload("res://scripts/marked_outline.gd")
const ProfileIcon := preload("res://scripts/profile_icon.gd")
var game: Match
var outline := MarkedOutline.new()
var labels := {}
var places := {} ## by key: the label of a place, see Packages.markers()
var dot: Control
var pings := {}
var radio := AudioStreamPlayer.new()


func _ready() -> void:
	name = "PlayerTags"
	mouse_filter = MOUSE_FILTER_IGNORE
	process_priority = 60
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	dot = get_node_or_null("../Dot")
	add_child(radio)
	game.pinged.connect(_ping)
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
		var carrier: bool = game.my_team() == game.session.DEFENDERS and game.packages.is_marked(id)
		var revealed: bool = game.phase == MatchRules.FIGHT and (carrier or game.my_team() == game.session.ATTACKERS and game.outside.marked.has(id))
		var body: Node3D = game.bodies[id]
		var tag: HBoxContainer = labels.get(id)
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
			tag = HBoxContainer.new()
			tag.mouse_filter = MOUSE_FILTER_IGNORE
			tag.add_theme_constant_override("separation", 6)
			var color := Color("aadeff") if friend else Color("ff8359")
			var icon := ProfileIcon.new()
			icon.session = game.session
			icon.peer_id = id
			icon.player_name = game.name_of(id)
			icon.accent = color
			icon.custom_minimum_size = Vector2(24, 24)
			tag.add_child(icon)
			var words := UseHint.words(game.name_of(id) if friend else ("◆  PACKAGE  ·  " if carrier else "◆  OUTSIDE  ·  ") + game.name_of(id), 1.0, 19 if friend else 21)
			words.name = "PlayerName"
			words.theme = HudLook.theme()
			words.mouse_filter = MOUSE_FILTER_IGNORE
			words.add_theme_color_override("font_color", color)
			words.add_theme_color_override("font_outline_color", HudLook.DARK)
			words.add_theme_constant_override("outline_size", 4)
			tag.add_child(words)
			add_child(tag)
			tag.reset_size()
			labels[id] = tag
		var player_name: Label = tag.get_node("PlayerName")
		player_name.text = game.name_of(id) if friend else ("◆  PACKAGE  ·  " if carrier else "◆  OUTSIDE  ·  ") + game.name_of(id)
		tag.reset_size()
		tag.position = (point - tag.size * Vector2(0.5, 1.0)).clamp(Vector2.ZERO, size - tag.size)
		tag.show()
		var distance := crosshair.distance_to(tag.get_rect().get_center())
		var alpha := lerpf(0.26, 1.0, smoothstep(36.0, 180.0, distance)) if friend else 1.0
		tag.modulate.a = lerpf(tag.modulate.a, alpha, 1.0 - exp(-16.0 * delta))
	_mark_places(camera)


func _ping(id: int, at: Vector3, title: String, line: String) -> void:
	var color := Color("64deff") if game.my_team() == game.session.DEFENDERS else Color("ffc35c")
	var key := "ping%d" % id
	var text := title if title else "PING"
	pings[key] = [key, at, text, color, Time.get_ticks_msec() + Match.TeamPing.LIFETIME]
	# Keep a single radio channel so simultaneous callouts never talk over one another.
	radio.stream = load(Match.TeamPing.SOUND % line)
	radio.play()


## Places in the world, with how far it is to them. Out of view they stick to the edge of the screen on their side.
func _mark_places(camera: Camera3D) -> void:
	var shown := {}
	var now := Time.get_ticks_msec()
	if not pings.is_empty():
		queue_redraw()
	var markers := []
	if camera and game.is_on():
		markers = game.packages.markers()
		for key: String in pings.keys():
			if now >= pings[key][4] or game.phase == MatchRules.OVER:
				pings.erase(key)
			else:
				markers.append(pings[key])
	for one: Array in markers:
		var label: Label = places.get(one[0])
		if not label:
			label = UseHint.words("", 1.0, 20)
			label.mouse_filter = MOUSE_FILTER_IGNORE
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			label.add_theme_color_override("font_color", one[3])
			label.add_theme_color_override("font_outline_color", Color("171612"))
			label.add_theme_constant_override("outline_size", 7)
			add_child(label)
			places[one[0]] = label
		var ping := pings.has(one[0])
		var prefix := "" if ping else "◆  "
		label.text = prefix + "%s  %d m" % [one[2], roundi(camera.global_position.distance_to(one[1]))]
		if ping:
			label.modulate.a = clampf((one[4] - now) / 700.0, 0.0, 1.0)
		label.reset_size()
		var behind := camera.is_position_behind(one[1])
		var point := Vector2.ZERO if behind else camera.unproject_position(one[1])
		if behind:
			var seen := camera.global_transform.affine_inverse() * (one[1] as Vector3)
			point = size / 2 + Vector2(signf(seen.x) * size.x, -seen.y)
		if ping:
			point.y -= 18
		label.position = (point - label.size * Vector2(0.5, 1.0)).clamp(Vector2(24, 132), size - label.size - Vector2(24, 100)) # under the clock
		label.show()
		shown[one[0]] = true
	for key: String in places:
		if not shown.has(key):
			places[key].hide()


func _draw() -> void:
	var camera := get_viewport().get_camera_3d()
	if not camera or not game.is_on():
		return
	for mark: Array in pings.values():
		if camera.is_position_behind(mark[1]):
			continue
		var point := camera.unproject_position(mark[1])
		var left: float = mark[4] - Time.get_ticks_msec()
		var radius := 7.0 + 10.0 * smoothstep(0.0, 350.0, left - Match.TeamPing.LIFETIME + 350)
		var alpha := clampf(left / 700.0, 0.0, 1.0)
		draw_arc(point, radius, 0, TAU, 40, Color(Color.BLACK, alpha * 0.8), 5, true)
		draw_arc(point, radius, 0, TAU, 40, Color(mark[3], alpha), 2.5, true)

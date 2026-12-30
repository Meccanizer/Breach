class_name Barriers
extends Node3D
## Keeps defenders inside and scouts outside during preparation: striped, see-through walls just outside the outer ones, so they fill
## every door, window and hole. Only the local player feels them. They are gone when the fight starts.

const LAYER := 1 << 8 ## of physics
const OUT := 0.3 ## meters from the middle of the outer walls
const OUTSIDE: Array[String] = ["", "yard", "balcony", "earth"] ## in the names of what an opening lies between
const FADE := 2.5 ## shares in a second
const SIGN := Vector2(0.56, 0.36)
const SIGN_HEIGHT := 1.45

var is_up := false
var _look := ShaderMaterial.new()
var _sign_look := StandardMaterial3D.new()
var _shown := 0.0
var _body: StaticBody3D


## house: the root of the map, which knows its rooms and openings. A map that doesn't gets no barriers.
func enclose(house: Node3D) -> void:
	visible = false
	_look.shader = load("res://shaders/barrier.gdshader")
	_sign_look.albedo_texture = load("res://art/textures/no_passage.png")
	_sign_look.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_sign_look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_sign_look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_sign_look.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	_sign_look.distance_fade_min_distance = 8.0
	_sign_look.distance_fade_max_distance = 4.0
	var storeys := storeys_of(house.get_meta("room_corners", {}))
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := PackedVector3Array()
	for i in storeys.size():
		var low: float = storeys[i].low
		var high: float = storeys[i + 1].low if i + 1 < storeys.size() else low + 3.5
		for outline: PackedVector2Array in storeys[i].outlines:
			var along := 0.0
			for k in outline.size():
				var a := outline[k]
				var b := outline[(k + 1) % outline.size()]
				var next := along + a.distance_to(b)
				var corners := [Vector3(a.x, low, -a.y), Vector3(a.x, high, -a.y), Vector3(b.x, high, -b.y), Vector3(b.x, low, -b.y)]
				var spots := [Vector2(along, 0), Vector2(along, high - low), Vector2(next, high - low), Vector2(next, 0)]
				for n: int in [0, 1, 2, 0, 2, 3]:
					tool.set_uv(spots[n])
					tool.add_vertex(corners[n])
					faces.append(corners[n])
				along = next
	if faces.is_empty():
		return
	var walls := MeshInstance3D.new()
	walls.name = "Stripes"
	walls.mesh = tool.commit()
	walls.material_override = _look
	walls.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	walls.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(walls)
	WarmUp.prepare(walls.mesh, _look)
	_body = StaticBody3D.new()
	_body.collision_layer = 0
	_body.collision_mask = 0
	var shape := CollisionShape3D.new()
	shape.shape = ConcavePolygonShape3D.new()
	shape.shape.backface_collision = true
	shape.shape.set_faces(faces)
	_body.add_child(shape)
	add_child(_body)
	_hang_signs(house.get_meta("openings", {}), storeys)
	var board := QuadMesh.new()
	board.size = SIGN
	WarmUp.prepare(board, _sign_look)
	hide()


## Every storey from the bottom up: low, and the outlines of all its rooms together, a little wider than the house. Seen from above, y to the north.
static func storeys_of(rooms: Dictionary) -> Array:
	var by_height := {}
	for id: String in rooms:
		if id in OUTSIDE:
			continue
		var low: float = rooms[id][1]
		if not by_height.has(low):
			by_height[low] = []
		by_height[low].append_array(Geometry2D.offset_polygon(rooms[id][0], OUT, Geometry2D.JOIN_MITER))
	var all := []
	var heights := by_height.keys()
	heights.sort()
	for low: float in heights:
		var parts: Array = by_height[low]
		var i := 0
		while i < parts.size(): # each is joined with all that touch it
			var k := i + 1
			while k < parts.size():
				var both := Geometry2D.merge_polygons(parts[i], parts[k]).filter(func(one: PackedVector2Array) -> bool: return not Geometry2D.is_polygon_clockwise(one))
				if both.size() == 1:
					parts[i] = both[0]
					parts.remove_at(k)
					k = i + 1
				else:
					k += 1
			i += 1
		all.append({"low": low, "outlines": parts})
	return all


## A sign in every way out that is a door.
func _hang_signs(openings: Dictionary, storeys: Array) -> void:
	for one: Dictionary in openings.values():
		if not ("door" in one.kind and is_way_out(one)):
			continue
		var way: Vector3 = one.way.normalized()
		var inside: bool = storeys.any(func(storey: Dictionary) -> bool:
			var spot: Vector3 = one.at + way * 0.6
			return absf(storey.low - one.at.y) < 0.8 and storey.outlines.any(func(outline: PackedVector2Array) -> bool: return Geometry2D.is_point_in_polygon(Vector2(spot.x, -spot.z), outline)))
		if inside:
			way = -way
		var board := MeshInstance3D.new()
		board.name = "Sign"
		board.mesh = QuadMesh.new()
		board.mesh.size = SIGN
		board.material_override = _sign_look
		board.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		board.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		board.transform = Transform3D(Basis.looking_at(way), one.at + way * (OUT - 0.02) + Vector3.UP * SIGN_HEIGHT) # it is read from inside
		add_child(board, true)


static func is_way_out(opening: Dictionary) -> bool:
	return opening.rooms.any(func(id: String) -> bool: return id in OUTSIDE)


func set_up(on: bool, player: CharacterBody3D) -> void:
	is_up = on and _body != null
	if _body:
		_body.collision_layer = LAYER if is_up else 0
	player.collision_mask = player.collision_mask | LAYER if is_up else player.collision_mask & ~LAYER


func _process(delta: float) -> void:
	_shown = move_toward(_shown, 1.0 if is_up else 0.0, delta * FADE)
	visible = _shown > 0.0
	if visible:
		_look.set_shader_parameter("shown", _shown)
		_sign_look.albedo_color.a = _shown * 0.9

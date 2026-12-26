class_name LootMark
extends Object
## What tells a pickup from the furniture, as in a comic: an ink line around it and a small stroke of color standing on it.
## Both hang on the thing itself, so what is shut in shows neither.

const FAR := 14.0 ## meters; none beyond
const COLORS := {"gun": Color(0.92, 0.46, 0.14), "ammo": Color(0.86, 0.77, 0.46), "armor": Color(0.27, 0.50, 0.80), "medkit": Color(0.80, 0.18, 0.15), "tool": Color(0.56, 0.34, 0.74)}

static var _ink: ShaderMaterial
static var _beam: ShaderMaterial
static var _card: ArrayMesh


static func color_of(item: String) -> Color:
	if Gear.is_gun(item):
		return COLORS.gun
	if Gear.gun_of(item):
		return COLORS.ammo
	if item in ["helmet", "vest_light", "vest_heavy"]:
		return COLORS.armor
	return COLORS.get(item, COLORS.tool)


static func put_on(node: MeshInstance3D, item: String, hull: ArrayMesh, thick: float) -> void:
	var line := _part("Ink", hull, ink())
	node.add_child(line)
	var beam := _part("Beam", card(), beam_look())
	beam.position.y = thick / 2
	beam.custom_aabb = AABB(Vector3.ONE * -0.6, Vector3.ONE * 1.2) # it stands upright whichever way the thing lies
	beam.set_instance_shader_parameter("tint", color_of(item))
	node.add_child(beam)


static func _part(name: String, mesh: Mesh, look: Material) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.name = name
	part.mesh = mesh
	part.material_override = look
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	part.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	part.visibility_range_end = FAR
	return part


static func ink() -> ShaderMaterial:
	if _ink == null:
		_ink = ShaderMaterial.new()
		_ink.shader = load("res://shaders/loot_ink.gdshader")
	return _ink


static func beam_look() -> ShaderMaterial:
	if _beam == null:
		_beam = ShaderMaterial.new()
		_beam.shader = load("res://shaders/loot_beam.gdshader")
	return _beam


static func card() -> ArrayMesh:
	if _card == null:
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		for corner: Vector2 in [Vector2(-0.5, 0), Vector2(-0.5, 1), Vector2(0.5, 1), Vector2(-0.5, 0), Vector2(0.5, 1), Vector2(0.5, 0)]:
			tool.set_normal(Vector3.BACK)
			tool.set_uv(corner)
			tool.add_vertex(Vector3(corner.x, corner.y, 0))
		_card = tool.commit()
	return _card


## The same shape in one piece, whose corners all point outward: pushed out along them it stays closed.
static func hull_of(mesh: Mesh) -> ArrayMesh:
	var points := PackedVector3Array()
	var ways := {}
	for surface in mesh.get_surface_count():
		var data := mesh.surface_get_arrays(surface)
		var at: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
		var order: PackedInt32Array = data[Mesh.ARRAY_INDEX] if data[Mesh.ARRAY_INDEX] else PackedInt32Array(range(at.size()))
		for i in range(0, order.size() - 2, 3):
			var a := at[order[i]]
			var b := at[order[i + 1]]
			var c := at[order[i + 2]]
			var way := (c - a).cross(b - a).normalized()
			for p: Vector3 in [a, b, c]:
				points.append(p)
				var key := Vector3i((p * 2000).round())
				if not ways.has(key):
					ways[key] = {}
				ways[key][Vector3i((way * 8).round())] = way # each side counts once, however many triangles it has
	var normals := PackedVector3Array()
	for p in points:
		var sum := Vector3.ZERO
		for way: Vector3 in ways[Vector3i((p * 2000).round())].values():
			sum += way
		normals.append(sum.normalized() if sum.length() > 0.01 else p.normalized())
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	var hull := ArrayMesh.new()
	hull.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return hull

@tool
class_name BakedLight
extends LightmapGI
## Hands the baked light to the pixel-lit materials, which show it in whole texture pixels.
## Godot itself can only draw it as smooth gradients.
## It also tells how bright it is anywhere in a room, for things that move and so can't be in the bake.

const CELL := 1.5 ## meters
const NEAR := 2.4 ## probes further away than this don't count
const ALL_SIDES := 0.886227 ## how much of a probe's first number reaches a surface, on average
const ONE_SIDE := 1.1547 ## and how much its lean adds on the bright side
const BRIGHTNESS := Vector3(0.3, 0.6, 0.1)

var _probes := {} ## by cell: [place, light, way] of each probe in it


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	if get_parent().has_method("start_lighting"):
		get_parent().start_lighting()
	else:
		use(light_data)


## Shows this light data. Can be called again to switch between two bakes.
func use(data: LightmapGIData) -> void:
	light_data = data
	_probes.clear()
	if data == null:
		return
	_read_probes(data.get("probe_data"))
	var pictures: TextureLayered = data.lightmap_textures[0]
	var users: Array = data.get("user_data") # path, place in the picture, slice, part, and so on
	for i in range(0, users.size(), 4):
		var mesh := get_node_or_null(users[i]) as GeometryInstance3D
		if mesh == null or not _is_pixel_lit(mesh):
			continue
		for material in _materials(mesh):
			material.set_shader_parameter("baked", pictures)
			material.set_shader_parameter("use_baked", true)
		var place: Rect2 = users[i + 1]
		mesh.set_instance_shader_parameter("baked_rect", Vector4(place.position.x, place.position.y, place.size.x, place.size.y))
		mesh.set_instance_shader_parameter("baked_slice", float(users[i + 2]))
		# switch off Godot's own smooth version on this object
		RenderingServer.instance_geometry_set_lightmap(mesh.get_instance(), RID(), Rect2(), 0)
	# Their light is in the bake, and in the probes for things that move.
	for light: Light3D in get_parent().find_children("*", "Light3D", true, false):
		if light.light_bake_mode == Light3D.BAKE_STATIC:
			light.hide()


func _read_probes(data: Dictionary) -> void:
	var points: PackedVector3Array = data.get("points", PackedVector3Array())
	var numbers: PackedColorArray = data.get("sh", PackedColorArray()) # nine per probe: the average, then its lean along y, z, x...
	for i in points.size():
		var all := numbers[i * 9]
		var strength := maxf(_bright(all), 0.0001)
		var way := Vector3(_bright(numbers[i * 9 + 3]), _bright(numbers[i * 9 + 1]), _bright(numbers[i * 9 + 2])) / strength * ONE_SIDE
		var cell := Vector3i((points[i] / CELL).floor())
		if not _probes.has(cell):
			_probes[cell] = []
		_probes[cell].append([points[i], all * ALL_SIDES, way.limit_length(1.0)])


func _bright(color: Color) -> float:
	return color.r * BRIGHTNESS.x + color.g * BRIGHTNESS.y + color.b * BRIGHTNESS.z


## The light at a place in any world, baked or not: [color, where most of it comes from, as a lean].
static func around(world: GameWorld, place: Vector3) -> Array:
	return world.light_around(place) if world.has_method("light_around") else [world.light_at(place), Vector3(0, 0.33, 0)]


## The light at a place in the open: [color, where most of it comes from]. Empty when no probe is in sight of it.
func at(place: Vector3, world: GameWorld) -> Array:
	var sum := Color(0, 0, 0, 0)
	var way := Vector3.ZERO
	var weight := 0.0
	var middle := Vector3i((place / CELL).floor())
	for x in range(-2, 3):
		for y in range(-1, 2):
			for z in range(-2, 3):
				for probe: Array in _probes.get(middle + Vector3i(x, y, z), []):
					var far := place.distance_to(probe[0])
					if far < NEAR and world.is_clear(place, probe[0]):
						var share := pow(1.0 - far / NEAR, 2.0) / (0.05 + far * far)
						sum += probe[1] * share
						way += probe[2] * share
						weight += share
	return [sum / weight, way / weight] if weight > 0 else []


func _materials(mesh: GeometryInstance3D) -> Array[ShaderMaterial]:
	var found: Array[ShaderMaterial] = []
	for material: Material in ([mesh.face, mesh.edge] if mesh is BreakablePanel else [mesh.material_override]):
		if material is ShaderMaterial:
			found.append(material)
	return found


func _is_pixel_lit(mesh: GeometryInstance3D) -> bool:
	return not _materials(mesh).is_empty()

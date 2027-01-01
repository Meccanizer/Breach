extends GameWorld
## A playable room. Everything in the group "solid" also stops bullets.

@export_file("*.lmbake") var all_baked := "res://scenes/hallway_static.lmbake" ## the light of version one: everything baked
@export_file("*.lmbake") var sun_live := "res://scenes/hallway_sun.lmbake" ## and of version two: the sun is only in it with its bounced light

## How bright the live sun is next to the same sun baked. The hallway's glass swallows most of its baked sun; 1 where glass is not in the bake.
@export var live_share := 1.0 / PI

## Lighting version two: the sun is a live light with shadows, so it pours through new holes by itself.
var frames := {} ## by the first attached door

var shade: SunShade ## only with a live sun

var live_sun := false:
	set(value):
		if value != live_sun:
			$Sun.light_energy *= live_share if value else 1.0 / live_share
		live_sun = value
		var bake := sun_live if value else all_baked
		if ResourceLoader.exists(bake): # a new map has none yet
			$LightmapGI.use(load(bake))
		$Sun.light_bake_mode = Light3D.BAKE_DYNAMIC if value else Light3D.BAKE_STATIC
		$Sun.visible = value
		$MovingLights.sun_is_live = value
		if value:
			_sharpen($Sun)
			_shade()


## A sun with a width gets a grainy rim around each shadow, and one map for the whole yard is so coarse that walls and things
## shade themselves in crawling stripes. So: no width, and a map of its own for what is near. The bake keeps the soft sun.
static func _sharpen(sun: DirectionalLight3D) -> void:
	sun.light_angular_distance = 0.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.shadow_bias = 0.1
	sun.shadow_normal_bias = 4.0


## What is in the shade anyway stays out of the sun's shadow maps.
func _shade() -> void:
	if shade:
		return
	shade = SunShade.new()
	shade.name = "SunShade"
	shade.world = self
	shade.sun = $Sun
	add_child.call_deferred(shade)


## Bind one bake per room, before props sample probes or WarmUp draws the map.
func start_lighting() -> void:
	if ResourceLoader.exists(sun_live):
		live_sun = true
	else:
		$LightmapGI.use($LightmapGI.light_data)


## The light around a place in the open: [color, where most of it comes from, as a lean].
func light_around(at: Vector3) -> Array:
	var map := get_node_or_null("LightmapGI") as BakedLight
	var found: Array = map.at(at, self) if map else []
	return found if found else [light_at(at), Vector3(0, 0.33, 0)]


func _ready() -> void:
	for shape: CollisionShape3D in find_children("*", "CollisionShape3D", true, false):
		if shape.get_parent().is_in_group("solid") and shape.shape is BoxShape3D:
			var size: Vector3 = shape.shape.size
			if shape.get_parent() is RigidBody3D: # a thing, which may be moved and turned
				var stuff: String = Furniture.facts(shape.get_parent().get_meta("kind")).get("stuff", "wood")
				stuff = Furniture.parts(shape.get_parent().get_meta("kind")).get(shape.get_meta("part"), {}).get("stuff", stuff)
				shape.set_meta("box", add_solid(shape.global_transform, Furniture.shape_size(shape), Props.KEEPS[stuff]))
			else:
				shape.set_meta("box", add_box(shape.global_transform * AABB(-size / 2, size)))

	_register_door_frames.call_deferred()
	pieces_broken.connect(_light_breach)


## The trim keeps its authored mesh and baked-light path. Register the jambs
## and header as one breakable frame with the door leaves they support.
func _register_door_frames() -> void:
	door_frame_broke.connect(_drop_door_frame)
	for trim: MeshInstance3D in find_children("*Frame", "MeshInstance3D", true, false):
		var door_name := String(trim.name).trim_suffix("Frame") + "Door"
		var leaves: Array[BreakablePanel] = []
		for node: Node in trim.get_parent().get_children():
			var suffix: String = String(node.name).trim_prefix(door_name)
			if node is BreakablePanel and node.hinge > 0 and String(node.name).begins_with(door_name) and (suffix.is_empty() or suffix.is_valid_int()):
				leaves.append(node)
		if leaves.is_empty():
			continue
		var body := StaticBody3D.new()
		trim.add_child(body)
		var box := trim.get_aabb()
		var left := box.position.x
		var right := box.end.x
		var top := box.end.y
		var ids := PackedInt32Array()
		for z: float in [box.position.z, box.end.z - 0.02]:
			ids.append(_frame_box(body, Vector3(left, 0, z), Vector3(left + 0.06, top, z + 0.02)))
			ids.append(_frame_box(body, Vector3(right - 0.06, 0, z), Vector3(right, top, z + 0.02)))
			ids.append(_frame_box(body, Vector3(left + 0.06, top - 0.06, z), Vector3(right - 0.06, top, z + 0.02)))
		# Inner lining exists only on deeper frames. Its vertices are inset
		# 15 mm into the opening and give the exact depth of the three boards.
		var lining := Vector2(INF, -INF)
		for vertex: Vector3 in trim.mesh.get_faces():
			if is_equal_approx(vertex.x, left + 0.075):
				lining.x = minf(lining.x, vertex.z)
				lining.y = maxf(lining.y, vertex.z)
		if lining.y - lining.x > 0.02:
			ids.append(_frame_box(body, Vector3(left + 0.06, 0, lining.x), Vector3(left + 0.075, top - 0.06, lining.y)))
			ids.append(_frame_box(body, Vector3(right - 0.075, 0, lining.x), Vector3(right - 0.06, top - 0.06, lining.y)))
			ids.append(_frame_box(body, Vector3(left + 0.075, top - 0.075, lining.x), Vector3(right - 0.075, top - 0.06, lining.y)))
		frames[leaves[0]] = [trim]
		frame_doors(leaves, ids)
	# Hallway models the frame as three pre-existing solid boxes.
	var door := get_node_or_null("Door") as BreakablePanel
	if door and has_node("Props/DoorFrame"):
		var pieces: Array[Node3D] = [$Props/DoorFrame, $Props/DoorFrame2, $Props/DoorTop]
		var ids := PackedInt32Array()
		for part: StaticBody3D in pieces:
			var shape: CollisionShape3D = part.get_node("Shape")
			remove_box(shape.get_meta("box"))
			var id := add_solid(shape.global_transform, shape.shape.size, Props.KEEPS["wood"])
			shape.set_meta("box", id)
			ids.append(id)
		frames[door] = pieces
		frame_doors([door], ids)


func _frame_box(body: StaticBody3D, low: Vector3, high: Vector3) -> int:
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = high - low
	shape.position = (low + high) / 2
	body.add_child(shape)
	return add_solid(shape.global_transform, shape.shape.size, Props.KEEPS["wood"])


func _drop_door_frame(door: BreakablePanel, _way: Vector3) -> void:
	for trim: Node3D in frames.get(door, []):
		if shade and trim is MeshInstance3D:
			shade.opened(_spots(trim.global_transform * trim.get_aabb()))
		trim.hide()
		trim.queue_free()
	frames.erase(door)


## Points all over a box, close enough together for SunShade.
func _spots(box: AABB) -> PackedVector3Array:
	var spots := PackedVector3Array()
	var steps := Vector3i((box.size / SunShade.BEAM).ceil())
	for x in steps.x + 1:
		for y in steps.y + 1:
			for z in steps.z + 1:
				spots.append(box.position + box.size * Vector3(x, y, z) / Vector3(steps.max(Vector3i.ONE)))
	return spots


func _light_breach(panel: BreakablePanel, places: PackedVector3Array, _blast: bool) -> void:
	if places.is_empty() or panel.mesh.get_surface_count() == 0:
		return
	# A few locations along the new opening are enough for an edge-light floor.
	var light := Vector3.ZERO
	var count := 0
	for i in range(0, places.size(), maxi(1, ceili(places.size() / 4.0))):
		var sample: Color = light_around(places[i])[0]
		light += Vector3(sample.r, sample.g, sample.b)
		count += 1
	panel.set_instance_shader_parameter("around", light / count)

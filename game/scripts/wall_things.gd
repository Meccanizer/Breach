class_name WallThings
extends Node3D
## Radiators, boards, fuse boxes: they come down when too much of the wall behind them is gone.
## Works for every node in the group "hung" that has a child "Mesh" and its back at z = 0, like Furniture makes them.
## Bodies come loose when their anchors fail. Flat coverings lose the parts spanning broken cells.

signal landed(thing: Node3D, at: Vector3)

const GROUP := &"hung"
const HOLD := 0.5 ## it falls when less than this share of the wall behind it is left
const COVERING_CELL := 0.05 ## meters between samples on rugs and wall coverings
const COVERING := &"surface_covering"
const COVERING_SHADER := preload("res://shaders/pixel_lit_covering.gdshader")
const SPOTS := Vector2i(5, 4) ## places on its back that the wall holds
const GRAVITY := 9.8
const TIP := 1.1 ## radians per second
const LOW := 0.25 ## lying things up to this high don't stop feet
const SEEN_BY_BULLETS_ONLY := 1 << 5


class Covering:
	var mesh: MeshInstance3D
	var mask: Image
	var texture: ImageTexture
	var supported := 0


class Fall:
	var thing: Node3D
	var body: AABB ## its size, seen from itself
	var from: Transform3D
	var drop := 0.0
	var speed := 0.0
	var most_drop := 0.0
	var lean := 0.0
	var spin := 0.0
	var most_lean := PI / 2
	var landed := false


@export var world: GameWorld
@export var particles: Particles
@export var props: Props

var _spots := {} ## by panel: [{thing, at}]
var _lost := {} ## and those whose piece of it is gone
var _held := {} ## by thing: how many places hold it
var _full := {} ## by thing: how many held it at first
var _falls: Array[Fall] = []
var _hallway_mounts := {} ## the original map's wall fixtures are static boxes
var _hallway_rids: Array[RID] = []


func _ready() -> void:
	world.pieces_broken.connect(_on_pieces_broken)
	world.panel_opened.connect(_on_panel_opened)
	await get_tree().physics_frame # walls can be felt from now on
	await get_tree().physics_frame
	if world.scene_file_path.get_file() in ["hallway.tscn", "hallway_sun.tscn"]:
		for fixture: Node in world.get_node("Props").get_children():
			if fixture is StaticBody3D and String(fixture.name).rstrip("0123456789") in ["Radiator", "Board", "Note", "FuseBox", "Bracket"]:
				_hallway_mounts[fixture] = Vector3.LEFT if fixture.position.x > 0 else Vector3.RIGHT
				_hallway_rids.append(fixture.get_rid())
	for thing: Node3D in world.find_children("*", "Node3D", true, false):
		if _is_covering(thing):
			_find_covering(thing)
		elif thing.is_in_group(GROUP) or _on_ceiling(thing) or _hallway_mounts.has(thing):
			_find_mount(thing)


func falling() -> int:
	return _falls.size()


func _is_covering(thing: Node3D) -> bool:
	if thing.is_in_group(COVERING):
		return true
	# Saved maps predate the group. Furniture names only gain a numeric suffix.
	if thing is CollisionObject3D or not thing.has_node("Mesh"):
		return false
	for kind: String in ["wall_carpet", "rug", "doormat"]:
		var suffix := String(thing.name).trim_prefix(kind)
		if String(thing.name).begins_with(kind) and (suffix.is_empty() or suffix.is_valid_int()):
			return true
	return false


func _find_covering(thing: Node3D) -> void:
	var mesh := thing.get_node_or_null("Mesh") as MeshInstance3D
	if mesh == null or not mesh.material_override is ShaderMaterial:
		return
	var bounds := mesh.get_aabb()
	var wall := thing.is_in_group(GROUP)
	var low := Vector2(bounds.position.x, bounds.position.y if wall else bounds.position.z)
	var size := Vector2(bounds.size.x, bounds.size.y if wall else bounds.size.z)
	var samples := Vector2i((size / COVERING_CELL).ceil()).max(Vector2i.ONE)
	var covering := Covering.new()
	covering.mesh = mesh
	covering.mask = Image.create_empty(samples.x, samples.y, false, Image.FORMAT_RF)
	var breakable := false
	for y in samples.y:
		for x in samples.x:
			var uv := low + (Vector2(x, y) + Vector2(0.5, 0.5)) * size / Vector2(samples)
			var local := Vector3(uv.x, uv.y, bounds.get_center().z) if wall else Vector3(uv.x, bounds.get_center().y, uv.y)
			var axis := Vector3.BACK if wall else Vector3.UP
			var hit := _ray(thing, mesh.to_global(local + axis * 0.025), mesh.to_global(local - axis * 0.16))
			if hit.is_empty():
				continue
			covering.mask.set_pixel(x, y, Color.WHITE)
			covering.supported += 1
			if hit.collider is BreakablePanel:
				breakable = true
				_add_spot(hit.collider, {"covering": covering, "pixel": Vector2i(x, y), "at": hit.collider.to_local(hit.position)})
	if not breakable:
		return
	covering.texture = ImageTexture.create_from_image(covering.mask)
	var original := mesh.material_override as ShaderMaterial
	var material := ShaderMaterial.new()
	material.shader = COVERING_SHADER
	for uniform: Dictionary in original.shader.get_shader_uniform_list():
		var value: Variant = original.get_shader_parameter(uniform.name)
		if value != null:
			material.set_shader_parameter(uniform.name, value)
	material.set_shader_parameter("support_map", covering.texture)
	material.set_shader_parameter("support_rect", Vector4(low.x, low.y, size.x, size.y))
	material.set_shader_parameter("support_plane", 1 if wall else 2)
	mesh.material_override = material


func _add_spot(panel: BreakablePanel, spot: Dictionary) -> void:
	if not _spots.has(panel):
		_spots[panel] = []
	_spots[panel].append(spot)


func _on_ceiling(thing: Node3D) -> bool:
	return String(thing.get_meta("kind", "")) in Furniture.ON_CEILING


func _find_mount(thing: Node3D) -> void:
	var body := _body(thing)
	var ceiling := _on_ceiling(thing)
	var held := 0
	for i in SPOTS.x * SPOTS.y:
		@warning_ignore("integer_division")
		var share := (Vector2(i % SPOTS.x, i / SPOTS.x) + Vector2.ONE * 0.5) / Vector2(SPOTS)
		var spot := Vector3(body.position.x + body.size.x * share.x, body.position.y + body.size.y * share.y, 0)
		var outside := Vector3.BACK
		if ceiling:
			spot = Vector3((share.x - 0.5) * 0.1, 0, (share.y - 0.5) * 0.1)
			outside = Vector3.DOWN
		var skip: Array[RID] = []
		if _hallway_mounts.has(thing):
			spot = Vector3(body.get_center().x, spot.y, body.position.z + body.size.z * share.x)
			outside = _hallway_mounts[thing]
			skip = _hallway_rids
		var hit := _ray(thing, thing.to_global(spot + outside * 0.025), thing.to_global(spot - outside * 0.3), skip)
		if hit.is_empty():
			continue
		held += 1
		if hit.collider is BreakablePanel:
			_add_spot(hit.collider, {"thing": thing, "at": hit.collider.to_local(hit.position)})
	_held[thing] = held
	_full[thing] = held


func _on_pieces_broken(panel: BreakablePanel, places: PackedVector3Array, _blast: bool) -> void:
	if not _spots.has(panel):
		return
	var gone := {}
	var size: float = Kit.PIECE[panel.panel_material]
	for place in places:
		var at := panel.to_local(place)
		gone[Vector2i(floori(at.x / size), floori(at.y / size))] = true
	var left := []
	var refresh := {}
	for spot: Dictionary in _spots[panel]:
		if not gone.has(Vector2i(floori(spot.at.x / size), floori(spot.at.y / size))):
			left.append(spot)
			continue
		if not _lost.has(panel):
			_lost[panel] = []
		_lost[panel].append(spot)
		if spot.has("covering"):
			var covering: Covering = spot.covering
			covering.mask.set_pixelv(spot.pixel, Color.BLACK)
			covering.supported -= 1
			refresh[covering] = true
			continue
		if not is_instance_valid(spot.thing) or not _held.has(spot.thing): # the blast itself may have broken it
			continue
		_held[spot.thing] -= 1
		if _held[spot.thing] < _full[spot.thing] * HOLD:
			_held.erase(spot.thing)
			_let_go(spot.thing)
	_spots[panel] = left
	_show_coverings(refresh)


## A repaired panel carries again what hangs on it. What has fallen stays down.
func _on_panel_opened(panel: BreakablePanel) -> void:
	if panel.hole_area() > 0 or not _lost.has(panel):
		return
	var refresh := {}
	for spot: Dictionary in _lost[panel]:
		if spot.has("covering"):
			var covering: Covering = spot.covering
			covering.mask.set_pixelv(spot.pixel, Color.WHITE)
			covering.supported += 1
			refresh[covering] = true
		elif is_instance_valid(spot.thing) and _held.has(spot.thing):
			_held[spot.thing] += 1
		else:
			continue
		_spots[panel].append(spot)
	_lost.erase(panel)
	_show_coverings(refresh)


func _show_coverings(changed: Dictionary) -> void:
	for covering: Covering in changed:
		if is_instance_valid(covering.mesh):
			covering.mesh.visible = covering.supported > 0
			if covering.supported > 0:
				covering.texture.update(covering.mask)


func _let_go(thing: Node3D) -> void:
	if _hallway_mounts.erase(thing):
		_hallway_rids.erase((thing as StaticBody3D).get_rid())
		for shape: Node in thing.get_children():
			if shape is CollisionShape3D and shape.has_meta("box"):
				world.remove_box(shape.get_meta("box"))
		thing.hide()
		thing.queue_free()
		return
	if thing is RigidBody3D:
		if props:
			if props.is_loose(thing) or not props.release(thing):
				return
		else:
			thing.freeze = false
		thing.linear_velocity = Vector3.DOWN * 0.25 if _on_ceiling(thing) else thing.global_basis.z * 0.25
		thing.angular_velocity = thing.global_basis.x * TIP # so it ends up on its face
		return
	var fall := Fall.new()
	fall.thing = thing
	fall.body = _body(thing)
	fall.from = thing.global_transform
	var front := thing.global_transform * Vector3(0, fall.body.position.y + 0.05, fall.body.end.z + 0.05)
	var ground := _ray(thing, front, front + Vector3.DOWN * 12)
	fall.most_drop = maxf(0, front.distance_to(ground.position) - 0.05) if ground else 12.0
	_falls.append(fall)


func _physics_process(delta: float) -> void:
	for fall in _falls:
		if fall.landed:
			_topple(fall, delta)
		else:
			_drop(fall, delta)
		_place(fall)
	_falls = _falls.filter(func(fall: Fall) -> bool: return not (fall.landed and fall.lean >= fall.most_lean))


func _drop(fall: Fall, delta: float) -> void:
	fall.speed += GRAVITY * delta
	fall.drop += fall.speed * delta
	if fall.drop < fall.most_drop:
		return
	fall.drop = fall.most_drop
	fall.landed = true
	fall.spin = 0.7
	fall.most_lean = _room_to_lean(fall)
	_hit_floor(fall, 0.0)


func _topple(fall: Fall, delta: float) -> void:
	fall.spin += 1.5 * GRAVITY / fall.body.size.y * sin(fall.lean) * delta
	fall.lean += fall.spin * delta
	if fall.lean < fall.most_lean:
		return
	fall.lean = fall.most_lean
	_hit_floor(fall, fall.body.size.y * sin(fall.lean) * 0.6)
	if _place(fall).size.y < LOW and fall.thing is CollisionObject3D:
		fall.thing.collision_layer = SEEN_BY_BULLETS_ONLY


## How far it can tip forward over its lower front edge.
func _room_to_lean(fall: Fall) -> float:
	var body := fall.body
	if body.size.y < body.size.z * 1.3: # stands firmly on its own
		return 0.0
	var most := PI / 2
	var place := _tipped(fall)
	for part in range(1, 6):
		var high := body.size.y * part / 5.0
		for side: float in [0.05, 0.5, 0.95]:
			var from := place * Vector3(body.position.x + body.size.x * side, body.position.y + high - 0.01, body.end.z + 0.005)
			var hit := _ray(fall.thing, from, from + place.basis.z * high)
			if hit:
				most = minf(most, asin(clampf(from.distance_to(hit.position) / high, 0, 1)))
	return most


func _hit_floor(fall: Fall, ahead: float) -> void:
	var at := _tipped(fall) * Vector3(fall.body.get_center().x, fall.body.position.y, fall.body.end.z) if ahead == 0 else \
			fall.from * Vector3(fall.body.get_center().x, fall.body.position.y, fall.body.end.z + ahead) + Vector3.DOWN * fall.drop
	if particles:
		particles.hit(at + Vector3.UP * 0.03, Vector3.UP, Kit.CONCRETE)
	landed.emit(fall.thing, at)


func _tipped(fall: Fall) -> Transform3D:
	var edge := Vector3(0, fall.body.position.y, fall.body.end.z)
	var tip := Transform3D(Basis(Vector3.RIGHT, fall.lean), edge) * Transform3D(Basis(), -edge)
	return Transform3D(Basis(), Vector3.DOWN * fall.drop) * fall.from * tip


## Moves it, and what bullets feel of it. Returns the space it takes up.
func _place(fall: Fall) -> AABB:
	fall.thing.global_transform = _tipped(fall)
	for shape: Node in fall.thing.get_children():
		if shape is CollisionShape3D and shape.has_meta("box"):
			var size: Vector3 = shape.shape.size
			world.move_box(shape.get_meta("box"), shape.global_transform * AABB(-size / 2, size))
	return fall.thing.global_transform * fall.body


func _body(thing: Node3D) -> AABB:
	var mesh: MeshInstance3D = thing.get_node("Mesh")
	return mesh.transform * mesh.get_aabb()


func _ray(thing: Node3D, from: Vector3, to: Vector3, except: Array[RID] = []) -> Dictionary:
	var ray := PhysicsRayQueryParameters3D.create(from, to)
	var skip := except.duplicate()
	if thing is CollisionObject3D:
		skip.append(thing.get_rid())
	for player: CollisionObject3D in get_tree().get_nodes_in_group(&"players"):
		skip.append(player.get_rid())
	ray.exclude = skip
	return get_world_3d().direct_space_state.intersect_ray(ray)

class_name Debris
extends Node3D
## Chips and chunks that fly off walls and things, bounce and stay on the floor for a while. The core moves them, so they
## meet walls, holes and furniture, and fall when what they lie on is gone. Large wall fragments are 3D bodies.

const BitView := preload("res://scripts/bit_view.gd")
const CHIP := 0.03 ## smaller pieces than this vanish quickly
const PICTURES := ["glass", "wood", "gypsum", "bricks", "concrete", "blind", "flesh"] ## by wall material; the last one is for Gore
const MAX_FRAGMENTS := 48
const DENSITY := {Kit.WOOD: 550.0, Kit.DRYWALL: 800.0, Kit.BRICK: 1750.0, Kit.CONCRETE: 2300.0}

@export var world: GameWorld

var _view: MultiMeshInstance3D
var _fragments: Array[RigidBody3D] = []


func _ready() -> void:
	top_level = true
	_view = BitView.new(world, true)
	add_child(_view)


func count() -> int:
	return world.bit_count(BitView.Form.CHUNK) if world else 0


## Where they all are.
func pieces() -> PackedVector3Array:
	return world.bit_places(BitView.Form.CHUNK) if world else PackedVector3Array()


## Many pieces from one spot, thrown away from the surface.
func burst(at: Vector3, normal: Vector3, kind: int, amount: int, speed: float, size: float) -> void:
	if world == null:
		return
	var light := world.light_at(at + normal * 0.1)
	for i in amount:
		var spread := Vector3(randf_range(-1, 1), randf_range(-0.5, 1), randf_range(-1, 1)) * 0.7
		_throw(at + normal * 0.02, (normal + spread) * speed * randf_range(0.35, 1.0), kind, size * randf_range(0.5, 1.4), light)


func throw(at: Vector3, speed: Vector3, kind: int, size: float) -> void:
	if world:
		_throw(at, speed, kind, size, world.light_at(at))


func _throw(at: Vector3, speed: Vector3, kind: int, size: float, light: Color) -> void:
	var life := randf_range(1.6, 2.8) if size < CHIP else randf_range(10.0, 15.0)
	var tone: Color = Particles.COLORS[kind].pick_random() * randf_range(0.85, 1.15)
	world.throw_bit(BitView.Form.CHUNK, kind, at, speed, size * 1.25, BitView.HIGH[kind], life, tone, light)


func throw_fragment(panel: BreakablePanel, pose: Transform3D, size: Vector3, panel_center: Vector2, upright: bool,
		speed: Vector3) -> void:
	_fragments = _fragments.filter(is_instance_valid)
	if _fragments.size() >= MAX_FRAGMENTS:
		_fragments.pop_front().queue_free()
	var kind := panel.panel_material
	var body := RigidBody3D.new()
	body.top_level = true
	body.collision_layer = 0
	body.collision_mask = 1
	body.continuous_cd = true
	body.mass = maxf(0.01, size.x * size.y * size.z * DENSITY[kind])
	var contact := PhysicsMaterial.new()
	contact.friction = 0.8
	contact.bounce = 0.12 if kind == Kit.WOOD else 0.03
	body.physics_material_override = contact
	var view := MeshInstance3D.new()
	var core_paint: Material = panel.edge if panel.edge else load("res://art/materials/%s.tres" % PICTURES[kind])
	view.mesh = _fragment_mesh(size, panel_center, panel.texture_offset, upright, kind,
		panel.face if panel.face else core_paint, core_paint)
	view.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	view.layers |= MovingLights.LAYER
	var light := world.light_at(pose.origin)
	view.set_instance_shader_parameter("around", Vector3(light.r, light.g, light.b))
	var shape := CollisionShape3D.new()
	shape.shape = view.mesh.create_convex_shape()
	body.add_child(view)
	body.add_child(shape)
	add_child(body)
	body.global_transform = pose
	body.reset_physics_interpolation()
	body.linear_velocity = speed
	body.angular_velocity = Vector3(randf_range(-1.8, 1.8), randf_range(-1.2, 1.2), randf_range(-1.8, 1.8))
	_fragments.append(body)
	get_tree().create_timer(randf_range(9.0, 13.0), false).timeout.connect(body.queue_free)


static func _fragment_mesh(size: Vector3, center: Vector2, texture_offset: Vector2, upright: bool, kind: int,
		skin: Material, core_paint: Material) -> ArrayMesh:
	# Wood fractures end in points along the grain. Brick keeps square corners, while concrete spalls.
	var nick := 0.12 if kind == Kit.BRICK else 0.26
	var outline := PackedVector2Array([
		Vector2(-0.5, -0.5 + nick), Vector2(-0.5 + nick, -0.5), Vector2(0.5 - nick, -0.5), Vector2(0.5, -0.5 + nick),
		Vector2(0.5, 0.5 - nick), Vector2(0.5 - nick, 0.5), Vector2(-0.5 + nick, 0.5), Vector2(-0.5, 0.5 - nick)])
	if kind == Kit.WOOD:
		outline = PackedVector2Array([
			Vector2(-0.39, -0.5), Vector2(0.29, -0.5), Vector2(0.5, -0.17), Vector2(0.32, 0.08),
			Vector2(0.42, 0.5), Vector2(-0.3, 0.5), Vector2(-0.5, 0.13), Vector2(-0.34, -0.06)])
	for i in outline.size():
		var point := outline[i]
		if kind == Kit.WOOD or kind == Kit.CONCRETE:
			point.x *= randf_range(0.86, 1.0)
		if upright:
			point = Vector2(-point.y, point.x)
		outline[i] = point * Vector2(size.x, size.y)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_material(skin)
	var triangles := Geometry2D.triangulate_polygon(outline)
	for sign_z: float in [-1.0, 1.0]:
		for i in range(0, triangles.size(), 3):
			for index: int in ([0, 1, 2] if sign_z < 0 else [2, 1, 0]):
				var p := outline[triangles[i + index]]
				tool.set_uv(texture_offset + (center + p) * Vector2(sign_z, -1))
				tool.set_color(Color(1, 0, 0))
				tool.add_vertex(Vector3(p.x, p.y, sign_z * size.z * 0.5))
	tool.generate_normals()
	tool.generate_tangents()
	var mesh := tool.commit()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_material(core_paint)
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		var half := size.z * 0.5
		var corners := [Vector3(a.x, a.y, -half), Vector3(b.x, b.y, -half), Vector3(b.x, b.y, half), Vector3(a.x, a.y, half)]
		var uvs := [Vector2.ZERO, Vector2(a.distance_to(b), 0), Vector2(a.distance_to(b), size.z), Vector2(0, size.z)]
		for index: int in [2, 1, 0, 3, 2, 0]:
			tool.set_smooth_group(-1)
			tool.set_uv(texture_offset + uvs[index])
			tool.set_color(Color(1, 0, 0))
			tool.add_vertex(corners[index])
	tool.generate_normals()
	tool.generate_tangents()
	return tool.commit(mesh)

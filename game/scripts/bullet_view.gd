class_name BulletView
extends Node3D
## Draws a copper-jacketed slug and a short tapered wake along its last simulated step.

const RADIUS := 0.0045 ## meters
const WAKE_RADIUS := 0.0055
const TRAIL := 0.16 ## meters
const COPPER := Color(0.60, 0.33, 0.18)
const LEAD := Color(0.29, 0.26, 0.23)
const WAKE := Color(0.82, 0.63, 0.42, 0.23)
const MOST := 512


## One bullet as it is drawn. The world moves it 60 times a second; between those steps it glides from `from` to `to`.
class Shot:
	var from: Vector3
	var to: Vector3
	var ended := -1 ## the step in which it hit something; it is still shown on its way there
	var drawn := false
	var direction := Vector3.FORWARD

	func _init(at: Vector3) -> void:
		from = at
		to = at


@export var world: GameWorld

var _cores: MultiMeshInstance3D
var _tails: MultiMeshInstance3D
var _shots := {} ## Shot by bullet id
var _trails: Array = []


func _ready() -> void:
	top_level = true
	_cores = _set_up(_make_slug(), _slug_material())
	_tails = _set_up(_make_wake(), _wake_material())
	if world:
		world.bullet_fired.connect(_on_fired)
		world.bullet_ended.connect(_on_ended)


func drawn() -> int:
	return _cores.multimesh.visible_instance_count


## The trails drawn last, as [tail, head].
func trails() -> Array:
	return _trails


func _shot(id: int, at: Vector3) -> Shot:
	if not _shots.has(id):
		_shots[id] = Shot.new(at)
	return _shots[id]


func _on_fired(id: int, pos: Vector3, way: Vector3) -> void:
	var shot := _shot(id, pos)
	if not way.is_zero_approx():
		shot.direction = way.normalized()


func _on_ended(id: int, pos: Vector3) -> void:
	var shot := _shot(id, pos)
	shot.from = shot.to
	shot.to = pos
	shot.ended = Engine.get_physics_frames()
	shot.drawn = false


func _physics_process(_delta: float) -> void:
	if world == null:
		return
	for id: int in _shots.keys():
		var shot: Shot = _shots[id]
		if shot.ended >= 0 and Engine.get_physics_frames() > shot.ended and shot.drawn:
			_shots.erase(id)
	var ids := world.bullet_ids()
	var places := world.bullet_positions()
	for i in ids.size():
		var shot := _shot(ids[i], places[i])
		shot.from = shot.to
		shot.to = places[i]


func _set_up(mesh: Mesh, material: Material) -> MultiMeshInstance3D:
	var view := MultiMeshInstance3D.new()
	view.multimesh = MultiMesh.new()
	view.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	view.multimesh.use_colors = true
	view.multimesh.mesh = mesh
	view.multimesh.instance_count = MOST
	view.multimesh.visible_instance_count = 0
	view.material_override = material
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	view.custom_aabb = AABB(Vector3.ONE * -500, Vector3.ONE * 1000) # bullets are everywhere; don't cull
	add_child(view)
	return view


func _slug_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.metallic = 0.45
	material.roughness = 0.55
	material.emission_enabled = true
	material.emission = Color(0.24, 0.13, 0.065)
	material.emission_energy_multiplier = 0.12
	return material


func _wake_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material


## The nose is the simulation point. The rings form the ogive, jacket and flat base.
func _make_slug() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 8:
		var a := Vector2.from_angle(i * TAU / 8)
		var b := Vector2.from_angle((i + 1) * TAU / 8)
		var nose_a := Vector3(a.x, a.y, 0) * 0.26
		var nose_b := Vector3(b.x, b.y, 0) * 0.26
		var shoulder_a := Vector3(a.x, a.y, 2.35)
		var shoulder_b := Vector3(b.x, b.y, 2.35)
		var heel_a := Vector3(a.x * 0.9, a.y * 0.9, 5.6)
		var heel_b := Vector3(b.x * 0.9, b.y * 0.9, 5.6)
		tool.set_color(COPPER)
		for vertex: Vector3 in [
			Vector3.ZERO, nose_a, nose_b,
			nose_a, shoulder_a, shoulder_b, nose_a, shoulder_b, nose_b,
			shoulder_a, heel_a, heel_b, shoulder_a, heel_b, shoulder_b,
		]:
			tool.add_vertex(vertex)
		tool.set_color(LEAD)
		for vertex: Vector3 in [Vector3.BACK * 5.6, heel_b, heel_a]:
			tool.add_vertex(vertex)
	tool.generate_normals()
	return tool.commit()


## A tapered six-sided volume, fading along Z. It has no camera-facing surfaces.
func _make_wake() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 6:
		var a := Vector2.from_angle(i * TAU / 6)
		var b := Vector2.from_angle((i + 1) * TAU / 6)
		tool.set_color(Color.WHITE)
		tool.add_vertex(Vector3(a.x, a.y, 0))
		tool.set_color(Color(1, 1, 1, 0))
		tool.add_vertex(Vector3(a.x * 0.1, a.y * 0.1, 1))
		tool.add_vertex(Vector3(b.x * 0.1, b.y * 0.1, 1))
		tool.set_color(Color.WHITE)
		tool.add_vertex(Vector3(a.x, a.y, 0))
		tool.set_color(Color(1, 1, 1, 0))
		tool.add_vertex(Vector3(b.x * 0.1, b.y * 0.1, 1))
		tool.set_color(Color.WHITE)
		tool.add_vertex(Vector3(b.x, b.y, 0))
	return tool.commit()


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if world == null or camera == null:
		return
	# never ahead of where the bullet really is
	var part := Engine.get_physics_interpolation_fraction()
	var eye := camera.global_position
	var view_angle := camera.fov
	if camera.keep_aspect == Camera3D.KEEP_WIDTH:
		var size := get_viewport().get_visible_rect().size
		view_angle = rad_to_deg(2 * atan(tan(deg_to_rad(camera.fov) / 2) * size.y / size.x))
	_trails = []
	var i := 0
	for shot: Shot in _shots.values():
		if i >= MOST:
			break
		if shot.ended >= 0 and shot.drawn and Engine.get_physics_frames() > shot.ended + 1:
			continue
		shot.drawn = true
		var way := shot.from.direction_to(shot.to)
		var at := shot.from.lerp(shot.to, part)
		var length := minf(TRAIL, shot.from.distance_to(at))
		if way == Vector3.ZERO:
			way = shot.direction
		var radius := minf(RADIUS * 1.5, RetroView.visual_radius(RADIUS, eye.distance_to(at), view_angle))
		var turned := Basis.looking_at(way, Vector3.UP if absf(way.y) < 0.99 else Vector3.RIGHT)
		_cores.multimesh.set_instance_transform(i, Transform3D(turned.scaled_local(Vector3.ONE * radius), at))
		_cores.multimesh.set_instance_color(i, Color.WHITE)
		_tails.multimesh.set_instance_transform(i, Transform3D(turned.scaled_local(Vector3(WAKE_RADIUS, WAKE_RADIUS, maxf(length, 0.0001))), at))
		_tails.multimesh.set_instance_color(i, WAKE if length > 0.0 else Color.TRANSPARENT)
		_trails.append([at - way * length, at])
		i += 1
	_cores.multimesh.visible_instance_count = i
	_tails.multimesh.visible_instance_count = i

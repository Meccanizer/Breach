class_name BulletView
extends Node3D
## Draws pointed projectiles with occasional bright tracer rounds.

const CORE := 0.0056 ## real radius in meters; far away it is drawn larger so it never disappears
const TRAIL := 0.9 ## meters, never reaching back past where the bullet started
const COPPER := Color(0.78, 0.49, 0.28)
const RED := Color(1.0, 0.16, 0.06)
const GREEN := Color(0.21, 1.0, 0.28)
const TRACER_SPACING := 10
const MOST := 512


## One bullet as it is drawn. The world moves it 60 times a second; between those steps it glides from `from` to `to`.
class Shot:
	var start: Vector3
	var from: Vector3
	var to: Vector3
	var ended := -1 ## the step in which it hit something; it is still shown on its way there
	var drawn := false
	var tracer := Color.TRANSPARENT

	func _init(id: int, at: Vector3) -> void:
		start = at
		from = at
		to = at
		if id % TRACER_SPACING == 0:
			tracer = RED if id % (TRACER_SPACING * 2) == 0 else GREEN


@export var world: GameWorld

var _cores: MultiMeshInstance3D
var _tails: MultiMeshInstance3D
var _shots := {} ## Shot by bullet id
var _trails: Array = []


func _ready() -> void:
	top_level = true
	_cores = _set_up(_make_slug(), _plain(false))
	_tails = _set_up(_make_needle(), _plain(true))
	if world:
		world.bullet_fired.connect(func(id: int, pos: Vector3, _way: Vector3) -> void: _shot(id, pos))
		world.bullet_ended.connect(_on_ended)


func drawn() -> int:
	return _cores.multimesh.visible_instance_count


## The trails drawn last, as [tail, head].
func trails() -> Array:
	return _trails


func _shot(id: int, at: Vector3) -> Shot:
	if not _shots.has(id):
		_shots[id] = Shot.new(id, at)
	return _shots[id]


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


func _plain(see_through: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.disable_fog = true
	if see_through:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


## The nose is at the simulation point and the body extends behind it along +Z.
func _make_slug() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 8:
		var a := Vector2.from_angle(i * TAU / 8)
		var b := Vector2.from_angle((i + 1) * TAU / 8)
		var shoulder_a := Vector3(a.x, a.y, 2.0)
		var shoulder_b := Vector3(b.x, b.y, 2.0)
		var base_a := Vector3(a.x * 0.85, a.y * 0.85, 5.0)
		var base_b := Vector3(b.x * 0.85, b.y * 0.85, 5.0)
		for vertex: Vector3 in [
			Vector3.ZERO, shoulder_a, shoulder_b,
			shoulder_a, base_a, base_b, shoulder_a, base_b, shoulder_b,
			Vector3.BACK * 5.0, base_b, base_a,
		]:
			tool.add_vertex(vertex)
	return tool.commit()


## Two crossed strips from z = 0, bright and one wide to each side, to nothing at z = 1.
func _make_needle() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side: Vector3 in [Vector3.RIGHT, Vector3.UP]:
		for corner: Array in [[-1, 0], [1, 0], [1, 1], [-1, 0], [1, 1], [-1, 1]]:
			tool.set_color(Color(1, 1, 1, 1.0 - corner[1]))
			tool.add_vertex(side * corner[0] * (1.0 - 0.6 * corner[1]) + Vector3.BACK * corner[1])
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
		var tracer := shot.tracer.a > 0.0
		var length := minf(TRAIL if tracer else TRAIL * 0.35, shot.start.distance_to(at)) if way != Vector3.ZERO else 0.0
		if way == Vector3.ZERO:
			way = Vector3.FORWARD
		var radius := RetroView.visual_radius(CORE, eye.distance_to(at), view_angle)
		var turned := Basis.looking_at(way, Vector3.UP if absf(way.y) < 0.99 else Vector3.RIGHT)
		_cores.multimesh.set_instance_transform(i, Transform3D(turned.scaled_local(Vector3.ONE * radius), at))
		_cores.multimesh.set_instance_color(i, COPPER)
		_tails.multimesh.set_instance_transform(i, Transform3D(turned.scaled_local(Vector3(radius, radius, maxf(length, 0.0001))), at))
		_tails.multimesh.set_instance_color(i, shot.tracer if tracer else Color(COPPER, 0.27))
		_trails.append([at - way * length, at])
		i += 1
	_cores.multimesh.visible_instance_count = i
	_tails.multimesh.visible_instance_count = i

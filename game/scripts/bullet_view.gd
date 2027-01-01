class_name BulletView
extends Node3D
## Draws every bullet in the air as a tracer: a slim, pointed, bright slug with a short red trail. Where it hits, the trail stays for a moment and fades.

const RADIUS := 0.0032 ## meters; far away it is drawn larger so it never disappears
const FAR_SIZE := 0.6 ## of the smallest size other things are drawn at far away
const SLIM := 1.7 ## how much longer than a real bullet it is drawn
const WIDE := 1.4 ## times the drawn radius: the trail starts a little wider than the slug
const TRAIL := 1.3 ## meters, never reaching back past where the bullet started
const STREAK := 0.2 ## of the way it covers in a step: the trail of a fast one is longer, or only dots would be left
const LONG := 75.0 ## times the drawn radius: far away the trail grows with the slug, or it would hide inside it
const NOSE_TO_BASE := 5.6 ## of the slug mesh, in radii
const COLOR := Color(1.0, 0.16, 0.04)
const LINGER := 0.45 ## seconds the trail takes to fade once the bullet is gone
const MOST := 512
const GRENADE := 11 ## this gun shoots something large and dull
const GRENADE_RADIUS := 0.02
const GRENADE_COLOR := Color(0.33, 0.36, 0.24)


## One bullet as it is drawn. The world moves it 60 times a second; between those steps it glides from `from` to `to`.
class Shot:
	var start: Vector3
	var from: Vector3
	var to: Vector3
	var ended := -1 ## the step in which it hit something; it is still shown on its way there
	var drawn := false
	var direction := Vector3.FORWARD
	var length := 0.0 ## of its trail, when last drawn
	var radius := RADIUS
	var grenade := false

	func _init(at: Vector3) -> void:
		start = at
		from = at
		to = at


@export var world: GameWorld

var _cores: MultiMeshInstance3D
var _tails: MultiMeshInstance3D
var _flown: Array = [] ## trails of bullets that are gone, oldest first: [tail, head, radius, when, color]
var _clock := 0.0
var _shots := {} ## Shot by bullet id
var _trails: Array = []


func _ready() -> void:
	top_level = true
	_cores = _set_up(_make_slug(), _plain(false))
	_tails = _set_up(_make_wake(), _plain(true))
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
			_flown.append([shot.to - shot.from.direction_to(shot.to) * shot.length, shot.to, shot.radius, _clock, GRENADE_COLOR if shot.grenade else COLOR])
	var ids := world.bullet_ids()
	var places := world.bullet_positions()
	var guns := world.bullet_guns()
	for i in ids.size():
		var shot := _shot(ids[i], places[i])
		shot.from = shot.to
		shot.to = places[i]
		shot.grenade = guns[i] == GRENADE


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
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.disable_fog = true
	if see_through:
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
		var heel_a := Vector3(a.x * 0.9, a.y * 0.9, NOSE_TO_BASE)
		var heel_b := Vector3(b.x * 0.9, b.y * 0.9, NOSE_TO_BASE)
		tool.set_color(Color.WHITE)
		for vertex: Vector3 in [
			Vector3.ZERO, nose_a, nose_b,
			nose_a, shoulder_a, shoulder_b, nose_a, shoulder_b, nose_b,
			shoulder_a, heel_a, heel_b, shoulder_a, heel_b, shoulder_b,
		]:
			tool.add_vertex(vertex)
		for vertex: Vector3 in [Vector3.BACK * NOSE_TO_BASE, heel_b, heel_a]:
			tool.add_vertex(vertex)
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
		tool.add_vertex(Vector3(a.x * 0.35, a.y * 0.35, 1))
		tool.add_vertex(Vector3(b.x * 0.35, b.y * 0.35, 1))
		tool.set_color(Color.WHITE)
		tool.add_vertex(Vector3(a.x, a.y, 0))
		tool.set_color(Color(1, 1, 1, 0))
		tool.add_vertex(Vector3(b.x * 0.35, b.y * 0.35, 1))
		tool.set_color(Color.WHITE)
		tool.add_vertex(Vector3(b.x, b.y, 0))
	return tool.commit()


func _process(delta: float) -> void:
	_clock += delta
	while not _flown.is_empty() and _clock - _flown[0][3] > LINGER:
		_flown.pop_front()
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
		if way == Vector3.ZERO:
			way = shot.direction
		var radius := maxf(GRENADE_RADIUS if shot.grenade else RADIUS, RetroView.visual_radius(0.0, eye.distance_to(at), view_angle) * FAR_SIZE)
		var length := minf(maxf(maxf(TRAIL, shot.from.distance_to(shot.to) * STREAK), 0.0 if shot.grenade else radius * LONG), shot.start.distance_to(at))
		var base := radius * NOSE_TO_BASE * SLIM # the trail starts behind the slug
		var turned := Basis.looking_at(way, Vector3.UP if absf(way.y) < 0.99 else Vector3.RIGHT)
		_cores.multimesh.set_instance_transform(i, Transform3D(turned.scaled_local(Vector3(radius, radius, radius * SLIM)), at))
		_cores.multimesh.set_instance_color(i, GRENADE_COLOR if shot.grenade else COLOR.lerp(Color.WHITE, 0.55))
		shot.length = length
		shot.radius = radius
		_draw_trail(i, at - way * length, at - way * minf(base, length), radius, 0.35 if shot.grenade else 1.0, GRENADE_COLOR if shot.grenade else COLOR)
		_trails.append([at - way * length, at])
		i += 1
	_cores.multimesh.visible_instance_count = i
	for one: Array in _flown:
		if i >= MOST:
			break
		_draw_trail(i, one[0], one[1], one[2], 1.0 - (_clock - one[3]) / LINGER, one[4])
		i += 1
	_tails.multimesh.visible_instance_count = i


func _draw_trail(i: int, tail: Vector3, head: Vector3, radius: float, left: float, color: Color) -> void:
	var way := tail.direction_to(head)
	if way == Vector3.ZERO:
		way = Vector3.FORWARD
	var turned := Basis.looking_at(way, Vector3.UP if absf(way.y) < 0.99 else Vector3.RIGHT)
	_tails.multimesh.set_instance_transform(i, Transform3D(turned.scaled_local(Vector3(radius * WIDE, radius * WIDE, maxf(tail.distance_to(head), 0.0001))), head))
	_tails.multimesh.set_instance_color(i, Color(color.lerp(Color.WHITE, 0.15), left))

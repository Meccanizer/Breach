class_name HandGrenades
extends Node3D
## Host commits bursts; peers animate flight. The preview uses the same bounce solver as flight.

const FUSE := {"frag": 3.0, "flash": 1.6, "smoke": 1.0}
const STEP := 1.0 / 60.0
const RADIUS := 0.035
var play: Node3D
var flying := {}
var _serial := 0
var _arc := MeshInstance3D.new()
var _line := ImmediateMesh.new()
var _white := ColorRect.new()
var _blind_left := 0.0
var _blind_time := 0.0
var _blind_strength := 0.0


func _ready() -> void:
	_arc.mesh = _line
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.albedo_color = Color("ffcf73")
	_arc.material_override = paint
	_arc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_arc)
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	_white.color = Color(1, 1, 1, 0)
	_white.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_white.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_white)
	play.game.phase_began.connect(func(_phase: int) -> void: clear())


func clear() -> void:
	for one: Dictionary in flying.values():
		one.model.queue_free()
	flying.clear()
	_blind_left = 0.0
	_white.color.a = 0.0
	_line.clear_surfaces()


func spawn(number: int, item: String, owner: int, at: Vector3, speed: Vector3) -> void:
	var model := MeshInstance3D.new()
	var look := Loot._model(item)
	model.mesh = look.mesh
	model.material_override = look.look
	add_child(model)
	model.global_position = at
	flying[number] = {"item": item, "owner": owner, "at": at, "speed": speed, "age": 0.0, "model": model}


func next_number() -> int:
	_serial += 1
	return _serial


## Swept radius, gravity and restitution match the smoke can's core tuning.
func advance(at: Vector3, speed: Vector3, delta: float) -> Array:
	speed.y -= 9.8 * delta
	var left := delta
	for bounce in 4:
		var step := speed * left
		var length := step.length()
		if length < 0.000001:
			break
		var ray := PhysicsRayQueryParameters3D.create(at, at + step * ((length + RADIUS) / length))
		ray.collision_mask &= ~Barriers.LAYER
		# Grenades pass players' movement capsules, just as smoke cans do.
		var excludes: Array[RID] = [play.player.get_rid()]
		for body in play.game.bodies.values():
			if body is CollisionObject3D:
				excludes.append(body.get_rid())
		ray.exclude = excludes
		var hit := get_world_3d().direct_space_state.intersect_ray(ray)
		if not hit:
			at += step
			break
		var went := maxf(0.0, at.distance_to(hit.position) - RADIUS)
		at += step * (went / length)
		left *= 1.0 - went / length
		var normal: Vector3 = hit.normal
		var into := speed.dot(normal)
		if into >= 0.0:
			break
		var along := speed - normal * into
		speed = along * (0.72 if into < -0.6 else 0.95) + normal * (-into * 0.35 if into < -0.6 else 0.0)
		if speed.length() < 0.12:
			speed = Vector3.ZERO
	return [at, speed]


func _physics_process(delta: float) -> void:
	for number: int in flying.keys():
		var one: Dictionary = flying[number]
		var next := advance(one.at, one.speed, delta)
		one.at = next[0]
		one.speed = next[1]
		one.age += delta
		one.model.global_position = one.at
		one.model.rotate_x(one.speed.length() * delta * 2.0)
		if one.age >= FUSE[one.item] and (not play.game.is_on() or play.game.is_host()):
			play.game.burst_grenade(number, one.item, one.owner, one.at)


func _process(delta: float) -> void:
	_blind_left = maxf(0.0, _blind_left - delta)
	_white.color.a = _blind_strength * minf(1.0, _blind_left / maxf(0.1, _blind_time * 0.65))
	_line.clear_surfaces()
	if not play.charge_hands.aiming_grenade:
		return
	var launch: Array = play.grenade_launch()
	var at: Vector3 = launch[0]
	var speed: Vector3 = launch[1]
	_line.surface_begin(Mesh.PRIMITIVE_LINES)
	var steps := ceili(float(FUSE[play.charge_hands.item]) / STEP)
	for i in steps:
		var next := advance(at, speed, STEP)
		if i % 4 < 3:
			_line.surface_add_vertex(at)
			_line.surface_add_vertex(next[0])
		at = next[0]
		speed = next[1]
	# Cross at the fuse position, including predicted bounces.
	for axis in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
		_line.surface_add_vertex(at - axis * 0.12)
		_line.surface_add_vertex(at + axis * 0.12)
	_line.surface_end()


func burst(number: int, item: String, at: Vector3) -> void:
	if flying.has(number):
		flying[number].model.queue_free()
		flying.erase(number)
	play.get_node("Sounds").at("blast_strip", at, 0.65 if item == "flash" else 1.0)
	var light := OmniLight3D.new()
	light.light_color = Color.WHITE if item == "flash" else Color(1, 0.6, 0.2)
	light.light_energy = 5.0
	light.omni_range = 9.0
	add_child(light)
	light.global_position = at
	var fade := create_tween()
	fade.tween_property(light, "light_energy", 0.0, 0.18)
	fade.tween_callback(light.queue_free)
	if item == "frag":
		play.get_node("Particles").explode(at, Vector3.UP, Kit.CONCRETE, 0.85)
		play.props._on_exploded(null, at, Vector3.ZERO, false)
		return
	if play.watcher.on or play.game.is_on() and play.game.is_dead():
		return
	var eye: Vector3 = play.player.camera.global_position
	var distance := eye.distance_to(at)
	if distance >= 18.0 or not play.world.is_clear(at, eye):
		return
	var facing: float = (-play.player.camera.global_basis.z).dot(eye.direction_to(at))
	var strength := (1.0 - distance / 18.0) * lerpf(0.22, 1.0, smoothstep(-0.2, 0.7, facing))
	if strength <= 0.03:
		return
	_blind_time = 0.5 + 4.0 * strength
	_blind_left = maxf(_blind_left, _blind_time)
	_blind_strength = maxf(_blind_strength if _white.color.a > 0.0 else 0.0, clampf(strength * 1.8, 0.0, 1.0))

class_name MovingLights
extends Node3D
## The room's lamps, windows and sun as live lights for held items, loose props and moving parts.
## On walls that light is baked. Without this, whatever moves would get nothing but a flat average.

const LAYER := 1 << 9 ## the drawing layer of things that move
const LAMP_SHARE := 0.75 ## the light probes already carry some of each lamp
const SUN_SHARE := 0.8
const RECHECK := 0.12 ## seconds between looking whether a wall is in the way
const FADE := 6.0 ## how fast a light comes and goes, per second

var _lights: Array[Dictionary] = [] # {light, full, now, sun}
var sun_is_live := false ## the real sun reaches moving things too, so its copy must stay off
var _wait := 0.0


func _ready() -> void:
	for source: Light3D in get_parent().find_children("*", "Light3D", false, false):
		if source.light_bake_mode == Light3D.BAKE_DISABLED or source.name.begins_with("Fill"):
			continue
		var is_sun := source is DirectionalLight3D
		var copy: Light3D = DirectionalLight3D.new() if is_sun else OmniLight3D.new()
		copy.name = source.name
		copy.transform = source.transform
		copy.light_color = source.light_color
		if not is_sun:
			copy.omni_range = source.omni_range
			copy.omni_attenuation = source.omni_attenuation
		_add(copy, source.light_energy * (SUN_SHARE if is_sun else LAMP_SHARE), is_sun)
	for window: Marker3D in get_parent().find_children("WindowGlow*", "Marker3D", true, false):
		var glow := OmniLight3D.new()
		glow.name = window.name
		glow.position = window.position
		glow.light_color = window.get_meta("color")
		glow.omni_range = 9
		_add(glow, window.get_meta("energy"), false)


## All of them, as {light, full} with their full brightness.
func lamps() -> Array[Dictionary]:
	return _lights


## The copy that stands for the lamp nearest to this spot.
func nearest_lamp(at: Vector3) -> Light3D:
	var best: Light3D = null
	for entry in _lights:
		if not entry.sun and (best == null or entry.light.global_position.distance_squared_to(at) < best.global_position.distance_squared_to(at)):
			best = entry.light
	return best


## Skips the fading, for tests and right after a jump to another place.
func settle() -> void:
	_look()
	for entry in _lights:
		entry.now = entry.full if entry.seen else 0.0
		_apply(entry)


func _add(light: Light3D, energy: float, is_sun: bool) -> void:
	light.light_cull_mask = LAYER
	light.shadow_enabled = false
	light.light_bake_mode = Light3D.BAKE_DISABLED
	light.light_energy = 0
	light.hide()
	add_child(light)
	_lights.append({"light": light, "full": energy, "now": 0.0, "sun": is_sun, "seen": false})


func _physics_process(delta: float) -> void:
	_wait -= delta
	if _wait <= 0:
		_wait = RECHECK
		_look()
	for entry in _lights:
		var target: float = entry.full if entry.seen else 0.0
		if entry.now != target:
			entry.now = move_toward(entry.now, target, entry.full * FADE * delta)
			_apply(entry)


func _apply(entry: Dictionary) -> void:
	entry.light.light_energy = entry.now
	entry.light.visible = entry.now > 0.0


func _look() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var eye := camera.global_position
	for entry in _lights:
		var light: Light3D = entry.light
		if entry.sun:
			entry.seen = not sun_is_live and _is_clear(eye, eye + light.global_basis.z * 40)
		else:
			entry.seen = eye.distance_to(light.global_position) < light.omni_range and _is_clear(eye, light.global_position)


## Glass lets light through; everything else blocks it.
func _is_clear(from: Vector3, to: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(from, to)
	var space := get_world_3d().direct_space_state
	for i in 6:
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			return true
		if hit.collider is BreakablePanel and hit.collider.panel_material == Kit.GLASS or hit.collider is Player or hit.collider is Avatar:
			query.exclude += [hit.rid]
			continue
		return false
	return true

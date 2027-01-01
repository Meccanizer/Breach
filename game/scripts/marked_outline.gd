extends RefCounted
## The bright rim an attacker sees around a marked defender, through walls too. It lies over the avatar's meshes as their
## material_overlay, so nothing else about them changes. PlayerTags says who has one.

const WIDTH := 3.0 ## pixels on a screen 720 high
const WAYS := 8

var look: ShaderMaterial ## the mask, and after it the rim
var _on := {} ## by body's instance id: the meshes that have it


func _init() -> void:
	look = _pass("marked_mask", 10)
	var last := look
	for i in WAYS:
		var rim := _pass("marked_rim", 11) # after every mask, or one mesh's rim would lie across another
		rim.set_shader_parameter("shift", Vector2.from_angle(TAU * i / WAYS) * WIDTH)
		last.next_pass = rim
		last = rim


static func _pass(shader: String, order: int) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/%s.gdshader" % shader)
	material.render_priority = order
	return material


## So nothing has to be compiled when somebody is first marked. Call it in _ready, like WarmUp.prepare.
func prepare(bodies: Array) -> void:
	for body: Node3D in bodies:
		if body is Avatar:
			for mesh: MeshInstance3D in body.body.meshes:
				WarmUp.prepare(mesh.mesh, look)


## Call it every frame: what is held and worn changes.
func set_on(body: Node3D, on: bool) -> void:
	var key := body.get_instance_id()
	if not on or not body is Avatar:
		_clear(key)
		return
	var had: Array = _on.get(key, []).filter(func(mesh: Variant) -> bool: return is_instance_valid(mesh))
	for mesh: MeshInstance3D in body.body.meshes:
		if mesh.material_overlay != look:
			mesh.material_overlay = look
			had.append(mesh)
	_on[key] = had


## Forget those whose body has gone.
func prune() -> void:
	for key: int in _on.keys():
		if not is_instance_id_valid(key):
			_clear(key)


func _clear(key: int) -> void:
	# The list, not the body's meshes: a dropped gun has left the body by now.
	for mesh: Variant in _on.get(key, []):
		if is_instance_valid(mesh):
			mesh.material_overlay = null
	_on.erase(key)

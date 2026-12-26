class_name SmokeCans
extends MultiMeshInstance3D
## Shows the thrown smoke cans. The core moves them; here they only roll and tumble along.

const MOST := 32

@export var world: GameWorld

var _last := PackedVector3Array()
var _now := PackedVector3Array()
var _turned: Array[Basis] = []


func _ready() -> void:
	top_level = true
	var model: Node3D = load("res://art/rifle/smoke_grenade.glb").instantiate()
	var can: Mesh = (model.find_child("Smoke", true, false) as MeshInstance3D).mesh
	model.free()
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = can
	multimesh.instance_count = MOST
	multimesh.visible_instance_count = 0
	var look := ShaderMaterial.new() # the same pictures as in the hand
	look.shader = load("res://shaders/weapon.gdshader")
	for picture: String in ["color", "normal", "orm"]:
		look.set_shader_parameter({"color": "picture", "normal": "bumps", "orm": "surface"}[picture], load("res://art/rifle/rifle_%s.png" % picture))
	look.set_shader_parameter("shine", 0.5)
	look.set_shader_parameter("bump_strength", 0.55)
	material_override = look
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	layers = MovingLights.LAYER
	custom_aabb = AABB(Vector3.ONE * -500, Vector3.ONE * 1000)


func _physics_process(_delta: float) -> void:
	if world == null:
		return
	_last = _now
	_now = world.smoke_cans()
	_turned.resize(_now.size())
	if _now: # all cans are one picture and share one light; the newest is the one being looked at
		var light := BakedLight.around(world, _now[-1] + Vector3.UP * 0.15)
		set_instance_shader_parameter("around", Vector3(light[0].r, light[0].g, light[0].b))
		set_instance_shader_parameter("around_way", light[1])
	for i in _now.size():
		if i >= _last.size() or _last[i].distance_squared_to(_now[i]) > 4.0: # a new one, or an old one is gone
			_turned[i] = Basis(Vector3.FORWARD, 1.2)
			continue
		var way := _now[i] - _last[i]
		if way.length() > 0.0005:
			_turned[i] = Basis(way.cross(Vector3.DOWN).normalized() if absf(way.normalized().y) < 0.99 else Vector3.RIGHT, minf(way.length() / 0.05, 0.5)) * _turned[i]
		if way.length() < 0.02: # it comes to lie on its side
			var axis := _turned[i].y
			var flat := Vector3(axis.x, 0, axis.z)
			if flat.length() > 0.05:
				_turned[i] = Basis(Quaternion(axis, axis.lerp(flat.normalized(), 0.3).normalized())) * _turned[i]


func _process(_delta: float) -> void:
	var part := Engine.get_physics_interpolation_fraction()
	var count := mini(_now.size(), MOST)
	for i in count:
		var from := _last[i] if i < _last.size() and _last[i].distance_squared_to(_now[i]) < 4.0 else _now[i]
		multimesh.set_instance_transform(i, Transform3D(_turned[i], from.lerp(_now[i], part)))
	multimesh.visible_instance_count = count

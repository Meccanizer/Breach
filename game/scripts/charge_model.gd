class_name ChargeModel
extends MeshInstance3D
## A breaching charge as one sees it, in the hands and on a wall. +Y is the side that looks away from the wall.

const SCALE := {"strip": 1.3, "charge": 1.8} ## bigger than in a drawer, so it can be told apart on a wall


static func make(item: String) -> ChargeModel:
	var made := ChargeModel.new()
	made.name = "Charge"
	var model := Loot._model(item)
	made.mesh = model.mesh
	made.material_override = model.look
	made.scale = Vector3.ONE * SCALE[item]
	made.dress(made)
	return made


## Moving things aren't in the bake: they get their light from light_like().
static func dress(mesh: MeshInstance3D) -> void:
	mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mesh.layers = MovingLights.LAYER | 2 # which throws a shadow in the sun, see SunShade


static func light_like(mesh: MeshInstance3D, world: GameWorld, place: Vector3) -> void:
	var around := BakedLight.around(world, place)
	var color: Color = around[0]
	var bright := color.get_luminance()
	if bright < Props.DIMMEST: # never lost in a dark corner
		color = color * (Props.DIMMEST / bright) if bright > 0.0 else Color.WHITE * Props.DIMMEST
	mesh.set_instance_shader_parameter("around", Vector3(color.r, color.g, color.b) * GunModel.BRIGHTER)
	mesh.set_instance_shader_parameter("around_way", around[1])


## Flat against the wall, its long side upright.
func stick(world: GameWorld, at: Vector3, out: Vector3) -> void:
	var up := Vector3.UP if absf(out.y) < 0.9 else Vector3.FORWARD
	var long := (up - out * up.dot(out)).normalized()
	global_transform = Transform3D(Basis(long, out, long.cross(out)).scaled_local(scale), at + out * 0.002)
	light_like(self, world, at + out * 0.25)

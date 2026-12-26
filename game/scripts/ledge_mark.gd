class_name LedgeMark
extends MeshInstance3D
## A faint strip on the edge one can climb over. It shows through UseHint, like everything else that can be used.

const SIZE := Vector2(0.7, 0.07) ## meters
const LOOK := "
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, shadows_disabled, depth_draw_never;
instance uniform float marked = 0.0;
void fragment() {
	vec2 at = floor(UV * vec2(56.0, 6.0)) / vec2(56.0, 6.0);
	float ends = smoothstep(0.0, 0.22, at.x) * smoothstep(0.0, 0.22, 1.0 - at.x);
	ALBEDO = vec3(0.95, 0.92, 0.83);
	ALPHA = marked * ends * 0.38;
}
"


func _init() -> void:
	mesh = PlaneMesh.new()
	mesh.size = SIZE
	var look := ShaderMaterial.new()
	look.shader = Shader.new()
	look.shader.code = LOOK
	material_override = look
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	top_level = true


## Onto the edge that Vault.find found.
func lie_on(ledge: Dictionary) -> void:
	var way: Vector3 = ledge.way
	global_transform = Transform3D(Basis.looking_at(way), ledge.spot + way * SIZE.y / 2 + Vector3.UP * 0.012)

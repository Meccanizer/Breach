shader_type spatial;
// A soft patch of shade in whole pixels, see ground_shadows.gd.
render_mode unshaded, blend_mul, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

const float PIXEL = 0.014; // meters
const float STEPS = 6.0;

varying flat vec4 shade; // width, depth, darkness, softness of the rim in meters

void vertex() {
	shade = INSTANCE_CUSTOM;
}

void fragment() {
	vec2 at = (floor(UV * shade.xy / PIXEL) + 0.5) * PIXEL;
	vec2 from_edge = min(at, shade.xy - at) / max(shade.w, 0.01);
	vec2 rise = smoothstep(0.0, 1.0, clamp(from_edge, 0.0, 1.0));
	float dark = floor(rise.x * rise.y * STEPS + 0.5) / STEPS * shade.z;
	ALBEDO = vec3(1.0 - dark);
}

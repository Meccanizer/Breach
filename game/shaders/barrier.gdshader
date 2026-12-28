shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;
uniform vec3 yellow : source_color = vec3(0.90, 0.68, 0.10);
uniform vec3 black : source_color = vec3(0.03, 0.028, 0.025);
const float PIXEL = 1.0 / 48.0; // m
void fragment() {
	vec2 p = (floor(UV / PIXEL) + 0.5) * PIXEL;
	bool stripe = fract((p.x + p.y) / 0.5) < 0.5;
	ALBEDO = stripe ? yellow : black;
}

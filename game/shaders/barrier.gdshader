shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
// Slanted yellow and black stripes that one can look through. UV is in meters.
uniform float shown = 1.0;
uniform bool fade_with_distance = true;
uniform bool opaque = false;
uniform vec3 yellow : source_color = vec3(0.90, 0.68, 0.10);
uniform vec3 black : source_color = vec3(0.03, 0.028, 0.025);
uniform float near = 1.2; // m from the eye: all of it
uniform float far = 7.0; // and none beyond
const float PIXEL = 1.0 / 48.0; // m
varying vec3 at;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = (floor(UV / PIXEL) + 0.5) * PIXEL;
	bool stripe = fract((p.x + p.y) / 0.5) < 0.5;
	ALBEDO = stripe ? yellow : black;
	float close = fade_with_distance ? 1.0 - smoothstep(near, far, distance(at, CAMERA_POSITION_WORLD)) : 1.0;
	ALPHA = opaque ? 1.0 : (stripe ? 0.46 : 0.36) * close * shown;
}

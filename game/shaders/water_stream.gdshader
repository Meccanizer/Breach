shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// A thin stream from a tap. It always falls straight down, from its node as far as "fall". The mesh is a card that hangs down 1 m.

uniform float line = 0.0028; // height of one picture pixel at 1 m, so nothing gets thinner than that

instance uniform float fall = 0.2; // meters to where it lands
instance uniform float strength = 1.0;
instance uniform vec3 around = vec3(0.5); // the light there

varying float down; // meters below the tap

void vertex() {
	vec3 top = MODEL_MATRIX[3].xyz;
	down = -VERTEX.y * fall;
	vec3 at = top - vec3(0.0, down, 0.0);
	float wide = max((0.008 + 0.005 * strength) * (1.0 - 0.35 * smoothstep(0.0, 0.25, down)), line * 2.0 * length(INV_VIEW_MATRIX[3].xyz - at));
	at += normalize(INV_VIEW_MATRIX[0].xyz) * VERTEX.x * wide;
	POSITION = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(at, 1.0));
}

float dice(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	float x = floor(UV.x * 4.0);
	float speed = 1.1 + 1.2 * floor(down * 6.0) / 6.0;
	float y = floor(down / 0.012 - floor(TIME * 24.0) / 24.0 * speed / 0.012);
	float glint = dice(vec2(x, y));
	float edge = x < 0.5 || x > 2.5 ? 0.72 : 1.0;
	vec3 tone = glint > 0.86 ? vec3(1.15, 1.2, 1.2) : glint > 0.45 ? vec3(0.74, 0.83, 0.85) : vec3(0.56, 0.67, 0.71);
	ALBEDO = tone * edge * (around + 0.05);
	// little of it comes in drops
	if (strength < 0.5 && dice(vec2(y, 3.0)) > strength * 2.0) discard;
	ALPHA = glint > 0.86 ? 0.95 : 0.62;
}

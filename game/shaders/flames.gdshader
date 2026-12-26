shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// A ring of small gas flames. They always burn upwards, however the stove lies.
// One card for each flame: NORMAL points to its place on the ring, UV2.x is its number from 0 to 1.

instance uniform float ring = 0.036; // meters, to one side
instance uniform float high = 0.026;
instance uniform float strength = 1.0;

varying flat float number;

float dice(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	number = UV2.x;
	vec3 out_there = mat3(MODEL_MATRIX) * NORMAL;
	float jump = dice(vec2(number, floor(TIME * 11.0 + number * 7.0)));
	float tall = high * strength * (0.8 + 0.35 * jump);
	vec3 up = normalize(vec3(0.0, 1.0, 0.0) + out_there * 0.45);
	vec3 at = MODEL_MATRIX[3].xyz + out_there * ring + up * VERTEX.y * tall + normalize(INV_VIEW_MATRIX[0].xyz) * VERTEX.x * high * 0.62;
	POSITION = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(at, 1.0));
}

void fragment() {
	vec2 p = (floor(UV * vec2(6.0, 9.0)) + 0.5) / vec2(6.0, 9.0);
	float up = 1.0 - p.y;
	float body = (1.0 - up) * (0.45 + 1.4 * up) - abs(p.x - 0.5) * 1.55;
	if (body < 0.0) discard;
	vec3 color = body > 0.40 ? vec3(0.50, 0.80, 1.15) : body > 0.17 ? vec3(0.10, 0.34, 1.0) : vec3(0.03, 0.10, 0.52);
	if (up > 0.72 && fract(number * 7.3 + floor(TIME * 5.0) * 0.37) > 0.86) color = vec3(0.75, 0.42, 0.16); // a bit of dust burns
	ALBEDO = color;
	ALPHA = min(strength * 1.5, 0.9);
}

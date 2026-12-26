shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled;
// A short upright stroke of color over a pickup, inked at its sides, that breaks up into pixels towards its top.
// The mesh is a card from -0.5 to 0.5 across and 0 to 1 up; it always stands straight, however the pickup lies.
uniform vec2 size = vec2(0.034, 0.27); // m
instance uniform vec3 tint : source_color = vec3(1.0);
instance uniform float marked = 0.0; // more when it is in reach, from use_hint.gd

const vec2 CELLS = vec2(8.0, 56.0);

void vertex() {
	vec3 foot = MODEL_MATRIX[3].xyz;
	vec3 to_eye = CAMERA_POSITION_WORLD - foot;
	vec3 side = normalize(vec3(to_eye.z, 0.0001, -to_eye.x));
	float tall = size.y * (1.0 + 0.25 * clamp(marked - 1.2, 0.0, 1.0));
	vec3 at = foot + side * VERTEX.x * size.x + vec3(0.0, VERTEX.y * tall, 0.0);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(at, 1.0);
	UV = vec2(VERTEX.x + 0.5, VERTEX.y);
}

float dice(vec2 p) {
	return fract(sin(dot(p, vec2(12.99, 78.23))) * 43758.55);
}

void fragment() {
	vec2 cell = floor(UV * CELLS);
	float up = (cell.y + 0.5) / CELLS.y;
	float across = abs(cell.x + 0.5 - CELLS.x / 2.0); // 0.5 .. 3.5
	float widest = up < 0.55 ? 3.0 : up < 0.8 ? 2.0 : 1.0; // narrower in steps
	float left = 1.0 - up;
	if (across > widest + 0.6 || dice(cell) > left * 2.2) {
		discard;
	}
	bool line = across > widest - 0.4;
	ALBEDO = line ? vec3(0.012, 0.011, 0.014) : tint * (across < 1.0 ? 1.25 : 0.85);
	ALPHA = (line ? 0.7 : 0.85) * smoothstep(0.0, 0.7, left);
}

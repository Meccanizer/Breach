shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;
// A spent case: one flat picture that always faces the viewer, turned and shortened the way the case lies.
// Its instance holds which way it points (column 0) and its length and width in meters (column 1).

uniform float line = 0.0056; // height of one picture pixel at 1 m, so it never gets thinner than that

void vertex() {
	vec3 at = MODEL_MATRIX[3].xyz, axis = MODEL_MATRIX[0].xyz;
	vec3 look = INV_VIEW_MATRIX[3].xyz - at;
	float far = length(look);
	look /= far;
	vec3 across_view = axis - look * dot(axis, look);
	float seen = length(across_view);
	vec3 along = seen > 0.01 ? across_view / seen : INV_VIEW_MATRIX[1].xyz;
	vec3 side = cross(along, look);
	float thick = max(MODEL_MATRIX[1].y, line * far * 1.2);
	float tall = max(MODEL_MATRIX[1].x * seen, thick);
	POSITION = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(at + along * VERTEX.y * tall + side * VERTEX.x * thick, 1.0));
	UV = VERTEX.xy + 0.5;
}

void fragment() {
	vec2 cell = floor(UV * vec2(4.0, 12.0)); // the picture: 4 pixels wide, 12 long
	bool shell = COLOR.a < 0.5; // from a shotgun: a red hull on a brass base
	bool neck = cell.y > 8.5 && !shell;
	if (neck && (cell.x < 0.5 || cell.x > 2.5)) discard;
	vec3 brass = cell.x < 0.5 ? vec3(0.42, 0.27, 0.10) : cell.x < 1.5 ? vec3(0.80, 0.58, 0.25) : cell.x < 2.5 ? vec3(0.98, 0.82, 0.46) : vec3(0.55, 0.36, 0.14);
	if (shell && cell.y > 2.5) brass = vec3(0.62, 0.10, 0.07) * (cell.x < 0.5 ? 0.45 : cell.x < 1.5 ? 0.85 : cell.x < 2.5 ? 1.25 : 0.6);
	if (cell.y < 0.5) brass *= 0.8; // rim
	else if (cell.y < 1.5) brass *= 0.45; // groove
	else if (cell.y > 10.5) brass = vec3(0.10, 0.07, 0.05); // the open, sooty end
	ALBEDO = brass * COLOR.rgb;
}

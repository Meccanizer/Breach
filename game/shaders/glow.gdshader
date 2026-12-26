shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// A round glow in five flat rings, always facing the camera. Color comes from each instance.
uniform vec3 tint : source_color = vec3(1.0);

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
			vec4(normalize(INV_VIEW_MATRIX[0].xyz) * length(MODEL_MATRIX[0].xyz), 0.0),
			vec4(normalize(INV_VIEW_MATRIX[1].xyz) * length(MODEL_MATRIX[1].xyz), 0.0),
			vec4(normalize(INV_VIEW_MATRIX[2].xyz), 0.0), MODEL_MATRIX[3]);
}

void fragment() {
	float away = length(UV - 0.5) * 2.0;
	float ring = floor((1.0 - away) * 5.0 + 1.0) / 5.0;
	ALBEDO = COLOR.rgb * tint;
	ALPHA = away < 1.0 ? ring * ring * 0.42 : 0.0;
}

shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;
// The haze around a viewer who stands in smoke: a sheet over the whole view that hides more the farther away things are.

uniform sampler2D depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec3 color = vec3(0.5);
uniform float thickness = 0.0; // per meter
uniform float reach = 1.2; // beyond this the puffs themselves do the hiding

void vertex() {
	POSITION = vec4(VERTEX.xy * 2.0, 1.0, 1.0);
}

void fragment() {
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, textureLod(depth, SCREEN_UV, 0.0).r, 1.0);
	float far = min(-behind.z / behind.w, reach);
	ALBEDO = color;
	ALPHA = floor((1.0 - exp(-thickness * far)) * 12.0 + 0.5) / 12.0;
}

shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// Haze in a flashlight beam: strongest near the light and where you look along the cone's side.

uniform sampler2D depth : hint_depth_texture, filter_nearest;
uniform vec3 color : source_color = vec3(1.0, 0.98, 0.91);
uniform float strength = 0.05;

void fragment() {
	float side = pow(abs(dot(normalize(NORMAL), VIEW)), 1.5);
	float along = 1.0 - UV.y * 2.0; // cylinder sides use the upper half of the texture
	// fade where the beam meets a wall, so there is no hard line
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, texture(depth, SCREEN_UV).r, 1.0);
	float gap = clamp((VERTEX.z - behind.z / behind.w) / 0.4, 0.0, 1.0);
	ALBEDO = color;
	ALPHA = strength * side * along * along * gap;
}

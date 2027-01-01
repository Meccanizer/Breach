shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
stencil_mode read, compare_not_equal, 1;
// The figure once more, moved a few pixels to one side. Eight of these, less what marked_mask covers, leave a rim of even
// width around it, however its edges are shaped and however far it is.

uniform vec3 color : source_color = vec3(1.0, 0.36, 0.08);
uniform vec2 shift; // pixels, on a screen 720 high

void vertex() {
	POSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	POSITION.xy += shift * (VIEWPORT_SIZE.y / 720.0) * 2.0 / VIEWPORT_SIZE * POSITION.w;
}

void fragment() {
	ALBEDO = color;
	ALPHA = 1.0;
}

shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
stencil_mode write, compare_always, 1;
// Marks where a marked defender is on the screen, and draws nothing: marked_rim keeps off those pixels.

void fragment() {
	ALPHA = 0.0;
}

shader_type spatial;
render_mode unshaded, blend_mul, depth_draw_never, shadows_disabled, fog_disabled;
// A bullet mark: a small square patch of dark pixels that darkens whatever is under it.

const float SHAPE[64] = float[](
	1., 1., .9, .9, .9, 1., 1., 1.,
	1., .8, .7, .6, .7, .8, 1., 1.,
	.9, .7, .4, .3, .3, .6, .8, 1.,
	.9, .6, .3, .15, .15, .3, .7, .9,
	1., .6, .3, .15, .2, .4, .7, .9,
	1., .8, .5, .3, .4, .5, .8, 1.,
	1., .9, .7, .7, .6, .8, 1., 1.,
	1., 1., 1., .9, .9, 1., 1., 1.);

void fragment() {
	ivec2 p = clamp(ivec2(UV * 8.0), ivec2(0), ivec2(7));
	ALBEDO = vec3(SHAPE[p.y * 8 + p.x]);
}

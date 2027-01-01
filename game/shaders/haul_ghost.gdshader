shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_always, cull_back, shadows_disabled, fog_disabled;
// Where the furniture in hand would go: green when it can stand there, red when not. It flashes, so it never passes for the real thing.

uniform vec3 color : source_color = vec3(0.15, 1.0, 0.3);
uniform float rate = 1.6; // flashes per second

void fragment() {
	float flash = 0.5 + 0.5 * sin(TIME * rate * 6.2831853);
	float rim = 1.0 - abs(dot(normalize(NORMAL), normalize(VIEW)));
	ALBEDO = color * mix(0.65, 1.0, flash);
	ALPHA = mix(0.22, 0.5, flash) + rim * 0.25;
}

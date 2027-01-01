shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// Burning powder at a muzzle, in coarse pixels and a few flat shades: a ragged star that faces the viewer, or a flame
// along the barrel. Another seed is another shape.

uniform bool flame = false; // along the barrel: UV.x runs from the muzzle to its tip
uniform float seed = 0.0;
uniform float age = 0.0; // 0 to 1
uniform float spikes = 7.0;
uniform float cells = 26.0; // picture pixels across

float dice(float n) {
	return fract(sin(n * 127.1 + seed * 311.7) * 43758.5453);
}

// Smoothly from one random value to the next.
float wander(float x) {
	float f = fract(x);
	return mix(dice(floor(x)), dice(floor(x) + 1.0), f * f * (3.0 - 2.0 * f));
}

void vertex() {
	if (!flame) {
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
				vec4(normalize(INV_VIEW_MATRIX[0].xyz) * length(MODEL_MATRIX[0].xyz), 0.0),
				vec4(normalize(INV_VIEW_MATRIX[1].xyz) * length(MODEL_MATRIX[1].xyz), 0.0),
				vec4(normalize(INV_VIEW_MATRIX[2].xyz), 0.0), MODEL_MATRIX[3]);
	}
}

void fragment() {
	vec2 p = (floor(UV * cells) + 0.5) / cells;
	float heat;
	if (flame) {
		float across = abs(p.y * 2.0 - 1.0);
		float wide = smoothstep(-0.05, 0.22, p.x) * (1.0 - p.x) * 1.25;
		wide *= 0.55 + 0.75 * wander(p.x * 5.0 + sign(p.y - 0.5) * 20.0 + 40.0);
		heat = (1.0 - across / max(wide, 0.001)) * (1.15 - p.x * 0.8);
	} else {
		vec2 q = p * 2.0 - 1.0;
		float turn = (atan(q.y, q.x) / TAU + 0.5) * spikes;
		float one = floor(turn);
		float beam = 1.0 - abs(fract(turn) * 2.0 - 1.0);
		float reach = mix(0.26 + 0.1 * dice(one + 9.0), 0.35 + 0.65 * dice(one), beam * beam);
		heat = 1.0 - length(q) / reach;
	}
	heat -= age * 0.45; // it goes out from the edges in
	if (heat <= 0.0) discard;
	vec3 color = vec3(1.0, 0.42, 0.10);
	if (heat > 0.16) color = vec3(1.0, 0.70, 0.24);
	if (heat > 0.36) color = vec3(1.0, 0.90, 0.55);
	if (heat > 0.58) color = vec3(1.0, 0.99, 0.90);
	ALBEDO = color;
	ALPHA = heat > 0.16 ? 0.95 : 0.6;
}

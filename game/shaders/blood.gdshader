shader_type spatial;
render_mode unshaded, blend_mul, depth_draw_never, shadows_disabled, fog_disabled;
// Blood on walls and floors, in the same chunky pixels as everything else. It darkens what is under it, so it is lit like
// that. INSTANCE_CUSTOM: seed, kind (0 splashed, 1 a pool), how many pixels across.

varying flat vec3 state;

void vertex() {
	state = INSTANCE_CUSTOM.xyz;
}

float dice(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7)) + state.x * 61.7) * 43758.5453);
}

float lumps(vec2 p) {
	vec2 cell = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(dice(cell), dice(cell + vec2(1.0, 0.0)), f.x), mix(dice(cell + vec2(0.0, 1.0)), dice(cell + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	vec2 p = (floor(UV * state.z) + 0.5) / state.z;
	float far = length(p - 0.5) * 2.0;
	float wet = 0.0;
	if (state.y > 0.5) {
		wet = 0.92 - far + (lumps(p * 4.0) - 0.5) * 0.55;
	} else {
		wet = 0.42 - far + (lumps(p * 7.0) - 0.5) * 0.75; // the middle
		// drops around it, each somewhere in its own cell
		vec2 cells = p * 9.0, cell = floor(cells);
		vec2 at = cell + 0.25 + 0.5 * vec2(dice(cell + 3.0), dice(cell + 17.0));
		float size = dice(cell + 41.0) * 0.55 * (1.0 - far);
		wet = max(wet, (size - length(cells - at)) * 0.6);
		// and what ran down
		float column = floor(p.x * state.z);
		float run = (0.5 + 0.42 * dice(vec2(column, 5.0))) * step(0.72, dice(vec2(column, 9.0)));
		if (abs(p.x - 0.5) < 0.17 && p.y > 0.5 && p.y < run) wet = max(wet, 0.05);
	}
	if (wet <= 0.0) discard;
	ALBEDO = wet > 0.16 ? vec3(0.30, 0.022, 0.020) : vec3(0.46, 0.055, 0.045);
}

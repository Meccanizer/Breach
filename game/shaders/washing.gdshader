shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// Behind the round glass of a washing machine: laundry that tumbles in gray, soapy water.

instance uniform float strength = 1.0;
instance uniform vec3 around = vec3(0.5); // the light there

float dice(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 p = (floor(UV * 26.0) + 0.5) / 13.0 - 1.0;
	float away = length(p);
	if (away > 1.0) discard;
	float time = floor(TIME * 12.0) / 12.0;
	float turn = sin(time * 0.55) * 7.0; // one way, then the other
	mat2 round_it = mat2(vec2(cos(turn), sin(turn)), vec2(-sin(turn), cos(turn)));
	vec2 q = round_it * p;
	vec3 color = vec3(0.20, 0.24, 0.25);
	// three pieces of laundry
	if (length(q - vec2(0.42, 0.1)) < 0.40) color = vec3(0.62, 0.58, 0.48);
	if (length(q - vec2(-0.30, 0.38)) < 0.34) color = vec3(0.46, 0.24, 0.20);
	if (length(q - vec2(-0.18, -0.42)) < 0.36) color = vec3(0.34, 0.42, 0.50);
	float level = 0.12 + 0.07 * sin(p.x * 5.0 + time * 6.0);
	if (p.y > level) color = mix(color, vec3(0.44, 0.52, 0.54), 0.55);
	float foam = dice(floor(p * 13.0) + floor(time * 3.0));
	if (abs(p.y - level) < 0.13 && foam > 0.35 || p.y > level && foam > 0.93) color = vec3(0.86, 0.89, 0.88);
	color *= away > 0.86 ? 0.55 : 1.0;
	if (p.x + p.y < -0.62 && p.x + p.y > -0.92) color += 0.14; // the glass shines
	ALBEDO = color * (around + 0.05);
	ALPHA = strength;
}

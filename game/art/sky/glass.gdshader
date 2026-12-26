shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled;
// A window pane: tinted and dirty so shapes behind it can only be guessed, more dust along the frame and its bars, and a faint slanted
// reflection that slides as you walk.
// Everything is cut into the world's texture pixels and a few flat strengths.

uniform vec4 pane = vec4(1.0, 1.5, 2.0, 0.87); // width, height, panes side by side, height of the crossbar
uniform vec3 dust : source_color = vec3(0.33, 0.32, 0.25);
uniform vec3 glare : source_color = vec3(0.90, 1.0, 0.95);
uniform vec3 room : source_color = vec3(0.40, 0.42, 0.34); // what the pane mirrors when seen from the side
uniform vec3 film : source_color = vec3(0.38, 0.39, 0.335); // the tint over the whole pane
uniform float film_strength : hint_range(0.0, 1.0) = 0.84; // how much of the view behind it is hidden
uniform float dust_strength : hint_range(0.0, 1.0) = 0.42;
uniform float glare_strength : hint_range(0.0, 1.0) = 0.06;

uniform vec3 crack : source_color = vec3(0.72, 0.78, 0.72);

const float PIXELS = 72.0; // per meter, like the walls

varying vec2 spot; // meters from the pane's lower left corner
varying flat vec2 eye; // where the viewer stands, measured the same way

float dice(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float lumps(vec2 p) {
	vec2 cell = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(dice(cell), dice(cell + vec2(1.0, 0.0)), f.x), mix(dice(cell + vec2(0.0, 1.0)), dice(cell + vec2(1.0, 1.0)), f.x), f.y);
}

// Broken glass around a hole: how near the closest line between two shards is, in meters.
float to_crack(vec2 p) {
	const float SHARD = 0.13;
	vec2 cell = floor(p / SHARD), f = p / SHARD - cell;
	float first = 9.0, second = 9.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 at = vec2(float(x), float(y));
			vec2 middle = at + vec2(dice(cell + at), dice(cell + at + 31.0)) - f;
			float away = length(middle);
			second = min(second, max(away, first));
			first = min(first, away);
		}
	}
	return (second - first) * 0.5 * SHARD;
}

void vertex() {
	spot = VERTEX.xy;
	eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xy;
}

void fragment() {
	vec2 p = (floor(spot * PIXELS) + 0.5) / PIXELS;
	// dust: how near the frame is, more of it at the bottom of each pane
	float wide = pane.x / pane.z;
	float across = min(mod(p.x, wide), wide - mod(p.x, wide));
	float above = p.y > pane.w ? p.y - pane.w : p.y;
	float below = p.y > pane.w ? pane.y - p.y : pane.w - p.y;
	float near = exp(-across / 0.045) + exp(-above / 0.075) + 0.7 * exp(-below / 0.04);
	float dirt = clamp(floor((near * 0.9 + (lumps(p * 9.0) - 0.5) * 0.7 * min(near * 3.0, 1.0)) * 3.0) / 3.0, 0.0, 1.0) * dust_strength;
	// tint: hides most of what is behind, in broad calm patches a little thinner or thicker
	float patches = lumps(p * vec2(2.6, 1.7)) * 0.65 + lumps(p * vec2(7.0, 3.5) + 17.0) * 0.35;
	float cover = clamp(film_strength + (floor(patches * 5.0 + 0.5) / 5.0 - 0.5) * 0.16, 0.0, 1.0);
	// reflection: one broad and one thin slanted stripe
	float slant = fract((p.x + p.y * 0.55 - dot(eye, vec2(0.45, 0.25))) / 2.3);
	float shine = (slant > 0.30 && slant < 0.37) || (slant > 0.39 && slant < 0.405) ? glare_strength : 0.0;
	float side = pow(1.0 - abs(dot(NORMAL, VIEW)), 3.0);
	side = floor(side * 5.0) / 5.0 * 0.6;
	// laid over one another: tint, mirror image, dust, glare
	float a = cover;
	vec3 c = film * a;
	c = c * (1.0 - side) + room * side;
	a = a * (1.0 - side) + side;
	c = c * (1.0 - dirt) + dust * dirt;
	a = a * (1.0 - dirt) + dirt;
	c = c * (1.0 - shine) + glare * shine;
	a = a * (1.0 - shine) + shine;
	// cracks: COLOR.g says how near a hole this is. They thin out away from it
	if (COLOR.g > 0.0 && to_crack((floor(spot * PIXELS * 2.0) + 0.5) / (PIXELS * 2.0)) < 0.0042 * smoothstep(0.0, 0.7, COLOR.g)) {
		float strong = COLOR.g > 0.4 ? 0.5 : 0.3;
		c = mix(c, crack, strong);
		a = mix(a, 1.0, strong);
	}
	ALBEDO = c / max(a, 0.001);
	ALPHA = a;
}

shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// Every puff of smoke and dust: one flat picture each that faces the viewer, drawn in coarse pixels and a few flat
// shades. How see-through it is follows the same formula the game uses to decide who can see whom.
// The core packs a puff into its instance: the free room around it (first two columns), size, turn and thickness.

uniform sampler2D depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D lumps : filter_linear, repeat_enable; // soft noise that repeats
uniform float grain = 15.0; // picture pixels per meter
uniform float soft_edge = 0.25; // meters over which a puff fades where it meets a wall

const int LIVE = 8;
uniform int live_count = 0; // gun flashes and flashlights near the smoke
uniform vec4 live_at[LIVE]; // place, reach
uniform vec4 live_color[LIVE]; // color, falloff
uniform vec4 live_way[LIVE]; // direction, cosine of the edge of the beam; -1 shines all around
uniform float gun_glow = 1.15; // how much brighter gun smoke is than other smoke in the same light
uniform vec3 tints[8]; // smoke, gun smoke, then dust by wall material

varying flat vec3 low;
varying flat vec3 high;
varying flat vec4 state; // radius, thickness, seed, age 0..1
varying flat vec4 look; // which way is up in the noise, picture pixels across, how ragged
varying flat vec2 depth_fade; // view depth and fade near the camera
varying vec3 at;

void vertex() {
	vec3 middle = MODEL_MATRIX[3].xyz;
	low = MODEL_MATRIX[0].xyz;
	high = MODEL_MATRIX[1].xyz;
	state = vec4(MODEL_MATRIX[2].x, MODEL_MATRIX[2].z, INSTANCE_CUSTOM.x, INSTANCE_CUSTOM.y);
	float turn = MODEL_MATRIX[2].y;
	vec3 right = INV_VIEW_MATRIX[0].xyz, up = INV_VIEW_MATRIX[1].xyz;
	vec2 corner = VERTEX.xy * 2.0 * state.x;
	at = middle + right * corner.x + up * corner.y;
	POSITION = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(at, 1.0));
	float mine = -(VIEW_MATRIX * vec4(middle, 1.0)).z;
	depth_fade = vec2(mine, smoothstep(0.1, 0.5, mine / max(state.x, 0.3)));
	// light from flashes and flashlights, once per puff
	vec3 sum = vec3(0.0);
	for (int i = 0; i < live_count; i++) {
		vec3 way = middle - live_at[i].xyz;
		float far = length(way);
		float near = clamp(1.0 - far / live_at[i].w, 0.0, 1.0);
		float beam = live_way[i].w < -0.5 ? 1.0 : smoothstep(live_way[i].w - 0.12, live_way[i].w + 0.05, dot(way / max(far, 0.01), live_way[i].xyz));
		sum += live_color[i].rgb * pow(near, 1.0 + live_color[i].a) * beam;
	}
	vec3 tint = tints[int(INSTANCE_CUSTOM.z + 0.5)];
	// the middle of a cloud gets less light, and no two puffs are quite alike
	bool gun = int(INSTANCE_CUSTOM.z + 0.5) == 1; // pale and thin: light goes right through it
	COLOR.rgb = tint * (COLOR.rgb * mix(gun ? 0.75 : 0.45, 1.0, INSTANCE_CUSTOM.w) * (gun ? gun_glow : 1.0) + sum) * (0.88 + 0.22 * fract(INSTANCE_CUSTOM.x * 17.0));
	// Picture pixels keep their size in meters, until one would fill more than a few pixels of the image up close. Then
	// they halve, and again, so they never swim.
	float pixel = state.x * VIEWPORT_SIZE.y * PROJECTION_MATRIX[1][1] / max(length(middle - INV_VIEW_MATRIX[3].xyz), 0.4) / 6.0;
	float across = max(6.0, floor(state.x * 2.0 * grain));
	across *= exp2(ceil(max(0.0, log2(abs(pixel) / across))));
	look = vec4(sin(turn), cos(turn), across, gun ? 2.6 : 1.5);
	UV = VERTEX.xy + 0.5;
}

void fragment() {
	float across = look.z;
	vec2 p = (floor(UV * across) + 0.5) / across - 0.5; // -0.5 .. 0.5
	float inside = 1.0 - dot(p, p) * 4.0;
	if (inside <= 0.0) discard;
	// Never through a wall: only the free room around the puff. From inside that room the walls themselves hide the
	// rest, so there it may reach a little past them and shows no straight edge.
	vec3 eye = INV_VIEW_MATRIX[3].xyz;
	vec3 past_low = step(eye, low), past_high = step(high, eye);
	vec3 room = smoothstep(mix(vec3(-0.6), vec3(0.0), past_low), mix(vec3(-0.15), vec3(0.25), past_low), at - low)
			* smoothstep(mix(vec3(-0.6), vec3(0.0), past_high), mix(vec3(-0.15), vec3(0.25), past_high), high - at);
	float shown = room.x * room.y * room.z * depth_fade.y;
	// What can't be seen stops here: many puffs lie over each other, and much of each is too thin for even the first shade.
	if (shown < 0.004 || state.y * min(inside * 1.15 + look.w * 0.5, 1.35) * inside * 1.4 < 0.074) discard;
	vec2 q = mat2(vec2(look.y, look.x), vec2(-look.x, look.y)) * p; // the noise turns with the puff
	float big = texture(lumps, q * 0.42 + state.z).r;
	float fine = texture(lumps, q * 1.1 - state.z * 3.0 + state.w * 0.15).r;
	float body = clamp(inside * 1.15 + (big * 0.65 + fine * 0.35 - 0.5) * look.w, 0.0, 1.35);
	// no hard line where it meets something
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, textureLod(depth, SCREEN_UV, 0.0).r, 1.0);
	float gap = clamp((-behind.z / behind.w - depth_fade.x) / min(soft_edge, state.x) + 0.5, 0.0, 1.0);
	float solid = 1.0 - exp(-state.y * body * inside * 1.4);
	solid = floor(solid * 7.0 + 0.5) / 7.0;
	if (solid <= 0.0) discard;
	ALPHA = solid * shown * gap;
	// lit from above, with dark folds between the lumps
	float above = texture(lumps, (q + vec2(-look.x, look.y) * 0.09) * 0.42 + state.z).r;
	float shade = 0.5 + p.y * 0.8 + (big - above) * 2.4 + (fine - 0.5) * 0.35;
	// Billows that all puffs share, so they don't average out where many lie over each other.
	vec2 off = (UV - 0.5 - p) * 2.0 * state.x;
	vec3 spot = at - INV_VIEW_MATRIX[0].xyz * off.x - INV_VIEW_MATRIX[1].xyz * off.y; // the middle of this picture pixel
	float billow = texture(lumps, vec2(spot.x + spot.z * 0.6, spot.y - TIME * 0.05) * 0.16).r - texture(lumps, vec2(spot.x + spot.z * 0.6, spot.y + 0.35 - TIME * 0.05) * 0.16).r;
	shade = clamp(shade + billow * 2.2, 0.0, 1.0);
	ALBEDO = COLOR.rgb * (0.5 + 0.58 * floor(shade * 6.0 + 0.5) / 6.0);
}

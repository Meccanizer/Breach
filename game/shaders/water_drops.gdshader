shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// Drops that jump from one spot again and again, and the rings they make where they land. All of it is worked out here.
// Cards in the mesh: UV2.x is the number of a drop from 0 to 1, or -1 for the rings, which lie flat.

uniform float line = 0.0028; // height of one picture pixel at 1 m

instance uniform vec3 jet = vec3(0.0, 0.7, 0.0); // meters per second, in the world
instance uniform float spread = 0.3; // meters per second to all sides
instance uniform float fall = 0.0; // meters to where they land
instance uniform float wide = 0.04; // of the rings, to one side; 0 for none
instance uniform float swirl = 0.0; // 1: the water turns, as in a flushed toilet
instance uniform float share = 1.0; // of the drops
instance uniform float big = 1.0; // how large they are
instance uniform float strength = 1.0;
instance uniform vec3 around = vec3(0.5); // the light there

varying flat float number;
varying flat float seed;

float dice(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	number = UV2.x;
	vec3 at = MODEL_MATRIX[3].xyz;
	if (number < 0.0) {
		// the rings follow where the middle of the jet lands
		float time = (jet.y + sqrt(jet.y * jet.y + 19.6 * fall)) / 9.8;
		at += vec3(jet.x, 0.0, jet.z) * strength * time + vec3(VERTEX.x * wide * 2.0, 0.004 - fall, VERTEX.y * wide * 2.0);
		seed = 0.0;
	} else {
		float rate = 1.0 + 0.5 * dice(vec2(number, 1.0));
		float turn = TIME * rate * 1.6 + number * 17.0;
		seed = dice(vec2(number, floor(turn)));
		vec3 speed = jet * (0.65 + 0.45 * seed) * strength;
		float angle = seed * 40.0;
		speed.xz += vec2(cos(angle), sin(angle)) * spread * dice(vec2(seed, 5.0));
		float time = (speed.y + sqrt(speed.y * speed.y + 19.6 * fall)) / 9.8;
		float age = fract(turn) / (rate * 1.6);
		at += speed * age - vec3(0.0, 4.9 * age * age, 0.0);
		float size = max((0.004 + 0.005 * dice(vec2(seed, 2.0))) * big, line * length(INV_VIEW_MATRIX[3].xyz - at));
		if (age > time || number > share * strength) size = 0.0;
		at += normalize(INV_VIEW_MATRIX[0].xyz) * VERTEX.x * size + normalize(INV_VIEW_MATRIX[1].xyz) * VERTEX.y * size * (big > 1.0 ? 2.2 : 1.5);
	}
	POSITION = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(at, 1.0));
}

void fragment() {
	vec3 tone = seed > 0.6 ? vec3(1.05, 1.12, 1.12) : vec3(0.66, 0.77, 0.80);
	ALPHA = 0.85;
	if (number < 0.0) {
		float cells = clamp(floor(wide * 2.0 / 0.006), 8.0, 64.0);
		vec2 p = (floor(UV * cells) + 0.5) / cells * 2.0 - 1.0;
		float away = length(p);
		if (away > 1.0 || wide <= 0.0) discard;
		float ring = sin(away * 14.0 - floor(TIME * 12.0) / 12.0 * 11.0);
		if (swirl > 0.0) ring = sin(atan(p.y, p.x) * 3.0 + away * 9.0 + floor(TIME * 12.0) / 12.0 * 10.0);
		tone = ring > 0.35 ? vec3(0.95, 1.02, 1.02) : vec3(0.55, 0.66, 0.70);
		ALPHA = (ring > 0.35 ? 0.42 : 0.16) * strength * (away > 0.7 ? 0.5 : 1.0);
	}
	ALBEDO = tone * (around + 0.05);
}

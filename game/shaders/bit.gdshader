shader_type spatial;
render_mode cull_disabled, skip_vertex_transform, specular_disabled;
// Small loose pieces as flat pictures that face the viewer: grit, sparks, splinters, flakes, embers, glass and chunks.
// The core moves them. An instance holds {size, height, turn} (column 0), speed (column 1), color (column 2), its place
// (column 3), the light on it and how much of it is left (color), and {kind, +0.5 when it lies}, material, seed, age.

uniform sampler2D pictures : filter_nearest, repeat_disable;
uniform float line = 0.0056; // height of one picture pixel at 1 m, so nothing gets thinner than that
uniform float grain = 130.0; // picture pixels per meter
uniform float flat_by_look[7];

const float GRIT = 0.0, SPARK = 1.0, SPLINTER = 2.0, FLAKE = 3.0, EMBER = 4.0, GLINT = 5.0, CHUNK = 6.0;
const float CHUNKS = 5.0, COLUMNS = 8.0, ROWS = 7.0;
const float STEPS = 11.0; // as in pixel_lit

varying flat vec4 state; // kind, age 0..1, seed, turn
varying flat vec3 picture; // column and row, and how many pixels across
varying flat vec3 tone;
varying flat vec3 around;

void vertex() {
	float kind = floor(INSTANCE_CUSTOM.x), look = INSTANCE_CUSTOM.y, seed = INSTANCE_CUSTOM.z;
	bool lies = fract(INSTANCE_CUSTOM.x) > 0.25;
	vec3 at = MODEL_MATRIX[3].xyz, going = MODEL_MATRIX[1].xyz;
	float size = MODEL_MATRIX[0].x * max(COLOR.a, 0.02), turn = MODEL_MATRIX[0].z;
	state = vec4(kind, INSTANCE_CUSTOM.w, seed, turn);
	tone = MODEL_MATRIX[2].xyz;
	around = COLOR.rgb;
	vec3 right = INV_VIEW_MATRIX[0].xyz, up = INV_VIEW_MATRIX[1].xyz, back = INV_VIEW_MATRIX[2].xyz;
	float thin = line * length(at - INV_VIEW_MATRIX[3].xyz); // one picture pixel
	vec2 half_size = vec2(max(size, thin)) * 0.5;
	// turned in the picture, in steps, so its pixels don't swim
	float roll = lies ? (fract(seed * 7.0) - 0.5) * 0.3 + (fract(seed * 13.0) > 0.5 ? PI : 0.0) : floor(turn / TAU * 24.0) / 24.0 * TAU;
	float flat_now = 1.0;
	if (kind == SPARK) {
		// a streak along its way across the screen
		vec2 way = vec2(dot(going, right), dot(going, up));
		float fast = length(way);
		roll = fast > 0.05 ? atan(-way.x, way.y) : 0.0;
		half_size.y = max(half_size.y, min(fast * 0.016, 0.14));
	} else if (kind == FLAKE || kind == CHUNK || kind == GLINT) {
		float low = kind == CHUNK ? flat_by_look[int(look + 0.5)] : 0.2;
		if (lies) flat_now = mix(low, 1.0, abs(back.y)); // what lies flat is seen whole only from above
		else if (kind != CHUNK || low < 0.5) flat_now = max(low, abs(cos(turn * 0.8 + seed * 30.0))); // it tumbles
	} else if (kind == SPLINTER) {
		half_size = max(half_size, vec2(thin * 2.5));
	}
	UV = vec2(VERTEX.x + 0.5, 0.5 - VERTEX.y);
	vec2 corner = VERTEX.xy * 2.0 * half_size;
	corner = vec2(corner.x * cos(roll) - corner.y * sin(roll), corner.x * sin(roll) + corner.y * cos(roll));
	corner.y *= flat_now;
	at += right * corner.x + up * corner.y;
	VERTEX = (VIEW_MATRIX * vec4(at, 1.0)).xyz;
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 0.7, 0.0, 0.0)).xyz + vec3(0.0, 0.0, 1.0));
	float column = kind == CHUNK || kind == GLINT ? floor(fract(seed * 11.0) * CHUNKS) : kind == SPLINTER ? CHUNKS + floor(fract(seed * 11.0) * 2.0) : CHUNKS + 2.0;
	float across = clamp(floor(half_size.x * 2.0 * grain * 0.5) * 2.0 + 1.0, kind == SPLINTER ? 7.0 : 3.0, 15.0); // odd, so the middle is always met
	picture = vec3(column, look, across);
}

float stepped(float light) {
	return pow(floor(pow(max(light, 0.0), 1.0 / 2.2) * STEPS + 0.5) / STEPS, 2.2);
}

vec3 stepped_color(vec3 light) {
	float most = max(light.r, max(light.g, light.b));
	return most > 0.00001 ? light * (stepped(most) / most) : vec3(0.0);
}

// White hot to dull red in flat steps, as in particle.gdshader.
vec3 heat(float h) {
	h = floor(clamp(h, 0.0, 0.999) * 6.0);
	if (h > 4.5) return vec3(1.6, 1.5, 1.1);
	if (h > 3.5) return vec3(1.5, 1.15, 0.45);
	if (h > 2.5) return vec3(1.25, 0.62, 0.14);
	if (h > 1.5) return vec3(0.75, 0.22, 0.05);
	if (h > 0.5) return vec3(0.26, 0.08, 0.04);
	return vec3(0.07, 0.05, 0.05);
}

void fragment() {
	float kind = state.x, part = state.y, seed = state.z;
	ROUGHNESS = 1.0;
	if (kind == SPARK || kind == EMBER) {
		float flicker = kind == EMBER ? 0.12 * sin(part * 40.0 + seed * 90.0) : 0.0;
		ALBEDO = vec3(0.0);
		EMISSION = heat(tone.x * (1.0 - part * part) + flicker) * 1.3;
	} else {
		vec3 color = tone;
		if (kind != GRIT) {
			vec2 p = (floor(UV * picture.z) + 0.5) / picture.z;
			vec2 texel = textureLod(pictures, (picture.xy + p) / vec2(COLUMNS, ROWS), 0.0).ra;
			if (texel.y < 0.5) discard;
			color *= texel.x * 1.5;
		}
		if (kind == GLINT) color *= 0.8 + 1.6 * step(0.86, fract(state.w * 0.7 + seed * 13.0)); // turning glass catches the light
		ALBEDO = color;
		EMISSION = color * stepped_color(around);
	}
}

void light() {
	float facing = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	DIFFUSE_LIGHT += stepped_color(LIGHT_COLOR / PI * ATTENUATION * facing);
}

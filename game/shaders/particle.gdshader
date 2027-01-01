shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// Small retro bits that nothing is in the way of: blood drops, mist, and the fireball of an explosion. Only for show.
// Whatever is solid flies in the core, see bit.gdshader.
// Each one's whole flight is worked out here from how it started, so hundreds cost the game nothing while they fly.
// Its instance holds: start (column 3), speed (column 0), {size, life, floor height} (column 1), {pull, air, seed} (column 2).

uniform float now = 0.0; // seconds
uniform float line = 0.0056; // height of one picture pixel at 1 m, so nothing gets thinner than that
uniform sampler2D lumps : filter_linear, repeat_enable;

const float PLAIN = 0.0, SPARK = 1.0, SPLINTER = 2.0, FLAKE = 3.0, EMBER = 4.0, FIRE = 5.0, GLINT = 6.0, DROP = 7.0, MIST = 8.0;

varying flat vec4 state; // kind, age 0..1, seed, heat
varying flat float across;

void vertex() {
	vec3 start = MODEL_MATRIX[3].xyz, speed = MODEL_MATRIX[0].xyz;
	float size = MODEL_MATRIX[1].x, life = MODEL_MATRIX[1].y, ground = MODEL_MATRIX[1].z;
	float pull = MODEL_MATRIX[2].x, air = MODEL_MATRIX[2].y, seed = MODEL_MATRIX[2].z;
	float kind = INSTANCE_CUSTOM.x, age = now - INSTANCE_CUSTOM.y;
	float part = age / life;
	state = vec4(kind, part, seed, INSTANCE_CUSTOM.z);

	// slowed by the air, pulled down, then lying on the ground
	float slow = (1.0 - exp(-air * age)) / air;
	vec3 fall = vec3(0.0, -pull * (age - slow) / air, 0.0);
	vec3 at = start + speed * slow + fall;
	vec3 going = speed * exp(-air * age) + vec3(0.0, -pull * slow, 0.0);
	if (kind == FLAKE) at.xz += vec2(sin(age * 5.0 + seed * 40.0), cos(age * 4.3 + seed * 70.0)) * 0.05 * min(age, 1.0);
	if (kind == EMBER) at += vec3(sin(age * 3.1 + seed * 50.0), 0.0, cos(age * 2.7 + seed * 90.0)) * 0.12 * min(age, 1.5);
	bool lies = at.y < ground + size * 0.5 && kind != FIRE && kind != MIST;
	if (lies) {
		at.y = ground + size * 0.5;
		going = vec3(0.0);
	}

	vec3 right = INV_VIEW_MATRIX[0].xyz, up = INV_VIEW_MATRIX[1].xyz;
	vec3 eye = INV_VIEW_MATRIX[3].xyz;
	float thin = line * length(at - eye); // one picture pixel
	vec2 half_size = vec2(max(size, thin)) * 0.5;
	if (kind == SPARK || kind == DROP && !lies) {
		// a streak along its way across the screen
		vec2 way = vec2(dot(going, right), dot(going, up));
		float fast = length(way);
		vec2 y = fast > 0.05 ? way / fast : vec2(0.0, 1.0);
		vec3 along = right * y.x + up * y.y;
		right = right * y.y - up * y.x;
		up = along;
		half_size.y = max(half_size.y, min(fast * (kind == DROP ? 0.009 : 0.018), kind == DROP ? 0.05 : 0.14));
	} else if (kind == SPLINTER) {
		float turn = lies ? 1.5 + sin(seed * 60.0) * 0.12 : seed * 40.0 + age * (seed - 0.5) * 34.0;
		vec3 along = right * cos(turn) + up * sin(turn);
		right = up * cos(turn) - right * sin(turn);
		up = along;
		half_size *= vec2(0.6, 2.4 + seed * 2.0);
		half_size.x = max(half_size.x, thin * 0.5);
	} else if (kind == FLAKE) {
		half_size.y *= lies ? 0.4 : 0.25 + 0.75 * abs(sin(age * 7.0 + seed * 30.0));
	} else if (kind == FIRE || kind == MIST) {
		half_size *= 0.45 + 0.75 * (1.0 - pow(1.0 - clamp(part, 0.0, 1.0), 3.0));
	} else {
		half_size *= part > 0.8 ? 0.7 : 1.0;
	}
	across = max(5.0, floor(half_size.x * 2.0 * 17.0));
	bool shown = age >= 0.0 && part < 1.0;
	at += (right * VERTEX.x * half_size.x + up * VERTEX.y * half_size.y) * 2.0;
	POSITION = shown ? PROJECTION_MATRIX * (VIEW_MATRIX * vec4(at, 1.0)) : vec4(2.0, 2.0, 2.0, 1.0);
	UV = VERTEX.xy + 0.5;
}

// White hot to dull red in five flat steps.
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
	ALPHA = 1.0;
	if (kind == FIRE) {
		vec2 p = (floor(UV * across) + 0.5) / across - 0.5;
		float inside = 1.0 - dot(p, p) * 4.0;
		float curl = texture(lumps, p * 0.55 + vec2(seed * 7.0, seed * 3.0 + part * 0.25)).r * 0.65 + texture(lumps, p * 1.4 - seed * 5.0 - vec2(0.0, part * 0.5)).r * 0.35;
		float body = inside * 1.25 + (curl - 0.5) * 1.6 - part * 0.95;
		if (body < 0.12) discard;
		ALBEDO = heat(body * 0.85 + 0.42 - part * 0.95);
		ALPHA = part > 0.55 ? floor((1.0 - part) / 0.45 * 4.0 + 0.5) / 4.0 : 1.0;
	} else if (kind == MIST) {
		float fine = across * 2.0;
		vec2 p = (floor(UV * fine) + 0.5) / fine - 0.5;
		float curl = texture(lumps, p * 1.1 + vec2(seed * 7.0, seed * 3.0)).r * 0.6 + texture(lumps, p * 2.9 - seed * 5.0).r * 0.4;
		if (1.0 - dot(p, p) * 4.4 + (curl - 0.5) * 3.2 - part * 1.1 < 0.35) discard; // torn, not round
		ALBEDO = COLOR.rgb;
		ALPHA = part > 0.6 ? 0.3 : part > 0.3 ? 0.5 : 0.75;
	} else if (kind == SPARK || kind == EMBER) {
		float flicker = kind == EMBER ? 0.12 * sin(part * 40.0 + seed * 90.0) : 0.0;
		ALBEDO = heat(state.w * (1.0 - part * part) + flicker) * 1.3;
	} else {
		ALBEDO = COLOR.rgb;
		if (kind == GLINT) ALBEDO *= 0.7 + 1.6 * step(0.86, fract(part * 9.0 + seed * 13.0)); // turning glass catches the light
		if (part > 0.85) ALPHA = 0.5;
	}
}

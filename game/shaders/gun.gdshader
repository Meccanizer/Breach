shader_type spatial;
render_mode cull_disabled;

// Guns, in the hands, on others and on the floor. They are seen from so near that they get smooth light at the full sharpness
// of the screen: no texels, steps or dither here. The light itself is the same as everybody else's, from the lamps and "around".
// Steel, plastic, wood and brass each have their own color and way to shine. See gun_look.gd.

uniform sampler2D picture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D surface : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable; // for what is not of the gun itself
uniform sampler2D kinds : hint_default_transparent, filter_linear_mipmap_anisotropic, repeat_enable; // from tools/gun_kinds.py
uniform mat3 upright = mat3(1.0); // turns the mesh so that the muzzle is at -z and up is y, for the grain of the wood

// the same names as in pixel_lit.gdshaderinc, because the same scripts set them
instance uniform float marked = 0.0;
instance uniform vec3 around = vec3(0.0);
instance uniform vec3 around_way = vec3(0.0, 0.33, 0.0);

const float LEAST_LEAN = 0.35;
const float BEHIND = 0.0015; // meters, see pixel_lit.gdshaderinc

varying vec3 place; // on the gun, in meters
varying vec3 gloss; // what it mirrors when seen straight on

float dice(vec2 p) {
	p = fract(p * vec2(0.1031, 0.1030));
	p += dot(p, p.yx + 33.33);
	return fract((p.x + p.y) * p.x);
}

float lumps(vec2 p) {
	vec2 cell = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(dice(cell), dice(cell + vec2(1.0, 0.0)), f.x), mix(dice(cell + vec2(0.0, 1.0)), dice(cell + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	place = upright * VERTEX;
	// a face that looks away steps back a little, so that it never flickers through the one in front
	vec3 seen = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	mat3 turn = mat3(MODELVIEW_MATRIX);
	if (dot(turn * NORMAL, seen) > 0.0) {
		VERTEX += normalize(seen) * turn * BEHIND;
	}
}

void fragment() {
	vec3 own = texture(picture, UV).rgb;
	vec4 found = texture(kinds, UV);
	float edge = max(found.b * 2.0 - 1.01, 0.0), corner = max(0.99 - found.b * 2.0, 0.0);
	edge *= edge; // thin, and soft to its sides
	float brass = min(found.r, found.g);
	float plastic = found.r - brass, wood = found.g - brass;
	float steel = max(1.0 - brass - plastic - wood, 0.0);
	// The picture has only a few flat tones. A smaller copy of it gives soft wear and stains instead of hard patches.
	float tone = clamp((sqrt(dot(texture(picture, UV, 2.0).rgb, vec3(0.3, 0.6, 0.1))) - 0.22) * 8.0, -1.0, 1.0);

	vec3 color = vec3(0.021, 0.0225, 0.026) * (1.0 + 0.25 * tone) * steel + vec3(0.016, 0.016, 0.0155) * (1.0 + 0.15 * tone) * plastic + vec3(0.13, 0.075, 0.022) * brass;
	gloss = vec3(0.050, 0.053, 0.059) * steel + vec3(0.022) * plastic + vec3(0.60, 0.42, 0.18) * brass;
	float rough = (0.40 - 0.06 * tone) * steel + 0.60 * plastic + 0.30 * brass;
	if (wood > 0.0) { // oiled: long soft fibers, gone before they get finer than the screen
		vec2 along = vec2(place.z * 16.0, (place.y + 0.9 * place.x) * 260.0 + 2.5 * sin(place.z * 21.0));
		float clear = 1.0 - smoothstep(0.25, 0.7, fwidth(along.y));
		float grain = (lumps(along) * 0.5 + lumps(along * vec2(1.7, 0.31) + 9.0) * 0.5 - 0.5) * clear;
		grain += (lumps(along * vec2(0.8, 3.1) + 4.0) - 0.5) * 0.45 * (1.0 - smoothstep(0.25, 0.7, fwidth(along.y) * 3.1));
		color += mix(vec3(0.016, 0.0065, 0.003), vec3(0.082, 0.034, 0.0135), clamp(0.5 + 1.3 * grain + 0.1 * tone, 0.0, 1.0)) * wood;
		gloss += vec3(0.04) * wood;
		rough += (0.52 - 0.10 * grain) * wood;
	}
	// rubbed to bare metal along the edges, only paler on the rest
	color += (vec3(0.014) * steel + vec3(0.006) * plastic + vec3(0.030, 0.015, 0.007) * wood) * edge;
	gloss += vec3(0.035) * steel * edge;
	float open = 1.0 - 0.45 * corner;

	if (found.a < 1.0) { // the torch and other older parts
		vec3 sort = texture(surface, UV).rgb;
		color = mix(own, color, found.a);
		gloss = mix(mix(vec3(0.04), own, sort.b), gloss, found.a);
		rough = mix(sort.g, rough, found.a);
		open = mix(sort.r, open, found.a);
	}
	// What bends within one screen pixel shines duller, or its highlights would glitter in motion.
	vec3 bend_x = dFdx(NORMAL), bend_y = dFdy(NORMAL);
	float wide = clamp(rough * rough, 0.02, 1.0);
	wide = sqrt(min(wide * wide + min(0.5 * (dot(bend_x, bend_x) + dot(bend_y, bend_y)), 0.18), 1.0));
	rough = sqrt(wide);

	ALBEDO = color;
	ROUGHNESS = rough;
	SPECULAR = 0.0; // the sky must not show in a gun indoors; see below and light()
	METALLIC = 0.0;
	AO = open;

	// Light from all sides. Bright places are held back, or black steel turns pale gray outdoors.
	vec3 light = around / (1.0 + 0.45 * max(around.r, max(around.g, around.b)));
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	EMISSION = color * open * light * max(LEAST_LEAN, 1.0 + dot(n, around_way));
	// The room in the metal: a dark floor, brighter walls, a bright ceiling, and more from where the light comes. The duller, the softer.
	vec3 back = normalize((INV_VIEW_MATRIX * vec4(reflect(-VIEW, NORMAL), 0.0)).xyz);
	float soft = 0.25 + 0.75 * rough;
	float room = mix(0.22, 1.0, smoothstep(-soft, soft, back.y)) * max(0.3, 1.0 + 1.3 * dot(back, around_way)) + 0.9 * (1.0 - rough) * smoothstep(0.75 - soft, 0.75 + soft, back.y);
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	vec3 mirrored = gloss + (max(vec3(1.0 - rough), gloss) - gloss) * pow(1.0 - facing, 5.0) * 0.6;
	EMISSION += mirrored * open * light * room;

	if (marked > 0.0) {
		EMISSION += (color + 0.2) * vec3(1.0, 0.92, 0.74) * marked * (0.13 + 0.3 * (1.0 - facing) * (1.0 - facing));
	}
}

void light() {
	float facing = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	if (facing > 0.0) {
		vec3 arriving = LIGHT_COLOR / PI * ATTENUATION * facing;
		DIFFUSE_LIGHT += arriving;
		// the usual highlight of a rough surface (GGX)
		vec3 half_way = normalize(LIGHT + VIEW);
		float a = ROUGHNESS * ROUGHNESS;
		float seen = clamp(dot(NORMAL, VIEW), 0.001, 1.0);
		float nh = clamp(dot(NORMAL, half_way), 0.0, 1.0);
		float d = nh * nh * (a * a - 1.0) + 1.0;
		float shade = 0.5 / mix(2.0 * facing * seen, facing + seen, a);
		vec3 mirrored = gloss + (1.0 - gloss) * pow(1.0 - clamp(dot(LIGHT, half_way), 0.0, 1.0), 5.0);
		SPECULAR_LIGHT += arriving * mirrored * min(a * a / (d * d) * shade, 12.0) * SPECULAR_AMOUNT * (LIGHT_IS_DIRECTIONAL ? 0.4 : 1.0);
	}
}

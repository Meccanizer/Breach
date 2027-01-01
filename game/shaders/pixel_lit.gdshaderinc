render_mode cull_disabled;

// Pixel-art lighting: every block of 2 x 2 texture pixels gets one flat light value, in gentle steps.
// Works the same for baked light, flashlights, gun flashes and their shadows.

uniform sampler2D picture : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D bumps : hint_normal, filter_nearest_mipmap, repeat_enable;
uniform float bump_strength = 1.0;
uniform vec2 repeat_per_meter = vec2(1.0);
uniform vec3 tint : source_color = vec3(1.0);
uniform float roughness : hint_range(0.0, 1.0) = 0.85;
uniform float shine : hint_range(0.0, 1.0) = 0.25;
uniform float metal : hint_range(0.0, 1.0) = 0.0;
#ifdef SURFACE_MAP
// red: how open the spot is to light, green: roughness, blue: metal
uniform sampler2D surface : hint_default_white, filter_nearest_mipmap, repeat_enable;
uniform sampler2D wounds : hint_default_black, filter_nearest, repeat_disable; // where somebody bleeds, painted by AvatarBody
#endif
#ifdef TWO_FACES
// The other side of a breakable wall: the next room's wallpaper, the facade, or the ceiling below a floor.
uniform sampler2D back_picture : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D back_bumps : hint_normal, filter_nearest_mipmap, repeat_enable;
uniform float back_bump_strength = 1.0;
uniform vec2 back_repeat_per_meter = vec2(1.0);
uniform vec3 back_tint : source_color = vec3(1.0);
uniform float back_roughness : hint_range(0.0, 1.0) = 0.85;
uniform float back_shine : hint_range(0.0, 1.0) = 0.25;
varying flat float behind; // 1 on the back
#define OF_FACE(front, back) (behind > 0.5 ? back : front)
#else
#define OF_FACE(front, back) front
#endif

// What lies under the outer layer. Breakable walls say in their vertex color how damaged a spot is:
// red 1 is clean and 0 black with soot, green 1 means the outer layer is gone.
uniform bool has_core = false;
uniform sampler2D core_picture : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D core_bumps : hint_normal, filter_nearest_mipmap, repeat_enable;
uniform vec2 core_repeat_per_meter = vec2(1.0);
uniform vec3 core_tint : source_color = vec3(1.0);
uniform vec3 torn_color : source_color = vec3(0.8); // the torn edge of the outer layer: paper fibers, chipped paint
uniform float torn_width = 0.12;

// Filled in by baked_light.gd when the scene starts. A slice below zero means "not in the bake".
uniform sampler2DArray baked : filter_linear, repeat_disable;
uniform bool use_baked = false; // must stay off while baking, or surfaces would glow into the bake
instance uniform vec4 baked_rect = vec4(0.0);
instance uniform float baked_slice = -1.0;
instance uniform bool panel_edges = false;
instance uniform float marked = 0.0; // 1 or more when somebody can use it right now, from use_hint.gd
instance uniform vec3 around = vec3(0.0); // light from all sides, for loose things that no bake covers
instance uniform vec3 around_way = vec3(0.0, 0.33, 0.0); // where most of it comes from, longer when it leans more

const float LEAST_LEAN = 0.35; // share of the average baked light that reaches every side
const float BLOCK = 2.0;    // texture pixels per light pixel, across and down
const float STEPS = 11.0;   // shades from black to full light
const float DITHER = 0.38;  // how far a step's edge softens, in the picture's own smallest pixels, never in light blocks
const float BAYER[16] = float[](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);

#ifdef SUPPORT_MASK
uniform int support_plane = 0; // 0: none, 1: local XY, 2: local XZ
uniform sampler2D support_map : filter_nearest, repeat_disable;
uniform vec4 support_rect;
varying vec2 support_at;
#endif
varying vec2 pixel; // which light pixel this is

float dither_at(vec4 spot) {
	ivec2 p = ivec2(mod(spot.xy, 4.0));
	return (BAYER[p.y * 4 + p.x] / 16.0 - 0.47) * DITHER;
}

// Steps are even to the eye, not in energy, so dark areas keep as many as bright ones.
float stepped(float light, vec4 spot) {
	float seen = pow(max(light, 0.0), 1.0 / 2.2) * STEPS;
	return pow(max(floor(seen + dither_at(spot) + 0.5), 0.0) / STEPS, 2.2);
}

vec3 stepped_color(vec3 light, vec4 spot) {
	float most = max(light.r, max(light.g, light.b));
	return most > 0.00001 ? light * (stepped(most, spot) / most) : vec3(0.0);
}

vec3 baked_light_at(vec2 uv2, vec3 n) {
	vec2 at = uv2 * baked_rect.zw + baked_rect.xy;
	// Godot stores four textures per slice: average light and directional y, z and x.
	float slice = baked_slice * 4.0;
	vec3 average = textureLod(baked, vec3(at, slice), 0.0).rgb;
	vec3 lean_y = textureLod(baked, vec3(at, slice + 1.0), 0.0).rgb * 2.0 - 1.0;
	vec3 lean_z = textureLod(baked, vec3(at, slice + 2.0), 0.0).rgb * 2.0 - 1.0;
	vec3 lean_x = textureLod(baked, vec3(at, slice + 3.0), 0.0).rgb * 2.0 - 1.0;
	vec3 light = average * (1.0 + 4.0 * (lean_y * n.y + lean_z * n.z + lean_x * n.x));
	return max(light, average * LEAST_LEAN);
}

float dice(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float lumps(vec2 p) {
	vec2 cell = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(dice(cell), dice(cell + vec2(1.0, 0.0)), f.x), mix(dice(cell + vec2(0.0, 1.0)), dice(cell + vec2(1.0, 1.0)), f.x), f.y);
}

#ifdef SURFACE_MAP
const float BEHIND = 0.0015; // meters

// Thin boards, sheets and the insides of cabinets are two faces back to back in one plane, and no face is culled. The one that
// looks away steps back a little, straight away from the eye, so it stays where it was on the screen and never flickers through the other.
vec3 behind_its_front(vec3 place, vec3 normal, mat4 to_view) {
	vec3 seen = (to_view * vec4(place, 1.0)).xyz;
	mat3 turn = mat3(to_view);
	return dot(turn * normal, seen) > 0.0 ? place + normalize(seen) * turn * BEHIND : place;
}
#endif

#if defined(TWO_FACES) || defined(SUPPORT_MASK) || defined(SURFACE_MAP)
void vertex() {
#ifdef SUPPORT_MASK
	support_at = support_plane == 1 ? VERTEX.xy : VERTEX.xz;
#endif
#ifdef SURFACE_MAP
	VERTEX = behind_its_front(VERTEX, NORMAL, MODELVIEW_MATRIX);
#endif
#ifdef TWO_FACES
	behind = NORMAL.z < -0.01 ? 1.0 : 0.0;
	if (behind > 0.5) {
		UV.x = -UV.x - 2.0 * VERTEX.x; // so the picture goes on from one panel to the next on this side too
	}
#endif
}
#endif

void fragment() {
#ifdef SUPPORT_MASK
	if (support_plane != 0 && texture(support_map, (support_at - support_rect.xy) / support_rect.zw).r < 0.5) {
		discard;
	}
#endif
	vec2 uv = UV * OF_FACE(repeat_per_meter, back_repeat_per_meter);
	vec2 size = OF_FACE(vec2(textureSize(picture, 0)), vec2(textureSize(back_picture, 0)));
	pixel = floor(uv * size / BLOCK);
	vec3 color = OF_FACE(texture(picture, uv).rgb * tint, texture(back_picture, uv).rgb * back_tint);
	vec3 bump_map = OF_FACE(texture(bumps, uv).rgb, texture(back_bumps, uv).rgb);
	float bump_depth = OF_FACE(bump_strength, back_bump_strength);
	float rough = OF_FACE(roughness, back_roughness), gloss = OF_FACE(shine, back_shine);
	if (has_core && COLOR.g > 0.0) {
		// torn along whole texture pixels, in patches of several sizes
		vec2 spot = floor(uv * size);
		float hold = 0.30 + 0.40 * lumps(spot / 5.0) + 0.16 * dice(spot);
		if (COLOR.g > hold) {
			color = texture(core_picture, UV * core_repeat_per_meter).rgb * core_tint;
			bump_map = texture(core_bumps, UV * core_repeat_per_meter).rgb;
			rough = 0.95;
			gloss = 0.1;
		} else if (COLOR.g > hold - torn_width) {
			color = mix(color, torn_color, 0.75);
			rough = 0.95;
			gloss = 0.1;
		}
	}
	// soot, in a few flat shades
	color *= COLOR.r > 0.995 ? 1.0 : 0.12 + 0.88 * clamp((floor(COLOR.r * 7.0 + 0.8 * lumps(floor(uv * size) / 6.0)) - 0.0) / 7.0, 0.0, 1.0);
	ALBEDO = color;
	NORMAL_MAP = bump_map;
	NORMAL_MAP_DEPTH = bump_depth;
	ROUGHNESS = rough;
	SPECULAR = gloss;
	METALLIC = metal;
#ifdef SURFACE_MAP
	vec3 kind = texture(surface, uv).rgb;
	AO = kind.r;
	ROUGHNESS = kind.g;
	METALLIC = kind.b;
	float bloody = texture(wounds, uv).r;
	if (bloody > 0.0) {
		color *= bloody > 0.8 ? vec3(0.34, 0.03, 0.03) : vec3(0.62, 0.16, 0.14);
		color += bloody > 0.8 ? vec3(0.030, 0.0, 0.0) : vec3(0.012, 0.0, 0.0);
		ALBEDO = color;
		ROUGHNESS = 0.35;
		METALLIC = 0.0;
	}
#endif

	// How far, in screen pixels, the middle of this light pixel lies from here.
	vec2 away = (pixel + 0.5) * BLOCK / size - uv;
	vec2 dx = dFdx(uv), dy = dFdy(uv);
	float det = dx.x * dy.y - dx.y * dy.x;
	vec2 go = abs(det) > 1e-14 ? vec2(away.x * dy.y - away.y * dy.x, dx.x * away.y - dx.y * away.x) / det : vec2(0.0);
	go = clamp(go, -40.0, 40.0);
	// Live lights and shadows are worked out for that middle, so they come in whole pixels too.
	LIGHT_VERTEX = VERTEX + dFdx(VERTEX) * go.x + dFdy(VERTEX) * go.y;

	vec3 bump = bump_map * 2.0 - 1.0;
	bump.xy *= bump_depth;
	bump.z = sqrt(max(0.0, 1.0 - dot(bump.xy, bump.xy)));
	vec3 n = normalize(TANGENT * bump.x + BINORMAL * bump.y + NORMAL * bump.z);
	n = normalize((INV_VIEW_MATRIX * vec4(n, 0.0)).xyz);
	EMISSION = color * (1.0 - metal) * stepped_color(around * max(LEAST_LEAN, 1.0 + dot(n, around_way)), FRAGCOORD);

	if (use_baked && baked_slice >= 0.0) {
		vec2 uv2 = UV2 + dFdx(UV2) * go.x + dFdy(UV2) * go.y;
		// Exposed core has no chart of its own. Its UV2 starts in the front chart.
		bool exposed = panel_edges && COLOR.b > 0.5;
		if (exposed) {
			uv2 = clamp(uv2, vec2(0.0), vec2(0.5, 1.0));
		}
		vec3 light = baked_light_at(uv2, n);
		if (exposed) {
			// A face buried at a junction can have an almost black chart. Use the
			// other room's chart and nearby baked probes to light the new surface.
			vec3 back = baked_light_at(uv2 + vec2(0.5, 0.0), n);
			if (dot(back, vec3(0.3, 0.6, 0.1)) > dot(light, vec3(0.3, 0.6, 0.1))) {
				light = back;
			}
			light = max(light, around * 0.65);
		}
		EMISSION = color * (1.0 - metal) * stepped_color(light, FRAGCOORD);
	}
	if (marked > 0.0) {
		float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
		EMISSION += (color + 0.2) * vec3(1.0, 0.92, 0.74) * marked * (0.13 + 0.3 * rim);
	}
}

void light() {
	float facing = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	vec3 arriving = LIGHT_COLOR / PI * ATTENUATION;
	DIFFUSE_LIGHT += stepped_color(arriving * facing, FRAGCOORD);
	float gloss = exp2(9.0 * (1.0 - ROUGHNESS) + 1.0);
	float glint = pow(clamp(dot(NORMAL, normalize(LIGHT + VIEW)), 0.0, 1.0), gloss) * (gloss + 8.0) / 25.0;
	SPECULAR_LIGHT += stepped_color(arriving * facing * glint, FRAGCOORD) * SPECULAR_AMOUNT * OF_FACE(shine, back_shine) * (LIGHT_IS_DIRECTIONAL ? 0.4 : 1.0); // dull things show no glare
}

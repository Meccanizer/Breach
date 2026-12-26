shader_type sky;
// The sky from tools/make_sky.py: a painted skyline wrapped around the player, with clouds behind it.
// The clouds are flat. They look solid because each one is a height map, read a few times:
//   toward the viewer at three heights, so flat dark undersides and lit sides shift against each other with the view angle,
//   and toward the sun, so lumps throw shade on what lies behind them.
// Everything comes down to one brightness level per chunky sky pixel, dithered in the screen's own pixels to a few fixed tones.

uniform sampler2D picture : source_color, filter_nearest, repeat_enable; // alpha 1: skyline; below: how bright the air is there
uniform sampler2D tones : source_color, filter_nearest, repeat_disable; // rows: air away from the sun, air near it, clouds; levels 8 to 17
uniform sampler2D heights : filter_linear_mipmap, repeat_enable; // red: heaped clouds, green: small high ones, blue: cover

const vec3 SUN = vec3(-0.9047, 0.1923, 0.3800); // toward the sun
const float COVER = 0.42; // how much of the sky the heaped clouds take
const float LAPS = 3.0; // times the cloud map passes in an hour; a whole number, because Godot restarts TIME after one
const float PER_TURN = 2048.0, ROWS = 580.0; // picture pixels for 360 degrees, and from straight up to the lowest row
const float CHUNK = 2.0; // picture pixels per cloud pixel
const float SOFT = 0.62; // how wide the dithering between two tones is
const float BAYER[16] = float[](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);

void sky() {
	if (AT_CUBEMAP_PASS) {
		COLOR = vec3(0.5); // the small copy for reflections, which this game never uses
	} else {
		vec2 at = vec2(atan(EYEDIR.x, -EYEDIR.z) / TAU + 0.5, acos(clamp(EYEDIR.y, -1.0, 1.0)) / TAU * PER_TURN / ROWS);
		at.y = clamp(at.y, 0.5 / ROWS, 1.0 - 0.5 / ROWS);
		vec4 far = textureLod(picture, at, 0.0);
		COLOR = far.rgb;
		if (far.a < 0.97) {
			float air = 8.0 + (far.a * 255.0 - 100.0) / 140.0 * 9.0;
			float level = air;
			float cloudy = 0.0;
			vec2 cell = (floor(at * vec2(PER_TURN, ROWS) / CHUNK) + 0.5) * CHUNK / PER_TURN * TAU;
			vec3 dir = vec3(-sin(cell.x) * sin(cell.y), cos(cell.y), cos(cell.x) * sin(cell.y));
			float to_sun = degrees(acos(clamp(dot(dir, SUN), -1.0, 1.0)));
			float low_down = exp(-max(90.0 - degrees(cell.y), 0.0) / 8.0);
			float warm = 0.9 * exp(-to_sun / 30.0) + low_down * (0.42 - 0.22 * smoothstep(40.0, 150.0, to_sun));
			if (dir.y > 0.015) {
				vec2 drift = vec2(LAPS * TIME / 3600.0);
				float reach = 1.0 / (dir.y + 0.12); // the layers are flat, so they close up toward the horizon
				vec2 flat_at = dir.xz * reach;
				float blur = log2(max(1.0, 0.55 * pow(reach, 1.55)));
				float glow = exp(-to_sun / 24.0);
				vec2 sunward = normalize(SUN.xz);
				float haze = smoothstep(0.03, 0.30, dir.y);

				// high and small: a thin veil of ripples, shaded once toward the sun
				vec2 q = flat_at * 0.16 + vec2(0.0, TIME / 3600.0); // slower, being higher up; also whole maps in an hour
				float gaps = textureLod(heights, flat_at * 0.085, blur * 0.5).b;
				float thin = textureLod(heights, q, blur).g;
				float thin_sun = textureLod(heights, q + sunward * 0.012, blur).g;
				float veil = smoothstep(0.45, 1.05, thin * 0.5 + gaps * 0.65) * haze * (1.0 - 0.65 * smoothstep(0.55, 0.95, dir.y));
				level += veil * (0.3 + clamp((thin - thin_sun) * 2.5 + 0.4, 0.0, 1.0) + glow);
				cloudy = veil;

				// low and heaped: read at three heights along the view, like looking up at a relief
				vec2 p = flat_at * 0.13;
				float need = 1.0 - COVER + 0.5 * (0.5 - textureLod(heights, p * 0.37, blur * 0.4).b) - 0.08 * (1.0 - haze);
				float low = textureLod(heights, p + drift, blur).r - need;
				float middle = textureLod(heights, p * 1.09 + drift, blur).r - need - 0.09;
				float high = textureLod(heights, p * 1.18 + drift, blur).r - need - 0.20;
				float under = smoothstep(0.0, 0.16, low);
				float flank = (1.0 - under) * smoothstep(0.0, 0.16, middle);
				float crown = (1.0 - under) * (1.0 - flank) * smoothstep(0.0, 0.16, high);
				float body = under + flank + crown;
				if (body > 0.01) {
					float up = (flank * 0.5 + crown) / body;
					vec2 hit = p * (1.0 + 0.18 * up) + drift;
					float here = need + mix(low, high + 0.20, up);
					// what stands between here and the low sun, near and far
					float near_by = textureLod(heights, hit + sunward * 0.012, blur).r - here;
					float beyond = textureLod(heights, hit + sunward * 0.032, blur + 0.5).r - here;
					float distant = textureLod(heights, hit + sunward * 0.075, blur + 1.0).r - here;
					float lit = clamp(0.55 - near_by * 3.4, 0.0, 1.0) * exp(-2.2 * max(beyond, 0.0) - 1.6 * max(distant, 0.0));
					float thick = smoothstep(0.02, 0.38, max(low, middle));
					float tone = 11.1 + 1.0 * up + 3.5 * lit - 0.9 * thick * (1.0 - up);
					tone += glow * (1.0 + 2.2 * (1.0 - thick)); // light seeps through thin parts and rims
					level = mix(level, mix(air, clamp(tone, air - 2.6, min(air + 4.0, 16.4)), haze), body);
					cloudy = max(cloudy * (1.0 - body), body * haze * 1.6);
				}
			}
			ivec2 dot_at = ivec2(FRAGCOORD.xy) & ivec2(3);
			float dither = (BAYER[dot_at.y * 4 + dot_at.x] + 0.5) / 16.0 - 0.5;
			float tone = clamp(floor(level + dither * SOFT + 0.5), 8.0, 17.0) - 8.0;
			float row = cloudy + dither * 0.5 > 0.5 ? 2.0 : (warm + dither * 0.7 > 0.5 ? 1.0 : 0.0);
			COLOR = textureLod(tones, vec2((tone + 0.5) / 10.0, (row + 0.5) / 3.0), 0.0).rgb;
		}
	}
}

shader_type canvas_item;
render_mode unshaded;
// The finishing pass: contrast, tinted shadows and highlights, then few color steps per channel.
// Red, green and blue get different step counts, which makes the bands shift in hue.
// Few colors, dithering and large pixels: the look of the whole game.

uniform sampler2D screen : hint_screen_texture, filter_nearest, repeat_disable;
uniform vec2 low_size = vec2(1280.0, 720.0); // size of the 3D picture before enlarging
uniform vec3 shadow_tint = vec3(0.93, 1.03, 0.97);
uniform vec3 highlight_tint = vec3(1.03, 1.01, 0.91);

const vec3 STEPS = vec3(17.0, 18.0, 13.0);
const float CONTRAST = 0.55;
const float SATURATION = 1.06;
const float DITHER = 0.30;
const float BAYER[16] = float[](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);

void fragment() {
	ivec2 pixel = ivec2(SCREEN_UV * low_size);
	vec3 original = clamp(texture(screen, (vec2(pixel) + 0.5) / low_size).rgb, 0.0, 1.0);
	float light = dot(original, vec3(0.30, 0.59, 0.11));
	vec3 c = mix(original, original * original * (3.0 - 2.0 * original), CONTRAST);
	c *= mix(vec3(1.0), shadow_tint, clamp(1.0 - light * 2.4, 0.0, 1.0));
	c *= mix(vec3(1.0), highlight_tint, clamp(light * 1.7 - 0.6, 0.0, 1.0));
	float gray = (c.r + c.g + c.b) / 3.0;
	c = clamp(gray + (c - gray) * SATURATION, 0.0, 1.0);
	float dither = BAYER[(pixel.y & 3) * 4 + (pixel.x & 3)] / 16.0 - 0.47;
	COLOR = vec4(clamp(floor(c * STEPS + dither * DITHER + 0.5) / STEPS, 0.0, 1.0), 1.0);
}

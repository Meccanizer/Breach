shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// What a television shows, drawn right in front of its screen: a test card, or snow. Opens from a bright line when it goes on.

uniform sampler2D card : source_color, filter_nearest_mipmap, repeat_disable;

instance uniform vec4 frame = vec4(-0.22, -0.2, 0.44, 0.4); // left, bottom, width and height of the screen in its mesh
instance uniform float snow = 0.0; // 1: nothing is on the air
instance uniform float strength = 1.0;

varying vec2 at;

float dice(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	at = (VERTEX.xy - frame.xy) / frame.zw;
	at.y = 1.0 - at.y;
	VERTEX.z += 0.003;
}

void fragment() {
	vec2 p = at * 2.0 - 1.0;
	// the glass has round corners
	vec2 corner = max(abs(p) - vec2(0.72, 0.68), 0.0) / vec2(0.24, 0.27);
	float edge = length(corner);
	if (edge > 1.0) discard;
	float open = smoothstep(0.25, 0.95, strength), across = smoothstep(0.0, 0.3, strength);
	if (abs(p.x) > across || abs(p.y) > max(open, 0.02)) discard;
	vec2 spot = vec2(at.x, 0.5 + (at.y - 0.5) / max(open, 0.02));
	float beat = floor(TIME * 12.0);
	vec2 dot_at = floor(spot * vec2(100.0, 76.0));
	float grain = dice(dot_at + mod(beat, 61.0) * 7.7);
	float roll = smoothstep(0.10, 0.0, abs(fract(spot.y - TIME * 0.11) - 0.5)); // a band wanders down slowly
	vec3 color = texture(card, spot).rgb * (0.94 + 0.10 * grain);
	vec3 noise = vec3(0.50, 0.58, 0.66) * (0.28 + 0.75 * grain * grain);
	color = mix(color, noise, snow);
	color *= 1.0 + 0.09 * roll;
	color *= edge > 0.75 ? 0.6 : edge > 0.35 ? 0.85 : 1.0;
	ALBEDO = mix(vec3(0.95, 1.05, 1.15), color, open) * 0.92;
	ALPHA = 1.0;
}

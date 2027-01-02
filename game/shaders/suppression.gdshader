shader_type canvas_item;
render_mode unshaded;

uniform float suppression : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	// An elliptical opening closes in as pressure builds; the center stays readable.
	float radius = length((UV - vec2(0.5)) * vec2(1.55, 1.85));
	float edge = smoothstep(mix(0.72, 0.24, suppression), 1.03, radius);
	COLOR = vec4(0.015, 0.018, 0.023, edge * suppression * 0.86);
}

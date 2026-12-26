shader_type canvas_item;
// Being hit: the edges of the view darken red, the middle stays clear to see and shoot.

uniform float amount : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	float edge = smoothstep(0.28, 0.78, length(UV - vec2(0.5)));
	COLOR = vec4(0.42, 0.03, 0.01, amount * (0.06 + 0.72 * edge));
}

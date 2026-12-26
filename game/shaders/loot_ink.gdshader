shader_type spatial;
render_mode unshaded, cull_front, shadows_disabled;
// An ink line around a pickup: its hull, pushed outward by the same few pixels at any distance. The mesh has smooth normals, see loot_mark.gd.
uniform vec3 ink : source_color = vec3(0.012, 0.011, 0.014);
uniform float wide = 0.0034; // of the picture's height
instance uniform float marked = 0.0; // more when it is in reach, from use_hint.gd

void vertex() {
	vec4 at = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	vec2 way = (PROJECTION_MATRIX * vec4(MODELVIEW_NORMAL_MATRIX * NORMAL, 0.0)).xy;
	way.x *= VIEWPORT_SIZE.x / VIEWPORT_SIZE.y;
	way = length(way) > 0.0001 ? normalize(way) : vec2(0.0);
	way.x *= VIEWPORT_SIZE.y / VIEWPORT_SIZE.x;
	float near = clamp(1.6 / at.w, 0.45, 1.3); // a little thinner far away
	at.xy += way * 2.0 * wide * near * at.w;
	POSITION = at;
}

void fragment() {
	ALBEDO = ink;
}

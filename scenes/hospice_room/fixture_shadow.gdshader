shader_type spatial;
render_mode unshaded, depth_draw_never;

uniform vec2 face;
uniform float blur;

void fragment() {
	// Soft contact on the clean plaster follows its own fixture's transform.
	vec2 distance_to_edge = abs(UV - 0.5) * (face + 4.0 * blur) - 0.5 * face;
	float d = length(max(distance_to_edge, vec2(0.0)));
	ALBEDO = vec3(0.08, 0.035, 0.015);
	ALPHA = 0.36 * (1.0 - smoothstep(0.0, 1.8 * blur, d));
}

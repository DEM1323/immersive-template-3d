shader_type spatial;
render_mode unshaded;

varying vec3 local;
varying vec3 face;

void vertex() {
	local = VERTEX;
	face = NORMAL;
}
void fragment() {
	float daylight = smoothstep(-0.085, 0.085, -local.z);
	float corners = 1.0 - smoothstep(0.79, 0.95, abs(local.y));
	vec3 finish_color = mix(vec3(0.48, 0.37, 0.255), vec3(0.96, 0.89, 0.74), daylight);
	finish_color *= 0.73 + 0.27 * corners;
	finish_color *= 1.0 - 0.23 * abs(face.z) + 0.08 * face.y;
	ALBEDO = finish_color;
}

shader_type spatial;
render_mode unshaded, cull_disabled;

uniform sampler2D bake : source_color, filter_linear_mipmap, repeat_disable;
uniform bool window_wall;
uniform vec2 pivot;
uniform float fixture_scale = 1.0;
uniform float shadow_width = 1.5;
varying vec2 wall_point;

// Single orthographic wall maps in export_cube.py, in metres from the floor.
const vec2 CENTER = vec2(0.0, 1.143);
const vec2 DENSITY = vec2(440.0, -440.0);

void vertex() {
	wall_point = (UV - 0.5) * vec2(textureSize(bake, 0)) / DENSITY + CENTER;
	// The opening consists of four boxes. Move only their shared inside
	// edges, leaving the full width, crown and baseboard in place.
	if (window_wall && abs(abs(VERTEX.x - pivot.x) - 1.105) < 0.001) {
		VERTEX.x = mix(pivot.x, VERTEX.x, fixture_scale);
		if (abs(abs(VERTEX.y + CENTER.y - 1.174) - 0.952) < 0.001) {
			VERTEX.y = mix(pivot.y - CENTER.y, VERTEX.y, fixture_scale);
		}
		wall_point = VERTEX.xy + CENTER;
	}
}

vec3 plaster(vec2 point) {
	vec2 uv = (point - CENTER) * DENSITY / vec2(textureSize(bake, 0)) + 0.5;
	return texture(bake, uv).rgb;
}

// Stretch only the narrow bare strips between the baked fixtures and trim.
float margin(float distance, float inset, float edge) {
	float start = inset * fixture_scale;
	float t = (distance - start) / (edge - start);
	return distance < start ? distance / fixture_scale : mix(inset, edge, t);
}

void fragment() {
	vec2 p = wall_point;
	vec3 color = texture(bake, UV).rgb;
	if (window_wall && fixture_scale < 1.0 && p.y >= 2.1255 && p.y < 2.16
			&& abs(p.x - pivot.x) < 1.18) {
		// The full-height roller masked the bottom bead in the original bake.
		color = plaster(vec2(1.27 - (p.x - pivot.x) * 0.55, p.y));
	} else if (fixture_scale < 1.0 && p.y > 0.127 && p.y < 2.1255) {
		if (window_wall) {
			// Blend adjacent bare plaster across the newly exposed lintel
			// and under the sill. The original bake is empty inside the hole.
			float x = p.x - pivot.x;
			float side = 1.26 * fixture_scale;
			float u = clamp((x / side + 1.0) * 0.5, 0.0, 1.0);
			float left = margin(-x, 1.26, 2.0955 + pivot.x);
			float right = margin(x, 1.26, 2.0955 - pivot.x);
			color = mix(plaster(vec2(pivot.x - max(1.26, left), p.y)),
					plaster(vec2(pivot.x + max(1.26, right), p.y)), u);
			vec2 d = abs((p - pivot) / fixture_scale + pivot - vec2(pivot.x, 1.142));
			float shadow = length(max(d - vec2(1.136, 1.0), vec2(0.0)));
			color *= 1.0 - 0.33 * exp(-shadow * 22.0);
		} else {
			// The baked contact shadows must track the 3D fixtures exactly.
			float x = sign(p.x) * margin(abs(p.x), shadow_width, 2.0955);
			x = clamp(x, -2.085, 2.085);
			float y = p.y - pivot.y;
			float edge = y < 0.0 ? 0.127 : 2.1255;
			float span = abs(edge - pivot.y);
			float inset = y < 0.0 ? 0.6 : span - 0.13;
			y = pivot.y + sign(y) * margin(abs(y), inset, span);
			color = plaster(vec2(x, y));
		}
	}
	ALBEDO = color;
}

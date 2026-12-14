shader_type spatial;
render_mode unshaded;

uniform sampler2D wall_image : filter_linear, repeat_disable;
uniform vec2 feed_scale = vec2(1.0);

void fragment() {
	vec2 feed_uv = (UV - vec2(0.5)) * feed_scale + vec2(0.5);
	ALBEDO = texture(wall_image, feed_uv).rgb;
}

shader_type spatial;
render_mode unshaded, cull_disabled;

uniform sampler2D weave : source_color, filter_linear_mipmap, repeat_disable;
uniform float visible_top;
varying float fabric_height;

void vertex() {
	fabric_height = VERTEX.y;
}

void fragment() {
	// The textile rolls into the housing without compressing its stripes.
	if (fabric_height > visible_top) {
		discard;
	}
	ALBEDO = texture(weave, UV).rgb;
}

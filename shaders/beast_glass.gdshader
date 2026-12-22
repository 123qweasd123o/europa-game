shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;
#include "res://shaders/beast.gdshaderinc"
// Прозрачные части: купола, перепонки.

void vertex() {
	flex(VERTEX, NORMAL);
}

void fragment() {
	vec4 c = texture(skin, UV) * colour * COLOR;
	ALBEDO = c.rgb;
	EMISSION = texture(shine, UV).rgb * shine_power * lit;
	ROUGHNESS = 1.0;
	ALPHA = c.a;
}

shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/beast.gdshaderinc"
// Плотные части животных.

void vertex() {
	flex(VERTEX, NORMAL);
}

void fragment() {
	vec4 c = texture(skin, UV) * colour * COLOR;
	ALBEDO = c.rgb;
	EMISSION = texture(shine, UV).rgb * shine_power * lit;
	ROUGHNESS = 1.0;
}

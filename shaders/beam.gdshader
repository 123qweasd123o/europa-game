shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
// Луч фары в мутной воде: конус, в котором плывёт взвесь.
uniform sampler2D cloud : repeat_enable, filter_linear;
uniform float strength = 0.05;
varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float a = texture(cloud, world_pos.xz * 0.03 + vec2(TIME * 0.012, world_pos.y * 0.04)).r;
	float b = texture(cloud, world_pos.zy * 0.05 - vec2(TIME * 0.02, 0.0)).r;
	float edge = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float along = UV.y; // 0 у фары, 1 на конце
	ALBEDO = vec3(0.75, 0.9, 0.8) * strength * a * b * 2.5 * pow(edge, 1.5) * pow(1.0 - along, 2.0) * smoothstep(0.0, 0.08, along);
}

shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
// Чёрный дым гидротермы: клубы ползут вверх, снизу подсвечены жаром.
uniform sampler2D cloud : repeat_enable, filter_nearest;
varying float far;

void vertex() {
	float sway = sin(TIME * 0.5 + UV.y * 5.0 + MODEL_MATRIX[3].x) * (1.0 - UV.y);
	VERTEX.x += sway * 1.6;
	far = distance((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz, CAMERA_POSITION_WORLD);
}

void fragment() {
	float up = 1.0 - UV.y;
	float n = texture(cloud, vec2(UV.x * 1.5, UV.y * 1.2 + TIME * 0.10)).r * texture(cloud, vec2(UV.x * 3.0, UV.y * 2.0 + TIME * 0.17)).r;
	float shape = (1.0 - abs(UV.x - 0.5) * 2.0) * smoothstep(0.0, 0.05, up) * pow(1.0 - up, 0.7);
	ALBEDO = mix(vec3(0.02, 0.022, 0.024), vec3(0.9, 0.25, 0.05), pow(1.0 - up, 6.0)) * exp(-far * 0.02);
	ALPHA = clamp(n * 5.0 * shape, 0.0, 0.9) * exp(-far * 0.012);
}

shader_type spatial;
render_mode unshaded, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;
stencil_mode read, compare_not_equal, 1;
// Белая обводка вокруг вещи, на которую смотрит игрок. Сама вещь уже отметила себя в трафарете.
uniform vec3 middle;
uniform vec3 half_size;
uniform float width = 0.006;

void vertex() {
	vec3 far = VERTEX - middle;
	VERTEX = middle + far * (1.0 + width / max(half_size, vec3(0.004)));
}

void fragment() {
	ALBEDO = vec3(0.95, 1.0, 0.98);
	ALPHA = 0.95;
}

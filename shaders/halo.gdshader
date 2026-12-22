shader_type spatial;
render_mode skip_vertex_transform, unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
// Мягкий ореол вокруг светящегося растения или рыбы. Виден дальше самого растения,
// поэтому впереди всегда заметно, где кто-то живёт. Вблизи гаснет: там светит настоящая лампа (glow.gd).
global uniform float air;
varying vec3 tint;

void vertex() {
	vec3 at = MODEL_MATRIX[3].xyz;
	float size = length(MODEL_MATRIX[0].xyz);
	float far = distance(at, CAMERA_POSITION_WORLD);
	vec3 side = INV_VIEW_MATRIX[0].xyz * VERTEX.x + INV_VIEW_MATRIX[1].xyz * VERTEX.y;
	VERTEX = (VIEW_MATRIX * vec4(at + side * size * (1.0 + far * 0.004), 1.0)).xyz;
	VERTEX *= 1.0 - min(size * 0.35, far * 0.5) / max(far, 0.1); // чуть ближе к глазам, чтобы не резало о дно
	float breath = 0.8 + 0.2 * sin(TIME * 0.7 + at.x * 0.31 + at.z * 0.17);
	tint = COLOR.rgb * COLOR.a * breath * exp(-far * 0.013) * smoothstep(5.0, 24.0, far) * (1.0 - air);
	POSITION = PROJECTION_MATRIX * vec4(VERTEX, 1.0);
}

void fragment() {
	float ring = length(UV - 0.5) * 2.0;
	float soft = max(1.0 - ring, 0.0);
	ALBEDO = pow(tint * (soft * soft * soft * 0.22 + smoothstep(0.90, 1.0, soft) * 0.9), vec3(0.4545)); // складывается уже после перевода в sRGB
}

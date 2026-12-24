shader_type spatial;
render_mode skip_vertex_transform, unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
// Столб света над вехой с чёрным ящиком. Всегда повёрнут к глазам, вблизи гаснет, чтобы не мешал руке.
uniform vec3 colour : source_color = vec3(1.0, 0.5, 0.12);
global uniform float air;
varying float seen;

void vertex() {
	vec3 at = MODEL_MATRIX[3].xyz;
	vec3 way = CAMERA_POSITION_WORLD - at;
	float far = length(way.xz);
	vec3 side = normalize(vec3(way.z, 0.0, -way.x));
	VERTEX = (VIEW_MATRIX * vec4(at + side * VERTEX.x * (1.0 + far * 0.006) + vec3(0.0, VERTEX.y, 0.0), 1.0)).xyz;
	POSITION = PROJECTION_MATRIX * vec4(VERTEX, 1.0);
	float beat = fract(TIME * 0.5);
	seen = exp(-far * 0.009) * smoothstep(14.0, 34.0, far) * (0.55 + 0.45 * max(1.0 - beat * 2.2, 0.0)) * (1.0 - air);
}

void fragment() {
	float side = 1.0 - abs(UV.x - 0.5) * 2.0;
	float up = UV.y; // внизу ярче
	float dust = 0.75 + 0.25 * sin(UV.y * 40.0 + TIME * 0.8) * sin(UV.y * 17.0 - TIME * 0.5);
	ALBEDO = pow(colour * side * side * up * up * dust * 0.26 * seen, vec3(0.4545)); // складывается уже после перевода в sRGB
}

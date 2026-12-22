shader_type spatial;
render_mode skip_vertex_transform, unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
// Мелкие живые огоньки вдали. Они висят в воде, а лодка плывёт сквозь них:
// облако повторяется вокруг лодки, поэтому кончиться не может. Вблизи огоньки гаснут.
global uniform float air;
uniform vec3 field = vec3(300.0, 120.0, 300.0);
varying vec3 tint;
varying float shine;

void vertex() {
	vec3 boat = MODEL_MATRIX[3].xyz;
	vec3 seed = INSTANCE_CUSTOM.xyz;
	float mood = INSTANCE_CUSTOM.w;
	vec3 drift = vec3(sin(TIME * 0.05 + mood * 40.0), sin(TIME * 0.07 + mood * 90.0) * 0.6, cos(TIME * 0.04 + mood * 60.0)) * 5.0;
	vec3 at = boat + mod(seed * field + drift - boat, field) - field * 0.5;
	float far = distance(at, CAMERA_POSITION_WORLD);
	float size = max(0.16, far * 0.0036) * (0.6 + fract(mood * 7.3) * 0.9);
	vec3 right = INV_VIEW_MATRIX[0].xyz;
	vec3 up = INV_VIEW_MATRIX[1].xyz;
	VERTEX = (VIEW_MATRIX * vec4(at + (right * VERTEX.x + up * VERTEX.y) * size, 1.0)).xyz;
	float pulse = 0.45 + 0.55 * sin(TIME * (0.4 + mood) + mood * 100.0);
	shine = smoothstep(16.0, 45.0, far) * (1.0 - smoothstep(95.0, 145.0, far)) * pulse * (1.0 - air);
	float kind = fract(mood * 13.7);
	tint = kind < 0.6 ? vec3(0.16, 0.85, 0.8) : (kind < 0.85 ? vec3(0.25, 0.95, 0.4) : (kind < 0.95 ? vec3(0.5, 0.4, 1.0) : vec3(1.0, 0.55, 0.2)));
	POSITION = PROJECTION_MATRIX * vec4(VERTEX, 1.0);
}

void fragment() {
	float ring = length(UV - 0.5) * 2.0;
	ALBEDO = tint * shine * (1.0 - smoothstep(0.3, 1.0, ring)) * 0.9;
}

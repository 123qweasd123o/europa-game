shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled;
// Небесные тела в заставке: 0 Солнце, 1 Юпитер, 2 Европа. Крупные пиксели, свет считаем сами.
uniform int kind = 0;
uniform sampler2D cloud : repeat_enable, filter_nearest;
uniform vec3 sun_way = vec3(-1.0, 0.25, 0.35);
uniform float fury = 0.0; // насколько Солнце вышло из себя
varying vec3 at;
varying vec3 out_way;

void vertex() {
	at = normalize(VERTEX);
	out_way = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

float grain(vec2 p) {
	return texture(cloud, p).r;
}

void fragment() {
	vec2 uv = vec2(atan(at.z, at.x) / TAU, at.y * 0.5 + 0.5);
	uv = floor(uv * vec2(520.0, 260.0)) / vec2(520.0, 260.0);
	float edge = max(dot(normalize(NORMAL), normalize(VIEW)), 0.0);
	vec3 c;
	if (kind == 0) {
		float boil = grain(uv * vec2(5.0, 2.5) + vec2(TIME * 0.006, TIME * 0.01)) * 0.6 + grain(uv * vec2(13.0, 6.5) - vec2(TIME * 0.013, 0.0)) * 0.4;
		float hot = smoothstep(0.32, 0.72, boil + fury * 0.22);
		c = mix(vec3(0.32, 0.03, 0.0), vec3(1.0, 0.36, 0.04), hot);
		c = mix(c, vec3(1.0, 0.86, 0.55), smoothstep(0.62, 0.9, boil + fury * 0.3));
		c *= 0.45 + 0.75 * edge + fury * 0.5;
	} else {
		float light = clamp(dot(normalize(out_way), normalize(sun_way)) * 1.3 + 0.08, 0.0, 1.0);
		if (kind == 1) {
			float wave = (grain(uv * vec2(3.0, 1.0)) - 0.5) * 0.05;
			float belt = grain(vec2(0.31, (uv.y + wave) * 1.9));
			c = mix(vec3(0.38, 0.2, 0.11), vec3(0.78, 0.66, 0.5), smoothstep(0.32, 0.66, belt));
			c = mix(c, vec3(0.5, 0.16, 0.08), 1.0 - smoothstep(0.025, 0.045, length((uv - vec2(0.62, 0.36)) * vec2(1.0, 1.4))));
			light *= 0.8;
		} else {
			c = mix(vec3(0.52, 0.55, 0.56), vec3(0.8, 0.8, 0.76), grain(uv * vec2(4.0, 2.0)));
			float a = abs(grain(uv * vec2(2.0, 1.0) + 0.2) - 0.5);
			float b = abs(grain(uv.yx * vec2(1.7, 2.6) + 0.6) - 0.5);
			c = mix(c, vec3(0.42, 0.2, 0.1), (1.0 - smoothstep(0.0, 0.022, a)) * 0.85);
			c = mix(c, vec3(0.42, 0.24, 0.14), (1.0 - smoothstep(0.0, 0.016, b)) * 0.7);
		}
		c *= light;
	}
	ALBEDO = c;
}

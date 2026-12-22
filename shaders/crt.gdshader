shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled;
// Экран прибора в лодке: зерно, строки, помехи от ударов. Снимок проявляется сверху вниз.
uniform sampler2D picture : source_color, filter_nearest;
uniform float shown : hint_range(0.0, 1.0) = 1.0; // какая часть снимка уже проявилась
uniform float power : hint_range(0.0, 1.0) = 1.0;
uniform float noise_amount = 0.06;
uniform float grey = 0.35; // сколько цвета забирает плохая камера
uniform float hit = 0.0;
uniform float gain = 1.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 q = vec2(UV.x, 1.0 - UV.y) - 0.5; // картинка с камеры лежит вверх ногами
	vec2 uv = q * (1.0 + dot(q, q) * 0.12) + 0.5;
	vec2 cell = floor(uv * vec2(textureSize(picture, 0)));
	float t = floor(TIME * 14.0);
	float row = floor(uv.y * 60.0);
	uv.x += (hash(vec2(row, t)) - 0.5) * 0.1 * hit;
	vec3 c = texture(picture, uv).rgb * gain;
	c = mix(c, vec3(dot(c, vec3(0.3, 0.59, 0.11))) * vec3(0.8, 1.06, 0.95), grey);
	c *= step(1.0 - uv.y, shown);
	c += vec3(0.25, 0.6, 0.55) * smoothstep(0.03, 0.0, abs(1.0 - uv.y - shown)) * step(shown, 0.995);
	c += (hash(cell + t) - 0.5) * (noise_amount + hit * 0.3) * 0.25;
	c *= 0.85 + 0.15 * step(1.0, mod(cell.y, 3.0));
	c *= 1.0 - dot(q, q) * 1.2;
	c += vec3(0.004, 0.009, 0.008);
	if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
		c = vec3(0.0);
	}
	ALBEDO = max(c, 0.0) * power;
}

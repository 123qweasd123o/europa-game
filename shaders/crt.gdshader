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
uniform float night_eye = 0.0; // эта камера умеет видеть в темноте: серая картинка, тонкие контуры, живое светится своим цветом
uniform vec4 dial = vec4(-1.0, -1.0, 0.001, 0.001); // маленький радар на этом экране: середина и радиусы, его цвета не трогаем
uniform vec4 plate = vec4(-1.0); // и эхолот: левый верхний и правый нижний угол
global uniform float night;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

float bright_at(vec2 p) {
	return dot(texture(picture, p).rgb, vec3(0.3, 0.59, 0.11));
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
	float eye = night * night_eye;
	vec2 on_dial = (uv - dial.xy) / dial.zw;
	if (dot(on_dial, on_dial) < 1.0 || (uv.x > plate.x && uv.y > plate.y && uv.x < plate.z && uv.y < plate.w)) {
		eye = 0.0;
	}
	if (eye > 0.0) {
		vec2 dot_size = 1.0 / vec2(textureSize(picture, 0));
		float bright = bright_at(uv);
		vec2 slope = vec2(bright_at(uv + vec2(dot_size.x, 0.0)) - bright_at(uv - vec2(dot_size.x, 0.0)),
			bright_at(uv + vec2(0.0, dot_size.y)) - bright_at(uv - vec2(0.0, dot_size.y)));
		float edge = smoothstep(0.08, 0.5, length(slope) / (bright + 0.03)) * smoothstep(0.004, 0.03, bright);
		vec3 paint = texture(picture, uv).rgb;
		vec3 own = max(paint - vec3(min(paint.r, min(paint.g, paint.b))), 0.0); // чистый цвет того, что светится само
		vec3 seen = vec3(0.60, 0.78, 0.66) * pow(clamp(bright, 0.0, 1.0), 0.85) * 0.62 + vec3(0.55, 0.85, 0.68) * edge * 0.26 + own * 0.5 + vec3(0.006, 0.014, 0.010);
		seen += (hash(cell * 1.7 + t * 3.0) - 0.5) * 0.05;
		seen *= 1.0 - smoothstep(0.16, 0.46, dot(q, q));
		c = mix(c, seen, eye);
	}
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

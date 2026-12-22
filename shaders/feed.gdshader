shader_type canvas_item;
// Экран камеры: выпуклое стекло, муть, зерно, строки, помехи от ударов и тока.
uniform float noise_amount = 0.07;
uniform float colour = 0.7;
uniform float damage = 0.0; // 0 целая лодка, 1 разбитая
uniform float hit = 0.0; // удар, гаснет сам
uniform float zap = 0.0; // разряд тока
uniform float power : hint_range(0.0, 1.0) = 1.0; // включение экрана
uniform float gain = 1.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 q = UV - 0.5;
	q *= 1.0 + dot(q, q) * 0.10;
	float slit = max(power * power, 0.004);
	if (abs(q.y) > slit * 0.5) {
		COLOR = vec4(0.004, 0.008, 0.008, 1.0);
	} else {
		vec2 uv = vec2(q.x, q.y / slit) + 0.5;
		vec2 size = 1.0 / TEXTURE_PIXEL_SIZE;
		float t = floor(TIME * 18.0);
		uv += vec2(sin(uv.y * 14.0 + TIME * 1.1), cos(uv.x * 11.0 + TIME * 0.9)) * 0.0012; // вода дышит
		float row = floor(uv.y * size.y / 6.0);
		float trouble = clamp(damage * 0.18 + hit * 0.9 + zap * 0.8, 0.0, 1.0);
		uv.x += (hash(vec2(row, t)) - 0.5) * 0.14 * step(1.0 - trouble * 0.6, hash(vec2(row, t + 3.0)));
		float split = 0.0015 + dot(q, q) * 0.006 + hit * 0.01;
		vec3 c = vec3(texture(TEXTURE, uv + vec2(split, 0.0)).r, texture(TEXTURE, uv).g, texture(TEXTURE, uv - vec2(split, 0.0)).b);
		c *= gain;
		float grey = dot(c, vec3(0.3, 0.59, 0.11));
		c = mix(vec3(grey) * vec3(0.8, 1.06, 0.95), c, colour);
		vec2 cell = floor(uv * size);
		c += (hash(cell + t) - 0.5) * (noise_amount + trouble * 0.25);
		c += vec3(0.35, 0.75, 1.0) * zap * hash(vec2(row, t + 9.0));
		float dither = (mod(cell.x + 2.0 * mod(cell.y, 2.0), 4.0) - 1.5) / 4.0;
		c = floor(c * 28.0 + 0.5 + dither) / 28.0;
		c *= 0.88 + 0.12 * step(1.0, mod(cell.y, 3.0));
		c *= 1.0 - dot(q, q) * 1.5;
		c += vec3(0.05, 0.1, 0.09) * (1.0 - power);
		if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
			c = vec3(0.0);
		}
		COLOR = vec4(max(c, 0.0), 1.0);
	}
}

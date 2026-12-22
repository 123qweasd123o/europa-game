shader_type canvas_item;
// Картинка с наружной камеры: выцветшая, с зерном и строками, как старый монитор.
uniform float noise_amount = 0.07;
uniform float colour = 0.75;
uniform float damage = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 size = 1.0 / TEXTURE_PIXEL_SIZE;
	vec2 cell = floor(UV * size);
	float t = floor(TIME * 18.0);
	float tear = step(1.0 - damage * 0.25, hash(vec2(floor(cell.y / 5.0), t)));
	vec3 c = texture(TEXTURE, UV + vec2(tear * 0.06, 0.0)).rgb;
	float grey = dot(c, vec3(0.3, 0.59, 0.11));
	c = mix(vec3(grey) * vec3(0.85, 1.05, 0.95), c, colour);
	c += (hash(cell + t) - 0.5) * noise_amount;
	c *= 0.9 + 0.1 * step(1.0, mod(cell.y, 3.0));
	c *= 1.0 - 0.6 * dot(UV - 0.5, UV - 0.5) * 2.0;
	COLOR = vec4(c, 1.0);
}

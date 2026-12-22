shader_type canvas_item;
// Поверх вида внутри лодки: зерно, виньетка, пиксельная сетка цвета, тревога.
uniform sampler2D screen : hint_screen_texture, filter_nearest;
uniform float alarm = 0.0;
uniform float hit = 0.0;
uniform float gain = 1.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 q = SCREEN_UV - 0.5;
	float split = 0.0008 + hit * 0.008 + dot(q, q) * 0.002;
	vec3 c = vec3(texture(screen, SCREEN_UV + vec2(split, 0.0)).r, texture(screen, SCREEN_UV).g, texture(screen, SCREEN_UV - vec2(split, 0.0)).b);
	c *= gain;
	vec2 cell = floor(FRAGCOORD.xy / 2.0);
	c += (hash(cell + floor(TIME * 16.0)) - 0.5) * 0.045;
	float dither = (mod(cell.x + 2.0 * mod(cell.y, 2.0), 4.0) - 1.5) / 4.0;
	c = floor(c * 32.0 + 0.5 + dither) / 32.0;
	c *= 1.0 - dot(q, q) * 1.1;
	float pulse = 0.5 + 0.5 * sin(TIME * 4.0);
	c = mix(c, c * vec3(1.5, 0.4, 0.35) + vec3(0.05, 0.0, 0.0), alarm * pulse * 0.7);
	COLOR = vec4(c, 1.0);
}

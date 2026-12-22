shader_type canvas_item;
// Карта глубин на радаре. Чем темнее, тем глубже под лодкой. Жёлтое почти задевает дно,
// красное выше лодки: туда надо подняться или обойти. Луч освежает картинку, позади него она тускнеет.
uniform sampler2D sea : filter_linear, repeat_disable; // красный канал дно, зелёный свод, метры
uniform vec2 world = vec2(2880.0, 1200.0); // сколько метров на всей текстуре
uniform vec3 boat; // где лодка
uniform float turn; // куда она смотрит
uniform float reach = 130.0;
uniform float beam = 0.0;
uniform float power = 1.0;

vec2 depth_at(vec2 p) {
	float c = cos(turn);
	float s = sin(turn);
	vec2 at = boat.xz + vec2(p.x * c + p.y * s, -p.x * s + p.y * c) * reach;
	return texture(sea, at / world).rg;
}

void fragment() {
	const float CELLS = 46.0;
	vec2 p = (floor((UV * 2.0 - 1.0) * CELLS) + 0.5) / CELLS;
	vec2 h = depth_at(p);
	float gap = min(boat.y - h.r, h.g - boat.y);
	vec3 c = mix(vec3(0.07, 0.3, 0.27), vec3(0.008, 0.04, 0.045), smoothstep(8.0, 55.0, gap));
	c = mix(vec3(0.42, 0.33, 0.08), c, smoothstep(5.0, 10.0, gap));
	c = mix(mix(vec3(0.72, 0.19, 0.07), vec3(0.26, 0.05, 0.03), clamp((2.5 - gap) / 30.0, 0.0, 1.0)), c, step(2.5, gap)); // ярче всего край горы
	// Линии рельефа через каждые десять метров.
	float level = floor(h.r / 10.0);
	float edge = step(0.5, abs(level - floor(depth_at(p + vec2(1.0 / CELLS, 0.0)).r / 10.0)) + abs(level - floor(depth_at(p + vec2(0.0, 1.0 / CELLS)).r / 10.0)));
	c += c * edge * mix(0.2, 0.55, step(2.5, gap));
	float old = fract((beam - atan(p.x, -p.y)) / TAU);
	c *= mix(1.15, 0.5, old) * power;
	COLOR = vec4(c + vec3(0.006, 0.02, 0.02), step(length(UV * 2.0 - 1.0), 1.0));
}

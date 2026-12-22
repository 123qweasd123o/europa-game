shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, shadows_disabled;
// Окошко: показывает море той же точкой зрения, что и глаза игрока, поэтому вид настоящий.
// Стекло толстое и грязное: к краям темнеет, сверху муть, по нему медленно ползёт взвесь.
uniform sampler2D sea : source_color, filter_linear;
uniform sampler2D murk : repeat_enable, filter_linear;
uniform float gain = 1.0;
global uniform float night; // инфракрасный свет глазом не видно

void fragment() {
	vec2 q = UV - 0.5;
	float rim = dot(q, q) * 4.0;
	vec2 bend = q * rim * 0.03;
	vec3 c = texture(sea, SCREEN_UV + bend).rgb * vec3(0.5, 0.56, 0.5) * gain * (1.0 - night * 0.93);
	// Пустая вода не ровная: в ней плывут тёмные полосы.
	float veil = texture(murk, SCREEN_UV * vec2(1.6, 0.8) + vec2(TIME * 0.008, -TIME * 0.004)).r;
	c *= 0.35 + 0.95 * smoothstep(0.25, 0.75, veil);
	// Взвесь у самого стекла.
	vec2 cell = SCREEN_UV * vec2(150.0, 84.0) + vec2(TIME * 0.9, -TIME * 0.5);
	float mote = fract(sin(dot(floor(cell), vec2(41.3, 289.1))) * 43758.5453);
	c += vec3(0.05, 0.085, 0.08) * step(0.992, mote) * gain;
	// Засохшая соль и капли.
	float drop = fract(sin(dot(floor(UV * 26.0), vec2(12.9898, 78.233))) * 43758.5453);
	c += vec3(0.012, 0.018, 0.018) * step(0.9, drop) * (0.4 + rim);
	c *= 1.0 - smoothstep(0.3, 1.0, rim) * 0.85;
	ALBEDO = c + vec3(0.002, 0.005, 0.006);
}

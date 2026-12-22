shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, shadows_disabled;
// Окошко: показывает море той же точкой зрения, что и глаза игрока, поэтому вид настоящий.
uniform sampler2D sea : source_color, filter_linear;
uniform float gain = 1.0;

void fragment() {
	vec2 q = UV - 0.5;
	float rim = dot(q, q) * 4.0;
	vec2 bend = q * rim * 0.03;
	vec3 c = texture(sea, SCREEN_UV + bend).rgb * vec3(0.85, 1.0, 1.0) * gain;
	float drop = fract(sin(dot(floor(UV * 26.0), vec2(12.9898, 78.233))) * 43758.5453);
	c += vec3(0.012, 0.018, 0.018) * step(0.93, drop); // грязь и капли на стекле
	c *= 1.0 - smoothstep(0.75, 1.0, rim) * 0.7;
	ALBEDO = c + vec3(0.002, 0.005, 0.006);
}

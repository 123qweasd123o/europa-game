shader_type spatial;
render_mode unshaded, blend_add, cull_front, depth_draw_never, shadows_disabled, fog_disabled;
#include "res://shaders/haze.gdshaderinc"
// Шар мутной воды вокруг лодки, на его фоне видны силуэты.
global uniform float air;
uniform sampler2D cloud : repeat_enable, filter_linear;
varying vec3 way; // направление от лодки

void vertex() {
	way = normalize(mat3(MODEL_MATRIX) * VERTEX);
}

void fragment() {
	float drift = texture(cloud, way.xy * 0.9 + vec2(TIME * 0.006, 0.0)).r * 0.6 + texture(cloud, way.zy * 1.7 - vec2(0.0, TIME * 0.009)).r * 0.4;
	vec3 light = haze_at(normalize(way)) * (0.55 + drift * 0.9);
	ALBEDO = pow(light, vec3(0.4545)) * (1.0 - air); // складывается уже после перевода в sRGB
}

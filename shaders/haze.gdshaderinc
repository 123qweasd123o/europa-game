// Муть вокруг лодки: свет фары рассеивается в воде. Без фары вокруг почти черно.
// Одна и та же формула у воды вокруг (haze) и у дна, которое в этой мути тает.
global uniform vec4 haze_way; // xyz куда смотрит нос лодки, w яркость фары 0..1
global uniform float night; // ночное зрение 0..1: вся вода чуть светится зелёным

vec3 haze_at(vec3 way) {
	float ahead = max(dot(way, haze_way.xyz), 0.0);
	float low = smoothstep(0.75, -0.35, way.y); // вверху темнее
	vec3 dark = vec3(0.0040, 0.0245, 0.0275) * (pow(ahead, 6.0) * 0.6 + 0.012 + 0.03 * ahead) * low * mix(0.12, 1.0, haze_way.w);
	return mix(dark, vec3(0.010, 0.034, 0.018) * (0.35 + 0.65 * low), night);
}

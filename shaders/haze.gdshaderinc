// Муть вокруг лодки: свет фары рассеивается в воде. Вблизи светло, дальше тьма.
// Одна и та же формула у воды вокруг (haze) и у дна, которое в этой мути тает.
global uniform vec4 haze_way; // xyz куда смотрит нос лодки, w яркость фары 0..1

vec3 haze_at(vec3 way) {
	float ahead = max(dot(way, haze_way.xyz), 0.0);
	float low = smoothstep(0.75, -0.35, way.y); // вверху темнее
	return vec3(0.0040, 0.0245, 0.0275) * (pow(ahead, 4.0) * 0.8 + 0.035 + 0.12 * ahead) * low * mix(0.16, 1.0, haze_way.w);
}

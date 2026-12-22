// Муть вокруг лодки. Солнца здесь нет, поэтому вода чёрная: её чуть видно только в самом луче фары.
// Одна и та же формула у воды вокруг (haze) и у дна, которое в этой черноте тает.
global uniform vec4 haze_way; // xyz куда смотрит нос лодки, w яркость фары 0..1
global uniform float night; // ночное зрение 0..1

vec3 haze_at(vec3 way) {
	float ahead = max(dot(way, haze_way.xyz), 0.0);
	vec3 lamp = vec3(0.0016, 0.0021, 0.0020) * pow(ahead, 22.0) * haze_way.w;
	return lamp + vec3(0.0010, 0.0022, 0.0015) * night;
}

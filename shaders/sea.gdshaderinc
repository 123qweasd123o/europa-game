#include "res://shaders/haze.gdshaderinc"
// Общее для дна и льда: мутная вода и волна эха, которая бежит от щелчка или импульса.
global uniform vec4 ping; // xyz откуда, w радиус волны в метрах
global uniform float ping_power;
global uniform float air; // 0 под водой, 1 когда камера всплыла в Кармане
uniform float murk = 0.034; // чем больше, тем мутнее вода
uniform vec3 deep = vec3(0.0005, 0.0015, 0.0017); // цвет глубины, почти чёрный

vec4 sea_fog(vec3 at, vec3 eye) {
	float far = distance(at, eye);
	float behind = ping.w - distance(at, ping.xyz);
	vec3 glow = vec3(0.0);
	if (ping_power > 0.003 && behind > 0.0) {
		float edge = exp(-behind * behind * 0.08);
		vec3 cell = fract(at * 0.4) - 0.5;
		float dots = step(length(cell), 0.2) * exp(-behind * 0.03);
		glow = vec3(0.10, 0.75, 0.80) * ping_power * (edge * 0.8 + dots * 0.5) * exp(-far * 0.008);
	}
	float amount = 1.0 - exp(-far * mix(mix(murk, 0.011, night), 0.006, air));
	vec3 water = deep + haze_at((at - eye) / max(far, 0.01)) ;
	return vec4(mix(water, vec3(0.03, 0.035, 0.03), air) + glow / max(amount, 0.15), amount);
}

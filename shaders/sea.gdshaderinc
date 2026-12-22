#include "res://shaders/haze.gdshaderinc"
// Общее для дна, скал и озера: чёрная вода, в которой тонет всё дальнее.
global uniform float air; // 0 под водой, 1 когда камера всплыла в Кармане
uniform float murk = 0.021; // чем больше, тем мутнее вода. То же число в game.gd, SEA_MURK
uniform vec3 deep = vec3(0.0002, 0.0005, 0.0006); // цвет глубины, почти чёрный

vec4 sea_fog(vec3 at, vec3 eye) {
	float far = distance(at, eye);
	float amount = 1.0 - exp(-far * mix(murk, 0.006, air));
	vec3 water = deep + haze_at((at - eye) / max(far, 0.01));
	return vec4(mix(water, vec3(0.03, 0.035, 0.03), air), amount);
}

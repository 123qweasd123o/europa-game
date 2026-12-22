// Тело животного гнётся, а не тянется: каждое сечение поворачивается вслед за соседним,
// поэтому длина не меняется. Волна бежит от головы к хвосту, на повороте тело выгибается дугой.
// В файлах моделей голова смотрит в -X.
uniform sampler2D skin : source_color, filter_nearest, repeat_enable;
uniform sampler2D shine : source_color, filter_nearest, repeat_enable, hint_default_black;
uniform vec4 colour : source_color = vec4(1.0);
uniform float shine_power = 0.0;
uniform int axis = 0; // 0 змеится вбок, 1 волнится вверх и вниз, 2 качает тем, что свисает
uniform float half_length = 5.0; // половина тела в метрах
uniform float amount = 0.4; // сила изгиба
uniform float waves = 0.8; // сколько волн помещается на теле
instance uniform float beat = 0.0; // бежит со временем, быстрее на охоте
instance uniform float lit = 1.0; // светится ли сейчас
instance uniform float curve = 0.0; // изгиб на повороте

float lean(float s) {
	float share = s / half_length;
	float loose = axis == 2 ? smoothstep(0.3, -1.2, share) : 0.3 + 0.7 * smoothstep(-0.8, 1.0, share);
	return amount * loose * sin(share * waves * 6.283 - beat) + (axis == 2 ? 0.0 : curve * share);
}

// p.x вдоль тела, p.y в сторону изгиба
vec2 bend(vec2 p, out float angle) {
	vec2 at = vec2(0.0);
	float piece = p.x / 8.0;
	for (int i = 0; i < 8; i++) {
		float a = lean((float(i) + 0.5) * piece);
		at += vec2(cos(a), sin(a)) * piece;
	}
	angle = lean(p.x);
	return at + vec2(-sin(angle), cos(angle)) * p.y;
}

vec2 turn(vec2 v, float a) {
	return vec2(v.x * cos(a) - v.y * sin(a), v.x * sin(a) + v.y * cos(a));
}

void flex(inout vec3 at, inout vec3 face) {
	float a;
	if (axis == 0) {
		at.xz = bend(at.xz, a);
		face.xz = turn(face.xz, a);
	} else if (axis == 1) {
		at.xy = bend(at.xy, a);
		face.xy = turn(face.xy, a);
	} else {
		at.yx = bend(at.yx, a);
		face.yx = turn(face.yx, a);
		at.z += sin(beat * 0.7 + at.y * 2.0 / half_length) * amount * 0.15 * max(-at.y, 0.0);
	}
}

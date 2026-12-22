shader_type spatial;
#include "res://shaders/sea.gdshaderinc"
// Дно и все скалы: гранёные, с пиксельной текстурой. На крутых склонах видны слои породы,
// у вулкана в трещинах светится лава.
uniform sampler2D ground : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D cliff : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D cracks : repeat_enable, filter_nearest;
uniform float tile = 6.0;
uniform float heart_x = 2150.0;
varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 face = normalize(cross(dFdx(world_pos), dFdy(world_pos)));
	face *= sign(dot(face, CAMERA_POSITION_WORLD - world_pos));
	vec2 side = abs(face.x) > abs(face.z) ? world_pos.zy : world_pos.xy;
	vec3 stone = texture(ground, world_pos.xz / tile).rgb;
	if (abs(face.y) < 0.75) { // слои спокойные, иначе вблизи рябит в глазах
		vec3 layers = texture(cliff, side / tile / vec2(2.2, 1.5)).rgb;
		stone = mix(texture(ground, side / tile).rgb, layers * 0.75, 0.42) * (0.82 + 0.18 * step(0.5, fract(world_pos.y / 5.3 + texture(cracks, world_pos.xz / 60.0).r)));
	}
	float silt = smoothstep(0.35, 0.8, texture(cracks, world_pos.xz / 90.0).r);
	stone = mix(stone, stone * vec3(0.55, 0.75, 0.72), silt);
	ALBEDO = mix(stone, vec3(dot(stone, vec3(0.333))) * 0.4 + 0.14, night * 0.85); // ночное зрение видит форму, а не краску
	float vein = texture(cracks, world_pos.xz / 38.0).r;
	float hot = smoothstep(heart_x - 260.0, heart_x + 60.0, world_pos.x) * (1.0 - smoothstep(2380.0, 2430.0, world_pos.x)) * (1.0 - smoothstep(0.0, 0.05, abs(vein - 0.5)));
	EMISSION = vec3(1.0, 0.28, 0.04) * hot * (1.3 + 0.5 * sin(TIME * 0.9 + world_pos.z * 0.05));
	NORMAL = normalize((VIEW_MATRIX * vec4(face, 0.0)).xyz);
	ROUGHNESS = 1.0;
	SPECULAR = 0.1;
	FOG = sea_fog(world_pos, CAMERA_POSITION_WORLD);
}

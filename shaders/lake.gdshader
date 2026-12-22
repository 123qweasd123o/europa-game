shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/sea.gdshaderinc"
// Гладь озера в Кармане: мелкая рябь и блики тёплого света.
uniform sampler2D cloud : repeat_enable, filter_linear;
varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += sin(world_pos.x * 0.35 + TIME * 0.8) * 0.07 + sin(world_pos.z * 0.5 - TIME * 0.6) * 0.06;
}

void fragment() {
	float a = texture(cloud, world_pos.xz / 34.0 + TIME * 0.006).r;
	float b = texture(cloud, world_pos.xz / 21.0 - TIME * 0.008).r;
	vec3 face = normalize(vec3((a - 0.5) * 0.9, 1.0, (b - 0.5) * 0.9));
	NORMAL = normalize((VIEW_MATRIX * vec4(face * (FRONT_FACING ? 1.0 : -1.0), 0.0)).xyz);
	ALBEDO = vec3(0.01, 0.05, 0.055);
	EMISSION = vec3(0.08, 0.3, 0.3) * smoothstep(0.62, 0.7, a * 0.5 + b * 0.5);
	ROUGHNESS = 0.12;
	SPECULAR = 0.8;
	ALPHA = 0.86;
	FOG = sea_fog(world_pos, CAMERA_POSITION_WORLD);
}

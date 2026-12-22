shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/sea.gdshaderinc"
// Лёд над головой: холодный блеск граней и бледные прожилки живого света внутри.
uniform sampler2D ice : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D cracks : repeat_enable, filter_nearest;
varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 to_eye = normalize(CAMERA_POSITION_WORLD - world_pos);
	vec3 face = normalize(cross(dFdx(world_pos), dFdy(world_pos)));
	face *= sign(dot(face, to_eye));
	vec2 at = abs(face.y) > 0.6 ? world_pos.xz : (abs(face.x) > abs(face.z) ? world_pos.zy : world_pos.xy);
	vec3 frozen = texture(ice, at / 7.0).rgb;
	float rim = pow(1.0 - clamp(dot(face, to_eye), 0.0, 1.0), 3.0);
	ALBEDO = frozen * vec3(0.55, 0.75, 0.85);
	float crack = 1.0 - smoothstep(0.0, 0.025, abs(texture(cracks, at / 60.0).r - 0.5));
	EMISSION = vec3(0.05, 0.35, 0.42) * crack * (0.25 + 0.2 * sin(TIME * 0.6 + world_pos.x * 0.04)) + vec3(0.02, 0.06, 0.08) * rim;
	NORMAL = normalize((VIEW_MATRIX * vec4(face, 0.0)).xyz);
	ROUGHNESS = 0.25;
	SPECULAR = 0.7;
	FOG = sea_fog(world_pos, CAMERA_POSITION_WORLD);
}

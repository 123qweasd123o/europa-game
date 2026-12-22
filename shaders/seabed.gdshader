shader_type spatial;
// Дно: гранёное, с пиксельной текстурой. На крутых склонах видны слои породы.
uniform sampler2D ground : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D cliff : source_color, filter_nearest_mipmap, repeat_enable;
uniform float tile = 6.0;
varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 face = normalize(cross(dFdx(world_pos), dFdy(world_pos)));
	face *= sign(dot(face, CAMERA_POSITION_WORLD - world_pos));
	vec2 side = abs(face.x) > abs(face.z) ? world_pos.zy : world_pos.xy;
	ALBEDO = abs(face.y) > 0.75 ? texture(ground, world_pos.xz / tile).rgb : texture(cliff, side / tile).rgb;
	NORMAL = normalize((VIEW_MATRIX * vec4(face, 0.0)).xyz);
	ROUGHNESS = 1.0;
	SPECULAR = 0.1;
}

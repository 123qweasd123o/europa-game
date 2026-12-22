shader_type spatial;
// Лёд Европы в заставке: гранёный, с бурыми трещинами. Рядом с раскалённым носом капсулы плавится.
uniform sampler2D ice : source_color, filter_nearest_mipmap, repeat_enable;
uniform sampler2D cracks : repeat_enable, filter_nearest;
uniform vec3 tint : source_color = vec3(0.8, 0.86, 0.9);
uniform float slide = 0.0; // насколько стенка уехала вверх, м
uniform vec3 hot = vec3(0.0); // где раскалённый нос
uniform float heat = 0.0;
uniform float reach = 14.0;
varying vec3 at;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 face = normalize(cross(dFdx(at), dFdy(at)));
	face *= sign(dot(face, CAMERA_POSITION_WORLD - at));
	vec3 p = at + vec3(0.0, -slide, 0.0);
	vec2 uv = abs(face.y) > 0.7 ? p.xz : (abs(face.x) > abs(face.z) ? p.zy : p.xy);
	vec3 c = texture(ice, uv / 7.0).rgb * tint;
	float line = abs(texture(cracks, uv / 85.0).r - 0.5);
	c = mix(c, vec3(0.26, 0.13, 0.08), (1.0 - smoothstep(0.0, 0.03, line)) * 0.75);
	ALBEDO = c;
	float near = heat * exp(-distance(at, hot) / reach * 2.6);
	EMISSION = vec3(1.0, 0.3, 0.05) * near * (0.7 + 0.6 * texture(cracks, uv / 9.0 + TIME * 0.02).r);
	NORMAL = normalize((VIEW_MATRIX * vec4(face, 0.0)).xyz);
	ROUGHNESS = 0.55;
	SPECULAR = 0.3;
}

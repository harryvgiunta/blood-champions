shader_type spatial;
render_mode vertex_lighting, diffuse_lambert, specular_disabled;

// The pit is a flat silt bowl over plum-coloured slate. Its mesh already
// carries the scoured lanes in vertex alpha; no slope/triplanar solve needed.
uniform sampler2D sand : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D slate : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D brush : filter_linear_mipmap, repeat_enable;
uniform sampler2D ground_light : hint_default_white, filter_linear_mipmap, repeat_disable;
uniform vec3 ground_light_region = vec3(0.0);
uniform vec4 sand_pigment : source_color = vec4(0.93, 0.84, 0.76, 1.0);
uniform vec4 slate_pigment : source_color = vec4(0.65, 0.62, 0.74, 1.0);
varying vec2 ground_xz;

void vertex() {
	ground_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	ROUGHNESS = 0.96;
}

void fragment() {
	vec4 wash = texture(brush, ground_xz * (1.0 / 17.0));
	vec2 p = ground_xz + (wash.rg - 0.5) * 0.85;
	vec4 silt = texture(sand, p / 6.8);
	vec4 rock = texture(slate, p / 5.1);
	float worn = COLOR.a + 0.32 * (wash.g - 0.5) + 0.22 * (silt.a - rock.a);
	float cover = smoothstep(0.27, 0.69, worn);
	vec3 stone = rock.rgb * slate_pigment.rgb;
	vec3 clay = silt.rgb * sand_pigment.rgb;
	float shade = texture(ground_light, (ground_xz - ground_light_region.xy) * ground_light_region.z).r;
	ALBEDO = mix(stone, clay, cover) * (0.89 + 0.20 * wash.a) * shade * COLOR.rgb;
	ROUGHNESS = 0.96;
}

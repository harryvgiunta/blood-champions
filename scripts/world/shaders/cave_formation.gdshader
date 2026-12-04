shader_type spatial;
// The closed and open-backed kit pieces share this two-sided glTF material.
// Import can split glTF's occlusion into a separate linear texture. Use that
// actual image/UV set; roughness and metal always share the finish sample.
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
uniform sampler2D pigment : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D relief : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D finish : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 tint : source_color;
uniform sampler2D cavities : filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool separate_ao;
uniform bool ao_uv2;
uniform float gloss_roughness;
uniform float metallic;
uniform float specular;
uniform float normal_depth;
uniform float ao_light_affect;

void fragment() {
	vec3 orm = texture(finish, UV).rgb;
	ALBEDO = texture(pigment, UV).rgb * tint.rgb;
	NORMAL_MAP = texture(relief, UV).rgb;
	NORMAL_MAP_DEPTH = normal_depth;
	AO = separate_ao ? texture(cavities, ao_uv2 ? UV2 : UV).r : orm.r;
	AO_LIGHT_AFFECT = ao_light_affect;
	ROUGHNESS = orm.g * gloss_roughness;
	METALLIC = orm.b * metallic;
	SPECULAR = specular;
}

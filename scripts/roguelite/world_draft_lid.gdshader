shader_type spatial;
render_mode cull_disabled;

// The original GLB is one joined mesh per chest. Clip in the *authored*
// coordinates of each copy so the staves and existing baked hardware hinge
// as one rigid lid, without stretching the vertices of a full-height strap.
uniform float seam;
uniform bool lid;
uniform sampler2D pigment : source_color, hint_default_white, filter_linear_mipmap_anisotropic;
uniform sampler2D relief : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D orm : hint_default_white, filter_linear_mipmap_anisotropic;
uniform vec4 tint : source_color = vec4(1.0);
uniform vec4 gem : source_color = vec4(0.0);
uniform float metalness = 1.0;
uniform float roughness = 1.0;
varying float height;

void vertex() {
	height = VERTEX.y;
}
void fragment() {
	if ((height > seam) != lid) discard;
	ALBEDO = texture(pigment, UV).rgb * tint.rgb;
	vec3 packing = texture(orm, UV).rgb;
	AO = packing.r;
	ROUGHNESS = packing.g * roughness;
	METALLIC = packing.b * metalness;
	NORMAL_MAP = texture(relief, UV).rgb;
	EMISSION = gem.rgb;
}

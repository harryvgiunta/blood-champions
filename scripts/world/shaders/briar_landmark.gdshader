shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

// One opaque paint surface. UVs follow the grain around bent timber, then
// change scale on the boulders and leaf blades. The tile is linear noise data.
uniform sampler2D pigment : repeat_enable, filter_linear_mipmap;

void vertex() {
	if (!OUTPUT_IS_SRGB) {
		COLOR.rgb = mix(pow((COLOR.rgb + 0.055) / 1.055, vec3(2.4)), COLOR.rgb / 12.92,
			lessThanEqual(COLOR.rgb, vec3(0.04045)));
	}
}

void fragment() {
	vec2 grain = texture(pigment, UV).rg;
	float strokes = smoothstep(0.34, 0.66, grain.r * 0.75 + grain.g * 0.25);
	ALBEDO = COLOR.rgb * mix(0.79, 1.14, strokes);
	ROUGHNESS = 0.94;
}

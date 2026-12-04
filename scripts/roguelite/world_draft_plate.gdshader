shader_type spatial;
render_mode unshaded, cull_disabled;

uniform sampler2D metal : source_color, filter_linear_mipmap_anisotropic;
uniform vec4 tier : source_color = vec4(1.0);
uniform float focus : hint_range(0, 1) = 0.0;

void fragment() {
	vec4 art = texture(metal, UV);
	if (art.a < 0.45) discard;
	// Light the actual engraved rails, not a rectangular aura around the art.
	float rim = 1.0 - smoothstep(0.008, 0.035, abs(min(UV.y, 1.0 - UV.y) - 0.060));
	float falloff = 1.0 - smoothstep(0.08, 0.47, abs(UV.x - 0.5));
	ALBEDO = art.rgb * (0.96 + focus * 0.4) + tier.rgb * rim * (0.25 + 1.2 * focus) * falloff;
}

shader_type spatial;
// GL Compatibility spatial shader for the Pale Gorge bottomless chasm mist sea (y = -26m).
// Rolling translucent arctic cloud wisps drifting beneath shattered ice shelves
// with a bright pale-cyan luminescence rising from the glacial abyss.
render_mode unshaded, shadows_disabled, blend_mix, depth_draw_never, cull_disabled;

uniform sampler2D mist_noise : filter_linear_mipmap, repeat_enable;
uniform sampler2D detail_tex : filter_linear_mipmap, repeat_enable;
uniform float fade_inner = 88.0;
uniform float fade_outer = 138.0;

varying vec2 plane_xz;
varying float wave_lift;

void vertex() {
	plane_xz = VERTEX.xz;
	// Gentle slow arctic updraft swells across the abyssal cloud deck.
	wave_lift = 0.55 * sin(VERTEX.x * 0.055 + TIME * 0.22 + cos(VERTEX.z * 0.048 - TIME * 0.16))
		+ 0.45 * cos(VERTEX.z * 0.072 - TIME * 0.19);
	VERTEX.y += wave_lift * 1.15;
}

void fragment() {
	vec2 p = plane_xz * 0.0115;

	// Warp flow coordinates so cloud rivers curl organically around chasm crags.
	vec2 flow_a = texture(mist_noise, p * 0.65 + vec2(TIME * 0.0085, -TIME * 0.0052)).rg - 0.5;
	vec2 warped = p + flow_a * 0.26;

	vec3 layer_a = texture(mist_noise, warped + vec2(TIME * 0.014, TIME * 0.006)).rgb;
	vec3 layer_b = texture(mist_noise, warped * 1.85 - vec2(TIME * 0.009, -TIME * 0.012) + vec2(0.31, 0.57)).rgb;
	float wisp_fine = texture(detail_tex, warped * 3.1 + vec2(TIME * 0.018, -TIME * 0.007)).b;

	float density = layer_a.r * 0.48 + layer_b.g * 0.34 + wisp_fine * 0.18 + wave_lift * 0.06;
	float cloud_billow = smoothstep(0.24, 0.80, density);
	float bright_crest = smoothstep(0.56, 0.92, density + layer_a.b * 0.18);

	// Bright pale-cyan chasm abyss glow rising beneath crisp sunlit arctic mist wisps.
	vec3 abyss_cyan = vec3(0.42, 0.72, 0.90);
	vec3 mist_mid = vec3(0.70, 0.87, 0.96);
	vec3 mist_crest = vec3(0.92, 0.975, 1.0);

	vec3 col = mix(abyss_cyan, mist_mid, cloud_billow);
	col = mix(col, mist_crest, bright_crest * 0.78);

	// Soft outer radial feather so the 280x280 mist sheet merges invisibly into the sky nadir.
	float radial = length(plane_xz);
	float edge_fade = 1.0 - smoothstep(fade_inner, fade_outer, radial);

	ALBEDO = col;
	ALPHA = clamp((0.52 + 0.42 * cloud_billow) * edge_fade, 0.0, 0.94);
}

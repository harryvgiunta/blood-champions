shader_type spatial;
// GL Compatibility spatial shader for The Pale Gorge walkable glacier deck.
// Crisp bright wind-scoured snow crust (#dcecf7..#f4f9fd) with deterministic
// mirror-slick translucent sapphire sheer-ice dash-sling ellipses.

uniform sampler2D snow_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D snow_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D snow_orm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ice_scratches : filter_linear_mipmap_anisotropic, repeat_enable;

uniform int patch_count = 0;
uniform vec4 patch_rect[8];
uniform float patch_angle[8];

varying vec2 stage_xz;
varying vec3 world_pos;

void vertex() {
	// Multiply mesh-local XZ by the model's XZ scale so stage_xz matches
	// PaleGorge.sheer_ice_factor() to the centimeter regardless of stage offset.
	vec2 scale_xz = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[2].xyz));
	stage_xz = VERTEX.xz * scale_xz;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// Evaluate deterministic sheer-ice ellipses (exact match with PaleGorge.sheer_ice_factor).
	float edge_r = 2.0;
	for (int i = 0; i < 8; i++) {
		if (i >= patch_count) {
			break;
		}
		vec4 rect = patch_rect[i];
		vec2 d = stage_xz - rect.xy;
		float ca = cos(patch_angle[i]);
		float sa = sin(patch_angle[i]);
		vec2 local = vec2(d.x * ca + d.y * sa, -d.x * sa + d.y * ca);
		vec2 q = local / max(rect.zw, vec2(0.001));
		edge_r = min(edge_r, length(q));
	}

	// Multi-scale snow UVs break tiling across the expansive scaled glacier shelves.
	vec2 uv_macro = stage_xz * 0.14;
	vec2 uv_detail = stage_xz * 0.42 + vec2(0.31, 0.17);
	vec3 snow_a = texture(snow_albedo, uv_macro).rgb;
	vec3 snow_b = texture(snow_albedo, uv_detail).rgb;
	vec3 snow_col = mix(snow_a, snow_b, 0.34);

	vec3 orm_a = texture(snow_orm, uv_macro).rgb;
	vec3 orm_b = texture(snow_orm, uv_detail).rgb;
	vec3 snow_orm_v = mix(orm_a, orm_b, 0.32);

	vec3 norm_a = texture(snow_normal, uv_macro).rgb;
	vec3 norm_b = texture(snow_normal, uv_detail).rgb;
	vec3 snow_n = normalize(mix(norm_a * 2.0 - 1.0, norm_b * 2.0 - 1.0, 0.35)) * 0.5 + 0.5;

	// Subtle cool-cyan wind-packed path & shadow tint keeps bright high albedo
	// (#dcecf7..#f4f9fd) crisp so dark enemies, blood decals, and fire procs POP.
	float wear = COLOR.a;
	vec3 wind_tint = mix(vec3(0.95, 0.985, 1.0), vec3(0.87, 0.955, 1.0), smoothstep(0.38, 0.85, wear));
	snow_col *= wind_tint;
	float snow_rough = clamp(snow_orm_v.g * mix(1.0, 0.86, wear), 0.18, 0.92);

	// Crisp noise-feathered frosty border hugging the exact physics ellipse (0.76..1.0).
	vec3 scratch_top = texture(ice_scratches, stage_xz * 0.20).rgb;
	float border_noise = texture(ice_scratches, stage_xz * 0.09 + vec2(0.13, 0.41)).b;
	float frost_jitter = (border_noise * 0.65 + scratch_top.b * 0.35 - 0.5) * 0.085;
	float patch_mask = 1.0 - smoothstep(0.74, 0.99, edge_r + frost_jitter);

	// Bright hoarfrost collar framing each sheer-ice dash ribbon for instant readability.
	float rim_collar = smoothstep(0.70, 0.88, edge_r + frost_jitter * 0.6)
		* (1.0 - smoothstep(0.88, 1.05, edge_r + frost_jitter * 0.6));

	// Fake view-parallax internal crack depth beneath mirror-slick sapphire sheer ice.
	vec3 view_dir_w = normalize(INV_VIEW_MATRIX[3].xyz - world_pos);
	vec2 refract_uv = -view_dir_w.xz / max(abs(view_dir_w.y) + 0.38, 0.45);
	float cracks_mid = texture(ice_scratches, stage_xz * 0.15 + refract_uv * 0.28).g;
	float cracks_deep = texture(ice_scratches, stage_xz * 0.095 + refract_uv * 0.68 + vec2(0.43, 0.27)).g;
	float micro_scratches = scratch_top.r;

	// View-angle crystalline glint sparkle on sheer ice & frost border.
	float glint_sample = texture(ice_scratches, stage_xz * 0.55 + view_dir_w.xz * 0.18).b;
	float sparkle = smoothstep(0.84, 0.985, glint_sample * (0.65 + 0.35 * scratch_top.b));

	// Mirror-slick translucent sapphire sheer ice (#82d4f8 core with deep submerged fissures).
	float center_depth = clamp(1.0 - edge_r, 0.0, 1.0);
	vec3 sheer_base = mix(vec3(0.51, 0.83, 0.97), vec3(0.28, 0.68, 0.91), center_depth * 0.52);
	// Submerged cobalt-blue fracture planes & glowing turquoise internal rifts.
	sheer_base = mix(sheer_base, vec3(0.11, 0.37, 0.64), cracks_deep * 0.65);
	sheer_base = mix(sheer_base, vec3(0.76, 0.95, 1.0), cracks_mid * 0.58);
	// Crisp white etched skate-scratches right on the top surface.
	sheer_base = mix(sheer_base, vec3(0.94, 0.985, 1.0), micro_scratches * 0.68);

	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	sheer_base = mix(sheer_base, vec3(0.86, 0.96, 1.0), fresnel * 0.42);

	// Blend snow crust -> frosted rim -> mirror-slick sheer ice.
	vec3 base_albedo = mix(snow_col, vec3(0.95, 0.99, 1.0), rim_collar * 0.62);
	ALBEDO = mix(base_albedo, sheer_base, patch_mask);
	ALBEDO += vec3(0.22, 0.30, 0.36) * sparkle * (patch_mask * 0.85 + rim_collar * 0.55);

	float ice_rough = clamp(0.04 + micro_scratches * 0.14 + cracks_mid * 0.05, 0.04, 0.24);
	ROUGHNESS = mix(snow_rough, ice_rough, patch_mask);
	SPECULAR = mix(0.42, 0.90, patch_mask);
	METALLIC = 0.04 * patch_mask;
	AO = mix(snow_orm_v.r, 0.95 - cracks_deep * 0.20, patch_mask);
	AO_LIGHT_AFFECT = 0.45;

	// Flatten normal map on mirror-slick sheer ice while keeping sharp snow wind-scour.
	vec3 flat_n = vec3(0.5, 0.5, 1.0);
	NORMAL_MAP = mix(snow_n, flat_n, patch_mask * 0.85);
	NORMAL_MAP_DEPTH = mix(0.72, 0.14, patch_mask);

	// Subtle translucent glacier glow inside sheer-ice zones + crisp crystal glints.
	vec3 ice_glow = vec3(0.07, 0.20, 0.32) * patch_mask * (0.30 + 0.70 * cracks_mid + 0.35 * fresnel);
	ice_glow += vec3(0.18, 0.30, 0.40) * sparkle * (patch_mask + rim_collar * 0.6);
	EMISSION = ice_glow;
}

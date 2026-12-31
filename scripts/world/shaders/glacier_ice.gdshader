shader_type spatial;
// GL Compatibility spatial shader for glacier cliffs, spires, ice arches,
// and Destructible Frozen Monoliths. Supports snow-capped upward faces,
// translucent sapphire depth gradient, Fresnel rim sheen, fake parallax
// internal fissures, and reactive fracture glow driven by `damage_ratio`.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D crack_tex : filter_linear_mipmap, repeat_enable;

uniform float uv_scale = 0.28;
uniform float snow_cap_strength : hint_range(0.0, 1.0) = 0.78;
uniform float damage_ratio : hint_range(0.0, 1.0) = 0.0;
uniform vec3 ice_tint : source_color = vec3(0.90, 0.97, 1.0);
uniform vec3 deep_tint : source_color = vec3(0.15, 0.46, 0.75);

varying vec3 world_pos;
varying vec3 world_normal;
varying vec2 inst_offset;
varying float local_y;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	inst_offset = fract(MODEL_MATRIX[3].xz * vec2(0.137, 0.219));
	local_y = VERTEX.y;
}

void fragment() {
	vec2 uv_main = UV * uv_scale + inst_offset;
	vec3 tex_alb = texture(albedo_tex, uv_main).rgb;
	vec3 tex_orm = texture(orm_tex, uv_main).rgb;
	vec3 tex_nrm = texture(normal_tex, uv_main).rgb;

	vec3 n_w = normalize(world_normal);
	vec3 view_dir_w = normalize(INV_VIEW_MATRIX[3].xyz - world_pos);

	// Fake parallax internal fracture planes shifting beneath crystal faces.
	vec2 par_dir = vec2(view_dir_w.x + view_dir_w.z * 0.65, view_dir_w.y);
	vec2 uv_crack_a = uv_main * 1.15 - par_dir * 0.085;
	vec2 uv_crack_b = uv_main * 2.10 - par_dir * 0.16 + vec2(0.37, 0.61);
	float internal_a = texture(crack_tex, uv_crack_a).g;
	float internal_b = texture(crack_tex, uv_crack_b).g;
	float frost_glint = texture(crack_tex, uv_main * 2.4 + par_dir * 0.05).b;

	// Vertical glacial depth gradient: deep sapphire near roots/chasm, icy bright near crowns.
	float height_t = smoothstep(-9.0, 7.5, local_y);
	vec3 glacier = tex_alb * ice_tint;
	glacier = mix(glacier * deep_tint * 1.35, glacier, 0.38 + 0.62 * height_t);

	// Layer submerged sapphire depth and pale turquoise internal fracture veins.
	glacier = mix(glacier, deep_tint * 0.72, internal_b * 0.42);
	glacier = mix(glacier, vec3(0.76, 0.95, 1.0), internal_a * 0.36);

	// Snow-capped upward faces via world normal N.y.
	float snow_cap = smoothstep(0.50, 0.80, n_w.y + (tex_orm.r - 0.5) * 0.22) * snow_cap_strength;
	vec3 snow_col = mix(vec3(0.84, 0.93, 0.98), vec3(0.95, 0.985, 1.0), clamp(frost_glint * 0.6 + 0.4, 0.0, 1.0));

	// Fresnel icy rim highlight for translucent crystal presence.
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	glacier = mix(glacier, vec3(0.80, 0.96, 1.0), fresnel * 0.48);

	ALBEDO = mix(glacier, snow_col, snow_cap);
	ROUGHNESS = mix(clamp(tex_orm.g * 0.85, 0.06, 0.55), 0.76, snow_cap);
	SPECULAR = mix(0.82, 0.35, snow_cap);
	METALLIC = mix(tex_orm.b * 0.65, 0.0, snow_cap);
	AO = mix(tex_orm.r, 0.94, snow_cap);
	AO_LIGHT_AFFECT = 0.50;
	NORMAL_MAP = tex_nrm;
	NORMAL_MAP_DEPTH = mix(0.88, 0.42, snow_cap);

	// Base subtle glacial translucency glow on crystal facets & Fresnel rims.
	vec3 base_emit = vec3(0.06, 0.19, 0.32) * (1.0 - snow_cap) * (0.28 + 0.55 * fresnel + 0.45 * internal_a);

	// Reactive glowing cyan-white stress fractures when a Frozen Monolith takes damage.
	float dmg = clamp(damage_ratio, 0.0, 1.0);
	if (dmg > 0.001) {
		float carved_vein = smoothstep(0.18, 0.72, 1.0 - tex_orm.r);
		float crack_net = max(carved_vein, smoothstep(0.26 - 0.14 * dmg, 0.78, internal_a * 0.82 + internal_b * 0.68));
		float fracture_line = smoothstep(0.76 - 0.52 * dmg, 0.96 - 0.25 * dmg, crack_net);
		float pulse = 0.86 + 0.14 * sin(TIME * (5.5 + 8.5 * dmg) + world_pos.y * 1.8);
		vec3 fracture_col = mix(vec3(0.38, 0.86, 1.0), vec3(0.95, 0.99, 1.0), fracture_line * dmg);
		float intensity = (0.65 + 2.85 * dmg * dmg) * pulse;
		base_emit += fracture_col * fracture_line * intensity;
		// Subtle unstable cyan core bleed across the monolith near shattering.
		base_emit += vec3(0.12, 0.36, 0.54) * dmg * dmg * (0.35 + 0.65 * fresnel);
	}

	EMISSION = base_emit;
}

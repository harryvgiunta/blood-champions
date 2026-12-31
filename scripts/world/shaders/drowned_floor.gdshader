shader_type spatial;
// The Drowned Causeway wet sea-fort flagstones. GL Compatibility safe.
// Height-based tide wetness darkens submerged/splash zones and drops roughness
// to a razor-sharp wet sheen so harbor braziers, fire spells, and lightning pop.

uniform sampler2D flagstone_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D flagstone_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D flagstone_orm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D wear_noise : filter_linear_mipmap, repeat_enable;

uniform float water_y = 0.24;
uniform float wet_band = 0.45;
uniform float tile_scale = 0.24;
uniform vec3 moon_dir = vec3(-0.428885, 0.406737, -0.806613);

varying vec3 v_world;
varying vec3 v_local;
varying float v_wear;

void vertex() {
	v_local = VERTEX;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wear = COLOR.a;
}

void fragment() {
	// Align planar world UVs with exported metric floor tangents (+X, -Z) so
	// cobblestones stay strictly square despite ArenaLayout XZ_SCALE.
	vec2 tile_uv = vec2(v_world.x, -v_world.z) * tile_scale;
	vec2 macro_uv = v_world.xz * 0.042;
	vec2 detail_uv = v_world.xz * 0.135;

	vec3 base_alb = texture(flagstone_albedo, tile_uv).rgb;
	vec3 base_nrm = texture(flagstone_normal, tile_uv).rgb;
	vec3 orm = texture(flagstone_orm, tile_uv).rgb;
	vec4 macro = texture(wear_noise, macro_uv);
	vec4 detail = texture(wear_noise, detail_uv);

	// Break long-range tiling with organic salt wash & tide-darkened patches.
	float tone_mod = 0.80 + 0.36 * macro.r + 0.14 * detail.g;
	vec3 albedo = base_alb * tone_mod;

	// Use local Y (arena-relative height) so lifted stage islands match WATER_Y.
	float height_above = v_local.y - water_y;
	float wave_edge = (macro.r - 0.5) * 0.12 + (detail.b - 0.5) * 0.05;
	float wet_zone = 1.0 - smoothstep(-0.04, wet_band, height_above + wave_edge);

	// Rain puddles pooling in worn depressions even on the dry Entry & North Bastion.
	float crevice = 1.0 - orm.r;
	float puddle = smoothstep(0.54, 0.78, macro.g + (v_wear - 0.35) * 0.22) * smoothstep(0.32, 0.82, orm.r);
	float damp_mortar = smoothstep(0.35, 0.80, crevice) * 0.65;
	float total_wet = clamp(max(wet_zone, max(puddle * 0.78, damp_mortar * 0.55)), 0.0, 1.0);

	// Subtle coastal algae band clinging right along the tide line & crevices.
	float algae_band = smoothstep(-0.16, 0.02, height_above) * (1.0 - smoothstep(0.06, 0.34, height_above));
	float algae_mask = clamp(algae_band * (0.45 + 0.95 * crevice) * smoothstep(0.35, 0.76, detail.r), 0.0, 0.75);
	albedo = mix(albedo, vec3(0.055, 0.115, 0.072), algae_mask);

	// Subtle pale salt-crust dusting just above the splash zone along stone joints.
	float salt_band = smoothstep(0.20, 0.38, height_above) * (1.0 - smoothstep(0.42, 0.72, height_above));
	float salt_mask = clamp(salt_band * smoothstep(0.22, 0.62, crevice) * smoothstep(0.45, 0.78, macro.b), 0.0, 0.42);
	albedo = mix(albedo, vec3(0.44, 0.49, 0.52), salt_mask);

	// Wet darkening (0.52x) keeps the flooded stone brooding & rich so warm
	// braziers, fire spells, and lightning VFX pop with razor-sharp contrast.
	albedo *= mix(1.0, 0.52, total_wet);

	// Crisp wet normal specular: mirror-sheen in wet zone & puddles, rougher dry granite.
	float dry_rough = clamp(orm.g * 0.96 + salt_mask * 0.25, 0.28, 0.95);
	float wet_rough = mix(0.10, 0.16, crevice * 0.5);
	float roughness = mix(dry_rough, wet_rough, total_wet);

	// Subtle moonlit wet-stone sparkle at grazing camera angles along cobblestone bevels.
	vec3 view_dir = normalize(CAMERA_POSITION_WORLD - v_world);
	float fresnel = pow(1.0 - clamp(view_dir.y, 0.0, 1.0), 3.2);
	vec3 moon_glint = vec3(0.22, 0.31, 0.38) * fresnel * total_wet * (0.45 + 0.55 * orm.r) * 0.16;

	ALBEDO = albedo;
	ROUGHNESS = roughness;
	SPECULAR = mix(0.48, 0.88, total_wet);
	METALLIC = orm.b * 0.15;
	AO = mix(orm.r, orm.r * 0.84, total_wet);
	AO_LIGHT_AFFECT = 0.42;
	NORMAL_MAP = base_nrm;
	NORMAL_MAP_DEPTH = mix(1.18, 0.82, puddle * (1.0 - wet_zone));
	EMISSION = moon_glint;
}

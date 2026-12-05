shader_type spatial;
render_mode unshaded, blend_mix, cull_back, depth_draw_never;

// Only the near wall blends. Opaque stands/visitors still depth-test against it;
// the ward never fills the depth buffer in front of the specimen or the next bay.
uniform sampler2D mist : repeat_enable, filter_linear_mipmap;
uniform vec4 tint : source_color = vec4(0.43, 0.77, 0.98, 1.0);
varying vec3 shell_p;
varying flat float phase;

void vertex() {
	shell_p = VERTEX;
	// Break lockstep across a bench without a unique material or a clock node.
	phase = fract(dot(MODEL_MATRIX[3].xyz, vec3(0.179, 0.317, 0.223)));
}

void fragment() {
	// Two oblique cuts through local space, not a cylindrical UV: the curls
	// turn the corner and flow over the vault without a meridian or pole seam.
	vec3 p = shell_p;
	vec2 under = vec2(0.26 * p.x + 0.17 * p.z, 0.70 * p.y - 0.13 * p.z);
	vec2 over = vec2(-0.18 * p.x + 0.32 * p.z, 0.85 * p.y + 0.12 * p.x);
	vec2 drift = vec2(phase + TIME * 0.012, phase * 0.7 - TIME * 0.032);
	vec2 eddy = texture(mist, under + drift).rg - 0.5;
	float vapor = texture(mist, over + vec2(-drift.x, drift.y * 0.62) + 0.23 * eddy).b;
	float density = smoothstep(0.29, 0.70, vapor + 0.48 * eddy.x);
	// A soft light-catching lip on each fold, leaving deep tinted troughs.
	float lip = 1.0 - smoothstep(0.02, 0.23, abs(density - 0.71));
	float fresnel = 1.0 - clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0);
	float rim = smoothstep(0.22, 0.78, fresnel);
	float outline = smoothstep(0.66, 0.95, fresnel);
	float flank = smoothstep(0.38, 0.84, min(abs(p.x), abs(p.z)));
	float hood = smoothstep(0.21, 0.46, p.y);
	float foot = 1.0 - smoothstep(-0.49, -0.35, p.y);
	float bank = max(rim, max(flank * 0.77, max(hood, foot) * 0.80));

	vec3 soot = vec3(0.017, 0.012, 0.032) + tint.rgb * 0.065;
	vec3 fire = mix(tint.rgb, vec3(1.0), 0.19) * 1.32;
	vec3 cloud = mix(soot, tint.rgb, 0.30 + 0.70 * density);
	cloud = mix(cloud, fire, clamp(lip * 0.65 + rim * 0.48, 0.0, 1.0));
	ALBEDO = mix(cloud, soot, outline * 0.94);
	// Keep the central reading window open even when a bright fold crosses it.
	ALPHA = tint.a * mix(0.055 + density * 0.14, 0.29 + density * 0.32 + lip * 0.13, bank);
}

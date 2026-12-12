shader_type spatial;
render_mode unshaded, shadows_disabled;

// Linear, periodic fields: seams between rafts, melt, fine scoria.
uniform sampler2D flux : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D eddies : filter_linear_mipmap, repeat_enable;
varying vec2 channel;
varying float swell;

void vertex() {
	// Measure along and across the current. Broad crests run diagonally
	// under all four bridges; no simulation or edits to the walk surface.
	vec2 p = vec2(dot(VERTEX.xz, vec2(0.8, -0.6)), dot(VERTEX.xz, vec2(0.6, 0.8)));
	swell = 0.68 * sin(p.x * 0.23 - TIME * 0.43 + sin(p.y * 0.18 + TIME * 0.15))
		+ 0.32 * sin(dot(p, vec2(0.31, -0.14)) - TIME * 0.66);
	VERTEX.y += 0.38 * swell;
	channel = p / 18.0;
}

void fragment() {
	// Bend the streamlines before moving down them. The bank of each
	// eddy shifts slowly while the incandescent streaks race ahead.
	vec2 bend = texture(eddies, channel * 0.55 - TIME * vec2(0.009, 0.003)).ra - 0.5;
	vec2 river = channel + bend * vec2(0.21, 0.38);
	river.y += 0.12 * sin(3.6 * channel.x - TIME * 0.23);
	vec3 melt = texture(flux, (river - vec2(TIME * 0.078, 0.0)) * vec2(0.42, 1.68)).rgb;
	// Hot liquid pulls the edges of the slower crust into trailing folds.
	vec2 shear = (melt.gb - 0.5) * vec2(0.085, 0.046);
	vec3 crust = texture(flux, river + shear - vec2(TIME * 0.032, 0.0)).rgb;
	vec3 scoria = texture(flux, (river + shear - vec2(TIME * 0.052, 0.0)) * vec2(1.7, 3.3)).rgb;
	float heat = dot(crust.rg, vec2(0.44, 0.36)) + dot(melt.rg, vec2(0.22, 0.51))
		+ 0.12 * scoria.r + 0.06 * swell;
	vec3 lava = mix(vec3(0.057, 0.009, 0.017), vec3(1.17, 0.043, 0.003), smoothstep(0.35, 0.83, heat));
	lava += vec3(0.95, 0.34, 0.022) * smoothstep(0.67, 1.05, heat);
	lava += vec3(0.88, 0.56, 0.12) * smoothstep(0.94, 1.30, heat);
	ALBEDO = lava * (0.81 + scoria.b * 0.38);
}

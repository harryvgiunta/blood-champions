shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

// Paint only spent air on the sampled flight path. All moving cuts and smoke
// share this one strip; overlapping fans don't spawn/sort particle emitters.
uniform vec4 pigment : source_color = vec4(0.78, 0.85, 0.81, 1.0);
uniform vec4 mist : source_color = vec4(0.52, 0.66, 0.62, 1.0);
uniform sampler2D smoke : repeat_enable, filter_linear_mipmap;
uniform float mist_gain : hint_range(0.0, 1.0) = 0.72;
uniform float stroke_gain : hint_range(0.0, 1.0) = 1.0;
uniform float pattern = 0.0;
uniform int nib = 0; // flight_ribbon.gd / Nib, fixed for the life of the strip
uniform float strength : hint_range(0.0, 1.0) = 0.8;

float line_at(float x, float centre, float width, float aa) {
	return 1.0 - smoothstep(width, width + aa, abs(x - centre));
}

void fragment() {
	float x = UV.x * 2.0 - 1.0;
	float u = UV.y; // tail to head; growing phase carries the mist backwards
	float clock = TIME * 1.35 + pattern;
	float eddy = sin(u * 13.0 + clock * 2.0);
	float drift = 0.13 * eddy * (1.0 - u);
	// Stagger two banks of mipmapped smoke lobes. Their shoulders overlap
	// before either bank repeats, without a hard seam or an emitter per shot.
	float a = texture(smoke, vec2(u * 2.1 + clock, 0.5 + 0.42 * (x - drift))).a;
	float b = texture(smoke, vec2(u * 2.1 + clock + 0.49, 0.5 + 0.53 * (x + drift))).a;
	float cloud = (a + 0.72 * b) * (1.0 - smoothstep(0.65, 1.0, abs(x))) * mist_gain;
	cloud *= smoothstep(0.0, 0.17, u) * (1.0 - smoothstep(0.71, 1.0, u));
	float aa = clamp(fwidth(x), 0.045, 0.14);
	float wind = u * 14.0 + clock + pattern;
	float core = line_at(x, 0.0, 0.075, aa);
	float split = 0.53 - 0.14 * u;
	float cuts;
	if (nib == 1 || nib == 4 || nib == 10) { // Twin silver braid, barbed auger, star-orbit
		float turns = (nib == 4 ? 24.0 : (nib == 10 ? 11.0 : 16.0));
		float twist = u * turns + clock * 2.0;
		float helix = 0.67 * sin(twist);
		float thick = nib == 4 ? 0.15 : 0.09;
		cuts = max(line_at(x, helix, thick, aa) * (0.80 + 0.20 * cos(twist)),
			line_at(x, -helix, thick * 0.68, aa) * (0.65 - 0.17 * cos(twist)));
	} else if (nib == 3 || nib == 7 || nib == 9) { // Coal rain, runnels of molten iron, seed spores
		float grit = sin(u * (nib == 9 ? 45.0 : 79.0) + 6.0 * x + pattern);
		float hot = smoothstep(-0.86, 0.60, grit);
		cuts = line_at(x, 0.44 + 0.20 * eddy, nib == 9 ? 0.16 : 0.11, aa) * hot;
		cuts = max(cuts, line_at(x, -0.49 + 0.12 * sin(wind), 0.13, aa) * (0.81 - 0.38 * hot));
		core = max(core, line_at(x, 0.14 * eddy, 0.08 + 0.14 * u, aa));
		cloud *= 0.86 + 0.28 * sin(wind - 3.8 * x);
	} else if (nib == 12) { // Molten crossbow point: soot curls with scattered pin-hot filings.
		float cell = u * 7.0 + clock * 0.7;
		float seed = fract(sin(floor(cell) * 12.73 + pattern) * 93.71);
		float flank = seed > 0.49 ? -1.0 : 1.0;
		float filing = (fract(cell) - 0.5) * 1.8;
		float lip = flank * (0.38 + 0.35 * seed + 0.14 * filing);
		cuts = exp(-filing * filing * 2.9) * line_at(x, lip, 0.055, aa);
		core = line_at(x, 0.035 * sin(wind) * (1.0 - u), 0.025 + 0.10 * u * u, aa);
		float soot = 0.61 + 0.27 * sin(wind - 4.8 * x) + 0.12 * sin(wind * 1.7 + 7.2 * x);
		cloud *= soot;
	} else if (nib == 11) { // The branding lance leaves one coaxial filament; no plume.
		cuts = 0.0;
		core = line_at(x, 0.0, 0.55, aa);
	} else if (nib == 5) { // Axial ion rail: edges step sharply across each collar
		float collar = fract(u * 4.0 + clock * 0.8);
		cuts = line_at(abs(x), 0.40 + 0.37 * collar, 0.08, aa) * (1.0 - 0.55 * collar);
		core = line_at(x, 0.0, 0.17, aa);
	} else if (nib == 6) { // Overlapping detached quills pointing back down the shaft
		float barb = fract(u * 4.0 + clock * 0.7 + 0.17 * sign(x));
		cuts = line_at(abs(x), 0.71 - barb * 0.44, 0.14 * (1.0 - barb), aa)
			* smoothstep(0.0, 0.12, barb);
	} else if (nib == 8) { // Parallel needle scoring, not a billowing comet
		float nick = smoothstep(-0.80, 0.42, sin(21.0 * u + clock + sign(x)));
		cuts = line_at(abs(x), 0.53 + 0.05 * sign(x), 0.10, aa) * (0.48 + 0.52 * nick);
	} else if (nib == 2) { // Three shafts already make a fan: each only leaves one gold hairline.
		core = line_at(x, 0.0, 0.045, aa);
		float fold = 0.56 + 0.15 * sin(u * 7.0 + pattern);
		float glint = 0.45 + 0.55 * smoothstep(-0.4, 0.8, sin(u * 18.0 + pattern));
		cuts = line_at(x, fold, 0.061, aa) * glint * 0.76;
	} else { // Snap: a crisp centre and two fine, parting slip lines
		cuts = max(line_at(x, split + drift, 0.07, aa), line_at(x, -split, 0.10, aa)) * 0.83;
	}
	float stroke = max(core * 0.87, cuts) * stroke_gain * smoothstep(0.0, 0.24, u);
	// Leave the last sliver to the real, mounted head. This is its rear wake.
	stroke *= 1.0 - smoothstep(0.78, 1.0, u);
	vec3 lacquer = pigment.rgb * (0.86 + 0.27 * core);
	float air = cloud * (1.0 - stroke);
	ALBEDO = (air * mist.rgb + stroke * lacquer) / max(air + stroke, 0.001);
	ALPHA = clamp((air + stroke) * strength, 0.0, 1.0);
}

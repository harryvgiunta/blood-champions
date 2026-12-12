shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

// Match the sea below, with a sharp hot lip at the actual contact boundary.
uniform sampler2D flux : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float length_m = 0.0;
uniform float progress : hint_range(0.0, 1.0) = 0.0;
varying float along;

void vertex() {
	along = length_m * 0.5 - VERTEX.z;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	bool lane = length_m > 0.0;
	float d = lane ? abs(p.x) : length(p);
	vec2 st = lane ? vec2(p.x, along * 0.54) : p;
	float flow = TIME * (lane ? 1.15 : 0.24);
	vec3 rafts = texture(flux, st * 0.51 - vec2(0.0, flow * 0.6)).rgb;
	vec3 liquid = texture(flux, st * vec2(1.5, 0.68) + rafts.gb * 0.11 - vec2(flow * 0.15, flow)).rgb;
	float heat = dot(rafts, vec3(0.44, 0.39, 0.10)) + 0.58 * liquid.g;
	float rim = smoothstep(0.84, 0.94, d);
	float edge = 1.0 - smoothstep(0.95, 1.0, d);
	vec3 lava = mix(vec3(0.105, 0.006, 0.016), vec3(1.8, 0.066, 0.008), smoothstep(0.38, 0.78, heat));
	lava += vec3(1.7, 0.68, 0.04) * smoothstep(0.79, 1.14, heat);
	float opacity = 0.94;
	if (lane) {
		// The V's travel from the horns to the ward, never back toward the ram.
		float chevron = abs(fract((along + d * 0.95) / 2.8 - TIME * 1.9) - 0.5);
		float stripe = (1.0 - smoothstep(0.025, 0.085, chevron)) * (1.0 - smoothstep(0.50, 0.8, d));
		lava = lava * (0.52 + progress * 0.65) + vec3(2.8, 1.35, 0.18) * (stripe + rim);
		opacity = clamp(0.56 + progress * 0.27 + stripe + rim, 0.0, 1.0);
	} else {
		float cool = smoothstep(0.72, 1.0, progress);
		lava += vec3(2.4, 0.52, 0.03) * rim;
		lava *= 1.0 - cool * 0.67;
		edge *= 1.0 - smoothstep(0.79, 0.99, d + (liquid.b - 0.5) * 0.28) * 0.32;
		opacity *= 1.0 - cool * 0.52;
	}
	ALBEDO = lava;
	ALPHA = opacity * edge;
}

shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled;

// Authored closed tube, not a card, filled disc, blade or crescent.
// All fronts share this material. MultiMesh data works in GL Compatibility.
varying float wave_energy;
varying float wave_progress;
varying float wave_phase;
varying float wave_echo;
varying vec2 ring_direction;

void vertex() {
	float radius = INSTANCE_CUSTOM.r;
	wave_energy = INSTANCE_CUSTOM.g;
	wave_progress = clamp(abs(INSTANCE_CUSTOM.b) - 1.0, 0.0, 1.0);
	wave_echo = step(INSTANCE_CUSTOM.b, 0.0);
	wave_phase = INSTANCE_CUSTOM.a;
	// Derive the centre from authored positions, so glTF's UV-V flip is immaterial.
	vec2 radial = normalize(VERTEX.xy);
	ring_direction = radial;
	float ring_angle = atan(radial.y, radial.x);
	vec3 section = VERTEX - vec3(radial, 0.0);
	float warp = 1.0 + 0.026 * sin(3.0 * ring_angle + wave_phase * 1.7)
		+ 0.017 * sin(5.0 * ring_angle - wave_phase * 1.1);
	float width = mix(0.045, 0.015, wave_progress);
	vec2 oval = vec2(1.0, 0.96 + 0.015 * sin(wave_phase * 0.8));
	VERTEX = vec3(radial * radius * warp * oval,
		0.014 * radius * sin(2.0 * ring_angle + wave_phase));
	VERTEX += section * (width / 0.012);
}

void fragment() {
	float ring_angle = atan(ring_direction.y, ring_direction.x);
	float facing = max(dot(normalize(NORMAL), normalize(VIEW)), 0.0);
	// A narrow bright centre and feathered tubular sides provide local glow
	// without requiring post-process bloom, and remain visible edge-on.
	float core = pow(facing, 5.0);
	float feather = 0.07 * facing + 0.63 * core;
	float ripple = 0.78 + 0.14 * sin(ring_angle * 7.0 + wave_phase * 2.2)
		+ 0.08 * sin(ring_angle * 13.0 - wave_phase * 1.6);
	float dispersion = smoothstep(0.45, 1.0, wave_progress);
	float strands = mix(1.0, smoothstep(0.30, 0.84, ripple), dispersion);
	float fade = (1.0 - smoothstep(0.72, 1.0, wave_progress))
		* mix(1.0, 0.38, wave_progress);
	vec3 call_color = vec3(1.0, 0.25, 0.025);
	vec3 echo_color = vec3(0.035, 1.0, 0.27);
	vec3 color = mix(call_color, echo_color, wave_echo);
	ALBEDO = color * (1.0 + core * 0.45);
	// Compress acoustic amplitude into a visible range without an opaque fill.
	ALPHA = clamp(feather * ripple * strands * fade * sqrt(max(wave_energy, 0.0)) * 1.5, 0.0, 1.0);
}

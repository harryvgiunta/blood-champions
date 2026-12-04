shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled;

// One boot-sized pool of occlusion, not a light or a solid disc. The ally's
// slot ink only catches two tapered edges; the local soul wears no ink at all.
uniform vec4 ink : source_color = vec4(0.0);

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float pool = 1.0 - smoothstep(0.03, 0.99, length(p * vec2(1.03, 1.16)));
	float r = length(p * vec2(1.04, 1.0));
	float sweep = smoothstep(0.18, 0.80, abs(p.x + 0.20 * p.y));
	// Let the band swell at the shoulder and taper to dry brush at the tips.
	float edge = abs(r - (0.81 + 0.035 * p.x * p.y));
	float aa = max(fwidth(r), 0.008);
	float stroke = (1.0 - smoothstep(0.019 * sweep, 0.019 * sweep + aa, edge))
		* sweep * ink.a;
	float shade = 0.43 * pool * pool;
	ALPHA = shade + stroke * (1.0 - shade);
	ALBEDO = mix(vec3(0.018, 0.013, 0.017), ink.rgb, stroke / max(ALPHA, 0.001));
}

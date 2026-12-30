shader_type spatial;
render_mode blend_add, depth_draw_never, unshaded;

// Molten ember-edge glow across burning minions without hiding their bone/armor detail.
void fragment() {
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 1.85);
	float pulse = 0.5 + 0.5 * sin(TIME * 7.8 + VERTEX.y * 5.2);
	float flicker = 0.5 + 0.5 * sin(TIME * 13.4 - VERTEX.x * 6.0 + VERTEX.z * 4.5);
	float rim = clamp(0.16 + fresnel * (0.88 + 0.24 * pulse), 0.0, 1.0);
	vec3 ember = mix(vec3(0.96, 0.20, 0.02), vec3(1.0, 0.68, 0.14), clamp(fresnel * 0.72 + flicker * 0.28, 0.0, 1.0));
	ALBEDO = ember * (1.12 + 0.36 * pulse);
	ALPHA = rim * 0.76;
}

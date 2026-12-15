shader_type spatial;
render_mode blend_mix, depth_draw_never, specular_schlick_ggx;

// A cool, polished silver glaze over the character's original textured surfaces.
void fragment() {
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	float sky = smoothstep(-0.25, 0.45, reflect(-VIEW, NORMAL).y);
	vec3 silver = mix(vec3(0.38, 0.43, 0.50), vec3(0.85, 0.91, 1.0), sky);
	ALBEDO = silver;
	METALLIC = 0.68;
	ROUGHNESS = 0.26;
	// The covered Armory and cave have very little specular environment light.
	EMISSION = silver * (0.68 + 0.12 * sky + rim * 0.56);
	ALPHA = 0.86 + rim * 0.12;
}

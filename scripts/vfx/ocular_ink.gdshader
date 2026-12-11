shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;
instance uniform float style = 0.0;
instance uniform float heading = 0.0;
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float angle = atan(p.y, p.x);
	float fibres = pow(0.5 + 0.5 * sin(angle * 39.0 + sin(r * 27.0 - TIME * 5.0) * 1.8), 5.0);
	float veins = pow(0.5 + 0.5 * sin(p.x * 21.0 + sin(p.y * 19.0 + TIME * 2.0) * 2.0), 9.0);
	float rim = exp(-pow((r - 0.83) * 29.0, 2.0));
	float iris = smoothstep(1.0, 0.68, r) * smoothstep(0.13, 0.3, r);
	float intensity = rim + iris * (0.12 + fibres * 0.62);
	if (style > 0.5 && style < 1.5) intensity = 0.32 + veins * 0.8;
	if (style > 1.5 && style < 2.5) intensity = smoothstep(1.0, 0.35, r) * (0.12 + veins * 0.7);
	if (style > 2.5 && style < 3.5) {
		float cone = step(cos(radians(60.0)), cos(angle + heading - 1.5707963));
		intensity = (rim + fibres * iris * 0.35) * cone;
	}
	vec3 acid = mix(vec3(0.18, 0.58, 0.07), vec3(0.87, 0.95, 0.28), fibres);
	if (style > 3.5) acid = mix(vec3(0.50, 0.53, 0.35), vec3(0.92, 0.90, 0.76), veins);
	ALBEDO = acid;
	EMISSION = acid * 2.2 * intensity;
	ALPHA = clamp(intensity, 0.0, 0.85);
}

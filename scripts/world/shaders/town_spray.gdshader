shader_type spatial;
// Wind catches small flakes of light at the waystone. All quads share one
// mesh and material; UV2 stores initial phase and drift, not world positions.
render_mode unshaded, cull_disabled, blend_add, shadows_disabled, depth_draw_never;
varying float brightness;

void vertex() {
	float t = TIME * (0.18 + 0.083 * UV2.y) + UV2.x;
	float age = fract(t);
	float spiral = t * 6.2831853 + UV2.y * 31.0;
	vec3 pos = VERTEX + vec3(0.20 * cos(spiral), 3.9 * age, 0.19 * sin(spiral));
	brightness = smoothstep(0.0, 0.21, age) * (1.0 - smoothstep(0.54, 1.0, age));
	float size = (0.018 + UV2.y * 0.065) * (1.0 + 0.27 * sin(spiral * 4.0));
	VERTEX = pos + mat3(INV_VIEW_MATRIX) * vec3((UV * 2.0 - 1.0) * size, 0.0);
}

void fragment() {
	vec2 p = abs(UV * 2.0 - 1.0);
	float halo = 1.0 - smoothstep(0.0, 1.0, length(p));
	float diamond = 1.0 - smoothstep(0.16, 0.46, p.x * 1.5 + p.y);
	ALBEDO = COLOR.rgb * (diamond * 2.6 + halo * halo * 0.67);
	ALPHA = brightness;
}

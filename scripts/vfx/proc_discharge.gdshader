shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, skip_vertex_transform;

uniform vec4 pigment : source_color = vec4(0.95, 0.22, 0.16, 1.0);
uniform float age = 0.0;
uniform float leader_seconds = 0.080;

void vertex() {
	vec3 p = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (UV2.y == 0.0) {
		// Small round contact, including when looking straight down a link.
		p.xy += UV * 0.11;
	} else {
		vec3 wire = mat3(MODELVIEW_MATRIX) * NORMAL;
		vec3 eye = PROJECTION_MATRIX[3][3] == 0.0 ? -p : vec3(0.0, 0.0, 1.0);
		vec3 across = cross(wire, eye);
		float d = dot(across, across);
		p += (d > 1e-8 ? across * inversesqrt(max(d, 1e-8)) : vec3(1.0, 0.0, 0.0)) * UV.y * abs(UV2.y);
	}
	VERTEX = p;
}

void fragment() {
	float t = age - UV2.x;
	vec3 cool = mix(pigment.rgb, vec3(0.17, 0.26, 0.65), 0.56);
	vec3 hot = mix(pigment.rgb, vec3(1.0, 0.93, 0.84), 0.86);
	vec3 light;
	if (UV2.y == 0.0) {
		float r = length(UV);
		float contact = step(0.0, t) * (1.0 - smoothstep(0.015, 0.12, t));
		float coal = step(0.0, t) * (1.0 - smoothstep(0.075, 0.25, t));
		light = hot * contact * (1.0 - smoothstep(0.07, 0.34, r))
			+ mix(cool, pigment.rgb, contact) * pow(max(1.0 - r, 0.0), 2.4) * (0.77 * coal + 0.62 * contact);
	} else {
		float u = UV.x;
		float edge = abs(UV.y);
		float head = t - leader_seconds * u;
		float leader = smoothstep(-0.009, 0.0, head) * (1.0 - smoothstep(0.045, 0.13, head));
		// Ionisation advances from the source. Only the channel that actually
		// reached the next receipt conducts the broader flash back toward it.
		float back = t - leader_seconds - 0.052 * (1.0 - u);
		float stroke = smoothstep(-0.010, 0.005, back) * (1.0 - smoothstep(0.028, 0.098, back));
		float ash = smoothstep(0.0, 0.035, back) * (1.0 - smoothstep(0.075, 0.20, back));
		if (UV2.y < 0.0) { stroke = 0.0; ash = 0.0; }
		float core = 1.0 - smoothstep(0.10, 0.32 + 0.13 * stroke, edge);
		float corona = pow(max(1.0 - edge, 0.0), 2.1);
		light = core * (mix(pigment.rgb, hot, 0.33) * leader + hot * 1.48 * stroke + cool * 0.46 * ash)
			+ pigment.rgb * corona * (0.30 * leader + 0.86 * stroke);
	}
	ALBEDO = light;
	ALPHA = pigment.a;
}

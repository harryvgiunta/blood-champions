shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform bool casting = false;
uniform float phase : hint_range(0.0, 1.0) = 0.0;
varying float beat;
varying float breath;

void vertex() {
	beat = clamp((phase - UV2.x) / (1.0 - UV2.x), 0.0, 1.0);
	breath = 0.5 + 0.5 * sin(TIME * 1.73 - UV.x * 1.8 - UV2.y * 0.65);
	if (casting) {
		// The ink pulls in faster at the end, rather than orbiting its owner.
		VERTEX.xz *= 1.05 - 0.31 * beat * beat;
		VERTEX.y += 0.07 * beat * UV.x;
	} else {
		VERTEX.xz *= 1.0 + (breath - 0.5) * 0.19;
		VERTEX.y += 0.043 * breath * sin(UV.x * PI);
	}
}

void fragment() {
	float u = UV.x;
	float v = UV.y;
	float width = min(v, 1.0 - v);
	float ripple = 0.5 + 0.5 * sin(u * 25.0 + sin(u * 12.0 + UV2.y * 7.0));
	float paper = smoothstep(0.008, 0.075, width - 0.028 * ripple);
	// A pale split where the loaded bristles divide, then one pool at the nib.
	float split = v - 0.30 - 0.11 * sin(u * 9.4 + UV2.y);
	float silk = 1.0 - smoothstep(0.018, 0.074, abs(split));
	float wash = smoothstep(0.025, 0.19, width) * (0.42 + 0.45 * v);
	vec3 pigment = mix(vec3(0.015, 0.10, 0.28), vec3(0.12, 0.66, 1.0) * (0.54 + 0.46 * COLOR.g), wash);
	pigment = mix(pigment, vec3(0.71, 0.96, 1.0), silk * (0.66 - 0.26 * u));
	float alpha = 0.70 + 0.27 * breath;
	if (casting) {
		float tip = smoothstep(0.0, 0.66, beat) * 1.12;
		float tail = smoothstep(0.32, 1.0, beat) * 1.13 - 0.09;
		alpha = smoothstep(-0.05, 0.065, tip - u) * smoothstep(-0.025, 0.08, u - tail);
		pigment += vec3(0.30, 0.62, 0.84) * (1.0 - smoothstep(0.0, 0.16, abs(tip - u)));
	}
	ALBEDO = pigment;
	ALPHA = paper * alpha;
}

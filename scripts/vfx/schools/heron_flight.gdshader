shader_type spatial;
render_mode cull_back, depth_prepass_alpha, diffuse_burley, specular_schlick_ggx;

uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform float beat = 0.0;
uniform bool shaft = false;

mat2 turn(float a) {
	float c = cos(a), s = sin(a);
	return mat2(vec2(c, s), vec2(-s, c));
}

void vertex() {
	// In the sculpt +X is the local crown, +Z runs from heel to nib.
	// UV2 is constant on an entire feather, including its separated hem.
	float finger = UV2.y;
	float mantle = step(3.5, finger);
	float delay = 0.035 * finger + 0.022 * beat;
	float snap = smoothstep(delay, delay + (shaft ? 0.24 : 0.32), phase);
	float spring = sin((phase - delay) * 17.0) * exp(-4.3 * max(0.0, phase - delay)) * snap;
	float high = 1.0 - 0.20 * beat + 0.12 * beat * beat;
	float lift = shaft ? 0.11 + high * (0.19 * snap + 0.13 * spring) : 0.16 + high * (0.78 * snap + 0.26 * spring);
	lift *= 1.0 - 0.35 * mantle;
	lift += 0.075 * sin(finger * 2.2 + phase * 11.0) * snap;
	// Rigid rotation about the heel opens a real hole between adjacent
	// fingers instead of masking an unbroken sheet. Flutter moves only the nib.
	float aft = VERTEX.z;
	float flutter = sin(18.0 * phase + 2.4 * finger + 1.7 * aft);
	float flex = (shaft ? 0.067 : 0.041) * snap * (1.0 - mantle);
	VERTEX.y += aft * aft * flutter * flex;
	NORMAL.z -= NORMAL.y * flex * (2.0 * aft * flutter + 1.7 * aft * aft * cos(18.0 * phase + 2.4 * finger + 1.7 * aft));
	mat2 hinge = turn(-lift);
	VERTEX.xz = hinge * VERTEX.xz;
	NORMAL.xz = hinge * NORMAL.xz;
	float bank = UV2.x + (finger - 1.0) * 0.08 * snap + 0.10 * spring;
	mat2 roll = turn(bank);
	VERTEX.xy = roll * VERTEX.xy;
	NORMAL.xy = roll * NORMAL.xy;
	NORMAL = normalize(NORMAL);
}

void fragment() {
	float mantle = step(3.5, UV2.y);
	// A fine diagonal comb, kept quiet relative to the cut silhouette.
	float v = min(UV.y, 1.0 - UV.y);
	float barbs = sin(TAU * (12.0 * UV.x - 2.7 * v));
	float ridge = 1.0 - smoothstep(0.015, 0.12, v);
	float iridescence = 1.0 - clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0);
	vec3 pigment = COLOR.rgb * (0.95 + 0.045 * barbs);
	pigment = mix(pigment, vec3(0.52, 0.87, 0.87), (1.0 - mantle) * (0.36 * ridge + 0.13 * iridescence));
	// Copper almond in the chalk. It wraps the outward face of the
	// scapular, with a dark iris and small off-centre catch of polished metal.
	vec2 eye = vec2((UV.x - 0.48) * 4.6, v * 5.0);
	float rim = mantle * (1.0 - smoothstep(0.87, 1.0, length(eye)));
	float pupil = 1.0 - smoothstep(0.28, 0.46, length(eye * vec2(1.3, 1.0)));
	float glint = 1.0 - smoothstep(0.06, 0.19, distance(eye, vec2(-0.20, 0.14)));
	vec3 copper = mix(vec3(0.81, 0.44, 0.23), vec3(0.19, 0.13, 0.13), pupil);
	pigment = mix(pigment, mix(copper, vec3(1.0, 0.85, 0.57), glint), rim);
	ALBEDO = OUTPUT_IS_SRGB ? pigment : pow(pigment, vec3(2.2));
	ROUGHNESS = mix(0.71, 0.37, rim);
	SPECULAR = 0.36 + 0.19 * rim;
	EMISSION = ALBEDO * (0.15 + 0.07 * ridge);
	// Never fade in: the first network sample can be the only launch frame.
	ALPHA = 1.0 - smoothstep(0.69 + mantle * 0.09, 0.999, phase);
}

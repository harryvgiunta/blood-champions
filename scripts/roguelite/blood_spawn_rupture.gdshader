shader_type spatial;
render_mode cull_disabled, specular_disabled;

// 0: double-sided sheets of flesh, 1: warning, 2: pressure rim.
uniform int kind = 0;
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform vec4 rind : source_color = vec4(0.45, 0.075, 0.16, 1.0);
uniform vec4 pith : source_color = vec4(0.93, 0.34, 0.36, 1.0);
uniform vec4 serum : source_color = vec4(1.0, 0.81, 0.54, 1.0);

float hash21(vec2 p) {
	vec3 q = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float tissue(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0)), f.x), f.y);
}

void vertex() {
	if (kind == 0) {
		// First a narrow fleshy stalk shoots up; its lip everts like a cap,
		// breaks off and sinks. No flame cards or camera-facing geometry.
		float age = clamp(phase * 1.09 - UV2.x * 0.085, 0.0, 1.0);
		float lift = smoothstep(0.0, 0.26, age);
		float open = smoothstep(0.045, 0.52, age);
		float fall = smoothstep(0.42, 1.0, age);
		VERTEX.xz *= 0.11 + open * (0.85 + fall * 0.34);
		VERTEX.y *= (0.08 + 0.92 * lift) * (1.0 - fall * 0.76);
		VERTEX.y += open * (1.0 - open) * UV.y * 0.39;
	}
}

void fragment() {
	float s = UV.x;
	float t = UV.y;
	if (kind == 0) {
		vec2 p = vec2(s * 2.9 + UV2.x * 41.0, t * 4.8 + UV2.x * 17.0);
		float lobe = tissue(p + vec2(1.4 * sin(t * 5.8), 0.0));
		float thread = tissue(p * vec2(3.5, 1.3) + lobe);
		// Translucency suggested with thin ochre filaments and real holes,
		// not sorted layers of alpha. Tears start at the unsupported margin.
		float margin = smoothstep(0.42, 1.0, abs(s * 2.0 - 1.0)) * t;
		float strength = 0.62 * lobe + 0.38 * thread - 0.20 * margin;
		float tear = 0.12 + 0.99 * smoothstep(0.43, 1.0, phase);
		if (strength < tear) { discard; }
		float lace = 1.0 - smoothstep(0.008, 0.08, abs(thread - 0.47));
		vec3 dye = mix(rind.rgb, pith.rgb, smoothstep(0.16, 0.85, lobe));
		dye = mix(dye, serum.rgb, 0.39 * lace * t + 0.12 * margin);
		ALBEDO = dye;
		EMISSION = dye * (0.30 + 0.16 * lace);
	} else {
		// UV.t goes from the INSET to the exact requested outer edge. The
		// continuous bright rail stays put even as the inner teeth pulse.
		float tooth = pow(max(0.0, cos(s * TAU * 16.0)), 12.0);
		if (kind == 1) {
			if (t < 0.51 - 0.47 * tooth) { discard; }
			float beat = 0.5 + 0.5 * cos(phase * TAU * (1.0 + phase));
			vec3 ink = mix(rind.rgb, pith.rgb, 0.43 + 0.36 * beat);
			ink = mix(ink, serum.rgb, smoothstep(0.72, 0.84, t));
			ALBEDO = vec3(0.0);
			EMISSION = ink;
		} else {
			float edge = smoothstep(0.0, 0.36, phase);
			float tail = smoothstep(0.36, 0.77, phase);
			if (t < edge - 0.28 + tail * 0.26 || t > edge + 0.08 || phase > 0.77) { discard; }
			ALBEDO = vec3(0.0);
			EMISSION = mix(pith.rgb, serum.rgb, smoothstep(edge - 0.14, edge, t));
		}
	}
}

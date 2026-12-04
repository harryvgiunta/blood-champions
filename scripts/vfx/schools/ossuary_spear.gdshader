shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Aged ivory over a dark honey binding. All motion uses the owner's clock.
uniform vec4 shell : source_color = vec4(0.79, 0.72, 0.57, 1.0);
uniform vec4 edge : source_color = vec4(0.99, 0.92, 0.75, 1.0);
uniform vec4 hollow : source_color = vec4(0.24, 0.19, 0.16, 1.0);
uniform vec4 amber : source_color = vec4(1.0, 0.58, 0.15, 1.0);
uniform float tip_y = 2.12;
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform int beat = 0; // flight, gather, release, contact, burst
varying vec3 rest;
varying float shade;

vec2 turn(vec2 v, float a) {
	float c = cos(a), s = sin(a);
	return vec2(c * v.x - s * v.y, s * v.x + c * v.y);
}

void vertex() {
	rest = VERTEX;
	shade = smoothstep(-0.1, 0.85, -NORMAL.y) * 0.65 + smoothstep(0.1, 0.96, -NORMAL.z) * 0.28;
	float p = clamp(phase, 0.0, 1.0);
	float u = clamp(rest.y / tip_y, 0.0, 1.0);
	float a = TAU * UV2.y;
	vec2 out_dir = vec2(cos(a), sin(a));
	if (beat <= 1) {
		// Warp the joined silhouette, not the individual seats: the tongues
		// stay buried both under compression and as the spring straightens.
		bool loading = beat == 1;
		float loaded = loading ? smoothstep(0.05, 0.90, p) : 1.0 - smoothstep(0.0, 0.66, p);
		float axial = loading ? mix(0.13, 0.86, smoothstep(0.05, 0.92, p)) : min(1.0, 0.06 + p * 3.8);
		float width = loading ? mix(0.34, 1.0, smoothstep(0.02, 0.78, p)) : mix(0.45, 1.0, smoothstep(0.0, 0.21, p));
		float bow = 0.13 * loaded;
		VERTEX.xz *= width;
		VERTEX.y = (rest.y - (loading ? 0.0 : tip_y)) * axial;
		VERTEX.z += bow * sin(PI * u);
		NORMAL.y = (NORMAL.y * width - NORMAL.z * bow * PI / tip_y * cos(PI * u)) / axial;
	} else if (beat == 2) {
		float recoil = smoothstep(0.0, 0.5, p);
		VERTEX.yz = turn(VERTEX.yz, -0.59 * recoil);
		NORMAL.yz = turn(NORMAL.yz, -0.59 * recoil);
		VERTEX *= 0.76 * (1.0 - smoothstep(0.08, 0.86, p));
		VERTEX.y -= 0.08 * recoil;
	} else if (beat == 3) {
		// A continuing receipt clips just one small barb. No crack or powder.
		VERTEX.y -= UV2.x + 0.12;
		VERTEX *= 0.41 * (1.0 - smoothstep(0.23, 0.73, p));
		VERTEX.xy = turn(VERTEX.xy, -1.06 * p);
		NORMAL.xy = turn(NORMAL.xy, -1.06 * p);
		VERTEX.xy += vec2(0.13 * p, 0.085 + 0.10 * sin(PI * p));
	} else if (COLOR.r > 0.5) {
		// Flip the forward leaves end-for-end, still engaged, with the point
		// planted at the receipt. Each then hinges about its own broken seat.
		float joint = UV2.x + 0.23;
		float crush = smoothstep(0.0, 0.49, p);
		float fold = crush * (1.20 + 0.56 * UV2.y);
		VERTEX.yz = -vec2(rest.y - joint, rest.z);
		NORMAL.yz = -NORMAL.yz;
		VERTEX.xy = turn(VERTEX.xy, fold);
		NORMAL.xy = turn(NORMAL.xy, fold);
		VERTEX.xz = turn(VERTEX.xz, crush * a);
		NORMAL.xz = turn(NORMAL.xz, crush * a);
		float size = 1.0 - smoothstep(0.32 + 0.13 * UV2.y, 0.85, p);
		VERTEX *= size;
		VERTEX.xz += out_dir * (0.14 + 0.09 * UV2.y) * crush;
		VERTEX.y += mix(tip_y - joint, 0.065 * size, crush);
	} else if (COLOR.g > 0.5) {
		// Forks open along the struck face, then close back toward the chip.
		float spread = smoothstep(0.02, 0.46, p) * (1.0 - smoothstep(0.69, 1.0, p));
		VERTEX.xz *= spread;
		VERTEX.y *= spread;
	} else {
		float t = smoothstep(0.18 + 0.16 * UV2.x, 0.97, p);
		float chalk = smoothstep(0.0, 0.18, t) * (1.0 - smoothstep(0.50, 1.0, t));
		VERTEX *= chalk;
		VERTEX.xz += out_dir * (0.12 + (0.21 + 0.20 * UV2.x) * t);
		VERTEX.y += 0.025 + (0.14 + 0.09 * UV2.x) * sin(PI * t);
	}
	NORMAL = normalize(NORMAL);
}

void fragment() {
	float p = clamp(phase, 0.0, 1.0);
	float along = clamp(rest.y / tip_y, 0.0, 1.0);
	float loaded = beat == 1 ? 0.05 + p * 0.85 : 0.58 + p * 0.70;
	float charge = 1.0 - smoothstep(0.035, 0.23, abs(along - loaded));
	if (beat >= 2) { charge = 1.0 - smoothstep(0.07, 0.68, p); }
	// Dark heel beside a broad convex face, with an amber thread running
	// off the collar onto the ridge. Leave most of the silhouette unlit.
	float heel = (1.0 - smoothstep(0.02, 0.24, UV.x)) * (1.0 - COLOR.b);
	float recess = max(max(heel * 0.78, shade), COLOR.g * 0.96);
	float stripe = dot(rest.xz, vec2(80.0, 41.0)) + 2.0 * sin(7.0 * rest.y);
	float grain = sin(stripe) * (1.0 - smoothstep(0.55, 2.9, fwidth(stripe)));
	float vein = 1.0 - smoothstep(0.02, 0.15, abs(UV.y - 0.27));
	float lit = charge * (COLOR.g * 0.80 + (1.0 - COLOR.g) * vein * 0.58);
	vec3 body = mix(shell.rgb, edge.rgb, COLOR.b * 0.65);
	ALBEDO = mix(mix(body, hollow.rgb, recess), amber.rgb, lit * 0.62) * (1.0 + 0.035 * grain);
	ROUGHNESS = mix(0.53, 0.30, max(COLOR.b, vein)) + recess * 0.14;
	SPECULAR = 0.43;
	AO = 1.0 - 0.52 * recess;
	vec3 key = normalize(mat3(VIEW_MATRIX) * vec3(-0.62, 0.71, 0.33));
	float glint = pow(max(dot(normalize(NORMAL), normalize(key + VIEW)), 0.0), 17.0);
	EMISSION = edge.rgb * glint * (0.09 + 0.32 * COLOR.b) * (1.0 - recess) + amber.rgb * lit * 0.64;
	if (beat == 4 && COLOR.r < 0.5) {
		bool cut = COLOR.g > 0.5;
		float hot = 1.0 - smoothstep(0.21, 0.80, p);
		ALBEDO = mix(cut ? hollow.rgb : shell.rgb * 0.74, amber.rgb, hot * (cut ? 0.46 : 0.65));
		EMISSION = amber.rgb * hot * (cut ? 0.21 : 0.40);
		ROUGHNESS = 0.91;
	}
}

shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 tint : source_color;
uniform vec4 shadow_ink : source_color;

// Channel IDs are baked by skill_forms.gd. Motion is evaluated on the vertices;
// the fragment path only needs an interpolated stroke and a two-colour ramp.
const int BODY = 0;
const int SPIN = 1;
const int WAKE = 2;
const int BURST = 3;
const int CUT = 4;
const int WHIRL = 5;
const int CRACK = 6;
const int THREAD = 7;
const int SEAL = 8;
const int COUNTDOWN = 9;
const int WAVE = 10;
const int RAIN = 11;
const int FUNNEL = 12;
const int RIB = 13;
const int WALL = 14;
const int SPIRIT = 15;
const int PLUME = 16;
const int ASH = 17;
const int TUMBLE = 18;
const int CHAIN = 19;
const int REEL = 20;
const int LATCH = 21;
const int COMET = 22;
const int CINDER = 23;
const int PINION = 24;

vec2 turn(vec2 p, float angle) {
	float s = sin(angle);
	float c = cos(angle);
	return vec2(c * p.x - s * p.y, s * p.x + c * p.y);
}

void vertex() {
	float t = INSTANCE_CUSTOM.x;
	float age = INSTANCE_CUSTOM.y;
	float size_m = INSTANCE_CUSTOM.z;
	float span = INSTANCE_CUSTOM.w;
	int mode = int(UV2.x + 0.5);
	float seed = UV2.y;
	vec3 p = VERTEX;
	float heat = COLOR.r;
	float fade = 1.0 - smoothstep(0.81, 1.0, t);
	float punch = 1.0 - pow(1.0 - t, 3.0);
	if (mode == BODY || mode == SPIN || mode == TUMBLE) {
		p *= size_m;
		if (mode == SPIN) {
			p.xz = turn(p.xz, age * 19.0);
			p.xy = turn(p.xy, 0.33 * cos(age * 8.0));
		} else if (mode == TUMBLE) {
			p.xy = turn(p.xy, age * 15.0);
		}
		fade = 1.0;
		heat += 0.09 * sin(41.0 * age + p.z * 7.0);
	} else if (mode == CHAIN || mode == REEL) {
		// Same hook and pitch in flight (0.18 m) and latched (0.045 m).
		float radius = mode == REEL ? size_m * 0.25 : size_m;
		float reach = mode == REEL ? span * t : span;
		p.z += seed;
		p *= radius;
		if ((seed - 4.0) * radius >= reach) {
			p = vec3(0.0);
		} else {
			p.z = clamp(p.z, 0.0, reach);
			if (mode == CHAIN) p.z -= span;
		}
		fade = mode == REEL ? 1.0 : fade;
	} else if (mode == LATCH) {
		p *= size_m * 4.0;
		p.z -= span;
	} else if (mode == COMET) {
		p *= size_m;
		fade = 1.0;
		if (COLOR.g > 0.15) {
			// Here INSTANCE_CUSTOM.y is chord lift. Subtract the head's
			// altitude from that at t-lag, in world up even on steep shots.
			float lag = min(t, COLOR.g > 0.75 ? 0.24 : 0.43) * UV.x;
			vec3 up = vec3(MODEL_MATRIX[0].y, MODEL_MATRIX[1].y, MODEL_MATRIX[2].y);
			p.xy = turn(p.xy, 0.26 * sin(seed + 12.0 * UV.x - 6.0 * TIME));
			p.z += span * lag;
			p += up * (4.0 * INSTANCE_CUSTOM.y * lag * (2.0 * t - lag - 1.0));
			fade = smoothstep(0.0, 0.08, t);
		} else {
			p.xy = turn(p.xy, 8.0 * t);
			heat += 0.08 * sin(31.0 * t + p.z * 7.0);
		}
	} else if (mode == CINDER) {
		p.xz *= size_m;
		if (COLOR.g > 0.75) {
			p.x += 0.17 * UV.x * sin(seed + 7.0 * age - 5.0 * UV.x);
			p.y *= (1.0 + 0.28 * sin(seed + 11.0 * age)) * fade;
		} else {
			float rise = fract(0.94 * age + seed);
			p.x += 0.25 * rise * sin(seed + age * 4.0);
			p.y += 1.54 * rise;
			fade *= sin(rise * PI);
		}
	} else if (mode == PINION) {
		float spread = smoothstep(0.0, 0.28, t);
		p.y += 0.69 * t + abs(p.x) * 0.83 * sin(t * TAU - seed * 0.59);
		p.xz *= size_m * (0.51 + spread * 0.49);
		fade = 1.0 - smoothstep(0.56, 1.0, t);
	} else if (mode == WAKE) {
		p.xy = turn(p.xy, age * 8.0) * size_m;
		p.z *= min(span * t, min(5.0, 1.15 + size_m * 6.0));
	} else if (mode == BURST) {
		p *= size_m * (0.08 + 0.92 * punch);
		fade = 1.0 - smoothstep(0.22 + 0.3 * fract(seed), 1.0, t);
		heat += 0.24 * (1.0 - punch);
	} else if (mode == WHIRL || mode == CUT) {
		p *= size_m;
		if (mode == WHIRL) {
			p.xz = turn(p.xz, TAU * t + seed);
			p.y += sin(seed + t * TAU) * 0.09;
		} else {
			p.xy = turn(p.xy, -0.23);
			float distance_to_edge = UV.x - punch;
			fade *= 1.0 - smoothstep(0.0, 0.26, distance_to_edge);
			heat += 0.22 * (1.0 - smoothstep(0.0, 0.28, abs(distance_to_edge)));
			p.xz = turn(p.xz, (punch - 0.5) * 0.35);
		}
	} else if (mode == CRACK) {
		p.z *= span;
		p.x *= size_m;
		p.y *= sin(pow(t, 0.62) * PI);
		heat += 0.31 * (1.0 - punch);
	} else if (mode == THREAD) {
		p.xy = turn(p.xy, age * 7.8) * size_m;
		p.y += min(0.56, span * 0.11) * sin(UV.x * PI);
		p.z *= span;
		float pulse = UV.x - (1.3 * t - 0.15);
		heat += 0.37 * exp(-pulse * pulse * 77.0);
		fade *= 0.61 + 0.39 * cos(8.0 * pulse);
	} else if (mode == SEAL || mode == COUNTDOWN) {
		p.xz *= size_m;
		if (mode == COUNTDOWN) {
			p.xz *= 1.0 - t * 0.93;
			fade = 1.0;
		} else {
			heat += 0.1 * sin(4.0 * TAU * UV.x - 6.0 * age);
			fade = 1.0 - smoothstep(0.96, 1.0, t);
		}
	} else if (mode == WAVE) {
		p.xz *= size_m * t;
		p.y *= sin(PI * t) * (1.0 + 0.17 * sin(seed + age * 17.0));
		fade = 1.0 - smoothstep(0.91, 1.0, t);
	} else if (mode == RAIN) {
		float drop = fract(TIME * 2.85 + seed);
		p.xz *= size_m;
		p.y += (1.0 - drop) * 5.0;
		p.z += 0.135 * p.y;
		fade = smoothstep(0.0, 0.18, drop) * (1.0 - smoothstep(0.98, 1.0, t));
	} else if (mode == FUNNEL) {
		p.xz = turn(p.xz, age * 7.2 + 0.41 * sin(6.1 * age + seed + p.y));
		p.xz *= size_m * (0.8 + 0.2 * smoothstep(0.0, 0.2, age));
		p.y *= smoothstep(0.0, 0.18, age);
	} else if (mode == ASH) {
		float rise = fract(age * 0.68 + seed);
		p.xz = turn(p.xz, 6.0 * age + 1.7 * rise) * size_m;
		p.y += 4.2 * rise;
		fade *= sin(rise * PI);
	} else if (mode == RIB) {
		p.xz *= size_m;
		p.y *= smoothstep(0.0, 0.23, age + 0.11 * fract(seed)) * fade;
	} else if (mode == WALL) {
		p.z *= span;
		p.x += 0.13 * p.y * sin(6.0 * p.y + seed - age * 8.0);
		p.y *= size_m * (0.84 + 0.16 * sin(8.0 * age + seed)) * smoothstep(0.0, 0.18, age);
	} else if (mode == PLUME) {
		p.y += abs(p.x) * 0.58 * sin(TIME * 8.0 - seed);
		p.xz *= size_m;
		fade = 1.0;
	} else if (mode == SPIRIT) {
		// Consecutive motion segments must not restart the hover or fade.
		p.x += 0.055 * sin(4.8 * TIME + seed) * (1.0 - smoothstep(0.08, 0.64, p.y));
		p.y += 0.032 * sin(4.2 * TIME);
		p *= size_m;
		fade = 1.0;
	}
	VERTEX = p;
	COLOR.r = heat;
	COLOR.a *= fade;
}

void fragment() {
	float heat = COLOR.r;
	float alpha = COLOR.a;
	if (COLOR.g > 0.15) {
		float across = UV.y;
		if (COLOR.g > 0.75) {
			// Nested waves erode and fork the tips without a noise texture.
			float phase = UV.x * 15.0 - TIME * 10.8 + UV2.y;
			float turbulence = sin(phase + 1.4 * sin(phase * 0.58 + 4.1 * across));
			across += turbulence * (0.08 + 0.29 * UV.x) * (1.0 - across * across);
			heat += 0.14 * turbulence;
		}
		float core = max(0.0, 1.0 - abs(across));
		heat += 0.23 * core * core - 0.19 * (1.0 - core);
		alpha *= smoothstep(0.0, 0.76, core);
	}
	vec3 ink = mix(shadow_ink.rgb * 0.34, tint.rgb, smoothstep(0.08, 0.69, heat));
	vec3 pearl = mix(tint.rgb, vec3(1.0), 0.83);
	ALBEDO = mix(ink, pearl, smoothstep(0.73, 1.0, heat));
	EMISSION = ALBEDO * (0.82 * smoothstep(0.62, 1.04, heat));
	ALPHA = clamp(alpha, 0.0, 1.0);
}

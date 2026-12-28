shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, shadows_disabled, unshaded;

// Solid sculpted 3D skill meshes (forged weapons, iron chains, volcanic rock,
// carved bone ribs, celestial shields, siege arrows, spectral reaper cores).
// Uses real vertex normals for studio directional + hemisphere shading, GGX-like
// metal glint, Fresnel rim, procedural magma/grain noise, and HDR emission.
//
// Vertex channels baked by skill_forms.gd / skill_tableaux.gd:
//   UV   = surface coordinates (along/around)
//   UV2  = (animation channel ID, per-element phase seed)
//   COLOR.r = heat / brightness accent (0..1; high values ignite magma/runes)
//   COLOR.g = material class:
//             0.00 = Forged Metal / Runic Steel
//             0.33 = Volcanic Basalt / Rock with molten magma crevices
//             0.67 = Aged Carved Bone / Ivory with necrotic rim
//             1.00 = Celestial / Spectral Solid Core
//   COLOR.a = opacity (kept 1.0 for opaque solid geometry)

uniform vec4 tint : source_color = vec4(0.55, 0.90, 0.84, 1.0);
uniform vec4 shadow_ink : source_color = vec4(0.03, 0.17, 0.35, 1.0);
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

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
const int ROCK_WAVE = 25;
const int ORBIT_BLADE = 26;
const int WING_FLAP = 27;

varying float v_heat;
varying float v_mat;
varying float v_seed;
varying float v_fade;
varying vec3 v_world_pos;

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
	vec3 n = NORMAL;
	float heat = COLOR.r;
	float fade = 1.0;

	if (mode == BODY || mode == SPIN) {
		p *= size_m;
		if (mode == SPIN) {
			float a = age * 18.0;
			p.xz = turn(p.xz, a);
			n.xz = turn(n.xz, a);
			float tilt = 0.24 * cos(age * 7.5);
			p.xy = turn(p.xy, tilt);
			n.xy = turn(n.xy, tilt);
		}
		heat += 0.06 * sin(29.0 * age + p.z * 5.0);
	} else if (mode == TUMBLE) {
		p *= size_m;
		// Spin naturally along roll axis with a slight dynamic slice pitch.
		float a = age * 14.0;
		p.xy = turn(p.xy, a);
		n.xy = turn(n.xy, a);
		float yaw = 0.22 * sin(age * 8.5);
		p.xz = turn(p.xz, yaw);
		n.xz = turn(n.xz, yaw);
		heat += 0.05 * sin(29.0 * age + p.z * 5.0);
	} else if (mode == CHAIN || mode == REEL) {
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
	} else if (mode == LATCH) {
		p *= size_m * 4.0;
		p.z -= span;
	} else if (mode == COMET) {
		p *= size_m;
		float a = age * 4.6;
		float b = age * 3.1;
		p.xy = turn(p.xy, a);
		n.xy = turn(n.xy, a);
		p.yz = turn(p.yz, b);
		n.yz = turn(n.yz, b);
		heat += 0.14 * (0.5 + 0.5 * sin(14.0 * age + p.z * 4.0));
	} else if (mode == BURST) {
		// Flying 3D debris/bone/rock shards with ballistic arc and spin.
		float punch = 1.0 - pow(1.0 - t, 2.4);
		vec3 dir = normalize(p + vec3(0.0001));
		float spread = (0.14 + 0.92 * punch) * size_m;
		p = (p - dir * length(p)) * size_m * 0.8 + dir * spread;
		p.y += sin(t * PI) * 0.28 * size_m;
		fade = 1.0 - smoothstep(0.68, 1.0, t);
	} else if (mode == CRACK) {
		// Earthsplitter basalt monoliths erupting sequentially out of the trench.
		float along = clamp(seed, 0.0, 1.0);
		float rise_t = smoothstep(along * 0.22, along * 0.22 + 0.20, t);
		float fall_t = 1.0 - smoothstep(0.70, 1.0, t);
		float h = rise_t * fall_t;
		p.z *= span;
		p.x *= size_m;
		p.y = (p.y + 0.18) * max(0.001, h) * size_m * 1.15 - 0.18 * size_m;
		heat += 0.22 * (1.0 - rise_t);
	} else if (mode == ROCK_WAVE) {
		// Earthquake rock spikes erupting around the expanding front.
		float wave_r = max(0.15, t);
		float burst_h = sin(pow(clamp(t, 0.0, 1.0), 0.52) * PI);
		p.xz *= size_m * (0.14 + 0.86 * wave_r);
		p.y = (p.y + 0.14) * max(0.001, burst_h) * (0.85 + 0.35 * sin(seed * 7.0)) - 0.12;
		heat += 0.18 * (1.0 - t);
	} else if (mode == RIB) {
		// Bone prison cathedral ribs & meteor eruption monoliths bursting up.
		float stagger = fract(seed) * 0.16;
		float emerge = smoothstep(0.0, 0.22, t * 4.0 - stagger);
		float drop = 1.0 - smoothstep(0.84, 1.0, t);
		float lift = emerge * drop;
		p.xz *= size_m;
		p.y = (p.y + 0.18) * max(0.001, lift) - 0.18;
		heat += 0.16 * (1.0 - emerge);
	} else if (mode == RAIN) {
		float drop = fract(TIME * 2.65 + seed);
		p.xz *= size_m;
		p.y += (1.0 - drop) * 6.2;
		p.z += 0.16 * p.y;
		fade = smoothstep(0.0, 0.12, drop) * (1.0 - smoothstep(0.95, 1.0, t));
	} else if (mode == ASH) {
		// Swirling charred debris / volcanic chunks carried up a vortex.
		float rise = fract(age * 0.72 + seed);
		float ang = age * 6.8 + rise * 4.5 + seed * 6.28318;
		p.xz = turn(p.xz, ang) * size_m;
		n.xz = turn(n.xz, ang);
		p.y += 4.6 * rise;
		p.y = max(p.y, 0.05);
	} else if (mode == ORBIT_BLADE) {
		// Bladestorm whirling forged steel blades orbiting around the caster.
		float ang = TAU * t * 1.45 + seed;
		p.xz = turn(p.xz, ang) * size_m;
		n.xz = turn(n.xz, ang);
		p.y = p.y * size_m * 0.35 + sin(seed * 2.0 + t * TAU * 1.5) * 0.16;
	} else if (mode == WING_FLAP) {
		// Phoenix & Fly sculpted arched wings flapping gracefully around X=0.
		float sgn = p.x >= 0.0 ? 1.0 : -1.0;
		float flap = sin(TIME * 9.5 - seed * 1.1) * 0.34;
		float span_x = max(0.0, abs(p.x) - 0.08);
		float ang = flap * smoothstep(0.0, 0.8, span_x);
		vec2 bent = turn(vec2(span_x * sgn, p.y - 1.35), ang * sgn);
		p.x = sgn * 0.08 + bent.x;
		p.y = 1.35 + bent.y + 0.25 * t;
		p.xz *= size_m;
		n.xy = turn(n.xy, ang * sgn);
	} else if (mode == SPIRIT) {
		// Spectral reaper wraith hover (continuous world-TIME bob across handoffs).
		float sway = 0.045 * sin(3.9 * TIME + seed) * (1.0 - smoothstep(0.15, 0.72, p.y));
		p.x += sway;
		p.y += 0.048 * sin(3.1 * TIME);
		p *= size_m;
		heat += 0.10 * sin(5.0 * TIME + p.y * 6.0);
	} else if (mode == CINDER) {
		float rise = fract(0.95 * age + seed);
		p.xz *= size_m;
		p.x += 0.22 * rise * sin(seed * 5.0 + age * 4.5);
		p.y += 1.45 * rise;
	} else if (mode == THREAD) {
		p.xy = turn(p.xy, age * 6.5 + seed) * size_m;
		p.y += min(0.65, span * 0.12) * sin(UV.x * PI);
		p.z *= span;
		float pulse = UV.x - (1.45 * t - 0.20);
		heat += 0.34 * exp(-pulse * pulse * 48.0);
		fade = smoothstep(0.0, 0.08, t) * (1.0 - smoothstep(0.84, 1.0, t));
	} else if (mode == WHIRL || mode == CUT) {
		float punch = 1.0 - pow(1.0 - t, 3.0);
		p *= size_m;
		if (mode == WHIRL) {
			float ang = TAU * t + seed;
			p.xz = turn(p.xz, ang);
			n.xz = turn(n.xz, ang);
		} else {
			float ang = (punch - 0.5) * 0.45;
			p.xz = turn(p.xz, ang);
			n.xz = turn(n.xz, ang);
		}
	}

	VERTEX = p;
	NORMAL = normalize(length(n) > 0.0001 ? n : vec3(0.0, 1.0, 0.0));
	v_heat = heat;
	v_mat = COLOR.g;
	v_seed = seed;
	v_fade = fade;
	v_world_pos = (MODEL_MATRIX * vec4(p, 1.0)).xyz;
}

void fragment() {
	vec3 N = normalize(NORMAL);
	vec3 V = normalize(VIEW);
	if (dot(N, V) < 0.0) N = -N;
	// Consistent crisp studio directional light (in view-aligned world-ish feel).
	vec3 L = normalize(vec3(0.45, 0.78, 0.42));
	vec3 H = normalize(L + V);
	float ndl = max(dot(N, L), 0.0);
	float wrap_ndl = clamp((dot(N, L) + 0.35) / 1.35, 0.0, 1.0);
	float hemi = 0.5 + 0.5 * N.y;
	float fresnel = pow(1.0 - clamp(dot(N, V), 0.0, 1.0), 2.8);
	float spec = pow(max(dot(N, H), 0.0), 42.0);
	float broad_spec = pow(max(dot(N, H), 0.0), 10.0);

	// Procedural 3D-ish surface noise (uses local/world coords so it never swims weirdly).
	vec2 nuv = v_world_pos.xz * 0.65 + vec2(v_world_pos.y * 0.55, v_seed * 0.17);
	vec3 ntex = texture(noise_tex, nuv).rgb;
	vec3 ntex2 = texture(noise_tex, nuv * 2.3 + vec2(TIME * 0.18, -TIME * 0.12)).rgb;

	vec3 col;
	vec3 emissive = vec3(0.0);

	if (v_mat < 0.17) {
		// Forged steel / runic metal: rich dark gunmetal shadow, cool steel sheen,
		// sharp specular glint, subtle glowing tinted rune edge (no white blowout!).
		vec3 metal_dark = mix(vec3(0.06, 0.075, 0.10), shadow_ink.rgb * 0.45, 0.48);
		vec3 metal_mid = mix(vec3(0.32, 0.36, 0.42), tint.rgb * 0.78, 0.40);
		vec3 metal_hi = mix(vec3(0.84, 0.90, 0.96), tint.rgb, 0.28);
		float grain = 0.88 + 0.22 * ntex.r;
		col = mix(metal_dark, metal_mid, wrap_ndl * 0.72 + hemi * 0.28) * grain;
		col += metal_hi * (spec * 0.72 + broad_spec * 0.18);
		col += tint.rgb * fresnel * 0.48;
		float rune_glow = smoothstep(0.76, 1.0, v_heat);
		emissive = mix(tint.rgb, vec3(1.0), 0.30) * rune_glow * 0.62;
	} else if (v_mat < 0.50) {
		// Volcanic basalt rock with vivid crimson -> orange -> gold magma veins.
		vec3 rock_dark = vec3(0.055, 0.045, 0.042);
		vec3 rock_lit = mix(vec3(0.20, 0.15, 0.13), shadow_ink.rgb * 0.60, 0.30);
		float crag = ntex.r * 0.65 + ntex.g * 0.35;
		col = mix(rock_dark, rock_lit, wrap_ndl * 0.72 + hemi * 0.28) * (0.72 + 0.52 * crag);
		col += vec3(0.38, 0.28, 0.22) * broad_spec * 0.12;
		float crack = smoothstep(0.46, 0.90, v_heat + (0.5 - ntex2.r) * 0.20);
		vec3 lava = mix(vec3(0.72, 0.09, 0.01), vec3(1.0, 0.46, 0.05), smoothstep(0.28, 0.72, crack));
		vec3 hot_lava = mix(lava, vec3(1.0, 0.82, 0.28), smoothstep(0.76, 1.0, crack));
		col = mix(col, hot_lava, crack * 0.90);
		emissive = hot_lava * crack * 1.15 + tint.rgb * fresnel * 0.22 * v_heat;
	} else if (v_mat < 0.83) {
		// Aged carved bone / ivory with dark violet-umber crevices & restrained rim.
		vec3 bone_dark = mix(vec3(0.11, 0.09, 0.15), shadow_ink.rgb * 0.52, 0.55);
		vec3 bone_lit = vec3(0.68, 0.63, 0.58);
		vec3 bone_rim = mix(tint.rgb, vec3(0.68, 0.44, 1.0), 0.52);
		float grain = 0.82 + 0.32 * ntex.b;
		col = mix(bone_dark, bone_lit, wrap_ndl * 0.80 + hemi * 0.20) * grain;
		col += vec3(0.85, 0.82, 0.78) * spec * 0.18;
		float glow_mask = smoothstep(0.80, 1.0, v_heat);
		col = mix(col, bone_rim, fresnel * 0.42);
		emissive = bone_rim * (fresnel * 0.38 + glow_mask * 0.48);
	} else {
		// Celestial / spectral radiant solid: richly saturated tint with crisp edge glow.
		vec3 deep = mix(shadow_ink.rgb * 0.48, tint.rgb * 0.58, wrap_ndl);
		vec3 core = mix(tint.rgb, vec3(1.0, 0.96, 0.88), 0.36);
		float band = smoothstep(0.42, 0.96, v_heat + (ntex2.g - 0.5) * 0.14);
		col = mix(deep, core, band);
		col += mix(tint.rgb, vec3(1.0), 0.25) * spec * 0.32;
		emissive = mix(tint.rgb * 0.42, core * 0.85, smoothstep(0.52, 1.0, band))
			+ tint.rgb * fresnel * 0.48;
	}

	if (v_fade < 0.02) discard;
	ALBEDO = col + emissive;
	ALPHA = 1.0;
}

shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

// Volumetric energy, roaring fire, vortex curtains, flame walls, ground magma
// fissures, arcane rune sigils, smoothly tapered wakes, crescent slashes,
// feathered wing fire plumes, and ghostly wraith shrouds.
//
// Everything feathers to zero at every border so there are NEVER hard straight
// cuts, sawtooth bottoms, or rectangular boxes.
//
// Vertex channels baked by skill_forms.gd / skill_tableaux.gd:
//   UV.x = along stroke/radius (0..1)
//   UV.y = across stroke (-1..+1) or radial coordinate
//   UV2  = (animation channel ID, per-element phase seed)
//   COLOR.r = heat (0..1)
//   COLOR.g = style mode:
//             0.00 = Roaring volumetric fire / plasma curtain
//             0.33 = Smooth tapered slipstream / wake / slash arc
//             0.67 = Ground fissure / molten coal bed / rune sigil
//             1.00 = Feathered wing plume / ethereal grave mist
//   COLOR.a = opacity multiplier

uniform vec4 tint : source_color = vec4(1.0, 0.58, 0.34, 1.0);
uniform vec4 shadow_ink : source_color = vec4(0.70, 0.04, 0.13, 1.0);
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D rune_tex : filter_linear_mipmap, repeat_disable;
uniform float fade_mul : hint_range(0.0, 1.0) = 1.0;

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
const int BLOB = 28;

varying float v_heat;
varying float v_style;
varying float v_seed;
varying float v_alpha;
varying float v_t;
varying float v_edge;
varying float v_blob;
varying vec3 v_local_pos;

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
	float alpha = COLOR.a;
	float fade = 1.0 - smoothstep(0.80, 1.0, t);
	float punch = 1.0 - pow(1.0 - t, 3.0);
	float edge = 1.0;

	if (mode == WAKE) {
		// Smoothly wrapped tapered slipstream behind moving bolts.
		p.xy = turn(p.xy, age * 9.0 + seed) * size_m;
		p.z *= min(span * max(0.05, t), min(5.8, 1.35 + size_m * 6.5));
		fade = 1.0;
	} else if (mode == SPIN) {
		p *= size_m;
		p.xz = turn(p.xz, age * 18.0);
		p.xy = turn(p.xy, 0.24 * cos(age * 7.5));
		fade = 1.0;
	} else if (mode == COMET) {
		p *= size_m;
		if (COLOR.g < 0.55) {
			// Curved parabola wake (INSTANCE_CUSTOM.y stores chord lift).
			float is_smoke = COLOR.g > 0.25 ? 1.0 : 0.0;
			float lag = min(t, is_smoke > 0.5 ? 0.52 : 0.28) * UV.x;
			vec3 up = vec3(MODEL_MATRIX[0].y, MODEL_MATRIX[1].y, MODEL_MATRIX[2].y);
			float billow = 1.0 + UV.x * (is_smoke > 0.5 ? 1.25 : 0.45);
			p.xy *= billow;
			p.xy = turn(p.xy, 0.35 * sin(seed + 11.0 * UV.x - 7.0 * TIME));
			p.z += span * lag;
			p += up * (4.0 * INSTANCE_CUSTOM.y * lag * (2.0 * t - lag - 1.0));
			fade = smoothstep(0.0, 0.06, t);
		} else {
			p.xy = turn(p.xy, 8.0 * t);
			fade = 1.0;
		}
	} else if (mode == BURST) {
		p *= size_m * (0.14 + 0.88 * punch);
		fade = 1.0 - smoothstep(0.28 + 0.25 * fract(seed), 1.0, t);
		heat += 0.25 * (1.0 - punch);
	} else if (mode == WHIRL || mode == CUT) {
		p *= size_m;
		if (mode == WHIRL) {
			p.xz = turn(p.xz, TAU * t * 1.45 + seed);
			p.y += sin(seed + t * TAU) * 0.08;
			fade = 1.0 - smoothstep(0.68, 1.0, t);
		} else {
			float dist = UV.x - punch;
			edge = 1.0 - smoothstep(0.0, 0.32, abs(dist));
			fade *= (1.0 - smoothstep(0.02, 0.32, dist)) * smoothstep(0.0, 0.14, t);
			heat += 0.28 * edge;
			p.xz = turn(p.xz, (punch - 0.5) * 0.42);
		}
	} else if (mode == CRACK) {
		// Ground magma fissure trench: expands cleanly across span and fades smoothly.
		p.z *= span;
		p.x *= size_m;
		float open = smoothstep(0.0, 0.18, t) * (1.0 - smoothstep(0.72, 1.0, t));
		p.y += 0.035;
		fade = open;
		heat += 0.26 * (1.0 - smoothstep(0.0, 0.45, t));
	} else if (mode == THREAD) {
		p.xy = turn(p.xy, age * 6.5 + seed) * size_m;
		p.y += min(0.65, span * 0.12) * sin(UV.x * PI);
		p.z *= span;
		float pulse = UV.x - (1.45 * t - 0.20);
		float wave_p = exp(-pulse * pulse * 48.0);
		heat += 0.40 * wave_p;
		fade = (0.72 + 0.28 * cos(10.0 * pulse)) * smoothstep(0.0, 0.08, t) * (1.0 - smoothstep(0.84, 1.0, t));
	} else if (mode == SEAL || mode == COUNTDOWN) {
		p.xz *= size_m;
		if (mode == COUNTDOWN) {
			p.xz *= 1.0 - t * 0.92;
			fade = smoothstep(0.0, 0.08, t) * (1.0 - smoothstep(0.92, 1.0, t));
		} else {
			float pulse = 0.08 * sin(6.0 * age - seed);
			heat += pulse;
			fade = smoothstep(0.0, 0.10, t) * (1.0 - smoothstep(0.90, 1.0, t));
		}
	} else if (mode == WAVE) {
		float expand = 0.08 + 0.92 * pow(t, 0.78);
		p.xz *= size_m * expand;
		p.y *= sin(pow(t, 0.65) * PI) * (0.9 + 0.2 * sin(seed + age * 14.0));
		fade = smoothstep(0.0, 0.08, t) * (1.0 - smoothstep(0.76, 1.0, t));
	} else if (mode == RAIN) {
		float drop = fract(TIME * 2.65 + seed);
		p.xz *= size_m;
		p.y += (1.0 - drop) * 6.2;
		p.z += 0.16 * p.y;
		fade = smoothstep(0.0, 0.12, drop) * (1.0 - smoothstep(0.95, 1.0, t));
	} else if (mode == FUNNEL) {
		float sway = 0.12 * sin(5.8 * age + p.y * 1.4 + seed);
		p.xz = turn(p.xz, age * (4.6 + 2.2 * fract(seed * 3.0)) + p.y * 0.35);
		p.x += sway;
		float open = smoothstep(0.0, 0.16, age);
		p.xz *= size_m * (0.68 + 0.32 * open);
		p.y *= open;
		fade = smoothstep(0.0, 0.10, t) * (1.0 - smoothstep(0.84, 1.0, t));
	} else if (mode == WALL) {
		p.z *= span;
		float wave_x = 0.16 * UV.x * sin(5.2 * UV.x + seed - age * 7.5);
		p.x += wave_x;
		float open = smoothstep(0.0, 0.16, age);
		p.y *= size_m * (0.86 + 0.14 * sin(6.5 * age + seed)) * open;
		fade = open * (1.0 - smoothstep(0.86, 1.0, t));
	} else if (mode == CINDER) {
		p.xz *= size_m;
		float open = smoothstep(0.0, 0.14, age);
		p.x += 0.14 * UV.x * sin(seed + 6.5 * age - 5.0 * UV.x);
		p.y *= (0.88 + 0.24 * sin(seed + 9.0 * age)) * open;
		fade = open * (1.0 - smoothstep(0.84, 1.0, t));
	} else if (mode == PLUME || mode == WING_FLAP) {
		float sgn = p.x >= 0.0 ? 1.0 : -1.0;
		float flap = sin(TIME * 9.5 - seed * 1.1) * 0.34;
		float span_x = max(0.0, abs(p.x) - 0.08);
		float ang = flap * smoothstep(0.0, 0.8, span_x);
		vec2 bent = turn(vec2(span_x * sgn, p.y - 1.35), ang * sgn);
		p.x = sgn * 0.08 + bent.x;
		p.y = 1.35 + bent.y + (mode == WING_FLAP ? 0.25 * t : 0.0);
		p.xz *= size_m;
		fade = 1.0 - smoothstep(0.68, 1.0, t);
	} else if (mode == SPIRIT) {
		float sway = 0.06 * sin(3.9 * TIME + seed) * (1.0 - smoothstep(0.15, 0.72, p.y));
		p.x += sway;
		p.y += 0.048 * sin(3.1 * TIME);
		p *= size_m;
		fade = 1.0;
	} else if (mode == REEL || mode == CHAIN) {
		float radius = mode == REEL ? size_m * 0.25 : size_m;
		float reach = mode == REEL ? -span * t : span;
		p.z *= reach;
		p.xy *= radius;
		fade = 1.0;
	} else if (mode == RIB) {
		float emerge = smoothstep(0.0, 0.24, t * 4.0);
		p.xz *= size_m;
		p.y *= emerge;
		fade = emerge * (1.0 - smoothstep(0.82, 1.0, t));
	} else if (mode == BLOB) {
		// Organic billowing fireball / plasma cloud: smooth multi-frequency boiling lobes.
		float w1 = sin(p.x * 4.9 + seed * 3.1 + TIME * 5.2) * cos(p.y * 4.4 - TIME * 6.4 + seed) * sin(p.z * 4.6 - seed * 2.3 + TIME * 4.7);
		float w2 = sin(p.x * 8.8 - p.z * 7.6 + TIME * 7.8 + seed * 5.0) * 0.45;
		p += NORMAL * (w1 + w2) * 0.14;
		fade = 1.0;
	}

	VERTEX = p;
	v_heat = heat;
	v_style = COLOR.g;
	v_seed = seed;
	v_alpha = alpha * fade;
	v_t = t;
	v_edge = edge;
	v_blob = mode == BLOB ? 1.0 : 0.0;
	v_local_pos = p;
}

void fragment() {
	float u = clamp(UV.x, 0.0, 1.0);
	float v = UV.y;
	float heat = v_heat;
	float alpha = v_alpha;
	vec3 col;

	if (v_blob > 0.5) {
		// Soft churning multi-lobe volumetric explosion fire/soul cloud (zero bubble outline!).
		vec2 fp1 = vec2(v_local_pos.x * 0.88 + v_local_pos.z * 0.56 + v_seed * 0.19, v_local_pos.y * 1.18 - TIME * 1.65);
		vec2 fp2 = vec2(v_local_pos.z * 1.48 - v_local_pos.x * 0.74 - v_seed * 0.27, v_local_pos.y * 2.25 - TIME * 2.55);
		vec3 n1 = texture(noise_tex, fp1).rgb;
		vec3 n2 = texture(noise_tex, fp2 + (n1.rg - 0.5) * 0.36).rgb;
		float turb = n1.r * 0.56 + n2.g * 0.44;
		float ndv = abs(dot(normalize(NORMAL), normalize(VIEW)));
		float cool = 1.0 - fade_mul;
		float soft_edge = smoothstep(0.08, 0.62, ndv + (turb - 0.46) * 0.56);
		float core = clamp(ndv * 0.52 + turb * 0.64 + (1.0 - clamp(v_local_pos.y, 0.0, 1.2) * 0.34) * 0.30 - cool * 0.68, 0.0, 1.25);
		if (v_style < 0.50) {
			vec3 soot = mix(vec3(0.06, 0.038, 0.038), shadow_ink.rgb * 0.35, turb);
			vec3 deep = mix(shadow_ink.rgb, tint.rgb * 0.94, smoothstep(0.16, 0.58, core));
			vec3 hot = mix(tint.rgb, vec3(1.0, 0.88, 0.44), smoothstep(0.64, 1.08, core));
			col = mix(soot, mix(deep, hot, smoothstep(0.42, 0.94, core)), smoothstep(0.08, 0.42, core));
			col *= 0.86 + 0.58 * smoothstep(0.76, 1.18, core);
		} else {
			vec3 deep = mix(shadow_ink.rgb * 0.36, tint.rgb * 0.74, smoothstep(0.16, 0.62, core));
			vec3 hot = mix(tint.rgb * 0.88, mix(tint.rgb, vec3(0.95, 0.78, 1.0), 0.52), smoothstep(0.68, 1.12, core));
			col = mix(deep, hot, smoothstep(0.46, 0.96, core)) * (0.76 + 0.32 * smoothstep(0.76, 1.16, core));
		}
		float wisp_cut = smoothstep(0.10 + cool * 0.46, 0.56 + cool * 0.32, turb + ndv * 0.32);
		alpha *= soft_edge * wisp_cut * 0.94;
	} else if (v_style < 0.17) {
		// Style 0: Rich saturated roaring volumetric fire / plasma curtain.
		// Dark charcoal soot tip -> deep crimson -> blazing orange -> gold core (no white blowout!).
		vec2 flow1 = vec2(v * 0.65 + v_seed * 0.13, u * 1.55 - TIME * 1.35);
		vec2 flow2 = vec2(v * 1.25 - v_seed * 0.21, u * 2.85 - TIME * 2.05);
		vec3 n1 = texture(noise_tex, flow1).rgb;
		vec3 n2 = texture(noise_tex, flow2 + (n1.rg - 0.5) * 0.28).rgb;
		float turb = n1.r * 0.58 + n2.g * 0.42;

		float foot = smoothstep(0.0, 0.16, u);
		float side_env = 1.0 - smoothstep(0.30, 0.98, abs(v) + (turb - 0.5) * 0.34 * u);
		float tip_cut = smoothstep(0.0, 0.46, (1.0 - u) + (turb - 0.46) * 0.66);
		float density = foot * side_env * tip_cut;

		float core = clamp(heat * 0.52 + (1.0 - u) * 0.52 + turb * 0.30 - abs(v) * 0.28, 0.0, 1.25);
		vec3 smoke_edge = mix(shadow_ink.rgb * 0.22, vec3(0.08, 0.045, 0.04), smoothstep(0.55, 0.95, u));
		vec3 deep = mix(shadow_ink.rgb, tint.rgb * 0.88, smoothstep(0.18, 0.58, core));
		vec3 hot = mix(tint.rgb * 0.96, vec3(1.0, 0.84, 0.36), smoothstep(0.68, 1.12, core));
		col = mix(smoke_edge, mix(deep, hot, smoothstep(0.46, 0.96, core)), smoothstep(0.10, 0.44, core));
		// Subtle HDR lift ONLY on the hottest incandescent base/heart!
		col *= 0.82 + 0.52 * smoothstep(0.82, 1.22, core);
		alpha *= smoothstep(0.06, 0.58, density) * 0.90;
	} else if (v_style < 0.50) {
		// Style 1: Smooth tapered wake / comet smoke-fire / crescent slash arc.
		float across = abs(v);
		vec2 flow = vec2(u * 2.2 - TIME * 2.4, v * 0.65 + v_seed * 0.37);
		vec3 n = texture(noise_tex, flow).rgb;
		float streak = 0.62 + 0.52 * n.r;
		float head_in = smoothstep(0.0, 0.18, u);
		float tail_out = pow(max(0.0, 1.0 - u), 1.4);
		float width_env = max(0.0, 1.0 - across);
		float mask = head_in * tail_out * smoothstep(0.0, 0.76, width_env * streak);
		float hot = clamp(heat * 0.60 + width_env * 0.38 * (1.0 - u * 0.55) + (n.g - 0.5) * 0.24, 0.0, 1.2);
		vec3 outer = mix(shadow_ink.rgb * 0.48, tint.rgb * 0.90, smoothstep(0.14, 0.64, hot));
		vec3 inner = mix(tint.rgb, vec3(1.0, 0.94, 0.82), smoothstep(0.72, 1.12, hot));
		col = mix(outer, inner, smoothstep(0.54, 0.98, hot)) * (0.76 + 0.48 * smoothstep(0.78, 1.18, hot));
		alpha *= clamp(mask, 0.0, 1.0);
	} else if (v_style < 0.83) {
		// Style 2: Ground fissure / molten coal bed / delicate procedural elemental sigil.
		// v_seed < 25  : organic molten scorch / swirling vortex disc (NO clock ticks!)
		// 25 <= v_seed < 50 : crisp arcane elemental targeting sigil (for tells!)
		// v_seed >= 50 : linear fissure / flame-wall coal bed strip
		if (v_seed < 25.0) {
			vec2 p = UV * 2.0 - 1.0;
			float r = length(p);
			float edge_soft = 1.0 - smoothstep(0.68, 1.0, r);
			vec2 nuv = p * 1.35 + vec2(TIME * 0.06, -TIME * 0.05);
			vec3 n1 = texture(noise_tex, nuv).rgb;
			vec3 n2 = texture(noise_tex, p * 2.6 - vec2(TIME * 0.09, TIME * 0.07)).rgb;
			float vein = 1.0 - abs(n1.r * 2.0 - 1.0);
			float cracks = smoothstep(0.66, 0.90, vein) * (0.5 + 0.5 * n2.g);
			float rim = smoothstep(0.62, 0.78, r) * (1.0 - smoothstep(0.84, 0.98, r)) * (0.5 + 0.5 * n2.r);
			float core_glow = smoothstep(0.80, 0.0, r) * (0.35 + 0.65 * cracks);
			vec3 scorch = mix(vec3(0.05, 0.032, 0.03), shadow_ink.rgb * 0.42, 0.45);
			vec3 molten = mix(shadow_ink.rgb, mix(tint.rgb, vec3(1.0, 0.86, 0.42), smoothstep(0.45, 0.96, cracks + heat * 0.15)), clamp(cracks * 1.15 + rim * 0.45, 0.0, 1.0));
			float lit = clamp(cracks * 1.2 + rim * 0.55 + core_glow * 0.45, 0.0, 1.0);
			col = mix(scorch, molten * (0.85 + 0.55 * lit), lit);
			alpha *= clamp((smoothstep(0.92, 0.30, r) * 0.56 + lit * 0.76) * edge_soft, 0.0, 1.0);
		} else if (v_seed < 50.0) {
			// Crisp arcane targeting sigil drawn procedurally (no chunky clock bars!).
			vec2 p = UV * 2.0 - 1.0;
			float r = length(p);
			float ang = atan(p.y, p.x);
			float edge_soft = 1.0 - smoothstep(0.92, 1.0, r);
			vec3 n1 = texture(noise_tex, p * 1.8 + vec2(TIME * 0.08, -TIME * 0.06)).rgb;
			float outer_ring = 1.0 - smoothstep(0.012, 0.036, abs(r - 0.90));
			float inner_ring = 1.0 - smoothstep(0.010, 0.028, abs(r - 0.66));
			float dashes = smoothstep(0.35, 0.65, cos(ang * 12.0 + TIME * 0.8));
			float hairline = (1.0 - smoothstep(0.008, 0.022, abs(r - 0.78))) * dashes * 0.72;
			float cross_s = (1.0 - smoothstep(0.009, 0.026, abs(sin(ang * 2.0)))) * smoothstep(0.18, 0.25, r) * (1.0 - smoothstep(0.54, 0.66, r)) * 0.62;
			float fill = smoothstep(0.90, 0.15, r) * (0.14 + 0.16 * n1.r);
			float sigil = clamp(outer_ring + inner_ring * 0.85 + hairline + cross_s, 0.0, 1.0);
			vec3 base = shadow_ink.rgb * 0.45;
			vec3 line_col = mix(tint.rgb * 0.95, vec3(1.0, 0.92, 0.72), 0.25) * 1.12;
			col = mix(base, line_col, sigil);
			alpha *= clamp((fill + sigil * 0.92) * edge_soft, 0.0, 1.0);
		} else {
			// Linear fissure / flame-wall coal bed strip (u=along 0..1, v=-1..1 across).
			float across = abs(v);
			float end_fade = smoothstep(0.0, 0.08, u) * smoothstep(1.0, 0.92, u);
			float side_fade = 1.0 - smoothstep(0.28, 0.98, across);
			vec2 nuv = vec2(u * 4.8, v * 0.85 + TIME * 0.04);
			vec3 n1 = texture(noise_tex, nuv).rgb;
			vec3 n2 = texture(noise_tex, nuv * 2.1 + vec2(-TIME * 0.08, 0.13)).rgb;
			float crack_core = 1.0 - smoothstep(0.0, 0.44, across + (n1.r - 0.5) * 0.46);
			float coal_glow = smoothstep(0.32, 0.85, n2.g) * side_fade;
			vec3 scorch = vec3(0.05, 0.032, 0.028);
			vec3 molten = mix(shadow_ink.rgb, mix(tint.rgb * 0.95, vec3(1.0, 0.82, 0.34), smoothstep(0.42, 0.96, crack_core)), clamp(crack_core * 1.1 + coal_glow * 0.35, 0.0, 1.0));
			col = mix(scorch, molten * (0.85 + 0.62 * crack_core), clamp(crack_core * 1.1 + coal_glow * 0.55, 0.0, 1.0));
			alpha *= clamp((side_fade * 0.68 + crack_core * 0.92) * end_fade, 0.0, 1.0);
		}
	} else {
		// Style 3: Feathered wing plumes / ghostly spectral mist wisps.
		vec2 flow = vec2(u * 1.6 - TIME * 1.5, v * 0.9 + v_seed * 0.29);
		vec3 n = texture(noise_tex, flow).rgb;
		float wisp = n.r * 0.65 + n.g * 0.35;
		float along_env = smoothstep(0.0, 0.20, u) * smoothstep(1.0, 0.24, u + (wisp - 0.5) * 0.38);
		float across_env = max(0.0, 1.0 - abs(v));
		float mask = along_env * smoothstep(0.0, 0.78, across_env * (0.68 + 0.62 * wisp));
		vec3 deep = mix(shadow_ink.rgb * 0.42, tint.rgb * 0.82, smoothstep(0.18, 0.65, heat + across_env * 0.28));
		vec3 bright = mix(tint.rgb * 0.92, vec3(1.0, 0.95, 0.90), smoothstep(0.68, 1.12, heat + across_env * 0.32));
		col = mix(deep, bright, smoothstep(0.46, 0.98, heat + across_env * 0.28)) * (0.78 + 0.42 * smoothstep(0.72, 1.15, across_env * heat));
		alpha *= clamp(mask, 0.0, 1.0);
	}

	alpha *= fade_mul;
	if (alpha < 0.015) discard;
	ALBEDO = col;
	ALPHA = clamp(alpha, 0.0, 1.0);
}

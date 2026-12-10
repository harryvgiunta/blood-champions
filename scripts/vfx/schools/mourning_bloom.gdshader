shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// Stages: gather, release, flight, contact, burst (driver supplies phase).
uniform int stage_id = 0;
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform vec4 plum : source_color = vec4(0.245, 0.119, 0.253, 1.0);
uniform vec4 dusk : source_color = vec4(0.555, 0.351, 0.637, 1.0);
uniform vec4 mourning_silk : source_color = vec4(0.813, 0.661, 0.802, 1.0);
uniform vec4 wax : source_color = vec4(0.968, 0.890, 0.737, 1.0);
uniform vec4 pollen : source_color = vec4(0.918, 0.644, 0.405, 1.0);
uniform vec4 root_bark : source_color = vec4(0.290, 0.188, 0.197, 1.0);

varying float wither;

vec2 roll(vec2 p, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec2(c*p.x - s*p.y, s*p.x + c*p.y);
}

void vertex() {
	float t = UV.x;
	float k = UV2.x;
	int part = int(UV2.y + 0.5);
	vec3 p = VERTEX;
	wither = 0.0;
	if (stage_id == 4 || stage_id == 3) {
		float open = smoothstep(0.085 + 0.075*k, 0.43 + 0.12*k, phase);
		float sag = smoothstep(0.60 + 0.095*k, 0.985, phase);
		float rise = smoothstep(0.0, 0.21, phase);
		if (part == 0 || part == 1) {
			// The seam lets go at its foot first; the heavy lip catches up last.
			float peel = smoothstep(0.0, 1.0, clamp(open * 1.26 - t * 0.26, 0.0, 1.0));
			p = mix(CUSTOM0.xyz, VERTEX, peel);
			vec2 r = normalize(CUSTOM0.xz + vec2(0.0001));
			NORMAL = normalize(mix(vec3(r.x, 0.18, r.y), NORMAL, peel));
			p.xz = roll(p.xz, 0.16 * sag * t * (0.3 + k));
			p.y -= sag * t*t * (0.25 + 0.28*k);
			p.xz += r * sag * sag * (0.035 + 0.06*k);
			p.y -= (1.0 - rise) * 0.5 + sag*sag * 0.24;
		} else if (part == 4 || part == 6) {
			float dig = smoothstep(0.0, 0.18 + 0.09*k, phase);
			float close = float(stage_id == 3);
			float size = mix(1.0, 0.44, close);
			p.xz *= mix(0.68, 1.0, dig);
			p.y -= size * ((1.0 - dig) * 0.34 + sag*sag * 0.32);
			if (part == 6) {
				float hop = clamp((phase - 0.015*k) / (0.44 + 0.12*k), 0.0, 1.0);
				p.y += size * 0.72 * hop * (1.0 - hop);
				p.xz *= 1.0 + 0.23*hop;
				p.y -= size * hop*hop * 0.28;
			}
		} else if (part == 2) {
			p = mix(CUSTOM0.xyz, VERTEX, open) * 0.75;
			p.y += 0.055 - 0.21 * sag * sag;
		} else {
			p *= mix(0.38, 1.0, open);
			p.y -= 0.16 * (1.0 - rise) + 0.36 * sag*sag;
		}
		wither = smoothstep(0.78 + 0.055*k, 1.0, phase);
	} else {
		// Local -Y trails along the cast; gravity remains down when the rig
		// pitches. The loose skirt sagging off the pod identifies it in flight.
		vec3 down = -normalize(vec3(MODEL_MATRIX[0].y, MODEL_MATRIX[1].y, MODEL_MATRIX[2].y));
		float pendant = float(part == 3);
		float load = pendant * t*t;
		float a = 0.0;
		if (stage_id == 0) {
			float cinch = smoothstep(0.16 + 0.09*k, 0.94, phase);
			float dip = sin(phase * PI);
			a = -0.9 * (1.0 - cinch) + 0.16 * dip;
			p.xz *= 1.0 + load * 1.05 * (1.0 - cinch);
			p.x += 0.105 * (1.0 - cinch) + 0.075 * load * dip;
			p *= mix(0.37, 1.0, smoothstep(0.0, 0.61, phase));
			p += down * (0.10 * dip + load * (0.23 - 0.09 * cinch));
			p.y += 0.12 + 0.08 * cinch;
		} else if (stage_id == 1) {
			float snap = smoothstep(0.0, 0.52 + 0.12*k, phase);
			p = mix(CUSTOM0.xyz, VERTEX, snap);
			p.xz *= 1.0 + 0.24 * phase;
			a = 0.36 * snap;
			p.y += 0.18 - 0.15 * phase;
			p += down * (0.14 * load + 0.28 * phase*phase);
			wither = smoothstep(0.35, 1.0, phase);
		} else {
			a = 2.8 * TIME;
			p.xz = roll(p.xz, a + 0.21 * load * sin(10.0*TIME + 5.0*k - 2.8*t));
			p += down * (0.18 * load);
			p.y += 0.022 * load * sin(TIME*8.0 + 6.0*k - 3.0*t);
		}
		if (stage_id != 2) {
			p.xz = roll(p.xz, a);
		}
		NORMAL.xz = roll(NORMAL.xz, a);
	}
	VERTEX = p;
}

// Band limiting keeps the capillaries from aliasing into sequin noise at range.
float tracer(float x, float half_width) {
	float aa = max(fwidth(x), 0.0008);
	return 1.0 - smoothstep(half_width, half_width + aa, abs(x));
}

void fragment() {
	float t = UV.x;
	float s = 2.0 * UV.y - 1.0;
	float k = UV2.x;
	int part = int(UV2.y + 0.5);
	float dry = 0.48*(1.0-t) + 0.28*(1.0-abs(s)) + 0.12*sin(16.0*t + 7.0*s + 5.0*k) + 0.12;
	if (wither > 0.001 && wither * 1.16 > dry) {
		discard;
	}
	vec3 pigment;
	float glint = 0.0;
	float rough = 0.62;
	if (part <= 3) {
		float standard = float(part == 1);
		float husk = float(part == 2);
		float blade = abs(s + 0.055*sin(8.0*t + 2.0*k)*sin(PI*t));
		float lobes = sin(8.0*t + 5.0*s + 1.8*k);
		float throat = exp(-blade*blade * (6.0 + 22.0*t)) * (1.0 - smoothstep(0.30, 0.77, t));
		float lip = smoothstep(0.79 + 0.045*lobes, 0.985, blade);
		float wash = smoothstep(0.05, 0.91, 0.65*t + 0.41*blade + 0.08*lobes);
		pigment = mix(plum.rgb, dusk.rgb, wash * (0.96 - 0.45*husk));
		pigment = mix(pigment, mourning_silk.rgb, clamp(0.16*t + standard*(0.30+0.40*t) + k*0.11, 0.0, 1.0));
		pigment = mix(pigment, wax.rgb, 0.79*throat + (1.0-throat)*lip*(0.44 + 0.23*husk));
		// Bifurcating lines run from a fleshy ivory keel out into the silk.
		float ribs = t*7.0 - 1.42*pow(blade, 0.8) - 0.25*blade*blade + 0.13*sin(7.0*t+k);
		float rib = tracer(fract(ribs + 0.5)-0.5, 0.021) * (1.0-smoothstep(0.08,0.4,fwidth(ribs)));
		float twig = tracer(fract(2.0*ribs + 0.7*blade + 0.5)-0.5, 0.014) * (1.0-smoothstep(0.04,0.22,fwidth(ribs)));
		pigment = mix(pigment, plum.rgb, (rib*0.43 + twig*0.18*smoothstep(0.27,0.69,blade)) * smoothstep(0.06,0.22,t) * (1.0-0.5*lip));
		float keel = tracer(blade, 0.014 + 0.035*(1.0-t));
		pigment = mix(pigment, wax.rgb, keel*(0.50 + 0.37*throat));
		if (!FRONT_FACING) {
			pigment = mix(pigment, dusk.rgb, 0.16);
		}
		glint = keel*0.17 + lip*0.065 + throat*0.08;
		rough = mix(0.68, 0.39, keel + (1.0-keel)*throat);
	} else if (part == 5) {
		pigment = mix(plum.rgb, pollen.rgb, smoothstep(0.37,0.70,t));
		pigment = mix(pigment, wax.rgb, smoothstep(0.58, 0.99, t)*0.81);
		glint = 0.13 + 0.09*t;
		rough = 0.48;
	} else {
		float furrow = 0.5 + 0.5*sin(UV.y*TAU*5.0 + 5.0*t + 2.9*sin(7.0*t+k));
		pigment = mix(root_bark.rgb, dusk.rgb, 0.22*(1.0-t) + 0.16*furrow);
		pigment = mix(pigment, mourning_silk.rgb, 0.31*smoothstep(0.65,0.98,furrow) * (0.35 + 0.65*sin(PI*t)));
		if (part == 6) {
			pigment = root_bark.rgb * (0.71 + 0.42*furrow);
		}
		rough = 0.89;
	}
	ALBEDO = pigment;
	ROUGHNESS = rough;
	EMISSION = pigment * (0.22 + glint);
}

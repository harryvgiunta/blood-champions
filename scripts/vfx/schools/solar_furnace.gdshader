shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled;

// Single opaque cut-paint pass. Soot can occlude the fire and the world can
// show through a split tongue, even with compatibility rendering and no glow.
uniform int beat = 2; // KilnMesh: gather, release, flight, contact, burst
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform vec4 charcoal : source_color = vec4(0.105, 0.069, 0.084, 1.0);
uniform vec4 oxide : source_color = vec4(0.37, 0.145, 0.105, 1.0);
uniform vec4 lacquer : source_color = vec4(0.78, 0.17, 0.052, 1.0);
uniform vec4 tangerine : source_color = vec4(1.0, 0.47, 0.068, 1.0);
uniform vec4 yolk : source_color = vec4(1.0, 0.81, 0.21, 1.0);
uniform vec4 limewash : source_color = vec4(1.0, 0.959, 0.77, 1.0);
uniform vec4 ash : source_color = vec4(0.52, 0.43, 0.415, 1.0);

varying vec3 grain_coord;
varying float clock;
varying float cooling;

vec2 roll(vec2 v, float a) {
	float c = cos(a), s = sin(a);
	return vec2(c*v.x - s*v.y, s*v.x + c*v.y);
}

void vertex() {
	vec3 v = VERTEX;
	grain_coord = v;
	float seed = UV2.y;
	float p = phase;
	float u = UV.x;
	clock = (beat == 2) ? TIME : phase;
	cooling = 0.0;
	if (UV2.x < 0.5) {
		// Off-axis end-over-end roll. Only the raised plate crowns heave;
		// their common molten borders stay welded through the tumble.
		float heat = 0.5 + 0.5 * sin(clock * 6.4 + seed * 5.6);
		v += normalize(v) * (1.0 - UV.y) * (0.028 * heat);
		float turn = (beat == 2) ? clock * 5.4 : p * (1.2 + 1.9 * p);
		v.yz = roll(v.yz, turn);
		v.xy = roll(v.xy, turn * 0.43 - 0.52);
		if (beat == 0) {
			v *= mix(0.11, 1.0, smoothstep(0.0, 0.93, p));
			v.y += 0.15 * p * p;
		}
	} else if (UV2.x > 1.5) {
		// UV holds the resting position of each lobe/fragment in the hit plane.
		// The vertex position is relative to its own pivot, so the coal chips
		// actually turn end over end instead of just orbiting the blast.
		float reach = (beat == 4) ? 1.0 : 0.48;
		float kick = 1.0 - pow(1.0 - p, 4.0);
		if (UV2.x > 3.5) {
			v *= (0.72 + 0.34 * sin(12.0 * p)) * (1.0 - smoothstep(0.06, 0.34, p));
			v.y += 0.12 * reach;
			cooling = smoothstep(0.06, 0.32, p);
		} else if (UV2.x > 2.5) {
			v.yz = roll(v.yz, seed * 15.0 + p * (3.2 + seed * 8.0));
			v.xy = roll(v.xy, p * 6.8 + seed * 8.0);
			v *= 1.0 - smoothstep(0.64 + seed * 0.18, 1.0, p);
			v.y += reach * (0.09 + (1.2 + seed * 0.8) * p - 1.24 * p * p);
			cooling = smoothstep(0.16 + seed * 0.38, 1.0, p);
		} else {
			float swell = smoothstep(seed * 0.085, 0.38 + seed * 0.12, p);
			v.xz = roll(v.xz, (seed - 0.5) * p * 2.3);
			v *= (0.17 + 0.83 * swell) * (1.0 + 0.16 * p);
			v.y += reach * (0.1 + 0.16 * kick + (0.10 + seed * 0.22) * p * p);
			cooling = smoothstep(0.12 + seed * 0.25, 0.80 + seed * 0.19, p);
		}
		v.xz += UV * kick;
	} else if (beat == 0) {
		float draw = smoothstep(0.14 * seed, 1.0, p);
		v.xz = roll(v.xz, (1.0 - draw) * (1.6 + u));
		v *= mix(1.12, 0.41, draw * draw);
		v.y += 0.15 * p * p;
	} else if (beat == 1) {
		float vent = 1.0 - pow(1.0 - p, 3.0);
		v.xz *= mix(0.36, 1.14, vent);
		v.y = v.y * (0.34 + 0.66 * vent) + 0.14 * vent;
		cooling = smoothstep(0.16 + seed * 0.13, 0.84 + 0.14 * seed, p);
	} else if (beat == 2) {
		float lap = 4.6 * TIME - 7.3 * u + 6.0 * seed;
		v.xz = roll(v.xz, (0.13 + 0.54 * u) * sin(lap));
		v.z += u * (0.06 * sin(lap - 1.1));
		v.y += 0.10 * u * cos(lap);
	} else if (beat == 4) {
		float peel = smoothstep(0.0, 0.43 + 0.12 * seed, p);
		v.xz *= mix(0.13, 1.0, peel);
		v.y *= mix(0.17, 1.0, peel);
		v.y += 0.14 * u * p * p;
		cooling = smoothstep(0.22 + 0.17 * seed, 0.87 + 0.1 * seed, p);
	} else {
		// Start with the distal mantle folded up against the normal. The
		// base kicks out first; the rim rolls over and settles at full reach.
		float unfurl = smoothstep(0.0, 0.54 + 0.08 * seed, p * 1.12 - u * 0.07);
		float radius = length(v.xz);
		v.xz *= mix(0.055, 1.0, unfurl);
		v.y = v.y * mix(0.20, 1.0, unfurl) + radius * (1.0 - unfurl) * (0.19 + 0.40 * unfurl);
		v.xz = roll(v.xz, (1.0 - unfurl) * (0.72 + 0.53 * u));
		cooling = smoothstep(0.42 + 0.07 * seed, 1.0, p);
		v.y += (0.045 + 0.15 * seed) * u * cooling;
	}
	VERTEX = v;
}

vec3 temperature(float h) {
	vec3 color = mix(lacquer.rgb, tangerine.rgb, smoothstep(0.10, 0.48, h));
	color = mix(color, yolk.rgb, smoothstep(0.47, 0.70, h));
	return mix(color, limewash.rgb, smoothstep(0.72, 0.90, h));
}

// Two octaves, painted in object space: dark lobes interrupt continuous hot
// bands. The luminous line rides the advancing edge, not the sheet's spine.
float fleck(vec2 q) {
	vec3 k = fract(vec3(q.xyx) * vec3(0.1031, 0.11369, 0.13787));
	k += dot(k, k.yzx + 19.19);
	return fract((k.x + k.y) * k.z);
}

float mottle(vec2 q) {
	vec2 i = floor(q), f = fract(q);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(fleck(i), fleck(i + vec2(1.0, 0.0)), f.x),
		mix(fleck(i + vec2(0.0, 1.0)), fleck(i + vec2(1.0)), f.x), f.y);
}

void fragment() {
	float seed = UV2.y;
	if (UV2.x < 0.5) {
		// Cleavage grain stays pinned to each solid, rather than swimming in
		// world coords. The inclined bevel shows as a hot lip round cold crust.
		vec3 g = grain_coord;
		float grain = sin(dot(g, vec3(27.0, 53.0, 19.0)) + 2.8 * sin(g.z * 23.0 + seed));
		float strata = sin(dot(g, vec3(-53.0, 79.0, 29.0)) + 1.8 * grain);
		float firing = 0.5 + 0.5 * sin(clock * 6.4 + seed * 5.6);
		float crust = UV.y + 0.10 * grain + 0.06 * strata + firing * 0.13;
		vec3 rock = mix(charcoal.rgb, oxide.rgb, clamp(seed * 0.45 + grain * 0.16 + 0.16, 0.0, 1.0));
		float lip = smoothstep(0.72, 0.84, crust);
		vec3 heat = temperature(smoothstep(0.74, 1.12, crust));
		ALBEDO = mix(rock, heat, lip);
	} else if (beat == 4 || beat == 1) {
		vec3 g = grain_coord;
		vec2 curl = vec2(g.x - 0.71 * g.z, g.y + 0.56 * g.z) * 9.0;
		curl += vec2(seed * 21.3 - phase * (0.56 + seed), seed * 8.6 - phase * 2.4);
		float broad = mottle(curl);
		float chipped = mottle(curl * 2.9 + vec2(broad * 2.2, -broad));
		float fuel = 0.74 * broad + 0.26 * chipped;
		float kind = UV2.x;
		if (kind > 3.5) {
			if (fuel < cooling * 1.06) { discard; }
			ALBEDO = temperature(0.64 + 0.5 * fuel - cooling * 0.54);
		} else if (kind > 2.5) {
			float split = dot(normalize(g + vec3(0.0001)), vec3(0.72, 0.36, -0.26));
			ALBEDO = mix(temperature(0.92 - 0.57 * cooling), charcoal.rgb,
				smoothstep(-0.2, 0.28, split + cooling * 0.48));
		} else {
			float edge = 1.0;
			if (kind < 1.5) {
				float spine = 0.63 * sin(11.2 * UV.x + seed * 8.0 - 3.9 * phase);
				edge = 1.0 - abs(1.94 * UV.y - 1.0 + 0.35 * spine);
				// Clip a bitten outer edge and a winding notch near the tip.
				if (edge < (1.0 - fuel) * 0.55 || (UV.x > 0.54 && abs(UV.y - 0.52 - spine * 0.28) < (UV.x - 0.54) * 0.43)) { discard; }
			}
			float erode = (0.24 + 0.81 * cooling) - 0.18 * min(edge, 1.0);
			if (fuel < erode || phase > 0.985) { discard; }
			float fireline = fuel - (0.31 + 0.55 * cooling + 0.10 * seed);
			vec3 soot = mix(charcoal.rgb, ash.rgb, smoothstep(0.26, 0.88, chipped + 0.18 * cooling));
			float luminous = 1.0 - smoothstep(0.028, 0.17, abs(fireline - 0.054));
			vec3 fire = temperature(0.20 + luminous * 0.77 + 0.08 * chipped);
			ALBEDO = mix(soot, fire, smoothstep(-0.054, 0.018, fireline) * (1.0 - smoothstep(0.54, 0.94, cooling)));
		}
	} else {
		float u = UV.x, v = 2.0 * UV.y - 1.0;
		float sweep = 7.5 * u - clock * (beat == 2 ? 4.9 : 6.3) + seed * 8.1;
		// Wide bands of pigment with one displaced white stroke. A wedge cut
		// from the point forks the outer lap, leaving sky between its fingers.
		float drag = sin(sweep + 1.2 * sin(2.4 * u + seed * 3.3));
		float nib = v - 0.20 * drag - 0.09 * sin(2.3 * sweep + 1.6 * v);
		float scratch = sin(17.0 * nib - 6.3 * u + seed * 13.0);
		float edge = abs(nib) + 0.055 * scratch;
		float fork = abs(nib - 0.32 - 0.09 * sin(1.6 * sweep));
		float split = 0.25 * smoothstep(0.49 + 0.18 * seed, 0.96, u);
		float body = min(0.96 - edge, (fork - split) + 0.65 * (1.0 - smoothstep(0.42, 0.80, u)));
		// After contact keep a few long flakes, never a shrinking blast disk.
		float tear = 0.40 + 0.30 * sin(2.8 * sweep + 8.2 * v) + 0.21 * scratch;
		if (body < cooling * (0.69 + tear) || cooling > 0.994) {
			discard;
		}
		float load_value = 0.79 - 0.56 * abs(nib + 0.18) - 0.26 * u + 0.09 * drag;
		load_value += 0.24 * (1.0 - smoothstep(0.06, 0.22, abs(nib + 0.27)));
		vec3 fire = temperature(load_value);
		vec3 clinker = mix(charcoal.rgb, ash.rgb, 0.42 + 0.30 * scratch);
		ALBEDO = mix(fire, clinker, smoothstep(0.12, 0.79, cooling + 0.12 * tear));
	}
}

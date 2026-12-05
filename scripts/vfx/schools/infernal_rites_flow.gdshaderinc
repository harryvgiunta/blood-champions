// All motion is in the committed frame: tangent radius in local XZ and
// metres along +Y. No sampling terrain, absolute elevation or random state.
uniform bool gather = false;
uniform bool mantle = false;
uniform float spread_slope = 0.0;
uniform float first_shower : hint_range(0.0, 1.0) = 1.0;
uniform float column_offset = 0.0;
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform float strength : hint_range(0.0, 1.0) = 1.0;
uniform float reference_width = 1.0;
varying vec3 sulphur_space;
varying float live_heat;

const int DROP = 1;
const int ASH = 2;
const int JET = 3;
const int SURGE = 4;
const int SLAG = 5;
const int BORE = 6;
const int THROAT = 7;
const int ROLL = 8;
const int STEAM = 9;

void move_skin(inout vec3 p, vec2 tag, vec3 pigment, float clock, float veil, vec2 cast_scale, out vec3 space, out float heat) {
	int kind = int(tag.y + 0.5);
	float seed = tag.x;
	vec2 foot = pigment.rg * 2.0 - 1.0;
	float wind = clock * (1.95 - 0.51 * veil) + seed * 18.0;
	float keep = strength;
	float beat = phase;
	float volume = 1.0;
	space = p;
	if (kind == JET) {
		// Compress at the throat, surge down the sector, then tear free of
		// the mouth. Never dilate the arc or slide past its forward limit.
		float r = length(p.xz);
		float open = smoothstep(0.0, 0.29 + seed * 0.08 + veil * 0.10, beat);
		float spent = smoothstep(0.37 + seed * 0.12 + veil * 0.13, 1.0, beat);
		float front = mix(0.11, 1.0, open);
		float reach = mix(r, 0.72 + r * 0.23, spent * 0.74) * front;
		p.xz *= reach / max(r, 0.001);
		p.y = mix(1.12, p.y, 0.54 + open * 0.46) + spent * 0.26;
		keep *= 1.0 - spent;
		space = vec3(pigment.b + space.x * 5.2, space.y * 1.3, space.z * 3.8 + beat * 2.2);
	} else if (kind == ROLL) {
		// A packet entrains at the mouth, tumbles downrange behind the hot
		// front, then rises and dilutes. Its edges open rather than pinch shut.
		float push = smoothstep(seed * 0.07, 0.56 + seed * 0.18, beat);
		float drift = smoothstep(0.37, 1.0, beat);
		vec2 offset = p.xz - foot;
		p.xz = (foot + offset * (0.71 + 0.29 * drift)) * (0.10 + 0.90 * push);
		p.x = clamp(p.x, -abs(p.z) * spread_slope, abs(p.z) * spread_slope);
		p.xz *= min(1.0, 0.985 / max(0.001, length(p.xz)));
		p.y = mix(1.10, p.y, 0.39 + 0.61 * push) + drift * (0.20 + seed * 0.25);
		keep *= (0.30 + 0.70 * smoothstep(0.0, 0.17, beat)) * (1.0 - smoothstep(0.57 + seed * 0.12, 1.0, beat));
		space = vec3(offset.x * 7.4 + beat * 0.39, space.y - beat * 0.66, offset.y * 6.1 + beat * 0.89);
	} else if (kind == THROAT) {
		float drag = smoothstep(0.36 + 0.13 * veil, 0.98, beat);
		float churn = 1.0 + 0.10 * sin(wind + p.z * 46.0);
		p.x *= (1.0 - drag) * churn;
		p.y = mix(1.12, p.y, (1.0 - drag) * churn);
		p.z -= drag * 0.055;
		keep *= 1.0 - drag;
		space = vec3(p.x * 7.0, p.y, p.z * 6.0 + clock * 0.89);
	} else if (kind == SURGE) {
		float shove = smoothstep(0.0, 0.30 + veil * 0.17, beat);
		float vent = smoothstep(0.24 + seed * 0.16, 1.0, beat);
		p.xz = foot * (0.13 + shove * 0.76 + vent * 0.11)
			+ (p.xz - foot) * (0.32 + shove * 0.51 + vent * 0.23);
		p.xz *= min(1.0, 0.986 / max(0.001, length(p.xz)));
		p.y *= 0.27 + 0.73 * shove;
		p.y += vent * (0.32 + 0.34 * seed);
		keep *= 1.0 - smoothstep(0.34 + 0.18 * veil + 0.1 * seed, 0.83 + 0.17 * veil, beat);
		space = vec3(space.x + beat * 0.22, space.y - beat * 0.72, space.z + seed * beat * 0.36);
	} else if (kind == BORE) {
		// +Y is normalized solved length. Flow rolls radially, never past
		// the real endpoint nor through the rock when the cap is showing.
		float u = p.y;
		float bend = sin(wind - u * 23.0 + 1.1 * sin(u * 11.0));
		p.xz *= 0.97 + 0.058 * bend;
		p.xz += vec2(bend, cos(wind - u * 18.0)) * 0.022 * sin(3.14159 * u);
		p.xz *= min(1.0, 0.55 / max(0.001, length(p.xz)));
		space = vec3(p.x * 2.7, u * cast_scale.y * 0.33 - clock * 1.35, p.z * 2.7);
	} else if (kind == DROP || kind == ASH || kind == STEAM) {
		// One epoch per column, shared by grain, wake and touchdown vapour.
		// Keep the rest position fixed while the last red heat drains away.
		float age = fract(clock / 1.5 + column_offset + seed);
		float fall = clamp((age - 0.08) / (0.40 + seed * 0.08), 0.0, 1.0);
		float landed = max(0.0, age - 0.48 - seed * 0.08);
		float lit = smoothstep(0.0, 0.072, age) * step(age, first_shower);
		float spread = smoothstep(0.0, 0.047, landed);
		float cold = smoothstep(0.0, 0.24, landed);
		vec2 offset = p.xz - foot;
		if (kind == STEAM) {
			volume = spread * (1.0 - smoothstep(0.035, 0.27, landed)) * lit;
			// Collapse spent/before-birth vapour, not a full transparent shell
			// still running the fragment shader at each empty rain station.
			p.xz = foot + offset * volume * strength;
			p.y = p.y * volume + min(landed, 0.27) * 1.73;
			keep *= volume;
		} else {
			volume = lit * (1.0 - smoothstep(0.15, 0.27, landed)) * strength;
			float squash = mix(1.0, kind == ASH ? 0.02 : 0.31, spread);
			p.xz = foot + offset * volume * (1.0 + 0.73 * spread);
			p.xz += vec2(0.044 - 0.07 * seed, 0.023) * (1.0 - fall);
			p.y = 0.027 + p.y * volume * squash + (2.1 + 1.05 * seed) * (1.0 - fall * fall);
			keep *= lit * (1.0 - cold);
		}
		space *= vec3(5.7, 2.1, 5.7);
	} else if (kind != SLAG) {
		float puff = sin(wind - p.y * 5.4 + 0.8 * sin(p.z * 6.0));
		p.xz = foot + (p.xz - foot) * (1.0 + puff * (0.062 + veil * 0.055));
		p.x += 0.032 * puff * smoothstep(-0.13, 0.70, p.y);
		space.y -= clock * 0.19;
	}
	if (gather) {
		float draw = smoothstep(0.0, 0.56 + veil * 0.09, beat);
		float pinch = smoothstep(0.59, 1.0, beat);
		p *= 0.59 + 0.47 * draw;
		p.xz *= 1.0 - 0.31 * pinch;
		p.y += 0.064 * draw - 0.092 * pinch;
	}
	if (kind != DROP && kind != ASH && kind != STEAM) {
		p.xz = mix(foot, p.xz, strength);
		p.y *= strength;
	}
	// Keep wide casts smoky instead of making a larger yellow hotplate;
	// shortened rays retain the same axial pigment scale as an open line.
	float width_ratio = clamp(sqrt(cast_scale.x / reference_width), 0.75, 1.45);
	heat = keep * (gather ? 0.72 + 0.28 * beat : 1.0) / width_ratio;
	space.xz *= width_ratio;
	space += vec3(seed * 4.7, 0.0, seed * 6.2);
}

// Continuous, advected value noise. Interpolate the eight corners rather
// than hashing screen pixels: burnt crust travels with the form at both LODs.
vec4 kiln_hash(vec4 x) {
	vec4 h = fract(x * 0.1031);
	h *= h + 33.33;
	return fract(h * (h + h));
}
float clinker(vec3 p) {
	vec3 cell = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n = dot(cell, vec3(1.0, 47.0, 131.0));
	vec4 xy = n + vec4(0.0, 1.0, 47.0, 48.0);
	vec4 z = mix(kiln_hash(xy), kiln_hash(xy + 131.0), f.z);
	return mix(mix(z.x,z.y,f.x), mix(z.z,z.w,f.x), f.y);
}

// One broad noise sample bends this continuous ridge. No second or third
// eight-corner noise lookup just to put fine strata on a moving silhouette.
float folded_strata(vec3 p, float pore) {
	return abs(fract(dot(p, vec3(0.38, -0.61, 0.31)) + pore * 1.31) * 2.0 - 1.0);
}

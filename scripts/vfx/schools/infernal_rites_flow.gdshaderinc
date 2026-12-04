// Shared by the opaque pressure skin and the thinner, later-moving vapour.
// Both sample in the material's own coordinates, never absolute stage height.
uniform bool gather = false;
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
		float reach = mix(r, 0.90 + r * 0.08, spent * 0.86) * front;
		p.xz *= reach / max(r, 0.001);
		float h = mix(1.12, 0.50, smoothstep(0.12, 0.85, r));
		p.y = mix(h, p.y, (1.0 - spent) * (0.68 + open * 0.32));
		p.y += sin(r * 15.0 - wind) * 0.073 * r + spent * 0.32;
		p.x *= 1.0 - 0.98 * spent * spent;
		keep *= 1.0 - spent;
		space = vec3(pigment.b + space.x * 4.2, space.y * 1.1, space.z * 3.3 + clock * 1.45);
	} else if (kind == THROAT) {
		float drag = smoothstep(0.36 + 0.13 * veil, 0.98, beat);
		float churn = 1.0 + 0.10 * sin(wind + p.z * 46.0);
		p.x *= (1.0 - drag) * churn;
		p.y = mix(1.12, p.y, (1.0 - drag) * churn);
		p.z -= drag * 0.055;
		keep *= 1.0 - drag;
		space = vec3(p.x * 7.0, p.y, p.z * 6.0 + clock * 0.89);
	} else if (kind == SURGE) {
		float shove = smoothstep(0.0, 0.27 + veil * 0.14, beat);
		float spent = smoothstep(0.34 + seed * 0.17 + veil * 0.12, 1.0, beat);
		vec2 away = p.xz * mix(0.24, 1.0, shove);
		p.xz = mix(away, foot * 2.65, spent);
		p.y *= (0.49 + 0.54 * shove) * (1.0 - spent);
		p.y += spent * (0.44 + seed * 0.48) + veil * 0.09;
		keep *= 1.0 - spent;
		space.y -= clock * 0.32;
	} else if (kind == BORE) {
		// +Y is normalized solved length. Flow rolls radially, never past
		// the real endpoint nor through the rock when the cap is showing.
		float u = p.y;
		float bend = sin(wind - u * 23.0 + 1.1 * sin(u * 11.0));
		p.xz *= 0.97 + 0.058 * bend;
		p.xz += vec2(bend, cos(wind - u * 18.0)) * 0.022 * sin(3.14159 * u);
		p.xz *= min(1.0, 0.55 / max(0.001, length(p.xz)));
		space = vec3(p.x * 2.7, u * cast_scale.y * 0.33 - clock * 1.35, p.z * 2.7);
	} else if (kind == DROP || kind == ASH) {
		float f = fract(clock * (0.70 + 0.22 * seed) + seed * 13.7);
		volume = smoothstep(0.0, 0.12, f) * (1.0 - smoothstep(0.84, 1.0, f));
		p.xz = mix(foot, p.xz, volume);
		p.y = p.y * volume + (1.0 - f * f) * (1.22 + seed * 1.08);
		keep *= volume;
		space *= vec3(4.4, 1.8, 4.4);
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
	p.xz = mix(foot, p.xz, strength);
	p.y *= strength;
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

shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Opaque bedrock and loose gravel only. A piece's UV2 is its pivot, not
// a texture coordinate. All its faces share launch time, spin and landing.
uniform int kind = 0;
uniform float phase : hint_range(0.0, 1.0) = 0.0;
varying vec3 stock;
varying float seam;
varying float rock_seed;
float hash2(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1137, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float grain(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash2(i), hash2(i + vec2(1.0, 0.0)), f.x),
		mix(hash2(i + vec2(0.0, 1.0)), hash2(i + vec2(1.0)), f.x), f.y);
}

vec3 roll(vec3 v, vec3 axis, float a) {
	float c = cos(a);
	return v * c + cross(axis, v) * sin(a) + axis * dot(axis, v) * (1.0 - c);
}

void vertex() {
	stock = VERTEX;
	seam = COLOR.a;
	rock_seed = hash2(UV2 + vec2(18.3, 2.1));
	if (kind == 1 && COLOR.b > 0.8) {
		// The pressure crest moves through the bed. The inward cut face opens
		// first; the baked soil cap buckles, then seats before the fines clear.
		float t = clamp(phase / 0.81, 0.0, 1.0);
		float travel = 1.45 * t * (2.0 - t);
		float rise = smoothstep(0.0, 0.105, phase);
		float settle = smoothstep(0.32 + 0.10 * rock_seed, 0.89, phase);
		float height = 0.025 + rise * (1.0 - settle);
		float radius = length(stock.xz);
		vec2 radial = stock.xz / radius;
		vec2 tangent = vec2(-radial.y, radial.x);
		VERTEX.xz += radial * travel;
		VERTEX.y = stock.y * height - 0.045 * (1.0 - rise + settle) - 0.012;
		NORMAL.xz -= tangent * dot(tangent, NORMAL.xz) * travel / (radius + travel);
		NORMAL.y /= height;
		stock.xz = VERTEX.xz; // Sediment stays in the bed, not glued to the wave.
	} else if (COLOR.b > 0.8) {
		// The split unzips away from the bite. Its sole stays planted while
		// the shoulders curl out and settle back into the floor.
		float course = clamp((-stock.z - 0.64) / 1.51, 0.0, 1.0);
		float age = clamp((phase - 0.29 * course) / (1.0 - 0.29 * course), 0.0, 1.0);
		float center = 0.13 * course + 0.044 * sin(course * 10.0);
		float lateral = stock.x - center;
		float height = max(stock.y, 0.0);
		float punch = smoothstep(0.0, 0.13, age);
		float lip = smoothstep(0.045, 0.25, age) * (1.0 - 0.70 * smoothstep(0.35, 0.82, age));
		float open = 0.12 + 0.88 * lip;
		float heave = 0.09 + 0.96 * lip;
		float retreat = smoothstep(0.66, 1.0, age);
		VERTEX.x = center + lateral * open + sign(lateral) * height * 0.22 * lip;
		VERTEX.y = stock.y * heave - 0.08 * (1.0 - punch) - 0.24 * retreat;
		NORMAL.x /= open;
		NORMAL.y = (NORMAL.y - NORMAL.x * sign(lateral) * 0.22 * lip) / heave;
	} else {
		float mass = COLOR.r;
		bool loose = COLOR.b > 0.2;
		float start = COLOR.g + mass * (loose ? 0.15 : 0.06);
		float age = clamp((phase - start) / (1.0 - start), 0.0, 1.0);
		vec2 radial = normalize(UV2);
		vec2 tangent = vec2(-radial.y, radial.x);
		vec2 drift = normalize(radial + (kind == 0 || kind == 2 ? 1.80 : 0.12) * tangent);
		if (kind == 3) { drift = normalize(vec2(sign(UV2.x), -0.28)); }
		vec3 axis = vec3(drift.y, 0.0, -drift.x);
		vec3 pivot = vec3(UV2.x, 0.0, UV2.y);
		vec3 p = stock - pivot;
		float angle;
		if (loose) {
			// Small grit takes the faster, longer flight. A short second arc
			// follows the first contact; after that it only slides and seats.
			float flight = 0.41 + 0.23 * (1.0 - mass) + 0.08 * rock_seed;
			float t = clamp(age / flight, 0.0, 1.0);
			float rebound = clamp((age - flight) / 0.14, 0.0, 1.0);
			float h = mix(0.48, 0.18, clamp(mass * 2.7, 0.0, 1.0)) * (0.68 + 0.32 * rock_seed);
			if (kind == 2) { h *= 0.54; } // Scuffed sideways rather than thrown upward.
			if (kind == 0) { h *= 0.72; }
			float arc = 4.0 * t * (1.0 - t);
			float hop = 4.0 * rebound * (1.0 - rebound);
			float tumble = mass < 0.18 || rock_seed > 0.52 ? 6.283185 : 0.0;
			angle = tumble * (0.91 * t + 0.09 * rebound) + (0.37 + 0.44 * rock_seed) * arc;
			pivot.y += h * (arc + 0.15 * hop);
			pivot.xz += drift * (0.16 + 0.28 * (1.0 - mass)) * (t + 0.14 * rebound);
			p *= 0.001 + 0.999 * smoothstep(0.0, 0.055, age) * (1.0 - smoothstep(0.82, 1.0, age));
		} else {
			float prise = smoothstep(0.0, 0.11 + 0.05 * mass, age);
			float release = 1.0 - smoothstep(0.20 + 0.12 * mass, 0.66 + 0.17 * mass, age);
			float lift = prise * release;
			float yscale = 0.12 + 0.88 * lift;
			p.y *= yscale;
			NORMAL.y /= yscale;
			angle = (0.26 + 0.42 * rock_seed) * lift;
			pivot.y += (0.025 + 0.047 * mass) * lift - 0.15 * (1.0 - prise + smoothstep(0.69, 1.0, age));
			pivot.xz += drift * (0.19 * prise + 0.14 * smoothstep(0.13, 0.53, age));
		}
		VERTEX = pivot + roll(p, axis, angle);
		NORMAL = roll(NORMAL, axis, angle);
	}
	NORMAL = normalize(NORMAL);
}

void fragment() {
	vec2 uv = stock.xz + vec2(0.46, -0.67) * stock.y;
	float aggregate = grain(uv * 14.0 + rock_seed);
	float bed = grain(vec2(uv.x * 5.2 + aggregate, stock.y * 29.0 + stock.z * 4.0));
	float inclusion = smoothstep(0.60, 0.85, bed) * smoothstep(0.41, 0.75, seam);
	vec3 core = kind == 3 ? vec3(0.12, 0.10, 0.105) : vec3(0.21, 0.195, 0.18);
	vec3 flank = mix(vec3(0.41, 0.38, 0.34), vec3(0.47, 0.37, 0.285), rock_seed);
	vec3 pigment = mix(core, flank, clamp(seam + (aggregate - 0.5) * 0.33, 0.0, 1.0));
	pigment = mix(pigment, vec3(0.54, 0.53, 0.49), inclusion * 0.60);
	if (kind == 1 && COLOR.b > 0.8) {
		// A dark bedding line beneath a broad band of fresh blue-grey shale.
		// Only the worn cap is soil-coloured; no luminous danger outline.
		vec3 shale = mix(vec3(0.30, 0.43, 0.49), vec3(0.55, 0.67, 0.68), bed);
		vec3 raw = mix(vec3(0.18, 0.21, 0.23), shale, smoothstep(0.08, 0.30, seam));
		vec3 rind = mix(vec3(0.46, 0.35, 0.26), vec3(0.68, 0.54, 0.39), aggregate);
		pigment = mix(raw, rind, smoothstep(0.64, 0.79, seam));
	}
	ALBEDO = pigment * (0.86 + 0.24 * bed);
	ROUGHNESS = 0.96 - 0.36 * inclusion;
	METALLIC = 0.025 + (kind == 3 ? 0.52 : 0.26) * inclusion;
	SPECULAR = 0.27 + 0.19 * inclusion;
}

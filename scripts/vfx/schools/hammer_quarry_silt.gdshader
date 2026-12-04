shader_type spatial;
render_mode cull_back, blend_mix, diffuse_burley, specular_disabled;

// A separate, shallow translucent skin. No ALPHA on the opaque stone pass.
uniform int kind = 0;
uniform float phase : hint_range(0.0, 1.0) = 0.0;
varying vec3 stock;
varying float life;
varying float course;

float hash2(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1137, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float powder(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash2(i), hash2(i + vec2(1.0, 0.0)), f.x),
		mix(hash2(i + vec2(0.0, 1.0)), hash2(i + vec2(1.0)), f.x), f.y);
}

vec2 turn(vec2 xz, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec2(c * xz.x - s * xz.y, s * xz.x + c * xz.y);
}

void vertex() {
	stock = VERTEX;
	course = UV.x;
	float delay = kind == 2 ? UV2.y * 0.06 : 0.035 + 0.13 * course + UV2.y * 0.06;
	if (kind == 1) { delay = 0.035 + 0.09 * fract(UV2.y * 9.7); }
	life = clamp((phase - delay) / (1.0 - delay), 0.0, 1.0);
	float rise = smoothstep(0.0, kind == 0 ? 0.13 : 0.20, life);
	float collapse = smoothstep(kind == 2 ? 0.56 : 0.31, 0.94, life);
	float roll = rise * (1.0 - collapse);
	float yscale = 0.07 + roll * (0.97 + 0.16 * sin(course * 11.0 - life * 5.8));
	VERTEX.y *= yscale;
	NORMAL.y /= yscale;
	vec2 outward = normalize(stock.xz);
	if (kind == 2) {
		// An angled bow of compressed air sags as it passes through the grit.
		// Only a short head is present at any instant (never a surrounding ring).
		float angle = mix(-1.38, 1.39, smoothstep(0.0, 0.71, life));
		VERTEX.xz = turn(stock.xz * (0.90 + 0.16 * life), angle);
		NORMAL.xz = turn(NORMAL.xz, angle);
		VERTEX.y += 0.025 * roll;
	} else if (kind == 1) {
		// Each little curl trails the shale face, slumps forward and thins at
		// its foot. Slightly different onset times avoid a second solid ring.
		float t = clamp((phase - 0.045) / 0.83, 0.0, 1.0);
		float travel = 1.38 * t * (2.0 - t) + 0.12 * collapse;
		VERTEX.xz += outward * (travel + stock.y * 0.22 * roll);
		vec2 tangent = vec2(-outward.y, outward.x);
		NORMAL.xz -= tangent * dot(tangent, NORMAL.xz) * travel / (length(stock.xz) + travel);
	} else {
		vec2 drift = kind == 0 ? normalize(outward + vec2(-outward.y, outward.x) * 1.45) : outward;
		if (kind == 3) { drift = vec2(sign(stock.x) * 0.93, -0.18); }
		VERTEX.xz += drift * (0.11 * rise + life * (0.15 + stock.y * 0.23));
		VERTEX.y += 0.03 * roll;
	}
	NORMAL = normalize(NORMAL);
}

void fragment() {
	// The rolling grit grain is attached to the pressure mass. Advect it
	// around the shoulder, not through world space or random frame noise.
	vec2 uv = vec2(stock.x + stock.z * 0.71, stock.y - stock.z * 0.31);
	vec2 sweep = vec2(life * 0.44, -life * 0.27);
	float broad = powder(uv * 4.7 + sweep + UV2.y * 41.0);
	float fines = powder(uv * 13.0 - sweep + broad * 0.68);
	float fill = broad * 0.69 + fines * 0.31;
	float depth = smoothstep(0.01, 0.57, abs(dot(normalize(NORMAL), normalize(VIEW))));
	float ends = smoothstep(0.0, 0.11, course) * (1.0 - smoothstep(0.83, 1.0, course));
	float age = smoothstep(0.0, 0.11, life) * (1.0 - smoothstep(kind == 2 ? 0.58 : 0.40, 0.96, life));
	float density = smoothstep(0.14 + life * 0.24, 0.75, fill);
	ALBEDO = COLOR.rgb * mix(0.71, 1.12, fill);
	ROUGHNESS = 1.0;
	ALPHA = (kind == 2 ? 0.82 : 0.72) * density * age * depth * ends;
}

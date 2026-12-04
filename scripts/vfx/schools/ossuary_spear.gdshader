shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Smooth opaque periosteum, cancellous shadow inside the arch, and fibrocartilage.
uniform vec4 cortex : source_color = vec4(0.77, 0.69, 0.53, 1.0);
uniform vec4 cut_face : source_color = vec4(0.89, 0.81, 0.67, 1.0);
uniform vec4 lacuna : source_color = vec4(0.29, 0.285, 0.32, 1.0);
uniform vec4 marrow : source_color = vec4(0.47, 0.31, 0.34, 1.0);
uniform float tip_y = 1.64;
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform int beat = 0; // flight, gather, release, contact, burst
varying vec3 rest;
varying float cavity;

vec2 turn(vec2 v, float a) {
	float c = cos(a), s = sin(a);
	return vec2(c * v.x - s * v.y, s * v.x + c * v.y);
}

void vertex() {
	rest = VERTEX;
	// Inward walls of the neural window, and the shadow under an endplate.
	float inside = -dot(normalize(VERTEX.xz + vec2(0.0001)), NORMAL.xz);
	cavity = max(smoothstep(0.02, 0.82, inside), 0.52 * smoothstep(0.45, 0.99, abs(NORMAL.y)));
	cavity *= 1.0 - COLOR.b;
	float p = clamp(phase, 0.0, 1.0);
	float station = UV2.x;
	float a = TAU * UV2.y;
	vec2 outward = vec2(cos(a), sin(a));
	if (beat == 0 || beat == 1) {
		// A section is rigid around its own seat. Lag lives in the join, not
		// in a rubber displacement applied to every point on the blade.
		float tail = 1.0 - clamp(station / 1.16, 0.0, 1.0);
		VERTEX.y -= station;
		float tilt, roll;
		float seat_y;
		vec2 bend;
		if (beat == 1) {
			float begin = 0.05 + 0.28 * station + 0.05 * COLOR.g;
			float lock = smoothstep(begin, begin + 0.50, p);
			float unfurl = smoothstep(0.05, 0.95, p);
			float size = mix(0.32, 1.0, smoothstep(0.0, begin + 0.27, p));
			VERTEX *= size;
			roll = (1.0 - lock) * (-0.69 + 0.96 * station);
			tilt = (1.0 - lock) * (0.50 - 0.94 * station) + 0.09 * sin(PI * lock);
			bend = outward * ((1.0 - lock) * 0.18 - 0.028 * sin(PI * lock));
			// The last few degrees of bow remain loaded until the real cast.
			bend.y += 0.105 * sin(2.45 * station);
			seat_y = station * mix(0.23, 0.94, unfurl);
		} else {
			float snap = smoothstep(0.015 + 0.11 * tail, 0.54 + 0.08 * tail, p);
			float press = sin(PI * smoothstep(0.01, 0.66, p));
			float rebound = sin(PI * smoothstep(0.53, 1.0, p));
			float spring = 0.106 * press - 0.023 * rebound;
			roll = (0.15 * press - 0.06 * rebound) * tail;
			tilt = (-0.18 * (1.0 - snap) + 0.060 * rebound) * tail;
			bend = vec2(0, (0.15 * (1.0 - snap) - 0.032 * rebound) * tail);
			// Compress the chain, not the leading point.
			seat_y = (station - tip_y) * (1.0 - tail * spring);
			VERTEX.xz *= 1.0 + press * COLOR.g * 0.18;
		}
		VERTEX.yz = turn(VERTEX.yz, tilt);
		NORMAL.yz = turn(NORMAL.yz, tilt);
		VERTEX.xz = turn(VERTEX.xz, roll) + bend;
		NORMAL.xz = turn(NORMAL.xz, roll);
		VERTEX.y += seat_y;
		if (beat == 0) {
			// Pay the shaft out behind the moving probe rather than showing
			// a full spear behind the staff (through the caster) on frame one.
			float paid = min(1.0, 0.04 + p * 3.20);
			float spread = mix(0.34, 1.0, smoothstep(0.0, 0.14 + 0.14 * tail, p));
			VERTEX.y *= paid;
			VERTEX.xz *= spread;
			NORMAL.y *= spread / paid;
		}
	} else if (beat == 2) {
		float recoil = smoothstep(0.10 * UV2.y, 0.44 + 0.12 * UV2.y, p);
		float size = 1.0 - smoothstep(0.32, 1.0, p);
		float tilt = (UV2.y - 0.42) * (1.72 * recoil - 0.41 * p);
		VERTEX.yz = turn(VERTEX.yz, tilt);
		NORMAL.yz = turn(NORMAL.yz, tilt);
		VERTEX = VERTEX * size + vec3(0, -0.18 * recoil, 0);
	} else {
		// Local +Y is the *receipt's normal* (also on walls). The big
		// central piece is driven into the face; loose lips lift, roll,
		// then strike that same plane. A pierce flick is much smaller.
		bool terminal = beat == 4;
		float t = smoothstep(0.025 * station, 0.93 + 0.06 * station, p);
		float shove = 1.0 - pow(1.0 - t, 3.0);
		float arc = 4.0 * t * (1.0 - t);
		float size = 1.0 - smoothstep(0.59 + station * 0.10, 1.0, p);
		if (terminal && station < 0.01) {
			float hammer = smoothstep(0.0, 0.26, p);
			float flatten = 1.0 - 0.69 * hammer + 0.085 * arc;
			VERTEX.xz *= 0.91 + 0.24 * hammer;
			VERTEX.y *= flatten;
			NORMAL.y /= flatten;
			VERTEX.y += 0.16 * (1.0 - hammer);
			VERTEX *= size;
		} else {
			float travel = (terminal ? 0.43 : 0.13) * (0.48 + 0.52 * station);
			float spin = (station - 0.28) * shove * (terminal ? 2.3 : 2.8);
			VERTEX.yz = turn(VERTEX.yz, spin);
			NORMAL.yz = turn(NORMAL.yz, spin);
			VERTEX *= size;
			VERTEX.xz += outward * travel * shove;
			VERTEX.y += (terminal ? 0.21 : 0.10) * arc + 0.078 * shove;
		}
	}
}

void fragment() {
	// Broken oval pores in sunk cut surfaces. Fade sub-pixel pores toward
	// the average value rather than switching cells as the shot travels.
	vec2 uv = vec2(dot(rest.xz, vec2(23.0, -14.0)) + 4.0 * rest.y,
		18.0 * rest.y + dot(rest.xz, vec2(5.0, 12.0)));
	float aa = max(fwidth(uv.x), fwidth(uv.y));
	vec2 cell = floor(uv);
	float seed = fract(sin(dot(cell, vec2(31.73, 17.19))) * 6527.12);
	vec2 d = fract(uv) - vec2(0.28 + 0.41 * seed, 0.51 + 0.18 * sin(23.0 * seed));
	float pit = (1.0 - smoothstep(0.06, 0.23 + min(aa, 0.11), length(d * vec2(0.87, 1.29))))
		* smoothstep(0.19, 0.71, seed) * (1.0 - smoothstep(0.25, 0.86, aa));
	float vein = dot(rest.xz, vec2(66.0, 29.0)) + 2.3 * sin(11.0 * rest.y + 7.0 * rest.z);
	float grain = sin(vein) * (1.0 - smoothstep(0.6, 3.1, fwidth(vein)));
	float pit_depth = pit * (0.22 + 0.55 * cavity) * (1.0 - 0.87 * COLOR.g);
	vec3 shell = mix(cortex.rgb, cut_face.rgb, COLOR.b);
	shell = mix(shell, lacuna.rgb, min(0.87, cavity * 0.77 + pit_depth));
	vec3 disc = mix(marrow.rgb, lacuna.rgb, 0.52 * cavity);
	ALBEDO = mix(shell, disc, COLOR.g) * (0.98 + grain * 0.030);
	AO = 1.0 - 0.57 * cavity - 0.18 * pit_depth;
	ROUGHNESS = clamp(0.70 + 0.18 * cavity + 0.13 * pit_depth - 0.24 * COLOR.b - 0.24 * COLOR.g, 0.35, 0.95);
	SPECULAR = 0.29 + 0.10 * COLOR.g;
	// Narrow amber bounce glances across outward ridges. Most of the bone
	// (and all of the canal) is lit by the scene, not an emissive white core.
	vec3 amber = normalize(mat3(VIEW_MATRIX) * vec3(-0.42 + 0.21 * sin(TIME * 3.1 + rest.y), 0.83, 0.51));
	float gleam = pow(max(dot(normalize(NORMAL), normalize(amber + VIEW)), 0.0), 12.0);
	EMISSION = vec3(0.078, 0.042, 0.014) * gleam * (1.0 - cavity) * COLOR.r;
}

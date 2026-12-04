shader_type spatial;
render_mode blend_mix, depth_prepass_alpha, cull_back, diffuse_burley, specular_schlick_ggx;

// High pressure islands reach full opacity (depth prepass); mist between
// them remains blended. No light is emitted by the air or the swept grit.
uniform int stroke = 0; // shoulder banks, thrust spill, rolled front, pleat
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform float shed : hint_range(0.0, 1.0) = 0.0;
uniform vec3 travel = vec3(0.0);
uniform vec3 first_socket;
uniform vec3 second_socket;
uniform vec3 fall_axis = vec3(0.0, -1.0, 0.0);
uniform float sector = 1.13446;
uniform float reach = 1.0;

varying vec3 parcel;
varying float pressure;
varying float lip;

mat2 yaw(float a) {
	return mat2(vec2(cos(a), -sin(a)), vec2(sin(a), cos(a)));
}

void vertex() {
	float u = UV.x;
	lip = mix(0.5, 0.5 + 0.5 * cos(TAU * UV.y), smoothstep(0.0, 0.08, min(u, 1.0 - u)));
	parcel = VERTEX;
	float loaded = smoothstep(0.0, 0.17, phase);
	float lag = 0.09 * (1.0 - lip) + 0.07 * u;
	float drive = smoothstep(0.02 + lag, 0.56 + lag, phase);
	float release = smoothstep(0.52, 1.0, phase);
	float crest_at = mix(0.34, 0.79, drive);
	pressure = 0.43 + 0.57 * exp(-10.0 * (u - crest_at) * (u - crest_at));
	if (stroke == 0) {
		float flank = 1.0 - 2.0 * UV2.y;
		float distance_run = length(travel);
		vec3 trail = travel * min(1.0, 2.15 / max(distance_run, 0.001));
		float nose = 1.0 - smoothstep(0.10, 0.83, u);
		pressure = (0.47 + 0.53 * nose) * (1.0 - 0.35 * shed);
		VERTEX.z *= mix(0.65, 1.0, drive);
		VERTEX += mix(first_socket, second_socket, UV2.y) + travel - trail * pow(u, 1.30);
		VERTEX.x += flank * (0.09 * nose * loaded + shed * (0.14 + 0.30 * u));
		VERTEX.y += nose * (0.065 * loaded - 0.11 * drive) - shed * shed * (0.43 + 0.21 * u);
		// Stretch/shear along the visited segment, not along a predicted lane.
		float du = 1.30 * pow(max(u, 0.001), 0.30) / 0.45;
		NORMAL.z = (NORMAL.z + dot(NORMAL.xy, trail.xy) * du) / max(0.40, 1.0 - trail.z * du);
	} else if (stroke == 1) {
		vec3 scale = vec3(0.70 + 0.30 * drive, 1.0 - 0.25 * loaded + 0.30 * drive, 0.44 + 0.56 * drive);
		VERTEX *= scale;
		VERTEX += vec3(0.17 * release, 0.0, -0.25 * drive) + fall_axis * (0.29 * release * release);
		NORMAL /= scale;
	} else if (stroke == 2) {
		float turn = -0.10 * loaded + 1.35 * drive + 0.16 * sin(PI * release);
		float spread = 0.75 + 0.26 * drive + 0.055 * sin(PI * release);
		VERTEX.xz = yaw(turn) * VERTEX.xz * spread;
		NORMAL.xz = yaw(turn) * NORMAL.xz / spread;
		VERTEX.y += 0.13 * drive * lip - 0.34 * release * release * (0.58 + u);
	} else {
		vec3 grip = mix(first_socket, second_socket, smoothstep(0.2, 0.8, u));
		float a = atan(VERTEX.x, -VERTEX.z);
		float sector_scale = sector / 1.13446;
		VERTEX.xz = vec2(sin(a * sector_scale), -cos(a * sector_scale)) * length(VERTEX.xz) * reach;
		NORMAL.xz = yaw(a * (1.0 - sector_scale)) * NORMAL.xz / reach;
		VERTEX = mix(grip, VERTEX, 0.22 + 0.78 * drive);
		VERTEX.y += 0.10 * sin(PI * drive) - 0.14 * release * release;
		VERTEX.z -= 0.12 * release;
	}
	NORMAL = normalize(NORMAL);
}

float grain_hash(vec2 cell) {
	vec3 h = fract(cell.xyx * vec3(0.1021, 0.1147, 0.0973));
	h += dot(h, h.yzx + 19.19);
	return fract((h.x + h.y) * h.z);
}

float cloud(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(grain_hash(i), grain_hash(i + vec2(1, 0)), f.x),
		mix(grain_hash(i + vec2(0, 1)), grain_hash(i + vec2(1)), f.x), f.y);
}

void fragment() {
	float u = UV.x;
	float airborne = (stroke == 0 ? shed : phase);
	// Grain travels inside the turn, rather than screen-space dithering or
	// a stripe revolving over it. Parcel coordinates stay with the skin.
	vec2 p = vec2(3.8 * u, 4.8 * parcel.y + 1.9 * parcel.x + 2.7 * parcel.z);
	p += vec2(-0.72 * phase - 0.15 * shed, 0.24 * airborne + 5.0 * UV2.y);
	float broad = cloud(p);
	vec2 fibre = p * vec2(2.3, 4.3) + vec2(broad, -1.8 * broad);
	float fleck = cloud(fibre);
	float fines = cloud(fibre * 4.6);
	fines = mix(fines, 0.5, smoothstep(0.15, 1.0, length(fwidth(fibre * 4.6))));
	float milt = 0.54 * broad + 0.32 * fleck + 0.14 * fines;
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float pearl = clamp(0.17 + 0.34 * lip + 0.35 * (1.0 - facing) + (milt - 0.42) * 0.72, 0.0, 1.0);
	vec3 silt = mix(vec3(0.105, 0.166, 0.190), vec3(0.37, 0.40, 0.39), smoothstep(0.30, 0.68, broad));
	ALBEDO = mix(silt, vec3(0.84, 0.87, 0.80), pearl * pearl);
	ROUGHNESS = mix(0.52, 0.29, smoothstep(0.35, 0.75, pressure * milt + 0.23 * lip));
	METALLIC = 0.09 + 0.12 * fleck;
	SPECULAR = 0.68;
	float build = smoothstep(-0.04, 0.19, phase - 0.08 * u);
	float drain = smoothstep(0.48 + 0.22 * u, 1.0, airborne);
	float depth = pressure * (0.45 + 0.97 * milt) + 0.21 * fleck - 0.16 * lip;
	float ends = smoothstep(0.0, 0.14, u) * (1.0 - smoothstep(0.82, 1.0, u));
	float coverage = smoothstep(0.16 + 0.42 * drain, 1.03, depth) * ends;
	ALPHA = clamp(coverage * 1.14, 0.0, 1.0) * mix(0.43, 1.0, smoothstep(0.0, 0.48, facing)) * build * (1.0 - drain);
}

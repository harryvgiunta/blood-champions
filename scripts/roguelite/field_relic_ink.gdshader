shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// One opaque surface. The same plate feeds the intact vessel, pieces of the
// lip, and flying currency. Tile numbers follow field_relic_paint.FIELDS.
uniform sampler2D pigment : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D orm : filter_linear_mipmap, repeat_disable;
uniform sampler2D engraving : hint_normal, filter_linear_mipmap, repeat_disable;
uniform vec4 seam_ink : source_color = vec4(0.97, 0.50, 0.24, 1.0);
uniform float hurt = 0.0;
uniform float shock = 0.0;
uniform float signature = 0.0;
uniform float crown_height = 1.2;
uniform float flight_age = -1.0;
uniform float eye_yaw = 0.0;
varying flat int airborne_soot;
varying vec3 rest;

float tooth(float t) { return 1.0 - 4.0 * abs(fract(t) - 0.5); }

// Axis-angle rotation, with GLSL's column-major matrix layout.
mat3 turn(vec3 a, float theta) {
	float c = cos(theta), s = sin(theta), k = 1.0 - c;
	return mat3(vec3(c+a.x*a.x*k, a.y*a.x*k+a.z*s, a.z*a.x*k-a.y*s),
		vec3(a.x*a.y*k-a.z*s, c+a.y*a.y*k, a.z*a.y*k+a.x*s),
		vec3(a.x*a.z*k+a.y*s, a.y*a.z*k-a.x*s, c+a.z*a.z*k));
}

// Flight codes are breakable_art.Flight. The immutable instance buffer gives
// each chip an angular slot and two random samples. A burst changes ONE clock.
void flight(int mode, vec3 sample_data, inout vec3 point, inout vec3 normal,
		inout vec3 tangent, inout vec3 binormal) {
	float a = signature + TAU * sample_data.x;
	float u = sample_data.y, v = sample_data.z;
	float weight = mix(0.68, 1.24, u);
	float delay = 0.07 * v;
	if (mode == 2) delay = 0.27 * v;
	if (mode == 5 || mode == 6) delay = mix(0.08, 0.23, v);
	if (mode == 7) delay = 0.19 * v;
	if (mode == 9) delay = 0.0;
	float t = max(0.0, flight_age - delay);
	float s = clamp(t / (1.65 - delay), 0.0, 1.0);
	float radius = 0.0, y = 1.19;
	vec3 extent = vec3(weight);
	vec3 up = vec3(0., 1., 0.), right = vec3(1., 0., 0.);
	vec3 axis = normalize(vec3(cos(a), 0.41 + 0.22*sin(a), sin(a)));
	float spin = mix(4.2, 9.7, v) * (u < 0.5 ? -1.0 : 1.0);
	mat3 rot;
	if (mode == 9) { // eye-facing iris
		float gape = smoothstep(0., 0.23, s) * (1.0 - smoothstep(0.66, 0.98, s));
		extent = vec3(0.014 + 0.74*gape, 0.08 + 1.13*sqrt(gape), 0.9);
		rot = turn(up, eye_yaw) * turn(vec3(0., 0., 1.), 0.15*sin(5.4*s));
	} else if (mode == 8) { // shale recoils then folds into the wound
		float recoil = sin(PI * smoothstep(0., 0.45, s)), fold = smoothstep(0.19, 0.81, s);
		radius = (0.46 + recoil*(0.27 + 0.27*weight)) * (1.0-fold);
		rot = turn(axis, a+spin*t);
		a += fold*3.23;
		y = mix(mix(0.25, 2.62, v) + 0.22*recoil, 1.19, fold);
		extent *= (1.0-fold)*1.4;
	} else if (mode == 2) { // opaque rising plume
		radius = 0.14 + s*weight*0.69;
		rot = turn(axis, a+spin*t);
		a += s*0.8;
		y = 0.50 + s*(1.55+weight*0.59);
		extent *= (0.15 + smoothstep(0., 0.53, s)) * (1.0 - smoothstep(0.52, 0.96, s));
	} else if (mode == 5 || mode == 6) { // healing leaves / spiralling gust
		bool gust = mode == 6;
		float wave = smoothstep(0., gust ? 0.93 : 0.79, s);
		radius = gust ? 0.12 + 5.33*wave : 0.29 + 3.55*wave;
		a += gust ? 1.81*wave : 0.;
		y = (gust ? 0.32 : 0.12) + 0.55*sin(PI*wave) + 0.15*weight;
		extent *= gust ? 0.63+1.15*sin(PI*s) : 2.2*sin(PI*s);
		rot = turn(up, gust ? -a : a) * turn(right, gust ? 0.21*sin(a) : 0.92*wave);
	} else { // a ballistic flight, one bounce, then weight on the ground
		float foot = mix(0.62, 1.01, v);
		float vy = mode == 7 ? mix(3.4, 5.7, u) : mix(2.3, 4.3, u);
		if (mode == 1) vy *= 1.3;
		float touch = (vy + sqrt(vy*vy + 26.0*foot)) / 13.0;
		float fall = min(t, touch), after = max(t-touch, 0.0), bounce = min(after, 0.28);
		float reach = mix(1.1, 2.8, v) * (mode == 0 ? 1.5 : (mode == 1 ? 1.65 : 1.0));
		radius = 0.10 + reach*(fall + 0.52*bounce);
		y = max(0., foot + vy*fall - 6.5*fall*fall) + 6.5*bounce*(0.28-bounce);
		float angle = a + spin*t*(mode == 7 ? 2. : 1.);
		if (mode == 1 || mode == 4) {
			extent *= 1.0 - smoothstep(0., 0.20, after);
			rot = turn(axis, angle);
		} else {
			float settle = smoothstep(0., 0.28, after);
			y += mode == 7 ? 0.032 : 0.11;
			rot = turn(up, a*settle) * turn(right, mode == 7 ? 0. : 1.34*settle)
				* turn(axis, (1.0-settle)*angle);
		}
	}
	extent = max(vec3(0.0002), extent * ((1.0-smoothstep(0.78, 1.0, s))*smoothstep(0., 0.04, t)));
	point = rot*(point*extent) + vec3(cos(a)*radius, y, sin(a)*radius);
	normal = rot*normalize(normal/extent);
	tangent = rot*normalize(tangent*extent);
	binormal = rot*normalize(binormal*extent);
}

void vertex() {
	rest = VERTEX;
	float k = shock * clamp(VERTEX.y / crown_height, 0.0, 1.0);
	VERTEX.xz += 0.035 * k * vec2(cos(signature), sin(signature));
	int mode = int(round(INSTANCE_CUSTOM.x));
	airborne_soot = (mode == 2 && flight_age >= 0.0) ? 1 : 0;
	if (airborne_soot != 0) {
		float puff = sin(11.7 * rest.x + rest.y * 4.6 + TIME) * cos(8.1 * rest.z - 0.7 * TIME);
		VERTEX *= 1.0 + 0.16 * puff;
	}
	if (flight_age >= 0.0) {
		flight(mode, INSTANCE_CUSTOM.yzw, VERTEX, NORMAL, TANGENT, BINORMAL);
	}
}

void fragment() {
	vec3 color = texture(pigment, UV).rgb * COLOR.rgb;
	vec3 packed_pbr = texture(orm, UV).rgb;
	NORMAL_MAP = texture(engraving, UV).rgb;
	NORMAL_MAP_DEPTH = 0.65;
	ROUGHNESS = packed_pbr.g;
	METALLIC = packed_pbr.b;
	AO = packed_pbr.r;
	ivec2 tile = ivec2(floor(UV * 4.0));
	int field = 4 * tile.y + tile.x;
	float beat = sin(TIME * 2.8 + signature + rest.y * 0.75);
	vec3 glow = vec3(0.0);
	if (field == 10 || field == 11) {
		// The ink follows the liquid itself, not a lamp above the vessel.
		float wave = sin(18.0 * length(rest.xz) - TIME * 4.5 + rest.y * 3.5);
		glow = color * (0.37 + 0.15 * beat + 0.10 * wave);
	} else if (field == 12 || field == 13) {
		glow = color * (0.51 + 0.17 * beat);
	} else if (field == 15) {
		float wake = pow(0.5 + 0.5 * sin(18.0 * rest.y + 13.0 * rest.x - 2.5 * TIME), 6.0);
		glow = vec3(0.045, 0.014, 0.12) * wake;
	} else if (field == 4) {
		glow = color * (0.07 + 0.025 * beat);
	}
	if (hurt > 0.001) {
		// Prop-local cylindrical coordinates carry the fracture across UV and
		// material boundaries. Short branches propagate from the blow line.
		float a = atan(rest.z, rest.x + 0.00001) / TAU + signature;
		float h = rest.y / crown_height;
		float shear = 0.09 * tooth(h * 2.1) + 0.027 * tooth(h * 7.2);
		float main_cut = abs(fract(a * 3.0 + shear + 0.5) - 0.5);
		float fork = abs(fract(a * 3.0 + shear + max(0.0, h - 0.40) * 1.17 + 0.5) - 0.5);
		float dist = min(main_cut, fork + 0.22 * smoothstep(0.63, 0.80, h));
		float reach = abs(h - (0.53 + 0.08 * sin(a * TAU * 2.0)));
		float extent = 1.0 - smoothstep(hurt * 0.54, hurt * 0.54 + 0.10, reach);
		float width = 0.004 + 0.015 * hurt;
		float aa = min(0.018, fwidth(dist)) + 0.0006;
		float edge = (1.0 - smoothstep(width, width + aa, dist)) * extent;
		float thread = (1.0 - smoothstep(width * 0.22, width * 0.43 + aa, dist)) * extent;
		color = mix(color, vec3(0.065, 0.035, 0.05), edge * 0.96);
		glow = glow * (1.0 - edge) + seam_ink.rgb * thread * (0.22 + 0.45 * hurt + shock);
	}
	if (airborne_soot != 0) {
		// Gentle internal light and rolling curls; still opaque, without a
		// stack of sorted, overlapping transparency cards.
		float eddy = sin(23.0 * rest.y + 8.0 * rest.z + TIME) * cos(16.0 * rest.x - TIME);
		color = mix(color * 1.7, vec3(0.27, 0.20, 0.19), 0.32 + 0.13 * eddy);
		glow += vec3(0.25, 0.060, 0.018) * smoothstep(0.12, 0.36, -rest.y) * (0.59 + 0.23 * eddy);
	}
	ALBEDO = mix(color, seam_ink.rgb, shock * 0.27);
	EMISSION = glow + shock * seam_ink.rgb * 0.24;
}

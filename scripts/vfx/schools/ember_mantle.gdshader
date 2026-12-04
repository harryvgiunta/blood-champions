shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform int beat = 0; // gather / release / investiture / actual worn ward
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform vec3 staff_local = vec3(-0.48, 1.93, -0.41);
uniform vec4 copper : source_color = vec4(0.73, 0.39, 0.235, 1.0);
uniform vec4 russet : source_color = vec4(0.46, 0.205, 0.13, 1.0);
uniform vec4 patina : source_color = vec4(0.145, 0.215, 0.204, 1.0);
varying float pressure;

vec2 rotate_plane(vec2 v, float a) {
	float c = cos(a), s = sin(a);
	return vec2(c*v.x-s*v.y, s*v.x+c*v.y);
}

void vertex() {
	float u = UV.x, rank = UV2.x, seed = UV2.y;
	pressure = 0.0;
	if (COLOR.r > 0.9) {
		// A few loose embers peel from the low back hem. Close the cycle at
		// zero size; there is no pop or persistent transparent particle bed.
		float t = fract(TIME*(0.48+0.14*seed)+seed);
		float live = smoothstep(0.03, 0.16, t)*(1.0-smoothstep(0.53, 0.91, t));
		float a = (rank-0.5)*2.33;
		float spin = 1.4*t + 3.0*seed;
		VERTEX.xy = rotate_plane(VERTEX.xy, spin);
		NORMAL.xy = rotate_plane(NORMAL.xy, spin);
		VERTEX *= live*(0.61+0.52*seed);
		VERTEX += vec3(0.316*sin(a)+0.036*t*sin(5.0*t+seed*6.0),
				0.976+0.068*abs(sin(a))-0.045*t-0.39*t*t,
				0.303*cos(a)+0.063+0.038*t);
		pressure = live;
	} else if (beat != 3) {
		// Leaves open around the staff's own head, then cup back into a
		// compact seed. Only the performed vest cue carries it to the shoulder.
		float grip = beat == 0 ? smoothstep(0.0, 0.96, phase) : 1.0;
		float size = beat == 0 ? mix(0.06, 1.0, smoothstep(0.0, 0.46, phase)) : 1.0;
		float curl = mix(1.44, 0.86, grip) + 0.35*sin(PI*grip)*u;
		if (beat == 1) { size *= 1.0-smoothstep(0.0, 1.0, phase); }
		VERTEX.xz *= curl;
		NORMAL.xz /= curl;
		VERTEX *= size;
		pressure = grip;
		if (beat == 2) {
			float t = smoothstep(0.09+0.035*seed, 0.48+0.045*seed, phase);
			float recoil = sin(PI*smoothstep(0.0, 0.19, phase));
			float side = staff_local.x >= 0.0 ? 1.0 : -1.0;
			vec3 seat = vec3(side*0.30, 1.48, 0.055);
			vec3 away = normalize(staff_local-seat+vec3(0.0, 0.01, -0.03));
			float bank = -1.57+2.00*t;
			VERTEX.yz = rotate_plane(VERTEX.yz, bank);
			NORMAL.yz = rotate_plane(NORMAL.yz, bank);
			VERTEX = VERTEX*(1.0-smoothstep(0.56, 1.0, t)) + mix(staff_local,seat,t)
					+ 0.095*recoil*away + sin(PI*t)*vec3(side*0.10, 0.11, 0.065);
			pressure = 1.0-t;
		}
	} else {
		// One pressure front: wrist, elbow, upper arm, staff shoulder, back.
		// Optical travel only. Plate roots never leave their fitted carrier.
		bool sleeve = COLOR.r > 0.1;
		float phi = sleeve ? (COLOR.b-0.5)*TAU : (rank-0.5)*4.96;
		float route = sleeve ? rank : 0.54 + 0.14*abs(phi-1.5) / 1.57 + 0.06*COLOR.b;
		float delay = route + 0.035*u;
		float front = 1.0-smoothstep(0.02, 0.16, abs(1.32*phase-0.08-delay));
		float echo = 0.5+0.5*cos(TAU*(0.48*TIME-0.79*delay));
		pressure = max(front, 0.67*pow(echo, 7.0)*smoothstep(0.70, 1.0, phase));
		vec3 outward = vec3(sin(phi), 0.0, cos(phi));
		float hinge = pressure*u*u;
		VERTEX += (outward + vec3(0.0, sleeve ? 0.12 : 0.52, 0.0))*hinge*(sleeve ? 0.020 : 0.046);
		NORMAL.y += dot(NORMAL, outward)*hinge*0.19;
	}
	NORMAL = normalize(NORMAL);
}

void fragment() {
	float u = UV.x, v = UV.y*2.0-1.0, seed = UV2.y;
	float exterior = smoothstep(0.06, 0.46, COLOR.g);
	// Shallow peen marks catch the live key, rather than being painted as
	// light spots. The broad depressions and the folded reverse are geometry.
	vec2 p = vec2(5.4*u+0.7*v, 2.85*v+0.4*u) + vec2(seed*6.3, seed*4.1);
	float peen = sin(3.3*p.x+0.92*sin(2.7*p.y))*sin(3.65*p.y+1.12*cos(2.82*p.x));
	float height = 0.0015*peen*exterior;
	float bandwidth = clamp(1.0-length(fwidth(p)), 0.0, 1.0);
	vec3 dx = dFdx(VERTEX), dy = dFdy(VERTEX);
	vec3 nx = cross(dy, NORMAL), ny = cross(NORMAL, dx);
	float det = dot(dx, nx);
	NORMAL = normalize(NORMAL-(nx*dFdx(height)+ny*dFdy(height))*sign(det)*bandwidth/max(abs(det), 0.0000001));

	float wash = sin(7.4*u-3.1*v+5.9*seed)*cos(4.8*v+1.4*u+3.0*seed);
	float tarnish = smoothstep(0.40, 0.89, wash)*(0.25+0.63*seed);
	vec3 metal = mix(russet.rgb, copper.rgb, clamp(0.34+0.49*seed+0.12*peen, 0.0, 1.0));
	metal = mix(metal, patina.rgb, tarnish);
	// Oxide eats the flatter reverse; only a broken hairline on the rolled
	// lip conducts heat. No whole glowing underside as a scale turns over.
	vec3 oxide = mix(patina.rgb, russet.rgb*0.42, clamp(0.36+0.22*wash, 0.0, 1.0));
	ALBEDO = mix(oxide, metal, exterior);
	METALLIC = mix(0.10, 0.77-0.38*tarnish, exterior);
	ROUGHNESS = mix(0.91, 0.39+0.18*tarnish+0.085*(0.5+0.5*peen), exterior);
	float track = abs(v - (0.76+0.12*u-0.06*sin(PI*u+4.0*seed)) * (seed > 0.46 ? 1.0 : -1.0));
	float aa = max(fwidth(track), 0.012);
	float seam = (1.0-smoothstep(0.012, 0.043+aa, track)) * min(1.0, 0.095/aa);
	seam *= exterior * smoothstep(0.10, 0.30, u) * (1.0-smoothstep(0.83, 0.98, u));
	EMISSION = vec3(1.0, 0.22, 0.031)*seam*(0.65+2.45*pressure);
	if (COLOR.r > 0.9) {
		ALBEDO = russet.rgb*0.36;
		EMISSION = vec3(0.96,0.24,0.045)*pressure*(0.24+0.78*COLOR.g);
		METALLIC = 0.08;
		ROUGHNESS = 0.83;
	}
}

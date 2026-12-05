shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform int beat = 0; // gather / release / investiture / actual worn ward
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform float spent : hint_range(0.0, 1.0) = 0.0;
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
	if (beat != 3) {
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
		pressure = max(front, 0.67*pow(echo, 7.0)*smoothstep(0.70, 1.0, phase))*(1.0-spent);
		vec3 outward = vec3(sin(phi), 0.0, cos(phi));
		float hinge = pressure*u*u;
		VERTEX += (outward + vec3(0.0, sleeve ? 0.12 : 0.52, 0.0))*hinge*(sleeve ? 0.020 : 0.046);
		NORMAL.y += dot(NORMAL, outward)*hinge*0.19;
		// Cold plates fold into the coat/sleeve on the gameplay clock.
		// Keep even the dying garment in the opaque path. The final rib
		// collapses along the arm bone, or into the middle of the chest.
		float cold = smoothstep(0.05+0.24*seed, 0.73+0.25*seed, spent);
		VERTEX.xz *= 1.0 - cold;
		if (!sleeve) { VERTEX.y = mix(VERTEX.y, 1.31, cold); }
	}
	NORMAL = normalize(NORMAL);
}

void fragment() {
	float u = UV.x, v = UV.y*2.0-1.0, seed = UV2.y;
	float exterior = smoothstep(0.06, 0.46, COLOR.g);
	// One broad die ridge against the russet plate; live highlights come
	// from the hammered mesh normals, not a sub-pixel peening field.
	float ridge = 1.0 - smoothstep(0.06, 0.42, abs(v + 0.15*u - 0.08));
	float wash = sin(5.4*u-2.7*v+5.9*seed);
	float tarnish = smoothstep(0.43, 0.93, wash)*(0.18+0.46*seed);
	vec3 metal = mix(russet.rgb, copper.rgb, clamp(0.25+0.49*seed+0.36*ridge, 0.0, 1.0));
	metal = mix(metal, patina.rgb, tarnish);
	// Oxide on the reverse breaks up overlapping courses. The lit line sits
	// inside the raised lip, never around the silhouette of the whole body.
	vec3 oxide = mix(patina.rgb, russet.rgb*0.42, clamp(0.36+0.22*wash, 0.0, 1.0));
	ALBEDO = mix(oxide, metal, exterior);
	METALLIC = mix(0.10, 0.61-0.23*tarnish, exterior);
	ROUGHNESS = mix(0.91, 0.43+0.18*tarnish-0.06*ridge, exterior);
	float track = abs(v - (0.65+0.15*u) * (seed > 0.46 ? 1.0 : -1.0));
	float aa = max(fwidth(track), 0.012);
	float seam = (1.0-smoothstep(0.025, 0.096+aa, track)) * min(1.0, 0.18/aa);
	seam *= exterior * smoothstep(0.10, 0.30, u) * (1.0-smoothstep(0.83, 0.98, u));
	EMISSION = (vec3(0.19, 0.064, 0.012)*ridge*exterior + vec3(1.0, 0.31, 0.067)*seam*(0.68+1.92*pressure))*(1.0-spent);
}

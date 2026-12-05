shader_type spatial;
render_mode skip_vertex_transform, diffuse_burley, specular_schlick_ggx;

// Opaque solids throughout; only the separate meteor wake alpha-blends.
// Use the cast's own clock: a restored or paused rite has a reproducible pose.
uniform float rite_age = 0.0;
varying vec3 cut;
varying vec3 cut_normal;
varying vec3 to_eye;
varying float metres;
varying float pressure;

mat2 turn(float a) {
	float s = sin(a), c = cos(a);
	return mat2(vec2(c,s),vec2(-s,c));
}

void vertex() {
	int stock = int(UV2.x + 0.5);
	float part = UV2.y;
	vec3 v = VERTEX, n = NORMAL;
	cut = v;
	cut_normal = n;
	mat3 axes = mat3(MODELVIEW_MATRIX);
	float phase = dot(MODEL_MATRIX[3].xz,vec2(1.72,0.84));
	float reach = length(axes[1]);
	metres = v.y * reach;
	pressure = reach;
	if (stock == 1 || stock == 8) {
		// A pressure wave in the cross section, not lines travelling over it.
		float swell = sin(2.3*metres - rite_age*8.2 + 0.34*sin(4.6*metres));
		v.xz *= vec2(1.0+0.055*swell, 1.0-0.11*swell);
		pressure = length(axes[0]);
	} else if (stock == 2) {
		float recoil = smoothstep(-0.23,0.0,rite_age) * exp(-6.0*max(0.0,rite_age));
		float bend = part * (0.045*sin(rite_age*6.0)+0.17*recoil*cos(rite_age*19.0));
		v.xy = turn(bend) * (v.xy-vec2(0.0,-0.82)) + vec2(0.0,-0.82);
		n.xy = turn(bend) * n.xy;
	} else if (stock == 3 || stock == 4) {
		// Recoil at the slender tips while each heavy foot stays in its bay.
		float lean = part * (0.022*sin(phase+rite_age*6.0) + 0.050*sin(PI*clamp(reach,0.0,1.0)));
		v.xz += max(v.y,0.0)*max(v.y,0.0)*lean*vec2(0.36,0.60);
		if (sin(phase) < 0.0) { v.x = 1.0-v.x; v.z = -v.z; n.xz *= -1.0; }
	} else if ((stock == 0 || stock == 7 || stock == 9) && part > 0.5) {
		float beat = max(0.0,rite_age+1.15);
		float swing = (0.085*exp(-1.7*beat)+0.021)*sin(8.0*beat+phase);
		v.xy = turn(swing) * (v.xy-vec2(0.0,1.55)) + vec2(0.0,1.55);
		n.xy = turn(swing) * n.xy;
		if (stock == 9) {
			float lag = 0.12*sin(7.5*beat+phase-1.2)*exp(-beat*0.8);
			v.x += max(0.0,0.72-v.y)*sin(lag);
		}
	}
	vec3 eye_v = (MODELVIEW_MATRIX*vec4(v,1.0)).xyz;
	// Real side-wall lighting under the large (and during tells very uneven)
	// longitudinal scale of each MultiMesh copy. Briar bay bases can shear.
	NORMAL = normalize(cross(axes[1],axes[2])*n.x + cross(axes[2],axes[0])*n.y + cross(axes[0],axes[1])*n.z);
	VERTEX = eye_v;
	to_eye = vec3(0.0);
	if (stock == 2) {
		to_eye = vec3(dot(-eye_v,normalize(axes[0])),dot(-eye_v,normalize(axes[1])),dot(-eye_v,normalize(axes[2])));
	}
}

// Project an ellipsoid *inside* the ice along a refracted ray. Rim and shaded
// floor of a trapped air pocket slip behind a facet when the eye moves.
vec2 pocket(vec3 origin, vec3 ray, vec3 centre, vec3 radii) {
	vec3 o = (origin-centre)/radii, d = ray/radii;
	float t = max(0.0,-dot(o,d)/max(dot(d,d),0.0001));
	float r = length(o+t*d);
	return vec2(1.0-smoothstep(0.64,1.02,r),smoothstep(0.59,0.81,r)*(1.0-smoothstep(0.83,1.0,r)));
}

void fragment() {
	int stock = int(UV2.x+0.5);
	vec3 tone = COLOR.rgb;
	vec3 glow = vec3(0.0);
	float rough = 0.65, metal = 0.0;
	if (stock == 1 || stock == 8) {
		bool sun = stock == 1;
		// The narrow tell has spaced catches on a continuous dark strand. Its
		// upper fold fills with light only at full gauge (per X, not per cast).
		float hot = smoothstep(0.51,0.94,pressure);
		float catch_light = smoothstep(0.38,0.79,cos(metres*3.5 + cut.x*2.5));
		float lip = smoothstep(-0.13,0.10,cut.z);
		float lit = lip * mix(0.78*catch_light,0.93,hot);
		vec3 lower = sun ? vec3(0.28,0.087,0.022) : vec3(0.17,0.062,0.17);
		vec3 upper = sun ? vec3(1.0,0.83,0.40) : vec3(1.0,0.81,0.94);
		tone = mix(mix(lower,tone,0.22+0.60*lip),upper,lit);
		glow = tone*(0.23+0.65*lit);
		rough = sun ? 0.21 : 0.26;
		metal = sun ? 0.18 : 0.29;
	} else if (stock == 2) {
		vec3 normal_l = normalize(cut_normal);
		vec3 ray = refract(-normalize(to_eye),normal_l,0.75);
		float depth = clamp(0.24-abs(cut.x)*0.56+0.045*sin(4.6*cut.y),0.055,0.27);
		vec3 behind = cut + depth*ray;
		float slab = smoothstep(-0.06,0.10,behind.x+0.031*sin(behind.y*13.0+behind.z*4.0));
		tone = mix(vec3(0.10,0.34,0.46),tone,0.23+slab*0.69);
		vec2 air = pocket(cut,ray,vec3(-0.030,-0.94,0.022),vec3(0.076,0.17,0.056));
		tone = mix(tone,vec3(0.16,0.46,0.52),air.x*0.64);
		tone += vec3(0.49,0.68,0.62)*air.y;
		// Keep a cold, bright bevel on the suspended point. As each heel
		// opens to flight length the white cutting face runs back to its shoulder.
		float loose = smoothstep(0.85,0.99,pressure);
		float bevel = smoothstep(-0.62-0.45*loose,-0.26,cut.y+0.37*cut.x);
		tone = mix(tone,vec3(0.82,0.98,1.0),bevel*(0.60+0.29*loose));
		glow = tone*(0.17+bevel*(0.28+0.46*loose));
		rough = 0.15+0.15*bevel;
	} else if (stock == 3 || stock == 4) {
		float grain = sin(34.0*cut.x + 13.0*cut.z - 5.0*cut.y + 2.2*sin(5.0*cut.y+12.0*cut.x));
		float cleft = smoothstep(0.31,0.95,grain);
		tone *= 1.06-0.37*cleft;
		tone += vec3(0.082,0.12,0.032)*(1.0-cleft)*smoothstep(0.12,0.83,cut.y);
		// The split in the low root marks this bay; the tall crown, not a
		// connecting ground bar, carries the accent once the row opens.
		float split = UV2.y < 0.01 ? smoothstep(0.05,0.16,cut.y) : 0.0;
		split *= 1.0-smoothstep(0.27,0.72,pressure);
		if (stock == 4) { split = smoothstep(0.35,0.9,pressure); }
		tone = mix(tone,vec3(0.93,0.77,0.36),0.75*split);
		glow = tone*((stock == 4 ? 0.31 : 0.12)+0.49*split);
		rough = 0.89-0.13*cleft;
	} else if (stock == 5 || stock == 6) {
		float c = sin(8.0*cut.x+3.8*cut.y+2.1*sin(6.0*cut.z));
		float crust = smoothstep(-0.25,0.91,c+0.32*sin(15.0*cut.z+11.0*cut.y));
		if (stock == 5) {
			tone *= 0.74+0.46*crust;
			// Heat collects along the lower face of a basalt scale, and at
			// the shoulders of overturned earth, not in a halo on every edge.
			float bank = smoothstep(0.34,1.35,pressure);
			float heat = UV2.y > 0.5 ? 0.35+0.51*(1.0-crust) : smoothstep(0.08,0.26,cut.y)*(0.28+0.72*bank);
			tone = mix(tone,vec3(0.98,0.49,0.15),heat*0.72);
			glow = vec3(0.70,0.22,0.036)*heat;
			rough = 0.84;
		} else {
			tone = mix(tone,vec3(1.0,0.72,0.29),0.2+0.52*crust);
			glow = tone*(0.31+0.64*crust);
			rough = 0.39;
		}
	} else if (stock == 7) {
		float wick = 1.0-smoothstep(0.07,0.31,abs(cut.y-1.02)+0.24*abs(cut.x)+0.024*sin(8.5*rite_age));
		tone = mix(vec3(0.45,0.21,0.40),vec3(1.0,0.78,0.58),wick);
		glow = tone*(0.32+0.90*wick);
		rough = 0.18;
	} else {
		float oil = 0.5+0.5*sin(cut.y*9.0+3.6*sin(14.0*cut.x+cut.z*19.0));
		tone = mix(tone,vec3(0.22,0.24,0.17),oil*0.26);
		metal = 0.58+0.12*oil;
		rough = 0.24+0.18*oil;
		glow = tone*0.11;
	}
	ALBEDO = tone;
	ROUGHNESS = rough;
	METALLIC = metal;
	EMISSION = glow;
}

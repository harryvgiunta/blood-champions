shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Opaque dielectric surfaces; the two authored poses carry their own smooth
// normals and share anatomical coordinates throughout the morph.
uniform int stage_id = 0; // gather / release / flight / puncture / terminal
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform vec4 black_cherry : source_color = vec4(0.18, 0.065, 0.14, 1.0);
uniform vec4 damson : source_color = vec4(0.48, 0.20, 0.38, 1.0);
uniform vec4 foxglove : source_color = vec4(0.74, 0.44, 0.61, 1.0);
uniform vec4 flesh : source_color = vec4(0.91, 0.63, 0.52, 1.0);
uniform vec4 myrtle : source_color = vec4(0.15, 0.27, 0.22, 1.0);
uniform vec4 bloom_wax : source_color = vec4(0.52, 0.62, 0.46, 1.0);
uniform vec4 saffron : source_color = vec4(0.89, 0.54, 0.20, 1.0);

varying float lobe_face;
varying float desiccate;

vec2 rotate_plane(vec2 p, float a) {
	float c = cos(a), s = sin(a);
	return vec2(c*p.x - s*p.y, s*p.x + c*p.y);
}

void vertex() {
	vec3 p = VERTEX;
	vec3 n = NORMAL;
	float t = UV.x, k = UV2.x;
	int part = int(UV2.y + 0.5);
	vec3 down = -normalize(vec3(MODEL_MATRIX[0].y, MODEL_MATRIX[1].y, MODEL_MATRIX[2].y));
	lobe_face = CUSTOM0.w;
	desiccate = 0.0;
	if (stage_id == 0 || stage_id == 2) {
		bool gather = stage_id == 0;
		float shell = float(part == 1);
		float loose = shell*t*t;
		float cinch = smoothstep(0.20, 0.95, phase);
		float turn = gather ? -0.85*(1.0-cinch) : 3.7*TIME;
		float wobble = gather ? 0.16*(1.0-cinch) : 0.23*sin(turn*0.78);
		p.xy = rotate_plane(p.xy, wobble);
		n.xy = rotate_plane(n.xy, wobble);
		float spin = turn + loose * (gather ? 0.29*(1.0-cinch) : -0.20+0.08*sin(2.0*turn+k*6.0));
		p.xz = rotate_plane(p.xz, spin);
		n.xz = rotate_plane(n.xz, spin);
		if (gather) {
			float lift = smoothstep(0.0, 0.64, phase);
			p.xz *= 1.0 + loose*(1.0-cinch)*0.65;
			p *= mix(0.16, 1.0, lift);
			p.y += 0.07 + 0.14*lift;
			p += down*(0.085*sin(phase*PI) + 0.052*loose*(1.0-cinch));
		} else {
			p += down * (0.044*loose);
		}
	} else if (stage_id == 1) {
		// Shed three valves backwards. They peel away instead of supplying a
		// second seed at the staff once the actual projectile has departed.
		float peel = smoothstep(0.012 + 0.10*k, 0.58 + 0.10*k, phase);
		p = mix(CUSTOM0.xyz, p, peel);
		n = normalize(mix(CUSTOM1.xyz, n, peel));
		float turn = 0.47 * peel;
		p.xz = rotate_plane(p.xz, turn);
		n.xz = rotate_plane(n.xz, turn);
		vec3 landing = vec3(cos(17.0*k), 0.0, sin(17.0*k)) * 0.28;
		p = mix(p, landing, smoothstep(0.50+0.12*k, 1.0, phase));
		p += down*(0.21*phase*phase);
		p.y += 0.11 - 0.24*phase;
		desiccate = smoothstep(0.42, 1.0, phase);
	} else {
		bool puncture = stage_id == 3;
		float late = smoothstep(0.52 + 0.08*k, 0.97, phase);
		float crush = sin(PI * clamp(phase / 0.17, 0.0, 1.0));
		float heel = smoothstep(0.03, 0.19, phase);
		float opening = smoothstep(0.065 + 0.12*k + 0.046*t, 0.37 + 0.16*k + 0.045*t, phase);
		if (part <= 2) {
			float unwrap = (part == 1 || puncture) ? smoothstep(0.01+0.035*k, 0.24+0.10*k, phase) : opening;
			p = mix(CUSTOM0.xyz, p, unwrap);
			n = normalize(mix(CUSTOM1.xyz, n, unwrap));
			if (part == 0 || part == 1) {
				float rebound = sin(PI*opening) * t*t;
				float twist = (0.16*rebound - 0.32*late) * t*t;
				p.xz = rotate_plane(p.xz, twist);
				n.xz = rotate_plane(n.xz, twist);
				// The turned lip bows at its neck instead of folding the entire
				// bell back to its bud. The base and rootstock remain planted.
				vec2 dir = normalize(p.xz + vec2(0.00001));
				float bend = (0.10*rebound - (0.59+0.25*k)*late) * t;
				vec2 profile = rotate_plane(vec2(length(p.xz), p.y-0.055), bend);
				p.xz = dir*profile.x;
				p.y = profile.y + 0.055;
				float nr = dot(n.xz, dir);
				vec2 turned = rotate_plane(vec2(nr, n.y), bend);
				n.xz += dir*(turned.x-nr);
				n.y = turned.y;
			}
			p.y *= 1.0 - 0.32*crush;
			p.xz *= 1.0 + 0.17*crush;
		} else if (part == 3) {
			// Tangent-plane extent is the authoritative blast radius at full dig.
			float dig = smoothstep(0.0, 0.14 + 0.06*k, phase);
			p.xz *= mix(0.045, 1.0, dig);
			p.y -= 0.10*(1.0-dig) + 0.11*late;
		} else {
			float rise = smoothstep(0.14, 0.45, phase);
			p *= mix(0.19, 1.0, rise);
			p.y -= 0.13*late;
			if (part == 5) {
				float drop = smoothstep(0.46 + 0.12*k, 0.95, phase);
				p.xz += normalize(p.xz + vec2(0.0001))*(0.26 + 0.09*k)*drop;
				p += down * (0.038*rise + 0.55*drop*drop);
				p.y = max(0.008 + t*0.015, p.y);
			}
		}
		// Set against the actual hit normal, including a wall or ceiling.
		if (part != 3) { p.y += 0.035*(1.0-heel); }
		desiccate = late;
		float settle = smoothstep(puncture ? 0.58 : 0.81, 1.0, phase);
		p *= 1.0 - settle;
		p.y -= 0.025*settle;
	}
	VERTEX = p;
	NORMAL = normalize(n);
}

void fragment() {
	float t = UV.x, s = UV.y, k = UV2.x;
	int part = int(UV2.y + 0.5);
	vec3 dye;
	vec3 scatter = vec3(0.0);
	float rough = 0.61;
	if (part == 0) {
		// Coordinates follow the flesh through the fold. Each valve has its
		// own plum heel and bronze-pink bruises, including on the reverse.
		float inner = smoothstep(-0.68, 0.71, lobe_face);
		float medial = s - 0.22*sin(2.9*t+6.0*k);
		float stain = 0.5 + 0.5*sin(7.3*t + 3.7*s + 4.0*k + 1.65*sin(4.3*t-2.8*s));
		float heel = smoothstep(0.27, 0.79, t + 0.16*abs(medial) + 0.13*stain - 0.08*k);
		vec3 claret = mix(black_cherry.rgb*0.62, damson.rgb, 0.15 + 0.32*stain);
		vec3 violet = mix(damson.rgb, foxglove.rgb, 0.20+0.55*inner+0.19*k);
		vec3 blade = mix(violet, mix(bloom_wax.rgb, flesh.rgb, 0.65), 0.38*stain*stain);
		dye = mix(claret, blade, heel);
		// Subsurface bundles fan out of the claw rather than striping across
		// it. Their vascular stain is diffuse; the shallow relief catches light.
		float spread = 0.22 + 0.67*t;
		float split = abs(abs(medial + 0.07*sin(4.8*t+k)) - spread*(0.65+0.12*s));
		float vessels = exp(-9.0*abs(medial)) + 0.68*exp(-15.0*split);
		float tissue = smoothstep(0.12, 0.33, t)*(1.0-smoothstep(0.77, 1.0, t));
		dye = mix(dye, claret, 0.36*tissue*vessels);
		float grain = medial*(30.0-10.0*t) + 1.7*sin(4.4*t+2.6*s+k);
		float aa = 1.0-smoothstep(0.55, 2.7, fwidth(grain));
		float stria = sin(grain)*(0.54+0.46*stain);
		float fibres = stria*aa;
		dye *= 1.0 + 0.086*fibres;
		float lip = smoothstep(0.70,0.98,t + 0.07*s*s + 0.09*stain);
		dye = mix(dye, flesh.rgb, lip*(0.19+0.39*stain));
		// Bump in the deformed, view-space surface frame; no texture tangents
		// or hard painted highlights. Even the underside has a pebbled cuticle.
		float relief = 0.008*tissue*vessels;
		vec2 dh = vec2(dFdx(relief),dFdy(relief)) + (0.0016*aa)*vec2(dFdx(stria),dFdy(stria));
		dh *= length(MODEL_MATRIX[0].xyz);
		vec3 dx = dFdx(VERTEX), dy = dFdy(VERTEX);
		vec3 sx = cross(dy, NORMAL), sy = cross(NORMAL, dx);
		float area = dot(dx, sx);
		vec3 grad = sign(area)*(dh.x*sx + dh.y*sy)/max(abs(area),0.000001);
		NORMAL = normalize(NORMAL - grad/max(1.0, length(grad)*2.6));
		scatter = mix(damson.rgb, flesh.rgb, stain)*(0.026*heel + 0.17*lip);
		rough = 0.65 + 0.085*stain - 0.10*vessels*tissue - 0.049*fibres;
	} else if (part == 1) {
		float powder = smoothstep(0.14, 0.95, t + 0.16*s + 0.11*k);
		dye = mix(myrtle.rgb, bloom_wax.rgb, 0.14+0.70*powder);
		dye = mix(dye, damson.rgb, 0.13 + 0.24*smoothstep(0.46,0.94,t)*k);
		scatter = bloom_wax.rgb*powder*0.15;
		rough = 0.36 + 0.17*powder;
	} else if (part == 2) {
		dye = mix(black_cherry.rgb, damson.rgb, 0.24 + 0.40*(1.0-t));
		if (stage_id < 3) { dye = mix(dye, flesh.rgb, (1.0-smoothstep(0.0,0.19,t))*0.77); }
		rough = 0.32 + 0.11*t;
	} else if (part == 3) {
		dye = mix(myrtle.rgb, black_cherry.rgb, 0.23 + 0.43*k);
		dye = mix(dye, bloom_wax.rgb, 0.11 + 0.22*t);
		rough = 0.81;
	} else {
		float sac = part == 5 ? 1.0 : smoothstep(0.37,0.65,t);
		dye = mix(mix(black_cherry.rgb, flesh.rgb, 0.26), saffron.rgb, sac);
		dye = mix(dye, flesh.rgb, (0.18+0.21*k)*sac);
		scatter = saffron.rgb*0.16*sac;
		rough = 0.45 + 0.28*sac;
	}
	ALBEDO = mix(dye, mix(black_cherry.rgb, myrtle.rgb, 0.26), desiccate*0.57);
	ROUGHNESS = mix(rough, 0.84, desiccate*0.89);
	SPECULAR = mix(0.43, 0.29, desiccate);
	BACKLIGHT = scatter*(1.0-desiccate);
}

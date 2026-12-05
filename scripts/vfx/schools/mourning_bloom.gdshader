shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Opaque dielectric surfaces. UV.x runs along each organ. For the corolla,
// the custom channels carry two joint centres and the blade's bearing.
uniform int stage_id = 0; // gather / release / flight / puncture / terminal
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform vec4 black_cherry : source_color = vec4(0.18, 0.065, 0.14, 1.0);
uniform vec4 damson : source_color = vec4(0.48, 0.20, 0.38, 1.0);
uniform vec4 foxglove : source_color = vec4(0.74, 0.44, 0.61, 1.0);
uniform vec4 flesh : source_color = vec4(0.91, 0.63, 0.52, 1.0);
uniform vec4 myrtle : source_color = vec4(0.15, 0.27, 0.22, 1.0);
uniform vec4 bloom_wax : source_color = vec4(0.52, 0.62, 0.46, 1.0);
uniform vec4 saffron : source_color = vec4(0.89, 0.54, 0.20, 1.0);
uniform vec4 ghost_silk : source_color = vec4(0.77, 0.89, 0.81, 1.0);

varying float lobe_face;
varying float desiccate;

vec2 rotate_plane(vec2 p, float a) {
	float c = cos(a), s = sin(a);
	return vec2(c*p.x - s*p.y, s*p.x + c*p.y);
}

// Rotate a radial section about its local transverse axis. The very same
// rotation transports the surface normal, including on the hidden underside.
vec3 pitch(vec3 v, vec2 radial, float angle) {
	float r = dot(v.xz, radial);
	vec2 bent = rotate_plane(vec2(r, v.y), angle);
	v.xz += radial*(bent.x-r);
	v.y = bent.y;
	return v;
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
		if (part == 7) {
			// Gather reels in the trailing fibre; flight pays it back out.
			// Delay rotation down its length, not at its weld on the heel.
			float tuck = gather ? mix(0.61, 0.29, cinch) : 1.0;
			p.y = -0.142 + (p.y + 0.142)*tuck;
			n.y /= tuck;
			float drag = t * (gather ? -cinch : -2.0 + 0.42*sin(turn - 6.0*t + 4.0*k));
			p.xz = rotate_plane(p.xz, drag);
			n.xz = rotate_plane(n.xz, drag);
		}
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
		// The release writes two leaf-thin strokes toward the departing seed.
		// The heel disappears first, leaving no second pod at the socket.
		float flick = smoothstep(0.0, 0.46+0.12*k, phase);
		float spent = smoothstep(0.06+0.49*t, 0.46+0.53*t, phase);
		vec3 spine = CUSTOM0.xyz;
		vec3 section = p - spine;
		p = spine + section*(1.0-spent);
		float stretch = mix(0.16, 1.0, flick);
		p.y *= stretch;
		n.y /= stretch;
		float snap = (0.31-0.61*t)*flick;
		p.xz = rotate_plane(p.xz, snap);
		n.xz = rotate_plane(n.xz, snap);
		p += down*(0.12*t*phase*phase);
		desiccate = spent;
	} else {
		bool puncture = stage_id == 3;
		float late = smoothstep(0.52 + 0.08*k, 0.97, phase);
		float heel = smoothstep(0.0, 0.09, phase);
		float crush = heel * (1.0-smoothstep(0.09,0.21,phase));
		if (part == 0) {
			// The blade first grows tucked against the cracked seed. Its claw
			// swings out before the rolled lip uncocks about the second joint.
			vec2 radial = vec2(cos(CUSTOM1.w), sin(CUSTOM1.w));
			float swing = smoothstep(0.13+0.08*k, 0.39+0.10*k, phase);
			float uncurl = smoothstep(0.21+0.12*k+0.10*t, 0.44+0.10*k+0.10*t, phase);
			float roll = smoothstep(0.51,0.73,t) * (1.58*(1.0-uncurl) - 0.34*late);
			float hinge = 0.89*(1.0-swing) - 0.085*late;
			p = CUSTOM1.xyz + pitch(p-CUSTOM1.xyz, radial, roll);
			p = CUSTOM0.xyz + pitch(p-CUSTOM0.xyz, radial, hinge);
			n = pitch(n, radial, roll+hinge);
			float grow = smoothstep(0.09+0.08*k+0.09*t, 0.28+0.07*k+0.11*t,phase);
			p = CUSTOM0.xyz + (p-CUSTOM0.xyz)*mix(0.045,1.0,grow);
		} else if (part == 1 || part == 2) {
			// Hold the actual capsule against the plane, flatten, THEN part
			// the valves. A continuing shot leaves just the puncture scales.
			float split = smoothstep(0.085+0.032*k, 0.26+0.06*k, phase);
			vec3 pressed = vec3(1.0+0.24*crush, 1.0-0.49*crush, 1.0+0.24*crush);
			p = mix(CUSTOM0.xyz*pressed, p, split);
			n = normalize(mix(normalize(CUSTOM1.xyz/pressed), n, split));
		} else if (part == 3) {
			// A moving growth front, measured in tangent-plane radius. Forks
			// sprout as the parent reaches them, and wither in place tip-first.
			float front = smoothstep(0.045,0.42,phase)*(1.0-smoothstep(0.79,1.0,phase));
			float reach = length(CUSTOM0.xz);
			float bud = smoothstep(reach-0.105,reach,front);
			p = CUSTOM0.xyz + (p-CUSTOM0.xyz)*bud;
			p.y += 0.08*bud*(1.0-bud);
		} else {
			float rise = smoothstep(0.155+0.05*k, 0.41+0.07*k, phase);
			p *= mix(0.14, 1.0, rise);
			p.y += 0.018*(1.0-rise);
			if (part == 5) {
				// A short impulse and constant world-down acceleration. Solve
				// against the known contact plane only (local +Y is its normal).
				float dt = max(phase - (0.44+0.15*k), 0.0);
				p.xz += normalize(p.xz + vec2(0.0001))*(0.24+0.12*k)*dt;
				p.y += 0.16*dt;
				p += down*1.95*dt*dt;
				p.y = max(0.003 + 0.012*t, p.y);
			}
		}
		// Set against the actual hit normal, including a wall or ceiling.
		if (part == 1 || part == 2) { p.y += 0.024*(1.0-heel); }
		desiccate = late;
		float settle = smoothstep(puncture ? 0.58 : 0.81, 1.0, phase);
		// Spent grains stay on their falling/landing path rather than being
		// pulled back uphill into the shrinking receptacle.
		if (part != 3 && part != 5) {
			p *= 1.0 - settle;
			p.y -= 0.025*settle;
		}
	}
	VERTEX = p;
	NORMAL = normalize(n);
}

void fragment() {
	float t = UV.x, s = UV.y, k = UV2.x;
	int part = int(UV2.y + 0.5);
	vec3 dye;
	vec3 scatter = vec3(0.0);
	vec3 afterlight = vec3(0.0);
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
		scatter = mix(foxglove.rgb, flesh.rgb, stain)*(0.025*heel + 0.65*lip);
		rough = 0.57 + 0.085*stain - 0.08*vessels*tissue - 0.05*fibres - 0.12*lip;
	} else if (part == 1) {
		float powder = smoothstep(0.14, 0.95, t + 0.16*s + 0.11*k);
		if (stage_id < 3) {
			dye = mix(myrtle.rgb, bloom_wax.rgb, 0.14+0.70*powder);
			dye = mix(dye, damson.rgb, 0.13 + 0.24*smoothstep(0.46,0.94,t)*k);
			scatter = bloom_wax.rgb*powder*0.15;
			rough = 0.36 + 0.17*powder;
		} else {
			dye = mix(myrtle.rgb, bloom_wax.rgb, 0.07+0.31*powder + 0.08*s*s);
			rough = 0.78 + 0.11*powder;
		}
	} else if (part == 2) {
		dye = mix(black_cherry.rgb, damson.rgb, 0.24 + 0.40*(1.0-t));
		if (stage_id < 3) { dye = mix(dye, flesh.rgb, (1.0-smoothstep(0.0,0.19,t))*0.77); }
		rough = 0.32 + 0.11*t;
	} else if (part == 3) {
		dye = mix(myrtle.rgb, black_cherry.rgb, 0.23 + 0.43*k);
		dye = mix(dye, bloom_wax.rgb, 0.11 + 0.22*t);
		float sap = (1.0-smoothstep(0.01,0.08,abs(phase-(0.08+0.31*t))))*(1.0-t);
		dye = mix(dye, ghost_silk.rgb, 0.32*sap);
		rough = 0.81;
	} else if (part == 7) {
		// Light runs as sap down one continuous fibre, never detached beads.
		float rib = pow(abs(lobe_face), 4.0);
		float thread = 0.5+0.5*cos(6.0*t - (stage_id == 2 ? 3.7*TIME : 4.3*phase) + 3.0*k);
		dye = mix(mix(damson.rgb, foxglove.rgb, k), ghost_silk.rgb, 0.28+0.46*rib+0.24*t);
		afterlight = ghost_silk.rgb*(0.10+0.39*thread)*rib;
		scatter = ghost_silk.rgb*0.37;
		rough = 0.49;
	} else if (part == 6) {
		// The tube's UV runs over its rim and back down the inner wall.
		float rim = 1.0-smoothstep(0.015,0.30,abs(t-0.49));
		float inner = smoothstep(0.50,0.91,t);
		dye = mix(black_cherry.rgb, damson.rgb, (0.13+0.63*rim)*(0.82+0.16*s));
		dye *= 1.0-0.49*inner;
		scatter = damson.rgb*0.10*rim;
		rough = 0.69 - 0.21*rim;
	} else {
		float sac = part == 5 ? 1.0 : smoothstep(0.35,0.52,t);
		vec3 cream = vec3(0.91,0.74,0.44);
		dye = mix(mix(black_cherry.rgb, flesh.rgb, 0.32), mix(saffron.rgb,cream,0.48+0.28*k), sac);
		scatter = cream*0.20*sac;
		rough = 0.54 + 0.29*sac;
	}
	ALBEDO = mix(dye, mix(black_cherry.rgb, myrtle.rgb, 0.26), desiccate*0.57);
	ROUGHNESS = mix(rough, 0.84, desiccate*0.89);
	SPECULAR = mix(0.43, 0.29, desiccate);
	BACKLIGHT = scatter*(1.0-desiccate);
	EMISSION = afterlight*(1.0-desiccate);
}

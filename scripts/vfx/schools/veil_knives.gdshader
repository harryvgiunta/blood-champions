shader_type spatial;
render_mode cull_back, blend_mix, depth_prepass_alpha, diffuse_burley, specular_schlick_ggx;

uniform int motif = 0; // intake, bellows, gathered cape, peeling cape
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform vec3 fall_dir = vec3(0.0,-1.0,0.0);
uniform vec3 slip = vec3(0.0);
uniform vec4 jet : source_color = vec4(0.135,0.146,0.154,1.0);
uniform vec4 slate : source_color = vec4(0.42,0.45,0.46,1.0);
uniform vec4 lining : source_color = vec4(0.32,0.33,0.34,1.0);
uniform vec4 nickel : source_color = vec4(0.80,0.81,0.79,1.0);
varying vec3 cloth;

vec2 turn(vec2 v, float angle) {
	float c = cos(angle);
	float s = sin(angle);
	return vec2(c * v.x - s * v.y, s * v.x + c * v.y);
}

vec3 shape(vec3 p, float lag) {
	float beat = max(0.0, phase - 0.09 * lag);
	if (motif < 2) {
		// Swell off the side of the steel; the air nips shut lengthwise as
		// the heavy cheek rolls back under the lighter one. Keep X off-axis.
		float draw = smoothstep(0.0, 0.29, beat);
		float relax = smoothstep(0.39, 0.99, beat);
		float rebound = sin(12.0 * max(0.0, beat - 0.28)) * exp(-6.5 * max(0.0, beat - 0.28));
		vec3 pinch = motif == 0 ? vec3(.09,0.0,-.24) : vec3(.16,0.0,-.16);
		vec3 q = p - pinch;
		float spring = 0.57 + 0.47 * draw + 0.09 * rebound;
		q.xy *= max(0.045, spring * (1.0 - 0.95 * relax));
		q.z *= (0.54 + 0.54 * draw) * (1.0 - 0.88 * relax);
		if (motif == 0) {
			q.xy = turn(q.xy, draw * (0.6 * p.z - 0.15) + 0.50 * relax);
			q.z += .025 * relax;
		} else {
			q.xy = turn(q.xy, (lag - 0.42) * (1.4 * draw - 1.9 * relax));
			q.y -= relax * 0.11;
		}
		return pinch + vec3(.018 * draw,-.032 * relax,0.0) + q;
	}
	float skirt = smoothstep(0.02,0.65,-p.y);
	vec3 clasp = vec3(-.23,-.025,.074);
	vec3 fold = p - clasp;
	if (motif == 2) {
		// The clasp goes first. The hem still occupies the old shoulder's
		// space while its upper fold gathers; gravity keeps it hanging.
		float cinch = smoothstep(0.03,0.89,beat - .18 * skirt);
		fold.xz = turn(fold.xz,cinch * (.25 + .92 * skirt));
		fold.xz *= 1.0 - .83 * cinch;
		fold.y *= 1.0 - .68 * cinch;
		return clasp + fold + slip * skirt * sin(3.14159 * cinch) + fall_dir * (.14 * cinch);
	}
	// The short yoke stays at the new shoulder. A delayed lower panel
	// swings out, unrolls, then hangs below it; no solid shrinking torso.
	float drop = smoothstep(0.015,0.71,beat - .13 * skirt);
	float swing = sin(3.14159 * drop) * skirt;
	fold.y *= .48 + .52 * drop;
	fold.xz = turn(fold.xz, -.63 * swing);
	return clasp + fold + vec3(-.085,0.0,.13) * swing + fall_dir * (.13 * skirt * drop * drop);
}

void vertex() {
	cloth = VERTEX;
	// Transport the loft's smooth normal with the bending cloth, rather
	// than shading the rolled-under hem with its original upright normal.
	vec3 t = normalize(cross(NORMAL, abs(NORMAL.y) < 0.8 ? vec3(0,1,0) : vec3(1,0,0)));
	vec3 b = cross(NORMAL, t);
	vec3 centre = shape(cloth, UV2.x);
	vec3 du = shape(cloth + 0.003 * t, UV2.x) - centre;
	vec3 dv = shape(cloth + 0.003 * b, UV2.x) - centre;
	vec3 bend = cross(du, dv);
	NORMAL = dot(bend,bend) > 1e-16 ? normalize(bend) : NORMAL;
	VERTEX = centre;
}

void fragment() {
	// Fraying from the open hem, not a uniformly fading shell. The two
	// pockets have opposite UV runs, but their dense ends both lead.
	float rip = 0.5 + 0.5 * sin(dot(cloth,vec3(12.0,6.6,8.2)) + 1.65 * sin(10.0 * cloth.y - 5.0 * cloth.x));
	float nose = motif == 0 ? UV.x : 1.0 - UV.x;
	float fray = motif >= 2 ? 0.95 + cloth.y * 0.29 : 0.70 + 0.20 * nose;
	float remaining = 1.0 - smoothstep(fray - 0.13,fray + 0.06 * rip,phase);

	float bias = dot(cloth, vec3(181.0, 143.0, 102.0));
	float twill = sin(bias) * (1.0 - smoothstep(0.65, 2.9, fwidth(bias)));
	float broad = 0.5 + 0.5 * sin(cloth.y * 4.0 - cloth.x * 7.0 + cloth.z * 8.0);
	vec3 pile = mix(jet.rgb, slate.rgb, 0.13 + 0.51 * UV2.y + 0.17 * broad);
	pile = mix(pile, lining.rgb, smoothstep(0.56, 0.85, UV2.y) * (0.3 + 0.17 * broad));
	float grazing = 1.0 - abs(dot(normalize(NORMAL),VIEW));
	float catch_light;
	float coverage;
	if (motif < 2) {
		// Silver across the compressed face, never along the whole knife.
		float seam = .77 + .08 * cos(6.28318 * UV.y);
		catch_light = (1.0 - smoothstep(.045,.17,abs(nose-seam))) * (.48 + .22 * grazing);
		coverage = .12 + .84 * smoothstep(.12,.77,nose);
	} else {
		// A turned hem catches a little weft, but the cloth stays matte.
		catch_light = (.06 + .19 * grazing) * smoothstep(.54,.95,UV.x) * (.68 + .22 * broad);
		coverage = .82 + .14 * (1.0 - UV.x);
	}
	ALBEDO = mix(pile * (1.0 + twill * .042), nickel.rgb, catch_light);
	ROUGHNESS = mix(.90 + .025 * twill,.54,catch_light);
	SPECULAR = mix(.22,.42,catch_light);
	ALPHA = coverage * remaining;
}

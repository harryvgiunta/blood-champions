shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform int motif = 0; // intake, bellows, gathered cape, peeling cape
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform vec4 jet : source_color = vec4(0.117, 0.126, 0.168, 1.0);
uniform vec4 slate : source_color = vec4(0.375, 0.389, 0.443, 1.0);
uniform vec4 lining : source_color = vec4(0.361, 0.283, 0.318, 1.0);
uniform vec4 nickel : source_color = vec4(0.747, 0.724, 0.676, 1.0);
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
		vec3 q = p - vec3(0.20, 0.0, -0.01);
		float spring = 0.57 + 0.47 * draw + 0.09 * rebound;
		q.xy *= max(0.045, spring * (1.0 - 0.95 * relax));
		q.z *= (0.54 + 0.54 * draw) * (1.0 - 0.88 * relax);
		if (motif == 0) {
			q.xy = turn(q.xy, draw * (0.6 * p.z - 0.15) + 0.50 * relax);
			q.z -= 0.075 * draw - 0.10 * relax;
		} else {
			q.xy = turn(q.xy, (lag - 0.42) * (1.4 * draw - 1.9 * relax));
			q.y -= relax * 0.11;
		}
		return vec3(0.20 + 0.045 * draw, -0.043 * relax, -0.01) + q;
	}
	float skirt = clamp(-p.y, 0.0, 1.0);
	if (motif == 2) {
		// The heavy back is sucked through the waist. The loose hem stays
		// full a moment longer, then twists into the same small knot.
		float cinch = smoothstep(0.015, 0.78, beat - 0.10 * skirt);
		float tuck = smoothstep(0.13, 0.97, beat);
		vec2 roll = turn(p.xz, (0.46 + 1.27 * skirt) * cinch);
		return vec3(roll.x * (1.0 - 0.96 * cinch),
			mix(p.y, -0.57, tuck) - 0.09 * tuck,
			roll.y * (1.0 - 0.96 * cinch) - 0.06 * tuck);
	}
	// Lift the yoke, peel the free hem backwards, then let the whole bias
	// fold sag to the off-side hip. Nothing crosses the open front.
	float pull = smoothstep(0.0, 0.55, beat - 0.14 * skirt);
	float fall = smoothstep(0.36, 0.99, beat);
	float lift = sin(3.14159 * pull) * (0.10 + 0.06 * skirt);
	vec2 roll = turn(p.xz, pull * (0.41 + 0.85 * skirt + 0.15 * lag));
	vec3 swung = vec3(roll.x - 0.19 * pull, p.y + lift + 0.075 * pull,
		roll.y + pull * (0.17 + 0.32 * skirt));
	return mix(swung, vec3(-0.33, -0.78, 0.42), fall * 0.96);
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
	NORMAL = normalize(bend + NORMAL * 1e-12);
	VERTEX = centre;
}

void fragment() {
	// Self-occluding, depth-writing ink. A single coarse, advecting edge
	// unpicks the taper; never randomise opacity by triangle or frame.
	float rip = 0.5 + 0.5 * sin(dot(cloth, vec3(12.0, 6.6, 8.2)) + 1.65 * sin(10.0 * cloth.y - 5.0 * cloth.x));
	float edge = motif >= 2 ? clamp(0.12 - cloth.y * 0.65, 0.0, 1.0) : clamp(0.4 + 1.7 * cloth.z, 0.0, 1.0);
	float fray = 0.63 + 0.17 * (1.0 - edge) + 0.13 * rip + 0.05 * UV2.x;
	if (phase >= fray) discard;

	float bias = dot(cloth, vec3(181.0, 143.0, 102.0));
	float twill = sin(bias) * (1.0 - smoothstep(0.65, 2.9, fwidth(bias)));
	float broad = 0.5 + 0.5 * sin(cloth.y * 4.0 - cloth.x * 7.0 + cloth.z * 8.0);
	vec3 pile = mix(jet.rgb, slate.rgb, 0.13 + 0.51 * UV2.y + 0.17 * broad);
	pile = mix(pile, lining.rgb, smoothstep(0.56, 0.85, UV2.y) * (0.3 + 0.17 * broad));
	// A few flecks of silver weft turn through the light on the crest.
	// They are part of the folds, not a bright duplicate cutting edge.
	float catch_light = 0.0;
	if (motif < 2) {
		vec2 weft = vec2((cloth.z + 0.055 + 0.042 * UV2.x) * 20.0,
			(cloth.x - 0.27 + 0.4 * cloth.y) * 15.0);
		float silver = 1.0 - smoothstep(0.44, 1.0, length(weft));
		catch_light = silver * (0.69 + 0.17 * twill) * (1.0 - smoothstep(0.09, 0.32, abs(phase - 0.34 - 0.12 * UV2.x)));
	}
	ALBEDO = mix(pile * (1.0 + twill * 0.042), nickel.rgb, catch_light);
	ROUGHNESS = mix(0.86 + 0.035 * twill, 0.29, catch_light);
	METALLIC = 0.74 * catch_light;
	SPECULAR = mix(0.25, 0.62, catch_light);
}

shader_type spatial;
render_mode cull_back, blend_mix, depth_prepass_alpha, diffuse_burley, specular_schlick_ggx;

// Local +Z runs back over the ground. No visible station can exceed the
// observed arc length. Scuffs reuse the lit surface but have a fixed floor frame.
uniform vec3 spine[12];
uniform vec3 ups[12];
uniform vec3 aft = vec3(0.0, 0.0, 1.0);
uniform float first_span = 1.0;
uniform float travel = 0.0;
uniform float age = 0.0;
uniform float settle : hint_range(0.0, 1.0) = 0.0;
uniform float brake = 0.0;
uniform vec4 wall = vec4(0.0);
uniform vec4 clay : source_color = vec4(0.52, 0.40, 0.30, 1.0);
uniform vec4 lees : source_color = vec4(0.29, 0.30, 0.32, 1.0);
uniform vec4 silt : source_color = vec4(0.75, 0.68, 0.56, 1.0);
uniform vec4 chalk : source_color = vec4(0.71, 0.72, 0.68, 1.0);

varying vec3 cloud_coord;
varying float compression;
varying float wall_clearance;

float grit(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1087, 0.0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float dust(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f*f*(3.0-2.0*f);
	vec2 k = vec2(0.0,1.0);
	return mix(mix(mix(grit(i), grit(i+k.yxx), f.x), mix(grit(i+k.xyx), grit(i+k.yyx), f.x), f.y),
		mix(mix(grit(i+k.xxy), grit(i+k.yxy), f.x), mix(grit(i+k.xyy), grit(i+k.yyy), f.x), f.y), f.z);
}

vec2 turn(vec2 p, float a) {
	float c = cos(a), s = sin(a);
	return vec2(c*p.x - s*p.y, s*p.x + c*p.y);
}

void vertex() {
	float kind = UV2.x, seed = UV2.y, hand = UV.y;
	float u = UV.x;
	vec3 p = VERTEX;
	vec3 n = NORMAL;
	vec2 center = vec2(COLOR.r*2.0-1.0, COLOR.g);
	vec2 shell = p.xy-center;
	cloud_coord = vec3(shell*9.0 + seed*17.0, p.z*4.1);
	compression = 1.0;
	if (kind < 2.5) {
		bool bow = kind > 1.5;
		float lane = min(travel / 2.05, 1.0);
		float station = p.z * lane / 0.24;
		float slot = station < first_span ? station/max(first_span,0.00001) : 1.0+station-first_span;
		slot = clamp(slot,0.0,10.9999);
		int i = int(slot);
		vec3 knot = mix(spine[i], spine[i+1], fract(slot));
		vec3 up = normalize(mix(ups[i], ups[i+1], fract(slot)));
		vec3 chord = spine[i+1]-spine[i];
		vec3 z = dot(chord,chord) > 0.000001 ? normalize(chord) : aft;
		vec3 x = normalize(cross(up,z));
		z = cross(x,up);
		float ground_d = travel - p.z*lane;
		float opened = smoothstep(0.012, bow ? 0.52 : 0.98, travel);
		float roll = ground_d*5.7 + seed*6.0 - age*3.5;
		float curl = hand*(0.69*sin(roll) + settle*0.57);
		float pulse = 1.0 + 0.17*cos(roll) + 0.13*sin(roll*1.62+seed);
		if (bow) {
			p.y *= (0.78+0.22*opened) * (1.0-0.53*settle);
		} else {
			// Compress at the ankle, heave out and up, then come apart over
			// the same ground. The undercut and its pigment rotate together.
			vec2 rolled = turn(shell,curl);
			p.x = center.x + rolled.x*pulse + hand*(settle*0.12 + 0.033*sin(roll));
			p.y = max(0.014, center.y + rolled.y*pulse + 0.037*sin(roll)*sin(u*3.14159));
			p.y = p.y*(0.55+0.45*opened)*(1.0+0.19*sin(settle*4.2)) + settle*0.10;
			n.xy = turn(n.xy,curl);
		}
		p.x *= mix(0.44,1.0,opened);
		cloud_coord.z = ground_d*4.1 + seed*20.0;
		cloud_coord.xy += vec2(cos(roll),sin(roll))*0.56;
		compression = opened;
		VERTEX = knot + x*p.x + up*p.y;
		NORMAL = normalize(x*n.x + up*n.y + z*n.z / max(lane,0.10));
	} else {
		float t = settle;
		float drive = 1.0-pow(1.0-t,3.0);
		if (kind < 3.5) {
			float curl = hand*(0.85*drive + 0.33*sin(u*6.0-t*4.0));
			vec2 rolled = turn(shell, curl);
			p.x = center.x*(0.46+drive*(0.83+0.25*brake)) + rolled.x*(0.50+drive);
			p.y = max(0.012,center.y*(0.36+1.20*drive) + rolled.y*(0.38+drive))
				+ drive*(0.02+0.070*u) - 0.045*t*t;
			n.xy = turn(n.xy,curl);
			cloud_coord += vec3(0.62*drive, -0.51*drive, seed*19.0);
		} else {
			// A short ballistic hop; grip the support again before fading.
			float hop = clamp((t-0.02-seed*0.10)/(0.61+seed*0.19),0.0,1.0);
			p.x += hand*hop*(0.18+seed*0.24);
			p.y += 4.0*hop*(1.0-hop)*(0.085+seed*0.17);
			p.z += hop*0.09;
		}
		VERTEX = p;
		NORMAL = normalize(n);
	}
	wall_clearance = dot(wall, MODEL_MATRIX * vec4(VERTEX,1.0));
}

void fragment() {
	if (wall_clearance < -0.001) { discard; }
	float kind = UV2.x, seed = UV2.y;
	float u = UV.x;
	float body = dust(cloud_coord);
	float powder = dust(cloud_coord*2.56 + body*1.7);
	float density = 0.69*body + 0.31*powder;
	float facing = max(0.0,dot(normalize(NORMAL),VIEW));
	bool slip = abs(kind-1.0) < 0.3;
	bool stone = kind > 3.5;
	float release = smoothstep(0.07,1.0,settle);
	float tail = kind < 1.5 ? smoothstep(0.53,1.0,u) : 0.0;
	float edge = smoothstep(0.0,0.65, facing);
	float body_mask = smoothstep(0.15,0.57, density*0.74 + edge*0.35 - tail*0.18 - release*0.53);
	vec3 pigment = mix(lees.rgb,clay.rgb,0.27 + 0.58*body);
	pigment = mix(pigment, slip ? chalk.rgb : silt.rgb, 0.17 + 0.55*density);
	float alpha = body_mask * mix(0.64,1.0,edge) * mix(0.45,1.0,compression);
	if (slip) { alpha *= 0.23+0.45*density; }
	if (kind > 2.5) { alpha *= smoothstep(0.0,0.09,settle); }
	if (stone) {
		pigment = mix(lees.rgb,clay.rgb,seed*0.78);
		alpha = smoothstep(0.025,0.10,settle)*(1.0-0.8*smoothstep(0.73,1.0,settle));
	}
	alpha *= 1.0-smoothstep(0.59,1.0,settle);
	if (alpha < 0.009) { discard; }
	ALBEDO = pigment;
	ROUGHNESS = stone ? 0.86 : 1.0;
	SPECULAR = stone ? 0.24 : 0.09;
	ALPHA = alpha;
}

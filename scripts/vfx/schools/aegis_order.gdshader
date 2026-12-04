shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform int stroke = 0; // piston, fracture, running prow, cast-off prow, fault, vault
varying vec3 casting;
varying vec3 die_normal;
varying float lifetime;

vec3 turn(vec3 v, vec3 axis, float a) {
	return v*cos(a) + cross(axis,v)*sin(a) + axis*dot(v,axis)*(1.0-cos(a));
}

void vertex() {
	casting = VERTEX;
	die_normal = NORMAL;
	float lag = stroke == 4 ? 0.34*length(UV2) : UV2.x;
	float t = clamp((phase-lag)/(1.0-lag),0.0,1.0);
	lifetime = t;
	vec3 size = vec3(1.0);
	vec3 offset = vec3(0.0);
	vec3 axis = vec3(1.0,0.0,0.0);
	vec3 pivot = vec3(0.0);
	float angle = 0.0;
	if (stroke == 0) {
		// Squash the skirt against the face, fire the die, then let its
		// short throw arrive at the stop with a single damped kick.
		float fill = smoothstep(0.0,0.16,t);
		float ram = smoothstep(0.13,0.43,t);
		float rest = max(0.0,t-0.43);
		float kick = sin(rest*18.0)*exp(-rest*7.0);
		size = vec3(0.45+0.66*fill-0.15*ram,0.65+0.35*fill,
			0.36-0.16*fill+0.88*ram-0.12*kick);
		offset.z = -0.28*ram - 0.08*kick - 0.13*t*t;
	} else if (stroke == 1) {
		float blow = smoothstep(0.02,0.29,t);
		float cleave = smoothstep(0.19,0.67,t);
		float a = UV2.y*6.2831853;
		vec3 out_dir = vec3(cos(a),sin(a),0.0);
		axis = vec3(-out_dir.y,out_dir.x,0.0);
		pivot = (out_dir*0.18 + vec3(0.0,0.0,-0.30))*cleave;
		angle = (0.26+0.21*UV2.y)*cleave;
		size = vec3(vec2(0.71+0.29*blow), 0.46+0.54*blow);
		offset = out_dir*(0.17*cleave+0.18*t*t);
		offset.y -= 0.21*t*t;
		offset.z -= 0.25*blow + 0.27*t*t;
	} else if (stroke == 2 || stroke == 3) {
		// Pressure swells from the keel outwards. On release the lighter
		// tail lifts and flattens, while the prow continues along local -Z.
		float w = clamp(abs(VERTEX.x),0.0,1.0);
		float gather = stroke == 2 ? smoothstep(0.0,0.60,t-0.11*w) : 1.0;
		float spill = stroke == 3 ? smoothstep(0.10,0.93,t) : 0.0;
		size = vec3(0.37+0.63*gather+0.17*spill,0.55+0.45*gather-0.64*spill,
			0.30+0.70*gather-0.26*spill);
		offset.z = -0.51*spill;
		offset.y = 0.14*w*w*spill-0.08*spill;
	} else if (stroke == 4) {
		// UV2 is the fault cell's fixed hinge; its embedded metal follows
		// the same transform. A heavy toe never flies loose like gravel.
		float lift = smoothstep(0.015,0.30,t);
		float sink = smoothstep(0.43,0.99,t);
		float bounce = max(0.0,t-0.30);
		float weight = lift*(1.0-sink);
		vec2 radial = normalize(UV2 + vec2(0.001));
		axis = vec3(-radial.y,0.0,radial.x);
		pivot = vec3(UV2.x,0.0,UV2.y);
		angle = weight*(0.18+0.32*abs(radial.x)) + 0.12*sin(bounce*16.0)*exp(-6.0*bounce);
		offset = vec3(0.032*weight*radial.x, -0.19+0.20*lift-0.22*sink, 0.032*weight*radial.y);
	} else {
		// The lip first catches on the rim, then rolls UP around it. The
		// two hanging ends drag behind the broad centre of the vault.
		float spring = smoothstep(0.065,0.49,t-0.075*abs(VERTEX.x));
		float settle = smoothstep(0.48,0.92,t);
		float rise = spring-0.12*settle;
		size = vec3(0.33+0.67*spring, 0.32+0.68*rise,0.46+0.54*spring);
		angle = -0.56+0.80*spring-0.22*settle;
		offset = vec3(0.0,-0.14+0.61*rise,-0.31*rise-0.15*t*t);
	}
	VERTEX = turn((VERTEX-pivot)*size,axis,angle) + pivot + offset;
	NORMAL = normalize(turn(NORMAL/size,axis,angle));
}

float hash3(vec3 p) {
	p = fract(p*vec3(0.1031,0.11369,0.13787));
	p += dot(p,p.yzx+19.19);
	return fract((p.x+p.y)*p.z);
}

float pits(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f*f*(3.0-2.0*f);
	return mix(mix(mix(hash3(i), hash3(i+vec3(1,0,0)), f.x),
		mix(hash3(i+vec3(0,1,0)), hash3(i+vec3(1,1,0)), f.x), f.y),
		mix(mix(hash3(i+vec3(0,0,1)), hash3(i+vec3(1,0,1)), f.x),
		mix(hash3(i+vec3(0,1,1)), hash3(i+vec3(1,1,1)), f.x), f.y), f.z);
}

void fragment() {
	float t = lifetime;
	float mottling = pits(casting*vec3(7.3,9.0,6.7));
	// Last pressure unwinds from the thin edges in material space. Never
	// submit a blended sheet, particularly if a rushing camera catches up.
	float edge = clamp(0.52*mottling+0.24*abs(casting.x)+0.14*abs(die_normal.y)+0.05,0.0,1.0);
	float appear = stroke == 3 ? 1.0 : smoothstep(0.0,0.075,t);
	float release = stroke == 2 ? smoothstep(0.90,1.0,t) : smoothstep(0.68,1.0,t);
	float nearby = smoothstep(0.46,0.96,-VERTEX.z);
	if (min(appear,nearby) <= edge || release >= 1.0-edge) { discard; }
	bool earth = COLOR.a < 0.15;
	bool glaze = !earth && COLOR.a < 0.50;
	vec3 pigment = COLOR.rgb;
	float metal = earth ? 0.013 : (glaze ? 0.12 : 0.69);
	float rough = earth ? 0.91 : (glaze ? 0.38 : 0.46);
	if (stroke == 1) {
		// Smoke-dark interior, oxide pooled in the belly, warmer broken edges.
		float inside = smoothstep(0.04,0.74,die_normal.z);
		float bruise = clamp(0.51*inside+0.42*smoothstep(0.43,0.84,mottling),0.0,0.78);
		pigment = mix(pigment,vec3(0.205,0.18,0.235),bruise);
		rough += 0.17*bruise;
	} else if (stroke == 2 || stroke == 3) {
		float recess = smoothstep(0.15,0.84,-die_normal.y);
		pigment = mix(pigment,vec3(0.15,0.265,0.29),0.58*recess);
	} else if (stroke == 5) {
		float rolled = smoothstep(0.37,0.50,-casting.z);
		pigment = mix(pigment,vec3(0.67,0.57,0.395),rolled*0.84);
		metal += 0.39*rolled;
	}
	ALBEDO = pigment*(0.905+0.14*mottling);
	METALLIC = metal;
	ROUGHNESS = clamp(rough+0.09*(mottling-0.5),0.10,0.97);
	SPECULAR = earth ? 0.24 : 0.48;
	// A little colour remains in shadow; relief and specular belong to scene light.
	EMISSION = pigment*(earth ? 0.012 : 0.055);
}

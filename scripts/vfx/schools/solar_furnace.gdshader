shader_type spatial;
render_mode cull_back, shadows_disabled, specular_disabled;

// Thick fuel writes depth. Temperature is organized around the pressure
// centre; texture perturbs the transition rather than lighting the whole skin.
uniform sampler2D flow_map : repeat_enable, filter_linear_mipmap;
uniform int beat = 2; // gather, release, flight, contact, burst
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform vec4 char_color : source_color = vec4(0.24, 0.14, 0.13, 1.0);
uniform vec4 oxide : source_color = vec4(0.63, 0.22, 0.065, 1.0);
uniform vec4 copper : source_color = vec4(1.0, 0.37, 0.045, 1.0);
uniform vec4 kernel : source_color = vec4(1.0, 0.88, 0.59, 1.0);

varying vec3 skin;
varying float age;
varying float cooled;
varying float inside_wash;

vec2 turn(vec2 v, float a) {
	float c = cos(a), s = sin(a);
	return vec2(c*v.x-s*v.y, s*v.x+c*v.y);
}

void vertex() {
	vec3 v = VERTEX, n = NORMAL;
	skin = v;
	float p = phase, u = UV.x, seed = UV.y;
	float jacket = COLOR.r;
	age = beat == 2 ? TIME : p;
	cooled = 0.0;
	// The inner face receives light from the chamber, not from the viewer.
	inside_wash = dot(n, normalize(vec3(-v.x, 0.09-v.y*0.10, -v.z) + vec3(0.0001)));
	float wave = sin(6.1*age + 5.7*seed - 8.8*u);
	v += n*(beat < 3 ? 0.020 : 0.012)*wave*sin(PI*u);
	float twist = 0.0;
	vec3 stretch = vec3(1.0);
	vec3 shift = vec3(0.0);
	if (beat == 0) {
		// Ignite the small chamber first. The aft ends of the intake folds
		// keep their momentum while their roots wind tight against the seed.
		float fill = smoothstep(0.0,0.44,p);
		float draw = smoothstep(0.24+0.18*u,0.94+0.05*u,p);
		float volume = mix(0.20,1.0,fill)*mix(1.0,0.80,draw);
		float intake = mix(1.0,1.14-0.45*draw,jacket);
		stretch = vec3(volume*intake,volume*(1.0-0.27*draw),volume*intake);
		twist = jacket*(0.83*u + draw*(1.65-0.85*u));
		shift.y = draw*(0.075+0.055*u*jacket);
	} else if (beat == 1) {
		// The compressed throat opens axially. The cooler back lip folds
		// back onto the staff instead of both volumes shooting forward.
		float snap = 1.0-pow(1.0-p,6.0);
		float tuck = smoothstep(0.23+seed*0.10,1.0,p);
		float width = mix(1.05-0.34*snap,0.79+0.12*snap,jacket)*(1.0-0.99*tuck);
		stretch = vec3(width,(0.19+snap*(1.04-0.39*jacket))*(1.0-0.99*tuck),width);
		shift.y = snap*mix(0.22,-0.095,jacket);
		twist = jacket*(0.66*snap-0.47*tuck);
		cooled = tuck;
	} else if (beat == 2) {
		// The chamber precesses slowly; only the gas shears downstream.
		twist = 0.25*sin(2.1*age);
		stretch.y = 1.0+0.055*wave;
		shift.z = 0.024*sin(4.3*age);
	} else {
		// The nose first piles up on the actual face. Sideways venting then
		// outruns the fuel bed, which contracts as its pressure is spent.
		float crush = smoothstep(0.0,0.09,p);
		float vent = 1.0-pow(1.0-smoothstep(0.055,0.48,p),2.4);
		cooled = smoothstep(0.28,0.82,p);
		stretch.xz = vec2(0.31-0.13*crush+0.82*vent)*(1.0-0.68*cooled);
		stretch.y = (1.0-0.62*crush+0.54*vent)*(1.0-0.79*cooled);
		shift.y = 0.007+0.026*vent*(1.0-cooled);
		twist = 0.21*(1.0-vent) + 0.12*sin(5.0*u+4.7*seed-3.0*p)*vent;
	}
	v.xz = turn(v.xz,twist);
	n.xz = turn(n.xz,twist);
	v = v*stretch+shift;
	n = normalize(n/max(stretch,vec3(0.001)));
	if (beat >= 3) {
		v.y = max(0.004,v.y);
		v /= max(1.0,length(v)); // the solved radius, also on oblique walls
		if (beat == 3) { v *= 0.41; }
	}
	NORMAL = n;
	VERTEX = v;
}

void fragment() {
	vec2 plane = beat >= 3 ? skin.xz + skin.y*vec2(0.58,-0.72) :
		vec2(skin.x+0.71*skin.z,skin.y-0.32*skin.z);
	vec2 q = plane*(beat >= 3 ? 1.13 : 1.27);
	vec2 stream = beat >= 3 ? -skin.xz*age*0.44 : vec2(0.048,0.23)*age;
	vec2 warp = texture(flow_map,q*0.42+stream*0.4).ra-0.5;
	vec4 fold = texture(flow_map,q*0.57+stream+0.28*warp);
	float cell = fold.r*0.63 + fold.g*0.37;
	float facing = clamp(dot(normalize(NORMAL),VIEW),0.0,1.0);
	float depth;
	if (beat >= 3) {
		depth = 1.0-smoothstep(0.10,0.47,length(skin.xz-vec2(0.024,0.035)));
	} else {
		// Folded intake fins stay rusty even when crossing the hot chamber.
		depth = (0.76 + 0.24*facing)*(1.0-COLOR.r*(0.66+0.16*UV.x));
		if (beat == 0) { depth *= 0.65+0.35*smoothstep(0.25,0.90,phase); }
	}
	float hot = clamp((depth + (cell-0.5)*0.48 + inside_wash*0.05)*(1.0-cooled),0.0,1.0);
	vec3 bed = mix(char_color.rgb,oxide.rgb,smoothstep(0.0,0.32,hot));
	vec3 fire = mix(copper.rgb,kernel.rgb,smoothstep(0.55,0.95,hot));
	ALBEDO = bed*(0.48+0.25*cell);
	ROUGHNESS = 1.0;
	EMISSION = mix(bed*0.18,fire*1.24,smoothstep(0.16,0.94,hot));
	// Only the dying contact dissolves; don't pepper the pressure source.
	if (beat >= 3 && cooled > 0.60 + 0.39*cell) { discard; }
}

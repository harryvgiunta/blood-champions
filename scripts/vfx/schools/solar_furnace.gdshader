shader_type spatial;
render_mode cull_back, shadows_disabled, specular_disabled;

// Depth-writing fuel bed. Mantle entrainment breaks the wake silhouette and
// burns windows through the pressure skin; the thickest fuel stays solid.
uniform sampler2D flow_map : repeat_enable, filter_linear_mipmap;
uniform int beat = 2; // gather, release, flight, contact, burst
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform vec4 char_color : source_color = vec4(0.24, 0.14, 0.13, 1.0);
uniform vec4 oxide : source_color = vec4(0.63, 0.22, 0.065, 1.0);
uniform vec4 copper : source_color = vec4(1.0, 0.37, 0.045, 1.0);
uniform vec4 honey : source_color = vec4(1.0, 0.79, 0.26, 1.0);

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
		// Air swells around the socket, then is wrung into the denser belly.
		float fill = smoothstep(0.0,0.45,p);
		float draw = smoothstep(0.28+0.08*seed,0.95,p);
		float volume = mix(0.18,1.0,fill)*mix(1.02,0.86,draw);
		volume *= mix(1.0,mix(1.26,0.72,draw),jacket);
		stretch = vec3(volume,volume*(1.0-0.15*draw),volume);
		twist = 1.32*draw + jacket*(1.0-draw)*u*0.84;
		shift.y = 0.12*draw;
	} else if (beat == 1) {
		// The vent opens in a few frames; the back lip rolls in the opposite direction.
		float snap = 1.0-pow(1.0-p,7.0);
		float tuck = smoothstep(0.22+seed*0.12,0.99,p);
		float width = (1.12-0.38*snap)*(1.0-0.99*tuck);
		stretch = vec3(width,(0.22+1.03*snap)*(1.0-0.99*tuck),width);
		shift.y = 0.22*snap - 0.31*jacket*tuck;
		twist = jacket*(0.64*snap-0.38*tuck);
		cooled = tuck;
	} else if (beat == 2) {
		vec2 uvw = vec2(v.x+0.71*v.z,v.y-0.32*v.z)*0.82 + vec2(0.048,0.23)*age;
		float churn = textureLod(flow_map,uvw,1.0).g-0.5;
		v += n*churn*(0.035+jacket*0.097)*sin(PI*u);
		// A slower core roll drives a faster wave down the attached mantle.
		// Roots stay on the nose; the heavy tail overshoots after the shoulder.
		twist = age*2.1 + jacket*(0.12+0.53*u)*wave;
		stretch.y = 1.0 + jacket*0.085*u*cos(5.2*age - 7.0*u + 5.7*seed);
		shift.z = jacket*0.09*u*sin(5.2*age - 7.0*u + 5.7*seed);
	} else {
		float kick = 1.0-pow(1.0-p,5.0);
		cooled = smoothstep(0.19,0.72,p);
		// A continuous bed expands under the gas, creases to vent it and
		// burns through in place instead of pulling apart at component pivots.
		stretch.xz = vec2(0.13+0.87*kick);
		stretch.y = 0.46+0.48*kick+0.17*sin(7.0*u-4.0*p+3.0*seed)*kick;
		shift.y = 0.014 + 0.045*kick;
		twist = (1.0-kick)*0.28 + 0.18*sin(5.0*u+4.7*seed-3.0*p)*kick;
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
	// Warp once with broad convection, then sample the finer ragged field
	// along its fold. The temperature maximum lies at the fuel/air interface.
	vec2 warp = texture(flow_map,q*0.56+stream*0.42).ra-0.5;
	vec4 fold = texture(flow_map,q*0.83+stream+0.36*warp);
	vec4 fray = texture(flow_map,q*1.47-stream*0.29+0.19*fold.ga);
	float fuel = 0.52*fold.r + 0.31*fray.g + 0.17*fold.b;
	float facing = clamp(dot(normalize(NORMAL),VIEW),0.0,1.0);
	float trail = beat < 3 ? COLOR.r*UV.x : 0.0;
	float air = 0.20*(1.0-facing) + 0.31*smoothstep(0.44,0.97,trail);
	if (beat >= 3) { air += 0.18*smoothstep(0.24,0.57,length(skin.xz)) + cooled*0.95; }
	if (fuel < air) { discard; }
	float mix_zone = 1.0-smoothstep(0.025,0.28,abs(fuel - (0.48+0.10*fold.a)));
	float hot = clamp(0.20 + 0.52*mix_zone + 0.28*fray.r + 0.12*inside_wash
		- 0.18*trail - 0.26*smoothstep(0.61,0.79,fuel),0.0,1.0)*(1.0-cooled);
	vec3 bed = mix(char_color.rgb,oxide.rgb,0.22+0.78*hot);
	vec3 fire = mix(copper.rgb,honey.rgb,smoothstep(0.43,0.98,hot));
	ALBEDO = mix(bed,fire,hot*0.32);
	ROUGHNESS = 1.0;
	EMISSION = mix(bed*0.15,fire,hot*hot) + bed*(hot*0.14);
}

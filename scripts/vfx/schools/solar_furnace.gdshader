shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled;

// Only dense fuel writes depth. The leading deposit concentrates the light;
// the cooler intake and folded-back muzzle lip frame it against bright ground.
uniform int beat = 2; // gather, release, flight
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform vec4 char_color : source_color = vec4(0.24, 0.065, 0.055, 1.0);
uniform vec4 oxide : source_color = vec4(0.68, 0.19, 0.035, 1.0);
uniform vec4 copper : source_color = vec4(1.0, 0.45, 0.065, 1.0);
uniform vec4 kernel : source_color = vec4(1.0, 0.94, 0.73, 1.0);

varying float cooled;
varying float inside_wash;

vec2 turn(vec2 v, float a) {
	float c = cos(a), s = sin(a);
	return vec2(c*v.x-s*v.y, s*v.x+c*v.y);
}

void vertex() {
	vec3 v = VERTEX, n = NORMAL;
	float p = phase, u = UV.x, seed = UV.y;
	float jacket = COLOR.r;
	float age = beat == 2 ? TIME : p;
	cooled = 0.0;
	// The inner face receives light from the chamber, not from the viewer.
	inside_wash = dot(n, normalize(vec3(-v.x, 0.09-v.y*0.10, -v.z) + vec3(0.0001)));
	float wave = sin(6.1*age + 5.7*seed - 8.8*u);
	v += n*0.012*wave*sin(PI*u);
	float twist = 0.0;
	vec3 stretch = vec3(1.0);
	vec3 shift = vec3(0.0);
	if (beat == 0) {
		// Ignite the small chamber first. The aft ends of the intake folds
		// keep their momentum while their roots wind tight against the seed.
		float fill = smoothstep(0.0,0.44,p);
		float draw = smoothstep(0.24+0.18*u,0.94+0.05*u,p);
		// Keep the seed as the hooks close; don't shrink the whole tell away.
		float volume = mix(0.31,1.0,fill);
		float intake = mix(1.0,1.16-0.46*draw,jacket);
		stretch = vec3(volume*intake,volume*(1.0-0.20*draw),volume*intake);
		twist = jacket*(0.83*u + draw*(1.65-0.85*u));
		shift.y = draw*(0.075+0.055*u*jacket);
	} else if (beat == 1) {
		// The compressed throat opens axially. The cooler back lip folds
		// back onto the staff instead of both volumes shooting forward.
		float snap = 1.0-pow(1.0-p,6.0);
		float tuck = smoothstep(0.23+seed*0.10,1.0,p);
		float width = mix(1.05-0.34*snap,0.79+0.12*snap,jacket)*(1.0-0.99*tuck);
		stretch = vec3(width,(0.19+snap*(1.04-0.39*jacket))*(1.0-0.99*tuck),width);
		shift.y = snap*mix(0.22,-0.095,jacket) + tuck*0.26*(1.0-jacket);
		twist = jacket*(0.66*snap-0.47*tuck);
		cooled = tuck;
	} else {
		// A stable pilot for the moving wake; never billow the entire head.
		twist = 0.16*sin(2.1*age);
		stretch.y = 1.0+0.035*wave;
	}
	v.xz = turn(v.xz,twist);
	n.xz = turn(n.xz,twist);
	v = v*stretch+shift;
	n = normalize(n/max(stretch,vec3(0.001)));
	// The broad intake and the short flash use the controller's private
	// phase. Flight's TIME-only material can be shared by every missile.
	NORMAL = n;
	VERTEX = v;
}

void fragment() {
	// One broad incandescent face and a charred silhouette, not fine noise
	// that disappears when the missile is only a few pixels across.
	float face = clamp(dot(normalize(NORMAL),VIEW),0.0,1.0);
	float axial = beat == 2 ? 1.0-UV.x : UV.x;
	// The shoulder sees the back of the coal. Keep a broad pilot there too;
	// the outer grazing band still reads as char against sunlit paving.
	float chamber = beat == 2 ? smoothstep(0.08,0.60,face)*(0.89+0.11*axial)
		: smoothstep(0.30,0.80,face)*(0.77+0.23*axial);
	float intake = 0.14+0.30*face+0.29*max(0.0,inside_wash)*(1.0-UV.x);
	float heat = mix(chamber,intake,COLOR.r)*(1.0-cooled);
	if (beat == 0) { heat *= 0.83+0.17*smoothstep(0.10,0.75,phase); }
	vec3 bed = mix(char_color.rgb,oxide.rgb,smoothstep(0.04,0.43,heat));
	vec3 fire = mix(copper.rgb,kernel.rgb,smoothstep(0.52,0.85,heat));
	ALBEDO = mix(bed,fire,smoothstep(0.27,0.70,heat));
}

shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// The castings are backed with silver. No screen-space refraction or ALPHA:
// near and far faces (and overlapping Multimesh instances) resolve by depth.
uniform int motif = 0; // 0 tracked casting, 2 die bed and rocking lozenge
uniform bool march = false;
uniform bool gate = false;
uniform float seconds = -1.0;
uniform float flip = 0.0;
uniform float heat = 0.0;
uniform bool struck = false;
uniform float dissolve = 0.0;
uniform int pips = 1;
varying vec3 blank;
varying vec3 inner_ray;
varying float anneal;
varying float closing;
varying float released;

mat2 turn(float a) {
	return mat2(vec2(cos(a),sin(a)),vec2(-sin(a),cos(a)));
}

void vertex() {
	blank = VERTEX;
	vec3 eye = normalize((-MODELVIEW_MATRIX[3].xyz) * mat3(MODELVIEW_MATRIX));
	vec3 cut_normal = NORMAL;
	float phase = INSTANCE_CUSTOM.z * TAU;
	anneal = 1.0;
	closing = dissolve;
	released = INSTANCE_CUSTOM.w;
	float centre = 0.0;
	if (motif == 2) {
		if (UV2.y > 0.01) {
			float size = mix(0.60,1.0,max(heat,flip));
			VERTEX.xz *= size;
			NORMAL = normalize(vec3(NORMAL.x,size*NORMAL.y,NORMAL.z));
			float a = flip * PI;
			VERTEX.xy = turn(a) * VERTEX.xy;
			NORMAL.xy = turn(a) * NORMAL.xy;
			eye.xy = turn(-a) * eye.xy;
			VERTEX.y += 0.177 + size*0.831*sin(a) + 0.012*sin(seconds*3.9);
		}
	} else {
		anneal = INSTANCE_CUSTOM.x;
		closing = INSTANCE_CUSTOM.y;
		float roll = seconds*7.2+phase;
		if (march) {
			centre = 0.94;
			float pace = mix(0.22,1.0,INSTANCE_CUSTOM.w);
			if (UV2.x > 2.5) {
				float stride = sin(roll) * sign(blank.x) * 0.25*pace;
				float weight = 1.0-smoothstep(0.68,0.96,blank.y);
				VERTEX.yz = turn(stride*weight)*(VERTEX.yz-vec2(0.87,0.03))+vec2(0.87,0.03);
				NORMAL.yz = turn(stride*weight)*NORMAL.yz;
				VERTEX.y += weight*(0.028+0.056*max(0.0,cos(roll)*sign(blank.x)))*pace;
			}
			float mantle = float(UV2.x > 1.5 && UV2.x < 2.5)*(1.0-smoothstep(0.32,1.38,blank.y));
			float billow = 0.095*mantle*sin(roll*0.76+blank.y*3.1+blank.x*4.4);
			VERTEX.z += mantle*0.038 + billow;
			NORMAL.yz = turn(billow*2.4)*NORMAL.yz;
			VERTEX.y += smoothstep(0.05,0.9,blank.y)*0.021*cos(roll*2.0)*pace;
		} else if (gate) {
			centre = 0.67;
			// The outer leaves lean across the centre leaf on different
			// depth planes. The full-width sill and missing panels stay put.
			if (UV2.x < 0.5) {
				float spring = sin(roll*0.64+UV2.y*9.0);
				float leaf = round((UV2.y-0.52)/0.25);
				vec2 hinge = vec2(0.401*leaf,0.12);
				float cant = leaf*(0.075+0.096*INSTANCE_CUSTOM.w+0.060*spring);
				VERTEX.xy = turn(cant)*(VERTEX.xy-hinge)+hinge;
				NORMAL.xy = turn(cant)*NORMAL.xy;
				eye.xy = turn(-cant)*eye.xy;
				VERTEX.y = 0.12+(VERTEX.y-0.12)*(0.95+0.043*spring);
			}
			// A low stack of leaves during the tell, a standing wall only
			// when this particular row releases. Keep its booked width.
			float height = mix(0.49 + 0.17*anneal, 1.0, max(released,step(0.001,closing)));
			VERTEX.y *= height;
			NORMAL = normalize(vec3(NORMAL.x,NORMAL.y/height,NORMAL.z));
		}
	}
	inner_ray = refract(-eye, cut_normal,0.665);
	// The booked stop is the only fracture trigger. Each keyed portion
	// splits, turns a little at the seam, then gathers into its own stop.
	if (closing > 0.0) {
		float s = clamp(closing,0.0,1.0);
		float key = UV2.y*2.0-1.0;
		VERTEX.y -= centre;
		VERTEX.xz = turn(key*0.65*s)*VERTEX.xz;
		NORMAL.xz = turn(key*0.65*s)*NORMAL.xz;
		VERTEX.y += sin(PI*s)*0.085*key;
		VERTEX *= 1.0-smoothstep(0.05,0.94,s);
		VERTEX.y += centre;
	}
}

void fragment() {
	float metal = float(UV2.x > 0.5 && UV2.x < 1.5);
	float cloth = float(UV2.x > 1.5 && UV2.x < 2.5);
	float lens = 1.0-max(metal,cloth);
	vec3 n = normalize(NORMAL);
	float grazing = 1.0-max(0.0,dot(n,VIEW));
	// Two depths of folded optical striae behind the surface. Their apparent
	// separation changes with view; light crosses them on the cast clock.
	vec3 ray = blank + inner_ray*(0.085+grazing*0.095);
	float stria = dot(ray,vec3(6.4,4.9,-3.1))+1.37*sin(ray.z*5.1-ray.x*2.7);
	float pool = 0.5+0.5*cos(stria-seconds*3.6);
	float caustic = smoothstep(0.65,1.0,pool) * (0.55+0.45*cos(ray.y*8.0+stria*0.7+seconds));
	vec3 pigment = COLOR.rgb;
	float inlay = 0.0;
	float lit = released;
	vec3 silver = vec3(0.74,0.86,0.81);
	if (motif == 2) {
		// The waiting set is dark glass with foil pips. The next set
		// turns to show its edge; on contact the broad face is light and
		// its pips read in reverse. The setting stays put through the flip.
		lit = float(struck);
		float rim = abs(blank.x)+abs(blank.z);
		bool bed = UV2.y < 0.01;
		float border = bed ? smoothstep(0.89,0.97,rim) : smoothstep(0.68,0.79,rim);
		float pip = 0.0;
		if (!bed) {
			vec2 pip_at = (pips == 1) ? vec2(0.0) : vec2((blank.x+blank.z > 0.0) ? 0.24 : -0.24);
			float d = length(blank.xz-pip_at);
			pip = 1.0-smoothstep(0.132,0.140+fwidth(d),d);
		}
		pigment = mix(pigment*0.51,vec3(0.36,0.11,0.065),heat);
		pigment = mix(pigment,vec3(0.89,0.47,0.21),lit);
		pigment = mix(pigment,vec3(0.15,0.25,0.26),border*(1.0-lit));
		inlay = max(border*(0.16+0.52*max(heat,lit)),pip);
		if (struck) { silver = mix(vec3(0.98,0.85,0.58),vec3(0.046,0.035,0.042),pip); }
	} else {
		// Silver catches the cut across a moving pane's shoulder, or
		// in the wheel clamps, blade grind and marcher's armour. Keep
		// the dark bottle glass beside it, not a glow around the shape.
		float cut = gate ? lens*smoothstep(0.75,1.17,blank.y) : 0.0;
		inlay = max(cut,metal)*(0.19+0.70*released);
		silver = mix(silver,vec3(0.88,0.61,0.37),smoothstep(0.05,0.28,COLOR.r-COLOR.b));
	}
	pigment = mix(pigment,silver,inlay);
	metal = max(metal,0.62*inlay);
	float satin = sin(dot(blank,vec3(17.0,9.0,-23.0)));
	ALBEDO = pigment*(0.73+0.27*anneal)*(1.0-lens*0.20*grazing)*(1.0-closing*0.65);
	METALLIC = 0.74*metal;
	ROUGHNESS = clamp(0.22 + metal*(0.105+0.04*satin) + cloth*0.58 + 0.045*(1.0-pool),0.13,0.90);
	SPECULAR = mix(0.57,0.25,cloth);
	vec3 tint = mix(vec3(0.14,0.45,0.48),vec3(0.89,0.27,0.12),motif == 2 ? max(lit,heat) : 0.0);
	EMISSION = (tint*(0.037+caustic*(0.17+0.27*lit))*lens*(1.0-inlay)
		+ pigment*(0.045+0.042*grazing+0.34*inlay+0.14*lit))*(1.0-closing);
}

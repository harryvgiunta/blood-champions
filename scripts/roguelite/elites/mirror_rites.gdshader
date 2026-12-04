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
uniform float dissolve = 0.0;
uniform int pips = 1;
varying vec3 blank;
varying vec3 inner_ray;
varying float anneal;
varying float closing;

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
	float centre = 0.0;
	if (motif == 2) {
		if (UV2.y > 0.01) {
			float a = flip * PI;
			VERTEX.xy = turn(a) * VERTEX.xy;
			NORMAL.xy = turn(a) * NORMAL.xy;
			eye.xy = turn(-a) * eye.xy;
			VERTEX.y += 0.177 + 0.831*sin(a) + 0.012*sin(seconds*3.9);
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
	if (motif == 2) {
		vec3 hot = mix(vec3(0.33,0.035,0.061),vec3(0.80,0.21,0.12),COLOR.g);
		pigment = mix(pigment, mix(hot, vec3(0.78,0.53,0.24),metal),heat*0.94);
		float d = (pips == 1) ? length(blank.xz) : min(length(blank.xz-vec2(0.272)),length(blank.xz+vec2(0.272)));
		if (UV2.y>0.18) {
			float pip = 1.0-smoothstep(0.078,0.090+fwidth(d),d);
			pigment = mix(pigment, vec3(0.90,0.73,0.44),pip);
			metal = max(metal,pip);
		}
	}
	float satin = sin(dot(blank,vec3(17.0,9.0,-23.0)));
	ALBEDO = pigment*(0.73+0.27*anneal)*(1.0-lens*0.20*grazing)*(1.0-closing*0.65);
	METALLIC = 0.74*metal;
	ROUGHNESS = clamp(0.22 + metal*(0.105+0.04*satin) + cloth*0.58 + 0.045*(1.0-pool),0.13,0.90);
	SPECULAR = mix(0.57,0.25,cloth);
	vec3 tint = (motif==2) ? mix(vec3(0.15,0.44,0.48),vec3(0.89,0.27,0.12),heat) : mix(vec3(0.14,0.45,0.48),vec3(0.60,0.17,0.10),smoothstep(0.05,0.24,pigment.r-pigment.g));
	EMISSION = (tint*(0.063+caustic*0.42)*lens + pigment*(0.055+0.045*grazing))*(1.0-closing);
}

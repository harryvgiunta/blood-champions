shader_type spatial;
render_mode cull_back, blend_mix, depth_draw_never, shadows_disabled, specular_disabled;

// Low optical depth at the ends and silhouettes. Geometry bounds the
// columns we shade; neither the wake's cleft nor the ring's hole is drawn.
// No depth samples, particles or marching through a screen-sized quad.
uniform sampler2D flow_map : repeat_enable, filter_linear_mipmap;
uniform int beat = 2; // flight, contact or burst (SolarFurnace.Beat)
uniform bool runoff = false;
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform vec4 carbon : source_color = vec4(0.14,0.13,0.145,1.0);
uniform vec4 ash : source_color = vec4(0.48,0.465,0.47,1.0);
uniform vec4 ember : source_color = vec4(0.76,0.23,0.044,1.0);
uniform vec4 flame : source_color = vec4(1.0,0.57,0.12,1.0);
varying vec3 skin;

void vertex() {
	skin = VERTEX;
	vec3 v = VERTEX;
	vec3 n = NORMAL;
	if (beat == 2) {
		float u = UV.x, lane = UV.y;
		float lag = smoothstep(0.04,0.92,u);
		float roll = 4.6*TIME - 8.8*u + 3.5*lane;
		// Both roots travel with the ember; bends propagate aft, not as a
		// rigid rotation of the entire fork. Buoyancy only lifts spent gas.
		vec3 up = vec3(MODEL_MATRIX[0].y,MODEL_MATRIX[1].y,MODEL_MATRIX[2].y) / length(MODEL_MATRIX[0].xyz);
		v.xz += vec2(sin(roll),0.78*cos(roll))*(0.022+0.094*lag)*sin(PI*u);
		v += up*0.19*lag*lag;
	} else {
		float spread = 1.0-pow(1.0-phase,3.8);
		// The faster outer front advances to the booked radius and fades
		// there; the slower fuel streaks never lift into a second explosion.
		float scale_xz = runoff ? mix(0.12,0.96,smoothstep(0.0,0.65,phase)) : mix(0.095,1.0,spread);
		float scale_y = 0.32 + 0.68*sin(PI*spread);
		v.xz *= scale_xz;
		v.y = 0.008 + v.y*scale_y;
		n = normalize(n/vec3(scale_xz,scale_y,scale_xz));
		v /= max(1.0,length(v));
		if (beat == 3) { v *= 0.39; }
	}
	NORMAL = n;
	VERTEX = v;
}

void fragment() {
	bool wake = beat == 2;
	float u = UV.x;
	vec2 q = wake ? vec2(skin.x*1.9+skin.z*1.37+UV.y,u*0.95) : skin.xz*0.84;
	vec2 wind = wake ? vec2(0.013,-0.48)*TIME : -skin.xz*phase*0.78;
	vec4 roll = texture(flow_map,q*0.74+wind*0.51);
	vec4 curl = texture(flow_map,q*1.27+wind+0.32*(roll.ra-0.5));
	float fold = smoothstep(0.26,0.73,0.55*roll.g+0.45*curl.r);
	float heat, column;
	if (wake) {
		// Bright roots separate into alternating flame and rusty gas. The
		// late wake becomes optically thin rather than ending in dark bulbs.
		float age = smoothstep(0.04,0.90,u);
		float chord = sqrt(clamp(dot(normalize(NORMAL),VIEW),0.0,1.0));
		heat = clamp(1.05-0.78*age + 0.43*(fold-0.5),0.0,1.0);
		column = chord*(1.0-smoothstep(0.30,1.0,u))*(0.58+1.64*fold);
	} else if (runoff) {
		// Feed at the hit precedes the front; the unburnt ground between
		// seams is still visible even in the first few frames of the blast.
		heat = clamp(1.16-0.40*u-0.62*phase+0.24*fold,0.0,1.0);
		column = (1.0-smoothstep(0.18+0.13*u,0.75,phase))*(1.0-0.84*smoothstep(0.62,1.0,u))*(1.05+fold);
	} else {
		float edge = 0.75 + 0.055*(fold-0.5);
		float crest = 1.0-smoothstep(0.025,0.22,abs(u-edge));
		float apron = smoothstep(0.0,0.38,u)*(1.0-smoothstep(0.78,1.0,u));
		float late = smoothstep(0.24,0.96,phase);
		heat = clamp(0.39+0.55*crest+0.27*fold-0.45*late,0.0,1.0);
		column = (1.80*crest+apron*(0.25+0.72*fold))*(1.0-smoothstep(0.39+0.19*fold,1.0,phase));
	}
	vec3 smoke = mix(carbon.rgb,ash.rgb,0.22+0.49*roll.r);
	vec3 fire = mix(ember.rgb,flame.rgb,smoothstep(0.30,0.91,heat));
	float burning = smoothstep(0.16,0.72,heat);
	ALBEDO = mix(smoke,fire*0.49,burning);
	EMISSION = fire*burning*(0.30+0.99*heat);
	ROUGHNESS = 1.0;
	ALPHA = 1.0-exp(-column);
}

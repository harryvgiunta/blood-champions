shader_type spatial;
render_mode cull_back, blend_mix, depth_draw_never, shadows_disabled, specular_disabled;

// The advecting shell is the exterior of a single volume. Approximate
// its visible column density from chord length, then extinguish hot gas
// into soot as it entrains air. No screen samples, light pass or raymarch.
uniform sampler2D flow_map : repeat_enable, filter_linear_mipmap;
uniform bool wake = false;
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
	// Dot each local axis with world +Y. Both frames can point straight up
	// or down; impact's basis also carries the (uniform) solved radius.
	vec3 up = vec3(MODEL_MATRIX[0].y,MODEL_MATRIX[1].y,MODEL_MATRIX[2].y) / length(MODEL_MATRIX[0].xyz);
	if (wake) {
		float u = UV.x;
		float lag = smoothstep(0.08,0.90,u);
		float roll = sin(4.2*TIME-7.0*u);
		vec2 q = vec2(v.x+0.65*v.z,v.y-0.4*v.z)*0.47 + vec2(0.025,0.19)*TIME;
		float swell = textureLod(flow_map,q,1.0).g-0.5;
		v += n*(0.032+0.10*lag)*swell*sin(PI*u);
		v.x += lag*0.11*roll;
		v.z += lag*0.065*cos(4.2*TIME-7.0*u);
		v += up*0.29*lag*lag;
	} else {
		// The outer gas waits for compression, then rolls over the shoulder
		// and coasts along the face while the underlying bed cools in place.
		float spread = 1.0-pow(1.0-smoothstep(0.07,0.68,phase),2.6);
		float coast = smoothstep(0.25,0.98,phase);
		vec2 q = v.xz + v.y*vec2(-0.49,0.71);
		float swell = textureLod(flow_map,q*0.50-v.xz*phase*0.37,1.0).g-0.5;
		v += n*swell*0.13*spread;
		float tilt = 0.21*sin(4.1*UV.x+6.2*UV.y-phase*3.3)*spread;
		float c = cos(tilt), s = sin(tilt);
		mat2 spin = mat2(vec2(c,s),vec2(-s,c));
		vec3 stretch = vec3(0.18+0.82*spread,0.27+0.64*spread+0.20*coast,0.18+0.82*spread);
		v.xz = spin*v.xz;
		v *= stretch;
		v.y += 0.014 + 0.045*spread;
		v += up*(0.11+0.21*UV.y)*coast;
		v.y = max(0.006,v.y);
		v /= max(1.0,length(v));
		n.xz = spin*n.xz;
		n = normalize(n/stretch);
	}
	NORMAL = n;
	VERTEX = v;
}

void fragment() {
	vec2 q = wake ? vec2(skin.x+0.65*skin.z,skin.y-0.4*skin.z) : skin.xz+skin.y*vec2(-0.49,0.71);
	vec2 wind = wake ? vec2(0.025,0.19)*TIME : -skin.xz*phase*0.37;
	vec4 roll = texture(flow_map,q*0.42+wind*0.45);
	vec4 curl = texture(flow_map,q*0.70+wind+0.24*(roll.ra-0.5));
	// Hot gas races down/out; the slower, heavier curl consumes it. Keep
	// the open windows genuinely transparent instead of tinting them yellow.
	float extent = wake ? UV.x : length(skin.xz);
	float cold = wake ? smoothstep(0.20,0.94,extent) : smoothstep(0.23,0.76,phase);
	float density = 0.60*roll.g + 0.40*curl.r;
	float bank = smoothstep(0.32,0.73,density+0.13*cold);
	float chord = sqrt(clamp(dot(normalize(NORMAL),VIEW),0.0,1.0));
	float skirt = smoothstep(0.15,0.59,extent);
	float char_alpha = bank*(0.10+0.27*skirt+0.46*cold);
	float flame_alpha = (0.12+0.48*smoothstep(0.26,0.78,curl.g))*(1.0-0.78*cold)*(1.0-0.7*bank);
	float column = char_alpha + flame_alpha*(1.0-char_alpha);
	float hot_share = flame_alpha*(1.0-char_alpha)/max(0.001,column);
	vec3 smoke = mix(carbon.rgb,ash.rgb,0.10+0.69*roll.r*cold);
	vec3 fire = mix(ember.rgb,flame.rgb,(0.28+0.72*curl.b)*(1.0-0.82*cold));
	ALBEDO = mix(smoke,fire*0.40,hot_share);
	EMISSION = fire*hot_share*(0.84-0.60*cold);
	ROUGHNESS = 1.0;
	float life = wake ? 1.0-smoothstep(0.67,1.0,extent) :
		smoothstep(0.04,0.19,phase)*(1.0-smoothstep(0.48+0.25*roll.b,1.0,phase));
	ALPHA = column*chord*life;
}

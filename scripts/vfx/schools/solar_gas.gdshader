shader_type spatial;
render_mode cull_back, blend_mix, depth_draw_never, shadows_disabled, specular_disabled;

// The advecting shell is the exterior of a single volume. Approximate
// its visible column density from chord length, then extinguish hot gas
// into soot as it entrains air. No screen samples, light pass or raymarch.
uniform sampler2D flow_map : repeat_enable, filter_linear_mipmap;
uniform float phase : hint_range(0.0, 1.0) = 0.0;
uniform vec4 carbon : source_color = vec4(0.24,0.20,0.225,1.0);
uniform vec4 ash : source_color = vec4(0.51,0.44,0.39,1.0);
uniform vec4 ember : source_color = vec4(0.96,0.29,0.042,1.0);
uniform vec4 flame : source_color = vec4(1.0,0.76,0.22,1.0);
varying vec3 skin;

void vertex() {
	float kick = 1.0-pow(1.0-phase,4.3);
	float coast = smoothstep(0.19,0.91,phase);
	skin = VERTEX;
	vec3 v = VERTEX;
	vec2 q = v.xz + v.y*vec2(-0.49,0.71);
	vec4 cell = textureLod(flow_map,q*0.81 - v.xz*phase*0.39,1.0);
	v += NORMAL*(cell.g-0.5)*0.15*kick;
	float tilt = 0.27*sin(4.1*UV.x + 6.2*UV.y - phase*3.3)*kick;
	float c = cos(tilt), s = sin(tilt);
	mat2 spin = mat2(vec2(c,s),vec2(-s,c));
	v.xz = spin*v.xz;
	vec3 stretch = vec3(0.17+0.83*kick,0.36+0.70*kick+0.13*coast,0.17+0.83*kick);
	v *= stretch;
	v.y += 0.024 + 0.07*kick;
	vec3 buoyancy = vec3(MODEL_MATRIX[0].y,MODEL_MATRIX[1].y,MODEL_MATRIX[2].y) / length(MODEL_MATRIX[0].xyz);
	v += buoyancy * ((0.16+0.25*UV.y)*coast*phase);
	v.y = max(0.006,v.y);
	VERTEX = v/max(1.0,length(v));
	vec3 n = NORMAL;
	n.xz = spin*n.xz;
	NORMAL = normalize(n/stretch);
}

void fragment() {
	vec2 q = skin.xz + skin.y*vec2(-0.49,0.71);
	vec2 wind = -skin.xz*phase*0.39;
	vec4 drift = texture(flow_map,q*0.62+wind*0.43);
	vec4 mantle = texture(flow_map,q*0.84+wind+0.44*(drift.ra-0.5));
	vec4 detail = texture(flow_map,q*1.59-wind*0.34+0.25*mantle.ga);
	float density = 0.49*mantle.r + 0.27*detail.g + 0.24*mantle.b;
	float chord = max(dot(normalize(NORMAL),VIEW),0.0);
	float edge = smoothstep(0.53,0.96,length(skin.xz));
	float air = 0.10 + 0.25*edge + 0.13*(1.0-chord);
	float plume = smoothstep(air,air+0.39,density);
	float column = plume*sqrt(chord)*(1.0-0.43*edge);
	float opacity = 1.0-exp(-3.1*column);
	float cooling = smoothstep(0.18+0.19*mantle.a,0.78+0.16*mantle.r,phase);
	float front = 1.0-smoothstep(0.025,0.28,abs(density - (0.53 + 0.13*drift.g)));
	float heat = (0.24+0.56*front+0.18*detail.r)*(1.0-cooling);
	vec3 smoke = mix(carbon.rgb,ash.rgb,0.18+0.55*mantle.g);
	vec3 fire = mix(ember.rgb,flame.rgb,smoothstep(0.39,0.92,heat));
	ALBEDO = mix(smoke,fire,0.56*heat);
	EMISSION = smoke*0.13 + fire*heat*(0.41+0.56*heat);
	ROUGHNESS = 1.0;
	ALPHA = opacity*smoothstep(0.0,0.09,phase)*(1.0-smoothstep(0.57+0.20*mantle.a,1.0,phase));
}

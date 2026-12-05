shader_type spatial;
render_mode unshaded, cull_back, blend_mix, depth_draw_never, shadows_disabled;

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
uniform vec4 flame : source_color = vec4(1.0,0.84,0.43,1.0);
varying vec2 drift_uv;

void vertex() {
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
		drift_uv = vec2(VERTEX.x*1.35+VERTEX.z*0.9+lane,u*0.82-0.24*TIME);
	} else {
		float left = 1.0-phase;
		float spread = 1.0-left*left*left;
		// The raised heel snaps out at contact; the flatter lip travels
		// farther, losing height as it approaches the solved footprint.
		float scale_xz = runoff ? mix(0.25,0.92,smoothstep(0.0,0.48,phase)) : mix(0.12,1.0,spread);
		float scale_y = runoff ? mix(1.0,0.31,spread) : mix(0.98,0.52,spread);
		v.xz *= scale_xz;
		v.y = 0.008 + v.y*scale_y;
		n = normalize(n/vec3(scale_xz,scale_y,scale_xz));
		if (beat == 3) { v *= 0.39; }
	}
	NORMAL = n;
	VERTEX = v;
}

void fragment() {
	float u = UV.x;
	if (beat == 2) {
		// One coarse advected sample; the fork itself is geometry. Keep
		// even the bright roots below the opaque pilot when looking aft.
		float fold = smoothstep(0.27,0.72,texture(flow_map,drift_uv).g);
		float age = smoothstep(0.06,0.96,u);
		float chord = clamp(dot(normalize(NORMAL),VIEW),0.0,1.0);
		float heat = (1.0-age)*(0.45+0.42*fold);
		vec3 smoke = mix(carbon.rgb,ash.rgb,0.21+0.32*fold);
		vec3 fire = mix(ember.rgb,flame.rgb,0.18+0.55*heat);
		ALBEDO = mix(smoke,fire,heat);
		ALPHA = (0.19+0.81*chord)*(1.0-age)*(0.41+0.29*fold+0.19*heat);
	} else if (runoff) {
		// Bright at the strike itself, cooling before the rim has arrived.
		float pulse = 1.0-smoothstep(0.10,0.51,phase);
		float face = clamp(dot(normalize(NORMAL),VIEW),0.0,1.0);
		float heat = smoothstep(0.19,0.79,face)*(1.0-0.68*u)*pulse;
		ALBEDO = mix(ember.rgb,flame.rgb,heat);
		ALPHA = pulse*(0.88-0.46*u);
	} else {
		// UV.y is the baked scallop height. A pale crest over a dark skirt
		// spans the bevel as well as the top so it reads at grazing angles.
		float lobe = UV.y;
		float crest = 1.0-smoothstep(0.035,0.21,abs(u-0.77));
		float cool = smoothstep(0.16,0.72,phase);
		vec3 skirt = mix(carbon.rgb,ember.rgb,0.38+0.31*lobe);
		ALBEDO = mix(skirt,flame.rgb,crest*(0.84+0.16*lobe)*(1.0-0.52*cool));
		float fade = 1.0-smoothstep(0.23+0.18*lobe,0.75+0.20*lobe,phase);
		ALPHA = fade*smoothstep(0.0,0.36,u)*(0.49+0.43*crest);
	}
}
